import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';

// Read only named XML parts into bounded buffers. No extraction directory or external resolver.
const XML_LIMIT: number = 16 * 1024 * 1024;
const PACKAGE_LIMIT: number = 64 * 1024 * 1024;
const INVALID_PACKAGE: string = 'Office 文件格式损坏、受密码保护或不受支持。';

class OfficePart {
  start: number = 0;
  size: number = 0;
  length: number = 0;
  crc: number = 0;
  method: number = 0;
}

function xmlUtf8(data: Uint8Array): string {
  return util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: false }).decodeToString(data).replace(/^\ufeff/, '');
}

export class OfficePackage {
  private bytes: Uint8Array;
  private parts: Map<string, OfficePart> = new Map<string, OfficePart>();
  private consumed: number = 0;

  constructor(bytes: Uint8Array) {
    this.bytes = bytes;
    const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
    const u16 = (at: number): number => dv.getUint16(at, true);
    const u32 = (at: number): number => dv.getUint32(at, true);
    let end = bytes.length - 22;
    const low = Math.max(0, end - 65535);
    while (end >= low && (u32(end) !== 0x06054b50 || end + 22 + u16(end + 20) !== bytes.length)) { end--; }
    if (end < low || u32(end + 4) !== 0 || u16(end + 8) !== u16(end + 10)) { throw new Error(INVALID_PACKAGE); }
    const count = u16(end + 10);
    const directory = u32(end + 16);
    let at = directory;
    if (!count || count > 4096 || directory + u32(end + 12) !== end) { throw new Error(INVALID_PACKAGE); }
    let total = 0;
    for (let i = 0; i < count; i++) {
      if (at + 46 > end || u32(at) !== 0x02014b50 || (u16(at + 8) & 1)) { throw new Error(INVALID_PACKAGE); }
      const n = u16(at + 28);
      const next = at + 46 + n + u16(at + 30) + u16(at + 32);
      if (!n || n > 1024 || next > end) { throw new Error(INVALID_PACKAGE); }
      const path = xmlUtf8(bytes.subarray(at + 46, at + 46 + n));
      if (/^\/|[\\:\x00-\x1f]|(?:^|\/)\.\.?(?:\/|$)/.test(path) || this.parts.has(path)) { throw new Error(INVALID_PACKAGE); }
      if (/vbaProject\.bin$|activeX\/|embeddings\/.*\.exe$/i.test(path)) { throw new Error('请移除宏与可执行对象后再添加。'); }
      const part = new OfficePart();
      part.size = u32(at + 20);
      part.length = u32(at + 24);
      part.crc = u32(at + 16);
      part.method = u16(at + 10);
      total += part.length;
      if (total > PACKAGE_LIMIT) { throw new Error('Office 解压内容超过 64 MiB，请拆分文件。'); }
      const offset = u32(at + 42);
      if (offset + 30 > directory || u32(offset) !== 0x04034b50 || u16(offset + 8) !== part.method ||
        (u16(offset + 6) & 1) || u16(offset + 26) !== n || (part.method !== 0 && part.method !== 8) ||
        (part.method === 0 && part.size !== part.length)) { throw new Error(INVALID_PACKAGE); }
      part.start = offset + 30 + n + u16(offset + 28);
      if (part.start + part.size > directory || path !== xmlUtf8(bytes.subarray(offset + 30, offset + 30 + n))) {
        throw new Error(INVALID_PACKAGE);
      }
      this.parts.set(path, part);
      at = next;
    }
    if (at !== end || !this.parts.has('[Content_Types].xml')) { throw new Error(INVALID_PACKAGE); }
  }

  // A numeric picker handle may lack its extension. A ZIP header alone never identifies Office.
  extension(): string {
    const choices: string[] = [];
    if (this.parts.has('word/document.xml')) { choices.push('.docx'); }
    if (this.parts.has('ppt/presentation.xml')) { choices.push('.pptx'); }
    if (this.parts.has('xl/workbook.xml')) { choices.push('.xlsx'); }
    if (choices.length !== 1) { throw new Error('无法确定 Office 文件类型，请保留原始扩展名。'); }
    return choices[0];
  }

  async xml(path: string, optional: boolean = false): Promise<string> {
    const p = this.parts.get(path);
    if (!p && optional) { return ''; }
    if (!p || !/\.(xml|rels)$/i.test(path) || !p.length) { throw new Error(INVALID_PACKAGE); }
    this.consumed += p.length;
    if (p.length > XML_LIMIT || this.consumed > PACKAGE_LIMIT) { throw new Error('文档结构过大，请按章节或工作表拆分。'); }
    const input = this.bytes.slice(p.start, p.start + p.size).buffer as ArrayBuffer;
    let output: ArrayBuffer = input;
    if (p.method === 8) {
      const zip = await zlib.createZip();
      const stream: zlib.ZStream = { nextIn: input, availableIn: p.size, nextOut: new ArrayBuffer(p.length + 1),
        availableOut: p.length + 1 };
      if (await zip.inflateInit2(stream, -15) !== zlib.ReturnStatus.OK) { throw new Error(INVALID_PACKAGE); }
      try {
        const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
        if (status !== zlib.ReturnStatus.STREAM_END || !stream.nextOut || stream.totalOut !== p.length) {
          throw new Error(INVALID_PACKAGE);
        }
        output = stream.nextOut.slice(0, p.length);
      } finally { await zip.inflateEnd(stream); }
    }
    const checksum = await zlib.createChecksum();
    if (((await checksum.crc32(0, output)) >>> 0) !== p.crc) { throw new Error(INVALID_PACKAGE); }
    const text = xmlUtf8(new Uint8Array(output));
    if (/<!DOCTYPE|<!ENTITY|\x00/i.test(text)) { throw new Error(INVALID_PACKAGE); }
    return text;
  }
}

// A deliberately restricted XML reader for OOXML, with no DTD or entity loading.
// Yield one event at a time, avoiding an in-memory tree for large worksheets.
export function xmlValue(s: string): string {
  return s.replace(/&(#x[0-9a-fA-F]{1,6}|#\d{1,7}|lt|gt|amp|quot|apos);/g, (all: string, key: string): string => {
    if (key === 'lt') { return '<'; }
    if (key === 'gt') { return '>'; }
    if (key === 'amp') { return '&'; }
    if (key === 'quot') { return '"'; }
    if (key === 'apos') { return "'"; }
    const cp = key.startsWith('#x') ? parseInt(key.slice(2), 16) : Number(key.slice(1));
    if (!cp || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) { throw new Error(INVALID_PACKAGE); }
    return String.fromCodePoint(cp);
  });
}

export function partAttribute(attrs: string, key: string): string {
  const re = /([a-zA-Z_][\w.:-]*)\s*=\s*("([^"]*)"|'([^']*)')/g;
  let m = re.exec(attrs);
  while (m) {
    if (m[1] === key || m[1].endsWith(':' + key)) { return xmlValue(m[3] ?? m[4] ?? ''); }
    m = re.exec(attrs);
  }
  return '';
}

export function partEvents(source: string, event: (tag: string, attributes: string, end: boolean, text: string) => void): void {
  const stack: string[] = [];
  const chunks = /<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<!\[CDATA\[[\s\S]*?\]\]>|<\/?[\w:.-](?:[^<>"']|"[^"]*"|'[^']*')*>|[^<]+/g;
  let item = chunks.exec(source);
  let offset = 0;
  let roots = 0;
  while (item) {
    if (offset !== item.index) { throw new Error(INVALID_PACKAGE); }
    const raw = item[0];
    offset = chunks.lastIndex;
    item = chunks.exec(source);
    if (raw.startsWith('<?') || raw.startsWith('<!--')) { continue; }
    if (!raw.startsWith('<') || raw.startsWith('<![CDATA[')) {
      const value = raw.startsWith('<') ? raw.slice(9, -3) : xmlValue(raw);
      if (stack.length) { event('', '', false, value); }
      else if (value.trim()) { throw new Error(INVALID_PACKAGE); }
      continue;
    }
    if (raw.length > 65536) { throw new Error(INVALID_PACKAGE); }
    const end = raw.startsWith('</');
    const name = raw.slice(end ? 2 : 1).split(/[\s/>]/, 1)[0];
    const local = name.slice(name.lastIndexOf(':') + 1);
    if (end) {
      if (stack.pop() !== name) { throw new Error(INVALID_PACKAGE); }
      event(local, '', true, '');
    } else {
      if (!stack.length) { roots++; }
      if (stack.length >= 100) { throw new Error(INVALID_PACKAGE); }
      event(local, raw.slice(1 + name.length, -1), false, '');
      if (raw.endsWith('/>')) { event(local, '', true, ''); }
      else { stack.push(name); }
    }
  }
  if (offset !== source.length || stack.length || (source && roots !== 1)) { throw new Error(INVALID_PACKAGE); }
}

export async function relationships(pkg: OfficePackage, path: string, optional: boolean = false): Promise<Map<string, string>> {
  const dir = path.slice(0, path.lastIndexOf('/') + 1);
  const rels = await pkg.xml(dir + '_rels/' + path.slice(dir.length) + '.rels', optional);
  const result = new Map<string, string>();
  partEvents(rels, (tag: string, attrs: string, end: boolean) => {
    if (end || tag !== 'Relationship' || partAttribute(attrs, 'TargetMode').toLowerCase() === 'external') { return; }
    const target = partAttribute(attrs, 'Target');
    if (!target || /[\\:#?%]/.test(target)) { return; }
    const base = target.startsWith('/') ? '' : dir;
    const segments: string[] = [];
    for (const bit of (base + target).split('/')) {
      if (bit === '..') {
        if (!segments.length) { throw new Error(INVALID_PACKAGE); }
        segments.pop();
      } else if (bit && bit !== '.') { segments.push(bit); }
    }
    const id = partAttribute(attrs, 'Id');
    if (!id || result.has(id)) { throw new Error(INVALID_PACKAGE); }
    result.set(id, segments.join('/'));
  });
  return result;
}

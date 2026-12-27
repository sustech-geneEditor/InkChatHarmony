import { util } from '@kit.ArkTS';
import { FileMeta, FilePage, FileResult, TEXT_BLOCK } from './FileTypes';

export function fileSecret(text: string): boolean {
  return /-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----|(?:api[_ -]?key|api[_ -]?secret|access[_ -]?token|password|密钥|密码|口令)["']?\s*[:=：]\s*["']?[a-zA-Z0-9_./+=~-]{8,}|\bsk-[a-zA-Z0-9_-]{16,}|\bBearer\s+[a-z0-9._~-]{12,}/i.test(text);
}

// Keep only an overlap, not a second complete copy of a decoded book. Inspect the
// raw bytes too when a credential has a plain ASCII representation (e.g. metadata).
export function containsCredential(file: FileResult, key: string): boolean {
  if (!key || file.meta.name.includes(key) || fileSecret(file.meta.name) ||
    file.meta.outline?.some((s: string): boolean => s.includes(key) || fileSecret(s))) { return true; }
  let tail = '';
  for (const page of file.pages) {
    const window = tail + page.text;
    if (window.includes(key)) { return true; }
    tail = key.length > 1 ? window.slice(1 - key.length) : '';
  }
  if (key.length < 8 || !/^[\x20-\x7e]+$/.test(key)) { return false; }
  const bytes = file.bytes;
  const end = bytes.length - key.length;
  for (let at = bytes.indexOf(key.charCodeAt(0)); at >= 0 && at <= end; at = bytes.indexOf(key.charCodeAt(0), at + 1)) {
    if (bytes[at + key.length - 1] !== key.charCodeAt(key.length - 1)) { continue; }
    let i = 1;
    while (i < key.length && bytes[at + i] === key.charCodeAt(i)) { i++; }
    if (i === key.length) { return true; }
  }
  return false;
}

export function decodeFile(bytes: Uint8Array, meta: FileMeta): string {
  const utf16 = bytes[0] === 255 && bytes[1] === 254 ? 'utf-16le' :
    (bytes[0] === 254 && bytes[1] === 255 ? 'utf-16be' : '');
  if (!utf16 && bytes.indexOf(0) !== -1) { throw new Error('无法将二进制文件作为文本打开。'); }
  const options: util.TextDecoderOptions = { fatal: true, ignoreBOM: false };
  let content: string = '';
  try {
    meta.encoding = utf16 || 'utf-8';
    content = util.TextDecoder.create(meta.encoding, options).decodeToString(bytes);
  } catch {
    if (utf16) { throw new Error('文件编码损坏。'); }
    try {
      meta.encoding = 'gb18030';
      content = util.TextDecoder.create(meta.encoding, options).decodeToString(bytes);
    } catch {
      throw new Error('无法识别文件编码，请保存为 UTF-8 后再试。');
    }
  }
  if (!content || /[\x00-\x08\x0e-\x1a\x1c-\x1f]/.test(content)) {
    throw new Error('该文件没有可读取的纯文本。');
  }
  if (fileSecret(content)) { throw new Error('文件中可能包含凭据，请先移除敏感信息。'); }
  return content.replace(/^\ufeff/, '').replace(/\r\n?/g, '\n');
}

// A long single line may span multiple blocks. Reassemble it without inventing line breaks.
export function textPages(text: string, meta: FileMeta): FilePage[] {
  const pages: FilePage[] = [];
  let line = 1;
  for (let start = 0; start < text.length;) {
    let end = Math.min(start + TEXT_BLOCK, text.length);
    if (end < text.length) {
      const newline = text.lastIndexOf('\n', end - 1);
      if (newline > start + TEXT_BLOCK / 2) { end = newline + 1; }
      if (/[\uD800-\uDBFF]/.test(text.charAt(end - 1))) { end--; }
    }
    const page = new FilePage();
    page.page = pages.length + 1;
    page.first = line;
    page.text = text.slice(start, end);
    line += page.text.split('\n').length - 1;
    page.last = line - (end < text.length && page.text.endsWith('\n') ? 1 : 0);
    pages.push(page);
    start = end;
  }
  meta.pages = pages.length;
  meta.lines = line;
  return pages;
}

export function lineText(p: FilePage, first: number, last: number, numbers: boolean = true): string {
  if (p.first > last || p.last < first) { return ''; }
  const lines = p.text.split('\n');
  const result: string[] = [];
  for (let i = Math.max(0, first - p.first); i <= Math.min(p.last, last) - p.first && i < lines.length; i++) {
    result.push((numbers ? (p.first + i) + ' | ' : '') + lines[i]);
  }
  return result.join('\n');
}

export function fileKeywords(input: string): string[] {
  const clean = input.toLowerCase().replace(/(?:帮我|这个|文件|附件|里面|如何|分析|总结|解释|关于|请问|什么|一下|有哪些|怎么|内容|指出|查看|的|了|和|是|在)/g, ' ');
  const words = clean.match(/[a-z0-9_.$+-]{2,}|[\u3400-\u9fff]{2,}/g) ?? [];
  const result: Set<string> = new Set<string>();
  for (const word of words) {
    if (result.size >= 32) { break; }
    result.add(word.slice(0, 80));
    if (/[\u3400-\u9fff]/.test(word) && word.length >= 3) {
      for (let i = 0; i < Math.min(12, word.length - 1); i++) {
        result.add(word.slice(i, i + 2));
      }
    }
  }
  return Array.from(result).slice(0, 32);
}

export function matchScore(text: string, words: string[]): number {
  const lower = text.toLowerCase();
  let score = 0;
  for (const word of words) {
    if (lower.includes(word)) { score += Math.min(word.length, 20); }
  }
  return score;
}

export function explicitPage(question: string, pdf: boolean): number {
  const match = question.match(pdf ? /(?:第\s*([1-9]\d{0,5})\s*页|\b(?:page|p\.?)\s*([1-9]\d{0,5})\b)/i :
    /(?:第\s*([1-9]\d{0,6})\s*行|\bline\s*([1-9]\d{0,6})\b)/i);
  if (match) { return Number(match[1] || match[2]); }
  const han = question.match(/第\s*([零〇一二两三四五六七八九十百千]{1,9})\s*([页行])/);
  if (!han || (han[2] === '页') !== pdf) { return 0; }
  let sum = 0;
  let part = 0;
  for (const c of han[1].replace(/两/g, '二').replace(/〇/g, '零')) {
    const digit = '零一二三四五六七八九'.indexOf(c);
    if (digit >= 0) { part = part * 10 + digit; }
    else {
      sum += Math.max(1, part) * (c === '千' ? 1000 : (c === '百' ? 100 : 10));
      part = 0;
    }
  }
  return sum + part;
}

export class PageSpan {
  first: number;
  last: number;
  constructor(first: number, last: number) {
    this.first = first;
    this.last = last;
  }
}

// Parse page ranges separately from bare numbers, figure numbers and cell addresses.
// Keep intervals compact even for very long books.
export function requestedPages(question: string): PageSpan[] {
  const result: PageSpan[] = [];
  const zh = /第\s*[零〇一二两三四五六七八九十百千\d]{1,9}(?:\s*页?\s*(?:至|到|[-–—~～、，,和与])\s*第?\s*[零〇一二两三四五六七八九十百千\d]{1,9})*\s*页/g;
  const en = /\b(?:pages?\s*|pp?(?:\.\s*|\s+))\d{1,6}(?:\s*(?:to|[-–—~,])\s*\d{1,6})*\b/gi;
  // “看一下12页” and “12–14页” refer to positions. Keep counts such as
  // “共26页”, “前3页” and cell references out of the page selector.
  const normalized = question.replace(/(^|[\s，。！？、,:：?]|一下|看看|翻到|打开|看|读|讲讲|解释|还有|查|从|在|的|pptx?|pdf)([1-9]\d{0,5}|[一二两三四五六七八九十百千][零〇一二两三四五六七八九十百千]{0,8})(?=\s*(?:(?:至|到|[-–—~～、，,和与])\s*第?\s*[零〇一二两三四五六七八九十百千\d]{1,9}\s*)*页)/gi, '$1第$2');
  const matches: string[] = normalized.match(zh) ?? [];
  for (const part of question.match(en) ?? []) { matches.push(part); }
  for (const match of matches) {
    const expression = match.replace(/\b(?:pages?|pp?\.?)\s*/i, '').replace(/[第页\s]/g, '');
    for (const part of expression.split(/[、，,和与]/)) {
      const bounds = part.split(/至|到|[-–—~～]|to/i);
      const first = explicitPage('第' + bounds[0] + '页', true);
      const last = bounds.length > 1 ? explicitPage('第' + bounds[1] + '页', true) : first;
      if (bounds.length > 2 || last < first || first < 1 || last > 10000 || result.length >= 32) {
        return [new PageSpan(0, 0)];
      }
      result.push(new PageSpan(first, last));
    }
  }
  return result;
}

export function wantsPageImage(question: string): boolean {
  return /图表|插图|曲线|图\s*\d|表格|版式|手写|公式|电路|示意图|截图|流程图|扫描|图片|排版|figure|diagram|equation|chart|plot|layout/i.test(question);
}

export function pictureSlices(width: number, height: number): number {
  const aspect = Math.max(width, height) / Math.max(1, Math.min(width, height));
  return aspect > 3 ? Math.min(8, Math.ceil(aspect / 2.25)) : 1;
}

export function rotatedPhoto(orientation: string): number {
  const o = orientation.toLowerCase().trim().replace(/[_-]/g, ' ');
  if (/^[1-8]$/.test(o)) { return Number(o); }
  if (o.includes('top right') || o.includes('mirror horizontal') && !o.includes('rotate')) { return 2; }
  if (o.includes('bottom right') || o.includes('180')) { return 3; }
  if (o.includes('bottom left') || o.includes('mirror vertical')) { return 4; }
  if (o.includes('left top') || o.includes('mirror') && o.includes('270')) { return 5; }
  if (o.includes('right bottom') || o.includes('mirror') && o.includes('90')) { return 7; }
  if (o.includes('left bottom') || o.includes('270')) { return 8; }
  if (o.includes('right top') || o.includes('90')) { return 6; }
  return 1;
}

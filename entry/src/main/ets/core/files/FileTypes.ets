import { util } from '@kit.ArkTS';

export const FILE_BLOCK: number = 256 * 1024;
export const MESSAGE_LIMIT: number = 100 * 1024 * 1024;
export const MAX_FILES: number = 10;
export const MAX_DOCS: number = 4;
export const MAX_PAGES: number = 10000;
export const TEXT_BLOCK: number = 10000;
export const FILE_AUTO_PROMPT: string = '请分析我这次发送的附件，概述内容，说明重要细节和需要留意的问题。';

export class FileRef {
  id: string = '';
  detail: boolean = false;
  ocr: boolean = false;
  focus: number = 0;
  pagesOnly: boolean = false;
  constructor(id: string = '', detail: boolean = false, ocr: boolean = false) {
    this.id = id;
    this.detail = detail;
    this.ocr = ocr;
  }
}

// The UI and job journal hold only handles. No paths, passwords, file bytes or data URLs.
export class SheetInfo {
  name: string = '';
  first: number = 1;
  last: number = 0;
  columns: number = 0;
  rows: number = 0;
  start: number = 1;
  end: number = 0;
}

export class FileMeta {
  id: string = util.generateRandomUUID(true);
  kind: string = '';
  name: string = '';
  size: number = 0;
  pages: number = 1;
  lines: number = 0;
  width: number = 0;
  height: number = 0;
  encoding: string = '';
  protectedPdf: boolean = false;
  encrypted?: boolean;
  outline?: string[];
  previewIssue?: string;
  warning?: string;
  sheets?: SheetInfo[];
}

export class FileCard {
  status: string = 'ready';
  error: string = '';
  nativePdf: boolean = false;
  meta: FileMeta;
  ref: FileRef;
  constructor(meta: FileMeta, ref: FileRef) {
    this.meta = meta;
    this.ref = ref;
  }
}

export class FilePage {
  page: number = 1;
  first: number = 1;
  last: number = 1;
  text: string = '';
  source: string = 'text';
}

export class FilePoint {
  id: string = '';
  page: number = 0;
  first: number = 0;
  last: number = 0;
  region: string = '';
  label: string = '';
}

export class FileCitation extends FilePoint {
  start: number = 0;
  end: number = 0;
}

// Ephemeral wire parts. Never serialize these fields in a turn, queue, or reading job.
export interface NativeDocument {
  filename: string;
  file_data: string;
}

export class FilePacket {
  pdfs: NativeDocument[] = [];
  text: string = '';
  images: string[] = [];
}

export class FileResult {
  meta: FileMeta = new FileMeta();
  bytes: Uint8Array = new Uint8Array(0);
  pages: FilePage[] = [];
  thumbnail: string = '';
}

export function fileTitle(kind: string): string {
  if (kind === 'pdf') { return 'PDF'; }
  if (kind === 'word') { return 'Word'; }
  if (kind === 'slides') { return 'PPT'; }
  if (kind === 'sheet') { return '表格'; }
  if (kind === 'image') { return '图片'; }
  return kind === 'code' ? '代码' : '文本';
}

export function fileSize(n: number): string {
  return n < 1024 ? n + ' B' : (n < 1048576 ? Math.ceil(n / 1024) + ' KB' : (n / 1048576).toFixed(1) + ' MB');
}

export function fileLabel(meta: FileMeta): string {
  if (meta.kind === 'word') { return 'Word · ' + meta.lines + ' 段 · ' + fileSize(meta.size); }
  if (meta.kind === 'slides') { return 'PPT · ' + meta.lines + ' 张 · ' + fileSize(meta.size); }
  if (meta.kind === 'sheet') { return (meta.sheets?.length ?? 0) + ' 个工作表 · ' + fileSize(meta.size); }
  const extra = meta.kind === 'pdf' ? meta.pages + ' 页' :
    (meta.kind === 'image' ? meta.width + ' × ' + meta.height : meta.lines + ' 行');
  return fileTitle(meta.kind) + ' · ' + extra + ' · ' + fileSize(meta.size);
}

export function fileName(input: string): string {
  const name = input.split(/[\\/]/).pop() ?? '';
  return name.replace(/[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, '')
    .trim().slice(-128).replace(/^[\uDC00-\uDFFF]/, '');
}

export function fileKind(name: string): string {
  const lower = name.toLowerCase();
  if (/\.(?:jpe?g|png|webp|heif|heic|bmp|gif)$/.test(lower)) { return 'image'; }
  if (lower.endsWith('.docx')) { return 'word'; }
  if (lower.endsWith('.pptx')) { return 'slides'; }
  if (/\.(xlsx|csv|tsv)$/.test(lower)) { return 'sheet'; }
  if (lower.endsWith('.pdf')) { return 'pdf'; }
  if (/\.(?:txt|text|md|markdown|rst|log|tex|srt|vtt|adoc)$/.test(lower)) { return 'text'; }
  if (/^(?:dockerfile|makefile|cmakelists\.txt)$/.test(lower) ||
    /\.(?:js|mjs|cjs|jsx|ts|tsx|ets|py|pyw|ipynb|java|kt|kts|swift|go|rs|c|cc|cpp|h|hpp|cs|m|mm|cu|cuh|php|rb|pl|r|lua|dart|scala|v|vh|sv|svh|vhd|vhdl|asm|s|sh|ps1|bat|cmd|sql|css|scss|html?|xml|vue|json5?|yaml|yml|toml|ini|gradle|diff|patch)$/.test(lower)) {
    return 'code';
  }
  return '';
}

export function fileLimit(kind: string): number {
  return (kind === 'pdf' ? 50 : (kind === 'text' || kind === 'code' ? 5 : 20)) * 1048576;
}

export function validateFile(meta: FileMeta): void {
  if (!meta.name || !['pdf', 'image', 'text', 'code', 'word', 'sheet', 'slides'].includes(meta.kind)) {
    throw new Error('支持图片、PDF、Office 新版、表格、文本和代码。');
  }
  if (!Number.isSafeInteger(meta.size) || meta.size <= 0) { throw new Error('文件为空或无法读取。'); }
  const cap = /\.(csv|tsv)$/i.test(meta.name) ? 5 * 1048576 : fileLimit(meta.kind);
  if (meta.size > cap) {
    throw new Error('单个' + fileTitle(meta.kind) + '文件最多 ' + fileSize(cap) + '。');
  }
}

export function checkFiles(files: FileMeta[]): void {
  if (files.length > MAX_FILES) { throw new Error('每条消息最多添加 10 个附件。'); }
  let documents = 0;
  let bytes = 0;
  const ids: Set<string> = new Set<string>();
  for (const file of files) {
    validateFile(file);
    if (!file.id || ids.has(file.id)) { throw new Error('该附件已添加。'); }
    ids.add(file.id);
    if (file.kind !== 'image') { documents++; }
    bytes += file.size;
  }
  if (documents > MAX_DOCS) { throw new Error('每条消息最多添加 4 个文档。'); }
  if (bytes > MESSAGE_LIMIT) { throw new Error('每条消息的附件总计最多 100 MB。'); }
}

export function cloneRefs(files: FileRef[]): FileRef[] {
  return files.map((r: FileRef): FileRef => {
    const copy = new FileRef(r.id, r.detail === true, r.ocr === true);
    copy.focus = Number.isSafeInteger(r.focus) && r.focus > 0 ? r.focus : 0;
    copy.pagesOnly = r.pagesOnly === true;
    return copy;
  });
}

export function messageTitle(text: string, files?: FileRef[]): string {
  return text.trim().replace(/\s+/g, ' ').slice(0, 32) || (files?.length ? '附件分析 · ' + files.length + ' 个附件' : '等待发送');
}

export function isDocument(kind: string): boolean {
  return ['pdf', 'text', 'code', 'word', 'slides', 'sheet'].includes(kind);
}

export function fileStage(files: FileCard[]): string {
  if (files.length > 1) { return 'files'; }
  const kind = files[0]?.meta.kind;
  return kind === 'image' ? 'photo' : (kind === 'code' ? 'code' : (kind === 'sheet' ? 'table' : 'document'));
}

// Return bounded, user-facing errors only. Never surface native errors containing file paths.
export function fileIssue(error: Error, fallback: string = '无法处理附件，请重新选择后再试。'): string {
  const message = error?.message ?? '';
  return /^[\u4e00-\u9fff]/.test(message) && message.length <= 96 && !/[\\/:]/.test(message) ?
    message : fallback;
}

export class TextData {
  encoding: string = '';
  lines: number = 0;
  pages: FilePage[] = [];
  error: string = '';
}

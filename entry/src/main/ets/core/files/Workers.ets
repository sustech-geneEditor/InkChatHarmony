import { parseOffice, OfficeContent } from './OfficeReader';
import { taskpool } from '@kit.ArkTS';
import { PdfData, PictureData, processPdf, processPicture } from './MediaCodec';
import { decodeFile, textPages } from './FileText';
import { FileResult, FileMeta, TextData, fileIssue } from './FileTypes';

@Concurrent
async function decodePdf(path: string, pass: string, start: number, count: number, mode: string): Promise<PdfData> {
  // Resolve here so the concurrent function returns plain data, never a native promise.
  return await processPdf(path, pass, start, count, mode);
}

@Concurrent
function decodeText(bytes: ArrayBuffer): TextData {
  const data = new TextData();
  try {
    const meta = new FileMeta();
    data.pages = textPages(decodeFile(new Uint8Array(bytes), meta), meta);
    data.lines = meta.lines;
    data.encoding = meta.encoding;
  } catch (error) {
    data.error = (error as Error).message;
  }
  return data;
}

@Concurrent
async function decodeOffice(input: ArrayBuffer, name: string, kind: string): Promise<OfficeContent> {
  return await parseOffice(new Uint8Array(input), name, kind);
}

export async function inspectOffice(file: FileResult): Promise<void> {
  const meta = file.meta;
  let result: OfficeContent;
  try {
    result = await taskpool.execute(decodeOffice, new Uint8Array(file.bytes).buffer, meta.name, meta.kind) as OfficeContent;
    if (!result || !Array.isArray(result.pages)) { throw new Error('worker'); }
  } catch {
    // Use the original bytes when a secondary runtime cannot load a native kit.
    result = await parseOffice(file.bytes, meta.name, meta.kind);
  }
  if (result.issue) { throw new Error(result.issue); }
  file.pages = result.pages;
  meta.sheets = result.sheets;
  meta.lines = result.lines;
  meta.pages = file.pages.length;
  meta.encoding = result.encoding;
  meta.warning = result.warning;
}

export class FileWorkers {
  private pdfWorkerAvailable: boolean = true;
  private decoding: boolean = false;
  private waiting: Array<() => void> = [];

  // Native image buffers are much larger than the compressed attachment. Across
  // all chats and previews one reader owns one slot for rasterisation / OCR.
  private acquire(): Promise<void> {
    if (!this.decoding) { this.decoding = true; return Promise.resolve(); }
    return new Promise<void>((resolve: () => void) => { this.waiting.push(resolve); });
  }

  private release(): void {
    const next = this.waiting.shift();
    if (next) { next(); } else { this.decoding = false; }
  }

  async photo(bytes: Uint8Array, mode: string, area: string = 'full'): Promise<PictureData> {
    // ImageKit, OCR and Base64 already run asynchronously. Keep the original buffer
    // with the draft instead of transferring it to a second ArkTS runtime.
    const full = bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength;
    const buffer = (full ? bytes.buffer : bytes.slice().buffer) as ArrayBuffer;
    await this.acquire();
    try {
      return await processPicture(buffer, mode, area);
    } catch (error) {
      throw new Error(fileIssue(error as Error, '无法解码这张图片，请换一张图片或导出为 PNG、JPEG 再试。'));
    } finally { this.release(); }
  }

  private async pdfData(path: string, password: string, start: number, count: number, action: string): Promise<PdfData> {
    if (this.pdfWorkerAvailable) {
      try {
        const data = await taskpool.execute(decodePdf, path, password, start, count, action) as PdfData;
        if (data && typeof data.issue === 'string' && Array.isArray(data.pages)) { return data; }
      } catch {
        // Some devices cannot load PDFKit in a TaskPool VM. Retry only this local
        // operation. Parse errors (including passwords) are normal results above.
      }
      this.pdfWorkerAvailable = false;
    }
    return processPdf(path, password, start, count, action, true);
  }

  async pdf(path: string, password: string, start: number, count: number, action: string): Promise<PdfData> {
    let result: PdfData;
    const raster = action !== 'index' && action !== 'inspect';
    if (raster) { await this.acquire(); }
    try {
      result = await this.pdfData(path, password, start, count, action);
    } catch {
      throw new Error(action === 'inspect' ? '本机打开 PDF 失败，请重新选择文件。' :
        '本机读取 PDF 第 ' + start + ' 页失败，请尝试其他页。');
    } finally { if (raster) { this.release(); } }
    if (result.issue) { throw new Error(result.issue); }
    return result;
  }

  async text(bytes: Uint8Array): Promise<TextData> {
    let result: TextData;
    try {
      result = await taskpool.execute(decodeText, new Uint8Array(bytes).buffer) as TextData;
      if (!result || !Array.isArray(result.pages) || typeof result.error !== 'string') { throw new Error('worker'); }
    } catch {
      // The worker may already have taken ownership of the copy. Keep the original intact.
      result = decodeText(new Uint8Array(bytes).buffer as ArrayBuffer);
    }
    if (result.error) { throw new Error(result.error); }
    return result;
  }
}

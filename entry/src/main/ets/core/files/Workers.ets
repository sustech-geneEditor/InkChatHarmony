import { taskpool } from '@kit.ArkTS';
import { PdfData, PictureData, processPdf, processPicture } from './MediaCodec';
import { decodeFile, textPages } from './FileText';
import { FileMeta, TextData, fileIssue } from './FileTypes';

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

export class FileWorkers {
  private pdfWorkerAvailable: boolean = true;

  async photo(bytes: Uint8Array, mode: string, area: string = 'full'): Promise<PictureData> {
    // ImageKit, OCR and Base64 already run asynchronously. Keep the original buffer
    // with the draft instead of transferring it to a second ArkTS runtime.
    const full = bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength;
    const buffer = (full ? bytes.buffer : bytes.slice().buffer) as ArrayBuffer;
    try {
      return await processPicture(buffer, mode, area);
    } catch (error) {
      throw new Error(fileIssue(error as Error, '无法解码这张图片，请换一张图片或导出为 PNG、JPEG 再试。'));
    }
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
    try {
      result = await this.pdfData(path, password, start, count, action);
    } catch {
      throw new Error(action === 'inspect' ? '本机打开 PDF 失败，请重新选择文件。' :
        '本机读取 PDF 第 ' + start + ' 页失败，请尝试其他页。');
    }
    if (result.issue) { throw new Error(result.issue); }
    return result;
  }

  async text(bytes: Uint8Array): Promise<TextData> {
    let result: TextData;
    try {
      result = await taskpool.execute(decodeText, bytes.slice().buffer) as TextData;
    } catch {
      // The worker may already have taken ownership of the copy. Keep the original intact.
      result = decodeText(bytes.slice().buffer as ArrayBuffer);
    }
    if (result.error) { throw new Error(result.error); }
    return result;
  }
}

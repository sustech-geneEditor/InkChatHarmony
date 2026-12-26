import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { pdfService } from '@kit.PDFKit';
import { FilePage, MAX_PAGES } from './FileTypes';
import { rotatedPhoto, pictureSlices, fileSecret } from './FileText';

export class PictureData {
  width: number = 0;
  height: number = 0;
  images: string[] = [];
  ocr: string = '';
  previewFailed: boolean = false;
}

export class PdfData {
  count: number = 0;
  encrypted: boolean = false;
  outline: string[] = [];
  pages: FilePage[] = [];
  picture: string = '';
  issue: string = '';
}

export async function packImage(pixels: image.PixelMap, quality: number): Promise<ArrayBuffer> {
  try {
    const packer = image.createImagePacker();
    try {
      const options: image.PackingOption = { format: 'image/jpeg', quality: quality, needsPackProperties: false };
      // packToData is API 13+. API 12 still supports packing the same metadata-free JPEG.
      if (deviceInfo.sdkApiVersion < 13) { return await packer.packing(pixels, options); }
      return await packer.packToData(pixels, options);
    } finally {
      await packer.release();
    }
  } catch {
    throw new Error('本机图片转换失败，请尝试其他图片。');
  }
}

async function imageUrl(pixels: image.PixelMap, detail: boolean): Promise<string> {
  const jpeg = await packImage(pixels, detail ? 91 : 83);
  const encoded = await new util.Base64Helper().encodeToString(new Uint8Array(jpeg));
  return 'data:image/jpeg;base64,' + encoded;
}

async function localOcr(pixels: image.PixelMap): Promise<string> {
  if (!canIUse('SystemCapability.AI.OCR.TextRecognition')) { return ''; }
  try {
    const result = await textRecognition.recognizeText({ pixelMap: pixels });
    return result.value.trim().slice(0, 60000);
  } catch {
    return '';
  }
}

async function correctOrientation(pixels: image.PixelMap, orientation: number): Promise<void> {
  if (orientation === 2 || orientation === 5 || orientation === 7) { await pixels.flip(true, false); }
  if (orientation === 4) { await pixels.flip(false, true); }
  if (orientation === 3) { await pixels.rotate(180); }
  if (orientation === 5 || orientation === 8) { await pixels.rotate(270); }
  if (orientation === 6 || orientation === 7) { await pixels.rotate(90); }
}

async function cropImage(pixels: image.PixelMap, area: string, part: number, total: number): Promise<void> {
  if (area === 'full' && total === 1) { return; }
  const size = (await pixels.getImageInfo()).size;
  let x = 0;
  let y = 0;
  let w = size.width;
  let h = size.height;
  if (total > 1) {
    // Small overlap keeps lines that cross a slice boundary readable.
    const extent = Math.max(w, h);
    const start = Math.max(0, Math.floor(extent * (part - 0.035) / total));
    const end = Math.min(extent, Math.ceil(extent * (part + 1.035) / total));
    if (h >= w) { y = start; h = end - start; } else { x = start; w = end - start; }
  } else {
    if (area.includes('left') || area.includes('right') || area === 'center') {
      w = Math.ceil(size.width * 0.6);
      x = area === 'center' ? Math.floor((size.width - w) / 2) : (area.includes('right') ? size.width - w : 0);
    }
    if (area.includes('top') || area.includes('bottom') || area === 'center') {
      h = Math.ceil(size.height * 0.6);
      y = area === 'center' ? Math.floor((size.height - h) / 2) : (area.includes('bottom') ? size.height - h : 0);
    }
  }
  await pixels.crop({ x: x, y: y, size: { width: w, height: h } });
}

export async function processPicture(buffer: ArrayBuffer, mode: string, area: string): Promise<PictureData> {
  const source = image.createImageSource(buffer);
  if (!source) { throw new Error('无法识别图片格式，请重新选择原图。'); }
  const data = new PictureData();
  try {
    const size = (await source.getImageInfo()).size;
    if (size.width <= 0 || size.height <= 0 || size.width * size.height > 120000000) {
      throw new Error('图片像素过多或尺寸异常。');
    }
    let angle = 1;
    try { angle = rotatedPhoto(await source.getImageProperty(image.PropertyKey.ORIENTATION)); } catch {}
    data.width = angle >= 5 ? size.height : size.width;
    data.height = angle >= 5 ? size.width : size.height;
    const tile = /^tile_[1-8]$/.test(area) ? Number(area.slice(5)) : 0;
    const split = tile || (area === 'full' && !['thumb', 'preview', 'overview'].includes(mode)) ?
      pictureSlices(size.width, size.height) : 1;
    if (tile && (tile > split || split === 1)) { throw new Error('长图分段超出范围。'); }
    const edge = mode === 'thumb' ? 160 : (mode === 'detail' || mode === 'preview' ? 2560 : 1600);
    const overview = split > 1 && !tile && mode !== 'ocr';
    let encoded = 0;
    const scale = Math.min(1, (overview ? 2560 : edge) * split / Math.max(size.width, size.height),
      Math.sqrt(8000000 / (size.width * size.height)), 12000 / Math.max(size.width, size.height));
    const begin = tile ? tile - 1 : (overview ? -1 : 0);
    for (let part = begin; part < (tile || split); part++) {
      const ratio = part < 0 ? Math.min(1, 1600 / Math.max(size.width, size.height)) : scale;
      const desired: image.Size = { width: Math.max(1, Math.round(size.width * ratio)),
        height: Math.max(1, Math.round(size.height * ratio)) };
      let pixels: image.PixelMap;
      try {
        pixels = await source.createPixelMap({ editable: true, desiredPixelFormat: image.PixelMapFormat.RGBA_8888, desiredSize: desired });
      } catch {
        // Some HEIF decoders only offer the native format. Keep the same bounded target size.
        pixels = await source.createPixelMap({ editable: true, desiredSize: desired });
      }
      try {
        await correctOrientation(pixels, angle);
        if (part >= 0) { await cropImage(pixels, area, part, split); }
        if (mode === 'ocr') {
          const text = await localOcr(pixels);
          if (text) { data.ocr += (data.ocr ? '\n' : '') + text; }
        } else {
          try {
            const url = await imageUrl(pixels, mode === 'detail' || mode === 'preview' || (overview && part >= 0));
            encoded += url.length;
            if (encoded > 20 * 1024 * 1024) { throw new Error('图片编码后过大，请先裁剪或选择仅文字。'); }
            data.images.push(url);
          } catch (error) {
            if (mode !== 'thumb') { throw error as Error; }
            // Pixel decoding succeeded. A missing thumbnail must not discard the original.
            data.previewFailed = true;
          }
        }
      } finally {
        await pixels.release();
      }
    }
    return data;
  } finally {
    await source.release();
  }
}

function renderPdf(page: pdfService.PdfPage, edge: number): image.PixelMap {
  const width = page.getWidth();
  const height = page.getHeight();
  if (!(width > 0 && height > 0 && width <= 100000 && height <= 100000)) { throw new Error('页尺寸异常。'); }
  const matrix = new pdfService.PdfMatrix();
  const scale = edge / Math.max(width, height);
  matrix.x = 0;
  matrix.y = 0;
  matrix.width = Math.max(1, Math.round(width * scale));
  matrix.height = Math.max(1, Math.round(height * scale));
  matrix.rotate = 0;
  try {
    return page.getAreaPixelMap(matrix, matrix.width, matrix.height, false, true);
  } catch {
    // A few PDFKit versions cannot rasterize a custom rectangle. Keep the fallback bounded.
    try { return page.getCustomPagePixelMap(matrix, false, true); }
    catch {
      if (width * height > 4000000 || width > 4096 || height > 4096) { throw new Error('无法生成此页图像。'); }
      return page.getPagePixelMap();
    }
  }
}

function describePdf(doc: pdfService.PdfDocument, result: PdfData): void {
  try {
    const roots = doc.getRootBookmarks();
    const queue = roots.slice(0, 48);
    for (let i = 0; i < queue.length && i < 48; i++) {
      const mark = queue[i];
      try {
        const n = mark.getDestInfo().pageIndex + 1;
        const title = mark.getBookmarkInfo().title.replace(/[\x00-\x1f\x7f]/g, ' ').trim().slice(0, 90);
        if (Number.isInteger(n) && n > 0 && n <= result.count && title && !fileSecret(title)) {
          result.outline.push(n + ' · ' + title);
        }
      } catch {}
      try {
        if (queue.length < 48) { queue.push(...mark.getChildren().slice(0, 48 - queue.length)); }
      } catch {}
    }
  } catch {}
}

function pageObjects(page: pdfService.PdfPage, hasText: boolean): string {
  try {
    const objects = page.getGraphicsObjects();
    if (!objects.length && !hasText && !page.getAnnotations().length) { return 'blank'; }
    let paths = 0;
    for (const obj of objects) {
      if (obj.type === pdfService.GraphicsObjectType.OBJECT_IMAGE || obj.type === pdfService.GraphicsObjectType.OBJECT_FORM ||
        obj.type === pdfService.GraphicsObjectType.OBJECT_SHADING) { return 'visual'; }
      if (obj.type === pdfService.GraphicsObjectType.OBJECT_PATH && ++paths >= 8) { return 'visual'; }
    }
  } catch {}
  return 'text';
}

async function readPdfText(page: pdfService.PdfPage, number: number, recognize: boolean): Promise<FilePage> {
  const result = new FilePage();
  result.page = number;
  if (deviceInfo.sdkApiVersion >= 23) {
    try { result.text = page.getTextContent().trim(); } catch {}
  }
  const objects = pageObjects(page, !!result.text);
  if (objects === 'blank') { result.source = 'blank'; return result; }
  if (objects === 'visual' || /[∑∫∏√∂∇≤≥≈↔]|[a-zA-Z]\s*=\s*[a-zA-Z0-9(]/.test(result.text)) { result.source = 'visual'; }
  if (result.text.length > 100000) {
    result.text = result.text.slice(0, 100000);
    result.source = 'truncated';
  }
  if (!result.text || result.text.replace(/\s/g, '').length < 12 || result.text.includes('\ufffd')) {
    if (!recognize) {
      result.source = 'scan';
      return result;
    }
    try {
      const pixels = renderPdf(page, 1800);
      let jpeg: ArrayBuffer;
      try {
        // Release the native page before decoding its normalized image for OCR.
        jpeg = await packImage(pixels, 94);
      } finally { await pixels.release(); }
      const recognized = (await processPicture(jpeg, 'ocr', 'full')).ocr;
      if (recognized) {
        result.text = recognized;
        result.source = 'ocr';
      } else if (!result.text) {
        result.source = 'empty';
      }
    } catch {
      if (!result.text) { result.source = 'empty'; }
    }
  }
  return result;
}

export async function processPdf(path: string, password: string, start: number, count: number,
  action: string, cooperative: boolean = false): Promise<PdfData> {
  const result = new PdfData();
  if (!canIUse('SystemCapability.OfficeService.PDFService.Core')) {
    if (!cooperative) { throw new Error('PDFKit unavailable in worker'); }
    result.issue = '当前设备不支持本地 PDF 处理。';
    return result;
  }
  const doc = new pdfService.PdfDocument();
  try {
    const status = doc.loadDocument(path, password);
    if (status !== pdfService.ParseResult.PARSE_SUCCESS) {
      result.issue = status === pdfService.ParseResult.PARSE_ERROR_PASSWORD ? 'PDF_PASSWORD' : '无法打开 PDF，请检查文件是否完整。';
      return result;
    }
    result.count = doc.getPageCount();
    if (result.count < 1 || result.count > MAX_PAGES) {
      result.issue = '文档为空或超过 10000 页。';
      return result;
    }
    if (action === 'inspect') {
      try { result.encrypted = !!password || doc.isEncrypted(path); } catch { result.encrypted = !!password; }
      if (!result.encrypted) { describePdf(doc, result); }
      return result;
    }
    if (start < 1 || start > result.count || count < 1 || count > 32) {
      result.issue = '页码超出文档范围。';
      return result;
    }
    for (let i = start; i <= Math.min(start + count - 1, result.count); i++) {
      // PDFKit exposes synchronous page access. Let UI events run between pages on fallback.
      if (cooperative && i !== start) {
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 0); });
      }
      let page: pdfService.PdfPage | undefined;
      try {
        page = doc.getPage(i - 1);
        if (action === 'picture' || action === 'detail') {
          const pixels = renderPdf(page, action === 'detail' ? 2560 : 1600);
          try { result.picture = await imageUrl(pixels, true); } finally { await pixels.release(); }
          break;
        }
        result.pages.push(await readPdfText(page, i, action !== 'index'));
      } catch {
        if (action === 'picture' || action === 'detail') { throw new Error('本机无法渲染第 ' + i + ' 页。'); }
        const failed = new FilePage();
        failed.page = i;
        failed.source = 'failed';
        result.pages.push(failed);
      } finally {
        try { page?.release(); } catch {}
      }
    }
  } finally {
    try { doc.releaseDocument(); } catch {}
  }
  return result;
}

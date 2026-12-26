import { filePreview } from '@kit.PreviewKit';
import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { FileResult, fileKind, fileName, validateFile, fileIssue, fileLimit, FILE_BLOCK, MAX_FILES } from './FileTypes';
import { packImage } from './MediaCodec';
import { OfficePackage } from './OfficePackage';

export async function legacyPreview(context: common.UIAbilityContext, uri: string): Promise<boolean> {
  let display = '';
  try { display = new fileUri.FileUri(uri).name; } catch {}
  if (!/\.(doc|ppt|xls)$/i.test(display || uri.split(/[?#]/)[0])) { return false; }
  try {
    if (await filePreview.canPreview(context, uri)) {
      await filePreview.openPreview(context, { uri: uri, mimeType: '' });
      return true;
    }
  } catch {}
  throw new Error('此旧版文件不能分析，请转为新版 Office 文档或 PDF。');
}

export function scratchPath(dir: string, extension: string): string {
  return dir + '/inkchat-preview-' + util.generateRandomUUID(true) + extension;
}

export function clearScratch(dir: string): void {
  if (!dir) { return; }
  try {
    fs.listFileSync(dir).forEach((name: string) => {
      if (/^inkchat-preview-[a-f0-9-]{36}\.(pdf|jpg)$/i.test(name)) {
        try { fs.unlinkSync(dir + '/' + name); } catch {}
      }
    });
  } catch {}
}

export async function removeScratch(path: string): Promise<void> {
  try {
    await fs.unlink(path);
  } catch {
    // A fresh launch also sweeps only our own UUID-named copies.
    try { fs.unlinkSync(path); } catch {}
  }
}

export async function scratchPdf(dir: string, bytes: Uint8Array): Promise<string> {
  const path = scratchPath(dir, '.pdf');
  try {
    const handle = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      let offset = 0;
      while (offset < bytes.length) {
        const written = await fs.write(handle.fd, bytes.slice(offset, offset + 4 * FILE_BLOCK).buffer);
        if (written <= 0) { throw new Error('写入临时副本失败。'); }
        offset += written;
      }
    } finally {
      await fs.close(handle);
    }
    return path;
  } catch {
    await removeScratch(path);
    throw new Error('无法创建 PDF 临时副本，请检查可用空间。');
  }
}

export async function pickFiles(context: common.UIAbilityContext, photo: boolean, remaining: number): Promise<string[]> {
  if (remaining < 1) { throw new Error('本条消息的附件已满。'); }
  const cap = Math.min(MAX_FILES, remaining);
  try {
    if (photo) {
      const choice = new photoAccessHelper.PhotoSelectOptions();
      choice.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      choice.maxSelectNumber = cap;
      const picked = await new photoAccessHelper.PhotoViewPicker().select(choice);
      return picked.photoUris.slice(0, cap);
    }
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = cap;
    return (await new picker.DocumentViewPicker(context).select(options)).slice(0, cap);
  } catch (error) {
    if ((error as BusinessError).code === 13900042) { return []; }
    throw new Error(photo ? '暂时无法打开相册，请重试。' : '暂时无法打开文件选择器，请重试。');
  }
}

function selectedName(handle: fs.File, uri: string): string {
  let display = '';
  try { display = fileName(handle.name || ''); } catch {}
  if (fileKind(display)) { return display; }
  try {
    const fallback = fileName(decodeURIComponent(new fileUri.FileUri(uri).name));
    if (fileKind(fallback)) { return fallback; }
  } catch {}
  try {
    const fallback = fileName(decodeURIComponent(uri.split(/[?#]/)[0]));
    if (fileKind(fallback)) { return fallback; }
  } catch {}
  return display;
}

function contentSuffix(bytes: Uint8Array): string {
  const tag = String.fromCharCode(...bytes.slice(0, 32));
  if (tag.startsWith('%PDF-')) { return '.pdf'; }
  if (tag.startsWith('\x89PNG\r\n\x1a\n')) { return '.png'; }
  if (tag.startsWith('\xff\xd8\xff')) { return '.jpg'; }
  if (tag.startsWith('RIFF') && tag.slice(8, 12) === 'WEBP') { return '.webp'; }
  if (tag.startsWith('GIF87a') || tag.startsWith('GIF89a')) { return '.gif'; }
  if (tag.startsWith('BM') && bytes[6] === 0 && bytes[7] === 0) { return '.bmp'; }
  if (/^ftyp(?:heic|heix|hevc|hevx|mif1|msf1)/.test(tag.slice(4))) { return '.heif'; }
  return '';
}

// A picker grant lives just long enough to make an app-owned copy. Never store a grant or URI.
export async function fromSelection(uri: string, photo: boolean, live: () => boolean = (): boolean => true): Promise<FileResult> {
  const file = new FileResult();
  try {
    const handle = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const raw = selectedName(handle, uri);
      const meta = file.meta;
      let reported = 0;
      try { reported = (await fs.stat(handle.fd)).size; } catch {}
      // A cloud provider or a picker pipe may not know the length and may expose only a numeric name.
      if (reported > fileLimit('pdf')) { throw new Error('原件过大，请先缩小文件。'); }
      const first = new ArrayBuffer(reported > 0 ? Math.min(reported, FILE_BLOCK) : FILE_BLOCK);
      let read = await fs.read(handle.fd, first);
      if (read <= 0) { throw new Error('文件为空，请先下载到本机后重试。'); }
      // Some providers are short-reading pipes. Do not decide the type on a partial magic number.
      const target = Math.min(first.byteLength, 32);
      while (live() && read < target) {
        const next = new ArrayBuffer(target - read);
        const n = await fs.read(handle.fd, next);
        if (n <= 0) { break; }
        new Uint8Array(first).set(new Uint8Array(next, 0, n), read);
        read += n;
      }
      if (!live()) { throw new Error('已取消读取。'); }
      const head = new Uint8Array(first, 0, read);
      const suffix = contentSuffix(head);
      const anonymousOffice = !photo && !fileKind(raw) && !raw.includes('.') &&
        head[0] === 80 && head[1] === 75 && head[2] === 3 && head[3] === 4;
      if (photo && suffix === '.pdf') { throw new Error('所选内容不是图片，请用文件入口导入。'); }
      meta.name = photo && fileKind(raw) !== 'image' ? '相册图片' + (suffix || '.jpg') : raw;
      if (suffix && fileKind(meta.name) !== fileKind('f' + suffix)) {
        meta.name = fileName((raw.replace(/\.[^.]+$/, '') || '本机文件') + suffix);
      }
      meta.kind = fileKind(meta.name);
      meta.size = Math.max(reported, read);
      if (!anonymousOffice) { validateFile(meta); }
      else if (meta.size > fileLimit('word')) { throw new Error('单个 Office 文件最多 20 MiB。'); }
      const limit = /\.(csv|tsv)$/i.test(meta.name) ? 5 * 1048576 : fileLimit(meta.kind);
      const known = reported > 0;
      let bytes = new Uint8Array(known ? reported : Math.min(limit, FILE_BLOCK));
      bytes.set(head);
      let offset = read;
      while (live() && (!known || offset < reported)) {
        const buffer = new ArrayBuffer(Math.min(FILE_BLOCK * 4, (known ? reported : limit + 1) - offset));
        const n = await fs.read(handle.fd, buffer);
        if (n <= 0) { break; }
        if (offset + n > limit) { throw new Error('超过此类附件的大小限制。'); }
        if (offset + n > bytes.length) {
          const grown = new Uint8Array(Math.min(limit, Math.max(offset + n, bytes.length * 2)));
          grown.set(bytes);
          bytes = grown;
        }
        bytes.set(new Uint8Array(buffer, 0, n), offset);
        offset += n;
      }
      if (!live()) { throw new Error('已取消读取。'); }
      if (known && offset !== reported) { throw new Error('文件读取中断，请重新选择。'); }
      meta.size = offset;
      file.bytes = bytes.length === offset ? bytes : bytes.slice(0, offset);
      if (anonymousOffice) {
        meta.name = '本机文档' + new OfficePackage(file.bytes).extension();
        meta.kind = fileKind(meta.name);
        validateFile(meta);
      }
      return file;
    } finally {
      await fs.close(handle);
    }
  } catch (error) {
    if ((error as BusinessError).code) { throw new Error('文件暂时不可读，请重新选择或先下载到本机。'); }
    throw new Error(fileIssue(error as Error));
  }
}

// A one-shot native resource. The queue can show a card and release a cancelled grant
// without ever opening its file descriptor or encoding its pixels.
export class PhotoGrant {
  name: string;
  private read: (live: () => boolean) => Promise<FileResult>;
  private dispose: () => Promise<void>;
  private claimed: boolean = false;

  constructor(name: string, read: (live: () => boolean) => Promise<FileResult>, dispose: () => Promise<void>) {
    this.name = name;
    this.read = read;
    this.dispose = dispose;
  }

  async cancel(): Promise<void> {
    if (this.claimed) { return; }
    this.claimed = true;
    try { await this.dispose(); } catch {}
  }

  async take(live: () => boolean): Promise<FileResult> {
    if (this.claimed) { throw new Error('本次授权已失效，请重选。'); }
    this.claimed = true;
    try {
      const file = await this.read(live);
      file.meta.name = this.name;
      return file;
    } finally {
      try { await this.dispose(); } catch {}
    }
  }
}

export async function cameraPhoto(context: common.UIAbilityContext): Promise<PhotoGrant | undefined> {
  const path = scratchPath(context.cacheDir, '.jpg');
  let granted = false;
  try {
    const handle = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    await fs.close(handle);
    const result = await cameraPicker.pick(context, [cameraPicker.PickerMediaType.PHOTO], {
      cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: fileUri.getUriFromPath(path)
    });
    if (result.resultCode !== 0) { return undefined; }
    if (!result.resultUri) { throw new Error('未取得拍照结果。'); }
    granted = true;
    return new PhotoGrant('拍照.jpg', (live: () => boolean): Promise<FileResult> =>
      fromSelection(path, true, live), (): Promise<void> => removeScratch(path));
  } catch (error) {
    if ((error as BusinessError).code === 13900042) { return undefined; }
    throw new Error('暂时无法获取照片，可以改从相册选择。');
  } finally {
    if (!granted) { await removeScratch(path); }
  }
}

// Called only by PasteButton after the OS grants this click. Never read clipboard text or URIs.
export async function pastedPhoto(): Promise<PhotoGrant> {
  let data: pasteboard.PasteData;
  try {
    data = await pasteboard.getSystemPasteboard().getData();
  } catch {
    throw new Error('未取得本次粘贴授权，请再点一次粘贴或从相册选择。');
  }
  const pixels = data.getPrimaryPixelMap();
  if (!pixels) { throw new Error('请先复制一张图片或截图。'); }
  return new PhotoGrant('粘贴图片.jpg', async (live: () => boolean): Promise<FileResult> => {
    if (!live()) { throw new Error('已取消读取。'); }
    const file = new FileResult();
    file.meta.name = '粘贴图片.jpg';
    file.meta.kind = 'image';
    file.bytes = new Uint8Array(await packImage(pixels, 95));
    file.meta.size = file.bytes.length;
    validateFile(file.meta);
    return file;
  }, async (): Promise<void> => { await pixels.release(); });
}

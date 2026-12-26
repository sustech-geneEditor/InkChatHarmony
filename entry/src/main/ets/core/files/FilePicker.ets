import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { FileResult, fileKind, fileName, validateFile, fileIssue, FILE_BLOCK, MAX_FILES } from './FileTypes';
import { packImage } from './MediaCodec';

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

function selectedName(name: string, uri: string): string {
  const display = fileName(name || '');
  if (fileKind(display)) { return display; }
  try {
    const fallback = fileName(new fileUri.FileUri(uri).name);
    if (fileKind(fallback)) { return fallback; }
  } catch {}
  return display;
}

// A picker grant lives just long enough to make an app-owned copy. Never store a grant or URI.
export async function fromSelection(uri: string, photo: boolean): Promise<FileResult> {
  const file = new FileResult();
  try {
    const handle = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const raw = selectedName(handle.name, uri);
      file.meta.name = photo && fileKind(raw) !== 'image' ? '相册图片.jpg' : raw;
      file.meta.kind = fileKind(file.meta.name);
      file.meta.size = (await fs.stat(handle.fd)).size;
      validateFile(file.meta);
      file.bytes = new Uint8Array(file.meta.size);
      let offset = 0;
      while (offset < file.bytes.length) {
        const buffer = new ArrayBuffer(Math.min(FILE_BLOCK * 4, file.bytes.length - offset));
        const n = await fs.read(handle.fd, buffer);
        if (n <= 0) { throw new Error('文件读取中断，请重新选择。'); }
        file.bytes.set(new Uint8Array(buffer, 0, n), offset);
        offset += n;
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

export async function cameraPhoto(context: common.UIAbilityContext): Promise<FileResult | undefined> {
  const path = scratchPath(context.cacheDir, '.jpg');
  try {
    const handle = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    await fs.close(handle);
    const result = await cameraPicker.pick(context, [cameraPicker.PickerMediaType.PHOTO], {
      cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: fileUri.getUriFromPath(path)
    });
    if (result.resultCode !== 0 || !result.resultUri) { return undefined; }
    const file = await fromSelection(result.resultUri, true);
    file.meta.name = '拍照.jpg';
    return file;
  } catch (error) {
    if ((error as BusinessError).code === 13900042) { return undefined; }
    throw new Error('暂时无法获取照片，可以改从相册选择。');
  } finally {
    await removeScratch(path);
  }
}

// Called only by PasteButton after the OS grants this click. Never read clipboard text or URIs.
export async function pastedPhoto(): Promise<FileResult> {
  let data: pasteboard.PasteData;
  try {
    data = await pasteboard.getSystemPasteboard().getData();
  } catch {
    throw new Error('未取得本次粘贴授权，请再点一次粘贴或从相册选择。');
  }
  const pixels = data.getPrimaryPixelMap();
  if (!pixels) { throw new Error('请先复制一张图片或截图。'); }
  try {
    const file = new FileResult();
    file.meta.name = '粘贴图片.jpg';
    file.meta.kind = 'image';
    file.bytes = new Uint8Array(await packImage(pixels, 95));
    file.meta.size = file.bytes.length;
    validateFile(file.meta);
    return file;
  } finally {
    await pixels.release();
  }
}

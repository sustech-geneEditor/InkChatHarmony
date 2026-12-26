import { FileMeta, FilePoint, FilePage } from './FileTypes';
import { DocumentReader } from './DocumentReader';
import { regionLabel } from './FileEvidence';

export class PreviewLine {
  n: number;
  text: string;
  focus: boolean;

  constructor(n: number, text: string, focus: boolean) {
    this.n = n;
    this.text = text;
    this.focus = focus;
  }
}

export class FileView {
  image: string = '';
  caption: string = '';
  lines: PreviewLine[] = [];
  heading: string = '';
  focus: number = 0;
  number: number = 1;
  total: number = 1;
}

export function previewCount(meta: FileMeta): number {
  if (meta.kind === 'pdf') { return meta.pages; }
  return meta.kind === 'image' ? 1 : Math.max(1, Math.ceil(meta.lines / 100));
}

export function previewNumber(meta: FileMeta, point: FilePoint): number {
  const target = meta.kind === 'pdf' ? point.page : Math.ceil(point.first / 100);
  return Math.min(previewCount(meta), Math.max(1, target));
}

// Bounds are based on the fitted image, not the outer frame's letterbox.
export function previewOffset(value: number, viewport: number, content: number, zoom: number): number {
  if (![value, viewport, content, zoom].every((v: number): boolean => Number.isFinite(v)) ||
    viewport <= 0 || content <= 0 || zoom <= 1) { return 0; }
  const limit = Math.max(0, (content * zoom - viewport) / 2);
  return limit ? Math.max(-limit, Math.min(limit, value)) : 0;
}

export function jumpTarget(meta: FileMeta, input: string): FilePoint | undefined {
  const position = Number(input);
  if (!/^[0-9]{1,8}$/.test(input) || position < 1 || position > (meta.kind === 'pdf' ? meta.pages : meta.lines)) {
    return undefined;
  }
  const point = new FilePoint();
  if (meta.kind === 'pdf') { point.page = position; }
  else { point.first = position; point.last = position; }
  return point;
}

export async function previewPage(reader: DocumentReader, thread: string, meta: FileMeta, point: FilePoint, number: number,
  live: () => boolean, whole: boolean): Promise<FileView> {
  const result = new FileView();
  result.total = previewCount(meta);
  if (!Number.isInteger(number) || number < 1 || number > result.total) { throw new Error('位置超出文件范围。'); }
  result.number = number;
  if (meta.kind === 'image') {
    const area = whole ? 'full' : (point.region || 'full');
    result.image = (await reader.picture(thread, meta, 'preview', area, live)).images[0];
    result.caption = regionLabel(area);
    return result;
  }
  if (meta.kind === 'pdf') {
    result.image = await reader.render(thread, meta, number, true, live);
    result.caption = '第 ' + number + ' / ' + meta.pages + ' 页';
    return result;
  }
  const first = (number - 1) * 100 + 1;
  const last = Math.min(meta.lines, first + 99);
  let low = 1;
  let high = meta.pages;
  while (low < high) {
    const mid = Math.floor((low + high) / 2);
    const p = reader.cached(thread, meta, mid);
    if (p && p.last < first) { low = mid + 1; } else { high = mid; }
  }
  await reader.scan(thread, meta, low, meta.pages, false, live, (p: FilePage): boolean => {
    if (p.first > last) { return false; }
    const lines = p.text.split('\n');
    for (let i = Math.max(first, p.first); i <= Math.min(last, p.last); i++) {
      const value = lines[i - p.first] ?? '';
      const previous = result.lines[result.lines.length - 1];
      if (previous?.n === i) {
        if (previous.text.length < 16000) { previous.text += value; }
        else if (!previous.text.endsWith('…')) { previous.text += '…'; }
      } else {
        if (point.first === i) { result.focus = result.lines.length; }
        result.lines.push(new PreviewLine(i, value, point.first <= i && point.last >= i));
      }
    }
    return p.last <= last;
  });
  result.caption = '第 ' + first + '–' + last + ' 行 · ' + meta.encoding.toUpperCase();
  return result;
}

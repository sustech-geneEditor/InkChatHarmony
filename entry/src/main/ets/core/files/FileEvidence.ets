import { FormulaPiece, formulaPieces } from '../Formula';
import { FilePoint, FileCitation } from './FileTypes';

export function regionLabel(area: string): string {
  if (/^tile_[1-8]$/.test(area)) { return '长图第 ' + area.slice(5) + ' 段'; }
  switch (area) {
    case 'left': return '左侧';
    case 'right': return '右侧';
    case 'top': return '上方';
    case 'bottom': return '下方';
    case 'center': return '中间';
    case 'top_left': return '左上';
    case 'top_right': return '右上';
    case 'bottom_left': return '左下';
    case 'bottom_right': return '右下';
    default: return '全图';
  }
}

// IDs are issued for actual excerpts and image views, never file-list entries or model-supplied paths.
export class FileEvidence {
  points: FilePoint[] = [];

  add(id: string, page: number, first: number, last: number, area: string, label: string = ''): string {
    const n = this.points.findIndex((p: FilePoint): boolean => p.id === id && p.page === page &&
      p.first === first && p.last === last && p.region === area && (!label || p.label === label));
    if (n >= 0) { return '[F' + (n + 1) + ']'; }
    this.append(id, page, first, last, area, label);
    return '[F' + this.points.length + ']';
  }

  // Reading plans already have stable, unique sequence numbers, even if a page spans two batches.
  append(id: string, page: number, first: number, last: number, area: string, label: string = ''): void {
    const point = new FilePoint();
    point.id = id;
    point.page = page;
    point.first = first;
    point.last = last;
    point.region = area;
    point.label = page > 0 ? '第 ' + page + ' 页' : (first > 0 ?
      '第 ' + first + (last > first ? '–' + last : '') + ' 行' : regionLabel(area));
    if (label) { point.label = label; }
    this.points.push(point);
  }

  result(content: string): FileCitation[] {
    const citations: FileCitation[] = [];
    let offset = 0;
    formulaPieces(content).forEach((piece: FormulaPiece) => {
      if (piece.kind === 'text') {
        const pattern = /\[F([1-9]\d{0,5})\](?!\()/g;
        let match = pattern.exec(piece.text);
        while (match && citations.length < 80) {
          const point = this.points[Number(match[1]) - 1];
          if (point) {
            const c = new FileCitation();
            c.id = point.id;
            c.page = point.page;
            c.first = point.first;
            c.last = point.last;
            c.region = point.region;
            c.label = point.label;
            c.start = offset + match.index;
            c.end = c.start + match[0].length;
            citations.push(c);
          }
          match = pattern.exec(piece.text);
        }
      }
      offset += (piece.raw || piece.text).length;
    });
    return citations;
  }
}

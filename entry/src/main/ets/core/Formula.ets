import type { FileCitation } from './files/FileTypes';
import { SearchInfo, SearchSpan, displaySpans } from './WebSearch';

export class FormulaPiece {
  kind: string;
  text: string;
  raw: string;
  source: number;

  constructor(kind: string, text: string, raw: string = '', source: number = -1) {
    this.kind = kind;
    this.text = text;
    this.raw = raw;
    this.source = source;
  }
}

// Work exclusively on a display copy. Source offsets, stored text and model inputs stay untouched.
const ENVIRONMENT = /^\\begin\{(align\*?|aligned|equation\*?|gather\*?|gathered|cases|[pbBvV]?matrix)\}/;
const TICK = '\x60';

function closing(text: string, start: number, close: string, single: boolean): number {
  const end = Math.min(start + 8192, text.length);
  for (let i = start; i < end; i++) {
    if (text.startsWith(close, i)) {
      if (single && (i === start || /\s/.test(text[i - 1]) || /[0-9$]/.test(text.charAt(i + 1)))) {
        return -1;
      }
      return i;
    }
    if (single && (text[i] === '\n' || text[i] === TICK)) {
      return -1;
    }
    if (text[i] === '\\') {
      i++;
    }
  }
  return -1;
}

function parsePart(text: string, items: FormulaPiece[]): void {
  let start = 0;
  let i = 0;
  while (i < text.length && items.length < 640) {
    const c = text[i];
    if (c !== TICK && c !== '$' && c !== '\\' && !text.startsWith('~~~', i)) {
      i++;
      continue;
    }
    let kind = '';
    let end = -1;
    let value = '';
    if (c === TICK || c === '~') {
      let j = i + 1;
      while (text[j] === c) {
        j++;
      }
      const fence = text.slice(i, j);
      const stop = text.indexOf(fence, j);
      const block = fence.length >= 3;
      if (!block && stop < 0) {
        i = j;
        continue;
      }
      end = stop < 0 ? text.length : stop + fence.length;
      value = text.slice(j, stop < 0 ? text.length : stop);
      if (block) {
        value = value.replace(/^[\w.+-]*\r?\n/, '').trimEnd();
      }
      kind = block ? 'pre' : 'code';
    } else {
      const pair = text.slice(i, i + 2);
      const env = pair === '\\b' ? text.slice(i, i + 32).match(ENVIRONMENT) : null;
      const single = c === '$' && pair !== '$$';
      if (c === '\\' && pair !== '\\(' && pair !== '\\[' && !env) {
        i += 2;
        continue;
      }
      if (single && /\s/.test(text.charAt(i + 1))) {
        i++;
        continue;
      }
      const open = env ? env[0] : single ? '$' : pair;
      const close = env ? '\\end{' + env[1] + '}' : pair === '\\(' ? '\\)' : pair === '\\[' ? '\\]' : open;
      const j = i + open.length;
      const stop = closing(text, j, close, single);
      if (stop < 0) {
        if (single) {
          i++;
          continue;
        }
        // Never reinterpret an incomplete display equation as a Markdown list.
        kind = 'raw';
        end = text.length;
        value = text.slice(i);
      } else {
        end = stop + close.length;
        value = env ? text.slice(i, end) : text.slice(j, stop);
        kind = single || pair === '\\(' ? 'inline' : 'display';
        if (!value.trim() || (single && /^\d+(?:[.,]\d+)?\s+[^+\-*/^=]+$/.test(value))) {
          i = end;
          continue;
        }
      }
    }
    if (start < i) {
      items.push(new FormulaPiece('text', text.slice(start, i)));
    }
    items.push(new FormulaPiece(kind, value, text.slice(i, end)));
    start = end;
    i = end;
  }
  if (start < text.length) {
    items.push(new FormulaPiece(items.length >= 640 ? 'raw' : 'text', text.slice(start)));
  }
}

export function formulaPieces(content: string, info?: SearchInfo, files: FileCitation[] = []): FormulaPiece[] {
  const result: FormulaPiece[] = [];
  const spans = displaySpans(content, info, files);
  spans.forEach((s: SearchSpan) => {
    if (s.source < -1) {
      result.push(new FormulaPiece('file', s.text, '', -2 - s.source));
    } else if (s.source >= 0) {
      result.push(new FormulaPiece('cite', s.text, '', s.source));
    } else {
      parsePart(s.text, result);
    }
  });
  return result;
}

export function hasFormula(content: string): boolean {
  if (content.length > 96000 || !/\\(?:\(|\[|begin\{)|\$/.test(content)) {
    return false;
  }
  return formulaPieces(content).some((p: FormulaPiece): boolean =>
    p.kind === 'inline' || p.kind === 'display' || p.kind === 'raw');
}

export function formulaScript(content: string, info?: SearchInfo, files: FileCitation[] = []): string {
  const data = JSON.stringify(formulaPieces(content, info, files)).replace(/</g, '\\u003c')
    .replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
  return 'window.inkRender(' + data + ')';
}

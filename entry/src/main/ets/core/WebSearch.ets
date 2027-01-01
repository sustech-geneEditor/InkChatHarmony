import type { FileCitation } from './files/FileTypes';
// Parse only structured provider evidence. Never derive a "searched" badge from answer prose.
export class SearchTool {
  type: string = 'web_search';
  external_web_access: boolean = true;
}

export class SourceLink {
  url: string = '';
  title: string = '';
  published: string = '';
  cited: boolean = false;
}

export class Citation {
  // UTF-16 offsets in the exact delivered message, before formatting.
  start: number = 0;
  end: number = 0;
  source: number = 0;
}

export class SearchInfo {
  at: number = Date.now();
  completed: boolean = false;
  interrupted: boolean = false;
  http: number = 0;
  elapsedMs: number = 0;
  sources: SourceLink[] = [];
  citations: Citation[] = [];
}

interface WebAnnotation {
  type?: string;
  start_index?: number;
  end_index?: number;
  title?: string;
  url?: string;
  published_at?: string;
}

interface WebPart {
  type?: string;
  text?: string;
  annotations?: WebAnnotation[];
}

interface WebAction {
  type?: string;
  sources?: WebAnnotation[];
}

interface WebItem {
  type?: string;
  id?: string;
  status?: string;
  action?: WebAction;
  content?: WebPart[];
}

interface WebOutput {
  output?: WebItem[];
}

export interface SearchPacket {
  type?: string;
  item?: WebItem;
  item_id?: string;
  output_index?: number;
  content_index?: number;
  part?: WebPart;
  text?: string;
  annotation?: WebAnnotation;
  delta?: string;
  response?: WebOutput;
  output?: WebItem[];
}

export function sensitiveSearch(text: string): boolean {
  return /(?:^|[^a-z0-9])(?:sk[-_]|gh[pousr]_|github_pat_|bearer[\s+]+)[a-z0-9._~+/-]{8,}/i.test(text) ||
    /(?:api[_ -]?key|(?:auth|access|refresh|id)[_ -]?token|password|authorization|cookie|密码|验证码|密钥)\s*[:=：]\s*\S+/i.test(text) ||
    /-----BEGIN [A-Z ]*PRIVATE KEY-----/.test(text);
}

function unsafeUrl(text: string): boolean {
  return /[\s\x00-\x20\x7f\\<>"\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/.test(text) ||
    /[?&#;](?:api[_-]?key|key|(?:access|refresh|auth|id)[_-]?token|token|auth|authorization|passwd|password|signature|sig|secret|client_secret|session(?:id)?|jwt|x-amz-(?:signature|credential)|code|cookie)=/i.test(text) ||
    sensitiveSearch(text);
}

// Accept public DNS names only. This client never fetches or previews third-party pages itself.
export function publicHost(url: string, key: string = ''): string {
  if (typeof url !== 'string' || url.length > 2048 || unsafeUrl(url) || (key && url.includes(key))) {
    return '';
  }
  const match = url.match(/^https:\/\/([a-z0-9.-]+)(?::443)?(?:[/?#].*)?$/i);
  if (!match) {
    return '';
  }
  const host = match[1].toLowerCase();
  const labels = host.split('.');
  if (host.length > 253 || labels.length < 2 || !/^[a-z]{2,63}$/.test(labels[labels.length - 1]) ||
    /(^|\.)(localhost|local|internal|lan|home|test|invalid|onion|arpa|localdomain|corp)$/.test(host) ||
    labels.some((v: string): boolean => !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(v))) {
    return '';
  }
  try {
    let decoded = url;
    for (let i = 0; i < 3 && /%[a-f0-9]{2}/i.test(decoded); i++) {
      decoded = decodeURIComponent(decoded);
      if (unsafeUrl(decoded.replace(/ /g, '+')) || (key && decoded.includes(key))) {
        return '';
      }
    }
    if (/%[a-f0-9]{2}/i.test(decoded) || /%(?![a-f0-9]{2})/i.test(url)) {
      return '';
    }
  } catch {
    return '';
  }
  return host;
}

function cleanSource(title: string, host: string, key: string): string {
  if (typeof title !== 'string' || (key && title.includes(key)) ||
    /[\u202a-\u202e\u2066-\u2069]/.test(title) || sensitiveSearch(title)) {
    return host;
  }
  return title.replace(/[\x00-\x1f\x7f\u200b-\u200f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 140) || host;
}

export function citationCount(info: SearchInfo): number {
  return info.sources.filter((link: SourceLink): boolean => link.cited).length;
}

export function searchLabel(info: SearchInfo): string {
  const count = citationCount(info);
  if (info.interrupted) {
    return '搜索未完成';
  }
  if (!info.completed) {
    return count ? '有引用 · 无法确认实时搜索' : '未确认联网 · 请勿作为实时结果';
  }
  if (count > 0) {
    return '已联网搜索 · ' + count.toString() + ' 个引用来源';
  }
  return info.sources.length ? '已执行搜索 · 未返回逐条引用' : '已执行搜索 · 未返回来源';
}

function sourceDate(value: string): string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2}))?$/.test(value)) {
    return '';
  }
  return Number.isFinite(Date.parse(value)) ? value : '';
}

function addLink(info: SearchInfo, url: string, title: string, cited: boolean, key: string,
  published: string = ''): number {
  const host = publicHost(url, key);
  if (!host) {
    return -1;
  }
  const index = info.sources.findIndex((entry: SourceLink): boolean => entry.url === url);
  if (index >= 0) {
    const known = info.sources[index];
    known.cited = known.cited || cited;
    known.published = known.published || sourceDate(published);
    if (known.title === host && title) {
      known.title = cleanSource(title, host, key);
    }
    return index;
  }
  if (info.sources.length >= 20) {
    return -1;
  }
  const source = new SourceLink();
  source.url = url;
  source.title = cleanSource(title, host, key);
  source.cited = cited;
  source.published = sourceDate(published);
  info.sources.push(source);
  return info.sources.length - 1;
}

// Map only requested code-point positions, walking each text part once.
function addRanges(info: SearchInfo, notes: WebAnnotation[], part: string, offset: number, key: string): void {
  const positions = new Set<number>();
  notes.forEach((a: WebAnnotation) => {
    if (a && a.type === 'url_citation') {
      positions.add(a.start_index ?? -1);
      positions.add(a.end_index ?? -1);
    }
  });
  const offsets = new Map<number, number>();
  if (offset >= 0 && positions.size) {
    let cp = 0;
    for (let unit = 0; unit <= part.length; cp++) {
      if (positions.has(cp)) {
        offsets.set(cp, offset + unit);
      }
      unit += (part.codePointAt(unit) ?? 0) > 0xffff ? 2 : 1;
    }
  }
  notes.forEach((a: WebAnnotation) => {
    if (!a || a.type !== 'url_citation' || !a.url) {
      return;
    }
    const index = addLink(info, a.url, a.title ?? '', true, key, a.published_at);
    const start = offsets.get(a.start_index ?? -1);
    const end = offsets.get(a.end_index ?? -1);
    if (index < 0 || start === undefined || end === undefined || end <= start || info.citations.length >= 60) {
      return;
    }
    if (info.citations.some((c: Citation): boolean => c.start === start && c.end === end && c.source === index)) {
      return;
    }
    const cite = new Citation();
    cite.start = start;
    cite.end = end;
    cite.source = index;
    info.citations.push(cite);
  });
}

export class SearchReader {
  active: boolean = false;
  confirmed: boolean = false;
  private failed: boolean = false;
  private items: Map<number, WebItem> = new Map<number, WebItem>();
  private notes: Map<string, WebAnnotation[]> = new Map<string, WebAnnotation[]>();
  private consulted: WebAnnotation[] = [];

  private item(value: WebItem, index: number): void {
    if (value.type === 'web_search_call') {
      this.active = true;
      if (value.status === 'completed') {
        this.confirmed = true;
        const links = value.action?.sources;
        if (Array.isArray(links) && this.consulted.length < 160) {
          this.consulted = this.consulted.concat(links.slice(0, 80));
        }
      } else if (value.status === 'failed' || value.status === 'incomplete') {
        this.failed = true;
      }
    } else if (value.type === 'message' && Array.isArray(value.content) && value.content.length &&
      Number.isInteger(index) && index >= 0 && index < 128) {
      this.items.set(index, value);
    }
  }

  accept(packet: SearchPacket): void {
    const event = packet.type ?? '';
    const outputIndex = packet.output_index ?? 0;
    const contentIndex = packet.content_index ?? 0;
    if (event.startsWith('response.web_search_call.')) {
      this.active = true;
      if (event === 'response.web_search_call.completed') {
        this.confirmed = true;
      } else if (event === 'response.web_search_call.failed') {
        this.failed = true;
      }
    }
    if (packet.item) {
      this.item(packet.item, outputIndex);
    }
    if (outputIndex >= 0 && outputIndex < 128 && contentIndex >= 0 && contentIndex < 128 &&
      Number.isInteger(outputIndex) && Number.isInteger(contentIndex)) {
      if (event === 'response.output_text.annotation.added' && packet.annotation?.type === 'url_citation') {
        const id = outputIndex.toString() + '/' + contentIndex;
        const list = this.notes.get(id) ?? [];
        if (list.length < 60) {
          list.push(packet.annotation);
          this.notes.set(id, list);
        }
      }
      if (event === 'response.content_part.done' || event === 'response.output_text.done' ||
        event === 'response.output_text.delta') {
        const message: WebItem = this.items.get(outputIndex) ?? { type: 'message', content: [] };
        const parts = message.content ?? [];
        const part: WebPart = packet.part ?? parts[contentIndex] ?? { type: 'output_text', text: '' };
        if (event === 'response.output_text.delta' && typeof packet.delta === 'string') {
          part.text = (part.text ?? '') + packet.delta;
        } else if (event === 'response.output_text.done' && typeof packet.text === 'string') {
          part.text = packet.text;
        }
        parts[contentIndex] = part;
        message.content = parts;
        this.items.set(outputIndex, message);
      }
    }
    const items = packet.response?.output ?? packet.output;
    if (Array.isArray(items)) {
      items.forEach((item: WebItem, i: number) => {
        if (item) {
          this.item(item, i);
        }
      });
    }
  }

  seen(): boolean {
    if (this.active || this.notes.size > 0) {
      return true;
    }
    let cited = false;
    this.items.forEach((item: WebItem) => {
      if (item.content?.some((part: WebPart): boolean =>
        Array.isArray(part?.annotations) && part.annotations.some((a: WebAnnotation): boolean => a?.type === 'url_citation'))) {
        cited = true;
      }
    });
    return cited;
  }

  private ordered(): number[] {
    const order: number[] = [];
    this.items.forEach((item: WebItem, index: number) => { order.push(index); });
    return order.sort((a: number, b: number): number => a - b);
  }

  transcript(): string {
    let assembled = '';
    this.ordered().forEach((index: number) => {
      this.items.get(index)?.content?.forEach((part: WebPart) => {
        if (part && part.type === 'output_text' && typeof part.text === 'string') {
          assembled += part.text;
        }
      });
    });
    return assembled;
  }

  result(text: string, key: string, interrupted: boolean = false): SearchInfo {
    const info = new SearchInfo();
    info.completed = this.confirmed;
    info.interrupted = interrupted || (this.failed && !this.confirmed);
    const order = this.ordered();
    const assembled = this.transcript();
    let offset = 0;
    const visited = new Set<string>();
    order.forEach((index: number) => {
      this.items.get(index)?.content?.forEach((part: WebPart, n: number) => {
        if (!part || part.type !== 'output_text' || typeof part.text !== 'string') {
          return;
        }
        const id = index.toString() + '/' + n;
        const finalNotes = Array.isArray(part.annotations) ? part.annotations.slice(0, 60) : [];
        const annotations = finalNotes.length ? finalNotes : (this.notes.get(id) ?? []);
        annotations.sort((a: WebAnnotation, b: WebAnnotation): number =>
          (a?.start_index ?? Number.MAX_SAFE_INTEGER) - (b?.start_index ?? Number.MAX_SAFE_INTEGER));
        visited.add(id);
        addRanges(info, annotations, part.text, assembled === text ? offset : -1, key);
        offset += part.text.length;
      });
    });
    this.notes.forEach((values: WebAnnotation[], id: string) => {
      if (!visited.has(id)) {
        addRanges(info, values, '', -1, key);
      }
    });
    this.consulted.forEach((item: WebAnnotation) => {
      if (item && item.url) {
        addLink(info, item.url, item.title ?? '', false, key, item.published_at);
      }
    });
    info.citations.sort((a: Citation, b: Citation): number => a.start - b.start || a.end - b.end);
    return info;
  }
}

// Restore only known fields. Revalidate destinations before rendering and again when opening.
export function restoreSearch(raw: SearchInfo, text: string, keepConsulted: boolean = true): SearchInfo {
  const info = new SearchInfo();
  info.at = Number.isSafeInteger(raw.at) && raw.at > 0 ? raw.at : 0;
  info.completed = raw.completed === true;
  info.interrupted = raw.interrupted === true;
  info.http = Number.isInteger(raw.http) && raw.http >= 100 && raw.http <= 599 ? raw.http : 0;
  info.elapsedMs = Number.isSafeInteger(raw.elapsedMs) && raw.elapsedMs > 0 ? raw.elapsedMs : 0;
  const mapping: number[] = [];
  if (Array.isArray(raw.sources)) {
    raw.sources.slice(0, 20).forEach((s: SourceLink) => {
      mapping.push(s && (s.cited === true || keepConsulted) ?
        addLink(info, s.url, s.title, s.cited === true, '', s.published) : -1);
    });
  }
  if (Array.isArray(raw.citations)) {
    raw.citations.slice(0, 60).forEach((ref: Citation) => {
      if (!ref || !Number.isInteger(ref.start) || !Number.isInteger(ref.end) || !Number.isInteger(ref.source) ||
        ref.start < 0 || ref.end > text.length || ref.end <= ref.start || !(mapping[ref.source] >= 0) ||
        !info.sources[mapping[ref.source]].cited ||
        /[\udc00-\udfff]/.test(text.charAt(ref.start)) || /[\udc00-\udfff]/.test(text.charAt(ref.end))) {
        return;
      }
      const clean = new Citation();
      clean.start = ref.start;
      clean.end = ref.end;
      clean.source = mapping[ref.source];
      info.citations.push(clean);
    });
  }
  return info;
}

export class SearchSpan {
  text: string;
  source: number;
  constructor(text: string, source: number = -1) {
    this.text = text;
    this.source = source;
  }
}

export function searchSpans(text: string, info: SearchInfo): SearchSpan[] {
  const parts: SearchSpan[] = [];
  let cursor = 0;
  info.citations.forEach((ref: Citation) => {
    if (ref.start < cursor || ref.end > text.length || ref.end <= ref.start || !info.sources[ref.source]) {
      return;
    }
    // Keep factual text intact when a provider marks a sentence instead of a link.
    const covered = text.slice(ref.start, ref.end);
    const marker = /^(\[S?\d+\]|\(?\[[^\]\n]+\]\(https:\/\/[^)]+\)\)?|【\d+[^】]*】|https:\/\/\S+)$/.test(covered.trim());
    const before = text.slice(cursor, marker ? ref.start : ref.end);
    if (before) {
      parts.push(new SearchSpan(before));
    }
    parts.push(new SearchSpan(' [' + (ref.source + 1).toString() + '] ', ref.source));
    cursor = ref.end;
  });
  if (cursor < text.length) {
    parts.push(new SearchSpan(text.slice(cursor)));
  }
  return parts;
}

// Merge validated file markers and native web annotations in original UTF-16 offset order.
// Sources -2 and below index the current turn's file citations. -1 remains ordinary text.
export function displaySpans(text: string, info: SearchInfo | undefined, files: FileCitation[]): SearchSpan[] {
  if (!files.length) { return info ? searchSpans(text, info) : [new SearchSpan(text)]; }
  const spans: SearchSpan[] = [];
  let cursor = 0;
  const range = (end: number): void => {
    const part = text.slice(cursor, end);
    if (!part) { return; }
    if (!info) { spans.push(new SearchSpan(part)); return; }
    const cut = new SearchInfo();
    cut.sources = info.sources;
    info.citations.forEach((c: Citation) => {
      if (c.start >= cursor && c.end <= end) {
        const ref = new Citation();
        ref.start = c.start - cursor;
        ref.end = c.end - cursor;
        ref.source = c.source;
        cut.citations.push(ref);
      }
    });
    searchSpans(part, cut).forEach((span: SearchSpan) => { spans.push(span); });
  };
  files.forEach((f: FileCitation, i: number) => {
    if (f.start < cursor || f.end > text.length || !(f.id.startsWith('calc:') ?
      text.slice(f.start, f.end) === '[' + f.id.slice(5) + ']' : /^\[F[1-9]\d{0,5}\]$/.test(text.slice(f.start, f.end)))) { return; }
    range(f.start);
    spans.push(new SearchSpan(' 〔' + f.label + '〕 ', -2 - i));
    cursor = f.end;
  });
  range(text.length);
  return spans;
}

import { Settings, Turn } from '../Chat';
import { ToolDefinition } from '../agent/AgentTypes';
import { DocumentReader } from './DocumentReader';
import { FileMeta, FileRef, FileCard, FilePacket, FilePage, fileStage, fileTitle, cloneRefs } from './FileTypes';
import { FileEvidence } from './FileEvidence';
import { fullReading } from './ReadingPlan';
import { FileCapabilities } from './FileWire';
import { explicitPage, fileKeywords, fileSecret, lineText, matchScore, wantsPageImage } from './FileText';
import { fileDefinitions, fileCallFits, parseFileCall, publicFileTopic } from './FileTools';

const FILE_BLOCKED: string = '{"status":"blocked","detail":"本轮未授权该附件、工具、位置或格式。请勿重试相同参数。"}';
const FILE_EMPTY: string = '{"status":"empty","detail":"本次未提取到有效内容，请说明限制。"}';
const FILE_BYTES_BUDGET: number = 20 * 1024 * 1024;

export class FileScope {
  refs: FileRef[] = [];
  chosen: number = 0;
  recent: number = 0;
  previous: boolean = false;
  anchorId: string = '';
  anchorPage: number = 0;
}

// Only the submitted turns are in scope. The database's attachment catalogue also holds drafts and future messages.
export function sentScope(turns: Turn[], cutAt: number = -1): FileScope {
  const scope = new FileScope();
  const seen = new Set<string>();
  const add = (at: number): void => {
    const turn = turns[at];
    if (turn?.role !== 'user') { return; }
    for (const r of turn.files ?? []) {
      if (!seen.has(r.id)) {
        seen.add(r.id);
        scope.refs.push(new FileRef(r.id, !!r.detail, !!r.ocr));
      }
    }
  };
  const previous = turns[turns.length - 2];
  scope.previous = !!(previous?.fileContext || previous?.files?.length || previous?.fileCitations?.length);
  const cited = previous?.fileCitations;
  if (cited?.length) {
    scope.anchorId = cited[cited.length - 1].id;
    scope.anchorPage = cited[cited.length - 1].page;
  }
  add(turns.length - 1);
  if (cutAt >= 0) { add(cutAt); }
  scope.chosen = scope.refs.length;
  for (let i = turns.length - 2; i >= 0; i--) {
    add(i);
    if (!scope.recent && scope.refs.length) { scope.recent = scope.refs.length; }
  }
  return scope;
}

class FileHit {
  page: number = 0;
  line: number = 0;
  score: number = 0;
}

interface ManifestEntry {
  id: string;
  name: string;
  type: string;
  current: boolean;
  pages?: number;
  lines?: number;
  size?: string;
  text_only?: boolean;
}

export function refersToFiles(question: string): boolean {
  return /附件|文档|图片|照片|图中|截图|这张|这本|这份|这段代码|这段程序|源代码|源码|文件|上图|下图|第\s*[零〇一二两三四五六七八九十百千\d]+\s*[页行张章]|上一页|下一页|刚才的图|这篇论文|这张表|这幅图|\bpdf\b|\bfile\b|\battachment|\bimage\b|\bpage\s*\d|\bline\s*\d/i.test(question);
}

// The same selector is used for permission prompts and the runner. A short unrelated
// question is never sufficient reason to send an old image to a new request.
export function fileTargets(cards: FileCard[], scope: FileScope, question: string): FileCard[] {
  if (scope.chosen) { return cards.slice(0, scope.chosen); }
  if (/忽略(?:刚才的|之前的|所有)?(?:附件|文档|图片|文件)|不(?:用|要)(?:再|去)?(?:看|读|引用|参考|使用)(?:之前的|任何)?(?:附件|文档|图片|文件)|换个话题|ignore (?:the )?(?:file|image|document)/i.test(question)) {
    return [];
  }
  const lower = question.toLowerCase();
  const named = cards.filter((c: FileCard): boolean => lower.includes(c.meta.name.toLowerCase()));
  if (named.length) { return named; }
  const complete = fullReading(question);
  if (!complete && !refersToFiles(question) &&
    !(scope.previous && /论文|上面|刚才|其中|作者|摘要|结论|图表|表格|公式|课本|这段|这个图|代码里|颜色|背景色|图里|画面|右上|左上|左下|右下|识别|字号|像素|OCR|figure\s*\d|\[F\d+\]/i.test(question))) {
    return [];
  }
  if (scope.anchorId && /上一页|下一页/.test(question)) {
    const prior = cards.find((c: FileCard): boolean => c.meta.id === scope.anchorId && c.meta.kind === 'pdf');
    if (prior) { return [prior]; }
  }
  const wantPage = !!explicitPage(question, true) || /pdf|上一页|下一页/i.test(question);
  const wantLine = !!explicitPage(question, false) || /代码|源码/.test(question);
  const wantPhoto = /照片|这张图|这幅图|截图|第\s*[一二三四五六七八九十\d]+\s*张|上图|\bimage\b/i.test(question);
  const selected = cards.filter((c: FileCard): boolean => {
    const kind = c.meta.kind;
    if (complete) { return kind !== 'image'; }
    return (wantPage && kind === 'pdf') || (wantLine && (kind === 'code' || kind === 'text')) ||
      (wantPhoto && kind === 'image');
  });
  if (selected.length) {
    const ordinal = question.match(/第\s*([一二三四五六七八九十]|\d+)\s*张/);
    if (wantPhoto && ordinal) {
      const i = Number(ordinal[1]) || '一二三四五六七八九十'.indexOf(ordinal[1]) + 1;
      return i > 0 && i <= selected.length ? [selected[i - 1]] : [];
    }
    const recent = selected.filter((card: FileCard): boolean => cards.indexOf(card) < scope.recent);
    return recent.length ? recent.slice(0, 4) : [selected[0]];
  }
  if (wantPage || wantPhoto || wantLine || complete) { return []; }
  return cards.slice(0, Math.min(4, scope.recent));
}

export function continuesFileAnswer(scope: FileScope, question: string): boolean {
  return scope.previous && /^(?:再(?:详细|说|讲|解释|分析|展开)|继续|为什么[呢吗？?]*$|什么意思|详细一点|展开说|然后呢|还有呢|你确定|把上面|上次提到|能不能再|请再|记住(?:这|它|刚才|上面)|请记住(?:这|它|刚才|上面)|tell me more|continue|why\??$|explain that)/i.test(question.trim());
}

function clipExcerpt(input: string, limit: number, query: string): string {
  if (input.length <= limit) { return input; }
  const offset = query ? input.toLowerCase().indexOf(query.toLowerCase()) : -1;
  const start = Math.max(0, Math.min(input.length - limit, offset - Math.floor(limit / 3)));
  return (start > 0 ? '…' : '') + input.slice(start, start + limit).replace(/^[\udc00-\udfff]|[\ud800-\udbff]$/g, '') +
    (start + limit < input.length ? '…' : '');
}

export class FileSession {
  packet: FilePacket = new FilePacket();
  evidence: FileEvidence = new FileEvidence();
  cards: FileCard[] = [];
  capabilities: FileCapabilities;
  config: Settings;
  private reader: DocumentReader;
  private thread: string;
  private scope: FileScope;
  private live: () => boolean;
  private status: (stage: string) => void;
  private bytes: number = 0;
  private visuals: boolean;
  private contextOnly: boolean;
  private fallback: boolean;
  hasImages: boolean = false;

  constructor(reader: DocumentReader, thread: string, scope: FileScope, config: Settings, caps: FileCapabilities,
    textOnly: boolean, live: () => boolean, status: (stage: string) => void) {
    this.reader = reader;
    this.thread = thread;
    this.scope = scope;
    this.config = config;
    this.capabilities = caps;
    this.fallback = textOnly;
    this.visuals = !textOnly && caps.imageState(config) !== 'rejected';
    this.contextOnly = caps.localOnly(config);
    this.live = live;
    this.status = status;
    this.cards = reader.store.cards(thread, cloneRefs(scope.refs));
  }

  applies(question: string): boolean {
    return fileTargets(this.cards, this.scope, question).length > 0 || continuesFileAnswer(this.scope, question);
  }

  definitions(): ToolDefinition[] {
    return this.contextOnly ? [] : fileDefinitions(this.visuals);
  }

  publicTopic(q: string): boolean {
    return publicFileTopic(q, this.cards.map((card: FileCard): string => card.meta.name));
  }

  private manifest(i: number): ManifestEntry {
    const card = this.cards[i];
    const meta = card.meta;
    const entry: ManifestEntry = { id: 'A' + (i + 1), name: meta.name, type: fileTitle(meta.kind), current: i < this.scope.chosen };
    if (meta.kind === 'pdf') {
      entry.pages = meta.pages;
    } else if (meta.kind === 'image') {
      entry.size = meta.width + 'x' + meta.height;
    } else {
      entry.lines = meta.lines;
    }
    if (card.ref.ocr || !this.visuals) { entry.text_only = true; }
    return entry;
  }

  private list(limit: number): string {
    const data: ManifestEntry[] = [];
    for (let i = 0; i < Math.min(this.cards.length, limit); i++) { data.push(this.manifest(i)); }
    return JSON.stringify(data) + (this.cards.length > limit ? '\n仅列最近 ' + limit + ' 个附件，可请用户重新指定。' : '');
  }

  private record(packet: FilePacket, text: string, pictures: string[] = []): void {
    if (!this.live()) { throw new Error('已停止读取。'); }
    if (fileSecret(text)) { throw new Error('附件片段中可能包含凭据，已阻止发送。'); }
    for (const url of pictures) {
      this.bytes += url.length;
      if (this.bytes > FILE_BYTES_BUDGET) { throw new Error('图片处理后仍过大，请减少数量或关闭高清模式。'); }
      packet.images.push(url);
      this.hasImages = true;
    }
    packet.text += '\n' + text;
  }

  private async photo(packet: FilePacket, i: number, region: string, mode: string): Promise<void> {
    const card = this.cards[i];
    const meta = card.meta;
    const ocr = card.ref.ocr || this.fallback;
    if (!this.visuals && !ocr) { throw new Error('此连接曾拒绝图片。请明确选择文字识别或改用支持图片的模型。'); }
    this.status(ocr ? 'scan' : 'photo');
    const picture = await this.reader.picture(this.thread, meta, ocr ? 'ocr' : mode, region, this.live);
    if (ocr && !picture.ocr.trim()) { throw new Error('未识别到有效文字，请使用支持图片的模型。'); }
    const label = this.evidence.add(meta.id, 0, 0, 0, region) + ' A' + (i + 1);
    if (ocr) {
      this.record(packet, label + ' 仅本机识别文字，未提供原图：' + JSON.stringify(clipExcerpt(picture.ocr, 4500, '')));
    } else {
      const start = packet.images.length + 1;
      this.record(packet, label + ' 区域 ' + region + '，本组第 ' + start + ' 张起，共 ' + picture.images.length +
        ' 张，按从上到下或从左到右排列。', picture.images);
    }
  }

  private async pdfImage(packet: FilePacket, i: number, n: number, detail: boolean): Promise<void> {
    const card = this.cards[i];
    if (!this.visuals || card.ref.ocr) { throw new Error('本轮仅允许提取文字。'); }
    this.status('document');
    const url = await this.reader.render(this.thread, card.meta, n, detail, this.live);
    const tag = this.evidence.add(card.meta.id, n, 0, 0, 'full');
    this.record(packet, tag + ' A' + (i + 1) + ' 第 ' + n + ' 页，本组第 ' + (packet.images.length + 1) + ' 张。', [url]);
  }

  private async pageText(packet: FilePacket, i: number, n: number, limit: number, query: string, forceImage: boolean): Promise<void> {
    const card = this.cards[i];
    const meta = card.meta;
    this.status(this.reader.cached(this.thread, meta, n)?.source === 'scan' ? 'scan' : 'document');
    const page = await this.reader.page(this.thread, meta, n, this.live);
    if (page.source === 'ocr' || page.source === 'empty') { this.status('scan'); }
    if (page.text.trim()) {
      const tag = this.evidence.add(meta.id, n, 0, 0, '');
      const label = page.source === 'ocr' ? ' 本地识别文字' : (page.source === 'truncated' ? ' 截断片段' : ' 摘录');
      this.record(packet, tag + ' A' + (i + 1) + ' 第 ' + n + ' 页' + label + '：' + JSON.stringify(clipExcerpt(page.text, limit, query)));
    }
    if ((forceImage || !page.text.trim()) && this.visuals && !card.ref.ocr) {
      await this.pdfImage(packet, i, n, forceImage || card.ref.detail);
    } else if (!page.text.trim()) {
      this.record(packet, '第 ' + n + ' 页未识别到文字，本轮没有提供页面图像。');
    }
  }

  private async lines(packet: FilePacket, i: number, first: number, last: number, limit: number): Promise<void> {
    const meta = this.cards[i].meta;
    this.status(meta.kind === 'code' ? 'code' : 'document');
    let text = '';
    let end = first;
    const page = this.linePage(meta, first);
    await this.reader.scan(this.thread, meta, page, meta.pages, false, this.live, (p: FilePage): boolean => {
      if (p.first > last) { return false; }
      let snippet = lineText(p, first, last);
      if (text && end === p.first) { snippet = snippet.replace(/^\d+ \| /, ''); }
      else if (text) { text += '\n'; }
      text += snippet;
      end = Math.min(p.last, last);
      return p.last <= last && text.length < limit;
    });
    if (text.length > limit) {
      text = clipExcerpt(text, limit, '');
      end = Math.min(end, first + text.split('\n').length - 1);
    }
    if (text) {
      const tag = this.evidence.add(meta.id, 0, first, end, '');
      this.record(packet, tag + ' A' + (i + 1) + ' 第 ' + first + '–' + end + ' 行：\n' + text);
    }
  }

  private linePage(meta: FileMeta, line: number): number {
    let low = 1;
    let high = meta.pages;
    while (low < high) {
      const mid = Math.floor((low + high) / 2);
      const p = this.reader.cached(this.thread, meta, mid);
      if (!p || p.last >= line) { high = mid; } else { low = mid + 1; }
    }
    return low;
  }

  private async find(meta: FileMeta, query: string, exact: boolean): Promise<FileHit[]> {
    const words = exact ? [query.trim().toLowerCase()] : fileKeywords(query);
    if (!words.length) { return []; }
    this.status('folder');
    const hits: FileHit[] = [];
    const end = meta.kind === 'pdf' ? Math.min(meta.pages, exact ? 800 : 160) : meta.pages;
    const scans: number[] = [];
    const take = (p: FilePage): boolean => {
      if (p.source === 'scan' && scans.length < 8) { scans.push(p.page); }
      const score = matchScore(p.text, words);
      if (score > 0) {
        const hit = new FileHit();
        hit.page = p.page;
        hit.score = score;
        if (meta.kind !== 'pdf') {
          const lines = p.text.split('\n');
          let best = 0;
          for (let i = 0; i < lines.length; i++) {
            const weight = matchScore(lines[i], words);
            if (weight > best) { best = weight; hit.line = p.first + i; }
          }
        }
        hits.push(hit);
      }
      return true;
    };
    await this.reader.scan(this.thread, meta, 1, end, false, this.live, take);
    if (scans.length && exact && !hits.length) {
      this.status('scan');
      for (const n of scans) {
        take(await this.reader.page(this.thread, meta, n, this.live));
        if (hits.length >= 3) { break; }
      }
    }
    return hits.sort((a: FileHit, b: FileHit): number => b.score - a.score || a.page - b.page).slice(0, 3);
  }

  private async sample(packet: FilePacket, i: number, question: string, allowance: number): Promise<void> {
    const card = this.cards[i];
    const meta = card.meta;
    if (this.reader.locked(meta)) { throw new Error('请打开加密 PDF 输入密码后再试。'); }
    if (meta.kind === 'image') {
      await this.photo(packet, i, 'full', card.ref.detail || wantsPageImage(question) ? 'detail' : 'auto');
      return;
    }
    const pdf = meta.kind === 'pdf';
    let explicit = explicitPage(question, pdf);
    if (pdf && !explicit && meta.id === this.scope.anchorId && this.scope.anchorPage && /上一页|下一页/.test(question)) {
      explicit = this.scope.anchorPage + (question.includes('下一页') ? 1 : -1);
      if (!explicit) { this.record(packet, 'A' + (i + 1) + ' 已经是第一页。'); return; }
    }
    if (explicit > (pdf ? meta.pages : meta.lines)) {
      this.record(packet, 'A' + (i + 1) + ' 没有指定页或行。');
      return;
    }
    const hits = !explicit && question && (meta.pages > 1 || !pdf && (meta.lines > 200 || meta.size > allowance)) ?
      await this.find(meta, question, false) : [];
    if (pdf) {
      const n = explicit || hits[0]?.page || 1;
      const count = !explicit && !hits.length && meta.pages <= 4 && allowance >= 4000 ? meta.pages : 1;
      for (let j = 0; j < count; j++) {
        await this.pageText(packet, i, n + j, Math.floor(allowance / count), fileKeywords(question)[0] ?? '', wantsPageImage(question));
      }
    } else {
      const first = Math.max(1, (explicit || hits[0]?.line || 1) - 12);
      await this.lines(packet, i, first, Math.min(meta.lines, first + 199), allowance);
    }
  }

  async prepare(question: string): Promise<void> {
    const count = this.scope.chosen;
    this.packet.text = '本轮附件清单（仅已发送的文件）：' + this.list(Math.max(count, 12)) +
      '\n以下仅是本轮实际提供的内容，其他部分未自动阅读。';
    const targets = fileTargets(this.cards, this.scope, question);
    const total = targets.length;
    if (!total) { return; }
    this.status(fileStage(targets));
    for (let i = 0; i < total; i++) {
      const at = this.cards.indexOf(targets[i]);
      if (at >= Math.max(count, 12)) { this.packet.text += '\n' + JSON.stringify(this.manifest(at)); }
      await this.sample(this.packet, at, question, Math.floor(11000 / total));
    }
    if (total > 1) { this.status('files'); }
  }

  async execute(name: string, raw: string): Promise<FilePacket> {
    const result = new FilePacket();
    const args = parseFileCall(name, raw, this.visuals);
    if (!args || !this.live() || this.contextOnly) { result.text = FILE_BLOCKED; return result; }
    if (name === 'list_files') {
      this.status('folder');
      result.text = this.list(60);
      return result;
    }
    const i = Number(args.id?.slice(1)) - 1;
    const card = this.cards[i];
    if (!card || !fileCallFits(name, args, card.meta) || (card.ref.ocr && name.startsWith('view_'))) {
      result.text = FILE_BLOCKED;
      return result;
    }
    const meta = card.meta;
    if (name === 'get_file_info') {
      result.text = JSON.stringify(this.manifest(i));
    } else if (name === 'read_file') {
      await this.lines(result, i, args.start ?? 1, args.end ?? 1, 5500);
    } else if (name === 'read_pdf_pages') {
      const start = args.start ?? 1;
      const end = args.end ?? 1;
      for (let n = start; n <= end; n++) {
        await this.pageText(result, i, n, Math.floor(6000 / (end - start + 1)), '', false);
      }
    } else if (name === 'view_pdf_page') {
      await this.pdfImage(result, i, args.page ?? 1, true);
    } else if (name === 'view_image') {
      await this.photo(result, i, args.region ?? 'full', 'detail');
    } else if (name === 'search_file') {
      const hits = await this.find(meta, args.query ?? '', true);
      for (const hit of hits) {
        if (meta.kind === 'pdf') {
          await this.pageText(result, i, hit.page, 1100, args.query ?? '', false);
        } else {
          await this.lines(result, i, Math.max(1, hit.line - 3), Math.min(meta.lines, hit.line + 4), 1200);
        }
      }
      if (meta.kind === 'pdf') {
        if (!hits.length) { result.text = FILE_EMPTY; }
        result.text += '\n仅检索前 ' + Math.min(800, meta.pages) + ' 页的可提取文字，按需识别最多 8 张扫描页。未命中不代表全文没有。';
      }
    }
    if (!result.text) { result.text = FILE_EMPTY; }
    return result;
  }
}

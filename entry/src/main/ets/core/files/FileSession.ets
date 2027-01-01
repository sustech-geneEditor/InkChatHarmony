import { util } from '@kit.ArkTS';
import { Settings, Turn } from '../Chat';
import { ToolDefinition } from '../agent/AgentTypes';
import { DocumentReader } from './DocumentReader';
import { SheetInfo, FileMeta, FileRef, FileCard, FilePacket, FilePage, FileCitation, fileStage, fileTitle, cloneRefs } from './FileTypes';
import { locationLabel, tableQuery } from './TableQuery';
import { cellAddress, sheetLabel } from './OfficeTable';
import { FileEvidence } from './FileEvidence';
import { fullReading } from './ReadingPlan';
import { FileCapabilities } from './FileWire';
import { explicitPage, requestedPages, PageSpan, fileKeywords, fileSecret, pictureSlices, lineText, matchScore, wantsPageImage } from './FileText';
import { fileDefinitions, fileCallFits, parseFileCall, publicFileTopic } from './FileTools';

const FILE_BLOCKED: string = '{"status":"blocked","detail":"本轮未授权该附件、工具、位置或格式。请勿重试相同参数。"}';
const FILE_EMPTY: string = '{"status":"empty","detail":"本次未提取到有效内容，请说明限制。"}';
const FILE_BYTES_BUDGET: number = 20 * 1024 * 1024;

export class FileScope {
  refs: FileRef[] = [];
  fresh: number = 0;
  chosen: number = 0;
  recent: number = 0;
  previous: boolean = false;
  previousIds: string[] = [];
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
        scope.refs.push(cloneRefs([r])[0]);
      }
    }
  };
  const previous = turns[turns.length - 2];
  scope.previous = !!(previous?.fileContext || previous?.files?.length || previous?.fileCitations?.length);
  const cited = previous?.fileCitations;
  scope.previousIds = previous?.fileSources?.slice() ?? cited?.map((c: FileCitation): string => c.id) ?? [];
  if (previous?.fileAnchor?.id) {
    scope.anchorId = previous.fileAnchor.id;
    scope.anchorPage = previous.fileAnchor.focus || 0;
  } else if (cited?.length) {
    scope.anchorId = cited[cited.length - 1].id;
    scope.anchorPage = cited[cited.length - 1].page;
  }
  add(turns.length - 1);
  scope.fresh = scope.refs.length;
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
  focus?: number;
  pages?: number;
  lines?: number;
  size?: string;
  tiles?: string;
  text_only?: boolean;
  sheets?: string[];
  outline?: string[];
  allowed_pages?: string[];
  note?: string;
}

// A follow-up inherits exactly the last answer's files. An older comparison must
// not re-authorize its other inputs once the discussion has narrowed to one file.
export function relatedCards(cards: FileCard[], scope: FileScope): FileCard[] {
  if (scope.previousIds.length) {
    return cards.filter((c: FileCard): boolean => scope.previousIds.includes(c.meta.id));
  }
  return cards.slice(0, Math.min(4, scope.recent));
}

export function refersToFiles(question: string): boolean {
  return /附件|文档|图片|照片|图中|截图|这张|这本|这份|这段代码|这段程序|源代码|源码|文件|上图|下图|幻灯片|工作表|单元格|这页|这一页|下一张|上一张|第\s*[零〇一二两三四五六七八九十百千\d]+\s*[页行张章段]|上一页|下一页|刚才的图|这篇论文|这张表|这幅图|\bpdf\b|\bfile\b|\battachment|\bimage\b|\bpage\s*\d|\bline\s*\d/i.test(question);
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
  const pages = requestedPages(question);
  const deck = /幻灯片|课件|讲义|演示文稿|\b(?:pptx?|slides?|deck)\b/i.test(question);
  const format = deck || /\b(?:docx?|word|xlsx?|excel|csv|tsv|pdf|markdown)\b/i.test(question) &&
    /文档|这里|[这那]个|发的|上传|看到|读取|上次|刚才|之前|打开|表格|内容|[行列段页]|单元格|工作表|计算|数据/i.test(question);
  if (!complete && !pages.length && !format && !refersToFiles(question) &&
    !(scope.previous && /论文|上面|刚才|其中|作者|摘要|结论|图表|表格|公式|课本|这段|这个图|这里|这页|这个方法|这个芯片|这块芯片|该芯片|芯片的(?:官方|资料|手册|型号|引脚)|这块板|这段接线|这组数据|这次实验|这个实验|代码里|颜色|背景色|图里|画面|右上|左上|左下|右下|识别|字号|像素|OCR|figure\s*\d|\[F\d+\]/i.test(question))) {
    return [];
  }
  if (scope.anchorId && /上一页|下一页|上一张|下一张|这个公式|这里|这页|当前页|该页/.test(question) && !/对比|比较|分别|两份|一起/.test(question)) {
    const prior = cards.find((c: FileCard): boolean => c.meta.id === scope.anchorId && (c.meta.kind === 'pdf' || c.meta.kind === 'slides'));
    if (prior) { return [prior]; }
  }
  const wantPage = !!pages.length || !!explicitPage(question, true) || /pdf|上一页|下一页/i.test(question);
  const wantLine = !!explicitPage(question, false) || /代码|源码/.test(question);
  const wantPhoto = /照片|这张图|这幅图|截图|第\s*[一二三四五六七八九十\d]+\s*张|上图|\bimage\b/i.test(question);
  const wantSlide = deck || /上一张|下一张/i.test(question);
  // “PPT” may be a PDF export. Prefer the active deck over an older file
  // with the literal extension. A page may likewise mean a slide.
  const presentation = wantSlide || (wantPage && !/pdf/i.test(question));
  const recentDeck = presentation && !complete && !/对比|比较|各自|分别|一起|所有|全部|两份/.test(question) ?
    relatedCards(cards, scope).filter((c: FileCard): boolean => c.meta.kind === 'slides' || c.meta.kind === 'pdf') : [];
  if (recentDeck.length && !wantLine && !wantPhoto && !/工作表|单元格|excel|xlsx|docx/i.test(question)) {
    const slides = recentDeck.filter((c: FileCard): boolean => c.meta.kind === 'slides');
    return deck && slides.length ? slides : recentDeck;
  }
  const wantTable = /(?:工作表|单元格|表格|excel|xlsx|csv)/i.test(question);
  const wantWord = /(?:文档|段落|第\s*[零一二三四五六七八九十\d]+段|word|docx)/i.test(question);
  const selected = cards.filter((c: FileCard): boolean => {
    const kind = c.meta.kind;
    if (complete) { return kind !== 'image'; }
    return (wantSlide && kind === 'slides') || (wantWord && kind === 'word') || (wantTable && kind === 'sheet') ||
      (wantPage && kind === 'pdf') || (wantLine && (kind === 'code' || kind === 'text')) ||
      (wantPhoto && kind === 'image');
  });
  if (selected.length) {
    const ordinal = question.match(/第\s*([一二三四五六七八九十]|\d+)\s*张/);
    if (wantPhoto && !wantSlide && ordinal) {
      const i = Number(ordinal[1]) || '一二三四五六七八九十'.indexOf(ordinal[1]) + 1;
      return i > 0 && i <= selected.length ? [selected[i - 1]] : [];
    }
    const focused = selected.filter((card: FileCard): boolean => scope.previousIds.includes(card.meta.id));
    if (focused.length && !/对比|比较|两份|所有|各自|分别|一起|全部/.test(question)) { return focused; }
    const recent = selected.filter((card: FileCard): boolean => cards.indexOf(card) < scope.recent);
    return recent.length ? recent.slice(0, 4) : [selected[0]];
  }
  if (deck) { return cards.filter((c: FileCard): boolean => c.meta.kind === 'pdf').slice(0, 1); }
  if ((wantSlide || wantPhoto || wantPage) && cards[0]?.meta.kind === 'slides' && !/图片|照片/.test(question)) { return [cards[0]]; }
  if (wantPage || wantPhoto || wantLine || complete) { return []; }
  return relatedCards(cards, scope);
}

export function continuesFileAnswer(scope: FileScope, question: string): boolean {
  if (/忽略|换个话题|不用看|不要看|不要再|ignore\b/i.test(question)) { return false; }
  if (scope.previous && /(?:还|能|可以|是否|现在|刚刚|之前).{0,8}(?:看到|看见|读到|读取|打开|找得到|看得到)(?:它|吗|嘛|了|这|那|内容|[?？]|$)|上下文里|上(?:一轮|次)发|刚(?:才|刚)传|(?:这个|那个|它|里面|这部分|那部分|这一段|那一段).{0,8}(?:讲|说|解释|意思|怎么|为什么|啥|内容)|^(?:讲讲|解释一下|分析一下|具体点|说人话|没看懂|没听懂|看不懂|什么意思|还有吗|接着说|说详细点|展开讲)[？?。！!]*$/i.test(question.trim())) {
    return true;
  }
  return scope.previous && /^(?:那我应该怎么改|那该怎么改|我该怎么改|那应该怎么改|怎么修改|要怎么改|再(?:详细|说|讲|解释|分析|展开)|继续|为什么[呢吗？?]*$|什么意思|详细一点|展开说|然后呢|还有呢|你确定|把上面|上次提到|能不能再|请再|记住(?:这|它|刚才|上面)|请记住(?:这|它|刚才|上面)|tell me more|continue|why\??$|explain that)/i.test(question.trim());
}

export function chooseFileFirst(cards: FileCard[], question: string): boolean {
  if (cards.length < 2 || fullReading(question) || /对比|比较|各自|分别|都|全部|所有|一起|结合|两[份张个]|[这那]些|之间|同时|[与和及]|\bcompare\b/i.test(question)) {
    return false;
  }
  return !!requestedPages(question).length || /[这那该][一]?[页本份个篇张幅]|[上下]一[页张]|第\s*[一二三四五六七八九十百千\d]+\s*[页行章段]|这里|\bthis (file|document|image)\b/i.test(question);
}

export function followPosition(card: FileCard, scope: FileScope, question: string): number {
  const pdf = card.meta.kind === 'pdf';
  const slide = card.meta.kind === 'slides';
  if (card.meta.kind === 'image') { return 0; }
  const desired = slide ? question.replace(/(?:张幻灯片|张|页)/g, '行') :
    (card.meta.kind === 'word' ? question.replace(/段/g, '行') : question);
  const explicit = (pdf || slide ? requestedPages(question)[0]?.first : 0) || explicitPage(desired, pdf);
  if (explicit) { return explicit; }
  if (scope.anchorId === card.meta.id && scope.anchorPage) {
    const offset = (pdf || slide) && /[上下]一[页张]/.test(question) ? (question.includes('下一') ? 1 : -1) : 0;
    return Math.max(0, scope.anchorPage + offset);
  }
  return card.ref.focus || 0;
}

export function followLabel(cards: FileCard[], scope: FileScope, question: string): string {
  if (!cards.length) { return ''; }
  if (chooseFileFirst(cards, question)) { return '选择要询问的文件 · ' + cards.length + ' 份'; }
  const card = cards[0];
  if (cards.length > 1) { return card.meta.name + ' 等 ' + cards.length + ' 个附件'; }
  const kind = card.meta.kind;
  const unit = kind === 'pdf' ? '页' : (kind === 'slides' ? '张' : (kind === 'word' ? '段' : '行'));
  const n = followPosition(card, scope, question);
  return card.meta.name + (n && n <= (kind === 'pdf' ? card.meta.pages : card.meta.lines) ? ' · 第 ' + n + ' ' + unit : '');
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
  private status: (stage: string, position?: number) => void;
  private bytes: number = 0;
  private lastPage: number = 0;
  private wanted: PageSpan[] = [];
  limitedPages: boolean = false;
  private visuals: boolean;
  private nativePdfs: string[];
  private contextOnly: boolean;
  private fallback: boolean;
  hasImages: boolean = false;
  anchor?: FileRef;

  constructor(reader: DocumentReader, thread: string, scope: FileScope, config: Settings, caps: FileCapabilities,
    textOnly: boolean, live: () => boolean, status: (stage: string, position?: number) => void, nativePdfs: string[] = []) {
    this.nativePdfs = textOnly ? [] : nativePdfs.slice();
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
    return this.contextOnly ? [] : fileDefinitions(this.visuals, this.cards.map((card: FileCard): string =>
      card.meta.kind === 'image' && (card.ref.ocr || this.fallback) ? 'ocr' : card.meta.kind));
  }

  publicTopic(q: string): boolean {
    return publicFileTopic(q, this.cards.map((card: FileCard): string => card.meta.name));
  }

  private manifest(i: number, details: boolean = false): ManifestEntry {
    const card = this.cards[i];
    const meta = card.meta;
    const entry: ManifestEntry = { id: 'A' + (i + 1), name: meta.name, type: fileTitle(meta.kind), current: i < this.scope.fresh };
    const expanded = entry.current || details;
    if (this.anchor?.id === meta.id && this.anchor.focus) { entry.focus = this.anchor.focus; }
    if (meta.kind === 'pdf') {
      entry.pages = meta.pages;
      if (this.limitedPages) {
        entry.allowed_pages = this.wanted.map((s: PageSpan): string => s.first + '–' + s.last);
      } else if (expanded && meta.outline?.length) { entry.outline = meta.outline.slice(0, 24); }
    } else if (meta.kind === 'image') {
      entry.size = meta.width + 'x' + meta.height;
      const parts = pictureSlices(meta.width, meta.height);
      if (parts > 1 && !card.ref.ocr && this.visuals && !this.contextOnly) {
        entry.tiles = 'tile_1 至 tile_' + parts + (meta.height >= meta.width ? '，从上到下' : '，从左到右');
      }
    } else {
      entry.lines = meta.lines;
    }
    if (expanded && meta.warning) { entry.note = meta.warning; }
    if (expanded && meta.sheets) { entry.sheets = meta.sheets.map(sheetLabel); }
    if (card.ref.ocr || (!this.visuals && !this.nativePdfs.includes(meta.id))) { entry.text_only = true; }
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
        ' 张。' + (mode === 'overview' ? '此为长图概览，细节请按清单分段调用 view_image 查看。' :
          (picture.images.length > 1 ? '第一张为全图，其后为有重叠的高清局部，按从上到下或从左到右排列。' : '')), picture.images);
    }
  }

  private async pdfImage(packet: FilePacket, i: number, n: number, detail: boolean): Promise<void> {
    const card = this.cards[i];
    if (!this.visuals || card.ref.ocr) { throw new Error('本轮仅允许提取文字。'); }
    this.status('document', n);
    const url = await this.reader.render(this.thread, card.meta, n, detail, this.live);
    const tag = this.evidence.add(card.meta.id, n, 0, 0, '');
    this.record(packet, tag + ' A' + (i + 1) + ' 第 ' + n + ' 页，本组第 ' + (packet.images.length + 1) + ' 张。', [url]);
  }

  private async pageText(packet: FilePacket, i: number, n: number, limit: number, query: string, forceImage: boolean, initial: boolean = false): Promise<void> {
    const card = this.cards[i];
    const meta = card.meta;
    this.status(this.reader.cached(this.thread, meta, n)?.source === 'scan' ? 'scan' : (this.lastPage ? 'paging' : 'document'), n);
    this.lastPage = n;
    const page = await this.reader.page(this.thread, meta, n, this.live);
    if (page.source === 'failed') {
      this.record(packet, 'A' + (i + 1) + ' 第 ' + n + ' 页读取失败，资料不完整，不要推测该页内容。');
      return;
    }
    if (page.source === 'blank') {
      const blank = this.evidence.add(meta.id, n, 0, 0, '');
      this.record(packet, blank + ' A' + (i + 1) + ' 第 ' + n + ' 页为空白。');
      return;
    }
    if (page.source === 'ocr' || page.source === 'empty') { this.status('scan', n); }
    if (page.text.trim()) {
      const tag = this.evidence.add(meta.id, n, 0, 0, '');
      const label = page.source === 'ocr' ? ' 本地识别文字' : (page.source === 'truncated' ? ' 截断片段' : ' 摘录');
      this.record(packet, tag + ' A' + (i + 1) + ' 第 ' + n + ' 页' + label + '：' + JSON.stringify(clipExcerpt(page.text, limit, query)));
    }
    const diagram = page.source === 'visual' || page.source === 'ocr';
    const need = forceImage || !page.text.trim() || diagram;
    if (need && this.visuals && !card.ref.ocr && (initial || packet.images.length === 0)) {
      try {
        await this.pdfImage(packet, i, n, forceImage || card.ref.detail);
      } catch (error) {
        if (!this.live() || this.bytes > FILE_BYTES_BUDGET) { throw error as Error; }
        this.record(packet, '第 ' + n + ' 页图像不可用，不能据此判断图表或公式。');
      }
    } else if (need) {
      this.record(packet, '第 ' + n + ' 页' + (page.text.trim() ? '可能包含图表' : '未识别到文字') +
        '，本次未提供页图。' + (this.visuals && !card.ref.ocr ? '可调用 view_pdf_page 核实。' : ''));
    }
  }

  private async lines(packet: FilePacket, i: number, first: number, last: number, limit: number): Promise<void> {
    const meta = this.cards[i].meta;
    this.status(meta.kind === 'code' ? 'code' : (meta.kind === 'sheet' ? 'table' : 'document'));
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
      const label = locationLabel(meta, first, end, this.reader.cached(this.thread, meta, page));
      const tag = this.evidence.add(meta.id, 0, first, end, '', label);
      this.record(packet, tag + ' A' + (i + 1) + ' ' + label + '：\n' + text);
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
    const end = meta.kind === 'pdf' && !exact ? Math.min(meta.pages, 160) : meta.pages;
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
    if (meta.kind === 'pdf' && this.limitedPages) {
      for (const span of this.wanted) {
        await this.reader.scan(this.thread, meta, span.first, span.last, false, this.live, take);
      }
    } else {
      await this.reader.scan(this.thread, meta, 1, end, false, this.live, take);
    }
    if (scans.length && exact && !hits.length) {
      this.status('scan');
      for (const n of scans) {
        take(await this.reader.page(this.thread, meta, n, this.live));
        if (hits.length >= 3) { break; }
      }
    }
    return hits.sort((a: FileHit, b: FileHit): number => b.score - a.score || a.page - b.page).slice(0, 3);
  }

  private remember(card: FileCard, position: number): void {
    if (this.anchor || !position) { return; }
    this.anchor = cloneRefs([card.ref])[0];
    this.anchor.focus = position;
  }

  private async wholePdf(packet: FilePacket, i: number): Promise<void> {
    const meta = this.cards[i].meta;
    this.status('document');
    const expected = 4 * Math.ceil(meta.size / 3) + 28;
    if (this.bytes + expected > FILE_BYTES_BUDGET) { throw new Error('本轮附件编码后过大，请改为按页阅读。'); }
    const bytes = await this.reader.store.bytes(this.thread, meta.id, this.live);
    if (!this.live() || bytes.length !== meta.size) { throw new Error('文件已更改，请重新选择。'); }
    const encoded = await new util.Base64Helper().encodeToString(bytes);
    if (!this.live()) { throw new Error('已停止读取。'); }
    this.bytes += expected;
    packet.pdfs.push({ filename: meta.name, file_data: 'data:application/pdf;base64,' + encoded });
    // Only a document-wide source is available until the model opens a particular page.
    const tag = this.evidence.add(meta.id, 0, 0, 0, '', '整份 PDF');
    this.record(packet, tag + ' A' + (i + 1) + ' 已附整份 PDF，共 ' + meta.pages + ' 页。引用具体页面请先调用页码阅读工具。');
  }

  private async sample(packet: FilePacket, i: number, question: string, allowance: number): Promise<void> {
    const card = this.cards[i];
    const meta = card.meta;
    if (this.reader.locked(meta)) { throw new Error('请打开加密 PDF 输入密码后再试。'); }
    if (meta.kind === 'image') {
      const overview = !this.contextOnly && !card.ref.detail && pictureSlices(meta.width, meta.height) > 1;
      await this.photo(packet, i, 'full', overview ? 'overview' : (card.ref.detail || wantsPageImage(question) ? 'detail' : 'auto'));
      return;
    }
    if (meta.kind === 'pdf' && this.wanted.length) {
      if (this.wanted.some((s: PageSpan): boolean => s.first < 1 || s.last > meta.pages)) {
        throw new Error('指定页码超出文档范围，请检查后再试。');
      }
      const pages = new Set<number>();
      for (const span of this.wanted) {
        for (let n = span.first; n <= span.last && pages.size < 5; n++) { pages.add(n); }
      }
      this.remember(card, this.wanted[0].first);
      for (const n of Array.from(pages).slice(0, 4)) {
        await this.pageText(packet, i, n, Math.floor(allowance / Math.min(pages.size, 4)), fileKeywords(question)[0] ?? '',
          wantsPageImage(question), true);
      }
      if (pages.size > 4) {
        this.record(packet, '先提供了指定范围内的前四页。其余页需要按需调用工具，未读内容不能作为依据。');
      }
      return;
    }
    if (i < this.scope.chosen && this.nativePdfs.includes(meta.id) && this.capabilities.nativePdf(this.config, card, question)) {
      await this.wholePdf(packet, i);
      return;
    }
    if (meta.kind === 'sheet' && meta.sheets?.length) {
      this.status('table');
      if (/持仓|对账单|仓位|交易流水/.test(question + meta.name)) {
        this.record(packet, '私人表格。请使用 query_table 按列在本地处理，不要复述私人行。');
        await this.lines(packet, i, meta.sheets[0].first, meta.sheets[0].first, allowance);
        return;
      }
      if (card.ref.focus) {
        this.remember(card, card.ref.focus);
        await this.lines(packet, i, card.ref.focus, Math.min(meta.lines, card.ref.focus + 9), allowance);
        return;
      }
      const named = meta.sheets.find((s: SheetInfo): boolean => question.includes(s.name));
      const ordinal = /第\s*(\d+|[一二三四五六七八九十])\s*(?:个)?(?:工作)?表/.exec(question);
      const index = ordinal ? (Number(ordinal[1]) || '一二三四五六七八九十'.indexOf(ordinal[1]) + 1) - 1 : 0;
      const sheet = named ?? meta.sheets[index];
      if (!sheet) { this.record(packet, '没有对应的工作表。'); return; }
      const range = /\b([A-Z]{1,3}[1-9]\d{0,6}(?::[A-Z]{1,3}[1-9]\d{0,6})?)\b/i.exec(question);
      if (range) {
        const op = /平均|average/i.test(question) ? 'average' : (/求和|总和|合计|sum/i.test(question) ? 'sum' :
          (/最大|max/i.test(question) ? 'max' : (/最小|min/i.test(question) ? 'min' : (/计数|count/i.test(question) ? 'count' : ''))));
        await this.cells(packet, i, sheet.name, range[1], op);
      } else {
        this.record(packet, '以下仅为工作表样本，不能据此推断全表统计。');
        await this.lines(packet, i, sheet.first, Math.min(sheet.last, sheet.first + 9), allowance);
      }
      return;
    }
    if (meta.kind === 'word' || meta.kind === 'slides') {
      const desired = meta.kind === 'word' ? question.replace(/段/g, '行') : question.replace(/(?:张幻灯片|张|页)/g, '行');
      let line = (meta.kind === 'slides' ? this.wanted[0]?.first : 0) || explicitPage(desired, false) || card.ref.focus;
      if (meta.id === this.scope.anchorId && /[上下]一[页张]/.test(question)) {
        line = this.scope.anchorPage + (question.includes('下一') ? 1 : -1);
        if (line < 1) { this.record(packet, '已经是第一张。'); return; }
      }
      if (line > meta.lines) { this.record(packet, '指定位置超出文件范围。'); return; }
      const match: FileHit[] = line ? [] : await this.find(meta, question, false);
      const from = line || match[0]?.line || 1;
      this.remember(card, from);
      await this.lines(packet, i, from, line ? line : Math.min(meta.lines, from + (meta.kind === 'word' ? 35 : 4)), allowance);
      return;
    }
    const pdf = meta.kind === 'pdf';
    let explicit = explicitPage(question, pdf);
    if (pdf && !explicit && meta.id === this.scope.anchorId && this.scope.anchorPage && /上一页|下一页/.test(question)) {
      explicit = this.scope.anchorPage + (question.includes('下一页') ? 1 : -1);
      if (!explicit) { this.record(packet, 'A' + (i + 1) + ' 已经是第一页。'); return; }
    }
    if (!explicit && meta.id === this.scope.anchorId && /这里|当前页|这页|这个公式|该页/.test(question)) {
      explicit = this.scope.anchorPage;
    }
    if (!explicit) { explicit = card.ref.focus; }
    if (explicit > (pdf ? meta.pages : meta.lines)) {
      this.record(packet, 'A' + (i + 1) + ' 没有指定页或行。');
      return;
    }
    const hits = !explicit && question && (meta.pages > 1 || !pdf && (meta.lines > 200 || meta.size > allowance)) ?
      await this.find(meta, question, false) : [];
    if (pdf) {
      const n = explicit || hits[0]?.page || 1;
      if (explicit || hits.length || this.cards.length === 1) { this.remember(card, n); }
      const count = !explicit && !hits.length && meta.pages <= 4 && allowance >= 4000 ? meta.pages : 1;
      for (let j = 0; j < count; j++) {
        await this.pageText(packet, i, n + j, Math.floor(allowance / count), fileKeywords(question)[0] ?? '', wantsPageImage(question), true);
      }
    } else {
      this.remember(card, explicit || hits[0]?.line || 1);
      const first = Math.max(1, (explicit || hits[0]?.line || 1) - 12);
      await this.lines(packet, i, first, Math.min(meta.lines, first + 199), allowance);
    }
  }

  async prepare(question: string, approvedHistory: string[] = []): Promise<void> {
    const count = this.scope.chosen;
    const targets = fileTargets(this.cards, this.scope, question);
    // History stays private outside this turn's file selection. A broad continuation can request
    // the most recent material, but does not proactively resend old image bytes.
    this.cards = targets.length ? targets : relatedCards(this.cards, this.scope);
    if (this.scope.anchorId && this.cards.some((c: FileCard): boolean => c.ref.id === this.scope.anchorId) && !targets.length) {
      this.anchor = new FileRef(this.scope.anchorId);
      this.anchor.focus = this.scope.anchorPage;
    }
    this.wanted = requestedPages(question);
    this.limitedPages = this.wanted.length > 0 && this.cards.some((c: FileCard): boolean => c.meta.kind === 'pdf') &&
      /只|仅|限于|限定|不得超出|不用看其他|不要看其[他它]|\bonly\b/i.test(question);
    // A link, including one inherited from an interrupted turn, authorizes tools,
    // not another upload. Resolve relative pages without reading the document.
    const samples = targets.filter((card: FileCard, i: number): boolean => i < this.scope.fresh ||
      (this.contextOnly && approvedHistory.includes(card.meta.id)));
    const deferred = this.cards.length > samples.length;
    if (deferred && this.cards.length === 1 && !this.anchor) {
      const card = this.cards[0];
      const pos = followPosition(card, this.scope, question);
      if (pos > 0 && pos <= (card.meta.kind === 'pdf' ? card.meta.pages : card.meta.lines)) { this.remember(card, pos); }
    }
    this.packet.text = '本轮附件清单（仅已发送的文件）：' + this.list(Math.max(count, 12)) +
      (deferred ? (this.contextOnly ? '\n未附内容的历史文件只能参考已有对话，需原文请用户重新添加。' :
        '\ncurrent=false 仅为本对话历史文件索引，文件仍可按编号读取。focus 是本轮定位的页、幻灯片、段或行号。用户问指定页内容时请先调用相应工具核实，PDF 格式的课件用 read_pdf_pages。不要因未附正文要求重复上传。' +
        (this.cards.some((c: FileCard): boolean => c.meta.kind === 'image') ? '普通图片用 view_image，仅文字图片用 read_file(start=end=1)。' : '')) : '') +
      '\n以下仅是本轮实际提供的内容，其他部分未自动阅读。';
    const total = samples.length;
    if (!total) { return; }
    this.status(fileStage(samples));
    for (let i = 0; i < total; i++) {
      const at = this.cards.indexOf(samples[i]);
      if (at >= Math.max(count, 12)) { this.packet.text += '\n' + JSON.stringify(this.manifest(at)); }
      await this.sample(this.packet, at, question, Math.floor(11000 / total));
    }
    if (total > 1) { this.status('files'); }
  }

  private async cells(packet: FilePacket, i: number, sheet: string, range: string, op: string): Promise<void> {
    this.status('table');
    const meta = this.cards[i].meta;
    const result = await tableQuery(this.reader, this.thread, meta, sheet, range, op, this.live);
    const tag = result.first ? this.evidence.add(meta.id, 0, result.first, result.last, '', result.label) : '';
    this.record(packet, tag + ' A' + (i + 1) + ' ' + result.label + ' ' + result.text);
  }

  async calculationRows(id: string, sheet: string, range: string): Promise<string[]> {
    const card = this.cards[Number(id.slice(1)) - 1];
    const s = card?.meta.sheets?.find((v: SheetInfo): boolean => v.name === sheet);
    const span = range.split(':');
    const a = cellAddress(span[0]);
    const b = cellAddress(span[1] ?? span[0]);
    if (!this.live() || this.contextOnly || !/^A([1-9]|10)$/.test(id) || !s || card.meta.kind !== 'sheet' ||
      span.length > 2 || !a || !b || a.row > b.row || a.col > b.col || b.row > s.rows || b.col > s.columns ||
      (b.row - a.row + 1) * (b.col - a.col + 1) > 400000) { throw new Error('表格范围无效、过大或授权已失效'); }
    let first = 0;
    let last = 0;
    let size = 0;
    const rows: string[] = [];
    await this.reader.scan(this.thread, card.meta, s.start, s.end, false, this.live, (page: FilePage): boolean => {
      const lines = page.text.split('\n');
      for (let i = 0; i < lines.length; i++) {
        const cells = lines[i].split('\t');
        if (Number(cells[0]) < a.row) { continue; }
        if (Number(cells[0]) > b.row) { return false; }
        const values = cells.slice(1).filter((v: string): boolean => {
          const at = cellAddress(v.split('=')[0]);
          return !!at && at.col >= a.col && at.col <= b.col;
        });
        if (values.length) {
          if (!first) { first = page.first + i; }
          last = page.first + i;
          const line = cells[0] + '\t' + values.join('\t');
          size += line.length;
          if (size > 8000000) { throw new Error('请缩小数据范围'); }
          rows.push(line);
        }
      }
      return true;
    });
    if (!this.live() || !first) { throw new Error('数据为空或授权已撤销'); }
    return [rows.join('\n'), this.evidence.add(card.meta.id, 0, first, last, '', sheet + ' · ' + range)];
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
    const readOcr = card && card.meta.kind === 'image' && (card.ref.ocr || this.fallback) &&
      name === 'read_file' && args.start === 1 && args.end === 1;
    if (!card || (!readOcr && !fileCallFits(name, args, card.meta)) || (card.ref.ocr && name.startsWith('view_'))) {
      result.text = FILE_BLOCKED;
      return result;
    }
    const meta = card.meta;
    if (meta.kind === 'pdf' && this.limitedPages && (name === 'read_pdf_pages' || name === 'view_pdf_page')) {
      const start = args.start ?? args.page ?? 0;
      for (let n = start; n <= (args.end ?? start); n++) {
        if (!this.wanted.some((s: PageSpan): boolean => n >= s.first && n <= s.last)) {
          result.text = FILE_BLOCKED;
          return result;
        }
      }
    }
    if (name === 'get_file_info') {
      const info = this.manifest(i, true);
      if (!this.limitedPages && meta.outline?.length) { info.outline = meta.outline; }
      result.text = JSON.stringify(info);
    } else if (name === 'list_sheets') {
      this.status('table');
      this.record(result, JSON.stringify(this.manifest(i, true)));
    } else if (readOcr) {
      await this.photo(result, i, 'full', 'ocr');
    } else if (name === 'read_cells' || name === 'calculate_table') {
      await this.cells(result, i, args.sheet ?? '', args.range ?? '', args.operation ?? '');
    } else if (['read_file', 'read_document', 'read_slides'].includes(name)) {
      await this.lines(result, i, args.start ?? 1, args.end ?? 1, 5500);
    } else if (name === 'read_pdf_pages') {
      const start = args.start ?? 1;
      const end = args.end ?? 1;
      for (let n = start; n <= end; n++) {
        await this.pageText(result, i, n, Math.floor(6000 / (end - start + 1)), '', false);
      }
    } else if (name === 'view_pdf_page') {
      try {
        await this.pdfImage(result, i, args.page ?? 1, true);
      } catch (error) {
        if (!this.live() || this.bytes > FILE_BYTES_BUDGET) { throw error as Error; }
        result.text = '第 ' + (args.page ?? 1) + ' 页图像不可用。不要推测该页的图表，可以改读文字或其他页。';
      }
    } else if (name === 'view_image') {
      await this.photo(result, i, args.region ?? 'full', args.region === 'full' ? 'preview' : 'detail');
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
        result.text += '\n已检索' + (this.limitedPages ? '授权页码范围' : ' ' + meta.pages + ' 页') +
          '的可提取文字，按需识别最多 8 张扫描页。未命中不代表全文没有。';
      }
    }
    if (!result.text) { result.text = FILE_EMPTY; }
    return result;
  }
}

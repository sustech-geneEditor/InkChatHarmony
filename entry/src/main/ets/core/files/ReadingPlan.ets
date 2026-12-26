import { DocumentReader } from './DocumentReader';
import { FileMeta, FileRef, FilePage, FilePacket, FileCard, cloneRefs } from './FileTypes';
import { locationLabel } from './TableQuery';
import { FileEvidence } from './FileEvidence';
import { fileSecret, wantsPageImage } from './FileText';

// Plan with on-device page lengths only. No prompt or file data leaves the phone during estimation.
const READ_WINDOW: number = 10000;
const READ_FAN_IN: number = 8;

export class ReadingBatch {
  kind: string = 'read';
  file: number = 0;
  first: number = 0;
  last: number = 0;
  offset: number = 0;
  through: number = 0;
  line: number = 0;
  endLine: number = 0;
  mark: number = 0;
  scan: boolean = false;
  label?: string;
  visual?: boolean;
}

export class ReadingPlan {
  files: FileRef[] = [];
  batches: ReadingBatch[] = [];
  reads: number = 0;
  pages: number = 0;
  scans: number = 0;
  characters: number = 0;
  marks: number = 0;
  gaps: string[] = [];
  graphics: number = 0;
}

export function fullReading(text: string): boolean {
  const q = text.toLowerCase().replace(/\s/g, '');
  const negative = /(?:不要|不用|无需|不必|请勿|别|不需要|不想|禁止|毋须|不许).{0,8}(?:逐[页章行段]|全文|全书|通读|整本|整份|整篇|从头到尾|所有页|全部内容|读完|看完|完整阅读|完整检查|完整核对)|只(?:看|读|分析|总结)第|(?:don't|donot|never|without)(?:read|review|summari[sz]e|analy[sz]e)/;
  if (negative.test(q)) { return false; }
  const instruction = /通读|从头到尾|(?:全文|整篇|整本|整份)(?:的)?(?:pdf|文档|文件|资料|报告|教材|书|论文|代码)(?:都)?(?:读|看|分析|总结|审阅|翻译)|(?:所有|全部)(?:的)?(?:页|章节|段落)(?:都)?(?:看|读|分析|解释|检查|翻译)|逐(?:章|页|行|段)(?:看|读|分析|阅读|检查|解释|总结|审阅|处理|翻译)|完整地?(?:读取|读完|看完|阅读|分析|审阅|检查|核对)(?:$|这|整|全|文|所|一|附|代)|(?:读完|看完|读完整|看完整)(?:这|整|全|文|所|一|附件|pdf|$)|(?:书|资料|报告|代码|论文|文件|附件|文档)(?:都|全部|完整)?(?:读完|看完|读一遍|看一遍)/;
  const entire = /(?:整本|全本|全文|整份|全书|整篇|全部页面|每一页|所有页面)(?:都|的|内容|帮我|给我|请|认真|仔细|完整|详细|阅读|总结|分析|概括|梳理|翻译|检查|读|看|$)|(?:阅读|读|看|分析|总结|概括|梳理|翻译|审阅)(?:一下|这|完)?(?:整本|整份|整篇|全本|全书|全文|整个文档|全部内容|所有页|所有文件)/;
  return instruction.test(q) || entire.test(q) ||
    /(?:read|summari[sz]e|analy[sz]e|review)(?:the|this)?(?:entire|whole|all|full)|everypage|covertocover/.test(q);
}

function reduceReading(plan: ReadingPlan): void {
  plan.reads = plan.batches.length;
  if (!plan.reads) { throw new Error('没有可供全文阅读的文档。'); }
  if (plan.reads === 1) { return; }
  let start = 0;
  let total = plan.reads;
  while (total > 1) {
    const next = plan.batches.length;
    for (let i = 0; i < total; i += READ_FAN_IN) {
      const batch = new ReadingBatch();
      batch.kind = total > READ_FAN_IN ? 'merge' : 'answer';
      batch.first = start + i;
      batch.last = start + Math.min(i + READ_FAN_IN, total) - 1;
      plan.batches.push(batch);
    }
    start = next;
    total = plan.batches.length - next;
  }
}

export async function planReading(reader: DocumentReader, thread: string, refs: FileRef[],
  live: () => boolean, progress: (message: string) => void): Promise<ReadingPlan> {
  const plan = new ReadingPlan();
  const cards = reader.store.cards(thread, cloneRefs(refs));
  for (const card of cards) {
    const meta = card.meta;
    if (meta.kind === 'image') { continue; }
    if (reader.locked(meta)) { throw new Error('请先打开附件并输入 PDF 密码。'); }
    const file = plan.files.length;
    plan.files.push(card.ref);
    const pdf = meta.kind === 'pdf';
    let weight = 0;
    await reader.scan(thread, meta, 1, meta.pages, false, live, (p: FilePage): boolean => {
      if (p.source === 'truncated') { throw new Error('存在超长页面，无法保证全文覆盖。请分开提问。'); }
      if (p.source === 'failed') {
        if (plan.gaps.length < 24) { plan.gaps.push('文件 ' + (file + 1) + ' 第 ' + p.page + ' 页'); }
      }
      const visual = p.source === 'visual' || p.source === 'failed';
      if (visual) { plan.graphics++; }
      const scan = p.source === 'scan' || p.source === 'ocr' || p.source === 'empty';
      plan.pages++;
      plan.characters += p.text.length;
      if (scan) { plan.scans++; }
      if (p.page === 1 || p.page % 12 === 0) { progress('本机估算中 · ' + p.page + ' / ' + meta.pages); }
      const prior = plan.batches[plan.batches.length - 1];
      const chapter = /^(?:第[零一二三四五六七八九十百千万\d]+[章篇部]|chapter\s+\d+|#\s+)/i.test(p.text.trimStart());
      if (pdf && !chapter && !visual && !scan && prior && prior.file === file && !prior.scan && !prior.visual && !prior.through &&
        prior.last - prior.first < 5 && p.text.length + weight <= READ_WINDOW) {
        prior.last = p.page;
        weight += p.text.length;
        plan.marks++;
        return true;
      }
      let offset = 0;
      do {
        const batch = new ReadingBatch();
        batch.file = file;
        batch.first = p.page;
        batch.last = p.page;
        batch.line = pdf ? 0 : p.first;
        batch.endLine = pdf ? 0 : p.last;
        batch.offset = offset;
        batch.mark = ++plan.marks;
        batch.scan = scan;
        if (!pdf) { batch.label = locationLabel(meta, p.first, p.last, p); }
        if (visual) { batch.visual = true; }
        if (!scan && p.text.length > READ_WINDOW) {
          let to = Math.min(p.text.length, offset + READ_WINDOW);
          if (/[\uD800-\uDBFF]/.test(p.text.charAt(to - 1))) { to--; }
          batch.through = to;
        }
        weight = scan ? READ_WINDOW : p.text.length;
        plan.batches.push(batch);
        offset = batch.through || p.text.length;
        if (plan.batches.length > 5000) { throw new Error('本次全文批次过多，请按卷拆分后再试。'); }
      } while (offset < p.text.length);
      return true;
    });
  }
  reduceReading(plan);
  return plan;
}

export function readingEstimate(plan: ReadingPlan): string {
  const requests = plan.batches.length;
  return '将按顺序读完 ' + plan.files.length + ' 个文档，分 ' + plan.reads + ' 批阅读，另有 ' +
    (requests - plan.reads) + ' 次汇总，共 ' + requests + ' 次模型请求。约 ' +
    plan.characters.toLocaleString() + ' 字' + (plan.scans ? '，另有 ' + plan.scans + ' 个扫描页或空白页' : '') +
    (plan.graphics ? '，' + plan.graphics + ' 页含图示或需核实' : '') +
    (plan.gaps?.length ? '。暂时无法读取 ' + plan.gaps.slice(0, 4).join('、') + '。若重试失败将暂停，不会标记为完成' : '') +
    '。将向当前模型分批发送内容，可能产生额外费用，实际以服务商账单为准。可暂停、继续或停止。';
}

export function readingEvidence(plan: ReadingPlan): FileEvidence {
  const evidence = new FileEvidence();
  for (let i = 0; i < plan.reads; i++) {
    const b = plan.batches[i];
    const id = plan.files[b.file].id;
    for (let n = b.first; n <= b.last; n++) {
      evidence.append(id, b.line ? 0 : n, b.line, b.endLine, '', b.label ?? '');
    }
  }
  return evidence;
}

export function readingProgress(plan: ReadingPlan, index: number): string {
  const batch = plan.batches[index];
  const position = batch?.kind === 'read' && !batch.line ?
    ' · 第 ' + batch.first + (batch.first === batch.last ? '' : '–' + batch.last) + ' 页' : '';
  return (index >= plan.reads ? '汇总全文' : '阅读全文') + ' · 已完成 ' + index + ' / ' + plan.batches.length +
    ' 次请求 · ' + Math.min(index, plan.reads) + ' / ' + plan.reads + ' 批' + position;
}

export async function readBatch(reader: DocumentReader, thread: string, plan: ReadingPlan, index: number,
  question: string, live: () => boolean, progress: (stage: string) => void): Promise<FilePacket> {
  const batch = plan.batches[index];
  const ref = plan.files[batch.file];
  const meta = reader.store.meta(thread, ref.id);
  const packet = new FilePacket();
  const pdf = meta.kind === 'pdf';
  progress(batch.scan ? 'scan' : (meta.kind === 'code' ? 'code' : (meta.kind === 'sheet' ? 'table' : 'document')));
  packet.text = '文档 ' + (batch.file + 1) + ' ' + JSON.stringify(meta.name) + '\n';
  const pages: FilePage[] = [];
  await reader.scan(thread, meta, batch.first, batch.last, true, live, (p: FilePage): boolean => {
    pages.push(p);
    return true;
  });
  for (const p of pages) {
    const tag = '[F' + (batch.mark + p.page - batch.first) + ']';
    const label = pdf ? '第 ' + p.page + ' 页' : (batch.label ?? locationLabel(meta, p.first, p.last, p));
    if (p.source === 'failed') { throw new Error('第 ' + p.page + ' 页读取失败，全文阅读已暂停，可重试此页。'); }
    if (p.source === 'blank') { packet.text += tag + ' ' + label + '（空白页）\n'; continue; }
    const value = batch.through ? p.text.slice(batch.offset, batch.through) : p.text;
    if (p.source === 'truncated' || value.length > READ_WINDOW && ref.ocr) {
      throw new Error('本批文字过长，无法完整识别，请按页提问。');
    }
    const capture = pdf && (!value.trim() || value.length > READ_WINDOW || ((wantsPageImage(question) || p.source === 'visual' || p.source === 'ocr') && !ref.ocr));
    if (capture && ref.ocr) { throw new Error('存在无法识别的页面，请使用支持图片的模型。'); }
    if (fileSecret(value)) { throw new Error('文档含有疑似凭据信息，已停止全文阅读。'); }
    packet.text += tag + ' ' + label + (p.source === 'ocr' ? '（本地识别）' : '') + '\n';
    if (capture) {
      const url = await reader.render(thread, meta, p.page, ref.detail, live);
      if (packet.images.reduce((total: number, v: string): number => total + v.length, url.length) > 20 * 1024 * 1024) {
        throw new Error('本批页面图过大，请按页阅读。');
      }
      packet.images.push(url);
      packet.text += '对应本组第 ' + packet.images.length + ' 张页面图。\n';
    }
    if (value.length <= READ_WINDOW) { packet.text += value + '\n'; }
  }
  return packet;
}

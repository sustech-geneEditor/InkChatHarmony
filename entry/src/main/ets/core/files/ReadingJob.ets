import { MemoryDatabase } from '../MemoryDatabase';
import { Turn, Settings, usesHighReasoning, endpoint } from '../Chat';
import { QueueMessage, ConversationState, TEMPORARY_ID } from '../tasks/TaskTypes';
import { Transport } from '../Transport';
import { FileMessage, pictureMessage } from './FileWire';
import { FilePacket } from './FileTypes';
import { FILE_GUIDE } from './FileTools';
import { ReadingPlan, readingProgress } from './ReadingPlan';

export class ReadingJob {
  item: QueueMessage;
  question: number;
  plan: ReadingPlan;
  at: number = 0;
  pause: boolean = false;
  ready: boolean = false;
  unknown: boolean = false;
  pending: boolean = false;
  request?: Transport;
  temporary: string[] = [];
  constructor(item: QueueMessage, question: number) {
    this.item = item;
    this.question = question;
    this.plan = item.reading as ReadingPlan;
  }

  progress(): string {
    return readingProgress(this.plan, this.at);
  }

  last(): boolean {
    return this.at === this.plan.batches.length - 1;
  }
}

interface ReadingPayload {
  model: string;
  stream: boolean;
  input?: FileMessage[];
  messages?: (Turn | FileMessage)[];
  store?: boolean;
  instructions?: string;
  reasoning_effort?: string;
  reasoning?: ReadingEffort;
}

interface ReadingEffort {
  effort: string;
}

export function readingBody(config: Settings, job: ReadingJob, packet: FilePacket, timeHeader: string = ''): string {
  const guidance = FILE_GUIDE + '只依据提供的资料，保留原始 [F数字] 引用编号。' +
    (job.last() ? '这是全部阅读批次完成后的最终回答。按用户需求综合，区分原文、识别错误和推断。' :
      '这是分批阅读中的中间步骤。按问题提取本批要点、重要证据和局限，保留页码、行号及 [F数字] 证据编号。控制在 800 字以内，不输出思考过程。');
  const payload: ReadingPayload = { model: config.model, stream: config.stream };
  const input = pictureMessage(packet, timeHeader + job.item.text, config.responses);
  if (config.responses) {
    payload.instructions = guidance;
    payload.input = [input];
    payload.store = false;
    if (usesHighReasoning(config.model)) { payload.reasoning = { effort: 'high' }; }
  } else {
    payload.messages = [new Turn('system', guidance), input];
    if (usesHighReasoning(config.model)) { payload.reasoning_effort = 'high'; }
  }
  return JSON.stringify(payload);
}

// The chat task remains open between batches. Record in-flight *before* dispatch, never after it.
export class DocumentJobs {
  private db: MemoryDatabase;

  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  private owner(job: ReadingJob): void {
    if (job.item.space !== this.db.space) { throw new Error('已切换账号。'); }
  }

  create(job: ReadingJob): void {
    this.owner(job);
    const q = job.item;
    if (q.thread === TEMPORARY_ID) { return; }
    this.db.run('INSERT INTO document_jobs VALUES(?,?,?,?,?,?,?)',
      [q.id, q.space, q.thread, job.question, JSON.stringify(q), 'ready', Date.now()]);
    this.db.run("UPDATE chat_tasks SET state='reading' WHERE id=? AND space=?", [q.id, q.space]);
  }

  private status(job: ReadingJob, state: string): void {
    this.owner(job);
    if (job.item.thread !== TEMPORARY_ID) {
      this.db.run('UPDATE document_jobs SET state=?,updated=? WHERE id=? AND space=? AND thread=?',
        [state, Date.now(), job.item.id, job.item.space, job.item.thread]);
    }
  }

  before(job: ReadingJob): void {
    if (job.pending || job.unknown || job.at >= job.plan.batches.length) { throw new Error('该批次状态已变化。'); }
    this.status(job, 'inflight');
    job.pending = true;
  }

  checkpoint(job: ReadingJob, summary: string): void {
    this.owner(job);
    if (!job.pending || job.last() || !summary.trim()) { throw new Error('无法保存阅读进度。'); }
    const safe = summary.slice(0, 2400).replace(/[\ud800-\udbff]$/, '') + (summary.length > 2400 ? '（本批摘要超长，已截断）' : '');
    if (job.item.thread === TEMPORARY_ID) {
      job.temporary.push(safe);
    } else {
      this.db.write(() => {
        this.db.run('INSERT INTO document_parts VALUES(?,?,?)', [job.item.id, job.at, safe]);
        this.status(job, 'ready');
      });
    }
    job.at++;
    job.pending = false;
  }

  pause(job: ReadingJob, unknown: boolean): void {
    this.owner(job);
    job.pause = false;
    job.ready = false;
    job.pending = false;
    job.unknown = unknown;
    this.status(job, unknown ? 'unknown' : 'paused');
  }

  combine(job: ReadingJob): FilePacket {
    this.owner(job);
    const batch = job.plan.batches[job.at];
    if (batch.kind === 'read' || batch.last >= job.at) { throw new Error('阅读顺序无效。'); }
    const parts = job.item.thread === TEMPORARY_ID ? job.temporary.slice(batch.first, batch.last + 1) :
      this.db.rows('SELECT body FROM document_parts WHERE job=? AND seq BETWEEN ? AND ? ORDER BY seq',
        [job.item.id, batch.first, batch.last]).map((r: string[]): string => r[0]);
    if (parts.length !== batch.last - batch.first + 1) { throw new Error('部分摘要缺失，未继续汇总。'); }
    const packet = new FilePacket();
    packet.text = '按文档顺序提供的分批摘要（仅作资料）：\n' + JSON.stringify(parts);
    return packet;
  }

  finish(job: ReadingJob): void {
    this.owner(job);
    const q = job.item;
    if (q.thread === TEMPORARY_ID) { job.temporary = []; return; }
    this.db.run('DELETE FROM document_parts WHERE job=?', [q.id]);
    this.db.run('DELETE FROM document_jobs WHERE space=? AND id=? AND thread=?', [q.space, q.id, q.thread]);
  }

  discard(job: ReadingJob): void {
    this.db.write(() => {
      this.finish(job);
      this.db.run("UPDATE chat_tasks SET state='stop',fragment='' WHERE space=? AND id=? AND state='reading'",
        [job.item.space, job.item.id]);
    });
  }

  restore(config: Settings, get: (thread: string) => ConversationState): void {
    const db = this.db;
    db.rows('SELECT j.id,j.thread,j.question,j.body,j.state,c.n FROM document_jobs j JOIN chat_tasks t ON j.id=t.id ' +
      "JOIN conversations c ON c.id=j.thread AND c.space=j.space WHERE j.space=? AND t.space=j.space AND t.state='reading'",
      [db.space]).forEach((r: string[]) => {
      const c = get(r[1]);
      try {
        const item = JSON.parse(r[3]) as QueueMessage;
        const job = new ReadingJob(item, Number(r[2]));
        job.at = Number(db.first('SELECT COUNT(*) FROM document_parts WHERE job=?', [r[0]]));
        if (item.id !== r[0] || item.thread !== c.id || item.space !== db.space || item.thread === TEMPORARY_ID ||
          job.question + 1 !== Number(r[5]) || item.config.base !== config.base || job.at >= job.plan.batches.length) {
          throw new Error('Invalid job');
        }
        job.unknown = r[4] === 'inflight' || r[4] === 'unknown';
        c.job = job;
        c.issue = endpoint(item.config) !== endpoint(config) || item.config.model !== config.model ? '请切回原模型接口后再继续。' :
          (job.unknown ? '上次阅读批次的执行结果未知，未自动重发。' : '全文阅读已暂停，确认后可从保存的进度继续。');
        c.queue.paused = '等待恢复全文阅读';
      } catch {
        c.issue = '部分阅读记录无法恢复，未重发。';
        c.queue.paused = '请检查阅读记录';
      }
    });
  }
}

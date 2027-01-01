import type { ReadingPlan } from '../files/ReadingPlan';
import type { ReadingJob } from '../files/ReadingJob';
import type { FileSession } from '../files/FileSession';
import { FileCitation, FileCard, FileRef, FILE_AUTO_PROMPT } from '../files/FileTypes';
import { util } from '@kit.ArkTS';
import { Settings, Turn, tokenEstimate } from '../Chat';
import { ClockZone, ClockStamp, TimeContext, historyLabel, validTime } from '../TimeContext';
import type { AgentRunner } from '../agent/AgentRunner';
import { RecallPlan } from '../MemoryRetriever';
import { MemoryRef, MemoryScope } from '../MemoryPolicy';
import { ChangeSet, MemoryRequest } from '../MemoryStore';
import { MemorySession, PendingTopic } from '../tools/MemorySession';
import { sensitiveSearch } from '../WebSearch';

export const TEMPORARY_ID = '@incognito';
export const MAX_RUNNING = 3;

export function redactReply(text: string, key: string, partial: boolean): string {
  if (!key) {
    return text;
  }
  const clean = text.split(key).join('[密钥已隐藏]');
  if (partial) {
    for (let n = Math.min(clean.length, key.length - 1); n > 0; n--) {
      if (clean.endsWith(key.slice(0, n))) {
        return clean.slice(0, -n);
      }
    }
  }
  return clean;
}

// Keep the end of the visible answer, where the correction usually applies.
export function interruptionText(text: string): string {
  if (text.length <= 1500) {
    return text;
  }
  let low = Math.max(0, text.length - 4500);
  let high = text.length;
  while (low < high) {
    const mid = Math.floor((low + high) / 2);
    if (tokenEstimate(text.slice(mid)) > 1500) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return text.slice(low).replace(/^[\uDC00-\uDFFF]/, '');
}

export function canStoreText(text: string, key: string): boolean {
  return (!key || !text.includes(key)) && !sensitiveSearch(text) &&
    !/(?:api[ _-]?key|password|令牌|密码|密钥)\s*[:=：]\s*\S+/i.test(text);
}

export class QueueMessage {
  market?: boolean;
  id: string = util.generateRandomUUID(true);
  submittedAt?: number;
  zone?: ClockZone;
  text: string = '';
  files: FileRef[] = [];
  ignoreFiles: boolean = false;
  approvedHistory?: string[];
  nativePdfs?: string[];
  textOnlyFiles: boolean = false;
  reading?: ReadingPlan;
  thread: string = '';
  space: string = '';
  connection: string = '';
  config: Settings = new Settings();
  order: number = 0;
  web: boolean = false;
  memory: boolean = false;
  automatic: boolean = false;
  history: boolean = false;
  agent: boolean = false;
  suggest: boolean = false;
  picked: string = '';
  // Only a reference to the original pair. Never serialize a request or replay.
  cutAt: number = -1;
}

export class MessageQueue {
  items: QueueMessage[] = [];
  paused: string = '';

  insert(item: QueueMessage): void {
    this.items = item.cutAt >= 0 ? [item].concat(this.items) : this.items.concat([item]);
  }

  remove(id: string): void {
    this.items = this.items.filter((q: QueueMessage): boolean => q.id !== id);
  }

  first(): QueueMessage | undefined {
    return this.paused ? undefined : this.items[0];
  }
}

export class ReplyMemory {
  index: number = -1;
  refs: MemoryRef[] = [];
  change: ChangeSet = new ChangeSet();
}

export class MemoryPrompt {
  pos: number = -1;
  proposals: PendingTopic[] = [];
  plan?: ChangeSet;
}

// Never serialized. A decision belongs to one validated search and its live runner.
export class SearchConsent {
  query: string;
  since: number = Date.now();
  order: number = 0;
  choice: string = '';
  resume: (allow: boolean) => void;
  constructor(query: string, resume: (allow: boolean) => void) {
    this.query = query;
    this.resume = resume;
  }
}

export class ChatTask {
  private timing?: TimeContext;
  consent?: SearchConsent;
  searchGrant: string = '';
  item: QueueMessage;
  runner?: AgentRunner;
  turns: Turn[] = [];
  partial: string = '';
  stage: string = 'prepare';
  started: number = Date.now();
  question: number = -1;
  checkpoint: number = 0;
  deadline: number = -1;
  notice: string = '';
  webStatus: string = '';
  memoryStatus: string = '';
  fileProgress: string = '';
  searches: string[] = [];
  stopping: string = '';
  waiting?: () => void;
  recall: RecallPlan = new RecallPlan();
  request: MemoryRequest = new MemoryRequest();
  scope: MemoryScope = new MemoryScope();
  tools?: MemorySession;
  files?: FileSession;
  job?: ReadingJob;
  researchPauseAt: number = 0;
  marketCalls: number = 0;
  http: number = 0;
  began: boolean = false;
  revoked: boolean = false;

  constructor(item: QueueMessage) {
    this.item = item;
  }

  timeContext(elsewhere?: () => number): TimeContext {
    if (this.timing) { return this.timing; }
    const sent = this.item.submittedAt ?? 0;
    let user = 0;
    let reply: number | undefined = undefined;
    // A cut-in can be answered before older queued messages. The last stored
    // reply is the latest completion, but user times need submission order.
    let unknown = false;
    for (let i = this.question - 1; i >= 0; i--) {
      const turn = this.turns[i];
      if (reply === undefined && turn.role === 'assistant' && turn.successful) { reply = turn.at ?? 0; }
      if (!unknown && turn.role === 'user') {
        const at = turn.at ?? 0;
        if (!validTime(at)) { unknown = true; }
        else if (at <= sent) { user = Math.max(user, at); }
      }
      if (unknown && reply !== undefined) { break; }
    }
    this.timing = new TimeContext(new ClockStamp(sent, this.item.zone), this.item.text, user, reply, elsewhere);
    return this.timing;
  }

  input(): Turn[] {
    const at = this.item.cutAt;
    const permitted = new Set<string>(this.files?.cards.map((c: FileCard): string => c.meta.id) ?? []);
    const prior: Turn[] = [];
    for (let i = 0; i < this.turns.length - 1; i++) {
      const question = this.turns[i];
      if (question.role !== 'user') { continue; }
      const answer = this.turns[i + 1];
      if (answer?.role !== 'assistant' || !answer.successful) { continue; }
      if (question.fileContext || question.files?.length || answer.fileContext || answer.fileCitations?.length) {
        // Do not carry a different file's answer into a narrowed selection, even without the original bytes.
        const ids = answer.fileSources ?? question.files?.map((r: FileRef): string => r.id) ??
          answer.fileCitations?.map((c: FileCitation): string => c.id) ?? [];
        if (this.files?.limitedPages || !ids.length || !ids.every((id: string): boolean => permitted.has(id))) { continue; }
      }
      prior.push(question, answer);
    }
    const current = this.turns[this.turns.length - 1];
    if (at < 0 || this.turns[at]?.role !== 'user' || (this.item.ignoreFiles && this.turns[at].fileContext)) {
      if (this.item.text || !this.item.files?.length) { return prior.concat([current]); }
      const generated = new Turn('user', FILE_AUTO_PROMPT);
      generated.at = current.at;
      generated.zone = current.zone;
      return prior.concat([generated]);
    }
    const previous = this.turns[at + 1];
    const visible = previous?.role === 'assistant' && previous.interrupted === 'cut' ?
      interruptionText(previous.content) : '';
    const prompt = '我在上一轮中途插话。以下引用是未完成的对话，仅供理解本次更正。\n' +
      historyLabel(this.turns[at]) + '原问题：' +
      JSON.stringify(this.turns[at].content || FILE_AUTO_PROMPT) + '\n已显示的部分回答（未完成）：' + JSON.stringify(visible) +
      '\n本次插话：' + (this.item.text || FILE_AUTO_PROMPT);
    const cut = new Turn('user', prompt);
    cut.at = current.at;
    cut.zone = current.zone;
    return prior.concat([cut]);
  }
}

export class ReplyLink {
  id: number = 0;
  task: string = '';
  thread: string = '';
  pos: number = -1;
}

export class ConversationState {
  ignoreFiles: boolean = false;
  temporarySearch: boolean = false;
  id: string;
  draft: string = '';
  files: FileRef[] = [];
  editing?: string;
  anchor: number = 0;
  offset: number = 0;
  follow: boolean = true;
  queue: MessageQueue = new MessageQueue();
  active?: ChatTask;
  job?: ReadingJob;
  unread: ReplyLink[] = [];
  issue: string = '';
  failure: string = '';
  failedQuestion: string = '';
  unknown: number = -1;
  confirmations: MemoryPrompt[] = [];
  badges: ReplyMemory[] = [];
  // Temporary conversations and the legacy JSON reader have no SQL history.
  volatileTurns: Turn[] = [];
  revision: number = 0;

  constructor(id: string) {
    this.id = id;
  }

  label(): string {
    if (this.active) {
      return taskLabel(this.active.stage);
    }
    if (this.job) { return this.job.ready ? '阅读排队中' : (this.job.unknown ? '阅读结果未知' : '阅读已暂停'); }
    if (this.queue.paused || this.unknown >= 0) {
      return this.unknown >= 0 ? '执行结果未知' : '已暂停';
    }
    if (this.queue.items.length) {
      return '排队中';
    }
    if (this.failure) {
      return '未完成';
    }
    if (this.unread.length) {
      return this.unread.length + ' 条新回复';
    }
    return this.confirmations.length ? '记忆待确认' : '';
  }
}

export function taskLabel(stage: string): string {
  switch (stage) {
    case 'researchPaused': return '研究已暂停';
    case 'abacus': return '拨动算盘';
    case 'formulaCalc': return '核对公式';
    case 'market': return '核实行情';
    case 'annual': return '查阅财报';
    case 'accounting': return '核对数据';
    case 'dcf': return '现金流折现';
    case 'dca': return '测算定投';
    case 'portfolio': return '分析组合';
    case 'risk': return '评估风险';
    case 'backtest': return '策略回测';
    case 'compare': return '对照报告';
    case 'review': return '同模型反方复核';
    case 'calcDone': return '计算完成';
    case 'calcMissing': return '数据待补充';
    case 'prepare': return '准备中';
    case 'photo': return '查看图片';
    case 'scan': return '识别文字';
    case 'document': return '阅读文档';
    case 'paging': return '正在翻页';
    case 'importFile': return '导入附件';
    case 'folder': return '查找附件';
    case 'code': return '阅读代码';
    case 'files': return '整理附件';
    case 'table': return '核对表格';
    case 'consent': return '等待联网确认';
    case 'granted': return '等待继续';
    case 'web': return '联网中';
    case 'history': return '查找历史';
    case 'read': return '查阅记忆';
    case 'note': return '整理记忆';
    case 'write': return '生成中';
    case 'saving': return '正在保存';
    case 'suspended': return '等待回到前台';
    default: return '思考中';
  }
}

export class TaskEvent {
  kind: string;
  thread: string;
  stage: string;
  constructor(kind: string, thread: string, stage: string = '') {
    this.kind = kind;
    this.thread = thread;
    this.stage = stage;
  }
}

// Payloads deliberately contain no prompts, answer text or tool arguments.
export class TaskEvents {
  private listeners: Set<(event: TaskEvent) => void> = new Set<(event: TaskEvent) => void>();

  listen(callback: (event: TaskEvent) => void): () => void {
    this.listeners.add(callback);
    return () => { this.listeners.delete(callback); };
  }

  emit(kind: string, thread: string, stage: string = ''): void {
    const event = new TaskEvent(kind, thread, stage);
    this.listeners.forEach((callback: (event: TaskEvent) => void) => {
      try {
        callback(event);
      } catch {
        // A disappearing view must never abort the runner or the commit.
      }
    });
  }
}

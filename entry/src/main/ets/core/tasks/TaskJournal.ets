import type { CalculationCardData } from '../finance/CalculationSession';
import { DocumentJobs } from '../files/ReadingJob';
import { AttachmentStore, sameRefs } from '../files/AttachmentStore';
import { messageTitle, cloneRefs } from '../files/FileTypes';
import { MemoryDatabase } from '../MemoryDatabase';
import { Thread, Turn, Settings, endpoint } from '../Chat';
import { ChatTask, ConversationState, QueueMessage, ReplyLink, TEMPORARY_ID, canStoreText } from './TaskTypes';

function scopedThread(id: string, base: string, turns: Turn[]): Thread {
  const thread = new Thread();
  thread.id = id;
  thread.base = base;
  thread.title = messageTitle(turns[0]?.content ?? '', turns[0]?.files);
  thread.turns = turns;
  return thread;
}

// One writer on the ability thread. Never await inside a transaction. No serialization of ChatTask.
export class TaskJournal {
  private db: MemoryDatabase;

  files: AttachmentStore;
  jobs: DocumentJobs;

  constructor(db: MemoryDatabase, files?: AttachmentStore) {
    this.db = db;
    this.files = files ?? new AttachmentStore(db);
    this.jobs = new DocumentJobs(db);
  }

  private assertOwner(item: QueueMessage): void {
    if (item.thread === TEMPORARY_ID || !item.thread || this.db.space !== item.space) {
      throw new Error('Task owner changed');
    }
  }

  state(c: ConversationState): void {
    if (c.id !== TEMPORARY_ID) {
      this.db.run('INSERT OR REPLACE INTO conversation_state VALUES(?,?,?,?,?,?,?)',
        [this.db.space, c.id, c.draft, c.anchor, c.offset, c.follow ? 1 : 0, c.queue.paused]);
    }
  }

  enqueue(item: QueueMessage, fromBlank: boolean = false): void {
    this.assertOwner(item);
    const db = this.db;
    db.write(() => {
      const owner = db.rows('SELECT space,base FROM conversations WHERE id=?', [item.thread])[0];
      if (owner && (owner[0] !== item.space || owner[1] !== item.config.base)) {
        throw new Error('Wrong destination');
      }
      if (!owner) {
        db.run('INSERT INTO conversations VALUES(?,?,?,?,?,0)', [item.thread, item.space, item.config.base,
          messageTitle(item.text, item.files), Date.now()]);
      }
      if (item.files?.length || this.files.refs(fromBlank ? '' : item.thread).length) {
        this.files.enqueue(item.thread, item.id, item.files ?? [], fromBlank);
      }
      db.run('INSERT INTO message_queue VALUES(?,?,?,?,?)', [item.id, item.space, item.thread,
        item.cutAt >= 0 ? 0 : 1, JSON.stringify(item)]);
      db.run("UPDATE conversation_state SET draft='' WHERE space=? AND thread=?", [item.space, fromBlank ? '' : item.thread]);
    });
  }

  update(item: QueueMessage): void {
    this.assertOwner(item);
    this.db.run('UPDATE message_queue SET body=? WHERE id=? AND space=? AND thread=?',
      [JSON.stringify(item), item.id, item.space, item.thread]);
  }

  remove(item: QueueMessage): void {
    this.assertOwner(item);
    this.db.write(() => {
      this.files.withdraw(item.thread, item.id);
      this.db.run('DELETE FROM message_queue WHERE id=? AND space=? AND thread=?', [item.id, item.space, item.thread]);
    });
  }

  begin(task: ChatTask): void {
    const item = task.item;
    this.assertOwner(item);
    const db = this.db;
    db.write(() => {
      if (!db.first('SELECT 1 FROM message_queue WHERE id=? AND space=? AND thread=?', [item.id, item.space, item.thread]) ||
        db.first('SELECT n FROM conversations WHERE id=? AND space=?', [item.thread, item.space]) !== String(task.question)) {
        throw new Error('Stale task');
      }
      if (item.files?.length) {
        this.files.begin(item.thread, item.id, item.files, task.question);
      }
      db.run('DELETE FROM message_queue WHERE id=? AND space=? AND thread=?', [item.id, item.space, item.thread]);
      db.append(scopedThread(item.thread, item.config.base, task.turns), false);
      db.run('INSERT INTO chat_tasks VALUES(?,?,?,?,?,?,?,?)',
        [item.id, item.space, item.thread, 'running', task.question, -1, '', task.started]);
      if (task.job) { this.jobs.create(task.job); }
    });
  }

  checkpoint(task: ChatTask): void {
    const item = task.item;
    this.assertOwner(item);
    this.db.run("UPDATE chat_tasks SET fragment=? WHERE id=? AND space=? AND state='running'",
      [task.partial, item.id, item.space]);
    const calc = task.runner?.calc;
    if (calc?.research.active && !task.files) {
      this.db.run('INSERT OR REPLACE INTO financial_jobs VALUES(?,?,?,?,?,?,?)',
        [item.id, item.space, item.thread, task.question, task.stage, item.config.model, JSON.stringify(calc.cards)]);
    }
    task.checkpoint = Date.now();
  }

  finish(task: ChatTask, status: string, c: ConversationState, unread: boolean): ReplyLink | undefined {
    const item = task.item;
    this.assertOwner(item);
    const db = this.db;
    const pos = task.turns.length > task.question + 1 ? task.question + 1 : -1;
    const notify = status === 'done' && unread && pos >= 0;
    db.write(() => {
      if (!db.first("SELECT 1 FROM chat_tasks WHERE id=? AND space=? AND state=? AND thread=?",
        [item.id, item.space, task.job ? 'reading' : 'running', item.thread]) ||
        db.first('SELECT n FROM conversations WHERE id=? AND space=?', [item.thread, item.space]) !== String(task.question + 1)) {
        throw new Error('Duplicate or expired completion');
      }
      if (pos >= 0) {
        db.append(scopedThread(item.thread, item.config.base, task.turns), false);
      }
      if (task.job) { this.jobs.finish(task.job); }
      db.run('DELETE FROM financial_jobs WHERE task=? AND space=?', [item.id, item.space]);
      db.run("UPDATE chat_tasks SET state=?,answer=?,fragment='' WHERE id=? AND space=?",
        [status, pos, item.id, item.space]);
      this.state(c);
      if (notify) {
        db.run('INSERT INTO task_notifications(task,space,thread,pos,unread,delivery) VALUES(?,?,?,?,1,?)',
          [item.id, item.space, item.thread, pos, 'local']);
      }
    });
    return notify ? this.lookup(item.id) : undefined;
  }

  lookup(token: string): ReplyLink | undefined {
    const row = this.db.rows('SELECT n.id,n.task,n.thread,n.pos FROM task_notifications n ' +
      'JOIN conversations c ON c.space=n.space AND c.id=n.thread WHERE n.space=? AND n.task=? AND n.pos<c.n',
      [this.db.space, token])[0];
    return row ? this.link(row) : undefined;
  }

  private link(row: string[]): ReplyLink {
    const link = new ReplyLink();
    link.id = Number(row[0]);
    link.task = row[1];
    link.thread = row[2];
    link.pos = Number(row[3]);
    return link;
  }

  markRead(thread: string, through: number): void {
    this.db.run('UPDATE task_notifications SET unread=0 WHERE space=? AND thread=? AND pos<=?',
      [this.db.space, thread, through]);
  }

  delivered(link: ReplyLink, result: string): void {
    this.db.run('UPDATE task_notifications SET delivery=? WHERE space=? AND id=? AND task=?',
      [result, this.db.space, link.id, link.task]);
  }

  resolve(thread: string): void {
    this.db.run("UPDATE chat_tasks SET state='acknowledged' WHERE space=? AND thread=? AND state='unknown'",
      [this.db.space, thread]);
  }

  // Never replay an HTTP call after process loss. Persist the last *visible* checkpoint as incomplete.
  private interrupted(get: (thread: string) => ConversationState): void {
    const db = this.db;
    db.rows("SELECT t.id,t.thread,t.question,t.fragment,c.base FROM chat_tasks t JOIN conversations c " +
      "ON t.thread=c.id AND t.space=c.space WHERE t.space=? AND t.state='running'", [db.space]).forEach((row: string[]) => {
      const pos = Number(row[2]);
      db.write(() => {
        const turns = db.readTurns(row[1]);
        let answerPos = -1;
        const saved = db.first('SELECT body FROM financial_jobs WHERE task=? AND space=? AND thread=?', [row[0], db.space, row[1]]);
        const cards: CalculationCardData[] = saved ? JSON.parse(saved) as CalculationCardData[] : [];
        if ((row[3] || cards.length) && turns.length === pos + 1 && turns[pos]?.role === 'user') {
          const answer = new Turn('assistant', row[3] || '研究中断，已保留完成的计算。上次请求结果未知。');
          if (cards.length) { answer.calculations = cards; }
          answer.successful = false;
          answer.mode = 'private';
          answer.at = Date.now();
          answer.interrupted = 'unknown';
          turns.push(answer);
          answerPos = pos + 1;
          db.append(scopedThread(row[1], row[4], turns), false);
        }
        db.run('DELETE FROM financial_jobs WHERE task=? AND space=?', [row[0], db.space]);
        db.run("UPDATE chat_tasks SET state='unknown',fragment='',answer=? WHERE id=? AND space=?",
          [answerPos, row[0], db.space]);
      });
    });
    db.rows("SELECT thread,question FROM chat_tasks WHERE space=? AND state='unknown' ORDER BY started",
      [db.space]).forEach((row: string[]) => {
      const c = get(row[0]);
      c.unknown = Number(row[1]);
      c.issue = '上次请求的执行结果未知，未自动重发。';
    });
  }

  restore(config: Settings, get: (thread: string) => ConversationState): void {
    const db = this.db;
    db.rows('SELECT thread,draft,anchor,offset,follow,paused FROM conversation_state WHERE space=?',
      [db.space]).forEach((row: string[]) => {
      const c = get(row[0]);
      c.draft = row[1];
      c.anchor = Number(row[2]) || 0;
      c.offset = Number(row[3]) || 0;
      c.follow = row[4] !== '0';
      c.queue.paused = row[5];
    });
    db.rows("SELECT DISTINCT thread FROM attachment_refs WHERE space=? AND owner='draft'", [db.space])
      .forEach((r: string[]) => { get(r[0]).files = this.files.refs(r[0]); });
    this.interrupted(get);
    this.jobs.restore(config, get);
    db.rows('SELECT id,thread,body FROM message_queue WHERE space=? ORDER BY priority,rowid',
      [db.space]).forEach((row: string[]) => {
      const c = get(row[1]);
      try {
        const q = JSON.parse(row[2]) as QueueMessage;
        if (row[0] !== q.id || row[1] !== q.thread || db.space !== q.space || !canStoreText(q.text, '') ||
          (!q.text.trim() && !q.files?.length) || q.thread === TEMPORARY_ID || !q.config || q.config.base !== config.base) {
          throw new Error('Invalid queue item');
        }
        q.files = cloneRefs(q.files ?? []);
        this.files.validate(q.thread, q.files);
        if (!sameRefs(q.files, this.files.refs(q.thread, q.id))) { throw new Error('Missing file'); }
        c.queue.items.push(q);
        c.queue.paused = endpoint(q.config) !== endpoint(config) ? '请先切回原接口协议' :
          (c.queue.paused || '重新打开后，请确认继续队列');
      } catch {
        c.issue = '有一条排队消息无法读取，已跳过。';
      }
    });
    db.rows('SELECT id,task,thread,pos FROM task_notifications WHERE space=? AND unread=1 ORDER BY id',
      [db.space]).forEach((r: string[]) => { get(r[2]).unread.push(this.link(r)); });
  }
}

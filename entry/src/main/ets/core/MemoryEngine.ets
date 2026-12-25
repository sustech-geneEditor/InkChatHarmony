import { MemoryDatabase } from './MemoryDatabase';
import { MemoryStore, ChangeSet, Change } from './MemoryStore';
import { MemoryLearner } from './MemoryLearner';
import { MemoryRetriever, RecallPlan } from './MemoryRetriever';
import { LocalVectors } from './LocalVectors';
import { MemorySummarizer } from './MemorySummarizer';
import { Settings, Turn } from './Chat';

export class MemoryEngine {
  private db: MemoryDatabase;
  private store: MemoryStore;
  private learner: MemoryLearner;
  private timer: number = -1;
  private epoch: number = 0;
  retriever: MemoryRetriever;
  vectors: LocalVectors;
  summarizer: MemorySummarizer;
  changed: () => void = () => {};

  constructor(db: MemoryDatabase, store: MemoryStore) {
    this.db = db;
    this.store = store;
    this.learner = new MemoryLearner(db);
    this.retriever = new MemoryRetriever(db);
    this.vectors = new LocalVectors(db);
    this.summarizer = new MemorySummarizer(db);
  }

  cancel(): void {
    this.epoch++;
    clearTimeout(this.timer);
    this.vectors.stop();
    this.summarizer.cancel();
  }

  // Commit evidence, the profile and the pending marker together. Never summarize migrated text.
  private index(thread: string, pos: number, user: Turn, answer: Turn, key: string, old: boolean,
    blocked: string[], allowJob: boolean): ChangeSet {
    const learned = this.learner.index(thread, pos, user, answer, key, old, blocked, allowJob);
    const plan = this.learner.apply(this.store, learned, key, old);
    if (plan.changes.length && !this.store.apply(plan, true)) {
      throw new Error('Cannot save learned memory');
    }
    return plan;
  }

  backfill(limit: number, key: string = ''): number {
    if (!this.store.enabled() || !this.store.snapshot().automatic) {
      return 0;
    }
    const rows = this.db.rows('SELECT m.thread,q.pos,q.body,m.body FROM messages m JOIN conversations c ON c.id=m.thread ' +
      'JOIN messages q ON q.thread=m.thread AND q.pos=m.pos-1 WHERE c.space=? AND m.pending IN (1,2) ' +
      'ORDER BY m.pending DESC,c.touched DESC,m.pos DESC LIMIT ?', [this.db.space, limit]);
    if (rows.length) {
      const blocks = this.db.exclusions();
      try {
        this.db.write(() => {
          rows.forEach((row: string[]) => {
            this.index(row[0], Number(row[1]), JSON.parse(row[2]) as Turn, JSON.parse(row[3]) as Turn,
              key, true, blocks, false);
          });
        });
      } catch {
        this.store.reload();
        throw new Error('Cannot index history');
      }
      this.changed();
    }
    return rows.length;
  }

  schedule(): void {
    clearTimeout(this.timer);
    if (!this.store.enabled()) {
      return;
    }
    this.vectors.schedule();
    if (!this.store.snapshot().automatic) {
      return;
    }
    this.timer = setTimeout(() => {
      try {
        if (this.backfill(8) === 8) {
          this.schedule();
        } else {
          this.vectors.schedule();
        }
      } catch {
        this.store.warning = '历史整理暂停，稍后重试。';
        this.changed();
      }
    }, 100);
  }

  async prepare(question: string, current: string, key: string, picked: string): Promise<RecallPlan> {
    if (!this.store.enabled()) {
      return new RecallPlan();
    }
    const epoch = this.epoch;
    this.backfill(5, key);
    const scores = await this.vectors.rank(question);
    if (epoch !== this.epoch || !this.store.enabled()) {
      return new RecallPlan();
    }
    return this.retriever.retrieve(this.store.snapshot(), question, current, key, Date.now(), picked, scores);
  }

  learn(thread: string, turns: Turn[], config: Settings, key: string): ChangeSet {
    const pos = turns.length - 2;
    const scope = this.store.snapshot();
    if (!this.store.enabled() || !scope.automatic || pos < 0 || !turns[pos + 1].successful ||
      turns[pos].mode !== 'ordinary' || turns[pos + 1].mode !== 'ordinary') {
      return new ChangeSet();
    }
    let plan = new ChangeSet();
    try {
      this.db.write(() => {
        plan = this.index(thread, pos, turns[pos], turns[pos + 1], key, false, this.db.exclusions(), scope.summarize);
      });
    } catch {
      this.store.reload();
      throw new Error('Cannot update memory');
    }
    this.schedule();
    if (scope.summarize) {
      try {
        this.summarizer.start(config, key);
      } catch {
        this.summarizer.cancel();
        this.summarizer.lastIssue = '整理已暂停，本机检索仍然可用。';
      }
    }
    return plan;
  }


  undo(plan: ChangeSet): boolean {
    this.cancel();
    try {
      this.db.write(() => {
        if (!this.store.undo(plan)) {
          throw new Error('Stale change');
        }
        plan.changes.forEach((change: Change) => this.db.suppress(change.after));
        this.db.prune(plan.base);
      });
      this.store.reload();
      return true;
    } catch {
      plan.saved = true;
      this.store.reload();
      return false;
    }
  }
}

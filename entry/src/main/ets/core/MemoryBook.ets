import { util } from '@kit.ArkTS';
import { MemoryDatabase } from './MemoryDatabase';
import { MemoryScope, Note, normalizedNote, classifyNote } from './MemoryPolicy';
import { recallTerms, safeSlice } from './MemoryLearner';
import { ClockStamp, validTime } from './TimeContext';

export const KINDS: string[] = ['user', 'feedback', 'project', 'reference'];

export class Topic {
  id: string = '';
  version: number = 1;
  type: string = 'project';
  title: string = '';
  description: string = '';
  aliases: string[] = [];
  content: string = '';
  evidence: string = '';
  mid: string = '';
  source: string = 'auto';
  profile: boolean = false;
  pinned: boolean = false;
  locked: boolean = false;
  updated: number = 0;
  sourceTime?: ClockStamp;
  linked: boolean = false;
}

export function topicLabel(type: string): string {
  return ['关于我', '偏好与反馈', '项目与进展', '参考资料'][KINDS.indexOf(type)] || '其他';
}

// Domain vocabulary supplements aliases chosen by the model. Match whole concepts before bigrams.
const VOCABULARY: string[][] = [
  ['股票', '个股', '公司', '那只股', '标的', '那家', '股价', '财报', '现金流', '估值', '持仓', '净利润'],
  ['旅行', '出游', '行程', '旅游', '出行', '目的地', '徒步', '游玩', '机票'],
  ['阅读', '书单', '读书', '那本', '哪本书', '图书', '书籍', '小说'],
  ['搜索', '检索', '上网', '联网', '查证', '网页', '查询'],
  ['限制', '上限', '最多', '几次', '次数', '多少次', '两次'],
  ['讲解', '解释', '讲清楚', '说明', '讲技术', '讲概念', '原理'],
  ['例子', '举例', '示例', '案例', '实例'],
  ['简短', '简洁', '精简', '简明', '简要'],
  ['名字', '称呼', '姓名', '叫什么', '叫我'],
  ['毕业设计', '毕设', '毕业论文', '论文'],
  ['进度', '进展', '下一步', '做到哪', '接下来']
];

export function topicWords(text: string): string[] {
  const clean = text.replace(/上次|之前|以前|上回|我们|那个|当时|帮我|关注的|是多少|是什么|还记得|提到的|怎么了|怎么样|现在|最近|能不能|请问|哪一个/g, ' ');
  const keys = new Set<string>(recallTerms(clean, 160));
  VOCABULARY.forEach((group: string[], n: number) => {
    if (group.some((v: string): boolean => clean.includes(v))) {
      keys.add('~' + n);
    }
  });
  return Array.from(keys);
}

export function expandHistory(query: string): string[] {
  const terms = new Set<string>(recallTerms(query, 24));
  VOCABULARY.forEach((group: string[]) => {
    if (group.some((v: string): boolean => query.includes(v))) {
      group.forEach((v: string) => { terms.add(v.slice(0, 2)); });
    }
  });
  return Array.from(terms);
}

const BOOK_TABLES = ['memory_documents', 'memory_items', 'memory_revisions', 'memory_terms', 'memory_sources'];
const BOOK_SELECT = 'SELECT i.body FROM memory_documents d JOIN memory_items i ON d.space=i.space AND d.id=i.id ';

export class MemoryBook {
  private db: MemoryDatabase;
  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  get(id: string): Topic | undefined {
    const value = this.db.first('SELECT body FROM memory_items WHERE space=? AND id=?', [this.db.space, id]);
    return value ? JSON.parse(value) as Topic : undefined;
  }

  origin(d: Topic): ClockStamp | undefined {
    if (d.sourceTime) { return d.sourceTime; }
    if (!d.mid) { return undefined; }
    const at = Number(this.db.first('SELECT at FROM episodes WHERE space=? AND mid=?', [this.db.space, d.mid]));
    return validTime(at) ? new ClockStamp(at) : undefined;
  }

  recent(limit: number = 30, pins: boolean = true): Topic[] {
    return this.db.rows(BOOK_SELECT + 'WHERE d.space=? ORDER BY ' + (pins ? 'd.pinned DESC,' : '') +
      'd.touched DESC,d.rowid DESC LIMIT ?', [this.db.space, limit]).map((r: string[]): Topic => JSON.parse(r[0]) as Topic);
  }

  versions(id: string): Topic[] {
    return this.db.rows('SELECT body FROM memory_revisions WHERE space=? AND id=? ORDER BY version DESC LIMIT 20',
      [this.db.space, id]).map((r: string[]): Topic => JSON.parse(r[0]) as Topic);
  }

  search(query: string, limit: number = 5, scores: Map<string, number> = new Map<string, number>()): Topic[] {
    const words = topicWords(query);
    const pool = new Map<string, Topic>();
    if (words.length) {
      const marks = words.map((): string => '?').join(',');
      const sql = BOOK_SELECT + 'JOIN memory_terms t ON t.id=d.id AND t.space=d.space WHERE d.space=? AND t.term IN (' +
        marks + ') GROUP BY d.id ORDER BY COUNT(*) DESC,d.touched DESC LIMIT 80';
      this.db.rows(sql, [this.db.space].concat(words)).forEach((row: string[]) => {
        const d = JSON.parse(row[0]) as Topic;
        pool.set(d.id, d);
      });
    }
    const semantic = new Map<string, number>();
    scores.forEach((score: number, mid: string) => {
      if (score >= 0.8 && semantic.size < 12) {
        this.db.rows(BOOK_SELECT + 'JOIN memory_sources s ON s.id=d.id AND s.space=d.space AND s.version=d.version ' +
          'WHERE s.space=? AND s.mid=?', [this.db.space, mid]).forEach((row: string[]) => {
          const d = JSON.parse(row[0]) as Topic;
          pool.set(d.id, d);
          semantic.set(d.id, score);
        });
      }
    });
    const rank = new Map<string, number>();
    const needle = normalizedNote(query);
    pool.forEach((d: Topic) => {
      const labels = [d.title].concat(d.aliases);
      const full = normalizedNote(labels.join(' ') + d.description + d.content);
      const terms = new Set<string>(topicWords(labels.join(' ') + ' ' + d.description + ' ' + d.content));
      let value = (semantic.get(d.id) ?? 0) * 14;
      if (needle && full.includes(needle)) {
        value += 30;
      }
      labels.forEach((v: string) => {
        if (v.length >= 2 && needle.includes(normalizedNote(v))) {
          value += 30;
        }
      });
      words.forEach((w: string) => {
        if (terms.has(w)) {
          value += w.startsWith('~') ? 9 : (w.length > 2 ? 10 : 4);
        }
      });
      rank.set(d.id, value);
    });
    return Array.from(pool.values()).filter((d: Topic): boolean => (rank.get(d.id) ?? 0) >= 8)
      .sort((a: Topic, b: Topic): number => (rank.get(b.id) ?? 0) - (rank.get(a.id) ?? 0) || b.updated - a.updated).slice(0, limit);
  }

  private project(note: Note): Topic {
    const d = new Topic();
    d.profile = true;
    d.linked = !!note.linked;
    d.id = note.id;
    d.type = /^(answer|algorithm|concept|code)\./.test(note.topic) ? 'feedback' : 'user';
    d.source = note.source;
    d.pinned = note.pinned;
    d.locked = !!note.locked;
    d.updated = note.updatedAt;
    d.sourceTime = note.sourceTime;
    d.version = note.version;
    d.content = note.text;
    d.description = note.text;
    d.title = note.topic === 'profile.name' ? '称呼' : safeSlice(note.text, 24);
    return d;
  }

  // The editable 2.x profile remains authoritative. Its directory projection is updated in the same transaction.
  sync(scope: MemoryScope): void {
    const known = new Map<string, number>();
    this.db.rows('SELECT id,version FROM memory_documents WHERE space=? AND profile=1', [this.db.space])
      .forEach((row: string[]) => { known.set(row[0], Number(row[1])); });
    scope.notes.forEach((note: Note) => {
      if (known.get(note.id) !== note.version) {
        this.put(this.project(note));
      }
      known.delete(note.id);
    });
    known.forEach((version: number, id: string) => this.drop(id));
  }

  private put(d: Topic): void {
    const space = this.db.space;
    const previous = this.get(d.id);
    if (previous) {
      this.db.run('INSERT OR REPLACE INTO memory_revisions VALUES(?,?,?,?)',
        [space, d.id, previous.version, JSON.stringify(previous)]);
    }
    this.db.run('INSERT OR REPLACE INTO memory_documents VALUES(?,?,?,?,?,?,?,?)',
      [space, d.id, d.version, d.type, d.title, d.pinned ? 1 : 0, d.updated, d.profile ? 1 : 0]);
    this.db.run('INSERT OR REPLACE INTO memory_items VALUES(?,?,?)', [space, d.id, JSON.stringify(d)]);
    this.db.run('DELETE FROM memory_terms WHERE space=? AND id=?', [space, d.id]);
    const values: string[] = [];
    const marks: string[] = [];
    topicWords(d.title + ' ' + d.aliases.join(' ') + ' ' + d.description + ' ' + d.content).forEach((term: string) => {
      marks.push('(?,?,?)');
      values.push(space, term, d.id);
    });
    if (marks.length) {
      this.db.run('INSERT OR IGNORE INTO memory_terms VALUES' + marks.join(','), values);
    }
    if (d.mid) {
      this.db.run('INSERT INTO memory_sources VALUES(?,?,?,?)', [space, d.id, d.version, d.mid]);
    }
  }

  save(d: Topic, expected: number, base: string): void {
    this.db.write(() => {
      const old = this.get(d.id);
      if ((old?.version ?? 0) !== expected || (expected && old?.profile !== d.profile)) {
        throw new Error('Memory version changed');
      }
      if (!d.id) {
        d.id = 'm-' + util.generateRandomUUID(true);
      }
      d.version = expected + 1;
      d.updated = Date.now();
      if (d.profile) {
        const scope = this.db.loadProfile(base);
        const n = scope.notes.find((note: Note): boolean => note.id === d.id);
        if (!n || n.version !== expected) {
          throw new Error('Stale profile');
        }
        if (n.text !== d.content) {
          n.text = d.content;
          n.topic = classifyNote(d.content);
          n.source = 'manual';
          n.linked = false;
          n.inferred = false;
        }
        n.version = d.version;
        n.updatedAt = d.updated;
        n.sourceTime = d.sourceTime;
        n.pinned = d.pinned;
        n.locked = d.locked;
        this.db.saveProfile(scope);
      } else {
        this.put(d);
      }
    });
  }

  private drop(id: string): void {
    BOOK_TABLES.forEach((name: string) => this.db.run('DELETE FROM ' + name + ' WHERE space=? AND id=?', [this.db.space, id]));
  }

  clear(): void {
    BOOK_TABLES.forEach((name: string) => this.db.run('DELETE FROM ' + name + ' WHERE space=?', [this.db.space]));
  }

  remove(id: string, version: number, base: string): void {
    this.db.write(() => {
      const d = this.get(id);
      if (!d || d.version !== version) {
        throw new Error('Stale topic');
      }
      if (d.profile) {
        const note = this.db.loadProfile(base).notes.find((n: Note): boolean => n.id === id);
        if (note) {
          this.db.forget(base, note);
        }
        return;
      }
      const mids = this.db.rows('SELECT DISTINCT mid FROM memory_sources WHERE space=? AND id=?', [this.db.space, id]);
      this.drop(id);
      // A shared utterance must disappear from history without deleting its other independent conclusions.
      mids.forEach((row: string[]) => this.db.eraseEvidence(row[0], false));
      this.db.prune(base);
    });
  }

  // Legacy auto-profile revisions were linked through the evidence table, not a document source ID.
  purgeLegacy(values: string[]): void {
    if (!values.length) {
      return;
    }
    this.db.rows('SELECT r.id,r.version,r.body FROM memory_revisions r JOIN memory_documents d ON ' +
      'd.space=r.space AND d.id=r.id WHERE d.space=? AND d.profile=1', [this.db.space]).forEach((row: string[]) => {
      const old = JSON.parse(row[2]) as Topic;
      if (old.linked && values.includes(normalizedNote(old.content))) {
        this.db.run('DELETE FROM memory_revisions WHERE space=? AND id=? AND version=?', [this.db.space, row[0], Number(row[1])]);
      }
    });
  }

  detach(mids: string[]): void {
    const affected = new Map<string, string[]>();
    const removed = new Set<string>(mids);
    mids.forEach((mid: string) => {
      this.db.rows('SELECT DISTINCT id FROM memory_sources WHERE space=? AND mid=?', [this.db.space, mid])
        .forEach((row: string[]) => { affected.set(row[0], (affected.get(row[0]) ?? []).concat([mid])); });
    });
    affected.forEach((links: string[], id: string) => {
      const d = this.get(id);
      if (d && removed.has(d.mid)) {
        const previous = this.versions(id).find((v: Topic): boolean => !removed.has(v.mid));
        if (previous) {
          previous.version = d.version + 1;
          previous.updated = Date.now();
          this.put(previous);
        } else {
          this.drop(id);
        }
      }
      links.forEach((mid: string) => {
        this.db.run('DELETE FROM memory_revisions WHERE space=? AND id=? AND version IN ' +
          '(SELECT version FROM memory_sources WHERE space=? AND id=? AND mid=?)',
          [this.db.space, id, this.db.space, id, mid]);
        this.db.run('DELETE FROM memory_sources WHERE space=? AND id=? AND mid=?', [this.db.space, id, mid]);
      });
    });
  }
}

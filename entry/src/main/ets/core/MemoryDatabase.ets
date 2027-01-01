import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Settings, Turn, Thread } from './Chat';
import { validTime } from './TimeContext';
import { Archive, loadArchive } from './Archive';
import { readMemory, ProfileStorage } from './MemoryStore';
import { MemoryScope, Note, normalizedNote } from './MemoryPolicy';
import { validConnectionId } from './CredentialStore';
import { MemoryBook } from './MemoryBook';
import { FILE_SCHEMA, FORGET_FILES, FILE_READING_SCHEMA } from './files/FileSchema';
import { cloneRefs } from './files/FileTypes';
import type { CalculationCardData } from './finance/CalculationSession';
import { TASK_SCHEMA } from './tasks/TaskSchema';
import { restoreSearch } from './WebSearch';

const SCHEMA: string[] = [
  'CREATE TABLE IF NOT EXISTS app_state(k TEXT PRIMARY KEY,v TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS conversations(id TEXT PRIMARY KEY,space TEXT,base TEXT,title TEXT,touched INTEGER,n INTEGER)',
  'CREATE INDEX IF NOT EXISTS history_order ON conversations(space,touched DESC)',
  'CREATE TABLE IF NOT EXISTS messages(mid TEXT PRIMARY KEY,thread TEXT,pos INTEGER,at INTEGER,body TEXT,pending INTEGER,UNIQUE(thread,pos))',
  'CREATE INDEX IF NOT EXISTS backfill ON messages(pending,thread,pos)',
  'CREATE TABLE IF NOT EXISTS memories(space TEXT PRIMARY KEY,doc TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS episodes(mid TEXT PRIMARY KEY,space TEXT,thread TEXT,pos INTEGER,at INTEGER,topic TEXT,excerpt TEXT,digest TEXT DEFAULT \'\',embedding TEXT DEFAULT \'\')',
  'CREATE INDEX IF NOT EXISTS activity ON episodes(space,at DESC)',
  'CREATE INDEX IF NOT EXISTS timeline ON episodes(thread,pos DESC)',
  'CREATE TABLE IF NOT EXISTS evidence(space TEXT,mid TEXT,topic TEXT,value TEXT,PRIMARY KEY(space,mid,topic,value))',
  'CREATE INDEX IF NOT EXISTS support ON evidence(space,value)',
  'CREATE TABLE IF NOT EXISTS search_index(space TEXT,term TEXT,mid TEXT,PRIMARY KEY(space,term,mid)) WITHOUT ROWID',
  'CREATE INDEX IF NOT EXISTS terms_by_id ON search_index(mid)',
  'CREATE TABLE IF NOT EXISTS memory_jobs(mid TEXT PRIMARY KEY,space TEXT,thread TEXT,tokens INTEGER,state INTEGER DEFAULT 0)',
  'CREATE INDEX IF NOT EXISTS queue ON memory_jobs(space,state,thread)',
  'CREATE TABLE IF NOT EXISTS memory_usage(id TEXT PRIMARY KEY,space TEXT,day TEXT,kind TEXT,estimate INTEGER,incoming INTEGER,outgoing INTEGER)',
  'CREATE INDEX IF NOT EXISTS meter ON memory_usage(day,kind)',
  'CREATE TABLE IF NOT EXISTS memory_documents(space TEXT,id TEXT,version INTEGER,kind TEXT,title TEXT,pinned INTEGER,touched INTEGER,profile INTEGER,PRIMARY KEY(space,id))',
  'CREATE INDEX IF NOT EXISTS memory_latest ON memory_documents(space,pinned DESC,touched DESC)',
  'CREATE TABLE IF NOT EXISTS memory_items(space TEXT,id TEXT,body TEXT,PRIMARY KEY(space,id))',
  'CREATE TABLE IF NOT EXISTS memory_revisions(space TEXT,id TEXT,version INTEGER,body TEXT,PRIMARY KEY(space,id,version))',
  'CREATE TABLE IF NOT EXISTS memory_sources(space TEXT,id TEXT,version INTEGER,mid TEXT,PRIMARY KEY(space,id,version,mid))',
  'CREATE INDEX IF NOT EXISTS memory_origins ON memory_sources(space,mid)',
  'CREATE TABLE IF NOT EXISTS memory_terms(space TEXT,term TEXT,id TEXT,PRIMARY KEY(space,term,id)) WITHOUT ROWID',
  'CREATE INDEX IF NOT EXISTS memory_vocab ON memory_terms(space,id)',
  'CREATE TABLE IF NOT EXISTS memory_tombstones(space TEXT,mid TEXT,PRIMARY KEY(space,mid))',
  'CREATE TABLE IF NOT EXISTS exclusions(space TEXT,term TEXT,PRIMARY KEY(space,term))',
  'CREATE TABLE IF NOT EXISTS last_activity(space TEXT,thread TEXT,mid TEXT,at INTEGER,PRIMARY KEY(space,thread))',
  'CREATE INDEX IF NOT EXISTS latest_activity ON last_activity(space,at DESC)'
];

export function memoryDay(time: number = Date.now()): string {
  const d = new Date(time);
  return d.getFullYear() + '-' + (d.getMonth() + 1).toString().padStart(2, '0') + '-' + d.getDate().toString().padStart(2, '0');
}

function diskTurn(raw: Turn, old: boolean): Turn {
  const t = new Turn(raw.role, raw.content);
  t.at = old ? 0 : raw.at;
  if (!old && raw.zone) { t.zone = raw.zone; }
  if (!old && raw.fileContext) {
    t.fileContext = true;
    if (raw.role === 'assistant' && Array.isArray(raw.fileSources)) {
      t.fileSources = raw.fileSources.filter((s: string): boolean => typeof s === 'string' && /^[a-f0-9-]{32,36}$/i.test(s)).slice(0, 10);
    }
    if (raw.fileAnchor?.id && raw.role === 'assistant') { t.fileAnchor = cloneRefs([raw.fileAnchor])[0]; }
  }
  t.mode = old ? (raw.search ? 'search' : 'legacy') : raw.mode;
  if (!old && raw.files?.length && raw.role === 'user') {
    t.files = cloneRefs(raw.files);
  }
  if (raw.role === 'assistant') {
    if (!old && raw.calculations?.length) { t.calculations = raw.calculations; }
    if (!old && raw.fileCitations?.length) {
      t.fileCitations = raw.fileCitations;
    }
    t.successful = raw.successful === true;
    if (raw.search) {
      t.search = restoreSearch(raw.search, t.content);
    }
    if (!old) {
      t.recalled = raw.recalled;
      t.noteIds = raw.noteIds;
      t.cost = raw.cost;
      t.written = raw.written;
      t.reads = raw.reads;
      t.interrupted = raw.interrupted;
    }
  }
  return t;
}

// All access is scoped to an app-only, encrypted S3 RDB. Never store credentials here.
export class MemoryDatabase implements ProfileStorage {
  private step: number = 0;
  private db: relationalStore.RdbStore;
  private depth: number = 0;
  private migration?: relationalStore.Transaction;
  space: string = '';
  warning: string = '';

  constructor(db: relationalStore.RdbStore) {
    this.db = db;
  }

  static async open(context: common.UIAbilityContext): Promise<MemoryDatabase> {
    const config: relationalStore.StoreConfig = {
      name: 'inkchat-v2.db', securityLevel: relationalStore.SecurityLevel.S3, encrypt: true
    };
    const db = await relationalStore.getRdbStore(context, config);
    const result = new MemoryDatabase(db);
    try {
      for (let i = 0; i < SCHEMA.length; i++) {
        result.step = i + 1;
        await db.executeSql(SCHEMA[i]);
      }
      await result.migrate(context.filesDir);
      hilog.info(0x0001, 'InkStore', 'archive-ready');
      return result;
    } catch (error) {
      const number = (error as BusinessError).code;
      hilog.error(0x0001, 'InkStore', 'stage=%{public}d code=%{public}d', result.step,
        Number.isInteger(number) ? number : 0);
      await db.close();
      throw new Error('Cannot initialize encrypted archive');
    }
  }

  close(): void {
    this.db.close().catch(() => {});
  }

  run(sql: string, args: relationalStore.ValueType[] = []): void {
    if (this.migration) {
      this.migration.executeSync(sql, args);
    } else {
      this.db.executeSync(sql, args);
    }
  }

  blob(sql: string, args: relationalStore.ValueType[]): Uint8Array {
    const result = this.db.querySqlSync(sql, args);
    try {
      if (!result.goToNextRow() || result.isColumnNull(0)) {
        throw new Error('附件数据缺失。');
      }
      return result.getBlob(0);
    } finally {
      result.close();
    }
  }

  rows(sql: string, args: relationalStore.ValueType[] = []): string[][] {
    const result = this.migration ? this.migration.querySqlSync(sql, args) : this.db.querySqlSync(sql, args);
    const rows: string[][] = [];
    try {
      const size = result.columnCount;
      while (result.goToNextRow()) {
        const row: string[] = [];
        for (let i = 0; i < size; i++) {
          row.push(result.isColumnNull(i) ? '' : result.getString(i));
        }
        rows.push(row);
      }
    } finally {
      result.close();
    }
    return rows;
  }

  first(sql: string, args: relationalStore.ValueType[] = []): string {
    const result = this.rows(sql, args);
    return result.length ? result[0][0] : '';
  }

  write(action: () => void): void {
    if (this.depth || this.migration) {
      action();
      return;
    }
    this.db.beginTransaction();
    this.depth++;
    try {
      action();
      this.db.commit();
    } catch (error) {
      this.db.rollBack();
      throw error as Error;
    } finally {
      this.depth--;
    }
  }

  private value(key: string): string {
    return this.first('SELECT v FROM app_state WHERE k=?', [key]);
  }

  private put(key: string, value: string): void {
    this.run('INSERT OR REPLACE INTO app_state(k,v) VALUES(?,?)', [key, value]);
  }

  // ArkData store queries can use a separate reader and see only committed rows.
  // During initialization no other caller has access to this instance.
  private async importVerified(action: () => void): Promise<void> {
    if (deviceInfo.sdkApiVersion < 14) {
      this.write(action);
      return;
    }
    const transaction = await this.db.createTransaction();
    this.migration = transaction;
    try {
      action();
      await transaction.commit();
    } catch (error) {
      await transaction.rollback();
      throw error as Error;
    } finally {
      this.migration = undefined;
    }
  }

  private async migrate(dir: string): Promise<void> {
    this.step = 20;
    const version = this.value('schema');
    if (version && version !== '2') {
      throw new Error('Unsupported archive');
    }
    if (!version) {
      this.step = 21;
      const legacy = loadArchive(dir);
      this.step = 22;
      const old = readMemory(dir);
      this.step = 23;
      await this.importVerified(() => {
        this.step = 24;
        if (this.value('schema')) {
          return;
        }
        old.scopes.forEach((s: MemoryScope) => {
          // A v1 opt-in covered local preferences only, with no paid background requests.
          if (s.enabled) {
            s.summarize = false;
          }
          const doc = JSON.stringify(s);
          this.step = 25;
          this.run('INSERT INTO memories(space,doc) VALUES(?,?)', [s.base, doc]);
          this.step = 26;
          if (this.first('SELECT doc FROM memories WHERE space=?', [s.base]) !== doc) {
            this.step = 27;
            throw new Error('Profile mismatch');
          }
        });
        this.step = 28;
        legacy.threads.forEach((item: Thread, index: number) => {
          if (!item.id || !item.base) {
            throw new Error('Unscoped legacy conversation');
          }
          this.run('INSERT INTO conversations VALUES(?,?,?,?,?,?)',
            [item.id, item.base, item.base, item.title, legacy.threads.length - index, item.turns.length]);
          const oldTurns = item.turns;
          for (let i = 0; i < oldTurns.length; i++) {
            const t = diskTurn(oldTurns[i], true);
            const pending = i > 0 && t.role === 'assistant' && !!t.successful && !t.search &&
              oldTurns[i - 1].role === 'user';
            this.insert(item.id, i, t, pending ? 1 : 0);
          }
          const check = this.readTurns(item.id, item.base);
          if (check.length !== oldTurns.length || check.some((turn: Turn, n: number): boolean =>
            JSON.stringify(turn) !== JSON.stringify(diskTurn(oldTurns[n], true)))) {
            throw new Error('History mismatch');
          }
        });
        this.step = 29;
        this.settings(legacy.config, legacy.connectionId ?? '', legacy.resumeId ?? legacy.threads[0]?.id ?? '',
          legacy.config.base);
        this.step = 30;
        if (Number(this.first('SELECT COUNT(*) FROM conversations')) !== legacy.threads.length ||
          this.value('config') !== JSON.stringify(new Settings(legacy.config.base, legacy.config.model,
            legacy.config.responses, legacy.config.stream))) {
          this.step = 31;
          throw new Error('Migration failed');
        }
        this.step = 32;
        if (this.value('connection') !== (legacy.connectionId ?? '') ||
          this.value('resume') !== (legacy.resumeId ?? legacy.threads[0]?.id ?? '')) {
          this.step = 33;
          throw new Error('Connection mismatch');
        }
        this.step = 34;
        this.upgradeMemory();
        this.put('schema', '2');
        this.put('cleanup', 'needed');
      });
      if (this.value('schema') !== '2') {
        throw new Error('Archive not committed');
      }
    }
    if (!this.value('memorySchema')) {
      await this.importVerified(() => this.upgradeMemory());
    }
    if (this.value('memorySchema') !== '3') {
      throw new Error('Unsupported memory format');
    }
    if (!this.value('taskSchema')) {
      this.step = 38;
      this.write(() => {
        TASK_SCHEMA.forEach((sql: string) => this.run(sql));
        this.put('taskSchema', '1');
      });
    }
    if (this.value('taskSchema') !== '1') {
      throw new Error('Unsupported task format');
    }
    if (!this.value('financeSchema')) {
      this.write(() => {
        this.run('CREATE TABLE IF NOT EXISTS financial_jobs(task TEXT PRIMARY KEY,space TEXT,thread TEXT,position INTEGER,stage TEXT,model TEXT,body TEXT)');
        ['calculation_results','calculation_evidence','market_snapshots','financial_assumptions','chart_snapshots'].forEach((table: string) => {
          this.run('CREATE TABLE IF NOT EXISTS ' + table + '(space TEXT,thread TEXT,position INTEGER,ref TEXT,body TEXT,PRIMARY KEY(space,thread,position,ref))');
        });
        this.put('financeSchema','1');
      });
    }
    this.step = 39;
    if (!this.value('fileSchema')) {
      this.write(() => {
        FILE_SCHEMA.forEach((sql: string) => this.run(sql));
        this.put('fileSchema', '1');
      });
    }
    if (this.value('fileSchema') === '1') {
      this.write(() => {
        FILE_READING_SCHEMA.forEach((sql: string) => this.run(sql));
        this.put('fileSchema', '2');
      });
    }
    if (this.value('fileSchema') !== '2') {
      throw new Error('Unsupported file format');
    }
    // A process may have exited between chunk writes and publishing the draft reference.
    this.write(() => {
      this.run('DELETE FROM attachment_chunks WHERE NOT EXISTS (SELECT 1 FROM attachments a WHERE a.id=attachment_chunks.id)');
      this.run('DELETE FROM attachment_pages WHERE NOT EXISTS (SELECT 1 FROM attachments a WHERE a.id=attachment_pages.id)');
    });
    // A committed marker is authoritative even if cleanup was interrupted. Never import twice.
    this.step = 35;
    if (this.value('cleanup') === 'needed' && this.value('schema') === '2') {
      this.step = 36;
      this.archive();
      try {
        const names: string[] = ['memory-v1.json.tmp', 'inkchat.json.tmp', 'memory-v1.json', 'inkchat.json'];
        names.forEach((name: string) => {
          const path = dir + '/' + name;
          if (fs.accessSync(path)) {
            fs.unlinkSync(path);
          }
        });
        this.put('cleanup', 'done');
      } catch {
        this.warning = '加密存档已生效。旧文件清理未完成，下次启动会重试。';
      }
    }
  }

  private upgradeMemory(): void {
    // v2 lacks reliable deletion markers. Never backfill unindexed conversations on upgrade.
    this.run('UPDATE messages SET pending=0 WHERE pending<>0');
    this.run('DELETE FROM memory_jobs');
    this.rows('SELECT space,doc FROM memories').forEach((row: string[]) => {
      const scope = JSON.parse(row[1]) as MemoryScope;
      this.space = row[0];
      scope.summarize = false;
      this.saveProfile(scope);
      if (Number(this.first('SELECT COUNT(*) FROM memory_documents WHERE space=? AND profile=1', [this.space])) !== scope.notes.length) {
        throw new Error('Incomplete memory upgrade');
      }
    });
    this.space = '';
    this.put('memorySchema', '3');
  }

  hasData(): boolean {
    return !!this.first('SELECT 1 FROM memory_documents WHERE space=? LIMIT 1', [this.space]) ||
      !!this.first('SELECT 1 FROM episodes WHERE space=? LIMIT 1', [this.space]) ||
      !!this.first('SELECT 1 FROM last_activity WHERE space=? LIMIT 1', [this.space]);
  }

  // Include greetings that do not qualify as memory evidence. The same privacy
  // gate as learning applies, and an older queued message cannot rewind the clock.
  recordActivity(thread: string, mid: string, at: number): void {
    if (validTime(at)) {
      this.run('INSERT OR REPLACE INTO last_activity(space,thread,mid,at) SELECT ?,?,?,? WHERE NOT EXISTS ' +
        '(SELECT 1 FROM last_activity WHERE space=? AND thread=? AND at>?)',
        [this.space, thread, mid, at, this.space, thread, at]);
    }
  }

  latestOtherUser(thread: string): number {
    // Existing eligible episodes suffice on upgrade. Never scan raw conversations.
    const args = [this.space, thread];
    const recent = Number(this.first('SELECT at FROM last_activity WHERE space=? AND thread<>? ORDER BY at DESC LIMIT 1', args));
    const prior = Number(this.first('SELECT at FROM episodes WHERE space=? AND thread<>? ORDER BY at DESC LIMIT 1', args));
    return Math.max(recent, prior);
  }

  spacesFor(base: string): string[] {
    const spaces: string[] = [base];
    this.rows("SELECT v FROM app_state WHERE substr(k,1,6)='space:' AND instr(v,?)=1 ORDER BY rowid",
      [base + '#']).forEach((row: string[]) => { spaces.push(row[0]); });
    return spaces;
  }

  scopeFor(base: string): string {
    return this.value('active:' + base) || base;
  }

  archive(): Archive {
    const a = new Archive();
    a.config = JSON.parse(this.value('config')) as Settings;
    a.resumeId = this.value('resume');
    const id = this.value('connection');
    if (validConnectionId(id)) {
      a.connectionId = id;
    }
    this.space = this.scopeFor(a.config.base);
    a.threads = this.history();
    return a;
  }

  settings(config: Settings, id: string, resume: string, space: string): void {
    this.write(() => {
      const saved = new Settings(config.base, config.model, config.responses, config.stream);
      if (typeof config.autoWeb === 'boolean') {
        saved.autoWeb = config.autoWeb;
      }
      this.put('config', JSON.stringify(saved));
      this.put('connection', validConnectionId(id) ? id : '');
      this.put('resume', resume);
      this.put('active:' + config.base, space);
      if (space !== config.base) {
        this.run('INSERT OR IGNORE INTO app_state VALUES(?,?)', ['space:' + space, space]);
      }
    });
    this.space = space;
  }

  history(): Thread[] {
    return this.rows('SELECT id,base,title,n FROM conversations WHERE space=? ORDER BY touched DESC,rowid DESC',
      [this.space]).map((row: string[]): Thread => {
      const item = new Thread();
      item.id = row[0];
      item.base = row[1];
      item.space = this.space;
      item.title = row[2];
      item.count = Number(row[3]);
      return item;
    });
  }

  readTurns(thread: string, space: string = this.space): Turn[] {
    return this.rows('SELECT body FROM messages WHERE thread=? AND EXISTS ' +
      '(SELECT 1 FROM conversations WHERE id=? AND space=?) ORDER BY pos', [thread, thread, space])
      .map((row: string[]): Turn => JSON.parse(row[0]) as Turn);
  }

  pair(mid: string): Turn[] {
    return this.rows('SELECT m.body FROM episodes e JOIN messages m ON m.thread=e.thread AND m.pos BETWEEN e.pos AND e.pos+1 ' +
      'WHERE e.mid=? AND e.space=? ORDER BY m.pos', [mid, this.space])
      .map((row: string[]): Turn => JSON.parse(row[0]) as Turn);
  }

  private insert(id: string, pos: number, turn: Turn, pending: number): void {
    this.run('INSERT INTO messages VALUES(?,?,?,?,?,?)',
      [id + '/' + pos, id, pos, turn.at ?? 0, JSON.stringify(turn), pending]);
  }

  recordCalculation(thread: string, pos: number, card: CalculationCardData): void {
    const values: string[] = [this.space, thread, String(pos), card.id];
    this.run('INSERT OR REPLACE INTO calculation_results VALUES(?,?,?,?,?)', values.concat([card.summary]));
    this.run('INSERT OR REPLACE INTO calculation_evidence VALUES(?,?,?,?,?)',
      values.concat([JSON.stringify([card.name, card.formula, card.basis, card.precision, card.status, String(card.time)])]));
    if (card.input) {
      this.run('INSERT OR REPLACE INTO financial_assumptions VALUES(?,?,?,?,?)', values.concat([card.input]));
    }
    if (card.chart) {
      this.run('INSERT OR REPLACE INTO chart_snapshots VALUES(?,?,?,?,?)', values.concat([JSON.stringify(card.chart)]));
    }
    if (card.name === 'get_market_data' && ['交叉核实','官方数据'].includes(card.status)) {
      this.run('INSERT OR REPLACE INTO market_snapshots VALUES(?,?,?,?,?)', values.concat([JSON.stringify(card)]));
    }
  }

  markWrites(thread: string, pos: number, topics: string[]): void {
    const id = thread + '/' + pos;
    const raw = this.first('SELECT m.body FROM messages m JOIN conversations c ON m.thread=c.id WHERE c.space=? AND m.mid=?',
      [this.space, id]);
    const answer = JSON.parse(raw) as Turn;
    if (answer.role !== 'assistant' || !answer.successful) {
      throw new Error('Missing reply');
    }
    answer.written = (answer.written ?? []).concat(topics);
    this.run('UPDATE messages SET body=? WHERE mid=?', [JSON.stringify(answer), id]);
  }

  resume(id: string): void {
    this.put('resume', id);
  }

  append(t: Thread, navigate: boolean = true): void {
    this.write(() => {
      const saved = this.rows('SELECT space,n FROM conversations WHERE id=?', [t.id]);
      if (saved.length && saved[0][0] !== this.space) {
        throw new Error('Wrong account');
      }
      const count = saved.length ? Number(saved[0][1]) : 0;
      if (count > t.turns.length) {
        throw new Error('Stale conversation');
      }
      this.run('INSERT OR REPLACE INTO conversations VALUES(?,?,?,?,?,?)',
        [t.id, this.space, t.base, t.title, Date.now(), t.turns.length]);
      for (let i = count; i < t.turns.length; i++) {
        const turn = diskTurn(t.turns[i], false);
        turn.calculations?.forEach((card: CalculationCardData) => this.recordCalculation(t.id, i, card));
        this.insert(t.id, i, turn, turn.mode === 'ordinary' && turn.successful === true ? 2 : 0);
      }
      if (navigate) {
        this.resume(t.id);
      }
    });
  }

  loadProfile(base: string): MemoryScope {
    const scope = new MemoryScope();
    scope.base = base;
    const raw = this.first('SELECT doc FROM memories WHERE space=?', [this.space]);
    if (raw) {
      const entry = JSON.parse(raw) as MemoryScope;
      if (entry.base !== base) {
        throw new Error('Profile mismatch');
      }
      return entry;
    }
    return scope;
  }

  saveProfile(scope: MemoryScope): void {
    this.write(() => {
      if (!scope.enabled || !scope.automatic || !scope.summarize) {
        this.run('DELETE FROM memory_jobs WHERE space=? AND state=0', [this.space]);
      }
      new MemoryBook(this).sync(scope);
      this.run('INSERT OR REPLACE INTO memories(space,doc) VALUES(?,?)', [this.space, JSON.stringify(scope)]);
    });
  }

  eraseEvidence(mid: string, unlink: boolean = true): void {
    if (unlink) {
      new MemoryBook(this).detach([mid]);
    }
    const values = this.rows('SELECT value FROM evidence WHERE space=? AND mid=?', [this.space, mid]);
    new MemoryBook(this).purgeLegacy(values.map((r: string[]): string => r[0]));
    const row = this.rows('SELECT thread,topic,excerpt FROM episodes WHERE mid=? AND space=?', [mid, this.space])[0];
    if (row && row[1] && row[2].includes(row[1])) {
      // Remove vocabulary inherited from the forgotten topic, as well as the derived embedding.
      this.run('DELETE FROM search_index WHERE space=? AND mid IN (SELECT mid FROM episodes ' +
        'WHERE thread=? AND topic=? AND instr(excerpt,?)=0 AND instr(lower(excerpt),search_index.term)=0)',
        [this.space, row[0], row[1], row[1]]);
      this.run("UPDATE episodes SET topic=substr(excerpt,1,16),embedding='' WHERE thread=? AND topic=? AND instr(excerpt,?)=0",
        [row[0], row[1], row[1]]);
    }
    this.run('INSERT OR IGNORE INTO memory_tombstones VALUES(?,?)', [this.space, mid]);
    this.run('DELETE FROM last_activity WHERE space=? AND mid=?', [this.space, mid]);
    this.run('DELETE FROM search_index WHERE mid=?', [mid]);
    this.run('DELETE FROM memory_jobs WHERE mid=?', [mid]);
    this.run('DELETE FROM evidence WHERE space=? AND mid=?', [this.space, mid]);
    this.run('DELETE FROM episodes WHERE space=? AND mid=?', [this.space, mid]);
  }

  prune(base: string): void {
    const scope = this.loadProfile(base);
    const previous = scope.notes.length;
    scope.notes = scope.notes.filter((note: Note): boolean => {
      if (!note.linked || note.source !== 'auto') {
        return true;
      }
      const count = this.first('SELECT count(DISTINCT thread) FROM episodes WHERE space=? AND mid IN ' +
        '(SELECT mid FROM evidence WHERE space=? AND value=?)', [this.space, this.space, normalizedNote(note.text)]);
      return Number(count) >= (note.inferred ? 3 : 1);
    });
    if (scope.notes.length !== previous) {
      this.saveProfile(scope);
    }
  }

  deleteThread(id: string, base: string): void {
    this.write(() => {
      if (!this.first('SELECT id FROM conversations WHERE id=? AND space=?', [id, this.space])) {
        throw new Error('Wrong account');
      }
      const book = new MemoryBook(this);
      book.purgeLegacy(this.rows('SELECT DISTINCT value FROM evidence WHERE space=? AND mid IN ' +
        '(SELECT mid FROM messages WHERE thread=?)', [this.space, id]).map((r: string[]): string => r[0]));
      book.detach(this.rows('SELECT DISTINCT m.mid FROM messages m JOIN memory_sources s ON s.mid=m.mid WHERE s.space=? AND m.thread=?',
        [this.space, id]).map((row: string[]): string => row[0]));
      this.run('DELETE FROM memory_tombstones WHERE space=? AND mid IN (SELECT mid FROM messages WHERE thread=?)',
        [this.space, id]);
      this.run('DELETE FROM search_index WHERE mid IN (SELECT mid FROM episodes WHERE thread=?)', [id]);
      this.run('DELETE FROM evidence WHERE mid IN (SELECT mid FROM episodes WHERE thread=?)', [id]);
      this.run('DELETE FROM memory_jobs WHERE thread=?', [id]);
      this.run('DELETE FROM episodes WHERE thread=?', [id]);
      this.run('DELETE FROM last_activity WHERE space=? AND thread=?', [this.space, id]);
      FORGET_FILES.forEach((sql: string) => this.run(sql, [this.space, id]));
      this.run('DELETE FROM message_queue WHERE space=? AND thread=?', [this.space, id]);
      ['financial_jobs','calculation_results','calculation_evidence','market_snapshots','financial_assumptions','chart_snapshots'].forEach((table: string) => {
        this.run('DELETE FROM ' + table + ' WHERE space=? AND thread=?', [this.space, id]);
      });
      this.run('DELETE FROM chat_tasks WHERE space=? AND thread=?', [this.space, id]);
      this.run('DELETE FROM task_notifications WHERE space=? AND thread=?', [this.space, id]);
      this.run('DELETE FROM conversation_state WHERE space=? AND thread=?', [this.space, id]);
      this.run('DELETE FROM messages WHERE thread=?', [id]);
      this.run('DELETE FROM conversations WHERE id=?', [id]);
      if (this.value('resume') === id) {
        this.put('resume', '');
      }
      this.prune(base);
    });
  }

  hide(mid: string, base: string): void {
    this.write(() => {
      if (!this.first('SELECT mid FROM episodes WHERE mid=? AND space=?', [mid, this.space]) &&
        !this.first('SELECT mid FROM last_activity WHERE mid=? AND space=?', [mid, this.space])) {
        return;
      }
      this.eraseEvidence(mid);
      this.prune(base);
    });
  }

  exclusions(): string[] {
    return this.rows('SELECT term FROM exclusions WHERE space=?', [this.space]).map((r: string[]): string => r[0]);
  }

  suppress(note: Note): void {
    const term = normalizedNote(note.text);
    // New suppression markers contain opaque message IDs only, never the forgotten text.
    const found = this.rows('SELECT mid FROM evidence WHERE space=? AND value=? UNION SELECT mid FROM episodes ' +
      'WHERE space=? AND (instr(excerpt,?)>0 OR instr(digest,?)>0 OR instr(topic,?)>0)',
      [this.space, term, this.space, note.text, note.text, note.text]);
    found.forEach((row: string[]) => this.eraseEvidence(row[0]));
  }

  forget(base: string, note?: Note): void {
    this.write(() => {
      const scope = this.loadProfile(base);
      if (!note) {
        this.run('UPDATE messages SET pending=0 WHERE thread IN (SELECT id FROM conversations WHERE space=?)', [this.space]);
        this.run('DELETE FROM search_index WHERE space=?', [this.space]);
        this.run('DELETE FROM evidence WHERE space=?', [this.space]);
        this.run('DELETE FROM episodes WHERE space=?', [this.space]);
        this.run('DELETE FROM last_activity WHERE space=?', [this.space]);
        this.run('DELETE FROM memory_jobs WHERE space=?', [this.space]);
        this.run('DELETE FROM exclusions WHERE space=?', [this.space]);
        new MemoryBook(this).clear();
        this.run('INSERT OR IGNORE INTO memory_tombstones SELECT ?,m.mid FROM messages m JOIN conversations c ON m.thread=c.id WHERE c.space=?',
          [this.space, this.space]);
        scope.instructions = '';
        scope.notes = [];
      } else {
        if (note.topic) {
          this.rows('SELECT mid FROM evidence WHERE space=? AND topic=?', [this.space, note.topic])
            .forEach((row: string[]) => this.eraseEvidence(row[0]));
        }
        this.suppress(note);
        scope.notes = scope.notes.filter((n: Note): boolean => n.id !== note.id);
      }
      this.saveProfile(scope);
      this.prune(base);
    });
  }
}

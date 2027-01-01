import { ReadingJob, readingBody } from '../files/ReadingJob';
import { readBatch, readingEvidence } from '../files/ReadingPlan';
import { containsCredential, fileSecret } from '../files/FileText';
import { Transport } from '../Transport';
import { FileCapabilities, fileBodyFits } from '../files/FileWire';
import { FileSession, sentScope } from '../files/FileSession';
import { AttachmentManager } from '../files/AttachmentManager';
import { AttachmentStore } from '../files/AttachmentStore';
import { DocumentReader } from '../files/DocumentReader';
import { FileCard, FileRef, FileResult, FilePacket, fileIssue, cloneRefs } from '../files/FileTypes';
import { PetController } from '../pet/PetController';
import { loadPet, savePet } from '../pet/PetPreferences';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AgentRunner } from '../agent/AgentRunner';
import { webPermission } from '../agent/ToolPolicy';
import { Settings, Turn, endpoint } from '../Chat';
import { ClockStamp, clockNow, validTime } from '../TimeContext';
import { CredentialStore, connectionError } from '../CredentialStore';
import { MemoryStore, ChangeSet } from '../MemoryStore';
import { MemoryEngine } from '../MemoryEngine';
import { MemoryDatabase } from '../MemoryDatabase';
import { MemoryRef } from '../MemoryPolicy';
import { MemorySession, skipMemory, skipSave } from '../tools/MemorySession';
import { Topic } from '../MemoryBook';
import { recallSafe } from '../MemoryLearner';
import { RecallCard } from '../MemoryRetriever';
import { BackgroundManager } from './BackgroundManager';
import { NotificationManager } from './NotificationManager';
import { TaskJournal } from './TaskJournal';
import { TaskEvent, TaskEvents, redactReply, ChatTask, MemoryPrompt, QueueMessage, ReplyLink, ReplyMemory, ConversationState,
  taskLabel, MAX_RUNNING, TEMPORARY_ID, canStoreText, SearchConsent } from './TaskTypes';

// Ability lifetime. Only this object admits a new turn or a continuation to the network.
export class TaskManager {
  pet: PetController = new PetController();
  private petLoaded: boolean = false;
  events: TaskEvents = new TaskEvents();
  background: BackgroundManager = new BackgroundManager();
  notifications: NotificationManager = new NotificationManager();
  memory: MemoryStore = new MemoryStore();
  engine?: MemoryEngine;
  vault: CredentialStore = new CredentialStore();
  db?: MemoryDatabase;
  imports: AttachmentManager = new AttachmentManager();
  files?: AttachmentStore;
  reader?: DocumentReader;
  capabilities: FileCapabilities = new FileCapabilities();
  private journal?: TaskJournal;
  private opening?: Promise<MemoryDatabase>;
  private states: Map<string, ConversationState> = new Map<string, ConversationState>();
  private order: number = 0;
  private publishing: number = 0;
  private frozen: boolean = false;
  private disposed: boolean = false;
  private config: Settings = new Settings();
  private alias: string = '';
  private space: string = '';
  private sessionKey: string = '';
  private reading: boolean = false;
  private selected: string = '';
  private token: string = '';
  private attached: boolean = false;
  private pendingNavigation: boolean = false;
  windowPaused: boolean = false;
  webPaused: boolean = false;
  memoryPaused: boolean = false;
  warning: string = '';

  constructor() {
    this.events.listen((event: TaskEvent) => this.petEvent(event));
    this.imports.changed = (thread: string) => this.events.emit('attachments', thread);
    this.background.onLock = () => {
      this.imports.lock();
      this.reader?.lock();
      this.sessionKey = '';
      this.checkpoint();
      this.events.emit('lock', '');
    };
    this.background.onExpire = () => this.expire();
  }

  private petEvent(event: TaskEvent): void {
    if (event.kind === 'text' || event.kind === 'progress') {
      return;
    }
    const now = Date.now();
    if (event.kind === 'pausedWindow') {
      this.pet.windowPause(now);
    } else if (event.kind === 'resumedWindow' || event.kind === 'foreground') {
      this.pet.paused = false;
      this.pet.windowResume(now);
    } else if (event.kind === 'background') {
      this.pet.paused = true;
      this.pet.notify();
    }
    const here = this.states.get(this.selected)?.active;
    let active = here;
    let count = 0;
    let unread = 0;
    this.states.forEach((state: ConversationState) => {
      if (state.active) {
        count++;
        active = active ?? state.active;
      }
      unread += state.unread.length;
    });
    if (this.selected === TEMPORARY_ID) {
      unread = 0;
    }
    const importing = this.imports.busy(this.selected);
    const stage = importing && (!here || event.kind === 'attachments') ? 'importFile' : (active?.stage ?? '');
    this.pet.signal(event.kind, this.selected === event.thread && this.reading, stage, count + (importing && !here ? 1 : 0), unread, now);
  }

  private persistPet(): void {
    if (this.db && this.petLoaded) {
      try {
        this.pet.settings.lastVisit = Date.now();
        savePet(this.db, this.pet.settings);
      } catch {
        this.warning = '桌宠偏好未能保存。';
      }
    }
  }

  async open(context: common.UIAbilityContext): Promise<MemoryDatabase> {
    if (!this.opening) {
      this.opening = MemoryDatabase.open(context);
    }
    const db = await this.opening;
    if (this.disposed) {
      db.close();
      throw new Error('Ability closed');
    }
    if (!this.db) {
      this.db = db;
      this.files = new AttachmentStore(db);
      this.reader = new DocumentReader(this.files, context.cacheDir ?? context.filesDir);
      this.journal = new TaskJournal(db, this.files);
      this.notifications.attach(context, db);
      this.pet.configure(loadPet(db), Date.now(), true);
      this.petLoaded = true;
      this.pet.onPosition = () => {
        this.persistPet();
        this.events.emit('position', this.selected);
      };
    }
    return db;
  }

  // Reattaching a view must not replace the memory engine or mark live requests as unknown.
  connect(config: Settings, alias: string, session: string, reset: boolean = false, sameIdentity: boolean = false): void {
    const space = this.db?.space ?? config.base;
    const changed = !this.attached || space !== this.space || endpoint(config) !== endpoint(this.config) ||
      (!sameIdentity && (this.alias !== alias || reset));
    this.config = config;
    this.alias = alias;
    this.sessionKey = this.background.foreground && !this.background.locked ? session : '';
    if (!changed) {
      return;
    }
    this.reader?.lock();
    this.imports.clear();
    this.files?.clearTemporary();
    this.capabilities.bind(this.db);
    this.attached = true;
    this.space = space;
    this.states.clear();
    this.selected = '';
    this.reading = false;
    this.webPaused = false;
    this.memoryPaused = false;
    this.journal?.restore(config, (id: string): ConversationState => this.state(id));
    this.states.forEach((state: ConversationState) => {
      state.queue.items.forEach((item: QueueMessage) => { this.order = Math.max(this.order, item.order); });
    });
  }

  state(id: string): ConversationState {
    let c = this.states.get(id);
    if (!c) {
      c = new ConversationState(id);
      this.states.set(id, c);
    }
    return c;
  }

  view(id: string, reading: boolean): void {
    this.selected = id;
    this.reading = reading;
    this.petEvent(new TaskEvent('view', id));
  }

  turns(id: string): Turn[] {
    const c = this.state(id);
    if (c.active?.began) {
      return c.active.turns.slice();
    }
    return this.db && id !== TEMPORARY_ID ? this.db.readTurns(id) : c.volatileTurns.slice();
  }

  all(): ConversationState[] {
    return Array.from(this.states.values()).filter((c: ConversationState): boolean =>
      !!c.active || !!c.job || c.queue.items.length > 0 || c.unread.length > 0 || !!c.failure ||
      c.confirmations.length > 0 || c.unknown >= 0);
  }

  running(): number {
    let count = 0;
    this.states.forEach((c: ConversationState) => {
      if (c.active && !c.active.consent) {
        count++;
      }
    });
    return count;
  }

  hasWork(): boolean {
    return this.all().some((c: ConversationState): boolean => !!c.active || !!c.job?.ready || !!c.queue.first());
  }

  unread(): ReplyLink[] {
    let result: ReplyLink[] = [];
    this.states.forEach((c: ConversationState) => { result = result.concat(c.unread); });
    return result.sort((a: ReplyLink, b: ReplyLink): number => b.id - a.id);
  }

  markRead(id: string, through: number = 2147483647): void {
    const c = this.state(id);
    if (!c.unread.some((link: ReplyLink): boolean => link.pos <= through)) {
      return;
    }
    try {
      this.journal?.markRead(id, through);
      c.unread.forEach((link: ReplyLink) => {
        if (link.pos <= through) {
          this.notifications.cancel(link.id);
        }
      });
      c.unread = c.unread.filter((link: ReplyLink): boolean => link.pos > through);
      this.events.emit('read', id);
    } catch {
      this.warning = '未能更新已读状态。';
    }
  }

  route(token: string): void {
    if (/^[A-Fa-f0-9-]{36}$/.test(token)) {
      this.token = token;
      this.pendingNavigation = true;
      this.events.emit('route', '');
    }
  }

  takeRoute(): ReplyLink | undefined {
    if (!this.pendingNavigation || !this.journal || !this.background.foreground) {
      return undefined;
    }
    this.pendingNavigation = false;
    const task = this.token;
    this.token = '';
    try {
      return this.journal.lookup(task);
    } catch {
      return undefined;
    }
  }

  private save(c: ConversationState): void {
    try {
      this.journal?.state(c);
    } catch {
      this.warning = '本机状态未能保存，请检查可用空间。';
    }
  }

  // Keep the draft in memory immediately. Verify it against the current credential before disk.
  async draft(id: string, text: string): Promise<void> {
    const c = this.state(id);
    const revision = ++c.revision;
    if (id === TEMPORARY_ID || !this.db) {
      c.draft = text;
      return;
    }
    c.editing = text;
    let safe = canStoreText(text, this.sessionKey);
    if (safe && text && this.alias) {
      try {
        const record = await this.vault.load(this.alias, this.config);
        safe = canStoreText(text, record.value);
        record.value = '';
      } catch {
        // A locked vault cannot validate a new draft.
        safe = false;
      }
    }
    if (this.disposed || revision !== c.revision || this.states.get(id) !== c) {
      return;
    }
    c.editing = undefined;
    c.draft = safe ? text : '';
    this.save(c);
  }

  async addFile(id: string, file: FileResult, live: () => boolean, position?: () => number): Promise<void> {
    const state = this.state(id);
    if (!this.files || this.disposed) { throw new Error('本机加密存档不可用。'); }
    const ready = (): boolean => !this.disposed && !this.background.locked && this.states.get(id) === state && live();
    if (!ready()) { throw new Error('已取消导入。'); }
    let secret = this.sessionKey;
    if (this.alias) {
      try {
        const record = await this.vault.load(this.alias, this.config);
        secret = record.value;
        record.value = '';
      } catch {
        throw new Error('请解锁手机并检查当前连接后再添加文件。');
      }
    }
    if (!secret || !ready()) { throw new Error('连接已变化，请重新选择。'); }
    // Inspect the decoded stream across block boundaries, including UTF-16 and GB18030 files.
    const unsafe = containsCredential(file, secret);
    secret = '';
    if (unsafe) { throw new Error('文件中可能包含凭据，请先移除敏感信息。'); }
    state.files = await this.files.add(id, file, ready, position);
    if (!position) { this.events.emit('attachments', id); }
  }

  draftFiles(id: string, refs: FileRef[]): void {
    if (!this.files || this.disposed) { throw new Error('本机加密存档不可用。'); }
    const state = this.state(id);
    this.files.draft(id, refs);
    this.forgetUnused(id, state.files);
    state.files = cloneRefs(refs);
    this.events.emit('attachments', id);
  }

  private eligible(q: QueueMessage): boolean {
    return q.space === this.space && q.connection === this.alias &&
      (!this.db || this.space === this.db.space) && endpoint(q.config) === endpoint(this.config);
  }

  async enqueue(item: QueueMessage, interrupt: boolean, initialKey: string, fromBlank: boolean = false): Promise<void> {
    if (item.submittedAt === undefined) {
      const sent = clockNow();
      item.submittedAt = sent.at;
      item.zone = sent.zone;
    }
    if (this.disposed || this.frozen || !this.eligible(item) || !canStoreText(item.text, initialKey) ||
      (!item.text.trim() && !item.files?.length) || (item.files?.length && !this.files)) {
      throw new Error('Cannot submit message');
    }
    const c = this.state(item.thread);
    const previous = c.active;
    item.order = ++this.order;
    if (interrupt && previous && previous.began) {
      item.cutAt = previous.question;
      item.order = previous.item.order;
    }
    if (item.thread !== TEMPORARY_ID) {
      this.journal?.enqueue(item, fromBlank);
      if (fromBlank) {
        const blank = this.state('');
        blank.revision++;
        blank.editing = undefined;
        blank.draft = '';
        blank.files = [];
      }
    } else if (item.files?.length) {
      this.files?.enqueue(item.thread, item.id, item.files, false);
    }
    c.files = [];
    c.revision++;
    c.editing = undefined;
    c.draft = '';
    if (c.queue.items.length === 0 && c.unknown < 0 && !previous && !c.job) {
      c.queue.paused = '';
    }
    c.queue.insert(item);
    c.issue = '';
    if (interrupt && previous && previous.began) {
      this.stop(item.thread, 'cut');
    }
    this.events.emit('queued', c.id);
    const start = this.pump(item.id, initialKey);
    initialKey = '';
    await start;
  }

  // Only the permission bit is durable. Search terms and callbacks belong to this live turn.
  allowsFileSearch(id: string): boolean {
    if (!id || this.disposed) { return false; }
    if (id === TEMPORARY_ID) { return !!this.states.get(id)?.temporarySearch; }
    if (!this.db || this.db.space !== this.space) { return false; }
    try {
      return !!this.db.first('SELECT thread FROM file_chat_access WHERE space=? AND thread=? AND destination=?',
        [this.space, id, endpoint(this.config)]);
    } catch { return false; }
  }

  private setFileSearch(id: string, allow: boolean): boolean {
    if (!this.background.foreground || this.background.locked || !id || this.disposed) { return false; }
    if (id === TEMPORARY_ID) {
      this.state(id).temporarySearch = allow;
    } else {
      if (!this.db || this.db.space !== this.space) { return false; }
      try {
        this.db.run(allow ? 'INSERT OR IGNORE INTO file_chat_access(space,thread,destination) VALUES(?,?,?)' :
          'DELETE FROM file_chat_access WHERE space=? AND thread=? AND destination=?', [this.space, id, endpoint(this.config)]);
      } catch { return false; }
    }
    this.events.emit('fileAccess', id);
    return true;
  }

  revokeFileSearch(id: string): boolean {
    if (!this.setFileSearch(id, false)) { return false; }
    const active = this.states.get(id)?.active;
    if (active?.consent?.choice === 'chat') { active.consent.choice = 'deny'; }
    return true;
  }

  private requestSearch(task: ChatTask, query: string, resume: (allow: boolean) => void): void {
    if (!this.live(task) || task.stopping || task.consent || !task.files || !task.item.web ||
      this.config.autoWeb === false || this.webPaused || !task.files.publicTopic(query)) {
      resume(false);
      return;
    }
    if (this.allowsFileSearch(task.item.thread)) {
      task.searchGrant = 'chat';
      resume(true);
      return;
    }
    clearTimeout(task.deadline);
    task.consent = new SearchConsent(query, resume);
    this.stage(task, 'consent');
    this.pump();
  }

  answerSearch(id: string, taskId: string, query: string, choice: string): boolean {
    const task = this.states.get(id)?.active;
    const consent = task?.consent;
    if (!task || !consent || consent.choice || consent.query !== query || task.item.id !== taskId ||
      !this.live(task) || task.stopping || !this.background.foreground || this.background.locked ||
      !['once', 'chat', 'deny'].includes(choice)) { return false; }
    if (choice === 'chat' && !this.setFileSearch(id, true)) { return false; }
    consent.choice = choice;
    consent.order = ++this.order;
    this.stage(task, 'granted');
    this.pump();
    return true;
  }

  private resumeSearch(task: ChatTask): void {
    const ask = task.consent;
    if (!ask?.choice || !this.live(task)) { return; }
    task.consent = undefined;
    task.started += Math.max(0, Date.now() - ask.since);
    const left = 180000 - (Date.now() - task.started);
    if (left <= 0) { this.stop(task.item.thread, 'timeout'); ask.resume(false); return; }
    task.deadline = setTimeout(() => {
      if (this.live(task)) { this.stop(task.item.thread, 'timeout'); }
    }, left);
    const allowed = ask.choice !== 'deny' && this.config.autoWeb !== false && !this.webPaused &&
      (ask.choice === 'once' || this.allowsFileSearch(task.item.thread));
    task.searchGrant = allowed ? ask.choice : '';
    this.stage(task, 'think');
    ask.resume(allowed);
  }

  private async pump(immediate: string = '', key: string = ''): Promise<void> {
    if (this.disposed || this.frozen || !this.background.available()) {
      return;
    }
    const ready: QueueMessage[] = [];
    this.states.forEach((c: ConversationState) => {
      if (c.active?.consent?.choice) {
        ready.push(c.active.item);
        return;
      }
      const q = c.job ? (c.job.ready ? c.job.item : undefined) : c.queue.first();
      if (!c.active && q && c.unknown < 0) {
        ready.push(q);
      }
    });
    const priority = (q: QueueMessage): number => this.states.get(q.thread)?.active?.consent?.order ?? q.order;
    ready.sort((a: QueueMessage, b: QueueMessage): number => priority(a) - priority(b));
    const starts: Promise<void>[] = [];
    for (let i = 0; i < ready.length && this.running() < MAX_RUNNING; i++) {
      const q = ready[i];
      const c = this.state(q.thread);
      if (c.active?.item === q && c.active.consent?.choice) {
        this.resumeSearch(c.active);
        continue;
      }
      if (c.active || (c.job ? c.job.item !== q || !c.job.ready : c.queue.first() !== q)) {
        continue;
      }
      if (!this.eligible(q) || (!this.alias && !this.sessionKey) || (c.job && q.config.model !== this.config.model)) {
        if (c.job) {
          c.job.ready = false;
          c.issue = '请切回原连接和模型后继续阅读。';
        }
        c.queue.paused = '连接已更改，请检查连接后继续';
        this.save(c);
        this.events.emit('paused', c.id);
        continue;
      }
      const task = new ChatTask(q);
      c.active = task;
      c.failure = '';
      c.failedQuestion = '';
      c.issue = '';
      task.deadline = setTimeout(() => {
        if (this.live(task)) {
          this.stop(c.id, 'timeout');
        }
      }, 180000);
      if (c.job?.ready) {
        task.job = c.job;
        task.job.ready = false;
        c.job = undefined;
        c.queue.paused = '';
        task.question = task.job.question;
        task.began = true;
        task.turns = c.id === TEMPORARY_ID ? c.volatileTurns.slice() : (this.db?.readTurns(c.id) ?? []);
        starts.push(this.runReading(task));
      } else {
        starts.push(this.start(task, q.id === immediate ? key : ''));
      }
    }
    key = '';
    if (starts.length) {
      await Promise.all(starts);
    }
    this.releaseIfIdle();
  }

  private live(task: ChatTask): boolean {
    return !this.disposed && this.states.get(task.item.thread)?.active === task && this.eligible(task.item);
  }

  private stage(task: ChatTask, stage: string): void {
    if (this.live(task) && task.stage !== stage) {
      task.stage = stage;
      this.events.emit('stage', task.item.thread, stage);
    }
  }

  private wait(task: ChatTask, next: () => void): void {
    if (!this.live(task)) {
      return;
    }
    if (task.job) { clearTimeout(task.deadline); }
    task.waiting = next;
    this.stage(task, 'suspended');
    this.releaseIfIdle();
  }

  private async credential(task: ChatTask, resume: () => void): Promise<string> {
    if (!this.live(task)) {
      return '';
    }
    if (!await this.background.authorize()) {
      this.wait(task, resume);
      return '';
    }
    if (!this.live(task)) {
      return '';
    }
    let key = '';
    if (this.alias) {
      try {
        const record = await this.vault.load(this.alias, task.item.config);
        key = record.value;
        record.value = '';
        if (record.consent && task.item.memory && this.memory.paused() && this.live(task)) {
          this.memory.bind(task.item.config.base, true);
        }
        if (!record.consent && this.memory.hasNotes(this.config.base) && task.item.memory) {
          task.revoked = true;
        }
      } catch (error) {
        if (!this.live(task)) {
          return '';
        }
        const code = (error as BusinessError).code;
        if (!this.background.foreground && (code === 24000005 || !this.background.available())) {
          this.background.screenOff();
          this.wait(task, resume);
        } else {
          this.finish(task, task.partial, connectionError(code), false);
        }
        return '';
      }
    } else if (this.background.foreground) {
      key = this.sessionKey;
    }
    if (!this.live(task)) {
      return '';
    }
    if (!this.background.available()) {
      this.wait(task, resume);
      return '';
    }
    if (!key || task.revoked || !canStoreText(task.item.text, key)) {
      this.finish(task, task.partial, task.revoked ? '记忆权限已更改。' : '请重新连接后继续。', false);
      return '';
    }
    return key;
  }

  private async resumeCall(task: ChatTask, kind: string, send: (key: string) => void): Promise<void> {
    try {
      const resume = (): void => { this.resumeCall(task, kind, send); };
      const key = await this.credential(task, resume);
      if (!key || !this.live(task)) {
        return;
      }
      if (!this.background.available()) {
        this.wait(task, resume);
        return;
      }
      if (kind === 'web' && task.files) {
        const grant = task.searchGrant;
        task.searchGrant = '';
        if (grant !== 'once' && (grant !== 'chat' || !this.allowsFileSearch(task.item.thread))) {
          this.finish(task, task.partial, '已撤销本聊天的搜索授权，未发送检索词。', false);
          return;
        }
      }
      const calc = task.runner?.calc;
      const deep = calc?.research.active;
      if (kind === 'market') { task.marketCalls++; }
      if (++task.http > (deep ? 42 : task.files || calc?.enabled ? 16 : 8) || Date.now() - task.started >= 180000 ||
        (kind === 'market' && (!calc?.online || this.config.autoWeb === false || task.marketCalls > 24)) ||
        (kind === 'web' && (!task.item.web || this.config.autoWeb === false || this.webPaused))) {
        this.finish(task, task.partial, '本轮已达请求上限或授权已更改。', false);
        return;
      }
      if (task.stage === 'suspended') {
        this.stage(task, kind === 'web' ? 'web' : 'think');
      }
      send(key);
    } catch {
      this.finish(task, task.partial, '后续请求未能启动。', false);
    }
  }

  private async start(task: ChatTask, initial: string): Promise<void> {
    const item = task.item;
    const c = this.state(item.thread);
    const temporary = c.id === TEMPORARY_ID;
    try {
      // Existing queue entries are validated before removing them from the journal.
      if (!initial) {
        initial = await this.credential(task, () => { this.start(task, ''); });
      }
      if (!initial || !this.live(task)) {
        return;
      }
      if (!this.background.available()) {
        this.wait(task, () => { this.start(task, ''); });
        return;
      }
      item.memory = item.memory && !temporary && this.memory.enabled() && !skipMemory(item.text);
      item.web = item.web && this.config.autoWeb !== false && !this.webPaused && webPermission(item.text) !== 'blocked';
      item.agent = item.agent && item.memory && !this.memoryPaused;
      if (/持仓|仓位|交易流水|对账单|我的资产|我的成本|买入成本/.test(item.text)) {
        item.automatic = false;
        item.agent = false;
        item.suggest = false;
      }
      task.scope = this.memory.snapshot();
      item.automatic = item.memory && item.automatic && task.scope.automatic && !skipSave(item.text);
      task.scope.automatic = item.automatic;
      task.scope.history = task.scope.history && item.history;
      task.turns = !temporary && this.db ? this.db.readTurns(c.id) : c.volatileTurns.slice();
      task.question = task.turns.length;
      const question = new Turn('user', item.text);
      // A queue restored from 3.3 may have no submission timestamp.
      question.at = validTime(item.submittedAt) ? item.submittedAt : 0;
      question.zone = item.zone;
      const submitted = new ClockStamp(question.at ?? 0, question.zone);
      if (item.files?.length) {
        this.files?.validate(c.id, item.files);
        question.files = cloneRefs(item.files);
        if (item.textOnlyFiles) {
          question.files.forEach((r: FileRef) => { r.ocr = true; r.detail = false; });
        }
      }
      task.turns.push(question);
      const access = sentScope(task.turns, item.cutAt);
      if (item.reading) {
        if (!this.reader || !this.journal || !item.reading.files.length || !item.reading.batches.length ||
          item.reading.files.some((ref: FileRef): boolean => !access.refs.some((r: FileRef): boolean => ref.id === r.id))) {
          throw new Error('阅读授权已失效。');
        }
        task.job = new ReadingJob(item, task.question);
        item.automatic = false;
        item.memory = false;
        item.web = false;
      } else if (access.refs.length && this.reader && !item.ignoreFiles) {
        const session = new FileSession(this.reader, c.id, access, item.config, this.capabilities, !!item.textOnlyFiles,
          (): boolean => this.live(task) && !task.stopping, (stage: string, position?: number) => {
            task.fileProgress = position ? (stage === 'scan' ? '正在识别第 ' : '正在查看第 ') + position + ' 页…' : '';
            this.stage(task, stage);
            if (position) { this.events.emit('fileProgress', c.id); }
          }, item.nativePdfs);
        if (session.applies(item.text)) {
          // Only actual attachment turns bypass indexing and automatic memory.
          item.automatic = false;
          task.scope.automatic = false;
          task.scope.history = false;
          item.history = false;
          item.suggest = false;
          task.files = session;
        }
      }
      if (task.files || task.job) { question.fileContext = true; }
      question.mode = item.automatic ? 'ordinary' : 'private';
      if (!temporary && this.journal) {
        this.journal.begin(task);
      } else {
        if (item.files?.length) { this.files?.begin(c.id, item.id, item.files, task.question); }
        c.volatileTurns = task.turns.slice();
      }
      task.began = true;
      c.queue.remove(item.id);
      this.events.emit('begin', c.id, 'prepare');
      if (task.job) {
        initial = '';
        await this.runReading(task);
        return;
      }
      if (item.memory && this.engine) {
        task.recall = await this.engine.prepare(item.text, c.id, initial, item.picked, item.agent, item.history, submitted);
        task.request.selected = task.recall.selected;
      } else if (item.memory) {
        task.request = this.memory.prepare(item.config.base, item.text, initial, item.suggest && !item.web, submitted);
      }
      if (!this.live(task)) {
        return;
      }
      if (item.agent && this.db) {
        const blocks = this.db.exclusions();
        task.tools = new MemorySession(this.db, task.scope, c.id, item.text, task.recall,
          (value: string): boolean => !task.runner?.protects(value) && recallSafe(value, '', blocks), submitted);
      }
      if (task.files) {
        initial = '';
        try {
          await task.files.prepare(item.text, item.approvedHistory);
        } catch (error) {
          this.finish(task, '', fileIssue(error as Error), false);
          return;
        }
        if (!this.live(task)) { return; }
      }
      if (this.db) {
        initial = '';
        await this.resumeCall(task, 'model', (key: string) => this.launch(task, key));
      } else {
        task.http++;
        this.launch(task, initial);
      }
    } catch {
      this.finish(task, '', task.began ? '准备本次对话失败，请检查本机记忆与连接。' : '无法保存消息，已暂停队列。', false);
    } finally {
      initial = '';
    }
  }

  private armReading(task: ChatTask): void {
    clearTimeout(task.deadline);
    task.started = Date.now();
    task.http = 0;
    task.deadline = setTimeout(() => {
      if (this.live(task)) { this.stop(task.item.thread, 'timeout'); }
    }, 180000);
  }

  private async runReading(task: ChatTask): Promise<void> {
    const job = task.job;
    const reader = this.reader;
    const jobs = this.journal?.jobs;
    if (!this.live(task) || !job || !reader || !jobs) { return; }
    const id = task.item.thread;
    if (job.pause) { this.holdReading(task, '全文阅读已暂停。', false); return; }
    if (!this.background.available()) {
      this.wait(task, () => { this.runReading(task); });
      return;
    }
    this.armReading(task);
    this.events.emit('progress', id);
    try {
      const batch = job.plan.batches[job.at];
      let packet: FilePacket;
      if (batch.kind === 'read') {
        packet = await readBatch(reader, id, job.plan, job.at, task.item.text,
          (): boolean => this.live(task) && !task.stopping, (stage: string) => {
            this.stage(task, stage === 'document' && job.at > 0 ? 'paging' : stage);
          });
      } else {
        this.stage(task, 'files');
        packet = jobs.combine(job);
      }
      if (!this.live(task)) { return; }
      if (job.pause) { this.holdReading(task, '全文阅读已暂停。', false); return; }
      if (packet.images.reduce((total: number, v: string): number => total + v.length, 0) > 20 * 1024 * 1024) {
        throw new Error('本批页面图过大，请分开阅读。');
      }
      await this.resumeCall(task, 'model', (key: string) => {
        if (!this.live(task) || job.pause) { return; }
        if (packet.text.includes(key) || fileSecret(packet.text)) {
          this.holdReading(task, '本批资料可能包含凭据，已停止发送。', false);
          return;
        }
        const body = readingBody(task.item.config, job, packet, task.timeContext().prefix());
        if (!fileBodyFits(body)) {
          this.holdReading(task, '本批请求过大，请拆分文件或改为按页阅读。', false);
          return;
        }
        const request = new Transport((text: string) => {
          if (job.last() && this.live(task) && job.request === request) {
            task.partial = redactReply(text, key, true);
            this.stage(task, 'write');
            this.events.emit('text', id);
          }
        }, (text: string, error: string, refused: boolean) => {
          if (!this.live(task) || job.request !== request) { return; }
          job.request = undefined;
          this.capabilities.observe(task.item.config, packet.images.length > 0, false, error ? 0 : request.searchCode(), request.rejectedInput());
          const summary = redactReply(text, key, !!error);
          key = '';
          if (error || refused || !summary.trim()) {
            const unknown = !request.searchCode() || request.searchCode() < 400;
            this.holdReading(task, error || '未得到本批有效回复，请确认后继续。', unknown);
          } else if (job.last()) {
            this.finish(task, summary, '', false);
          } else {
            try {
              jobs.checkpoint(job, summary);
              this.runReading(task);
            } catch {
              this.holdReading(task, '批次进度未能保存，未自动重发。', true);
            }
          }
        });
        request.fileRequest = true;
        jobs.before(job);
        job.request = request;
        if (batch.kind !== 'read') { this.stage(task, 'files'); }
        request.startPayload(task.item.config, key, body);
      });
    } catch (error) {
      this.holdReading(task, fileIssue(error as Error), job.pending);
    }
  }

  private holdReading(task: ChatTask, reason: string, unknown: boolean): void {
    const job = task.job;
    if (!job || !this.live(task)) { return; }
    const c = this.state(task.item.thread);
    clearTimeout(task.deadline);
    task.waiting = undefined;
    c.job = job;
    c.active = undefined;
    c.issue = reason + (unknown ? ' 本批结果未知，未自动重发。' : '');
    c.queue.paused = '全文阅读暂停中';
    try {
      this.journal?.jobs.pause(job, unknown);
      this.save(c);
    } catch {
      job.unknown = true;
      job.pending = false;
      this.warning = '未能保存阅读进度，请检查可用空间。';
    }
    this.events.emit('paused', c.id);
    if (unknown) { this.events.emit('fileFail', c.id); }
    this.pump();
    this.releaseIfIdle();
  }

  pauseReading(id: string): void {
    const c = this.state(id);
    const task = c.active;
    if (task?.job) {
      task.job.pause = true;
      if (!task.job.pending) {
        this.holdReading(task, '全文阅读已暂停。', false);
      } else {
        this.events.emit('progress', id);
      }
    } else if (c.job) {
      c.job.ready = false;
      this.events.emit('paused', id);
    }
  }

  async resumeReading(id: string, retry: boolean = false): Promise<boolean> {
    const c = this.state(id);
    const job = c.job;
    if (!job || c.active || job.ready || (job.unknown && !retry) || !this.background.foreground || !this.background.available() ||
      (!this.alias && !this.sessionKey) || job.item.space !== this.space || endpoint(job.item.config) !== endpoint(this.config) ||
      job.item.config.model !== this.config.model) { return false; }
    job.item.connection = this.alias;
    job.unknown = false;
    job.ready = true;
    c.issue = '';
    this.events.emit('progress', id);
    await this.pump();
    return true;
  }

  stopReading(id: string): void {
    const c = this.state(id);
    if (c.active?.job) { this.stop(id); return; }
    if (!c.job) { return; }
    try {
      this.journal?.jobs.discard(c.job);
      c.job = undefined;
      c.queue.paused = c.queue.items.length ? '已手动暂停队列' : '';
      c.issue = '全文阅读已停止。';
      this.save(c);
      this.events.emit('stop', id);
    } catch {
      this.warning = '未能更新阅读记录。';
    }
  }

  private launch(task: ChatTask, key: string): void {
    if (!this.live(task)) {
      return;
    }
    const item = task.item;
    const runner = new AgentRunner((text: string) => {
      if (!this.live(task)) {
        return;
      }
      task.partial = text;
      if (text) {
        this.stage(task, 'write');
      }
      if (Date.now() - task.checkpoint >= 1500) {
        this.checkpointTask(task);
      }
      this.events.emit('text', item.thread);
    }, (text: string, issue: string, refused: boolean) => {
      this.finish(task, text, issue, refused);
    });
    task.runner = runner;
    runner.allowCalculation = !this.capabilities.localOnly(item.config);
    runner.allowMarket = this.config.autoWeb !== false && (item.market ?? item.web) && !task.job;
    runner.calc.status = (stage: string) => {
      if (!this.live(task)) { return; }
      if (runner.researchPaused) { stage = 'researchPaused'; }
      task.memoryStatus = taskLabel(stage) + (runner.calc.research.active ? ' · 分阶段研究可能产生多次请求费用' : '…');
      this.stage(task, stage);
      if (runner.calc.research.active) { this.checkpointTask(task); }
      this.events.emit('progress', item.thread);
    };
    runner.researchPhase = () => {
      if (!this.live(task)) { return; }
      clearTimeout(task.deadline);
      task.started = Date.now();
      task.deadline = setTimeout(() => { if (this.live(task)) { this.stop(item.thread, 'timeout'); } }, 180000);
    };
    runner.authorize = (kind: string, send: (value: string) => void) => {
      this.resumeCall(task, kind, send);
    };
    runner.confirmSearch = (query: string, resume: (allow: boolean) => void) => {
      this.requestSearch(task, query, resume);
    };
    runner.memoryStatus = (value: string) => {
      if (this.live(task)) {
        task.memoryStatus = value;
        if (value) {
          this.stage(task, value.includes('整理') ? 'note' : value.includes('历史') ? 'history' : 'read');
        }
      }
    };
    runner.searchStatus = (status: string, queries: string[]) => {
      if (!this.live(task)) {
        return;
      }
      task.webStatus = status;
      task.searches = queries;
      this.stage(task, status.includes('整理') ? 'think' : 'web');
      this.events.emit('progress', item.thread);
    };
    this.stage(task, 'think');
    const timing = task.timeContext((): number => {
      const db = this.db;
      if (!db || task.revoked || task.files || task.job || item.thread === TEMPORARY_ID || db.space !== item.space ||
        !item.memory || !task.scope.history || !this.memory.enabled() || !this.memory.snapshot().history) {
        return 0;
      }
      try {
        return db.latestOtherUser(item.thread);
      } catch {
        // An unavailable optional history index must not block this reply.
        return 0;
      }
    });
    runner.start(item.config, key, task.input(), task.request.selected.context, !!task.request.evidence, item.web, task.tools, task.files, timing);
  }

  private answer(task: ChatTask, result: string, success: boolean): Turn {
    const answer = new Turn('assistant', result);
    const runner = task.runner;
    const recall = task.recall;
    answer.successful = success;
    const completed = clockNow();
    answer.at = completed.at;
    answer.zone = completed.zone;
    answer.mode = runner?.usedWeb() ? 'search' : (task.item.automatic && !task.revoked ? 'ordinary' : 'private');
    if (!success) {
      answer.interrupted = task.stopping || 'failed';
    }
    if (recall.estimate) {
      answer.cost = recall.estimate;
      answer.reads = task.tools?.reads ?? 0;
      answer.recalled = recall.cards.map((card: RecallCard): string => card.id);
      answer.noteIds = recall.selected.refs.map((ref: MemoryRef): string => ref.id + ':' + ref.version);
    }
    if (task.files || task.job) { answer.fileContext = true; }
    if (task.job && success) {
      answer.fileCitations = readingEvidence(task.job.plan).result(result);
      answer.fileSources = task.job.plan.files.map((ref: FileRef): string => ref.id);
      answer.mode = 'private';
    }
    if (task.files) {
      answer.fileCitations = task.files.evidence.result(result);
      if (success) {
        answer.fileAnchor = task.files.anchor;
        answer.fileSources = task.files.cards.map((card: FileCard): string => card.ref.id);
      }
      answer.mode = 'private';
    }
    if (runner?.calc.cards.length) {
      answer.calculations = runner.calc.cards.slice();
      answer.mode = 'private';
    }
    if (runner?.usedWeb()) {
      answer.search = runner.searchInfo(result, !success);
      if (answer.search?.interrupted) {
        answer.successful = false;
      }
    }
    return answer;
  }

  private learn(task: ChatTask, c: ConversationState): void {
    if (task.runner?.calc.cards.length || task.job || task.files || task.revoked || !task.item.memory || !this.memory.enabled() || c.id === TEMPORARY_ID) {
      return;
    }
    const badge = new ReplyMemory();
    badge.index = task.question + 1;
    badge.refs = task.request.selected.refs;
    let plan = new ChangeSet();
    if (this.engine) {
      plan = this.engine.learn(c.id, task.turns, task.item.config, '', task.tools, task.scope);
      this.engine.summarizer.recordContext(task.recall.estimate, task.tools?.reads ?? 0,
        (task.tools?.written.length ?? 0) + plan.changes.length);
      if (task.tools?.written.length) {
        task.turns[badge.index].written = task.tools.written.map((topic: Topic): string => topic.id + ':' + topic.version);
      }
    } else if (!task.runner?.usedWeb()) {
      plan = this.memory.finish(task.request, true, this.sessionKey, task.runner?.quotes ?? []);
      if (!plan.saved && !plan.confirm && plan.changes.length) {
        this.memory.apply(plan, true);
      }
    }
    if (plan.confirm || task.tools?.pending.length) {
      const prompt = new MemoryPrompt();
      prompt.pos = badge.index;
      prompt.proposals = task.tools?.pending ?? [];
      if (plan.confirm) {
        prompt.plan = plan;
      }
      c.confirmations.push(prompt);
    }
    if (plan.message) {
      c.issue = plan.message;
    }
    if (plan.saved || (!this.engine && badge.refs.length)) {
      badge.change = plan;
      c.badges = c.badges.concat([badge]);
    }
    if (plan.saved || task.tools?.written.length) {
      this.events.emit('learned', c.id);
    }
  }

  private resultHint(task: ChatTask, issue: string, refused: boolean): string {
    const runner = task.runner;
    if (task.stopping) {
      switch (task.stopping) {
        case 'cut': return '';
        case 'timeout': return '本轮已超过 180 秒，已停止。';
        case 'expired': return '后台时间已用完，回答未完成。不会自动重发。';
        case 'revoked': return '记忆权限已更改，已停止本轮。';
        case 'connection': return '连接已更改，已停止本轮。';
        default: return '已停止生成。';
      }
    }
    let notice = issue || runner?.warning || '';
    if (runner?.incompatible) {
      notice = issue ? '服务不兼容记忆建议，已关闭。请手动重试，未自动重发。' :
        '服务返回的记忆建议格式异常，已关闭建议。';
    }
    if (runner?.pauseMemory) {
      this.memoryPaused = true;
      notice += ' 当前连接已暂停记忆工具，保留本机目录。保存连接设置可恢复。';
    }
    if (runner?.pauseWeb) {
      this.webPaused = true;
      notice += ' 工具请求被拒绝，已暂停自动搜索。保存连接设置可恢复。';
    }
    if (!issue && !refused && task.item.web && !runner?.usedWeb() && !task.marketCalls && !runner?.declinedSearch && webPermission(task.item.text) === 'explicit') {
      notice = '模型未调用搜索工具，本次回答未经联网核实。';
    }
    return notice;
  }

  private finish(task: ChatTask, text: string, issue: string, refused: boolean): void {
    if (!this.live(task)) {
      return;
    }
    const c = this.state(task.item.thread);
    if (task.job && task.began && (!task.stopping || ['connection', 'expired', 'timeout'].includes(task.stopping)) &&
      (issue || refused || !text.trim() || task.stopping)) {
      this.holdReading(task, issue || '阅读未完成，请确认后继续。', task.job.pending);
      return;
    }
    clearTimeout(task.deadline);
    task.waiting = undefined;
    const pendingConsent = task.consent;
    task.consent = undefined;
    pendingConsent?.resume(false);
    const cut = task.stopping === 'cut';
    const savedWork = task.runner?.calc.research.active && task.runner.calc.cards.length && (issue || task.stopping) ?
      '研究未完成，已保留本轮计算。' : '';
    const result = cut ? task.partial : (text || (task.stopping ? task.partial : '') || savedWork);
    const ok = !task.stopping && !issue && !refused && !!result.trim();
    const answer = task.began && (result.trim() || cut) ? this.answer(task, result, ok) : undefined;
    const success = answer?.successful === true;
    const status = success ? 'done' : (task.stopping || 'failed');
    if (answer) {
      task.turns.push(answer);
    }
    c.issue = this.resultHint(task, issue, refused);
    if (!success && !cut) {
      c.failure = status;
      c.failedQuestion = task.item.text;
      if (c.queue.items.length) {
        c.queue.paused = task.stopping === 'stop' ? '已手动暂停队列' : '上一条未完成，请确认后继续';
      }
    }
    if (task.began) {
      this.stage(task, 'saving');
    }
    const unread = !this.background.foreground || !this.reading || this.selected !== c.id || !c.follow;
    let link: ReplyLink | undefined;
    let saved = false;
    try {
      if (task.began && this.journal && c.id !== TEMPORARY_ID) {
        link = this.journal.finish(task, status, c, unread);
      } else if (task.began) {
        c.volatileTurns = task.turns.slice();
      } else {
        this.save(c);
      }
      saved = true;
      if (link) {
        c.unread = c.unread.concat([link]);
      }
    } catch {
      this.warning = '回答保存失败，队列已暂停。请检查存储空间。';
      c.unknown = task.question;
      c.issue = this.warning;
      c.failure = 'storage';
      c.queue.paused = this.warning;
      this.save(c);
    }
    if (success && saved) {
      try {
        this.learn(task, c);
      } catch {
        c.issue = '回答已保存，记忆有变动或写入失败，未覆盖原记忆。';
      }
    }
    if (task.runner?.incompatible) {
      this.events.emit('incompatible', c.id);
    }
    const handledFiles = !!task.files || !!task.job || !!task.item.files?.length;
    const returnDraft = task.runner?.recoverFiles || (task.began && !!task.files && !task.runner && !task.http);
    if (saved && !success && !task.stopping && returnDraft && task.item.files?.length &&
      !(c.editing ?? c.draft) && !c.files.length && !this.imports.blocked(c.id) && !c.queue.items.length && this.files) {
      try {
        const recovered = cloneRefs(task.item.files);
        this.files.draft(c.id, recovered);
        c.files = recovered;
        c.draft = task.item.text;
        c.editing = undefined;
        c.revision++;
        this.save(c);
        c.issue += ' 已放回草稿。';
        this.events.emit('draftRecovered', c.id);
      } catch { c.issue += ' 请从本聊天附件重新选择。'; }
    }
    c.active = undefined;
    task.tools = undefined;
    task.runner?.stop();
    task.runner = undefined;
    task.files = undefined;
    if (success && saved && !this.background.foreground && link && answer) {
      this.notify(link, answer.content, c);
    }
    if (!success && /网络|域名|连接中断|响应头/.test(issue)) {
      this.events.emit('network', c.id);
    }
    this.events.emit(saved ? status : 'failed', c.id);
    if (handledFiles && !task.stopping) {
      this.events.emit(success && saved ? 'fileDone' : 'fileFail', c.id);
    }
    if (!cut) {
      this.pump();
    }
  }

  private async notify(link: ReplyLink, answer: string, c: ConversationState): Promise<void> {
    this.publishing++;
    const valid = (): boolean => !this.disposed && this.states.get(link.thread) === c &&
      c.unread.some((value: ReplyLink): boolean => value.id === link.id);
    try {
      const result = await this.notifications.publish(link, answer, valid);
      if (valid()) {
        this.journal?.delivered(link, result);
      }
    } catch {
      // The encrypted unread record remains the source of truth.
    } finally {
      this.publishing--;
      this.releaseIfIdle();
    }
  }

  toggleResearch(id: string): void {
    const task = this.states.get(id)?.active;
    const runner = task?.runner;
    if (!task || !runner || task.consent || !this.live(task) || !this.background.foreground || this.background.locked) { return; }
    if (!runner.researchPaused) {
      if (runner.pauseResearch()) {
        task.researchPauseAt = Date.now();
        clearTimeout(task.deadline);
        this.checkpointTask(task);
      }
    } else {
      task.started += Math.max(0, Date.now() - task.researchPauseAt);
      task.deadline = setTimeout(() => { if (this.live(task)) { this.stop(id, 'timeout'); } },
        Math.max(1, 180000 - (Date.now() - task.started)));
      runner.resumeResearch();
    }
    this.events.emit('progress', id);
  }

  stop(id: string, reason: string = 'stop'): void {
    const task = this.states.get(id)?.active;
    if (task) {
      task.stopping = reason;
      if (task.job?.request) {
        const request = task.job.request;
        task.job.request = undefined;
        request.stop();
        this.finish(task, task.partial, '全文阅读已停止。', false);
      } else if (task.runner) {
        task.runner.stop();
      } else {
        this.finish(task, task.partial, '已停止生成。', false);
      }
    }
  }

  private detach(c: ConversationState): void {
    const task = c.active;
    c.active = undefined;
    if (task) {
      clearTimeout(task.deadline);
      task.waiting = undefined;
      task.job?.request?.stop();
      task.runner?.stop();
      task.consent?.resume(false);
      task.consent = undefined;
      task.tools = undefined;
    }
  }

  private forgetUnused(thread: string, refs: FileRef[]): void {
    for (const ref of refs) {
      if (!this.reader?.hasPassword(ref.id)) { continue; }
      try { this.files?.meta(thread, ref.id); } catch { this.reader.forget(ref.id); }
    }
  }

  forget(id: string): void {
    this.imports.clear(id);
    if (this.files && this.reader && !this.disposed) {
      try {
        this.files.owned(id).forEach((file: string) => this.reader?.forget(file));
      } catch {
        this.reader.lock();
      }
    }
    if (id === TEMPORARY_ID) { this.files?.clearTemporary(); }
    const c = this.states.get(id);
    if (c) {
      this.detach(c);
      c.unread.forEach((value: ReplyLink) => this.notifications.cancel(value.id));
      this.states.delete(id);
      this.pump();
    }
  }

  revokeMemory(): void {
    this.frozen = true;
    try {
      this.states.forEach((c: ConversationState) => {
        c.confirmations = [];
        c.badges = [];
        c.queue.items.forEach((q: QueueMessage) => {
          q.memory = false;
          q.automatic = false;
          q.history = false;
          q.agent = false;
          if (c.id !== TEMPORARY_ID) {
            this.journal?.update(q);
          }
        });
        if (c.active?.item.memory) {
          c.active.revoked = true;
          this.stop(c.id, 'revoked');
        }
      });
    } finally {
      this.frozen = false;
      this.pump();
    }
  }

  pauseForConnection(): void {
    this.frozen = true;
    this.states.forEach((c: ConversationState) => {
      this.stop(c.id, 'connection');
      if (c.job) { c.job.ready = false; }
      c.confirmations = [];
      if (c.queue.items.length) {
        c.queue.paused = '连接已更改，确认后继续';
        this.save(c);
      }
      c.unread.forEach((value: ReplyLink) => this.notifications.cancel(value.id));
    });
    this.sessionKey = '';
    this.frozen = false;
    this.releaseIfIdle();
  }

  withdraw(id: string, message: string): boolean {
    const c = this.state(id);
    const item = c.queue.items.find((q: QueueMessage): boolean => q.id === message);
    if (!item || c.active?.item === item) {
      return false;
    }
    try {
      if (c.id !== TEMPORARY_ID) {
        this.journal?.remove(item);
      } else {
        this.files?.withdraw(id, message);
      }
      this.forgetUnused(id, item.files ?? []);
      c.queue.remove(message);
      if (!c.queue.items.length) {
        c.queue.paused = '';
        this.save(c);
      }
      this.events.emit('queue', id);
      return true;
    } catch {
      return false;
    }
  }

  async edit(id: string, message: string, text: string): Promise<boolean> {
    const sent = clockNow();
    const c = this.state(id);
    const q = c.queue.items.find((v: QueueMessage): boolean => v.id === message);
    if (!q || q.reading || (!text.trim() && !q.files?.length) || !this.background.foreground || !this.background.available()) {
      return false;
    }
    try {
      let safe = canStoreText(text, this.sessionKey);
      if (this.alias) {
        const record = await this.vault.load(this.alias, this.config);
        safe = canStoreText(text, record.value);
        record.value = '';
      }
      if (!safe || !this.background.foreground || !this.background.available() ||
        this.states.get(id) !== c || c.active?.item === q || !c.queue.items.includes(q)) {
        return false;
      }
      const updated = JSON.parse(JSON.stringify(q)) as QueueMessage;
      updated.text = text.trim();
      updated.submittedAt = sent.at;
      updated.zone = sent.zone;
      updated.approvedHistory = undefined;
      updated.market = q.market && webPermission(text) !== 'blocked';
      updated.web = q.web && webPermission(text) !== 'blocked' &&
        (id !== TEMPORARY_ID || webPermission(text) === 'explicit');
      updated.memory = q.memory && !skipMemory(text);
      updated.automatic = q.automatic && !skipSave(text);
      if (id !== TEMPORARY_ID) {
        this.journal?.update(updated);
      }
      c.queue.items = c.queue.items.map((v: QueueMessage): QueueMessage => v === q ? updated : v);
      this.events.emit('queue', id);
      return true;
    } catch {
      return false;
    }
  }

  acknowledge(id: string): void {
    const c = this.state(id);
    if (c.unknown >= 0) {
      this.journal?.resolve(id);
      c.unknown = -1;
      c.issue = '';
      this.events.emit('queue', id);
    }
  }

  async continueQueue(id: string): Promise<boolean> {
    const c = this.state(id);
    if (!this.background.foreground || !this.background.available() || (!this.alias && !this.sessionKey) ||
      c.unknown >= 0 || c.active || c.job || !c.queue.items.length || c.queue.items.some((q: QueueMessage): boolean =>
        q.space !== this.space || endpoint(q.config) !== endpoint(this.config))) {
      return false;
    }
    try {
      c.queue.items.forEach((q: QueueMessage) => {
        q.connection = this.alias;
        if (id !== TEMPORARY_ID) {
          this.journal?.update(q);
        }
      });
      c.queue.paused = '';
      c.failure = '';
      this.save(c);
      this.events.emit('queue', id);
      await this.pump();
      return true;
    } catch {
      return false;
    }
  }

  private checkpointTask(task: ChatTask): void {
    if (task.began && task.item.thread !== TEMPORARY_ID && this.journal) {
      try {
        this.journal.checkpoint(task);
      } catch {
        this.warning = '无法保存当前进度，请检查剩余空间。';
      }
    }
  }

  private checkpoint(): void {
    this.states.forEach((c: ConversationState) => {
      if (c.active) {
        this.checkpointTask(c.active);
      }
    });
  }

  private releaseIfIdle(): void {
    if (!this.background.foreground && this.publishing === 0 &&
      !this.all().some((c: ConversationState): boolean => !!c.active && !c.active.waiting && !c.active.consent)) {
      this.background.release();
    }
  }

  private expire(): void {
    this.frozen = true;
    this.checkpoint();
    this.states.forEach((c: ConversationState) => {
      if (c.active && !c.active.waiting && !c.active.consent && !c.active.runner?.researchPaused) {
        this.stop(c.id, 'expired');
      }
    });
    this.frozen = false;
    this.events.emit('expired', '');
  }

  backgrounded(): void {
    if (!this.background.foreground) {
      return;
    }
    this.sessionKey = '';
    this.reading = false;
    this.persistPet();
    this.background.enterBackground(this.all().some((c: ConversationState): boolean =>
      c.active ? !c.active.runner?.researchPaused && (!c.active.consent || !!c.active.consent.choice) : !!c.job?.ready || !!c.queue.first()) || this.publishing > 0);
    this.checkpoint();
    this.events.emit('background', '');
  }

  foregrounded(): void {
    if (this.disposed) {
      return;
    }
    this.background.resume();
    this.states.forEach((c: ConversationState) => {
      const task = c.active;
      if (task?.waiting) {
        const resume = task.waiting;
        task.waiting = undefined;
        if (task.job) {
          this.armReading(task);
          resume();
        } else if (Date.now() - task.started >= 180000) {
          this.stop(c.id, 'timeout');
        } else {
          resume();
        }
      }
    });
    this.pump();
    this.events.emit('foreground', '');
  }

  pauseWindow(value: boolean): void {
    this.windowPaused = value;
    this.events.emit(value ? 'pausedWindow' : 'resumedWindow', '');
  }

  destroy(): void {
    this.checkpoint();
    this.persistPet();
    this.disposed = true;
    this.sessionKey = '';
    this.engine?.cancel();
    this.background.destroy();
    this.states.forEach((c: ConversationState) => this.detach(c));
    this.states.clear();
    this.reader?.lock();
    this.imports.clear();
    this.files?.clearTemporary();
    this.db?.close();
    this.db = undefined;
  }
}

// The entry ability owns this reference. A stand-alone view (preview) uses its own instance.
let abilityTasks: TaskManager | undefined = undefined;

export function bindTasks(manager?: TaskManager): void {
  abilityTasks = manager;
}

export function currentTasks(): TaskManager {
  return abilityTasks ?? new TaskManager();
}

export function ownedByAbility(manager: TaskManager): boolean {
  return abilityTasks === manager;
}

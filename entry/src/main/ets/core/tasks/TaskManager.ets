import { PetController } from '../pet/PetController';
import { loadPet, savePet } from '../pet/PetPreferences';
import { TaskEvent } from './TaskTypes';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AgentRunner } from '../agent/AgentRunner';
import { webPermission } from '../agent/ToolPolicy';
import { Settings, Turn, endpoint } from '../Chat';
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
import { TaskEvents, ChatTask, MemoryPrompt, QueueMessage, ReplyLink, ReplyMemory, ConversationState,
  MAX_RUNNING, TEMPORARY_ID, canStoreText } from './TaskTypes';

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
    this.background.onLock = () => {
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
    this.pet.signal(event.kind, this.selected === event.thread && this.reading, active?.stage ?? '', count, unread, now);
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
      this.journal = new TaskJournal(db);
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
  connect(config: Settings, alias: string, session: string, reset: boolean = false): void {
    const space = this.db?.space ?? config.base;
    const changed = !this.attached || space !== this.space || this.alias !== alias ||
      endpoint(config) !== endpoint(this.config) || reset;
    this.config = config;
    this.alias = alias;
    this.sessionKey = this.background.foreground && !this.background.locked ? session : '';
    if (!changed) {
      return;
    }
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
      !!c.active || c.queue.items.length > 0 || c.unread.length > 0 || !!c.failure ||
      c.confirmations.length > 0 || c.unknown >= 0);
  }

  running(): number {
    let count = 0;
    this.states.forEach((c: ConversationState) => {
      if (c.active) {
        count++;
      }
    });
    return count;
  }

  hasWork(): boolean {
    return this.all().some((c: ConversationState): boolean => !!c.active || !!c.queue.first());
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

  private eligible(q: QueueMessage): boolean {
    return q.space === this.space && q.connection === this.alias &&
      (!this.db || this.space === this.db.space) && endpoint(q.config) === endpoint(this.config);
  }

  async enqueue(item: QueueMessage, interrupt: boolean, initialKey: string, fromBlank: boolean = false): Promise<void> {
    if (this.disposed || this.frozen || !this.eligible(item) || !canStoreText(item.text, initialKey) || !item.text.trim()) {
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
      }
    }
    c.revision++;
    c.editing = undefined;
    c.draft = '';
    if (c.queue.items.length === 0 && c.unknown < 0 && !previous) {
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

  private async pump(immediate: string = '', key: string = ''): Promise<void> {
    if (this.disposed || this.frozen || !this.background.available()) {
      return;
    }
    const ready: QueueMessage[] = [];
    this.states.forEach((c: ConversationState) => {
      const q = c.queue.first();
      if (!c.active && q && c.unknown < 0) {
        ready.push(q);
      }
    });
    ready.sort((a: QueueMessage, b: QueueMessage): number => a.order - b.order);
    const starts: Promise<void>[] = [];
    for (let i = 0; i < ready.length && this.running() < MAX_RUNNING; i++) {
      const q = ready[i];
      const c = this.state(q.thread);
      if (c.active || c.queue.first() !== q) {
        continue;
      }
      if (!this.eligible(q) || (!this.alias && !this.sessionKey)) {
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
      starts.push(this.start(task, q.id === immediate ? key : ''));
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
      if (++task.http > 8 || Date.now() - task.started >= 180000 ||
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
      task.scope = this.memory.snapshot();
      item.automatic = item.memory && item.automatic && task.scope.automatic && !skipSave(item.text);
      task.scope.automatic = item.automatic;
      task.scope.history = task.scope.history && item.history;
      task.turns = !temporary && this.db ? this.db.readTurns(c.id) : c.volatileTurns.slice();
      task.question = task.turns.length;
      const question = new Turn('user', item.text);
      question.at = Date.now();
      question.mode = item.automatic ? 'ordinary' : 'private';
      task.turns.push(question);
      if (!temporary && this.journal) {
        this.journal.begin(task);
      } else {
        c.volatileTurns = task.turns.slice();
      }
      task.began = true;
      c.queue.remove(item.id);
      this.events.emit('begin', c.id, 'prepare');
      if (item.memory && this.engine) {
        task.recall = await this.engine.prepare(item.text, c.id, initial, item.picked, item.agent, item.history);
        task.request.selected = task.recall.selected;
      } else if (item.memory) {
        task.request = this.memory.prepare(item.config.base, item.text, initial, item.suggest && !item.web);
      }
      if (!this.live(task)) {
        return;
      }
      if (item.agent && this.db) {
        const blocks = this.db.exclusions();
        task.tools = new MemorySession(this.db, task.scope, c.id, item.text, task.recall,
          (value: string): boolean => !task.runner?.protects(value) && recallSafe(value, '', blocks));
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
    runner.authorize = (kind: string, send: (value: string) => void) => {
      this.resumeCall(task, kind, send);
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
    runner.start(item.config, key, task.input(), task.request.selected.context, !!task.request.evidence, item.web, task.tools);
  }

  private answer(task: ChatTask, result: string, success: boolean): Turn {
    const answer = new Turn('assistant', result);
    const runner = task.runner;
    const recall = task.recall;
    answer.successful = success;
    answer.at = Date.now();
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
    if (runner?.usedWeb()) {
      answer.search = runner.searchInfo(result, !success);
      if (answer.search?.interrupted) {
        answer.successful = false;
      }
    }
    return answer;
  }

  private learn(task: ChatTask, c: ConversationState): void {
    if (task.revoked || !task.item.memory || !this.memory.enabled() || c.id === TEMPORARY_ID) {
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
    if (!issue && !refused && task.item.web && !runner?.usedWeb() && webPermission(task.item.text) === 'explicit') {
      notice = '模型未调用搜索工具，本次回答未经联网核实。';
    }
    return notice;
  }

  private finish(task: ChatTask, text: string, issue: string, refused: boolean): void {
    if (!this.live(task)) {
      return;
    }
    const c = this.state(task.item.thread);
    clearTimeout(task.deadline);
    task.waiting = undefined;
    const cut = task.stopping === 'cut';
    const result = cut ? task.partial : (text || (task.stopping ? task.partial : ''));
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
    c.active = undefined;
    task.tools = undefined;
    task.runner = undefined;
    if (success && saved && !this.background.foreground && link && answer) {
      this.notify(link, answer.content, c);
    }
    if (!success && /网络|域名|连接中断|响应头/.test(issue)) {
      this.events.emit('network', c.id);
    }
    this.events.emit(saved ? status : 'failed', c.id);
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

  stop(id: string, reason: string = 'stop'): void {
    const task = this.states.get(id)?.active;
    if (task) {
      task.stopping = reason;
      if (task.runner) {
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
      task.runner?.stop();
      task.tools = undefined;
    }
  }

  forget(id: string): void {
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
      }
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
    const c = this.state(id);
    const q = c.queue.items.find((v: QueueMessage): boolean => v.id === message);
    if (!q || !text.trim() || !this.background.foreground || !this.background.available()) {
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
      c.unknown >= 0 || c.active || !c.queue.items.length || c.queue.items.some((q: QueueMessage): boolean =>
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
      !this.all().some((c: ConversationState): boolean => !!c.active && !c.active.waiting)) {
      this.background.release();
    }
  }

  private expire(): void {
    this.frozen = true;
    this.checkpoint();
    this.states.forEach((c: ConversationState) => {
      if (c.active && !c.active.waiting) {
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
    this.background.enterBackground(this.hasWork() || this.publishing > 0);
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
        if (Date.now() - task.started >= 180000) {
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

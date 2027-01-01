import { AttachmentSheet, FileStrip, FilePreview, PasswordSheet } from './AttachmentViews';
import { FileResult, FileCard, FileMeta, FileRef, FileCitation, FilePoint, fileIssue, cloneRefs, isDocument, MAX_FILES } from '../core/files/FileTypes';
import { sameRefs } from '../core/files/AttachmentStore';
import { ImportHandler } from '../core/files/AttachmentManager';
import { pickFiles, pastedPhoto, cameraPhoto, legacyPreview, PhotoGrant } from '../core/files/FilePicker';
import { ReadingPlan, planReading, readingEstimate, fullReading } from '../core/files/ReadingPlan';
import { FEATURE_LABELS } from '../core/files/FileWire';
import { sentScope, fileTargets, relatedCards, continuesFileAnswer, followLabel, chooseFileFirst, followPosition } from '../core/files/FileSession';
import { taskLabel } from '../core/tasks/TaskTypes';
import { PetLayer, PetLayout } from './PetLayer';
import { PetSettings } from './PetSettings';
import { PetRect } from '../core/pet/PetPhysics';
import { PetPreferences, cleanPreferences, savePet } from '../core/pet/PetPreferences';
import { NotificationOptions } from '../core/tasks/NotificationManager';
import { Composer } from './Composer';
import { LengthMetrics } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CredentialStore, SessionMatch, validSecret, connectionError } from '../core/CredentialStore';
import { SearchInfo, SourceLink, publicHost } from '../core/WebSearch';
import { FormulaReply } from './FormulaReply';
import { hasFormula } from '../core/Formula';
import { CalculationCard } from './CalculationCard';
import { CalculationCardData } from '../core/finance/CalculationSession';
import { readable } from '../core/finance/engine.js';
import { formulaPieces, FormulaPiece } from '../core/Formula';
import { SearchReply, SourcePanel } from './SearchReply';
import { Archive, loadArchive, saveArchive } from '../core/Archive';
import { Settings, Thread, Turn, endpoint, normalizeBase, usesHighReasoning } from '../core/Chat';
import { ClockStamp, clockNow } from '../core/TimeContext';
import { AgentRunner } from '../core/agent/AgentRunner';
import { webPermission } from '../core/agent/ToolPolicy';
import { MemoryScope, MemoryRef, Note, normalizedNote, Suggestion, classifyNote, explicitNotes, localAction, noteError } from '../core/MemoryPolicy';
import { ChangeSet, MemoryStore } from '../core/MemoryStore';
import { MemoryDatabase } from '../core/MemoryDatabase';
import { Topic } from '../core/MemoryBook';
import { recallSafe } from '../core/MemoryLearner';
import { PendingTopic, skipMemory, skipSave } from '../core/tools/MemorySession';
import { MemoryEngine } from '../core/MemoryEngine';
import { MemoryUsage } from '../core/MemorySummarizer';
import { RecallCard } from '../core/MemoryRetriever';
import { RecallPanel } from './RecallPanel';
import { util } from '@kit.ArkTS';
import { MemoryPanel } from './MemoryPanel';

import { TaskManager, currentTasks, ownedByAbility } from '../core/tasks/TaskManager';
import { ConversationState, QueueMessage, ReplyLink, ReplyMemory, TaskEvent, TEMPORARY_ID, canStoreText } from '../core/tasks/TaskTypes';
import { TaskRow } from '../core/tasks/TaskRow';


@Entry
@Component
struct Index {
  @State private config: Settings = new Settings();
  @State private history: Thread[] = [];
  @State private turns: Turn[] = [];
  @State private current: string = '';
  @State private panel: string = '';
  @State private draft: string = '';
  @State private fileCards: FileCard[] = [];
  @State private searchAsk: string = '';
  @State private searchTask: string = '';
  @State private fileWeb: boolean = false;
  @State private featureStates: string[] = [];
  @State private featureError: string = '';
  @State private fileHint: string = '';
  @State private choosingFile: boolean = false;
  private linkedFiles: FileCard[] = [];
  private recentCards: FileCard[] = [];
  @State private priorFiles: FileCard[] = [];
  @State private preview: FileCard | undefined = undefined;
  @State private previewPoint: FilePoint = new FilePoint();
  @State private previewIndex: number = -1;
  @State private preparingFile: string = '';
  @State private passwordRetry: boolean = false;
  @State private bookStatus: string = '';
  @State private bookPercent: number = 0;
  @State private bookTitle: string = '';
  private bookStep: string = '';
  @State private bookPaused: boolean = false;
  @State private bookWaiting: boolean = false;
  @State private bookPausing: boolean = false;
  @State private notePreview: string = '';
  @State private noteWarning: string = '';
  private passAnswer?: (password: string) => void;
  private pickEpoch: number = 0;
  private sessionMatch: SessionMatch = new SessionMatch();
  private fileReconnect?: (allowed: boolean) => void;
  @State private writing: boolean = false;
  @State private partial: string = '';
  @State private notice: string = '';
  @State private diskWarning: string = '';
  @State private inputBase: string = '';
  @State private inputModel: string = '';
  @State private inputKey: string = '';
  @State private useResponses: boolean = false;
  @State private useStream: boolean = true;
  @State private formError: string = '';
  @State private configured: boolean = false;
  @State private connectionId: string = '';
  @State private remember: boolean = false;
  @State private vaultBusy: boolean = false;
  @State private vaultNotice: string = '';
  @State private orphaned: boolean = false;
  @State private showQueries: boolean = false;
  @State private searches: string[] = [];
  @State private allowWeb: boolean = true;
  @State private webPaused: boolean = false;
  private memoryPaused: boolean = false;
  @State private memoryProgress: string = '';
  @State private topics: Topic[] = [];
  private ordinaryOnce: string = '';
  @State private searchProgress: string = '';
  @State private sourceList: SearchInfo = new SearchInfo();
  @State private searchFailure: string = '';
  private searchedQuestion: string = '';
  private tasks: TaskManager = currentTasks();
  private vault: CredentialStore = this.tasks.vault;
  private unsubscribe?: () => void;
  private ready: boolean = false;
  private draftTimer: number = -1;
  private anchor: number = 0;
  private gestureScroll: boolean = false;
  private listHeight: number = 0;
  private extraHeight: number = 0;
  private headerBottom: number = 60;
  @State private petFits: boolean = true;
  @State private petPrefs: PetPreferences = new PetPreferences();
  @State private alertPrefs: NotificationOptions = new NotificationOptions();
  @State private petField: PetLayout = new PetLayout();
  @State private allowedNotifications: boolean = false;
  @State private petWarning: string = '';
  @State private petReady: boolean = false;
  @State private petVisible: boolean = true;
  private widths: Map<string, number> = new Map<string, number>();
  private screenWidth: number = 0;
  private composerY: number = 0;
  private fieldTimer: number = -1;
  @State private haptics: boolean = true;
  @State private follow: boolean = true;
  @State private taskRows: TaskRow[] = [];
  @State private unreadCount: number = 0;
  @State private queue: QueueMessage[] = [];
  @State private pausedQueue: string = '';
  @State private researching: boolean = false;
  @State private researchHeld: boolean = false;
  @State private unknown: number = -1;
  @State private queueError: string = '';
  @State private editingId: string = '';
  @State private editingText: string = '';
  @State private canInterrupt: boolean = false;
  private confirmedStop: boolean = false;
  private lifecycle: number = 0;
  private hidden: boolean = false;
  private restoredConsent: boolean = false;
  @State private temporary: boolean = false;
  @State private scope: MemoryScope = new MemoryScope();
  @State private paused: boolean = false;
  @State private allowSaved: boolean = false;
  @State private assist: boolean = false;
  @State private existingNotes: boolean = false;
  @State private memoryError: string = '';
  @State private memoryQuery: string = '';
  @State private memoryReady: boolean = false;
  @State private localChange: ChangeSet = new ChangeSet();
  @State private badges: ReplyMemory[] = [];
  private memory: MemoryStore = this.tasks.memory;
  private apiKey: string = '';
  private directory: string = '';
  private scroller: Scroller = new Scroller();
  private active: AgentRunner | undefined = undefined;
  private scrollTimer: number = -1;

  private database?: MemoryDatabase;
  private engine?: MemoryEngine;
  @State private separate: boolean = false;
  @State private returnDefault: boolean = false;
  @State private spaces: string[] = [];
  @State private chosen: string = '';
  @State private view: string = '';
  @State private cards: RecallCard[] = [];
  @State private usage: MemoryUsage = new MemoryUsage();
  @State private recallCost: number = 0;
  private disposed: boolean = false;

  async aboutToAppear(): Promise<void> {
    this.disposed = false;
    this.vaultBusy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const db = await this.tasks.open(context);
      if (this.disposed) {
        return;
      }
      this.database = db;
      this.directory = context.filesDir;
      this.diskWarning = db.warning;
      this.openArchive(db.archive());
      hilog.info(0x0001, 'InkStore', 'page-ready');
    } catch (error) {
      const code = (error as BusinessError).code;
      hilog.error(0x0001, 'InkStore', 'page-error=%{public}d', Number.isInteger(code) ? code : 0);
      this.directory = '';
      this.database = undefined;
      this.engine = undefined;
      this.memory = new MemoryStore();
      this.memoryReady = false;
      this.history = [];
      this.turns = [];
      this.current = '';
      this.connectionId = '';
      this.configured = false;
      this.diskWarning = '加密存档无法打开，已暂停保存。请检查存储空间后重启。';
    } finally {
      this.vaultBusy = false;
    }
  }

  private openArchive(archive: Archive): void {
    try {
      this.config = archive.config;
      this.history = archive.threads;
      this.connectionId = archive.connectionId ?? '';
      this.configured = !!this.connectionId;
      if (this.database) {
        this.spaces = this.database.spacesFor(this.config.base);
        if (!this.tasks.engine) {
          this.memory.attach(this.database, this.config.base, !this.connectionId);
          this.tasks.engine = new MemoryEngine(this.database, this.memory);
        }
        this.engine = this.tasks.engine;
        this.engine.changed = () => this.refreshMemory();
        if (!this.hidden && !this.connectionId) {
          this.engine.schedule();
        }
      } else {
        this.memory.open(this.directory, this.config.base);
      }
      this.tasks.connect(this.config, this.connectionId, this.apiKey);
      this.petPrefs = cleanPreferences(this.tasks.pet.settings);
      this.alertPrefs = this.tasks.notifications.options;
      this.haptics = this.petPrefs.haptics;
      this.petReady = true;
      this.observeTasks();
      this.refreshMemory();
      // Resolve an incoming reply before visiting the resume thread. Visiting it first
      // would acknowledge every later answer even when opening an earlier notification.
      const link = this.tasks.takeRoute();
      const target = link ? this.history.find((t: Thread): boolean =>
        t.id === link.thread && (t.count ?? 0) > link.pos) : undefined;
      const resume = target ?? (archive.resumeId === undefined ? this.history[0] :
        this.history.find((thread: Thread): boolean => thread.id === archive.resumeId));
      if (resume) {
        this.selectThread(resume, target && link ? link.pos : -1);
      }
      this.ready = true;
      if (!resume) {
        this.draft = this.tasks.state('').draft;
        this.refreshFiles();
        this.tasks.view('', true);
      }
      this.refreshTasks();
      this.openNotification();
      this.checkVault();
    } catch {
      if (this.database) {
        throw new Error('Cannot read encrypted archive');
      }
      this.directory = '';
      this.diskWarning = '无法读取存档。为保护旧记录，本次不会保存更改。';
    }
  }

  aboutToDisappear(): void {
    this.savePosition();
    this.disposed = true;
    this.sessionMatch.set('');
    this.cancelFileOperation();
    this.unsubscribe?.();
    this.unsubscribe = undefined;
    this.tasks.view('', false);
    if (this.engine) {
      this.engine.changed = () => {};
    }
    if (!ownedByAbility(this.tasks)) {
      this.tasks.destroy();
    }
    this.lifecycle++;
    this.writing = false;
    this.active = undefined;
    this.resetBadges();
    if (this.temporary) {
      this.tasks.forget(TEMPORARY_ID);
      this.draft = '';
      this.partial = '';
      this.turns = [];
    }
    clearTimeout(this.scrollTimer);
    clearTimeout(this.draftTimer);
    clearTimeout(this.fieldTimer);
    this.apiKey = '';
    this.inputKey = '';
    this.configured = false;
  }

  onBackPress(): boolean {
    if (this.vaultBusy) {
      return true;
    }
    if (this.panel) {
      this.closePanel();
      return true;
    }
    if (this.temporary) {
      this.leaveTemporary();
      return true;
    }
    return false;
  }

  private persist(): void {
    if (!this.directory) {
      return;
    }
    try {
      if (this.database) {
        this.database.settings(this.config, this.connectionId, this.current, this.database.space);
      } else {
        saveArchive(this.directory, this.config, this.history, this.connectionId, this.current);
      }
      this.diskWarning = '';
    } catch {
      this.diskWarning = '保存失败，请删除不需要的对话，或检查剩余空间。';
    }
  }

  private async notificationAccess(open: boolean = false, ask: boolean = false): Promise<void> {
    const service = this.tasks.notifications;
    this.allowedNotifications = open ? await service.settings() : await service.permission(ask);
    if (!this.allowedNotifications && ask) {
      this.petWarning = '系统通知尚未启用。你可以从系统设置打开，应用内未读提醒仍会保留。';
    } else {
      this.petWarning = '';
    }
  }

  private async savePreferences(prefs: PetPreferences, alerts: NotificationOptions, reset: boolean): Promise<void> {
    const db = this.database;
    const clean = cleanPreferences(prefs);
    const epoch = this.lifecycle;
    if (!db) {
      this.petWarning = '加密存档不可用。';
      return;
    }
    try {
      let valid = canStoreText(clean.name, this.apiKey);
      if (this.connectionId && clean.name !== this.petPrefs.name) {
        const record = await this.vault.load(this.connectionId, this.config);
        valid = canStoreText(clean.name, record.value);
        record.value = '';
      }
      if (!valid || epoch !== this.lifecycle || this.hidden) {
        this.petWarning = '请检查名称或重新解锁。';
        return;
      }
      db.write(() => {
        savePet(db, clean);
        this.tasks.notifications.save(alerts);
      });
      this.tasks.pet.configure(clean, Date.now(), reset);
      this.applyPetLayout(clean);
      this.alertPrefs = alerts;
      this.haptics = clean.haptics;
      this.closePanel();
      this.updateField();
    } catch {
      this.petWarning = '未能保存桌宠设置，请解锁并检查空间。';
    }
  }

  // A rail change can change line wrapping. Preserve the reader's item and offset, not just a scroll percentage.
  private applyPetLayout(next: PetPreferences): void {
    const changed = this.petPrefs.dock !== next.dock || this.petPrefs.enabled !== next.enabled ||
      this.petPrefs.size !== next.size;
    this.petPrefs = next;
    if (changed) this.preserveReading();
  }

  private preserveReading(): void {
    if (!this.turns.length || this.gestureScroll || this.hidden) return;
    if (this.follow) {
      this.bottom();
      return;
    }
    const id = this.current;
    const index = this.anchor;
    let offset = 0;
    try {
      offset = this.scroller.getItemRect(index).y;
    } catch {
      return;
    }
    clearTimeout(this.scrollTimer);
    this.scrollTimer = setTimeout(() => {
      if (!this.disposed && !this.hidden && !this.panel && !this.follow && !this.gestureScroll &&
        this.current === id && index < this.turns.length) {
        this.scroller.scrollToIndex(index, false, ScrollAlign.START, { extraOffset: LengthMetrics.vp(-offset) });
        this.scheduleField();
      }
    }, 60);
  }

  private updateField(scrolling: boolean = false): void {
    if (!this.petPrefs.enabled || this.screenWidth < 1 || this.composerY < 1 || this.disposed) {
      return;
    }
    const fits = this.screenWidth >= this.petPrefs.size &&
      this.composerY - this.extraHeight - this.headerBottom >= this.petPrefs.size + 96;
    if (this.petFits !== fits) {
      this.petFits = fits;
      this.preserveReading();
    }
    if (!fits) return;
    const field = new PetLayout();
    field.headerBottom = this.headerBottom;
    const top = this.petPrefs.dock === 'top';
    const origin = this.headerBottom + (top ? this.petPrefs.size : 0);
    field.listTop = origin;
    field.width = this.screenWidth;
    field.floor = this.composerY + 4;
    field.scrolling = scrolling || this.gestureScroll;
    field.reading = !this.follow;
    if (this.turns.length) {
      const bottom = this.listHeight + origin;
      if (field.scrolling || !this.listHeight) {
        field.blocked.push(new PetRect(0, origin, field.width, Math.max(0, bottom - origin)));
      } else {
        const end = Math.min(this.turns.length + (this.writing ? 1 : 0), this.anchor + 24);
        for (let i = this.anchor; i < end; i++) {
          try {
            const rect = this.scroller.getItemRect(i);
            if (rect.height > 0) {
              const y = Math.max(origin, origin + rect.y - 4);
              const height = Math.min(origin + rect.y + rect.height + 4, bottom) - y;
              if (height <= 0) {
                continue;
              }
              const bubble = this.turns[i]?.role === 'user' ? this.widths.get(this.current + '/' + i) : undefined;
              const x = bubble ? Math.max(0, field.width - bubble - 28) : 0;
              const answer = this.turns[i];
              const detail = this.badges.find((entry: ReplyMemory): boolean => entry.index === i);
              const count = Number(!!answer?.cost) + Number(!!answer?.written?.length) +
                Number(!!detail?.change.saved) + Number(!!detail?.refs.length && !this.engine);
              const badge = (answer?.role === 'assistant' && count > 0) || (!answer && !!this.memoryProgress);
              if (badge) {
                const left = this.sideInset('left');
                const right = this.sideInset('right');
                const protectedTop = origin + rect.y - this.petPrefs.size - 12;
                const start = Math.max(origin, protectedTop);
                const extent = this.petPrefs.size + 20 + Math.max(1, count) * 40;
                const stop = Math.min(bottom, protectedTop + extent);
                if (stop > start) {
                  field.badges.push(new PetRect(left, start, Math.max(0, field.width - left - right), stop - start));
                }
              }
              field.blocked.push(new PetRect(x, y, field.width - x, height));
              if (!badge && x >= this.petPrefs.size + 10) {
                field.platforms.push(new PetRect(0, y + height, x - 5, 1));
              }
              if (!badge && y - origin >= this.petPrefs.size) {
                field.platforms.push(new PetRect(x, y, field.width - x, 1));
              }
            }
          } catch {
            field.blocked = [new PetRect(0, origin, field.width, Math.max(0, bottom - origin))];
            break;
          }
        }
      }
    } else {
      field.blocked.push(new PetRect(24, (field.floor + origin) / 2 - 48, field.width - 48, 96));
    }
    const baseY = this.composerY - (this.tasks.pet.docked() || (!this.turns.length && !this.localChange.saved) ?
      0 : this.petPrefs.size);
    const extraTop = baseY - this.extraHeight;
    if (this.extraHeight > 0) {
      field.badges.push(new PetRect(this.sideInset('left'), extraTop - 2,
        field.width - this.sideInset('left') - this.sideInset('right'), baseY - extraTop + 2));
    }
    if (this.localChange.saved) {
      const left = this.sideInset('left');
      const top = Math.max(origin, extraTop - this.petPrefs.size - 12);
      field.badges.push(new PetRect(left, top, field.width - left - this.sideInset('right'), Math.max(0, baseY - top)));
    }
    this.petField = field;
  }

  private sideInset(side: string): number {
    return this.petFits && this.petPrefs.enabled && this.petPrefs.dock === side ? this.petPrefs.size + 4 : 20;
  }

  private scheduleField(): void {
    clearTimeout(this.fieldTimer);
    this.fieldTimer = setTimeout(() => this.updateField(), 90);
  }

  private observeTasks(): void {
    this.unsubscribe?.();
    this.unsubscribe = this.tasks.events.listen((event: TaskEvent) => this.onTask(event));
  }

  private onTask(event: TaskEvent): void {
    if (this.disposed) {
      return;
    }
    const kind = event.kind;
    if (kind === 'position') {
      this.applyPetLayout(cleanPreferences(this.tasks.pet.settings));
      this.updateField();
      this.scheduleField();
      return;
    }
    if (kind === 'typing') {
      return;
    }
    if (kind === 'draftRecovered' && event.thread === this.current && !this.draft && !this.fileCards.length) {
      this.draft = this.tasks.state(this.current).draft;
      this.refreshFiles();
      return;
    }
    if (kind === 'attachments') {
      if (event.thread === this.current) { this.refreshFiles(); }
      return;
    }
    if (kind === 'lock') {
      this.cancelFileOperation();
      if (['preview', 'password', 'fileNote'].includes(this.panel)) { this.closePanel(); }
    }
    if (kind === 'lock' || kind === 'background') {
      this.apiKey = '';
      this.inputKey = '';
      this.configured = !!this.connectionId;
      return;
    }
    if (kind === 'route' || kind === 'foreground') {
      this.openNotification();
      this.askPending();
      return;
    }
    if (kind === 'text') {
      if (event.thread === this.current && !this.hidden) {
        this.partial = this.tasks.state(this.current).active?.partial ?? '';
        this.bottom();
      }
      return;
    }
    if (kind === 'incompatible') {
      this.assist = false;
    }
    const updateHistory = ['begin', 'done', 'cut', 'failed', 'stop', 'connection', 'timeout', 'revoked', 'expired', 'queued'].includes(kind);
    if (updateHistory && event.thread && event.thread !== TEMPORARY_ID) {
      if (this.database) {
        this.history = this.database.history();
      } else if (kind !== 'queued') {
        this.commitLegacy(event.thread);
      }
    }
    this.webPaused = this.tasks.webPaused;
    this.memoryPaused = this.tasks.memoryPaused;
    if (this.tasks.warning) {
      this.diskWarning = this.tasks.warning;
    }
    if (event.thread === this.current) {
      this.syncTask(updateHistory);
      if (kind === 'begin' || kind === 'done' || kind === 'cut' || kind === 'progress') {
        this.bottom();
      }
    }
    if (kind === 'done' || kind === 'learned' || kind === 'failed' || kind === 'stop') {
      this.refreshMemory();
      this.askPending();
    }
    this.refreshTasks();
  }

  private commitLegacy(id: string): void {
    const item = new Thread();
    item.id = id;
    item.base = this.config.base;
    item.turns = this.tasks.turns(id);
    if (item.turns.length) {
      item.title = item.turns[0].content.replace(/\s+/g, ' ').slice(0, 32);
      this.history = [item].concat(this.history.filter((t: Thread): boolean => t.id !== id));
      this.persist();
    }
  }

  private syncTask(reload: boolean): void {
    const state = this.tasks.state(this.current);
    const task = state.active;
    this.writing = !!task;
    this.searchAsk = task?.consent && !task.consent.choice ? task.consent.query : '';
    this.searchTask = task?.item.id ?? '';
    if (reload) { this.fileWeb = this.tasks.allowsFileSearch(this.current); }
    this.canInterrupt = task?.began === true && !task.stopping;
    this.active = task?.runner;
    this.partial = task?.partial ?? '';
    this.searchProgress = task?.webStatus ?? '';
    this.searches = task?.searches.slice() ?? [];
    const job = task?.job ?? state.job;
    this.bookStatus = job?.progress() ?? '';
    const step = job ? job.item.id + '/' + job.at : '';
    if (step !== this.bookStep) {
      this.bookStep = step;
      this.bookPercent = job ? Math.floor(100 * job.at / Math.max(1, job.plan.batches.length)) : 0;
      this.bookTitle = '';
      if (job) {
        const batch = job.plan.batches[job.at];
        if (batch?.kind === 'read') {
          try {
            const meta = this.tasks.files?.meta(this.current, job.plan.files[batch.file].id);
            if (meta) {
              let chapter = '';
              let page = 0;
              for (const mark of meta.outline ?? []) {
                const n = Number(mark.split(' · ')[0]);
                if (n <= batch.first && n > page) { chapter = mark.slice(mark.indexOf(' · ') + 3); page = n; }
              }
              this.bookTitle = meta.name + (chapter ? ' · ' + chapter : (batch.label ? ' · ' + batch.label : ''));
            }
          } catch {}
        } else { this.bookTitle = '汇总 ' + job.plan.files.length + ' 份文档'; }
      }
    }
    this.researching = !!task?.runner?.calc.research.active && !task?.consent;
    this.researchHeld = !!task?.runner?.researchPaused;
    this.bookPaused = !!state.job;
    this.bookWaiting = !!state.job?.ready;
    this.bookPausing = !!task?.job?.pause;
    this.memoryProgress = task?.stage === 'suspended' ? '已暂停，等待回到前台' :
      (task && ['photo', 'document', 'code', 'folder', 'files', 'scan', 'paging', 'table', 'granted'].includes(task.stage) ?
        (task.fileProgress || taskLabel(task.stage) + '…') : (task?.memoryStatus ?? ''));
    if (!task) {
      this.showQueries = false;
    }
    this.notice = state.issue;
    this.searchedQuestion = state.failedQuestion;
    this.searchFailure = state.failure === 'failed' && !!state.failedQuestion &&
      (this.webPaused || webPermission(state.failedQuestion) === 'explicit') ? 'failed' : '';
    this.queue = state.queue.items.slice();
    this.pausedQueue = state.queue.paused;
    this.unknown = state.unknown;
    if (reload) {
      this.turns = this.tasks.turns(this.current);
      this.refreshFiles();
      this.scheduleField();
      this.badges = state.badges.slice();
    }
  }

  private refreshTasks(): void {
    const rows: TaskRow[] = [];
    this.tasks.all().forEach((state: ConversationState) => {
      if (state.id === TEMPORARY_ID && !this.temporary) {
        return;
      }
      const row = new TaskRow();
      row.id = state.id;
      row.title = state.id === TEMPORARY_ID ? '临时聊天' :
        (this.history.find((t: Thread): boolean => t.id === state.id)?.title ?? '新对话');
      row.status = state.label();
      row.unread = state.unread.length;
      row.active = !!state.active;
      row.waiting = state.queue.items.length;
      row.paused = !!state.queue.paused;
      rows.push(row);
    });
    this.taskRows = rows.sort((a: TaskRow, b: TaskRow): number => Number(b.active) - Number(a.active) || b.unread - a.unread);
    this.unreadCount = this.tasks.unread().length;
  }

  private statusOf(id: string, rows: TaskRow[]): string {
    const row = rows.find((r: TaskRow): boolean => r.id === id);
    if (!row) {
      return '';
    }
    return row.status + (row.active && row.unread ? ' · ' + row.unread + ' 新' : '') +
      (row.waiting && row.active ? ' · 等 ' + row.waiting : '');
  }

  private askPending(): void {
    if (this.hidden || this.panel || this.temporary || this.writing || !this.tasks.background.foreground) {
      return;
    }
    const c = this.tasks.state(this.current);
    const prompt = c.confirmations.shift();
    if (prompt) {
      if (prompt.proposals.length) {
        this.confirmTopics(prompt.proposals, this.current, prompt.pos);
      } else if (prompt.plan) {
        const badge = new ReplyMemory();
        badge.index = prompt.pos;
        this.recordChange(prompt.plan, badge);
      }
    }
  }

  private openNotification(): void {
    if (this.hidden || this.disposed || !this.database || this.temporary) {
      return;
    }
    const link = this.tasks.takeRoute();
    if (link) {
      this.openReply(link);
    }
  }

  private openReply(link: ReplyLink): void {
    const item = this.history.find((thread: Thread): boolean => thread.id === link.thread);
    if (!item || this.temporary || (item.count ?? 0) <= link.pos) {
      return;
    }
    this.selectThread(item, link.pos);
  }

  private envelope(): void {
    const links = this.tasks.unread();
    if (links.length === 1 && !this.temporary) {
      this.openReply(links[0]);
    } else {
      this.openPanel('tasks');
    }
  }

  private openPanel(name: string): void {
    if (name === 'pet') {
      this.petPrefs = cleanPreferences(this.tasks.pet.settings);
      this.alertPrefs = JSON.parse(JSON.stringify(this.tasks.notifications.options)) as NotificationOptions;
      this.notificationAccess();
    }
    this.tasks.view(this.current, false);
    this.panel = name;
    this.refreshTasks();
  }

  private showTask(id: string): void {
    const state = this.tasks.state(id);
    if (state.unread.length) {
      this.openReply(state.unread[0]);
      return;
    }
    if (id === TEMPORARY_ID) {
      this.closePanel();
      return;
    }
    const item = this.history.find((t: Thread): boolean => t.id === id);
    if (item) {
      this.selectThread(item);
    }
  }

  private savePosition(): void {
    clearTimeout(this.draftTimer);
    if (!this.ready) {
      return;
    }
    const c = this.tasks.state(this.current);
    c.follow = this.follow;
    c.anchor = this.anchor;
    if (this.turns.length > 0 && !this.follow) {
      try {
        c.offset = this.scroller.getItemRect(c.anchor).y;
      } catch {
        c.offset = 0;
      }
    }
    this.tasks.draft(this.current, this.draft);
  }

  private onDraft(value: string): void {
    this.draft = value;
    this.tasks.state(this.current).editing = value;
    this.linkDraft();
    clearTimeout(this.draftTimer);
    this.draftTimer = setTimeout(() => { this.tasks.draft(this.current, this.draft); }, 450);
    if (value) {
      this.tasks.events.emit('typing', this.current);
    }
  }

  private restorePosition(pos: number = -1): void {
    const c = this.tasks.state(this.current);
    this.anchor = pos >= 0 ? pos : c.anchor;
    this.follow = pos < 0 && c.follow;
    c.follow = this.follow;
    clearTimeout(this.scrollTimer);
    if (pos < 0 && this.follow) {
      this.bottom();
    } else if (this.turns.length) {
      this.scrollTimer = setTimeout(() => {
        if (c.id === this.current && !this.disposed) {
          this.scroller.scrollToIndex(Math.min(this.anchor, this.turns.length - 1), false, ScrollAlign.START,
            { extraOffset: LengthMetrics.vp(pos >= 0 ? 0 : -c.offset) });
        }
      }, 60);
    }
    if (pos >= 0 || this.follow) {
      this.tasks.markRead(c.id, pos >= 0 ? pos : 2147483647);
    }
  }

  private trackScroll(delta: number): void {
    if (!this.gestureScroll || !this.turns.length) {
      return;
    }
    const last = this.turns.length - 1 + (this.writing ? 1 : 0);
    let near = false;
    try {
      const rect = this.scroller.getItemRect(last);
      near = this.scroller.isAtEnd() || (rect.height > 0 && rect.y + rect.height <= this.listHeight + 48);
    } catch {
      // An older scroll event can outlive its List when the conversation changes.
      return;
    }
    if (delta < 0 || near) {
      this.follow = near;
      this.tasks.state(this.current).follow = near;
      if (!near) {
        clearTimeout(this.scrollTimer);
      } else {
        this.tasks.markRead(this.current);
      }
    }
  }

  private bottom(force: boolean = false): void {
    if (force) {
      this.follow = true;
      this.tasks.state(this.current).follow = true;
      this.tasks.markRead(this.current);
    }
    if (this.hidden || !this.follow || !this.turns.length || this.panel) {
      return;
    }
    clearTimeout(this.scrollTimer);
    const id = this.current;
    this.scrollTimer = setTimeout(() => {
      if (this.turns.length && this.current === id && !this.disposed && this.follow && !this.gestureScroll) {
        this.scroller.scrollEdge(Edge.Bottom);
        this.scheduleField();
      }
    }, 30);
  }

  private closePanel(): void {
    if (this.panel === 'settings') { this.finishFileReconnect(false); }
    if (this.panel === 'password' && this.passAnswer) {
      const done = this.passAnswer;
      this.passAnswer = undefined;
      done('');
    }
    this.preview = undefined;
    this.notePreview = '';
    this.noteWarning = '';
    this.priorFiles = [];
    this.choosingFile = false;
    this.inputKey = '';
    this.sourceList = new SearchInfo();
    this.allowSaved = false;
    this.memoryQuery = '';
    this.topics = [];
    this.formError = '';
    this.panel = '';
    this.editingId = '';
    this.editingText = '';
    this.cards = [];
    this.tasks.view(this.current, !this.hidden);
    this.scheduleField();
    this.askPending();
  }

  private selectThread(item: Thread, pos: number = -1): void {
    if (this.temporary || (this.database && item.space !== this.database.space)) {
      return;
    }
    if (this.ready) {
      this.savePosition();
    }
    this.cancelFileOperation();
    this.resetSearch();
    this.resetBadges();
    try {
      if (!this.database) {
        this.tasks.state(item.id).volatileTurns = item.turns.slice();
      }
      this.current = item.id;
      this.syncTask(true);
      this.database?.resume(item.id);
    } catch {
      this.diskWarning = '这段对话暂时无法读取。';
      return;
    }
    const selected = this.tasks.state(this.current);
    this.draft = selected.editing ?? selected.draft;
    this.linkDraft();
    if (item.base !== this.config.base) {
      this.notice = '此对话属于另一个接口。请切回原地址，或新建对话。';
    }
    this.closePanel();
    this.restorePosition(pos);
    this.refreshTasks();
  }

  private newChat(save: boolean = true): void {
    if (save && !this.temporary) {
      this.savePosition();
    }
    clearTimeout(this.scrollTimer);
    this.resetSearch();
    this.resetBadges();
    this.cancelFileOperation();
    this.current = '';
    this.syncTask(true);
    this.draft = this.tasks.state('').editing ?? this.tasks.state('').draft;
    this.follow = true;
    this.anchor = 0;
    this.notice = '';
    this.closePanel();
    this.database?.resume('');
    this.tasks.pet.welcome(Date.now());
    this.refreshTasks();
  }

  private deleteThread(id: string): void {
    this.getUIContext().showAlertDialog({
      title: '删除这段对话？', message: '删除后无法恢复。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', fontColor: '#BB3024', action: () => {
        this.tasks.forget(id);
        if (this.database) {
          try {
            this.engine?.cancel();
            this.database.deleteThread(id, this.config.base);
            this.memory.reload();
            this.refreshMemory();
            this.resetBadges();
            this.engine?.schedule();
          } catch {
            this.diskWarning = '删除未完成，请重试。';
            return;
          }
        }
        this.history = this.history.filter((item: Thread): boolean => item.id !== id);
        if (this.current === id) {
          this.newChat(false);
        }
        this.refreshTasks();
        this.persist();
      } }
    });
  }

  private settings(): void {
    if (this.vaultBusy) {
      return;
    }
    this.chosen = '';
    this.separate = false;
    this.returnDefault = false;
    this.remember = !!this.connectionId;
    this.inputBase = this.config.base;
    this.spaces = this.database?.spacesFor(this.config.base) ?? [];
    this.inputModel = this.config.model;
    this.useResponses = this.config.responses;
    this.useStream = this.config.stream;
    this.allowWeb = this.config.autoWeb !== false;
    this.inputKey = '';
    this.allowSaved = false;
    this.existingNotes = !this.temporary && this.memory.hasNotes(this.config.base);
    this.formError = '';
    this.openPanel('settings');
  }

  onPageHide(): void {
    this.savePosition();
    this.hidden = true;
    this.petVisible = false;
    this.tasks.view(this.current, false);
    this.lifecycle++;
    this.inputKey = '';
    this.allowSaved = false;
    this.apiKey = '';
    this.configured = !!this.connectionId;
    this.assist = false;
    if (!ownedByAbility(this.tasks)) {
      this.tasks.backgrounded();
    }
  }

  onPageShow(): void {
    if (this.hidden) {
      this.hidden = false;
      this.petVisible = true;
      this.scheduleField();
      if (!ownedByAbility(this.tasks)) {
        this.tasks.foregrounded();
      }
      this.tasks.view(this.current, !this.panel);
      this.syncTask(true);
      this.refreshTasks();
      if (this.restoredConsent) {
        this.engine?.schedule();
      }
      if (!this.vaultBusy && this.directory) {
        this.checkVault();
        this.tasks.notifications.permission();
      }
      this.bottom();
      this.openNotification();
      this.askPending();
      if (!this.panel && this.follow) {
        this.tasks.markRead(this.current);
      }
    }
  }

  private async checkVault(): Promise<void> {
    const epoch = this.lifecycle;
    const expected = this.connectionId;
    if (!this.vault.available()) {
      if (expected) {
        this.configured = false;
        this.vaultNotice = connectionError(24000017);
      }
      return;
    }
    try {
      const ids = await this.vault.inventory();
      if (epoch !== this.lifecycle || this.vaultBusy || expected !== this.connectionId) {
        return;
      }
      this.orphaned = ids.some((id: string): boolean => id !== expected);
      if (expected && !ids.includes(expected)) {
        this.configured = false;
        this.vaultNotice = '系统中未找到已保存的密钥，请重新填写或清除失效的记录。';
      } else {
        this.configured = !!expected || !!this.apiKey;
        this.vaultNotice = this.orphaned ? '有旧凭据待清理，可在连接设置中删除。' : '';
      }
    } catch (error) {
      if (expected && epoch === this.lifecycle && !this.vaultBusy && expected === this.connectionId) {
        this.vaultNotice = connectionError((error as BusinessError).code);
      }
    }
  }

  private async cleanupOld(): Promise<void> {
    if (this.vaultBusy || this.hidden || !this.directory) {
      return;
    }
    if (this.writing) {
      this.formError = '正在保存设置，请稍后再清理。';
      return;
    }
    const active = this.connectionId;
    this.lifecycle++;
    this.vaultBusy = true;
    this.formError = '';
    let phase = '查询';
    try {
      const ids = await this.vault.inventory();
      let failure: number = 0;
      for (let i = 0; i < ids.length; i++) {
        if (active !== this.connectionId || this.hidden || this.disposed) {
          return;
        }
        if (ids[i] === active) {
          continue;
        }
        try {
          await this.vault.remove(ids[i]);
        } catch (error) {
          failure = failure || (error as BusinessError).code;
        }
      }
      phase = '复查';
      const remaining = await this.vault.inventory();
      if (active !== this.connectionId || this.disposed) {
        return;
      }
      this.orphaned = remaining.some((id: string): boolean => id !== active);
      if (this.orphaned) {
        this.vaultNotice = this.cleanupError('删除', failure);
      } else if (active && !remaining.includes(active)) {
        this.configured = false;
        this.vaultNotice = connectionError(24000002);
      } else {
        this.vaultNotice = '';
      }
    } catch (error) {
      this.orphaned = true;
      this.vaultNotice = this.cleanupError(phase, (error as BusinessError).code);
    } finally {
      this.vaultBusy = false;
    }
  }

  private cleanupError(phase: string, code: number): string {
    if (code === 24000005) {
      return '旧凭据暂时无法访问，请确认已设置锁屏密码并解锁后重试。';
    }
    const detail = Number.isInteger(code) && code > 0 ? '（' + code + '）' : '';
    return '旧凭据' + phase + '未完成' + detail + '，请稍后重试。';
  }

  private confirmClear(): void {
    if (this.vaultBusy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清除连接密钥？',
      message: '停止当前任务并删除系统中保存的密钥。聊天记录、队列和记忆保留在本机。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认清除', fontColor: '#BB3024', action: () => { this.clearCredential(); } }
    });
  }

  private async clearCredential(): Promise<void> {
    if (this.vaultBusy || this.hidden) {
      return;
    }
    const previous = this.connectionId;
    this.tasks.pauseForConnection();
    this.lifecycle++;
    this.engine?.cancel();
    this.connectionId = '';
    this.sessionMatch.set('');
    this.tasks.connect(this.config, '', '', true);
    this.restoredConsent = false;
    this.vaultBusy = true;
    this.configured = false;
    this.apiKey = '';
    this.inputKey = '';
    this.allowSaved = false;
    this.remember = false;
    this.assist = false;
    this.resetSearch();
    this.memory.bind(this.config.base, false);
    this.resetBadges();
    this.refreshMemory();
    this.formError = '';
    this.vaultNotice = '';
    this.notice = '';
    let revoked = false;
    try {
      if (this.directory) {
        if (this.database) {
          this.database.settings(this.config, '', '', this.database.space);
        } else {
          saveArchive(this.directory, this.config, this.history, '', '');
        }
      }
      revoked = true;
    } catch {
      this.diskWarning = '本机配置暂时无法更新，已断开连接。请检查存储空间。';
    }
    // Always try to delete the protected value, even when a full disk blocked the pointer write.
    try {
      if (previous) {
        await this.vault.remove(previous);
      }
      if (this.directory && this.vault.available()) {
        const ids = await this.vault.inventory();
        for (let i = 0; i < ids.length; i++) {
          await this.vault.remove(ids[i]);
        }
        if ((await this.vault.inventory()).length) {
          throw new Error('Cleanup pending');
        }
      }
      this.orphaned = false;
      this.notice = revoked ? '密钥已清除。' : '系统密钥已删除，本机设置仍需更新。';
    } catch {
      this.orphaned = true;
      this.formError = revoked ? '清除未完成，请解锁后重试清理旧凭据。' :
        '系统密钥和存档均未能清除，重启可能恢复旧连接，请解锁并检查存储后重试。';
      this.vaultNotice = this.formError;
    } finally {
      this.vaultBusy = false;
    }
  }

  private sameDestination(): boolean {
    return normalizeBase(this.inputBase) === this.config.base && this.useResponses === this.config.responses;
  }

  private async saveSettings(): Promise<void> {
    if (this.vaultBusy || this.hidden) {
      return;
    }
    const base = normalizeBase(this.inputBase);
    const model = this.inputModel.trim();
    const changed = !this.sameDestination();
    const replacing = !!this.inputKey.trim();
    const previous = this.connectionId;
    const remember = this.remember;
    const switched = this.separate || this.returnDefault || !!this.chosen;
    const returning = replacing && !changed && !previous && !this.apiKey && !switched &&
      this.sessionMatch.matches(this.inputKey.trim());
    const freshIdentity = changed || switched || (replacing && !returning);
    const disruptive = freshIdentity || remember !== !!previous || (!this.allowWeb && this.config.autoWeb !== false);
    if (disruptive && this.tasks.hasWork() && !this.confirmedStop) {
      this.getUIContext().showAlertDialog({
        title: '停止原连接的任务？', message: '在途请求会停止，剩余队列保留在原账号，需手动继续。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '停止并保存', action: () => {
          this.confirmedStop = true;
          this.saveSettings();
          this.confirmedStop = false;
        } }
      });
      return;
    }
    if ((this.separate || this.returnDefault || this.chosen) && !replacing) {
      this.formError = '切换账号请填写对应的密钥。';
      return;
    }
    const config = new Settings(base, model, this.useResponses, this.useStream);
    config.autoWeb = this.allowWeb;
    if (!base) {
      this.formError = '请填写 HTTPS 基础地址，不含请求端点、参数或用户信息。';
      return;
    }
    if (!model || /\s/.test(model)) {
      this.formError = '请填写完整模型 ID，不含空格。';
      return;
    }
    if (this.fileReconnect && !returning) {
      this.formError = '请用原连接的密钥继续添加附件。如需切换账号，请先取消本次选择。';
      return;
    }
    if (freshIdentity && this.temporary && (this.turns.length > 0 || this.fileCards.length > 0 ||
      this.queue.length > 0 || !!this.draft.trim() || this.writing)) {
      this.formError = '请先结束临时聊天，再切换服务或更换密钥。';
      return;
    }
    if (changed && !replacing) {
      this.formError = '服务地址或协议已变更，请重新填写密钥。';
      return;
    }
    if (remember && !this.directory) {
      this.formError = '本机设置不可写，无法安全保存密钥。';
      return;
    }
    if (remember && !this.vault.available()) {
      this.formError = connectionError(24000017);
      return;
    }
    this.formError = '';
    const epoch = ++this.lifecycle;
    this.vaultBusy = true;
    let staged = '';
    let nextKey = this.inputKey.trim() || this.apiKey;
    const oldConfig = this.config;
    try {
      let consent = freshIdentity ? (!this.temporary && (this.allowSaved || !this.memory.hasNotes(base))) :
        !this.memory.paused();
      if (previous && !freshIdentity) {
        const record = await this.vault.load(previous, oldConfig);
        nextKey = record.value;
        record.value = '';
        if (!this.restoredConsent) {
          consent = record.consent;
        }
      } else if (previous && (model !== oldConfig.model || base !== oldConfig.base)) {
        // Reject accidentally pasting the old credential into a new destination or model field.
        const ids = await this.vault.inventory();
        if (ids.includes(previous)) {
          const old = await this.vault.load(previous, oldConfig);
          const leaked = model.includes(old.value) || base.includes(old.value);
          old.value = '';
          if (leaked) {
            this.formError = '请勿在地址或模型 ID 中放入密钥。';
            return;
          }
        }
      }
      if (epoch !== this.lifecycle) {
        return;
      }
      if (!validSecret(nextKey)) {
        this.formError = '请填写 API Key，不带 Bearer 前缀。';
        return;
      }
      if (model.includes(nextKey) || endpoint(config).includes(nextKey) ||
        (this.apiKey && (model.includes(this.apiKey) || base.includes(this.apiKey)))) {
        this.formError = '请勿在地址或模型 ID 中放入密钥。';
        return;
      }
      if (this.database && freshIdentity) {
        consent = true;
      }
      const reuse = remember && previous && !freshIdentity;
      if (remember && !reuse) {
        staged = await this.vault.create(config, nextKey, consent);
      }
      if (epoch !== this.lifecycle) {
        return;
      }
      const nextId = reuse ? previous : staged;
      if (disruptive) {
        this.savePosition();
        this.tasks.pauseForConnection();
      }
      if (this.directory) {
        try {
          if (this.database) {
            const space = this.separate ? base + '#' + util.generateRandomUUID(true) :
              (this.returnDefault ? base : (this.chosen && this.database.spacesFor(base).includes(this.chosen) ?
                this.chosen : this.database.scopeFor(base)));
            this.engine?.cancel();
            this.database.settings(config, nextId, freshIdentity || this.temporary ? '' : this.current, space);
          } else {
            saveArchive(this.directory, config, this.history, nextId, freshIdentity || this.temporary ? '' : this.current);
          }
          this.diskWarning = '';
        } catch {
          this.formError = '连接设置写入失败，旧配置未更改。请检查存储空间。';
          return;
        }
      }
      this.connectionId = nextId;
      staged = '';
      this.config = config;
      if (this.database && this.engine) {
        if (freshIdentity || oldConfig.model !== model) {
          this.engine.summarizer.lastIssue = '';
        }
        if (freshIdentity && !this.temporary) {
          this.history = [];
          this.turns = [];
          this.current = '';
          this.resetBadges();
          this.memory.invalidate();
        }
        this.spaces = this.database.spacesFor(base);
        this.history = this.database.history();
      }
      this.configured = true;
      this.apiKey = remember ? '' : nextKey;
      this.sessionMatch.set(this.apiKey);
      this.tasks.connect(config, nextId, this.apiKey, disruptive, !freshIdentity);
      this.linkDraft();
      this.tasks.webPaused = false;
      this.tasks.memoryPaused = false;
      if (freshIdentity && this.database) {
        this.draft = this.tasks.state('').draft;
        this.syncTask(true);
        this.refreshTasks();
      }
      this.vaultNotice = '';
      this.inputKey = '';
      this.webPaused = false;
      this.memoryPaused = false;
      if (freshIdentity || oldConfig.model !== model || config.autoWeb !== oldConfig.autoWeb || this.searchFailure) {
        this.assist = false;
        this.resetSearch();
      }
      if (freshIdentity || !this.restoredConsent) {
        this.memory.bind(base, consent);
        this.restoredConsent = true;
        this.resetBadges();
        this.refreshMemory();
      }
      if (freshIdentity && !this.temporary && (this.current || this.turns.length > 0)) {
        const draft = this.draft;
        this.newChat();
        this.draft = draft;
      }
      this.engine?.schedule();
      this.notice = this.memory.paused() && !this.temporary ? '本次未使用已保存的记忆。可在「个性化」中开启。' : '';
      this.finishFileReconnect(returning);
      this.closePanel();
      if (previous && previous !== nextId) {
        try {
          await this.vault.remove(previous);
        } catch {
          this.orphaned = true;
          this.vaultNotice = '连接已更改，但系统中仍有旧凭据，请在设置中清理。';
        }
      }
    } catch (error) {
      this.inputKey = '';
      this.formError = connectionError((error as BusinessError).code);
    } finally {
      nextKey = '';
      if (staged) {
        try {
          await this.vault.remove(staged);
        } catch {
          this.orphaned = true;
          this.vaultNotice = '有未启用的旧凭据，请在设置中清理。';
        }
      }
      this.vaultBusy = false;
      if (!this.hidden && this.directory && (this.formError || this.orphaned)) {
        this.checkVault();
      }
    }
  }

  private resetSearch(): void {
    this.ordinaryOnce = '';
    this.showQueries = false;
    this.searches = [];
    this.searchProgress = '';
    this.searchFailure = '';
    this.searchedQuestion = '';
    this.sourceList = new SearchInfo();
  }

  private showSources(info: SearchInfo): void {
    this.sourceList = info;
    this.openPanel('sources');
  }

  private financeLinks(turn: Turn): FileCitation[] {
    const links = (turn.fileCitations ?? []).slice();
    const cards = turn.calculations;
    if (!cards?.length) { return links; }
    let at = 0;
    formulaPieces(turn.content).forEach((piece: FormulaPiece) => {
      if (piece.kind === 'text') {
        const pattern = /\[([CM][1-9]\d?)\](?!\()/g;
        let match = pattern.exec(piece.text);
        while (match && links.length < 128) {
          const id = match[1];
          const card = cards.find((c: CalculationCardData): boolean => c.id === id);
          if (card) {
            const ref = new FileCitation();
            ref.id = 'calc:' + id;
            ref.start = at + match.index;
            ref.end = ref.start + match[0].length;
            ref.label = id + ' ' + card.title;
            links.push(ref);
          }
          match = pattern.exec(piece.text);
        }
      }
      at += (piece.raw || piece.text).length;
    });
    return links.sort((a: FileCitation, b: FileCitation): number => a.start - b.start);
  }

  private visitEvidence(turn: Turn, point: FileCitation): void {
    if (!point.id.startsWith('calc:')) { this.openFileCitation(point); return; }
    const card = turn.calculations?.find((v: CalculationCardData): boolean => 'calc:' + v.id === point.id);
    if (!card) { return; }
    this.getUIContext().showAlertDialog({ title: card.title + ' · ' + card.id, message: card.formula + '\n' +
      card.basis + '\n' + readable(card.summary).slice(0, 650) + '\n' + readable(card.input).slice(0, 350),
      confirm: { value: '关闭', action: () => {} } });
  }

  private keepCalculation(turn: Turn, index: number, data: CalculationCardData): void {
    if (this.turns[index] !== turn || !turn.calculations || this.tasks.state(this.current).active) {
      this.notice = '请在原对话空闲时重算。';
      return;
    }
    if (turn.calculations.length >= 24) { this.notice = '本条记录已满，可以在聊天中继续计算。'; return; }
    data.id = 'C' + (turn.calculations.filter((c: CalculationCardData): boolean => c.id.startsWith('C')).length + 1);
    const old = turn.calculations;
    turn.calculations = old.concat([data]);
    try {
      if (this.database && !this.temporary) {
        const db = this.database;
        const mid = this.current + '/' + index;
        db.write(() => {
          const raw = db.first('SELECT m.body FROM messages m JOIN conversations c ON c.id=m.thread WHERE c.space=? AND m.mid=?',
            [db.space, mid]);
          const saved = JSON.parse(raw) as Turn;
          if (saved.content !== turn.content || saved.calculations?.length !== old.length) { throw new Error('版本已变化'); }
          saved.calculations = turn.calculations;
          db.recordCalculation(this.current, index, data);
          db.run('UPDATE messages SET body=? WHERE mid=?', [JSON.stringify(saved), mid]);
        });
      } else { this.tasks.state(this.current).volatileTurns = this.turns.slice(); }
      this.turns = this.turns.slice();
    } catch {
      turn.calculations = old;
      this.notice = '重算结果未能保存，原记录已保留。';
    }
  }

  private openSource(source: SourceLink): void {
    const host = publicHost(source.url);
    if (!host) {
      this.notice = '此链接无法安全打开。';
      return;
    }
    const url = source.url;
    const epoch = this.lifecycle;
    this.getUIContext().showAlertDialog({
      title: '打开外部网页？',
      message: host + '\n\n' + url,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '打开链接', action: () => {
        if (epoch === this.lifecycle && !this.hidden && publicHost(url) === host) {
          this.visit(url);
        }
      } }
    });
  }

  private async visit(url: string): Promise<void> {
    try {
      if (publicHost(url)) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        await context.openLink(url);
      }
    } catch {
      this.closePanel();
      this.notice = '无法打开来源链接，请检查系统浏览器设置。';
    }
  }

  private useQuestionAgain(): void {
    if (!this.writing && !this.draft.trim() && this.searchedQuestion) {
      this.draft = this.searchedQuestion;
      this.resetSearch();
      this.ordinaryOnce = this.draft;
      this.notice = '问题已放回输入框。再次发送将使用普通聊天。';
    }
  }

  private redact(text: string, partial: boolean = false, key: string = this.apiKey): string {
    if (!key) {
      return text;
    }
    const safe = text.split(key).join('[密钥已隐藏]');
    if (partial) {
      for (let n = Math.min(safe.length, key.length - 1); n > 0; n--) {
        if (safe.endsWith(key.slice(0, n))) {
          return safe.slice(0, -n);
        }
      }
    }
    return safe;
  }

  private commit(): void {
    if (this.temporary) {
      this.bottom();
      return;
    }
    const item = new Thread();
    item.id = this.current || item.id;
    item.title = this.turns[0].content.replace(/\s+/g, ' ').slice(0, 32);
    item.base = this.config.base;
    item.turns = this.turns.slice();
    this.current = item.id;
    if (this.database) {
      try {
        this.database.append(item);
        item.count = this.turns.length;
        item.space = this.database.space;
        item.turns = [];
        this.diskWarning = this.database.warning;
      } catch {
        this.diskWarning = '本次消息未能保存，请检查剩余空间。';
        this.bottom();
        return;
      }
    }
    const rest = this.history.filter((value: Thread): boolean => value.id !== item.id);
    this.history = [item].concat(rest);
    if (!this.database) {
      this.persist();
    }
    this.bottom();
  }

  private refreshMemory(): void {
    this.scope = this.memory.snapshot();
    this.paused = this.memory.paused();
    this.memoryReady = this.memory.available();
    this.memoryError = this.memory.warning;
    if (this.panel === 'memory' && this.engine) {
      try {
        this.topics = this.engine.book.recent(-1);
      } catch {
        this.topics = [];
        this.memoryError = '暂时无法读取记忆目录。';
      }
    } else {
      this.topics = [];
    }
  }

  private resetBadges(): void {
    this.badges = [];
    this.localChange = new ChangeSet();
  }

  private openMemory(query: string = ''): void {
    if (this.temporary) {
      return;
    }
    this.memoryQuery = query;
    this.openPanel('memory');
    this.refreshMemory();
    if (this.connectionId && !this.restoredConsent && this.paused && !this.vaultBusy) {
      this.restoreMemoryAccess();
    }
  }

  private async restoreMemoryAccess(): Promise<void> {
    const epoch = this.lifecycle;
    this.vaultBusy = true;
    try {
      const record = await this.vault.load(this.connectionId, this.config);
      record.value = '';
      if (!this.hidden && epoch === this.lifecycle && !this.temporary) {
        this.memory.bind(this.config.base, record.consent);
        this.restoredConsent = true;
        this.refreshMemory();
      }
    } catch (error) {
      this.memoryError = connectionError((error as BusinessError).code);
    } finally {
      this.vaultBusy = false;
    }
  }

  private leaveTemporary(): void {
    const leave = (): void => {
      this.tasks.forget(TEMPORARY_ID);
      this.engine?.schedule();
      this.temporary = false;
      this.newChat(false);
      this.openNotification();
      this.refreshMemory();
    };
    if (!this.turns.length && !this.draft.trim() && !this.fileCards.length && !this.queue.length && !this.writing) {
      leave();
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '结束临时聊天？', message: '本次消息和草稿会从当前会话中清除，无法找回。',
      primaryButton: { value: '继续聊天', action: () => {} },
      secondaryButton: { value: '结束并清除', fontColor: '#BB3024', action: leave }
    });
  }

  private startTemporary(): void {
    if (this.draft.trim() || this.fileCards.length) {
      this.getUIContext().showAlertDialog({
        title: '打开临时聊天？', message: '当前输入框还有未发送的草稿。进入后会清空草稿。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '清空并进入', action: () => this.enterTemporary() }
      });
      return;
    }
    this.enterTemporary();
  }

  private enterTemporary(): void {
    clearTimeout(this.draftTimer);
    this.cancelFileOperation();
    this.tasks.draft(this.current, '');
    this.tasks.imports.clear(this.current);
    if (this.fileCards.length) { this.tasks.draftFiles(this.current, []); }
    this.temporary = true;
    this.current = TEMPORARY_ID;
    this.resetSearch();
    this.resetBadges();
    this.draft = '';
    this.follow = true;
    this.syncTask(true);
    this.closePanel();
    this.refreshMemory();
  }

  private async toggleMemory(enabled: boolean, automatic: boolean, history?: boolean): Promise<void> {
    if (this.hidden || this.vaultBusy || this.temporary) {
      return;
    }
    if (enabled && this.connectionId && this.memory.paused()) {
      const epoch = this.lifecycle;
      this.vaultBusy = true;
      try {
        await this.vault.allowMemory(this.connectionId, this.config);
        if (epoch !== this.lifecycle) {
          return;
        }
        this.restoredConsent = true;
      } catch (error) {
        this.memoryError = connectionError((error as BusinessError).code);
        return;
      } finally {
        this.vaultBusy = false;
      }
    }
    this.engine?.cancel();
    if (!this.memory.configure(enabled, automatic, history)) {
      this.refreshMemory();
      return;
    }
    if (!enabled || !automatic || history === false) {
      this.tasks.revokeMemory();
    }
    this.engine?.schedule();
    if (!enabled || !automatic) {
      this.assist = false;
    }
    this.resetBadges();
    this.refreshMemory();
    this.notice = '';
  }

  private pinMemory(id: string): void {
    this.memory.pin(id);
    this.refreshMemory();
  }

  private deleteMemory(id: string, fresh: boolean): void {
    let ok = false;
    if (this.database) {
      const note = this.scope.notes.find((n: Note): boolean => n.id === id);
      if (id && !note) {
        return;
      }
      try {
        this.engine?.cancel();
        this.tasks.revokeMemory();
        this.database.forget(this.config.base, note);
        this.memory.reload();
        this.engine?.schedule();
        ok = true;
      } catch {
        this.memoryError = '记忆删除失败，请重试。';
        return;
      }
    } else {
      ok = id ? this.memory.remove(id) : this.memory.clear();
    }
    this.refreshMemory();
    if (!ok) {
      return;
    }
    this.resetBadges();
    this.notice = '';
    if (fresh) {
      this.newChat();
    }
  }

  private describeChange(plan: ChangeSet): string {
    let text = '';
    for (let i = 0; i < plan.changes.length; i++) {
      const change = plan.changes[i];
      if (i > 0) {
        text += '\n\n';
      }
      if (change.before) {
        text += '原来　' + change.before.text + '\n现在　' + change.after.text;
      } else {
        text += '· ' + change.after.text;
      }
    }
    return text;
  }

  private showChange(plan: ChangeSet): void {
    if (!plan.saved) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '已更新保存的记忆', message: this.describeChange(plan),
      primaryButton: { value: '管理记忆', action: () => this.openMemory() },
      secondaryButton: { value: '撤销', action: () => this.undoChange(plan) }
    });
  }

  private undoChange(plan: ChangeSet): void {
    if (this.engine ? this.engine.undo(plan) : this.memory.undo(plan)) {
      this.engine?.schedule();
      this.notice = '已撤销这次记忆更新。';
      this.resetBadges();
    } else {
      this.notice = this.memory.warning || '记忆已有更新，请到「个性化」查看。';
    }
    this.refreshMemory();
  }

  private showRefs(refs: MemoryRef[]): void {
    this.getUIContext().showAlertDialog({
      title: '本次附带的记忆', message: this.memory.describe(refs),
      primaryButton: { value: '关闭', action: () => {} },
      secondaryButton: { value: '管理记忆', action: () => this.openMemory() }
    });
  }

  private recordChange(plan: ChangeSet, reply?: ReplyMemory): void {
    if (plan.changes.length === 0) {
      if (plan.message) {
        this.notice = plan.message;
      }
      return;
    }
    const save = (): void => {
      if (!plan.saved && !this.memory.apply(plan, true)) {
        this.notice = this.memory.warning || '记忆状态有变化，本次未保存。';
        this.refreshMemory();
        return;
      }
      if (reply) {
        const updated = new ReplyMemory();
        updated.index = reply.index;
        updated.refs = reply.refs;
        updated.change = plan;
        this.badges = this.badges.filter((item: ReplyMemory): boolean => item.index !== reply.index).concat([updated]);
      } else {
        this.localChange = plan;
      }
      this.refreshMemory();
      this.bottom();
    };
    if (plan.confirm) {
      this.getUIContext().showAlertDialog({
        title: '要更新这条记忆吗？', message: this.describeChange(plan),
        primaryButton: { value: '保持原样', action: () => {} },
        secondaryButton: { value: '更新', action: save }
      });
    } else {
      save();
    }
  }

  private confirmTopics(proposals: PendingTopic[], thread: string, pos: number): void {
    const epoch = this.lifecycle;
    const db = this.database;
    const engine = this.engine;
    const space = db?.space;
    const label = proposals.map((p: PendingTopic): string =>
      '原来　' + (p.before?.content ?? '') + '\n改为　' + p.after.content).join('\n\n');
    this.getUIContext().showAlertDialog({
      title: '更新受保护的记忆？', message: label,
      primaryButton: { value: '保持原样', action: () => {} },
      secondaryButton: { value: '确认更新', action: () => {
        if (!db || !engine || space !== db.space || this.current !== thread || epoch !== this.lifecycle ||
          this.hidden || !this.memory.enabled() || !this.memory.snapshot().automatic) {
          return;
        }
        try {
          const stamps: string[] = [];
          db.write(() => {
            proposals.forEach((p: PendingTopic) => {
              if (!engine.retriever.card(p.after.mid)) {
                throw new Error('Missing source');
              }
              engine.book.save(p.after, p.before?.version ?? 0, this.config.base);
              stamps.push(p.after.id + ':' + p.after.version);
            });
            db.markWrites(thread, pos, stamps);
            engine.summarizer.recordContext(0, 0, stamps.length);
          });
          this.turns = db.readTurns(thread);
          this.memory.reload();
          this.refreshMemory();
          this.notice = '已更新记忆。';
        } catch {
          this.notice = '记忆或来源已发生变化，本次未保存。';
        }
      } }
    });
  }

  private offerHistory(item: Thread): void {
    const epoch = this.lifecycle;
    this.getUIContext().showAlertDialog({
      title: '将这段对话加入历史检索？',
      message: '仅在本机索引可用的成功问答。敏感内容、已忘记和明确不保存的消息会跳过。今后相关短片段可能发给当前模型。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '加入', action: () => {
        if (epoch === this.lifecycle && item.space === this.database?.space) {
          this.changeTopic('import', new Topic(), item.id).then((error: string) => {
            this.closePanel();
            this.notice = error || this.notice;
          });
        }
      } }
    });
  }

  private async changeTopic(action: string, selected: Topic, text: string): Promise<string> {
    const editTime = clockNow();
    const engine = this.engine;
    const db = this.database;
    if (!engine || !db || this.temporary || this.hidden || this.vaultBusy || this.memory.paused()) {
      return '请先允许当前连接使用记忆。';
    }
    const epoch = this.lifecycle;
    const space = db.space;
    let key = this.apiKey;
    try {
      if (this.connectionId && ['edit', 'instructions', 'import'].includes(action)) {
        this.vaultBusy = true;
        const record = await this.vault.load(this.connectionId, this.config);
        key = record.value;
        record.value = '';
      }
      if (epoch !== this.lifecycle || this.hidden || db.space !== space) {
        return '操作已取消。';
      }
      if (action === 'import') {
        const count = engine.importHistory(text, key);
        this.notice = '已加入 ' + count + ' 轮历史问答。';
        return '';
      }
      if (action === 'instructions') {
        if (text && (text.length > 360 || !recallSafe(text, key, []) || /[\u0000-\u0009\u200b-\u200f\u202a-\u202e]/.test(text))) {
          return '请在 360 字内填写长期偏好，去掉凭证、隐私或控制字符。';
        }
        if (!this.memory.instructions(text)) {
          return '未能保存长期指令。';
        }
      } else {
        const d = engine.book.get(selected.id);
        if (!d || d.version !== selected.version) {
          return '条目已更新或删除，请重新打开。';
        }
        if (action === 'chat') {
          this.newChat();
          this.draft = '我们继续聊「' + d.title + '」。';
          return '';
        }
        if (action === 'source') {
          const c = engine.retriever.card(d.mid);
          if (!c) {
            return '原始记录已移除。';
          }
          this.visitMemory(c);
          return '';
        }
        if (action === 'delete') {
          engine.cancel();
          engine.book.remove(d.id, d.version, this.config.base);
        } else if (action === 'undo') {
          const prior = engine.book.versions(d.id)[0];
          if (!prior) {
            return '没有更早的版本。';
          }
          engine.book.save(prior, d.version, this.config.base);
        } else {
          if (action === 'pin') {
            d.pinned = !d.pinned;
          } else if (action === 'lock') {
            d.locked = !d.locked;
          } else if (action === 'edit') {
            if (!text || text.length > 320 || !recallSafe(text, key, []) || (d.profile && !!noteError(text, key))) {
              return '请精简内容，并去掉凭证或隐私。';
            }
            d.content = text;
            d.description = text.slice(0, 90);
            d.evidence = '';
            d.aliases = [];
            d.mid = '';
            d.source = 'manual';
            d.sourceTime = editTime;
          } else {
            return '未知操作。';
          }
          engine.book.save(d, selected.version, this.config.base);
        }
      }
      this.memory.reload();
      this.resetBadges();
      this.refreshMemory();
      engine.schedule();
      return '';
    } catch {
      return '暂时无法完成，请检查连接和存储空间。';
    } finally {
      key = '';
      this.vaultBusy = false;
    }
  }

  private async writeManual(text: string, id: string): Promise<string> {
    const editTime = clockNow();
    if (this.vaultBusy || this.hidden || this.temporary ) {
      return '请返回普通聊天后重试。';
    }
    let key = this.apiKey;
    if (this.connectionId) {
      const epoch = this.lifecycle;
      this.vaultBusy = true;
      try {
        const record = await this.vault.load(this.connectionId, this.config);
        if (epoch !== this.lifecycle) {
          return '操作已取消。';
        }
        key = record.value;
        record.value = '';
      } catch (error) {
        return connectionError((error as BusinessError).code);
      } finally {
        this.vaultBusy = false;
      }
    }
    const plan = this.memory.plan([new Suggestion(text, classifyNote(text))], 'manual', key, id, editTime);
    key = '';
    if (plan.message) {
      return plan.message;
    }
    if (plan.confirm) {
      return '已存在同类记忆，请编辑对应条目，避免覆盖。';
    }
    if (this.engine && id) {
      this.engine.cancel();
    }
    if (!this.memory.apply(plan)) {
      return this.memory.warning || '未保存，请重试。';
    }
    this.engine?.schedule();
    this.refreshMemory();
    this.resetBadges();
    this.localChange = plan;
    return '';
  }

  private handleLocal(message: string, key: string, sent: ClockStamp = clockNow()): boolean {
    if (skipSave(message) || skipMemory(message)) {
      return false;
    }
    const cmd = localAction(message);
    if (cmd.action === 'chat') {
      return false;
    }
    if (this.temporary) {
      this.notice = '临时聊天不使用或修改记忆。请先结束临时聊天。';
      return true;
    }
    if (cmd.action === 'list' || cmd.action === 'forget') {
      this.draft = '';
      this.openMemory(noteError(cmd.value, key) ? '' : cmd.value);
      return true;
    }
    const issue = noteError(cmd.value, key);
    if (issue) {
      this.notice = issue;
      this.draft = '';
      return true;
    }
    if (!this.memory.enabled()) {
      this.notice = this.memory.warning || '请先在侧栏「个性化」中开启记忆，然后重新发送。';
      return true;
    }
    if (cmd.question && !key) {
      this.settings();
      return true;
    }
    this.draft = cmd.question;
    this.notice = '';
    this.localChange = new ChangeSet();
    const plan = this.memory.plan(explicitNotes(cmd.value), 'explicit', key, '', sent);
    this.recordChange(plan);
    // Confirmation and storage errors must be resolved before any mixed request is sent.
    return !cmd.question || plan.confirm || (!plan.saved && plan.changes.length > 0);
  }

  private explore(view: string, query: string = '', source?: Turn): void {
    if (!this.engine || this.temporary || !this.database) {
      return;
    }
    try {
      const retriever = this.engine.retriever;
      this.recallCost = source?.cost ?? 0;
      if (view === 'usage') {
        this.usage = this.engine.summarizer.usage();
        this.usage.local = this.engine.vectors.status() + ' ' + this.engine.summarizer.lastIssue;
      } else if (view === 'refs' || view === 'evidence') {
        this.cards = [];
        const ids = source?.recalled?.slice() ?? [];
        if (view === 'evidence') {
          const note = this.scope.notes.find((n: Note): boolean => n.id === query);
          if (note) {
            this.database.rows('SELECT mid FROM evidence WHERE space=? AND value=? ORDER BY rowid DESC LIMIT 20',
              [this.database.space, normalizedNote(note.text)]).forEach((row: string[]) => { ids.push(row[0]); });
          }
        }
        ids.forEach((mid: string) => {
          const c = retriever.card(mid);
          if (c) {
            this.cards.push(c);
          }
        });
        if (source?.cost && !ids.length && !source.noteIds?.length && this.scope.instructions) {
          const note = new RecallCard();
          note.id = 'instructions';
          note.topic = '长期指令';
          note.excerpt = '这次附带了用户长期指令。可到记忆中心查看当前内容。';
          this.cards.push(note);
        }
        source?.noteIds?.forEach((stamp: string) => {
          const note = this.engine?.book.get(stamp.split(':')[0]);
          const card = new RecallCard();
          card.id = stamp;
          card.topic = note?.title ?? '记忆';
          card.excerpt = note && note.id + ':' + note.version === stamp ? note.content : '此记忆已更新或删除';
          this.cards.push(card);
        });
      } else {
        this.cards = retriever.browse(view, query);
      }
      this.view = view;
      this.openPanel('recall');
    } catch {
      this.memoryError = '暂时无法读取记忆。';
    }
  }

  private openWritten(turn: Turn): void {
    const items = turn.written ?? [];
    const first = items.length === 1 ? this.engine?.book.get(items[0].split(':')[0]) : undefined;
    this.openMemory(first?.title ?? '');
  }

  private visitMemory(card: RecallCard): void {
    if (!card.thread) {
      const topic = this.engine?.book.get(card.id.split(':')[0]);
      this.openMemory(topic?.title ?? '');
      return;
    }
    const thread = this.history.find((t: Thread): boolean => t.id === card.thread);
    if (thread) {
      this.selectThread(thread, card.position);
    }
  }

  private hideMemory(card: RecallCard): void {
    try {
      this.engine?.cancel();
      this.tasks.revokeMemory();
      this.database?.hide(card.id, this.config.base);
      this.memory.reload();
      this.refreshMemory();
      this.resetBadges();
      this.cards = this.cards.filter((c: RecallCard): boolean => c.id !== card.id);
      this.engine?.schedule();
    } catch {
      this.openMemory();
      this.memoryError = '忘记失败，请重试。';
    }
  }

  private cardsFor(refs: FileRef[]): FileCard[] {
    try { return this.tasks.files?.cards(this.current, refs) ?? []; } catch { return []; }
  }

  private refreshFiles(): void {
    const refs = this.tasks.state(this.current).files;
    const ready = this.cardsFor(refs);
    this.fileCards = this.tasks.imports.cards(this.current, ready);
    this.recentCards = this.turns.length ? this.priorCards() : [];
    this.linkDraft();
    if (refs.length !== ready.length) { this.notice = '部分附件已不可用，请重新选择。'; }
  }

  private linkDraft(): void {
    this.fileHint = '';
    this.linkedFiles = [];
    if (this.fileCards.length) {
      const complete = fullReading(this.draft);
      const next = this.fileCards.map((c: FileCard): FileCard => {
        const native = !complete && this.tasks.capabilities.nativePdf(this.config, c, this.draft);
        if (native === c.nativePdf) { return c; }
        const changed = new FileCard(c.meta, c.ref);
        changed.status = c.status;
        changed.error = c.error;
        changed.nativePdf = native;
        return changed;
      });
      if (next.some((c: FileCard, index: number): boolean => c.nativePdf !== this.fileCards[index].nativePdf)) {
        this.fileCards = next;
      }
    }
    if (this.fileCards.length || !this.recentCards.length || this.tasks.state(this.current).ignoreFiles) { return; }
    const scope = sentScope(this.turns.concat([new Turn('user', this.draft)]));
    const targets = fileTargets(this.recentCards, scope, this.draft);
    if (!targets.length && (continuesFileAnswer(scope, this.draft) || (!this.draft.trim() && scope.previous))) {
      this.linkedFiles = relatedCards(this.recentCards, scope);
    } else {
      this.linkedFiles = targets;
    }
    const label = followLabel(this.linkedFiles, scope, this.draft);
    this.fileHint = label ? (this.tasks.capabilities.localOnly(this.config) ? '历史附件 · ' : '按需读取 · ') + label : '';
  }

  private unlinkDraft(): void {
    this.tasks.state(this.current).ignoreFiles = true;
    this.linkDraft();
  }

  private choosePrior(cards: FileCard[]): void {
    this.choosingFile = true;
    this.priorFiles = cards;
    this.openPanel('attachments');
  }

  private inspectLink(): void {
    if (this.linkedFiles.length > 1) { this.choosePrior(this.linkedFiles); return; }
    const card = this.linkedFiles[0];
    if (!card) { return; }
    const ref = cloneRefs([card.ref])[0];
    ref.focus = followPosition(card, sentScope(this.turns.concat([new Turn('user', this.draft)])), this.draft);
    this.previewFile(ref);
  }

  private priorCards(): FileCard[] {
    return this.cardsFor(sentScope(this.turns).refs);
  }

  private fileThumb(id: string): string {
    try { return this.tasks.files?.thumbnail(this.current, id) ?? ''; } catch { return ''; }
  }

  private consentChoice(choice: string): void {
    if (!this.tasks.answerSearch(this.current, this.searchTask, this.searchAsk, choice)) {
      this.notice = '授权状态已变更或无法保存，请检查后重试。';
    }
    this.fileWeb = this.tasks.allowsFileSearch(this.current);
  }

  private fileSettings(): void {
    this.featureStates = this.tasks.capabilities.values(this.config);
    this.featureError = '';
    this.openPanel('fileCapabilities');
  }

  private changeFeature(index: number, value: string): void {
    const states = this.featureStates.slice();
    states[index] = value;
    this.featureStates = states;
  }

  private saveFeatures(): void {
    if (!this.tasks.capabilities.configure(this.config, this.featureStates)) {
      this.featureError = '设置保存失败，请检查当前账号和本机存储。';
      return;
    }
    this.refreshFiles();
    this.closePanel();
  }

  private revokeFileWeb(): void {
    if (this.tasks.revokeFileSearch(this.current)) { this.fileWeb = false; }
    else { this.notice = '暂时无法保存授权设置，请重试。'; }
  }

  private attachMenu(): void {
    if (this.preparingFile || this.vaultBusy) { return; }
    if (!this.database || !this.tasks.reader) { this.notice = '本机加密存档不可用，暂时无法添加文件。'; return; }
    if (!this.config.base || (!this.connectionId && !this.apiKey)) {
      this.settings();
      this.formError = '请先设置模型连接，以便把附件保存在正确的账号空间。';
      return;
    }
    this.fileWeb = this.tasks.allowsFileSearch(this.current);
    this.priorFiles = this.priorCards().filter((card: FileCard): boolean =>
      !this.fileCards.some((draft: FileCard): boolean => draft.meta.id === card.meta.id));
    this.openPanel('attachments');
  }

  private finishFileReconnect(allowed: boolean): void {
    const finish = this.fileReconnect;
    this.fileReconnect = undefined;
    if (finish) { finish(allowed); }
  }

  private cancelFileOperation(): void {
    this.finishFileReconnect(false);
    this.pickEpoch++;
    this.preparingFile = '';
    if (this.passAnswer) {
      const done = this.passAnswer;
      this.passAnswer = undefined;
      done('');
    }
  }

  private password(retry: boolean): Promise<string> {
    this.passwordRetry = retry;
    this.openPanel('password');
    return new Promise<string>((resolve: (value: string) => void) => { this.passAnswer = resolve; });
  }

  private answerPassword(password: string): void {
    const done = this.passAnswer;
    this.passAnswer = undefined;
    this.closePanel();
    if (done) { done(password); }
  }

  private async unlockFile(meta: FileMeta, live: () => boolean): Promise<boolean> {
    const reader = this.tasks.reader;
    if (!reader) { return false; }
    let retry = false;
    while (reader.locked(meta) && live()) {
      const secret = await this.password(retry);
      if (!secret || !live()) { return false; }
      try {
        await reader.unlock(this.current, meta, secret, live);
      } catch (error) {
        if ((error as Error).message !== 'PDF_PASSWORD') { throw error as Error; }
        retry = true;
      }
    }
    return live() && !reader.locked(meta);
  }

  private importHandler(id: string, prompt: boolean = true): ImportHandler {
    const owner = this.database?.space;
    return async (file: FileResult, valid: () => boolean, position: () => number, notify: (status: string) => void): Promise<void> => {
      const reader = this.tasks.reader;
      const live = (): boolean => valid() && owner === this.database?.space && !this.tasks.background.locked;
      if (!reader || !live()) { throw new Error('本次导入已过期，请重选。'); }
      if (!this.connectionId && !this.apiKey) {
        if (this.current !== id || this.disposed) { throw new Error('请回到原对话重新连接。'); }
        this.settings();
        this.formError = '离开前台后密钥已清除。请重新输入原密钥，继续添加附件。';
        const allowed = await new Promise<boolean>((resolve: (value: boolean) => void) => { this.fileReconnect = resolve; });
        if (!allowed || !live()) {
          if (live()) { this.tasks.imports.clear(id); this.refreshFiles(); }
          return;
        }
      }
      let password = '';
      try {
        for (;;) {
          try {
            await reader.inspect(file, password);
            break;
          } catch (error) {
            if ((error as Error).message !== 'PDF_PASSWORD' || !prompt || !live() || this.disposed ||
              this.current !== id || this.hidden || !!this.panel) { throw error as Error; }
            notify('password');
            password = await this.password(!!password);
            if (!password || !live()) { throw new Error('PDF_PASSWORD'); }
            notify('inspecting');
          }
        }
        password = '';
        if (!live()) { reader.forget(file.meta.id); return; }
        await this.tasks.addFile(id, file, live, position);
      } catch (error) {
        reader.forget(file.meta.id);
        throw error as Error;
      }
    };
  }

  private async retryImport(id: string, replace: boolean): Promise<void> {
    const thread = this.current;
    const owner = this.database?.space;
    try {
      let uri = '';
      if (replace) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const picked = await pickFiles(context, false, 1);
        if (!picked.length || this.disposed || thread !== this.current || owner !== this.database?.space ||
          this.tasks.background.locked) { return; }
        uri = picked[0];
      }
      await this.tasks.imports.retry(thread, id, this.importHandler(thread), uri);
    } catch (error) {
      if (thread === this.current) { this.notice = fileIssue(error as Error); }
    }
  }

  private async selectFiles(action: string): Promise<void> {
    if (this.preparingFile) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const id = this.current;
    const epoch = ++this.pickEpoch;
    const owner = this.database?.space;
    const live = (): boolean => !this.disposed && epoch === this.pickEpoch && id === this.current &&
      owner === this.database?.space && !this.tasks.background.locked;
    const remaining = MAX_FILES - this.fileCards.length;
    let data: PhotoGrant | undefined;
    this.preparingFile = '正在准备附件…';
    this.notice = '';
    try {
      if (remaining < 1) { throw new Error('每条消息最多添加 10 个附件。'); }
      const paste = action === 'paste' ? pastedPhoto() : undefined;
      this.closePanel();
      const photo = action === 'album';
      data = paste ? await paste : (action === 'camera' ? await cameraPhoto(context) : undefined);
      if ((action === 'camera' && !data) || !live()) { return; }
      const uris: string[] = data ? [] : await pickFiles(context, photo, remaining);
      if (!live() || (!data && !uris.length)) { return; }
      if (!photo && uris.length === 1 && await legacyPreview(context, uris[0])) {
        this.notice = '旧版文件仅供预览。请转换为新版 Office 或 PDF 后分析。';
        return;
      }
      if (!live()) { return; }
      this.preparingFile = '';
      await this.tasks.imports.add(id, this.fileCards.length, uris, photo || !!data, this.importHandler(id, uris.length <= 1), data);
    } catch (error) {
      if (live() && (error as BusinessError).code !== 13900042) { this.notice = fileIssue(error as Error); }
    } finally {
      if (data) { await data.cancel(); }
      if (this.panel === 'attachments' && live()) { this.closePanel(); }
      if (epoch === this.pickEpoch) { this.preparingFile = ''; this.refreshFiles(); }
    }
  }

  private setDraftFiles(refs: FileRef[]): boolean {
    if (this.preparingFile) { return false; }
    try {
      this.tasks.draftFiles(this.current, refs);
      this.notice = '';
      return true;
    } catch (error) {
      this.notice = fileIssue(error as Error);
      return false;
    }
  }

  private reuseFile(ref: FileRef): void {
    if (this.fileCards.length >= MAX_FILES) { this.closePanel(); this.notice = '每条消息最多添加 10 个附件。'; return; }
    const refs = this.tasks.state(this.current).files;
    this.setDraftFiles(refs.concat([ref]));
    this.closePanel();
  }

  private removeFile(id: string): void {
    const position = this.fileCards.findIndex((c: FileCard): boolean => c.meta.id === id);
    if (position < 0 || this.tasks.imports.remove(this.current, id, position)) { return; }
    const refs = this.tasks.state(this.current).files.filter((r: FileRef): boolean => r.id !== id);
    this.setDraftFiles(refs);
  }

  private async previewFile(ref: FileRef, draft: boolean = false, point: FilePoint = new FilePoint()): Promise<void> {
    if (this.preparingFile || !this.tasks.files) { return; }
    const id = this.current;
    const epoch = ++this.pickEpoch;
    const live = (): boolean => !this.disposed && this.current === id && this.pickEpoch === epoch && !this.tasks.background.locked;
    try {
      const meta = this.tasks.files.meta(id, ref.id);
      if (!await this.unlockFile(meta, live) || !live()) { return; }
      this.previewIndex = draft ? this.tasks.state(id).files.findIndex((c: FileRef): boolean => c.id === ref.id) : -1;
      this.preview = new FileCard(meta, ref);
      if (!point.page && !point.first && meta.kind !== 'image') {
        const position = ref.focus || this.tasks.files.position(id, meta.id);
        if (meta.kind === 'pdf') { point.page = position; } else { point.first = position; point.last = position; }
      }
      this.previewPoint = point;
      this.openPanel('preview');
    } catch (error) {
      if (live()) { this.notice = fileIssue(error as Error); }
    }
  }

  private openFileCitation(point: FileCitation): void {
    const ref = sentScope(this.turns).refs.find((r: FileRef): boolean => r.id === point.id);
    if (ref) { this.previewFile(ref, false, point); }
    else { this.notice = '原附件不可用。'; }
  }

  private askAt(value: number): void {
    if (!this.preview || value < 1) { return; }
    const refs = cloneRefs(this.tasks.state(this.current).files);
    let ref = refs.find((r: FileRef): boolean => r.id === this.preview?.ref.id);
    if (!ref) { ref = cloneRefs([this.preview.ref])[0]; refs.push(ref); }
    ref.focus = value;
    ref.pagesOnly = true;
    if (this.setDraftFiles(refs)) { this.closePanel(); }
  }

  private fileAction(action: string): void {
    if (!this.preview) { return; }
    if (action === 'reuse') { this.reuseFile(this.preview.ref); return; }
    const refs = cloneRefs(this.tasks.state(this.current).files);
    const at = this.previewIndex < 0 ? -1 : refs.findIndex((r: FileRef): boolean => r.id === this.preview?.ref.id);
    if (this.previewIndex >= 0 && at < 0) { return; }
    if (action === 'nextImage' || action === 'previousImage') {
      const group = at < 0 ? sentScope(this.turns).refs : refs;
      const images = this.cardsFor(group).filter((card: FileCard): boolean => card.meta.kind === 'image');
      const current = images.findIndex((card: FileCard): boolean => card.ref.id === this.preview?.ref.id);
      const other = images[current + (action === 'nextImage' ? 1 : -1)];
      if (current >= 0 && other) { this.previewFile(other.ref, at >= 0); }
      return;
    }
    const ref = refs[at];
    if (!ref || ref.id !== this.preview.ref.id) { return; }
    let next = at;
    if (action === 'before' || action === 'after') {
      next += action === 'before' ? -1 : 1;
      if (next < 0 || next >= refs.length) { return; }
      refs.splice(at, 1);
      refs.splice(next, 0, ref);
    } else if (action === 'resetFocus') {
      ref.focus = 0;
    } else if (action === 'pagesOnly') {
      ref.pagesOnly = !ref.pagesOnly;
    } else if (action === 'auto') {
      ref.detail = false;
      ref.ocr = false;
    } else if (action === 'ocr') {
      ref.ocr = !ref.ocr;
      if (ref.ocr) { ref.detail = false; }
    } else if (action === 'detail') {
      ref.detail = !ref.detail;
      if (ref.detail) { ref.ocr = false; }
    }
    if (this.setDraftFiles(refs)) {
      this.previewIndex = next;
      this.preview = new FileCard(this.preview.meta, ref);
    }
  }

  private fileNote(position: number): boolean {
    const q = this.turns[position - 1];
    return !!q && !this.temporary && !skipSave(q.content) && !skipMemory(q.content) &&
      /记住|记下|保存记忆|加入记忆|remember/i.test(q.content) &&
      !!this.turns[position]?.successful && !!this.turns[position]?.fileContext;
  }

  private reviewNote(turn: Turn): void {
    this.notePreview = turn.content.replace(/\[F\d+\]|\[S\d+\]/g, '').trim().slice(0, 120);
    this.noteWarning = '';
    this.openPanel('fileNote');
  }

  private async saveFileNote(): Promise<void> {
    if (!this.memory.enabled()) { this.noteWarning = '请先在个性化设置中开启记忆。'; return; }
    const issue = await this.writeManual(this.notePreview.trim(), '');
    if (issue) { this.noteWarning = issue; }
    else { this.closePanel(); }
  }

  private async continueBook(retry: boolean = false): Promise<void> {
    const id = this.current;
    const job = this.tasks.state(id).job;
    if (!job) { return; }
    if (!this.configured) { this.settings(); return; }
    if (job.unknown && !retry) {
      this.getUIContext().showAlertDialog({
        title: '再次请求这一批？', message: '上次结果未知，重新请求可能重复计费。已完成的批次会保留。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '重新请求', action: () => {
          if (this.current === id && this.tasks.state(id).job === job) { this.continueBook(true); }
        } }
      });
      return;
    }
    try {
      const live = (): boolean => this.current === id && this.tasks.state(id).job === job && !this.disposed && !this.hidden;
      for (const card of this.cardsFor(job.plan.files)) {
        if (!await this.unlockFile(card.meta, live)) { return; }
      }
      if (!await this.tasks.resumeReading(id, retry)) { this.notice = '请检查原连接、模型和屏幕状态后重试。'; }
    } catch (error) { this.notice = fileIssue(error as Error); }
  }

  private async submit(picked: string = '', interrupt: boolean = false, approved?: ReadingPlan, textOnly: boolean = false,
    approvedHistory: string[] = [], sent: ClockStamp = clockNow()): Promise<void> {
    if (this.tasks.imports.blocked(this.current)) {
      this.notice = '请等附件就绪，重试或移除出错的项目。';
      return;
    }
    const files = cloneRefs(this.tasks.state(this.current).files);
    const withFiles = files.length > 0;
    if (this.writing && !this.draft.trim() && !withFiles) {
      this.tasks.stop(this.current);
      return;
    }
    if (this.hidden || this.vaultBusy || this.preparingFile || (!this.draft.trim() && !withFiles)) {
      return;
    }
    if (this.unknown >= 0) {
      this.showQueue();
      return;
    }
    const cmd = localAction(this.draft.trim());
    if (!withFiles && !skipMemory(this.draft) && !skipSave(this.draft) && (cmd.action === 'list' || cmd.action === 'forget')) {
      this.handleLocal(this.draft.trim(), this.apiKey, sent);
      return;
    }
    const epoch = this.lifecycle;
    const origin = this.current;
    const original = this.draft;
    const stamp = this.pickEpoch;
    const live = (): boolean => epoch === this.lifecycle && !this.hidden && !this.disposed && this.current === origin &&
      this.draft === original && stamp === this.pickEpoch && !this.tasks.imports.blocked(origin) && sameRefs(files, this.tasks.state(origin).files);
    const ignored = !withFiles && this.tasks.state(origin).ignoreFiles;
    const prior = withFiles ? this.fileCards : (ignored ? [] : this.priorCards());
    const scope = sentScope(this.turns.concat([new Turn('user', original)]));
    const selected = withFiles ? prior : fileTargets(prior, scope, original);
    if (!withFiles && chooseFileFirst(selected, original)) { this.choosePrior(selected); return; }
    const related = withFiles || !!selected.length || (!!prior.length && continuesFileAnswer(scope, original));
    if (withFiles && prior.length !== files.length) { this.notice = '附件已失效，请重新选择。'; return; }
    if (related && this.tasks.reader) {
      if (!this.configured && !this.connectionId && !this.apiKey) { this.settings(); return; }
      try {
        for (const card of selected) {
          if (this.tasks.reader.locked(card.meta) && !await this.unlockFile(card.meta, live)) { return; }
        }
        if (!live()) { return; }
        if (!textOnly && this.tasks.capabilities.imageState(this.config) === 'rejected' &&
          selected.some((c: FileCard): boolean => (c.meta.kind === 'image' || (c.meta.kind === 'pdf' && !c.nativePdf)) && !c.ref.ocr)) {
          this.getUIContext().showAlertDialog({
            title: '仅发送识别文字？', message: '此模型之前拒绝过含图片的请求。文字识别可能遗漏颜色、图表和公式。也可以返回更换模型。',
            primaryButton: { value: '取消', action: () => {} },
            secondaryButton: { value: '仅文字', action: () => { if (live()) { this.submit(picked, interrupt, approved, true, approvedHistory, sent); } } }
          });
          return;
        }
        if (!approved && fullReading(original) && selected.some((c: FileCard): boolean => isDocument(c.meta.kind))) {
          if (selected.some((c: FileCard): boolean => c.meta.kind === 'image')) {
            this.notice = '全文阅读请单独发送文档，图片可以另发一条。';
            return;
          }
          this.preparingFile = '正在本机估算阅读批次…';
          const refs = cloneRefs(selected.map((c: FileCard): FileRef => c.ref));
          if (textOnly) { refs.forEach((r: FileRef) => { r.ocr = true; }); }
          const plan = await planReading(this.tasks.reader, origin, refs, live,
            (s: string) => { if (live()) { this.preparingFile = s; } });
          if (!live()) { return; }
          if (plan.batches.length) {
            this.getUIContext().showAlertDialog({
              title: '开始全文阅读？', message: readingEstimate(plan),
              primaryButton: { value: '暂不阅读', action: () => {} },
              secondaryButton: { value: '开始阅读', action: () => {
                if (live()) { this.submit(picked, interrupt, plan, textOnly, approvedHistory, sent); }
              } }
            });
            return;
          }
          approved = plan;
        }
        if (!withFiles && !approved && selected.length && this.tasks.capabilities.localOnly(this.config)) {
          const ids = selected.map((card: FileCard): string => card.meta.id);
          if (!ids.every((id: string): boolean => approvedHistory.includes(id))) {
            const names = selected.map((card: FileCard): string => card.meta.name).join('、');
            this.getUIContext().showAlertDialog({
              title: '本轮再次发送附件内容？',
              message: '当前连接未启用文件工具。手机会从「' + names + '」准备图片或相关内容发给模型，可能增加费用。只想聊天可以返回点 × 取消关联。',
              primaryButton: { value: '返回', action: () => {} },
              secondaryButton: { value: '仅本轮发送', action: () => {
                if (live()) { this.submit(picked, interrupt, approved, textOnly, ids, sent); }
              } }
            });
            return;
          }
        }
      } catch (error) {
        if (live()) { this.notice = fileIssue(error as Error); }
        return;
      } finally {
        if (this.pickEpoch === stamp) { this.preparingFile = ''; }
      }
    }
    let key = this.apiKey;
    if (this.connectionId) {
      this.vaultBusy = true;
      try {
        const record = await this.vault.load(this.connectionId, this.config);
        if (!live() ||
          record.destination !== endpoint(this.config)) {
          return;
        }
        key = record.value;
        record.value = '';
        this.configured = true;
        this.vaultNotice = '';
        if (!this.restoredConsent && !this.temporary) {
          this.memory.bind(this.config.base, record.consent);
          this.engine?.schedule();
          this.restoredConsent = true;
          this.refreshMemory();
        }
      } catch (error) {
        this.vaultNotice = connectionError((error as BusinessError).code);
        this.configured = false;
        return;
      } finally {
        this.vaultBusy = false;
      }
    }
    if (!related && this.handleLocal(this.draft.trim(), key, sent)) {
      return;
    }
    if (!key) {
      this.settings();
      return;
    }
    const message = this.redact(this.draft.trim(), false, key);
    if (message !== this.draft.trim() || !canStoreText(message, key)) {
      this.draft = '';
      this.notice = '问题可能含有密钥或其他凭证，已阻止发送。';
      return;
    }
    const thread = this.history.find((item: Thread): boolean => item.id === this.current);
    if (thread && thread.base !== this.config.base) {
      this.notice = '为保护历史记录，请切回原来的接口地址或新建对话。';
      return;
    }
    const permission = webPermission(message);
    const enabled = this.config.responses && this.config.autoWeb !== false && !this.webPaused &&
      (!related || !this.tasks.capabilities.localOnly(this.config));
    const webCapable = enabled && permission !== 'blocked' && (!this.temporary || permission === 'explicit') &&
      cmd.action === 'chat' && message === this.draft.trim() && (!message || this.ordinaryOnce !== message);
    if (permission === 'explicit' && !enabled && this.ordinaryOnce !== message && cmd.action === 'chat') {
      this.notice = this.webPaused ? '服务拒绝过搜索请求，可保存连接设置后再试。' :
        (this.config.responses ? (related && this.tasks.capabilities.localOnly(this.config) ? '当前模型已关闭函数调用，无法联网。' : '自动联网搜索已关闭。可在「模型与连接」中开启。') : '此连接不支持搜索，需使用 Responses。');
      this.ordinaryOnce = message;
      this.notice += ' 再点发送将不联网。';
      return;
    }
    const memoryAllowed = !this.temporary && this.memory.enabled() && !skipMemory(message);
    const agentMemory = !!this.engine && memoryAllowed && this.config.responses && !this.memoryPaused &&
      this.ordinaryOnce !== message;
    const q = new QueueMessage();
    q.submittedAt = sent.at;
    q.zone = sent.zone;
    q.text = message;
    q.files = files;
    q.ignoreFiles = ignored;
    if (approvedHistory.length && !ignored && !withFiles) { q.approvedHistory = approvedHistory.slice(); }
    if (withFiles && !approved && !textOnly) {
      q.nativePdfs = prior.filter((card: FileCard): boolean => card.nativePdf &&
        this.tasks.capabilities.nativePdf(this.config, card, message)).map((card: FileCard): string => card.ref.id);
    }
    q.reading = approved;
    q.textOnlyFiles = textOnly;
    q.thread = this.current || new Thread().id;
    q.space = this.database?.space ?? this.config.base;
    q.config = new Settings(this.config.base, this.config.model, this.config.responses, this.config.stream);
    q.config.autoWeb = this.config.autoWeb;
    q.web = webCapable && !approved;
    q.market = this.config.autoWeb !== false && !approved && this.ordinaryOnce !== message &&
      (!this.temporary || permission === 'explicit') && cmd.action === 'chat' &&
      webPermission(message.replace(/我的持仓|持仓成本|持仓均价|我的成本|我的资产|我的交易记录/g, '证券')) !== 'blocked';
    q.memory = memoryAllowed;
    q.history = memoryAllowed && this.scope.history;
    q.automatic = memoryAllowed && this.scope.automatic && !skipSave(message);
    q.agent = agentMemory;
    q.suggest = this.assist;
    q.picked = picked;
    q.connection = this.connectionId;
    this.resetSearch();
    clearTimeout(this.draftTimer);
    this.current = q.thread;
    this.fileCards = [];
    this.fileHint = '';
    this.tasks.view(this.current, !this.panel);
    this.draft = '';
    this.notice = '';
    this.follow = true;
    this.tasks.state(this.current).follow = true;
    try {
      const queued = this.tasks.enqueue(q, interrupt, key, !origin);
      key = '';
      await queued;
      this.tasks.state(q.thread).ignoreFiles = false;
      if (!this.temporary && this.current === q.thread) {
        this.database?.resume(q.thread);
      }
      if (this.database && !this.temporary && !this.tasks.notifications.options.asked && !this.hidden) {
        this.tasks.notifications.permission(true);
      }
    } catch {
      if (this.current === q.thread && !this.draft) {
        this.draft = message;
        this.current = origin;
        this.refreshFiles();
        this.tasks.view(this.current, !this.panel);
      }
      this.diskWarning = '未能提交消息，请检查连接和本机空间。';
    } finally {
      key = '';
    }
  }

  private showQueue(): void {
    this.editingId = '';
    this.editingText = '';
    this.queueError = '';
    this.openPanel('queue');
  }

  private async saveEdit(): Promise<void> {
    const id = this.current;
    const ok = await this.tasks.edit(id, this.editingId, this.editingText);
    if (this.current === id) {
      this.queueError = ok ? '' : '未能更改。请检查消息、连接，或确认它是否已经发出。';
      if (ok) {
        this.editingId = '';
        this.editingText = '';
      }
    }
  }

  private async resumeQueue(): Promise<void> {
    if (!this.configured) {
      this.settings();
      return;
    }
    const ok = await this.tasks.continueQueue(this.current);
    if (!ok) {
      this.queueError = '请检查网络、原服务地址与接口协议，确认上次请求状态。';
    } else {
      this.closePanel();
    }
  }

  private resolveUnknown(retry: boolean): void {
    try {
      if (retry && this.turns[this.unknown]?.role === 'user') {
        const cards = this.turns[this.unknown + 1]?.calculations;
        const saved = cards?.filter((v: CalculationCardData): boolean => /^(value_dcf|value_comparables|analyze_dividend)$/.test(v.name) && !!v.input);
        const snapshot = saved?.length ? saved[saved.length - 1] : undefined;
        this.onDraft(this.turns[this.unknown].content + (snapshot ? '\n继续独立估值，沿用上次已完成的本机假设（需重新核对时效及来源）：' +
          snapshot.name + ' ' + snapshot.input : ''));
        const files = this.turns[this.unknown].files;
        if (files?.length && !this.fileCards.length) { this.tasks.draftFiles(this.current, files); }
      }
      this.tasks.acknowledge(this.current);
      this.closePanel();
    } catch {
      this.queueError = '状态暂时无法更新。';
    }
  }

  @Builder
  HeaderBar() {
    Row() {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.menu')).width(23).height(23).fillColor($r('app.color.ink'))
      }.width(44).height(44).padding(0).backgroundColor($r('app.color.launch_background')).accessibilityText('历史对话')
      .enabled(!this.temporary).onClick(() => this.openPanel('history'))
      Column({ space: 1 }) {
        Text(this.temporary ? '临时聊天  ﹀' : '墨聊  ﹀').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        Text(usesHighReasoning(this.config.model) ? this.config.model + ' · high' : (this.config.model || '设置模型'))
          .fontSize(12).fontColor($r('app.color.secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).padding(5).onClick(() => this.settings())
      if (this.temporary) {
        Button('结束').fontSize(14).height(40).backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => this.leaveTemporary())
      } else {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.compose')).width(23).height(23).fillColor($r('app.color.ink'))
        }.width(44).height(44).padding(0).backgroundColor($r('app.color.launch_background')).accessibilityText('新对话')
        .onClick(() => this.newChat())
      }
    }.width('100%').height(60).padding({ left: 8, right: 8 })
      .onAreaChange((old: Area, area: Area) => {
        this.headerBottom = Number(area.position.y) + Number(area.height);
        this.scheduleField();
      })
  }

  @Builder
  Reply(content: string) {
    Column({ space: 8 }) {
      ForEach(content.split('```'), (block: string, index: number) => {
        if (index % 2 === 1) {
          Text(block.replace(/^[\w.+-]*\r?\n/, '').trimEnd()).fontFamily('monospace').fontSize(14).lineHeight(21).fontColor('#F7F7F7')
            .copyOption(CopyOptions.LocalDevice).width('100%').backgroundColor('#1B1B1B').borderRadius(14).padding(14)
        } else if (block.trim()) {
          Text() {
            ForEach(block.trim().replace(/^[-*+] +/gm, '• ').split(/(\*\*[^*\n]+\*\*|`[^`\n]+`|^#{1,6} +[^\n]+)/gm),
              (part: string) => {
                Span(part.replace(/^#{1,6} +/, '').replace(/^\*\*(.+)\*\*$/, '$1').replace(/^`(.+)`$/, '$1'))
                  .fontWeight(/^(#{1,6} |\*\*)/.test(part) ? FontWeight.Bold : FontWeight.Normal)
                  .fontSize(/^#{1,6} /.test(part) ? 20 : 16)
                  .fontFamily(part.startsWith('`') ? 'monospace' : 'HarmonyOS Sans')
              }, (part: string, pos: number): string => pos.toString() + part)
          }.fontSize(16).lineHeight(26).fontColor($r('app.color.ink')).width('100%').copyOption(CopyOptions.LocalDevice)
        }
      }, (block: string, index: number): string => index.toString() + block)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  MemoryBadge(change: ChangeSet) {
    Button('已更新保存的记忆  ⌄').fontSize(13).height(34)
      .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
      .accessibilityText('已更新保存的记忆，查看或撤销')
      .onClick(() => this.showChange(change))
  }

  @Builder
  ReplyDetails(position: number) {
    ForEach(this.badges.filter((item: ReplyMemory): boolean => item.index === position), (badge: ReplyMemory) => {
      if (badge.change.saved) {
        this.MemoryBadge(badge.change)
      }
      if (badge.refs.length > 0 && !this.engine) {
        Button('本次附带的记忆 · ' + badge.refs.length + '  ›').fontSize(12).height(32)
          .backgroundColor(Color.Transparent).fontColor($r('app.color.secondary'))
          .onClick(() => this.showRefs(badge.refs))
      }
    }, (item: ReplyMemory): string => item.index.toString() + '-' + item.change.saved)
  }

  @Builder
  Messages() {
    if (this.turns.length === 0) {
      Column() {
        Text(this.temporary ? '临时聊天' : '有什么可以帮你的？').fontSize(25).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
        if (this.temporary) {
          Text('不保存本机历史，不读取或更新记忆。消息仍会发送给当前服务商。')
            .fontSize(14).lineHeight(22).fontColor($r('app.color.secondary')).textAlign(TextAlign.Center).margin({ left: 36, right: 36 })
        }
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
        .padding({ left: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'left' ? this.petPrefs.size + 4 : 0,
          right: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'right' ? this.petPrefs.size + 4 : 0 })
    } else {
      List({ space: 22, scroller: this.scroller }) {
        ForEach(this.turns, (turn: Turn, index: number) => {
          ListItem() {
            if (turn.role === 'user') {
              Column({ space: 6 }) {
                if (turn.files?.length) {
                  FileStrip({ cards: this.cardsFor(turn.files ?? []), thumbnail: (id: string): string => this.fileThumb(id),
                    onPreview: (ref: FileRef) => { this.previewFile(ref); } })
                }
                if (turn.content) {
                Text(turn.content).fontSize(16).lineHeight(24).fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
                  .backgroundColor($r('app.color.surface')).borderRadius(21).padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .constraintSize({ maxWidth: '86%' })
                  .onAreaChange((old: Area, area: Area) => {
                    this.widths.set(this.current + '/' + index, Number(area.width));
                    this.scheduleField();
                  })
                }
              }.width('100%').alignItems(HorizontalAlign.End)
            } else {
              Column({ space: 6 }) {
                this.ReplyDetails(index)
                if (turn.written?.length && !this.temporary) {
                  Button('已更新 ' + turn.written.length + ' 条记忆  ›').fontSize(13).height(32)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.source'))
                    .onClick(() => this.openWritten(turn))
                }
                if (turn.cost && !this.temporary) {
                  Button(turn.reads ? '已查阅记忆  ›' : '已附带记忆目录  ›').fontSize(13).height(32)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.source'))
                    .onClick(() => this.explore('refs', '', turn))
                }
                if (turn.search || turn.fileCitations?.length || turn.calculations?.length) {
                  SearchReply({
                    content: turn.content, info: turn.search ?? new SearchInfo(), web: !!turn.search, files: this.financeLinks(turn),
                    onFile: (point: FileCitation) => this.visitEvidence(turn, point),
                    onVisit: (item: SourceLink) => this.openSource(item),
                    onList: (info: SearchInfo) => this.showSources(info)
                  })
                } else if (hasFormula(turn.content)) {
                  FormulaReply({ content: turn.content })
                } else {
                  this.Reply(turn.content)
                }
                if (turn.calculations?.length) {
                  ForEach(turn.calculations, (card: CalculationCardData) => {
                    CalculationCard({ card: card, onLink: (link: SourceLink) => this.openSource(link),
                      onSave: (data: CalculationCardData) => this.keepCalculation(turn, index, data) })
                  }, (card: CalculationCardData): string => card.id)
                }
                if (this.fileNote(index)) {
                  Button('预览并确认要记住的内容').fontSize(13).height(36)
                    .fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
                    .onClick(() => this.reviewNote(turn))
                }
                if (turn.successful === false) {
                  Text(turn.interrupted === 'cut' ? '已被打断 · 仅供插话参考' : '未完成 · 不计入上下文').fontSize(12).fontColor($r('app.color.secondary'))
                }
              }
            }
          }
        }, (turn: Turn, i: number): string => this.current + i.toString() + turn.role + turn.content.slice(0, 12) + '/' + (turn.calculations?.length ?? 0))
        if (this.writing) {
          ListItem() {
            Column({ space: 6 }) {
              if (this.researching) {
                Row({ space: 8 }) {
                  Text(this.researchHeld ? '研究已暂停 · 等待继续' : '独立研究 · 多次模型请求可能计费')
                    .fontSize(12).layoutWeight(1).fontColor($r('app.color.secondary'))
                  Button(this.researchHeld ? '继续研究' : '暂停研究').height(32).fontSize(13)
                    .fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
                    .onClick(() => this.tasks.toggleResearch(this.current))
                }.width('100%')
              }
              if (this.memoryProgress) {
                Text(this.memoryProgress).fontSize(13).fontColor($r('app.color.secondary'))
              } else if (this.searchProgress) {
                Row({ space: 8 }) {
                  Text(this.searchProgress).fontSize(13).fontColor($r('app.color.source'))
                  Text(this.showQueries ? '收起  ⌃' : this.searches.length + ' 次  ⌄').fontSize(12)
                    .fontColor($r('app.color.secondary'))
                }.height(36).accessibilityText(this.showQueries ? '收起检索词' : '展开检索词')
                  .onClick(() => { this.showQueries = !this.showQueries })
                if (this.showQueries) {
                  ForEach(this.searches, (query: string, pos: number) => {
                    Text((pos + 1) + ' · ' + query).fontSize(13).lineHeight(20)
                      .fontColor($r('app.color.secondary')).width('100%')
                  }, (q: string): string => q)
                }
              }
              if (this.partial && hasFormula(this.partial)) {
                FormulaReply({ content: this.partial })
              } else if (this.partial || (!this.memoryProgress && !this.searchProgress)) {
                Text(this.partial || '正在思考…').fontSize(16).lineHeight(26).fontColor($r('app.color.ink')).width('100%')
              }
            }.width('100%')
          }
        }
      }.layoutWeight(1).width('100%').padding({ top: 12, bottom: 12,
        left: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'left' ? this.petPrefs.size + 4 : 20,
        right: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'right' ? this.petPrefs.size + 4 : 20 })
        .onAreaChange((oldArea: Area, area: Area) => { this.listHeight = Number(area.height); this.scheduleField(); })
        .onScrollIndex((first: number) => { this.anchor = Math.max(0, first); })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.gestureScroll = true;
            this.updateField(true);
            clearTimeout(this.scrollTimer);
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.gestureScroll = false;
            this.scheduleField();
          }
        })
        .onDidScroll((offset: number, state: ScrollState) => {
          if (state === ScrollState.Fling) {
            this.gestureScroll = true;
          }
          this.trackScroll(offset);
        })
        .onScrollStop(() => { this.gestureScroll = false; this.scheduleField(); })
        .onReachEnd(() => {
          if (this.gestureScroll) {
            this.follow = true;
            this.tasks.state(this.current).follow = true;
            this.tasks.markRead(this.current);
          }
        })
    }
  }

  @Builder
  InputExtras() {
    Column({ space: 8 }) {
      if (this.localChange.saved && !this.temporary) {
        this.MemoryBadge(this.localChange)
      }
      if (this.diskWarning || this.vaultNotice || this.notice) {
        Text(this.diskWarning || this.vaultNotice || this.notice).fontSize(13).fontColor($r('app.color.warning')).padding({ left: 6, right: 6 })
      }
      if (!this.writing && this.searchFailure && !this.draft.trim()) {
        Row({ space: 8 }) {
          Button('改普通回答').fontSize(13).height(36)
            .fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
            .onClick(() => this.useQuestionAgain())
          Blank()
        }.width('100%')
      }
      if (!this.follow && this.turns.length) {
        Button('↓  返回最新消息').height(36).fontSize(13).fontColor($r('app.color.ink'))
          .backgroundColor($r('app.color.surface')).onClick(() => this.bottom(true))
      }
      if (this.searchAsk) {
        Column({ space: 8 }) {
          Text('想上网核实一下').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).width('100%')
          Text('只向搜索服务发送以下检索词').fontSize(12).fontColor($r('app.color.secondary')).width('100%')
          Text(this.searchAsk).fontSize(15).fontColor($r('app.color.source')).width('100%')
          Row({ space: 8 }) {
            Button('查一下').height(38).layoutWeight(1).fontSize(14).backgroundColor($r('app.color.ink'))
              .fontColor($r('app.color.launch_background')).onClick(() => this.consentChoice('once'))
            Button('本聊天都允许').height(38).layoutWeight(1.5).fontSize(14).backgroundColor($r('app.color.launch_background'))
              .fontColor($r('app.color.source')).onClick(() => this.consentChoice('chat'))
          }.width('100%')
          Button('只根据文件回答').height(34).fontSize(14).fontColor($r('app.color.secondary'))
            .backgroundColor(Color.Transparent).onClick(() => this.consentChoice('deny'))
        }.width('100%').padding(12).borderRadius(18).backgroundColor($r('app.color.surface'))
      }
      if (this.bookStatus) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(this.bookTitle || '全文阅读').fontSize(13).fontColor($r('app.color.ink')).layoutWeight(1)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.bookPercent + '%').fontSize(12).fontColor($r('app.color.source'))
          }.width('100%')
          Progress({ value: this.bookPercent, total: 100, type: ProgressType.Linear }).width('100%')
            .color($r('app.color.source')).backgroundColor($r('app.color.launch_background'))
          Row({ space: 3 }) {
            Text(this.bookWaiting ? '阅读排队中' : (this.bookPausing ? '本批完成后暂停' : this.bookStatus))
              .fontSize(12).fontColor($r('app.color.source')).layoutWeight(1).maxLines(3)
            if (this.bookPaused && !this.bookWaiting) {
              Button('继续阅读').height(36).fontSize(13).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                .onClick(() => { this.continueBook(); })
            } else {
              Button('暂停').height(36).fontSize(13).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                .enabled(!this.bookPausing).onClick(() => this.tasks.pauseReading(this.current))
            }
            Button('停止').height(36).fontSize(13).fontColor($r('app.color.warning')).backgroundColor(Color.Transparent)
              .onClick(() => this.tasks.stopReading(this.current))
          }.width('100%')
        }.width('100%').padding({ top: 9, left: 12, right: 12, bottom: 4 }).borderRadius(15).backgroundColor($r('app.color.surface'))
      }
      if (this.queue.length || this.unknown >= 0) {
        Row({ space: 10 }) {
          Text(this.unknown >= 0 ? '上次请求结果未知' :
            (this.pausedQueue ? '队列暂停' : '待发送 ' + this.queue.length)).fontSize(13)
            .fontColor(this.pausedQueue || this.unknown >= 0 ? $r('app.color.warning') : $r('app.color.source'))
          Text(this.queue[0]?.text || (this.queue[0]?.files?.length ? this.queue[0].files.length + ' 个附件' : '点击查看')).fontSize(13).maxLines(1).layoutWeight(1)
            .fontColor($r('app.color.secondary')).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('管理  ›').fontSize(13).fontColor($r('app.color.ink'))
        }.width('100%').height(38).padding({ left: 12, right: 12 }).borderRadius(16)
          .backgroundColor($r('app.color.surface')).onClick(() => this.showQueue())
      }
    }.width('100%').padding({
      left: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'left' ? this.petPrefs.size + 4 : 14,
      right: this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'right' ? this.petPrefs.size + 4 : 14
    }).onAreaChange((old: Area, area: Area) => {
      this.extraHeight = Number(area.height);
      this.scheduleField();
    })
  }

  @Builder
  InputBar() {
    Column({ space: 8 }) {
      if (this.preparingFile) {
        Row({ space: 8 }) {
          LoadingProgress().height(20).width(20).color($r('app.color.source'))
          Text(this.preparingFile).fontSize(13).fontColor($r('app.color.secondary')).layoutWeight(1)
          Button('取消').fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
            .height(36).fontSize(14).onClick(() => this.cancelFileOperation())
        }.width('100%').padding({ left: 10 })
      }
      if (this.fileHint && !this.fileCards.length) {
        Row({ space: 6 }) {
          Image($r('app.media.folder')).width(16).height(16).fillColor($r('app.color.source'))
          Text(this.fileHint).fontSize(13).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor($r('app.color.source')).layoutWeight(1).onClick(() => this.inspectLink())
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.attachment_close')).width(20).height(20).fillColor($r('app.color.secondary'))
          }.width(44).height(44).padding(0).flexShrink(0).backgroundColor(Color.Transparent)
            .accessibilityText('取消本轮附件关联').onClick(() => this.unlinkDraft())
        }.width('100%').padding({ left: 16, right: 8 })
      }
      if (this.fileCards.length) {
        FileStrip({ cards: this.fileCards, removable: true, disabled: !!this.preparingFile,
          thumbnail: (id: string): string => this.fileThumb(id),
          onPreview: (ref: FileRef) => { this.previewFile(ref, true); },
          onRetry: (id: string, replace: boolean) => { this.retryImport(id, replace); },
          onRemove: (id: string) => this.removeFile(id) })
      }
      Composer({ text: this.draft, writing: this.writing, canInterrupt: this.canInterrupt, haptics: this.haptics,
        count: this.fileCards.length, busy: !!this.preparingFile,
        pending: this.fileCards.some((card: FileCard): boolean => card.status !== 'ready'), onAddFiles: () => this.attachMenu(),
        onDraft: (value: string) => this.onDraft(value),
        onSend: (interrupt: boolean) => { this.submit('', interrupt); },
        onStop: () => this.tasks.stop(this.current)
      })
      if (this.vaultBusy) {
        Text('正在准备本机数据…').fontSize(13).fontColor($r('app.color.secondary'))
      } else if (!this.configured) {
        Text('连接你的模型  ›').fontSize(13).fontColor($r('app.color.secondary')).padding(4).onClick(() => this.settings())
      }
    }.width('100%').padding({ left: 14, right: 14, top: 6, bottom: 14 })
      .onAreaChange((old: Area, area: Area) => {
        this.screenWidth = Number(area.width);
        this.composerY = Number(area.position.y);
        this.updateField();
      })
  }

  @Builder
  TaskPanel() {
    Column({ space: 14 }) {
      Row() {
        Text('任务管理').fontSize(23).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
        Blank()
        Button('关闭').fontSize(14).fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
          .onClick(() => this.closePanel())
      }.width('100%')
      Text('最多同时回答 3 段对话。同一对话的消息会依次发送。')
        .fontSize(14).lineHeight(21).width('100%').fontColor($r('app.color.secondary'))
      if (!this.taskRows.length) {
        Text('暂时没有进行中的任务和未读回复').fontSize(15).fontColor($r('app.color.secondary')).margin({ top: 50 })
      }
      List({ space: 10 }) {
        ForEach(this.taskRows, (row: TaskRow) => {
          ListItem() {
            Row({ space: 8 }) {
              Column({ space: 7 }) {
                Text(row.title).fontColor($r('app.color.ink')).fontSize(16).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.statusOf(row.id, this.taskRows)).fontSize(13)
                  .fontColor(row.paused ? $r('app.color.warning') : $r('app.color.source'))
              }.alignItems(HorizontalAlign.Start).layoutWeight(1).onClick(() => this.showTask(row.id))
              if (row.active) {
                Button('停止').fontSize(13).fontColor($r('app.color.warning')).backgroundColor(Color.Transparent)
                  .onClick(() => this.tasks.stop(row.id))
              }
              Button(row.waiting && !row.unread ? '队列' : '查看').fontSize(13)
                .fontColor($r('app.color.ink')).backgroundColor($r('app.color.launch_background'))
                .onClick(() => {
                  this.showTask(row.id);
                  if (row.waiting && !row.unread && this.current === row.id) {
                    this.showQueue();
                  }
                })
            }.width('100%').padding(14).backgroundColor($r('app.color.surface')).borderRadius(18)
          }
        }, (row: TaskRow): string => row.id + row.status + '-' + row.waiting + '-' + row.unread)
      }.layoutWeight(1).width('100%')
      Button('桌宠与通知设置').width('100%').backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
        .onClick(() => this.openPanel('pet'))
    }.width('100%').height('100%').padding(20).backgroundColor($r('app.color.launch_background'))
  }

  @Builder
  QueuePanel() {
    Column({ space: 12 }) {
      Row() {
        Text('发送队列').fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        Blank()
        Button('返回').fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent).onClick(() => this.closePanel())
      }.width('100%')
      if (this.unknown >= 0) {
        Column({ space: 8 }) {
          Text('上次请求的执行结果未知').width('100%').fontSize(16).fontColor($r('app.color.warning'))
          Text('没有自动重发。再次发送可能产生额外费用。').width('100%').fontSize(14).fontColor($r('app.color.secondary'))
          Row({ space: 10 }) {
            Button('跳过这条').fontSize(14).onClick(() => this.resolveUnknown(false))
              .backgroundColor($r('app.color.launch_background')).fontColor($r('app.color.ink'))
            Button('放回输入框').fontSize(14).enabled(!this.draft.trim() && !this.fileCards.length).onClick(() => this.resolveUnknown(true))
              .backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
          }.width('100%')
        }.width('100%').padding(14).backgroundColor($r('app.color.surface')).borderRadius(16)
      }
      if (this.pausedQueue || this.queueError) {
        Text(this.queueError || this.pausedQueue).fontSize(14).fontColor($r('app.color.warning')).width('100%')
      }
      if (this.editingId) {
        TextArea({ text: this.editingText }).fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
          .fontSize(16).constraintSize({ minHeight: 80, maxHeight: 148 }).onChange((text: string) => { this.editingText = text; })
        Row({ space: 10 }) {
          Button('取消').backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
            .onClick(() => { this.editingId = ''; this.editingText = ''; })
          Button('保存修改').enabled(!!this.editingText.trim() ||
            this.queue.some((queued: QueueMessage): boolean => queued.id === this.editingId && !!queued.files?.length)).fontColor($r('app.color.launch_background'))
            .backgroundColor($r('app.color.ink')).onClick(() => { this.saveEdit(); })
        }.width('100%').justifyContent(FlexAlign.End)
      }
      List({ space: 12 }) {
        ForEach(this.queue, (item: QueueMessage, i: number) => {
          ListItem() {
            Column({ space: 8 }) {
              Row() {
                Text((i + 1) + '  ·  ' + item.config.model).fontSize(13).fontColor($r('app.color.secondary'))
                  .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Button('编辑').enabled(!item.reading).fontSize(13).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                  .onClick(() => { this.editingId = item.id; this.editingText = item.text; this.queueError = ''; })
                Button('撤回').fontSize(13).fontColor($r('app.color.warning')).backgroundColor(Color.Transparent)
                  .onClick(() => {
                    if (this.tasks.withdraw(this.current, item.id)) {
                      if (this.editingId === item.id) {
                        this.editingId = '';
                        this.editingText = '';
                      }
                    } else {
                      this.queueError = '这条消息已经开始发送或无法撤回。';
                    }
                  })
              }.width('100%')
              if (item.files?.length) {
                Text(item.files.length + ' 个附件' + (item.reading ? ' · 全文阅读' : '')).fontSize(13)
                  .fontColor($r('app.color.source')).width('100%')
                FileStrip({ cards: this.cardsFor(item.files), thumbnail: (id: string): string => this.fileThumb(id),
                  onPreview: (ref: FileRef) => { this.previewFile(ref); } })
              }
              Text(item.text || '分析附件').fontSize(16).lineHeight(24).fontColor($r('app.color.ink')).width('100%')
            }.width('100%').padding(14).backgroundColor($r('app.color.surface')).borderRadius(16)
          }
        }, (item: QueueMessage, i: number): string => item.id + '-' + i + item.text)
      }.layoutWeight(1).width('100%')
      if (this.queue.length && this.pausedQueue && this.unknown < 0 && !this.writing && !this.bookPaused) {
        Button('继续队列').width('100%').height(46).backgroundColor($r('app.color.ink'))
          .fontColor($r('app.color.launch_background')).onClick(() => { this.resumeQueue(); })
      } else if (!this.queue.length && this.unknown < 0) {
        Text('没有待发送的消息').fontColor($r('app.color.secondary')).fontSize(14)
      }
    }.width('100%').height('100%').padding(20).backgroundColor($r('app.color.launch_background'))
  }

  @Builder
  HistoryDrawer() {
    Row() {
      Column({ space: 14 }) {
        Row() {
          Text('对话').fontSize(23).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          Blank()
          Button('关闭').type(ButtonType.Normal).backgroundColor(Color.Transparent).fontColor($r('app.color.secondary'))
            .onClick(() => this.closePanel())
        }.width('100%')
        Button('＋  新对话').width('100%').height(46).backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
          .onClick(() => this.newChat())
        Button('临时聊天').width('100%').height(42).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
          .onClick(() => this.startTemporary())
        if (this.history.length === 0) {
          Text('暂无历史对话').fontSize(14).fontColor($r('app.color.secondary')).margin({ top: 16 })
        }
        List({ space: 4 }) {
          ForEach(this.history, (item: Thread) => {
            ListItem() {
              Row() {
                Column({ space: 4 }) {
                  Text(item.title).fontSize(15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    .fontColor($r('app.color.ink'))
                  if (this.statusOf(item.id, this.taskRows)) {
                    Text(this.statusOf(item.id, this.taskRows)).fontSize(12).fontColor($r('app.color.source')).maxLines(1)
                  }
                }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({ left: 10, right: 4 })
                  .onClick(() => this.selectThread(item))
                if (this.memoryReady && this.scope.enabled && this.scope.history && !this.paused) {
                  Button('加入记忆').fontSize(12).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                    .onClick(() => this.offerHistory(item))
                }
                Button('删除').fontSize(12).fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
                  .onClick(() => this.deleteThread(item.id))
              }.height(56).width('100%').borderRadius(14).backgroundColor(item.id === this.current ? $r('app.color.surface') : $r('app.color.launch_background'))
            }
          }, (item: Thread): string => item.id + this.statusOf(item.id, this.taskRows) + (item.id === this.current) + item.title)
        }.width('100%').layoutWeight(1)
        Divider().color($r('app.color.surface'))
        Row({ space: 8 }) {
          Button(this.unreadCount ? '任务 · ' + this.unreadCount + ' 新' : '任务管理').layoutWeight(1).fontSize(14)
            .backgroundColor($r('app.color.surface')).fontColor($r('app.color.source')).onClick(() => this.openPanel('tasks'))
          Button('桌宠与通知').layoutWeight(1).fontSize(14).backgroundColor($r('app.color.surface'))
            .fontColor($r('app.color.ink')).onClick(() => this.openPanel('pet'))
        }.width('100%')
        Button('个性化  ·  管理记忆').width('100%').backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
          .onClick(() => this.openMemory())
        Button('模型与连接设置').width('100%').backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
          .onClick(() => this.settings())
      }.width('82%').constraintSize({ maxWidth: 364 }).height('100%').backgroundColor($r('app.color.launch_background')).padding(18)
      Column().layoutWeight(1).height('100%').backgroundColor('#55000000').onClick(() => this.closePanel())
    }.width('100%').height('100%')
  }

  @Builder
  SettingsPage() {
    Column() {
      Row() {
        Button('取消').backgroundColor(Color.Transparent).fontColor($r('app.color.secondary')).onClick(() => this.closePanel())
        Text('模型与连接').fontWeight(FontWeight.Medium).fontSize(18).fontColor($r('app.color.ink'))
        Button(this.vaultBusy ? '处理中' : '保存').backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background')).onClick(() => { this.saveSettings(); })
      }.width('100%').justifyContent(FlexAlign.SpaceBetween).padding(12)
      if (this.formError || this.vaultNotice) {
        Text(this.formError || this.vaultNotice).fontSize(14).fontColor($r('app.color.warning')).padding({ left: 20, right: 20, bottom: 6 })
      }
      Scroll() {
        Column({ space: 12 }) {
          Text('HTTPS 基础地址').fontSize(15).fontColor($r('app.color.ink'))
          TextInput({ text: this.inputBase, placeholder: 'https://api.example.com/v1' })
            .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).height(48).fontSize(15).maxLength(512)
            .onChange((value: string) => {
              this.inputBase = value;
              this.chosen = '';
              this.returnDefault = false;
              const normalized = normalizeBase(value);
              this.spaces = normalized && this.database ? this.database.spacesFor(normalized) : [];
              this.allowSaved = false;
              this.existingNotes = !this.temporary && this.memory.hasNotes(normalizeBase(value));
            })
          Text('按服务商说明填写，包括 /v1 等基础路径。只使用可信且不重定向的最终地址。')
            .fontSize(13).fontColor($r('app.color.secondary')).lineHeight(19)
          Row() {
            Text('API Key').fontSize(15).fontColor($r('app.color.ink')).layoutWeight(1)
            Text(this.inputKey ? '待保存' : (!this.sameDestination() ? '需重新输入' :
              (this.connectionId && this.configured ? '已保存 · 发送时读取' : (this.configured ? '仅本次使用' : '未连接'))))
              .fontSize(13).fontColor($r('app.color.source'))
          }.width('100%').margin({ top: 8 })
          TextInput({ text: this.inputKey, placeholder: this.configured && this.sameDestination() ? '留空沿用，粘贴新密钥可更换' : '粘贴密钥，不带 Bearer' })
            .type(InputType.Password).enableAutoFill(false).copyOption(CopyOptions.None).showPasswordIcon(false).maxLength(1024)
            .height(48).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).fontSize(15)
            .onChange((value: string) => { this.inputKey = value; this.allowSaved = false; })
          if (this.inputKey.trim().length > 0 && !this.temporary) {
            Row() {
              Text('这是另一个账号').fontSize(14).layoutWeight(1).fontColor($r('app.color.ink'))
              Toggle({ type: ToggleType.Switch, isOn: this.separate }).selectedColor($r('app.color.ink'))
                .onChange((value: boolean) => { this.separate = value; this.returnDefault = false; this.chosen = ''; })
            }.width('100%')
            Text(this.separate ? '为新账号创建独立的空白历史和记忆。' : '同一服务地址默认沿用上次的历史与记忆。换账号时请开启隔离。')
              .fontSize(13).fontColor($r('app.color.secondary'))
            if (this.spaces.length > 1 && !this.separate) {
              Text('选择密钥对应的本机空间，默认沿用上次的空间。').fontSize(13).fontColor($r('app.color.secondary'))
              ForEach(this.spaces, (space: string, index: number) => {
                Button((index === 0 ? '原始空间' : '独立空间 ' + index) +
                  (space === (this.chosen || this.database?.scopeFor(normalizeBase(this.inputBase))) ? '  ✓' : ''))
                  .height(36).fontSize(14).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
                  .onClick(() => { this.chosen = space; this.returnDefault = index === 0; })
              }, (space: string): string => space + this.chosen)
            }
          }
          Column({ space: 8 }) {
            Row() {
              Text('在这台手机上记住').fontSize(15).layoutWeight(1).fontColor($r('app.color.ink'))
              Toggle({ type: ToggleType.Switch, isOn: this.remember }).selectedColor($r('app.color.source'))
                .accessibilityText('在这台手机上安全保存密钥').onChange((value: boolean) => { this.remember = value; })
            }.width('100%')
            Text(this.remember ? '系统保险箱保护，解锁后使用，不跨设备同步。服务地址或协议改变时需重新填写。' :
              (this.connectionId ? '保存后删除系统副本，密钥仅在前台使用。' : '仅在前台使用，退到后台后需要重新输入。'))
              .width('100%').fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
            if (this.configured || this.connectionId || this.orphaned) {
              Row() {
                if (this.orphaned) {
                  Button('清理旧凭据').fontSize(13).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                    .onClick(() => { this.cleanupOld(); })
                }
                Blank()
                Button('清除密钥').fontSize(13).fontColor($r('app.color.warning')).backgroundColor(Color.Transparent)
                  .onClick(() => this.confirmClear())
              }.width('100%')
            }
          }.padding(12).backgroundColor($r('app.color.surface')).borderRadius(16).width('100%')
          Text('模型 ID').fontSize(15).fontColor($r('app.color.ink')).margin({ top: 8 })
          TextInput({ text: this.inputModel, placeholder: '从中转站复制完整模型 ID' })
            .height(48).fontSize(15).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).maxLength(256)
            .onChange((value: string) => { this.inputModel = value; })
          Text('接口协议').fontSize(15).fontColor($r('app.color.ink')).margin({ top: 8 })
          Row({ space: 6 }) {
            Button('Chat Completions').layoutWeight(1.35).fontSize(14).padding(4).backgroundColor(!this.useResponses ? $r('app.color.ink') : $r('app.color.surface'))
              .fontColor(!this.useResponses ? $r('app.color.launch_background') : $r('app.color.ink')).onClick(() => { this.useResponses = false; })
            Button('Responses').layoutWeight(1).fontSize(14).backgroundColor(this.useResponses ? $r('app.color.ink') : $r('app.color.surface'))
              .fontColor(this.useResponses ? $r('app.color.launch_background') : $r('app.color.ink')).onClick(() => { this.useResponses = true; })
          }.width('100%')
          if (normalizeBase(this.inputBase)) {
            Text(endpoint(new Settings(normalizeBase(this.inputBase), '', this.useResponses)))
              .fontSize(13).fontColor($r('app.color.secondary'))
          }
          Row() {
            Text('流式输出').fontSize(15).fontColor($r('app.color.ink'))
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.useStream }).selectedColor($r('app.color.ink'))
              .onChange((value: boolean) => { this.useStream = value; })
          }.width('100%')
          if (this.useResponses) {
            Row() {
              Text('自动联网搜索').fontSize(15).fontColor($r('app.color.ink'))
              Blank()
              Toggle({ type: ToggleType.Switch, isOn: this.allowWeb }).selectedColor($r('app.color.source'))
                .onChange((value: boolean) => { this.allowWeb = value; })
            }.width('100%')
            Text(this.webPaused ? '服务拒绝了工具请求，自动搜索已暂停。保存后重新尝试。' :
              '模型可根据上文和已授权记忆提取公开检索词，每轮最多查两次，可能额外收费。说“不要联网”可跳过本轮。临时聊天仅在明确要求时搜索。')
              .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
          }
          Text('普通聊天最多附带 20 轮成功问答和已启用的相关记忆。请勿在聊天中粘贴密钥。')
            .fontSize(13).fontColor($r('app.color.secondary')).lineHeight(20)
        }.width('100%').alignItems(HorizontalAlign.Start).padding(22)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Column() {
        this.HeaderBar()
        if (this.petFits && this.petPrefs.enabled && this.petPrefs.dock === 'top') {
          Row().height(this.petPrefs.size).width('100%').hitTestBehavior(HitTestMode.None)
        }
        this.Messages()
        this.InputExtras()
        if (this.petFits && this.petPrefs.enabled && (this.turns.length || this.localChange.saved) &&
          (this.petPrefs.dock === 'floor' || this.petPrefs.dock === 'placed')) {
          Row().height(this.petPrefs.size).width('100%').hitTestBehavior(HitTestMode.None)
        }
        this.InputBar()
      }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
        .enabled(this.panel === '' && !this.vaultBusy).visibility(this.panel === 'settings' || this.panel === 'memory' || this.panel === 'recall' || this.panel === 'sources' ? Visibility.Hidden : Visibility.Visible)
      if (this.petReady && this.petFits && this.petPrefs.enabled && !this.panel) {
        PetLayer({ controller: this.tasks.pet, field: this.petField, petSize: this.petPrefs.size, onEnvelope: () => this.envelope() })
      }
      if (this.panel === 'fileCapabilities') {
        Stack({ alignContent: Alignment.Bottom }) {
          Row().width('100%').height('100%').backgroundColor('#66000000').onClick(() => this.closePanel())
          Scroll() {
            Column({ space: 14 }) {
              Row() {
                Text('当前模型的附件能力').fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
                Blank()
                Button('保存').fontSize(15).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                  .onClick(() => this.saveFeatures())
              }.width('100%')
              Text(this.config.model + (this.config.responses ? ' · Responses' : ' · Chat Completions'))
                .fontColor($r('app.color.secondary')).fontSize(14).width('100%')
              ForEach(FEATURE_LABELS, (label: string, index: number) => {
                Row({ space: 3 }) {
                  Text(label).fontSize(14).fontColor($r('app.color.ink')).layoutWeight(1)
                  ForEach(['unknown', 'accepted', 'rejected'], (value: string) => {
                    Button(value === 'unknown' ? '未知' : (value === 'accepted' ? '支持' : '不支持'))
                      .height(36).padding({ left: 9, right: 9 }).fontSize(13)
                      .fontColor(this.featureStates[index] === value ? $r('app.color.launch_background') : $r('app.color.secondary'))
                      .backgroundColor(this.featureStates[index] === value ? $r('app.color.ink') : $r('app.color.surface'))
                      .onClick(() => this.changeFeature(index, value))
                  }, (value: string): string => index + value)
                }.width('100%')
              }, (label: string): string => label)
              Text('仅针对当前账号、接口、协议和模型。不发送测试请求。确认支持原生 PDF 后，符合条件的短文档会标记整份发送，可在预览中改为按页。文件引用仅记录兼容性，不会自动上传。')
                .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary')).width('100%')
              if (this.featureError) { Text(this.featureError).fontColor($r('app.color.warning')).fontSize(13) }
              Button('取消').fontSize(14).backgroundColor(Color.Transparent).fontColor($r('app.color.secondary'))
                .onClick(() => this.closePanel())
            }.width('100%').padding(18)
          }.constraintSize({ maxHeight: '85%' }).width('100%').backgroundColor($r('app.color.launch_background'))
            .borderRadius({ topLeft: 26, topRight: 26 })
        }.width('100%').height('100%')
      } else if (this.panel === 'attachments') {
        AttachmentSheet({ prior: this.priorFiles, choosing: this.choosingFile, fileWeb: this.fileWeb,
          onRevoke: () => this.revokeFileWeb(), onSettings: () => this.fileSettings(), temporary: this.temporary, onClose: () => this.closePanel(),
          onChoose: (action: string) => { this.selectFiles(action); }, onReuse: (ref: FileRef) => this.reuseFile(ref) })
      } else if (this.panel === 'preview' && this.preview) {
        ForEach([this.preview], (file: FileCard) => {
        FilePreview({ reader: this.tasks.reader, card: file, thread: this.current, point: this.previewPoint,
          onAsk: (value: number) => this.askAt(value),
          draft: this.previewIndex >= 0, index: this.previewIndex, count: this.tasks.state(this.current).files.length,
          onAction: (action: string) => this.fileAction(action), onClose: () => this.closePanel() })
        }, (file: FileCard): string => file.meta.id + JSON.stringify(file.ref) + this.previewIndex)
      } else if (this.panel === 'password') {
        PasswordSheet({ retry: this.passwordRetry, onAnswer: (password: string) => this.answerPassword(password) })
      } else if (this.panel === 'fileNote') {
        Column({ space: 14 }) {
          Text('确认加入长期记忆').fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).width('100%')
          Text('请核对或编辑以下内容。保存后，其他普通对话可以使用这条记忆。')
            .fontSize(14).lineHeight(21).width('100%').fontColor($r('app.color.secondary'))
          TextArea({ text: this.notePreview }).maxLength(120).height(150).fontColor($r('app.color.ink'))
            .backgroundColor($r('app.color.surface')).onChange((v: string) => { this.notePreview = v; })
          if (this.noteWarning) {
            Text(this.noteWarning).fontSize(14).fontColor($r('app.color.warning'))
          }
          Row({ space: 12 }) {
            Button('取消').fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface')).onClick(() => this.closePanel())
            Button('确认保存').enabled(!!this.notePreview.trim() && !this.vaultBusy).fontColor($r('app.color.launch_background'))
              .backgroundColor($r('app.color.ink')).onClick(() => { this.saveFileNote(); })
          }.width('100%').justifyContent(FlexAlign.End)
        }.height('100%').width('100%').justifyContent(FlexAlign.Center).padding(22).backgroundColor($r('app.color.launch_background'))
      } else if (this.panel === 'history') {
        this.HistoryDrawer()
      } else if (this.panel === 'pet') {
        PetSettings({ prefs: this.petPrefs, alerts: this.alertPrefs, allowed: this.allowedNotifications,
          warning: this.petWarning, visible: this.petVisible, onClose: () => this.closePanel(),
          onSave: (prefs: PetPreferences, alerts: NotificationOptions, reset: boolean) => {
            this.savePreferences(prefs, alerts, reset);
          },
          onSystem: () => { this.notificationAccess(true); },
          onPermission: () => { this.notificationAccess(false, true); }
        })
      } else if (this.panel === 'tasks') {
        this.TaskPanel()
      } else if (this.panel === 'queue') {
        this.QueuePanel()
      } else if (this.panel === 'settings') {
        Column() {
          this.SettingsPage()
        }.enabled(!this.vaultBusy).width('100%').height('100%')
      } else if (this.panel === 'sources') {
        SourcePanel({
          info: this.sourceList,
          onVisit: (link: SourceLink) => this.openSource(link),
          onClose: () => this.closePanel()
        })
      } else if (this.panel === 'recall') {
        RecallPanel({
          view: this.view, cards: this.cards, usage: this.usage, cost: this.recallCost,
          onClose: () => this.closePanel(),
          onSearch: (q: string) => this.explore('search', q),
          onOpen: (card: RecallCard) => this.visitMemory(card),
          onForget: (card: RecallCard) => this.hideMemory(card)
        })
      } else if (this.panel === 'memory') {
        MemoryPanel({
          scope: this.scope, ready: this.memoryReady, paused: this.paused, errorText: this.memoryError,
          initialQuery: this.memoryQuery,
          onExplore: (view: string, id: string) => this.explore(view, id),
          topics: this.topics,
          onHistory: (value: boolean) => { this.toggleMemory(true, this.scope.automatic, value); },
          onTopic: (action: string, d: Topic, text: string): Promise<string> => this.changeTopic(action, d, text),
          versions: (id: string): Topic[] => this.engine?.book.versions(id) ?? [],
          onClose: () => this.closePanel(),
          onToggle: (enabled: boolean, auto: boolean) => this.toggleMemory(enabled, auto),
          onWrite: (text: string, id: string): Promise<string> => this.writeManual(text, id),
          onPin: (id: string) => this.pinMemory(id),
          onRemove: (id: string, fresh: boolean) => this.deleteMemory(id, fresh)
        }).enabled(!this.vaultBusy)
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
  }
}

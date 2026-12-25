import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CredentialStore, validSecret, connectionError } from '../core/CredentialStore';
import { SearchInfo, SourceLink, publicHost, sensitiveSearch } from '../core/WebSearch';
import { FormulaReply } from './FormulaReply';
import { hasFormula } from '../core/Formula';
import { SearchReply, SourcePanel } from './SearchReply';
import { Archive, loadArchive, saveArchive } from '../core/Archive';
import { Settings, Thread, Turn, endpoint, normalizeBase, usesHighReasoning } from '../core/Chat';
import { Transport } from '../core/Transport';
import { MemoryScope, MemoryRef, Note, normalizedNote, Suggestion, classifyNote, explicitNotes, localAction, noteError } from '../core/MemoryPolicy';
import { ChangeSet, MemoryStore, MemoryRequest } from '../core/MemoryStore';
import { MemoryDatabase } from '../core/MemoryDatabase';
import { MemoryEngine } from '../core/MemoryEngine';
import { MemoryUsage } from '../core/MemorySummarizer';
import { RecallCard, RecallPlan } from '../core/MemoryRetriever';
import { RecallPanel } from './RecallPanel';
import { util } from '@kit.ArkTS';
import { MemoryPanel } from './MemoryPanel';

class ReplyMemory {
  index: number = -1;
  refs: MemoryRef[] = [];
  change: ChangeSet = new ChangeSet();
}

@Entry
@Component
struct Index {
  @State private config: Settings = new Settings();
  @State private history: Thread[] = [];
  @State private turns: Turn[] = [];
  @State private current: string = '';
  @State private panel: string = '';
  @State private draft: string = '';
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
  @State private searchNext: boolean = false;
  @State private searchProgress: string = '';
  @State private sourceList: SearchInfo = new SearchInfo();
  @State private searchFailure: string = '';
  @State private searchMode: string = '';
  private searchedQuestion: string = '';
  private searchConsent: boolean = false;
  private vault: CredentialStore = new CredentialStore();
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
  private memory: MemoryStore = new MemoryStore();
  private sequence: number = 0;
  private apiKey: string = '';
  private directory: string = '';
  private scroller: Scroller = new Scroller();
  private active: Transport | undefined = undefined;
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
    this.vaultBusy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const db = await MemoryDatabase.open(context);
      if (this.disposed) {
        db.close();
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
      this.database?.close();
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
        this.memory.attach(this.database, this.config.base, !this.connectionId);
        this.engine = new MemoryEngine(this.database, this.memory);
        this.engine.changed = () => this.refreshMemory();
        if (!this.hidden && !this.connectionId) {
          this.engine.schedule();
        }
      } else {
        this.memory.open(this.directory, this.config.base);
      }
      this.refreshMemory();
      // An explicit blank resume ID prevents old threads reopening after an account change.
      const resume = archive.resumeId === undefined ? this.history[0] :
        this.history.find((thread: Thread): boolean => thread.id === archive.resumeId);
      if (resume) {
        this.selectThread(resume);
      }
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
    this.disposed = true;
    this.onPageHide();
    this.database?.close();
    this.sequence++;
    this.memory.invalidate();
    this.active?.stop();
    this.writing = false;
    this.active = undefined;
    this.resetBadges();
    if (this.temporary) {
      this.draft = '';
      this.partial = '';
      this.turns = [];
    }
    clearTimeout(this.scrollTimer);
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
      if (!this.writing) {
        this.leaveTemporary();
      }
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

  private bottom(): void {
    clearTimeout(this.scrollTimer);
    this.scrollTimer = setTimeout(() => {
      if (this.turns.length > 0) {
        this.scroller.scrollEdge(Edge.Bottom);
      }
    }, 30);
  }

  private closePanel(): void {
    this.inputKey = '';
    this.sourceList = new SearchInfo();
    this.allowSaved = false;
    this.memoryQuery = '';
    this.formError = '';
    this.panel = '';
    this.cards = [];
  }

  private selectThread(item: Thread): void {
    if (this.temporary || this.writing) {
      return;
    }
    this.memory.invalidate();
    this.resetSearch();
    this.resetBadges();
    try {
      if (this.database && item.space !== this.database.space) {
        return;
      }
      this.turns = this.database ? this.database.readTurns(item.id) : item.turns.slice();
      this.current = item.id;
    } catch {
      this.diskWarning = '这段对话暂时无法读取。';
      return;
    }
    this.draft = '';
    this.notice = item.base !== this.config.base ? '此对话属于另一个接口。请切回原地址，或新建对话。' : '';
    this.closePanel();
    this.bottom();
  }

  private newChat(): void {
    if (this.writing) {
      return;
    }
    this.sequence++;
    this.resetSearch();
    this.memory.invalidate();
    this.resetBadges();
    this.current = '';
    this.turns = [];
    this.draft = '';
    this.notice = '';
    this.partial = '';
    this.closePanel();
  }

  private deleteThread(id: string): void {
    this.getUIContext().showAlertDialog({
      title: '删除这段对话？', message: '删除后无法恢复。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', fontColor: '#BB3024', action: () => {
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
          this.newChat();
        }
        this.persist();
      } }
    });
  }

  private settings(): void {
    if (this.writing || this.vaultBusy) {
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
    this.inputKey = '';
    this.allowSaved = false;
    this.existingNotes = !this.temporary && this.memory.hasNotes(this.config.base);
    this.formError = '';
    this.panel = 'settings';
  }

  onPageHide(): void {
    this.engine?.cancel();
    this.hidden = true;
    this.lifecycle++;
    this.inputKey = '';
    this.allowSaved = false;
    this.active?.stop();
    this.apiKey = '';
    this.configured = !!this.connectionId;
    this.assist = false;
    this.memory.invalidate();
    if (!this.connectionId) {
      this.memory.bind(this.config.base, false);
      this.refreshMemory();
    }
  }

  onPageShow(): void {
    if (this.hidden) {
      this.hidden = false;
      if (this.restoredConsent) {
        this.engine?.schedule();
      }
      if (!this.vaultBusy && this.directory) {
        this.checkVault();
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
    if (this.vaultBusy || this.hidden || this.writing || !this.directory) {
      return;
    }
    this.lifecycle++;
    this.vaultBusy = true;
    try {
      const ids = await this.vault.inventory();
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] !== this.connectionId) {
          await this.vault.remove(ids[i]);
        }
      }
      this.orphaned = (await this.vault.inventory()).some((id: string): boolean => id !== this.connectionId);
      if (this.orphaned) {
        throw new Error('Cleanup pending');
      }
      this.vaultNotice = '';
    } catch {
      this.orphaned = true;
      this.vaultNotice = '尚未清除旧凭据。请解锁后重试。';
    } finally {
      this.vaultBusy = false;
    }
  }

  private confirmClear(): void {
    if (this.writing || this.vaultBusy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清除连接密钥？',
      message: '删除本应用在系统中保存的密钥并断开连接。聊天记录和记忆保留在本机。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认清除', fontColor: '#BB3024', action: () => { this.clearCredential(); } }
    });
  }

  private async clearCredential(): Promise<void> {
    if (this.vaultBusy || this.writing || this.hidden) {
      return;
    }
    const previous = this.connectionId;
    this.lifecycle++;
    this.engine?.cancel();
    this.connectionId = '';
    this.restoredConsent = false;
    this.vaultBusy = true;
    this.configured = false;
    this.apiKey = '';
    this.inputKey = '';
    this.allowSaved = false;
    this.remember = false;
    this.assist = false;
    this.searchConsent = false;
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
    if (this.writing || this.vaultBusy || this.hidden) {
      return;
    }
    const base = normalizeBase(this.inputBase);
    const model = this.inputModel.trim();
    const changed = !this.sameDestination();
    const replacing = !!this.inputKey.trim();
    const previous = this.connectionId;
    const remember = this.remember;
    const freshIdentity = replacing || changed;
    if ((this.separate || this.returnDefault || this.chosen) && !replacing) {
      this.formError = '切换账号请填写对应的密钥。';
      return;
    }
    const config = new Settings(base, model, this.useResponses, this.useStream);
    if (!base) {
      this.formError = '请填写 HTTPS 基础地址，不含请求端点、参数或用户信息。';
      return;
    }
    if (!model || /\s/.test(model)) {
      this.formError = '请填写完整模型 ID，不含空格。';
      return;
    }
    if (freshIdentity && this.temporary && this.turns.length > 0) {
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
      if (this.directory) {
        try {
          if (this.database) {
            const space = this.separate ? base + '#' + util.generateRandomUUID(true) :
              (this.returnDefault ? base : (this.chosen && this.database.spacesFor(base).includes(this.chosen) ?
                this.chosen : this.database.scopeFor(base)));
            this.engine?.cancel();
            this.database.settings(config, nextId, freshIdentity ? '' : this.current, space);
          } else {
            saveArchive(this.directory, config, this.history, nextId, freshIdentity ? '' : this.current);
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
      this.vaultNotice = '';
      this.inputKey = '';
      if (freshIdentity || oldConfig.model !== model) {
        this.assist = false;
        this.searchConsent = false;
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
    this.searchNext = false;
    this.searchMode = '';
    this.searchProgress = '';
    this.searchFailure = '';
    this.searchedQuestion = '';
    this.sourceList = new SearchInfo();
  }

  private toggleSearch(): void {
    if (this.vaultBusy || this.writing) {
      return;
    }
    if (!this.config.responses) {
      this.notice = '网页搜索需要支持该工具的 Responses 接口。请到「模型与连接」设置。';
      return;
    }
    if (this.searchNext || this.searchConsent) {
      this.searchNext = !this.searchNext;
      this.searchMode = '';
      this.notice = '';
      return;
    }
    const epoch = this.lifecycle;
    this.getUIContext().showAlertDialog({
      title: '使用联网搜索？',
      message: '本轮仅将当前问题交给模型服务商及其搜索服务，不附带历史和记忆。服务可能按调用和内容额外收费。请勿输入凭证和隐私。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '开启本次搜索', action: () => {
        if (this.lifecycle === epoch && !this.writing && !this.hidden) {
          this.searchConsent = true;
          this.searchNext = true;
          this.notice = '';
        }
      } }
    });
  }

  private showSources(info: SearchInfo): void {
    if (!this.writing) {
      this.sourceList = info;
      this.panel = 'sources';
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
      this.notice = '问题已放回输入框。再次发送将使用普通聊天。';
    }
  }

  private prepareSearchRetry(mode: string): void {
    if (this.writing || this.hidden || !this.searchedQuestion || !this.searchConsent || this.draft.trim() ||
      !this.config.responses || this.vaultBusy) {
      return;
    }
    const epoch = this.lifecycle;
    const question = this.searchedQuestion;
    this.getUIContext().showAlertDialog({
      title: mode === 'minimal' ? '用精简参数重新搜索？' : '改用非流式搜索？',
      message: (mode === 'minimal' ? '本次不再限制工具调用次数，也不要求返回额外查阅列表，费用可能增加。' :
        '本次会一次性接收完整回复，用来检查服务是否漏发了流式引用。') +
        '只把问题放回输入框，点击发送才会再次请求和计费。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '放回输入框', action: () => {
        if (this.lifecycle === epoch && !this.hidden && this.searchedQuestion === question && !this.draft.trim()) {
          this.resetSearch();
          this.draft = question;
          this.searchMode = mode;
          this.searchNext = true;
          this.notice = '';
        }
      } }
    });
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
  }

  private resetBadges(): void {
    this.badges = [];
    this.localChange = new ChangeSet();
  }

  private openMemory(query: string = ''): void {
    if (this.temporary || this.writing) {
      return;
    }
    this.refreshMemory();
    this.memoryQuery = query;
    this.panel = 'memory';
  }

  private leaveTemporary(): void {
    const leave = (): void => {
      this.memory.setTemporary(false);
      this.engine?.schedule();
      this.temporary = false;
      this.newChat();
      this.refreshMemory();
    };
    if (!this.turns.length && !this.draft.trim()) {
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
    if (this.writing) {
      return;
    }
    if (this.draft.trim()) {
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
    this.newChat();
    this.engine?.cancel();
    this.temporary = true;
    this.memory.setTemporary(true);
    this.refreshMemory();
  }

  private async toggleMemory(enabled: boolean, automatic: boolean, summarize?: boolean): Promise<void> {
    if (this.hidden || this.vaultBusy || this.writing || this.temporary) {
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
    if (!this.memory.configure(enabled, automatic, summarize)) {
      this.refreshMemory();
      return;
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
    if (this.writing || !plan.saved) {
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
    if (plan.confirm && !this.engine) {
      this.getUIContext().showAlertDialog({
        title: '要更新这条记忆吗？', message: this.describeChange(plan),
        primaryButton: { value: '保持原样', action: () => {} },
        secondaryButton: { value: '更新', action: save }
      });
    } else {
      save();
    }
  }

  private async writeManual(text: string, id: string): Promise<string> {
    if (this.vaultBusy || this.hidden || this.temporary || this.writing) {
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
    const plan = this.memory.plan([new Suggestion(text, classifyNote(text))], 'manual', key, id);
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

  private handleLocal(message: string, key: string): boolean {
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
    const plan = this.memory.plan(explicitNotes(cmd.value), 'explicit', key);
    this.recordChange(plan);
    // Confirmation and storage errors must be resolved before any mixed request is sent.
    return !cmd.question || plan.confirm || (!plan.saved && plan.changes.length > 0);
  }

  private explore(view: string, query: string = '', source?: Turn): void {
    if (!this.engine || this.temporary || this.writing || !this.database) {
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
        source?.noteIds?.forEach((stamp: string) => {
          const note = this.scope.notes.find((n: Note): boolean => n.id + ':' + n.version === stamp);
          const card = new RecallCard();
          card.id = stamp;
          card.topic = '我的画像';
          card.excerpt = note?.text ?? '此记忆已更新或删除';
          this.cards.push(card);
        });
      } else {
        this.cards = retriever.browse(view, query);
      }
      this.view = view;
      this.panel = 'recall';
    } catch {
      this.memoryError = '暂时无法读取记忆。';
    }
  }

  private visitMemory(card: RecallCard): void {
    if (this.view === 'choose') {
      this.closePanel();
      this.submit(card.thread);
      return;
    }
    if (!card.thread) {
      this.openMemory();
      return;
    }
    const thread = this.history.find((t: Thread): boolean => t.id === card.thread);
    if (thread) {
      this.selectThread(thread);
      clearTimeout(this.scrollTimer);
      this.scrollTimer = setTimeout((): void => { this.scroller.scrollToIndex(card.position); }, 70);
    }
  }

  private hideMemory(card: RecallCard): void {
    try {
      this.engine?.cancel();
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

  private async submit(picked: string = ''): Promise<void> {
    if (this.writing) {
      this.active?.stop();
      return;
    }
    if (this.hidden || this.vaultBusy || !this.draft.trim()) {
      return;
    }
    const search = this.searchNext;
    const searchMode = this.searchMode;
    if (search && (!this.config.responses || !this.searchConsent)) {
      this.notice = '请确认使用 Responses 联网搜索。';
      return;
    }
    const cmd = localAction(this.draft.trim());
    if (search && cmd.action !== 'chat') {
      this.notice = '记忆管理命令不会发给搜索服务。请先关闭联网搜索。';
      return;
    }
    if (!search && (cmd.action === 'list' || cmd.action === 'forget')) {
      this.handleLocal(this.draft.trim(), this.apiKey);
      return;
    }
    const epoch = this.lifecycle;
    let key = this.apiKey;
    if (this.connectionId) {
      this.vaultBusy = true;
      const original = this.draft;
      try {
        const record = await this.vault.load(this.connectionId, this.config);
        if (epoch !== this.lifecycle || this.hidden || original !== this.draft ||
          record.destination !== endpoint(this.config)) {
          return;
        }
        key = record.value;
        record.value = '';
        this.configured = true;
        this.vaultNotice = '';
        if (!this.restoredConsent && !this.temporary && !search) {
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
    if (!search && this.handleLocal(this.draft.trim(), key)) {
      return;
    }
    if (!key) {
      this.settings();
      return;
    }
    const message = this.redact(this.draft.trim(), false, key);
    if (search && (message !== this.draft.trim() || sensitiveSearch(message))) {
      this.draft = '';
      this.notice = '问题可能含有密钥或其他凭证，已阻止搜索。';
      return;
    }
    const thread = this.history.find((item: Thread): boolean => item.id === this.current);
    if (thread && thread.base !== this.config.base) {
      this.notice = '为保护历史记录，请切回原来的接口地址或新建对话。';
      return;
    }
    let recall = new RecallPlan();
    if (this.engine && !search && !this.temporary && this.memory.enabled()) {
      const original = this.draft;
      this.vaultBusy = true;
      try {
        recall = await this.engine.prepare(message, this.current, key, picked);
        if (this.hidden || epoch !== this.lifecycle || original !== this.draft) {
          return;
        }
        if (recall.choices.length) {
          this.cards = recall.choices;
          this.view = 'choose';
          this.panel = 'recall';
          return;
        }
      } catch {
        this.diskWarning = '本次未能读取历史记忆，请重试。';
        return;
      } finally {
        this.vaultBusy = false;
      }
    }
    this.resetSearch();
    if (search) {
      this.searchProgress = '正在请求联网搜索…';
      this.searchedQuestion = message;
    }
    const question = new Turn('user', message);
    question.at = Date.now();
    question.mode = search ? 'search' : (this.memory.enabled() && this.scope.automatic ? 'ordinary' : 'private');
    this.turns = this.turns.concat([question]);
    this.draft = '';
    this.notice = '';
    this.partial = '';
    this.writing = true;
    this.commit();
    const request = this.temporary || search || this.engine ? new MemoryRequest() :
      this.memory.prepare(this.config.base, message, key, this.assist);
    if (this.engine && recall.estimate) {
      request.selected = recall.selected;
      try {
        this.engine.summarizer.recordContext(recall.estimate);
      } catch {
        this.diskWarning = '本次用量未记录。';
      }
    }
    const serial = ++this.sequence;
    try {
      const task: Transport = new Transport((fragment: string) => {
        if (serial !== this.sequence) {
          return;
        }
        this.partial = this.redact(fragment, true, key);
        this.bottom();
      }, (result: string, issue: string, refused: boolean) => {
        if (serial !== this.sequence) {
          return;
        }
        this.active = undefined;
        this.partial = '';
        this.writing = false;
        this.searchProgress = '';
        this.notice = issue;
        if (task.incompatible) {
          this.assist = false;
          this.notice = issue ? '服务不兼容记忆建议，已关闭。请手动重试，未自动重发。' :
            '服务返回的记忆建议格式异常，已关闭建议。';
        }
        if (search && (issue || refused)) {
          this.searchFailure = (task.searchCode() === 400 || task.searchCode() === 422) &&
            searchMode !== 'minimal' ? 'rejected' : 'failed';
        }
        if (result.trim()) {
          const answer = new Turn('assistant', this.redact(result, issue.length > 0, key));
          answer.successful = !issue && !refused;
          answer.at = Date.now();
          answer.mode = question.mode;
          if (recall.estimate) {
            answer.cost = recall.estimate;
            answer.recalled = recall.cards.map((c: RecallCard): string => c.id);
            answer.noteIds = recall.selected.refs.map((ref: MemoryRef): string => ref.id + ':' + ref.version);
          }
          if (search) {
            answer.search = task.searchInfo(answer.content, key, !!issue || refused);
            if (answer.search?.interrupted) {
              answer.successful = false;
            }
            if (!this.searchFailure && (!answer.search?.completed || answer.search.interrupted ||
              !answer.search.sources.some((s: SourceLink): boolean => s.cited))) {
              this.searchFailure = this.config.stream && searchMode !== 'json' ? 'annotations' : 'failed';
            }
          }
          this.turns = this.turns.concat([answer]);
          this.commit();
          if (!this.temporary && !search) {
            const badge = new ReplyMemory();
            badge.index = this.turns.length - 1;
            badge.refs = request.selected.refs;
            if (badge.refs.length > 0) {
              this.badges = this.badges.concat([badge]);
            }
            try {
              if (this.engine) {
                if (!this.hidden && epoch === this.lifecycle && this.history[0]?.id === this.current &&
                  this.history[0]?.count === this.turns.length) {
                  this.recordChange(this.engine.learn(this.current, this.turns, this.config, key), badge);
                }
              } else {
                this.recordChange(this.memory.finish(request, !issue && !refused, key, task.quotes), badge);
              }
            } catch {
              this.memoryError = '本次自动学习未完成。';
            }
          }
        }
        key = '';
        if (!this.searchFailure) {
          this.searchedQuestion = '';
        }
      });
      this.active = task;
      task.searchStatus = (status: string) => {
        if (serial === this.sequence && this.writing && search) {
          this.searchProgress = status;
        }
      };
      const transportConfig = search && searchMode === 'json' ?
        new Settings(this.config.base, this.config.model, true, false) : this.config;
      task.start(transportConfig, key, this.turns, request.selected.context, !!request.evidence,
        search, searchMode === 'minimal');
    } catch {
      key = '';
      this.searchProgress = '';
      this.active = undefined;
      this.writing = false;
      if (search) {
        this.searchFailure = 'failed';
      }
      this.notice = '网络请求未能启动，请检查配置。';
    }
  }

  @Builder
  HeaderBar() {
    Row() {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.menu')).width(23).height(23).fillColor($r('app.color.ink'))
      }.width(44).height(44).backgroundColor($r('app.color.launch_background')).accessibilityText('历史对话')
      .enabled(!this.writing && !this.temporary).onClick(() => { this.panel = 'history'; })
      Column({ space: 1 }) {
        Text(this.temporary ? '临时聊天  ﹀' : '墨聊  ﹀').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        Text(usesHighReasoning(this.config.model) ? this.config.model + ' · high' : (this.config.model || '设置模型'))
          .fontSize(12).fontColor($r('app.color.secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).padding(5).enabled(!this.writing).onClick(() => this.settings())
      if (this.temporary) {
        Button('结束').fontSize(14).height(40).enabled(!this.writing).backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => this.leaveTemporary())
      } else {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.compose')).width(23).height(23).fillColor($r('app.color.ink'))
        }.width(44).height(44).backgroundColor($r('app.color.launch_background')).accessibilityText('新对话')
        .enabled(!this.writing).onClick(() => this.newChat())
      }
    }.width('100%').height(60).padding({ left: 8, right: 8 })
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
      .accessibilityText('已更新保存的记忆，查看或撤销').enabled(!this.writing)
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
          .backgroundColor(Color.Transparent).fontColor($r('app.color.secondary')).enabled(!this.writing)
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
    } else {
      List({ space: 22, scroller: this.scroller }) {
        ForEach(this.turns, (turn: Turn, index: number) => {
          ListItem() {
            if (turn.role === 'user') {
              Row() {
                Text(turn.content).fontSize(16).lineHeight(24).fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
                  .backgroundColor($r('app.color.surface')).borderRadius(21).padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .constraintSize({ maxWidth: '86%' })
              }.width('100%').justifyContent(FlexAlign.End)
            } else {
              Column({ space: 6 }) {
                this.ReplyDetails(index)
                if (turn.cost && !this.temporary) {
                  Button('引用的记忆  ›').fontSize(13).height(32).enabled(!this.writing)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.source'))
                    .onClick(() => this.explore('refs', '', turn))
                }
                if (turn.search) {
                  SearchReply({
                    content: turn.content, info: turn.search,
                    onVisit: (item: SourceLink) => this.openSource(item),
                    onList: (info: SearchInfo) => this.showSources(info)
                  })
                } else if (hasFormula(turn.content)) {
                  FormulaReply({ content: turn.content })
                } else {
                  this.Reply(turn.content)
                }
                if (turn.successful === false) {
                  Text('未完成 · 不计入上下文').fontSize(12).fontColor($r('app.color.secondary'))
                }
              }
            }
          }
        }, (turn: Turn, i: number): string => this.current + i.toString() + turn.role + turn.content.slice(0, 12))
        if (this.writing) {
          ListItem() {
            Column({ space: 6 }) {
              if (this.searchProgress) {
                Text(this.searchProgress).fontSize(13).fontColor($r('app.color.source')).width('100%')
              }
              if (this.partial && hasFormula(this.partial)) {
                FormulaReply({ content: this.partial })
              } else if (this.partial || !this.searchProgress) {
                Text(this.partial || '正在思考…').fontSize(16).lineHeight(26).fontColor($r('app.color.ink')).width('100%')
              }
            }.width('100%')
          }
        }
      }.layoutWeight(1).width('100%').padding({ top: 12, bottom: 12, left: 20, right: 20 })
    }
  }

  @Builder
  Composer() {
    Column({ space: 8 }) {
      if (this.localChange.saved && !this.temporary) {
        this.MemoryBadge(this.localChange)
      }
      if (this.diskWarning || this.vaultNotice || this.notice) {
        Text(this.diskWarning || this.vaultNotice || this.notice).fontSize(13).fontColor($r('app.color.warning')).padding({ left: 6, right: 6 })
      }
      if (!this.writing) {
        Row({ space: 8 }) {
          Button(this.searchNext ? '✓ 联网搜索 · 仅本次' : '◎ 联网搜索').fontSize(13).height(36)
            .backgroundColor(this.searchNext ? $r('app.color.source') : $r('app.color.surface'))
            .fontColor(this.searchNext ? $r('app.color.launch_background') : $r('app.color.ink'))
            .onClick(() => this.toggleSearch())
          if (this.searchNext) {
            Text(this.searchMode === 'minimal' ? '精简参数 · 无调用上限' :
              (this.searchMode === 'json' ? '非流式 · 仅发当前问题' : '仅发当前问题，不带历史和记忆'))
              .fontSize(12).layoutWeight(1).fontColor($r('app.color.secondary'))
          } else if (this.searchFailure && !this.draft.trim()) {
            if (this.searchFailure === 'annotations' || this.searchFailure === 'rejected') {
              Button(this.searchFailure === 'annotations' ? '试非流式' : '精简参数').fontSize(12).height(36)
                .fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
                .onClick(() => this.prepareSearchRetry(this.searchFailure === 'annotations' ? 'json' : 'minimal'))
            }
            Button('改普通回答').fontSize(12).height(36).layoutWeight(1)
              .fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
              .onClick(() => this.useQuestionAgain())
          } else {
            Blank()
          }
        }.width('100%')
      }
      Row({ space: 6 }) {
        TextArea({ text: this.draft, placeholder: '给墨聊发消息' }).layoutWeight(1)
          .fontSize(16).fontColor($r('app.color.ink')).placeholderColor('#888888').backgroundColor(Color.Transparent)
          .padding({ top: 10, bottom: 10, left: 12, right: 2 }).constraintSize({ minHeight: 42, maxHeight: 128 })
          .onChange((value: string) => { this.draft = value; })
        Button({ type: ButtonType.Circle }) {
          Image(this.writing ? $r('app.media.stop') : $r('app.media.send')).width(22).height(22).fillColor($r('app.color.launch_background'))
        }.backgroundColor($r('app.color.ink')).height(40).width(40)
        .accessibilityText(this.writing ? '停止生成' : '发送').onClick(() => this.submit())
      }.backgroundColor($r('app.color.surface')).borderRadius(28).width('100%').padding(7).alignItems(VerticalAlign.Bottom)
      if (this.vaultBusy) {
        Text('正在准备本机数据…').fontSize(13).fontColor($r('app.color.secondary'))
      } else if (!this.configured) {
        Text('连接你的模型  ›').fontSize(13).fontColor($r('app.color.secondary')).padding(4).onClick(() => this.settings())
      }
    }.width('100%').padding({ left: 14, right: 14, top: 6, bottom: 14 })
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
                Text(item.title).layoutWeight(1).fontSize(15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding(12).fontColor($r('app.color.ink')).onClick(() => this.selectThread(item))
                Button('删除').fontSize(12).fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
                  .onClick(() => this.deleteThread(item.id))
              }.height(48).width('100%').borderRadius(14).backgroundColor(item.id === this.current ? $r('app.color.surface') : $r('app.color.launch_background'))
            }
          }, (item: Thread): string => item.id)
        }.width('100%').layoutWeight(1)
        Divider().color('#ECECEC')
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
          Text('普通聊天最多附带 20 轮成功问答和已启用的相关记忆。联网搜索仅发当前问题，可能额外收费。请勿在聊天中粘贴密钥。')
            .fontSize(13).fontColor($r('app.color.secondary')).lineHeight(20)
        }.width('100%').alignItems(HorizontalAlign.Start).padding(22)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Column() {
        this.HeaderBar()
        this.Messages()
        this.Composer()
      }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
        .enabled(this.panel === '' && !this.vaultBusy).visibility(this.panel === 'settings' || this.panel === 'memory' || this.panel === 'recall' || this.panel === 'sources' ? Visibility.Hidden : Visibility.Visible)
      if (this.panel === 'history') {
        this.HistoryDrawer()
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
          onSummarize: (value: boolean) => { this.toggleMemory(true, true, value); },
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

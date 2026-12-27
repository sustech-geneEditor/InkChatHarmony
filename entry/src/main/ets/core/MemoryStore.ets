import { readSnapshot, writeSnapshot } from './Snapshot';
import { normalizeBase } from './Chat';
import { Note, MemoryScope, Suggestion, noteError, normalizedNote, classifyNote, MemoryRef,
  SelectedMemory, selectMemory, automaticNotes, canPropose, checkedQuotes } from './MemoryPolicy';
import { ClockStamp, clockNow } from './TimeContext';

export interface ProfileStorage {
  hasData(): boolean;
  loadProfile(base: string): MemoryScope;
  saveProfile(scope: MemoryScope): void;
}

export class MemoryFile {
  schemaVersion: number = 1;
  revision: number = 0;
  scopes: MemoryScope[] = [];
}

export class Change {
  before: Note | undefined = undefined;
  after: Note;
  constructor(after: Note, before?: Note) {
    this.after = after;
    this.before = before;
  }
}

export class ChangeSet {
  base: string = '';
  changes: Change[] = [];
  message: string = '';
  confirm: boolean = false;
  generation: number = 0;
  saved: boolean = false;
}

export class MemoryRequest {
  sourceTime?: ClockStamp;
  evidence: string = '';
  base: string = '';
  generation: number = -1;
  selected: SelectedMemory = new SelectedMemory();
  candidates: Suggestion[] = [];
  finished: boolean = false;
}

function copyNote(item: Note): Note {
  const snapshot = new Note();
  snapshot.id = item.id;
  snapshot.version = item.version;
  snapshot.text = item.text;
  snapshot.topic = item.topic;
  snapshot.locked = item.locked;
  snapshot.pinned = item.pinned;
  snapshot.source = item.source;
  snapshot.linked = item.linked;
  snapshot.inferred = item.inferred;
  snapshot.createdAt = item.createdAt;
  snapshot.updatedAt = item.updatedAt;
  snapshot.sourceTime = item.sourceTime;
  return snapshot;
}

function copyScope(item: MemoryScope): MemoryScope {
  const scope = new MemoryScope();
  scope.base = item.base;
  scope.enabled = item.enabled;
  scope.automatic = item.automatic;
  scope.history = item.history !== false;
  scope.instructions = item.instructions ?? '';
  scope.notes = item.notes.map((note: Note): Note => copyNote(note));
  return scope;
}

export function readMemory(directory: string): MemoryFile {
  const raw = readSnapshot(directory + '/memory-v1.json');
  if (raw === undefined) {
    return new MemoryFile();
  }
  if (raw.length > 2000000) {
    throw new Error('Memory too large');
  }
  const file = JSON.parse(raw) as MemoryFile;
  if (!file || file.schemaVersion !== 1 || !Number.isSafeInteger(file.revision) || file.revision < 0 ||
    !Array.isArray(file.scopes)) {
    throw new Error('Invalid memory file');
  }
  const bases = new Set<string>();
  file.scopes.forEach((s: MemoryScope) => {
    if (!s || typeof s.base !== 'string' || !normalizeBase(s.base) ||
      bases.has(normalizeBase(s.base)) || typeof s.enabled !== 'boolean' || typeof s.automatic !== 'boolean' ||
      !Array.isArray(s.notes)) {
      throw new Error('Invalid memory scope');
    }
    s.base = normalizeBase(s.base);
    bases.add(s.base);
    const ids = new Set<string>();
    s.notes.forEach((n: Note) => {
      if (!n || typeof n.id !== 'string' || !n.id || ids.has(n.id) || typeof n.text !== 'string' ||
        noteError(n.text) || typeof n.topic !== 'string' || typeof n.pinned !== 'boolean' ||
        !['manual', 'explicit', 'auto'].includes(n.source) || !Number.isSafeInteger(n.version) ||
        n.version < 1 || !Number.isSafeInteger(n.createdAt) || !Number.isSafeInteger(n.updatedAt)) {
        throw new Error('Invalid memory entry');
      }
      ids.add(n.id);
    });
  });
  const result = new MemoryFile();
  result.revision = file.revision;
  result.scopes = file.scopes.map((s: MemoryScope): MemoryScope => copyScope(s));
  return result;
}

// Work from copies. A failed commit leaves the active state and its version untouched.

export class MemoryStore {
  private storage?: ProfileStorage;
  attach(storage: ProfileStorage, base: string, consent: boolean): void {
    this.storage = storage;
    this.file = new MemoryFile();
    this.loaded = true;
    this.warning = '';
    this.bind(base, consent);
  }

  reload(): void {
    if (this.storage && this.activeBase) {
      this.file.scopes = [this.storage.loadProfile(this.activeBase)];
      this.generation++;
    }
  }

  private directory: string = '';
  private file: MemoryFile = new MemoryFile();
  private generation: number = 0;
  private activeBase: string = '';
  private allowed: boolean = false;
  private temporary: boolean = false;
  private loaded: boolean = false;
  warning: string = '';

  open(directory: string, base: string): void {
    this.directory = directory;
    this.file = new MemoryFile();
    this.loaded = false;
    this.warning = '';
    this.temporary = false;
    try {
      if (!directory) {
        throw new Error('Missing directory');
      }
      this.file = readMemory(directory);
      this.loaded = true;
    } catch {
      this.warning = '记忆文件无法读取，已暂停记忆。原文件保持不变。';
    }
    this.bind(base, false);
  }

  bind(base: string, consent: boolean): void {
    this.activeBase = normalizeBase(base);
    this.reload();
    this.allowed = consent || !this.hasNotes(this.activeBase);
    this.generation++;
  }

  hasNotes(base: string): boolean {
    const scope = this.file.scopes.find((item: MemoryScope): boolean => item.base === base);
    return (scope !== undefined && (scope.notes.length > 0 || !!scope.instructions)) ||
      (!!this.storage && this.activeBase === base && this.storage.hasData());
  }

  setTemporary(value: boolean): void {
    this.temporary = value;
    this.generation++;
  }

  invalidate(): void {
    this.generation++;
  }

  available(): boolean {
    return this.loaded && !this.temporary && this.activeBase.length > 0;
  }

  paused(): boolean {
    return !this.allowed && this.hasNotes(this.activeBase);
  }

  private scope(): MemoryScope {
    const scope = this.file.scopes.find((item: MemoryScope): boolean => item.base === this.activeBase);
    if (scope) {
      return scope;
    }
    const empty = new MemoryScope();
    empty.base = this.activeBase;
    return empty;
  }

  snapshot(): MemoryScope {
    return this.available() ? copyScope(this.scope()) : new MemoryScope();
  }

  enabled(): boolean {
    return this.available() && this.allowed && this.scope().enabled;
  }

  private commit(next: MemoryScope): boolean {
    if (!this.available() || next.base !== this.activeBase) {
      return false;
    }
    const data = new MemoryFile();
    data.revision = this.file.revision + 1;
    data.scopes = this.file.scopes.filter((s: MemoryScope): boolean => s.base !== next.base);
    data.scopes.push(copyScope(next));
    try {
      if (this.storage) {
        this.storage.saveProfile(next);
      } else {
        writeSnapshot(this.directory + '/memory-v1.json', JSON.stringify(data));
      }
      this.file = data;
      if (!next.notes.length && !this.storage) {
        this.allowed = true;
      }
      this.generation++;
      this.warning = '';
      return true;
    } catch {
      this.warning = '记忆未保存，请检查可用空间后重试。';
      return false;
    }
  }

  instructions(value: string): boolean {
    const scope = this.snapshot();
    scope.instructions = value;
    return this.allowed && this.commit(scope);
  }

  configure(enabled: boolean, automatic: boolean, history?: boolean): boolean {
    const scope = this.snapshot();
    scope.enabled = enabled;
    scope.automatic = automatic;
    if (history !== undefined) {
      scope.history = history;
    }
    if (!this.commit(scope)) {
      return false;
    }
    this.allowed = true;
    return true;
  }

  private fail(result: ChangeSet, message: string): ChangeSet {
    result.message = message;
    result.changes = [];
    result.confirm = false;
    return result;
  }

  plan(items: Suggestion[], source: string, key: string = '', editId: string = '', sourceTime: ClockStamp = clockNow()): ChangeSet {
    const result = new ChangeSet();
    result.base = this.activeBase;
    result.generation = this.generation;
    if (!this.available() || !this.allowed || (!this.enabled() && source !== 'manual') ||
      (source === 'auto' && !this.scope().automatic)) {
      return this.fail(result, this.warning || '请先在「个性化」中开启记忆。');
    }
    if (items.length < 1 || items.length > 2 || !['manual', 'explicit', 'auto'].includes(source)) {
      return this.fail(result, '请一次保存一到两条记忆。');
    }
    const notes = this.scope().notes;
    const time = Date.now();
    const seen = new Set<string>();
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const text = item.text.trim();
      const error = noteError(text, key);
      if (error) {
        return this.fail(result, error);
      }
      const normalized = normalizedNote(text);
      if (seen.has(normalized)) {
        continue;
      }
      seen.add(normalized);
      const topic = item.topic || classifyNote(text);
      if (topic && result.changes.some((change: Change): boolean => change.after.topic === topic)) {
        return this.fail(result, '这两条偏好可能冲突，请分开保存。');
      }
      const duplicate = notes.find((n: Note): boolean => normalizedNote(n.text) === normalized);
      if (duplicate) {
        if (editId && duplicate.id !== editId) {
          return this.fail(result, '已有相同内容，请编辑原记忆。');
        }
        continue;
      }
      const previous = notes.find((n: Note): boolean => editId ? n.id === editId :
        (topic.length > 0 && n.topic === topic));
      if (editId && !previous) {
        return this.fail(result, '原记忆已删除。');
      }
      if (editId && topic && notes.some((n: Note): boolean => n.id !== editId && n.topic === topic)) {
        return this.fail(result, '已存在同类偏好，请编辑对应条目。');
      }
      if (previous && !editId && (previous.pinned || previous.locked || source === 'manual' || previous.source !== 'auto' ||
        /[，,。；;].+/.test(previous.text) || /[不没]|改|换/.test(text))) {
        result.confirm = true;
      }
      const after = previous ? copyNote(previous) : new Note();
      if (!previous) {
        after.id = time.toString() + '-' + this.file.revision.toString() + '-' + i.toString();
        after.createdAt = time;
      } else {
        after.version++;
      }
      after.topic = topic;
      after.text = text;
      after.updatedAt = time;
      after.sourceTime = sourceTime;
      after.source = source;
      after.linked = !!this.storage && source === 'auto';
      after.inferred = false;
      result.changes.push(new Change(after, previous ? copyNote(previous) : undefined));
    }
    if (result.changes.length === 0 && source !== 'auto') {
      result.message = '已记住这条内容，无需重复保存。';
    }
    return result;
  }

  apply(result: ChangeSet, confirmed: boolean = false): boolean {
    if (!this.available() || !this.allowed || result.saved || result.base !== this.activeBase ||
      result.generation !== this.generation || result.changes.length === 0 || (result.confirm && !confirmed)) {
      return false;
    }
    const next = this.snapshot();
    result.changes.forEach((change: Change) => {
      next.notes = next.notes.filter((n: Note): boolean => n.id !== change.after.id);
      next.notes.unshift(change.after);
    });
    if (!this.commit(next)) {
      return false;
    }
    result.saved = true;
    result.confirm = false;
    return true;
  }

  undo(result: ChangeSet): boolean {
    if (!this.available() || !this.allowed || !result.saved || result.base !== this.activeBase) {
      return false;
    }
    const next = this.snapshot();
    for (let i = 0; i < result.changes.length; i++) {
      const change = result.changes[i];
      const current = next.notes.find((n: Note): boolean => n.id === change.after.id);
      if (!current || current.version !== change.after.version) {
        return false;
      }
      next.notes = next.notes.filter((n: Note): boolean => n.id !== change.after.id);
      if (change.before) {
        const old = copyNote(change.before);
        if (next.notes.some((n: Note): boolean => (!!old.topic && n.topic === old.topic) ||
          normalizedNote(n.text) === normalizedNote(old.text))) {
          return false;
        }
        old.version = current.version + 1;
        old.updatedAt = Date.now();
        next.notes.unshift(old);
      }
    }
    if (!this.commit(next)) {
      return false;
    }
    result.saved = false;
    return true;
  }

  pin(id: string): boolean {
    const next = this.snapshot();
    const note = next.notes.find((n: Note): boolean => n.id === id);
    if (!note || !this.allowed) {
      return false;
    }
    note.pinned = !note.pinned;
    note.version++;
    note.updatedAt = Date.now();
    return this.commit(next);
  }

  remove(id: string): boolean {
    const next = this.snapshot();
    next.notes = next.notes.filter((note: Note): boolean => note.id !== id);
    if (next.notes.length === this.scope().notes.length) {
      return false;
    }
    return this.commit(next);
  }

  clear(): boolean {
    const next = this.snapshot();
    next.notes = [];
    return this.commit(next);
  }

  prepare(base: string, message: string, key: string = '', assist: boolean = false, submitted: ClockStamp = clockNow()): MemoryRequest {
    const request = new MemoryRequest();
    request.sourceTime = submitted;
    if (!this.enabled() || this.activeBase !== base) {
      return request;
    }
    request.generation = this.generation;
    request.base = base;
    const scope = this.scope();
    request.selected = selectMemory(scope, message, 1200, key);
    if (scope.automatic && !noteError(message, key)) {
      request.candidates = automaticNotes(message);
      if (assist && !request.candidates.length && canPropose(message, key)) {
        request.evidence = message;
      }
    }
    return request;
  }

  finish(request: MemoryRequest, success: boolean, key: string = '', quotes: string[] = []): ChangeSet {
    if (request.finished || request.generation !== this.generation || request.base !== this.activeBase ||
      !this.enabled() || !this.scope().automatic || !success) {
      request.finished = true;
      return new ChangeSet();
    }
    request.finished = true;
    if (request.candidates.length > 0) {
      return this.plan(request.candidates, 'auto', key, '', request.sourceTime);
    }
    const extra = checkedQuotes(request.evidence, quotes, key);
    if (!extra.length) {
      return new ChangeSet();
    }
    const suggested = this.plan(extra, 'auto', key, '', request.sourceTime);
    suggested.confirm = true;
    return suggested;
  }

  describe(refs: MemoryRef[]): string {
    if (!this.available() || !this.allowed) {
      return '当前没有可显示的引用。';
    }
    return refs.map((ref: MemoryRef): string => {
      const found = this.scope().notes.find((n: Note): boolean => n.id === ref.id);
      if (!found) {
        return '· 已删除';
      }
      return found.version === ref.version ? '· ' + found.text : '· 已更新';
    }).join('\n\n');
  }
}

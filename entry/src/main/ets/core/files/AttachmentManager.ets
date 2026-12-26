import { FileMeta, FileCard, FileRef, FileResult, fileIssue, fileName, fileKind, MAX_FILES } from './FileTypes';
import { fromSelection, PhotoGrant } from './FilePicker';

// The import queue owns picker grants. Only a validated FileRef can enter the encrypted journal.
class PendingImport {
  thread: string;
  card: FileCard;
  uri: string;
  photo: boolean;
  position: number;
  attempt: number = 0;
  ready?: FileResult;
  grant?: PhotoGrant;

  release(): void {
    this.grant?.cancel();
    this.grant = undefined;
    this.uri = '';
    this.ready = undefined;
  }

  constructor(thread: string, position: number, uri: string, photo: boolean, data?: PhotoGrant) {
    this.thread = thread;
    this.position = position;
    this.uri = uri;
    this.photo = photo;
    this.grant = data;
    const meta = new FileMeta();
    meta.name = data?.name ?? (photo ? '相册图片' : fileName(uri) || '文件');
    meta.kind = photo ? 'image' : fileKind(meta.name);
    this.card = new FileCard(meta, new FileRef(meta.id));
    this.card.status = 'importing';
  }
}

export type ImportHandler = (file: FileResult, live: () => boolean, position: () => number,
  notify: (status: string) => void) => Promise<void>;

export class AttachmentManager {
  private pending: PendingImport[] = [];
  private queue: Promise<void> = Promise.resolve();
  changed: (thread: string) => void = () => {};

  private entries(thread: string): PendingImport[] {
    return this.pending.filter((p: PendingImport): boolean => p.thread === thread);
  }

  cards(thread: string, ready: FileCard[]): FileCard[] {
    const cards = ready.slice();
    for (const p of this.entries(thread)) {
      // Return an immutable UI snapshot. No URI, input buffer or capability escapes the queue.
      const c = new FileCard(p.card.meta, p.card.ref);
      c.status = p.card.status;
      c.error = p.card.error;
      cards.splice(Math.min(p.position, cards.length), 0, c);
    }
    return cards;
  }

  blocked(thread: string): boolean {
    return this.pending.some((p: PendingImport): boolean => p.thread === thread);
  }

  busy(thread: string): boolean {
    return this.entries(thread).some((p: PendingImport): boolean => ['importing', 'inspecting'].includes(p.card.status));
  }

  remove(thread: string, id: string, position: number): boolean {
    const p = this.entries(thread).find((v: PendingImport): boolean => v.card.ref.id === id);
    if (p) {
      p.attempt++;
      p.release();
      this.pending.splice(this.pending.indexOf(p), 1);
    }
    this.entries(thread).forEach((v: PendingImport) => { if (v.position > position) { v.position--; } });
    if (p) { this.changed(thread); }
    return !!p;
  }

  clear(thread?: string): void {
    this.pending = this.pending.filter((p: PendingImport): boolean => {
      if (thread !== undefined && p.thread !== thread) { return true; }
      p.attempt++;
      p.release();
      return false;
    });
  }

  lock(): void {
    for (const p of this.pending) {
      p.attempt++;
      p.release();
      p.card.status = 'failed';
      p.card.error = '已锁屏，请重新选择文件。';
      this.changed(p.thread);
    }
  }

  async add(thread: string, count: number, uris: string[], album: boolean, handle: ImportHandler,
    data?: PhotoGrant): Promise<void> {
    const size = data ? 1 : uris.length;
    if (count + size > MAX_FILES) { throw new Error('每条消息最多添加 10 个附件。'); }
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < size; i++) {
      const work = new PendingImport(thread, count + i, uris[i] ?? '', album, data);
      this.pending.push(work);
      tasks.push(this.schedule(work, handle));
    }
    this.changed(thread);
    await Promise.all(tasks);
  }

  async retry(thread: string, id: string, handle: ImportHandler, replacement: string = '', album: boolean = false): Promise<void> {
    const p = this.entries(thread).find((v: PendingImport): boolean => v.card.ref.id === id);
    if (!p || (p.card.status !== 'failed' && p.card.status !== 'password')) { return; }
    if (replacement) { p.uri = replacement; p.photo = album; p.ready = undefined; }
    if (!p.uri && !p.ready) { throw new Error('需要重新选择这个文件。'); }
    p.card.status = 'importing';
    p.card.error = '';
    this.changed(thread);
    await this.schedule(p, handle);
  }

  private schedule(p: PendingImport, handle: ImportHandler): Promise<void> {
    const ticket = ++p.attempt;
    const live = (): boolean => ticket === p.attempt && this.pending.includes(p);
    this.queue = this.queue.then(async () => {
      if (!live()) { return; }
      try {
        const grant = p.grant;
        p.grant = undefined;
        const file = p.ready ?? (grant ? await grant.take(live) : await fromSelection(p.uri, p.photo, live));
        if (grant && live()) { p.ready = file; }
        if (!live()) { return; }
        p.card.meta.name = file.meta.name;
        p.card.meta.kind = file.meta.kind;
        const notify = (status: string): void => {
          if (live()) { p.card.status = status; this.changed(p.thread); }
        };
        notify('inspecting');
        // A user can remove a preceding item while this image decodes or its blocks are written.
        const position = (): number => p.position -
          this.entries(p.thread).filter((v: PendingImport): boolean => v.position < p.position).length;
        await handle(file, live, position, notify);
        if (!live()) { return; }
        this.pending.splice(this.pending.indexOf(p), 1);
        p.release();
      } catch (err) {
        if (!live()) { return; }
        const locked = (err as Error).message === 'PDF_PASSWORD';
        p.card.status = locked ? 'password' : 'failed';
        p.card.error = locked ? '需要密码，点此解锁。' : fileIssue(err as Error, '本机读取失败，请重试或重选。');
      }
      this.changed(p.thread);
    });
    return this.queue;
  }
}

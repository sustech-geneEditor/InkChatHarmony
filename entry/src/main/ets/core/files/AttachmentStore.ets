import { MemoryDatabase } from '../MemoryDatabase';
import { TEMPORARY_ID } from '../tasks/TaskTypes';
import { FileMeta, FileCard, FileRef, FileResult, FilePage, checkFiles, cloneRefs, FILE_BLOCK, MESSAGE_LIMIT, validateFile } from './FileTypes';

export function yieldFileWork(): Promise<void> {
  return new Promise<void>((resolve: () => void) => { setTimeout(resolve, 0); });
}

export function sameRefs(a: FileRef[], b: FileRef[]): boolean {
  return a.length === b.length && a.every((r: FileRef, i: number): boolean =>
    r.id === b[i].id && !!r.detail === !!b[i].detail && !!r.ocr === !!b[i].ocr &&
    (r.focus || 0) === (b[i].focus || 0) && !!r.pagesOnly === !!b[i].pagesOnly);
}

// Storage ownership is checked independently of the runner's per-turn capability list.
export class AttachmentStore {
  private db: MemoryDatabase;
  private temporary: Map<string, FileResult> = new Map<string, FileResult>();
  private privatePositions: Map<string, number> = new Map<string, number>();
  private privateDraft: FileRef[] = [];
  private privateSent: Set<string> = new Set<string>();
  private privateQueue: Map<string, FileRef[]> = new Map<string, FileRef[]>();

  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  clearTemporary(): void {
    this.temporary.clear();
    this.privatePositions.clear();
    this.privateDraft = [];
    this.privateSent.clear();
    this.privateQueue.clear();
  }

  owned(thread: string): string[] {
    return thread === TEMPORARY_ID ? Array.from(this.temporary.keys()) :
      this.db.rows('SELECT id FROM attachments WHERE space=? AND thread=?', [this.db.space, thread])
        .map((row: string[]): string => row[0]);
  }

  refs(thread: string, owner: string = 'draft'): FileRef[] {
    if (thread === TEMPORARY_ID) {
      if (owner === 'draft') { return cloneRefs(this.privateDraft); }
      return cloneRefs(this.privateQueue.get(owner) ?? []);
    }
    return this.db.rows('SELECT id,detail,ocr,focus,pages_only FROM attachment_refs WHERE space=? AND thread=? AND owner=? ORDER BY seq',
      [this.db.space, thread, owner]).map((r: string[]): FileRef => {
        const ref = new FileRef(r[0], r[1] === '1', r[2] === '1');
        ref.focus = Number(r[3]) || 0;
        ref.pagesOnly = r[4] === '1';
        return ref;
      });
  }

  meta(thread: string, id: string): FileMeta {
    let meta: FileMeta | undefined = undefined;
    if (thread === TEMPORARY_ID) {
      meta = this.temporary.get(id)?.meta;
    } else {
      const json = this.db.first('SELECT meta FROM attachments WHERE space=? AND thread=? AND id=?', [this.db.space, thread, id]);
      if (json) { meta = JSON.parse(json) as FileMeta; }
    }
    if (!meta || meta.id !== id) { throw new Error('附件已不可用，请重新选择。'); }
    validateFile(meta);
    return meta;
  }

  position(thread: string, id: string): number {
    this.meta(thread, id);
    if (thread === TEMPORARY_ID) { return this.privatePositions.get(id) ?? 0; }
    return Number(this.db.first('SELECT position FROM file_positions WHERE id=?', [id])) || 0;
  }

  rememberPosition(thread: string, id: string, value: number): void {
    const meta = this.meta(thread, id);
    if (!Number.isSafeInteger(value) || value < 1 || value > (meta.kind === 'pdf' ? meta.pages : meta.lines)) { return; }
    if (thread === TEMPORARY_ID) { this.privatePositions.set(id, value); }
    else { this.db.run('INSERT OR REPLACE INTO file_positions VALUES(?,?)', [id, value]); }
  }

  thumbnail(thread: string, id: string): string {
    if (thread === TEMPORARY_ID) { return this.temporary.get(id)?.thumbnail ?? ''; }
    return this.db.first('SELECT thumb FROM attachments WHERE space=? AND thread=? AND id=?', [this.db.space, thread, id]);
  }

  cards(thread: string, refs: FileRef[]): FileCard[] {
    return refs.map((r: FileRef): FileCard => new FileCard(this.meta(thread, r.id), r));
  }

  validate(thread: string, refs: FileRef[]): void {
    checkFiles(refs.map((r: FileRef): FileMeta => {
      const meta = this.meta(thread, r.id);
      if (r.focus && (!Number.isSafeInteger(r.focus) || r.focus < 0 || r.focus > (meta.kind === 'pdf' ? meta.pages : meta.lines))) {
        throw new Error('指定位置超出文件范围。');
      }
      return meta;
    }));
  }

  // Read one small block per query. ArkData cannot safely expose a whole PDF in a cursor row.
  async bytes(thread: string, id: string, live: () => boolean): Promise<Uint8Array> {
    const meta = this.meta(thread, id);
    const space = this.db.space;
    if (!live()) { throw new Error('已取消读取。'); }
    const tmp = this.temporary.get(id);
    if (thread === TEMPORARY_ID && tmp) { return tmp.bytes.slice(); }
    const data = new Uint8Array(meta.size);
    for (let i = 0; i * FILE_BLOCK < data.length; i++) {
      if (i && i % 8 === 0) { await yieldFileWork(); }
      if (!live() || space !== this.db.space) { throw new Error('已取消读取。'); }
      const chunk = this.db.blob('SELECT b.bytes FROM attachment_chunks b JOIN attachments a ON a.id=b.id ' +
        'WHERE a.space=? AND a.thread=? AND b.id=? AND b.seq=?', [space, thread, id, i]);
      if (chunk.length !== Math.min(FILE_BLOCK, data.length - i * FILE_BLOCK)) {
        throw new Error('附件数据不完整，请重新选择。');
      }
      data.set(chunk, i * FILE_BLOCK);
    }
    return data;
  }

  page(thread: string, id: string, page: number): FilePage | undefined {
    if (thread === TEMPORARY_ID) { return this.temporary.get(id)?.pages[page - 1]; }
    const row = this.db.rows('SELECT p.first_line,p.last_line,p.source,p.body FROM attachment_pages p ' +
      'JOIN attachments a ON a.id=p.id WHERE a.space=? AND a.thread=? AND p.id=? AND p.page=?',
      [this.db.space, thread, id, page])[0];
    if (!row) { return undefined; }
    const result = new FilePage();
    result.page = page;
    result.first = Number(row[0]);
    result.last = Number(row[1]);
    result.source = row[2];
    result.text = row[3];
    return result;
  }

  pages(thread: string, id: string, pages: FilePage[]): void {
    const meta = this.meta(thread, id);
    if (pages.some((p: FilePage): boolean => p.page < 1 || p.page > meta.pages || !Number.isInteger(p.page))) {
      throw new Error('附件页码无效。');
    }
    const tmp = this.temporary.get(id);
    if (thread === TEMPORARY_ID && tmp) {
      pages.forEach((p: FilePage) => { tmp.pages[p.page - 1] = p; });
      return;
    }
    this.db.write(() => pages.forEach((p: FilePage) => this.writePage(id, p)));
  }

  private writePage(id: string, p: FilePage): void {
    this.db.run('INSERT OR REPLACE INTO attachment_pages VALUES(?,?,?,?,?,?)',
      [id, p.page, p.first, p.last, p.source, p.text]);
  }

  private writeRefs(thread: string, owner: string, refs: FileRef[]): void {
    this.db.run('DELETE FROM attachment_refs WHERE space=? AND thread=? AND owner=?', [this.db.space, thread, owner]);
    refs.forEach((r: FileRef, index: number) => {
      this.db.run('INSERT INTO attachment_refs VALUES(?,?,?,?,?,?,?,?,?)',
        [this.db.space, thread, owner, index, r.id, r.detail ? 1 : 0, r.ocr ? 1 : 0, r.focus || 0, r.pagesOnly ? 1 : 0]);
    });
  }

  private collect(thread: string, prior: FileRef[]): void {
    if (thread === TEMPORARY_ID) {
      const keep = new Set<string>(this.privateSent);
      this.privateDraft.forEach((r: FileRef) => { keep.add(r.id); });
      this.privateQueue.forEach((refs: FileRef[]) => refs.forEach((r: FileRef) => { keep.add(r.id); }));
      prior.forEach((r: FileRef) => { if (!keep.has(r.id)) { this.temporary.delete(r.id); this.privatePositions.delete(r.id); } });
      return;
    }
    prior.forEach((r: FileRef) => {
      const where = ' WHERE id=? AND NOT EXISTS (SELECT 1 FROM attachment_refs WHERE id=?)' +
        ' AND EXISTS (SELECT 1 FROM attachments WHERE id=? AND space=? AND thread=?)';
      const args: string[] = [r.id, r.id, r.id, this.db.space, thread];
      this.db.run('DELETE FROM attachment_chunks' + where, args);
      this.db.run('DELETE FROM attachment_pages' + where, args);
      this.db.run('DELETE FROM file_positions' + where, args);
      this.db.run('DELETE FROM attachments' + where, args);
    });
  }

  async add(thread: string, file: FileResult, live: () => boolean, position?: () => number): Promise<FileRef[]> {
    const space = this.db.space;
    const meta = file.meta;
    const id = meta.id;
    const before = this.refs(thread);
    const updated = (current: FileRef[]): FileRef[] => {
      checkFiles(current.map((r: FileRef): FileMeta => this.meta(thread, r.id)).concat([meta]));
      const refs = current.slice();
      const at = position ? Math.min(Math.max(0, position()), current.length) : current.length;
      refs.splice(at, 0, new FileRef(id));
      return refs;
    };
    const check = (): void => {
      if (this.db.space !== space || !live() || (!position && !sameRefs(this.refs(thread), before))) {
        throw new Error('对话或草稿已变化，本次未添加附件。');
      }
    };
    check();
    if (file.bytes.length !== meta.size) { throw new Error('附件数据不完整。'); }
    let refs = updated(before);
    if (thread === TEMPORARY_ID) {
      let used = meta.size;
      this.temporary.forEach((f: FileResult) => { used += f.meta.size; });
      if (used > MESSAGE_LIMIT * 1.5) { throw new Error('临时聊天附件占用过多，请另开一次临时聊天。'); }
      if (this.temporary.has(id)) { throw new Error('附件重复。'); }
      this.temporary.set(id, file);
      this.privateDraft = refs;
      return cloneRefs(refs);
    }
    if (this.db.first('SELECT 1 FROM attachments WHERE id=?', [id])) { throw new Error('附件重复。'); }
    // Stage blocks under an unpublished UUID. No long transaction spans a yield.
    try {
      for (let start = 0; start < file.bytes.length; start += FILE_BLOCK * 8) {
        this.db.write(() => {
          for (let pos = start; pos < Math.min(start + FILE_BLOCK * 8, file.bytes.length); pos += FILE_BLOCK) {
            this.db.run('INSERT INTO attachment_chunks VALUES(?,?,?)', [id, pos / FILE_BLOCK, file.bytes.slice(pos, pos + FILE_BLOCK)]);
          }
        });
        if (start + FILE_BLOCK * 8 < file.bytes.length) { await yieldFileWork(); check(); }
      }
      for (let i = 0; i < file.pages.length; i += 40) {
        this.db.write(() => file.pages.slice(i, i + 40).forEach((p: FilePage) => this.writePage(id, p)));
        if (i + 40 < file.pages.length) { await yieldFileWork(); check(); }
      }
      check();
      // Rebase on the live draft at publication. Do not restore removed files or stale quality flags.
      if (position) { refs = updated(this.refs(thread)); }
      this.db.write(() => {
        this.db.run('INSERT INTO attachments VALUES(?,?,?,?,?)', [id, space, thread, JSON.stringify(meta), file.thumbnail]);
        this.writeRefs(thread, 'draft', refs);
      });
      return refs;
    } catch (error) {
      this.db.run('DELETE FROM attachment_chunks WHERE id=? AND NOT EXISTS (SELECT 1 FROM attachments WHERE id=?)', [id, id]);
      this.db.run('DELETE FROM attachment_pages WHERE id=? AND NOT EXISTS (SELECT 1 FROM attachments WHERE id=?)', [id, id]);
      throw error as Error;
    }
  }

  draft(thread: string, refs: FileRef[]): void {
    this.validate(thread, refs);
    const previous = this.refs(thread);
    if (thread === TEMPORARY_ID) {
      this.privateDraft = cloneRefs(refs);
      this.collect(thread, previous);
      return;
    }
    this.db.write(() => {
      this.writeRefs(thread, 'draft', refs);
      this.collect(thread, previous);
    });
  }

  // Called inside TaskJournal transactions for ordinary threads.
  enqueue(thread: string, queue: string, refs: FileRef[], blank: boolean): void {
    const from = blank ? '' : thread;
    this.validate(from, refs);
    if (!sameRefs(this.refs(from), refs)) { throw new Error('草稿已发生变化。'); }
    if (thread === TEMPORARY_ID) {
      this.privateQueue.set(queue, cloneRefs(refs));
      this.privateDraft = [];
      return;
    }
    if (blank) {
      refs.forEach((r: FileRef) => {
        this.db.run('UPDATE attachments SET thread=? WHERE id=? AND space=? AND thread=?', [thread, r.id, this.db.space, '']);
      });
    }
    this.writeRefs(thread, queue, refs);
    this.writeRefs(from, 'draft', []);
  }

  begin(thread: string, queue: string, refs: FileRef[], question: number): void {
    this.validate(thread, refs);
    if (!sameRefs(this.refs(thread, queue), refs)) { throw new Error('队列附件不完整。'); }
    if (thread === TEMPORARY_ID) {
      refs.forEach((r: FileRef) => { this.privateSent.add(r.id); });
      this.privateQueue.delete(queue);
      return;
    }
    this.db.run('UPDATE attachment_refs SET owner=? WHERE space=? AND thread=? AND owner=?',
      ['turn:' + question, this.db.space, thread, queue]);
  }

  withdraw(thread: string, queue: string): void {
    const refs = this.refs(thread, queue);
    if (thread === TEMPORARY_ID) {
      this.privateQueue.delete(queue);
    } else {
      this.writeRefs(thread, queue, []);
    }
    this.collect(thread, refs);
  }
}

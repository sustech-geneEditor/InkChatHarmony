import { AttachmentStore, yieldFileWork } from './AttachmentStore';
import { FileResult, FileMeta, FilePage, validateFile } from './FileTypes';
import { fileSecret } from './FileText';
import { PictureData, PdfData } from './MediaCodec';
import { clearScratch, scratchPdf, removeScratch } from './FilePicker';
import { inspectOffice, FileWorkers } from './Workers';

export class DocumentReader {
  store: AttachmentStore;
  workers: FileWorkers = new FileWorkers();
  private dir: string;
  private passwords: Map<string, string> = new Map<string, string>();
  private protectedPages: Map<string, FilePage> = new Map<string, FilePage>();

  constructor(store: AttachmentStore, dir: string) {
    this.store = store;
    this.dir = dir;
    clearScratch(dir);
  }

  lock(): void {
    this.passwords.clear();
    this.protectedPages.clear();
  }

  forget(id: string): void {
    this.passwords.delete(id);
    this.protectedPages.forEach((p: FilePage, key: string) => {
      if (key.startsWith(id + '/')) { this.protectedPages.delete(key); }
    });
  }

  hasPassword(id: string): boolean {
    return this.passwords.has(id);
  }

  locked(meta: FileMeta): boolean {
    return meta.protectedPdf && !this.passwords.has(meta.id);
  }

  async inspect(file: FileResult, password: string = ''): Promise<void> {
    const meta = file.meta;
    validateFile(meta);
    if (file.bytes.length !== meta.size || fileSecret(meta.name)) { throw new Error('文件名称或长度无效。'); }
    if (meta.kind === 'image') {
      const picture = await this.workers.photo(file.bytes, 'thumb');
      meta.width = picture.width;
      meta.height = picture.height;
      file.thumbnail = picture.images[0] ?? '';
      if (picture.previewFailed) { meta.previewIssue = '缩略图失败，点此预览'; }
    } else if (meta.kind === 'pdf') {
      const path = await scratchPdf(this.dir, file.bytes);
      try {
        const pdf = await this.workers.pdf(path, password, 1, 1, 'inspect');
        meta.pages = pdf.count;
        meta.encrypted = !!pdf.encrypted;
        if (pdf.outline?.length) { meta.outline = pdf.outline; }
        meta.protectedPdf = !!password;
        if (password) { this.passwords.set(meta.id, password); }
      } finally {
        await removeScratch(path);
      }
    } else if (['word', 'slides', 'sheet'].includes(meta.kind) || /\.ipynb$/i.test(meta.name)) {
      await inspectOffice(file);
    } else {
      const text = await this.workers.text(file.bytes);
      meta.lines = text.lines;
      meta.encoding = text.encoding;
      meta.pages = text.pages.length;
      file.pages = text.pages;
    }
  }

  async unlock(thread: string, meta: FileMeta, password: string, live: () => boolean): Promise<void> {
    if (meta.kind !== 'pdf' || !meta.protectedPdf || !password) { throw new Error('请输入 PDF 密码。'); }
    const bytes = await this.store.bytes(thread, meta.id, live);
    const path = await scratchPdf(this.dir, bytes);
    try {
      const doc = await this.workers.pdf(path, password, 1, 1, 'inspect');
      if (doc.count !== meta.pages || !live()) { throw new Error('文档已变化。'); }
      this.passwords.set(meta.id, password);
    } finally {
      await removeScratch(path);
    }
  }

  async picture(thread: string, meta: FileMeta, mode: string, area: string, live: () => boolean): Promise<PictureData> {
    if (meta.kind !== 'image') { throw new Error('附件并非图片。'); }
    const bytes = await this.store.bytes(thread, meta.id, live);
    const result = await this.workers.photo(bytes, mode, area);
    if (!live()) { throw new Error('已取消读取。'); }
    return result;
  }

  private async openPdf(thread: string, meta: FileMeta, live: () => boolean): Promise<string> {
    if (meta.kind !== 'pdf' || this.locked(meta)) { throw new Error('请先打开附件并输入 PDF 密码。'); }
    return scratchPdf(this.dir, await this.store.bytes(thread, meta.id, live));
  }

  private async pdf(path: string, meta: FileMeta, first: number, count: number, mode: string,
    live: () => boolean): Promise<PdfData> {
    if (!live() || this.locked(meta)) { throw new Error('已取消读取或文档已锁定。'); }
    const result = await this.workers.pdf(path, this.passwords.get(meta.id) ?? '', first, count, mode);
    if (!live() || this.locked(meta) || result.count !== meta.pages) { throw new Error('文档已变化或操作已取消。'); }
    return result;
  }

  async render(thread: string, meta: FileMeta, page: number, detail: boolean, live: () => boolean): Promise<string> {
    const path = await this.openPdf(thread, meta, live);
    try {
      const result = await this.pdf(path, meta, page, 1, detail ? 'detail' : 'picture', live);
      return result.picture;
    } finally {
      await removeScratch(path);
    }
  }

  cached(thread: string, meta: FileMeta, page: number): FilePage | undefined {
    if (meta.protectedPdf) {
      return this.locked(meta) ? undefined : this.protectedPages.get(meta.id + '/' + page);
    }
    return this.store.page(thread, meta.id, page);
  }

  private savePages(thread: string, meta: FileMeta, pages: FilePage[]): void {
    if (meta.protectedPdf) {
      pages.forEach((p: FilePage) => {
        if (this.protectedPages.size >= 128) {
          this.protectedPages.delete(Array.from(this.protectedPages.keys())[0]);
        }
        this.protectedPages.set(meta.id + '/' + p.page, p);
      });
    } else {
      this.store.pages(thread, meta.id, pages);
    }
  }

  // Reuse a single short-lived PDF copy for a scan, and yield between bounded batches.
  async scan(thread: string, meta: FileMeta, first: number, last: number, ocr: boolean, live: () => boolean,
    visit: (page: FilePage) => boolean): Promise<void> {
    if (first < 1 || last < first || last > meta.pages || !Number.isInteger(first) || !Number.isInteger(last)) {
      throw new Error('页码超出附件范围。');
    }
    let path = '';
    try {
      let i = first;
      while (i <= last) {
        if (!live()) { throw new Error('已取消读取。'); }
        const cache = this.cached(thread, meta, i);
        if (cache && cache.source !== 'failed' && (!ocr || cache.source !== 'scan')) {
          if (!visit(cache)) { return; }
          i++;
          if (i % 24 === 0) { await yieldFileWork(); }
          continue;
        }
        if (meta.kind !== 'pdf') { throw new Error('附件索引缺失，请重新添加文件。'); }
        if (!path) { path = await this.openPdf(thread, meta, live); }
        let n = 1;
        const limit = Math.min(last - i + 1, ocr ? 3 : 24);
        // A nearby index read must never replace text that has already been recognized.
        while (n < limit) {
          const next = this.cached(thread, meta, i + n);
          if (next && next.source !== 'failed' && (!ocr || next.source !== 'scan')) { break; }
          n++;
        }
        const result = await this.pdf(path, meta, i, n, ocr ? 'text' : 'index', live);
        if (result.pages.length !== n) { throw new Error('部分文档页面无法读取。'); }
        this.savePages(thread, meta, result.pages);
        for (const p of result.pages) {
          if (!visit(p)) { return; }
        }
        i += n;
      }
    } finally {
      if (path) { await removeScratch(path); }
    }
  }

  async page(thread: string, meta: FileMeta, number: number, live: () => boolean): Promise<FilePage> {
    let result = new FilePage();
    await this.scan(thread, meta, number, number, true, live, (p: FilePage): boolean => {
      result = p;
      return false;
    });
    return result;
  }
}

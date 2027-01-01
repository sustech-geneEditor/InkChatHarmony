import { FileMeta, FilePage, SheetInfo, TEXT_BLOCK } from './FileTypes';
import { OfficePackage, partAttribute, partEvents, relationships } from './OfficePackage';
import { fileSecret } from './FileText';

const BAD_TABLE: string = '无法读取工作表，请检查行列、单元格和文件格式。';
const ROW_LIMIT: number = 1048576;
const COL_LIMIT: number = 16384;
const DATA_LIMIT: number = 16 * 1024 * 1024;

export function columnName(n: number): string {
  let name = '';
  while (n > 0) {
    n--;
    name = String.fromCharCode(65 + n % 26) + name;
    n = Math.floor(n / 26);
  }
  return name;
}

export class CellAddress {
  row: number = 0;
  col: number = 0;
}

export function cellAddress(value: string): CellAddress | undefined {
  const parts = /^([a-zA-Z]{1,3})([1-9]\d{0,6})$/.exec(value);
  if (!parts) { return undefined; }
  const result = new CellAddress();
  result.row = Number(parts[2]);
  for (let i = 0; i < parts[1].length; i++) { result.col = result.col * 26 + parts[1].toUpperCase().charCodeAt(i) - 64; }
  return result.row <= ROW_LIMIT && result.col <= COL_LIMIT ? result : undefined;
}

export function sheetFor(meta: FileMeta, line: number): SheetInfo | undefined {
  return meta.sheets?.find((s: SheetInfo): boolean => line >= s.first && line <= s.last);
}

export function sheetLabel(s: SheetInfo): string {
  return s.name + (s.rows ? ' · A1:' + columnName(s.columns) + s.rows : ' · 空表');
}

export function cellValue(value: string, numeric: boolean): string {
  if (numeric && /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(value.trim()) && Number.isFinite(Number(value))) {
    return value.trim();
  }
  return JSON.stringify(value);
}

// Sparse tab-delimited rows. Text and formulas are JSON strings, never executable expressions.
class SheetWriter {
  pages: FilePage[] = [];
  sheets: SheetInfo[] = [];
  lines: number = 0;
  private total: number = 0;
  private row: number = 0;
  private current: SheetInfo = new SheetInfo();
  private block: FilePage = new FilePage();

  begin(name: string): void {
    if (!name || name.length > 128 || fileSecret(name) || this.sheets.length >= 128 ||
      this.sheets.some((s: SheetInfo): boolean => s.name === name)) { throw new Error(BAD_TABLE); }
    this.current = new SheetInfo();
    this.current.name = name;
    this.current.first = this.lines + 1;
    this.current.start = this.pages.length + 1;
    this.row = 0;
    this.sheets.push(this.current);
  }

  private flush(): void {
    if (!this.block.text) { return; }
    this.block.page = this.pages.length + 1;
    this.block.source = 'cells';
    this.block.last = this.lines;
    this.pages.push(this.block);
    this.block = new FilePage();
  }

  add(row: number, width: number, data: string[]): void {
    if (!Number.isSafeInteger(row) || row <= this.row || row > ROW_LIMIT || width > COL_LIMIT) { throw new Error(BAD_TABLE); }
    this.row = row;
    if (!data.length) { return; }
    const text = row + '\t' + data.join('\t');
    this.total += text.length;
    if (this.total > DATA_LIMIT || text.length > 96000 || this.lines >= 300000) {
      throw new Error('表格内容过大，请按工作表或行拆分。');
    }
    if (fileSecret(text)) { throw new Error('表格中可能包含凭据，请先移除敏感信息。'); }
    if (this.block.text.length + text.length >= TEXT_BLOCK) { this.flush(); }
    if (!this.block.text) { this.block.first = this.lines + 1; }
    this.block.text += (this.block.text ? '\n' : '') + text;
    this.lines++;
    this.current.rows = row;
    this.current.columns = Math.max(this.current.columns, width);
  }

  finish(): void {
    if (this.current.first > this.lines) {
      this.block.first = ++this.lines;
      this.block.text = '0\t（空表）';
    }
    this.flush();
    this.current.end = this.pages.length;
    this.current.last = this.lines;
  }

  result(meta: FileMeta): FilePage[] {
    if (!this.sheets.length) { throw new Error(BAD_TABLE); }
    meta.sheets = this.sheets;
    meta.pages = this.pages.length;
    meta.lines = this.lines;
    return this.pages;
  }
}

export function delimitedTable(text: string, meta: FileMeta, separator: string): FilePage[] {
  const writer = new SheetWriter();
  writer.begin('Sheet1');
  let row = 1;
  let col = 1;
  let field = '';
  let quoted = false;
  let closed = false;
  let cells: string[] = [];
  for (let i = 0; i <= text.length; i++) {
    const ch = i === text.length ? '\n' : text[i];
    if (quoted) {
      if (ch !== '"') { field += ch; }
      else if (text[i + 1] === '"') { field += '"'; i++; }
      else { quoted = false; closed = true; }
    } else if (ch === separator || ch === '\n') {
      if (field.length > 0) {
        cells.push(columnName(col) + row + '=' + cellValue(field, !/^0\d/.test(field.trim())));
      }
      field = '';
      closed = false;
      if (ch === '\n') {
        writer.add(row++, col, cells);
        cells = [];
        col = 1;
      } else if (++col > COL_LIMIT) { throw new Error(BAD_TABLE); }
    } else if (ch === '"' && !field && !closed) { quoted = true; }
    else if (closed) { throw new Error(BAD_TABLE); }
    else { field += ch; }
  }
  if (quoted) { throw new Error('表格中存在未闭合的引号。'); }
  writer.finish();
  return writer.result(meta);
}

function sharedValues(source: string): string[] {
  const values: string[] = [];
  let current = '';
  let inside = false;
  partEvents(source, (tag: string, a: string, end: boolean, text: string) => {
    if (tag === 't') { inside = !end; }
    if (!tag && inside) { current += text; }
    if (tag === 'si' && end) {
      if (values.length > 300000) { throw new Error(BAD_TABLE); }
      values.push(current);
      current = '';
    }
  });
  return values;
}

function sheetRows(source: string, shared: string[], writer: SheetWriter, dates: Set<number>, epoch: boolean): void {
  let styled = false;
  let row = 0;
  let col = 0;
  let type = '';
  let data: string[] = [];
  let value = '';
  let formula = '';
  let capture = '';
  let cell = false;
  let derived = false;
  partEvents(source, (tag: string, attrs: string, end: boolean, text: string) => {
    if (tag === 'row') {
      if (end) { writer.add(row, col, data); }
      else { row = Number(partAttribute(attrs, 'r') || row + 1); col = 0; data = []; }
    } else if (tag === 'c' && !end) {
      cell = true;
      const ref = partAttribute(attrs, 'r');
      if (ref) {
        const addr = cellAddress(ref);
        if (!addr || addr.row !== row || addr.col <= col) { throw new Error(BAD_TABLE); }
        col = addr.col;
      } else { col++; }
      type = partAttribute(attrs, 't');
      styled = dates.has(Number(partAttribute(attrs, 's') || 0));
      value = '';
      formula = '';
      derived = false;
    } else if (cell && (tag === 'v' || tag === 't' || tag === 'f')) {
      if (tag === 'f') { derived = true; }
      capture = end ? '' : tag;
    } else if (!tag && capture) {
      if (capture === 'f') { formula += text; }
      else { value += text; }
    } else if (tag === 'c' && end) {
      cell = false;
      if (!value && !derived) { return; }
      if (type === 's') {
        if (!/^\d+$/.test(value) || Number(value) >= shared.length) { throw new Error(BAD_TABLE); }
        value = shared[Number(value)];
      }
      let display = type === 'e' ? '错误值' + JSON.stringify(value) : type === 'b' ? (value === '1' ? 'true' : 'false') : cellValue(value, type === '' || type === 'n');
      if (styled && (!type || type === 'n') && value && Number(value) >= 0 && Number(value) < 2900000) {
        const n = Number(value);
        if (epoch || Math.floor(n) !== 60) {
          const stamp = new Date(Math.round((n - (epoch ? 24107 : (n < 60 ? 25568 : 25569))) * 86400000));
          display = JSON.stringify(stamp.toISOString().slice(0, Number.isInteger(n) ? 10 : 19));
        }
      }
      const computed = derived ? '|公式=' + JSON.stringify(formula || '共享公式') : '';
      data.push(columnName(col) + row + '=' + (derived && !value ? '缺少缓存' : display) + computed);
      capture = '';
    }
  });
}

export async function excelTable(pkg: OfficePackage, meta: FileMeta): Promise<FilePage[]> {
  const path = 'xl/workbook.xml';
  const links = await relationships(pkg, path);
  const shared = sharedValues(await pkg.xml('xl/sharedStrings.xml', true));
  const files: string[] = [];
  const names: string[] = [];
  let epoch = false;
  const dates = new Set<number>();
  const formats = new Set<number>([14,15,16,17,22,27,28,29,30,31,34,35,36,50,51,52,53,54,55,56,57,58]);
  let inside = false;
  let style = 0;
  const xml = await pkg.xml('xl/styles.xml', true);
  if (xml) {
    partEvents(xml, (tag: string, attrs: string, end: boolean) => {
      if (tag === 'cellXfs') { inside = !end; }
      if (tag === 'numFmt' && !end && /y{2}|d{1,4}[-/]|m+[-/]d/i.test(partAttribute(attrs, 'formatCode').replace(/"[^"]*"|\\./g, ''))) {
        formats.add(Number(partAttribute(attrs, 'numFmtId')));
      }
      if (tag === 'xf' && inside && !end) {
        if (formats.has(Number(partAttribute(attrs, 'numFmtId')))) { dates.add(style); }
        style++;
      }
    });
  }
  partEvents(await pkg.xml(path), (tag: string, attrs: string, end: boolean) => {
    if (tag === 'workbookPr' && !end) { epoch = /^(1|true)$/.test(partAttribute(attrs, 'date1904')); }
    if (tag !== 'sheet' || end) { return; }
    const part = links.get(partAttribute(attrs, 'id'));
    if (!part || !/^xl\/worksheets\/[^/]+\.xml$/.test(part)) { throw new Error(BAD_TABLE); }
    names.push(partAttribute(attrs, 'name'));
    files.push(part);
  });
  const writer = new SheetWriter();
  for (let i = 0; i < files.length; i++) {
    writer.begin(names[i]);
    sheetRows(await pkg.xml(files[i]), shared, writer, dates, epoch);
    writer.finish();
  }
  meta.warning = '读取已保存的值，公式不重算。日期可能为序列号，图表未解析。';
  return writer.result(meta);
}

import { FileMeta, FilePage, SheetInfo } from './FileTypes';
import { decodeFile, fileSecret, textPages } from './FileText';
import { OfficePackage, partAttribute, partEvents, relationships } from './OfficePackage';
import { delimitedTable, excelTable } from './OfficeTable';

export class OfficeContent {
  pages: FilePage[] = [];
  sheets?: SheetInfo[];
  lines: number = 0;
  warning: string = '';
  encoding: string = '';
  issue: string = '';
}

interface NotebookOutput {
  text?: string | string[];
  data?: Record<string, string | string[]>;
}
interface NotebookCell {
  source?: string | string[];
  cell_type?: string;
  outputs?: NotebookOutput[];
}
interface Notebook {
  cells: NotebookCell[];
}

function cellText(value?: string | string[]): string {
  if (typeof value === 'string') { return value; }
  return Array.isArray(value) ? value.filter((s: string): boolean => typeof s === 'string').join('') : '';
}

function notebookText(text: string): string {
  const book = JSON.parse(text) as Notebook;
  if (!Array.isArray(book.cells) || !book.cells.length) { throw new Error('Notebook 没有可读单元格。'); }
  return book.cells.map((cell: NotebookCell, n: number): string => {
    const output = (cell.outputs ?? []).map((o: NotebookOutput): string => cellText(o.text ?? o.data?.['text/plain'])).join('\n');
    return '〔单元 ' + (n + 1) + ' · ' + (cell.cell_type ?? 'text') + '〕\n' +
      cellText(cell.source) + (output ? '\n〔已有输出〕\n' + output : '');
  }).join('\n\n');
}

// Each document line represents a stable paragraph/table row or a complete slide.
function paragraphs(source: string, word: boolean): string[] {
  const lines: string[] = [];
  let value = '';
  let capture = false;
  let heading = '';
  let row: string[] = [];
  let cell: string[] = [];
  let depth = 0;
  let table = 0;
  let rowIndex = 0;
  partEvents(source, (tag: string, attrs: string, end: boolean, text: string) => {
    if (tag === 't') { capture = !end; }
    if (!tag && capture) { value += text; }
    if (!end && (tag === 'tab' || tag === 'br')) { value += ' '; }
    if (tag === 'tbl') {
      if (!end) { if (!depth++) { table++; rowIndex = 0; } } else { depth--; }
    }
    if (!end && tag === 'pStyle') {
      const style = partAttribute(attrs, 'val');
      const level = /(?:Heading|标题)\s*([1-9])/i.exec(style);
      if (level) { heading = '#'.repeat(Number(level[1])) + ' '; }
    }
    if (tag === 'p' && end) {
      const cleaned = value.replace(/[\r\n\t]+/g, ' ').trim();
      if (cleaned) {
        if (depth) { cell.push(cleaned); }
        else { lines.push(heading + cleaned); }
      }
      heading = '';
      value = '';
    }
    if (tag === 'tc' && depth === 1 && end) { row.push(cell.join(' ')); cell = []; }
    if (tag === 'tr' && depth === 1 && end) {
      lines.push('〔表 ' + table + ' · 行 ' + (++rowIndex) + '〕 ' + row.join(' | '));
      row = [];
    }
  });
  if (word && !lines.length) { throw new Error('Word 没有可提取的正文，可转成 PDF 查看图像。'); }
  return lines;
}

async function slideText(pkg: OfficePackage): Promise<string> {
  const source = 'ppt/presentation.xml';
  const links = await relationships(pkg, source);
  const slides: string[] = [];
  partEvents(await pkg.xml(source), (tag: string, a: string, end: boolean) => {
    if (tag !== 'sldId' || end) { return; }
    const ref = partAttribute(a, 'r:id') || partAttribute(a.replace(/(?:^|\s)id\s*=\s*["'][0-9]+["']/, ''), 'id');
    const file = links.get(ref);
    if (!file || !/^ppt\/slides\/[^/]+\.xml$/.test(file)) { throw new Error('幻灯片的顺序信息损坏。'); }
    slides.push(file);
  });
  if (!slides.length || slides.length > 1500) { throw new Error('演示文稿为空或超过 1500 张。'); }
  const body: string[] = [];
  for (const slide of slides) {
    const lines = paragraphs(await pkg.xml(slide), false);
    let label = lines.join(' · ') || '（无可提取文字，可能为图片页）';
    const rels = await relationships(pkg, slide, true);
    for (const target of Array.from(rels.values())) {
      if (/^ppt\/notesSlides\/[^/]+\.xml$/.test(target)) {
        const note = paragraphs(await pkg.xml(target), false).join(' · ');
        if (note) { label += '　〔演讲备注〕' + note; }
        break;
      }
    }
    body.push(label);
  }
  return body.join('\n');
}

export async function parseOffice(bytes: Uint8Array, name: string, kind: string): Promise<OfficeContent> {
  const result = new OfficeContent();
  const meta = new FileMeta();
  try {
    let text = '';
    if (/\.(csv|tsv)$/i.test(name)) {
      result.pages = delimitedTable(decodeFile(bytes, meta), meta, /\.tsv$/i.test(name) ? '\t' : ',');
    } else if (/\.ipynb$/i.test(name)) {
      text = notebookText(decodeFile(bytes, meta));
      meta.warning = '只读取已有代码、说明和文字输出，不会运行程序。';
    } else {
      const pkg = new OfficePackage(bytes);
      const types = await pkg.xml('[Content_Types].xml');
      if (/macroEnabled|vbaProject/i.test(types)) { throw new Error('不支持包含宏的文档。'); }
      meta.encoding = 'utf-8';
      if (kind === 'sheet') { result.pages = await excelTable(pkg, meta); }
      if (kind === 'word') {
        text = paragraphs(await pkg.xml('word/document.xml'), true).join('\n');
        meta.warning = '按段落和表格阅读，嵌入图片、页眉及复杂版式未解析。';
      }
      if (kind === 'slides') {
        text = await slideText(pkg);
        meta.warning = '按幻灯片读取文字和备注，图片、动画和复杂图形未解析。';
      }
    }
    if (text) {
      if (text.length > 16 * 1024 * 1024) { throw new Error('文档文字过多，请拆分。'); }
      if (fileSecret(text)) { throw new Error('文件中可能包含凭据，请先移除敏感信息。'); }
      result.pages = textPages(text, meta);
    }
    if (!result.pages.length) { throw new Error('文档没有可读取的内容。'); }
    result.lines = meta.lines;
    result.sheets = meta.sheets;
    result.warning = meta.warning ?? '';
    result.encoding = meta.encoding;
  } catch (error) {
    const message = (error as Error).message ?? '';
    result.issue = /^(Office |[\u4e00-\u9fff]|Word |Notebook )/.test(message) && message.length < 100 ? message :
      '文档内容无法解析，请检查格式或转为 PDF。';
  }
  return result;
}

import { FileMeta, FilePage, SheetInfo } from './FileTypes';
import { DocumentReader } from './DocumentReader';
import { cellAddress, sheetFor } from './OfficeTable';

export class TableAnswer {
  first: number = 0;
  last: number = 0;
  label: string = '';
  text: string = '';
}

export function locationLabel(meta: FileMeta, first: number, last: number, part?: FilePage): string {
  const span = first + (last > first ? '–' + last : '');
  if (meta.kind === 'slides') { return '第 ' + span + ' 张幻灯片'; }
  if (meta.kind === 'word') {
    const mark = part?.text.split('\n')[first - part.first]?.match(/^〔表 \d+ · 行 \d+〕/);
    return '第 ' + span + ' 段' + (mark ? ' ' + mark[0] : '');
  }
  if (meta.kind === 'sheet') {
    const s = sheetFor(meta, first);
    const row = part?.text.split('\n')[first - part.first]?.split('\t')[0];
    return (s?.name ?? '工作表') + (row ? ' · 第 ' + row + ' 行起' : ' · 记录 ' + span);
  }
  return '第 ' + span + ' 行';
}

export async function tableQuery(reader: DocumentReader, thread: string, meta: FileMeta,
  sheet: string, range: string, operation: string, live: () => boolean): Promise<TableAnswer> {
  const result = new TableAnswer();
  const selected = meta.sheets?.find((s: SheetInfo): boolean => s.name === sheet);
  const cells = range.toUpperCase().split(':');
  const a = cellAddress(cells[0]);
  const b = cellAddress(cells[1] ?? cells[0]);
  if (!selected || !a || !b || cells.length > 2 || a.row > b.row || a.col > b.col ||
    a.row > selected.rows || a.col > selected.columns || b.row > selected.rows || b.col > selected.columns ||
    !['', 'sum', 'average', 'min', 'max', 'count'].includes(operation)) {
    result.text = '没有这个工作表或超出数据范围，请先查看工作表范围。';
    return result;
  }
  if (!operation && (b.row - a.row + 1) * (b.col - a.col + 1) > 500) {
    result.text = '每次最多查看 500 个单元格。统计时可直接调用 calculate_table 处理完整范围。';
    return result;
  }
  result.label = sheet + ' · ' + range.toUpperCase();
  let sum = 0;
  let carry = 0;
  let min = Number.POSITIVE_INFINITY;
  let max = Number.NEGATIVE_INFINITY;
  let count = 0;
  let countCells = 0;
  let formulas = 0;
  let unknown = 0;
  let clipped = false;
  await reader.scan(thread, meta, selected.start, selected.end, false, live, (page: FilePage): boolean => {
    const rows = page.text.split('\n');
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i].split('\t');
      if (Number(row[0]) < a.row) { continue; }
      if (Number(row[0]) > b.row) { return false; }
      for (let j = 1; j < row.length; j++) {
        const pos = row[j].indexOf('=');
        const addr = cellAddress(row[j].slice(0, pos));
        if (!addr || addr.col < a.col || addr.col > b.col) { continue; }
        const line = page.first + i;
        if (!result.first) { result.first = line; }
        result.last = line;
        countCells++;
        if (!operation && !clipped) {
          if (result.text.length + row[j].length < 5800) { result.text += row[j] + '\n'; }
          else { clipped = true; }
        }
        const raw = row[j].slice(pos + 1);
        if (raw.startsWith('"')) { continue; }
        const mark = raw.indexOf('|公式=');
        if (mark !== -1) { formulas++; }
        const value = mark < 0 ? raw : raw.slice(0, mark);
        if (value === '缺少缓存' || value.startsWith('错误值')) { unknown++; continue; }
        const num = Number(value);
        if (!value || !Number.isFinite(num)) { continue; }
        const corrected = num - carry;
        const next = sum + corrected;
        carry = (next - sum) - corrected;
        sum = next;
        min = Math.min(min, num);
        max = Math.max(max, num);
        count++;
      }
    }
    return true;
  });
  if (!countCells) { result.text = '范围内没有非空数据。'; return result; }
  if (operation) {
    const number = operation === 'count' ? count : (operation === 'min' ? min : (operation === 'max' ? max :
      (operation === 'average' ? sum / count : sum)));
    if (unknown) { result.text = '有 ' + unknown + ' 个公式没有缓存或值有误，无法可靠完成统计。'; }
    else if (!count && operation !== 'count') { result.text = '没有有效数值。'; }
    else if (!Number.isFinite(number)) { result.text = '数值超出可计算范围。'; }
    else {
      result.text = operation + '=' + number + '，覆盖指定全部范围，数值 ' + count + ' 个，非数值 ' +
        (countCells - count) + ' 个，忽略空白和非数值。';
    }
  } else if (clipped) { result.text += '显示内容已截断，请缩小范围。'; }
  if (formulas) { result.text += ' 包含公式，仅读取文件内缓存，未重算。'; }
  return result;
}

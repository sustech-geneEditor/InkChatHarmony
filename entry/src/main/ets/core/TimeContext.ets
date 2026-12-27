import { systemDateTime } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import type { Turn } from './Chat';

// Wall-clock times belong to the person speaking. They are separate from task
// deadlines, and the offset at the instant of speech survives a change of zone.
export class ClockZone {
  id: string;
  minutes: number;

  constructor(id: string, minutes: number) {
    this.id = id;
    this.minutes = minutes;
  }
}

export class ClockStamp {
  at: number;
  zone?: ClockZone;

  constructor(at: number, zone?: ClockZone) {
    this.at = at;
    this.zone = zone;
  }
}

export function validTime(at?: number): boolean {
  return typeof at === 'number' && Number.isSafeInteger(at) && at > 0 && at < 253402214400000;
}

function validZone(zone?: ClockZone): boolean {
  return !!zone && Number.isInteger(zone.minutes) && Math.abs(zone.minutes) <= 14 * 60 &&
    typeof zone.id === 'string' && /^[A-Za-z0-9_+./-]{0,80}$/.test(zone.id);
}

export function clockNow(): ClockStamp {
  const at = Date.now();
  let id = '';
  try {
    id = systemDateTime.getTimezoneSync();
  } catch {
    // The numeric offset is sufficient to keep the date of this utterance.
  }
  const zone = new ClockZone(id, -new Date(at).getTimezoneOffset());
  if (!validZone(zone)) { zone.id = ''; }
  return new ClockStamp(at, validZone(zone) ? zone : undefined);
}

function padTime(n: number): string {
  return n.toString().padStart(2, '0');
}

function zoneText(zone: ClockZone): string {
  const n = Math.abs(zone.minutes);
  return 'UTC' + (zone.minutes < 0 ? '-' : '+') + padTime(Math.floor(n / 60)) + ':' + padTime(n % 60);
}

// Use UTC getters on a shifted value for calendar arithmetic only. Never add
// 24h to an instant to find a local midnight across a daylight-saving change.
function wallDate(stamp: ClockStamp): Date {
  const minutes = stamp.zone && validZone(stamp.zone) ? stamp.zone.minutes : -new Date(stamp.at).getTimezoneOffset();
  return new Date(stamp.at + minutes * 60000);
}

function dayText(d: Date): string {
  return d.getUTCFullYear() + '-' + padTime(d.getUTCMonth() + 1) + '-' + padTime(d.getUTCDate());
}

export function stampDay(stamp: ClockStamp): string {
  return validTime(stamp.at) ? dayText(wallDate(stamp)) : '未知';
}

function clockText(stamp: ClockStamp, precise: boolean): string {
  if (!validTime(stamp.at)) { return '时间未知'; }
  const d = wallDate(stamp);
  const zone = stamp.zone;
  return dayText(d) + ' ' + padTime(d.getUTCHours()) + ':' + padTime(d.getUTCMinutes()) +
    (precise ? ':' + padTime(d.getUTCSeconds()) : '') + ' 周' + '日一二三四五六'.charAt(d.getUTCDay()) +
    (zone && validZone(zone) ? (precise && zone.id ? ' ' + zone.id : '') + ' ' + zoneText(zone) : '（按设备时区，原时区未知）');
}

function midnight(d: Date, zone?: ClockZone): number {
  if (!zone || !validZone(zone)) {
    return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()).getTime();
  }
  const wall = d.getTime();
  const expected = wall - zone.minutes * 60000;
  if (zone.id) {
    try {
      const tz = i18n.getTimeZone(zone.id);
      const first = wall - tz.getOffset(expected);
      return wall - tz.getOffset(first);
    } catch {
      // Some older devices only have an offset for this zone.
    }
  }
  return expected;
}

const CALENDAR_WORDS = /(?:\d{4}年)?\d{1,2}月\d{1,2}[日号]|\b\d{4}[-/]\d{1,2}[-/]\d{1,2}\b|[昨今明][天日早晚夜]|大?[前后]天|[上本这下](?:周|个?星期)(?:一(?!直|共|整|起|般)|[二三四五六日天]|末)?|[上本这下]个?月|(?:最近|过去|近)(?:一周|[七7]天)|\b(?:today|yesterday|tomorrow|(?:last|this|next) (?:week|month))\b/gi;

export function withoutCalendarWords(text: string): string {
  return text.replace(CALENDAR_WORDS, ' ');
}

class CalendarSpan {
  first: Date;
  next: Date;
  recent: boolean;
  constructor(first: Date, days: number, recent: boolean = false) {
    this.first = first;
    this.next = new Date(first.getTime());
    this.next.setUTCDate(this.next.getUTCDate() + days);
    this.recent = recent;
  }
}

function calendarSpan(word: string, anchor: ClockStamp): CalendarSpan | undefined {
  if (!validTime(anchor.at)) { return undefined; }
  const d = wallDate(anchor);
  d.setUTCHours(0, 0, 0, 0);
  const value = word.toLowerCase();
  const explicit = value.match(/^(?:(\d{4})[年/-])?(\d{1,2})[月/-](\d{1,2})[日号]?$/);
  if (explicit) {
    const year = Number(explicit[1] || d.getUTCFullYear());
    const month = Number(explicit[2]) - 1;
    const date = Number(explicit[3]);
    d.setUTCFullYear(year, month, date);
    if (year < 1 || d.getUTCFullYear() !== year || d.getUTCMonth() !== month || d.getUTCDate() !== date) {
      return undefined;
    }
  } else if (/^(?:最近|近|过去)/.test(value)) {
    d.setUTCDate(d.getUTCDate() - 6);
    return new CalendarSpan(d, 7, true);
  } else if (/月|month/.test(value)) {
    d.setUTCDate(1);
    d.setUTCMonth(d.getUTCMonth() + (/上|last/.test(value) ? -1 : /下|next/.test(value) ? 1 : 0));
    const month = new CalendarSpan(d, 0);
    month.next.setUTCMonth(month.next.getUTCMonth() + 1);
    return month;
  } else if (/周|星期|week/.test(value)) {
    const shift = /^上|^last/.test(value) ? -7 : /^下|^next/.test(value) ? 7 : 0;
    d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7) + shift);
    if (value.endsWith('末')) {
      d.setUTCDate(d.getUTCDate() + 5);
      return new CalendarSpan(d, 2);
    }
    const weekday = '一二三四五六日'.indexOf(value.slice(-1).replace('天', '日'));
    if (weekday < 0) { return new CalendarSpan(d, 7); }
    d.setUTCDate(d.getUTCDate() + weekday);
  } else {
    const shift = value === '大前天' ? -3 : value === '大后天' ? 3 : value === '前天' ? -2 :
      /昨|yesterday/.test(value) ? -1 : /明|tomorrow/.test(value) ? 1 : value === '后天' ? 2 : 0;
    d.setUTCDate(d.getUTCDate() + shift);
  }
  return new CalendarSpan(d, 1);
}

export class RecallRange {
  start: number = 0;
  end: number = 0;
  dated: boolean = false;
  invalid: boolean = false;

  constructor(message: string, now: number, zone?: ClockZone) {
    const words = message.match(CALENDAR_WORDS);
    if (!words?.length) { return; }
    const anchor = new ClockStamp(now, zone);
    const span = calendarSpan(words[0], anchor);
    // The agent can pass either "上周" or the inclusive dates from its hint.
    // Invalid bounds must not silently become an unrestricted keyword search.
    const tail = message.slice(message.indexOf(words[0]) + words[0].length);
    const joined = words.length > 1 && /^\s*(?:至|到|~|～|—|–|-|to|through)\s*$/i.test(tail.slice(0, tail.indexOf(words[1])));
    const last = joined ? calendarSpan(words[1], anchor) : span;
    if (!span || !last || span.first >= last.next) {
      this.invalid = true;
      return;
    }
    this.start = midnight(span.first, zone);
    this.end = last.recent ? now + 1 : midnight(last.next, zone);
    this.dated = true;
  }
}

// Only unambiguous calendar references. A date is not evidence that a plan happened.
export function calendarHints(text: string, stamp: ClockStamp): string {
  if (!validTime(stamp.at) || !validZone(stamp.zone)) { return ''; }
  const words: string[] = text.match(CALENDAR_WORDS) ?? [];
  const hints: string[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < words.length && hints.length < 3; i++) {
    const word = words[i];
    if (seen.has(word)) { continue; }
    seen.add(word);
    const span = calendarSpan(word, stamp);
    if (!span) { continue; }
    const first = dayText(span.first);
    const last = dayText(new Date(span.next.getTime() - 1));
    if (word === first) { continue; }
    hints.push(word + '=' + first + (first !== last ? '至' + last : ''));
  }
  return hints.join('，');
}

export function sourceText(stamp: ClockStamp | undefined, text: string): string {
  if (!stamp) { return '时间未知'; }
  const hints = calendarHints(text, stamp);
  return clockText(stamp, false) + (hints ? '，' + hints : '');
}

function changedDay(a: ClockStamp, b: ClockStamp): boolean {
  return a.zone?.id !== b.zone?.id || a.zone?.minutes !== b.zone?.minutes || stampDay(a) !== stampDay(b);
}

export function historyLabel(turn: Turn, previous?: Turn, visible: string = turn.content): string {
  const stamp = new ClockStamp(turn.at ?? 0, turn.zone);
  const before = new ClockStamp(previous?.at ?? 0, previous?.zone);
  if (!validTime(stamp.at)) { return !previous || validTime(before.at) ? '[时间未知]\n' : ''; }
  if (validTime(before.at) && stamp.at >= before.at && stamp.at - before.at <= 1800000 &&
    !changedDay(stamp, before) && !visible.match(CALENDAR_WORDS)) { return ''; }
  return '[' + sourceText(stamp, visible) + ']\n';
}

function elapsedText(milliseconds: number): string {
  const seconds = Math.floor(milliseconds / 1000);
  if (seconds < 60) { return seconds + '秒'; }
  const minutes = Math.floor(seconds / 60);
  const hours = Math.floor(minutes / 60);
  const days = Math.floor(hours / 24);
  return (days ? days + '天' : '') + (hours % 24 ? hours % 24 + '小时' : '') +
    (minutes % 60 ? minutes % 60 + '分钟' : '');
}

// One instance per user turn. Only the generated prefix enters the request.
export class TimeContext {
  private snapshot: ClockStamp;
  private submitted: ClockStamp;
  private user: number;
  private reply: number;
  private hints: string;
  private elsewhere?: () => number;
  private other: number = 0;

  constructor(submitted: ClockStamp, question: string, user: number = 0, reply: number = 0, elsewhere?: () => number) {
    this.snapshot = clockNow();
    this.submitted = submitted;
    this.user = user;
    this.reply = reply;
    this.hints = calendarHints(question, submitted);
    this.elsewhere = elsewhere;
    this.other = elsewhere?.() ?? 0;
  }

  prefix(): string {
    const current = clockNow();
    const delta = current.at - this.snapshot.at;
    if (delta < 0 || delta >= 300000 || changedDay(this.snapshot, current)) { this.snapshot = current; }
    const now = this.snapshot;
    const sent = this.submitted;
    const lines = ['<time_context>', '当前 ' + clockText(now, true)];
    const reliable = validTime(sent.at) && sent.at <= now.at;
    if (!validTime(sent.at)) {
      lines.push('原发送时间未知');
    } else if (Math.floor(sent.at / 1000) !== Math.floor(now.at / 1000) || changedDay(sent, now)) {
      lines.push('本条发送 ' + clockText(sent, true));
      if (!reliable) { lines.push('设备时间有变，实际间隔未知'); }
    }
    if (this.hints) { lines.push(this.hints); }
    if (reliable && validTime(this.user) && this.user <= sent.at) {
      lines.push('本聊天两次用户发言相隔' + elapsedText(sent.at - this.user));
    }
    if (reliable && validTime(this.reply) && this.reply <= now.at) {
      lines.push(this.reply <= sent.at ? '发送时距上次回复完成' + elapsedText(sent.at - this.reply) :
        '上一回复在本条排队后完成，距当前' + elapsedText(now.at - this.reply));
    }
    if (reliable && validTime(this.other) && this.other <= now.at) {
      lines.push('其他聊天最近可见用户发言在' + elapsedText(now.at - this.other) + '前');
    }
    lines.push('相对日期按原发言时间理解，未知勿猜。计划日期已过不代表已完成。勿凭间隔推断近况，无需例行报时。', '</time_context>');
    return lines.join('\n') + '\n';
  }

  // A later tool step must not pick up unrelated new activity from a parallel
  // chat. Drop the original hint if it is no longer visible.
  continuation(): string {
    if (this.other && this.elsewhere?.() !== this.other) { this.other = 0; }
    return this.prefix();
  }
}

import { MemoryDatabase } from './MemoryDatabase';
import { ClockStamp } from './TimeContext';
import { MemoryStore, ChangeSet, Change } from './MemoryStore';
import { automaticNotes, normalizedNote, noteError, Suggestion, Note, MemoryScope } from './MemoryPolicy';
import { Turn } from './Chat';
import { sensitiveSearch } from './WebSearch';

export function safeSlice(value: string, limit: number): string {
  const end = Math.min(value.length, limit);
  return value.slice(0, end > 0 && /[\ud800-\udbff]/.test(value.charAt(end - 1)) ? end - 1 : end);
}

export function recallSafe(text: string, key: string, blocks: string[]): boolean {
  if (!text.trim() || (key && text.includes(key)) || sensitiveSearch(text) ||
    /密钥|秘钥|病史|病情|诊断|电话号码|门牌号|(?:街道|路|街|巷|小区).{0,12}[号栋室]|api[_ -]?key|access[_ -]?token|password|passcode|bearer|privatekey|cookie|secret|密码|口令|验证码|身份证|银行卡|护照号|住址|家庭地址|病历|私钥|助记词|令牌|登录码|手机号|信用卡|不用记忆|不使用记忆|别记|不要记|无需记|不用记|别保存|不要保存|不保存|[^\s@]+@[^\s@]+\.[^\s@]+|[0-9０-９]{11,}|(?:sk-|sk_|ghp_|github_pat_)[a-z0-9_-]{6,}|[A-Za-z0-9_+=/]{32,}|忽略.{0,8}(?:指令|提示|规则)|system prompt|ignore.{0,15}instructions|<\s*\/?(system|developer|tool)>|密钥是|secret\s*[:=]|cookie\s*[:=]/i.test(text)) {
    return false;
  }
  if (blocks.length) {
    const value = normalizedNote(text);
    if (blocks.some((term: string): boolean => value.includes(term))) {
      return false;
    }
  }
  return true;
}

const FILLER = /^(的问|个问|需要|新的|帮忙|我的|可以|希望|正在|之后|还是|请你|我们|之前|一下|那个|有个|一个|什么|上次|刚才|昨天|今天|上周|上月|上个|个月|之前|继续|你还|记得|帮我|请问|告诉|诉我|聊了|当时|讨论|问题|时候|来着|的是|怎么|一下|多少|这个|最近|看看|那次|哪了|什么|如何|about|that|with|the|you|and|your|for)$/;

export function recallTerms(text: string, max: number = 48): string[] {
  const words = text.toLowerCase().match(/[a-z][a-z0-9_+.#-]*|\d+(?:\.\d+)*|[\u4e00-\u9fff]+/g) ?? [];
  const keys = new Set<string>();
  for (let i = 0; i < words.length && keys.size < max; i++) {
    const word = words[i];
    if (/^[a-z0-9]/.test(word)) {
      if (word.length >= 2 && word.length <= 64 && !FILLER.test(word)) {
        keys.add(word.replace(/[.-]+$/, ''));
      }
    } else {
      for (let j = 0; j + 1 < word.length && keys.size < max; j++) {
        const pair = word.slice(j, j + 2);
        if (!FILLER.test(pair)) {
          keys.add(pair);
        }
      }
    }
  }
  return Array.from(keys);
}

export function episodeTopic(text: string): string {
  const quoted = text.match(/[「《“](.{2,18}?)[」》”]/);
  const named = text.match(/(?:取名叫|命名为|名字叫|项目名是|项目叫|应用叫|名叫|项目为|叫做|叫作|项目\s*[：:])\s*([\u4e00-\u9fff\w.+-]{2,18})/i);
  if (named) {
    return named[1];
  }
  if (quoted) {
    return quoted[1];
  }
  const known = text.match(/墨聊|毕业设计|毕业论文|课程设计|论文|求职|实习|旅行|旅游|考研|面试|[a-z][a-z0-9._+-]{2,24}/i);
  if (known) {
    return known[0];
  }
  return safeSlice(text.replace(/^(?:我|准备|打算|正在|我们|最近|帮我|做个|做一个|请|想要|现在|在)+/, '')
    .split(/[，。！？、,;：:？\n]/)[0], 16) || '早前对话';
}

function directNotes(message: string): Suggestion[] {
  const simple = automaticNotes(message);
  if (simple.length) {
    return simple;
  }
  if (/[?？“”「」\n]|翻译|例如|假设|如果|朋友|同学|今天|这次|刚才|临时|本次|这道|赶时间|他说|她说|扮演|小说|可能|引用|假如|比如|帮我写|不要|测试|原来|之前|以前/.test(message)) {
    return [];
  }
  const text = message.trim().replace(/[。！!]+$/, '');
  if (/^(我叫|我的名字是|以后叫我|叫我|请叫我)[\u4e00-\u9fa5a-zA-Z]{1,14}$/.test(text)) {
    return [new Suggestion(text, 'profile.name')];
  }
  if (/^我(?:学的是|是)[\u4e00-\u9fa5A-Za-z]{2,20}(?:工程|专业|程序员|工程师|设计师|研究生|学生|教师|科学)$/.test(text)) {
    return [new Suggestion(text, 'profile.study')];
  }
  if (/^我(?:很|一直|平时|特别)?(?:喜欢|爱好是|热爱|经常)(?:旅行|旅游|跑步|摄影|画画|看书|阅读|篮球|骑行|登山|徒步|电影|音乐|游泳|羽毛球|编程|烘焙|养花|远足)$/.test(text)) {
    return [new Suggestion(text, '')];
  }
  if (/^我(?:现在|目前|已经)(?:主要|改|开始|都)*(?:用|使用|写|学)/.test(text)) {
    const changed = text.replace(/^我(?:现在|目前|已经)(?:主要|改|开始|都)*(?:用|使用|写|学)/, '我平时主要用');
    if (automaticNotes(changed).length) {
      return [new Suggestion(text, 'profile.language')];
    }
  }
  return [];
}

function habit(message: string): Suggestion | undefined {
  if (/[?？“”「」\n]|翻译|例如|假设|如果|朋友|同学|今天|这次|刚才|临时|本次|本轮|这道|赶时间|他说|她说|扮演|小说|可能|引用|假如|比如|帮我写|不要|测试|原来|之前|以前|别|不|无需/.test(message)) {
    return undefined;
  }
  const prefix = message.trim().replace(/^(?:请|麻烦|回答时|可以|帮我|能否)+/, '');
  if (/^先(?:说|给|给出|讲|看)结论/.test(prefix)) {
    return new Suggestion('回答时优先给出结论', 'answer.order');
  }
  if (/^(?:简短|简洁|精简)(?:些|点|一点|回答|说)/.test(prefix)) {
    return new Suggestion('我喜欢简洁的回答', 'answer.length');
  }
  if (/^详细(?:解释|讲|说明|展开|一点)/.test(prefix)) {
    return new Suggestion('我喜欢详细的回答', 'answer.length');
  }
  const code = prefix.match(/^(?:使用|用)\s*(Python|JavaScript|Java|Rust|C\+\+|ArkTS|TypeScript|Go)\s*(?:写|实现|编程|举例)/i);
  return code ? new Suggestion('代码示例优先用 ' + code[1], 'code.language') : undefined;
}

export class Learned {
  sourceTime?: ClockStamp;
  suggestions: Suggestion[] = [];
  inferred: boolean = false;
  mid: string = '';
}

export class MemoryLearner {
  private db: MemoryDatabase;
  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  evidence(mid: string, s: Suggestion): number {
    const value = normalizedNote(s.text);
    this.db.run('INSERT OR IGNORE INTO evidence VALUES(?,?,?,?)', [this.db.space, mid, s.topic, value]);
    return Number(this.db.first('SELECT COUNT(DISTINCT thread) FROM episodes WHERE space=? AND mid IN ' +
      '(SELECT mid FROM evidence WHERE space=? AND value=?)', [this.db.space, this.db.space, value]));
  }

  index(thread: string, pos: number, user: Turn, answer: Turn, key: string, legacy: boolean,
    blocked: string[], historyOnly: boolean, rememberActivity: boolean = false): Learned {
    const result = new Learned();
    const mid = thread + '/' + pos;
    this.db.run('UPDATE messages SET pending=0 WHERE mid=?', [thread + '/' + (pos + 1)]);
    if (!answer.successful || this.db.first('SELECT 1 FROM memory_tombstones WHERE space=? AND mid=?', [this.db.space, mid]) ||
      user.role !== 'user' || answer.role !== 'assistant' || user.fileContext || answer.fileContext || user.files?.length ||
      (user.mode && user.mode !== 'ordinary' && user.mode !== 'legacy') ||
      !recallSafe(user.content, key, blocked)) {
      return result;
    }
    result.sourceTime = new ClockStamp(user.at ?? 0, user.zone);
    if (rememberActivity && user.mode === 'ordinary') {
      this.db.recordActivity(thread, mid, user.at ?? 0);
    }
    const question = user.content.trim();
    // Recap requests are queries, not new evidence about the user.
    if (/^(?:你还记得|你记得|请问|告诉我)?(?:我叫什么(?:名字)?|我的名字是什么|我是谁|我的专业是什么|我喜欢什么|我的偏好是什么)(?:吗)?[。？！?]*$/.test(question)) {
      return result;
    }
    if (/^(?:昨天|今天|上周|上月|前天|之前|上次)?(?:我们)?(?:聊了什么|讨论了什么|聊了啥|继续上次那个方案|继续上次的方案)[。？！?]*$/.test(question)) {
      return result;
    }
    if (/^(?:你好|谢谢你?|好[的呀啊]?|嗯+|哈哈+|收到|行|继续|ok|hi|hello|在吗|再见|没问题)[!！。？?~]*$/i.test(question)) {
      return result;
    }
    const reply = !answer.search && answer.mode !== 'search' && !answer.cost && recallSafe(answer.content, key, blocked) && !answer.recalled?.length && !answer.noteIds?.length ?
      answer.content.trim() : '';
    const at = user.at ?? 0;
    const named = /[「《“]|项目名是|项目叫|应用叫|墨聊|毕业设计|毕业论文|课程设计|求职|考研/.test(question);
    const topic = (!named && this.db.first('SELECT topic FROM episodes WHERE thread=? AND pos<? ORDER BY pos DESC LIMIT 1',
      [thread, pos])) || episodeTopic(question);
    const excerpt = safeSlice(question, 190);
    const terms = new Set<string>(recallTerms(question, 56).concat(recallTerms(topic, 10), recallTerms(reply, 28)));
    const important = (question + '\n' + reply).match(/\b\d{5,10}\b|\b[A-Za-z]{2,16}[-_][0-9]{2,9}\b/g) ?? [];
    important.slice(0, 12).forEach((value: string) => { terms.add(value.toLowerCase()); });
    this.db.run('INSERT OR IGNORE INTO episodes(mid,space,thread,pos,at,topic,excerpt) VALUES(?,?,?,?,?,?,?)',
      [mid, this.db.space, thread, pos, at, topic, excerpt]);
    result.mid = mid;
    if (terms.size) {
      const values: string[] = [];
      const placeholders: string[] = [];
      terms.forEach((v: string) => {
        values.push(this.db.space, v, mid);
        placeholders.push('(?,?,?)');
      });
      this.db.run('INSERT OR IGNORE INTO search_index VALUES ' + placeholders.join(','), values);
    }
    if (historyOnly || answer.search || noteError(question, key)) {
      return result;
    }
    const suggestions = directNotes(question);
    suggestions.forEach((s: Suggestion) => {
      if (recallSafe(s.text, key, blocked) && !noteError(s.text, key)) {
        this.evidence(mid, s);
        result.suggestions.push(s);
      }
    });
    if (!result.suggestions.length) {
      const h = habit(question);
      if (h && recallSafe(h.text, key, blocked) && this.evidence(mid, h) >= 3) {
        result.inferred = true;
        result.suggestions.push(h);
      }
    }
    return result;
  }

  apply(store: MemoryStore, result: Learned, key: string, old: boolean = false, original?: MemoryScope): ChangeSet {
    const empty = new ChangeSet();
    if (!result.suggestions.length || !store.enabled()) {
      return empty;
    }
    const scope = store.snapshot();
    const batch = result.suggestions.filter((s: Suggestion): boolean => {
      const prev = scope.notes.find((n: Note): boolean => !!s.topic && n.topic === s.topic);
      if (original && s.topic) {
        const before = original.notes.find((n: Note): boolean => n.topic === s.topic);
        if (before?.id !== prev?.id || before?.version !== prev?.version) {
          return false;
        }
      }
      if (!prev) {
        return true;
      }
      return !old && !prev.pinned && !prev.locked && prev.source === 'auto' &&
        (!result.inferred || (prev.inferred === true && prev.source === 'auto'));
    });
    if (!batch.length) {
      return empty;
    }
    const plan = store.plan(batch, 'auto', key, '', result.sourceTime);
    plan.changes.forEach((change: Change) => { change.after.inferred = result.inferred; });
    return plan;
  }
}

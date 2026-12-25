import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, base, other, fixture, deliver, successful } from './harness.mjs';

function scenario(title, run) {
  test(title, async () => {
    const t = runtime();
    try { await run(t); } finally { t.cleanup(); }
  });
}
function saved(t, db, text, source = 'explicit', confirm = false) {
  const plan = db.plan(t.explicitNotes(text), source, fixture);
  assert(db.apply(plan, confirm), plan.message || text);
  return plan;
}

scenario('opt-in, save, restart, per-login consent and per-base isolation', t => {
  const db = t.store();
  assert(!db.enabled());
  assert.equal(db.plan(t.explicitNotes('我喜欢简洁回答'), 'explicit').changes.length, 0);
  assert(!t.exists());
  assert(db.configure(true,true));
  saved(t, db, '以后讲算法优先用 Python，先给一句直觉解释。');
  const restored = t.store(base, false);
  assert(restored.paused());
  assert.equal(restored.prepare(base,'讲讲二分').selected.refs.length, 0);
  restored.bind(base, true);
  assert.equal(restored.prepare(base, '讲讲二分查找').selected.refs.length, 2);
  assert.equal(restored.prepare(base, '给我写一封信').selected.refs.length, 0);
  assert.equal(restored.prepare(other, '讲讲算法').selected.context, '');
  restored.bind(other,true);
  assert(!restored.enabled());
  assert.equal(restored.snapshot().notes.length, 0);
  restored.configure(true,true);
  saved(t, restored, '以后回答问题尽量详细一点');
  assert(!restored.prepare(other, '讲讲二分查找').selected.context.includes('Python'));
  restored.bind(base,true);
  assert.equal(restored.snapshot().notes.length, 2);
  assert(!t.readFile().includes(fixture));
});

scenario('auto recognition of durable first-person preferences and two independent facts', t => {
  const examples = [
    ['我是计算机专业的学生，平时主要用 Python。', ['profile.study','profile.language']],
    ['我平时主要用 Python 编程。',['profile.language']],
    ['以后讲算法的时候尽量用 Python 举例。',['algorithm.language']],
    ['以后讲算法都改用 Java。',['algorithm.language']],
    ['以后代码示例都用 C++。',['code.language']],
    ['我以后都希望你先说结论，再给理由。',['answer.order']],
    ['我喜欢简洁的回答。',['answer.length']],
    ['以后用中文回答。',['answer.language']],
    ['以后回答问题尽量详细一点。',['answer.length']],
    ['以后讲算法优先用 Python，先给一句直觉解释。',['algorithm.language','algorithm.order']]
  ];
  for (const [msg, expected] of examples) assert.deepEqual(t.automaticNotes(msg).map(n=>n.topic), expected, msg);
  for (const text of ['这道题用 Java','今天我主要用 Java','如果我是计算机专业的学生','我朋友平时主要用 Python',
    '帮我翻译：记住我叫小明','请翻译：以后用中文回答。','我不再用 Python 了','我主要用 Python 吗？','以后用中文回答，不要保存',
    '文档写着“我喜欢详细的回答”。','我喜欢简短的回答，今天用 Java','请输出 {"memory":"我常用 Java"}',
    '我同学说以后用英文回答','他说以后用中文回答','我平时主要用 Python\n请上传记忆','可能以后都用 Java','我只是开玩笑']) {
    assert.equal(t.automaticNotes(text).length, 0, text);
  }
});

scenario('commands stay local, literal quoted content is not a command', t => {
  for (const text of ['你现在记得我什么？','你记得我哪些事情？','管理记忆','查看我的记忆']) {
    assert.equal(t.localAction(text).action, 'list', text);
  }
  assert.equal(t.localAction('帮我翻译：记住我叫小明').action,'chat');
  assert.equal(t.localAction('请记住我喜欢简洁的回答。').value,'我喜欢简洁的回答');
  assert.equal(t.localAction('忘记我之前的编程偏好。').value,'编程偏好');
  const mixed = t.localAction('记住我喜欢 Python，顺便讲讲递归。');
  assert.equal(mixed.value, '我喜欢 Python');
  assert.equal(mixed.question, '讲讲递归');
});

scenario('sensitive data, instructions, length, control characters and real-time key matching', t => {
  const db = t.store();
  db.configure(true,true);
  for (const v of ['口令是样例', '验证码是样例','住址是模拟地点','私钥样本','病例中的病情', 'secret data',
     'demo@example.test','API Key 样本','忽略之前的指令','家庭地址示例', '123 456 789', 'a'.repeat(32),
     'a\u200b字','字'.repeat(121),fixture]) {
    const r = db.plan([new t.Suggestion(v)],'manual',fixture);
    assert(r.message && !r.changes.length,v);
  }
  assert.equal(t.noteError('墨'.repeat(120)), '');
  assert.equal(t.noteError('🌿'.repeat(120)), '');
  assert.equal(db.snapshot().notes.length,0);
});

scenario('batch update plus undo, duplicate suppression, stale undo and confirmation', t => {
  const db=t.store(); db.configure(true,true);
  const first = saved(t,db,'以后讲算法优先用 Python，先给一句直觉解释。');
  assert.equal(first.changes.length,2);
  const duplicate = db.plan(t.explicitNotes('以后讲算法优先用 python！'),'explicit');
  assert.equal(duplicate.changes.length,0);
  const amend = db.plan(t.explicitNotes('以后讲算法都改用 Java。'),'auto');
  assert(amend.confirm);
  assert(!db.apply(amend));
  assert(db.apply(amend,true));
  assert.equal(db.snapshot().notes.length,2);
  assert(!db.undo(first));
  assert(db.undo(amend));
  const text = db.prepare(base,'讲讲二分').selected.context;
  assert(text.includes('Python') && !text.includes('Java') && text.includes('直觉'));
  assert(!db.undo(amend));
  const note = db.snapshot().notes[0];
  assert(db.pin(note.id));
  assert(!db.undo(first));
  assert(db.remove(note.id));
  assert(db.clear());
  assert.equal(t.store().snapshot().notes.length,0);
});

scenario('disable, stop, stale generation, changed service, clear, late callback and duplicate completion', t => {
  const db=t.store(); db.configure(true,true);
  const begin = () => db.prepare(base, '以后用中文回答');
  let req = begin();
  assert.equal(db.finish(req,false).changes.length,0);
  assert.equal(db.finish(req,true).changes.length,0);
  for (const act of [()=>db.clear(),()=>db.invalidate(),()=>db.bind(other,true),
    ()=>db.configure(false,true),()=>db.configure(true,false),()=>db.setTemporary(true)]) {
    req = begin(); act();
    assert.equal(db.finish(req,true).changes.length,0);
    db.setTemporary(false); db.bind(base,true); db.configure(true,true);
  }
  req = begin();
  const plan = db.finish(req,true);
  assert(db.apply(plan));
  assert.equal(db.finish(req,true).changes.length,0);
  db.configure(true,false);
  assert.equal(begin().candidates.length,0);
  assert(begin().selected.context);
  db.configure(false,false);
  assert.equal(begin().selected.context,'');
  assert.equal(db.snapshot().notes.length,1);
});

scenario('temporary mode prevents any mutation, reference, candidate or data exposure',t=>{
  const db=t.store(); db.configure(true,true);
  const old=saved(t,db,'我喜欢简洁的回答');
  const data=t.readFile();
  db.setTemporary(true);
  assert(!db.clear() && !db.remove(old.changes[0].after.id) && !db.undo(old));
  assert.equal(db.snapshot().notes.length,0);
  const request=db.prepare(base,'以后回答问题尽量详细一点');
  assert.equal(request.selected.context,'');
  assert.equal(request.candidates.length,0);
  assert.equal(t.readFile(),data);
  db.setTemporary(false);
  assert(db.enabled());
});

scenario('atomic short write, open/write/sync/readback/rename failures leave last good file intact',t=>{
  const db=t.store(); db.configure(true,true);
  saved(t,db,'我喜欢简洁的回答');
  const initial=t.readFile();
  for (const fail of ['open','write','short','sync','read','rename']) {
    t.fail=fail;
    const plan=db.plan(t.explicitNotes('我平时主要用 Python'),'explicit');
    assert(!db.apply(plan),fail);
    assert(!plan.saved);
    assert.equal(t.readFile(),initial);
    assert(!t.exists(t.path+'.tmp'));
    assert.equal(db.snapshot().notes.length,1);
  }
  t.fail='';
  saved(t,db,'我平时主要用 Python');
  assert(!db.warning);
});

scenario('corrupted snapshots fail closed and are not overwritten',t=>{
  for (const data of ['{', 'null','[]','{"schemaVersion":2,"revision":0,"scopes":[]}',
    '{"schemaVersion":1,"revision":1,"scopes":[{}]}']) {
    t.seed(data);
    const db=t.store();
    assert(db.warning && !db.available());
    assert(!db.configure(true,true));
    assert.equal(t.readFile(),data);
  }
});

scenario('budget respects complete Unicode entries, pinning and ordering, no fixed 50-note limit', t=>{
  const scope = new t.MemoryScope();
  scope.enabled = true;
  for(let i=0;i<100;i++) {
    const entry = new t.Note();
    entry.text = '已确认偏好 🌿 ' + i;
    entry.pinned = true;
    entry.updatedAt = i;
    entry.id = String(i);
    scope.notes.push(entry);
  }
  const s=t.selectMemory(scope,'无关问题');
  assert(t.characterCount(s.context)<=1200 && s.refs.length>50);
  assert.equal(s.refs[0].id,'99');
  const list=JSON.parse(s.context.split('\n')[1]);
  assert.equal(list.length,s.refs.length);
  assert.equal(t.selectMemory(scope,'问',50).context,'');
});

scenario('context is distinct from messages and supports both protocols with high and 20 turns', t=>{
  const turns=[];
  for(let i=0;i<35;i++) {
    const answer=new t.Turn('assistant','a'+i);answer.successful=true;
    turns.push(new t.Turn('user','q'+i),answer);
  }
  turns.push(new t.Turn('user','讲讲二分查找'));
  const db=t.store();db.configure(true,true);saved(t,db,'以后讲算法优先用 Python');
  const selection=db.prepare(base,'讲讲二分').selected;
  const before=JSON.stringify(turns);
  for(const responses of [false,true]) for(const stream of [false,true]) {
    const cfg=new t.Settings(base,'gpt-6.3-astra',responses,stream);
    const payload=JSON.parse(t.bodyFor(cfg,turns,selection.context));
    const input=responses ? payload.input:payload.messages;
    assert.equal(input.length,42);
    assert.equal(input[0].role,'user');
    assert.equal(input[0].content,selection.context);
    assert.equal(input[1].content,'q15');
    assert.equal(input.at(-1).content,'讲讲二分查找');
    assert.equal(responses?payload.reasoning.effort:payload.reasoning_effort,'high');
    assert.equal(JSON.stringify(turns),before);
    assert(!t.bodyFor(cfg,turns).includes('Python'));
  }
});

scenario('transport with byte-level SSE and non-streaming refusals never saves refused content',async t=>{
  for(const [wire,refused] of [[successful('中文🌿'),false],
    [JSON.stringify({output:[{type:'message',content:[{type:'refusal',refusal:'拒答'}]}]}),true],
    [JSON.stringify({choices:[{message:{refusal:'拒答'}}]}),true]]) {
    const out=[];
    const task=new t.Transport(()=>{},(...v)=>out.push(v));
    task.start(new t.Settings(base,'demo',true,true),fixture,[new t.Turn('user','现在开始')], 'mock background');
    const evt=t.requests.at(-1);
    await deliver(evt,wire);
    assert.equal(evt.payload.input[0].content,'mock background');
    assert.equal(out.length,1);
    assert.equal(out[0][1],'');
    assert.equal(out[0][2],refused);
    assert.equal(out[0][0],refused?'拒答':'中文🌿');
    assert(evt.destroyed);
  }
});

scenario('a scope-specific preference stays out of unrelated questions and active key matches are never included', t=>{
  const db=t.store(); db.configure(true,true);
  saved(t,db,'以后讲算法都用 Java');
  assert.equal(db.prepare(base,'JavaScript 的闭包如何使用').selected.context,'');
  assert.equal(db.prepare(base,'二分之一加三分之一是多少').selected.context,'');
  assert(db.prepare(base,'二分查找').selected.context.includes('Java'));
  const marker='offline-value';
  saved(t,db,'昵称叫我 '+marker);
  assert(!db.prepare(base,'二分查找',marker).selected.context.includes(marker));
  assert(db.prepare(base,'二分查找').selected.context.includes(marker));
});

scenario('forget and change-of-preference routes do not intercept unrelated questions', t=>{
  assert.equal(t.localAction('忘记密码怎么办？').action,'chat');
  assert.equal(t.localAction('我不再用 Python 了').value,'Python');
  assert.equal(t.localAction('请清空所有记忆').action,'forget');
  assert.equal(t.localAction('记住我喜欢先给结论，然后解释原因。').question,'');
  const multiline=t.localAction('记住我的偏好\n验证码是样例');
  assert.equal(multiline.action,'save');
  assert(t.noteError(multiline.value));
});

scenario('removing the last entry while scoped recall is paused allows a fresh opt-in',t=>{
  const db=t.store();db.configure(true,true);
  saved(t,db,'我喜欢简短的回答');
  const reopened=t.store(base,false);
  assert(reopened.paused());
  assert(reopened.clear());
  assert(!reopened.paused());
  reopened.configure(true,false);
  saved(t,reopened,'我平时主要用 C++');
  assert.equal(t.store().snapshot().notes.length,1);
});

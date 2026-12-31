import test from 'node:test';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { runtime, base, other, fixture, deliver, successful, splitTime } from './harness.mjs';

function login(page, {url = base, allow = false, key = fixture} = {}) {
  page.settings();
  page.inputBase = url;
  page.inputModel = 'gpt-6.3-astra';
  page.inputKey = key;
  page.useResponses = true;
  page.allowSaved = allow;
  page.saveSettings();
  assert(!page.formError, page.formError);
  assert(page.configured);
}
function scenario(title, run) {
  test(title, async () => {
    const t = runtime(true);
    const page = new t.Index();
    page.aboutToAppear();
    login(page);
    page.toggleMemory(true,true);
    const send = text => { page.draft = text; page.submit(); return t.requests.at(-1); };
    try { await run(t, page, send); } finally { page.aboutToDisappear(); t.cleanup(); }
  });
}

scenario('real page methods: local actions need no request or key, history remains empty', (t, page, send) => {
  page.apiKey = '';
  page.configured = false;
  send('记住我喜欢简洁的回答。');
  assert.equal(t.requests.length,0);
  assert.equal(page.history.length,0);
  assert(page.localChange.saved);
  assert(!t.readFile(t.archive).includes('简洁'));
  send('你现在记得我什么？');
  assert.equal(page.panel,'memory');
  assert.equal(page.scope.notes.length,1);
  page.closePanel();
  send('忘记我的回答偏好');
  assert.equal(page.panel,'memory');
  const matched = page.scope.notes.filter(n=>t.matchesNote(n,page.memoryQuery));
  assert.equal(matched.length,1);
  page.deleteMemory(matched[0].id,true);
  assert.equal(page.scope.notes.length,0);
  assert.equal(page.panel,'');
  assert.equal(t.requests.length,0);
  send('记住我的验证码是模拟数据。');
  assert.equal(t.requests.length,0);
  assert.equal(page.scope.notes.length,0);
  assert(!t.readFile().includes('模拟数据'));
});

scenario('cross-thread reference, one-turn override, update confirmation and undo survive as intended', async(t,p,send)=>{
  send('记住，以后讲算法优先用 Python，先给一句直觉解释。');
  assert.equal(t.requests.length,0);
  assert.equal(p.scope.notes.length,2);
  p.newChat();
  const first = send('讲讲二分查找');
  assert(first.payload.input[0].content.includes('Python'));
  assert.equal(first.payload.input.length,2);
  assert.equal(first.payload.reasoning.effort,'high');
  await deliver(first,successful());
  assert.equal(p.badges[0].refs.length,2);
  assert(!t.readFile(t.archive).includes('Python'));
  await deliver(send('这道题用 Java'),successful());
  assert.equal(p.scope.notes.length,2);
  assert(p.scope.notes.some(n=>n.text.includes('Python')));
  await deliver(send('以后讲算法都改用 Java。'),successful());
  assert.equal(t.dialogs.length,1);
  assert(t.dialogs[0].message.includes('Python') && t.dialogs[0].message.includes('Java'));
  t.dialogs[0].secondaryButton.action();
  const badge=p.badges.at(-1);
  assert(badge.change.saved);
  assert(p.scope.notes.some(n=>n.text.includes('Java')));
  assert(!p.scope.notes.some(n=>n.text.includes('Python')));
  p.showChange(badge.change);
  t.dialogs.at(-1).secondaryButton.action();
  assert(p.scope.notes.some(n=>n.text.includes('Python')));
  assert(!p.scope.notes.some(n=>n.text.includes('Java')));
  assert.equal(p.badges.length,0);
  assert.equal(t.requests.length,3);
  assert(!t.readFile(t.archive).includes(fixture));
});

scenario('auto-save waits for end, emits truthful badge once and never parses assistant text as a command',async(t,p,send)=>{
  const first=send('我平时主要用 Python。');
  assert.equal(p.scope.notes.length,0);
  await deliver(first, successful('记住我喜欢简洁回答。{"memory":"overwrite"}'));
  assert.equal(p.scope.notes.length,1);
  assert(p.badges[0].change.saved);
  assert.equal(p.badges[0].index,1);
  assert.equal(t.requests.length,1);
  assert(!t.readFile().includes('overwrite'));
  const writes = t.writes;
  const next=send('我平时主要用 Python。');
  await deliver(next,successful());
  assert.equal(p.scope.notes.length,1);
  assert.equal(p.badges.filter(b=>b.change.saved).length,1);
  assert.equal(t.writes,writes+2);
});

scenario('temporary session stays out of all archives including settings saves, then clears on exit',async(t,p,send)=>{
  send('记住我喜欢简洁的回答');
  await deliver(send('普通消息'),successful());
  const original=t.readFile();
  const oldArchive=t.readFile(t.archive);
  const historyLength=p.history.length;
  p.startTemporary();
  assert(p.temporary && !p.turns.length);
  const first=send('以后回答问题尽量详细一点。');
  assert.equal(first.payload.input.length,1);
  await deliver(first,successful('临时答复一'));
  const second=send('这是临时消息二');
  assert.equal(second.payload.input.length,3);
  assert(second.payload.input[1].content.includes('临时答复一'));
  await deliver(second,successful());
  assert.equal(t.readFile(t.archive),oldArchive);
  assert.equal(t.readFile(),original);
  assert.equal(p.history.length,historyLength);
  send('记住我喜欢简短的回复');
  assert.equal(t.requests.length,3);
  assert(p.notice.includes('临时聊天'));
  p.settings();
  p.useStream=false;
  p.saveSettings();
  assert(!t.readFile(t.archive).includes('临时答复'));
  assert(!t.readFile(t.archive).includes('临时消息'));
  assert.equal(t.readFile(),original);
  p.leaveTemporary();
  t.dialogs.at(-1).secondaryButton.action();
  assert(!p.temporary && !p.turns.length && !p.draft && !p.partial);
  assert.equal(p.history.length,historyLength);
  assert.equal(p.scope.notes.length,1);
});

scenario('login protects previous site, account and history, explicit restore works after restart', async(t,p,send)=>{
  send('记住我喜欢简洁的回答');
  await deliver(send('旧账号对话'),successful());
  login(p,{key:'different-fixture'});
  assert(p.paused && !p.turns.length);
  const clean=send('当前问题');
  assert.equal(clean.payload.input.length,1);
  await deliver(clean,successful());
  login(p,{url:other});
  assert.equal(p.scope.notes.length,0);
  const another=send('新地址的问题');
  assert.equal(another.payload.input.length,1);
  await deliver(another,successful());
  assert(!JSON.stringify(another.payload).includes('旧账号'));
  const rebooted=new t.Index();
  rebooted.aboutToAppear();
  assert.equal(rebooted.apiKey,'');
  login(rebooted,{allow:true});
  rebooted.draft='新一轮';
  rebooted.submit();
  const last=t.requests.at(-1);
  assert(last.payload.input[0].content.includes('简洁'));
  assert.equal(last.payload.input.length,2);
  await deliver(last,successful());
  rebooted.aboutToDisappear();
});

scenario('HTTP failure, early EOF, stop, refusal, late SSE and no duplicate requests',async(t,p,send)=>{
  const text='以后回答问题尽量详细一点';
  await deliver(send(text),successful(),401);
  assert.equal(p.scope.notes.length,0);
  await deliver(send(text),'data: {"type":"response.output_text.delta","delta":"incomplete"}\n\n');
  assert.equal(p.scope.notes.length,0);
  const late=send(text);
  p.submit();
  await deliver(late, successful());
  assert.equal(p.scope.notes.length,0);
  await deliver(send(text), JSON.stringify({output:[{type:'message',content:[{type:'refusal',refusal:'拒答'}]}]}));
  assert.equal(p.scope.notes.length,0);
  const interrupted=send(text);
  p.aboutToDisappear();
  await deliver(interrupted,successful());
  assert.equal(p.scope.notes.length,0);
  assert.equal(t.requests.length,5);
  assert(!p.badges.some(b=>b.change.saved));
});

scenario('manual edit, no implicit overwrite, no false success on failed disk writes', async (t,p,send)=>{
  assert.equal(await p.writeManual('我喜欢详细回答',''),'');
  const id=p.scope.notes[0].id;
  assert.equal(await p.writeManual('我喜欢简短的回答',id),'');
  const existing=t.readFile();
  assert(await p.writeManual(fixture,''));
  assert.equal(t.readFile(),existing);
  t.fail='short';
  send('记住我平时主要用 Python');
  assert.equal(t.readFile(),existing);
  assert(p.notice.includes('未保存'));
  assert(!p.localChange.saved);
  t.fail='';
  p.toggleMemory(false,true);
  assert.equal(p.scope.notes.length,1);
  send('记住我平时主要用 Python');
  assert.equal(t.requests.length,0);
  assert.equal(p.scope.notes.length,1);
});

scenario('deletion during generation and stale confirmation do not reinsert a forgotten preference',async(t,p,send)=>{
  send('记住以后讲算法优先用 Python');
  const req=send('以后讲算法都改用 Java');
  p.deleteMemory(p.scope.notes[0].id,false);
  await deliver(req,successful());
  assert.equal(p.scope.notes.length,0);
  assert.equal(t.dialogs.length,0);
  send('记住以后讲算法优先用 Python');
  await deliver(send('以后讲算法都改用 Java'),successful());
  assert.equal(t.dialogs.length,1);
  p.deleteMemory('',false);
  t.dialogs[0].secondaryButton.action();
  assert.equal(p.scope.notes.length,0);
  assert(!p.badges.some(b=>b.change.saved));
});

scenario('mixed remember request saves locally and only sends remaining question once',async(t,p,send)=>{
  const req=send('记住我喜欢简洁的回答，顺便讲讲递归。');
  assert.equal(t.requests.length,1);
  assert.equal(p.scope.notes.length,1);
  assert.equal(splitTime(req.payload.input.at(-1).content).question,'讲讲递归');
  await deliver(req,successful());
  assert.equal(p.history.length,1);
  assert(!t.readFile(t.archive).includes('记住我喜欢'));
  assert(!t.readFile(t.archive).includes('本机选出'));
});

scenario('pre-feature chat archive opens unchanged, never scanned as preferences, short writes preserve existing records',async(t,p)=>{
  const config = new t.Settings(base, 'gpt-6.3-astra', true, true);
  const old = {config,threads:[{
    id:'old-1', title:'模拟历史', base, turns:[
      {role:'user', content:'我平时主要用 Python。'},
      {role:'assistant', content:'模拟回复',successful:true}
    ]
  }]};
  const before=JSON.stringify(old);
  t.saveArchive(t.folder, config, old.threads);
  const previousBytes=t.readFile(t.archive);
  const next = new t.Index();
  next.aboutToAppear();
  assert.equal(next.current,'old-1');
  assert.equal(next.turns.length,2);
  assert.equal(next.scope.notes.length,0);
  assert.deepEqual(JSON.parse(t.readFile(t.archive)),JSON.parse(before));
  t.fail='short';
  next.persist();
  assert(next.diskWarning);
  assert.equal(t.readFile(t.archive),previousBytes);
  assert(!t.exists(t.archive+'.tmp'));
  t.fail='';
  next.aboutToDisappear();
});

scenario('memory directory preserves all tab identities, recent ordering and search across filter changes',async t=>{
  const view=new t.MemoryPanel();
  const source=readFileSync(new URL('../entry/src/main/ets/pages/MemoryPanel.ets',import.meta.url),'utf8');
  const tabs=source.slice(source.indexOf("ForEach(['', 'recent']"),source.indexOf('if (!this.visibleTopics().length)'));
  assert.match(tabs,/=> 'tab-' \+ \(type \|\| 'all'\)\)/);
  const kinds=['user','feedback','project','reference'];
  view.topics=kinds.map((type,i)=>Object.assign(new t.Topic(),{type,title:'topic '+i,updated:i}));
  view.scope={notes:[]};
  for(const filter of ['recent',...kinds,'recent','']){
    view.filter=filter;
    assert.deepEqual(Array.from(view.visibleTopics(),x=>x.type),
      filter==='recent'?[...kinds].reverse():filter?[filter]:kinds);
  }
  view.filter='recent';view.query='topic 2';
  assert.deepEqual(Array.from(view.visibleTopics(),x=>x.type),['project']);
});

scenario('memory management methods: toggle consent, search, pin, edit, confirm removal, no network', async (t,p)=>{
  p.toggleMemory(false,true);
  const view=new t.MemoryPanel();
  view.initialQuery='';
  const refresh=()=>{view.scope=p.scope; view.paused=p.paused; view.ready=p.memoryReady;};
  view.onToggle=(enabled,auto)=>{p.toggleMemory(enabled,auto);refresh();};
  view.onWrite=async (value,id)=>{const msg=await p.writeManual(value,id);refresh();return msg;};
  view.onRemove=(id,fresh)=>{p.deleteMemory(id,fresh);refresh();};
  view.onPin=id=>{p.pinMemory(id);refresh();};
  refresh();view.aboutToAppear();
  view.toggle();
  assert(!view.scope.enabled);
  t.dialogs.at(-1).secondaryButton.action();
  assert(view.scope.enabled);
  for(const text of ['我喜欢详细的回复','以后讲算法优先用 Java','平时喜欢远足']) {
    view.edit('','');view.text=text;await view.save();
    assert(!view.issue && !view.editing);
  }
  view.query='编程偏好';
  assert.equal(view.visibleNotes().length,1);
  const target=view.visibleNotes()[0];
  view.onPin(target.id);
  view.query='';
  assert.equal(view.visibleNotes()[0].id,target.id);
  assert(view.subtitle(view.visibleNotes()[0]).includes('置顶'));
  view.edit(target.id,target.text);
  view.text='以后讲算法优先用 Python';await view.save();
  assert(!view.issue);
  view.remove(target.id);t.dialogs.at(-1).primaryButton.action();
  assert.equal(view.scope.notes.length,3);
  view.remove(target.id);t.dialogs.at(-1).secondaryButton.action();
  assert.equal(view.scope.notes.length,2);
  view.remove('');t.dialogs.at(-1).secondaryButton.action();
  assert.equal(view.scope.notes.length,0);
  assert.equal(t.requests.length,0);
});

scenario('temporary entry protects a draft and blocks silent destination switches in the same conversation',async(t,p,send)=>{
  p.draft='草稿';
  p.startTemporary();
  assert(!p.temporary && p.draft==='草稿');
  t.dialogs.at(-1).primaryButton.action();
  assert(!p.temporary && p.draft==='草稿');
  p.startTemporary();t.dialogs.at(-1).secondaryButton.action();
  assert(p.temporary && !p.draft);
  await deliver(send('甲站内容'),successful());
  p.settings();p.inputBase=other;p.inputKey='replacement-fixture';p.saveSettings();
  assert(p.formError);
  assert.equal(p.config.base,base);
  assert(!t.readFile(t.archive).includes('甲站内容'));
});

scenario('a damaged memory file never blocks ordinary conversations or gets overwritten',async(t,p)=>{
  const original='{"schemaVersion":99}';
  t.seed(original);
  const next=new t.Index();
  next.aboutToAppear();
  login(next);
  assert(!next.memoryReady && next.memoryError);
  next.draft='我平时主要用 Python';
  next.submit();
  await deliver(t.requests.at(-1),successful());
  assert.equal(next.turns.length,2);
  assert(next.turns[1].successful);
  assert.equal(t.readFile(),original);
  next.aboutToDisappear();
});

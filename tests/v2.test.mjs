import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, fixture, base, other, deliver, successful } from './harness.mjs';

async function setup(t, init) {
  const x = runtime(true,true);
  let page;
  t.after(()=>{page?.aboutToDisappear(); x.cleanup()});
  if (init) init(x);
  async function boot() {
    page?.aboutToDisappear();
    page = new x.Index();
    await page.aboutToAppear();
    return page;
  }
  async function connect(url=base, separate=false,key=fixture, original=false) {
    page.settings();
    Object.assign(page,{inputBase:url,inputModel:'local-model',inputKey:key,useResponses:true,
      remember:true,separate,returnDefault:original});
    await page.saveSettings();
    assert.equal(page.formError,'');
  }
  async function ask(prompt, reply='离线测试回答') {
    page.draft=prompt;
    const index=x.requests.length;
    await page.submit();
    const req=x.requests[index];
    assert.ok(req,'expected request, panel='+page.panel+' warning='+page.diskWarning);
    await deliver(req,successful(reply));
    assert.equal(page.writing,false);
    return req.payload;
  }
  const p = await boot();
  if (!init) {
    assert.ok(p.database);
    await connect();
    await p.toggleMemory(true,true,false);
    assert.ok(p.memory.enabled());
  }
  return {x,p,ask,boot,connect};
}
function pair(x,q,a='好的',time=Date.now()) {
  const user=new x.Turn('user',q), answer=new x.Turn('assistant',a);
  user.mode=answer.mode='ordinary';
  user.at=answer.at=time;
  answer.successful=true;
  return [user,answer];
}
function oldFiles(x) {
  const h=new x.Thread();
  h.base=base;
  h.turns=pair(x,'我叫小光');
  x.saveArchive(x.folder,new x.Settings(base,'model',true),[h]);
  const m=x.store();
  m.configure(true,true);
  m.apply(m.plan([new x.Suggestion('以后用中文回答','answer.language')],'manual'));
}
test('legacy migration verifies, removes JSON, restores profile and waits for explicit thread import',async t=>{
  const {p,x,boot}=await setup(t,oldFiles);
  assert.deepEqual(x.options,{name:'inkchat-v2.db',securityLevel:3,encrypt:true});
  assert.equal(p.turns.length,2);
  assert.equal(p.scope.summarize,false);
  assert.equal(p.history[0].turns.length,0);
  assert.equal(x.exists(),false);
  assert.equal(x.exists(x.archive),false);
  assert.equal(p.engine.backfill(8),0);
  assert.equal(p.scope.notes.length,1);
  assert.equal(p.engine.book.recent()[0].content,'以后用中文回答');
  assert.equal(p.engine.retriever.browse('projects','').length,0);
  assert.equal(p.engine.importHistory(p.current,fixture),1);
  assert.equal(p.engine.importHistory(p.current,fixture),0);
  assert.equal(p.engine.retriever.browse('recent','').length,0);
  assert.equal(p.engine.retriever.browse('projects','')[0].at,0);
  assert.equal(p.engine.summarizer.usage().pending,0);
  const reopened=await boot();
  assert.equal(reopened.scope.notes.length,1);
  assert.equal(reopened.engine.backfill(8),0);
  assert.equal(x.requests.length,0);
});
test('upgrade with no chats and one empty profile verifies inside one transaction and survives failed commit',async t=>{
  const {x,p,boot}=await setup(t,x=>{
    x.saveArchive(x.folder,new x.Settings(base,'model',true),[]);
    x.store().configure(true,true);
    x.fail='commit';
  });
  assert.ok(p.diskWarning);
  assert.equal(x.migrations,1);
  assert.ok(x.exists() && x.exists(x.archive));
  assert.equal(x.migrating,false);
  x.fail='';
  const restored=await boot();
  assert.equal(restored.diskWarning,'');
  assert.equal(restored.config.base,base);
  assert.equal(restored.scope.enabled,true);
  assert.equal(restored.scope.summarize,false);
  assert.equal(x.exists(),false);
  assert.equal(x.exists(x.archive),false);
  assert.equal((await boot()).scope.enabled,true);
  assert.equal(x.migrations,2);
  assert.equal(x.requests.length,0);
});
test('migration rollback on SQL error preserves original files and retries once',async t=>{
  const {p,x,boot}=await setup(t,x=>{oldFiles(x); x.sqlFail='INSERT INTO messages'});
  assert.equal(p.directory,'');
  assert.ok(p.diskWarning);
  assert.ok(x.exists() && x.exists(x.archive));
  x.sqlFail='';
  assert.equal((await boot()).turns.length,2);
  assert.equal((await boot()).turns.length,2);
});
test('ordinary facts persist across new chats, reopening, rotated key and model with no confirmation',async t=>{
  const {x,p,ask,connect,boot}=await setup(t);
  await ask('我叫小林');
  assert.equal(p.scope.notes[0].text,'我叫小林');
  p.newChat();
  const payload=await ask('我的名字是什么？');
  assert.match(payload.input[0].content,/小林/);
  assert.ok(p.turns[1].cost>0);
  assert.ok(!JSON.stringify(payload).includes('noteIds'));
  assert.equal(x.dialogs.length,0);
  await connect('https://EXAMPLE.test:443/v1/',false,'second-fixture-credential');
  assert.equal(p.scope.notes.length,1);
  const again=await boot();
  again.settings();again.inputModel='other-model';await again.saveSettings();
  assert.match((await ask('我叫什么？')).input[0].content,/小林/);
  assert.equal(again.history.length,3);
  assert.ok(again.engine.summarizer.usage().context>0);
});
test('isolated identity and different endpoint cannot retrieve or append to old thread',async t=>{
  const {p,ask,connect}=await setup(t);
  await ask('我叫小光');
  const id=p.current;
  await connect(other);
  assert.equal(p.history.length,0);
  await connect();
  assert.equal(p.history[0].id,id);
  await connect(base,true);
  assert.equal(p.history.length,0);
  assert.equal(p.scope.notes.length,0);
  assert.equal(p.database.readTurns(id).length,0);
  await p.toggleMemory(true,true,false);
  assert.equal((await ask('我叫什么？')).input.length,1);
  await connect(base,false,fixture,true);
  assert.equal(p.scope.notes[0].text,'我叫小光');
  p.settings();p.chosen=p.spaces[1];p.inputKey=fixture;await p.saveSettings();
  assert.equal(p.scope.notes.length,0);
  assert.equal(p.history.length,1);
  assert.notEqual(p.history[0].id,id);
});
test('habit takes three distinct conversations and loses support on deletion, manual notes survive',async t=>{
  const {x,p,ask}=await setup(t);
  await p.writeManual('我喜欢摄影','');
  for(let i=0;i<3;i++) {
    p.newChat();
    await ask('先说结论，再解释原理');
    await ask('先说结论，给我举个例子');
    assert.equal(p.scope.notes.length,i===2?2:1);
  }
  assert.equal(p.scope.notes[0].inferred,true);
  const id=p.current;
  p.deleteThread(id);
  x.dialogs.pop().secondaryButton.action();
  assert.equal(p.scope.notes.length,1);
  assert.equal(p.scope.notes[0].source,'manual');
  assert.equal(p.database.first('SELECT COUNT(*) FROM search_index WHERE mid LIKE ?',[id+'/%']),'0');
});
test('correct, undo, forget and clear prevent stale retrieval and re-indexing',async t=>{
  const {p,ask,boot}=await setup(t);
  await ask('我叫小宇');
  await ask('我叫小云');
  assert.equal(p.scope.notes[0].text,'我叫小云');
  p.undoChange(p.badges.at(-1).change);
  assert.equal(p.scope.notes[0].text,'我叫小宇');
  p.deleteMemory(p.scope.notes[0].id,false);
  p.newChat();
  assert.equal((await ask('我叫什么名字？')).input.length,1);
  p.deleteMemory('',true);
  const q=await boot();
  assert.equal(q.engine.backfill(100),0);
  assert.equal(q.scope.notes.length,0);
  assert.equal(q.engine.retriever.browse('projects','').length,0);
});
test('only the user statement in a search is indexed, temporary, disabled, failed and private turns stay out',async t=>{
  const {p,x,ask}=await setup(t);
  await ask('我叫小星');
  p.newChat();
  p.draft='上网查一下小雨的定义';
  await p.submit();
  const web=x.requests.at(-1);
  assert.equal(web.payload.tool_choice,'auto');
  await deliver(web,JSON.stringify({output:[{type:'function_call',call_id:'rain',name:'search_web',
    arguments:JSON.stringify({query:'小雨 降水量 定义'})}]}));
  assert.deepEqual(x.requests.at(-1).payload.input,[{role:'user',content:'小雨 降水量 定义'}]);
  await deliver(x.requests.at(-1), JSON.stringify({output:[{type:'web_search_call',status:'completed'},
    {type:'message',content:[{type:'output_text',text:'降水定义'}]}]}));
  await deliver(x.requests.at(-1),successful('需要进一步核实。'));
  assert.ok(p.turns.at(-1).search.completed);
  p.enterTemporary();
  assert.equal((await ask('我叫小文')).input.length,1);
  p.leaveTemporary();x.dialogs.pop().secondaryButton.action();
  await p.toggleMemory(false,true);
  assert.equal((await ask('我叫小风')).input.length,1);
  await p.toggleMemory(true,true,false);
  p.draft='我叫未完成';await p.submit();p.active.stop();
  await ask('不要记住，我叫小鱼');
  await ask('我的验证码是 123456');
  assert.equal(p.database.first('SELECT count(*) FROM episodes'),'2');
  assert.equal(p.scope.notes[0].text,'我叫小星');
  assert.equal(p.history.length,3);
  assert.equal(p.engine.summarizer.usage().pending,0);
});
test('date-specific tool lookup, navigation and ambiguous continuation without a forced chooser',async t=>{
  const {p,x,ask}=await setup(t);
  await p.toggleMemory(true,true,true);
  const d=new Date();d.setDate(d.getDate()-1);
  const h=new x.Thread();h.base=base;h.turns=pair(x,'墨聊安装失败，报错 9568320','需要签名',d.getTime());
  p.database.append(h);p.history=p.database.history();p.engine.backfill(10);
  p.draft='昨天我们聊了什么？'; await p.submit();
  const first=x.requests.at(-1);
  assert.doesNotMatch(JSON.stringify(first.payload.input),/9568320/);
  const history=query=>JSON.stringify({output:[{type:'function_call',name:'search_history',call_id:'h',
    arguments:JSON.stringify({query,limit:4})}]});
  await deliver(first,history('昨天'));
  const output=x.requests.at(-1).payload.input.at(-1).output;
  assert.match(output,/9568320/);assert.match(output,/需要签名/);
  await deliver(x.requests.at(-1),successful());
  p.explore('refs','',p.turns[1]);assert.equal(p.cards[0].thread,h.id);
  p.visitMemory(p.cards[0]);assert.equal(p.turns[0].content,h.turns[0].content);
  p.newChat();await ask('毕业论文暂定研究时间序列');
  p.newChat();p.draft='继续上次那个方案';await p.submit();
  assert.equal(p.panel,'');
  await deliver(x.requests.at(-1),history('最近'));
  const candidates=x.requests.at(-1).payload.input.at(-1).output;
  assert.match(candidates,/9568320/);assert.match(candidates,/时间序列/);
  await deliver(x.requests.at(-1),successful('是想继续墨聊，还是毕业论文？'));
  assert.equal(p.turns.length,2);
});
test('no extra summarization requests across batches, restarts or spaces',async t=>{
  const {x,p,boot,connect,ask}=await setup(t);
  for (const q of [p,undefined]) {
    const page=q || await boot();
    if(!q) await connect(other);
    await page.toggleMemory(true,true,true);
    const n=x.requests.length;
    for(let i=0;i<16;i++) await ask('墨聊决定采用离线路线，第'+i+'步');
    assert.equal(x.requests.length-n,16);
    assert.equal(page.database.first('SELECT COUNT(*) FROM memory_jobs'),'0');
    assert.equal(page.database.first("SELECT COUNT(*) FROM memory_usage WHERE kind='digest'"),'0');
    assert.equal(page.engine.retriever.card(page.current+'/0').digest,'');
  }
});
test('offline semantic matches complement keyword lookup and stay in the current space',async t=>{
  const {x,p,ask}=await setup(t);
  await ask('我明年计划去九寨沟徒步');
  p.newChat();
  await p.toggleMemory(true,true,true);
  x.embed=async ()=>[1,0,0];
  await p.engine.vectors.fill(1);
  const plan=await p.engine.prepare('旅行目的地选好了没？','',fixture,'',false);
  assert.match(plan.selected.context,/九寨沟/);
  assert.equal(x.requests.length,1);
});
test('manual correction supersedes old evidence, never sent to summarize after disabling',async t=>{
  const {p,ask}=await setup(t);
  await p.toggleMemory(true,true,true);
  await ask('我叫小雨');
  const id=p.scope.notes[0].id;
  assert.equal(p.engine.summarizer.usage().pending,0);
  assert.equal(await p.writeManual('我叫小秋',id),'');
  await p.toggleMemory(true,true,false);
  assert.equal(p.engine.summarizer.usage().pending,0);
  p.newChat();
  const req=await ask('我叫什么？');
  assert.match(req.input[0].content,/小秋/);
  assert.doesNotMatch(req.input[0].content,/小雨/);
  p.deleteMemory(id,true);
  assert.equal((await ask('我叫什么？')).input.length,1);
});
test('failed learning transaction stays pending and replays locally without a provider request',async t=>{
  const {p,x,ask}=await setup(t);
  x.sqlFail='INTO memories';
  await ask('我叫小黎');
  assert.equal(p.scope.notes.length,0);
  assert.equal(p.database.first('SELECT COUNT(*) FROM episodes'),'0');
  x.sqlFail='';
  assert.equal(p.engine.backfill(5),1);
  assert.equal(p.scope.notes[0].text,'我叫小黎');
  assert.equal(x.requests.length,1);
});
test('today and specific dates use local calendar, no recycled evidence after forgetting an episode',async t=>{
  const {x,p,ask}=await setup(t);
  await ask('墨聊项目先把签名修好');
  const day=new Date();
  const q=(day.getMonth()+1)+'月'+day.getDate()+'日';
  p.explore('search',q);
  assert.equal(p.cards.length,1);
  p.hideMemory(p.cards[0]);
  assert.equal(p.engine.backfill(10),0);
  assert.equal(p.engine.retriever.browse('search',q).length,0);
  assert.equal(p.database.readTurns(p.current).length,2);
  assert.equal(x.requests.length,1);
});
test('context budgets and 20-pair cap, metadata never on wire',async t=>{
  const {x,p}=await setup(t);
  const turns=[];
  for(let i=0;i<42;i++) turns.push(...pair(x,'问'.repeat(240),'答'.repeat(260)));
  turns.push(new x.Turn('user','当前'));
  const input=JSON.parse(x.bodyFor(p.config,turns,'记'.repeat(3000))).input;
  assert.ok(input.length<=42);
  assert.ok(input.slice(0,-1).reduce((a,b)=>a+x.tokenEstimate(b.content)+6,0)<=12000);
  assert.ok(input.every(m=>Object.keys(m).length===2));
  for (const q of ['你好','写代码','我的专业','继续上次那个方案','昨天聊了什么']) {
    const plan=await p.engine.prepare(q,'',fixture,'');
    assert.equal(plan.limit,800);assert.ok(plan.estimate<=800);
  }
});

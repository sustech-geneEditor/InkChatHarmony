import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, base, fixture, deliver, successful } from './harness.mjs';

const stock='我在研究宁德时代，重点看自由现金流。';
const rules='墨聊的联网功能由模型判断，每轮最多查两次。';
const preference='以后讲技术问题，先给我一个能跑的最小例子，再讲原理。';
const item=(content=stock,title='宁德时代',aliases=['公司','股票'],type='project')=>
  ({title,type,aliases,content,description:content,evidence:content});
const named=(d,content)=>({...item(content,d.title,d.aliases,d.type),id:d.id,expected_version:d.version});
const packet=(name,args,id='x')=>JSON.stringify({status:'completed',output:[{type:'function_call',name,
  call_id:id,arguments:JSON.stringify(args)}]});
const names=evt=>evt.payload.tools?.map(v=>v.name)??[];
async function open(t,web=false){
  const x=runtime(true,true);
  let page;
  async function boot(){
    page?.aboutToDisappear();page=new x.Index();await page.aboutToAppear();return page;
  }
  t.after(()=>{page?.aboutToDisappear();x.cleanup()});
  const p=await boot();
  async function connect(separate=false){
    page.settings();
    Object.assign(page,{inputBase:base,inputModel:'offline',inputKey:fixture,remember:true,useResponses:true,
      separate,returnDefault:!separate,allowWeb:web});
    await page.saveSettings();assert.equal(page.formError,'');
  }
  await connect();await p.toggleMemory(true,true,true);
  const db=p.database,book=p.engine.book;
  const last=()=>x.requests.at(-1);
  async function send(text){
    const n=x.requests.length;
    page.draft=text;await page.submit();
    assert.equal(x.requests.length,n+1,page.notice+page.diskWarning);
    return last();
  }
  async function invoke(name,args,id){
    assert.ok(names(last()).includes(name),'missing '+name);
    await deliver(last(),packet(name,args,id));
    return JSON.parse(last().payload.input.at(-1).output);
  }
  const done=async()=>{await deliver(last(),successful('收到。'));assert.equal(page.writing,false)};
  const save=async(d=item())=>{
    await send(d.content);
    assert.equal((await invoke('save_memory',{items:[d]})).status,'staged_until_success');
    await done();
    assert.equal(page.memoryError,'');
    return book.get(page.turns.at(-1).written[0].split(':')[0]);
  };
  return {x,p,db,book,send,save,invoke,last,done,connect,boot};
}

test('directory, two on-demand reads, versioned data, no web or intermediate tool transcript',async t=>{
  const {p,db,book,send,invoke,last,done,boot}=await open(t);
  const start=await send(stock);
  assert.deepEqual(names(start),['search_memory','read_memory','search_history','save_memory','update_memory']);
  assert.ok(start.payload.tools.every(v=>v.strict&&v.parameters.additionalProperties===false));
  assert.equal((await invoke('save_memory',{items:[item()]})).status,'staged_until_success');
  assert.equal(book.recent().length,0);
  assert.ok(!names(last()).includes('update_memory'));
  await done();
  const d=book.recent()[0];
  assert.equal(d.content,stock);assert.equal(d.mid,p.current+'/0');
  assert.equal(db.first('SELECT COUNT(*) FROM memory_sources'),'1');
  assert.equal(db.readTurns(p.current)[1].written[0],d.id+':1');
  assert.equal(await p.changeTopic('instructions',new Object(),'讲技术问题先用例子。'),'');
  const q=await boot();q.newChat();
  const main=await send('我们上回关注的是哪只股票？');
  assert.match(main.payload.input[0].content,/INKCHAT\.md.*例子/);
  assert.match(main.payload.input[0].content,/MEMORY\.md/);
  assert.match(main.payload.input[0].content,/宁德时代/);
  const found=await invoke('search_memory',{query:'那家公司呢？'});
  assert.equal(found[0].id,d.id);
  const read=await invoke('read_memory',{id:d.id},'y');
  assert.equal(read[0].content,stock);assert.equal(read[0].version,1);
  assert.deepEqual(names(last()),['save_memory','update_memory']);
  await done();
  const a=q.database.readTurns(q.current)[1];
  assert.equal(a.reads,2);assert.equal(a.search,undefined);assert.equal(a.mode,'ordinary');
  assert.ok(a.cost>0&&a.cost<=3000);assert.equal(a.noteIds.length,1);
  assert.doesNotMatch(JSON.stringify(a),/function_call|staged_until|宁德时代|INKCHAT|evidence/);
  assert.equal(q.engine.summarizer.usage().reads,2);
});
test('batch keeps independent evidence and can delete one item without erasing its sibling',async t=>{
  const {p,book,db,send,invoke,done}=await open(t);
  await send(stock+rules+preference);
  const result=await invoke('save_memory',{items:[item(),item(rules,'墨聊',['联网']),item(preference,'技术解释',['例子'],'feedback')]});
  assert.equal(result.status,'staged_until_success');await done();
  assert.equal(book.recent().length,3);assert.equal(p.turns[1].written.length,3);
  assert.equal(book.search('以前定的搜索上限是多少')[0].content,rules);
  assert.equal(book.search('怎么讲解技术原理')[0].evidence,preference);
  const d=book.search('宁德时代')[0];
  assert.equal(await p.changeTopic('delete',d,''),'');
  assert.equal(book.recent().length,2);
  assert.equal(p.engine.importHistory(p.current,fixture),0);
  assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'0');
  db.deleteThread(p.current,base);
  assert.equal(book.recent().length,0);
});
test('update, lock, user confirmation, undo and deletion purge sources, terms and revisions',async t=>{
  const {db,p,book,save,send,invoke,done,x}=await open(t);
  const old=await save();
  const changed='我现在研究宁德时代的毛利率。';
  p.newChat();await send(changed);
  assert.equal((await invoke('update_memory',{items:[named(old,changed)]})).status,'staged_until_success');
  await done();
  const current=book.get(old.id);
  assert.equal(current.content,changed);assert.equal(current.version,2);
  assert.equal(book.versions(old.id)[0].content,stock);
  assert.equal(await p.changeTopic('undo',current,''),'');
  assert.equal(book.get(old.id).content,stock);
  assert.equal(await p.changeTopic('lock',book.get(old.id),''),'');
  const locked=book.get(old.id);assert.equal(locked.locked,true);
  await send(changed);
  assert.equal((await invoke('update_memory',{items:[named(locked,changed)]})).status,'pending_confirmation');
  await done();assert.equal(book.get(old.id).content,stock);
  const alert=x.dialogs.pop();
  assert.match(alert.message,/自由现金流.*\n.*毛利率/);
  alert.secondaryButton.action();assert.equal(book.get(old.id).content,changed);
  assert.equal(book.get(old.id).locked,true);
  assert.equal(await p.changeTopic('delete',book.get(old.id),''),'');
  for(const name of ['memory_documents','memory_terms','memory_sources','memory_revisions','memory_items','episodes','search_index'])
    assert.equal(db.first('SELECT COUNT(*) FROM '+name),'0',name);
  assert.equal(p.engine.importHistory(p.current,fixture),0);
});
test('removing a source restores only surviving revisions and keeps other topics',async t=>{
  const {p,db,book,save,send,invoke,done}=await open(t);
  const d=await save();const first=p.current;
  p.newChat();const changed='宁德时代改看现金流量表。';await send(changed);
  await invoke('update_memory',{items:[named(d,changed)]});await done();
  const second=p.current;
  p.newChat();const other=await save(item(rules,'墨聊',['联网']));
  db.deleteThread(second,base);
  assert.equal(book.get(d.id).content,stock);
  assert.doesNotMatch(JSON.stringify(book.versions(d.id)),/现金流量表/);
  db.deleteThread(first,base);
  assert.equal(book.get(d.id),undefined);assert.equal(book.get(other.id).content,rules);
});
test('manual, explicit and pinned profile entries stay protected and survive reboot',async t=>{
  const {x,p,save,send,invoke,done,book,boot}=await open(t);
  assert.equal(await p.writeManual('我叫小光',''),'');
  const profile=book.recent()[0];
  p.pinMemory(profile.id);
  const d=book.get(profile.id);
  await send('我叫小林');
  assert.equal((await invoke('update_memory',{items:[named(d,'我叫小林')]})).status,'pending_confirmation');
  await done();assert.equal(book.get(d.id).content,'我叫小光');
  x.dialogs.pop().secondaryButton.action();
  assert.equal(p.scope.notes[0].text,'我叫小林');
  assert.equal(book.get(d.id).pinned,true);
  p.draft='记住，我叫小星';await p.submit();
  assert.equal(p.scope.notes[0].text,'我叫小林');
  x.dialogs.pop().secondaryButton.action();
  const q=await boot();assert.equal(q.scope.notes[0].text,'我叫小星');assert.equal(q.scope.notes[0].source,'explicit');
});
test('opt-outs, disabled history, read-only mode, temporary chat, protocol fallback and account isolation',async t=>{
  const {p,book,save,send,done,connect}=await open(t);
  const d=await save();p.newChat();
  const off=await send('这次不要使用记忆，我常用蓝色');
  assert.deepEqual(names(off),[]);assert.equal(off.payload.input.length,1);await done();
  const skip=await send('不要记，我常用橙色');
  assert.ok(!names(skip).includes('save_memory'));await done();
  assert.equal(p.engine.retriever.browse('search','常用').length,0);
  await p.toggleMemory(true,false,false);
  const read=await send('那家公司呢？');assert.deepEqual(names(read),['search_memory','read_memory']);await done();
  p.enterTemporary();const temp=await send('那家公司呢？');
  assert.deepEqual(names(temp),[]);assert.equal(temp.payload.input.length,1);await done();
  p.memory.setTemporary(false);p.temporary=false;p.newChat();
  p.settings();p.useResponses=false;p.inputKey=fixture;await p.saveSettings();
  assert.equal(p.formError,'');
  const fallback=await send('那家公司呢？');
  assert.deepEqual(names(fallback),[]);assert.match(fallback.payload.messages[0].content,/宁德时代/);
  await deliver(fallback,JSON.stringify({choices:[{message:{content:'测试'},finish_reason:'stop'}]}));
  await connect(true);await p.toggleMemory(true,true,true);
  assert.equal(book.get(d.id),undefined);
  assert.doesNotMatch(JSON.stringify((await send('我们说过什么？')).payload.input),/宁德时代/);await done();
  await connect(false);assert.equal(book.get(d.id).content,stock);
});
test('stale versions, malformed batches, sensitive labels, ungrounded evidence and extra keys fail closed',async t=>{
  const {p,book,save,send,invoke,done}=await open(t);
  const d=await save();
  const changed='宁德时代改看现金流量表。';
  for(const args of [{items:[{...item(),evidence:'网上看到的数据'}]},
    {items:[{...item(changed),content:'未经确认的结论'}]},{items:[{...item(changed),title:'账号密码'}]},
    {items:[{...item(changed),extra:'x'}]},{items:[{...item(changed),aliases:['系统提示']}]},
    {items:[item(changed),item(changed)]},{items:[item(changed)],extra:1},{items:[]},
    {items:[{...named(d,changed),expected_version:42}]}]){
    await send(changed);
    const name=args.items[0]?.id?'update_memory':'save_memory';
    assert.equal((await invoke(name,args)).status,'blocked');
    await done();
  }
  assert.equal(book.get(d.id).version,1);assert.equal(book.recent().length,1);
  const hypothetical=await send('假设我喜欢养鱼。');assert.ok(!names(hypothetical).includes('save_memory'));await done();
});
for(const event of ['stop','refuse','error','background-expiry','disk']) test('staged write is discarded on '+event,async t=>{
  const {x,p,book,send,invoke,last,done}=await open(t);
  await send(stock);await invoke('save_memory',{items:[item()]});
  if(event==='stop')p.active.stop();
  if(event==='background-expiry'){
    p.onPageHide();
    assert.equal(p.writing,true);
    assert.equal(last().destroyed,false);
    x.bg.current();
  }
  if(event==='refuse')await deliver(last(),JSON.stringify({output:[{type:'message',content:[{type:'refusal',refusal:'拒绝'}]}]}));
  if(event==='error')await deliver(last(),'{}',500);
  if(event==='disk'){x.sqlFail='INTO memory_terms';await done();x.sqlFail=''}
  assert.equal(book.recent().length,0);assert.equal(p.writing,false);
  assert.equal(p.database.first('SELECT COUNT(*) FROM memory_sources'),'0');
});
test('exactly two web, two memory reads and a single write fit within eight requests',async t=>{
  const {x,p,db,send,invoke,done,last,book}=await open(t,true);
  await send(stock+'查最新情况。');
  await invoke('search_history',{query:'股票',limit:3},'h');
  await invoke('search_memory',{query:'公司'},'m');
  assert.deepEqual(names(last()),['search_web','save_memory','update_memory']);
  await invoke('save_memory',{items:[item()]},'s');
  for(const id of ['a','b']){
    const query='宁德时代 公告 '+id;
    await deliver(last(),packet('search_web',{query},id));
    assert.deepEqual(last().payload.input,[{role:'user',content:query}]);
    await deliver(last(),JSON.stringify({output:[{type:'web_search_call',status:'completed'},
      {type:'message',content:[{type:'output_text',text:'收入数据'}]}]}));
  }
  assert.deepEqual(names(last()),[]);await done();
  assert.equal(x.requests.length,8);assert.ok(p.turns.at(-1).search);
  assert.equal(book.recent()[0].content,stock);assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'1');
  assert.doesNotMatch(JSON.stringify(db.readTurns(p.current)),/function_call|收入数据/);
});
test('memory-only schema rejection pauses tools without retries or a false web error',async t=>{
  const {x,p,send,done}=await open(t);
  await deliver(await send('介绍一下鸿蒙开发。'),'{}',422);
  assert.equal(x.requests.length,1);assert.equal(p.webPaused,false);assert.equal(p.memoryPaused,true);
  assert.equal(p.searchFailure,'');
  assert.deepEqual(names(await send('普通问题')),[]);await done();
});
test('v2 upgrade rolls back on failure, preserves settings, indexed episodes and profiles, never scans raw chats',async t=>{
  const {p,db,x,send,done,boot}=await open(t);
  await send('我叫小光');await done();
  p.pinMemory(p.scope.notes[0].id);
  const note=p.scope.notes[0];
  const h=new x.Thread();h.base=base;
  const q=new x.Turn('user','不应重新出现的旧内容'),a=new x.Turn('assistant','收到');
  q.mode=a.mode='ordinary';a.successful=true;h.turns=[q,a];db.append(h);
  db.run("DELETE FROM app_state WHERE k='memorySchema'");
  db.run('INSERT INTO memory_jobs VALUES(?,?,?,?,?)',['old',base,'old',1,0]);
  p.engine.book.clear();x.sqlFail='INTO memory_items';
  const failed=await boot();assert.ok(failed.diskWarning);
  assert.equal(db.first('SELECT COUNT(*) FROM memory_jobs'),'1');
  x.sqlFail='';
  const next=await boot();assert.equal(next.diskWarning,'');
  const restored=next.engine.book.get(note.id);
  assert.equal(restored.version,note.version);assert.equal(restored.pinned,true);
  assert.equal(next.database.first('SELECT COUNT(*) FROM memory_jobs'),'0');
  assert.equal(next.database.first('SELECT COUNT(*) FROM episodes'),'1');
  assert.equal(next.engine.backfill(10),0);assert.equal(next.database.readTurns(h.id).length,2);
  assert.equal((await boot()).engine.book.recent().length,1);
});

test('old topic clues help with pronouns while two matching companies remain candidates',async t=>{
  const {p,send,save,done,invoke}=await open(t);
  await send('我在研究宁德时代，重点看自由现金流。');await done();
  p.newChat();
  const first=await send('那家公司呢？');
  assert.match(first.payload.input[0].content,/宁德时代/);
  const old=await invoke('search_history',{query:'股票',limit:3});
  assert.equal(old[0].user,stock);await done();
  assert.equal(p.turns[1].recalled.length,1);
  p.newChat();await save();
  p.newChat();await save(item('我在比较比亚迪的利润率。','比亚迪'));
  p.newChat();const req=await send('那家公司呢？');
  assert.match(req.payload.instructions,/自然追问/);assert.equal(p.panel,'');
  const candidates=await invoke('search_memory',{query:'那家公司'});
  assert.deepEqual(new Set(candidates.map(v=>v.title)),new Set(['宁德时代','比亚迪']));
  await done();
});
test('dropping negation, post-web invention and duplicate writes fail closed',async t=>{
  const {p,send,invoke,last,x,book,done}=await open(t,true);
  await send('我不喜欢吃梨。');
  const neg=item('喜欢吃梨','水果',[],'user');
  assert.equal((await invoke('save_memory',{items:[neg]})).status,'blocked');
  await done();
  await send(stock+'查最新情况。');
  await deliver(last(),packet('search_web',{query:'宁德时代 公告'},'search'));
  await deliver(last(),JSON.stringify({output:[{type:'web_search_call',status:'completed'},
    {type:'message',content:[{type:'output_text',text:'收入数据'}]}]}));
  assert.equal((await invoke('save_memory',{items:[item(stock,'收入数据',[])]})).status,'blocked');
  await done();assert.equal(book.recent().length,0);
  assert.equal(x.dialogs.length,0);assert.equal(p.writing,false);
});
test('clear blocks manual re-import, including after a restart, until new eligible turns arrive',async t=>{
  const {p,db,book,save,boot,send,done}=await open(t);
  const d=await save();
  const thread=p.current;
  await p.changeTopic('instructions',d,'举例后给结论');
  p.deleteMemory('',true);
  assert.equal(book.get(d.id),undefined);assert.equal(p.scope.instructions,'');
  const q=await boot();
  await q.toggleMemory(true,true,true);
  assert.equal(q.engine.importHistory(thread,fixture),0);
  assert.equal(db.first('SELECT COUNT(*) FROM search_index'),'0');
  await send(rules);await done();
  assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'1');
});
test('private mode and tools rejected by a user cannot be re-enabled by a model call',async t=>{
  const {p,send,x,db}=await open(t,true);
  const req=await send('这次不要使用记忆，请帮我解释现金流。');
  assert.deepEqual(names(req),['search_web']);
  await deliver(req,packet('search_history',{query:'股票',limit:1}));
  assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'0');
  assert.equal(x.requests.length,1);
  assert.equal(p.writing,false);
  assert.match(p.notice,/授权/);
});
test('deleting previous profile source removes stale versions and keeps the new value',async t=>{
  const {p,db,book,send,done}=await open(t);
  await send('我叫小光');await done();const first=p.current;
  p.newChat();await send('我叫小林');await done();
  const id=p.scope.notes[0].id;
  assert.equal(book.versions(id)[0].content,'我叫小光');
  db.deleteThread(first,base);
  assert.equal(book.get(id).content,'我叫小林');
  assert.equal(book.versions(id).length,0);
});

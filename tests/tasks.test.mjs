import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, base, fixture, other, deliver, successful, flush, splitTime } from './harness.mjs';

const tool = (name, args, id='call') => JSON.stringify({status:'completed',output:[
  {type:'function_call',name,call_id:id,arguments:JSON.stringify(args)}
]});
const sse = text => 'data: '+JSON.stringify({type:'response.output_text.delta',delta:text})+'\n\n';
const question = req => splitTime((req.payload.input ?? req.payload.messages).at(-1).content).question;
const sleep = n => new Promise(resolve=>setTimeout(resolve,n));
const stream = async (evt,text) => {
  evt.dataReceive(new TextEncoder().encode(sse(text)).buffer);
  await sleep(95);
};
function scenario(title, run, options={}) {
  test(title, async t => {
    const x=runtime(true,true);
    let p;
    const boot=async(token='')=>{
      p?.aboutToDisappear();p=new x.Index();
      if(token)p.tasks.route(token);
      await p.aboutToAppear();await flush();
      assert.equal(p.diskWarning,'');
      return p;
    };
    t.after(()=>{p?.aboutToDisappear();x.cleanup()});
    const connect=async(url=base, separate=false,key=fixture)=>{
      p.settings();
      Object.assign(p,{inputBase:url,inputModel:'local-qa',inputKey:key,remember:options.remember!==false,
        useResponses:options.responses!==false,allowWeb:!!options.web,separate,returnDefault:!separate});
      await p.saveSettings();await flush();assert.equal(p.formError,'');
    };
    await boot();
    await connect();
    if(options.memory) await p.toggleMemory(true,true,true);
    const send=async (text,cut=false)=>{
      p.draft=text;await p.submit('',cut);await flush();
      return x.requests.at(-1);
    };
    const next=async (text)=>{p.newChat();return send(text)};
    const open=id=>p.selectThread(p.history.find(h=>h.id===id));
    const reply=async(evt, text='好的')=>{await deliver(evt,successful(text));await flush()};
    const manager=p.tasks,db=p.database;
    const last=()=>x.requests.at(-1);
    const data=()=>['chat_tasks','task_notifications','conversation_state','message_queue','messages','conversations','app_state']
      .map(table=>JSON.stringify(db.rows('SELECT * FROM '+table))).join('|');
    await run({x,p,manager,db,send,next,open,reply,last,connect,boot,data});
    assert.ok(!data().includes(fixture),'credential in DB');
  });
}
scenario('three parallel streams, a fourth waits and unrelated turns stay put',async({x,p,db,manager,send,next,reply,last})=>{
  const a=await send('A'),aid=p.current;
  const b=await next('B'),bid=p.current;
  const c=await next('C'),cid=p.current;
  await next('D');const did=p.current;
  assert.equal(manager.running(),3);
  assert.equal(x.requests.length,3);
  assert.deepEqual(db.readTurns(did),[]);
  assert.equal(p.queue[0].text,'D');
  await reply(b,'B1');
  assert.equal(question(last()),'D');
  assert.equal(manager.running(),3);
  assert.equal(p.current,did);
  await reply(c,'C1');await reply(a,'A1');await reply(last(),'D1');
  for(const [id,value] of [[aid,'A'],[bid,'B'],[cid,'C'],[did,'D']]){
    assert.deepEqual(db.readTurns(id).map(v=>v.content),[value,value+'1']);
  }
  assert.equal(db.archive().resumeId,did);assert.equal(p.unreadCount,3);
  assert.equal(manager.running(),0);
});
scenario('FIFO uses submission order across chats, including a busy first chat',async({x,p,send,next,reply,last})=>{
  const a=await send('A');await send('A2');
  const b=await next('B');const c=await next('C');await next('D');await next('E');
  await reply(a);assert.equal(question(last()),'A2');
  await reply(c);assert.equal(question(last()),'D');
  await reply(b);assert.equal(question(last()),'E');
  assert.equal(x.requests.length,6);
});
scenario('stopping one conversation cannot end another',async({p,send,next,manager,reply})=>{
  const a=await send('one'),id=p.current;const b=await next('two');
  manager.stop(id);assert(a.destroyed && !b.destroyed && p.writing);
  await reply(b);assert.equal(p.turns[1].successful,true);assert.equal(manager.running(),0);
});
scenario('task events carry no question, network or answer payload',async({manager,send,reply})=>{
  const events=[];const off=manager.events.listen(e=>events.push(e));
  await reply(await send('confidential-123'),'private-456');off();
  const length=events.length;manager.events.emit('unused','');
  assert.equal(events.length,length);
  assert(events.some(e=>e.kind==='begin') && events.some(e=>e.kind==='done'));
  assert.doesNotMatch(JSON.stringify(events),/confidential-123|private-456|Bearer/);
});
scenario('switching threads restores partial stream and never shows another answer',async({p,send,next,open,reply})=>{
  const a=await send('早上'),id=p.current;const b=await next('晚上'),other=p.current;
  await stream(a,'早上好');assert.equal(p.partial,'');open(id);assert.equal(p.partial,'早上好');
  await reply(b,'晚安');assert.equal(p.partial,'早上好');open(other);assert.equal(p.turns[1].content,'晚安');
  assert.equal(p.unreadCount,0);
});
scenario('queue uses latest completed turns at dispatch without appending pending prompts',async({p,x,send,reply,last,db})=>{
  const a=await send('one');await send('two');await send('three');assert.equal(x.requests.length,1);
  assert.equal(db.readTurns(p.current).length,1);assert.equal(p.queue.length,2);
  await reply(a,'answer1');
  const [first,answer]=db.readTurns(p.current);
  const {header}=splitTime(last().payload.input.at(-1).content);
  assert.deepEqual(last().payload.input.map(t=>t.content),
    [x.historyLabel(first)+'one',x.historyLabel(answer,first)+'answer1',header+'two']);
  await reply(last(),'answer2');assert.equal(question(last()),'three');assert.equal(last().payload.input.length,5);
  await reply(last(),'answer3');assert.equal(db.first('SELECT COUNT(*) FROM message_queue'),'0');
  assert.equal(db.first("SELECT COUNT(*) FROM chat_tasks WHERE state='done'"),'3');
});
scenario('editing and withdrawing by id keeps stable FIFO and checks sensitive text',async({p,send,manager,db,reply,last})=>{
  const a=await send('start');await send('edit me');await send('withdraw me');const [b,c]=p.queue;
  assert(!await manager.edit(p.current,b.id,fixture));assert(!await manager.edit(p.current,b.id,'   '));
  assert(await manager.edit(p.current,b.id,'new text'));assert(manager.withdraw(p.current,c.id));
  assert(!manager.withdraw(p.current,c.id));assert.equal(db.first('SELECT COUNT(*) FROM message_queue'),'1');
  await reply(a);assert.equal(question(last()),'new text');
  assert(!await manager.edit(p.current,b.id,'too late'));assert(!manager.withdraw(p.current,b.id));
});
scenario('editing to a private request revokes web and memory tools',async({p,send,manager,reply,last})=>{
  const a=await send('A');await send('B');const q=p.queue[0];
  assert(await manager.edit(p.current,q.id,'不要联网，也不要使用记忆。'));
  await reply(a);assert.equal(last().payload.tools,undefined);
},{web:true,memory:true});
scenario('ordinary stop preserves visible text, pauses queue and ignores late completion',async({x,p,send,reply,last,manager})=>{
  const a=await send('A');await send('B');await stream(a,'中途');await p.submit();
  assert.equal(p.turns[1].successful,false);assert.equal(p.queue.length,1);assert(p.pausedQueue);
  await reply(a,'late');assert.equal(x.requests.length,1);
  assert(await manager.continueQueue(p.current));assert.equal(question(last()),'B');
  assert.deepEqual(last().payload.input,[{role:'user',content:splitTime(last().payload.input[0].content).header+'B'}]);
});
for(const code of [401,429,500])scenario('HTTP '+code+' pauses only the affected queue',async({x,send,next,p,manager,reply,last})=>{
  const a=await send('A');await send('B');const id=p.current;const c=await next('C');
  await deliver(a,'{}',code);assert.equal(x.requests.length,2);assert(p.writing);assert(manager.state(id).queue.paused);
  await reply(c);assert(await manager.continueQueue(id));assert.equal(question(last()),'B');
});
scenario('A interrupted by D, D gets the visible fragment once, then B, C',async({x,p,send,reply,last,db})=>{
  const a=await send('问题A');await send('问题B');await send('问题C');await stream(a,'半截答案😀');
  const d=await send('插话D',true);
  assert(a.destroyed);assert.equal(x.requests.length,2);assert.match(question(d),/问题A.*\n.*半截答案😀.*\n.*插话D/);
  assert.equal(p.turns[1].interrupted,'cut');assert.equal(p.turns[2].content,'插话D');
  await reply(a,'不应该出现');assert.equal(x.requests.length,2);await reply(d,'更正好了');
  assert.equal(question(last()),'问题B');assert.doesNotMatch(JSON.stringify(last().payload),/半截答案|问题A|不应该出现/);
  await reply(last());assert.equal(question(last()),'问题C');await reply(last());
  assert.equal(db.readTurns(p.current).length,8);
  assert.equal(db.first("SELECT count(*) FROM chat_tasks WHERE state='cut'"),'1');
});
scenario('immediate correction before the first byte still includes the original question',async({p,send,reply,last})=>{
  await send('original');await send('change',true);
  assert.match(question(last()),/original/);assert.match(question(last()),/change/);
  assert.equal(p.turns[1].interrupted,'cut');
  await reply(last());assert.equal(p.turns.at(-1).successful,true);
});
scenario('interruption never forwards hidden reasoning, intermediate web or raw function arguments',async({send,last})=>{
  const evt=await send('查资料');
  await deliver(evt,JSON.stringify({output:[{type:'reasoning',id:'r',encrypted_content:'reasoning-secret'},
    {type:'function_call',name:'search_web',arguments:'{"query":"public-tool-only"}',call_id:'step'}]}));
  const web=last();await send('改一下',true);
  assert(web.destroyed);assert.doesNotMatch(JSON.stringify(last().payload),/public-tool-only|reasoning-secret|function_call_output/);
},{web:true});
scenario('a failed correction keeps the original B and C waiting',async({x,p,send,last})=>{
  await send('A');await send('B');await send('C');await send('D',true);await deliver(last(),'{}',401);
  assert.equal(x.requests.length,2);assert.deepEqual(p.queue.map(q=>q.text),['B','C']);assert(p.pausedQueue);
});
scenario('interruption also works with Chat Completions',async({send,last})=>{
  await send('旧要求');await send('新要求',true);
  assert(last().payload.messages);assert.match(question(last()),/旧要求/);assert.match(question(last()),/新要求/);
},{responses:false});
for(const [kind,text] of [['CJK','字'.repeat(3000)],['ASCII','abc '.repeat(4000)],['emoji','🦀'.repeat(5000)+'尾']]){
  test('interruption fragment budget and Unicode boundaries '+kind,()=>{
    const x=runtime();try{
      const value=x.interruptionText(text);assert(x.tokenEstimate(value)<=1500);
      assert(text.endsWith(value));assert(!/^[\uDC00-\uDFFF]/.test(value));assert(x.tokenEstimate(value)>=1498);
    }finally{x.cleanup()}
  });
}
scenario('queued message captures selected model even when default changes later',async({p,send,reply,last})=>{
  const a=await send('A');await send('B');
  p.settings();p.inputModel='changed';await p.saveSettings();
  assert.equal(p.config.model,'changed');await reply(a);assert.equal(last().payload.model,'local-qa');
});
scenario('deleting during generation cancels that task and removes all records and late replies',async({p,x,db,send,reply})=>{
  const a=await send('sensitive A');const id=p.current;await send('sensitive B');
  p.deleteThread(id);x.dialogs.at(-1).secondaryButton.action();await reply(a,'late');assert(a.destroyed);
  for(const table of ['chat_tasks','message_queue','conversation_state','task_notifications','messages']){
    assert.equal(db.first('SELECT COUNT(*) FROM '+table+' WHERE thread=?',[id]),'0');
  }
  assert.equal(db.first('SELECT COUNT(*) FROM conversations WHERE id=?',[id]),'0');
});
scenario('connection change requires confirmation and leaves old messages scoped',async({p,x,db,send,connect,manager})=>{
  const a=await send('A');await send('B');
  await connect(other,true,'second-fake');assert(!a.destroyed);assert.match(x.dialogs.at(-1).title,/停止/);
  x.dialogs.at(-1).secondaryButton.action();await flush();
  assert(a.destroyed);assert.equal(p.history.length,0);assert.equal(manager.running(),0);
  assert.equal(db.first('SELECT COUNT(*) FROM message_queue WHERE space=?',[base]),'1');
  assert.equal(x.requests.length,1);
});
scenario('a task without a valid owner is rejected before queue persistence',async({p,x,manager,db})=>{
  const q=new x.QueueMessage();q.thread='invalid';q.config=p.config;q.text='text';q.space='other';
  await assert.rejects(manager.enqueue(q,false,fixture));
  assert.equal(db.first('SELECT COUNT(*) FROM message_queue'),'0');assert.equal(x.requests.length,0);
});
scenario('a busy task in another thread cannot hijack the current blank chat',async({db,p,send,reply})=>{
  const evt=await send('A');p.newChat();p.draft='草稿';await reply(evt);
  assert.equal(p.current,'');assert.equal(p.draft,'草稿');assert.equal(p.turns.length,0);
  assert.equal(db.archive().resumeId,'');assert.equal(p.unreadCount,1);
});
scenario('per-thread drafts, anchor, offset and follow state survive a restart',async({p,x,send,next,reply,boot,open})=>{
  await reply(await send('hello'));const id=p.current;p.draft='draft A';p.follow=false;p.anchor=1;
  x.rect={y:-23,height:64};await reply(await next('different'));p.draft='draft B';const bid=p.current;await flush();
  open(id);assert.equal(p.draft,'draft A');assert.equal(p.follow,false);assert.equal(p.anchor,1);
  assert.equal(p.tasks.state(id).offset,-23);await flush();
  const q=await boot();assert.equal(q.current,id);assert.equal(q.draft,'draft A');
  open(bid);assert.equal(q.draft,'draft B');
});
scenario('scrolling to history suppresses auto-follow until 48vp or return action',async({p,x,send})=>{
  const a=await send('A');p.gestureScroll=true;p.listHeight=500;
  x.rect={height:149,y:400};p.trackScroll(-50);p.gestureScroll=false;assert(!p.follow);
  const old=x.bottoms;await stream(a,'long text');await sleep(50);assert.equal(x.bottoms,old);
  x.rect.height=148;p.gestureScroll=true;p.trackScroll(1);assert(p.follow);
  p.gestureScroll=false;p.bottom(true);await sleep(40);assert(x.bottoms>0);
});
scenario('stale vault draft lookup cannot overwrite newer text',async({p,x,manager,db})=>{
  let release;x.asset.wait=new Promise(resolve=>release=resolve);
  const first=manager.draft('','old');x.asset.wait=null;
  await manager.draft('','new');release();await first;
  assert.equal(db.first("SELECT draft FROM conversation_state WHERE thread='' AND space=?",[base]),'new');
});
scenario('prevent secret persistence in prompts, drafts, queue edits and streamed replies',async({p,manager,send,reply,data,db})=>{
  await manager.draft('',fixture);assert.equal(db.first("SELECT draft FROM conversation_state WHERE thread='' AND space=?",[base]),'');
  await send('token '+fixture);assert.match(p.notice,/阻止/);
  const a=await send('A');await send('B');assert.equal(await manager.edit(p.current,p.queue[0].id,'foo '+fixture),false);
  await stream(a,fixture);assert(!p.partial.includes(fixture));await reply(a,' safe');
  assert(!data().includes(fixture));assert(!p.turns[1].content.includes(fixture));
});
scenario('ability outlives a destroyed view and writes into its original thread',async({x,p,manager,send,reply,boot})=>{
  x.bindTasks(manager);
  const a=await send('A'),id=p.current;p.aboutToDisappear();assert(!a.destroyed);
  await reply(a,'survived');const next=await boot();
  assert.equal(next.tasks,manager);assert.equal(next.current,id);assert.equal(next.turns.at(-1).content,'survived');
  x.bindTasks();
});
scenario('immediate thread revisit during vault read shows the correct in-memory draft',async({p,x,send,reply,open})=>{
  await reply(await send('A'));const id=p.current;
  let release;x.asset.wait=new Promise(resolve=>release=resolve);
  p.draft='正在编辑';p.newChat();open(id);assert.equal(p.draft,'正在编辑');release();await flush();
});
scenario('temporary task, edits, queued text and draft never enter application storage',async({p,send,reply,last,manager,data,x})=>{
  p.startTemporary();assert(p.temporary);
  const a=await send('隐私问题甲');await send('隐私问题乙');await manager.draft(p.current,'隐私草稿');
  await reply(a,'隐私回答甲');p.onPageHide();await reply(last(),'隐私回答乙');
  assert(!data().includes('隐私'));assert.equal(x.notifications.length,0);
  p.onPageShow();p.leaveTemporary();x.dialogs.at(-1).secondaryButton.action();assert(!p.temporary);
  assert(!manager.states.has(x.TEMPORARY_ID));
});
scenario('ordinary work continues to learn while another chat is temporary',async({p,send,reply,db})=>{
  const a=await send('我叫小光');p.startTemporary();assert(p.temporary);
  await reply(a);assert(p.temporary && !p.turns.length);
  assert.equal(db.first('SELECT COUNT(*) FROM memory_documents'),'1');
},{memory:true});
scenario('out-of-order concurrent profile writes cannot roll back a newer name',async({p,send,next,reply})=>{
  const older=await send('我叫小光');const newer=await next('我叫小星');
  await reply(newer);await reply(older);
  assert.equal(p.scope.notes.length,1);assert.match(p.scope.notes[0].text,/小星/);
},{memory:true});
scenario('disable memory during a staged write prevents its confirmation, replay and later release',async({p,x,send,db,reply,last})=>{
  const text='我在研究宁德时代，重点看自由现金流。';
  const evt=await send(text);
  await deliver(evt,tool('save_memory',{items:[{title:'宁德时代',type:'project',aliases:['股票'],content:text,description:text,evidence:text}]}));
  assert.match(JSON.stringify(last().payload),/staged_until_success/);
  const followup=last();await p.toggleMemory(false,false);assert(followup.destroyed);
  await reply(followup);assert.equal(db.first('SELECT COUNT(*) FROM memory_documents'),'0');assert.equal(x.dialogs.length,0);
},{memory:true});
scenario('scope-specific memory commit during background is linked to the saved answer',async({p,send,db,reply,last,x})=>{
  const text='我在研究宁德时代，重点看自由现金流。';
  await deliver(await send(text),tool('save_memory',{items:[{title:'宁德时代',type:'project',aliases:['股票'],content:text,description:text,evidence:text}]}));
  p.onPageHide();await reply(last());assert.equal(db.first('SELECT COUNT(*) FROM memory_documents'),'1');
  assert.equal(db.readTurns(p.current)[1].written.length,1);assert.equal(x.notifications.length,1);
},{memory:true});
scenario('locked phone receives A, holds B until foreground even after screen lights up',async({x,p,manager,send,last,reply})=>{
  const a=await send('A');await send('B');p.onPageHide();manager.background.screenOff();
  x.asset.locked=true;await reply(a,'A finished');assert.equal(p.turns[1].content,'A finished');
  assert.equal(x.requests.length,1);assert.equal(x.notifications.length,1);assert(!manager.background.available());
  x.asset.locked=false;await flush();assert.equal(x.requests.length,1);p.onPageShow();await flush();
  assert.equal(question(last()),'B');assert.equal(x.requests.length,2);
});
scenario('a locked tool continuation reacquires vault only after returning',async({x,p,manager,send,last,reply})=>{
  const a=await send('查一个资料');p.onPageHide();manager.background.screenOff();const reads=x.asset.reads;
  await deliver(a,tool('search_web',{query:'公开数据'}));
  assert.equal(x.requests.length,1);assert.equal(x.asset.reads,reads);assert.equal(p.active.key,'');
  assert.equal(manager.state(p.current).active.stage,'suspended');
  p.onPageShow();await flush();assert.equal(x.requests.length,2);assert(x.asset.reads>reads);
  await deliver(last(),'{}',500);await reply(last(),'没有可核验的资料。');assert.equal(x.requests.length,3);
},{web:true});
scenario('screen goes off during an async vault read, never dispatch a delayed step',async({p,x,manager,send,reply})=>{
  const a=await send('A');await send('B');p.onPageHide();
  let release;x.asset.wait=new Promise(r=>release=r);
  await reply(a);manager.background.screenOff();release();await flush();
  assert.equal(x.requests.length,1);p.onPageShow();await flush();assert.equal(x.requests.length,2);
});
scenario('DEVICE_UNLOCKED denial while backgrounded holds queued prompts without issuing another request',async({x,p,send,reply,manager})=>{
  const a=await send('A');await send('B');p.onPageHide();x.asset.locked=true;
  await reply(a);assert.equal(x.requests.length,1);assert(manager.background.locked);
  x.asset.locked=false;p.onPageShow();await flush();assert.equal(x.requests.length,2);
});
scenario('power service detects screen-off even before the event subscriber',async({x,p,send,reply,manager})=>{
  const a=await send('A');await send('B');p.onPageHide();x.bg.active=false;
  await reply(a);assert.equal(x.requests.length,1);assert(manager.background.locked);
  x.bg.active=true;p.onPageShow();await flush();assert.equal(x.requests.length,2);
});
scenario('screen-off event latch is released only by foreground',async({x,manager})=>{
  await manager.background.observe();x.onScreen(null,{event:'off'});assert(manager.background.locked);
  x.onScreen(null,{event:'user-unlocked'});assert(manager.background.locked);
  manager.foregrounded();assert(!manager.background.locked);
});
scenario('a single transient grant covers three chats, releases once after notification work',async({x,p,send,next,reply,manager})=>{
  const a=await send('A'),b=await next('B'),c=await next('C');p.onPageHide();manager.backgrounded();
  assert.equal(x.bg.grants,1);await reply(a);await reply(c);assert.equal(x.bg.releases.length,0);
  await reply(b);assert.deepEqual(x.bg.releases,[1]);assert.equal(x.notifications.length,3);
  assert.equal(new Set(x.notifications.map(n=>n.id)).size,3);
});
scenario('background runs previously submitted queue and notifies once per answer',async({x,p,send,last,reply,manager,db})=>{
  const a=await send('A');await send('B');p.onPageHide();await reply(a,'private first');
  assert.equal(question(last()),'B');await reply(last(),'private second');assert.equal(x.notifications.length,2);
  assert.doesNotMatch(JSON.stringify(x.notifications),/private first|private second|local-qa|example.test/);
  assert.equal(manager.unread().length,2);
  assert.equal(db.first("SELECT count(*) FROM task_notifications WHERE delivery='published'"),'2');
  const first=x.notifications[0], second=x.notifications[1];
  assert.notEqual(first.wantAgent.requestCode,second.wantAgent.requestCode);assert(first.tapDismissed);
  assert.equal(first.content.normal.title,'有一条新回复');assert(!first.distributedOption.isDistributed);
});
scenario('foreground task completion in a different chat creates only an envelope',async({x,p,send,reply,manager})=>{
  const a=await send('A');const id=p.current;p.newChat();await reply(a);assert.equal(x.notifications.length,0);
  assert.equal(manager.unread().length,1);p.envelope();assert.equal(p.current,id);assert.equal(manager.unread().length,0);
});
scenario('multiple unread answers open the task desk',async({p,send,next,reply})=>{
  const a=await send('A'),b=await next('B');p.newChat();await reply(a);await reply(b);
  p.envelope();assert.equal(p.panel,'tasks');assert.equal(p.taskRows.length,2);
});
for(const event of ['denied','throttled','muted','quiet'])scenario('notification '+event+' still leaves unread state',async({x,p,manager,send,reply})=>{
  if(event==='denied')x.permission=false;
  if(event==='throttled')x.throttle=true;
  if(event==='muted')manager.notifications.options.enabled=false;
  if(event==='quiet')Object.assign(manager.notifications.options,{quiet:true,fromHour:1,toHour:1});
  const a=await send('A');p.onPageHide();await reply(a);
  assert.equal(x.notifications.length,0);assert.equal(manager.unread().length,1);
});
scenario('summary is opt-in and limited, system settings can be opened',async({x,p,manager,send,reply})=>{
  manager.notifications.options.summary=true;const a=await send('A');p.onPageHide();await reply(a,'字'.repeat(100));
  assert.equal(x.notifications[0].content.normal.text.length,68);
  await manager.notifications.settings();assert(x.openedSettings);
});
scenario('deep link restores the original answer across a cold restart and does not jump to the bottom',async({p,x,send,reply,last,boot})=>{
  const a=await send('A'),id=p.current;await send('B');p.newChat();p.onPageHide();
  await reply(a,'first');await reply(last(),'second');
  const token=x.notifications[0].wantAgent.wants[0].parameters.inkReply;
  const fresh=await boot();fresh.tasks.route(token);await sleep(85);
  assert.equal(fresh.current,id);assert.equal(x.pos,1);assert(!fresh.follow);assert.equal(fresh.unreadCount,1);
});
scenario('deletion invalidates notification targets and cancels outstanding system notices',async({p,x,manager,send,reply,db})=>{
  const a=await send('A');const id=p.current;p.newChat();p.onPageHide();await reply(a);
  p.onPageShow();const token=x.notifications[0].wantAgent.wants[0].parameters.inkReply;
  p.deleteThread(id);x.dialogs.at(-1).secondaryButton.action();manager.route(token);
  assert.equal(p.current,'');assert.equal(db.first('SELECT COUNT(*) FROM task_notifications'),'0');
  assert(x.cancelled.includes(x.notifications[0].id));
});
scenario('negotiated 15-second threshold stops new requests without dropping the finished answer',async({x,p,send,manager,reply})=>{
  const a=await send('A');await send('B');p.onPageHide();x.bg.nowLeft=14999;
  await reply(a);assert.equal(x.requests.length,1);assert(p.turns[1].successful);
  assert.equal(manager.state(p.current).active.stage,'suspended');p.onPageShow();await flush();assert.equal(x.requests.length,2);
});
scenario('foreground-only credentials are cleared and cannot be used to drain a queue in background',async({x,p,manager,send,reply})=>{
  const a=await send('A');await send('B');p.onPageHide();assert.equal(manager.sessionKey,'');assert.equal(p.apiKey,'');
  await reply(a);assert(p.turns[1].successful);assert.equal(x.requests.length,1);assert(p.pausedQueue);
},{remember:false});
scenario('grant denial preserves partial answer and prevents silent re-send',async({x,p,send,db})=>{
  const a=await send('A');await stream(a,'已收到部分');x.bg.fail=true;p.onPageHide();assert(a.destroyed);
  const turns=db.readTurns(p.current);assert.equal(turns[1].content,'已收到部分');assert.equal(turns[1].successful,false);
  p.onPageShow();await flush();assert.equal(x.requests.length,1);
});
scenario('stale expiry callback after foreground cannot cancel active task',async({x,p,send,reply})=>{
  const a=await send('A');p.onPageHide();const old=x.bg.current;p.onPageShow();old();
  assert(!a.destroyed);await reply(a);assert.equal(p.turns[1].successful,true);assert.equal(x.bg.releases.length,1);
});
scenario('background with no work consumes no quota',async({x,p})=>{
  p.onPageHide();assert.equal(x.bg.grants,0);p.onPageShow();assert.deepEqual(x.bg.releases,[]);
});
scenario('process death pauses the queue, marks ambiguous request and retains a single checkpoint',async({x,p,manager,send,db,boot,last,reply})=>{
  const a=await send('A');await stream(a,'半截');await send('B');await send('C');const id=p.current;
  const next=await boot();assert(a.destroyed);assert.equal(x.requests.length,1);
  assert.equal(next.current,id);assert.equal(next.unknown,0);assert.equal(next.turns[1].content,'半截');
  assert.equal(next.turns[1].successful,false);assert(!await next.tasks.continueQueue(id));
  assert.equal(db.first("SELECT count(*) FROM chat_tasks WHERE state='unknown'"),'1');
  const again=await boot();assert.equal(again.turns.length,2);assert.equal(x.requests.length,1);
  again.resolveUnknown(false);assert.equal(x.requests.length,1);
  assert(await again.tasks.continueQueue(id));assert.equal(question(last()),'B');await reply(last());
  assert.equal(question(last()),'C');assert.equal(x.requests.length,3);
});
scenario('unknown request returns to draft only when explicitly selected',async({x,p,send,boot})=>{
  await send('important');const next=await boot();assert.equal(next.unknown,0);
  next.resolveUnknown(true);assert.equal(next.draft,'important');assert.equal(x.requests.length,1);
});
scenario('transaction failure while dequeuing rolls back user message and HTTP start',async({x,p,send,db,manager})=>{
  x.sqlFail='INSERT INTO chat_tasks';await send('A');
  assert.equal(x.requests.length,0);assert.equal(db.readTurns(p.current).length,0);
  assert.equal(db.first('SELECT count(*) FROM message_queue'),'1');assert(p.pausedQueue);
  x.sqlFail='';assert(await manager.continueQueue(p.current));assert.equal(x.requests.length,1);
});
scenario('failed terminal transaction does not commit an answer or start the next message',async({x,p,send,db,reply,boot})=>{
  const a=await send('A');await send('B');x.sqlFail='UPDATE chat_tasks SET state=';
  await reply(a);assert.equal(db.readTurns(p.current).length,1);assert.equal(x.requests.length,1);
  assert.equal(db.first("SELECT count(*) FROM chat_tasks WHERE state='running'"),'1');
  x.sqlFail='';const fresh=await boot();assert.equal(fresh.unknown,0);assert.equal(x.requests.length,1);
});
scenario('migration is transactional and idempotent on a 3.0 archive',async({x,p,send,db,reply,boot})=>{
  await reply(await send('saved'),'original');const id=p.current;
  db.run("DELETE FROM app_state WHERE k='taskSchema'");
  db.run('DROP TABLE pet_preferences');x.sqlFail='CREATE TABLE IF NOT EXISTS pet_preferences';
  const failed=new x.Index();await failed.aboutToAppear();assert(failed.diskWarning);
  assert.equal(db.first("SELECT v FROM app_state WHERE k='taskSchema'"),'');
  x.sqlFail='';const fresh=await boot();assert.equal(fresh.current,id);
  assert.equal(fresh.turns[1].content,'original');assert.equal(db.first("SELECT v FROM app_state WHERE k='taskSchema'"),'1');
  assert.equal((await boot()).turns.length,2);
});
scenario('quiet hours support midnight wrap and same-day ranges',async({x})=>{
  const opts=new x.NotificationOptions();opts.quiet=true;
  assert(x.quietAt(opts,22));assert(x.quietAt(opts,0));assert(!x.quietAt(opts,8));
  opts.fromHour=12;opts.toHour=14;assert(x.quietAt(opts,12));assert(!x.quietAt(opts,14));
});
scenario('opening the first notification on cold start leaves the second unread in the resumed chat',async({p,x,send,last,reply,boot})=>{
  const a=await send('one'),id=p.current;
  await send('two');p.onPageHide();await reply(a,'first answer');await reply(last(),'second answer');
  const token=x.notifications[0].wantAgent.wants[0].parameters.inkReply;
  const fresh=await boot(token);await sleep(85);
  assert.equal(fresh.current,id);assert.equal(x.pos,1);assert.equal(fresh.follow,false);
  assert.deepEqual(fresh.tasks.unread().map(l=>l.pos),[3]);
  assert.equal(fresh.unreadCount,1);
});
scenario('a cold notification from a different thread cannot mark the resume thread read',async({p,x,send,next,reply,boot})=>{
  const a=await send('one'),aid=p.current,b=await next('two'),bid=p.current;
  p.onPageHide();await reply(a);await reply(b);
  const token=x.notifications[0].wantAgent.wants[0].parameters.inkReply;
  const fresh=await boot(token);
  assert.equal(fresh.current,aid);assert.deepEqual(fresh.tasks.unread().map(l=>l.thread),[bid]);
});
scenario('first submission clears the empty-chat draft before context preparation, not after a new draft',async({p,x,manager})=>{
  const previous='waiting for local context';
  await manager.draft('',previous);
  let release;
  const ready=new Promise(resolve=>release=resolve);
  const original=manager.engine.prepare.bind(manager.engine);
  manager.engine.prepare=async(...args)=>{await ready;return original(...args)};
  p.draft=previous;
  const sending=p.submit();await flush();
  const id=p.current;assert(id&&p.writing);
  p.newChat();const blank=p.draft;p.draft='second draft';
  await manager.draft('',p.draft);release();await sending;
  assert.equal(blank,'');assert.equal(manager.state('').draft,'second draft');assert.equal(p.draft,'second draft');
  assert.equal(x.requests.length,1);
},{memory:true});
scenario('chat memory disclosure and its overhead area cannot become a resting platform',async({p,x,manager})=>{
  p.screenWidth=360;p.composerY=680;p.listHeight=548;p.extraHeight=0;
  p.turns=[new x.Turn('user','test'),new x.Turn('assistant','reply')];
  Object.assign(p.turns[1],{cost:46,reads:1,written:['demo']});
  p.scroller.getItemRect=i=>i===0?{y:10,height:56}:{y:186,height:171};
  p.updateField();
  let field=p.petField;
  assert.equal(field.badges.length,1);
  const badge=field.badges[0];assert(badge.y<=246-72);
  assert(badge.y+badge.height>=246+70);
  assert(!field.platforms.some(r=>Math.abs(r.y-246)<8));
  manager.pet.layout(field.width,field.floor,field.blocked,field.platforms,field.badges);
  const b=manager.pet.body;
  b.avoid=false;assert(!b.safe(126,246-72));assert(!b.safe(126,246+35));assert(b.safe(126,b.bottom()));
  for(const side of ['left','right']){
    p.petPrefs.dock=side;manager.pet.settings.dock=side;p.updateField();
    field=p.petField;assert(!field.badges[0].overlaps(side==='left'?0:b.right(),246,b.size));
  }
});
scenario('local memory confirmations and queue controls are above the composer landing zone',async({p,manager})=>{
  p.screenWidth=360;p.composerY=690;p.extraHeight=92;p.localChange.saved=true;p.updateField();
  const field=p.petField;
  const b=manager.pet.body;manager.pet.layout(field.width,field.floor,field.blocked,field.platforms,field.badges);
  assert(!b.safe(125,690-72-92-72));assert(!b.safe(125,690-72-52));assert(b.safe(125,b.bottom()));
  p.gestureScroll=true;p.updateField();assert(p.petField.scrolling);
});

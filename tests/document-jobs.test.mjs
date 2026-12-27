import test,{after} from 'node:test';
import assert from 'node:assert/strict';
import {runtime,deliver,successful,fixture,splitTime} from './harness.mjs';
import {setup,file,allCounts,lastText,settle} from './file-fixtures.mjs';

const f=runtime();after(()=>f.cleanup());
for(const q of ['全文阅读','请通读这本书','概括全文','阅读整份报告','从头到尾检查代码','逐页总结这本书',
  '看完整本书','请分析全部内容','把这本书读完','全文翻译','帮我分析整篇论文','请完整阅读','把整份资料读完','帮我把每一页都看完',
  'read this entire book','Review the whole chapter','summarize all pages','read every page']){
  test('requires a reading estimate for '+q,()=>assert(f.fullReading(q),q));
}
for(const q of ['','分析第2页','第一章写了什么','找一下这个定义','大概介绍这份报告','不用通读，只看第 3 页','不要全文阅读',
  '无需逐页分析','请不要读完整本，只看摘要','summarize p.23','Do not read the entire book','不要看整本书']){
  test('no batch charges for '+(q||'blank attachment turn'),()=>assert(!f.fullReading(q),q));
}

const chapter=(k,n=4500)=>'第'+k+'章\n'+('x'.repeat(n))+'\nchapter_marker_'+k;
const book=async(t,count=3,options={})=>{
  const ctx=await setup(t,options);
  ctx.x.media.pages=Array.from({length:count},(_,i)=>chapter(i+1));
  const obj=await ctx.add('教材.pdf','simulated pdf body');
  return {...ctx,obj};
};
test('preflight measures pages entirely on device, total matches actual HTTP count',async t=>{
  const {p,x,m,db,send,approve,reply,last,scratch}=await book(t);
  await send('请通读这本书');assert.equal(x.requests.length,0);assert.equal(p.current,'');assert.equal(x.dialogs.length,1);
  assert.match(x.dialogs[0].message,/共 4 次/);assert.match(x.dialogs[0].message,/费用/);
  await approve();assert.equal(x.requests.length,1,p.notice);assert.equal(m.running(),1);
  for(let i=0;i<3;i++){
    const r=last(),payload=JSON.stringify(r.payload);
    assert.match(payload,new RegExp('chapter_marker_'+(i+1)));
    assert.equal(r.payload.store,false);assert(!r.payload.tools);
    assert(!payload.includes('simulated pdf body'));assert(!payload.includes('chapter_marker_'+(i+2)));
    await reply('摘要 '+(i+1)+' [F'+(i+1)+']');assert.equal(x.requests.length,i+2,p.notice);
    assert.equal(db.readTurns(p.current).length,1);assert.equal(p.partial,'');
  }
  assert.equal(allCounts(db).document_parts,3);assert.match(lastText(last())[0].text,/摘要 3/);
  await reply('全书结论 [F3] 和 [F1]。');assert.equal(p.turns.length,2);assert(p.turns[1].successful);
  assert.deepEqual(p.turns[1].fileCitations.map(c=>c.page),[3,1]);assert.equal(x.requests.length,4);
  assert.equal(allCounts(db).document_jobs,0);assert.equal(allCounts(db).document_parts,0);assert.equal(m.running(),0);
  assert.deepEqual(scratch(),[]);
});
test('declining estimate preserves the draft, without creating a job or consuming credits',async t=>{
  const {p,x,db,send}=await book(t);
  await send('总结全文');x.dialogs.at(-1).primaryButton.action();assert.equal(x.requests.length,0);
  assert.equal(p.draft,'总结全文');assert.equal(p.fileCards.length,1);assert.equal(allCounts(db).document_jobs,0);
});
test('an old estimate cannot be accepted on a changed draft',async t=>{
  const {p,x,send,approve}=await book(t);await send('总结全文');p.draft='读第二页';await approve();assert.equal(x.requests.length,0);
});
test('short one-request full reading asks before its one final request',async t=>{
  const {p,x,send,reply,approve}=await book(t,1);await send('总结全文');
  assert.equal(x.dialogs.length,1);assert.equal(x.requests.length,0);await approve();assert.equal(x.requests.length,1);await reply('摘要 [F1]');
  assert.equal(p.turns[1].fileCitations[0].page,1);
});
test('ordinary file-only analysis is never an implicit multi-call book job',async t=>{
  const {x,p,send,reply,db}=await book(t,15);await send();assert.equal(x.requests.length,1);assert.equal(x.dialogs.length,0);
  assert.equal(allCounts(db).document_jobs,0);await reply();assert(!p.bookStatus);assert.equal(x.requests.length,1);
});
test('batching joins short adjacent pages while respecting new chapters',async t=>{
  const {p,x,m}=await book(t,5);x.media.pages=['Introduction and title','small body on page two','small body also on page three','第2章 本章的内容非常重要。','section continuation'];
  const plan=await x.planReading(m.reader,'',m.state('').files,()=>true,()=>{});
  assert.equal(plan.reads,2);assert.equal(plan.batches[0].last,3);assert.equal(plan.batches[1].first,4);
  assert.equal(x.readingEvidence(plan).points.length,5);
});
test('very dense PDF pages are split without dropping a surrogate pair or reordering evidence',async t=>{
  const {x,m}=await book(t,2);const first='a'.repeat(9999)+'🦑'+'b'.repeat(7050);
  x.media.pages=[first,'another page with content'];
  const plan=await x.planReading(m.reader,'',m.state('').files,()=>true,()=>{});
  assert.equal(plan.reads,3);const parts=[];
  for(let n=0;n<2;n++){
    const packet=await x.readBatch(m.reader,'',plan,n,'全文阅读',()=>true,()=>{});
    parts.push(packet.text.split('\n')[2]);assert(!/[\ud800-\udbff]$/.test(parts.at(-1)));
  }
  assert.equal(parts.join(''),first);assert.deepEqual(x.readingEvidence(plan).points.map(p=>p.page),[1,1,2]);
});
test('many chapters get bounded fan-in and no duplicate or missing child summaries',async t=>{
  const {x,m}=await book(t,68);const plan=await x.planReading(m.reader,'',m.state('').files,()=>true,()=>{});
  assert.equal(plan.reads,68);assert.equal(plan.batches.length,80);assert.equal(plan.batches.at(-1).kind,'answer');
  const children=[];
  for(let i=plan.reads;i<plan.batches.length;i++){
    const b=plan.batches[i];assert(b.last-b.first<8 && b.last<i);
    for(let j=b.first;j<=b.last;j++)children.push(j);
  }
  assert.deepEqual(children,Array.from({length:79},(_,i)=>i));
});
test('a paused job yields its chat slot and waits for explicit resume',async t=>{
  const {x,m,p,send,approve,reply,last,db}=await book(t);await send('通读全文');await approve();
  m.pauseReading(p.current);assert(p.bookPausing);await reply('batch1 [F1]');
  assert.equal(x.requests.length,1);assert.equal(m.running(),0);assert(p.bookPaused);assert.equal(allCounts(db).document_parts,1);
  await p.continueBook();await settle();assert.equal(x.requests.length,2,p.notice);assert.match(lastText(last())[0].text,/chapter_marker_2/);
  m.stopReading(p.current);assert(last().destroyed);assert.equal(m.running(),0);assert.equal(allCounts(db).document_jobs,0);
});
test('a paused job survives restart and skips charged completed pages',async t=>{
  const {x,m,p,send,approve,reply,boot,last}=await book(t);await send('通读全文');await approve();
  m.pauseReading(p.current);await reply('batch1 [F1]');const next=await boot();assert(next.bookPaused);
  assert.equal(next.unknown,-1);assert.equal(x.requests.length,1);await next.continueBook();await settle();
  assert.equal(x.requests.length,2,next.notice);assert.match(lastText(last())[0].text,/chapter_marker_2/);
  await reply('batch2 [F2]');await reply('batch3 [F3]');await reply('全文完成 [F3]');assert.equal(next.turns.length,2);
  assert.equal(next.turns[1].fileCitations[0].page,3);
});
test('process recovery with an in-flight batch refuses blind retries',async t=>{
  const {x,send,approve,reply,boot,last}=await book(t);await send('通读全文');await approve();
  await reply('batch one');assert.equal(x.requests.length,2);const p=await boot();
  assert(p.bookPaused);assert.equal(p.unknown,-1);assert(p.tasks.state(p.current).job.unknown);
  assert(!await p.tasks.resumeReading(p.current));await p.continueBook();assert.equal(x.requests.length,2);
  assert.match(x.dialogs.at(-1).message,/重复计费/);await approve();assert.equal(x.requests.length,3);
  assert.match(lastText(last())[0].text,/chapter_marker_2/);
});
test('screen off allows in-flight receipt but prevents another page until foreground',async t=>{
  const {x,p,m,send,approve,reply}=await book(t);
  await send('全文阅读');await approve();p.onPageHide();m.background.screenOff();await reply('first');
  assert.equal(x.requests.length,1);assert.equal(m.state(p.current).active.stage,'suspended');
  p.onPageShow();await settle();assert.equal(x.requests.length,2);
});
test('expiration preserves an ambiguous charged part without reissuing it',async t=>{
  const {x,p,m,send,approve}=await book(t);await send('全文阅读');await approve();p.onPageHide();
  x.bg.current();await settle();p.onPageShow();await settle();
  assert.equal(x.requests.length,1);assert.equal(m.running(),0);assert(m.state(p.current).job.unknown);
});
test('manual stop while paused removes progress, no later network call',async t=>{
  const {x,p,m,send,approve,reply,db}=await book(t);await send('全文阅读');await approve();
  m.pauseReading(p.current);await reply('first');m.stopReading(p.current);assert(!p.bookStatus);
  assert.equal(allCounts(db).document_parts,0);assert.equal(allCounts(db).document_jobs,0);
  assert.equal(x.requests.length,1);
});
test('separate queue only starts after final aggregation',async t=>{
  const {x,p,send,approve,reply,last}=await book(t,2);
  await send('全文阅读');await approve();await send('下一条');assert.equal(p.queue.length,1);await reply('x1');await reply('x2');
  assert.equal(x.requests.length,3);assert.equal(p.queue.length,1);await reply('final');assert.equal(x.requests.length,4);
  assert.equal(splitTime(lastText(last())).question,'下一条');assert.equal(p.queue.length,0);
  assert.doesNotMatch(JSON.stringify(last().payload),/教材\.pdf|chapter_marker_|search_file/);
});
test('a temporary booklet has no checkpoint, summary, bytes, file references or notifications on disk',async t=>{
  const {x,p,db,add,send,approve,reply}=await setup(t);p.startTemporary();
  x.media.pages=[chapter(1),chapter(2)];await add('private.pdf');await send('读完这本书');
  await approve();await reply('first');await reply('second');await reply('end [F2]');
  assert(p.turns[1].successful);assert(Object.values(allCounts(db)).every(n=>!n));assert.equal(x.notifications.length,0);
});
test('manual refusal or network failure pauses the remaining batches',async t=>{
  const {x,p,m,send,approve,last}=await book(t);await send('全文阅读');await approve();
  await deliver(last(),'{}',429);assert.equal(m.running(),0);assert(p.bookPaused);assert(!m.state(p.current).job.unknown);
  assert.equal(x.requests.length,1);
});
test('failed progress persistence pauses the job with uncertainty',async t=>{
  const {x,p,m,send,approve,reply}=await book(t);await send('全文阅读');await approve();
  x.sqlFail='INSERT INTO document_parts';await reply('chapter 1');x.sqlFail='';
  assert.equal(x.requests.length,1);assert.equal(m.running(),0);assert(m.state(p.current).job.unknown);
});
test('delete paused job removes all attachment state and prevents recovery',async t=>{
  const {x,p,m,send,approve,reply,db,boot}=await book(t);await send('全文阅读');await approve();
  m.pauseReading(p.current);await reply('first');p.deleteThread(p.current);x.dialogs.at(-1).secondaryButton.action();
  assert(Object.values(allCounts(db)).every(n=>!n));const next=await boot();assert(!next.bookStatus);assert.equal(x.requests.length,1);
});
test('code file full reading transmits each block, final sources stay line-bound',async t=>{
  const {x,p,m,add,send,approve,reply,last}=await setup(t,{responses:false});
  const code=Array.from({length:1200},(_,i)=>'  sample_value_'+i+' = '+i).join('\n');
  const o=await add('input.py',code);await send('逐行检查代码');await approve();
  const sent=[];
  for(let i=0;i<o.meta.pages;i++){
    const body=lastText(last())[0].text;sent.push(body.slice(body.indexOf('行\n')+2,body.indexOf('\n\n\n用户问题：')));
    await reply('part '+i+' [F'+(i+1)+']');
  }
  assert.equal(sent.join(''),code);await reply('overall [F2]');assert(p.turns[1].fileCitations[0].first>1);
});
test('reading HTTP grants cannot be reused after changing model',async t=>{
  const {x,p,m,send,approve,reply}=await book(t);await send('全文阅读');await approve();m.pauseReading(p.current);await reply('f1');
  p.settings();p.inputModel='not-original';await p.saveSettings();assert.equal(p.formError,'');
  assert(!await m.resumeReading(p.current));assert.equal(x.requests.length,1);
});

test('resumed book waiting for a chat slot cannot start on a switched model',async t=>{
  const {p,m,send,approve,reply,x}=await book(t,3);await send('请阅读全文');await approve();const id=p.current;
  m.pauseReading(id);await reply('first');const firstPart=m.state(id).job.at;assert.equal(firstPart,1);
  const busy=[];for(let i=0;i<3;i++){p.newChat();busy.push(await send('work '+i));}
  assert.equal(m.running(),3);assert(await m.resumeReading(id));assert(m.state(id).job.ready);
  p.settings();p.inputModel='other-model';await p.saveSettings();
  await reply('another chat response',busy[0]);assert.equal(x.requests.length,4);
  assert(!m.state(id).job.ready);assert(!m.state(id).active);assert.equal(m.state(id).job.at,firstPart);
});
test('restore does not silently combine missing intermediate summaries',async t=>{
  const {p,m,db,x,send,approve,reply}=await book(t,3);
  await send('阅读全文');await approve();await reply('first');await reply('second');
  db.run('DELETE FROM document_parts WHERE seq=0');await reply('third');
  assert.equal(x.requests.length,3);assert(p.bookPaused);assert.match(m.state(p.current).issue,/摘要缺失/);
});
test('reading progress cannot be advanced by a late result after manual stop',async t=>{
  const {p,m,send,approve,reply,db,x}=await book(t);await send('逐页分析');const r=await approve();
  m.stopReading(p.current);await reply('too late',r);assert(!p.bookStatus);assert.equal(m.running(),0);
  assert.equal(allCounts(db).document_parts,0);assert.equal(allCounts(db).document_jobs,0);assert.equal(x.requests.length,1);
});
test('preallocated long-reading references cover separate blocks of the very same source line',async t=>{
  const {x,add,m}=await setup(t);const doc=await add('long.txt','n'.repeat(31000));
  const plan=await x.planReading(m.reader,'',m.state('').files,()=>true,()=>{});
  assert.equal(plan.marks,4);const evidence=x.readingEvidence(plan);assert.equal(evidence.points.length,4);
  assert(evidence.result('item [F4]').every(c=>c.id===doc.meta.id&&c.first===1&&c.last===1));
});

import test from 'node:test';
import {deliver,successful,fixture} from './harness.mjs';
import assert from 'node:assert/strict';
import {setup,settle,allCounts,lastText,responseCall,file} from './file-fixtures.mjs';

test('selected files have cards before the decoder returns, draft stays editable and cannot send partial results',async t=>{
  const {x,p,m,seed,send}=await setup(t);
  const real=m.reader.inspect.bind(m.reader);let resolve;
  const wait=new Promise(ok=>{resolve=ok});
  m.reader.inspect=async f=>{await wait;return real(f)};
  x.media.album=[seed('one.jpg'),seed('two.jpg')];
  const pending=p.selectFiles('album');await settle();
  assert.equal(p.fileCards.length,2);assert.equal(p.fileCards[0].status,'inspecting');
  assert.equal(p.fileCards[1].status,'importing');
  p.onDraft('keep');await send('keep');assert.equal(x.requests.length,0);
  p.removeFile(p.fileCards[0].meta.id);resolve();await pending;
  assert.equal(p.fileCards.length,1);assert.equal(p.fileCards[0].meta.name,'two.jpg');
  assert.equal(p.draft,'keep');assert.equal(p.fileCards[0].status,'ready');
});
test('one invalid document retains its slot and can be replaced without shifting neighbors',async t=>{
  const {x,p,seed,send}=await setup(t);
  x.media.docs=[seed('one.md'),seed('bad.blah'),seed('three.txt')];
  await p.selectFiles('document');assert.equal(p.fileCards.length,3);
  const id=p.fileCards[1].meta.id;assert.equal(p.fileCards[1].status,'failed');
  await send('compare');assert.equal(x.requests.length,0);
  x.media.docs=[seed('two.log')];await p.retryImport(id,true);
  assert.deepEqual(p.fileCards.map(c=>c.meta.name),['one.md','two.log','three.txt']);
  assert.equal(p.draft,'compare');
});
test('lock invalidates held grants and late native results',async t=>{
  const {x,p,m,seed,db}=await setup(t);
  let release; m.reader.inspect=()=>new Promise(ok=>{release=ok});
  x.media.album=[seed('test.png')]; const pending=p.selectFiles('album');await settle();
  m.background.screenOff();release();await pending;
  assert.equal(allCounts(db).attachments,0);assert.equal(p.fileCards[0].status,'failed');
  assert.equal(m.imports.pending[0].uri,'');
});
test('import completes in the originating conversation while user switches',async t=>{
  const {x,p,m,seed,send,reply}=await setup(t);
  await send('test');await reply('ready');const id=p.current;
  let release;const wait=new Promise(ok=>{release=ok});
  const real=m.reader.inspect.bind(m.reader);m.reader.inspect=async f=>{await wait;return real(f)};
  x.media.docs=[seed('doc.txt')];const pending=p.selectFiles('document');await settle();
  p.newChat();p.onDraft('other');release();await pending;
  assert.equal(p.current,'');assert.equal(p.draft,'other');assert.equal(p.fileCards.length,0);
  assert.equal(m.state(id).files.length,1);
});

test('ask-current-page keeps a separate user anchor when a tool consults another page',async t=>{
  const {x,p,m,add,send,reply,call,boot}=await setup(t);
  x.media.pages=Array.from({length:60},(_,i)=>'This chapter is page '+(i+1)+' from the book.');
  const f=await add('book.pdf');await p.previewFile(p.fileCards[0].ref,true);p.askAt(57);
  const a=await send('这里怎么做');assert.match(lastText(a)[0].text,/page 57 from/);
  await call('read_pdf_pages',{id:'A1',start:4,end:4});await reply('附录补充 [F2]');
  assert.equal(p.turns.at(-1).fileAnchor.focus,57);
  p.onDraft('下一页呢'); assert.match(p.fileHint,/book.pdf.+58/);
  const b=await send('下一页呢');assert.match(lastText(b)[0].text,/"focus":58/);
  assert.doesNotMatch(JSON.stringify(b.payload),/page 58 from/);
  const read=await call('read_pdf_pages',{id:'A1',start:58,end:58});
  assert.match(read.payload.input.at(-1).output,/page 58 from/);
  await reply();const thread=p.current;const fresh=await boot();fresh.selectThread(fresh.history.find(h=>h.id===thread));
  assert.equal(fresh.turns.at(-1).fileAnchor.focus,58);
  fresh.onDraft('下一页呢');assert.match(fresh.fileHint,/59/);assert.equal(f.meta.pages,60);
});
test('removing a follow-up hint omits old file data and previous answers on the wire',async t=>{
  const {p,add,send,reply}=await setup(t);await add('book.pdf');await send('看第1页');await reply('HIDDEN_DETAIL [F1]');
  p.onDraft('这里是什么公式');assert.match(p.fileHint,/book.pdf/);p.unlinkDraft();assert.equal(p.fileHint,'');
  const req=await send('这里是什么公式');assert.doesNotMatch(JSON.stringify(req.payload),/book.pdf|HIDDEN_DETAIL|read_pdf_pages/);
});
for(const responses of [true,false])test('history image is index-only until an explicit view, both protocols '+responses,async t=>{
  const {p,m,add,send,reply,last}=await setup(t,{responses});
  p.fileSettings();p.changeFeature(2,'accepted');p.saveFeatures();
  const img=await add('historic.png');const initial=await send('看看');
  assert.match(JSON.stringify(initial.payload),/data:image/);await reply('这是前一次回答 [F1]');
  const picture=m.reader.picture.bind(m.reader);let reads=0;
  m.reader.picture=async(...args)=>{reads++;return picture(...args)};
  const follow=await send('我之前发的图片现在还在上下文里吗？');
  assert.match(lastText(follow)[0].text,/"current":false/);
  assert.doesNotMatch(JSON.stringify(follow.payload),/data:image|input_image/);assert.equal(reads,0);
  assert.equal(p.tasks.state(p.current).active.files.hasImages,false);
  const args={id:'A1',region:'full'};
  await deliver(follow,responses?responseCall('view_image',args):JSON.stringify({choices:[{
    message:{tool_calls:[{id:'go',type:'function',function:{name:'view_image',arguments:JSON.stringify(args)}}]},finish_reason:'tool_calls'}]}));
  await settle();assert.equal(reads,1);assert.match(JSON.stringify(last().payload),/data:image/);
  await reply('核对 [F1]');assert.equal(p.turns.at(-1).fileCitations[0].id,img.meta.id);
});
test('removing history link blocks an image, reattaching it later is deliberate',async t=>{
  const {p,x,add,send,reply}=await setup(t);const f=await add('prev.png');await send('图');await reply('OLD_NOTE [F1]');
  p.onDraft('刚才的图片');assert.match(p.fileHint,/按需读取/);p.unlinkDraft();
  const req=await send('刚才的图片');assert.doesNotMatch(JSON.stringify(req.payload),/prev.png|data:image|view_image|OLD_NOTE/);
  await reply('好的');p.reuseFile(new x.FileRef(f.meta.id));
  const again=await send('再看看');assert.match(JSON.stringify(again.payload),/data:image/);
});
test('OCR-only history reads only text, only after read_file',async t=>{
  const {p,x,add,send,reply,call}=await setup(t);await add('ocr.jpg');const ref=p.fileCards[0].ref;
  ref.ocr=true;p.setDraftFiles([ref]);await send();await reply('已看');
  const n=x.media.ocr.length;const follow=await send('这张图片的文字呢');
  assert.equal(x.media.ocr.length,n);assert.doesNotMatch(JSON.stringify(follow.payload),/本机识别的文字|data:image/);
  const read=await call('read_file',{id:'A1',start:1,end:1});
  assert.match(read.payload.input.at(-1).output,/本机识别的文字/);assert.doesNotMatch(JSON.stringify(read.payload),/data:image/);
});
test('without tools a history photo needs fresh one-turn confirmation and cannot send after draft edits',async t=>{
  const {p,x,add,send,reply,approve}=await setup(t);p.fileSettings();p.changeFeature(2,'rejected');p.saveFeatures();
  await add('old.png');await send('查看');await reply('已看');await send('这张图呢');
  assert.equal(x.requests.length,1);assert.match(x.dialogs.at(-1).message,/old.png/);
  p.onDraft('新问题');await approve();assert.equal(x.requests.length,1);
  await send('这张图呢');const again=await approve();assert.equal(x.requests.length,2);
  assert.match(JSON.stringify(again.payload),/data:image/);await reply('已核实');
  await send('看看这张图');assert.equal(x.requests.length,2);
});
test('a PDF slide deck remains reachable by PPT alias, bare page and next page without another upload',async t=>{
  const {p,x,add,send,reply,call}=await setup(t,{memory:true});
  x.media.pages=Array.from({length:26},(_,i)=>'Synthetic slide topic number '+(i+1));
  const original=await add('export.pdf');await send('看看第1页');await reply('DECK_AVAILABLE [F1]');
  x.media.pageCalls=[];
  for(const [q,n] of [['现在你还可以看到整个ppt吗',1],['看一下12页讲的啥',12],['下一页呢',13]]){
    p.onDraft(q);assert.match(p.fileHint,/export.pdf/);assert(p.fileHint.includes('第 '+n+' 页'));
    const r=await send(q);assert.match(JSON.stringify(r.payload),/DECK_AVAILABLE/);
    assert.doesNotMatch(JSON.stringify(r.payload),/Synthetic slide|application\/pdf|data:image/);
    const names=r.payload.tools.map(t=>t.name);assert(names.includes('read_pdf_pages'));assert(!names.includes('search_history'));
    assert(lastText(r)[0].text.includes('"focus":'+n));
    if(n===1){assert.deepEqual(x.media.pageCalls,[]);await reply('可按页读取');continue}
    const page=await call('read_pdf_pages',{id:'A1',start:n,end:n});
    assert(page.payload.input.at(-1).output.includes('Synthetic slide topic number '+n));
    await reply('查看该页 [F1]');const citation=p.turns.at(-1).fileCitations[0];
    assert.equal(citation.id,original.meta.id);assert.equal(citation.page,n);
  }
  assert.deepEqual(x.media.pageCalls,[12,13]);
});
test('PDF exported slides still link after a missed follow-up or a restarted app',async t=>{
  const {p,x,add,send,reply,boot}=await setup(t);
  x.media.pages=Array(26).fill('Hidden slide text');await add('prior.pdf');await send('读课件');await reply('REPORT [F1]');
  await send('给我说个笑话');await reply('好的');
  const fresh=await boot();fresh.selectThread(fresh.history.find(h=>h.id===p.current));fresh.onDraft('看一下12页讲的啥');
  assert.match(fresh.fileHint,/prior.pdf.+12/);
  await fresh.submit();await settle();const wire=x.requests.at(-1).payload;
  assert.match(JSON.stringify(wire),/REPORT/);assert.doesNotMatch(JSON.stringify(wire),/Hidden slide text/);
});
test('bare page numbers distinguish slide positions from counts, cell labels and relative navigation',async t=>{
  const {p,x,add,send,reply}=await setup(t);x.media.pages=Array(26).fill('PAGE_CONTENT');
  await add('test.pdf');await send('第5页');await reply('好了');
  for(const [q,n] of [['看一下12页讲的啥',12],['看十二页',12],['12 页呢？',12],['翻到 12 页',12],['下一页',6],['上一页',4]]){
    p.onDraft(q);assert(p.fileHint.includes('第 '+n+' 页'),q+' '+p.fileHint);
  }
  for(const q of ['共26页','前12页','A12页','2026年12月','写12页报告','换个话题，忽略之前的附件']){
    p.onDraft(q);assert.equal(p.fileHint,'',q);
  }
});
test('ambiguous page reference asks which document, an explicit comparison does not',async t=>{
  const {p,x,add,send,reply}=await setup(t);await add('a.pdf');await add('b.pdf');
  await send('一起看');await reply('两份文件');
  await send('第1页有啥？');assert.equal(p.choosingFile,true);assert.equal(p.priorFiles.length,2);
  assert.equal(x.requests.length,1);p.closePanel();await send('对比两份文件第1页');assert.equal(x.requests.length,2);
});
test('file web refusal continues with file tools, no search, no second prompt',async t=>{
  const {p,x,add,send,reply,call,last,m}=await setup(t,{web:true});await add('source.md');
  await send('帮我上网查一下');await call('search_web',{query:'FPGA 技术规范'});
  assert.equal(x.requests.length,1);assert.equal(m.running(),0);assert.equal(p.searchAsk,'FPGA 技术规范');
  assert(!m.answerSearch(p.current,'stale',p.searchAsk,'chat'));
  assert(!m.answerSearch(p.current,p.searchTask,'other','chat'));
  p.consentChoice('deny');await settle();
  assert.equal(m.running(),1);assert.equal(x.requests.length,2);assert(!last().payload.tools.some(t=>t.name==='search_web'));
  assert(last().payload.tools.some(t=>t.name==='read_file'));assert.match(last().payload.input.at(-1).output,/本轮不再联网/);
  await reply();assert(!p.notice.includes('模型未调用'));assert.equal(p.turns.at(-1).search,undefined);
});
test('per-chat permission can be revoked, survives restart, and never crosses threads',async t=>{
  const {p,x,add,send,reply,call,last,m,boot,db}=await setup(t,{web:true});
  await add('guide.txt');await send('了解相关知识');const id=p.current;
  await call('search_web',{query:'FPGA 技术规范'});p.consentChoice('chat');await settle();assert(m.allowsFileSearch(id));
  assert.equal(last().payload.tools[0].type,'web_search');
  assert.equal(db.first('SELECT COUNT(*) FROM file_chat_access'),'1');
  m.stop(id);p.newChat();await add('other.md');await send('检查');await call('search_web',{query:'FPGA 技术规范'});
  assert.equal(p.searchAsk,'FPGA 技术规范');m.stop(p.current);
  const fresh=await boot();fresh.selectThread(fresh.history.find(h=>h.id===id));
  assert(fresh.tasks.allowsFileSearch(id));fresh.revokeFileWeb();assert(!fresh.tasks.allowsFileSearch(id));
  assert.equal(x.requests.length,3);
});
test('consent suspends timers, frees a slot and reenters via the three-task scheduler',async t=>{
  const {x,p,m,add,send,call,last,reply}=await setup(t,{web:true});await add('sample.pdf');
  await send('核对');const id=p.current, task=m.state(id).active;
  await call('search_web',{query:'FPGA 技术规范'});const query=p.searchAsk;assert(query);assert.equal(m.running(),0);
  assert(task.consent);task.started-=200000;task.consent.since-=200000;
  for(let i=0;i<3;i++){p.newChat();await send('其它对话'+i);}
  const third=last();assert.equal(m.running(),3);assert.equal(x.requests.length,4);
  assert(m.answerSearch(id,task.item.id,query,'once'));await settle();assert.equal(x.requests.length,4);
  assert(!m.answerSearch(id,task.item.id,query,'once'));await reply('结束',third);
  assert.equal(m.running(),3);assert.equal(x.requests.length,5);assert.equal(last().payload.tools[0].type,'web_search');
  assert(Date.now()-task.started<5000);assert(!m.allowsFileSearch(id));
});
test('stopped search and locked device cannot accept stale confirmations',async t=>{
  const {x,p,m,add,send,call}=await setup(t,{web:true});await add('proof.txt');
  await send('检查');await call('search_web',{query:'FPGA 技术规范'});
  const ask=[p.current,p.searchTask,p.searchAsk,'once'];m.backgrounded();
  assert(!m.answerSearch(...ask));m.foregrounded();m.stop(p.current);assert(!m.answerSearch(...ask));
  await settle();assert.equal(x.requests.length,1);assert(!m.running());
});
for (const responses of [true,false]) test('short PDF disclosure and actual protocol-specific bytes, Responses '+responses,async t=>{
  const {p,x,m,add,send,reply,db,approve}=await setup(t,{responses});
  x.media.pages=['short book text content','more readable text'];
  await add('short.pdf','%PDF-1.7 EXAMPLE');assert(!p.fileCards[0].nativePdf);
  p.fileSettings();p.changeFeature(1,'accepted');p.saveFeatures();assert(p.fileCards[0].nativePdf);
  p.onDraft('只读第二页');assert(!p.fileCards[0].nativePdf);p.onDraft('解释一下');assert(p.fileCards[0].nativePdf);
  const req=await send('解释一下');const doc=lastText(req).find(item=>item.type===(responses?'input_file':'file'));
  assert(doc);const part=responses?doc:doc.file;assert.equal(part.filename,'short.pdf');
  assert.equal(Buffer.from(part.file_data.split(',')[1],'base64').toString(),'%PDF-1.7 EXAMPLE');
  assert.doesNotMatch(JSON.stringify(p.turns),/base64/);
  await reply('理解了 [F1]');assert.doesNotMatch(JSON.stringify(db.readTurns(p.current)),/base64/);
  let next=await send('翻翻这本书');
  if(!responses){assert.equal(x.requests.length,1);next=await approve();assert.match(lastText(next)[0].text,/short book text/)}
  assert.equal(x.requests.length,2);assert.doesNotMatch(JSON.stringify(next.payload),/application\/pdf/);
});
for(const mode of ['password','long','pagesOnly','explicit','unknown','large','ocr']) {
  test('PDF stays local by default or without whole-document permission '+mode,async t=>{
    const {p,x,m,add,send}=await setup(t);
    if(mode==='long') x.media.pages=Array(11).fill('Example of document content');
    const f=await add('test.pdf','%PDF-1.7 EXAMPLE',mode==='password'?'valid':'');
    if(mode!=='unknown'){p.fileSettings();p.changeFeature(1,'accepted');p.saveFeatures();}
    if(mode==='large'){p.fileCards[0].meta.size=9*1024*1024;p.linkDraft();assert(!p.fileCards[0].nativePdf);return}
    if(mode==='pagesOnly'||mode==='ocr'){await p.previewFile(p.fileCards[0].ref,true);p.fileAction(mode);p.closePanel()}
    const question=mode==='explicit'?'第1页呢':'检查';p.onDraft(question);
    assert(!p.fileCards[0].nativePdf);const req=await send(question);assert(req);
    assert.doesNotMatch(JSON.stringify(req.payload),/application\/pdf/);
  });
}
for(const code of [400,415,422,413]) test('HTTP status '+code+' by itself never disables vision or tools',async t=>{
  const {p,m,x,add,send}=await setup(t);
  await add('example.png');await deliver(await send('识图'),'{"error":{"message":"server rejected request"}}',code);
  assert.equal(m.capabilities.imageState(p.config),'unknown');assert.equal(m.capabilities.state(p.config,'tools'),'unknown');
  assert.equal(x.requests.length,1);assert(!p.notice.includes('server rejected request'));
});
test('explicitly supported multimodal tool outputs remain bound to the call with no repeated body',async t=>{
  const {p,add,send,call}=await setup(t);p.fileSettings();p.changeFeature(3,'accepted');p.saveFeatures();
  await add('photo.jpg');await send('看看');const req=await call('view_image',{id:'A1',region:'left'},'region');
  const last=req.payload.input.at(-1);assert.equal(last.type,'function_call_output');assert.equal(last.call_id,'region');
  assert.equal(last.output[1].type,'input_image');assert.match(last.output[0].text,/left/);
  assert.equal(JSON.stringify(req.payload).split('[F2]').length,2);
});
test('rejected tools leave Responses with local excerpts, no web or memory tools',async t=>{
  const {p,add,send,m}=await setup(t,{memory:true,web:true});p.fileSettings();p.changeFeature(2,'rejected');p.saveFeatures();
  await add('test.txt','local reference');const req=await send('给我讲讲');assert(!req.payload.tools);
  assert.match(JSON.stringify(req.payload),/local reference/);assert.equal(m.capabilities.state(p.config,'tools'),'rejected');
});
test('connection preferences survive restarts and do not cross model/protocol boundaries',async t=>{
  const {p,x,m,boot}=await setup(t);p.fileSettings();p.changeFeature(1,'accepted');p.changeFeature(4,'rejected');p.saveFeatures();
  const saved=m.capabilities.values(p.config);assert.deepEqual(saved,['unknown','accepted','unknown','unknown','rejected']);
  const fresh=await boot();assert.deepEqual(fresh.tasks.capabilities.values(fresh.config),saved);
  assert.equal(fresh.tasks.capabilities.state(new x.Settings(fresh.config.base,'another',true),'pdf'),'unknown');
  assert.equal(fresh.tasks.capabilities.state(new x.Settings(fresh.config.base,fresh.config.model,false),'pdf'),'unknown');
  assert.equal(x.requests.length,0);
});
for(const stream of [true,false])test('opted-in Chat Completions file tool roundtrip streaming='+stream,async t=>{
  const {p,x,add,send,last}=await setup(t,{responses:false});p.fileSettings();p.changeFeature(2,'accepted');p.saveFeatures();
  await add('asset.txt','chat protocol example');const first=await send('解释一下');
  assert(first.payload.tools.some(t=>t.function?.name==='read_file'));assert.equal(first.payload.messages.at(-1).content[0].type,'text');
  const args=JSON.stringify({id:'A1',start:1,end:1});
  const fragment={index:0,id:'cc_call',type:'function',function:{name:'read_file',arguments:args}};
  const wire=stream?[{delta:{tool_calls:[{...fragment,function:{name:'read_file',arguments:args.slice(0,4)}}]}},
    {delta:{tool_calls:[{index:0,function:{arguments:args.slice(4)}}]}},{delta:{},finish_reason:'tool_calls'}]
      .map(c=>'data: '+JSON.stringify({choices:[c]})+'\n\n').join('')+'data: [DONE]\n\n':
      JSON.stringify({choices:[{message:{tool_calls:[fragment]},finish_reason:'tool_calls'}]});
  await deliver(first,wire);await settle();assert.equal(x.requests.length,2,p.notice);
  const msgs=last().payload.messages;assert.equal(msgs.at(-2).tool_calls[0].id,'cc_call');
  assert.equal(msgs.at(-1).role,'tool');assert.equal(msgs.at(-1).tool_call_id,'cc_call');assert.match(msgs.at(-1).content,/chat protocol example/);
  await deliver(last(),JSON.stringify({choices:[{message:{content:'answer [F1]'},finish_reason:'stop'}]}));await settle();
  assert.equal(p.turns.at(-1).fileCitations[0].first,1);
});
test('numeric picker provider name and unknown length use the header and bounded short reads',async t=>{
  const {x,seed,p}=await setup(t);Object.assign(x.media,{noStat:true,noName:true,readCap:11});
  x.media.docs=[seed('17005','%PDF-1.4\\n'+'.'.repeat(80)),seed('17006',Buffer.from([137,80,78,71,13,10,26,10,0,1,2,3]))];
  await p.selectFiles('document');assert.deepEqual(p.fileCards.map(c=>c.meta.kind),['pdf','image']);
  assert(p.fileCards.every(c=>c.status==='ready'));assert.equal(p.fileCards[1].meta.size,12);assert(!x.requests.length);
});
test('one password file in a multi-pick stays locked without blocking the rest',async t=>{
  const {x,seed,p}=await setup(t);x.media.pwd='test';x.media.docs=[seed('locked.pdf'),seed('after.txt')];
  await p.selectFiles('document');assert.deepEqual(p.fileCards.map(c=>c.status),['password','ready']);
  const retry=p.retryImport(p.fileCards[0].meta.id,false);await settle();assert.equal(p.panel,'password');
  p.answerPassword('test');await retry;assert.deepEqual(p.fileCards.map(c=>c.status),['ready','ready']);
});
test('PDF outline and page drawings trigger real page requests even for a generic comparison question',async t=>{
  const {x,add,send}=await setup(t);x.media.pages=['Throughput items/s A B C','','Throughput items/s A B C'];
  x.media.objects=[Array(12).fill(2),[3],Array(12).fill(2)];
  x.media.bookmarks=[['性能比较',1],['扫描页',2],['Appendix',3],['bad',4]];
  const f=await add('charts.pdf');assert.deepEqual(f.meta.outline,['1 · 性能比较','2 · 扫描页','3 · Appendix']);
  const req=await send('哪一个最好？');const input=lastText(req);assert.equal(input.length,4);
  for(let i=1;i<=3;i++)assert.match(Buffer.from(input[i].image_url.split(',')[1],'base64').toString(),new RegExp('sheet'+i));
});
test('a failed PDF page cannot hide later pages, and a blank page is identified independently',async t=>{
  const {x,add,send,p,m}=await setup(t);x.media.pages=['','never read','final page is readable'];x.media.badPage=1;x.media.objects=[[],[1],[1]];
  const f=await add('partial.pdf');const req=await send('看看');const text=lastText(req)[0].text;
  assert.match(text,/为空白/);assert.match(text,/第 2 页读取失败/);assert.match(text,/final page is readable/);
  assert(!text.includes('never read'));assert(!text.includes('private-path'));
  const v=new x.FilePreview();v.thread=p.current;v.reader=m.reader;v.card=new x.FileCard(f.meta,new x.FileRef(f.meta.id));v.point=new x.FilePoint();
  await v.load(2);assert.equal(v.view.total,3);assert.equal(v.view.number,2);assert(v.issue);
  await v.load(3);assert.equal(v.issue,'');assert(v.view.image);
});
test('a missing page pauses full reading with a precise retry point, successful recovery is explicit',async t=>{
  const {x,m,p,add,send,reply,approve}=await setup(t);x.media.pages=['chapter 1 introduction','chapter 2 data','chapter 3 conclusion'];x.media.badPage=1;
  await add('three.pdf');await send('请通读');assert.equal(x.requests.length,0);assert.match(x.dialogs.at(-1).message,/第 2 页/);
  await approve();await reply('batch 1');assert(p.bookPaused);assert.match(p.notice,/第 2 页/);assert.equal(x.requests.length,1);
  assert.equal(m.state(p.current).job.at,1);x.media.badPage=-1;assert(await m.resumeReading(p.current));
  await reply('batch 2');await reply('batch 3');await reply('summary [F3]');assert(!p.bookPaused);assert.equal(x.requests.length,4);
  assert.equal(p.turns.at(-1).fileCitations[0].page,3);
});
test('cell citations focus the selected column, preserving spaces inside strings',async t=>{
  const {x,p,m,add,send,reply}=await setup(t);const doc=await add('stats.csv','A,B,C\n"one    two",9,12\n');
  await send('显示 B2');await reply('结果 [F1]');const point=p.turns.at(-1).fileCitations[0];
  const view=await x.previewPage(m.reader,p.current,doc.meta,point,1,()=>true,false);const row=view.lines[view.focus];
  assert.equal(row.cells.length,3);assert.equal(row.cells[0].value,'one    two');assert(!row.cells[0].focus);assert(row.cells[1].focus);
  assert.equal(row.cells[row.at].address,'B2');assert.equal(row.cells[row.at].value,'9');
});
test('only the failed item is restored after provider rejection and no input is resent',async t=>{
  const {p,x,send,add}=await setup(t);await add('shot.jpg');
  const r=await send('帮我识图');await deliver(r,'{}',400);
  assert.equal(p.draft,'帮我识图');assert.equal(p.fileCards[0].meta.name,'shot.jpg');assert.equal(x.requests.length,1);
});
test('provider rejection never replaces new in-progress typing',async t=>{
  const {p,x,send,add}=await setup(t);await add('shot.jpg');const r=await send('识图');
  p.onDraft('new text');await deliver(r,'{}',413);assert.equal(p.draft,'new text');assert.equal(p.fileCards.length,0);assert.equal(x.requests.length,1);
});
test('complete code inspection requires the up-front cost estimate even for a small file',async t=>{
  const {x,send,add}=await setup(t);await add('test.v','module example; endmodule');await send('完整检查这份代码');
  assert.equal(x.requests.length,0);assert.match(x.dialogs.at(-1).message,/1 次模型请求/);
});

for (const action of ['camera','paste']) test(action+' grants show cards before any queued conversion and release resources on removal',async t=>{
  const {x,p,m,scratch}=await setup(t);x.media.camera=true;x.media.paste=true;
  let release;
  m.imports.queue=new Promise(ok=>{release=ok});
  const pending=p.selectFiles(action);await settle();
  assert.equal(p.fileCards.length,1);assert.equal(p.fileCards[0].status,'importing');
  assert.equal(p.preparingFile,'');assert.equal(x.media.packed.length,0);
  p.onDraft('continue typing');p.removeFile(p.fileCards[0].meta.id);await settle();
  assert.deepEqual(scratch(),[]);assert(x.media.pixels.every(v=>v.released));
  release();await pending;assert.equal(p.draft,'continue typing');assert.equal(p.fileCards.length,0);
  assert.equal(x.media.packed.length,0);assert.equal(x.requests.length,0);
});

test('a provider offering only one byte at a time preserves image and PDF magic numbers',async t=>{
  const {x,p,m,seed}=await setup(t);Object.assign(x.media,{noStat:true,noName:true,readCap:1});
  const jpeg=Buffer.from([255,216,255,1,4,5,6,255,217]);const pdf=Buffer.from('%PDF-1.7 '+'a'.repeat(40));
  x.media.docs=[seed('401',jpeg),seed('402',pdf)];await p.selectFiles('document');
  assert.deepEqual(p.fileCards.map(c=>c.meta.kind),['image','pdf']);
  for(const [i,bytes] of [jpeg,pdf].entries()){
    assert.deepEqual(Buffer.from(await m.files.bytes('',p.fileCards[i].meta.id,()=>true)),bytes);
  }
});
test('old 3.3 file schema upgrades with old refs, bytes, draft and history intact across two launches',async t=>{
  const {p,db,send,reply,boot,add,x}=await setup(t);
  const original=await add('sample.txt','previous chapter');await send('检查');await reply('原始结论 [F1]');
  const thread=p.current;const draft=await add('new.png','draft bytes');
  p.onDraft('草稿');p.savePosition();await settle();const alias=p.connectionId;
  for(const name of ['file_chat_access','file_positions','file_capabilities'])db.run('DROP TABLE '+name);
  db.run('ALTER TABLE attachment_refs DROP COLUMN focus');db.run('ALTER TABLE attachment_refs DROP COLUMN pages_only');
  db.run("UPDATE app_state SET v='1' WHERE k='fileSchema'");
  for(let i=0;i<2;i++){
    const fresh=await boot();assert.equal(fresh.connectionId,alias);assert.equal(fresh.current,thread);
    assert.equal(fresh.database.value('fileSchema'),'2');assert.equal(fresh.draft,'草稿');
    assert.equal(fresh.fileCards[0].ref.id,draft.meta.id);assert.equal(fresh.fileCards[0].ref.focus,0);
    assert.equal(fresh.fileCards[0].ref.pagesOnly,false);assert.equal(fresh.turns.at(-1).fileCitations[0].id,original.meta.id);
    const store=fresh.tasks.files;
    for(const entry of [original,draft]){
      assert.deepEqual(await store.bytes(thread,entry.meta.id,()=>true),entry.bytes);
    }
  }
  assert.equal(x.requests.length,1);
});
test('a selected subset and its continuation never reintroduce unrelated documents or answer summaries',async t=>{
  const {add,p,send,reply,call}=await setup(t);
  await add('first.txt','ALPHA_PRIVATE');await add('second.txt','BETA_CURRENT');
  await send('对比');await reply('MIXED_PRIVATE [F1] [F2]');
  const other=await send('只说 second.txt');assert.doesNotMatch(JSON.stringify(other.payload),/ALPHA_PRIVATE|first\.txt|MIXED_PRIVATE/);
  assert.doesNotMatch(JSON.stringify(other.payload),/BETA_CURRENT/);
  const data=await call('read_file',{id:'A1',start:1,end:1});
  assert.match(data.payload.input.at(-1).output,/BETA_CURRENT/);await reply('BETA_ANSWER [F1]');
  p.onDraft('再详细一点');assert.match(p.fileHint,/second\.txt/);assert(!p.fileHint.includes('等'));
  const next=await send('再详细一点');assert.match(JSON.stringify(next.payload),/BETA_ANSWER/);
  const list=await call('list_files',{},'scope');
  assert.doesNotMatch(JSON.stringify(list.payload),/ALPHA_PRIVATE|first\.txt|MIXED_PRIVATE/);
  const denied=await call('read_file',{id:'A2',start:1,end:1},'outside');
  assert.match(denied.payload.input.at(-1).output,/blocked/);
});
test('file questions can read preferences but cannot call cross-chat history or write tools',async t=>{
  const {add,send,reply}=await setup(t,{memory:true});await add('hello.txt','anything');
  const first=await send('解释');
  const names=first.payload.tools.map(v=>v.name);
  assert(!names.includes('search_history'));assert(!names.some(n=>/^(save|update)_memory/.test(n)));
  await reply('ok');const ordinary=await send('聊一聊今天的学习计划');
  assert(ordinary.payload.tools.some(t=>t.name==='search_history'));
});
test('public chip follow-up shares only approved words, each new query needs its own one-time approval',async t=>{
  const {p,x,add,send,reply,call,last}=await setup(t,{web:true});
  await add('photo.png','PRIVATE_CHIP');await send('这是什么芯片');await reply('这是 STM32F103C8T6 [F1]');
  p.onDraft('帮我上网查一下这个芯片的官方手册');assert.match(p.fileHint,/photo\.png/);
  await send(p.draft);await call('search_web',{query:'STM32F103C8T6 官方手册'},'one');
  assert.equal(p.searchAsk,'STM32F103C8T6 官方手册');assert.equal(x.requests.length,2);
  p.consentChoice('once');await settle();const web=last();
  assert.match(JSON.stringify(web.payload),/STM32F103C8T6/);
  assert.doesNotMatch(JSON.stringify(web.payload),/PRIVATE_CHIP|photo\.png|base64|这是什么芯片/);
  await deliver(web,'{}',500);await settle();await call('search_web',{query:'STM32F103C8T6 datasheet'},'two');
  assert.equal(p.searchAsk,'STM32F103C8T6 datasheet');assert.equal(x.requests.length,4);
  p.consentChoice('deny');await settle();assert.equal(x.requests.length,5);
  assert(!last().payload.tools.some(t=>t.name==='search_web'));
});
test('explicit access to the last page of a long book only reads that page',async t=>{
  const {x,add,send,reply,p}=await setup(t);
  x.media.pages=Array.from({length:503},(_,n)=>'Content, page '+(n+1)+' of a long book');
  await add('textbook.pdf');x.media.pageCalls=[];
  const req=await send('第503页的内容呢？');assert.match(lastText(req)[0].text,/page 503 of/);
  assert.deepEqual(x.media.pageCalls,[503]);await reply('结论 [F1]');assert.equal(p.turns.at(-1).fileCitations[0].page,503);
});
test('active credential cannot be archived from raw metadata or decoded bookmarks',async t=>{
  const {add,db,x}=await setup(t);
  await assert.rejects(add('private.png',Buffer.concat([Buffer.from([137,80,78,71]),Buffer.from(fixture)])),/凭据/);
  x.media.bookmarks=[['Title '+fixture,1]];await assert.rejects(add('book.pdf','safe mock pdf'),/凭据/);
  assert(Object.values(allCounts(db)).every(n=>!n));assert.equal(x.requests.length,0);
});
test('old API and native-format-only photo decoders keep bounded images and metadata stripping',async t=>{
  const {x,p,seed,send}=await setup(t);
  Object.assign(x.media,{nativeOnly:true,api:12,width:5200,height:3900});
  x.media.album=[seed('photo.HEIC')];await p.selectFiles('album');assert.equal(p.fileCards[0].status,'ready');
  assert(x.media.legacy);assert.deepEqual(x.media.decoded[0].desiredSize,{width:160,height:120});
  assert.deepEqual(x.media.decoded[1].desiredSize,x.media.decoded[0].desiredSize);
  await p.previewFile(p.fileCards[0].ref,true);p.fileAction('detail');assert(p.preview.ref.detail);
  p.fileAction('auto');assert(!p.preview.ref.ocr&&!p.preview.ref.detail);p.closePanel();
  await send('照片');assert.equal(x.requests.length,0);assert.match(p.notice,/API 23/);
  assert.deepEqual(x.media.decoded.at(-1).desiredSize,{width:1600,height:1200});
  assert(x.media.packed.every(o=>o.needsPackProperties===false));assert(x.media.pixels.every(p=>p.released));
});
test('missing decoder results recover text, Office and PDF from original bytes without a worker retry',async t=>{
  const {x,p,add,send}=await setup(t);x.media.poolEmpty=true;
  await add('small.txt','note from original');await add('data.csv','x,y\n2,9');await add('book.pdf','test');
  assert.deepEqual(p.fileCards.map(v=>v.status),['ready','ready','ready']);
  const req=await send('比较');const text=lastText(req)[0].text;assert.match(text,/note from original/);
  assert.match(text,/B2=9/);assert.match(text,/An example page/);
});
for(const [q,expected] of [['只看第 3 到 4 页',[3,4]],['仅查第二页、第五页',[2,5]],['Only use pages 2-3',[2,3]],['仅阅读第2至第4页',[2,3,4]]]){
  test('PDF page restriction applies to local selection, tools, outline, search and earlier answers · '+q,async t=>{
    const {x,p,add,send,reply,call}=await setup(t);
    x.media.pages=Array.from({length:6},(_,i)=>'Book material for number '+(i+1)+' only.');
    x.media.bookmarks=[['PRIVATE_FIRST_BOOKMARK',1]];await add('exam.pdf');
    await send('第1页有什么');await reply('PRIVATE_PAGE_ONE [F1]');x.media.pageCalls=[];
    const req=await send(q);
    assert.deepEqual(x.media.pageCalls,[]);
    assert.doesNotMatch(JSON.stringify(req.payload),/PRIVATE_|Book material/);
    for(const n of expected){
      const read=await call('read_pdf_pages',{id:'A1',start:n,end:n},'page'+n);
      assert(read.payload.input.at(-1).output.includes('number '+n+' only'));
    }
    assert.deepEqual(x.media.pageCalls,expected);
    for(const [name,params] of [['view_pdf_page',{page:1}],['read_pdf_pages',{start:1,end:3}]]){
      const blocked=await call(name,{id:'A1',...params},name);
      assert.match(blocked.payload.input.at(-1).output,/blocked/);
    }
    const info=await call('get_file_info',{id:'A1'},'info');
    assert.doesNotMatch(info.payload.input.at(-1).output,/PRIVATE_/);
    const search=await call('search_file',{id:'A1',query:'number 1 only'},'find');
    assert.match(search.payload.input.at(-1).output,/授权页码范围/);
    assert.doesNotMatch(search.payload.input.at(-1).output,/number 1 only/);
    assert.deepEqual(x.media.pageCalls,expected);
  });
}
test('whole book progress reflects completed requests, including the final synthesis',async t=>{
  const {x,p,add,send,approve,reply}=await setup(t);
  x.media.pages=Array(9).fill('Section of a long document about software.');x.media.bookmarks=[['Chapter One',1],['Chapter Two',7]];
  await add('example.pdf');await send('通读这本教材');await approve();assert.equal(p.bookPercent,0);
  assert.match(p.bookTitle,/example\.pdf.*Chapter One/);
  await reply('a');assert.equal(p.bookPercent,33);assert.match(p.bookTitle,/Chapter Two/);
  await reply('b');assert.equal(p.bookPercent,66);assert.match(p.bookTitle,/汇总/);
  await reply('done');assert.equal(p.bookStatus,'');assert.equal(p.bookTitle,'');
});
test('attachment request limits measure actual UTF-8 bytes and supplementary characters',async t=>{
  const {x}=await setup(t);
  for(const msg of ['abc','ñ','中文','一个🦑','A'.repeat(100000)+'中文🙂','\uD800']){
    const length=Buffer.byteLength(msg,'utf8');
    assert(x.fileBodyFits(msg,length));
    assert(!x.fileBodyFits(msg,length-1));
  }
});
test('a local preparation failure returns an editable draft without sending or losing its original',async t=>{
  const {x,p,m,add,send}=await setup(t);const doc=await add('book.pdf');
  await send('只看第10页');assert.equal(x.requests.length,0);
  assert.equal(p.draft,'只看第10页');assert.equal(p.fileCards[0].meta.id,doc.meta.id);
  assert.match(p.notice,/超出文档范围/);assert.deepEqual(await m.files.bytes(p.current,doc.meta.id,()=>true),doc.bytes);
});
for (const horizontal of [true,false])test('long image sends overview first and only requested high-resolution tile · landscape='+horizontal,async t=>{
  const {x,p,m,add,send,reply,call}=await setup(t);
  Object.assign(x.media,horizontal?{width:7600,height:800}:{width:800,height:7600});
  const image=await add('long.png');const req=await send('看看长截图');
  assert.equal(lastText(req).length,2);assert.match(lastText(req)[0].text,/tile_1 至 tile_5/);
  assert.equal(x.media.pixels.length,2);assert.deepEqual(x.media.pixels[1].transforms,[]);
  const denied=await call('view_image',{id:'A1',region:'tile_6'},'wrong');
  assert.match(denied.payload.input.at(-1).output,/blocked/);assert.equal(x.media.pixels.length,2);
  const next=await call('view_image',{id:'A1',region:'tile_3'},'right');
  assert.equal(lastText(next).length,2);assert.equal(x.media.pixels.length,3);
  const crop=x.media.pixels.at(-1).transforms[0][1];const offset=horizontal?crop.x:crop.y;
  assert(offset<3040&&offset>2940);
  await reply('见长图 [F2]');const point=p.turns.at(-1).fileCitations[0];
  assert.equal(point.region,'tile_3');assert.equal(point.label,'长图第 3 段');
  const v=await x.previewPage(m.reader,p.current,image.meta,point,1,()=>true,false);
  assert.equal(v.image,lastText(next)[1].image_url);assert.deepEqual(x.media.pixels.at(-1).transforms[0][1],crop);
});
test('explicit HD long image includes overlapping parts without waiting for tool calls',async t=>{
  const {p,x,add,send}=await setup(t);Object.assign(x.media,{width:800,height:7600});await add('long.png');
  await p.previewFile(p.fileCards[0].ref,true);p.fileAction('detail');p.closePanel();
  assert.equal(lastText(await send('长截图')).length,7);
});
test('an unavailable high-resolution PDF page still allows the agent to read another page',async t=>{
  const {x,add,p,send,reply,call}=await setup(t);
  x.media.pages=['First book page','Damaged part','The last page remains readable.'];x.media.badPage=1;
  await add('broken-page.pdf');await send('看第1页');
  const issue=await call('view_pdf_page',{id:'A1',page:2},'bad');
  assert.match(issue.payload.input.at(-1).output,/第 2 页图像不可用/);
  const next=await call('read_pdf_pages',{id:'A1',start:3,end:3},'good');
  assert.match(next.payload.input.at(-1).output,/The last page remains/);
  await reply('可以查看 [F2] [F3]');const refs=p.turns.at(-1).fileCitations;
  assert.deepEqual(refs.map(x=>x.page),[3]);
});
test('removing a ready neighbor during a large image write does not abandon or reorder the import',async t=>{
  const {x,p,m,add,seed,db}=await setup(t);
  const discard=await add('discard.jpg');await add('stay.jpg');
  x.media.album=[seed('later.jpg',Buffer.alloc(2300000,77))];
  const run=db.run.bind(db);let during=false;
  db.run=(sql,args)=>{
    const r=run(sql,args);
    if(!during && sql.startsWith('INSERT INTO attachment_chunks')){
      during=true;
      queueMicrotask(()=>{
        p.removeFile(discard.meta.id);
        const refs=x.cloneRefs(m.state(p.current).files);refs[0].detail=true;p.setDraftFiles(refs);
      });
    }
    return r;
  };
  await p.selectFiles('album');assert(during);
  assert.deepEqual(p.fileCards.map(c=>c.meta.name),['stay.jpg','later.jpg']);
  assert(p.fileCards[0].ref.detail);assert(p.fileCards.every(c=>c.status==='ready'));
  assert.equal(allCounts(db).attachments,2);assert.throws(()=>m.files.meta(p.current,discard.meta.id));
});
test('a retried card keeps its current position when a preceding ready card is removed mid-decode',async t=>{
  const {x,p,m,seed}=await setup(t);
  x.media.docs=[seed('old.md'),seed('before.md'),seed('oops.xyz'),seed('after.md')];await p.selectFiles('document');
  let release;const wait=new Promise(ok=>{release=ok});const read=m.reader.inspect.bind(m.reader);
  m.reader.inspect=async f=>{await wait;return read(f)};
  x.media.docs=[seed('fixed.md')];const pending=p.retryImport(p.fileCards[2].meta.id,true);await settle();
  p.removeFile(p.fileCards[0].meta.id);release();await pending;
  assert.deepEqual(p.fileCards.map(c=>c.meta.name),['before.md','fixed.md','after.md']);
});

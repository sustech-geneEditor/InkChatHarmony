import test,{after} from 'node:test';
import assert from 'node:assert/strict';
import {runtime,base,other,fixture,deliver,successful} from './harness.mjs';
import {setup,lastText,settle,allCounts,responseCall} from './file-fixtures.mjs';

const f=runtime();after(()=>f.cleanup());
const fields={
  list_files:{},get_file_info:{id:'A1'},search_file:{id:'A3',query:'关键'},read_file:{id:'A4',start:1,end:200},
  read_pdf_pages:{id:'A5',start:10,end:13},view_pdf_page:{id:'A6',page:6},view_image:{id:'A7',region:'left'}
};
for(const [name,params] of Object.entries(fields)){
  test(name+' strict tool with exact required properties',()=>{
    const d=f.fileDefinitions(true).find(v=>v.name===name);
    assert(d.strict&&!d.parameters.additionalProperties);assert.deepEqual(d.parameters.required,Object.keys(params));
    assert.deepEqual(f.parseFileCall(name,JSON.stringify(params),true),params);
  });
  test(name+' refuses extra arguments, including paths',()=>{
    assert.equal(f.parseFileCall(name,JSON.stringify({...params,path:'../other/chat'}),true),undefined);
  });
}
for(const [name,params] of [
  ['view_image',{id:'A1',region:'../../'}],['view_image',{id:'A0',region:'full'}],
  ['read_file',{id:'A1',start:0,end:10}],['read_file',{id:'A1',start:20,end:10}],
  ['read_file',{id:'A1',start:1,end:201}],['read_pdf_pages',{id:'A1',start:1,end:5}],
  ['view_pdf_page',{id:'A1',page:3.1}],['view_pdf_page',{id:'A1',page:'3'}],
  ['search_file',{id:'A1',query:'\n'}],['search_file',{id:'A1',query:'private'.repeat(12)}],
  ['search_file',{id:'A1',query:'api_key=test-credential'}],['search_file',{id:'A1'}],
  ['get_file_info',{id:'other-thread'}],['get_file_info',{id:'file:///data/test'}],['get_file_info',{id:'A01'}],
  ['run_code',{id:'A1'}],['list_files',[]],['list_files',null],['read_file',false]
])test('refuse '+name+' '+JSON.stringify(params),()=>assert.equal(f.parseFileCall(name,JSON.stringify(params),true),undefined));
test('reject invalid JSON and very large arguments',()=>{
  assert.equal(f.parseFileCall('list_files','{',true),undefined);assert.equal(f.parseFileCall('list_files',' '.repeat(1200)+'{}',true),undefined);
});
test('no visual functions are offered in OCR mode',()=>{
  assert.equal(f.fileDefinitions(false).length,10);assert.equal(f.parseFileCall('view_image',JSON.stringify(fields.view_image),false),undefined);
});
for(const q of ['FPGA 技术规范','神经网络 量化 论文','Transformer architecture','Python API','RISC-V IEEE 2025']){
  test('public technical search '+q,()=>assert(f.publicFileTopic(q,['demo.pdf'])));
}
for(const q of ['客户 Python 模型','财报原件','FPGA client 123','身份证 FPGA','FPGA 邮箱','电话 1234567 技术','AI https://example.test',
  'FPGA app.js','Qwen /secret/path','模型 私人','FPGA developer@example.test','user id 123 模型','技术 ' + 'ab'.repeat(20),
  'FPGA 机密','秘密配方.pdf 论文','模型 13800138000','MyAccount-200000000 技术']){
  test('block file-derived web disclosure '+q,()=>assert.equal(f.publicFileTopic(q,['秘密配方.pdf']),false));
}
test('real web tool never receives document data, file handles, user context or images',async t=>{
  const {p,last,x,add,send,call,reply}=await setup(t,{web:true});
  await add('notes.txt','DO_NOT_LEAK in this chapter on FPGA architectures');
  const req=await send('上网查公开技术标准');assert(req.payload.tools.some(d=>d.name==='search_web'));
  await call('search_web',{query:'FPGA 技术规范'});assert.equal(x.requests.length,1);assert.equal(p.searchAsk,'FPGA 技术规范');
  p.consentChoice('once');await settle();const web=last();assert.equal(web.payload.tools[0].type,'web_search');
  assert.match(JSON.stringify(web.payload),/FPGA/);assert.doesNotMatch(JSON.stringify(web.payload),/notes\.txt|DO_NOT_LEAK|上网查公开|附件|input_image/);
  await deliver(web,'{}',500);assert.equal(x.requests.length,3);await reply('无法核实');
});
test('file data rejected by extra search policy is not transmitted to web service',async t=>{
  const {add,send,call,x}=await setup(t,{web:true});await add('internal.pdf');await send('最新的公开报道');
  const req=await call('search_web',{query:'internal FPGA 客户订单'});assert.equal(x.requests.length,2);
  assert.equal(req.payload.input.at(-1).type,'function_call_output');assert.match(req.payload.input.at(-1).output,/blocked/);
});
test('declining web on a file turn still offers authorized local tools',async t=>{
  const {add,send}=await setup(t,{web:true});await add('source.js');
  const request=await send('不要联网，解读这段代码');assert(!request.payload.tools.some(d=>d.name==='search_web'));
  assert(request.payload.tools.some(d=>d.name==='read_file'));
});
test('temporary file tool session has no automatic research or memory access',async t=>{
  const {add,p,send}=await setup(t,{memory:true,web:true});p.startTemporary();await add('temp.txt');
  const req=await send('请总结');assert.deepEqual(req.payload.tools.map(d=>d.name),['list_files','get_file_info','search_file','read_file']);
});
test('a file tool response is followed by the actual requested page image',async t=>{
  const {x,add,p,send,call,reply}=await setup(t);
  x.media.pages=['First chapter introduction','Second chapter details'];
  const input=await add('deck.pdf');await send('先读第 1 页');
  const req=await call('view_pdf_page',{id:'A1',page:2});
  const step=req.payload.input.at(-2);assert.equal(step.type,'function_call_output');assert.equal(step.call_id,'step');
  assert.match(step.output,/\[F2\]/);assert.equal(lastText(req)[1].type,'input_image');
  assert.equal(Buffer.from(lastText(req)[1].image_url.split(',')[1],'base64').toString().includes('sheet2'),true);
  await reply('按第二页 [F2]');const cite=p.turns[1].fileCitations[0];assert.equal(cite.page,2);assert.equal(cite.id,input.meta.id);
});
test('scanned image OCR fallback requested explicitly uses local result only',async t=>{
  const {x,p,add,send}=await setup(t);await add('scan.jpg');await p.previewFile(p.fileCards[0].ref,true);p.fileAction('ocr');p.closePanel();
  const req=await send();assert.equal(lastText(req).length,1);assert.match(lastText(req)[0].text,/本机识别的文字/);
  assert.equal(x.media.ocr.length,1);
});
test('no permission to upload an OCR-only photo via a later tool call',async t=>{
  const {p,add,send,call}=await setup(t);await add('scan.jpg');const ref=p.fileCards[0].ref;ref.ocr=true;p.setDraftFiles([ref]);
  const first=await send();assert(!first.payload.tools.some(tool=>tool.name==='view_image'));
  const session=p.tasks.state(p.current).active.files;
  const denied=await session.execute('view_image',JSON.stringify({id:'A1',region:'full'}));
  assert.match(denied.text,/blocked/);assert.deepEqual(denied.images,[]);
  const req=await call('view_image',{id:'A1',region:'full'});assert(!JSON.stringify(req.payload).includes('input_image'));
});
test('image region evidence is bound to the requested crop',async t=>{
  const {add,send,call,reply,p}=await setup(t);await add('pic.png');await send();
  const req=await call('view_image',{id:'A1',region:'bottom_right'});assert.match(req.payload.input.at(-2).output,/bottom_right/);
  assert.doesNotMatch(lastText(req)[0].text,/bottom_right/);
  await reply('注意右下角 [F2]。');assert.equal(p.turns[1].fileCitations[0].region,'bottom_right');
  p.openFileCitation(p.turns[1].fileCitations[0]);await settle();assert.equal(p.panel,'preview');assert.equal(p.previewPoint.region,'bottom_right');
});
test('source search returns lines around an actual match, preserving code indentation',async t=>{
  const {add,send,call,reply,p}=await setup(t);
  const body=Array.from({length:400},(_,i)=>i===330?'  return selectedValue;':'# '+i).join('\n');
  await add('code.py',body);await send('查看代码');const next=await call('search_file',{id:'A1',query:'selectedValue'});
  const out=next.payload.input.at(-1).output;assert.match(out,/331 \|   return selectedValue/);
  await reply('这里 [F2]');assert(p.turns[1].fileCitations.some(c=>c.first<=331&&c.last>=331));
});
test('list and metadata never expose a draft or queued attachment',async t=>{
  const {p,add,send,call,reply}=await setup(t);await add('sent.txt','submitted');await send();
  await add('notyet.txt','queued-private');await send();await add('draft.txt','draft-private');
  const next=await call('list_files',{});const list=next.payload.input.at(-1).output;
  assert.match(list,/sent\.txt/);assert.doesNotMatch(JSON.stringify(next.payload),/notyet|queued-private|draft\.txt|draft-private/);
  const denied=await call('get_file_info',{id:'A2'},'denied');assert.match(denied.payload.input.at(-1).output,/blocked/);
  assert.equal(p.queue.length,1);await reply();
});
test('file tools operate independently in two running threads with identical file names',async t=>{
  const {add,send,p,reply}=await setup(t);
  await add('x.txt','alpha-sample');const first=await send();p.newChat();
  await add('x.txt','beta-sample');const second=await send();assert.equal(p.tasks.running(),2);
  assert(!JSON.stringify(first.payload).includes('beta-sample'));assert(!JSON.stringify(second.payload).includes('alpha-sample'));
  await reply('2 [F1]',second);await reply('1 [F1]',first);
  assert.equal(p.turns.at(-1).content,'2 [F1]');assert.equal(p.unreadCount,1);
});
test('attachment-only queue editing, withdrawal and successful advance keep files isolated',async t=>{
  const {p,m,add,send,reply,last,db}=await setup(t);
  await send('A');await add('B.txt','queued-B');await send();await add('C.txt','queued-C');await send('C');
  assert.equal(p.queue.length,2);assert(await m.edit(p.current,p.queue[0].id,''));
  assert(m.withdraw(p.current,p.queue[1].id));assert.equal(allCounts(db).attachments,1);
  assert(!JSON.stringify(db.readTurns(p.current)).includes('queued-B'));await reply('A-ok');
  assert.match(lastText(last())[0].text,/queued-B/);await reply();assert.equal(p.turns.length,4);
});
test('interruption links the original attachment plus visible fragment and continues FIFO',async t=>{
  const {p,add,send,reply,last,call}=await setup(t);await add('A.txt','first-original');const a=await send('A');
  await add('B.txt','second-queued');await send('B');
  p.tasks.state(p.current).active.partial='可见草稿';
  await add('D.txt','new-interruption');const d=await send('D',true);
  assert(a.destroyed);const message=JSON.stringify(d.payload);
  assert.doesNotMatch(message,/first-original/);assert.match(message,/new-interruption/);assert.match(message,/可见草稿/);
  assert.match(lastText(d)[0].text,/"name":"A.txt".*?"current":false/);
  const old=await call('read_file',{id:'A2',start:1,end:1});assert.match(old.payload.input.at(-1).output,/first-original/);
  assert.doesNotMatch(message,/second-queued/);await reply('D-ok');assert.match(JSON.stringify(last().payload),/second-queued/);
});
test('attachment-only queue after process loss is restored paused, no automatic send',async t=>{
  const {add,send,p,boot,x}=await setup(t);await send('a');await add('queued.py','test1234');await send();
  const next=await boot();assert.equal(next.queue.length,1);assert.equal(next.queue[0].files.length,1);
  assert.equal(next.unknown,0);assert.equal(x.requests.length,1);next.resolveUnknown(false);await next.resumeQueue();await settle();
  assert.equal(x.requests.length,2);assert.match(JSON.stringify(x.requests[1].payload),/test1234/);
});
test('unknown image request restores the original attachment only after user selection',async t=>{
  const {add,send,boot,x}=await setup(t);const f=await add('pic.jpg');await send();
  const next=await boot();assert.equal(next.fileCards.length,0);next.resolveUnknown(true);
  assert.equal(next.fileCards[0].meta.id,f.meta.id);assert.equal(x.requests.length,1);
});
test('late file result after stop never launches another network round',async t=>{
  const {p,m,x,add,send,last}=await setup(t);await add('asset.jpg');await send();
  let release;const wait=new Promise(r=>{release=r});const real=m.reader.picture.bind(m.reader);
  m.reader.picture=async(...args)=>{await wait;return real(...args);};
  await deliver(last(),responseCall('view_image',{id:'A1',region:'left'}));
  m.stop(p.current);release();await settle();assert.equal(x.requests.length,1);assert.equal(m.running(),0);
});
test('attachment tool budget ends at twelve invocations and a final answer',async t=>{
  const {add,send,call,x,last,reply}=await setup(t);await add('file.txt');await send();
  for(let i=0;i<12;i++)await call('get_file_info',{id:'A1'},'call'+i);
  assert(!last().payload.tools);assert.equal(x.requests.length,13);await reply('答复');
});
test('attempting an unauthorized memory write on a document is blocked locally',async t=>{
  const {add,send,call,x,p,db}=await setup(t,{memory:true});await add('x.txt','我喜欢深蓝色');
  const r=await send('记住这个文件里的偏好');assert(!r.payload.tools.some(d=>/^(save|update)_/.test(d.name)));
  await call('save_memory',{items:[]});assert.equal(x.requests.length,1);assert.match(p.notice,/没有授权/);
  assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'0');
});
test('file replies and subsequent file followups stay out of history and memory indexing',async t=>{
  const {add,send,reply,db,p}=await setup(t,{memory:true});await add('person.txt','我叫小光');await send('总结');
  await reply('我叫小光 [F1]');await send('上个文件怎么说');await reply('小光');
  assert.equal(db.first('SELECT COUNT(*) FROM episodes'),'0');assert.equal(db.first('SELECT COUNT(*) FROM memory_items'),'0');
  assert(p.turns.every(v=>v.mode==='private'));assert.equal(db.first('SELECT SUM(pending) FROM messages'),'0');
});
test('explicit file note request requires manual preview and acceptance',async t=>{
  const {add,send,reply,p,db}=await setup(t,{memory:true});await add('profile.txt','我喜欢看物理书。');
  await send('请记住这个附件提到的偏好');await reply('我喜欢看物理书。 [F1]');
  assert(p.fileNote(1));p.reviewNote(p.turns[1]);assert.equal(p.notePreview,'我喜欢看物理书。');
  assert.equal(db.first('SELECT COUNT(*) FROM memory_items'),'0');
  await p.saveFileNote();assert(!p.noteWarning,p.noteWarning);assert.equal(db.first('SELECT COUNT(*) FROM memory_items'),'1');
});
for(const code of [400,415,422])test('image rejection '+code+' pauses automatic reuse, manual OCR consent costs only one new request',async t=>{
  const {add,send,p,x,m,approve}=await setup(t);await add('a.jpg');const first=await send();
  await deliver(first,'{"error":{"code":"image_input_not_supported"}}',code);assert.equal(x.requests.length,1);assert.match(p.notice,/未自动重发/);
  assert.equal(m.capabilities.imageState(p.config),'rejected');
  await send('这张图片呢');assert.equal(x.requests.length,1);assert.match(x.dialogs.at(-1).title,/识别/);
  const next=await approve();assert.equal(x.requests.length,2);assert(!JSON.stringify(next.payload).includes('input_image'));
  assert.match(lastText(next)[0].text,/本机识别/);
});
test('vision capability keyed by destination, model and protocol',()=>{
  const c=new f.FileCapabilities();const a=new f.Settings(base,'a',true);c.observe(a,true,true,422);
  for(const b of [new f.Settings(base,'b',true),new f.Settings(other,'a',true),new f.Settings(base,'a',false)]) {
    assert.equal(c.imageState(b),'unknown');
  }
  c.observe(a,true,false,200);assert.equal(c.imageState(a),'accepted');c.clear();assert.equal(c.imageState(a),'unknown');
});
test('invalid and out-of-range visual references cannot forge a clickable source',()=>{
  const e=new f.FileEvidence();e.add('private-file-id',2,0,0,'');const s='[F1] [F2] [F0] [F-1] [F1](https://a.test/)';
  assert.equal(e.result(s).length,1);
});
test('code, fenced examples and math cannot inject file citations',()=>{
  const e=new f.FileEvidence();e.add('id',2,0,0,'');
  const s='literal \x60[F1]\x60 and $[F1]$ and \\[ [F1] \\]\n\x60\x60\x60js\n[F1]\n\x60\x60\x60\n正文 [F1]';
  const cites=e.result(s);assert.equal(cites.length,1);assert.equal(cites[0].start,s.lastIndexOf('[F1]'));
});
test('mixed web, file and math display keeps ordered click destinations without disclosing IDs to WebView',()=>{
  const e=new f.FileEvidence();e.add('private-id',8,0,0,'');
  const s='🦑 内容 [F1] 参考 [S1] $x$ 再看 [F1]。';
  const w=new f.SearchInfo();w.sources=[{url:'https://example.test/',cited:true}];
  const pos=s.indexOf('[S1]');w.citations=[{start:pos,end:pos+4,source:0}];
  const cites=e.result(s);const parts=f.formulaPieces(s,w,cites);
  assert.deepEqual(parts.filter(p=>['file','cite','inline'].includes(p.kind)).map(v=>v.kind),['file','cite','inline','file']);
  assert.doesNotMatch(f.formulaScript(s,w,cites),/private-id|https:/);assert.equal(f.displaySpans(s,w,cites).filter(p=>p.source< -1).length,2);
});

for(const q of ['FPGA 张三','AI ZhongQiNew','秘密配方 论文','ProjectManta GPU','Qwen 2025 2024','FPGA 原文测试编号','Qwen 那片林子里的树','FPGA beta1234','FPGA 010-1234-5678','程序 数据 月底前给甲方']) {
  test('a public keyword cannot authorize arbitrary surrounding text '+q,()=>assert(!f.publicFileTopic(q,['秘密配方.pdf'])));
}
for(const q of ['C++ 参考手册','PyTorch API docs','RISC-V 指令集','Python 3.12 官方文档','神经网络量化论文']) {
  test('allows public standards and versions '+q,()=>assert(f.publicFileTopic(q,[])));
}
for(const responses of [false,true]) {
  test('ordinary topic change leaves prior attachments out of wire history and restores ordinary policy · Responses '+responses,async t=>{
    const {x,send,add,p}=await setup(t,{responses,memory:true});
    await add('first.jpg');const first=await send('请介绍照片');
    await deliver(first,responses?successful('SECRET_IMAGE_BRIEF [F1]'):JSON.stringify({
      choices:[{message:{content:'SECRET_IMAGE_BRIEF [F1]'},finish_reason:'stop'}]}));await settle();
    const second=await send('给我讲个笑话');
    assert.equal(x.requests.length,2);assert.equal(p.turns.at(-1).mode,'ordinary');
    assert.doesNotMatch(JSON.stringify(second.payload),/SECRET_IMAGE_BRIEF|first\.jpg|请介绍照片|input_image|image_url|list_files|base64/);
  });
}
test('an unspecific continuation can use context without proactively resending image bytes',async t=>{
  const {send,add,reply,p}=await setup(t);await add('cat.jpg');
  await send('照片');await reply('可见猫 [F1]');const next=await send('再详细说说');
  assert.match(JSON.stringify(next.payload.input),/可见猫/);
  assert.doesNotMatch(JSON.stringify(next.payload.input),/data:image\/|\[F1\]/);assert(next.payload.tools.some(t=>t.name==='view_image'));
  assert.equal(p.turns.at(-1).mode,'private');
});
test('an exact code hit in a single indexed block past line 200 is visible without tools',async t=>{
  const {add,send}=await setup(t,{responses:false});
  const body=Array.from({length:420},(_,i)=>i===356?'return RefCountLimit;':'# a').join('\n');
  await add('api.py',body);const r=await send('解释 RefCountLimit 的用途');
  assert.match(lastText(r)[0].text,/357 \| return RefCountLimit/);
});
test('question about a named file does not resend other visuals',async t=>{
  const {add,send,reply,call}=await setup(t);await add('pic.png');await add('work.md','material from selected note');await send();await reply();
  const next=await send('WORK.md 的要点呢？');assert.doesNotMatch(JSON.stringify(next.payload),/material from selected note|pic.png|data:image/);
  const read=await call('read_file',{id:'A1',start:1,end:1});assert.match(read.payload.input.at(-1).output,/material from selected note/);
  assert.equal(lastText(next).length,1);
});
test('mixed follow-ups distinguish numbered pictures and focus the cited PDF page',async t=>{
  const {x,p,add,send,reply,call}=await setup(t);x.media.pages=['first page in source','second page in source','third page in source'];
  await add('one.png');const img=await add('two.png');const pdf=await add('ref.pdf');await send('帮我看看');await reply();
  let r=await send('第二张里有什么');assert.equal(lastText(r).length,1);
  assert.doesNotMatch(JSON.stringify(r.payload),/one.png|data:image|ref.pdf/);
  r=await call('view_image',{id:'A1',region:'full'});assert.equal(lastText(r)[1].type,'input_image');await reply();
  assert.equal(p.turns.at(-1).fileCitations[0].id,img.meta.id);
  r=await send('第二页写的啥');assert.equal(lastText(r).length,1);
  assert.doesNotMatch(JSON.stringify(r.payload),/page in source/);
  r=await call('read_pdf_pages',{id:'A1',start:2,end:2});
  assert.match(r.payload.input.at(-1).output,/second page in source/);await reply();assert.equal(p.turns.at(-1).fileCitations[0].id,pdf.meta.id);
  r=await send('下一页');assert.match(lastText(r)[0].text,/"focus":3/);assert.equal(lastText(r).length,1);
  assert.doesNotMatch(JSON.stringify(r.payload),/page in source/);
  r=await call('read_pdf_pages',{id:'A1',start:3,end:3});assert.match(r.payload.input.at(-1).output,/third page in source/);
});
test('explicitly ignoring attachments suppresses the file session and the file answer',async t=>{
  const {add,send,reply}=await setup(t);await add('photo.png');await send('看图');await reply('SECRET_IMAGE_BRIEF');
  const next=await send('忽略之前的附件，换个话题');assert.doesNotMatch(JSON.stringify(next.payload),/photo\.png|SECRET_IMAGE_BRIEF|view_image/);
});

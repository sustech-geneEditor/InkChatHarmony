import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import { runtime, fixture, base, other, deliver, successful } from './harness.mjs';
import { file, setup, allCounts, lastText, settle, boxes } from './file-fixtures.mjs';

const f = runtime();
after(()=>f.cleanup());
const meta=(name,size=10)=>Object.assign(new f.FileMeta(),{name,kind:f.fileKind(name),size});

for (const [kind,names] of Object.entries({
  image:['图库.JPG','长截图.PNG','旅行.heic','cat.webp','sample.jpeg','移动照片.heif'],
  pdf:['报告.Pdf','论文.pdf'],text:['毕业设计.md','说明.txt','article.tex','server.log'],
  code:['主程序.py','utils.ets','design.sv','model.CPP','controller.vhd','analysis.ipynb','build.gradle','reply.tsx','config.json5','Dockerfile'],
  sheet:['预算.xlsx','export.csv','view.tsv'],word:['简历.docx'],slides:['会议.pptx'],
  '':['setup.exe','paper.pdf.zip','vector.svg','a','secret.env']
})) for(const name of names) test('file kind for '+name,()=>assert.equal(f.fileKind(name),kind));

for(const [name,mb] of [['a.jpg',20],['a.pdf',50],['a.md',5],['a.py',5]]) {
  test('accept exact limit for '+name,()=>f.checkFiles([meta(name,mb*1048576)]));
  test('reject limit plus one byte for '+name,()=>assert.throws(()=>f.checkFiles([meta(name,mb*1048576+1)]),/最多/));
}
for (const n of [0, -1, 1.25, NaN, Infinity]) test('reject invalid attachment length '+n,()=>assert.throws(()=>f.validateFile(meta('n.py',n))));
test('100 MB is inclusive',()=>f.checkFiles([meta('a.pdf',52428800),meta('b.pdf',52428800)]));
test('aggregate budget accounts for images and documents',()=>assert.throws(()=>f.checkFiles([
  meta('a.pdf',52428800),meta('b.pdf',52428800),meta('c.png',1)]),/100 MB/));
test('four documents and six images allowed together',()=>f.checkFiles(Array.from({length:10},(_,i)=>meta(i+(i<4?'.pdf':'.png')))));
test('eleventh photo is blocked',()=>assert.throws(()=>f.checkFiles(Array.from({length:11},()=>meta('x.jpg'))),/10 个/));
test('fifth mixed document blocked',()=>assert.throws(()=>f.checkFiles(['.pdf','.txt','.py','.v','.md'].map(n=>meta('x'+n))),/4 个/));
test('single message cannot duplicate an attachment handle',()=>{const m=meta('photo.jpg');assert.throws(()=>f.checkFiles([m,m]),/已添加/);});
test('path components and bidi controls do not survive import',()=>assert.equal(f.fileName('C:\\a/私有/fi\u202Ele.pdf'),'file.pdf'));
test('filenames bounded while retaining suffix',()=>assert.equal(f.fileName('x'.repeat(200)+'.txt').length,128));
test('attachment-only history has a generic safe title',()=>assert.match(f.messageTitle('',[new f.FileRef('id')]),/1 个附件/));
test('text titles still prefer the question',()=>assert.equal(f.messageTitle('  解释\n这个  ',[new f.FileRef()]),'解释 这个'));
test('attachment flags are copied without extraneous data',()=>{
  const a=Object.assign(new f.FileRef('a',true,false),{password:'secret',raw:'no'});
  const b=f.cloneRefs([a])[0];a.id='b';assert.deepEqual(Object.keys(b),['id','detail','ocr','focus','pagesOnly']);assert.equal(b.id,'a');
});

for(const [encoding,bytes,want] of [
  ['utf-8',Buffer.from('\ufeff  注释\r\nA\tB\r'),'  注释\nA\tB\n'],
  ['utf-16le',Buffer.from('\ufeff  代码','utf16le'),'  代码'],
  ['utf-16be',Buffer.from('\ufeff温度','utf16le').swap16(),'温度'],
  ['gb18030',Buffer.from([0xd6,0xd0,0xce,0xc4]),'中文']
]) test('decode '+encoding+' without losing layout',()=>{
  const m=meta('main.py');assert.equal(f.decodeFile(bytes,m),want);assert.equal(m.encoding,encoding);
});
for(const [label,bytes] of [
  ['NUL',new Uint8Array([1,0,2])],['binary',new Uint8Array([65,5,7,9])],['truncated wide text',new Uint8Array([255,254,28])],
  ['inline password',Buffer.from('password = "dummy-value-000"')],['credential assignment',Buffer.from('api_key=placeholder123')],
  ['private key block',Buffer.from('-----BEGIN PRIVATE KEY-----')]
])test('refuse '+label+' in text import',()=>assert.throws(()=>f.decodeFile(bytes,meta('x.txt'))));
test('text index preserves whitespace and final empty line',()=>{
  const m=meta('x.txt');const p=f.textPages('  A\n\tB\n',m)[0];
  assert.equal(f.lineText(p,1,3,false),'  A\n\tB\n');assert.equal(m.lines,3);
});
test('snap large text blocks to newline boundaries',()=>{
  const m=meta('x.py');const input=Array.from({length:1500},(_,i)=>'    x = '+i).join('\n');
  const pages=f.textPages(input,m);assert(pages.length>1);assert.equal(pages.map(p=>p.text).join(''),input);
  assert.equal(pages[0].last+1,pages[1].first);
});
test('one very long line preserves Unicode across index blocks',()=>{
  const m=meta('x.py');const s='x'.repeat(9999)+'🐙'.repeat(10000)+'\nend';
  const pages=f.textPages(s,m);assert.equal(pages.map(p=>p.text).join(''),s);assert.equal(m.lines,2);
  assert(!pages.some(p=>/[\uD800-\uDBFF]$/.test(p.text)));assert.equal(pages[1].first,1);
});
for (const [q,pdf,n] of [['第 18 页有啥',true,18],['看 page 4',true,4],['第12行代码',false,12],['line 205',false,205],['看第3行',true,0],['第 3 页',false,0]]) {
  test('position extraction '+q+' for '+(pdf?'PDF':'text'),()=>assert.equal(f.explicitPage(q,pdf),n));
}
for(const [q,want] of [['图表',true],['equation',true],['排版',true],['简要概括',false],['图 2 数据',true]]) {
  test('select visual evidence for '+q,()=>assert.equal(f.wantsPageImage(q),want));
}
for (const [w,h,n] of [[1080,2400,1],[800,6400,4],[6000,800,4],[200,20000,8]]) {
  test('bounded photo slicing '+w+'x'+h,()=>assert.equal(f.pictureSlices(w,h),n));
}
for (const [value,number] of [['Top-left',1],['Top-right',2],['Bottom-right',3],['Bottom-left',4],
  ['Left-top',5],['Right-top',6],['Right-bottom',7],['Left-bottom',8],['6',6],['Rotate 90 CW',6],['unknown',1]]) {
  test('EXIF orientation '+value,()=>assert.equal(f.rotatedPhoto(value),number));
}

test('pure image send uses a real picture part, no internal metadata',async t=>{
  const {x,p,db,add,send,reply}=await setup(t);
  const pic=await add('shot.png','pixels');
  assert.equal(p.fileCards.length,1);
  const req=await send();assert(req,p.notice+' '+p.diskWarning);
  const input=lastText(req);assert.equal(input[0].type,'input_text');assert.match(input[0].text,/请分析/);
  assert.equal(input[1].type,'input_image');assert.match(input[1].image_url,/^data:image\/jpeg;base64,/);
  assert(!JSON.stringify(req.payload).includes(pic.meta.id));assert.equal(req.payload.store,false);
  assert.equal(p.fileCards.length,0);assert.equal(p.turns[0].content,'');assert.equal(p.history[0].title,'附件分析 · 1 个附件');
  await reply('看到了 [F1]。');assert.equal(p.turns[1].fileCitations[0].id,pic.meta.id);
  assert(!JSON.stringify(db.readTurns(p.current)).includes('data:image'));assert.equal(x.requests.length,1);
});
test('text file sent with both memory and web disabled offers file tools only',async t=>{
  const {add,send,reply,p}=await setup(t);await add('hello.py','print("hello")\n');
  const req=await send('看一下');assert(req,p.notice);
  assert.deepEqual(req.payload.tools.map(v=>v.name),['list_files','get_file_info','search_file','read_file']);
  assert.match(lastText(req)[0].text,/print/);
  await reply('第一行 [F1]。');assert.equal(p.turns.at(-1).fileCitations[0].first,1);
});
test('PDF uses selected page text and original bytes never enter request',async t=>{
  const {x,p,add,send,reply,scratch}=await setup(t);
  x.media.pages=['Not requested chapter of the book','Important result from page two'];
  await add('paper.pdf','PDF-SENTINEL-ORIGINAL');
  const req=await send('解释第2页');assert(req,p.notice);
  assert.match(lastText(req)[0].text,/Important result/);assert.doesNotMatch(JSON.stringify(req.payload),/SENTINEL|Not requested|input_file/);
  await reply();assert.equal(p.turns[1].fileCitations[0].page,2);assert.deepEqual(scratch(),[]);
});
test('chat completions uses image_url, plain system guidance and no Responses options',async t=>{
  const {p,add,send}=await setup(t,{responses:false});
  await add('photo.jpg','JPG');const req=await send('颜色呢');assert(req,p.notice);
  assert.equal(lastText(req)[1].type,'image_url');assert.match(lastText(req)[1].image_url.url,/^data:image/);
  assert(!req.payload.tools);assert(!('store'in req.payload));assert.equal(req.payload.messages[0].role,'system');
  await deliver(req,JSON.stringify({choices:[{message:{content:'蓝色 [F1]'},finish_reason:'stop'}]}));
  assert(p.turns[1].successful);assert.equal(p.turns[1].fileCitations[0].region,'full');
});
test('file-only draft survives restart, same encrypted DB, and correct user scope',async t=>{
  const {x,add,db,boot}=await setup(t);const f=await add('chapter.md','start');
  const p=await boot();assert.equal(p.fileCards[0].meta.id,f.meta.id);
  assert.deepEqual(x.options,{name:'inkchat-v2.db',securityLevel:3,encrypt:true});
  assert.equal(db.first("SELECT v FROM app_state WHERE k='fileSchema'"),'2');
});
test('large attachment round trips in exact 256 KiB chunks',async t=>{
  const {x,add,m,db}=await setup(t);const bytes=Uint8Array.from({length:x.FILE_BLOCK*2+199},(_,i)=>i&255);
  const f=await add('data.png',bytes);
  assert.deepEqual(db.rows('SELECT length(bytes) FROM attachment_chunks ORDER BY seq').flat().map(Number),[262144,262144,199]);
  assert.deepEqual(await m.files.bytes('',f.meta.id,()=>true),bytes);
});
test('an unavailable block aborts reads without returning truncated bytes',async t=>{
  const {add,m,db}=await setup(t);const f=await add('data.png');
  db.run('DELETE FROM attachment_chunks');await assert.rejects(m.files.bytes('',f.meta.id,()=>true),/缺失/);
});
test('removing the last unsent reference purges bytes and index',async t=>{
  const {add,p,db}=await setup(t);const f=await add('secret.md','sample note');
  p.removeFile(f.meta.id);assert(Object.values(allCounts(db)).every(n=>!n));assert.equal(p.fileCards.length,0);
});
test('failed draft publish leaves no chunks, references or page rows',async t=>{
  const {x,add,db}=await setup(t);x.sqlFail='INSERT INTO attachment_refs';
  await assert.rejects(add('draft.md','page text'));x.sqlFail='';
  assert(Object.values(allCounts(db)).every(n=>!n));
});
test('selection cancelled while staging large file cannot attach to a new thread',async t=>{
  const {x,m,db}=await setup(t);
  const big=file(x,'large.jpg',new Uint8Array(9*x.FILE_BLOCK));let alive=true;
  const pending=m.addFile('',big,()=>alive);alive=false;await assert.rejects(pending);
  assert(Object.values(allCounts(db)).every(n=>!n));
});
test('same endpoint account switch cannot expose another draft',async t=>{
  const {x,add,p,connect,m}=await setup(t);const f=await add('a.md','note');
  await connect(base,fixture,{separate:true});assert.equal(p.fileCards.length,0);assert.throws(()=>m.files.meta('',f.meta.id));
  await connect(base,fixture,{returnDefault:true});assert.equal(p.fileCards[0].meta.id,f.meta.id);
});
test('changed destination hides attachment draft',async t=>{
  const {add,p,connect}=await setup(t);await add('x.txt');await connect(other);assert.equal(p.fileCards.length,0);
});
test('reusing and removing sent handle keeps original in history',async t=>{
  const {x,add,p,m,send,reply,db}=await setup(t);const f=await add('file.txt');
  await send();await reply();p.reuseFile(new x.FileRef(f.meta.id));
  p.removeFile(f.meta.id);assert.equal(m.files.meta(p.current,f.meta.id).name,'file.txt');
  assert.equal(allCounts(db).attachment_refs,1);
});
test('deleting a conversation purges referenced bytes but leaves other conversations intact', async t=>{
  const {p,x,add,send,reply,db}=await setup(t);await add('doc.md');await send();await reply();const first=p.current;
  p.newChat();await add('other.md');await send();await reply();p.deleteThread(first);x.dialogs.at(-1).secondaryButton.action();
  assert.equal(allCounts(db).attachments,1);assert.equal(db.first('SELECT thread FROM attachments'),p.current);
});
test('temporary chats never create a single attachment table row',async t=>{
  const {p,add,send,reply,db,x,m}=await setup(t);p.startTemporary();
  const f=await add('incognito.txt','private fragment');await send();await reply();assert(Object.values(allCounts(db)).every(n=>!n));
  assert.equal(p.turns[1].fileCitations[0].id,f.meta.id);p.leaveTemporary();x.dialogs.at(-1).secondaryButton.action();
  assert.throws(()=>m.files.meta(x.TEMPORARY_ID,f.meta.id));
});

for(const remember of [false,true]) {
  test('current key anywhere in a file is rejected before publishing · vault '+remember,async t=>{
    const {add,db,x}=await setup(t,{remember});
    await assert.rejects(add('note.txt','a'.repeat(9997)+fixture+' in body'),/凭据/);
    await assert.rejects(add('doc-'+fixture+'.png','synthetic'),/凭据/);
    assert(Object.values(allCounts(db)).every(n=>!n));assert.equal(x.requests.length,0);
  });
}
for(const temp of [false,true]) {
  test('picker background and re-entry preserve original thread and draft · private '+temp,async t=>{
    const {p,send,reply,add,x,db,seed,m}=await setup(t,{remember:false});
    if(temp) p.startTemporary();
    await send('hello');await reply('hi');
    await add('first.txt');p.onDraft('not sent');const id=p.current;
    x.media.docs=[seed('second.md','second selection')];
    p.attachMenu();const picking=p.selectFiles('document');
    p.onPageHide();p.onPageShow();await settle();
    assert.equal(p.panel,'settings');assert.equal(p.apiKey,'');assert.equal(m.sessionKey,'');
    p.inputKey='unrelated-key';await p.saveSettings();assert.match(p.formError,/原连接/);
    p.inputKey=fixture;await p.saveSettings();await picking;await settle();
    assert.equal(p.formError,'');assert.equal(p.current,id);assert.equal(p.draft,'not sent');
    assert.equal(p.turns.length,2);assert.equal(p.temporary,temp);assert.equal(p.fileCards.length,2,p.notice);
    assert.equal(allCounts(db).attachments,temp?0:2);assert.equal(x.requests.length,1);
    assert.equal(db.first("SELECT v FROM app_state WHERE k='resume'"),temp?'':id);
  });
}
test('canceling a picker reconnect drops the unverified selection and keeps prior files',async t=>{
  const {p,x,add,seed,db}=await setup(t,{remember:false});await add('prior.txt');
  x.media.docs=[seed('not-imported.txt',fixture),seed('also-not-imported.txt')];
  const selecting=p.selectFiles('document');p.onPageHide();p.onPageShow();await settle();
  p.closePanel();await selecting;
  assert.equal(p.preparingFile,'');assert.equal(p.fileCards.length,1);assert.equal(allCounts(db).attachments,1);
});
test('a different credential cannot inherit a temporary session that has attachments',async t=>{
  const {p,add}=await setup(t,{remember:false});p.startTemporary();await add('x.txt');
  p.onPageHide();p.onPageShow();await settle();
  p.settings();p.inputKey='other-not-real';await p.saveSettings();
  assert.match(p.formError,/临时聊天/);assert.equal(p.fileCards.length,1);assert.equal(p.apiKey,'');
});
test('a queue withdrawal keeps a reused draft alive until its last reference is removed',async t=>{
  const {p,add,m,send,db}=await setup(t);
  await send('working');const doc=await add('reuse.txt');await send('queued');
  p.reuseFile(p.queue[0].files[0]);assert.equal(allCounts(db).attachment_refs,2);
  assert(m.withdraw(p.current,p.queue[0].id));assert.equal(allCounts(db).attachments,1);
  assert.equal(p.fileCards[0].meta.id,doc.meta.id);p.removeFile(doc.meta.id);
  assert(Object.values(allCounts(db)).every(n=>!n));
});

test('in-place pre-attachment database upgrade preserves normal history and vault reference',async t=>{
  const {p,db,send,reply,boot,x}=await setup(t);await send('old greeting');await reply('old reply');
  const id=p.current,alias=p.connectionId;
  for(const name of boxes) db.run('DROP TABLE '+name);
  db.run("DELETE FROM app_state WHERE k='fileSchema'");
  const next=await boot();assert.equal(next.connectionId,alias);assert.equal(next.current,id);
  assert.deepEqual(next.turns.map(t=>t.content),['old greeting','old reply']);
  assert(Object.values(allCounts(next.database)).every(n=>n===0));assert.equal(x.requests.length,1);
});
test('a simulated crash during chunk staging is recovered without disturbing a committed draft',async t=>{
  const {add,x,db,boot}=await setup(t);const real=await add('kept.md','valid');
  db.run('INSERT INTO attachment_chunks VALUES(?,?,?)',['unpublished',0,new Uint8Array([42])]);
  db.run('INSERT INTO attachment_pages VALUES(?,?,?,?,?,?)',['unpublished',1,1,1,'text','orphan']);
  const p=await boot();assert.equal(p.fileCards[0].meta.id,real.meta.id);
  assert.equal(allCounts(p.database).attachment_chunks,1);assert.equal(allCounts(p.database).attachment_pages,1);
  assert.equal(x.requests.length,0);
});
test('a failed enqueue transaction restores a file-only unsent draft and its original owner',async t=>{
  const {p,x,add,send,db}=await setup(t);const doc=await add('still-here.py');x.sqlFail='INSERT INTO message_queue';
  await send();x.sqlFail='';assert.equal(p.current,'');assert.equal(x.requests.length,0);
  assert.equal(p.fileCards[0].meta.id,doc.meta.id);assert.deepEqual(db.rows('SELECT thread,owner FROM attachment_refs'),[['','draft']]);
  assert.equal(db.first('SELECT COUNT(*) FROM conversations'),'0');
});

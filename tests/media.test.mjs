import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync, existsSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {setup,file,lastText,allCounts,settle} from './file-fixtures.mjs';

test('photo picker and document picker import only granted files and never open clipboard in the background',async t=>{
  const {x,p,seed}=await setup(t);
  x.media.album=[seed('snap.PNG','camera bytes')];x.media.docs=[seed('lesson.md','overview')];
  p.attachMenu();assert.equal(p.panel,'attachments');await p.selectFiles('album');assert.equal(p.panel,'');
  assert.equal(x.media.lastAlbum.maxSelectNumber,10);assert.equal(x.media.lastAlbum.MIMEType,1);
  p.attachMenu();await p.selectFiles('document');assert.equal(x.media.lastDoc.maxSelectNumber,9);
  assert.equal(p.fileCards.length,2,p.notice);assert.equal(x.media.pasteReads,0);
  assert.equal(x.requests.length,0);assert.equal(readFileSync(x.media.album[0],'utf8'),'camera bytes');
});
test('picker handles short reads without padding or duplication',async t=>{
  const {x,seed}=await setup(t);const path=seed('example.js','hello world');
  x.media.readCap=2;const f=await x.fromSelection(path,false);
  assert.equal(new TextDecoder().decode(f.bytes),'hello world');assert.equal(x.media.closed,1);
});
test('a picker cancellation leaves draft and files unchanged',async t=>{
  const {p,add}=await setup(t);await add('f.md');p.onDraft('a note');p.attachMenu();await p.selectFiles('album');
  assert.equal(p.fileCards.length,1);assert.equal(p.draft,'a note');assert.equal(p.preparingFile,'');
});
test('multi-select retains a retryable error next to valid files and originals',async t=>{
  const {x,p,seed}=await setup(t);x.media.docs=[seed('private.xlsx'),seed('readme.md')];
  await p.selectFiles('document');assert.equal(p.fileCards.length,2);assert.equal(p.fileCards[1].meta.name,'readme.md');
  assert(x.media.docs.every(existsSync));assert.equal(p.fileCards[0].status,'failed');
});
test('camera picker stores only an app-owned transient JPEG and deletes the capture after import',async t=>{
  const {x,p,scratch}=await setup(t);x.media.camera=true;p.attachMenu();await p.selectFiles('camera');
  assert.equal(p.fileCards[0].meta.name,'拍照.jpg');assert.equal(x.media.removed.length,1);assert.deepEqual(scratch(),[]);
});
test('camera cancel leaves no temporary file',async t=>{
  const {p,scratch}=await setup(t);await p.selectFiles('camera');assert.equal(p.fileCards.length,0);assert.deepEqual(scratch(),[]);
});
test('authorized clipboard image is encoded without metadata, never sending clipboard text',async t=>{
  const {x,p}=await setup(t);x.media.paste=true;await p.selectFiles('paste');
  assert.equal(p.fileCards.length,1);assert.equal(x.media.pasteReads,1);assert(x.media.packed.every(o=>o.needsPackProperties===false));
  assert(x.media.pixels.every(p=>p.released));assert.equal(p.fileCards[0].meta.name,'粘贴图片.jpg');
});
test('non-image clipboard content fails closed',async t=>{
  const {x,p}=await setup(t);await p.selectFiles('paste');assert.equal(p.fileCards.length,0);
  assert.match(p.notice,/复制一张/);assert.equal(x.requests.length,0);
});
test('long screenshot uses overlapping cropped image inputs without a tool-capable provider',async t=>{
  const {x,add,send}=await setup(t,{responses:false});Object.assign(x.media,{width:800,height:7600});await add('scroll.png');
  const req=await send();const images=lastText(req).slice(1);
  assert.equal(images.length,6);assert.equal(x.media.pixels[1].size.height,1600);
  assert.equal(x.media.pixels[1].transforms.length,0);const pieces=x.media.pixels.slice(2).map(p=>p.transforms.at(-1)[1]);
  for(let i=1;i<pieces.length;i++)assert(pieces[i].y<pieces[i-1].y+pieces[i-1].size.height);
  assert.equal(pieces[0].y,0);assert(x.media.pixels.every(p=>p.released));
});
test('ordinary and high-resolution modes change pixel dimensions before encoding',async t=>{
  const {x,add,p,send}=await setup(t);Object.assign(x.media,{width:4000,height:3000});
  await add('a.png');await add('b.jpg');
  await p.previewFile(p.fileCards[1].ref,true);p.fileAction('detail');p.closePanel();await send();
  assert.deepEqual(x.media.decoded.slice(-2).map(o=>o.desiredSize.width),[1600,2560]);
});
test('orientation correction swaps output dimensions before taking a named image crop',async t=>{
  const {x}=await setup(t);x.media.orientation='Right-top';
  const d=await x.processPicture(new ArrayBuffer(10),'detail','bottom_left');
  assert.equal(d.width,900);assert.equal(d.height,1200);
  assert.deepEqual(x.media.pixels[0].transforms,[['rotate',90],['crop',{x:0,y:480,size:{width:540,height:720}}]]);
});
test('oversized pixel dimensions are rejected before allocating a decoded buffer',async t=>{
  const {x,add}=await setup(t);Object.assign(x.media,{width:100000,height:100000});
  await assert.rejects(add('enormous.jpg'));assert.equal(x.media.pixels.length,0);
});
test('a failed image pack releases its pixel map',async t=>{
  const {x,add,m,p}=await setup(t);x.media.packFail=true;const saved=await add('bad.png');
  assert(x.media.pixels[0].released);assert(saved.meta.previewIssue);assert.equal(saved.thumbnail,'');
  await assert.rejects(m.reader.picture(p.current,saved.meta,'auto','full',()=>true));
  assert(x.media.pixels.at(-1).released);x.media.packFail=false;
  assert.equal((await m.reader.picture(p.current,saved.meta,'preview','full',()=>true)).images.length,1);
});
test('file preview reorder, flags and deletion are faithfully persisted',async t=>{
  const {p,add,boot}=await setup(t);await add('a.txt');await add('b.jpg');await p.previewFile(p.fileCards[1].ref,true);
  p.fileAction('before');p.fileAction('detail');p.fileAction('ocr');p.closePanel();
  const next=await boot();assert.deepEqual(next.fileCards.map(c=>c.meta.name),['b.jpg','a.txt']);
  assert(next.fileCards[0].ref.ocr&&!next.fileCards[0].ref.detail);
  next.removeFile(next.fileCards[1].meta.id);assert.equal(next.fileCards.length,1);
});
test('code preview goes to the requested hundred-line block and highlights the exact lines',async t=>{
  const {x,add,m}=await setup(t);
  const src=Array.from({length:1024},(_,i)=>'  line_'+(i+1)).join('\n');
  const doc=await add('main.py',src);const p=Object.assign(new x.FilePoint(),{first:998,last:1000});
  assert.equal(x.previewCount(doc.meta),11);assert.equal(x.previewNumber(doc.meta,p),10);
  const view=await x.previewPage(m.reader,'',doc.meta,p,10,()=>true,false);
  assert.equal(view.lines[view.focus].text,'  line_998');assert.equal(view.lines.filter(l=>l.focus).length,3);
});
test('preview can switch from the cited image crop back to the full photograph',async t=>{
  const {x,m,add}=await setup(t);const doc=await add('asset.png');const p=Object.assign(new x.FilePoint(),{region:'left'});
  const a=await x.previewPage(m.reader,'',doc.meta,p,1,()=>true,false);
  const b=await x.previewPage(m.reader,'',doc.meta,p,1,()=>true,true);
  assert.notEqual(a.image,b.image);assert.equal(a.caption,'左侧');assert.equal(b.caption,'全图');
});
test('PDF copy handles short writes and only cleans app-owned files',async t=>{
  const {x,seed}=await setup(t);x.media.writeCap=3;const bytes=new TextEncoder().encode('A-Z: synthetic PDF bytes');
  const keep=seed('inkchat-preview-original.pdf');const copy=await x.scratchPdf(x.folder,bytes);
  assert.deepEqual(new Uint8Array(readFileSync(copy)),bytes);x.clearScratch(x.folder);
  assert(!existsSync(copy));assert(existsSync(keep));
});
test('interrupted private PDF scratch file removed on next startup', async t=>{
  const {x,boot,scratch}=await setup(t);
  const path=join(x.folder,'inkchat-preview-bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb.pdf');
  writeFileSync(path,'temp');await boot();assert.deepEqual(scratch(),[]);
});
test('partial PDF write failure closes and removes scratch',async t=>{
  const {x,add,scratch}=await setup(t);x.media.failWrite=true;await assert.rejects(add('bad.pdf'));
  assert.equal(x.media.closed,1);assert.deepEqual(scratch(),[]);
});
test('encrypted PDF wrong password remains unarchived and has no temporary copy',async t=>{
  const {x,add,db,scratch}=await setup(t);x.media.pwd='secret';
  await assert.rejects(add('test.pdf','encrypted','wrong'),/PDF_PASSWORD/);assert.deepEqual(scratch(),[]);
  assert.equal(allCounts(db).attachments,0);
});
test('encrypted PDF local unlock and lock, password absent from journal and traffic',async t=>{
  const {p,x,add,m,db,send,reply,scratch}=await setup(t);const password=x.media.pwd='Pass-here-42';
  const doc=await add('paper.pdf','opaque',password);const req=await send('第一步');assert(req,p.notice);
  await reply();assert(!JSON.stringify(req.payload).includes(password));
  for(const sql of ['SELECT * FROM attachments','SELECT * FROM attachment_pages','SELECT * FROM messages','SELECT * FROM chat_tasks']){
    assert(!JSON.stringify(db.rows(sql)).includes(password));
  }
  assert.equal(allCounts(db).attachment_pages,0);m.background.screenOff();assert(m.reader.locked(doc.meta));
  p.onPageHide();p.onPageShow();await settle();await m.reader.unlock(p.current,doc.meta,password,()=>true);
  assert(!m.reader.locked(doc.meta));assert.deepEqual(scratch(),[]);
});
test('canceling password entry does not archive selected protected file',async t=>{
  const {p,x,seed,db,scratch}=await setup(t);x.media.pwd='something';x.media.docs=[seed('locked.pdf')];
  const picked=p.selectFiles('document');await settle();assert.equal(p.panel,'password');
  p.answerPassword('');await picked;assert.equal(allCounts(db).attachments,0);assert.deepEqual(scratch(),[]);
});
test('empty scanned PDF text falls back to local OCR, whose result is attributed to its page',async t=>{
  const {x,p,add,send,reply,db,scratch}=await setup(t);x.media.pages=[''];x.media.ocrText='本机识别的扫描页内容';
  await add('paper.pdf');const req=await send();assert.match(lastText(req)[0].text,/本机识别的扫描/);
  assert.equal(lastText(req).length,2);assert.equal(lastText(req)[1].type,'input_image');assert.equal(db.first('SELECT source FROM attachment_pages'),'ocr');
  await reply();assert.equal(p.turns[1].fileCitations[0].page,1);assert.deepEqual(scratch(),[]);
});
test('scanned page OCR failure provides a page image when vision is allowed',async t=>{
  const {x,add,send}=await setup(t);x.media.pages=[''];x.media.ocrFail=true;await add('paper.pdf');const req=await send();
  assert.equal(lastText(req)[1].type,'input_image');assert(x.media.pixels.every(p=>p.released));
});
test('formula or chart question includes PDF text and high resolution page, not the entire PDF',async t=>{
  const {x,add,send}=await setup(t);x.media.pages=['Diagram of the method.'];await add('report.pdf','original-pdf');
  const req=await send('第1页的公式');assert.equal(lastText(req)[1].type,'input_image');
  assert.equal(x.media.pixels.at(-1).size.height,2560);assert.doesNotMatch(JSON.stringify(req.payload),/original-pdf/);
});
test('malformed PDF rejected before creating references',async t=>{
  const {x,add,db,scratch}=await setup(t);x.media.invalid=true;await assert.rejects(add('paper.pdf'));
  assert.equal(allCounts(db).attachments,0);assert.deepEqual(scratch(),[]);
});
test('canceled PDF scan cleans all document handles and temporary files',async t=>{
  const {x,m,add,scratch}=await setup(t);x.media.pages=Array.from({length:45},(_,i)=>'received page '+i);
  const f=await add('book.pdf');let active=true;
  await assert.rejects(m.reader.scan('',f.meta,1,45,false,()=>active,()=>{active=false;return true;}));
  assert.deepEqual(scratch(),[]);assert.equal(x.media.pageCalls.length,x.media.releasedPages);
  assert.equal(x.media.pdf.length,x.media.releasedDocs);
});

test('reindexing an adjacent page cannot downgrade an OCR result',async t=>{
  const {x,add,m}=await setup(t);x.media.pages=['first page content','','third page content'];x.media.ocrText='retained';
  const f=await add('book.pdf');const live=()=>true;
  await m.reader.page('',f.meta,2,live);const visited=[];
  await m.reader.scan('',f.meta,1,3,false,live,p=>{visited.push(p.text);return true;});
  assert.equal(visited[1],'retained');assert.equal(m.reader.cached('',f.meta,2).source,'ocr');
  assert.deepEqual(x.media.pageCalls,[2,1,3]);
});
for(const scope of ['draft','queue','chat','temporary']) {
  test('discarding protected '+scope+' clears its unlock and decoded pages',async t=>{
    const {x,p,add,send,reply,m}=await setup(t);x.media.pwd='demo-unlock';
    if(scope==='temporary') p.startTemporary();
    if(scope==='queue') await send('earlier');
    const f=await add('protected.pdf','protected',x.media.pwd);
    await m.reader.page(p.current,f.meta,1,()=>true);assert(!m.reader.locked(f.meta));
    assert.equal(m.reader.protectedPages.size,1);
    if(scope==='draft') p.removeFile(f.meta.id);
    else if(scope==='queue') { await send('later');assert(m.withdraw(p.current,p.queue[0].id)); }
    else if(scope==='chat') { await send();await reply();p.deleteThread(p.current);x.dialogs.at(-1).secondaryButton.action(); }
    else {p.leaveTemporary();x.dialogs.at(-1).secondaryButton.action();}
    assert(m.reader.locked(f.meta));assert.equal(m.reader.protectedPages.size,0);
  });
}

test('pinching around a point keeps that point centered and clamps letterboxed space',async t=>{
  const {x}=await setup(t);const ui=new x.FilePreview();Object.assign(ui,{frameWidth:360,frameHeight:600,ratio:1/4});
  ui.beginMove();ui.magnify(2,210,140);assert.equal(ui.panX,0);assert.equal(ui.panY,160);
  ui.move(1e5,-1e5);assert.equal(ui.panX,0);assert.equal(ui.panY,-300);
  ui.beginMove();ui.magnify(20,180,300);assert.equal(ui.zoom,8);ui.move(1e5,1e5);assert.equal(ui.panX,420);assert.equal(ui.panY,2100);
  ui.beginMove();ui.magnify(1,100,200);assert.equal(ui.panX,0);assert.equal(ui.panY,0);
});
test('code jump focuses requested line, even within the same 100-line block',async t=>{
  const {x,m,p,add}=await setup(t);await add('source.py',Array.from({length:208},(_,n)=>'ln '+(n+1)).join('\n'));
  const ui=Object.assign(new x.FilePreview(),{reader:m.reader,card:p.fileCards[0],point:new x.FilePoint()});
  ui.jump='178';ui.goTo();await settle();assert.equal(ui.view.number,2);assert.equal(ui.view.focus,77);
  assert(ui.view.lines[77].focus);assert.equal(ui.view.lines[77].text,'ln 178');
  ui.jump='155';ui.goTo();await settle();assert.equal(ui.view.focus,54);
  for(const invalid of ['0','209','1e2','-1','2.0']) {
    ui.jump=invalid;ui.goTo();assert.match(ui.jumpError,/行号/);assert.equal(ui.view.focus,54);
  }
  ui.aboutToDisappear();
});
test('preview page jump validates the final page without clearing the prior page',async t=>{
  const {x,m,p,add}=await setup(t);x.media.pages=['abc','def'];await add('page.pdf');
  const ui=Object.assign(new x.FilePreview(),{reader:m.reader,card:p.fileCards[0],point:new x.FilePoint()});
  ui.jump='2';ui.goTo();await settle();assert.equal(ui.view.number,2);const picture=ui.view.image;assert(picture);
  ui.jump='3';ui.goTo();assert.match(ui.jumpError,/页码/);assert.equal(ui.view.image,picture);
  ui.aboutToDisappear();assert.equal(ui.view.image,'');
});

test('use the granted URI display name when the provider only gives a numeric descriptor',async t=>{
  const {x,p,seed}=await setup(t);x.media.displayName='004223';x.media.docs=[seed('safe.md','ok')];
  await p.selectFiles('document');assert.equal(p.fileCards[0].meta.name,'safe.md');
});
test('a close failure removes the staging PDF too',async t=>{
  const {x,scratch,add}=await setup(t);x.media.closeFail=true;
  await assert.rejects(add('copy.pdf'));assert.deepEqual(scratch(),[]);
});
test('clipboard grant denied leaves prompt, other attachments and network untouched',async t=>{
  const {x,p,add}=await setup(t);await add('other.txt');p.onDraft('keep me');
  x.media.pasteFail=true;await p.selectFiles('paste');
  assert.equal(x.media.pasteReads,1);assert.match(p.notice,/粘贴授权/);assert.equal(p.draft,'keep me');
  assert.equal(p.fileCards.length,1);assert.equal(x.requests.length,0);
});
test('first uncached scan and multi-file requests inform the pet through genuine task events',async t=>{
  const {m,x,add,send,reply,p}=await setup(t);const events=[];
  m.events.listen(e=>events.push(e.kind==='stage'?e.stage:e.kind));x.media.pages=[''];
  await add('scan.pdf');await send('第一页');assert(events.includes('scan'));await reply();
  events.length=0;await add('first.py');await add('second.jpg');await send();
  assert(events.includes('code'));assert(events.includes('photo'));assert(events.lastIndexOf('files')>events.indexOf('photo'));
  await reply();assert(events.includes('fileDone'));events.length=0;
  await send('第一张照片');await reply();assert(events.includes('fileDone'));assert.equal(p.turns.length,6);
});

test('real device regression: asynchronous PDF work settles before crossing the TaskPool boundary',()=>{
  const workers=readFileSync(new URL('../entry/src/main/ets/core/files/Workers.ets',import.meta.url),'utf8');
  // The ArkTS compiler accepted a bare returned Promise, but HBN-AL00 rejected it at runtime.
  assert.match(workers,/@Concurrent\s+async function decodePdf\b[^{}]*\{[^{}]*return await processPdf\(/);
  assert.doesNotMatch(workers,/taskpool\.execute\(decodePicture/);
});

for (const ext of ['png','jpg']) test('album '+ext+' import, preview and send do not require an ArkTS worker',async t=>{
  const {x,p,seed,send,m}=await setup(t);
  x.media.poolError=true;
  x.media.album=[seed('snapshot.'+ext,'original '+ext)];
  await p.selectFiles('album');
  assert.equal(p.fileCards.length,1,p.notice);
  const card=p.fileCards[0];
  assert.match(p.fileThumb(card.meta.id),/^data:image\/jpeg;base64,/);
  const preview=await x.previewPage(m.reader,p.current,card.meta,new x.FilePoint(),1,()=>true,true);
  assert.match(preview.image,/^data:image\/jpeg;base64,/);
  const bytes=await m.reader.store.bytes(p.current,card.meta.id,()=>true);
  assert.equal(new TextDecoder().decode(bytes),'original '+ext);
  assert.equal(x.requests.length,0);
  const req=await send('这张图是什么？');
  assert.equal(lastText(req)[1].type,'input_image');
  assert.equal(x.requests.length,1);
  assert.deepEqual(x.media.pool,[]);
});

test('image import accounts for typed array offsets and never transfers unrelated data',async t=>{
  const {x}=await setup(t);
  const raw=new TextEncoder().encode('prefix:PHOTO:suffix');
  const w=new x.FileWorkers();
  const image=await w.photo(raw.subarray(7,12),'preview');
  assert.match(image.images[0],/^data:image\/jpeg;base64,/);
  assert.equal(x.media.pixels[0].label,'PHOTO');
  assert.equal(new TextDecoder().decode(raw),'prefix:PHOTO:suffix');
});

for(const problem of ['poolError','poolEmpty']) test('PDF local fallback handles '+problem+' through preview and model input',async t=>{
  const {x,p,seed,m,scratch,send}=await setup(t);
  x.media[problem]=true;
  x.media.pages=['a long text from page one','body of the second page','the last page of the document'];
  x.media.docs=[seed('notes.pdf','synthetic PDF')];
  await p.selectFiles('document');
  assert.equal(p.fileCards.length,1,p.notice);
  const meta=p.fileCards[0].meta;
  assert.equal(meta.pages,3);
  const view=await x.previewPage(m.reader,p.current,meta,new x.FilePoint(),2,()=>true,true);
  assert.match(view.image,/^data:image\/jpeg;base64,/);
  const read=[];
  await m.reader.scan(p.current,meta,1,3,false,()=>true,page=>{read.push(page.text);return true;});
  assert.deepEqual(read,x.media.pages);
  assert.equal(x.requests.length,0);assert.deepEqual(scratch(),[]);
  const req=await send('第2页的内容');
  assert.match(lastText(req)[0].text,/body of the second page/);
  assert.equal(x.requests.length,1);
  assert.deepEqual(x.media.pool,['decodePdf']);
  assert.equal(x.media.pageCalls.length,x.media.releasedPages);
  assert.equal(x.media.pdf.length,x.media.releasedDocs);
});

test('password and parse failures are results, not reasons to retry a healthy PDF worker',async t=>{
  const {x,add,scratch}=await setup(t);
  x.media.pwd='only-local';
  await assert.rejects(add('secure.pdf'),/PDF_PASSWORD/);
  x.media.invalid=true;
  await assert.rejects(add('invalid.pdf'),/无法打开 PDF/);
  assert.equal(x.media.pdf.length,2);assert.equal(x.media.releasedDocs,2);
  assert.deepEqual(x.media.pool,['decodePdf','decodePdf']);assert.deepEqual(scratch(),[]);
});

test('unavailable worker keeps PDF password prompts, uses fresh credentials after lock, cleans up on error',async t=>{
  const {x,add,m,scratch,db}=await setup(t);
  x.media.poolError=true;x.media.pwd='local-test-only';
  await assert.rejects(add('protected.pdf','bytes','wrong'),/PDF_PASSWORD/);
  assert.equal(allCounts(db).attachments,0);
  const f=await add('protected.pdf','bytes',x.media.pwd);
  const live=()=>true;
  await m.reader.page('',f.meta,1,live);m.reader.lock();
  assert(m.reader.locked(f.meta));assert.equal(allCounts(db).attachment_pages,0);
  await m.reader.unlock('',f.meta,x.media.pwd,live);
  x.media.badPage=0;
  await assert.rejects(m.reader.render('',f.meta,1,true,live),err=>/第 1 页/.test(err.message)&&!err.message.includes('private-path'));
  assert.deepEqual(scratch(),[]);assert.equal(x.requests.length,0);
});

test('text import can use the original bytes when TaskPool rejects a transferred copy',async t=>{
  const {x,add}=await setup(t);x.media.poolError=true;
  const f=await add('note.txt','墨聊\ntext');
  assert.equal(f.meta.lines,2);assert.equal(f.pages[0].text,'墨聊\ntext');
  await assert.rejects(add('binary.txt',new Uint8Array([0,1,2])),/二进制/);
  assert.equal(x.requests.length,0);
});

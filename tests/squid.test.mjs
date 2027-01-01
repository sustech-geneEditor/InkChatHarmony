import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import {runtime} from './harness.mjs';
const app=runtime(true,true);test.after(()=>app.cleanup());
const bytes=readFileSync(new URL('../entry/src/main/resources/rawfile/mozi.bin',import.meta.url));
const {PetController,PetPreferences,PetRenderer,PetTimeline,PetBehavior,SquidAtlas,STORIES,TOP_ACTIONS,
  galleryIds,galleryNames,liveLook,previewLook,motionLength,motionFrame,petMood,moodPalette}=app;
const renderer=new PetRenderer();renderer.load(bytes);
function pet(opts={},random=()=>.3) {
  const p=new PetController(random);
  p.configure(Object.assign(new PetPreferences(),{species:'squid'},opts),1000,true);
  p.layout(360,680,[],[]);p.tick(1000);
  return p;
}
function paint(species,id,frame=0) {return renderer.render(previewLook(species,id,frame));}
const pixelKey=img=>Buffer.from(img.cells).toString('base64');
const atlas=new SquidAtlas(bytes);

test('squid atlas includes every visible label and matches the timeline, no fallback frames',()=>{
  assert.equal(galleryIds('squid').length,132);
  assert.equal(new Set(galleryNames('squid')).size,132);
  assert.equal(new Set(galleryIds('squid')).size,132);
  assert(galleryNames('squid').every(s=>s.trim().length>0));
  for(const id of galleryIds('squid')){
    assert(atlas.has(id),id);
    assert.equal(atlas.clips.get(id).length,motionLength('squid',id));
  }
});
test('all clips and prop layers unpack within the declared palette and grid',()=>{
  for(const [id,frames] of atlas.clips)for(let n=0;n<frames.length;n++){
    const cells=atlas.frame(id,n);
    assert.equal(cells.length,3136);assert(cells.some(Boolean),id);
    assert(cells.every(i=>i<atlas.colors.length));
  }
});
test('132 squid actions contain real motion, not duplicate clips, recolors or copies mirrored horizontally',()=>{
  const seen=new Set();
  for(const id of galleryIds('squid')){
    const keys=new Set(), mirrors=new Set();
    for(let i=0;i<motionLength('squid',id);i++){
      const img=paint('squid',id,i);
      assert(img.cells.filter(Boolean).length>80,id);
      keys.add(pixelKey(img));
      const mirror=new app.PetImage(img.size,img.colors);
      mirror.over(img.cells,true);mirrors.add(pixelKey(mirror));
    }
    assert(keys.size>1,id);
    const key=[...keys].sort().join();
    assert(!seen.has(key),id);seen.add(key);seen.add([...mirrors].sort().join());
  }
});
test('original sixty crab ids remain intact, twelve grip motions appended',()=>{
  assert.deepEqual(galleryIds('crab').slice(0,60),app.PET_ACTIONS);
  assert.deepEqual(galleryIds('crab').slice(60,72),TOP_ACTIONS);
  assert.equal(new Set(galleryNames('crab')).size,84);
  for(const id of TOP_ACTIONS){
    const set=new Set();
    for(let i=0;i<10;i++)set.add(pixelKey(paint('crab',id,i)));
    assert(set.size>1,id);
  }
});
test('A palette in the live atlas matches the original pixel source',()=>{
  assert.deepEqual(atlas.colors.slice(1,9),['#302650','#584591','#8369c2','#ab88ed','#c7a7ff','#e4cfff','#f4eaff','#fffbfa']);
  assert.equal(paint('squid','idle').size,56);
  assert.equal(paint('crab','idle').size,24);
});
test('thirty-two-entry decoded frame cache evicts cold images without mutating originals',()=>{
  const store=new SquidAtlas(bytes);
  const first=store.frame('idle',0),copy=first.slice();
  for(const a of galleryIds('squid'))store.frame(a,3);
  assert.equal(store.cache.size,32);assert.equal(store.order.length,32);
  assert.deepEqual(first,copy);assert.notEqual(store.frame('idle',0),first);
  assert.deepEqual(store.frame('idle',0),first);
});
test('missing atlas degrades to the bundled crab, invalid/truncated data rejected',()=>{
  const local=new PetRenderer();assert(!local.ready());
  assert.equal(local.render(previewLook('squid','topHang',1)).size,24);
  for(const chunk of [bytes.subarray(1),bytes.subarray(0,16),bytes.subarray(0,-205)])assert.throws(()=>local.load(chunk));
});
test('unread overlay, flipping and color changes never mutate cached pixel buffers',()=>{
  const prev=renderer.atlas.frame('topCrawl',4).slice();
  const look=previewLook('squid','topCrawl',4);
  look.mirror=true;look.mail=true;look.busy=true;look.mood=4;
  assert.notDeepEqual(renderer.render(look).cells,prev);
  assert.deepEqual(renderer.atlas.frame('topCrawl',4),prev);
});
test('thirteen distinct emotions preserve eyes, face and outlines',()=>{
  const colors=new Set();
  for(const [n,id] of ['idle','heart','shy','angry','busy','think','saved','shrug','error','sleep','held','low','charge'].entries()){
    assert.equal(petMood(id),n,id);
    const palette=moodPalette(atlas.colors,0,n,3);
    colors.add(palette[5]);
    for(const j of [0,1,2,7,8,9])assert.equal(palette[j],atlas.colors[j]);
  }
  assert.equal(colors.size,13);
});
test('emotion palette progresses for 255 ms and remains unchanged between steps',()=>{
  const behavior=new PetBehavior();
  for(const [t,k] of [[0,0],[84,0],[85,1],[170,2],[255,3],[520,3]]){
    behavior.update('heart',t);assert.equal(behavior.step,k);assert.equal(behavior.from,0);
  }
  behavior.update('shy',600);assert.equal(behavior.from,1);
});
for(const id of STORIES){
  test(id+' reaches its last frame before expiry and supports cancellation',()=>{
    const scene=new PetTimeline(),n=motionLength('squid',id);
    assert(n>=40 && n<=100);
    assert(scene.start(id,1000));assert(scene.active(1000+n*100-1));
    assert.equal(motionFrame('squid',id,n*100-1,8),n-1);
    assert(!scene.active(1000+n*100));assert(scene.start(id,130000,true));
    scene.cancel();assert(!scene.active(130010));
    const set=new Set();
    for(let i=0;i<n;i++)set.add(pixelKey(paint('squid',id,i)));
    assert(set.size>=12);
  });
}
test('random scene cooldown, non-repeat and explicit user action override',()=>{
  const time=new PetTimeline();
  assert(time.start('bookStory',1000));
  assert(!time.start('mathStory',120999));
  assert(!time.start('bookStory',121001));
  assert(time.start('mathStory',121001));
  assert(time.start('inkStory',121002,true));
});
test('five taps progress through shyness, impatience, warning and ink scene, next press interrupts',()=>{
  const p=pet();
  for(const [i,name] of ['wink','double','annoyed','warn','inkStory'].entries()){
    const t=3000+i*150;p.tap(t);p.tick(t+5);assert.equal(p.action,name);
  }
  p.press(p.body.x+24,p.body.y+28,3900);
  assert(!p.timeline.active(3900));
});
test('five taps on the roof play a short ink reaction and keep both hands on the rail',()=>{
  const p=pet({dock:'top'});
  for(let t=3000;t<3700;t+=150)p.tap(t);
  p.tick(3700);assert.equal(p.action,'splat');assert.equal(p.body.y,60);assert(!p.timeline.action);
});
test('current real saved event is displayed before completion and a rare letter scene',()=>{
  const p=pet({},()=>.05);
  p.signal('learned',true,'saving',1,0,3000);p.signal('done',true,'',0,0,3001);
  p.tick(3100);assert.equal(p.action,'saved');
  p.tick(4100);assert.equal(p.action,'celebrate');
  p.tick(5000);assert.equal(p.action,'letterStory');assert(!p.mail);
  p.signal('stage',true,'web',1,0,5100);p.tick(5200);assert.equal(p.action,'web');assert(!p.timeline.action);
});
test('long parallel writing can trigger busy vignette and returns immediately to real task state',()=>{
  const p=pet();p.signal('stage',true,'write',3,0,3100);p.tick(3300);assert.equal(p.action,'busy');
  p.tick(7300);assert.equal(p.action,'busyStory');
  p.signal('stage',true,'write',1,0,7310);p.tick(7420);
  assert.equal(p.action,'keyboard');
});
test('sleeping squid can dream of the crab without network access',()=>{
  const p=pet();
  p.tick(92000);assert(p.resting());
  p.tick(114000);assert.equal(p.action,'crabStory');
  p.tick(123000);assert(p.resting());assert.equal(app.requests.length,0);
});
test('queue and cut use separate props, cut survives the immediately queued interrupt and begin event',()=>{
  const p=pet();
  p.signal('queued',true,'write',1,0,4000);p.tick(4100);assert.equal(p.action,'queued');
  p.signal('cut',true,'',0,0,4200);
  p.signal('queued',true,'',0,0,4201);
  p.signal('begin',true,'prepare',1,0,4202);p.tick(4210);
  assert.equal(p.action,'switch');p.tick(5000);assert.equal(p.action,'think');
});
for(const flag of ['low','scrolling','reading','paused','recent']){
  test('vignette suppressed during '+flag,()=>{
    const p=pet({},()=>0);
    p[flag]=true;p.tick(22000);
    assert(!STORIES.includes(p.action));
  });
}
for(const species of ['squid','crab']){
  for(const state of ['edge','sleep','busy','mail']){
    test(species+' static recent card '+state+' is cached outside the motion timeline',()=>{
      const r=new PetRenderer();r.load(bytes);r.preload(species);
      const look=previewLook(species,'idle',0);look.card=state;
      const f=r.render(look);look.frame=8;
      assert.equal(f,r.render(look));assert.equal(r.cards.size,4);assert(!f.letter);
    });
  }
  for(const a of ['web','read','history','keyboard','note','saved','watch','error','busy','celebrate']){
    test(species+' inverted '+a+' stays attached and has upright props in both directions',()=>{
      const l=previewLook(species,a,2);
      l.pose='topCrawl';
      const left=renderer.render(l);
      l.mirror=true;const right=renderer.render(l);
      assert(left.cells.slice(0,left.size).some(Boolean));
      assert(right.cells.slice(0,right.size).some(Boolean));
      l.action='idle';const normal=renderer.render(l);
      assert.notDeepEqual(right.cells,normal.cells);
      const tool=species==='squid'?atlas.frame(a==='web'?'laptopTop':'prop_'+a,2):null;
      if(tool)for(let i=0;i<tool.length;i++)if(tool[i]){
        assert.equal(left.cells[i],tool[i]);assert.equal(right.cells[i],tool[i]);
      }
    });
  }
}
test('fully animated roof cycle never loses both handholds',()=>{
  for(const species of ['squid','crab'])for(const id of TOP_ACTIONS.filter(id=>id!=='topGrip')){
    for(let i=0;i<motionLength(species,id);i++){
      const img=paint(species,id,i);
      assert(img.cells.slice(0,img.size).some(Boolean),species+' '+id+' '+i);
    }
  }
});
test('top field moves the single reserved strip and clips protected overhead at list origin',()=>{
  const page=new app.Index();
  Object.assign(page,{screenWidth:360,composerY:685,listHeight:550,headerBottom:64});
  page.petPrefs.dock='top';page.tasks.pet.settings.dock='top';
  const answer=new app.Turn('assistant','synthetic');answer.cost=20;page.turns=[answer];
  page.scroller.getItemRect=()=>({y:1,height:100});page.updateField();
  assert.equal(page.petField.listTop,136);
  assert.equal(page.petField.headerBottom,64);
  assert(page.petField.badges[0].y>=136);
  assert(!page.petField.badges[0].overlaps(120,64,72));
});
test('tight keyboard and split screen hide the pet without resetting its dock',()=>{
  const page=new app.Index();Object.assign(page,{screenWidth:360,composerY:227});
  page.petPrefs.dock='top';page.updateField();assert(!page.petFits);
  page.composerY=228;page.updateField();assert(page.petFits);
  assert.equal(page.petPrefs.dock,'top');assert.equal(page.petField.listTop,132);
});
test('chat reading offset and unread survive a change of rail',async()=>{
  const page=new app.Index();page.turns=[new app.Turn('assistant','demo')];
  page.follow=false;page.anchor=0;page.scroller.getItemRect=()=>({y:-39,height:513});
  let restored;
  page.scroller.scrollToIndex=(...a)=>restored=a;
  page.applyPetLayout({...page.petPrefs,dock:'top'});
  await new Promise(r=>setTimeout(r,90));
  assert.equal(restored[3].extraOffset,39);assert(!page.follow);
});
test('user scroll cancels scheduled anchor correction',async()=>{
  const page=new app.Index();page.turns=[new app.Turn('assistant','demo')];page.follow=false;
  let restored=0;page.scroller.scrollToIndex=()=>restored++;
  page.applyPetLayout({...page.petPrefs,dock:'top'});page.gestureScroll=true;
  await new Promise(r=>setTimeout(r,90));assert.equal(restored,0);
});

// Exercise the real ArkUI touch handler and scanline hit regions with a deterministic window origin.
const layerSource=readFileSync(new URL('../entry/src/main/ets/pages/PetLayer.ets',import.meta.url),'utf8');
const touch=layerSource.slice(layerSource.indexOf('  private touch('),layerSource.indexOf('  build()'));
const paintSource=layerSource.slice(layerSource.indexOf('function paintPet('),layerSource.indexOf('@Component'));
const draw=new Function(stripTypeScriptTypes(paintSource)+';return paintPet;')();
const eventType={Down:0,Move:1,Up:2,Cancel:3};
function surface(species,dock='floor',mail=false) {
  const clock={time:3100,now(){return this.time}};
  const Canvas=new Function('TouchType','Date',stripTypeScriptTypes('class Surface {\n'+touch+'\n}')+';return Surface;')(eventType,clock);
  const p=pet({species,dock,position:.45,vertical:.45});
  if(mail)p.signal('done',false,'',0,1,3000);
  const l=new Canvas(),b=p.body;
  Object.assign(l,{finger:-1,offsetX:0,offsetY:0,petSize:b.size,controller:p,letters:0,
    onEnvelope(){this.letters++},update(){
      if(!this.envelopeTap)p.tick(clock.time);
      this.x=b.x;this.y=b.y;this.shown=renderer.render(liveLook(p,clock.time));
    }});
  l.update();
  function send(type,x,y,id=7,count=1) {
    clock.time+=12;
    const point={id,x:x-l.x,y:y-l.y,windowX:x+.5,windowY:y+40.25};
    l.touch({type,changedTouches:[point],touches:new Array(count).fill(point)});
  }
  return {l,p,b,send,clock};
}
for(const s of ['crab','squid']){
  for(const dock of ['left','right','floor','top']){
    test(s+' '+dock+' mail is triggered once only for a press and release on visible letter pixels',()=>{
      const {l,send}=surface(s,dock,true);
      const img=l.shown,k=img.size,indices=Array.from(img.letter.keys()).filter(i=>img.letter[i]);
      const i=indices[Math.floor(indices.length/2)];
      const x=l.x+((i%k)+.5)*72/k,y=l.y+(Math.floor(i/k)+.5)*72/k;
      send(0,x,y);send(2,x,y);assert.equal(l.letters,1);
      assert(!img.letterAt(-1,3,72));assert(!img.letterAt(0,73,72));
      assert(!img.letterAt(0,0,72));
    });
    test(s+' '+dock+' dragging from the letter cancels navigation and follows the grip',()=>{
      const {l,b,send}=surface(s,dock,true);
      const img=l.shown,k=img.size,i=img.letter.findIndex(v=>v>0);
      const dx=((i%k)+.5)*72/k,dy=(Math.floor(i/k)+.5)*72/k;
      send(0,l.x+dx,l.y+dy);send(1,143+dx,330+dy);send(2,152+dx,214+dy);
      assert.equal(l.letters,0);assert(Math.abs(b.x-152)<.001);assert.equal(b.vx,0);assert(b.dropping);
    });
  }
  test(s+' 50 coalesced quick releases from moving views have no horizontal momentum',()=>{
    const {l,b,send,clock}=surface(s);
    for(let j=0;j<50;j++){
      const x=22+j*43%233;
      send(0,l.x+33,l.y+35);send(1,173,387);send(1,178,185);send(2,x+33,201);
      for(let t=0;t<76;t++){clock.time+=16;l.update()}
      assert(Math.abs(b.x-x)<.001);assert(b.grounded);assert.equal(b.vx,0);
    }
  });
  test(s+' unrelated second finger cannot steal drag and cancel restores top',()=>{
    const {l,b,send}=surface(s,'top');
    const x=l.x;
    send(0,l.x+20,l.y+30);send(1,124,340);send(0,315,625,6,2);send(1,253,500,6,2);send(2,310,412,6,1);
    assert(b.held);assert.equal(b.x,104);send(3,145,310);assert(!b.held);assert.equal(b.y,60);assert.equal(b.x,x);
  });
  for(const size of [48,72,96]){
    test(s+' visible pixel hit regions exclude transparent gaps at '+size+'vp',()=>{
      for(const id of ['idle','topRush','mail','topSlip']){
        const im=paint(s,id,3),unit=size/im.size;
        const regions=draw({clearRect(){},fillRect(){}},im,size,3.5,true);
        for(let y=0;y<im.size;y++)for(let x=0;x<im.size;x++){
          const xx=(x+.5)*unit,yy=(y+.5)*unit;
          assert.equal(regions.some(r=>xx>=r.x&&xx<r.x+r.width&&yy>=r.y&&yy<r.y+r.height),!!im.cells[y*im.size+x]);
        }
      }
    });
  }
}
test('a stale envelope never navigates after another source has marked the reply read',()=>{
  const {p,send,l}=surface('squid','top',true);
  send(0,l.x+32,l.y+52);assert(l.envelopeTap);
  p.signal('read',false,'',0,0,3120);
  send(2,l.x+32,l.y+52);assert.equal(l.letters,0);
});

for(const edge of ['left','right']){
  test('squid turns her head sideways on the '+edge+' wall with the eyes stacked and crown facing inward',()=>{
    const p=pet({dock:edge,vertical:.5});
    for(const pose of ['wallWalk','wallIdle','wallSleep','wallPress','wallHeart']){
      for(let n=0;n<12;n++){
        const frame=renderer.atlas.frame(pose,n);
        const img=new app.PetImage(56,renderer.atlas.colors);
        img.over(frame,edge==='right');
        const x=edge==='left'?0:55;
        assert(img.cells.some((v,i)=>v>0&&i%56===x),pose+' missing wall contact');
      }
    }
    p.tick(3200);
    const im=renderer.render(liveLook(p,3200));
    const eyes=Array.from(im.cells.keys()).filter(i=>im.colors[im.cells[i]]==='#211a40');
    assert(eyes.length>15);
    const xs=eyes.map(i=>i%56),ys=eyes.map(i=>Math.floor(i/56));
    assert(Math.max(...xs)-Math.min(...xs)<9);
    assert(Math.max(...ys)-Math.min(...ys)>=15);
    assert(edge==='left'?Math.max(...xs)<28:Math.min(...xs)>27);
  });
  test('sideways '+edge+' eye highlights are never covered by work props or a sealed letter',()=>{
    for(const a of ['read','web','note','history','watch','mail','keyboard','error','saved','busy','queued','switch']){
      for(let i=0;i<12;i++){
        // A web search turns the entire body in profile. Compare its own bare
        // eyes before adding the unread and parallel-task badges.
        const l=previewLook('squid',a==='web'?'web':'idle',i);
        l.pose='side';l.walking=true;l.mirror=edge==='right';
        const body=renderer.render(l);
        l.action=a;l.mail=true;l.busy=true;
        const active=renderer.render(l);
        for(let j=0;j<body.cells.length;j++){
          if(body.colors[body.cells[j]]==='#211a40')assert.equal(active.cells[j],body.cells[j],edge+' '+a+' '+i+' pixel '+j);
        }
      }
    }
  });
}
const railJobs=['observe','think','pace','watch','history','read','busy','wait',
  'queued','switch','brake','saved','mail','flip','error'];
test('work arms start in the wall-side fringe and keep both eyes clear at any stride',()=>{
  for(const mirror of [false,true]){
    const prefix=mirror?'right_':'wall_';
    const face=new Set();
    for(const body of ['wallHold','wallCarry']){
      assert(atlas.has(body));
      for(let stride=0;stride<12;stride++){
        const frame=atlas.frame(body,stride);
        assert(frame.some((v,i)=>v && i%56===0),body+' lost wall contact');
        frame.forEach((v,i)=>{
          if(['#211a40','#ff9fbd'].includes(atlas.colors[v]))face.add(mirror?i+55-2*(i%56):i);
        });
      }
    }
    for(const action of railJobs)for(let n=0;n<12;n++){
      assert(atlas.has(prefix+action));
      const layer=atlas.frame(prefix+action,n);
      if(action!=='think' && action!=='pace'){
        const root=layer.some((v,i)=>v && v<=6 && (mirror?55-i%56:i%56)<12 && Math.floor(i/56)===31);
        assert(root,action+' missing grip at the wall');
        const crest=layer.some((v,i)=>v && v<=6 && (mirror?55-i%56:i%56)>14 && Math.floor(i/56)<35);
        assert(!crest,action+' extra arm over the crown');
      }
      const l=previewLook('squid',action,n);
      l.pose='side';l.mirror=mirror;l.walking=true;l.stride=(n+5)%12;l.mail=true;l.busy=true;
      const image=renderer.render(l);
      for(const i of face){
        assert(!layer[i] && !image.letter[i],action+' overlaps the face');
      }
    }
  }
});
test('one upright dial and distinct failure signs on all three rails',()=>{
  for(let n=0;n<12;n++){
    const dial=[];
    for(const [prefix,x] of [['wall_',35],['right_',20],['prop_',28]]){
      const pixels=atlas.frame(prefix+'watch',n);
      const top=Math.floor(pixels.findIndex(v=>atlas.colors[v]==='#78ded0')/56);
      assert(top>0);
      const face=[];
      for(let y=top+3;y<=top+15;y++){
        face.push(...pixels.slice(y*56+x-5,y*56+x+6));
      }
      dial.push(face);
      assert.notDeepEqual(atlas.frame(prefix+'flip',n),atlas.frame(prefix+'error',n));
    }
    assert.deepEqual(dial[0],dial[1]);assert.deepEqual(dial[0],dial[2]);
  }
});
test('a held envelope excludes the arms from its hit mask, including idle unread replies',()=>{
  for(const [prefix,pose] of [['wall_','side'],['right_','side'],['prop_','topHang']]){
    for(let n=0;n<12;n++){
      const l=previewLook('squid','mail',n);
      l.pose=pose;l.mirror=prefix==='right_';
      const im=renderer.render(l),hands=atlas.frame(prefix+'mail',n);
      assert.deepEqual(im.letter,atlas.frame(prefix+'envelope',n));
      assert(im.letter.some(Boolean));
      assert(!im.letter.some((v,i)=>v && hands[i]));
      l.action='idle';assert.deepEqual(renderer.render(l).cells,im.cells);
      l.mail=false;assert(!renderer.render(l).letter);
    }
  }
});
test('UI side selection and actual climb use the same rotated pose',()=>{
  const p=pet({dock:'left',vertical:.78});p.tick(3400);
  const look=liveLook(p,3400);
  assert(look.walking);assert.equal(look.pose,'side');
  assert.deepEqual(renderer.render(look).cells,paint('squid','climb',look.stride).cells);
});

// Project the keyboard back into laptop coordinates. A wall fixes its base, so
// the display, keys and fingertips all turn by the same quarter turn.
function deskPixel(edge,x,y) {
  return edge==='left'?x*56+55-y:edge==='right'?x*56+y:y*56+x;
}
for(const edge of ['floor','left','right','top']){
  test('a laptop is angled toward the reader and shows changing results on the '+edge+' rail',()=>{
    const screens=new Set(),touches=new Set();
    for(let i=0;i<12;i++){
      const scene=renderer.render(previewLook('squid','web',i,edge));
      const {cells,colors}=scene;
      const local=(x,y)=>cells[deskPixel(edge,x,y)];
      const toolbar=colors.indexOf('#247d91'),paper=colors.indexOf('#f4fffa');
      const face=colors.indexOf('#fffbfa'),keys=colors.indexOf('#d6e1eb');
      assert(cells.filter(c=>c===toolbar).length>=32);
      assert(cells.filter(c=>c===paper).length>=45);
      assert(cells.filter(c=>c===keys).length>=10);
      const eyes=[],page=[],hands=[];
      const floor=paint('squid','web',i);
      for(let y=0;y<56;y++)for(let x=0;x<56;x++){
        const c=local(x,y);
        if(colors[c]==='#211a40')eyes.push([x,y]);
        if(x>=33 && y>=13 && y<=39)page.push(c);
        if(x>=25 && x<=37 && y>=33 && y<=43 && c>=3 && c<=6)hands.push(y*56+x);
        // All four angles must keep the projected web page and key grid intact.
        if([toolbar,paper,keys].includes(floor.cells[y*56+x]))assert.equal(c,floor.cells[y*56+x]);
      }
      assert(eyes.length>=5 && eyes.every(([x,y])=>x>=22&&x<=29&&y<31),'profile faces the display');
      const bar=x=>Array.from({length:56},(_,y)=>local(x,y)).indexOf(toolbar);
      assert(bar(37)>0 && bar(50)>=bar(37)+4,'sloped browser bar');
      assert(hands.length>16,'both hands reach the keyboard');
      assert(hands.some(j=>j%56<=30) && hands.some(j=>j%56>=34));
      screens.add(page.join(','));touches.add(hands.join(','));
      const seen=new Set([cells.indexOf(toolbar)]);
      for(const j of seen)for(const k of [j+1,j-1,j+56,j-56]){
        if(cells[k]&&Math.abs(k%56-j%56)<2)seen.add(k);
      }
      assert([...seen].some(j=>cells[j]===face),'screen connected to face');
      assert([...seen].some(j=>cells[j]===keys),'hinge connects to keyboard');
      if(edge==='left'||edge==='right') {
        const contact=Array.from({length:56},(_,x)=>local(x,55));
        assert(contact.slice(0,20).some(Boolean) && contact.slice(32,42).some(Boolean),'both pet and base grip the rail');
      }else if(edge==='top'){
        assert(cells.slice(0,14).some(Boolean) && cells.slice(15,30).some(Boolean),'two overhead grips');
      }
    }
    assert(screens.size>=6,'the search page scrolls while she reads');
    assert(touches.size>=3,'alternating key presses');
  });
  test('web preview matches a real search on '+edge+' including the local letter hit mask',()=>{
    const p=pet({dock:edge,position:.4,vertical:.45});
    p.signal('stage',true,'web',1,0,3000);
    for(let i=0;i<12;i++){
      const t=3000+i*84;p.tick(t);
      const live=liveLook(p,t),original=renderer.render(live);
      assert.equal(live.action,'web');
      assert.deepEqual(original.cells,renderer.render(previewLook('squid','web',live.frame,edge)).cells);
      live.busy=true;live.mail=true;
      const busy=renderer.render(live);
      assert(busy.letter && busy.letter.some(Boolean));
      for(let j=0;j<busy.cells.length;j++){
        if(['#211a40','#ff9fbd','#247d91','#f4fffa','#d6e1eb'].includes(original.colors[original.cells[j]])){
          assert.equal(busy.cells[j],original.cells[j],'clear face and screen '+j);
        }
        assert.equal(busy.letterAt(j%56+.5,Math.floor(j/56)+.5,56),!!busy.letter[j]);
      }
    }
  });
}
for(const dock of ['left','right','top']){
  test('squid holds the '+dock+' edge still while searching, then resumes the same crawl',()=>{
    const p=pet({dock,position:.3,vertical:.4});
    p.tick(2800);assert(p.railMoving);
    const pos=[p.body.x,p.body.y],direction=p.rail.direction;
    p.signal('stage',true,'web',1,0,2900);
    for(let t=2900;t<7000;t+=33){
      p.tick(t);assert(!p.railMoving);
      assert.deepEqual([p.body.x,p.body.y],pos);
    }
    p.signal('stage',true,'write',1,0,7001);p.tick(7010);
    assert(p.railMoving);assert.equal(p.rail.direction,direction);
    assert.equal(p.action,'keyboard');
  });
}
test('gripping and turning on the top edge finish before the search scene is shown',()=>{
  for(const pose of ['topGrip','topTurnIn']){
    const l=previewLook('squid','web',5,'top');
    l.pose=pose;
    assert.deepEqual(renderer.render(l).cells,atlas.frame(pose,5));
  }
});
test('web and normal writing have distinct silhouettes and only search shows browser chrome',()=>{
  const a=paint('squid','web'),b=paint('squid','keyboard');
  assert.notDeepEqual(a.cells,b.cells);
  assert(!b.cells.some(c=>b.colors[c]==='#247d91'));
});

for(const dock of ['floor','left','right','top','placed']){
  test('preview starts at '+dock+' and cycles all four angles without moving the real pet',()=>{
    const panel=new app.PetSettings();
    Object.assign(panel.prefs,{dock,size:48,name:'墨仔',position:.37,vertical:.21});
    const previous=JSON.stringify(panel.prefs),angles=[];
    for(let i=0;i<5;i++){
      panel.previewWeb();
      assert(panel.webActive());
      assert.equal(galleryIds(panel.prefs.species)[panel.preview],'web');
      angles.push(panel.webIndex);
    }
    const first=Math.max(0,['floor','left','right','top'].indexOf(dock));
    assert.deepEqual(angles,Array.from({length:5},(_,i)=>(first+i)%4));
    assert.equal(JSON.stringify(panel.prefs),previous);
    panel.choose('crab');
    assert(!panel.webActive());assert.equal(panel.preview,0);
    assert.equal(panel.count(),84);assert.equal(panel.prefs.dock,dock);
    panel.choose('squid');assert.equal(panel.count(),132);
    assert.equal(JSON.stringify(panel.prefs),previous);
  });
}

for(const species of ['squid','crab']) {
  for(const dock of ['floor','left','right','top']) {
    test(species+' '+dock+' file scenes preserve motion, body pose and the letter mask',()=>{
      for(const id of app.FILE_ACTIONS) {
        const frames=new Set();
        for(let i=0;i<motionLength(species,id);i++) {
          const l=previewLook(species,id,i,dock), img=renderer.render(l);
          frames.add(pixelKey(img));assert(img.cells.some(Boolean));assert(!img.letter);
          l.mail=true;l.busy=true;const marked=renderer.render(l);
          assert(marked.letter.some(Boolean));const k=marked.size;
          for(let n=0;n<k*k;n++) {
            assert.equal(marked.letterAt(n%k+.5,Math.floor(n/k)+.5,k),!!marked.letter[n]);
            if(marked.letter[n])assert.equal(marked.cells[n],marked.letter[n]);
            if(species==='squid'&&img.colors[img.cells[n]]==='#211a40')assert.equal(img.cells[n],marked.cells[n],id+' eyeball');
          }
          if(species==='squid'&&dock==='top') assert(img.cells.slice(0,14).some(Boolean)&&img.cells.slice(15,30).some(Boolean),id);
          if(species==='squid'&&(dock==='left'||dock==='right')) {
            const edge=Array.from({length:56},(_,x)=>img.cells[deskPixel(dock,x,55)]);
            assert(edge.some(Boolean),id+' must touch rail');
          }
        }
        assert(frames.size>1,id+' must move');
      }
    });
    test(species+' '+dock+' live file work stays in place and matches the gallery',()=>{
      for (const id of app.FILE_ACTIONS) {
        const p=pet({species,dock,position:.45,vertical:.45});
        p.tick(2800);const at=[p.body.x,p.body.y];const result=id==='fileDone'||id==='fileFail';
        p.signal(result?id:'stage',true,result?'':id,result?0:1,0,3000);
        for(let i=0;i<10;i++) {
          const t=3000+i*90;p.tick(t);
          const l=liveLook(p,t);assert.equal(l.action,id);
          assert.deepEqual(renderer.render(l).cells,renderer.render(previewLook(species,id,l.frame,dock)).cells);
          if(dock!=='floor') {assert(!p.railMoving);assert.deepEqual([p.body.x,p.body.y],at);}
        }
      }
    });
  }
}

const newArt=readFileSync(new URL('../entry/src/main/resources/rawfile/mozi_finance.bin',import.meta.url));
const financeAtlas=new SquidAtlas(newArt);
renderer.loadFinance(newArt);
for(const [i,id] of app.FINANCE_IDS.entries()){
 test('investor '+id+' • '+app.FINANCE_NAMES[i]+' • all four positions',()=>{
  assert.equal(motionLength('squid',id),40);
  for(const pos of ['floor','left','right','top']){
   const key=id+'_'+pos;
   assert.equal(financeAtlas.clips.get(key).length,40);
   const coords=new Set();
   for(let j=0;j<40;j++){
    const image=renderer.render(previewLook('squid',id,j,pos));
    assert.equal(image.size,84);
    assert.deepEqual(image.cells,financeAtlas.frame(key,j));
    assert(image.cells.some(Boolean));
    coords.add(financeAtlas.clips.get(key)[j]);
    if(pos==='left'||pos==='right'){
     const band=pos==='left'?0:83;
     assert(image.cells.some((v,i)=>v&&Math.abs(i%84-band)<4),key+' '+j);
    }
    if(pos==='top') assert(image.cells.slice(0,84*4).some(Boolean),key+' '+j);
   }
   assert(coords.size>=2,key);
  }
 })
}
for(const [stage,id] of Object.entries({annual:7,market:13,formulaCalc:10,abacus:6,dca:17,review:15,backtest:19,risk:18,dcf:11,compare:14,portfolio:16,accounting:12,calcDone:20,calcMissing:24})){
 test('3.4 status '+stage+' artist and opt-out',()=>{
  const a=pet();
  a.signal('stage',true,stage,1,0,3500);a.tick(3600);
  assert.equal(liveLook(a,3600).action,app.FINANCE_IDS[id-1])
  a.settings.financeMode='daily';assert(!liveLook(a,3600).action.startsWith('finance_'))
  a.settings.financeMode='investor';a.signal('done',false,'',0,1,3700);a.tick(3800)
  assert(renderer.render(liveLook(a,3800)).letter)
 })
}

import test from 'node:test';
import assert from 'node:assert/strict';
import {runtime} from './harness.mjs';

const fixture = runtime();
test.after(()=>fixture.cleanup());
const {PetController,PetPreferences,PetRect,snapRail,cleanPreferences,savePet,loadPet,liveLook} = fixture;
const near=(x,y,tol=1e-6)=>assert.ok(Math.abs(x-y)<=tol,x+' vs '+y);
function pet(options={},rng=()=>0.42) {
  const p=new PetController(rng);
  p.configure(Object.assign(new PetPreferences(),{species:'squid'},options),1000,true);
  p.layout(360,680,[],[],[],60);
  p.tick(1000);
  return p;
}
function drag(p,x,y,now=3000) {
  const b=p.body;
  p.press(b.x+20,b.y+24,now-120);
  p.move(x+20,y+24,now-10);
  p.release(now);
  p.tick(now);
}
function run(p,from,to,step=16) {
  for(let t=from+step;t<to;t+=step)p.tick(t);
  p.tick(to);
}
for(const [x,y,old,expected] of [
  [55,60,'floor','top'],[55,70,'floor','top'],[55,70.01,'floor',''],
  [0,60,'floor','left'],[288,60,'floor','right'],[0,60,'top','top'],
  [288,60,'top','top'],[9,62,'left','top'],[280,65,'right','top'],
  [2,69,'top','left'],[284,67,'top','right'],[10,68,'left','left'],
  [278,68,'right','right'],[11,70,'left','top'],[9,71,'top','left'],
  [2,64,'top','top'],[281,69,'top','top'],[281,70,'top','right']
]) {
  test(`release at (${x},${y}) from ${old} acquires ${expected||'no rail'}`,()=>{
    const p=pet();
    p.body.x=x;p.body.y=y;
    assert.equal(snapRail(p.body,old),expected);
  });
}
for(const species of ['squid','crab']) {
  test(species+' flips only after release and never automatically changes rails',()=>{
    const p=pet({species});
    p.press(50,640,2000);p.move(100,77,2020);
    assert.equal(p.railPose(2020),'topGrip');p.release(2050);
    assert.equal(p.railPose(2050),'topTurnIn');assert.equal(p.railFrame(2050),0);
    assert(p.railFrame(2430)>7);assert.equal(p.railPose(2450),'topHang');
    const b=p.body, start=b.x;
    run(p,2050,3250);near(start,b.x);assert(!p.railMoving);
    p.tick(3266);assert(p.railMoving);assert(b.x>start);
    const reversals=[];
    let dir=p.rail.direction;
    for(let t=3282;t<46000;t+=16) {
      const x=b.x;
      p.tick(t);
      assert.equal(p.settings.dock,'top');assert.equal(b.y,60);
      assert(Math.abs(x-b.x)<=.705 && b.x>=0&&b.x<=b.right());
      if(dir!==p.rail.direction){
        dir=p.rail.direction;
        reversals.push(b.x);
        assert(!p.railMoving);
        assert.equal(p.rail.turnUntil,t+650);
      }
    }
    assert.deepEqual(reversals.slice(0,3),[288,0,288]);
  });
  test(species+' restores the top on cancel and no-movement lift',()=>{
    const p=pet({species});
    drag(p,173,61);
    p.press(192,92,3150);p.move(230,330,3220);p.cancelTouch();
    near(p.body.x,173);near(p.body.y,60);
    p.press(218,76,3400);p.tick(3655);assert(p.body.held);
    p.release(3660);assert(!p.body.held);assert.equal(p.settings.dock,'top');
    near(p.body.x,173);near(p.body.y,60);
  });
  test(species+' goes straight down when released outside threshold',()=>{
    const p=pet({species});
    drag(p,135,65);drag(p,203,71,3600);
    assert(p.body.dropping);assert.equal(p.body.vx,0);
    for(let t=3616;t<5800;t+=16){p.tick(t);near(p.body.x,203);near(p.body.vx,0)}
    assert(p.body.grounded);assert.equal(p.settings.dock,'floor');
    near(p.body.y,608);
  });
  test(species+' top has no gravitational creep while stationary',()=>{
    const p=pet({species,rail:false});
    drag(p,93,61);
    run(p,3000,50000,32);
    assert.equal(p.settings.dock,'top');near(p.body.y,60);near(p.body.x,93);
    assert(!p.body.dropping && p.body.grounded);
  });
  test(species+' restored top ratio with arbitrary header, after keyboard, resize and rotation',()=>{
    const p=pet({species,dock:'top',position:0.67,rail:false});
    for(const [width,floor,header] of [[321.33,520,54.5],[360,340,60],[713,301,51],[360,680,60]]){
      p.layout(width,floor,[],[],[],header);near(p.body.x,(width-72)*.67);
      near(p.body.y,header);assert.equal(p.settings.vertical,0);
    }
  });
  test(species+' top orientation survives recent snapshot and background',()=>{
    const p=pet({species});
    drag(p,197,60);run(p,3000,5000);
    const at=p.body.x,dir=p.rail.direction;
    p.signal('done',false,'web',2,1,5002);p.windowPause(5003);
    assert.equal(liveLook(p,5004).card,'mail');
    p.tick(20000);near(p.body.x,at);p.windowResume(27000);
    assert.equal(p.rail.direction,dir);near(p.body.x,at);
    near(p.body.y,60);assert.equal(p.settings.dock,'top');
    p.tick(27016);assert(Math.abs(at-p.body.x)<1);
  });
  test(species+' top remains attached during configured work, unread and sleep',()=>{
    const p=pet({species});drag(p,75,62);
    p.signal('stage',true,'web',1,0,4400);p.tick(4450);
    const l=liveLook(p,4450);assert.equal(l.action,'web');assert(l.pose.startsWith('top'));
    p.signal('done',false,'',0,1,4500);p.tick(4550);assert(liveLook(p,4550).mail);
    p.signal('read',false,'',0,0,4800);p.tick(100000);
    assert.equal(p.railPose(100000),'topSleep');assert(!p.railMoving);near(p.body.y,60);
  });
  test(species+' direct placement when gravity disabled keeps only last deliberate edge',()=>{
    const p=pet({species,gravity:false});drag(p,20,60);
    drag(p,150,280,3400);run(p,3400,12000);
    near(p.body.x,150);near(p.body.y,280);assert.equal(p.settings.dock,'placed');
    drag(p,8,190,13000);assert.equal(p.settings.dock,'left');
    drag(p,285,276,14000);assert.equal(p.settings.dock,'right');
    drag(p,168,60,15000);assert.equal(p.settings.dock,'top');
  });
}
for(const [energy,speed] of [[0,18],[1,30],[2,44]]) {
  for(const reading of [true,false]){
    test(`top energy ${energy}, reading ${reading} has correct steady velocity after ramp`,()=>{
      const p=pet({energy});p.reading=reading;drag(p,52,61);
      run(p,3000,4600);const x=p.body.x;run(p,4600,5600);
      near(p.body.x-x,speed*(reading?.45:1));
    });
  }
}
for(const reason of ['scrolling','low','paused','roam','rail','enabled','pressed']) {
  test('top pauses on '+reason+' without accumulating travel time',()=>{
    const p=pet();drag(p,96,61);run(p,3000,4700);
    const x=p.body.x;
    if(['scrolling','low','paused'].includes(reason))p[reason]=true;
    else if(reason==='pressed')p.press(x+20,84,4700);
    else p.settings[reason]=false;
    run(p,4700,7800);near(x,p.body.x);assert(!p.railMoving);
    if(reason==='pressed')p.cancelTouch();
    else if(['scrolling','low','paused'].includes(reason))p[reason]=false;
    else p.settings[reason]=true;
    p.tick(12000);assert(Math.abs(x-p.body.x)<3);
  });
}
test('top makes no per-frame persistence calls',()=>{
  const p=pet({species:'crab'});
  let writes=0;
  p.onPosition=()=>writes++;
  drag(p,104,60);
  run(p,3000,45000);assert.equal(writes,1);
  assert.notEqual(p.settings.position,104/288);
});
test('top safe interval excludes adjacent rectangles with optional avoidance off',()=>{
  const p=pet({avoid:false}), b=p.body;
  const zones=[new PetRect(0,59,85,44),new PetRect(86,60,61,60)];
  p.layout(360,680,[],[],zones);drag(p,52,60);
  near(b.x,147);
  for(let t=3000;t<21000;t+=16){
    p.tick(t);assert(!zones.some(z=>z.overlaps(b.x,b.y,b.size)));
  }
});
test('dedicated rail ignores old badge geometry while preserving the finger drop position',()=>{
  const p=pet();
  p.layout(360,680,[],[],[new PetRect(50,60,170,180)],60,true);
  p.onPosition=()=>p.layout(360,680,[],[],[new PetRect(50,132,170,180)],60,true);
  drag(p,111,60);
  near(p.body.x,111);near(p.body.y,60);
});
test('no available interval hides the sprite and restores its ratio when space returns',()=>{
  const p=pet({dock:'top',position:.4});
  p.layout(310,530,[],[],[new PetRect(0,60,310,90)]);
  assert(p.body.hiddenEdge);run(p,1500,4000);
  p.layout(310,530,[],[]);assert(!p.body.hiddenEdge);near(p.body.x,238*.4);
});
test('switch species at a descending side position without clearing work or unread',()=>{
  const p=pet();drag(p,0,90);run(p,3000,4600);
  p.signal('stage',true,'read',2,3,4650);
  const at=p.body.y,dir=p.rail.direction;
  p.configure({...p.settings,species:'crab'},4700);
  near(p.body.y,at);assert.equal(p.rail.direction,dir);assert.equal(p.stage,'read');
  assert(p.mail&&p.busy);assert.equal(p.railPose(4710),'side');
});
test('switch at mid-crawl preserves exact ratio, direction, name and size',()=>{
  const p=pet({size:91,name:'团团'});drag(p,203,60);run(p,3000,4700);
  const at=p.body.x,dir=p.rail.direction;
  p.configure({...p.settings,species:'crab'},4800);
  near(p.body.x,at);assert.equal(p.rail.direction,dir);assert.equal(p.settings.name,'团团');
  assert.equal(p.settings.size,91);assert.equal(p.settings.species,'crab');
});
test('roundtrip top remains valid with gravity on, no unknown fields',()=>{
  const p=pet({dock:'top',vertical:0.73,position:.31});
  const db={run(_,a){this.body=a[1]},first(){return this.body}};
  savePet(db,{...p.settings,privateText:'never persist'});
  const stored=loadPet(db);
  assert.equal(stored.species,'squid');assert.equal(stored.vertical,0);
  assert.equal(stored.dock,'top');assert.equal(stored.position,.31);
  assert(!db.body.includes('never persist'));
});
test('explicit original crab and corrupt species retain the crab fallback and disabled options',()=>{
  for(const raw of [{species:'crab'},{species:null},{species:'invalid'},{species:'squid\n'}]){
    const p=cleanPreferences({...raw,enabled:false,physics:false,work:false});
    assert(!p.enabled&&!p.physics&&!p.gravity&&!p.work);
    assert.equal(p.species,'crab');
  }
});
test('both a new and an upgraded empty archive default to the squid without database changes',async t=>{
  const x=runtime();t.after(()=>x.cleanup());
  const context={filesDir:x.folder};
  const db=await x.MemoryDatabase.open(context);
  assert.equal(x.loadPet(db).species,'squid');db.run("DELETE FROM pet_preferences WHERE name='local'");
  const upgraded=await x.MemoryDatabase.open(context);
  assert.equal(x.loadPet(upgraded).species,'squid');
  assert.equal(db.first('SELECT COUNT(*) FROM pet_preferences'),'0');
});
test('3.1 preferences upgrade does not replace nickname, saved side, or notification choice',async t=>{
  const x=runtime();t.after(()=>x.cleanup());
  const context={filesDir:x.folder};
  const db=await x.MemoryDatabase.open(context);
  db.run("INSERT OR REPLACE INTO pet_preferences(name,body) VALUES('local',?)",[JSON.stringify({name:'橙子',enabled:false,dock:'right',vertical:.2,envelope:false})]);
  const p=x.loadPet(await x.MemoryDatabase.open(context));
  assert.equal(p.species,'squid');assert.equal(p.name,'橙子');assert(!p.enabled&&!p.envelope);
  assert.equal(p.dock,'right');near(p.vertical,.2);
});
test('choice of crab survives reopening even though the default is squid',async t=>{
  const x=runtime();t.after(()=>x.cleanup());
  const context={filesDir:x.folder};
  const db=await x.MemoryDatabase.open(context);
  const p=x.loadPet(db);assert.equal(p.species,'squid');
  p.species='crab';x.savePet(db,p);
  assert.equal(x.loadPet(await x.MemoryDatabase.open(context)).species,'crab');
});
test('reset preserves species and moves to floor',()=>{
  const p=pet({dock:'top'});
  p.configure({...p.settings,dock:'floor',position:.12,vertical:1},5000,true);
  assert.equal(p.settings.species,'squid');near(p.body.x,35);near(p.body.y,608);
});
test('stress: 108000 simulated frames over half an hour with changing sizes, holds and displays',()=>{
  let seed=32;const random=()=>((seed=seed*16807%2147483647)/2147483647);
  const p=pet({},random);
  for(let i=0;i<108000;i++){
    const t=2000+i*1000/60;
    if(i%1409===0)p.configure({...p.settings,size:48+Math.floor(random()*49),species:i%2?'squid':'crab'},t);
    if(i%305===0)p.layout(270+random()*360,331+random()*511,[],[],[],48+random()*30);
    const b=p.body;
    if(i%900===0)drag(p,b.right()*(.15+.7*random()),b.top,t);
    if(i%900===800)drag(p,i%1800===800?0:b.right(),b.bottom()*.75,t);
    p.tick(t);
    assert(Number.isFinite(b.x+b.y));assert(b.x>=0&&b.x<=b.right()+.001);
    assert(b.y>=b.top-.001&&b.y<=b.bottom()+.001);
    if(p.settings.dock==='top')near(b.y,b.top);
  }
});

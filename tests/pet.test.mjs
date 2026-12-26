import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime } from './harness.mjs';

function check(title, run) {
  test(title,()=> {
    const x=runtime();
    try {
      const pet=new x.PetController(()=>0.25),prefs=new x.PetPreferences(),b=pet.body;
      prefs.species='crab'; // Retain 3.1 gesture and animation regressions for the original species.
      pet.configure(prefs,1000,true);
      pet.layout(360,680,[],[]);pet.tick(1000);
      run({x,pet,b,prefs});
    } finally {x.cleanup()}
  });
}

check('sixty original local pixel poses have unique labels and valid palette cells',({x})=>{
  assert.equal(new Set(x.PET_ACTIONS).size,60);
  assert.equal(x.PET_NAMES.length,x.PET_ACTIONS.length);
  assert.equal(new Set(x.PET_NAMES).size,60);
  for(const name of x.PET_ACTIONS){
    const unique=new Set();
    for(let i=0;i<10;i++){
      const frame=x.drawPet(name,i);
      assert.equal(frame.cells.length,576);
      assert(frame.cells.every(c=>Number.isInteger(c)&&c>=0&&c<x.PET_COLORS.length));
      assert(frame.cells.filter(Boolean).length>75,name);
      assert(frame.cells.some(c=>!c));unique.add(frame.cells.join(','));
    }
    assert(unique.size>1,name+' must animate');
  }
});
check('pixel action loops are deterministic and overlays do not erase the body',({x})=>{
  for(const name of ['web','note','keyboard','read','edge','flip','mail']){
    assert.deepEqual(x.drawPet(name,12),x.drawPet(name,2));
    assert.deepEqual(x.drawPet(name,2,true,true).cells.length,576);
  }
  assert.notDeepEqual(x.drawPet('idle',0,true,true),x.drawPet('idle',0));
});
check('defaults and settings sanitization',({x,prefs})=>{
  assert.equal(prefs.size,72);assert.equal(prefs.name,'墨仔');assert.equal(prefs.energy,2);
  assert(prefs.enabled&&prefs.roam&&prefs.physics&&prefs.envelope&&prefs.haptics&&prefs.recent);
  assert.equal(x.cleanPreferences({...prefs,size:1000,energy:6}).size,96);
  assert.equal(x.cleanPreferences({...prefs,size:-10}).size,48);
  assert.equal(x.cleanPreferences({...prefs,size:Infinity}).size,72);
  assert.equal(x.cleanPreferences({...prefs,name:'  '}).name,'墨仔');
  assert.equal(x.cleanPreferences({...prefs,name:'sk-notarealtestkey'}).name,'墨仔');
});
check('preference save and reload retain only the known fields',({x,prefs})=>{
  let body='';const db={run(sql,args){body=args[1]},first(){return body}};
  Object.assign(prefs,{name:'小钳',secret:'mustnotpersist',position:0.72,work:false,enabled:false});
  x.savePet(db,prefs);assert(!body.includes('mustnotpersist'));
  const restored=x.loadPet(db);assert.equal(restored.name,'小钳');assert.equal(restored.position,.72);
  assert(!restored.work&&!restored.enabled);body='broken';assert.equal(x.loadPet(db).size,72);
});
check('downward acceleration, cap and fixed step',({b})=>{
  b.y=100;b.jump(0);b.advance(1/120);assert.equal(b.vy,15);
  assert.equal(b.y,100.125);b.advance(1/120);assert.equal(b.vy,30);
});
check('long inactive gap cannot teleport through a platform or floor',({b})=>{
  b.y=100;b.jump(0);b.advance(3600);assert(b.y>100&&b.y<106);assert(b.vy<=120);
  b.advance(Infinity);assert(Number.isFinite(b.x)&&Number.isFinite(b.y));
});
check('a long press lifts only after 250 milliseconds',({pet,b})=>{
  pet.press(b.x+20,b.y+30,3000);pet.tick(3249);assert(!b.held);pet.tick(3250);
  assert(b.held);assert.equal(pet.action,'held');
});
check('short vertical movement beyond 6vp picks up the crab and records release offset',({pet,b})=>{
  const x=b.x,y=b.y;pet.press(x+10,y+20,2000);pet.move(x+10,y+15,2020);assert(!b.held);
  pet.move(x+10,y+13,2040);assert(b.held);assert.equal(b.y,y-7);
  pet.move(x+30,y-40,2080);assert.equal(b.x,x+20);assert.equal(b.y,y-60);
});
function drag(pet,x,y,now=3000) {
  const b=pet.body;
  pet.press(b.x+32,b.y+34,now);
  pet.move(x+32,y+34,now+12);
  pet.release(now+15);
}
check('with gravity off, drag ends at the exact same point at high and low speed',({pet,b})=>{
  pet.settings.gravity=false;
  for (const t of [20,1000]) {
    b.home(.15);pet.press(b.x+25,b.y+15,3000);
    pet.move(220,198,3000+t);pet.release(3000+t+1);
    assert.equal(b.x,195);assert.equal(b.y,183);
    assert.equal(b.vx,0);assert.equal(b.vy,0);assert(b.placed&&b.grounded&&!b.held);
    for(let i=1;i<=1500;i++)pet.tick(3000+t+i*16);
    assert.equal(b.x,195);assert.equal(b.y,183);assert(!pet.moving());
  }
});
check('manual grabbing a jumping pet immediately erases momentum and gravity',({b})=>{
  b.jump(700,1310);b.advance(.01);
  b.grab(b.x+12,b.y+30);b.drag(200,105);b.release();
  for(let i=0;i<240;i++)b.advance(1/60);
  assert.deepEqual([b.x,b.y,b.vx,b.vy],[188,75,0,0]);assert(b.placed);
});
check('wall reflection retains 55 percent of the horizontal speed and triggers stars',({pet,b})=>{
  b.x=b.right()-1;b.y=180;b.jump(0,1200);pet.tick(1020);
  assert(Math.abs(b.vx+660)<1e-8);assert.equal(pet.action,'dizzy');
  assert(b.x<=b.right()&&b.x>=0);
});
check('ground reflection retains 42 percent, then settles to rest',({b})=>{
  b.y=b.bottom()-1;b.jump(0);b.vy=585;b.advance(1/120);
  assert(b.landed);assert.equal(b.vy,-252);assert.equal(b.y,b.bottom());
  for(let i=0;i<360;i++)b.advance(1/120);
  assert(b.grounded);assert.equal(b.vy,0);assert.equal(b.vx,0);
});
check('swept downward feet land on the first permitted platform',({x,b})=>{
  b.platforms=[new x.PetRect(0,360,360,3),new x.PetRect(0,260,360,2)];
  b.y=184;b.jump(0);b.vy=1600;b.advance(1/120);
  assert.equal(b.y,260-b.size);assert(b.vy<0);
});
check('a blocked platform cannot catch the pet on top of text',({x,b})=>{
  b.platforms=[new x.PetRect(0,260,360,2)];b.blocked=[new x.PetRect(0,100,360,160)];
  b.y=184;b.jump(0);b.vy=1600;b.advance(1/120);assert(b.y>260-b.size);assert(b.vy>0);
});
check('obstacles shift resting positions into available whitespace',({x,b})=>{
  b.blocked=[new x.PetRect(0,560,100,120)];b.home(0.1);assert(b.x>=100);assert(!b.hiddenEdge);
  b.blocked=[new x.PetRect(0,0,b.width,b.floor)];b.settle();assert(b.hiddenEdge);
});
check('resizing for the keyboard keeps the pet inside the current safe area',({pet,b})=>{
  b.home(1);pet.layout(280,342,[],[]);assert.equal(b.y,342-72);assert(b.x<=208);
  pet.layout(800,800,[],[]);assert.equal(b.y,728);
});
check('turning gravity and jumping off keeps direct placement',({pet,b,prefs})=>{
  prefs.physics=false;prefs.gravity=false;pet.configure(prefs,1100);
  pet.press(b.x,b.y,2100);pet.move(240,150,2400);assert(b.held);pet.release(2450);
  assert(b.grounded);assert.equal(b.y,150);assert.equal(b.vx,0);
});
check('three taps annoy, five taps flee, return after the chase',({pet})=>{
  for(let i=0;i<3;i++)pet.tap(3000+i*100);
  pet.tick(3250);assert.equal(pet.action,'annoyed');
  pet.tap(3300);pet.tap(3400);pet.tick(3410);assert.equal(pet.action,'angry');
  pet.tick(4300);assert.equal(pet.action,'flee');pet.tick(5650);assert.equal(pet.action,'return');
});
check('quick back and forth strokes make hearts without throwing',({pet,b})=>{
  const x=b.x+20,y=b.y+45;
  pet.press(x,y,2000);pet.move(x+10,y,2040);pet.move(x-10,y,2080);pet.move(x+10,y,2120);
  pet.tick(2130);assert.equal(pet.action,'pet');assert(!b.held);pet.release(2180);pet.tick(2190);
  assert.equal(pet.action,'heart');assert(b.grounded);
});
check('90 seconds idle falls asleep and tapping wakes the pet',({pet})=>{
  pet.tick(92000);assert(pet.resting());pet.tap(92200);pet.tick(92210);assert.equal(pet.action,'wake');
});
check('night hat and low battery cooldown respond to local conditions',({pet})=>{
  pet.environment(23,false,false,2000);pet.tick(100000);assert.equal(pet.action,'night');
  pet.environment(23,true,false,120000);pet.tick(120010);assert.equal(pet.action,'low');
  pet.environment(23,false,true,120020);pet.tick(120030);assert.equal(pet.action,'low');
  pet.environment(23,false,false,241000);pet.environment(23,false,true,241010);pet.tick(241020);assert.equal(pet.action,'charge');
});
check('lively intervals are bounded and the same random selection cannot repeat',({pet})=>{
  assert(pet.nextIdle>=5000 && pet.nextIdle<=13000);
  pet.tick(pet.nextIdle);const first=pet.lastIdle;
  for(let time=pet.currentAt+16;time<pet.nextIdle;time+=16)pet.tick(time);
  pet.tick(pet.nextIdle);assert.notEqual(first,pet.lastIdle);
});
check('work stage timers switch from thinking to pacing to watch',({pet})=>{
  pet.signal('stage',true,'think',1,0,3000);pet.tick(3100);assert.equal(pet.action,'think');
  pet.tick(14000);assert.equal(pet.action,'pace');pet.tick(34000);assert.equal(pet.action,'watch');
});
for(const [stage,pose] of [['write','keyboard'],['web','web'],['history','history'],['read','read'],['note','note'],['suspended','wait']]){
  check('task stage maps to pose '+pose,({pet})=>{
    pet.signal('stage',true,stage,1,0,3000);pet.tick(3200);assert.equal(pet.action,pose);
  });
}
check('multi-task state, other reply reminder and read action restore the current stage',({pet})=>{
  pet.signal('stage',true,'write',3,0,3000);pet.tick(3100);assert.equal(pet.action,'busy');
  pet.signal('done',false,'write',2,1,3200);pet.tick(3400);assert.equal(pet.action,'mail');assert(pet.mail);
  pet.signal('read',false,'write',1,0,3500);pet.tick(3600);assert(!pet.mail);assert.equal(pet.action,'keyboard');
});
check('work never steals a held pet, current stage is re-evaluated after release',({pet,b})=>{
  b.grab(b.x+30,b.y+30);pet.signal('stage',true,'web',1,0,3000);pet.tick(3100);assert.equal(pet.action,'held');
  b.release();pet.tick(3300);assert.equal(pet.action,'web');
});
check('only a real memory commit selects the pocket-note action',({pet})=>{
  pet.signal('stage',true,'note',1,0,3000);pet.tick(3100);assert.equal(pet.action,'note');
  pet.signal('learned',true,'saving',1,0,3200);pet.signal('done',true,'',0,0,3201);pet.tick(3210);
  assert.equal(pet.action,'saved');pet.tick(4090);assert.equal(pet.action,'celebrate');
});
check('work and mail can be disabled independently',({pet,prefs})=>{
  prefs.work=false;prefs.envelope=false;pet.configure(prefs,2500);
  pet.signal('done',false,'web',3,2,3000);pet.tick(3100);assert(!pet.mail&&!pet.busy&&!pet.stage);
  assert.equal(pet.action,'idle');
});
check('window pause preselects an edge pose, resume restarts with a controlled drop',({pet,b})=>{
  pet.signal('done',false,'',0,1,3000);pet.windowPause(3050);assert.equal(pet.recentPose,'mail');
  pet.tick(5000);assert.equal(pet.action,'edge');pet.windowResume(5500);assert(!pet.recent);
  assert.equal(b.y,b.top);pet.tick(5520);assert(b.y<b.top+10);
});
check('disabled recent snapshot never displaces a sleeping pet',({pet,prefs,b})=>{
  prefs.recent=false;pet.configure(prefs,2000);pet.tick(100000);
  const old=b.y;pet.windowPause(100050);assert(!pet.recent);pet.windowResume(100100);assert.equal(b.y,old);
});
check('disabled or background tick consumes no random choices or physics work',({pet,b,prefs})=>{
  b.jump(320);pet.paused=true;const y=b.y;pet.tick(100000);assert.equal(b.y,y);
  prefs.enabled=false;pet.paused=false;pet.configure(prefs,100200);pet.tick(120000);assert.equal(b.y,y);
});
check('stress: 60000 deterministic frames with autonomous jumps, collisions and viewport changes',({pet,b})=>{
  let seed=13;const rand=()=>((seed=seed*16807%2147483647)/2147483647);
  for(let i=0;i<60000;i++){
    if(i%337===0)pet.layout(240+rand()*360,320+rand()*620,[],[]);
    if(i%167===0)b.jump(rand()*1400,rand()*3200-1600);
    pet.tick(1000+i*16.667);
    assert(Number.isFinite(b.x+b.y+b.vx+b.vy));
    assert(b.x>=0&&b.x<=b.right()+0.001 && b.y>=b.top-0.001 && b.y<=b.bottom()+0.001);
  }
});
check('lift in place without moving does not change the resting mode',({pet,b})=>{
  pet.press(b.x+10,b.y+10,3000);pet.tick(3300);pet.release(3310);
  assert(!pet.anchored());assert(b.grounded);assert.equal(b.y,b.bottom());
});
check('with gravity off, horizontal short drag of 7vp still follows the finger on release',({pet,b})=>{
  pet.settings.gravity=false;
  const start=b.x;
  pet.press(start+8,b.y+18,3000);
  pet.move(start+15,b.y+18,3010);pet.release(3020);
  assert.equal(b.x,start+7);assert.equal(pet.settings.dock,'placed');
});
check('placing a pet in the middle survives layout, keyboard and lifecycle changes',({pet,b})=>{
  pet.settings.gravity=false;
  drag(pet,126,302);
  pet.layout(360,380,[],[]);assert(b.y<302&&b.y>=b.top&&b.x===126);
  pet.layout(360,680,[],[]);pet.windowPause(3600);pet.windowResume(4100);
  for(let i=0;i<60;i++)pet.tick(4100+16*i);
  assert(Math.abs(b.x-126)<1e-6 && Math.abs(b.y-302)<1e-6);
  assert.equal(b.vx,0);assert.equal(b.vy,0);assert(b.placed);
});
check('rail and manual placement are restored from known settings on restart',({x,pet})=>{
  pet.settings.gravity=false;
  let raw='';const db={run(_,args){raw=args[1]},first(){return raw}};
  for(const [mode,xpos] of [['left',0],['placed',124],['right',288]]){
    drag(pet,xpos,312);x.savePet(db,pet.settings);
    const copy=new x.PetController(()=>0.15);copy.configure(x.loadPet(db),4000,true);
    copy.layout(360,680,[],[]);assert.equal(copy.settings.dock,mode);
    assert(Math.abs(copy.body.x-xpos)<1e-6&&Math.abs(copy.body.y-312)<1e-6);
  }
  assert.equal(x.cleanPreferences({dock:'password',vertical:NaN}).dock,'floor');
  assert.equal(x.cleanPreferences({}).rail,true);
});
for(const [side,xpos] of [['left',0],['right',288]]){
  check(side+' edge rests first, climbs and reverses at both limits without sliding away',({pet,b})=>{
    drag(pet,xpos===0?9:279,402);
    assert.equal(pet.settings.dock,side);assert.equal(b.x,xpos);assert.equal(b.y,402);
    pet.tick(4210);assert.equal(b.y,402);assert(!pet.moving());
    let last=402,changes=[],direction=0;
    for(let t=4230;t<43000;t+=16){
      pet.tick(t);assert.equal(b.x,xpos);
      assert(b.y>=b.top && b.y<=b.bottom());
      const dir=Math.sign(b.y-last);
      if(dir&&dir!==direction){direction=dir;changes.push(dir);}
      assert(Math.abs(last-b.y)<=.71);last=b.y;
    }
    assert.deepEqual(changes.slice(0,3),[-1,1,-1]);
  });
  check(side+' edge can move away from the exact top and bottom on small time steps',({pet,b})=>{
    for(const y of [b.top,b.bottom()]){
      drag(pet,xpos,y);pet.tick(4210);pet.tick(4220);pet.tick(4230);
      assert(b.y>b.top&&b.y<b.bottom());assert(pet.railMoving);
    }
  });
}
check('climbing stops during scrolling, touch, power saving, sleep or disabled roaming',({pet,b})=>{
  drag(pet,0,311);pet.tick(4300);assert(pet.railMoving);
  const y=b.y;
  pet.scrolling=true;pet.tick(4500);assert(!pet.moving());assert.equal(b.y,y);
  pet.scrolling=false;pet.low=true;pet.tick(4800);assert.equal(b.y,y);
  pet.low=false;pet.settings.roam=false;pet.tick(4900);assert.equal(b.y,y);
  pet.settings.roam=true;pet.settings.rail=false;pet.tick(5200);assert.equal(b.y,y);
  pet.settings.rail=true;pet.press(12,y+22,5300);pet.tick(5380);assert.equal(b.y,y);assert(!pet.railMoving);
  pet.release(5400);pet.tick(99000);assert(pet.resting());assert(!pet.moving());assert.equal(b.y,y);
  pet.welcome(100000);pet.tick(100016);assert(!pet.resting()&&pet.railMoving);
});
check('with gravity off, dragging away from a climbing edge pins the crab until moved or reset',({pet,b,prefs})=>{
  pet.settings.gravity=false;
  drag(pet,0,201);pet.tick(4700);drag(pet,160,375,4900);
  assert(!pet.docked()&&pet.anchored());
  pet.signal('stage',true,'think',1,0,5100);
  for(let i=0;i<1500;i++)pet.tick(5200+i*16);
  assert.equal(b.x,160);assert.equal(b.y,375);assert(!pet.moving());
  pet.configure(prefs,33000,true);assert(!pet.anchored());assert.equal(b.y,b.bottom());
});
check('touch cancel returns to the previous rail without starting a throw',({pet,b})=>{
  drag(pet,288,311);pet.press(310,345,4000);pet.move(165,194,4100);
  assert(b.held);pet.cancelTouch();assert(pet.docked());assert.equal(b.x,288);
  assert(Math.abs(b.y-311)<1e-6);assert(!b.held&&b.grounded);
});
check('badges and the space above them are excluded even when optional avoidance is off',({x,pet,b})=>{
  pet.settings.gravity=false;
  const badge=new x.PetRect(42,231,225,120);
  pet.settings.avoid=false;b.avoid=false;pet.layout(360,680,[],[],[badge]);
  drag(pet,114,210);assert(!badge.overlaps(b.x,b.y,b.size));assert(b.placed);
  assert(!b.safe(114,231));assert(!b.safe(44,285));
  b.platforms=[new x.PetRect(0,310,360,1)];
  assert.equal(b.floorAt(86,305,313),b.floor);
});
check('adjacent protected badges cannot bounce a climbing pet between two blocked positions',({x,pet,b})=>{
  const badges=[new x.PetRect(0,200,156,75),new x.PetRect(0,278,100,74)];
  pet.layout(360,680,[],[],badges);drag(pet,0,240);
  let down=false,up=false;
  for(let t=3100;t<26000;t+=16){
    const prev=b.y;pet.tick(t);assert(!badges.some(r=>r.overlaps(b.x,b.y,b.size)));
    if (b.y>prev) down=true;if (b.y<prev) up=true;
  }
  assert(down&&up);
});
check('edge pose has alternating grip pixels, visible eyes, work props and a separate letter',({x})=>{
  const frame=(i,mail=false,action='idle')=>x.drawRail(action,i,true,mail,false).cells;
  assert.notDeepEqual(frame(0),frame(2));assert.notDeepEqual(frame(0),frame(0,false,'read'));
  for(let i=0;i<10;i++){
    const cells=frame(i),letter=frame(i,true);
    assert.equal(cells.filter((v,j)=>v>0 && j%24===0).length>=6,true);
    assert(cells.filter(v=>v===7).length>=6);
    assert(cells.every(c=>Number.isInteger(c)&&c>=0&&c<x.PET_COLORS.length));
    assert(letter.slice(14,23).every(c=>c!==0));assert.notDeepEqual(cells,letter);
  }
});
check('manual gravity starts from rest and cannot inherit even a very fast swipe',({pet,b})=>{
  assert(pet.settings.gravity);
  for(const [x,y] of [[41,78],[248,137],[109,177]]){
    drag(pet,x,y);assert.equal(b.x,x);assert.equal(b.y,y);
    assert.equal(b.vx,0);assert.equal(Math.abs(b.vy),0);assert(b.dropping&&!b.held);
    b.advance(1/120);assert.equal(b.vy,15);assert.equal(b.y,y+.125);
    assert(!pet.anchored());assert.equal(pet.settings.vertical,1);
    for(let i=0;i<200;i++){b.advance(1/120);assert.equal(b.x,x);assert.equal(b.vx,0);}
    assert(b.grounded&&!b.dropping);assert.equal(b.y,b.bottom());
  }
});
check('a full-height drop makes just one gentle bounce of at most nine vp',({pet,b})=>{
  drag(pet,147,b.top+11);
  let impacts=0,peak=0;
  for(let i=0;i<200;i++){
    b.advance(1/120);
    if(b.landed&&!b.grounded)impacts++;
    if(impacts)peak=Math.max(peak,b.bottom()-b.y);
  }
  assert.equal(impacts,1);assert(peak>4&&peak<=9);assert.equal(b.y,b.bottom());
});
check('manual gravity ignores chat platforms, passes the memory badge and rests below it',({x,pet,b})=>{
  const badge=new x.PetRect(34,260,198,88);
  pet.layout(360,680,[new x.PetRect(0,230,360,280)],[new x.PetRect(0,140,360,4),new x.PetRect(0,400,360,2)],[badge]);
  drag(pet,123,b.top+11);
  for(let i=0;i<240;i++){
    b.advance(1/120);assert.equal(b.x,123);
    if(b.landed)assert.equal(b.y,b.bottom());
  }
  assert(b.grounded);assert.equal(b.y,608);assert(!badge.overlaps(b.x,b.y,b.size));
});
check('gravity suspends on both walls and resumes only after dragging back inside',({pet,b})=>{
  for(const x of [0,b.right()]){
    drag(pet,x,151);assert(pet.docked()&&!b.dropping);
    pet.tick(4150);assert.equal(b.y,151);
    drag(pet,144,176,4350);assert(!pet.docked()&&b.dropping);
    for(let t=4380;t<6150;t+=16){pet.tick(t);assert.equal(b.x,144);}
    assert(b.grounded);assert.equal(b.y,b.bottom());
  }
});
check('old physics opt-outs remain respected and gravity is saved separately from idle jumps',({x,prefs})=>{
  assert(!x.cleanPreferences({physics:false}).gravity);
  assert(x.cleanPreferences({physics:false,gravity:true}).gravity);
  let raw;const db={run(_,args){raw=args[1]},first(){return raw}};
  prefs.gravity=false;prefs.physics=true;x.savePet(db,prefs);
  assert.equal(x.loadPet(db).gravity,false);assert(x.loadPet(db).physics);
});
check('a second grab mid-drop follows the new position without inheriting the fall speed',({pet,b})=>{
  drag(pet,194,110);for(let i=0;i<35;i++)b.advance(1/120);assert(b.vy>100);
  const y=b.y;pet.press(217,y+18,3410);pet.tick(3450);assert.equal(b.y,y);
  pet.move(82,174,3460);pet.release(3470);
  assert.equal(b.x,59);assert.equal(b.y,156);assert.equal(Math.abs(b.vy),0);
  assert(b.dropping);assert.equal(b.vx,0);
});
check('enabling gravity releases a pinned crab while migration preserves a wall grip',({x,pet,b})=>{
  pet.settings.gravity=false;drag(pet,152,225);
  const prefs=x.cleanPreferences(pet.settings);prefs.gravity=true;
  assert.equal(x.cleanPreferences(prefs).dock,'floor');
  pet.configure(prefs,3450);assert(b.dropping);assert.equal(b.x,152);assert.equal(b.y,225);
  for(let i=0;i<100;i++)pet.tick(3460+i*16);
  assert.equal(b.y,b.bottom());assert.equal(b.x,152);
  assert.equal(x.cleanPreferences({dock:'right',vertical:.5}).dock,'right');
});
check('dragging a visually docked header pose uses the visible grip offset',({pet,b})=>{
  pet.press(81,20,3100,27,34);pet.move(206,236,3300);
  assert.equal(b.x,179);assert.equal(b.y,202);pet.release(3310);
  assert.equal(b.vx,0);assert(b.dropping);
});

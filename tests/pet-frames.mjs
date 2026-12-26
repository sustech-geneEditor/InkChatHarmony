// Offline reference renderer. Actual ArkTS frame data, no network or asset packages.
import { runtime } from './harness.mjs';
const pet=runtime();
const frames = pet.PET_ACTIONS.map((a,i)=>({
  id:a,name:pet.PET_NAMES[i],frames:Array.from({length:10},(_,n)=>pet.drawPet(a,n).cells)
}));
// Use the actual controller for the demo, including the pause after grabbing a wall.
const demo=[];
const crab=new pet.PetController(()=>.35);
const prefs=new pet.PetPreferences();
prefs.species='crab';
const start=Date.UTC(2026,11,1,12);
crab.configure(prefs,start,true);
crab.layout(368,494,[],[]);
const drags=[
  {from:800,to:1640,x:296,y:377},
  {from:5240,to:6120,x:0,y:102},
  {from:9700,to:10500,x:184,y:110}
];
for(let t=0;t<=12300;t+=20){
  let finger=false;
  for(const d of drags){
    if(t===d.from){
      d.sx=crab.body.x;d.sy=crab.body.y;
      crab.press(d.sx+36,d.sy+36,start+t);
    }
    if(t>d.from&&t<=d.to){
      const part=(1-Math.cos(Math.PI*(t-d.from)/(d.to-d.from)))/2;
      crab.move(d.sx+(d.x-d.sx)*part+36,d.sy+(d.y-d.sy)*part+36,start+t);
    }
    if(t===d.to)crab.release(start+t);
    finger||=t>=d.from&&t<d.to;
  }
  crab.tick(start+t);
  if(t%40===0){
    const b=crab.body;
    const edge=crab.docked()&&!b.held;
    const grid=edge?pet.drawRail(crab.action,crab.frame,crab.railMoving,false,false):pet.drawPet(crab.action,crab.frame);
    demo.push({t,x:Math.round(b.x),y:Math.round(b.y),finger,flip:edge&&crab.settings.dock==='right',cells:grid.cells});
  }
}
pet.cleanup();
process.stdout.write(JSON.stringify({colors:pet.PET_COLORS,frames,demo}));

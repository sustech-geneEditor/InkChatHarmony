// Export the actual app renderer's pixels to the documentation compositor.
import {runtime} from './harness.mjs';
import {readFileSync} from 'node:fs';
const x=runtime();
const r=new x.PetRenderer();
r.load(readFileSync(new URL('../entry/src/main/resources/rawfile/mozi.bin',import.meta.url)));
function encode(look) {
  const img=r.render(look);
  const cells=Buffer.from(img.cells).toString('base64');
  return {size:img.size,colors:img.colors,cells};
}
const data={squid:[],crab:[],files:[], search:[],climb:[],stories:[],demo:[]};
for(const s of ['squid','crab']){
  for(const [i,id] of x.galleryIds(s).entries()){
    const count=x.motionLength(s,id);
    const n=({letterStory:70,mathStory:53,inkStory:31,busyStory:43,crabStory:47,bookStory:35,fallStory:11,
      blink:3,hide:9,topTurnIn:4,spin:6,topSlip:6,topGrip:11,flip:5})[id]??Math.floor(count/3);
    const look=x.previewLook(s,id,n);
    data[s].push({name:x.galleryNames(s)[i],id,...encode(look)});
    if (x.STORIES.includes(id)) {
      const frames=[];
      for(let j=0;j<count;j++)frames.push(encode(x.previewLook(s,id,j)));
      data.stories.push({name:x.galleryNames(s)[i],id,frames});
    }
  }
}
for(let n=0;n<12;n++){
  for(const key of ['search','climb']){
    const row=[];
    for(const edge of ['floor','left','right','top']){
      const l=x.previewLook('squid',key==='search'?'web':'idle',n);
      l.pose=edge==='floor'?'':edge==='top'?'topRush':'side';
      l.mirror=edge==='right';l.walking=key==='climb';
      row.push(encode(l));
    }
    data[key].push(row);
  }
}
for(const action of x.FILE_ACTIONS){
  const row={action,name:x.galleryNames('squid')[x.galleryIds('squid').indexOf(action)],frames:[]};
  for(let n=0;n<12;n++){
    const poses=[];
    for(const species of ['squid','crab']){
      for(const edge of ['floor','left','right','top']){
        poses.push(encode(x.previewLook(species,action,Math.floor(n*x.motionLength(species,action)/12),edge)));
      }
    }
    row.frames.push(poses);
  }
  data.files.push(row);
}
// Simulated gestures and events use app coordinates, with a 60 vp header.
const p=new x.PetController(()=>.35), b=p.body;
p.configure(new x.PetPreferences(),1000,true);
p.layout(368,502,[],[]);p.tick(1000);
const gestures=[
  {start:850,end:1700,x:0,y:371},
  {start:4790,end:5500,x:80,y:60},
  {start:12400,end:13000,x:296,y:170},
  {start:15400,end:16200,x:157,y:147}];
for(let t=0;t<=17800;t+=10){
  const now=1000+t;
  let down=false;
  for(const g of gestures) {
    if(t===g.start){
      g.sx=b.x;g.sy=b.y;p.press(b.x+33,b.y+34,now);
    }
    if(t>g.start&&t<=g.end){
      const k=.5-.5*Math.cos(Math.PI*(t-g.start)/(g.end-g.start));
      p.move(g.sx+(g.x-g.sx)*k+33,g.sy+(g.y-g.sy)*k+34,now);
    }
    if(t===g.end)p.release(now);
    down||=t>=g.start&&t<g.end;
  }
  if(t===8100)p.signal('stage',true,'web',1,0,now);
  if(t===10300)p.signal('done',false,'',0,1,now);
  if(t===12100)p.signal('read',false,'',0,0,now);
  p.tick(now);
  if(t%50===0)data.demo.push({t,down,x:Math.round(b.x),y:Math.round(b.y),...encode(x.liveLook(p,now))});
}
x.cleanup();
process.stdout.write(JSON.stringify(data));

import assert from 'node:assert/strict';
import { writeFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { runtime, base, fixture, deliver, successful, flush } from './harness.mjs';

export function file(x,name,body='test file data') {
  const f = new x.FileResult();
  f.meta.name = name;
  f.meta.kind = x.fileKind(name);
  f.bytes = typeof body === 'string' ? new TextEncoder().encode(body) : body;
  f.meta.size = f.bytes.length;
  return f;
}

export function responseCall(name,args,id='step') {
  return JSON.stringify({status:'completed',output:[{
    type:'function_call',call_id:id,name,arguments:JSON.stringify(args)
  }]});
}

export const lastText = r => (r.payload.input??r.payload.messages).at(-1).content;
export const settle = async()=>{await flush();await flush();};
export const boxes = ['attachments','attachment_chunks','attachment_pages','attachment_refs','document_jobs','document_parts'];
export const allCounts = db => Object.fromEntries(boxes.map(t=>[t,Number(db.first('SELECT COUNT(*) FROM '+t))]));

export async function setup(t, options={}) {
  const x = runtime(true,true);
  let p;
  const boot=async()=>{
    p?.aboutToDisappear();
    p=new x.Index();
    await p.aboutToAppear();
    await settle();
    assert.equal(p.diskWarning,'');
    return p;
  };
  t.after(()=>{p?.aboutToDisappear();x.cleanup();});
  const connect=async(url=base,key=fixture,extra={})=>{
    p.settings();
    Object.assign(p,{inputBase:url,inputModel:'fixture-vision',inputKey:key,remember:options.remember!==false,
      useResponses:options.responses!==false,allowWeb:!!options.web,separate:false,returnDefault:false,chosen:'',...extra});
    await p.saveSettings();await settle();assert.equal(p.formError,'');
  };
  await boot();
  await connect();
  if(options.memory) await p.toggleMemory(true,true,true);
  const add=async(name,body,password='')=>{
    const obj=file(x,name,body);
    await p.tasks.reader.inspect(obj,password);
    await p.tasks.addFile(p.current,obj,()=>true);
    await settle();
    return obj;
  };
  const seed=(name,content='test contents')=>{
    const path=join(x.folder,name);writeFileSync(path,content);return path;
  };
  const last=()=>x.requests.at(-1);
  const send=async(text='',cut=false)=>{
    p.draft=text;
    await p.submit('',cut);await settle();return last();
  };
  const approve=async()=>{
    x.dialogs.at(-1).secondaryButton.action();await settle();return last();
  };
  const reply=async(text='答复 [F1]',evt=last())=>{
    await deliver(evt,successful(text));await settle();
  };
  const call=async(name,args={},id='step')=>{
    await deliver(last(),responseCall(name,args,id));await settle();return last();
  };
  const scratch=()=>readdirSync(x.folder).filter(n=>n.startsWith('inkchat-preview-'));
  return {x,p,db:p.database,m:p.tasks,seed,scratch,boot,connect,add,last,send,approve,reply,call};
}

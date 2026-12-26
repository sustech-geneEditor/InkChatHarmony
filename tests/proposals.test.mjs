import {runtime, base, fixture, deliver, successful} from './harness.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';

const text = '我习惯在下午看技术文章';
const answer = '我了解你的阅读习惯了。';
const quote = JSON.stringify({evidence:text});
const fn = 'propose_memory';
const event = obj => 'data: ' + JSON.stringify(obj) + '\n\n';
const message = {type:'message',content:[{type:'output_text',text:answer}]};
const item = (args=quote) => ({id:'call-1',type:'function_call',name:fn,arguments:args});
const responsesJSON = (args=quote) => JSON.stringify({status:'completed',output:[message,item(args)]});
const chatJSON = (args=quote) => JSON.stringify({choices:[{finish_reason:'tool_calls',message:{content:answer,
  tool_calls:[{type:'function',function:{name:fn,arguments:args}}]}}]});
function responsesSSE(){
  return event({type:'response.output_text.delta',delta:answer}) +
    event({type:'response.output_item.added',output_index:1,item:item('')}) +
    Array.from(quote).map(delta=>event({type:'response.function_call_arguments.delta',item_id:'call-1',delta})).join('') +
    event({type:'response.function_call_arguments.done',item_id:'call-1',arguments:quote})+
    event({type:'response.output_item.done',item:item()})+
    event({type:'response.completed',response:{status:'completed',output:[message,item()]}}) + 'data: [DONE]\n\n';
}
function chatSSE(){
  return event({choices:[{delta:{content:answer}}]}) +
    Array.from(quote).map((arg,i)=>event({choices:[{delta:{tool_calls:[{index:0,
      function:{name:i===0?fn:undefined,arguments:arg}}]}}]})).join('')+
    event({choices:[{finish_reason:'tool_calls',delta:{}}]})+'data: [DONE]\n\n';
}
function caseOf(title,fn) {
  test(title,async()=>{
    const t=runtime(true);
    const p=new t.Index();
    try {
      p.aboutToAppear();
      p.settings(); p.inputBase=base; p.inputModel='gpt-6.3-astra';
      p.inputKey=fixture; p.useResponses=true; p.allowWeb=false; p.saveSettings();
      p.toggleMemory(true,true);
      await fn(t,p,(msg=text)=>{p.draft=msg;p.submit();return t.requests.at(-1);});
    } finally {p.aboutToDisappear(); t.cleanup();}
  });
}
for(const [name,wire,responses,stream] of [
  ['Responses JSON',responsesJSON(),true,false],['Responses SSE',responsesSSE(),true,true],
  ['Chat JSON',chatJSON(),false,false],['Chat SSE',chatSSE(),false,true]
]) {
  caseOf(name + ' receives one validated original quote and no protocol fragments in history',async(t,p,send)=>{
    p.assist=true; p.config.responses=responses; p.config.stream=stream;
    const req=send();
    assert.equal(req.payload.tools.length,1);
    const definition=responses?req.payload.tools[0]:req.payload.tools[0].function;
    assert.equal(definition.name,fn);
    assert.equal(definition.parameters.additionalProperties,false);
    assert.equal(req.payload.stream,stream);
    assert.equal(responses?req.payload.reasoning.effort:req.payload.reasoning_effort,'high');
    await deliver(req,wire);
    assert.equal(p.turns.at(-1).content,answer);
    assert(p.turns.at(-1).successful);
    assert.equal(t.dialogs.length,1);
    assert.equal(p.scope.notes.length,0);
    assert(!t.readFile(t.archive).includes(fn));
    assert(!t.readFile(t.archive).includes('evidence'));
    t.dialogs.at(-1).secondaryButton.action();
    assert.equal(p.scope.notes.length,1);
    assert.equal(p.scope.notes[0].text,text);
    assert.equal(t.requests.length,1);
  });
}
caseOf('no extra tool for ordinary messages, local matches, temporary chat, disabled features or a previous model', async(t,p,send)=>{
  let evt=send();
  assert(!evt.payload.tools); await deliver(evt,successful());
  p.assist=true;
  for(const query of ['你好','我平时主要用 Python','假设我习惯看书','我想让你翻译这句话','我喜欢短文，别记住','我喜欢看书：我的密码是样本']) {
    evt=send(query);
    assert(!evt.payload.tools,query); await deliver(evt,successful());
  }
  p.settings();p.inputModel='other';p.saveSettings();assert(!p.assist);
  p.assist=true;p.startTemporary();
  evt=send();assert(!evt.payload.tools);
  await deliver(evt,successful());
  p.leaveTemporary();t.dialogs.at(-1).secondaryButton.action();
  p.toggleMemory(true,false);
  evt=send();assert(!evt.payload.tools);
  await deliver(evt,successful());
});

caseOf('rejects invented, incomplete, additional-field or nonmatching model suggestions',async(t,p,send)=>{
  for (const bad of [JSON.stringify({evidence:'我习惯在上午阅读'}),JSON.stringify({evidence:'我习惯'}),
    JSON.stringify({evidence:text,deleteAll:true}),'{}','null','[bad','x'.repeat(3000)]) {
    p.assist=true;
    const req=send();
    await deliver(req,responsesJSON(bad));
    assert.equal(p.turns.at(-1).content,answer);
    assert.equal(t.dialogs.length,0);
    assert.equal(p.scope.notes.length,0);
  }
  assert(!p.assist);
  assert.equal(t.requests.length,7);
});
caseOf('tool-only response or rejected tool disables assist without auto-retry, next text succeeds',async(t,p,send)=>{
  for(const [wire,code] of [[JSON.stringify({output:[item()]}),200],['{}',400],['{}',422]]) {
    p.assist=true;
    const before=t.requests.length;
    await deliver(send(),wire,code);
    assert(!p.assist);
    assert.equal(t.requests.length,before+1);
    assert(!p.writing);
    assert(p.notice.includes('未自动重发'));
    assert.equal(t.dialogs.length,0);
    const retry=send();
    assert(!retry.payload.tools);
    await deliver(retry,successful());
  }
});
caseOf('manual rejection, plain text resembling a command, and interrupted tool output do not store',async(t,p,send)=>{
  p.assist=true;
  await deliver(send(),responsesJSON());
  assert.equal(t.dialogs.length,1);
  t.dialogs[0].primaryButton.action();
  await deliver(send(),successful('propose_memory(' + quote + ')'));
  assert.equal(t.dialogs.length,1);
  const evt=send();p.submit();await deliver(evt,responsesSSE());
  assert.equal(t.dialogs.length,1);
  assert.equal(p.scope.notes.length,0);
});

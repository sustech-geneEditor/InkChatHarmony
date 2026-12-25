import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, base, fixture, deliver, successful } from './harness.mjs';

const one = 'https://example.org/news?id=1';
const two = 'https://docs.example.org/v1';
const other = 'https://example.net/overview';
const sentence = '🌏中国发布公告[1]';
const note = (url = one, start = 7, end = 10, title = '资料一') =>
  ({type:'url_citation',url,start_index:start,end_index:end,title});
const part = (text = sentence, annotations = [note()]) => ({type:'output_text',text,annotations});
const message = (...content) => ({type:'message',id:'m',content});
const call = (sources = [{type:'url',url:one},{type:'url',url:other}]) =>
  ({type:'web_search_call',status:'completed',id:'w',action:{type:'search',sources}});
const answer = (output = [call(),message(part())]) => ({status:'completed',output});
const sse = obj => 'data: ' + JSON.stringify(obj) + '\r\n\r\n';
const completed = response => sse({type:'response.completed',response});
const delta = (text, index=1, content=0) =>
  sse({type:'response.output_text.delta',output_index:index,content_index:content,delta:text});
const done = (text,index,content) =>
  sse({type:'response.output_text.done',output_index:index,content_index:content,text});
const annotation = (value,index=1,content=0) =>
  sse({type:'response.output_text.annotation.added',output_index:index,content_index:content,annotation:value});
const finished = sse({type:'response.web_search_call.completed',item_id:'w',output_index:0});
const active = sse({type:'response.web_search_call.searching',item_id:'w',output_index:0});
const itemDone = (value,index=0) => sse({type:'response.output_item.done',item:value,output_index:index});
const excerpt = '查询公开的开发者更新';
function scenario(title, run) {
  test(title, async () => {
    const t = runtime(true);
    const p = new t.Index();
    try {
      p.aboutToAppear();
      p.settings();
      p.inputBase = base;
      p.inputKey = fixture;
      p.inputModel = 'gpt-6.3-astra';
      p.useResponses = true;
      p.remember = true;
      await p.saveSettings();
      assert(p.configured);
      const start = async (question = excerpt) => {
        if (!p.searchNext) p.toggleSearch();
        if (!p.searchNext) t.dialogs.at(-1).secondaryButton.action();
        p.draft = question;
        await p.submit();
        return t.requests.at(-1);
      };
      await run(t,p,start);
      assert(!t.readFile(t.archive).includes(fixture));
      assert(!JSON.stringify(t.requests).includes(fixture));
      assert(!JSON.stringify(t.dialogs).includes(fixture));
      assert(t.requestMatches.every(Boolean));
    } finally {
      p.aboutToDisappear();
      t.cleanup();
    }
  });
}

scenario('first-use opt-in, cancel, one-shot search with no history, memory or suggestions, normal high restoration', async (t,p,start) => {
  p.toggleSearch();
  assert(!p.searchNext && t.dialogs.at(-1).message.includes('收费'));
  t.dialogs.at(-1).primaryButton.action();
  assert(!p.searchNext);
  await p.toggleMemory(true,true);
  p.draft = '记住我喜欢简洁的回答';
  await p.submit();
  p.assist = true;
  p.draft = '昨天的私人问题';
  await p.submit();
  await deliver(t.requests[0], successful('私人回答'));
  const before = t.readFile();
  const event = await start('我平时主要用 Python');
  assert.equal(p.searchNext,false);
  assert.match(p.searchProgress,/正在请求/);
  assert.equal(event.redirects,0);
  assert.equal(event.url,base+'/responses');
  assert.equal(event.payload.stream,true);
  assert.equal(event.payload.store,false);
  assert.equal(event.payload.reasoning.effort,'high');
  assert.equal(event.payload.tool_choice,'required');
  assert.deepEqual(event.payload.tools,[{type:'web_search',external_web_access:true}]);
  assert.deepEqual(event.payload.include,['web_search_call.action.sources']);
  assert.equal(event.payload.max_tool_calls,3);
  assert.deepEqual(event.payload.input,[{role:'user',content:'我平时主要用 Python'}]);
  assert(!/私人|简洁|propose_memory|location/.test(JSON.stringify(event.payload)));
  event.dataReceive(new TextEncoder().encode(active).buffer);
  assert.match(p.searchProgress,/正在搜索网页/);
  await deliver(event,finished+itemDone(call())+delta(sentence)+annotation(note())+completed(answer()));
  assert.equal(t.requests.length,2);
  assert.equal(t.readFile(),before);
  assert(p.assist && !p.searchProgress && !p.searchNext);
  const reply = p.turns.at(-1);
  assert.equal(reply.content,sentence);
  assert.equal(t.searchLabel(reply.search),'已联网搜索 · 1 个引用来源');
  assert.equal(reply.search.http,200);
  assert.equal(reply.search.sources.length,2);
  assert.equal(reply.search.citations.length,1);
  assert.equal(reply.search.sources[1].cited,false);
  assert.equal(reply.search.sources[1].url,other);
  p.draft='继续';
  await p.submit();
  const follow = t.requests.at(-1).payload;
  assert(!follow.tools && !follow.include);
  assert.equal(follow.reasoning.effort,'high');
  assert(JSON.stringify(follow.input).includes('私人回答'));
  assert(!JSON.stringify(follow.input).includes('example.org'));
  assert(!JSON.stringify(follow.input).includes('citations'));
  await deliver(t.requests.at(-1),successful());
});

scenario('JSON parts beat aggregate, local code-point offsets across emoji, repeated sources, citation dates', async (t,p,start) => {
  p.config.stream = false;
  const b = '第二段😀[2]，复查[1]';
  const more = part(b,[note(one,10,13),{...note(two,4,7,'文档'),published_at:'2026-01-02'},note(two,4,7)]);
  const response = {...answer([call(),message(part(),more)]),output_text:'wrong aggregate'};
  const event = await start();
  assert(!event.payload.stream);
  await deliver(event,JSON.stringify(response));
  const turn = p.turns.at(-1);
  assert.equal(turn.content,sentence+b);
  assert.deepEqual(turn.search.sources.map(x=>x.url),[one,two,other]);
  assert.equal(turn.search.sources[1].published,'2026-01-02');
  assert.deepEqual(turn.search.citations.map(x=>turn.content.slice(x.start,x.end)),['[1]','[2]','[1]']);
  assert.deepEqual(t.searchSpans(turn.content,turn.search).filter(x=>x.source>=0).map(x=>x.source),[0,1,0]);
  assert.equal(t.searchLabel(turn.search),'已联网搜索 · 2 个引用来源');
  const next = new t.Index();
  next.aboutToAppear();
  assert.deepEqual(JSON.parse(JSON.stringify(next.turns.at(-1).search)), JSON.parse(JSON.stringify(turn.search)));
  next.aboutToDisappear();
});

scenario('SSE done-only, fragmented deltas, repeated completed items and missing final response array', async (t,p,start) => {
  for (const wire of [
    finished+annotation(note())+done(sentence,1,0)+done('补充',1,1)+completed({status:'completed'}),
    active+finished+delta('🌏')+delta('中国发布公告[1]')+annotation(note())+delta('补充',1,1)+'data: [DONE]\n\n',
    itemDone(call())+itemDone(message(part(),part('补充',[])),1)+completed(answer([call(),message(part(),part('补充',[]))]))
  ]) {
    await deliver(await start(),wire);
    const turn = p.turns.at(-1);
    assert.equal(turn.content,sentence+'补充');
    assert.equal(turn.search.citations.length,1);
    assert.equal(turn.search.citations[0].start,8);
    assert.equal(t.searchLabel(turn.search),'已联网搜索 · 1 个引用来源');
  }
});

scenario('only provider evidence drives badges, prose and Markdown are never treated as completed web calls', async (t,p,start) => {
  for (const [output,label] of [
    [[message(part('我已联网 [资料]('+one+')',[]))],/未确认联网/],
    [[message(part())],/有引用 · 无法确认/],
    [[call(),message(part('执行成功',[]))],/已执行搜索 · 未返回逐条引用/],
    [[call([]),message(part('无链接',[]))],/已执行搜索 · 未返回来源/],
    [[{...call(),status:'in_progress'},message(part('我查过了',[]))],/未确认联网/],
    [[{...call(),status:'failed'},message(part('查询异常',[]))],/搜索未完成/],
    [[call(),message(part())],/已联网搜索/]
  ]) {
    await deliver(await start(),JSON.stringify(answer(output)));
    const info=p.turns.at(-1).search;
    assert.match(t.searchLabel(info),label);
    if (!info.completed && !info.citations.length) assert.equal(info.sources.length,0);
  }
});

scenario('temporary conversation has no archive writes or memory side effects even after successful search', async (t,p,start) => {
  await p.toggleMemory(true,true);
  p.draft = '记住我喜欢详细回答';
  await p.submit();
  const bytes = t.readFile(t.archive);
  const memory = t.readFile();
  p.startTemporary();
  assert(p.temporary);
  await deliver(await start('临时问题'),JSON.stringify(answer()));
  assert(p.turns.at(-1).search.completed);
  assert.equal(t.readFile(t.archive),bytes);
  assert.equal(t.readFile(),memory);
  p.leaveTemporary();
  t.dialogs.at(-1).secondaryButton.action();
  assert(!p.temporary && !p.turns.length && !p.searchedQuestion);
});

scenario('unsafe links, private addresses, deceptive hostnames and encoded credentials rejected, confirmation gates openLink', async (t,p,start) => {
  for (const url of ['http://example.org','file:///local','javascript:alert(1)','https://u@example.org/',
    'https://localhost','https://foo.local','https://127.0.0.1','https://192.168.1.1','https://[::1]',
    'https://10.0.0.1','https://2130706433','https://example.org:81','https://org..net','https://a.corp/path',
    one+'&token=demo',one+'%26%61pi_key%3Dredacted',one+'%2526access_token%253Dmock',one+'%0Afoo',
    one+'%E2%80%AE',one+'%ZZ',one+'\\bad',one+'#password=abc',one+'?auth=hi']) {
    assert.equal(t.publicHost(url),'');
    p.openSource({url});
  }
  assert.equal(t.dialogs.length,0);
  assert.equal(t.publicHost('https://DOCS.example.org:443/%E4%B8%AD%E6%96%87%20guide'),'docs.example.org');
  await deliver(await start(),JSON.stringify(answer()));
  const info = p.turns.at(-1).search;
  p.showSources(info);
  assert.equal(p.panel,'sources');
  assert.equal(t.visits.length,0);
  p.openSource(info.sources[0]);
  assert(t.dialogs.at(-1).message.startsWith('example.org\n'));
  t.dialogs.at(-1).primaryButton.action();
  assert.equal(t.visits.length,0);
  p.openSource(info.sources[0]);
  t.dialogs.at(-1).secondaryButton.action();
  assert.deepEqual(t.visits,[one]);
  p.openSource(info.sources[1]);
  p.onPageHide();
  t.dialogs.at(-1).secondaryButton.action();
  assert.deepEqual(t.visits,[one]);
});

scenario('redaction invalidates offsets, hidden source fields cannot leak a credential or enter archive', async (t,p,start) => {
  const text = 'echo ' + fixture + ' [1]';
  const response = answer([call([{url:other+'/'+fixture}]),message(part(text,[
    note(one,text.length-3,text.length,fixture),note(two+'?echo='+fixture),note('https://local.lan')
  ]))]);
  response.debug = fixture;
  response.output[0].action.query = 'not serialized';
  await deliver(await start(),JSON.stringify(response));
  const turn = p.turns.at(-1);
  assert(!turn.content.includes(fixture));
  assert.equal(turn.search.citations.length,0);
  assert.equal(turn.search.sources.length,1);
  assert.equal(turn.search.sources[0].title,'example.org');
  assert(!t.readFile(t.archive).includes('not serialized'));
});

scenario('no search for local memory commands, obvious credentials or Chat Completions', async (t,p,start) => {
  p.config.responses = false;
  p.toggleSearch();
  assert(!p.searchNext && p.notice.includes('Responses'));
  p.config.responses = true;
  for (const text of ['记住我喜欢简洁回复','你记得我什么','密码=mock','Bearer demo-not-valid','api_key=mock',fixture]) {
    await start(text);
    assert.equal(t.requests.length,0);
    assert(p.notice);
  }
  assert(!p.turns.length);
  assert.throws(()=>t.bodyFor(new t.Settings(base,'m',false),[new t.Turn('user','example')],'',false,true));
});

scenario('HTTP 400 never retries silently, reduced parameters require a second explicit send', async (t,p,start) => {
  await deliver(await start(),'{"error":{"message":"private service details"}}',400);
  assert.equal(t.requests.length,1);
  assert(p.notice.includes('HTTP 400') && !p.notice.includes('private'));
  assert.equal(p.searchFailure,'rejected');
  p.prepareSearchRetry('minimal');
  assert.match(t.dialogs.at(-1).message,/费用可能增加/);
  t.dialogs.at(-1).secondaryButton.action();
  assert(p.searchNext && p.draft === excerpt && p.searchMode === 'minimal');
  assert.equal(t.requests.length,1);
  await p.submit();
  assert.equal(t.requests.length,2);
  const req = t.requests.at(-1);
  assert(!req.payload.include && !req.payload.max_tool_calls);
  assert.equal(req.payload.tool_choice,'required');
  assert.equal(req.payload.input.length,1);
  await deliver(req,'{}',422);
  p.useQuestionAgain();
  assert(!p.searchNext && p.draft === excerpt);
  assert.equal(t.requests.length,2);
});

scenario('explicit one-shot JSON fallback preserves stream settings and has no implicit charge', async (t,p,start) => {
  await deliver(await start(),successful('ordinary reply'));
  assert.equal(p.searchFailure,'annotations');
  p.prepareSearchRetry('json');
  t.dialogs.at(-1).secondaryButton.action();
  assert(p.searchNext && p.draft === excerpt && p.searchMode === 'json');
  assert.equal(t.requests.length,1);
  await p.submit();
  const event = t.requests.at(-1);
  assert(!event.payload.stream && p.config.stream);
  await deliver(event,JSON.stringify(answer()));
  assert(!p.searchNext && !p.searchMode && !p.searchFailure);
  assert.equal(t.requests.length,2);
});

scenario('stop and early EOF cannot give partial answers a success badge or accept late callbacks', async (t,p,start) => {
  for (const stop of [true,false]) {
    const event = await start();
    const incoming = active+finished+delta('收到一半')+annotation(note(one,0,3));
    if (stop) {
      event.dataReceive(new TextEncoder().encode(incoming).buffer);
      await p.submit();
      assert(event.destroyed);
      await deliver(event,completed(answer()));
    } else {
      await deliver(event,incoming);
    }
    const reply = p.turns.at(-1);
    assert(!p.writing && !reply.successful && reply.search.interrupted);
    assert.equal(reply.content,'收到一半');
    assert.equal(t.searchLabel(reply.search),'搜索未完成');
  }
  p.draft = '普通消息';
  await p.submit();
  assert.equal(t.requests.at(-1).payload.input.length,1);
  await deliver(t.requests.at(-1),successful());
});

scenario('malformed or oversized output and redirects never trigger retries or leave the UI busy', async (t,p,start) => {
  let count=0;
  for (const [wire,status] of [['{',200],['null',200],['{"output":[null]}',200],
    ['{"output":[{"type":"message","content":"bad"}]}',200],['{}',302],['{}',403],['{}',429]]) {
    const event = await start();
    await deliver(event,wire,status);
    assert(!p.writing && !p.searchProgress && p.notice && event.destroyed);
    assert.equal(t.requests.length,++count);
  }
  const huge = await start();
  huge.dataReceive(new ArrayBuffer(4*1024*1024+1));
  assert(!p.writing && huge.destroyed && p.notice.includes('4 MiB'));
  const fail = await start();
  fail.reject({code:2300047});
  await new Promise(resolve=>setImmediate(resolve));
  assert(!p.writing && fail.destroyed && p.notice.includes('重定向'));
  assert.equal(t.requests.length,count+2);
});

scenario('invalid or overlapping offsets preserve original text, never invent a source for a code block', async (t,p,start) => {
  const code = String.fromCharCode(96).repeat(3);
  const original = '说明😀\n'+code+'ts\nlet x = 1;\n'+code;
  await deliver(await start(),JSON.stringify(answer([message(part(original,[
    note(one,-1,8),note(one,0,999),note(two,1,1),note(other,0,3),note(one,2,6),null
  ]))])));
  const reply = p.turns.at(-1);
  assert.equal(reply.search.sources.length,3);
  const spans=t.searchSpans(reply.content,reply.search);
  assert.equal(spans.filter(x=>x.source<0).map(x=>x.text).join(''),original);
  assert.equal(spans.filter(x=>x.source>=0).length,1);
  const bad = t.restoreSearch({sources:[{url:one,cited:true},{url:two,cited:false},{url:'file:///bad',cited:true}],
    citations:[{start:0,end:3,source:0},{start:0,end:1,source:1},{start:0,end:1,source:2},{start:1,end:6,source:-1}]},original);
  assert.equal(bad.citations.length,0);
  const marker = '([公告]('+one+'))';
  const text = '公告'+marker;
  await deliver(await start(),JSON.stringify(answer([call(),message(part(text,[note(one,2,text.length)]))])));
  assert.equal(t.searchSpans(text,p.turns.at(-1).search).map(x=>x.text).join(''),'公告 [1] ');
  p.draft='追问';
  await p.submit();
  assert(!JSON.stringify(t.requests.at(-1).payload).includes(one));
  await deliver(t.requests.at(-1),successful());
});

scenario('archive size pressure drops consulted pages first, keeps source IDs correct and protects old bytes', async (t,p) => {
  const thread = new t.Thread();
  thread.base=base;
  const links = Array.from({length:32},(_,i)=>({url: other+'?index='+i+'&q='+'a'.repeat(1200)}));
  const reader = new t.SearchReader();
  reader.accept(answer([call(links),message(part())]));
  const turn = new t.Turn('assistant',sentence);
  turn.search=reader.result(sentence,'');
  assert.equal(turn.search.sources.length,20);
  thread.turns=[new t.Turn('user','x'.repeat(1990000)),turn];
  t.saveArchive(t.folder,p.config,[thread],p.connectionId);
  const snapshot=t.readFile(t.archive);
  const saved=JSON.parse(snapshot).threads[0].turns[1];
  assert.equal(saved.search.sources.length,1);
  assert.equal(saved.search.sources[saved.search.citations[0].source].url,one);
  assert.equal(turn.search.sources.length,20);
  thread.turns[0].content='x'.repeat(2000001);
  assert.throws(()=>t.saveArchive(t.folder,p.config,[thread],p.connectionId));
  assert.equal(t.readFile(t.archive),snapshot);
});

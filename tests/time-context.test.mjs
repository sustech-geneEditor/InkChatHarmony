import test from 'node:test';
import assert from 'node:assert/strict';
import { runtime, base, fixture, deliver, successful, splitTime } from './harness.mjs';
import { setup, lastText, settle } from './file-fixtures.mjs';

function at(x, iso, zone = 'Asia/Shanghai') {
  x.clock.zone = zone;
  x.clock.at = Date.parse(iso);
  assert(Number.isFinite(x.clock.at));
  return x.clock.at;
}
function unit(t) {
  const x = runtime();
  t.after(() => x.cleanup());
  return x;
}
const info = req => splitTime(lastText(req));
const output = req => JSON.parse(req.payload.input.at(-1).output);
const instant = '2026-12-20T23:58:30+08:00';

test('calendar words are speech-relative, bounded and free of event status claims', t => {
  const x = unit(t);
  at(x, instant);
  const sent = x.clockNow();
  assert.equal(x.calendarHints('我明天考试，明天要早起。', sent), '明天=2026-12-21');
  assert.equal(x.calendarHints('昨天、前天、今天、明天、后天', sent), '昨天=2026-12-19，前天=2026-12-18，今天=2026-12-20');
  assert.equal(x.calendarHints('上周六到下周一', sent), '上周六=2026-12-12，下周一=2026-12-21');
  assert.equal(x.calendarHints('上周一直在调试，这周末休息', sent),
    '上周=2026-12-07至2026-12-13，这周末=2026-12-19至2026-12-20');
  assert.equal(x.calendarHints('大前天、明早、大后天', sent), '大前天=2026-12-17，明早=2026-12-21，大后天=2026-12-23');
  assert.equal(x.calendarHints('上个星期、这周、下周', sent),
    '上个星期=2026-12-07至2026-12-13，这周=2026-12-14至2026-12-20，下周=2026-12-21至2026-12-27');
  assert.equal(x.calendarHints('最近七天和上个月', sent), '最近七天=2026-12-14至2026-12-20，上个月=2026-11-01至2026-11-30');
  assert.equal(x.calendarHints('两三天后，有空再说。', sent), '');
  assert.equal(x.calendarHints('Tomorrow, last week', sent), 'Tomorrow=2026-12-21，last week=2026-12-07至2026-12-13');
  assert.equal(x.calendarHints('2026-02-29、13月4日、2月30号', sent), '');
  at(x, '2024-03-01T00:01:00+08:00');
  assert.equal(x.calendarHints('昨天、上月', x.clockNow()), '昨天=2024-02-29，上月=2024-02-01至2024-02-29');
  at(x, '2027-01-01T00:01:00+08:00');
  assert.equal(x.calendarHints('昨天和上周', x.clockNow()), '昨天=2026-12-31，上周=2026-12-21至2026-12-27');
  assert.equal(x.calendarHints('明天', sent), '明天=2026-12-21');
});

test('timezone lookup failure retains the local offset, including fractional hours', t => {
  const x = unit(t);
  at(x, '2026-12-27T20:01:03Z', 'Asia/Kathmandu');
  x.clock.failZone = true;
  const header = new x.TimeContext(x.clockNow(), '明天').prefix();
  assert.match(header, /当前 2026-12-28 01:46:03 周一 UTC\+05:45/);
  assert.match(header, /明天=2026-12-29/);
  assert.doesNotMatch(header, /Asia\/Shanghai|undefined|NaN/);
});

test('relative week and explicit inclusive range agree, invalid dates cannot broaden a search',async t=>{
  const {x,p,send,reply}=await setup(t,{memory:true});
  at(x,instant);
  await send('墨聊项目明天联调');
  await reply();
  const thread=p.current;
  at(x,'2026-12-27T09:30:00+08:00');
  const sent=x.clockNow();
  const week=new x.RecallRange('上周',sent.at,sent.zone);
  assert.deepEqual(new x.RecallRange('2026-12-14至2026-12-20',sent.at,sent.zone),week);
  assert.equal(week.start,Date.parse('2026-12-14T00:00:00+08:00'));
  assert.equal(week.end,Date.parse('2026-12-21T00:00:00+08:00'));
  const search=p.engine.retriever;
  const scores=new Map([[thread+'/0',1]]);
  const find=q=>search.history(q,'another',3,()=>true,scores,sent);
  assert.equal(find('2026-12-14至2026-12-20 墨聊')[0].thread,thread);
  assert.equal(find('上周')[0].thread,thread);
  for (const bad of ['2026-02-29 墨聊','2026-12-21 至 2026-12-20 墨聊','2026-12-01到2026-12-19 墨聊']) {
    assert.deepEqual(find(bad),[]);
    assert.deepEqual(search.browse('all',bad),[]);
    assert.equal(search.retrieve(p.scope,bad,'another',fixture,sent.at,thread,scores,sent.zone).cards.length,0);
  }
});

test('public search accepts event dates but refuses copied time and activity metadata',t=>{
  const x=unit(t);
  at(x,instant);
  const query=v=>x.publicQuery(JSON.stringify({query:v}),fixture);
  assert.equal(query('2026-12-20 公开赛程').query,'2026-12-20 公开赛程');
  const timing=new x.TimeContext(x.clockNow(),'在吗',x.clock.at-3600000,x.clock.at-1800000,()=>x.clock.at-1000);
  const lines=timing.prefix().split('\n');
  for (const line of lines.slice(0,5)) assert.equal(query(line),undefined,line);
});

test('parallel activity is not injected into a tool replay and a forgotten time is removed',async t=>{
  const {x,p,db,send,reply,call}=await setup(t,{memory:true});
  at(x,instant);
  await send('在吗');
  const other=p.current;
  await reply('在');
  x.clock.at+=10000;
  p.newChat();
  const req=await send('找一下课程设计');
  assert.match(info(req).header,/其他聊天最近可见用户发言在10秒前/);
  db.hide(other+'/0',base);
  assert.equal(db.latestOtherUser(p.current),0);
  const next=await call('search_memory',{query:'课程设计'},'q1');
  assert.doesNotMatch(JSON.stringify(next.payload),/其他聊天最近可见用户发言/);
  db.recordActivity(other,other+'/2',x.clock.at);
  const end=await call('search_memory',{query:'课程'},'q2');
  assert.doesNotMatch(JSON.stringify(end.payload),/其他聊天最近可见用户发言/);
});

test('disabled memory, disabled learning, sensitive content and failed replies leave no activity',async t=>{
  const {x,p,db,send,reply}=await setup(t);
  at(x,instant);
  await send('在吗');
  await reply();
  await p.toggleMemory(true,false,true);
  await send('你好');
  await reply();
  await p.toggleMemory(true,true,true);
  for (const text of ['不要记这件事','这个是病史信息']) {
    await send(text);
    await reply();
  }
  await deliver(await send('在吗'),'{}',500);
  assert.equal(db.first('SELECT count(*) FROM last_activity'),'0');
  assert.equal(db.first('SELECT count(*) FROM episodes'),'0');
});

test('existing indexed conversations survive the activity-table upgrade without indexing raw history',async t=>{
  const {x,p,db,send,reply,boot}=await setup(t,{memory:true});
  const issued=at(x,instant);
  await send('我明天打算检查新项目');
  const id=p.current;
  await reply('好');
  p.newChat();
  x.clock.at+=30000;
  await send('不要记这条私密消息');
  await reply();
  db.run('DROP TABLE last_activity');
  const after=await boot();
  assert.equal(after.database.latestOtherUser(after.current),issued);
  assert.equal(after.database.first('SELECT count(*) FROM last_activity'),'0');
  assert.equal(after.database.first('SELECT count(*) FROM episodes'),'1');
  assert.equal(after.database.latestOtherUser(id),0);
  const stale=new x.Topic();
  stale.updated=x.clock.at;
  const book=after.engine.book;
  assert.equal(book.origin(stale),undefined);
  stale.mid=id+'/0';
  assert.equal(book.origin(stale).at,issued);
  after.database.hide(stale.mid,base);
  assert.equal(book.origin(stale),undefined);
});

test('local calendar ranges preserve 23 and 25 hour days even after travel', t => {
  const x = unit(t);
  for (const [when, day, hours] of [
    ['2026-03-09T02:00:00-04:00','2026-03-08T00:00:00-05:00',23],
    ['2026-11-02T02:00:00-05:00','2026-11-01T00:00:00-04:00',25]
  ]) {
    at(x, when, 'America/New_York');
    const sent = x.clockNow();
    x.clock.zone = 'Asia/Shanghai';
    const range = new x.RecallRange('昨天', sent.at, sent.zone);
    assert.equal(range.start, Date.parse(day));
    assert.equal(range.end - range.start, hours * 3600000);
    assert.deepEqual(new x.RecallRange(day.slice(0,10), sent.at, sent.zone), range);
  }
});

test('a continuation refreshes at five minutes, midnight, a zone change or clock rollback', t => {
  const x = unit(t);
  const start = at(x, '2026-12-31T23:54:59+08:00');
  const timing = new x.TimeContext(x.clockNow(), '明天考试', start-60000, start-30000);
  const first = timing.prefix();
  assert.match(first, /相隔1分钟\n发送时距上次回复完成30秒/);
  x.clock.at += 299999;
  assert.equal(timing.continuation(), first);
  x.clock.at++;
  assert.match(timing.continuation(), /当前 2026-12-31 23:59:59/);
  x.clock.at += 1000;
  assert.match(timing.continuation(), /当前 2027-01-01 00:00:00/);
  x.clock.zone = 'America/Los_Angeles';
  const travel = timing.continuation();
  assert.match(travel, /当前 2026-12-31 08:00:00 周四 America\/Los_Angeles UTC-08:00/);
  assert.match(travel, /本条发送 2026-12-31 23:54:59 周四 Asia\/Shanghai UTC\+08:00/);
  assert.match(travel, /明天=2027-01-01/);
  x.clock.at = start-86400000;
  assert.doesNotMatch(timing.continuation(), /相隔|距上次|NaN|负数/);
});

test('unknown or malformed historical timestamps never become today or a fake epoch', t => {
  const x = unit(t);
  at(x, instant);
  for (const invalid of [0, -1, NaN, Infinity, 1.5, Number.MAX_SAFE_INTEGER, '2026', undefined]) {
    const q = new x.Turn('user','我明天考试');
    q.at = invalid;
    assert.equal(x.historyLabel(q), '[时间未知]\n');
    assert.equal(x.calendarHints(q.content, new x.ClockStamp(invalid, x.clockNow().zone)), '');
  }
  const noZone = new x.ClockStamp(x.clock.at);
  assert.match(x.sourceText(noZone, '明天'), /原时区未知/);
  assert.doesNotMatch(x.sourceText(noZone, '明天'), /明天=/);
  noZone.zone = { id:'x\n</time_context>', minutes:900 };
  assert.doesNotMatch(x.sourceText(noZone, '明天'), /time_context|明天=|NaN/);
  const missing = new x.TimeContext(new x.ClockStamp(0), '明天', x.clock.at-1000).prefix();
  assert.match(missing, /原发送时间未知/);
  assert.doesNotMatch(missing, /1970|明天=|相隔/);
});

test('history labels use retained boundaries, a strict 30 minute gap and original offsets', t => {
  const x = unit(t);
  const start = at(x, '2026-12-20T10:00:00+08:00');
  const q = (text, delta) => Object.assign(new x.Turn('user',text), {at:start+delta,zone:x.clockNow().zone});
  const first = q('你好',0);
  assert.match(x.historyLabel(first), /2026-12-20 10:00/);
  assert.equal(x.historyLabel(q('继续',1800000), first),'');
  assert.match(x.historyLabel(q('继续',1800001), first), /10:30/);
  assert.match(x.historyLabel(q('明天考试',1000), first), /明天=2026-12-21/);
  x.clock.zone = 'Asia/Tokyo';
  assert.match(x.historyLabel(q('继续',2000), first), /11:00 周日 UTC\+09:00/);
  x.clock.zone = 'Asia/Shanghai';
  assert.match(x.historyLabel(q('继续',14*3600000),q('刚才',14*3600000-1)),/2026-12-21 00:00/);
});

test('historical labels fit the original 20-pair and 12k budget after trimming', t => {
  const x = unit(t);
  at(x, instant);
  const header = new x.TimeContext(x.clockNow(), '继续').prefix();
  for (const length of [3,185,285,850,4600]) {
    const turns = [];
    for (let i=0;i<45;i++) {
      const q = new x.Turn('user','问题'+i+' 明天'+'问'.repeat(length));
      const a = new x.Turn('assistant','回答'+i+' 昨天'+'答'.repeat(length));
      q.at = x.clock.at-(45-i)*10000;
      a.at = q.at+1000;
      q.zone = a.zone = x.clockNow().zone;
      a.successful = true;
      turns.push(q,a);
    }
    turns.push(new x.Turn('user','继续'));
    const snapshot = JSON.stringify(turns);
    const wire = x.conversationInput(turns,'目录',false,3000,header);
    assert.equal(wire.at(-1).content, header+'继续');
    const retained = wire.slice(1,-1);
    assert(retained.length <= 40 && retained.length%2===0);
    if (length===3) assert.equal(retained.length,40);
    if (retained.length) assert.match(retained[0].content,/^\[2026-12-20/);
    const used = retained.reduce((n,r)=>n+x.tokenEstimate(r.content)+6,3006+x.tokenEstimate(header));
    assert(used<=12000,used);
    assert.equal(JSON.stringify(turns),snapshot);
    assert.deepEqual(x.conversationInput(turns,'目录',true,0,header).map(r=>r.content),['继续']);
  }
});

for (const responses of [true,false]) {
  test((responses?'Responses':'Chat Completions')+' gets local time and dated history without changing user text or making extra calls', async t => {
    const {x,p,db,send,last} = await setup(t,{responses});
    const sent = at(x, instant);
    const original = '我明天要考试了。';
    const req = await send(original);
    assert.equal(info(req).question,original);
    assert.match(info(req).header,/当前 2026-12-20 23:58:30 周日 Asia\/Shanghai UTC\+08:00/);
    assert.match(info(req).header,/明天=2026-12-21/);
    assert.doesNotMatch(info(req).header,/两次用户发言|上次回复|其他聊天/);
    const finished = at(x,'2026-12-20T23:59:30+08:00');
    const answer = responses ? successful('加油') : '{"choices":[{"message":{"content":"加油"}}]}';
    await deliver(req,answer);
    const history = db.readTurns(p.current);
    assert.deepEqual(history.map(turn => turn.content),[original,'加油']);
    assert.deepEqual(history.map(turn => turn.at),[sent,finished]);
    assert.deepEqual(history.map(turn => turn.zone.minutes),[480,480]);
    at(x,'2026-12-27T23:58:30+08:00');
    await send('在吗');
    assert.equal(x.requests.length,2);
    const {input,messages}=last().payload;
    const items = responses ? input : messages;
    assert.equal(items.length,3);
    assert.match(items[0].content,/^\[2026-12-20 23:58 .*明天=2026-12-21\]\n我明天要考试了。$/);
    assert.equal(items[1].content,'加油');
    const current = info(last());
    assert.match(current.header,/本聊天两次用户发言相隔7天/);
    assert.match(current.header,/发送时距上次回复完成6天23小时59分钟/);
    assert.match(current.header,/计划日期已过不代表已完成/);
    assert.doesNotMatch(current.header,/明天=2026-12-28/);
    assert.equal(current.question,'在吗');
    assert.doesNotMatch(JSON.stringify(db.readTurns(p.current)),/time_context|明天=/);
    assert.deepEqual(Object.keys(items[0]).sort(),['content','role']);
  });
}

test('queue crossing midnight keeps the send day and handles an answer finished later', async t => {
  const {x,p,send,reply,last,db} = await setup(t);
  at(x,instant);
  const first = await send('第一条');
  const submitted = at(x,'2026-12-20T23:59:30+08:00');
  await send('明天的安排呢？');
  assert.equal(p.queue[0].submittedAt,submitted);
  assert.equal(x.requests.length,1);
  at(x,'2026-12-21T00:00:45+08:00');
  await reply('好了',first);
  const {header,question}=info(last());
  assert.equal(question,'明天的安排呢？');
  assert.match(header,/当前 2026-12-21 00:00:45/);
  assert.match(header,/本条发送 2026-12-20 23:59:30/);
  assert.match(header,/明天=2026-12-21/);
  assert.match(header,/相隔1分钟/);
  assert.match(header,/排队后完成，距当前0秒/);
  assert.doesNotMatch(header,/明天=2026-12-22|相隔-/);
  assert.equal(db.readTurns(p.current)[2].at,submitted);
});

test('queue editing, reboot, manual resume and travel keep the confirmed timestamp and offset', async t => {
  const {x,p,send,boot,last,m} = await setup(t);
  at(x,instant);
  await send('还在处理');
  await send('原稿');
  const id = p.current;
  const edited = at(x,'2026-12-21T00:03:30+08:00');
  assert(await m.edit(id,p.queue[0].id,'昨天那条呢？'));
  x.clock.at += 3600000;
  x.clock.zone = 'America/New_York';
  const next = await boot();
  assert.equal(x.requests.length,1);
  next.resolveUnknown(false);
  assert(await next.tasks.continueQueue(id));
  await settle();
  assert.equal(x.requests.length,2);
  const {header,question}=info(last());
  assert.equal(question,'昨天那条呢？');
  assert.match(header,/当前 2026-12-20 12:03:30 周日 America\/New_York UTC-05:00/);
  assert.match(header,/本条发送 2026-12-21 00:03:30 周一 Asia\/Shanghai UTC\+08:00/);
  assert.match(header,/昨天=2026-12-20/);
  assert.doesNotMatch(header,/上次回复/);
  assert.equal(next.database.readTurns(id).at(-1).at,edited);
});

test('a legacy queue with no timestamp can resume but never uses its dispatch time as speech time', async t => {
  const {x,p,send,db,boot,last} = await setup(t);
  at(x,instant);
  await send('未结束');
  await send('明天继续');
  const id = p.current;
  const queued = JSON.parse(db.first('SELECT body FROM message_queue'));
  delete queued.zone;
  delete queued.submittedAt;
  db.run('UPDATE message_queue SET body=?',[JSON.stringify(queued)]);
  x.clock.at += 86400000;
  const next = await boot();
  next.resolveUnknown(false);
  assert(await next.tasks.continueQueue(id));
  await settle();
  assert.match(info(last()).header,/原发送时间未知/);
  assert.doesNotMatch(info(last()).header,/明天=|1970|相隔/);
  assert.equal(next.database.readTurns(id).at(-1).at,0);
});

test('an interruption dates the quoted incomplete prompt independently from the correction', async t => {
  const {x,p,db,send} = await setup(t);
  at(x,instant);
  await send('我明天考试');
  at(x,'2026-12-21T00:00:02+08:00');
  const req = await send('更正，明天才考',true);
  assert.match(info(req).header,/明天=2026-12-22/);
  assert.match(info(req).question,/明天=2026-12-21\]\n原问题：.*我明天考试/);
  assert.doesNotMatch(info(req).header,/上次回复/);
  assert.equal(db.readTurns(p.current).at(-1).content,'更正，明天才考');
});

test('after an interruption the last user time follows submission order, replies follow completion order',async t=>{
  const {x,send,reply,last}=await setup(t);
  at(x,'2026-12-20T09:00:00+08:00');
  await send('第一条');
  x.clock.at+=10000;
  await send('队列第二条');
  x.clock.at+=10000;
  await send('队列第三条');
  x.clock.at+=10000;
  await send('最后发的插话',true);
  x.clock.at+=1000;
  await reply('先处理插话');
  assert.match(info(last()).header,/用户发言相隔10秒/);
  x.clock.at+=1000;
  await reply('再处理第二条');
  assert.match(info(last()).header,/用户发言相隔10秒/);
  x.clock.at+=1000;
  await reply('处理第三条');
  x.clock.at+=7000;
  const next=info(await send('继续'));
  assert.match(next.header,/用户发言相隔10秒/);
  assert.match(next.header,/上次回复完成7秒/);
});

test('private and temporary messages receive time locally, with no cross-chat hint or new evidence',async t=>{
  const {x,p,db,send,reply} = await setup(t,{memory:true});
  at(x,instant);
  await send('在吗');
  await reply('在');
  assert.equal(db.first('SELECT count(*) FROM episodes'),'0');
  assert.equal(db.first('SELECT count(*) FROM last_activity'),'1');
  x.clock.at+=720000;
  p.newChat();
  const ordinary=await send('你好');
  const {header}=info(ordinary);
  assert.match(header,/其他聊天最近可见用户发言在12分钟前/);
  assert.doesNotMatch(JSON.stringify(ordinary.payload),/在吗/);
  await reply('你好');
  const count = () => db.first('SELECT count(*) FROM last_activity');
  assert.equal(count(),'2');
  p.newChat();
  const restricted=await send('不要使用记忆，今天几号？');
  assert.match(info(restricted).header,/今天=2026-12-21/);
  assert.doesNotMatch(info(restricted).header,/其他聊天/);
  await reply();
  await p.toggleMemory(true,true,false);
  p.newChat();
  const noHistory=await send('在吗');
  assert.doesNotMatch(info(noHistory).header,/其他聊天/);
  assert.doesNotMatch(noHistory.payload.instructions,/search_history|搜历史/);
  assert(!noHistory.payload.tools.some(tool=>tool.name==='search_history'));
  assert(noHistory.payload.tools.some(tool=>tool.name==='read_memory'));
  await reply();
  await p.toggleMemory(true,true,true);
  p.startTemporary();
  const temporary=await send('昨天做了什么');
  assert.match(info(temporary).header,/昨天=2026-12-20/);
  assert.doesNotMatch(info(temporary).header,/其他聊天/);
  await reply();
  assert.equal(count(),'2');
  assert.doesNotMatch(JSON.stringify(db.rows('SELECT body FROM messages')),/昨天做了什么|time_context/);
});

test('the latest eligible time survives reboot and respects forgetting, deletion, clear and account changes',async t=>{
  const {x,p,db,send,reply,boot,connect}=await setup(t,{memory:true});
  const first=at(x,instant);
  await send('我在复习数值分析');
  const one=p.current;
  await reply();
  x.clock.at+=60000;
  p.newChat();
  await send('你好');
  const two=p.current;
  await reply();
  assert.equal(db.latestOtherUser(one),first+60000);
  assert.equal(db.latestOtherUser(two),first);
  assert.deepEqual(db.rows('SELECT * FROM last_activity WHERE thread=?',[two]),[[db.space,two,two+'/0',String(first+60000)]]);
  const page=await boot();
  const live=page.database;
  assert.equal(live.latestOtherUser(one),first+60000);
  live.hide(one+'/0',base);
  assert.equal(live.latestOtherUser(two),0);
  live.deleteThread(two,base);
  assert.equal(live.latestOtherUser(one),0);
  live.recordActivity(one,one+'/0',first);
  live.recordActivity(one,one+'/2',first-1000);
  assert.equal(live.latestOtherUser('different'),first);
  live.forget(base);
  assert.equal(live.latestOtherUser('different'),0);
  page.newChat();
  await send('在吗');
  await reply();
  assert.equal(live.latestOtherUser('different'),x.clock.at);
  const old=live.space;
  await connect(base,'other-offline-fixture',{separate:true});
  assert.notEqual(live.space,old);
  await page.toggleMemory(true,true,true);
  assert.equal(live.latestOtherUser('different'),0);
  assert.doesNotMatch(info(await send('在吗')).header,/其他聊天/);
});

test('history tool and no-tool fallback use the same send-day window and dated excerpts', async t => {
  const {x,p,send,reply,call,last}=await setup(t,{memory:true});
  at(x,instant);
  await send('我明天要考试了。');
  const one=p.current;
  at(x,'2026-12-21T00:00:04+08:00');
  await reply('今天加油');
  p.newChat();
  await send('今天我想练习跑步');
  await reply('好的');
  p.newChat();
  at(x,'2026-12-21T23:59:55+08:00');
  const sent=x.clockNow();
  const initial=await send('昨天我们聊了什么？');
  const guidance=initial.payload.instructions;
  assert.match(guidance,/search_history/);
  assert.doesNotMatch(guidance,/2026-12-|time_context/);
  at(x,'2026-12-22T00:00:01+08:00');
  const continuation=await call('search_history',{query:'昨天',limit:3},'h1');
  const results=output(continuation);
  assert.equal(results.length,1);
  assert.equal(results[0].date,'2026-12-20');
  assert.equal(results[0].user,'我明天要考试了。');
  assert.match(results[0].user_time,/23:58.*明天=2026-12-21/);
  assert.match(results[0].assistant_time,/2026-12-21 00:00.*今天=2026-12-21/);
  assert.equal(continuation.payload.instructions,guidance);
  assert.equal(continuation.payload.input.at(-1).call_id,'h1');
  const refreshed=splitTime(continuation.payload.input.find(v=>v.content?.includes('<time_context>')).content);
  assert.match(refreshed.header,/当前 2026-12-22 00:00:01/);
  assert.match(refreshed.header,/昨天=2026-12-20/);
  assert.equal(refreshed.question,'昨天我们聊了什么？');
  assert.equal((JSON.stringify(continuation.payload).match(/<time_context>/g)??[]).length,1);
  assert.deepEqual(output(await call('search_history',{query:'2026-12-20',limit:3},'h2')),results);
  await reply();
  const fallback=await p.engine.prepare('昨天我们聊了什么？',p.current,fixture,'',false,true,sent);
  assert.match(fallback.selected.context,/历史资料.*2026-12-20 23:58.*明天=2026-12-21/);
  assert.match(fallback.selected.context,/当时助手.*2026-12-21 00:00/);
  assert.doesNotMatch(fallback.selected.context,/练习跑步/);
  assert.equal(fallback.cards[0].thread,one);
  assert.equal(fallback.estimate,x.tokenEstimate(fallback.selected.context));
  assert(fallback.estimate<=3000);
  assert.equal(p.engine.retriever.browse('all','2026-12-20')[0].thread,one);
  assert.doesNotMatch(JSON.stringify(last().payload.input.at(-1)),/练习跑步/);
});

test('Chat Completions fallback sends source dates and excludes unknown legacy dates from a dated query', async t => {
  const {x,p,send,db}=await setup(t,{memory:true,responses:false});
  at(x,instant);
  await deliver(await send('明天我要做电路实验'), '{"choices":[{"message":{"content":"祝顺利"}}]}');
  assert.equal(db.first('SELECT count(*) FROM episodes'),'1');
  const other=new x.Thread();
  other.base=base;
  other.turns=[new x.Turn('user','明天去游泳'),new x.Turn('assistant','好的')];
  other.turns.forEach(turn=>{turn.at=0;turn.mode='ordinary';});
  other.turns[1].successful=true;
  db.append(other);
  p.engine.backfill(10);
  p.newChat();
  at(x,'2026-12-21T08:00:00+08:00');
  const req=await send('昨天我们聊了什么？');
  assert.equal(req.payload.tools,undefined);
  assert.match(req.payload.messages[0].content,/2026-12-20 23:58.*明天=2026-12-21.*电路实验/);
  assert.doesNotMatch(JSON.stringify(req.payload),/游泳|1970-01-01/);
  assert.equal(info(req).question,'昨天我们聊了什么？');
});

function topic(content) {
  return {title:'课程设计',type:'project',aliases:['课程'],content,description:content,evidence:content};
}
test('a memory keeps the speech time across tool continuation, pin, lock, confirmation and undo', async t => {
  const {x,p,send,reply,call,db}=await setup(t,{memory:true});
  const book=p.engine.book;
  const text='我的课程设计明天开始联调。';
  const sent=at(x,instant);
  await send(text);
  at(x,'2026-12-21T00:00:02+08:00');
  assert.equal(output(await call('save_memory',{items:[topic(text)]})).status,'staged_until_success');
  await reply();
  const original=book.recent()[0];
  const current=()=>book.get(original.id);
  assert.equal(original.sourceTime.at,sent);
  assert.equal(original.updated,x.clock.at);
  assert.equal(original.evidence,text);
  assert.doesNotMatch(db.first('SELECT body FROM memory_items'),/time_context|明天=/);
  at(x,'2026-12-27T10:32:12+08:00');
  for (const action of ['pin','lock']) {
    assert.equal(await p.changeTopic(action,current(),''),'');
    assert.equal(current().sourceTime.at,sent);
  }
  p.newChat();
  const req=await send('我的课程设计进展呢？');
  const directory=req.payload.input[0].content;
  assert.match(directory,/来源2026-12-20 23:58.*明天=2026-12-21.*修改2026-12-27/);
  assert(x.tokenEstimate(directory)<=800);
  const search=output(await call('search_memory',{query:'课程设计'},'s1'))[0];
  const detail=output(await call('read_memory',{id:original.id},'s2'))[0];
  assert.equal(search.updated,'2026-12-27');
  assert.equal(search.source_time,detail.source_time);
  assert.match(detail.source_time,/明天=2026-12-21/);
  assert.equal(detail.content,text);
  await reply();
  assert.equal(current().sourceTime.at,sent);
  const updated='我的课程设计明天开始验收。';
  const changed=at(x,'2026-12-28T23:59:42+08:00');
  await send(updated);
  const item={...topic(updated),id:original.id,expected_version:current().version};
  assert.equal(output(await call('update_memory',{items:[item]})).status,'pending_confirmation');
  await reply();
  at(x,'2026-12-29T08:00:00+08:00');
  x.dialogs.at(-1).secondaryButton.action();
  assert.equal(current().sourceTime.at,changed);
  assert.equal(current().updated,x.clock.at);
  assert.equal(await p.changeTopic('undo',current(),''),'');
  assert.equal(current().sourceTime.at,sent);
  assert.equal(current().content,text);
  assert.equal(await p.changeTopic('edit',current(),'课程设计目前在验收。'),'');
  assert.equal(current().sourceTime.at,x.clock.at);
});

test('profile learning, manual and explicit memories keep separate source and update times', async t => {
  const {x,p,send,reply,boot}=await setup(t,{memory:true});
  const original=at(x,instant);
  await send('我叫小安');
  x.clock.at+=180000;
  await reply('你好');
  const profile=p.scope.notes[0];
  assert.equal(profile.sourceTime.at,original);
  assert.equal(profile.updatedAt,x.clock.at);
  const manualTime=x.clock.at;
  assert.equal(await p.writeManual('我平时主要用 Python',''),'');
  x.clock.at+=60000;
  const explicitTime=x.clock.at;
  await send('记住：我喜欢跑步');
  assert.equal(x.requests.length,1);
  x.clock.at+=86400000;
  p.pinMemory(profile.id);
  const page=await boot();
  const source=text=>page.scope.notes.find(n=>n.text.includes(text)).sourceTime.at;
  assert.equal(source('小安'),original);
  assert.equal(source('Python'),manualTime);
  assert.equal(source('跑步'),explicitTime);
  assert.equal(page.engine.book.get(profile.id).sourceTime.at,original);
});

test('a clock annotation cannot be used as quoted memory evidence',async t=>{
  const {x,p,send,reply,call}=await setup(t,{memory:true});
  at(x,instant);
  await send('明天再说吧');
  const result=output(await call('save_memory',{items:[topic('明天=2026-12-21')]}));
  assert.equal(result.status,'blocked');
  await reply();
  assert.equal(p.engine.book.recent().length,0);
});

for (const responses of [true,false]) {
  test('a photo keeps bytes and time in the user part only, responses='+responses, async t=>{
    const {x,p,add,send,db}=await setup(t,{responses,memory:true});
    at(x,instant);
    await add('notes.jpg','simulated image body');
    const req=await send('明天用这张图讲课');
    const parts=lastText(req);
    assert.match(parts[0].text,/用户问题：\n<time_context>.*明天=2026-12-21.*<\/time_context>\n明天用这张图讲课/s);
    assert.doesNotMatch(parts[0].text,/其他聊天/);
    assert(parts.some(part=>part.type===(responses?'input_image':'image_url')));
    assert.equal(db.readTurns(p.current)[0].content,'明天用这张图讲课');
    assert.equal(x.requests.length,1);
  });
}

test('a long file consent wait updates the time without duplicating images, transcript or search data',async t=>{
  const {x,p,add,send,call,last,reply,db}=await setup(t,{memory:true,web:true});
  at(x,instant);
  await add('notes.txt','DO_NOT_LEAK: FPGA draft');
  const req=await send('明天要用，上网查一下 FPGA 技术规范');
  const original=lastText(req)[0].text;
  await call('search_web',{query:'FPGA 技术规范'},'web1');
  assert.equal(p.searchAsk,'FPGA 技术规范');
  assert.equal(x.requests.length,1);
  x.clock.at+=600000;
  p.consentChoice('once');
  await settle();
  const executor=last();
  assert.deepEqual(executor.payload.input,[{role:'user',content:'FPGA 技术规范'}]);
  assert.doesNotMatch(JSON.stringify(executor.payload),/time_context|Shanghai|DO_NOT_LEAK|明天=/);
  await deliver(executor,'{}',500);
  const items=last().payload.input;
  assert.equal(items.at(-1).call_id,'web1');
  assert.equal(items.filter(v=>v.type==='function_call').length,1);
  const latest=items.find(i=>i.role==='user'&&Array.isArray(i.content)).content[0].text;
  assert.equal(latest.split('<time_context>')[0],original.split('<time_context>')[0]);
  assert.match(latest,/当前 2026-12-21 00:08:30/);
  assert.match(latest,/本条发送 2026-12-20 23:58:30/);
  assert.match(latest,/明天=2026-12-21/);
  assert.equal((latest.match(/<time_context>/g)??[]).length,1);
  await reply('无法核实');
  assert.equal(db.first('SELECT count(*) FROM last_activity'),'0');
  assert.equal(db.first('SELECT count(*) FROM episodes'),'0');
  assert.equal(x.requests.length,3);
});

test('full-reading approval and multiple batches keep original speech time, including the final answer',async t=>{
  const {x,p,send,reply,approve,last,add,db}=await setup(t,{memory:true});
  const submitted=at(x,instant);
  x.media.pages=['a'.repeat(6000),'b'.repeat(6000)];
  await add('课件.pdf','pdf content');
  await send('明天用，全文阅读');
  assert.equal(x.requests.length,0);
  x.clock.at+=180000;
  await approve();
  for (let i=0;i<3;i++) {
    assert.equal(x.requests.length,i+1);
    const body=lastText(last())[0].text;
    assert.match(body,i<2 ? /当前 2026-12-21 00:01:30/ : /当前 2026-12-21 00:06:30/);
    assert.match(body,/本条发送 2026-12-20 23:58:30/);
    assert.match(body,/明天=2026-12-21/);
    assert.doesNotMatch(body,/其他聊天|明天=2026-12-22/);
    x.clock.at+=i===0?60000:240000;
    await reply('资料 '+i+' [F1]');
  }
  assert.equal(x.requests.length,3);
  assert.equal(db.readTurns(p.current)[0].at,submitted);
  assert.equal(db.first('SELECT count(*) FROM last_activity'),'0');
});

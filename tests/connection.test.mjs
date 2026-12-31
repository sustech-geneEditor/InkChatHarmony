// No real accounts, device, network or keys. Asset and HTTP are mocked in harness.mjs.
import test from 'node:test';
import assert from 'node:assert/strict';
import { writeFileSync } from 'node:fs';
import { runtime, base, other, fixture, deliver, successful, splitTime } from './harness.mjs';

const second = 'fictional-second-credential';
const settle = () => new Promise(resolve => setImmediate(resolve));
function scenario(title, run) {
  test(title, async () => {
    const t = runtime(true);
    const pages = [];
    const boot = () => {
      const next = new t.Index();
      next.aboutToAppear();
      pages.push(next);
      return next;
    };
    try {
      const page = boot();
      await settle();
      await run(t, page, boot);
      for (const path of [t.archive, t.path, t.archive + '.tmp', t.path + '.tmp']) {
        if (t.exists(path)) {
          const saved = t.readFile(path);
          assert(!saved.includes(fixture) && !saved.includes(second), 'plaintext in snapshot');
        }
      }
      assert(!JSON.stringify(t.requests).includes(fixture), 'secret outside the authorization header');
    } finally {
      for (const page of pages) page.aboutToDisappear();
      t.cleanup();
    }
  });
}

async function configure(page, key = fixture, remember = true, url = base, allow = false) {
  page.settings();
  page.inputBase = url;
  page.inputKey = key;
  page.inputModel = 'gpt-6.3-astra';
  page.remember = remember;
  page.allowSaved = allow;
  page.useResponses = true;
  await page.saveSettings();
}

scenario('opt-in only, hide clears the session and the unsaved password field', async (t, p, boot) => {
  p.settings();
  assert.equal(p.remember, false);
  await configure(p, fixture, false);
  assert.equal(t.asset.records.size, 0);
  assert(p.apiKey && p.configured);
  p.settings();
  assert.equal(p.inputKey, '');
  p.inputKey = second;
  p.onPageHide();
  assert(!p.inputKey && !p.apiKey && !p.configured);
  const page = boot();
  assert(!page.configured && !page.connectionId && !page.apiKey);
  assert.equal(t.requests.length, 0);
});

scenario('upgrade session to unlocked-device storage, metadata-only startup, read only at send', async (t, p, boot) => {
  await configure(p, fixture, false);
  p.settings();
  p.remember = true;
  await p.saveSettings();
  const id = p.connectionId;
  assert(t.validConnectionId(id));
  assert(!p.apiKey && !p.inputKey && p.configured);
  const attrs = t.asset.records.get(id);
  assert.equal(attrs.get('ACCESSIBILITY'), t.asset.Accessibility.DEVICE_UNLOCKED);
  assert.equal(attrs.get('REQUIRE_PASSWORD_SET'), true);
  assert.equal(attrs.get('SYNC_TYPE'), t.asset.SyncType.NEVER);
  assert.equal(attrs.has('IS_PERSISTENT'), false);
  assert.equal(JSON.parse(t.readFile(t.archive)).connectionId, id);
  const count = t.asset.reads;
  p.aboutToDisappear();
  const fresh = boot();
  await settle();
  assert.equal(t.asset.reads, count);
  assert.equal(t.requests.length, 0);
  assert(fresh.configured && !fresh.inputKey && !fresh.apiKey);
  fresh.draft = '公开的例子';
  await fresh.submit();
  assert.equal(t.asset.reads, count + 1);
  assert.equal(t.requestMatches[0], true);
  assert.equal(t.requests[0].url, base + '/responses');
  assert.equal(t.requests[0].redirects, 0);
  assert.equal(t.requests[0].payload.reasoning.effort, 'high');
  await deliver(t.requests[0], successful('echo ' + fixture));
  assert(!fresh.apiKey && !fresh.inputKey);
  assert(fresh.turns.at(-1).content.includes('已隐藏'));
});

scenario('bind full path and protocol, normalize host and default port, edit model without rotation', async (t,p) => {
  await configure(p, fixture, true, ' HTTPS://Example.TEST:443/v1/ ');
  const id = p.connectionId;
  assert.equal(p.config.base, base);
  for (const url of [other, base+'/other', 'https://example.test:8443/v1', 'https://example.test/V1', base]) {
    p.settings();
    p.inputBase = url;
    if (url === base) p.useResponses = false;
    await p.saveSettings();
    assert(p.formError);
    assert.equal(p.connectionId, id);
    assert.equal(p.config.base,base);
    assert.equal(p.config.responses,true);
  }
  for (const url of ['https://a.test/v1?key=b','https://user@x.test','https://x.test/%2E','https://x.test/a//v1',
    'https://x.test/../v1','http://a.test/v1','https://x.test:65536','https://x.test/./','https://x.test/v1/responses']) {
    assert.equal(t.normalizeBase(url),'');
  }
  p.settings();
  p.inputModel = 'model-other';
  p.useStream = false;
  await p.saveSettings();
  assert.equal(p.config.model, 'model-other');
  assert.equal(p.connectionId, id);
  assert.equal(t.asset.records.size, 1);
  assert.equal(t.requests.length, 0);
});

scenario('tampered destination, protocol and corrupt protected records cannot start HTTP', async (t,p,boot) => {
  await configure(p);
  const original = JSON.parse(t.readFile(t.archive));
  for (const config of [{...original.config,base:other},{...original.config,responses:false}]) {
    writeFileSync(t.archive, JSON.stringify({...original,config}));
    const page = boot();
    page.draft = 'do not transmit';
    await page.submit();
    assert(page.vaultNotice && !page.configured);
  }
  const row = t.asset.records.get(p.connectionId);
  for (const value of ['null','{','{}',JSON.stringify({version:1,destination:base+'/responses',consent:'no',value:fixture})]) {
    row.set('SECRET',new TextEncoder().encode(value));
    p.draft = 'do not send';
    await p.submit();
    assert(!p.configured && !p.writing);
  }
  assert.equal(t.requests.length,0);
  writeFileSync(t.archive, JSON.stringify({...original,connectionId:'another-app'}));
  assert.equal(boot().connectionId,'');
});

scenario('unavailable platform, missing passcode, readback failure never silently fall back to plaintext', async (t,p) => {
  t.asset.available = false;
  await configure(p);
  assert(p.formError && !p.apiKey && !p.configured);
  t.asset.available = true;
  t.asset.passcode = false;
  await configure(p);
  assert.match(p.formError,/锁屏/);
  t.asset.passcode = true;
  for (const fault of ['add','query']) {
    t.asset.fail = fault;
    await configure(p);
    assert(p.formError && !p.inputKey && !p.apiKey && !p.configured);
    assert.equal(t.asset.records.size,0);
    assert(!t.exists(t.archive));
  }
  t.asset.fail = '';
  await configure(p, fixture, false);
  assert(p.configured && !p.connectionId);
});

scenario('locked or missing item blocks send, unlock and explicit retry use one request', async (t,p,boot) => {
  await configure(p);
  t.asset.locked = true;
  p.draft = 'keep draft';
  await p.submit();
  assert.equal(t.requests.length,0);
  assert.equal(p.draft,'keep draft');
  assert(!p.configured && p.vaultNotice.includes('解锁'));
  t.asset.locked = false;
  await p.submit();
  assert.equal(t.requests.length,1);
  await deliver(t.requests[0], successful());
  t.asset.records.clear();
  const next = boot();
  await settle();
  assert(!next.configured && next.vaultNotice.includes('未找到'));
  next.draft = 'private';
  await next.submit();
  assert.equal(t.requests.length,1);
});

scenario('failed rotation or archive pointer commit retains previous working item and exact snapshot', async (t,p,boot) => {
  await configure(p);
  const bytes = t.readFile(t.archive);
  const id = p.connectionId;
  for (const failure of ['add','query','open','write','sync','short','read','rename']) {
    if (['add','query'].includes(failure)) t.asset.fail = failure;
    else t.fail = failure;
    await configure(p,second);
    assert(p.formError);
    assert.equal(p.connectionId,id);
    assert.equal(t.readFile(t.archive),bytes);
    assert.deepEqual([...t.asset.records.keys()],[id]);
    t.fail = t.asset.fail = '';
  }
  const fresh = boot();
  fresh.draft = 'new message';
  await fresh.submit();
  assert.equal(t.requestMatches[0],true);
  await deliver(t.requests[0],successful());
});

scenario('rotation uses an exact alias and does not require the service to accept compound delete filters',async(t,p,boot)=>{
  await configure(p);
  const old=p.connectionId;
  const remove=t.asset.remove.bind(t.asset);
  t.asset.remove=async q=>{
    if(q.size!==1 || !q.has(t.asset.Tag.ALIAS))throw Object.assign(new Error(),{code:401});
    await remove(q);
  };
  await configure(p,second);
  assert.notEqual(p.connectionId,old);
  assert.deepEqual([...t.asset.records.keys()],[p.connectionId]);
  const reopened=boot();await settle();
  assert(reopened.configured && !reopened.orphaned && !reopened.vaultNotice);
});

scenario('cleanup checks the result even after apparent success and clears stale errors on retry',async(t,p)=>{
  await configure(p);
  const remove=t.asset.remove.bind(t.asset);
  t.asset.remove=async ()=>{};
  await configure(p,second);
  await settle();
  assert(p.orphaned);
  const reads=t.asset.reads;
  p.formError='stale';
  await p.cleanupOld();
  assert(!p.formError && p.orphaned && p.vaultNotice.includes('删除未完成'));
  assert(!p.vaultNotice.includes('解锁'));
  t.asset.remove=remove;
  await p.cleanupOld();
  assert(!p.orphaned && !p.vaultNotice && p.configured);
  assert.equal(t.asset.reads,reads);
  assert.deepEqual([...t.asset.records.keys()],[p.connectionId]);
});

scenario('one failed deletion leaves others removable and reports only the numeric service error',async(t,p)=>{
  await configure(p);
  const old=p.connectionId;
  t.asset.fail='remove';
  await configure(p,second);
  await configure(p);
  t.asset.fail='';
  const remove=t.asset.remove.bind(t.asset);
  t.asset.remove=async q=>{
    if(new TextDecoder().decode(q.get(t.asset.Tag.ALIAS))===old)
      throw Object.assign(new Error(second),{code:24000008});
    await remove(q);
  };
  await p.cleanupOld();
  assert(p.orphaned && p.vaultNotice.includes('24000008') && !p.vaultNotice.includes(second));
  assert.deepEqual([...t.asset.records.keys()],[old,p.connectionId]);
  t.asset.remove=remove;
  await p.cleanupOld();
  assert.deepEqual([...t.asset.records.keys()],[p.connectionId]);
});

scenario('metadata pagination keeps the active connection beyond row 100 and excludes other markers',async(t,p)=>{
  await configure(p);
  const {records,Tag}=t.asset;
  const row=records.get(p.connectionId);
  records.clear();
  for(let i=0;i<101;i++){
    const alias='inkchat.v1.00000000-0000-0000-0000-'+String(i).padStart(12,'0');
    const copy=new Map(row).set(Tag.ALIAS,new TextEncoder().encode(alias));
    if(i===0)copy.set(Tag.DATA_LABEL_CRITICAL_1,new TextEncoder().encode('unrelated'));
    records.set(alias,copy);
  }
  const other=[...records.keys()][0];
  records.set(p.connectionId,row);
  await p.checkVault();
  assert(p.orphaned && p.configured);
  await p.vault.remove(other);
  await p.cleanupOld();
  assert.deepEqual([...records.keys()],[other,p.connectionId]);
  assert(!p.orphaned && p.configured);
});

scenario('failed cleanup leaves inactive orphan, cold start makes it discoverable, explicit cleanup keeps live id', async (t,p,boot) => {
  await configure(p);
  const old = p.connectionId;
  t.asset.fail = 'remove';
  await configure(p,second);
  assert(p.orphaned && p.vaultNotice && p.connectionId !== old);
  assert.equal(t.asset.records.size,2);
  const current = boot();
  await settle();
  assert(current.orphaned && current.configured);
  current.draft = 'verify active alias';
  await current.submit();
  assert.equal(t.requestMatches[0],false);
  await deliver(t.requests[0],successful());
  t.asset.fail = '';
  await current.cleanupOld();
  assert.deepEqual([...t.asset.records.keys()],[current.connectionId]);
  assert(!current.orphaned);
  t.asset.fail = 'remove';
  await current.clearCredential();
  assert(!current.connectionId && !current.configured && current.orphaned);
  const revoked = boot();
  await settle();
  assert(!revoked.configured && revoked.orphaned);
  t.asset.fail = '';
  await revoked.cleanupOld();
  assert.equal(t.asset.records.size,0);
});

scenario('clear still deletes the actual secure item when writing the archive fails', async (t,p,boot) => {
  await configure(p);
  t.fail = 'rename';
  await p.clearCredential();
  assert(p.diskWarning && !p.connectionId && !p.apiKey);
  assert.equal(t.asset.records.size,0);
  t.fail = '';
  const next = boot();
  await settle();
  assert(!next.configured);
  next.draft = 'unsent';
  await next.submit();
  assert.equal(t.requests.length,0);
});

scenario('turn off secure storage, then clear session without deleting history', async (t,p,boot) => {
  await configure(p);
  p.draft = 'preserve';
  await p.submit();
  await deliver(t.requests[0],successful());
  p.settings();
  p.remember = false;
  await p.saveSettings();
  assert(!p.connectionId && p.apiKey && p.configured);
  assert.equal(t.asset.records.size,0);
  assert(!boot().configured);
  p.confirmClear();
  t.dialogs.at(-1).primaryButton.action();
  assert(p.configured);
  p.confirmClear();
  t.dialogs.at(-1).secondaryButton.action();
  await settle();
  assert(!p.apiKey && !p.inputKey && !p.configured);
  assert.equal(boot().history.length,1);
});

scenario('same-site account rotation cannot resume another account after reboot, explicit memory consent survives', async (t,p,boot) => {
  await configure(p);
  await p.toggleMemory(true,true);
  p.draft = '记住我喜欢简洁的回答';
  await p.submit();
  p.draft = '上一账号的对话';
  await p.submit();
  await deliver(t.requests.at(-1),successful());
  assert.equal(p.scope.notes.length,1);
  const previous = p.connectionId;
  await configure(p,second);
  assert(!t.asset.records.has(previous) && !p.turns.length && p.paused);
  const fresh = boot();
  assert(!fresh.turns.length && fresh.history.length === 1);
  fresh.draft = '你好';
  await fresh.submit();
  const {header}=splitTime(t.requests.at(-1).payload.input[0].content);
  assert.doesNotMatch(header,/其他聊天|上次回复|两次用户发言/);
  assert.deepEqual(t.requests.at(-1).payload.input,[{role:'user',content:header+'你好'}]);
  await deliver(t.requests.at(-1),successful());
  t.asset.fail = 'update';
  await fresh.toggleMemory(true,true);
  assert(fresh.memoryError && fresh.paused);
  t.asset.fail = '';
  await fresh.toggleMemory(true,true);
  const same = boot();
  same.newChat();
  same.draft = '你好';
  await same.submit();
  assert(t.requests.at(-1).payload.input[0].content.includes('简洁'));
  await deliver(t.requests.at(-1),successful());
});

scenario('hidden UI or changing draft while obtaining an item aborts the send and never restores removed inputs', async (t,p) => {
  await configure(p);
  let release;
  t.asset.wait = new Promise(r=>release=r);
  p.draft = 'keep private';
  const first = p.submit();
  await p.submit();
  assert(p.vaultBusy);
  p.onPageHide();
  release();
  await first;
  assert(!p.apiKey && !p.inputKey && !p.vaultBusy);
  assert.equal(t.requests.length,0);
  p.onPageShow();
  t.asset.wait = new Promise(r=>release=r);
  const changed = p.submit();
  p.draft = 'edited';
  release();
  await changed;
  assert.equal(t.requests.length,0);
  t.asset.wait = new Promise(r=>release=r);
  const save = configure(p,second);
  await settle();
  p.onPageHide();
  release();
  await save;
  assert.deepEqual([...t.asset.records.keys()],[p.connectionId]);
  assert(!p.apiKey && !p.inputKey);
});

scenario('saved credential cannot be added as a short manual note or exported as model or URL', async (t,p) => {
  const short = 'mock-Z9';
  await configure(p,short);
  await p.toggleMemory(true,true);
  assert(await p.writeManual('我喜欢 ' + short,''));
  assert(!t.readFile().includes(short));
  p.draft = '记住我喜欢 ' + short;
  await p.submit();
  assert.equal(t.requests.length,0);
  assert.equal(p.scope.notes.length,0);
  p.settings();
  p.inputModel = 'model-' + short;
  await p.saveSettings();
  assert(p.formError && !t.readFile(t.archive).includes(short));
  await configure(p,second,true,other+'/'+short);
  assert(p.formError && !t.readFile(t.archive).includes(short));
});

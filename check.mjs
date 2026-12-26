// Local smoke test only: Node 24+. No network, SDK, credentials or compilation.
import { strict as assert } from 'node:assert';
import { readFileSync, existsSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const exists = path => existsSync(new URL(path, import.meta.url));
const json = path => JSON.parse(read(path));
const main = 'entry/src/main/';
const app = json('AppScope/app.json5').app;
const mod = json(main + 'module.json5').module;
const profile = json('build-profile.json5');
assert.equal(profile.modules[0].name, mod.name);
assert.equal(mod.mainElement, mod.abilities[0].name);
assert.deepEqual(mod.requestPermissions.map(p=>p.name).sort(), ['ohos.permission.INTERNET','ohos.permission.VIBRATE']);
assert.equal(app.versionName,'3.2.0');
assert.equal(app.versionCode,3020000);
for (const p of ['oh-package.json5','entry/oh-package.json5']) assert.equal(json(p).version,app.versionName);
assert(exists(main+'resources/rawfile/mozi.bin'));
assert(exists(main + mod.abilities[0].srcEntry));
assert(exists('hvigorfile.ts') && exists('entry/hvigorfile.ts'));
for (const path of ['entry/build-profile.json5', 'hvigor/hvigor-config.json5', 'oh-package.json5', 'entry/oh-package.json5']) json(path);
const resources = new Set();
for (const [type, path] of [['string','AppScope/resources/base/element/string.json'], ['color',main + 'resources/base/element/color.json']]) {
  for (const item of json(path)[type]) resources.add(`${type}:${item.name}`);
}
for (const path of [app.icon, app.label, mod.abilities[0].icon, mod.abilities[0].label, mod.abilities[0].startWindowIcon, mod.abilities[0].startWindowBackground]) {
  if (path.startsWith('$media:')) assert(exists(`AppScope/resources/base/media/${path.slice(7)}.svg`));
  else assert(resources.has(path.slice(1)));
}
for (const page of json(main + 'resources/base/profile/' + mod.pages.slice(9) + '.json').src) {
  const source = read(main + 'ets/' + page + '.ets');
  for (const [, name] of source.matchAll(/\$r\('app\.media\.(\w+)'\)/g)) {
    assert(exists(main + 'resources/base/media/' + name + '.svg'));
  }
}
console.log('PASS: 10 JSON/JSON5 files, entry point, page and static resource references');
const js = stripTypeScriptTypes(read(main + 'ets/core/WebSearch.ets') + '\n' +
  read(main + 'ets/core/MemoryProposals.ets') + '\n' +
  read(main + 'ets/core/Chat.ets').replace(/^import .*$/gm, ''));
const { Settings, Turn, endpoint, normalizeBase, bodyFor, ReplyReader, statusHint } =
  await import(`data:text/javascript;base64,${Buffer.from(js).toString('base64')}`);
for (const input of ['http://localhost/v1','https://bad.test?a=1','https://example.org/v1/responses','https://name@bad.test','https://example.org/v1/chat/completions','https://example.org/../v1','https://example.org/v1/v1']) assert.equal(normalizeBase(input), '');
const base = normalizeBase(' https://example.org:8443/api/v1/ ');
assert.equal(base, 'https://example.org:8443/api/v1');
const turns = Array.from({length: 45}, (_, i) => {
  const turn = new Turn(i%2 ? 'assistant':'user', `q${i}`);
  if (i%2) turn.successful = i !== 43;
  return turn;
});
turns.splice(-1, 0, new Turn('user', 'failed'), new Turn('user', 'legacy'), new Turn('assistant', 'unverified'));
for (const useResponses of [true, false]) {
  const settings = new Settings(base, 'a/b', useResponses, true);
  assert.equal(endpoint(settings), base + (useResponses ? '/responses' : '/chat/completions'));
  const body = JSON.parse(bodyFor(settings, turns));
  const input = useResponses ? body.input : body.messages;
  assert.equal(input.length, 41);
  assert.equal(input[0].content, 'q2');
  assert.equal(input[39].content, 'q41');
  assert.equal(input[40].content, 'q44');
  assert(!JSON.stringify(input).includes('successful'));
  assert.equal(body.model, 'a/b');
  assert(!('reasoning' in body) && !('reasoning_effort' in body));
  for (const stream of [true, false]) {
    const high = JSON.parse(bodyFor(new Settings(base, 'gpt-6.3-astra', useResponses, stream), turns));
    const option = useResponses ? { reasoning: { effort: 'high' } } : { reasoning_effort: 'high' };
    assert.deepEqual(high, { ...body, model: 'gpt-6.3-astra', stream, ...option });
  }
  if (useResponses) assert.equal(body.store, false);
}
const chat = '{"choices":[{"message":{"content":"你好"}}]}';
const responses = '{"output":[{"type":"message","content":[{"type":"output_text","text":"你好"}]}]}';
const sseChat = ': keepalive\r\n\r\ndata: {"choices":[{"delta":{"content":"你"}}]}\r\n\r\ndata: {"choices":[{"delta":{"content":"好"}}]}\r\n\r\ndata: [DONE]';
const sseResp = 'event: response.output_text.delta\ndata: {"type":"response.output_text.delta","delta":"你好"}\n\ndata: {"type":"response.completed","response":' + responses + '}\n\n';
for (const wire of [chat, responses, sseChat, sseResp]) {
  const reader = new ReplyReader();
  for (const char of wire) reader.append(char);
  reader.finish();
  assert.equal(reader.issue, '');
  assert.equal(reader.text, '你好');
}
for (const wire of ['','<html>', '{"error":{"message":"sensitive"}}', 'data: {"type":"response.output_text.delta","delta":"a"}\n\n']) {
  const reader = new ReplyReader();
  reader.append(wire);
  reader.finish();
  assert(reader.issue && !reader.issue.includes('sensitive'));
}
assert.equal(statusHint(200), '');
for (const status of [301,401,403,404,429,500]) assert(statusHint(status));
console.log('PASS: URL validation, both request formats, context cap, JSON, fragmented SSE, error and truncation paths');
const core = name => stripTypeScriptTypes(read(main + 'ets/core/' + name + '.ets').replace(/^import .*$/gm, ''));
const moduleSource = [js, core('CredentialStore'), core('Snapshot'), core('Archive'), core('Transport'), `
let saved = '';
const fs = { OpenMode: {}, openSync: () => ({fd: 1}), writeSync: (_, data) => { saved = data; },
  fsyncSync() {}, closeSync() {}, renameSync() {}, accessSync: () => true, readTextSync: () => saved };
export const deviceInfo = {sdkApiVersion: 26};
export const events = {};
const http = { RequestMethod: {POST:'POST'}, createHttp: () => ({
  on(name, fn) { events[name] = fn; }, destroy() { events.closed = true; },
  requestInStream(url, options) { events.redirects = options.maxRedirects; return Promise.resolve(200); }
}) };
const util = {TextDecoder:{create: () => ({decodeToString: (bytes) => new TextDecoder().decode(bytes)})}};
`].join('\n');
const mock = await import(`data:text/javascript;base64,${Buffer.from(moduleSource).toString('base64')}`);
const config = new Settings(base, 'demo', true, false);
const thread = new mock.Thread();
thread.base = base;
thread.turns = turns;
config.apiKey = thread.apiKey = turns[0].apiKey = 'fixture-only';
mock.saveArchive('sandbox', config, [thread]);
const restored = mock.loadArchive('sandbox');
assert(!JSON.stringify(restored).includes('fixture-only'));
assert.deepEqual(restored.config, {base, model:'demo', responses:true, stream:false});
assert.equal(bodyFor(config, restored.threads[0].turns), bodyFor(config, turns));
mock.saveArchive('sandbox', config, []);
assert.equal(mock.loadArchive('sandbox').threads.length, 0);
const results = [];
const task = new mock.Transport(() => assert.fail(), (text, error) => results.push([text, error]));
task.start(config, 'fixture-only', turns);
assert.equal(mock.events.redirects, 0);
mock.events.dataReceive(new TextEncoder().encode(sseChat).buffer);
task.stop();
mock.events.dataEnd();
await Promise.resolve();
assert(mock.events.closed);
assert.deepEqual(results, [['你好', '已停止生成。']]);
console.log('PASS: simulated archive restore/delete, credential exclusion, redirect option, stop and late callback');

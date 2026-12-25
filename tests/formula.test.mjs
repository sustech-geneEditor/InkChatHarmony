import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { runInNewContext } from 'node:vm';
import { runtime, successful } from './harness.mjs';

const x = runtime();
after(() => x.cleanup());
const root = '../entry/src/main/resources/rawfile/math/';
const katex = createRequire(import.meta.url)(root + 'katex.min.js');
const read = file => readFileSync(new URL(root + file, import.meta.url), 'utf8');
const parts = text => x.formulaPieces(text);
const equations = text => parts(text).filter(p => ['inline','display'].includes(p.kind));
const block = '\\[\n\\frac{1}{2}\n- \\sqrt{3}\n\\]';
const mixed = '中文 **斜率** \\(x^2\\) 和 $E=mc^2$。\n' + block + '\n$$\\sum_{k=1}^{n}k$$';

test('SSE and JSON preserve backslashes and a leading minus in display math', () => {
  for (const body of [successful(mixed),JSON.stringify({status:'completed',output_text:mixed}),
    JSON.stringify({choices:[{message:{content:mixed},finish_reason:'stop'}]})]) {
    const reader = new x.ReplyReader();
    for (const ch of body) reader.append(ch);
    reader.finish();
    assert.equal(reader.text,mixed);
    const parsed=equations(reader.text);
    assert.deepEqual(parsed.map(m=>m.kind),['inline','inline','display','display']);
    assert.equal(parsed[2].raw,block);
    assert.ok(parsed[2].text.includes('\n- \\sqrt'));
    for (const p of parsed) assert.match(katex.renderToString(p.text,{displayMode:p.kind==='display'}),/class="katex"/);
  }
});
test('common matrices, integrals, aligned equations and Chinese text typeset offline',()=>{
  const text='\\begin{pmatrix}a&b\\\\c&d\\end{pmatrix} \\[\\int_0^1 x^2\\,dx=\\frac13\\] '+
    '\\begin{align*}x&=1\\\\y&=2\\end{align*} $\\text{面积}=\\pi r^2$';
  const parsed=equations(text);
  assert.equal(parsed.length,4);
  for(const p of parsed) assert.ok(katex.renderToString(p.text,{strict:'ignore',displayMode:p.kind==='display'}));
});
test('code, escaped delimiters, prices and incomplete streams keep literal text',()=>{
  const literal='\x60$x$\x60\n\x60\x60\x60tex\n\\[1+2\\]\n\x60\x60\x60\n~~~js\nconst f="$a$";\n~~~';
  for(const text of [literal,'预算 $5 到 $10，成本 $7.50。','\\$20 与 \\$30','\\\\(a\\\\)','普通回答 **重点**','暂未结束 $a+']) {
    assert.equal(x.hasFormula(text),false,text);
  }
  assert.equal(equations(literal+' 但 $a$ 在正文').length,1);
  assert.equal(parts(block.slice(0,-2))[0].kind,'raw');
  assert.equal(parts(block)[0].kind,'display');
  assert.equal(equations('价格 $15，公式 $x^2$')[0].text,'x^2');
});
test('single-variable math works standalone and between Chinese characters, but stays literal inside code',()=>{
  for (const text of ['$x$', '令$x$为未知数。']) {
    assert.equal(x.hasFormula(text), true);
    assert.deepEqual(equations(text).map(p=>[p.kind,p.text]), [['inline','x']]);
    assert.match(katex.renderToString('x',{output:'html'}),/mathnormal[^>]*>x</);
  }
  assert.equal(x.hasFormula('\x60$x$\x60'),false);
  assert.deepEqual(parts('$x$ 与 \x60$x$\x60').map(p=>p.kind),['inline','text','code']);
});
test('citation offsets are applied before formatting and survive emoji',()=>{
  const s='📚 **结论** $x_1$[1] 以及 '+block;
  const info=new x.SearchInfo();
  info.sources=[{url:'https://example.test/',cited:true}];
  const start=s.indexOf('[1]');
  info.citations=[{start,end:start+3,source:0}];
  const p=x.formulaPieces(s,info);
  assert.equal(p.filter(v=>v.kind==='cite').length,1);
  assert.equal(p.find(v=>v.kind==='cite').source,0);
  assert.equal(p.find(v=>v.kind==='display').raw,block);
  assert.equal(p.find(v=>v.kind==='inline').text,'x_1');
  assert.equal(x.formulaScript(s,info).includes('example.test'),false);
});
test('local script receives only inert data, no model HTML and no external fonts',()=>{
  const payload='</script><img src=x onerror=alert(1)>"); globalThis.injected=true; // \u2028 $x$';
  const script=x.formulaScript(payload);
  const sandbox={window:{inkRender:data=>data}};
  const parsed=runInNewContext(script,sandbox);
  assert.equal(sandbox.injected,undefined);
  assert.ok(parsed[0].text.startsWith('</script>'));
  assert.ok(!script.includes('</script>'));
  const renderer=read('reply.js');
  assert.doesNotMatch(renderer,/\.innerHTML|document\.write|eval\(/);
  assert.match(renderer,/trust:\s*false/);
  assert.match(read('index.html'),/connect-src 'none'/);
  assert.doesNotMatch(read('katex.min.css'),/url\((?!data:)/);
  assert.equal(read('katex.min.css').match(/data:font\/woff2/g).length,20);
});
test('renderer retains bad TeX and code, reuses finished equations during streaming and restricts citations',()=>{
  class Node {
    constructor(tag){this.tag=tag;this.childNodes=[];this.attrs={};this.classList={contains:k=>this.className?.split(' ').includes(k)}}
    setAttribute(k,v){this.attrs[k]=v}
    getAttribute(k){return this.attrs[k]}
    append(n){this.childNodes.push(n)}
    replaceChildren(f){this.childNodes=f.childNodes}
  }
  const box=new Node('main');
  const env={document:{getElementById:()=>box,querySelector:()=>({sheet:{}}),createElement:t=>new Node(t),
    createDocumentFragment:()=>new Node('fragment')},window:{katex:{render(tex,node,opts){
      assert.equal(opts.trust,false);
      node.html=katex.renderToString(tex,opts);
    }}}};
  runInNewContext(read('reply.js'),env);
  const answer='**公式** '+block+' $\\notARealCommand{a}$ \x60$code$\x60';
  assert.equal(runInNewContext(x.formulaScript(answer),env),1);
  const equation=box.childNodes.find(n=>n.html);
  assert.match(equation.html,/mfrac/);
  assert.match(equation.html,/sqrt/);
  assert.equal(box.childNodes.find(n=>n.className==='raw').textContent,'$\\notARealCommand{a}$');
  assert.equal(box.childNodes.find(n=>n.tag==='code').textContent,'$code$');
  runInNewContext(x.formulaScript(answer+' 更多'),env);
  assert.equal(box.childNodes.find(n=>n.html),equation);
  assert.equal(box.childNodes.some(n=>n.tag==='a'),false);
  assert.equal(x.hasFormula('a'.repeat(96001)+'$x$'),false);
});

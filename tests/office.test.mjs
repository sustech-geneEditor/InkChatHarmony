import test from 'node:test';
import assert from 'node:assert/strict';
import {deflateRawSync,crc32} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {setup, file, lastText} from './file-fixtures.mjs';

// Small in-memory Office packages with real ZIP central directories and checksums.
function zip(parts,compressed=true) {
  const files=[], directory=[]; let offset=0;
  for(const [path,xml] of Object.entries({'[Content_Types].xml':'<Types/>',...parts})){
    const bytes=Buffer.from(xml), data=compressed?deflateRawSync(bytes):bytes, name=Buffer.from(path);
    const head=Buffer.alloc(30), index=Buffer.alloc(46);
    head.writeUInt32LE(0x04034b50);head.writeUInt16LE(20,4);head.writeUInt16LE(compressed?8:0,8);
    head.writeUInt32LE(crc32(bytes),14);head.writeUInt32LE(data.length,18);head.writeUInt32LE(bytes.length,22);
    head.writeUInt16LE(name.length,26);
    index.writeUInt32LE(0x02014b50);head.copy(index,6,4);index.writeUInt32LE(offset,42);
    files.push(head,name,data);directory.push(index,name);offset+=head.length+name.length+data.length;
  }
  const dir=Buffer.concat(directory);const end=Buffer.alloc(22);end.writeUInt32LE(0x06054b50);
  end.writeUInt16LE(files.length/3,8);end.writeUInt16LE(files.length/3,10);end.writeUInt32LE(dir.length,12);
  end.writeUInt32LE(offset,16);return new Uint8Array(Buffer.concat([...files,dir,end]));
}
const rel=(...paths)=>'<Relationships>'+paths.map((s,i)=>'<Relationship Id="k'+i+'" Target="'+s+'"/>').join('')+'</Relationships>';
const slide=v=>'<p:sld><a:p><a:r><a:t>'+v+'</a:t></a:r></a:p></p:sld>';
const top='<w:document><w:body><w:p><w:pStyle w:val="Heading2"/><w:r><w:t>芯片 &amp; 频率</w:t></w:r></w:p>';
const bottom='<w:tbl><w:tr><w:tc><w:p><w:t>主频</w:t></w:p></w:tc><w:tc><w:p><w:t>112MHz</w:t></w:p></w:tc></w:tr></w:tbl></w:body></w:document>';
for(const compressed of [false,true])test('docx heading, entities, table, paragraph tool and citation '+compressed,async t=>{
  const {p,add,send,call,reply}=await setup(t);
  await add('实验.docx',zip({'word/document.xml':top+bottom},compressed));
  const req=await send('读文档');assert.match(lastText(req)[0].text,/## 芯片 & 频率/);
  assert(req.payload.tools.some(x=>x.name==='read_document'));assert(!req.payload.tools.some(x=>x.name==='view_pdf_page'));
  const out=await call('read_document',{id:'A1',start:2,end:2});assert.match(out.payload.input.at(-1).output,/主频 \| 112MHz/);
  await reply('对照 [F2]');assert.match(p.turns[1].fileCitations[0].label,/表 1/);
  const next=await send('实验.docx 的表格呢？');
  assert.doesNotMatch(JSON.stringify(next.payload),/112MHz|芯片 & 频率/);
  const again=await call('read_document',{id:'A1',start:2,end:2});
  assert.match(again.payload.input.at(-1).output,/112MHz/);
});
test('pptx follows relationships instead of filenames and includes notes',async t=>{
  const {add,send,call,reply}=await setup(t);
  const data=zip({
    'ppt/presentation.xml':'<p:presentation><p:sldIdLst><p:sldId id="88" r:id="k1"/><p:sldId r:id="k0"/></p:sldIdLst></p:presentation>',
    'ppt/_rels/presentation.xml.rels':rel('slides/slide1.xml','slides/slide2.xml'),
    'ppt/slides/slide1.xml':slide('second'),'ppt/slides/slide2.xml':slide('first'),
    'ppt/slides/_rels/slide2.xml.rels':rel('../notesSlides/notesSlide5.xml'),
    'ppt/notesSlides/notesSlide5.xml':slide('speaker')
  });
  await add('演示.pptx',data);await send('讲讲这个 PPT');
  const req=await call('read_slides',{id:'A1',start:1,end:1});
  const out=req.payload.input.at(-1).output;assert.match(out,/first.+演讲备注.+speaker/);assert(!out.includes('second'));
  await reply('已核实 [F2]');
  const next=await send('演示.pptx 的第1张幻灯片');assert.doesNotMatch(JSON.stringify(next.payload),/speaker/);
  assert.match((await call('read_slides',{id:'A1',start:1,end:1})).payload.input.at(-1).output,/speaker/);
});
const tableData=()=>zip({
  'xl/workbook.xml':'<workbook><sheets><sheet name="数据" r:id="k0"/><sheet name="另表" r:id="k1"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels':rel('/xl/worksheets/input.xml','worksheets/sheet2.xml'),
  'xl/sharedStrings.xml':'<sst><si><r><t>表</t></r><r><t>头</t></r></si></sst>',
  'xl/worksheets/input.xml':'<worksheet><row r="1"><c r="B1" t="s"><v>0</v></c></row>'+
    Array.from({length:1001},(_,i)=>'<row r="'+(i+2)+'"><c r="B'+(i+2)+'"><v>'+(i===1000?10000:1)+'</v></c></row>').join('')+'</worksheet>',
  'xl/worksheets/sheet2.xml':'<worksheet><row r="3"><c r="A3"><f>6+3</f><v>9</v></c><c r="D3"><f>SUM(A3)</f></c></row></worksheet>'
});
for(const [operation,result] of [['sum',11000],['count',1001],['min',1],['max',10000],['average',11000/1001]])test('xlsx full range '+operation,async t=>{
  const {add,send,call,reply,p}=await setup(t);
  await add('试验.xlsx',tableData());const req=await send('对比');
  assert.match(lastText(req)[0].text,/表头/);assert.match(lastText(req)[0].text,/另表/);
  const next=await call('calculate_table',{id:'A1',sheet:'数据',range:'B2:B1002',operation});
  assert(next.payload.input.at(-1).output.includes(operation+'='+result));
  await reply('统计结果 [F2]');assert.equal(p.turns[1].fileCitations[0].label,'数据 · B2:B1002');
  const nextTurn=await send('试验.xlsx 的工作表呢？');assert.doesNotMatch(JSON.stringify(nextTurn.payload),/表头|另表|10000/);
  assert.match((await call('list_sheets',{id:'A1'})).payload.input.at(-1).output,/另表/);
  const calc=await call('calculate_table',{id:'A1',sheet:'数据',range:'B2:B1002',operation},'again');
  assert(calc.payload.input.at(-1).output.includes(operation+'='+result));
});
test('cached formula disclosed, missing results never silently treated as zero',async t=>{
  const {add,send,call}=await setup(t);await add('统计.xlsx',tableData());await send('统计结果');
  const arg={id:'A1',sheet:'另表',range:'A3:D3'};const a=await call('read_cells',arg);
  assert.match(a.payload.input.at(-1).output,/A3=9.+6\+3/);assert.match(a.payload.input.at(-1).output,/缓存/);
  const b=await call('calculate_table',{...arg,operation:'sum'},'b');assert.match(b.payload.input.at(-1).output,/无法可靠/);
});
for(const [name,text] of [['a.csv','a,b\n"hello,\n""world""",42\n'],['b.tsv','a\tb\n"hi\nworld"\t42']])
  test(name+' preserves multiline strings as one row',async t=>{
    const {add,send}=await setup(t);const d=await add(name,text);assert.equal(d.meta.lines,2);
    const r=await send('求和 B2:B2');assert.match(lastText(r)[0].text,/sum=42/);
  });
for(const [name,data] of [
  ['traversal',zip({'../word/document.xml':top+bottom})],
  ['truncated',tableData().slice(0,-8)],['DTD',zip({'word/document.xml':'<!DOCTYPE data>'+top+bottom})],
  ['macro',zip({'word/vbaProject.bin':'x','word/document.xml':top+bottom})],
  ['bad XML',zip({'word/document.xml':'<a><p><t>missing</p></a>'})],
  ['corrupt checksum',(()=>{const b=zip({'word/document.xml':top+bottom},false);b[b.indexOf(38)]=40;return b})()]
])test('reject '+name+' with no storage or network',async t=>{
  const {add,x,p}=await setup(t);await assert.rejects(add('bad.docx',data));assert.equal(p.fileCards.length,0);assert.equal(x.requests.length,0);
});
test('notebook reads existing text only and omits encoded output images',async t=>{
  const {add,send}=await setup(t);await add('model.ipynb',JSON.stringify({cells:[{cell_type:'code',source:['print(123)'],
    outputs:[{data:{'text/plain':['output123'],'image/png':'shouldNotLeak'}}]}]}));const req=await send('输出是什么');
  const data=lastText(req)[0].text;assert.match(data,/print\(123\)/);assert.match(data,/output123/);assert(!data.includes('shouldNotLeak'));
});
if (process.env.INKCHAT_OFFICE_FIXTURES) test('python-docx, python-pptx and openpyxl packages', async t=>{
  const {add,send,call}=await setup(t);
  for(const [name,first] of [['Report.docx','# 实验报告'],['Talk.pptx','演示第3项'],['Lab.xlsx','测量值']]){
    const f=await add(name,new Uint8Array(readFileSync(join(process.env.INKCHAT_OFFICE_FIXTURES,name))));
    assert(f.pages[0].text.includes(first));
  }
  await send('比较所有附件');
  const r=await call('calculate_table',{id:'A3',sheet:'实验结果',range:'B2:B1002',operation:'sum'});
  assert.match(r.payload.input.at(-1).output,/sum=11000/);
});
test('numeric handles inspect the Office package, never waive XML checks or treat arbitrary ZIPs as Office',async t=>{
  const {x,seed,p}=await setup(t);Object.assign(x.media,{noStat:true,noName:true,readCap:3});
  x.media.docs=[seed('101',zip({'word/document.xml':top+bottom})),seed('102',tableData()),
    seed('103',zip({'misc.xml':'<other/>'})),seed('104',zip({'word/document.xml':'<!DOCTYPE xx><xx/>'}))];
  await p.selectFiles('document');
  assert.deepEqual(p.fileCards.slice(0,2).map(c=>c.meta.kind),['word','sheet']);
  assert.deepEqual(p.fileCards.map(c=>c.status),['ready','ready','failed','failed']);assert.equal(x.requests.length,0);
});

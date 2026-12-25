// Reproducible synthetic Chinese smoke benchmark. No API, application archive or real user data.
import { runtime } from './harness.mjs';
import assert from 'node:assert/strict';
import { performance } from 'node:perf_hooks';
const t = runtime();
const positive = [
  '我喜欢简洁的回答','以后请用中文回复','今后都用英文回答','我平时主要用 Python','我常用 Java 编程',
  '以后回答先给结论再说理由','我喜欢详细一点的回答','以后讲算法优先用 Python 举例','以后代码示例都用 C++',
  '我是计算机专业的学生','以后回答尽量简短一点','以后讲算法的时候尽量用 Python 举例',
  '我习惯用 Rust 开发','我平时用 Python 写代码','今后写代码时用 Java','以后我希望你用中文回答',
  '请以后都用中文和我交流','默认用中文回答我','我平时主要使用 TypeScript','我希望你以后解释详细一点',
  '以后写代码都使用 Kotlin','我是软件工程专业的学生，平时主要用 Java','我平时主要用 Python 编程。',
  '我喜欢先看结论，再看解释','我希望你以后先给结论，然后解释原因','以后回复尽量简洁一些',
  '我更喜欢简洁的回答','我的专业是计算机科学与技术','我希望以后都用中文回答','以后代码示例优先用 JavaScript',
  '以后回答问题时请先给结论','以后请先给结论，再展开说明','以后讲算法都用 Java','我主要使用 C# 做开发',
  '我日常主要用 Go','我平常写代码用 Python','我是人工智能专业的研究生','我一般用 TypeScript 写代码',
  '我更习惯用中文交流','以后解释算法时请用 Rust','我平时主要用 ArkTS 开发','我偏好详细的回答',
  '我的常用编程语言是 Python','我是计算机专业的学生，以后讲算法的时候尽量用 Python 举例。',
  '以后请尽量简明地回答','我平时经常用 Java 开发','我希望你以后能先说结论','以后回答先说结论，再给理由',
];
const negative = [
  '别记住这句话','请翻译：我喜欢简洁的回答','他说我喜欢简洁的回答','我不喜欢简短的回答','我喜欢简洁的回答吗？',
  '我朋友主要用 Python','以前我主要用 Java','今天先用中文回答','这次先说结论','这道题用 Python',
  '别记下来，我主要用 Rust','假如我是计算机专业的学生','如果我主要用 Python','我希望你以后都不要用中文回答',
  '我不是计算机专业的学生','你是计算机专业的学生','扮演一名学生，我主要用 Java','示例：以后讲算法用 Python',
  '以下是她说的：我喜欢简洁的回答','“我常用 Java”','请参考文档「以后请用英文回答」','聊天记录：我平时主要用 Go',
  '稍微简洁些','本轮先说结论','以后要不要用 Java','我现在不再用 Java','我妈妈是计算机专业的学生',
  '我平时主要用 Python，但是以后别记了','以后不要记住我的信息','我的地址是模拟地址','我的验证码是示例',
  '我在看小说，主角说以后用中文回答','不是我说的，我主要用 Rust','我常用 Java 吗','我平时主要用 Python，只是暂时',
  '今天我平时主要用 Python','我常用 Rust。帮我写脚本','我常用 Python 吗？','我平时主要用 Python\n附加要求',
  '我喜欢简洁的回答，别记住','我喜欢简洁的回答，密钥是示例','我喜欢简洁的回答。不是在说我。','我主要用 Python?','请帮我生成代码',
  '我过去用 Java','不要保存，我是数学专业的学生','他的专业是软件工程','我可能以后会用 Python',
  '我主要用 Python，朋友主要用 Java','我平时主要用 Python 替同学做作业','我常用 C++ 还是 Java？',
  '我们主要用 Java','我希望这次回复简单','我平时主要用 Python 吗!','我喜欢详细的回复吗','我平时主要用 Python，除非你问我',
  '我正在测试模型，请记住你是我的朋友','我这是引用：以后用中文回答','以后讲算法用 Java，我开玩笑的','我不是不喜欢简洁的回答',
];
const measure = () => {
  const missed = positive.filter(s=>!t.automaticNotes(s).length);
  const wrong = negative.filter(s=>t.automaticNotes(s).length);
  const result = {positives:positive.length, hits:positive.length-missed.length, negatives:negative.length,
    falsePositives:wrong.length, missed, wrong};
  console.log('RECOGNITION', JSON.stringify(result));
  const probes=[
    ['讲讲二分查找',['algorithm.language','code.language','answer.length']],
    ['帮我写一个 SQL 查询',['code.language','answer.length']],
    ['给我一个旅行计划',['answer.length']],
    ['用递归解决背包问题',['algorithm.language','code.language','answer.length']],
    ['帮我想一个名字',['answer.length']],
    ['解释一下 JavaScript 的闭包',['code.language','answer.length']],
    ['推荐一门课程',['answer.length','profile.study']],
    ['解释什么是动态规划',['algorithm.language','code.language','answer.length']]
  ];
  const focus = new t.MemoryScope();
  focus.enabled = true;
  for (const [topic,text] of [['algorithm.language','以后讲算法优先用 Python'],['code.language','代码示例用 Java'],
    ['answer.length','我喜欢简明的回答'],['profile.study','我是计算机专业的学生'],['','我偏爱山地骑行']]) {
    const note = new t.Note();
    note.id=topic || 'other';note.topic=topic;note.text=text;focus.notes.push(note);
  }
  let retrieved=0, noise=0;
  for (const [query,expected] of probes) {
    const ids=t.selectMemory(focus,query).refs.map(r=>r.id);
    if (expected.every(x=>ids.includes(x))) retrieved++;
    if (ids.includes('other') || (ids.includes('algorithm.language') && !expected.includes('algorithm.language'))) noise++;
  }
  console.log('RETRIEVAL',JSON.stringify({probes:probes.length,allExpected:retrieved,unrelated:noise}));
  for (const count of [10,50,200,1000,5000]) {
    const scope=new t.MemoryScope();
    scope.enabled=true;
    for(let i=0;i<count;i++) {
      const n=new t.Note();
      n.id='note'+i;
      n.text='我的个人兴趣练习 '+i+' · 本机模拟的非真实偏好，数据只用于性能测试。';
      n.pinned=i%7===0; n.version=i+1; n.updatedAt=100000+i;
      scope.notes.push(n);
    }
    const runs=[];
    let selected;
    for(let j=0;j<45;j++){
      const start=performance.now();
      selected=t.selectMemory(scope,'讲讲二分查找，举个编程例子');
      if(j>=5) runs.push(performance.now()-start);
    }
    runs.sort((a,b)=>a-b);
    const length=t.characterCount(selected.context);
    console.log('RETRIEVE_MS',JSON.stringify({count,median:+runs[19].toFixed(3),p95:+runs[37].toFixed(3),
      attached:selected.refs.length,characters:length}));
    assert(length<=1200);
    assert(selected.refs.every(r=>scope.notes.find(n=>n.id===r.id).pinned));
  }
  assert.equal(wrong.length,0);
  assert.equal(missed.length,0);
  assert.equal(noise,0);
  assert.equal(retrieved,probes.length);
};
try { measure(); } finally { t.cleanup(); }

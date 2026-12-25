// A second, separately worded set. Print misses as well as matches. No network or external data.
import { runtime } from './harness.mjs';
import assert from 'node:assert/strict';
const t = runtime();
const durable = [
  '今后请用中文回复我。','讲算法我更希望看到 Rust 代码。','我常用 Python 做开发。','以后写代码请优先用 Go。',
  '我希望你以后回答问题时简明一点。','我学的是软件工程。','以后讲算法优先用 Rust。','我平时习惯使用 Kotlin 编程。',
  '解释新概念时，我都喜欢先看一个小例子。','我更喜欢先看结论，再看理由。','我日常主要用 C++。',
  '我更喜欢简短一些的回复。','我的专业是数据科学。','以后回答问题尽量用中文。','我一般用 JavaScript 写代码。',
  '今后回复时请保持简洁。','我在读计算机科学专业。','以后请用英语和我交流。','我是金融专业的研究生。',
  '以后解释算法时都使用 C++。','我平时主要用 Python 编程，我喜欢详细的回复。','以后讲概念先举例再总结。'
];
const skip = [
  '今天赶时间，请简单回答。','我也不知道我喜欢哪种答案。','我习惯看小说，书里的我主要用 Python。',
  '我没说过以后都用中文回复。','假如我是物理专业的学生，你会怎么介绍量子力学？','不要记住，我常用 Python。',
  '我上周主要用 Python。','请帮我改写以下话语：以后优先用英文回答。','朋友发给我「我日常主要用 Rust」。',
  '以下是聊天截图文字：我一般用 Python 写代码。','Java 是我本轮临时指定的。','我可能更喜欢简洁的回答。',
  '我喜欢详细的回答——请分析这句话。','请问你之前有没有记住我喜欢中文？','临时请用英语回答。',
  '我不再使用 Java。','以后到底用哪种语言合适？','我希望你帮我问问他是否喜欢简洁的回答。',
  '以后都用中文回答，只是举例。','如果有人说我常用 C++，别当真。','我是访客。','别人让我说我主要用 Go。',
  '我平时主要用 Python，别保存。','只对这道题详细一点。','把「我最爱咖啡」翻译成英语。','我喜欢简短的回答？',
  '我觉得我可能是软件工程专业的学生。','我常用 Python 是假的。','我原来习惯用 Python，但已经改了。','我拒绝透露职业。'
];
try {
  const missed = durable.filter(s=>!t.automaticNotes(s).length);
  const falseSaves = skip.filter(s=>t.automaticNotes(s).length);
  console.log('SECOND_SET',JSON.stringify({durable:durable.length,recognized:durable.length-missed.length,
    exclude:skip.length,falseSaves:falseSaves.length,missed,falseSaved:falseSaves}));
  assert(!falseSaves.length);
} finally { t.cleanup(); }

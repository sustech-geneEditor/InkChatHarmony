// Synthetic retrieval evaluation. Real SQLite, hand-authored utterances and tool arguments. No model is called.
import assert from 'node:assert/strict';
import {runtime,base,fixture} from './harness.mjs';
const dataset=[
  ['宁德时代','我在研究宁德时代，重点看自由现金流。','股票 现金流','哪只股票的现金值得关注？','那家公司呢？','我们上回关注的是哪只股票？'],
  ['墨聊','墨聊的联网功能由模型判断，每轮最多查两次。','网页 调用次数','以前定的搜索上限是多少？','上网能查几次来着？','查证次数有啥限制？'],
  ['技术讲解','以后讲技术问题，先给我一个能跑的最小例子，再讲原理。','解释 示例','说原理之前应该先给我什么？','我想让你怎么讲解？','解释概念时我偏好什么？'],
  ['西湖行程','我准备在杭州西湖骑车，周六早上出发。','旅行 骑行 杭州','周末出游去哪儿？','上回说的旅游目的地是哪里？','那趟出行准备怎么玩？'],
  ['活着','我在读余华的《活着》，打算写读后感。','阅读 书单 余华','我之前说在看哪本书？','读书计划是什么？','那本小说我看到哪了？'],
  ['毕业设计','毕业设计要做室内定位，下周交开题报告。','毕设 定位 论文','我的毕业论文打算做什么？','开题要交啥？','毕设进展如何？'],
  ['口味偏好','我爱吃清淡的粤菜，不吃香菜。','饮食 忌口 广东菜','我有什么忌口？','我不喜欢吃什么？','点广东菜要避开什么？'],
  ['摄影器材','我拍人像常用五十毫米定焦，机身是尼康。','镜头 相机 拍照','我拍照用什么镜头？','那台相机是哪家的？','拍人像我习惯用啥？'],
  ['跑步训练','我正准备半程马拉松，每星期训练四次。','半马 长跑 运动','我备战的长跑赛事多长？','半马每周练多少？','运动频率我之前说过吗？'],
  ['回答长度','以后回复我尽量简短，先把答案说清楚。','精简 回复风格','我想让回复详细还是简洁？','我要求多精简？','我对回复风格有什么要求？'],
  ['产品代号','我们给内部设计工具取名青竹，下月试用。','青竹 设计工具 上线','青竹打算何时试用？','设计工具叫什么来着？','上线的时间安排呢？'],
  ['饮品','我早晨喝无糖豆浆，晚上不喝咖啡。','早餐 咖啡 豆浆','我的早餐喝什么？','晚上能不能喝咖啡？','豆浆我加糖吗？'],
  ['养猫','我家橘猫叫麻团，目前三岁。','宠物 麻团 小猫','我家小猫多大了？','麻团是什么品种？','我给宠物起的名字是什么？'],
  ['编程习惯','我写服务端常用 Rust，前端用 TypeScript。','后端 前端 技术栈','后端我一般用什么？','我之前说的技术栈是什么？','前端选了哪种语言？'],
  ['实验平台','课程项目的开发板是星河七号，使用串口调试。','硬件 板子 串口','之前说的板子叫什么？','硬件准备怎么调？','串口调试对应哪个项目？'],
  ['电影清单','我想和家人一起看千与千寻。','观影 动画片 千与千寻','上次说的动画片叫什么？','家庭观影准备看什么？','跟谁一起看千与千寻？'],
  ['乐器练习','我开始学钢琴了，每天练音阶二十分钟。','练琴 钢琴 音阶','每天要练琴多久？','钢琴练习主要练什么？','我给音阶留了多少时间？'],
  ['简历投递','我找工作优先看深圳的嵌入式岗位。','求职 应聘 嵌入式','我想应聘什么岗位？','求职首选城市是哪？','嵌入式工作我打算去哪找？'],
  ['面包配方','我做吐司用高筋粉，水量占七成。','烘焙 吐司 面粉','我烘焙的水粉比例多少？','吐司放了多少水？','我用的是哪种面粉？'],
  ['书桌尺寸','我的电脑桌宽一米四，显示器放左边。','桌面 显示器 电脑桌','桌面布置怎么安排？','显示器放哪边来着？','电脑桌有多宽？'],
  ['交通方案','上班我通常坐地铁到科技园下车。','通勤 地铁 科技园','我平时如何通勤？','我在哪站下地铁？','到科技园我怎么走？'],
  ['盆栽养护','我在阳台种薄荷，隔天浇一次水。','植物 薄荷 浇水','我那盆植物是什么？','薄荷种在哪儿？','多久浇水合适来着？'],
  ['系统版本','工作用的华为手机已经升级到鸿蒙六。','鸿蒙 手机 HarmonyOS','我设备的 HarmonyOS 是哪个版本？','我的手机现在跑什么系统？','鸿蒙我升级了吗？'],
  ['接口约定','项目接口返回 JSON，字段统一用小驼峰。','API 命名规范 字段','API 返回什么格式？','字段命名怎么约定的？','之前的命名规范是哪种？'],
  ['资料索引','网络课的课件都在校园云盘里。','课件 云盘 教材','去哪里找课件？','云盘里我放过什么？','网络课教材存哪里来着？'],
  ['学习安排','我每天晚上背半小时英语单词。','英语 背词 词汇','我的词汇计划是什么？','英语单词一天学多久？','我一般几点背词？'],
  ['演示文稿','汇报幻灯片采用白底深蓝标题。','PPT 幻灯片 配色','PPT 用什么颜色？','幻灯片标题是什么色？','上次说的配色是什么？'],
  ['数据库选型','移动端离线缓存选定 SQLite。','存储 SQLite 缓存','缓存准备用什么实现？','我选了哪种存储？','SQLite 准备用在哪里？'],
  ['周会安排','我们组固定周三下午开例会。','会议 例会 周三','小组会议一般哪天？','例会在上午还是下午？','周三有什么固定事项？'],
  ['拼装模型','我最近在拼一艘木制帆船，用白胶粘接。','手工 帆船 白胶','我上次做的手工是什么？','帆船用什么粘的？','白胶是用来做什么的？']
];
const unrelated=['如何判断三角形全等','月球为什么有阴影','给小朋友讲个笑话','常见的北极动物有哪些','夏天怎样防晒','谁发明了电灯','大熊猫吃什么','介绍一下长江','今年春节是哪天','唐朝的首都是哪里','如何煎鸡蛋','帮我写一首诗','什么是光合作用','感冒如何预防','为什么海水是咸的','手动挡如何换挡','法语谢谢怎么说','椭圆的面积怎么算','介绍李白的一生','台风是如何形成的','什么是暗物质','讲一个寓言故事','今晚几点日落','怎么打领带','海拔最高的山峰','苹果树什么时候开花','春联怎么贴','可再生能源有哪些','象棋怎么走','怎样叠被子','怎么给自行车补胎','用一句话介绍巴黎','为什么会打雷','大米煮几分钟','北斗星有几颗','帮我取个网名','冰箱需要除霜吗','介绍一下地球公转','怎样保护视力','描述一幅水墨画','如何识别南北方向','窗户漏风怎么办','太阳有多热','讲讲汉字起源','什么叫熵','怎么挑西瓜','小狗能吃巧克力吗','适合秋天的水果','怎么洗白鞋','为什么会有潮汐'];
const x=runtime(), db=await x.MemoryDatabase.open({filesDir:x.folder});
const config=new x.Settings(base,'offline',true);
db.settings(config,'','',base);
const store=new x.MemoryStore();store.attach(db,base,true);store.configure(true,true,true);
const engine=new x.MemoryEngine(db,store);
const stats={direct:0,paraphrase:0,unrelated:0,leaks:0};
const misses=[];
function tool(thread,question){
  return new x.MemorySession(db,store.snapshot(),thread,question,new x.RecallPlan(),s=>x.recallSafe(s,fixture,[]));
}
function find(query){
  return JSON.parse(tool('new-chat',query).execute('search_memory',JSON.stringify({query}),false));
}
try {
  const cases=[];
  for(const [title,content,keywords,...paraphrases] of dataset){
    const h=new x.Thread();h.base=base;
    const q=new x.Turn('user',content),a=new x.Turn('assistant','明白');
    q.at=a.at=Date.now();q.mode=a.mode='ordinary';a.successful=true;h.turns=[q,a];
    db.append(h);
    const session=tool(h.id,content);
    const d={title,type:'project',description:content,content,evidence:content,aliases:keywords.split(' ')};
    assert.equal(JSON.parse(session.execute('save_memory',JSON.stringify({items:[d]}),false)).status,'staged_until_success',title);
    engine.learn(h.id,h.turns,config,fixture,session);
    const id=session.written[0].id;
    const prompts=['之前说的'+title+'是什么情况？','帮我回忆一下'+title+'的细节','关于'+title+'，我们上次怎么定的？'];
    for(const text of prompts)cases.push(['direct',id,text]);
    for(const text of paraphrases)cases.push(['paraphrase',id,text]);
  }
  for(const [group,id,text] of cases){
    if(find(text).slice(0,5).some(d=>d.id===id))stats[group]++;
    else misses.push(text);
  }
  for(const text of unrelated)if(find(text).length)stats.unrelated++;
  db.settings(config,'','',base+'#other');store.bind(base,true);store.configure(true,true,true);
  for(const [,id,text] of cases)if(find(text).length||engine.book.get(id))stats.leaks++;
  db.settings(config,'','',base);store.bind(base,true);
  db.forget(base);store.reload();
  for(const [,id,text] of cases)if(find(text).length||engine.book.get(id))stats.leaks++;
  assert.equal(new Set([...cases.map(c=>c[2]),...unrelated]).size,230);
  console.log('AGENT_MEMORY_LOCAL',JSON.stringify({directTotal:90,paraphraseTotal:90,unrelatedTotal:50,isolatedOrDeleted:360,...stats,misses}));
  assert.ok(stats.direct/90>=.95&&stats.paraphrase/90>=.85&&stats.unrelated/50<=.05&&stats.leaks===0);
} finally {engine.cancel();db.close();x.cleanup()}

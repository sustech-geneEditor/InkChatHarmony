import { runtime,base,fixture } from './harness.mjs';
import assert from 'node:assert/strict';
const x=runtime();
const db=await x.MemoryDatabase.open({filesDir:x.folder});
const config=new x.Settings(base,'offline',true);
db.settings(config,'','',base);
const profile=new x.MemoryStore();
profile.attach(db,base,true);
profile.configure(true,true,false);
const learner=new x.MemoryLearner(db);
const retriever=new x.MemoryRetriever(db);
const now=Date.now();
const total=50000;
const fields=['采购','出行','硬件','论文','装修','花园','书架','菜单','绘画','烘焙','财务','摄影'];
const verbs=['确定采购清单','等待新样品','安排下周评审','需要重新测试','验收截止日期推迟','预订场地','检查兼容性'];
const questions=[];
const start=performance.now();
try {
  for(let block=0;block<total;block+=250) db.write(()=>{
    for(let i=block;i<block+250;i++) {
      const field=fields[i%fields.length],verb=verbs[i%verbs.length];
      const project='Atlas-'+(50000+i);
      const code=9200000+i;
      const h=new x.Thread();
      h.id='session-'+i;h.base=base;h.title=project;
      const user=new x.Turn('user','《'+project+'》'+field+'项目，'+verb+'，报错 '+code);
      const bot=new x.Turn('assistant','请先核对报告。');
      user.at=bot.at=now-i*60000;user.mode=bot.mode='ordinary';bot.successful=true;
      h.turns=[user,bot];
      db.append(h);
      learner.index(h.id,0,user,bot,fixture,false,[],false);
      if (i%251===0) questions.push([h.id,[project+' 之前的安排是什么？','上次报错 '+code+' 是哪个项目？',
        '之前 '+project+' 的'+field+'项目进展？','我提过的 '+code+' 需要重新测试吗？'][questions.length%4]]);
    }
  });
  const ingest=Math.round(performance.now()-start);
  const scope=profile.snapshot(), times=[];
  function query(q) {
    const s=performance.now();
    const result=retriever.retrieve(scope,q,'',fixture,now);
    times.push(performance.now()-s);
    assert.ok(result.estimate<=result.limit);
    return result.cards;
  }
  let hits=0,top1=0,misses=0;
  for(const [id,q] of questions) {
    const cards=query(q);
    if(cards.slice(0,5).some(c=>c.thread===id)) hits++;
    if(cards[0]?.thread===id) top1++;
    else if (misses++<5) console.log('MISS',id,q,cards.map(c=>[c.thread,c.score,c.matches]));
  }
  const negative=['怎么煮意面','帮我写一首小诗','量子物理入门','今天天气怎么样','旅行带什么','如何开始跑步',
    '英语单词怎么记','解释梯度下降','钢琴乐谱入门','写一个冒泡排序','测试一下','帮我写报告','明天吃什么','介绍硬件中断',
    '怎么确定成绩','帮我制定阅读清单','讲个笑话','我想学游泳','新手怎么画画','谁发现了引力','卫星有多快',
    '最近的新闻','什么是天文望远镜','怎么提高睡眠质量','微积分的历史','帮我分析足球比赛','世界海洋日',
    '布朗运动','什么是税率','教我做饭','汉字有多少','分布式缓存','如何安排休息','红茶冲泡','李白生平',
    '煎鸡蛋','最佳睡姿','写邮件','计算面积','修理冰箱','图论入门','如何预订机票','画一个饼图','春天有哪些花',
    '降噪原理','明年闰年吗','月球重力','怎么维护自行车','给猫起名','蓝牙耳机推荐'];
  const falseHits=negative.filter(q=>query(q).length>0);
  times.sort((a,b)=>a-b);
  console.log('RECALL_2',JSON.stringify({messages:total*2,threads:total,ingestMs:ingest,queries:questions.length,
    top1,top5:hits,negative:negative.length,falseHits,medianMs:+times[Math.floor(times.length/2)].toFixed(2),
    p95Ms:+times[Math.floor(times.length*0.95)].toFixed(2)}));
  assert.ok(hits/questions.length>=0.95);
  assert.ok(falseHits.length/negative.length<0.05);
} finally {db.close();x.cleanup()}

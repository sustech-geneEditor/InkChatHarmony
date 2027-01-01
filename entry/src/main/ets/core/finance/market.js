import {need,num,positive,day,iso,DAY,count,tradingDay} from './math.js'

// A request is built exclusively from a domestic public identifier. Never forward
// an input URL, account, quantity, token, referrer or conversation.
export function endpoints(a){
 const code=String(a.code||'').toLowerCase(),kind=a.kind||'close'
 need(['close','history','report','nav'].includes(kind),'类型须为 close/history/report/nav')
 if(kind==='nav'){
  need(/^\d{6}$/.test(code),'净值使用六位基金代码')
  return ['https://www.efunds.com.cn/fund/'+code+'.shtml','https://fund.eastmoney.com/'+code+'.html']
 }
 need(/^(sh(6|5|11|00)|sz(0|30|15|16|12|399)|bj(4|8|92))\d+$/.test(code)&&code.length===8,'须提供市场和六位代码，如 sz300750。请先核实标的')
 if(kind==='report'){
  need(/^(sh6|sz[03]|bj)/.test(code)&&!code.startsWith('sz399'))
  return ['https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_LICO_FN_CPD&columns=SECURITY_CODE,REPORTDATE,NOTICE_DATE,TOTAL_OPERATE_INCOME,PARENT_NETPROFIT,BASIC_EPS,WEIGHTAVG_ROE&filter=%28SECURITY_CODE%3D%22'+code.slice(2)+'%22%29&sortColumns=REPORTDATE&sortTypes=-1&pageSize='+(a.years===10?44:24)]
 }
 const size=kind==='history'?count(a.limit??250,640,4):8
 return ['https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param='+code+',day,,,'+size+',',
 'https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol='+code+'&scale=240&ma=no&datalen='+size]
}
function validBars(body,i,code,cutoff,scale){
 const data=JSON.parse(body)
 const bars=i?data:data.data[code].day
 need(bars.length>0&&bars.length<=650)
 let last=''
 const out=[]
 for(const b of bars){
  const [date,o,c,h,l,v]=i?[b.day,b.open,b.close,b.high,b.low,b.volume]:b
  day(date);need(date>last);last=date
  if(date>cutoff||num(v)===0)continue
  const open=positive(o),close=positive(c),high=positive(h),low=positive(l)
  need(low<=Math.min(open,close)&&high>=Math.max(open,close)&&![0,6].includes(new Date(date).getUTCDay())&&tradingDay(day(date))!==false)
  out.push({date,open,close,high,low,volume:positive(v)*(i?1:scale)})
 }
 return out
}
function net(body,i,code,cutoff){
 need(body.includes(code))
 if(!i)need(body.match(/var\s+fundCode\s*=\s*["'](\d{6})["']/)?.[1]===code)
 const official=body.match(/class="nav-update"[^>]*>\s*([\d-]+)/)
 const navBlock=body.match(new RegExp('jjjz_'+code+'\\.html"[^>]*>[^<]*</a></span>\\s*\\(</span>([\\d-]+)\\)</p></dt><dd class="dataNums"><span[^>]+>([\\d.]+)'))
 const date=i?navBlock?.[1]:official?.[1]
 const nav=i?navBlock?.[2]:body.match(/id="net-today"[^>]*>\s*([\d.]+)/)?.[1]
 day(date);need(date<=cutoff);return {date,value:positive(nav)}
}
export function market(a,bodies,now){
 const code=String(a.code).toLowerCase(),kind=a.kind||'close',links=endpoints(a)
 const local=now+8*3600000
 let lastClose=local-(local%DAY<15*3600000?DAY:0)
 if(kind!=='nav')while(tradingDay(lastClose)===false)lastClose-=DAY
 const cutoff=iso(lastClose)
 const index=/^(sh00|sz399)/.test(code),bond=/^(sh11|sz12)/.test(code),scale=bond?10:100
 const result={code,kind,asOf:new Date(now).toISOString(),cutoff,status:'缺少数据',sources:[],currency:index?'指数点':'CNY',warning:'无可靠结果，请提供原始披露或授权表格'}
 const sources=kind==='nav'?['易方达基金','天天基金']:kind==='report'?['东方财富数据中心']:['腾讯证券','新浪财经']
 const good=[]
 for(let i=0;i<links.length;i++){
  try{
   const body=bodies[i];need(body&&body.length<1600000)
   if(kind==='report'){
    const reports=JSON.parse(body).result.data.map(x=>{
     need(x.SECURITY_CODE===code.slice(2))
     const date=x.REPORTDATE.slice(0,10),published=x.NOTICE_DATE.slice(0,10)
     need(day(published)>=day(date)&&published<=iso(local))
     return {date,published,sales:x.TOTAL_OPERATE_INCOME,profit:x.PARENT_NETPROFIT,eps:x.BASIC_EPS,roePercent:x.WEIGHTAVG_ROE}
    })
    need(reports.length>0)
    reports.sort((a,b)=>b.date.localeCompare(a.date))
    result.annual=reports.filter(r=>r.date.endsWith('-12-31')).slice(0,a.years===10?10:5)
    result.latest=reports[0]
    result.reports=reports
    result.status='待核实';result.warning='财报摘要，人民币元，年内累计口径。须用发行人原始公告复核，不能当单季或直接确定预测'
   }else if(kind==='nav'){
    const z=net(body,i,code,cutoff);good.push({...z,official:i===0})
   }else{
    const bars=validBars(body,i,code,cutoff,scale);need(bars.length)
    const b=bars[bars.length-1];good.push({date:b.date,value:b.close,bars})
   }
   result.sources.push({provider:sources[i],url:links[i]})
  }catch{/* One unavailable or malformed source must not invalidate another. */}
 }
 if(!good.length)return result
 const [x,y]=good
 result.observations=good.map(z=>({date:z.date,value:z.value}))
 const equal=(v,w)=>Math.abs(v-w)<=(index?.00501:.000001)
 if(y&&(x.date!==y.date||!equal(x.value,y.value))){
  result.status='来源冲突';result.warning='日期或收盘值不同，不能作为正式估值依据';return result
 }
 result.status=x.official?'官方数据':y?'交叉核实':'待核实'
 result.date=x.date
 result.warning=(x.date<cutoff?'仅截至所示日期，可能休市、停牌或未更新。':'')+(!y&&!x.official?'单一来源，需另行核实。':'')
 if(kind==='nav'){result.unit='元/份 · 单位净值，非场内价格';result.nav=x.value;return result}
 result.unit=index?'点':bond?'元/张':/^(sh5|sz1[56])/.test(code)?'元/份':'元/股'
 result.adjustment='不复权';result.close=x.value
 if(kind==='history'&&y){
  const m=new Map(y.bars.map(z=>[z.date,z]))
  const comparable=x.bars.every(b=>{
   const w=m.get(b.date)
   return w&&['open','high','low','close'].every(k=>equal(b[k],w[k]))
  })
  if(!comparable||m.size!==x.bars.length){result.status='来源冲突';result.warning='历史序列日期或价格不一致，未生成可计算序列';return result}
  const volumeOK=!index&&x.bars.every(b=>Math.abs(b.volume-m.get(b.date).volume)<=Math.max(scale,0.001*b.volume))
  result.bars=volumeOK?y.bars:y.bars.map(({volume,...b})=>b)
  result.volumeUnit=volumeOK?(bond?'张':'股或份'):'成交量口径未核实，未提供成交量'
  result.warning+='停牌及缺失日不填价。'
  result.gaps=[]
  for(let t=day(x.bars[0].date);t<=day(x.date);t+=DAY){
   if(tradingDay(t)===undefined){result.warning+='区间超出内置日历。';break}
   if(tradingDay(t)&&!m.has(iso(t)))result.gaps.push(iso(t))
  }
  if(result.gaps.length)result.warning+='有缺失交易日，请核对停牌或数据缺口。'
 }
 return result
}

import {need,num,positive,count,list,nums,sum,mean,seq,day,round,decimalTotal} from './math.js'
import {variance,cov,quantile,sma,ema} from './analysis.js'
import {fees,financial} from './cash.js'

function holdings(a){
 const book=new Map(),fifo=a.method==='fifo'
 need(!a.method||fifo||a.method==='average')
 let time=0
 for(const t of list(a.trades)){
  const id=String(t.code??'').trim()
  need(id.length&&id.length<=32,'缺少代码')
  if(t.date){need(day(t.date)>=time,'交易须按日期升序');time=day(t.date)}
  const h=book.get(id)||{code:id,sector:t.sector||'未分类',units:0,cost:0,realized:0,income:0,lots:[],head:0}
  book.set(id,h)
  const fx=positive(t.fx??1),fee=num(t.fee??0)*fx
  need(fee>=0)
  if(t.side==='income'){h.income+=num(t.amount)*fx-fee;continue}
  const units=positive(t.units),amount=positive(t.price)*units*fx
  if(t.side==='buy'){
   h.cost+=amount+fee;h.units+=units
   if(fifo)h.lots.push({units,price:(amount+fee)/units})
  }else{
   need(t.side==='sell'&&units<=h.units+1e-9,'交易类型错误或卖出超过持有量')
   let basis=0,left=units
   if(!fifo)basis=h.cost*units/h.units
   else while(left>1e-10){
    const lot=h.lots[h.head],n=Math.min(left,lot.units)
    basis+=n*lot.price;left-=n;lot.units-=n;if(lot.units<=1e-10)h.head++
   }
   h.units=round(h.units-units,10);h.cost=h.units?h.cost-basis:0;h.realized+=amount-fee-basis
  }
 }
 const positions=Array.from(book.values()).map(({lots,head,...h})=>{
  const v=h.units?positive(a.prices?.[h.code])*h.units*positive(a.fx?.[h.code]??1):0
  return {...h,average:h.units?h.cost/h.units:null,value:v,unrealized:v-h.cost,pnl:v-h.cost+h.realized+h.income}
 })
 const total=k=>num(decimalTotal(positions.map(p=>p[k]))),value=total('value'),sectors=new Map()
 for(const p of positions){p.weight=value?p.value/value:0;sectors.set(p.sector,(sectors.get(p.sector)||0)+p.weight)}
 return {positions,value,cost:total('cost'),realized:total('realized'),unrealized:total('unrealized'),income:total('income'),pnl:total('pnl'),sectors:Array.from(sectors.entries()),hhi:sum(positions.map(p=>p.weight**2)),method:fifo?'FIFO':'移动均价'}
}

function performance(a){
 const v=a.values?nums(a.values,3):null,flow=v?(a.flows?nums(a.flows):v.map(()=>0)):null
 if(v)need(v.length===flow.length&&flow[0]===0&&v.every(x=>x>0),'首期净值已含投入，后续净流入按期末记')
 const r=v?v.slice(1).map((x,i)=>(x-flow[i+1])/v[i]-1):nums(a.returns,2)
 need(r.every(x=>x>=-1),'收益率低于 -100%')
 const n=r.length,k=positive(a.frequency??252),rf=num(a.rf??0),p=num(a.confidence??.95)
 need(p>0&&p<1)
 let nav=1,peak=1,peakAt=0,maxDrawdown=0,from=0,trough=0,recovery=null,loss=0,streak=0
 const curve=[1],drawdown=[0]
 for(let i=0;i<n;i++){
  nav*=1+r[i];curve.push(nav)
  if(nav>=peak){peakAt=i+1;peak=nav;if(maxDrawdown&&recovery===null)recovery=i+1}
  const dd=1-nav/peak;drawdown.push(-dd)
  if(dd>maxDrawdown){maxDrawdown=dd;from=peakAt;trough=i+1;recovery=null}
  streak=r[i]<0?streak+1:0;loss=Math.max(streak,loss)
 }
 const annualized=nav**(k/n)-1,volatility=Math.sqrt(variance(r)*k),downside=Math.sqrt(mean(r.map(x=>Math.min(0,x-rf/k)**2))*k)
 const sorted=r.slice().sort((x,y)=>x-y),tail=n*(1-p),full=Math.floor(tail)
 const expectedShortfall=-(sum(sorted.slice(0,full))+(tail-full)*(sorted[full]??0))/tail
 const out={periods:n,frequency:k,twr:nav-1,annualized,volatility,downside,maxDrawdown,from,trough,recovery,longestLoss:loss,
  sharpe:volatility?(mean(r)*k-rf)/volatility:null,sortino:downside?(mean(r)*k-rf)/downside:null,calmar:maxDrawdown?annualized/maxDrawdown:null,
  confidence:p,historicalVaR:-quantile(sorted,1-p),expectedShortfall,curve,drawdown,warning:tail<5?'尾部样本少于5个，风险估计不稳定':''}
 if(a.rf==null){
  out.sharpe=null
  out.sortino=null
  out.unavailable=['未提供无风险利率，夏普、索提诺及超额 Alpha 不可用']
 }
 if(!a.benchmark)out.unavailable=[...(out.unavailable||[]),'缺少基准，无法计算 Alpha、Beta、跟踪误差与信息比率']
 if(v&&flow.every(x=>x===0)){
  const duration=a.dates?(day(a.dates[n])-day(a.dates[0]))/365:n
  if(a.dates)need(a.dates.length===v.length&&a.dates.every((d,i)=>!i||day(d)>day(a.dates[i-1])),'日期须与净值一一对应并递增')
  const rate=Math.expm1(Math.log(v[n]/v[0])/positive(duration))
  out.mwr=Number.isFinite(rate)?[rate]:[]
  out.mwrBasis=a.dates?'年化 ACT/365':'每期'
 }else if(v){
  const c=flow.map(x=>-x);c[0]=-v[0];c[n]+=v[n]
  const z=financial('analyze_cashflow',{values:c,dates:a.dates})
  out.mwr=a.dates?z.xirr:z.irr
 }
 if(a.benchmark){
  const b=nums(a.benchmark),beta=variance(b)?cov(r,b)/variance(b):null
  need(b.length===n)
  const d=r.map((x,i)=>x-b[i]),te=Math.sqrt(variance(d)*k)
  Object.assign(out,{beta,alpha:beta===null||a.rf==null?null:mean(r)*k-rf-beta*(mean(b)*k-rf),trackingError:te,informationRatio:te?mean(d)*k/te:null,benchmark:b.reduce((s,x)=>s*(1+x),1)-1})
 }
 if(a.assets){
  const assets=list(a.assets,1,40).map(z=>nums(z,2)),w=nums(a.weights)
  need(w.length===assets.length&&Math.abs(sum(w)-1)<1e-6&&assets.every(z=>z.length===n)&&n*w.length**2<=5000000)
  const vol=assets.map(z=>Math.sqrt(variance(z))),basket=seq(n,i=>sum(assets.map((z,j)=>z[i]*w[j])))
  const varianceTotal=variance(basket)
  out.correlation=assets.map((x,i)=>assets.map((y,j)=>vol[i]*vol[j]?cov(x,y)/(vol[i]*vol[j]):null))
  out.riskShares=assets.map((x,i)=>varianceTotal?w[i]*cov(x,basket)/varianceTotal:null)
  out.hhi=sum(w.map(x=>x*x))
  if(a.shocks)out.stress=list(a.shocks,1,100).map(s=>{need(s.length===w.length);return sum(nums(s).map((x,i)=>w[i]*x))})
 }
 return out
}

function rebalance(a){
 let cash=num(a.cash),cost=0
 const assets=list(a.positions,1,500).map(p=>({code:p.code,units:num(p.units),price:positive(p.price),target:num(p.target),lot:count(p.lot??100,100000)}))
 need(cash>=0&&assets.every(p=>p.units>=0&&p.target>=0)&&sum(assets.map(p=>p.target))<=1+1e-9)
 const total=positive(cash+sum(assets.map(p=>p.units*p.price)))
 const orders=assets.map(p=>{
  const before=p.units*p.price/total,diff=p.target-before
  return {...p,before,change:Math.abs(diff)<num(a.threshold??0)?0:Math.trunc(total*diff/p.price/p.lot)*p.lot}
 })
 for(const buy of [false,true])for(const p of orders){
  if(!p.change||buy!==(p.change>0))continue
  const fee=n=>n?fees({amount:p.price*Math.abs(n),rules:(buy?a.buyFees:a.sellFees)||[]}).total:0
  if(buy){
   let lo=0,hi=p.change/p.lot
   while(lo<hi){let mid=Math.ceil((lo+hi)/2),n=mid*p.lot;if(n*p.price+fee(n)<=cash)lo=mid;else hi=mid-1}
   p.change=lo*p.lot
  }
  p.fee=fee(p.change)
  if(cash-p.change*p.price-p.fee<0){p.change=0;p.fee=0}
  cash-=p.change*p.price+p.fee;cost+=p.fee
 }
 orders.forEach(p=>p.after=(p.units+p.change)*p.price/positive(total-cost))
 return {total,orders,cash,cost,warning:'按给定价格先卖后买，未下单。未填费率按零估算'}
}

function series(a){
 const bars=a.bars?list(a.bars,2,20000):nums(a.prices,2).map(close=>({close}))
 const c=bars.map((b,i)=>{if(b.date&&i)need(day(b.date)>day(bars[i-1].date),'日期重复或乱序');return positive(b.close)})
 const k=count(a.window??Math.min(14,c.length),Math.min(500,c.length),2),avg=sma(c,k)
 const fast=ema(c,12),slow=ema(c,26),dif=fast.map((x,i)=>x-slow[i]),dea=ema(dif,9)
 const changes=c.map((x,i)=>i?x-c[i-1]:0),tr=bars.map((b,i)=>Math.max(num(b.high??c[i]),c[i-1]??c[i])-Math.min(num(b.low??c[i]),c[i-1]??c[i]))
 let K=50,D=50
 const rows=bars.map((b,i)=>{
  const out={date:b.date,close:c[i],sma:avg[i],dif:dif[i],dea:dea[i],macd:2*(dif[i]-dea[i])}
  if(b.volume!=null&&i&&bars[i-1].volume>0)out.volumeChange=num(b.volume)/bars[i-1].volume-1
  if(a.float&&b.volume!=null)out.turnover=num(b.volume)/positive(a.float)
  if(i<k-1)return out
  const j=i+1-k,z=c.slice(j,i+1),sd=Math.sqrt(variance(z,false)),block=bars.slice(j,i+1)
  const high=Math.max(...block.map(v=>num(v.high??v.close))),low=Math.min(...block.map(v=>num(v.low??v.close)))
  const rsv=high===low?50:100*(c[i]-low)/(high-low)
  K=(2*K+rsv)/3;D=(2*D+K)/3
  Object.assign(out,{upper:avg[i]+2*sd,lower:avg[i]-2*sd,slope:sum(z.map((x,t)=>x*(t-(k-1)/2)))*12/k/(k*k-1),high,low})
  if(block.every(v=>v.high!=null&&v.low!=null))Object.assign(out,{K,D,J:3*K-2*D,atr:mean(tr.slice(j,i+1))})
  if(j>0){
   const d=changes.slice(j,i+1),abs=sum(d.map(Math.abs))
   out.rsi=abs?100*sum(d.map(x=>Math.max(x,0)))/abs:50
   out.hv=Math.sqrt(variance(z.map((x,t)=>Math.log(x/c[j+t-1])))*positive(a.frequency??252))
  }
  return out
 })
 const exp=ema(c,k);rows.forEach((x,i)=>x.ema=exp[i])
 return {rows,latest:rows[rows.length-1],basis:'RSI、ATR 为滚动均值，KDJ 同窗，MACD 12/26/9，区间高低仅供参考'}
}

// Only yesterday's signal is available to today's opening auction.
function backtest(a){
 const bars=list(a.bars,4,20000),n=bars.length,capital=positive(a.capital),slip=num(a.slippage??0)
 const lot=count(a.lot??(a.asset==='bond'?10:100),100000),slow=count(a.slow??Math.min(n-1,20),Math.min(n-1,500),2)
 const fast=count(a.fast??Math.min(5,slow-1),slow-1),every=count(a.interval??20,10000)
 const rules=list(a.rules||[a.strategy||'hold'],1,6)
 need(rules.every(x=>['hold','dca','sma','dual','breakout','rsi','rebalance'].includes(x))&&slip>=0&&slip<1)
 need(!a.adjusted,'请使用未复权成交价并单列分红送转')
 const c=bars.map((b,i)=>{if(i)need(day(b.date)>day(bars[i-1].date));return positive(b.close)})
 const f=sma(c,fast),s=sma(c,slow),ind=rules.includes('rsi')?series({bars,window:slow}).rows:[]
 let units=0,basis=0,cash=capital,pending=0,costs=0,turnover=0,blocked=0,entry=-1
 const nav=[],trades=[],profits=[]
 for(let i=0;i<n;i++){
  const b=bars[i],open=b.open?positive(b.open):0
  cash+=units*num(b.dividend??0);units*=positive(b.split??1)
  if(pending){
   const buy=pending>0,price=open*(1+(buy?slip:-slip))
   if(!open||!(b.volume>0)||b.suspended||buy&&(b.limitUp||b.upper!=null&&open>=b.upper)||!buy&&(b.limitDown||b.lower!=null&&open<=b.lower)||(!buy&&i<=entry&&a.tPlus!==0))blocked++
   else{
    const fee=q=>q?fees({amount:q*price,rules:(buy?a.buyFees:a.sellFees)||[]}).total:0
    let qty=units
    if(buy){
     let lo=0,hi=Math.floor(Math.min(cash,pending)/price/lot)
     need(Number.isSafeInteger(hi)&&hi<1e12)
     while(lo<hi){const m=Math.ceil((lo+hi)/2),q=m*lot;if(q*price+fee(q)<=Math.min(cash,pending))lo=m;else hi=m-1}
     qty=lo*lot
    }else if(-pending<1e29)qty=Math.min(units,Math.floor(-pending/price/lot)*lot)
    if(qty>0){
     const commission=fee(qty),amount=qty*price,delta=(buy?-amount:amount)-commission
     cash+=delta;turnover+=amount;costs+=commission+qty*open*slip
     if(buy){basis-=delta;units+=qty;entry=i}
     else{const part=basis*qty/units;profits.push(delta-part);basis-=part;units-=qty}
     trades.push({date:b.date,signal:bars[i-1].date,qty:buy?qty:-qty,price,commission})
    }
    pending=0
   }
  }
  const value=cash+units*c[i];nav.push(value)
  if(i===n-1)break
  const pnl=units?units*c[i]/basis-1:0
  const stop=units&&((a.stop!=null&&pnl<=-positive(a.stop))||(a.take!=null&&pnl>=positive(a.take)))
  if(stop){pending=-1e30;continue}
  if(pending)continue
  if(rules.includes('rebalance')){
   const target=num(a.target);need(target>=0&&target<=1)
   if(i%every===0)pending=target*value-units*c[i]
   continue
  }
  const decision=rules.map(rule=>{
   if(rule==='hold')return 1
   if(rule==='dca')return i%every===0?1:0
   if(i<slow)return 0
   if(rule==='breakout')return c[i]>Math.max(...c.slice(i-slow,i))?1:c[i]<Math.min(...c.slice(i-slow,i))?-1:0
   if(rule==='rsi')return ind[i].rsi<(a.low??30)?1:ind[i].rsi>(a.high??70)?-1:0
   return (rule==='dual'?f[i]:c[i])>s[i]?1:-1
  })
  if(decision.every(x=>x===1)&&(rules.includes('dca')||!units))pending=rules.includes('dca')?positive(a.payment):cash
  else if(units&&decision.includes(-1))pending=-1e30
 }
 const wins=profits.filter(x=>x>0),loss=profits.filter(x=>x<0)
 const perf=values=>performance({values,frequency:a.frequency,rf:a.rf})
 const out={...performance({values:nav,frequency:a.frequency,benchmark:a.benchmark,rf:a.rf}),nav,trades,tradeCount:trades.length,blocked,turnover:turnover/mean(nav),costs,winRate:profits.length?wins.length/profits.length:null,profitLoss:wins.length&&loss.length?-mean(wins)/mean(loss):null,
  warning:'日频模拟，收盘信号最早次日开盘成交。无量、停牌或受限则延后；未提供的交易限制、滑点、费用和公司行为未计入。不能保证成交，注意幸存者偏差。'}
 if(a.splitAt){const t=count(a.splitAt,n-3,2);out.train=perf(nav.slice(0,t+1));out.test=perf(nav.slice(t))}
 return out
}

export function portfolio(name,a){
 if(name==='analyze_holdings')return holdings(a)
 if(name==='rebalance_portfolio')return rebalance(a)
 if(name==='analyze_price_series')return series(a)
 if(name==='backtest_strategy')return backtest(a)
 return performance(a)
}

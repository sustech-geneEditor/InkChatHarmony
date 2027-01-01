import {need,num,positive,count,list,nums,sum,mean,seq,round,day,iso,DAY,month} from './math.js'
import {quantile} from './analysis.js'
import {solve} from './cash.js'

function metrics(a){
 const shares=positive(a.shares),cap=positive(a.price)*shares
 const r={marketCap:cap,period:a.period||'期间未标明',unavailable:[]}
 for(const [k,b,x] of [['profit','pe','eps'],['equity','pb','bvps'],['sales','ps','sps'],['fcf',null,'fcfps']]){
  if(a[k]!=null){const v=num(a[k]);r[x]=v/shares;if(b&&v>0)r[b]=cap/v;else if(b)r.unavailable.push(b+' 分母非正')}
 }
 if(a.previous){
  const years=positive(a.years??1)
  for(const key of ['profit','eps','sales','fcf']){
   if(a.previous[key]==null)continue
   const base=num(a.previous[key]),now=key==='eps'?r.eps:a[key]
   if(base>0&&now>=0){r[key+'Growth']=num(now)/base-1;r[key+'CAGR']=(1+r[key+'Growth'])**(1/years)-1}
   else r.unavailable.push(key+' 增长率缺数据或基数不适用')
  }
 }
 if(a.debt!=null&&a.cash!=null){
  r.netDebt=num(a.debt)-num(a.cash)
  r.ev=cap+num(a.debt)-num(a.cash)+num(a.minority??0)+num(a.preferred??0)
  if(a.ebitda>0)r.evEbitda=r.ev/positive(a.ebitda)
  if(a.sales>0)r.evSales=r.ev/positive(a.sales)
 }
 if(a.fcf!=null)r.fcfYield=num(a.fcf)/cap
 if(a.dividend!=null)r.yield=num(a.dividend)/cap
 if(a.growth>0&&r.pe)r.peg=r.pe/(100*num(a.growth))
 for(const [key,n,d] of [['roe','profit','avgEquity'],['roa','profit','avgAssets'],['roic','nopat','avgCapital'],['grossMargin','grossProfit','sales'],['opMargin','ebit','sales'],['netMargin','profit','sales'],['debtRatio','liabilities','assets'],['coverage','ebit','interest'],['cashConversion','ocf','profit'],['capexRatio','capex','sales'],['inventoryTurn','cogs','avgInventory'],['receivableTurn','sales','avgReceivable']]){
  if(a[n]!=null&&a[d]>0)r[key]=num(a[n])/positive(a[d])
 }
 return r
}
function wacc(a){
 if(a.discount!=null)return num(a.discount)
 const equity=positive(a.equity),debt=num(a.debt),tax=num(a.tax)
 need(debt>=0&&tax>=0&&tax<=1)
 const ke=a.ke!=null?num(a.ke):num(a.rf)+num(a.beta)*num(a.premium)
 if(a.model==='fcfe')return ke
 return (equity*ke+debt*num(a.kd)*(1-tax))/(equity+debt)
}
function valuation(a,matrix=true){
 const equity=a.model==='fcfe';need(!a.model||['fcff','fcfe'].includes(a.model),'模型须为 fcff 或 fcfe')
 need(!a.discountBasis||String(a.discountBasis).toLowerCase()===(equity?'ke':'wacc'),'FCFF 应配 WACC，FCFE 应配 Ke')
 need(!a.cashflowCurrency||a.cashflowCurrency===a.currency,'现金流与估值币种须一致')
 need(!a.flowUnit||a.flowUnit===a.shareUnit,'现金流和股本须使用一致的数量级')
 const rate=wacc(a),g=num(a.terminalGrowth),shares=positive(a.shares)
 need(rate>g&&g>-1,'折现率须高于永续增长率且增长率大于 -100%')
 const adjust=equity?0:-num(a.netDebt)-num(a.minority??0)+num(a.nonOperating??0)
 let sales=a.sales,projection=[]
 const flows=a.flows?nums(list(a.flows,1,50)):seq(count(a.years,30),j=>{
  need(!equity,'FCFE 请直接提供逐年股权现金流')
  const pick=k=>num(Array.isArray(a[k])?a[k][j]:a[k])
  sales=positive(sales)*(1+pick('growth'));need(sales>0)
  const ebit=sales*pick('margin'),tax=pick('tax');need(tax>=0&&tax<=1)
  const f=ebit*(1-tax)+pick('depreciation')-pick('capex')-pick('deltaNwc')
  projection.push({year:j+1,sales,ebit,fcff:f});return f
 })
 const n=flows.length;need(flows[n-1]>0,'终值须以稳定正现金流为基础')
 function at(r,h){
  if(r<=h||h<=-1)return null
  const pv=flows.map((f,j)=>f/(1+r)**(j+1)),terminal=flows[n-1]*(1+h)/(r-h),pvTerminal=terminal/(1+r)**n
  const value=sum(pv)+pvTerminal
  return {perShare:(value+adjust)/shares,equityValue:value+adjust,ev:equity?undefined:value,discount:r,terminalGrowth:h,terminal,pvTerminal,pv,terminalWeight:value>0?pvTerminal/value:null}
 }
 const result=at(rate,g)
 Object.assign(result,{flows,projection,model:equity?'FCFE / Ke':'FCFF / WACC'})
 if(result.terminalWeight==null||result.terminalWeight>.75)result.warning='终值占比高或现值非正，对假设敏感'
 if(matrix){
  result.rates=seq(5,j=>rate+.005*(j-2));result.growths=seq(5,j=>g+.005*(j-2))
  result.matrix=result.rates.map(r=>result.growths.map(h=>r-h<1e-8?null:at(r,h).perShare))
  if(a.scenarios)result.scenarios=list(a.scenarios,1,5).map(s=>{
   need(!s.model||s.model===(a.model||'fcff'),'情景须采用相同估值模型')
   const v=valuation({...a,...s},false)
   return {label:s.label,perShare:v.perShare,discount:v.discount,terminalGrowth:v.terminalGrowth,flows:v.flows,warning:v.warning}
  })
  else {
   const delta=Math.min(.01,(rate-g)/3,(1+g)/3)
   result.scenarios=[1,0,-1].map((k,j)=>{
    const v=at(rate+k*delta,g-k*delta)
    return {label:['悲观','基准','乐观'][j],perShare:v.perShare,discount:v.discount,terminalGrowth:v.terminalGrowth}
   })
   result.scenarioBasis='仅对折现率和永续增长率做反向压力测试，保持经营现金流不变，不代表独立经营预测'
  }
  if(a.reverse){
   const target=positive(a.price),key=a.reverse
   need(['growth','margin','fcfGrowth','discount'].includes(key),'反推 growth、margin、fcfGrowth 或 discount')
   need(num(a.lower)<num(a.upper),'反推区间无效')
   const test=x=>{
    let next={...a}
    if(key==='discount'){next.discount=x}
    else if(key==='fcfGrowth'){next.flows=seq(n,j=>positive(a.baseFcf)*(1+x)**(j+1))}
    else{need(!a.flows);next[key]=x}
    return valuation(next,false).perShare-target
   }
   result.implied=solve(test,num(a.lower),num(a.upper));result.reverse=key
  }
 }
 return result
}
function comparables(a){
 const ev=['evEbitda','evSales'].includes(a.metric);need(ev||['pe','pb','ps'].includes(a.metric))
 const invalid=[],valid=[]
 for(let peer of list(a.peers,2,200)){
  if(peer.basis!==a.basis||!a.basis||peer.multiple==null||num(peer.multiple)<=0)invalid.push(peer.name)
  else valid.push(num(peer.multiple))
 }
 need(valid.length>=2,'不足两家可比公司');valid.sort((a,b)=>a-b)
 const q=p=>quantile(valid,p),x=positive(a.base),s=positive(a.shares),d=ev?num(a.netDebt):0
 const spread=q(.75)-q(.25)
 return {valid,invalid,outliers:valid.filter(v=>v<q(.25)-1.5*spread||v>q(.75)+1.5*spread),mean:mean(valid),median:q(.5),perShare:[.25,.5,.75].map(p=>(x*q(p)-d)/s)}
}
function dividend(a){
 const divs=nums(a.dividends),price=positive(a.price),d=divs[divs.length-1]
 need(divs.every(x=>x>=0));let out={yield:d/price,total:d*positive(a.quantity??1),growth:divs.slice(1).map((x,i)=>divs[i]?x/divs[i]-1:null)}
 if(a.eps>0)out.payout=d/positive(a.eps)
 if(a.discount!=null){const r=num(a.discount),g=num(a.growth);need(r>g&&g>-1);out.ddm=d*(1+g)/(r-g)}
 if(a.prices){const v=nums(a.prices);need(v.length===divs.length);out.reinvested=divs.reduce((q,d,j)=>q*(1+d/positive(v[j])),positive(a.quantity??1))}
 if(a.payments)out.receipts=list(a.payments).map(z=>{need(day(z.pay)>=day(z.ex));return {date:z.pay,amount:num(z.quantity)*num(z.dps)}})
 return out
}
export function value(name,a){
 if(name==='calculate_valuation_metrics')return metrics(a)
 if(name==='value_dcf')return valuation(a)
 if(name==='value_comparables')return comparables(a)
 return dividend(a)
}
function bond(a){
 const face=positive(a.face??100),freq=count(a.frequency??1,12),c=num(a.coupon)*face/freq
 need(12%freq===0&&c>=0)
 const start=day(a.settlement),end=day(a.maturity);need(end>start,'已到期')
 const dates=[]
 for(let i=0;i<=1200;i++){
  const t=month(end,-i*12/freq)
  dates.unshift(t);if(t<=start)break
 }
 need(dates[0]<=start)
 const accrued=(start-dates[0])/(dates[1]-dates[0]),interest=c*accrued,n=dates.length-1
 const flows=seq(n,i=>({date:iso(dates[i+1]),period:i+1-accrued,value:c+(i===n-1?face:0)}))
 function pv(rate){return sum(flows.map(f=>f.value/(1+rate/freq)**f.period))}
 const y=a.ytm!=null?num(a.ytm):solve(x=>pv(x)-positive(a.clean)-interest,-.25,5)
 need(y> -freq)
 const full=pv(y),clean=full-interest,dur=sum(flows.map(f=>f.value*f.period/freq/(1+y/freq)**f.period))/full,mod=dur/(1+y/freq)
 const convexity=sum(flows.map(f=>f.value*f.period*(f.period+1)/freq**2/(1+y/freq)**(f.period+2)))/full
 let out={basis:'规则付息，ACT/ACT，期末还本，不含提前赎回',ytm:y,full,clean,accrued:interest,currentYield:c*freq/positive(clean),duration:dur,modifiedDuration:mod,convexity,dv01:full*mod*.0001,flows}
 if(a.shock!=null){const z=y+num(a.shock);need(z>-freq);out.shocked=pv(z)}
 if(a.convertPrice!=null){
  need(a.termsDate&&day(a.termsDate)<=start,'须提供生效转股条款日期')
  out.conversionValue=face*positive(a.stockPrice)/positive(a.convertPrice)
  const p=positive(a.marketPrice);out.conversionPremium=p/out.conversionValue-1;out.bondPremium=p/clean-1;out.doubleLow=p+100*out.conversionPremium;out.warning='纯债价值按给定收益率。请核对强赎、回售、下修及阶梯票息，不能将两类价值相加'
 }
 return out
}
export function fixedIncome(a){
 if(!a.bonds)return bond(a)
 const items=list(a.bonds,1,100).map(bond),w=nums(a.weights)
 need(items.length===w.length&&w.every(x=>x>=0))
 return {items,duration:sum(items.map((x,j)=>w[j]*x.duration))/positive(sum(w))}
}
// Normal CDF approximation, absolute error below 8e-8.
function cdf(x){const a=Math.abs(x),k=1/(1+.2316419*a),q=Math.exp(-a*a/2)/Math.sqrt(2*Math.PI)*k*(.319381530+k*(-.356563782+k*(1.781477937+k*(-1.821255978+k*1.330274429))));return x>=0?1-q:q}
function price(a){
 const S=positive(a.spot),K=positive(a.strike),T=num(a.years),v=num(a.vol),r=num(a.rate),q=num(a.dividendYield??0),s=a.type==='call'?1:-1
 need(T>=0&&v>=0&&['call','put'].includes(a.type))
 const intrinsic=x=>Math.max(s*(x-K),0)
 if(T===0)return intrinsic(S)
 const h=v*Math.sqrt(T)
 if(a.american||a.steps){
  const n=count(a.steps??200,600),dt=T/n,u=Math.exp(v*Math.sqrt(dt)),d=1/u,p=(Math.exp((r-q)*dt)-d)/(u-d)
  need(p>=0&&p<=1,'二叉树参数不适用')
  const row=seq(n+1,i=>intrinsic(S*u**(2*i-n)))
  for(let j=n-1;j>=0;j--)for(let i=0;i<=j;i++)row[i]=Math.max(a.american?intrinsic(S*u**(2*i-j)):0,Math.exp(-r*dt)*(p*row[i+1]+(1-p)*row[i]))
  return row[0]
 }
 if(!v)return Math.max(s*(S*Math.exp(-q*T)-K*Math.exp(-r*T)),0)
 const d1=(Math.log(S/K)+(r-q+.5*v*v)*T)/h
 return s*(S*Math.exp(-q*T)*cdf(s*d1)-K*Math.exp(-r*T)*cdf(s*(d1-h)))
}
export function option(a,greeks){
 if(a.legs){
  let legs=list(a.legs,1,12);need(legs.every(l=>['call','put'].includes(l.type)&&positive(l.strike)&&num(l.premium)>=0&&num(l.size)!==0))
  const spots=[...new Set([0,...legs.map(l=>+l.strike)])].sort((x,y)=>x-y)
  const pnl=spots.map(x=>sum(legs.map(l=>l.size*(Math.max((l.type==='call'?1:-1)*(x-l.strike),0)-l.premium))))
  const slope=legs.reduce((v,l)=>v+(l.type==='call'?+l.size:0),0)
  return {spots,pnl,maxProfit:slope>0?'无限':Math.max(...pnl),minPnl:slope<0?'无限亏损':Math.min(...pnl),tailSlope:slope,basis:'相同标的与到期日，每份合约乘数计入 size'}
 }
 let out={price:price(a),method:a.american||a.steps?'CRR':'Black–Scholes',basis:'理论价，连续股息率'}
 out.breakEven=num(a.strike)+(a.type==='call'?1:-1)*num(a.premium??out.price)
 if(a.spots)out.prices=nums(a.spots).slice(0,100).map(spot=>price({...a,spot}))
 if(!greeks)return out
 const t=positive(a.years),h=positive(a.spot)*.001,v=positive(a.vol),dv=Math.min(.0001,v/2),theta=Math.min(t,1/365)
 const step=(key,x)=>price({...a,[key]:num(a[key])+x})
 const plus=step('spot',h),minus=step('spot',-h)
 Object.assign(out,{delta:(plus-minus)/(2*h),gamma:(plus-2*out.price+minus)/h**2,vega:(step('vol',dv)-step('vol',-dv))/(200*dv),rho:(step('rate',.0001)-step('rate',-.0001))*50,theta:step('years',-theta)-out.price,units:'Vega、Rho 每百分点，Theta 下一自然日或到期'})
 if(a.premium!=null)out.iv=solve(vol=>price({...a,vol})-positive(a.premium),a.american||a.steps?0.02:1e-6,5)
 return out
}

import {need,num,positive,count,list,nums,sum,mean,seq,round,day,iso,DAY,month,expression,decimalTotal} from './math.js'

export function solve(fn,lo,hi,tol=1e-10){
 let x=fn(lo),y=fn(hi)
 need(Number.isFinite(x)&&Number.isFinite(y)&&x*y<=0,'未括住有效解')
 if(!x)return lo;if(!y)return hi
 for(let i=0;i<120;i++){
  const m=(lo+hi)/2,z=num(fn(m))
  if(z===0||hi-lo<tol||m===lo||m===hi)return m
  if((x>0)===(z>0)){x=z;lo=m}else hi=m
 }
 throw new Error('数值未收敛')
}
// Sign-change brackets in log-rate space. Nonconventional streams may have tangencies.
function roots(fn,size){
 let v=[],last,lo
 const k=Math.min(1800,Math.floor(4000000/size));need(k>=120,'现金流太长，请按期合并')
 for(let i=0;i<=k;i++){
  const r=Math.expm1(-9+20*i/k),f=fn(r)
  if(Number.isFinite(f)&&Number.isFinite(last)&&last*f<=0){
   const z=solve(fn,lo,r,1e-13)
   if(!v.length||z-v[v.length-1]>1e-7)v.push(z)
  }
  lo=r;last=f
 }
 return v
}
export function fees(a){
 const amount=num(a.amount);need(amount>=0)
 let detail=list(a.rules,0,30).map(f=>{
  const rate=num(f.rate??0),fixed=num(f.fixed??0),min=num(f.min??0),max=num(f.max??1e30)
  need(rate>=0&&min>=0&&min<=max&&fixed>=0)
  const fee=num(expression('x*r+y',{x:a.amount,r:rate,y:fixed},false,16).value)
  return num(expression('x',{x:Math.max(min,Math.min(max,fee))},false,f.places??2).value)
 })
 return {detail,total:num(decimalTotal(detail)),net:amount-num(decimalTotal(detail))}
}
function prepare(a){
 const flows=list(a.flows),currency=flows[0].currency||a.currency||'未标明',m=new Map()
 for(let f of flows){
  need((f.currency||currency)===currency,'混合币种须先换算');day(f.date)
  const value=num(f.amount)
  if(f.kind)need((['buy','deposit','fee','tax'].includes(f.kind)&&value<=0)||(['sell','redeem','interest','dividend'].includes(f.kind)&&value>=0),'现金流方向错误')
  if(!m.has(f.date))m.set(f.date,[])
  m.get(f.date).push(f.amount)
 }
 const dates=[...m.keys()].sort()
 return {currency,dates,values:dates.map(d=>num(decimalTotal(m.get(d)))),flows:flows.length}
}
function returns(a){
 if(a.factors){
  let value=1,curve=nums(a.factors).map(r=>{need(r>=-1);return value*=1+r})
  return {twr:value-1,curve}
 }
 const qty=positive(a.quantity??1),p=positive(a.buy),base=num(a.entryFee??0),div=num(a.dividend??0),cost=num(a.exitFee??0)
 need(base>=0&&cost>=0)
 const invested=num(expression('p*q+f',{p,q:qty,f:base}).value),sale=num(a.sell);need(sale>=0)
 const pnl=num(expression('(s-p)*q+d-f-g',{s:sale,p,q:qty,d:div,f:base,g:cost}).value),r=pnl/invested
 let out={invested,pnl,return:r,breakEven:(invested+cost-div)/qty,status:a.realized?'已实现':'按估值日计价',logReturn:r>-1?Math.log1p(r):null}
 if(a.days||a.start){let n=positive(a.days??(day(a.end)-day(a.start))/DAY)
  if(r>=-1)out.cagr=(1+r)**(365/n)-1}
 return out
}
function cashflow(a){
 if(a.op&&['pv','fv','pmt','rate','nper'].includes(a.op)){
  let v=num(a.pv??0),z=num(a.fv??0),p=num(a.pmt??0),k=a.due?1:0,n=a.op==='nper'?0:count(a.periods,12000),r=a.op==='rate'?0:num(a.rate)
  need(r>-1)
  const ann=(r,n)=>(1+k*r)*(r===0?n:Math.expm1(n*Math.log1p(r))/r)
  const f=(r,n)=>v*(1+r)**n+p*ann(r,n)+z
  if(a.op==='rate'){need(v||p||z);let rates=roots(x=>f(x,n),1);need(rates.length>0,'区间无可识别解');return {rates,warning:rates.length>1?'存在多解':''}}
  if(a.op==='nper'){let ratio=(p*(1+r*k)-r*z)/(v*r+p*(1+r*k));let res=r?Math.log(positive(ratio))/Math.log1p(r):-(v+z)/p;return {periods:positive(res)}}
  if(a.op==='pmt')return {payment:-(v*(1+r)**n+z)/ann(r,n)}
  if(a.op==='pv')return {present:-(p*ann(r,n)+z)/(1+r)**n}
  return {future:-(v*(1+r)**n+p*ann(r,n))}
 }
 let {values,dates}=a.flows?prepare(a):a
 const c=nums(values,2),n=c.length
 let ts=seq(n,i=>i)
 if(dates){need(dates.length===n);ts=dates.map(x=>(day(x)-day(dates[0]))/DAY);need(ts.every((x,i)=>!i||x>ts[i-1]),'日期须递增，同日请合并');ts=ts.map(z=>z/365)}
 const npv=r=>{let v=0;for(let j=0;j<n;j++)v+=c[j]/(1+r)**ts[j];return v}
 const payback=r=>{let s=0;for(let i=0;i<n;i++){s+=c[i]/(1+r)**ts[i];if(s>=0)return ts[i]}return null}
 const out={n,period:dates?'ACT/365':'期，第一笔在期初',payback:payback(0)}
 if(a.rate!=null){
  const r=num(a.rate);need(r>-1)
  out[dates?'xnpv':'npv']=npv(r);out.discountedPayback=payback(r)
 }
 const rates=c.some(x=>x>0)&&c.some(x=>x<0)?roots(npv,n):[]
 out[dates?'xirr':'irr']=rates
 if(rates.length!==1||c.slice(1).some(x=>x<0))out.warning='扫描区间 exp(-9)−1 至 exp(11)−1，可能存在多解或无解，切根可能遗漏'
 if(a.financeRate!=null||a.reinvestRate!=null){
  const rf=num(a.financeRate),rr=num(a.reinvestRate),h=ts[n-1];need(rf>-1&&rr>-1)
  const pos=sum(c.map((v,j)=>Math.max(0,v)*(1+rr)**(h-ts[j]))),neg=sum(c.map((v,j)=>-Math.min(0,v)/(1+rf)**ts[j]))
  out.mirr=(positive(pos)/positive(neg))**(1/h)-1
 }
 if(a.rates)out.sensitivity=nums(a.rates).map(r=>{need(r>-1);return npv(r)})
 return out
}
function dca(a){
 const p=positive(a.payment),r=a.prices?0:num(a.rate),prices=a.prices?nums(a.prices,2):seq(count(a.periods,12000)+1,i=>(1+r)**i)
 const n=prices.length-1,fee=num(a.fee??0);need(r>-1&&fee>=0&&fee<p&&prices.every(x=>x>0))
 const dividends=a.dividends?nums(a.dividends):prices.map(()=>0);need(prices.length===dividends.length)
 let units=0,cash=0,lump=(p*n-fee)/prices[0],lumpCash=0,curve=[]
 for(let j=0;j<=n;j++){
  if(a.reinvest){units*=1+dividends[j]/prices[j];lump*=1+dividends[j]/prices[j]}else{cash+=units*dividends[j];lumpCash+=lump*dividends[j]}
  if(a.due?j<n:j>0)units+=(p-fee)/prices[j]
  curve.push(units*prices[j]+cash)
 }
 const final=curve[n],out={mode:a.prices?'历史价格，含起点和终点':'假设情景',invested:n*p,final,return:final/(n*p)-1,lumpSum:lump*prices[n]+lumpCash,curve}
 if(a.prices)Object.assign(out,{units,averageCost:n*p/units})
 if(a.dates){need(a.dates.length===n+1);const c=prices.map((_,j)=>(a.due?j<n:j>0)?-p:0);c[n]+=final
  if(!a.reinvest&&a.dividends)throw Error('现金分红须按支付日另列现金流')
  out.xirr=cashflow({dates:a.dates,values:c}).xirr}
 return out
}
function loan(a){
 const capital=positive(a.principal),n=count(a.months,1200),rate=num(a.annualRate)
 need(rate>=0&&['equal','principal',undefined].includes(a.method))
 let balance=capital,rows=[],payment=0,part=capital/n,last=-1,interest=0
 const extra=a.extra||{},pre=num(extra.amount??0);need(pre>=0&&(!pre||count(extra.at,n)))
 const rates=a.rates?nums(a.rates):null;if(rates)need(rates.length===n)
 for(let j=1;j<=n&&balance>0;j++){
  const r=(rates?rates[j-1]:rate)/12;need(r>=0)
  if(last!==r){payment=r?balance*r/(1-(1+r)**(j-1-n)):balance/(n-j+1);last=r}
  const fee=round(balance*r,2),v=j===n?balance:Math.min(balance,round(a.method==='principal'?part:payment-fee,2))
  need(v>=0,'还款精度不足');let more=extra.at===j?Math.min(balance-v,pre):0
  balance=round(balance-v-more,2);interest+=fee
  rows.push({month:j,principal:v,interest:fee,extra:more,payment:round(v+fee+more,2),balance})
  if(more&&extra.mode!=='shorten'){last=-1;part=balance/(n-j)}
 }
 return {monthly:rows[0].payment,months:rows.length,interest:round(interest,2),total:round(interest+capital,2),rows}
}
export function financial(name,a){
 if(name==='calculate_costs')return fees(a)
 if(name==='prepare_cashflows')return prepare(a)
 if(name==='calculate_return')return returns(a)
 if(name==='analyze_cashflow')return cashflow(a)
 if(name==='calculate_dca')return dca(a)
 if(name==='calculate_loan')return loan(a)
 const basic=loan({...a,extra:null}),revised=loan(a),fee=num(a.fee??0),penalty=num(a.penalty??0)
 need(fee>=0&&penalty>=0)
 const c=[positive(num(a.principal)-fee),...revised.rows.map(r=>-r.payment-(r.month===a.extra?.at?penalty:0))]
 const rates=cashflow({values:c}).irr
 return {...revised,savings:round(basic.interest-revised.interest-penalty,2),effectiveAnnual:rates.map(x=>(1+x)**12-1)}
}

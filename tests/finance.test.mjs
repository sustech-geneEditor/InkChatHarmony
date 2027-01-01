import test from 'node:test'
import assert from 'node:assert/strict'
import {run,lookup,evaluate,edited,revisedDCF,institutions} from '../entry/src/main/ets/core/finance/engine.js'
import {endpoints,market} from '../entry/src/main/ets/core/finance/market.js'
import {setup,settle} from './file-fixtures.mjs'
import {deliver} from './harness.mjs'

function near(a,b,epsilon=1e-8){assert(Number.isFinite(+a)&&Math.abs(+a-b)<=epsilon*Math.max(1,Math.abs(b)),String(a)+' vs '+b)}
const calc=(expression,extra)=>run('calculate_expression',{expression,...extra}).value
const pv=(values,rate)=>values.reduceRight((a,v)=>a/(1+rate)+v,0)
const cash=a=>run('analyze_cashflow',a)
const dcf={discount:.1,terminalGrowth:.02,shares:10,netDebt:20,flows:[10,20,30]}
const opt={type:'call',spot:100,strike:100,years:1,rate:.05,vol:.2}
const bond={settlement:'2025-01-01',maturity:'2030-01-01',coupon:.03,ytm:.04}
const args=a=>({params:JSON.stringify(a)})
const sample=(n,fn)=>Array.from({length:n},(_,j)=>fn(j))
const bars=sample(18,i=>({date:'2025-01-'+String(i+1).padStart(2,'0'),open:100+i,close:101+i,high:102+i,low:99+i,volume:10000}))
const data=(price=11,date='2026-06-26')=>[JSON.stringify({data:{sz300750:{day:[[date,'10','11','20','8','125']]}}}),JSON.stringify([{day:date,open:'10',close:String(price),high:'20',low:'8',volume:'12500'}])]
const now=Date.parse('2026-06-26T08:00Z')
const code='sz300750'
const quote=(p={},b=data(),t=now)=>market({code,...p},b,t)
const held={trades:[{side:'buy',code,price:10,units:100},{side:'buy',code,price:20,units:100},{side:'sell',code,price:21,units:100}],prices:{[code]:20}}
const check=(label,fn)=>test('3.4 '+label,fn)

check('30 registered contracts',()=>assert.equal(new Set(JSON.parse(lookup('math,table,cash,value,portfolio,bond,loan,option,series,market',true)).map(d=>d.name)).size,31))
check('0.1 + 0.2',()=>assert.equal(calc('0.1+0.2'),'0.3'))
check('5y compounding',()=>near(cash({op:'fv',pv:-100000,periods:5,rate:.03}).future,115927.41,1e-7))
check('DCA ordinary annuity',()=>near(run('calculate_dca',{payment:1000,periods:12,rate:.01}).final,12682.50,1e-6))
check('drawdown and recovery',()=>{const r=run('calculate_risk',{values:[100,120,90,119,121]});near(r.maxDrawdown,.25);assert.equal(r.recovery,4)})
check('single IRR',()=>near(cash({values:[-100,110]}).irr[0],.1))
check('multiple IRRs',()=>{const r=cash({values:[-100,230,-132]}).irr;assert.equal(r.length,2);near(r[0],.1);near(r[1],.2)})
check('no IRR',()=>assert.deepEqual(cash({values:[1,3]}).irr,[]))
check('equal WACC and g',()=>assert.throws(()=>run('value_dcf',{...dcf,discount:.02})))
check('360 months',()=>near(run('calculate_loan',{principal:100000,annualRate:.036,months:360}).monthly,454.65))
for(const expr of ['1/0','0/0','process.exit()','eval(0)','a.b','{}','5+','1+2)','√','1e99999','Math.pow(3,4)','1[0]','"hi"','x=1','(-1','3;4','sqrt(-2)','log(0)','constructor','undefined','x+y','1/*0*/2']){
 check('reject expression '+expr,()=>assert.throws(()=>calc(expr)))
}
for(const [from,to,factor] of [['m','km',.001],['km','cm',1e5],['s','ms',1000],['KiB','B',1024],['MB','B',1e6],['MiB','B',1048576],['亿元','万元',1e4],['kWh','J',36e5],['MHz','Hz',1e6],['h','s',3600],['%','bp',100],['B','bit',8],['km/h','m/s',1/3.6],['mA','A',.001],['mV','V',.001],['kΩ','Ω',1000],['ha','m2',1e4],['atm','Pa',101325],['kg','g',1000],['L','mL',1000],['GHz','MHz',1000]]){
 for(const value of [0,.123,11000])check(from+' to '+to+' '+value,()=>near(run('convert_units',{from,to,value}).value,value*factor))
}
for(const [start,date] of [['2024-01-31','2024-02-29'],['2023-01-31','2023-02-28'],['2024-12-31','2025-01-31'],['2026-05-31','2026-06-30']]){
 check('month end '+start,()=>assert.equal(run('calculate_dates',{start,unit:'month'}).date,date))
}
for(const [from,to] of [['kg','m'],['元','km'],['h','ms2'],['F','V'],['B','J'],['EUR','USD']]){
 check('incompatible '+from,()=>assert.throws(()=>run('convert_units',{from,to,value:1})))
}
for(const n of [1,2,3,5,7,10,12,24,36,60,120,240,360]){
 for(const rate of [0,.0001,.003,.01]){
  check('amortization '+n+' '+rate,()=>{
   const v=run('calculate_loan',{months:n,principal:100000,annualRate:rate*12})
   near(v.monthly,100000/sample(n,i=>1/(1+rate)**(i+1)).reduce((s,x)=>s+x),.00002)
   near(v.rows.at(-1).balance,0)
   near(v.rows.reduce((s,x)=>s+x.principal,0),100000)
  })
  check('annuity due '+n+' '+rate,()=>{
   const total=sample(n,i=>1100*(1+rate)**(i+1)).reduce((s,x)=>s+x)
   near(run('calculate_dca',{payment:1100,periods:n,rate,due:true}).final,total)
   near(cash({op:'fv',pmt:-1100,periods:n,rate,due:true}).future,total)
  })
 }
}
for(const r of [-.03,0,.005,.04,.1,.15]){
 for(const n of [1,2,3,5,10,12,20]){
  check('discounted cash '+r+' '+n,()=>{
   const values=[-100,...sample(n,i=>10+i*3)]
   near(cash({values,rate:r}).npv,pv(values,r))
   near(cash({values:[-100,...new Array(n-1).fill(0),100*(1+r)**n]}).irr[0],r)
  })
  check('bond yield '+r+' '+n,()=>{
   const a={...bond,ytm:r,maturity:(2025+n)+'-01-01'}
   const b=run('calculate_bond',a)
   near(b.full,pv([0,...sample(n,j=>j+1===n?103:3)],r))
   near(run('analyze_bond_risk',{...a,ytm:undefined,clean:b.clean}).ytm,r,1e-7)
   near(b.dv01,(run('calculate_bond',{...a,ytm:r-.0001}).full-run('calculate_bond',{...a,ytm:r+.0001}).full)/2,1e-5)
  })
 }
}
for(const discount of [.04,.06,.08,.1,.12,.2])for(const g of [-.02,0,.01,.02,.03,.04,.05]){
 check('terminal sensitivity '+discount+' '+g,()=>{
  const a={...dcf,discount,terminalGrowth:g}
  if(g>=discount)return assert.throws(()=>run('value_dcf',a))
  const v=run('value_dcf',a)
  near(v.perShare,(pv([0,10,20,30+30*(1+g)/(discount-g)],discount)-20)/10)
  near(v.matrix[2][2],v.perShare)
  near(v.matrix[1][2]>v.perShare,1)
 })
}
for(const spot of [60,75,90,100,110,120,145])for(const vol of [.1,.2,.35,.6])for(const years of [.25,1,2]){
 check('put call parity '+spot+' '+vol+' '+years,()=>{
  const a={...opt,spot,vol,years}
  const c=run('analyze_option_greeks',a),p=run('analyze_option_greeks',{...a,type:'put'})
  near(c.price-p.price,spot-a.strike*Math.exp(-a.rate*years),1e-6)
  near(c.delta-p.delta,1,.0001)
  near(c.gamma,p.gamma,.00001)
 })
}
for(const n of [3,5,10,24,100,1000,10000]){
 const x=sample(n,i=>i+1)
 for(const scale of [-3,-.5,.2,1,3]){
  check('regression '+n+' '+scale,()=>{
   const a=run('analyze_relationship',{x,y:x.map(v=>v*scale+12)})
   near(a.slopes[0],scale);near(a.intercept,12);near(a.r2,1);near(a.spearman,Math.sign(scale))
  })
 }
 check('moments '+n,()=>{
  const a=run('analyze_statistics',{values:x})
  near(a.average,(n+1)/2);near(a.median,(n+1)/2);near(a.populationVariance,(n**2-1)/12)
 })
 check('group all cells '+n,()=>{
  const out=run('query_table',{rows:x.map(A=>({A})),field:'A',filters:[{field:'A',op:'gt',value:1}]})
  near(out.groups[0].sum,n*(n+1)/2-1)
 })
}
for(const factor of [.9,.95,1,1.1,1.25]){
 for(const n of [2,3,4,8,13]){
  check('portfolio '+factor+' '+n,()=>{
   const a=run('analyze_portfolio',{returns:Array(n).fill(factor-1),frequency:n})
   near(a.twr,factor**n-1);near(a.annualized,a.twr);near(a.maxDrawdown,Math.max(0,1-factor**n))
  })
 }
}
for(const strategy of ['hold','sma','dual','dca','rsi','breakout','rebalance']){
 check('order delay '+strategy,()=>{
  const a=run('backtest_strategy',{bars,strategy,capital:1e6,payment:20000,interval:4,slow:5,target:.8})
  for(const t of a.trades){assert(t.signal<t.date);assert.equal(t.price,bars.find(b=>b.date===t.date).open)}
  assert.equal(a.curve.length,bars.length)
 })
}
for(const block of [{suspended:true},{volume:0},{limitUp:true},{open:null},{upper:101}]){
 check('blocked '+JSON.stringify(block),()=>{
  const v=run('backtest_strategy',{capital:20000,bars:bars.map((b,i)=>i===1?{...b,...block}:b)})
  assert.equal(v.trades[0].date,bars[2].date);assert.equal(v.blocked,1)
 })
}
for(const code of ['http://example.com','sz300750/api','sz300750?extra=9','sz300750\n','0','000001','szABC123','hk000000','sh300750','sz600000','US123456','sz300750,day,,,1,','/../','sh123']){
 check('reject quote target '+JSON.stringify(code),()=>assert.throws(()=>endpoints({code})))
}
check('decimal cost minimum',()=>near(run('calculate_costs',{amount:2500,rules:[{rate:.001,min:5},{rate:.0005}]}).total,6.25))
check('reverse verification',()=>assert(run('validate_calculation',{expression:'7*8',expected:56}).passed))
check('aggregate dates',()=>near(run('prepare_cashflows',{flows:[{date:'2025-01-01',amount:'0.1'},{date:'2025-01-01',amount:'0.2'}]}).values[0],.3))
check('dividend net return',()=>near(run('calculate_return',{buy:10,sell:11,quantity:100,entryFee:5,exitFee:5,dividend:10}).return,100/1005))
check('discounted dividend',()=>near(run('analyze_dividend',{dividends:[1,2],price:20,growth:.02,discount:.1}).ddm,25.5))
check('bank ratios',()=>near(run('calculate_valuation_metrics',{price:5,shares:100,equity:1000}).pb,.5))
check('comparable dates',()=>assert.throws(()=>run('value_comparables',{basis:'2026',peers:[{multiple:10,basis:'2025'},{multiple:18,basis:'2026'}],metric:'pe',base:100,shares:3})))
check('financing cost',()=>near(run('analyze_financing',{principal:12000,annualRate:0,months:12}).effectiveAnnual[0],0))
check('BS reference',()=>near(run('price_option',opt).price,10.45058,.00001))
check('IV pricing inversion',()=>near(run('analyze_option_greeks',{...opt,premium:10.45058}).iv,.2,.00001))
check('indicator slope',()=>near(run('analyze_price_series',{bars}).latest.slope,1))
check('FIFO vs weighted',()=>{const a=run('analyze_holdings',held),b=run('analyze_holdings',{...held,method:'fifo'});near(a.pnl,b.pnl);near(a.realized,600);near(b.realized,1100)})
check('rebalance limited by fees',()=>{const a=run('rebalance_portfolio',{cash:1000,positions:[{price:10,units:0,target:1,lot:10}],buyFees:[{fixed:5}]});near(a.cash,95)})
check('histogram all points',()=>assert.equal(run('make_chart_data',{kind:'histogram',values:[2,2,3,8]}).series[0].reduce((s,x)=>s+x),4))
check('two quote sources',()=>assert.equal(quote().status,'交叉核实'))
check('missing quote',()=>assert.equal(quote({},['','']).status,'缺少数据'))
check('one quote',()=>assert.equal(quote({},[data()[0],'']).status,'待核实'))
check('price mismatch',()=>assert.equal(quote({},data(12)).close,undefined))
check('date mismatch',()=>assert.equal(quote({},[data()[0],data(11,'2026-06-18')[1]]).status,'来源冲突'))
check('intraday blocks today',()=>assert.equal(quote({},data(),now-7200000).close,undefined))
check('nontrading cutoff',()=>assert.equal(quote({},data(),now+86400000).date,'2026-06-26'))
check('stock volume normalized',()=>near(quote({kind:'history'}).bars[0].volume,12500))
check('reference not transferable',()=>assert.match(edited('analyze_statistics','{"ref":"D2"}'),/引用/))
check('unusable formula',()=>assert.match(evaluate('query_table','{"id":"A1","range":"A1:A1"}','','1\tA1=缺少缓存|公式="foo"',[],[],now),/无缓存/))

check('Responses math, citation, recalc and same-thread follow-up',async t=>{
 const {send,call,reply,p,db,x}=await setup(t)
 const first=await send('计算 10 万按 3% 复利五年')
 assert(first.payload.tools.some(v=>v.name==='analyze_cashflow'))
 assert(!first.payload.tools.some(v=>v.name==='get_market_data'))
 const follow=await call('analyze_cashflow',args({pv:-100000,periods:5,rate:.03,op:'fv'}))
 assert.match(follow.payload.input.at(-1).output,/115927/)
 await reply('终值约十一万 [C1]，未登记 [C7]。')
 const turn=p.turns.at(-1)
 assert.equal(turn.calculations.length,1)
 assert.equal(p.financeLinks(turn).length,1)
 assert.equal(db.readTurns(p.current).at(-1).calculations[0].id,'C1')
 p.keepCalculation(turn,1,await x.recalculate('analyze_cashflow','{"pv":-100000,"periods":5,"rate":0.05,"op":"fv"}'))
 assert.equal(db.readTurns(p.current).at(-1).calculations.length,2)
 const next=await send('改成四年呢？')
 assert.match(next.payload.instructions,/0.05/)
 await reply('ok')
 p.newChat()
 const other=await send('改成五年呢？')
 assert.doesNotMatch(JSON.stringify(other.payload),/100000/)
 await reply('ok')
})
check('Chat Completions standalone opted-in calculator',async t=>{
 const {p,send,last}=await setup(t,{responses:false})
 p.fileSettings();p.changeFeature(2,'accepted');p.saveFeatures()
 const first=await send('0.1 + 0.2 等于多少？')
 assert(first.payload.tools.some(v=>v.function.name==='calculate_expression'))
 const tool={type:'function',id:'z',function:{name:'calculate_expression',arguments:JSON.stringify(args({expression:'0.1+0.2'}))}}
 await deliver(first,JSON.stringify({choices:[{message:{tool_calls:[tool]},finish_reason:'tool_calls'}]}));await settle()
 assert.equal(last().payload.messages.at(-1).tool_call_id,'z')
 assert.match(last().payload.messages.at(-1).content,/0.3/)
 await deliver(last(),JSON.stringify({choices:[{message:{content:'0.3 [C1]'},finish_reason:'stop'}]}));await settle()
 assert.equal(p.turns.at(-1).calculations[0].id,'C1')
})
check('chat protocol unknown supports no tools',async t=>{
 const {send}=await setup(t,{responses:false})
 assert(!((await send('帮我计算 4 + 8')).payload.tools))
})
check('read 10000-row CSV via opaque D1 without leaking raw rows',async t=>{
 const {send,add,call,reply,p,last}=await setup(t)
 await add('实验.csv','行,测量\n'+sample(10000,i=>String(i+1)+','+(i+1)).join('\n'))
 await send('分析统计平均值')
 const id=p.tasks.state(p.current).active.files.cards[0].meta.sheets[0].name
 await call('query_table',args({id:'A1',sheet:id,range:'A2:B10001',field:'B'}))
 for(let i=0;i<100 && !p.tasks.state(p.current).active?.runner?.calc.cards.length;i++) await new Promise(r=>setTimeout(r,5))
 await settle()
 const a=last()
 const message=a.payload.input.at(-1).output
 assert.match(message,/5000.5/);assert.match(message,/ref=D1/);assert.doesNotMatch(message,/_row/)
 const b=await call('analyze_statistics',args({ref:'D1',field:'B'}),'stats')
 assert.match(b.payload.input.at(-1).output,/50005000/)
 await reply('均值 [C2]，来源 [F1]')
 assert.equal(p.turns.at(-1).calculations.length,2)
})
check('market issuer only, no key or holding size, reuse checked snapshot',async t=>{
 const {x,send,call,reply,p}=await setup(t,{web:true})
 let visits=0
 x.publicGet=(url,options)=>{
  assert(!options.header);assert.equal(options.maxRedirects,0)
  assert(!url.includes('2379'));assert(!url.includes('99.25'));assert(url.includes(code))
  return data()[visits++]
 }
 const first=await send('我的持仓 2379 股，成本99.25，查 sz300750 收盘价')
 assert(first.payload.tools.some(d=>d.name==='get_market_data'))
 const result=await call('get_market_data',args({code,kind:'close'}))
 assert.match(result.payload.input.at(-1).output,/交叉核实/)
 await call('get_market_data',args({code,kind:'close'}),'retry')
 assert.equal(visits,2)
 await reply('见 [M1]')
 assert.equal(p.turns.at(-1).calculations[0].links.length,2)
})
check('user offline overrides both routes',async t=>{
 const {send,reply}=await setup(t,{web:true})
 const first=await send('不要联网，算一下股票复利')
 assert(first.payload.tools.every(d=>!['get_market_data','search_web'].includes(d.name)))
 await reply('ok')
})
check('independent context review excludes chat and records baseline',async t=>{
 const {send,call,reply,last,p}=await setup(t)
 await send('帮我给公司估值，以下是假设情景，私人标记redbird')
 await call('value_dcf',args(dcf))
 assert.match(JSON.stringify(last().payload),/反方复核/)
 assert.doesNotMatch(JSON.stringify(last().payload),/redbird/)
 await reply('终值比重较高')
 assert.match(JSON.stringify(last().payload),/终值比重较高/)
 await reply('假设估值 [C1]')
 assert.match(p.turns.at(-1).content,/同模型反方复核/)
})
check('offline cancellation cannot admit a late quote',async t=>{
 const {send,x,p,m,call}=await setup(t,{web:true})
 let release
 x.publicGet=()=>new Promise(r=>{release=r})
 await send('股票 sz300750 收盘价')
 await call('get_market_data',args({code}))
 m.stop(p.current,'stop')
 release(data()[0]);await settle()
 assert.equal(x.requests.length,1)
})
for(const [start,expected] of [['2026-06-18','2026-06-22'],['2026-09-30','2026-10-08'],['2026-12-31','2027-01-04'],['2027-02-04','2027-02-15']]){
 check('exchange calendar '+start,()=>assert.equal(run('calculate_dates',{start,unit:'trading'}).date,expected))
}
check('calendar cannot extrapolate',()=>assert.throws(()=>run('calculate_dates',{start:'2028-01-03',unit:'trading'})))
check('bar on exchange holiday',()=>assert.equal(quote({},data(11,'2026-06-19')).status,'缺少数据'))
check('history passes prices, not raw returns',()=>{
 const history={code,date:'2026-06-18',bars:[100,110,99,108.9].map((close,i)=>({date:'2026-06-'+(15+i),close}))}
 const result=JSON.parse(evaluate('calculate_risk','{"ref":"D1"}',JSON.stringify(history),'',[],[],now))
 const output=JSON.parse(result.summary)
 near(output.twr,.089);near(output.maxDrawdown,.1)
 assert.equal(output.sharpe,null)
 assert.deepEqual(output.dateRange,['2026-06-15','2026-06-18'])
 assert.match(output.warning,/不复权/)
})
check('single-source quote cannot feed a price reference',()=>{
 const result=JSON.parse(evaluate('get_market_data',JSON.stringify({code}),'','',[data()[0],''],[],now))
 assert.equal(result.card.status,'待核实');assert.equal(result.data,'')
})
check('fund identity must match requested nav',()=>{
 const body='<div id="net-today">2.2428</div><span class="nav-update">2026-06-18</span>var fundCode = "110022"; 159915'
 assert.equal(market({code:'159915',kind:'nav'},[body,''],now).status,'缺少数据')
 assert.equal(market({code:'110022',kind:'nav'},[body,''],now).nav,2.2428)
})
check('DCF cases and parameter guardrails',()=>{
 const value=run('value_dcf',dcf)
 assert.equal(value.scenarios.length,3)
 near(value.scenarios[1].perShare,value.perShare)
 assert.match(value.scenarioBasis,/不代表独立经营预测/)
 assert.throws(()=>run('value_dcf',{...dcf,model:'fcfe',discountBasis:'wacc'}))
 const result=JSON.parse(edited('value_dcf',JSON.stringify(dcf)))
 assert.equal(result.card.grid.cells.length,5)
 const revised=JSON.parse(revisedDCF(JSON.stringify(dcf),.11,.03))
 near(run('value_dcf',revised).perShare,value.matrix[4][4])
 near(run('value_dcf',{...dcf,price:value.perShare,reverse:'discount',lower:.03,upper:.8}).implied,.1)
 assert.throws(()=>run('value_dcf',{...dcf,cashflowCurrency:'CNY',currency:'USD'}))
})
check('financial disclosure dates and annual values',()=>{
 const response=JSON.stringify({result:{data:[
  {SECURITY_CODE:'300750',REPORTDATE:'2025-12-31',NOTICE_DATE:'2026-03-20',TOTAL_OPERATE_INCOME:100},
  {SECURITY_CODE:'300750',REPORTDATE:'2026-06-30',NOTICE_DATE:'2026-07-25',TOTAL_OPERATE_INCOME:70}
 ]}})
 const value=market({code,kind:'report'},[response],Date.parse('2026-08-01T08:00Z'))
 assert.equal(value.status,'待核实');assert.equal(value.annual.length,1);assert.equal(value.latest.sales,70)
 assert.match(value.warning,/年内累计/)
})
check('deduplicate sources and expire old reports',()=>{
 const sources=['中信证券评级','中信证券研报','中金公司研报','中金研究评级','平安证券点评'].map((title,i)=>({title,id:'S'+(i+1),published:i===4?'2025-01-02':'2026-06-12'}))
 assert.equal(JSON.parse(institutions([JSON.stringify({sources})],now)).length,2)
})

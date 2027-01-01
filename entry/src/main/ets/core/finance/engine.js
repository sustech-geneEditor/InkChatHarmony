import {basic,need,num,iso,DAY,expression} from './math.js'
import {analyze} from './analysis.js'
import {financial} from './cash.js'
import {value,option,fixedIncome} from './value.js'
import {portfolio} from './portfolio.js'
import {market,endpoints} from './market.js'

const names=["calculate_expression","convert_units","calculate_dates","validate_calculation","query_table","analyze_statistics","analyze_relationship","make_chart_data","calculate_costs","prepare_cashflows","calculate_return","analyze_cashflow","calculate_dca","calculate_valuation_metrics","value_dcf","value_comparables","analyze_dividend","analyze_holdings","analyze_portfolio","calculate_risk","rebalance_portfolio","calculate_bond","analyze_bond_risk","calculate_loan","analyze_financing","price_option","analyze_option_greeks","analyze_price_series","backtest_strategy","get_market_data"]
const catalog=[
 ['表达式','expression,vars?,degrees?,places?','按括号和运算优先级逐步求值'],
 ['单位换算','value,from,to 外汇加 rate,date,source','原值 × 单位比例，温度计入零点差'],
 ['日期与周期','start,end? 或 unit:month/year/business/trading,step,n。内置上交所2025至2027，其他交易日需 sessions,coverFrom,coverTo。时区 op:zone,time,zone','区间不含起日，含止日'],
 ['验算','expression,vars?,expected,tolerance?','|结果 − 期望值| ≤ 容差'],
 ['查询表格','rows 或 id:A1,sheet,range(如 A2:C5000)，列用 A/B/C；field,group,filters:[{field,op:eq/ne/contains/gt/gte/lt/lte/empty,value}],sort,desc,unique,computed:表达式,dateFields,epoch:1904 可选','逐行筛选 → 分组 → 全量聚合'],
 ['描述统计','values 或 ref:D1,field，weights?,window?,lag?,q?,cumulative?','均值 = Σx/n，样本方差分母 n−1'],
 ['回归与相关','x,y 或 ref,xField,yField。more:额外列数组,degree:1到4,predict:预测向量','QR 最小二乘，R² = 1 − SSE/SST'],
 ['图表','kind:line/bar/stack/scatter/histogram/box/dual/return/drawdown/heatmap,values,series:其他序列数组,labels,x,unit','依次映射数据点，显示抽样不改变统计结果'],
 ['费用与税费','amount,rules:[{rate,fixed,min,max,places}] 所有费率须提供依据','逐项按金额 × 费率 + 固定费用，在上下限内结算'],
 ['整理现金流','flows:[{date,amount,currency,kind?}]','同日同币种净额合并，流出为负'],
 ['投资收益','buy,sell,quantity,entryFee,exitFee,dividend:总额,days 或 factors:分期收益数组','净收益 ÷ 含费投入'],
 ['现金流折现','values:从t0开始的现金流,dates?,rate?,financeRate?,reinvestRate?。或 op:pv/fv/pmt/rate/nper,pv,pmt,fv,rate,periods,due，初始付出为负','NPV = Σ CFₜ / (1+r)ᵗ，IRR 令 NPV 为零'],
 ['定投测算','payment,periods,rate:每期收益率 或 prices:含起点的价格序列,dates?,dividends?,reinvest?,fee?,due:期初默认否','逐期累计买入份额 × 末期价格 + 现金分红'],
 ['估值与财务比率','price,shares,period,profit,equity,sales,fcf,debt,cash,ebitda,avgEquity,ocf,capex,assets,liabilities','市值 = 股价 × 股本，PE = 市值 / 归母利润'],
 ['现金流估值','model:fcff或fcfe,shares,netDebt,discount,discountBasis:wacc或ke,terminalGrowth,flows:未来年度现金流 或 sales,years,growth,margin,tax,depreciation,capex,deltaNwc。scenarios:[{label,...覆盖参数}],reverse:growth/margin/fcfGrowth/discount,price,lower,upper,baseFcf,assumptions,sourceIds','预测现金流现值 + 终值现值，FCFF 扣净债务后除股本，FCFE 直接除股本'],
 ['可比估值','metric:pe/pb/ps/evEbitda/evSales,peers:[{name,basis,multiple}],basis:同日同口径,base,shares,netDebt','可比倍数分位数 × 指标基数，转换为每股价值'],
 ['股息与分红','dividends:逐年每股,price,quantity,eps,discount,growth,prices','DDM = D₁ / (股权成本 − 增速)'],
 ['持仓盈亏','trades:[{code,side:buy/sell/income,units,price,fee,sector,fx,date,amount}],prices:代码到现价的映射,method:fifo/average。表格可用 ref,columns:{code:A,price:B,units:C},priceRefs:[M1]','盈亏 = 现值 − 剩余成本 + 已实现盈亏 + 收入'],
 ['组合表现','returns 或 values:净值,flows:期末净流入,dates,frequency:年期数,rf,benchmark:同期收益,assets:资产收益矩阵,weights。行情历史用 ref，表格另需 field 和 inputType:price/return','时间加权收益 = ∏(1+r) − 1'],
 ['风险压力','returns,confidence,frequency,assets:各资产收益序列数组,weights,shocks:各情景各资产冲击矩阵。历史行情传 ref；表格另需 field 和 inputType:price/return','回撤 = 1 − 净值 / 历史峰值，ES 为尾部平均损失'],
 ['再平衡','cash,positions:[{code,units,price,target,lot}],threshold,buyFees,sellFees','按目标市值差先卖后买，约束整手和现金'],
 ['债券与转股','settlement,maturity,coupon,frequency,face,ytm 或 clean；可转债加 convertPrice,stockPrice,marketPrice,termsDate','全价 = 未来本息的折现值，净价 = 全价 − 应计利息'],
 ['债券利率风险','同债券，settlement,maturity,coupon,ytm,shock,frequency 或 bonds,weights','修正久期 = 麦考利久期 / (1+每期收益率)'],
 ['贷款月供','principal,months,annualRate,method:equal或principal,rates?,extra:{at,amount,mode:shorten或reduce}','按剩余本金逐月计息，金额按分结算'],
 ['融资成本','principal,months,annualRate,fee,penalty,extra:{at,amount,mode:shorten或reduce}','实际年利率 = (1 + 月度 IRR)¹² − 1'],
 ['期权定价','type:call/put,spot,strike,years,rate,vol,dividendYield,american,steps,spots 或 legs:[{type,strike,premium,size}]','欧式 Black–Scholes，提前行权用 CRR 树'],
 ['期权敏感性','type:call/put,spot,strike,years,rate,vol,premium?,dividendYield?,american?','有限差分求敏感性，按市场权利金反解隐含波动率'],
 ['技术指标','prices 或 bars:[{date,open,high,low,close,volume}],window,float','滚动窗口、指数平滑与对数收益波动'],
 ['策略回测','bars 或 ref:D1,capital,lot,slippage,buyFees,sellFees,strategy:hold/dca/sma/dual/rsi/breakout/rebalance 或 rules:策略数组,fast,slow,interval,payment,target,stop,take,splitAt','信号收盘后确定，下一可交易开盘执行，扣滑点及成本'],
 ['公开金融数据','code:sz300750/sh600000等带市场的代码,kind:close/history/report/nav,limit。财报默认5年，可传 years:10。净值仅用六位数字。只查公开证券，不接收网址','北京时间收盘后筛选，不复权。单位净值与场内收盘价分开']
]
const groups=['math','table','cash','value','portfolio','bond','loan','option','series','market']
const end=[4,8,13,17,21,23,25,27,29,30]
const patterns=[/计算|算一|多少|换算|求解|日期|相隔|[0-9)]\s*[+*/^×÷−-]|平方|开方|利率|数学|calculate/i,/统计|表格|回归|均值|中位数|相关|拟合|图表|数据分析|excel/i,/定投|收益|税费|复利|利息|理财|现金流|年化|手续费|irr|npv|投资|存款/i,/估值|市盈|分红|股息|年报|财报|每股|值多少钱|dcf|市值|市净|盈利/i,/组合|持仓|仓位|盈亏|回撤|再平衡|风险|夏普/,/债|久期|ytm/i,/贷|月供|还款|融资|首付/,/期权|波动率|希腊字母|行权/,/回测|均线|技术指标|布林|趋势|macd|rsi|kdj/i,/行情|[股债]|指数|收盘|基金|净值|ETF|[0-9]{6}|股价|市价|现价|财报|估值|值多少钱/i]
export function route(text){
 const found=groups.filter((x,i)=>patterns[i].test(text))
 return found.join(',')
}
export function lookup(selected,online){
 const visible=selected.split(',')
 const out=[]
 for(let i=0;i<30;i++){
  const group=groups[end.findIndex(j=>i<j)]
  if(!visible.includes(group)||!online&&i===29)continue
  out.push({name:names[i],title:catalog[i][0],hint:catalog[i][1]})
 }
 out.push({name:'select_calculation_tools',title:'按需加载计算工具',hint:'group 取 '+groups.slice(0,online?10:9).join('/')})
 return JSON.stringify(out)
}
export function argumentsFor(raw){
 const x=JSON.parse(raw),a=typeof x?.params==='string'?JSON.parse(x.params):x
 need(a&&typeof a==='object'&&!Array.isArray(a))
 return JSON.stringify(a)
}
export function sourceLinks(input){return endpoints(JSON.parse(input))}
function sheetRows(lines,a){
 const [from,to]=a.range.toUpperCase().split(':')
 const row=c=>Number(c.match(/\d+/)[0]),first=row(from),last=row(to||from)
 need(last-first<100000)
 const rows=Array.from({length:last-first+1},(_,i)=>({_row:first+i}))
 for(const line of lines.split('\n')){
  if(!line)continue
  const [n,...cells]=line.split('\t')
  for(const c of cells){
   const i=c.indexOf('='),col=c.slice(0,i).replace(/\d/g,''),raw=c.slice(i+1)
   need(/^[A-Z]{1,3}$/.test(col))
   if(!raw.startsWith('"'))need(!/^(缺少缓存|错误值)/.test(raw),'有错误值或无缓存公式，不能可靠计算')
   const v=raw.startsWith('"')?JSON.parse(raw):raw.split('|公式=')[0]
   rows[n-first][col]=v
  }
 }
 return rows
}
function mapData(a,d,name){
 const rows=d.rows||d.bars
 if(!rows){
  if(a.field&&Array.isArray(d[a.field]))a.values=d[a.field]
  else if(d.values){a.values=d.values;if(d.dates)a.dates=d.dates}
  else need(false,'引用没有所需序列')
  return
 }
 if(name==='query_table'){a.rows=rows;return}
 if(name==='analyze_holdings'||name==='rebalance_portfolio'){
  const data=rows.map(r=>{const item={side:'buy'};for(const k of ['side','units','code','price','fee','sector','fx','date','amount','target','lot'])if(a.columns?.[k])item[k]=r[a.columns[k]];return item})
  if(name==='analyze_holdings')a.trades=data;else a.positions=data
  return
 }
 if(name==='backtest_strategy'||name==='analyze_price_series'){
  if(name==='backtest_strategy'&&d.bars){
   need(d.currency!=='指数点','指数点位不能直接成交，请使用可交易基金')
   need(rows.every(b=>b.volume!=null),'缺少核实的成交量，无法回测')
   if(/^(sh11|sz12)/.test(d.code))a.asset='bond'
  }
  a.bars=rows;return
 }
 if(name==='analyze_relationship'){a.x=rows.map(r=>r[a.xField]);a.y=rows.map(r=>r[a.yField]);return}
 const values=rows.map(r=>r[a.field||'close'])
 if(name==='calculate_dca'){
  a.prices=values
  if(d.bars)a.dates=rows.map(b=>b.date)
 }else if(name==='calculate_risk'||name==='analyze_portfolio'){
  need(a.values==null&&a.returns==null&&a.flows==null,'引用时请勿混入其他收益或现金流')
  if(d.bars){
   need(!a.field||a.field==='close','历史行情按收盘价计算')
   a.values=values
   a.dates=rows.map(b=>b.date)
  }else{
   need(['price','return'].includes(a.inputType),'表格须指定 inputType: price 或 return')
   if(a.inputType==='price')a.values=values
   else a.returns=values
  }
 }
 else a.values=values
}
export function run(name,a){
 const i=names.indexOf(name)+1
 need(i>0&&i<30,'未注册工具')
 if(i<=4)return basic(name,a)
 if(i===5){
  if(a.computed||a.dateFields)for(const row of a.rows){
   if(a.computed)row.result=expression(a.computed,row).value
   for(const k of a.dateFields||[]){
    const n=num(row[k]);need(n>=0&&(a.epoch===1904||n!==60),'无效 Excel 日期')
    row[k]=iso((n-(a.epoch===1904?24107:n<60?25568:25569))*DAY)
   }
  }
 }
 if(i<=8)return analyze(name,a)
 if(i<=13||i===24||i===25)return financial(name,a)
 if(i<=17)return value(name,a)
 if(i===22||i===23)return fixedIncome(a)
 if(i===26||i===27)return option(a,i===27)
 return portfolio(name,a)
}
function compact(data,limit){
 let left=limit
 const s=JSON.stringify(data,(k,v)=>{
  if(typeof v==='number'){need(Number.isFinite(v),'计算溢出或结果未定义');return Number(v.toPrecision(13))}
  if(Array.isArray(v)&&v.length>12)return {count:v.length,first:v.slice(0,3),last:v.slice(-2)}
  if(typeof v==='string')return v.slice(0,350)
  if(--left<0)return undefined
  return v
 })
 return s.length<=12000?s:s.slice(0,11960)+'…（仅展示摘要）'
}
function plot(out){
 const series=out.series||[out.nav||out.curve||out.flows||out.pv||out.residuals||out.bars?.map(b=>b.close)||out.rows?.map(b=>b.balance??b.close)]
 if(!series[0]?.length||series.some(s=>s.some(v=>!Number.isFinite(v))))return undefined
 const n=series[0].length,m=Math.min(n,120)
 const sample=v=>Array.from({length:m},(_,i)=>v[Math.round(i*(n-1)/Math.max(1,m-1))])
 return {kind:out.kind||'line',series:series.slice(0,8).map(sample),labels:sample(out.labels||Array.from({length:n},(_,i)=>String(i+1))),x:out.x?sample(out.x):[],legend:out.legend||[],unit:out.unit||''}
}

// The only data crossing the taskpool boundary is serialized, account-scoped input.
export function evaluate(name,input,ref,lines,responses,priceRefs,now){
 try{
  const i=names.indexOf(name),a=JSON.parse(input)
  need(i>=0)
  if(a.id)need(name==='query_table'&&lines,'无可用的表格授权')
  const referenced=a.ref&&ref?JSON.parse(ref):null
  if(a.ref){need(referenced&&!a.id,'引用已失效或未经授权');mapData(a,referenced,name)}
  if(lines)a.rows=sheetRows(lines,a)
  if(priceRefs.length){
   a.prices={...a.prices}
   for(const raw of priceRefs){
    const item=JSON.parse(raw)
    need(item.status==='交叉核实'&&item.close&&item.currency==='CNY','未经交叉核实的价格不可计算')
    a.prices[item.code]=item.close
    a.prices[item.code.slice(2)]=item.close
   }
  }
  const out=i===29?market(a,responses,now):run(name,a)
  if(referenced?.bars){
   out.dateRange=[referenced.bars[0].date,referenced.date]
   out.warning=[out.warning,referenced.code+' 不复权价格，未补缺失交易日，分红送转会影响结果'].filter(Boolean).join(' · ')
  }
  const data=JSON.stringify(out,(k,v)=>{if(typeof v==='number')need(Number.isFinite(v),'数值超出范围');return v})
  need(data.length<12000000,'结果过大，请缩小范围')
  const card={name,title:catalog[i][0],formula:catalog[i][2],status:i===29?out.status:'成功',input:input.length<=6000?input:'',summary:compact(out,490),time:now,chart:plot(out),links:i===29?out.sources:[],basis:a.id?'授权表格 '+a.id+' '+a.sheet+' '+a.range:a.ref?'本轮数据 '+a.ref:i===29?'公开数据':'对话参数 / 模型假设',precision:i===0||i===8?'十进制定点，按参数舍入':'数值计算，摘要保留至多 13 位有效数字'}
  if(name==='value_dcf'){
   card.grid={rates:out.rates,growths:out.growths,cells:out.matrix.map(row=>row.map(x=>x==null?'—':Number(x.toPrecision(5)).toString()))}
  }
  if(card.chart&&JSON.stringify(card.chart).length>24000)delete card.chart
  if(name==='query_table')delete out.rows
  const summary=compact(out,230)
  const usable=i!==29||['官方数据','交叉核实'].includes(out.status)
  return JSON.stringify({card,summary,data:usable?data:''})
 }catch(e){return JSON.stringify({error:String(e.message||'输入错误').slice(0,120)})}
}
export function edited(name,input){
 return evaluate(name,input,'','',[],[],Date.now())
}

const labels={price:'价格',code:'代码',status:'核实状态',formula:'公式',days:'天数',date:'数据日期',kind:'类型',asOf:'取得时间',close:'收盘',nav:'净值',warning:'注意',unit:'单位',currency:'币种',value:'结果',precision:'精度',count:'数量',max:'最高',min:'最低',sum:'合计',average:'均值',median:'中位数',annualized:'年化',twr:'时间加权收益',return:'收益率',invested:'投入',final:'终值',pnl:'盈亏',breakEven:'盈亏平衡',perShare:'每股价值',equityValue:'权益价值',discount:'折现率',terminalGrowth:'永续增长率',terminalWeight:'终值占比',npv:'净现值',monthly:'首月还款',months:'期数（月）',interest:'利息',total:'合计',principal:'本金',annualRate:'年利率',expression:'表达式',time:'时间',cost:'成本',rate:'每期利率',periods:'期数',payment:'每期金额',shares:'股本',netDebt:'净债务',growth:'增长率',flows:'现金流',variables:'变量',model:'模型',maxDrawdown:'最大回撤',volatility:'年化波动率',curve:'曲线',matrix:'敏感性矩阵',sourceIds:'来源',assumptions:'预测依据',scenarios:'情景',profit:'利润',sales:'营业收入',eps:'每股收益',observations:'观测值',dateRange:'区间',sources:'来源',basis:'口径'}
const rates=['growth','rate','return','twr','annualized','annualRate','volatility','maxDrawdown','discount','terminalGrowth','terminalWeight','margin','yield']
export function revisedDCF(input,r,g){
 const a=JSON.parse(input)
 delete a.scenarios
 delete a.reverse
 return JSON.stringify({...a,discount:num(r),terminalGrowth:num(g)})
}
Object.assign(labels,{scenarioBasis:'情景依据',future:'终值',present:'现值',pv:'现值',fv:'终值',pmt:'每期支付',irr:'内部收益率',xirr:'年化内部收益率',period:'期间',terminal:'终值',pvTerminal:'终值现值',discountBasis:'折现口径',ev:'企业价值',projection:'年度预测',sharpe:'夏普比率',sortino:'索提诺比率',unavailable:'暂缺',code:'代码',cutoff:'查询截止日',adjustment:'复权',dateRange:'区间'})
export function readable(raw){
 try{
  const data=JSON.parse(raw)
  const top=['warning','date','close','nav','value','perShare','return','pnl','average','monthly','twr','npv','final','maxDrawdown']
  const priority=k=>top.includes(k)?top.indexOf(k):100
  return Object.keys(data).filter(k=>data[k]!==''&&k!=='sources'&&!(data.matrix&&['rates','matrix','growths'].includes(k))).sort((a,b)=>priority(a)-priority(b)).map(k=>{
   const v=data[k]
   if(k==='scenarios'&&Array.isArray(v)&&v.every(item=>typeof item?.perShare==='number'))return v.map(item=>(item.label||'情景')+'   '+Number(item.perShare.toPrecision(6))+' / 股').join('\n')
   return (labels[k]||k)+'   '+(typeof v==='number'&&rates.includes(k)?Number((v*100).toFixed(6))+'%':typeof v==='object'?JSON.stringify(v):v)
  }).join('\n')
 }catch{return raw}
}

// Count distinct reports, not search hits. Only metadata supplied by the
// search executor after the baseline was frozen can qualify a report.
export function institutions(packets,now){
 const seen=new Map(),urls=new Set()
 for(const raw of packets){
  const packet=JSON.parse(raw)
  for(const s of packet.sources||[]){
   const date=String(s.published||'').slice(0,10)
   if(!/^\d{4}-\d\d-\d\d$/.test(date)||!Number.isFinite(Date.parse(date)))continue
   const age=Date.parse(iso(now+28800000))-Date.parse(date)
   if(age<0||age>180*DAY)continue
   const title=String(s.title||'').replace(/\s/g,'')
   const names=title.match(/(?:中信建投|中信|华泰|招商|广发|国泰海通|国泰君安|海通|国金|申万宏源|兴业|东方|长江|中银|东吴|光大|中泰|平安|天风|国信|国海|国联民生|华创|浙商|西南|财通|中原|国盛|中邮|华安|信达|银河|开源|华福|华西|民生)证券|中金公司|中金研究/g)
   if(names?.length!==1||urls.has(s.id))continue
   const name=names[0].replace(/中金研究/,'中金公司').replace(/国泰君安|海通证券$|国泰海通证券/,(n)=>n==='海通证券'?'国泰海通证券':n).replace(/^国泰君安证券$/,'国泰海通证券')
   if(!/研报|研究|评级|目标价|预测|点评|深度|买入|增持|维持|首次覆盖/.test(title))continue
   urls.add(s.id)
   if(!seen.has(name)||date>seen.get(name).date)seen.set(name,{name,date,id:s.id})
  }
 }
 return JSON.stringify([...seen.values()])
}

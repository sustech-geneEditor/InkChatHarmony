// Offline numeric primitives. Decimal literals never pass through a binary float
// before fixed point operations. Transcendentals and solvers use IEEE binary64.
export function need(ok,reason='缺少参数或取值不适用'){if(!ok)throw new Error(reason)}
export function num(v){need(typeof v==='number'||(typeof v==='string'&&/^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(v.trim())),'需要有效数字');need(Number.isFinite(+v),'数值越界');return +v}
export function positive(v){v=num(v);need(v>0,'需要正数');return v}
export function count(v,max=10000,min=1){v=num(v);need(Number.isInteger(v)&&v>=min&&v<=max,'整数范围 '+min+' 至 '+max);return v}
export function list(v,min=1,max=100000){need(Array.isArray(v)&&v.length>=min&&v.length<=max,'数据量不符合要求 '+min+'–'+max);return v}
export const nums=(v,min=1)=>list(v,min).map(num)
export const sum=a=>{let t=0,e=0;for(const v of a){const y=v-e,n=t+y;e=(n-t)-y;t=n}return num(t)}
export const mean=a=>sum(list(a))/a.length
export const seq=(n,fn)=>Array.from({length:n},(_,i)=>fn(i))
export const round=(n,d=8)=>Number(num(n).toFixed(d))
const scale=BigInt('1000000000000000000000000'),zero=BigInt(0),one=BigInt(1)
const bound=BigInt(10)**BigInt(116)
function bounded(x){need(x<bound&&x> -bound,'十进制超出范围');return x}
function fixed(x){
 const s=String(x).trim(),m=s.match(/^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$/)
 need(m&&(m[2]||m[3])&&s.length<=130,'十进制格式错误')
 const n=24+Number(m[4]||0)-(m[3]||'').length
 need(Math.abs(n)<160,'小数精度超限')
 const a=BigInt(m[2]+(m[3]||''))*(m[1]==='-'?-one:one)
 const t=BigInt(10)**BigInt(Math.abs(n))
 need(n>=0||a%t===zero,'最多 24 位小数')
 return bounded(n<0?a/t:a*t)
}
function div(a,b){
 need(b!==zero,'除数不能为零')
 if(b<zero)return div(-a,-b)
 return bounded((a+(a<zero?-one:one)*(b/BigInt(2)))/b)
}
function fmt(x,d=24){
 const a=div(x,BigInt(10)**BigInt(24-d))
 let s=String(a<zero?-a:a).padStart(d+1,'0')
 return (a<zero?'-':'')+(d?(s.slice(0,-d)+'.'+s.slice(-d)).replace(/\.?0+$/,''):s)
}
export function decimalTotal(vals,places=12){return fmt(vals.reduce((a,v)=>bounded(a+fixed(v)),zero),places)}
export function expression(text,vars={},degrees=false,places=16){
 need(typeof text==='string'&&text.length<=1024,'表达式最多 1024 字符')
 const src=text.replace(/×/g,'*').replace(/÷/g,'/').replace(/−/g,'-').replace(/（/g,'(').replace(/）/g,')')
 const tok=src.match(/(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?|[a-z_][a-z_0-9]*|[^\s]/gi)||[]
 need(tok.length>0&&tok.length<=256,'表达式过长或为空')
 let pos=0,approx=false
 const angle=degrees?Math.PI/180:1
 const funcs={sqrt:Math.sqrt,abs:Math.abs,ln:Math.log,log:Math.log10,exp:Math.exp,sin:x=>Math.sin(x*angle),cos:x=>Math.cos(x*angle),tan:x=>{need(Math.abs(Math.cos(x*angle))>1e-14,'正切无定义');return Math.tan(x*angle)},asin:x=>Math.asin(x)/angle,acos:x=>Math.acos(x)/angle,atan:x=>Math.atan(x)/angle,round:Math.round,ceil:Math.ceil,floor:Math.floor}
 const fp=x=>{approx=true;need(Number.isFinite(x)&&Math.abs(x)<1e21,'函数无定义或超限');return fixed(x.toFixed(24))}
 function parse(min,depth){
  need(depth<40,'表达式嵌套过深')
  const a=tok[pos++];let x
  if(a==='+'||a==='-')x=parse(3,depth+1)*(a==='-'?-one:one)
  else if(a==='('){x=parse(1,depth+1);need(tok[pos++]===')','缺少右括号')}
  else if(a==='pi'||a==='π'||a==='e')x=fp(a==='e'?Math.E:Math.PI)
  else if(Object.prototype.hasOwnProperty.call(funcs,a)){
   need(tok[pos++]==='(');let y=parse(1,depth+1);need(tok[pos++]===')');x=fp(funcs[a](Number(fmt(y))))
  }else if(/^[a-zA-Z_]\w*$/.test(a||'')){need(Object.prototype.hasOwnProperty.call(vars,a),'未知变量或函数');x=fixed(vars[a])}
  else x=fixed(a)
  while(pos<tok.length){
   const op=tok[pos],prec=op==='+'||op==='-'?1:op==='*'||op==='/'?2:op==='^'?3:op==='%'?4:0
   if(prec<min)break
   pos++
   if(op==='%'){x=div(x,BigInt(100));continue}
   let y=parse(prec+(op==='^'?0:1),depth+1)
   if(op==='^'){
    let n=Number(fmt(y));need(Math.abs(n)<=10000,'指数过大')
    if(!Number.isInteger(n)){x=fp(Math.pow(Number(fmt(x)),n));continue}
    need(n!==0||x!==zero,'0^0 未定义')
    let z=scale
    if(n<0){x=div(scale*scale,x);n=-n}
    while(n){if(n%2)z=div(z*x,scale);n=Math.floor(n/2);if(n)x=div(x*x,scale)}
    x=z
   }else x=bounded(op==='+'?x+y:op==='-'?x-y:op==='*'?div(x*y,scale):div(x*scale,y))
  }
  return x
 }
 const value=parse(1,0);need(pos===tok.length,'无效运算符或缺少操作符')
 return {value:fmt(value,count(places,24,0)),precision:approx?'函数使用双精度近似':'十进制 24 位小数，四舍五入'}
}
const units=[
 {m:1,km:1000,cm:.01,mm:.001,um:1e-6,nm:1e-9,in:.0254,ft:.3048,mi:1609.344},
 {'m²':1,'km²':1e6,'cm²':1e-4,ha:1e4},{'m³':1,L:.001,mL:.000001,'cm³':.000001},
 {kg:1,g:.001,mg:1e-6,t:1000,lb:.45359237},{s:1,ms:.001,us:1e-6,ns:1e-9,min:60,h:3600,d:86400},
 {'m/s':1,'km/h':1/3.6,mph:.44704},{'m/s²':1,g0:9.80665},{N:1,kN:1e3,kgf:9.80665},
 {J:1,kJ:1e3,Wh:3600,kWh:36e5,cal:4.184,kcal:4184},{W:1,kW:1e3,mW:.001,MW:1e6},
 {Pa:1,kPa:1e3,MPa:1e6,bar:1e5,atm:101325,mmHg:133.322387415},
 {V:1,mV:.001,kV:1e3,uV:1e-6},{A:1,mA:.001,uA:1e-6},{Ω:1,kΩ:1e3,MΩ:1e6,mΩ:.001},
 {F:1,mF:.001,uF:1e-6,nF:1e-9,pF:1e-12},{H:1,mH:.001,uH:1e-6,nH:1e-9},
 {Hz:1,kHz:1e3,MHz:1e6,GHz:1e9,THz:1e12},{元:1,万元:1e4,亿元:1e8,分:.01},
 {'%':.01,bp:.0001,ratio:1},{bit:1,B:8,Byte:8},{bps:1,'bit/s':1,'B/s':8},{C:1,'°C':1,'°F':1,K:1}
]
for(const [i,s] of ['K','M','G','T','P'].entries()){
 const f=1000**(i+1),g=1024**(i+1)
 units[19][s+'B']=8*f;units[19][s+'iB']=8*g;units[19][s+'bit']=f
 units[20][s+'B/s']=8*f;units[20][s+'bps']=f;units[20][s+'iB/s']=8*g
}
function convert(a){
 const [from,to]=[a.from,a.to].map(x=>String(x).replace(/[μµ]/g,'u').replace(/ohm/i,'Ω').replace(/2$/,'²').replace(/3$/,'³').replace(/^kbps$/,'Kbps'))
 const group=units.find(g=>Object.keys(g).includes(from)&&Object.keys(g).includes(to))
 const v=num(a.value)
 if(!group){
  need(/^[A-Z]{3}$/.test(from)&&/^[A-Z]{3}$/.test(to)&&a.source&&day(a.date),'单位不兼容，外汇需汇率、日期、来源')
  return {value:round(v*positive(a.rate)),source:a.source,date:a.date,unit:to}
 }
 if(group.K){
  const k=from==='K'?v:273.15+(from==='°F'?(v-32)/1.8:v)
  need(k>=0,'温度低于绝对零度')
  return {value:round(to==='K'?k:to==='°F'?(k-273.15)*1.8+32:k-273.15),unit:to}
 }
 return {value:num(+(v*group[from]/group[to]).toPrecision(14)),factor:group[from]/group[to],unit:to}
}
export const iso=d=>new Date(d).toISOString().slice(0,10)
export const DAY=86400000
export function day(x){need(typeof x==='string'&&/^\d{4}-\d\d-\d\d$/.test(x)&&Number.isFinite(Date.parse(x))&&iso(Date.parse(x))===x,'需要有效日期 YYYY-MM-DD');return Date.parse(x)}
export function month(t,k){
 const d=new Date(t),last=new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth()+k+1,0))
 return Date.UTC(last.getUTCFullYear(),last.getUTCMonth(),Math.min(last.getUTCDate(),d.getUTCDate()))
}
// SSE annual holiday notices. Outside the verified window require a supplied calendar.
const closures=[
 [2025,101,101],[2025,128,204],[2025,404,406],[2025,501,505],[2025,531,602],[2025,1001,1008],
 [2026,101,103],[2026,215,223],[2026,404,406],[2026,501,505],[2026,619,621],[2026,925,927],[2026,1001,1007],
 [2027,101,103],[2027,205,213],[2027,403,405],[2027,501,505],[2027,609,609],[2027,915,915],[2027,1001,1007]
]
export function tradingDay(t){
 const dt=new Date(t),year=dt.getUTCFullYear(),md=100*(dt.getUTCMonth()+1)+dt.getUTCDate()
 if(year<2025||year>2027)return undefined
 return ![0,6].includes(dt.getUTCDay())&&!closures.some(([y,first,last])=>year===y&&first<=md&&md<=last)
}
function dates(a){
 if(a.op==='zone'){
  need(/(?:Z|[+-]\d\d:\d\d)$/.test(a.time)&&Number.isFinite(Date.parse(a.time)),'时间必须含时区偏移')
  return {local:new Intl.DateTimeFormat('zh-CN',{timeZone:a.zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).format(new Date(a.time)),zone:a.zone}
 }
 let t=day(a.start),out=[]
 const trade=a.unit==='trading',business=a.unit==='business'
 if(trade&&!a.sessions){
  need(!a.exchange||['sh','SSE'].includes(a.exchange),'其他市场请提供完整交易日历')
  const sessions=[]
  for(let d=day('2025-01-01');d<=day('2027-12-31');d+=DAY)if(tradingDay(d))sessions.push(iso(d))
  need(tradingDay(t)!==undefined,'内置上交所日历覆盖 2025 至 2027 年，请补充交易日历')
  return {...dates({...a,sessions,coverFrom:'2025-01-01',coverTo:'2027-12-31'}),basis:'上交所 2025–2027 年度休市公告，未含个股停牌或临时调整'}
 }
 const sessions=new Set(trade?list(a.sessions).map(day):[]),holidays=new Set((a.holidays||[]).map(day)),extra=new Set((a.extra||[]).map(day))
 const valid=t=>trade?sessions.has(t):!business||extra.has(t)||(!holidays.has(t)&&![0,6].includes(new Date(t).getUTCDay()))
 if(a.end){
  const last=day(a.end),sign=last>=t?1:-1
  need(Math.abs(last-t)<=DAY*100000)
  if(trade)need(day(a.coverFrom)<=Math.min(t,last)&&day(a.coverTo)>=Math.max(t,last),'缺少完整交易日历')
  for(let j=t;j!==last;){j+=sign*DAY;if(valid(j))out.push(iso(j))}
  return {days:(last-t)/DAY,matched:sign*out.length,yearFraction:(last-t)/DAY/(a.basis===360?360:365),dates:out}
 }
 let step=count(a.step??1,12000,-12000),n=count(a.n??1,1200);need(step!==0&&Math.abs(step)*n<=50000)
 let next=t
 for(let i=1;i<=n;i++){
  if(a.unit==='month'||a.unit==='year')next=month(t,i*step*(a.unit==='month'?1:12))
  else for(let k=0;k<Math.abs(step);){
   next+=Math.sign(step)*DAY
   need(Math.abs(next-t)<DAY*120000&&(!trade||(next>=day(a.coverFrom)&&next<=day(a.coverTo))),'日历覆盖不足')
   if(valid(next))k++
  }
  out.push(iso(next))
 }
 return {date:out[out.length-1],dates:out}
}
export function basic(name,a){
 if(name==='convert_units')return convert(a)
 if(name==='calculate_dates')return dates(a)
 const e=expression(a.expression,a.vars,a.degrees,a.places)
 if(name==='validate_calculation'){
  const target=num(a.expected),tolerance=num(a.tolerance??1e-9);need(tolerance>=0)
  const diff=num(e.value)-target;return {...e,diff,passed:Math.abs(diff)<=tolerance,tolerance}
 }
 return e
}

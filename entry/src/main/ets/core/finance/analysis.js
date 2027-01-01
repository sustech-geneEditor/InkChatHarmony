import {need,num,positive,count,list,nums,sum,mean,seq,round,day,iso,DAY,decimalTotal} from './math.js'

export function quantile(sorted,q){
 need(q>=0&&q<=1);const x=(list(sorted).length-1)*q,i=Math.floor(x)
 return sorted[i]+(sorted[Math.ceil(x)]-sorted[i])*(x-i)
}
export function variance(a,sample=true){const m=mean(a);need(a.length>Number(sample),'样本不足');return sum(a.map(x=>(x-m)**2))/(a.length-Number(sample))}
export function cov(a,b){need(a.length===b.length&&a.length>=2,'样本未对齐');const x=mean(a),y=mean(b);return sum(a.map((v,i)=>(v-x)*(b[i]-y)))/(a.length-1)}
function rank(a){
 const ids=seq(a.length,i=>i).sort((i,j)=>a[i]-a[j]),out=[]
 for(let i=0;i<a.length;){let j=i+1;while(j<a.length&&a[ids[j]]===a[ids[i]])j++
 for(let k=i;k<j;k++)out[ids[k]]=(i+j+1)/2;i=j}
 return out
}
function corr(a,b){const sd=Math.sqrt(variance(a)*variance(b));need(sd>0,'常数序列没有相关系数');return cov(a,b)/sd}
export function stats(a){
 let v=nums(a.values),s=v.slice().sort((x,y)=>x-y),m=mean(v),n=v.length
 const q=p=>quantile(s,p),l=q(.25),h=q(.75),freq=new Map(),out={count:n,sum:decimalTotal(v),average:m,median:q(.5),min:s[0],max:s[n-1],range:s[n-1]-s[0],q1:l,q3:h,percentile:q(num(a.q??.95)),populationVariance:variance(v,false)}
 let max=0
 for(let x of v){freq.set(x,1+(freq.get(x)||0));max=Math.max(max,freq.get(x))}
 out.modes=max>1?[...freq.keys()].filter(x=>freq.get(x)===max):[]
 out.outlierPositions=v.map((x,i)=>x<l-1.5*(h-l)||x>h+1.5*(h-l)?i+1:0).filter(Boolean)
 out.populationSD=Math.sqrt(out.populationVariance)
 if(n>1){out.sampleVariance=variance(v);out.sampleSD=Math.sqrt(out.sampleVariance);if(m)out.cv=out.sampleSD/Math.abs(m)}
 if(a.weights){let z=nums(a.weights);need(z.length===n&&z.every(x=>x>=0));out.weighted=sum(v.map((x,i)=>x*z[i]))/positive(sum(z))}
 if(a.window)out.moving=sma(v,count(a.window,n))
 if(a.lag){let k=count(a.lag,n-1);out.growth=v.map((x,i)=>i<k||!v[i-k]?null:x/v[i-k]-1)}
 if(a.cumulative){let z=0;out.cumulative=v.map(x=>z+=x)}
 return out
}
function regression(a){
 const x=nums(a.x,2),y=nums(a.y,2),n=x.length,degree=count(a.degree??1,4)
 const cols=a.more?list(a.more,0,10).map(c=>nums(c)):seq(degree-1,i=>x.map(z=>z**(i+2)))
 const X=[x.map(()=>1),x,...cols],p=X.length
 need(y.length===n&&X.every(z=>z.length===n)&&n>=p&&n*p*p<=8000000,'样本数不足、太大或未对齐')
 // Modified Gram-Schmidt with a second pass. Solve R beta = Qᵀy.
 let Q=[],R=seq(p,()=>new Array(p).fill(0)),rhs=[],beta=[]
 const dot=(x,y)=>sum(x.map((v,j)=>v*y[j]))
 for(let i=0;i<p;i++){
  let col=X[i].slice()
  for(let pass=0;pass<2;pass++)for(let j=0;j<i;j++){let f=dot(Q[j],col);R[j][i]+=f;col=col.map((v,k)=>v-Q[j][k]*f)}
  R[i][i]=Math.sqrt(dot(col,col));need(R[i][i]>1e-12*Math.sqrt(dot(X[i],X[i])),'变量共线或病态')
  Q.push(col.map(x=>x/R[i][i]));rhs.push(dot(Q[i],y))
 }
 for(let i=p-1;i>=0;i--){let v=rhs[i];for(let j=i+1;j<p;j++)v-=R[i][j]*beta[j];beta[i]=v/R[i][i]}
 const residuals=y.map((v,j)=>v-dot(beta,X.map(c=>c[j]))),sse=dot(residuals,residuals)
 const out={pearson:corr(x,y),spearman:corr(rank(x),rank(y)),n,intercept:beta[0],slopes:beta.slice(1),r2:1-sse/(variance(y)*(n-1)),residuals,warning:'相关不表示因果'}
 if(a.predict){
  const z=[1,...nums(a.predict)];need(z.length===p&&n>p,'需剩余自由度和完整预测向量')
  const u=[];for(let i=0;i<p;i++){let v=z[i];for(let j=0;j<i;j++)v-=u[j]*R[j][i];u.push(v/R[i][i])}
  const df=n-p,t=df<=30?[0,12.706,4.303,3.182,2.776,2.571,2.447,2.365,2.306,2.262,2.228,2.201,2.179,2.16,2.145,2.131,2.12,2.11,2.101,2.093,2.086,2.08,2.074,2.069,2.064,2.06,2.056,2.052,2.048,2.045,2.042][df]:1.96+2.372/df+2.82/(df*df)
  const f=dot(z,beta),ci=c=>{let b=t*Math.sqrt((c+dot(u,u))*sse/df);return [f-b,f+b]}
  Object.assign(out,{prediction:f,approxCI95:ci(0),approxPI95:ci(1)})
 }
 return out
}
function filterMatch(v,f){
 const op=f.op,b=f.value
 if(op==='empty')return v==null||v===''
 if(v==null||v==='')return false
 if(op==='eq')return String(v)===String(b)
 if(op==='ne')return String(v)!==String(b)
 if(op==='contains')return String(v).includes(String(b))
 need(['gt','gte','lt','lte'].includes(op),'无效条件')
 return op==='gt'?num(v)>num(b):op==='gte'?num(v)>=num(b):op==='lt'?num(v)<num(b):num(v)<=num(b)
}
export function table(a){
 const rows=list(a.rows),filters=list(a.filters||[],0,12)
 const valid=field=>need(typeof field==='string'&&rows.some(r=>Object.prototype.hasOwnProperty.call(r,field)),'列不存在 '+String(field).slice(0,24))
 for(let f of [...filters.map(f=>f.field),a.sort,a.group,a.field,a.unique].filter(Boolean))valid(f)
 let hits=rows.filter(r=>!filters.length||filters[a.any?'some':'every'](f=>filterMatch(r[f.field],f)))
 const seen=new Set(),dup=[]
 if(a.unique)hits=hits.filter(r=>{const x=r[a.unique];if(seen.has(x)){dup.push(r._row);return false}seen.add(x);return true})
 if(a.sort)hits.sort((r,s)=>{let x=r[a.sort],y=s[a.sort];return (a.desc?-1:1)*(Number.isFinite(+x)&&Number.isFinite(+y)?x-y:String(x).localeCompare(String(y)))})
 let groups=new Map()
 for(let row of hits){const k=a.group?String(row[a.group]):'全部';if(!groups.has(k))groups.set(k,[]);groups.get(k).push(row)}
 need(groups.size<=2048,'分组过多')
 const results=[]
 for(let [key,rr] of groups){
  const values=a.field?rr.map(r=>r[a.field]).filter(x=>x!=null&&x!==''):[]
  results.push({group:key,rows:rr.length,nonempty:values.length,...(values.length&&!a.text?stats({values}):{})})
 }
 return {matched:hits.length,total:rows.length,groups:results,duplicates:dup,rows:hits}
}
export function sma(v,k){let s=0;return v.map((x,i)=>{s+=x-(i>=k?v[i-k]:0);return i>=k-1?s/k:null})}
export function ema(v,k){let m=v[0];return v.map(x=>m+=2*(x-m)/(k+1))}
export function chart(a){
 const v=nums(a.values),kind=a.kind||'line'
 need(['line','bar','stack','scatter','histogram','box','dual','return','drawdown','heatmap'].includes(kind))
 let rows=[v,...list(a.series||[],0,7).map(r=>nums(r))],labels=a.labels||seq(v.length,i=>String(i+1))
 if(kind==='dual')need(rows.length===2,'双轴图需要两组数据')
 if(a.x)need(a.x.length===v.length&&['scatter','line','dual'].includes(kind),'横坐标须与数据点一一对应')
 need(Array.isArray(labels)&&(!a.legend||Array.isArray(a.legend)),'标签须为数组')
 need(rows.every(r=>r.length===v.length)&&labels.length===v.length,'图表列长度不一致')
 if(kind==='histogram'){
  const bins=count(a.bins||10,80),s=stats(a),width=s.range/bins||1,counts=new Array(bins).fill(0)
  v.forEach(x=>counts[Math.min(bins-1,Math.floor((x-s.min)/width))]++)
  labels=seq(bins,i=>String(round(s.min+i*width)));rows=[counts]
 }
 if(kind==='box'){
  rows=rows.map(values=>{const z=stats({values});return [z.min,z.q1,z.median,z.q3,z.max]});labels=['最小','Q1','中位','Q3','最大']
 }
 return {kind,series:rows,labels,legend:a.legend||[],unit:a.unit||'',x:a.x?nums(a.x):undefined}
}
export function analyze(name,a){
 if(name==='query_table')return table(a)
 if(name==='analyze_statistics')return stats(a)
 if(name==='analyze_relationship')return regression(a)
 return chart(a)
}

from pathlib import Path
from PIL import Image as I,ImageDraw as D,ImageFont as Font, ImageColor
import sys,os,math,functools,base64,io,struct
from math import sin,cos,pi
flip=I.Transpose.FLIP_LEFT_RIGHT
_onwall=False
_walltime=0
root=Path(__file__).resolve().parent
sys.path.insert(0,str(root))
import art,rails
from art import INK as k,WHITE as w,p,star,heart,box as b,oval as o, GOLD as gold
Y='#FFE695';R='#EF5562';RD='#9F3150';teal='#297477';mint='#73D9BF';bg='#FCF9F4';s='#9991B9';v='#6E589F';a='#FFF9E8';coffee='#502E3C';wood='#C3744C';tan='#F8B979';pale='#E1E2F0'
NN=I.Resampling.NEAREST
W,H=84,72
def new(size=(W,H)):return I.new('RGBA',size)
def draw(m):return D.Draw(m)
def put(m,im,x,y): m.alpha_composite(im,(round(x),round(y)))
def r(d,x,y,u,h,f=w,z=k,rad=2): d.rounded_rectangle((x,y,x+u-1,y+h-1),rad,fill=f,outline=z)
def line(d,pts,c=k,n=1): d.line(pts,fill=c,width=n)
def poly(d,pts,c,z=k): d.polygon(pts,fill=c,outline=z)
def tween(t,*pts):
 for (u,x),(v,y) in zip(pts,pts[1:]):
  if t<=v:
   f=max(0,min(1,(t-u)/(v-u)));return round(x+(y-x)*f*f*(3-2*f))
 return pts[-1][1]
def wig(t,r=1,period=12):return round(sin(t*2*pi/period)*r)
def arm(d,pts,size=2):
 if len(pts)>2:
  curve=[pts[0]]
  for aa,bb,cc in zip(pts,pts[1:],pts[2:]):
   for j in range(5):
    u=j/4
    curve.append(tuple(round((1-u)**2*(aa[k]+bb[k])/2+2*u*(1-u)*bb[k]+u*u*(bb[k]+cc[k])/2) for k in range(2)))
  pts=curve+[pts[-1]]
 for rad,col,dy in [(size+1,p[0],0),(size,p[2],0),(size-1,p[3],-1)]:
  for (x1,y1),(x2,y2) in zip(pts,pts[1:]):
   nn=max(1,abs(x2-x1),abs(y2-y1))
   for i in range(nn+1):
    x=round(x1+(x2-x1)*i/nn);y=round(y1+(y2-y1)*i/nn)+dy;o(d,x-rad,y-rad,rad*2+1,rad*2+1,col)
 x,y=pts[-1];b(d,x-1,y-1,2,1,p[5])
def hand(d,x,y):
 o(d,x-3,y-3,7,7,k);o(d,x-2,y-2,5,5,p[2]);o(d,x-2,y-2,4,3,p[4]);b(d,x-1,y-1,2,1,w)
def hair(d,x,y,t=0):
 # creamy double wave
 for X,Y1,rr in [(x-7,y+1,3),(x-4,y,4),(x,y-1,5),(x+4,y,4),(x+7,y,3)]:
  o(d,X-rr,Y1-rr,rr*2+1,rr*2+1,k)
 for X,Y1,rr in [(x-7,y+1,2),(x-4,y,3),(x,y-1,4),(x+4,y,3),(x+7,y,2)]:
  o(d,X-rr,Y1-rr,rr*2+1,rr*2+1,'#D0CBE1');o(d,X-rr,Y1-rr,rr*2+1,rr*2,w)
 line(d,[(x-3,y+2),(x-1,y+3),(x+2,y+1),(x+2,y-1),(x,y-1),(x,y)],'#C0B5D5')
 b(d,x-3,y-4,3,1,Y);b(d,x+4,y,2,1,'#F9DFAF')
 return
 pts=[(-10,3),(-11,0),(-8,0),(-8,-2),(-4,-2),(-4,-4),(0,-4),(3,-3),(4,-2),(7,-3),(10,-3),(9,-1),(7,0),(8,2),(6,4),(3,4),(1,3),(-1,5),(-5,5),(-7,3)]
 poly(d,[(x+i,y+j)for i,j in pts],w)
 line(d,[(x-9,y+1),(x-5,y+2),(x-4,y+4),(x-2,y+4),(x+1,y+1),(x+3,y+3),(x+6,y+3)],'#C2BEDB')
 line(d,[(x-6,y),(x-4,y),(x-2,y-2),(x,y-2)],'#FBE8BD');b(d,x+2,y,2,1,'#D6CBE8')
def glasses(d,x,y,tilt=0,solid=False):
 for i,X in enumerate((x-8,x+7)):
  cy=y+tilt*i
  r(d,X-6,cy-5,13,11,'#D1E5F4' if solid else None,coffee,4)
  b(d,X-5,cy-5,11,2,coffee);b(d,X-3,cy+5,7,1,'#936058');b(d,X-4,cy-4,3,1,tan)
  b(d,X-8 if not i else X+5,cy-3,4,2,coffee);b(d,X-7 if not i else X+7,cy-3,1,1,gold)
  if solid:
   line(d,[(X-4,cy+1),(X-1,cy-2)],w,2); b(d,X-3,cy+4,7,1,coffee)
 line(d,[(x-2,y-1),(x,y-2),(x+2,y-1+tilt)],coffee,2)
_onwall=False
_walltime=0
def tie(d,x,y,tx=0,long=0,suit=False):
 if suit:
  poly(d,[(x-12,y),(x-6,y-1),(x,y+1),(x+6,y-1),(x+11,y),(x+11,y+8),(x+5,y+10),(x,y+8),(x-6,y+10),(x-12,y+7)],'#293B66')
  for sign in (-1,1):
   z=lambda i,j:(x+sign*i,y+j)
   poly(d,[z(11,0),z(5,0),z(1,6),z(8,5),z(6,3)],'#5976A0')
 for a1 in (-1,1):
  poly(d,[(x+a1*7,y-1),(x,y+1),(x+a1*4,y+5)],w)
 if _onwall:
  h=9+long
  off=wig(_walltime-2,1,20)
  poly(d,[(x+1,y),(x+h-2,y-2+off),(x+h+1,y+1+off),(x+h-2,y+4+off),(x+1,y+2)],RD,coffee)
  line(d,[(x+2,y+1),(x+h-2,y+1+off)],R,2)
  r(d,x-2,y,6,4,R,coffee,1);b(d,x-1,y+1,2,1,'#FFA47D')
  return
 tx+=x
 poly(d,[(x-1,y+2),(tx-3,y+7+long),(tx,y+9+long),(tx+3,y+7+long),(x+1,y+2)],RD,coffee)
 line(d,[(x,y+3),(tx-1,y+7+long)],R,2); r(d,x-3,y,7,4,R,coffee,1);b(d,x-1,y+1,2,1,'#FFA47D')
@functools.lru_cache(None)
def core(n,kind):
 f=art.blank();cy=28
 art.wings(f,p,0,cy,n,'front',False,False)
 art.feet(f,p,0,cy,n,kind,False)
 art.body(f,p,0,cy,n,'front',False,False)
 return f
@functools.lru_cache(None)
def crown(n):
 f=art.blank();art.wings(f,p,0,28,n,'front',False,False);art.body(f,p,0,28,n,'front',False,False);return f
def pet(m,t,x=42,y=38,mood='',look=0,glass=0,tilt=0,hairOn=True,tieOn=True,suit=False,tx=0,long=0,kind='front',hands=True,fluff=0):
 n=t%12
 if _lean:
  if _lean!=1:
   f=art.blank();art.feet(f,p,0,28,n,kind,False);put(m,f,x-28,y-28)
 else:put(m,core(n,kind),x-28,y-28)
 d=draw(m)

 if hands:
  for i in (-1,1):arm(d,[(x+i*11,y+9),(x+i*15,y+13),(x+i*19,y+11+wig(t+i))],2)

 head=new()
 put(head,crown(n),x-28,y-28)
 d=draw(head)
 if hairOn:hair(d,x+2+wig(t),y-17+fluff,t)
 for i in (-1,1):
  X=x+(-8 if i<0 else 7);Y=y+1
  o(d,X+i-3,Y+4,6,3,'#FF98B6');b(d,X+i-1,Y+4,1,2,w)
  if mood in ('joy','love','yay','wink') and (i==1 or mood!='wink'):
   line(d,[(X-3,Y+1),(X-1,Y-1),(X+1,Y-1),(X+3,Y+1)],k,2)
  elif mood in ('sleep','think') or (not mood and t%28 in (17,18)):line(d,[(X-3,Y),(X-1,Y+1),(X+1,Y+1),(X+3,Y)],k,2)
  elif mood=='mad':line(d,[(X+3*i,Y-2),(X-2*i,Y)],k,2);b(d,X-1,Y,3,3,k)
  elif mood=='hmm':b(d,X-3,Y,6,2,k);b(d,X+look-1,Y+2,3,1,k)
  else:
   X+=look;Y+=int(mood=='read')-int(mood=='up');o(d,X-2,Y-2,5,6,'#211A40');b(d,X-1,Y-1,2,2,w);b(d,X+1,Y+2,1,1,p[3])
   if mood=='wow':b(d,X-2,Y-2,4,4,k);b(d,X,Y-1,1,1,w)
 if mood in ('yay','wow'):o(d,x-2,y+4,4,4,k);b(d,x-1,y+6,2,1,'#FF92AC')
 elif mood=='mad':line(d,[(x-2,y+6),(x,y+4),(x+2,y+6)],k)
 elif mood!='sleep':line(d,[(x-2,y+4),(x-1,y+5),(x,y+5),(x+1,y+4)],v)
 if glass!=None:glasses(d,x,y+1+glass,tilt)
 if _lean:
  angle=(-23+wig(t,2,20)) if _lean==1 else wig(t,5,40)
  head=head.rotate(angle,resample=NN,center=(x,y))
  put(m,head,1 if _lean==1 else 0,0)
 else:put(m,head,0,0)
 if tieOn:tie(draw(m),x,y+10,tx,long,suit)
def tiltall(m,deg,c=(42,39)):
 return m.rotate(deg,resample=NN,center=c)
def question(d,x,y):
 line(d,[(x-3,y),(x-2,y-2),(x+2,y-2),(x+3,y),(x+3,y+2),(x,y+4),(x,y+5)],v,2);b(d,x-1,y+7,2,2,v)
def alert(d,x,y):
 r(d,x-1,y-4,3,8,R,R,1);b(d,x-1,y+6,3,2,R)
def zz(d,x,y,t):
 for j in range(2):
  l=3+j*2;X=x+j*6;Y=y-6*j-(t//3)%3;line(d,[(X,Y),(X+l,Y),(X,Y+l),(X+l,Y+l)],v,1+j)
def shine(d,x,y,t):
 if t%12<9:star(d,x,y,gold,2+wig(t))
 if t%12>3:star(d,x+6,y-5,R,1+abs(wig(t)))
def hearts(d,x,y,t):
 heart(d,x,y-t%12//2,'#FA6687')
 if 3<=t%16<14:heart(d,x+6,y+9-(t%16//2),'#FF98B6')
def tap(d,x,y,t):
 if t not in range(4,18):return
 dy=tween(t,(4,7),(8,0),(11,0),(18,7));x+=dy;y+=dy
 if 8<=t<=12:
  for i,j in [(-1,0),(-1,-1),(0,-1),(1,-1)]:
   line(d,[(x+i*4,y+j*4),(x+i*7,y+j*7)],R,2)
 poly(d,[(x+i,y+j) for i,j in [(0,0),(3,0),(3,5),(5,5),(5,6),(8,6),(10,8),(9,14),(2,14),(-4,9),(-4,7),(0,8)]],w)
 b(d,x+1,y+2,1,5,'#F6C9B2');b(d,x+2,y+12,7,1,tan)
def book(d,x,y,t,news=False):
 u=22 if news else 17; h=18 if news else 13
 for i in (-1,1):
  def q(X,Y):return (x+i*X,y+Y)
  poly(d,[q(0,2),q(u,-1),q(u,h),q(0,h+3)],'#C9CCDE' if news else teal)
  poly(d,[q(0,1),q(u-1,-2),q(u-1,h-3),q(0,h)],a,'#725A70')
  for j in range(4 if news else 3):line(d,[q(3,4+3*j),q(u-4,2+3*j)],s)
  if news:
   line(d,[q(3,3),q(u-4,1)],k,2)
   if i==-1:
    poly(d,[q(3,5),q(17,3),q(17,10),q(3,12)],teal,teal)
    line(d,[q(5,8),q(10,10),q(13,6),q(16,7)],mint,2)
   else:
    for j in range(3):b(d,x+4+4*j,y+13-2*j,3,2+j,R)
  else:line(d,[q(4,4),q(10,3)],wood,2)
 if not news:
  b(d,x+3,y+h,3,5,R)
  if t%18<10:
   dx=round(cos(pi*t% (18*pi)/9)*14)
   poly(d,[(x,y+1),(x+dx,y-4-round(5*sin(pi*(t%18)/9))),(x+dx,y+h-5),(x,y+h)],w,'#8E81A0')
def binder(d,x,y,shade=teal):
 r(d,x-14,y,29,18,shade);b(d,x-12,y+2,2,14,mint if shade==teal else '#FF9A80')
 b(d,x-8,y+4,18,6,a);b(d,x-5,y+6,12,2,shade);b(d,x-10,y+14,23,2,a);b(d,x+7,y+14,3,5,gold)
def paper(d,x,y,color=teal):
 r(d,x-8,y,17,21,a);b(d,x-6,y+2,13,3,color)
 for j in range(3):b(d,x-5,y+7+2*j,10-j,1,s)
 for j in range(4):b(d,x-5+j*3,y+17-j,2,2+j,color)
def pencil(d,x,y,sg=1):
 for o1,c,wd in [(0,k,5),(0,gold,3),(0,'#FFF39F',1)]:line(d,[(x+sg*2,y-2),(x+sg*11,y-11)],c,wd)
 b(d,x+sg*11-1,y-12,3,3,R);b(d,x-1,y-1,2,2,k)
def cup(d,x,y,t=0,straw=True):
 if straw:line(d,[(x+2,y+2),(x+1,y-5),(x-4,y-7)],coffee,2);line(d,[(x+2,y+1),(x+1,y-5),(x-4,y-7)],R)
 poly(d,[(x-6,y),(x+6,y),(x+4,y+14),(x-4,y+14)],RD)
 b(d,x-4,y+1,8,12,R);b(d,x-3,y+3,1,8,'#FF8370');r(d,x-7,y-1,15,4,w,coffee,1)
 line(d,[(x-4,y+10),(x-1,y+9),(x+1,y+6),(x+4,y+5)],w,2)
def coin(d,x,y,rot=0):
 rr=(4,3,1,3)[rot%4];o(d,x-rr,y-4,rr*2+1,9,coffee);o(d,x-rr+1,y-3,rr*2-1,7,gold);b(d,x,y-2,1,5,'#C57433')
 if rr>=3:b(d,x-2,y-2,2,2,Y)
def biscuit(d,x,y,eat=0):
 f=new();g=draw(f)
 o(g,x-7,y-7,15,15,coffee);o(g,x-6,y-6,13,13,wood);o(g,x-6,y-6,12,11,tan)
 for i,j in [(-4,1),(-2,-4),(1,1),(3,-2),(-1,4),(3,3)]:b(g,x+i,y+j,2,2,coffee)
 if eat:o(g,x-11,y-10,7+eat*3,7+eat*3,(0,0,0,0))

 d._image.alpha_composite(f)
def desk(d,y=53):
 if _lean!=1:
  for x in [14,64]:r(d,x,y+4,6,10,wood,k,0)
 r(d,9,y,66,7,wood);b(d,11,y+1,62,3,tan);b(d,11,y+1,62,1,Y)
def calculator(d,x,y,t,paper=True):
 if paper:
  h=tween(t,(0,1),(7,4),(27,18),(32,18),(38,1))
  r(d,x-7,y-h,15,h+4,w,k,1)
  for i in range(3,h-1,3):b(d,x-4,y-i,6+i%4,1,teal)
 r(d,x-11,y,23,21,'#484577');r(d,x-10,y+1,21,17,'#C4BDD9',s)
 r(d,x-8,y+2,17,5,mint,k,1)
 for i in range(1+t%5):b(d,x+6-3*i,y+3,1,3,teal)
 for i in range(4):
  for j in range(3):b(d,x-7+i*4,y+8+j*3,3,2,[w,R,k][1 if i==3 else 0 if (i+j)%3 else 2])
def prices(t,fast=False):
 f=I.new('RGBA',(22,22),k);d=draw(f)
 for j in [5,10,15]:line(d,[(2,j),(19,j)],'#514678')
 b(d,2,2,9,2,mint)
 for i in range(6):
  j=(i+t//(2 if fast else 5))%9;h=[12,9,11,15,13,9,8,12,14][j];col=R if j%3 else mint
  b(d,3+i*3,h-4,1,9,col);b(d,2+i*3,h-2,3,5,col)
 line(d,[(2,11),(5,9),(9,14),(13,13),(19,7)],Y)
 return f
def computer(t,pose='floor',fast=False):
 n=(t if fast else t//2)%12
 f=rails.laptop(n,pose,prices(t,fast))
 # Add a frame and a little necktie in local profile coordinates.
 if pose=='left':f=f.transpose(I.Transpose.ROTATE_90)
 d=draw(f);base=9 if pose=='top' else 11
 x=25+int(4<=n<=8);y=base+15-art.breeze(n)
 r(d,x-4,y-5,10,11,None,coffee,3);line(d,[(x-11,y-3),(x-4,y-3)],coffee,2);b(d,x-3,y-4,3,1,gold)
 hair(d,16,y-13)
 poly(d,[(x-5,y+8),(x,y+8),(x-1,y+15),(x-4,y+13)],R,coffee)
 return f.transpose(I.Transpose.ROTATE_270) if pose=='left' else f


_lean=0
_reverse=False
def act(i,t):
 m=new();d=draw(m);u=wig(t);z=wig(t,1,20);x=42;y=38+z
 def guy(**kw):
  kw.setdefault('x',x);kw.setdefault('y',y);pet(m,t,**kw)
 if i<=3:
  y-=2*int(23<=t<27);q=tween(t,(0,0),(6,0),(12,3),(15,0),(39,0));move=tween(t,(0,0),(9,0),(14,12),(18,0))
  guy(glass=q,hairOn=i!=3,suit=i==1,mood='wink' if 23<=t<=29 else '',hands=False,tx=wig(t,2,20))
  arm(d,[(x-11,y+10),(x-16,y+13),(x-19,y+11+u)])
  arm(d,[(x+11,y+10),(x+17,y+11-move//2),(x+15,y+13-move)])
  if i==1:
   poly(d,[(x-13,y+8),(x-8,y+9),(x,y+21),(x+8,y+9),(x+13,y+8),(x+12,y+17),(x+6,y+21),(x-6,y+21),(x-12,y+17)],'#2F4266')
   for sg in (-1,1):line(d,[(x+sg*10,y+10),(x+sg*8,y+15),(x+sg*5,y+14),(x+sg*3,y+18)],'#83A0CE',2)
   tie(d,x,y+10,wig(t,2,20))
  if 21<t<32:shine(d,66,27,t)
 elif i==4:
  y+=tween(t,(0,0),(5,4),(9,-6),(13,1),(17,0),(34,0),(39,1))
  g=tween(t,(0,15),(6,15),(14,-2),(17,0),(21,3),(24,0))
  guy(mood='wow' if 3<t<9 else 'joy' if 24<t<=31 else '',glass=None if t<6 else g,hairOn=t>=10,tieOn=t>=19,hands=False,tx=wig(t,3))
  for sg in (-1,1):
   h=g if 6<=t<=23 else -1 if 25<=t<32 else 12+u
   arm(d,[(x+sg*11,y+10),(x+sg*19,y+9),(x+sg*(15 if 6<=t<=23 else 21),y+h+1)])
  if t in (9,10,11,12,13,14,24,25,26,27,28,29):
   for xx,yy in ((14,27),(64,17),(60,51)):shine(d,xx,yy,t)
 elif i in (5,12,34):
  busy=i==34 and 14<t<36
  y=32+z;guy(mood='wow' if i==34 and 12<t<18 else 'read',look=1 if i==34 and t<=12 else -1 if t%14<7 else 1,hands=False,suit=i==5,glass=wig(t,1,21))
  desk(d,54)
  if i==5:
   cup(d,15,40,t);b(d,49,52,24,2,k)
   for j in range(3):
    r(d,51+j,48-j*4,20,5,[v,teal,R][j]);b(d,55+j,49-j*4,15,2,w)
   r(d,25,44,28,12,'#64608F');r(d,26,43,26,11,pale);heart(d,36,46,R)
   for sg in [-1,1]:arm(d,[(x+sg*11,y+10),(x+sg*18,y+12),(39+sg*14,50+wig(t+sg*3,2,8))])
   if t>25:shine(d,65,28,t)
  else:
   calculator(d,56,39,t,False)
   if i==12:
    paper(d,24,36,teal);q=wig(t,4,18)
    arm(d,[(31,y+9),(14,47),(18,43+u)])
    arm(d,[(34,y+11),(37,52),(28+q,48)]);pencil(d,24+q,52)
    arm(d,[(53,y+8),(72,45),(70,52),(64,50+u)])
    if t>14 and t<23:arm(d,[(53,y+9),(61,y+8),(57,y+1)])
   else:
    if not busy:
     biscuit(d,31,42+u,int(t>7));arm(d,[(32,y+9),(24,50),(28,46+u)])
    else:
     biscuit(d,17,52,1)
     arm(d,[(31,y+9),(36,52),(52,51+wig(t,2,4))])
    if 12<=t<18:alert(d,68,21)
    if t<10 or t>34:hearts(d,10,23,t)
   arm(d,[(52,y+10),(44,50),(45,57),(56+wig(t,4,9),52+wig(t,2,4))])
 elif i==6:
  y-=3;guy(mood='read',look=wig(t,1,14),hands=False)
  r(d,21,45,42,17,wood,coffee);b(d,23,47,38,13,a)
  for j in range(3):
   y1=49+j*4;line(d,[(23,y1),(60,y1)],coffee)
   for h in range(6):b(d,24+4*h+(12 if h>2+wig(t+j*3,1,15) else 0),y1-1,3,3,R if h%2 else teal)
  for sg in (-1,1):arm(d,[(x+sg*11,y+10),(x+sg*23,52),(x+sg*20,55+u)])
  arm(d,[(30,57),(35,59),(42+wig(t,7,15),53)])
 elif i in [7,8,23,48]:
  if i==48 and t<14:
   put(m,computer(t),16,9)
   if t>6:
    line(d,[(58,9),(62,5),(67,12),(71,4)],R,2)
   return m
  news=i in [8,23];doze=i==23 and 11<t<31
  y=(32 if news else 34)+z+(4 if doze else 0)
  guy(mood='sleep' if doze else 'wow' if i==23 and 30<t<35 else 'read' if not (i==48 and t>24) else 'joy',look=wig(t,1,10),hands=False,glass=2 if doze else 0)
  h=tween(t,(0,40),(7,38),(12,39),(22,45 if doze or i==23 else 38),(30,43),(33,37),(39,40)) if news else 45+u
  book(d,x,h,t,news)
  for sg in (-1,1):arm(d,[(x+sg*13,y+10),(x+sg*26,y+17),(x+sg*(20 if news else 16),h+8)])
  if doze:zz(d,62,21,t)
  if i==23 and 30<t<35:alert(d,14,21)
  if i==7 and t>17:arm(d,[(x+14,54),(x+17,59),(x+11+u,51)]);pencil(d,x+7+u,54)
  if i==48 and t>20:hearts(d,16,23,t)
 elif i in (9,28,38):
  spray=i==28 and 10<t<24
  xx=tween(t,(0,63),(7,61),(13,48 if i==9 else 58),(22,48 if i==9 else 68 if i==38 else 58),(30,63))
  yy=tween(t,(0,46),(9,43),(13,48),(24,48),(32,45))
  hide=i==38 and 12<t<31
  if hide:
   xx=tween(t,(12,60),(17,48),(26,51),(31,62));cup(d,xx,yy);arm(d,[(55,47),(xx+4,55)])
  guy(mood=('love' if 14<=t<=23 else 'up') if i==9 else 'wow' if spray else 'hmm' if hide else '',look=1 if t<9 else -1,hands=False)
  arm(d,[(30,48),(25,53),(31 if i==9 else 21,45 if i==9 else 51+u)])
  if not hide:
   cup(d,xx,yy,t,i!=28)
   arm(d,[(53,y+10),(61,56),(xx+4,yy+10)])
  if i==9:
   if 14<=t<22:line(d,[(44,y+5),(49,42),(50,47)],RD)
   if 24<=t<33:
    r(d,51+t-24,26-(t-24),5,5,w,teal,3);star(d,69,27,gold)
  if spray:
   for j in range(9):
    tt=(t-11+j*2)%11
    X=58-round(tt*(.4+j*.32));Y1=46-round((7+j*.18)*tt-.68*tt**2)
    rr=1+j%3;o(d,X-rr,Y1-rr,rr*2+1,rr*2+1,wood);o(d,X-rr+1,Y1-rr+1,rr+1,rr+1,Y)
   alert(d,17,21)
  if i==38:tap(d,63,44,t)
 elif i==10:
  x=32;y=34+z;guy(mood='read' if t<26 else 'up',look=1,hands=False)
  calculator(d,55,41,t)
  arm(d,[(23,44),(17,49),(22,58),(32,56+u)])
  arm(d,[(42,44),(42,55),(49,59),(54+wig(t,4,8),54+wig(t,2,6))])
  if 23<t<34:shine(d,65,25,t)
 elif i==11:
  x=27;y=38+z;guy(look=1,hands=False,mood='hmm' if t>=29 else '')
  for e in (50,69):line(d,[(e,47),(e+(e-60)//3,59)],coffee,3)
  r(d,41,20,40,31,wood);r(d,43,22,36,26,'#225D60',coffee,1)
  for j,st in enumerate(('PV','NPV','DCF')):
   # Pixel lettering
   for ii,ch in enumerate(st):
    if t<j*8+ii*2:continue
    patt={'N':'57775','F':'74474','=':'07070','P':'75744','V':'55552','1':'26227','+':'02720','r':'00344','D':'65556','C':'74447'}[ch]
    for row,zv in enumerate(patt):
     for col in range(3):
      if int(zv)&(4>>col):b(d,((73-ii*5-col) if _reverse else 48+ii*5+col),25+j*7+row,1,1,w if j!=2 else Y)
  if t>26:b(d,74-min((t-26)*3,23) if _reverse else 47,45,min((t-26)*3,23),1,gold)
  h=(51+min(14,(t%8)*2),27+min(t//8,2)*7) if t<24 else (49+min(22,(t-24)*3),45)
  if _reverse:h=(121-h[0],h[1])
  arm(d,[(15,47),(10,54),(16,52+u)])
  arm(d,[(36,48),(42,45),(h[0]-6,h[1]+5)]);line(d,[(h[0]-5,h[1]+4),h],w,2)
 elif i in (13,19):
  if i==19:
   r(d,56,4,19,15,w);b(d,57,5,17,4,R)
   for xx in [60,69]:b(d,xx,2,2,5,k)
   for j in range(4):b(d,59+3*j,10,2,5 if j==t%4 else 3,teal)
  put(m,computer(t,fast=i==19),14+wig(t,1,16),10)
  if i==13 and 12<=t<23:shine(d,43,13,t)
 elif i==14:
  y=32+z;sg=1 if (t//6)%2 else -1
  guy(look=sg,hands=False,mood='hmm' if t>25 else 'read')
  for i1 in [-1,1]:
   xx=42+18*i1;yy=40+4*i1*sg if t<25 else 42+u
   arm(d,[(42+12*i1,44),(xx+i1*14,yy+7),(xx+i1*6,yy+11)]);paper(d,xx,yy,R if i1<0 else teal);hand(d,xx+i1*6,yy+11)
  if t>24:question(d,68,18+u)
 elif i==15:
  x=38;y=33+z;lift=tween(t,(0,0),(8,0),(13,12),(29,12),(35,0))
  guy(mood='hmm' if t<31 else 'mad',glass=lift if lift<11 else None,hands=False,look=1)
  if lift>=11:glasses(d,29,51,1,True)
  arm(d,[(27,44),(17,49),(20,51 if lift>9 else y+4+lift)])
  paper(d,57,41);hand(d,62,58)
  if t<17:arm(d,[(48,41),(51,48),(41,42)])
  else:
   xx=56+wig(t,4,10);yy=51+wig(t+2,3,10)
   d.arc((51,47,62,54),-90,-90+min(359,(t-17)*32),R,2)
   line(d,[(xx,yy),(xx+12,yy-12)],coffee,4);line(d,[(xx,yy),(xx+12,yy-12)],R,2)
   arm(d,[(48,44),(64,51),(xx+6,yy-6)])
  if t>27:alert(d,65,24)
 elif i in (16,27):
  y=33+z;fail=i==27 and t>=20
  guy(mood='wow' if fail else 'read',look=wig(t,1,12),hands=False)
  for j in range(3):
   for e in range(2+j*2+int(t>j*7 and t<32)):
    dx=round(min(1,max(0,(t-19-e/2)/8))*((e%3-1)*7+e*2))if fail and j==2 else 0
    yy=59-3*e if not dx else 59-e%2
    r(d,20+j*15+dx,yy,13,4,gold,coffee,1);b(d,22+j*15+dx,yy+1,6,1,Y)
  xx=25+min(t//8,2)*15;yy=46-wig(t,4,8)
  if not fail:
   arm(d,[(30,42),(18,46),(23,55)]);arm(d,[(54,43),(61,47),(xx+4,yy)])
   coin(d,xx,yy,t//2)
  else:
   arm(d,[(30,44),(21,46),(19,38+u)]);arm(d,[(54,44),(64,43),(66,35-u)]);question(d,64,18+u)
 elif i==17:
  x=32;y=34+z;guy(hands=False,look=1,mood='joy' if t>24 else 'read')
  q=wig(t,2,6) if t>25 else 0;X=54+q;Y1=50+int(16<t<19)*2
  arm(d,[(21,45),(29,54),(47,55)])
  if _lean==1:arm(d,[(24,45),(23,57),(40,63),(54,62),(58,57)])
  for v1 in [-7,6]:r(d,X+v1,Y1+6,5,6,'#FC7594')
  o(d,X-13,Y1-9,29,19,k);o(d,X-12,Y1-8,27,17,'#FB90AF');o(d,X-10,Y1-8,20,13,'#FFB9C4')
  poly(d,[(X+6,Y1-5),(X+8,Y1-12),(X+12,Y1-5)],'#FF9EBA')
  r(d,X+11,Y1,8,6,'#F17292');b(d,X+15,Y1+2,1,2,coffee);b(d,X+10,Y1-2,2,2,k);b(d,X-6,Y1-8,10,2,RD)
  if t<25:
   yy=tween(t,(0,40),(6,23),(11,23),(17,42),(24,42))
   if t<17:coin(d,X-1,yy,t//3)
   arm(d,[(44,43),(61,37),(X+3,yy if t<13 else 37+z)])
  else:arm(d,[(44,45),(52,58),(58,55+u)]);hearts(d,62,25,t)
 elif i==18:
  for q in range(4):
   hh=22+wig(t+q*3,9,13);r(d,50+q*7,58-hh,6,hh,R if q%2 else mint,k,1)
  x=32+wig(t,3,15);guy(mood='wow' if t%14<5 else 'mad')
  o(d,x-17,y-21,34,17,k);o(d,x-16,y-20,32,15,gold);b(d,x-1,y-21,3,10,Y);r(d,x-19,y-13,39,5,gold)
  dx=x+16;yy=39+u
  poly(d,[(dx-11,yy),(dx,yy-4),(dx+11,yy),(dx+10,yy+11),(dx,yy+21),(dx-10,yy+11)],'#BCE2E7')
  poly(d,[(dx-8,yy+2),(dx,yy-1),(dx+8,yy+2),(dx+7,yy+10),(dx,yy+17),(dx-7,yy+10)],teal)
  line(d,[(dx-5,yy+7),(dx-1,yy+11),(dx+5,yy+4)],w,2);hand(d,dx-10,yy+7)
  if t%14<5:shine(d,dx+11,yy,t)
 elif i==20:
  y=32+tween(t,(0,0),(10,-3),(14,6),(19,-7),(22,0),(39,0))
  guy(mood='yay' if t>16 else 'read',hands=False)
  X=tween(t,(0,43),(15,43),(24,63),(36,63),(39,43));Y1=tween(t,(0,42),(16,42),(24,22),(36,22),(39,42))
  paper(d,X,Y1);arm(d,[(x+11,y+10),(X+10,Y1+16),(X+7,Y1+12)])
  if t<18:
   yy=tween(t,(0,42),(9,24),(14,51),(17,50))
   arm(d,[(30,y+11),(21,y+16),(34,yy-3)])
   r(d,32,yy-8,8,8,R);r(d,29,yy-2,14,5,RD)
  else:arm(d,[(30,y+10),(22,y+8),(19,y-3+2*u)])
  if 14<=t<=36:
   r(d,X-4,Y1+7,10,9,R,RD,2);line(d,[(X-2,Y1+11),(X,Y1+13),(X+3,Y1+9)],w,2)
   shine(d,14,19,t);shine(d,55,13,t+5)


 elif i in [21,35]:
  g=tween(t,(0,0),(7,1),(15,5),(19,5),(23,-1),(27,0)) if i==21 else tween(t,(0,0),(9,0),(12,3),(15,0))
  guy(glass=g,tilt=int(10<=t<22),mood='wow' if 13<=t<22 else 'wink' if 24<t<31 else '',hands=False)
  arm(d,[(30,48),(24,53),(21,48+u)])
  dy=tween(t,(0,13),(13,13),(18,7),(23,1),(26,1),(33,13));arm(d,[(54,48),(61,48),(56,y+dy)])
  if i==35:tap(d,55,y+1,t)
  if 22<t<32:shine(d,57,32,t)
 elif i==22:
  xx=tween(t,(0,68),(5,63),(13,48),(20,48),(29,61),(35,58));yy=tween(t,(0,53),(13,44),(20,44),(27,53))
  guy(mood='love' if 13<=t<26 else '',look=wig(t,1,10),hands=False)
  arm(d,[(31,y+10),(24,55),(16,50+z)])
  if t<31:
   biscuit(d,xx,yy,0 if t<15 else 1 if t<20 else 2)
   arm(d,[(55,48),(63,53),(xx+5,yy+4)])
  else:arm(d,[(54,48),(60,51),(52,46+u)])
  if 16<=t<30:
   hearts(d,62,23,t)
   for j in range(3):b(d,42+3*j,46+(2*t+j*2)%12,2,2,wood)
 elif i==24:
  y+=tween(t,(0,0),(8,-5),(12,4),(17,-3),(26,6),(34,0))
  guy(mood='wow' if t>6 else 'hmm',hands=False)
  yy=tween(t,(0,45),(9,40),(12,43),(17,41),(25,40),(39,45))
  binder(d,x,yy);hand(d,28,yy+8);hand(d,56,yy+8)
  if 12<t<27:
   m=tiltall(m,-(tween(t,(12,0),(18,21),(23,9),(27,0)) if _lean==1 else tween(t,(12,0),(18,120),(23,310),(27,360))),(x,39));d=draw(m)
   star(d,17 if _lean==1 else 10,41,gold,3);star(d,71,18,gold,3)
  if 26<t<35:question(d,64,20+u)
 elif i in (25,30):
  x=round(42-11*cos(t*pi/20));y=37+wig(t,2,8);trip=i==25 and 13<=t<26
  guy(mood='wow' if trip else 'think' if i==30 else '',hands=i==25,long=6 if i==25 else 0,tx=wig(t,4,12),look=1 if t<20 else -1)
  if i==25:
   m=tiltall(m,tween(t,(0,0),(12,0),(16,-16 if _onwall else -36),(19,-9 if _onwall else -27),(23,9),(27,0)),(x,44));d=draw(m)
   if trip:alert(d,x+20,24)
  else:
   m=tiltall(m,wig(t,5,8),(x,41));d=draw(m)
   for j in range(2):b(d,x+(1 if t>19 else -1)*(23+j*4),56-2*j+u,3,2,tan)
 elif i==26:
  y=34+z;off=6<=t<32
  guy(glass=None if off else 0,hands=False,mood='hmm' if off else '')
  yy=tween(t,(6,y+1),(10,51),(28,51),(31,y+1))
  if off:glasses(d,42,yy,0,yy>y+7)
  arm(d,[(30,y+10),(23,48),(26,yy)])
  xx=52+wig(t,4,7) if off else 57
  if 9<=t<=28:poly(d,[(xx-5,yy-5),(xx+6,yy-2),(xx+4,yy+6),(xx-5,yy+7)],mint,teal)
  arm(d,[(54,y+10),(64,48),(xx,yy+1)])
  if t>=31:shine(d,55,32,t)
 elif i==29:
  y+=tween(t,(0,-2),(10,-2),(19,5),(28,0))
  xx=tween(t,(0,55),(5,55),(13,65),(24,65),(32,54));yy=tween(t,(0,48),(5,50),(12,63),(16,62),(25,63),(32,48))
  guy(look=1,mood='wow' if 6<t<17 else 'read',hands=False)
  arm(d,[(30,y+9),(23,y+11),(22,y+6)])
  pencil(d,xx,yy);q=tween(t,(0,0),(5,0),(10,-15),(14,-15),(21,0))
  arm(d,[(53,y+9),(60,y+10),(xx+5,yy+q-5)])
  if 10<=t<18:alert(d,69,32)
 elif i==31:
  r(d,16,21,52,38,wood);r(d,19,23,46,32,'#DF8265',coffee,7)
  if _lean!=1:
   for j in (20,59):r(d,j,54,5,10,wood)
  y=39+wig(t,2,18);guy(mood='sleep',glass=3,tilt=1,hands=False)
  for sg in (-1,1):
   r(d,14 if sg<0 else 57,50,13,9,tan);arm(d,[(x+sg*11,y+9),(x+sg*15,50),(x+sg*21,49+z)])
  zz(d,62,17,t)
  r1=2+round((sin(t*pi/10)+1)*1.7);o(d,43,42-r1,r1*2,r1*2,'#A7DFEE');b(d,44,44-r1,2,1,w)
 elif i==32:
  y=42+tween(t,(0,-2),(13,0),(16,-5),(21,0),(39,-2));guy(mood='think' if t<14 else 'yay' if t<=29 else '',hands=False)
  for sg in (-1,1):
   arm(d,[(42+sg*12,y+10),(42+sg*19,y+10),(42+sg*21,y+(-2+u if 14<=t<31 else 9))])
  if t<14:question(d,67,23+u)
  if 14<=t<34:
   o(d,35,3,14,12,k);o(d,36,4,12,10,Y);r(d,39,13,6,5,gold)
   line(d,[(39,8),(42,11),(45,8)],wood,2)
   for sg in (-1,1):
    for j in [-1,0,1]:line(d,[(42+sg*10,9+j*4),(42+sg*(13+u),9+j*7)],gold,2)
 elif i in (33,37):
  y=33+z;h=tween(t,(0,45),(9,46),(15,39),(26,40),(36,45));X=42+wig(t,3 if 12<=t<=24 else 1,12)
  guy(mood='mad' if 12<=t<=25 else '',look=1,hands=False)
  binder(d,X,h,teal if i==33 else RD)
  for sg in (-1,1):
   tip=6 if 12<=t<=26 else 13
   arm(d,[(42+sg*13,y+11),(42+sg*18,h+8),(X+sg*tip,h+10)])
  if i==37:tap(d,55,46,t)
  elif t<13 or t>30:shine(d,65,28,t)
 elif i==36:
  y=39+z;h=tween(t,(0,11),(8,11),(14,-15),(25,-16),(32,11));guy(mood='wow' if h<2 else '',hands=False,fluff=int(h<-12))
  for sg in (-1,1):
   arm(d,[(42+sg*13,y+9),(42+sg*26,y+8),(42+sg*26,y+h),(42+sg*(8 if h<0 else 19),y+h)])
  tap(d,49,19,t)
 elif i==39:
  lose=t>=21 and t<36
  guy(mood='mad' if lose else 'hmm',hands=False,glass=None if lose else wig(t,2,6))
  if lose:
   glasses(d,29,53,2,True);arm(d,[(29,48),(21,55),(17,54)])
   arm(d,[(54,48),(62,47),(59,39+u)])
   for h in [0,1]:r(d,60+h*4,15-((t+h*3)%7),6,5,w,s,2)
   alert(d,17,22+u)
  else:
   for sg in [-1,1]:arm(d,[(42+sg*11,49),(42+sg*19,54),(42+sg*18,49+u)])
  if t<23:tap(d,57,29,6+t%6)
 elif i in [40,41,43]:
  x=42+wig(t,8,40) if i==41 and _lean!=1 else 42
  y=tween(t,(0,38),(6,38),(13,30),(26,30),(33,41),(36,37),(39,38)) if i==40 else 32+wig(t,2,20) if i==41 else tween(t,(0,24),(5,27),(10,43),(13,36),(16,39),(18,38))
  lift=y<=33
  guy(kind='lift' if lift else 'front',mood='wow' if lift or y>=41 else 'joy' if t>32 else '',hands=False,tx=round(-7*cos(t*pi/20)) if i==41 else u,glass=2 if y>=40 or (i==43 and 12<t<23) else 0,tilt=2 if i==43 and 10<=t<23 else 0)
  arm(d,[(x+11,y+10),(x+17,y+11),(x+15,y+(2 if lift or i==43 and 19<t<=25 else 9+u))])
  if i==40:
   paper(d,x-17,y+7);arm(d,[(x-11,y+9),(x-10,y+16),(x-15,y+19)])
  else:arm(d,[(x-11,y+9),(x-18,y+14),(x-24 if lift else x-5,y+(11+u if lift else 14))])
  if i==43 and 10<=t<15:
   for sg in [-1,1]:line(d,[(x+sg*21,58),(x+sg*28,56)],wood,2)
  if i==43 and t>27:shine(d,61,27,t)
  if i!=43 and (i==41 or 6<=t<31):
   r(d,x-3,max(1,y-28),7,11,'#FFFDF8',k,3);r(d,x+2,max(1,y-27),5,9,w,k,2);b(d,x-1,y-21,3,2,tan)
   if i==41 and _lean!=1:
    for j in range(2):b(d,x+(1 if t%40 in range(11,30) else -1)*(26+j*2),y+5*j,4,1,v)
 elif i==42:
  pet(m,t,42,39+z,mood='love' if 6<t<33 else '',tilt=3 if 7<t<34 else 0)
  if 4<=t<34:
   xx=43+wig(t,6,12);r(d,xx-3,8,7,12,w,k,3);r(d,xx+2,9,6,10,w,k,2);b(d,xx-1,16,3,2,tan)
   hearts(d,12,22,t);hearts(d,60,27,t+5)
  m=tiltall(m,wig(t,5,24))
 elif i in (44,45,46,47):
  if i==44:
   b(d,10,5,2,62,v);b(d,8,5,2,62,p[4]);n=t%12
   f=rails.wall('wallWalk',n).transpose(I.Transpose.ROTATE_90)
   yy=32+art.breeze(n*2);glasses(draw(f),28,yy+1);hair(draw(f),29,yy-17);tie(draw(f),28,yy+10,3)
   put(m,f.transpose(I.Transpose.ROTATE_270),12,8+wig(t,7,40))
  if i==45:
   b(d,72,5,2,62,v);b(d,74,5,2,62,p[4]);put(m,computer(t,'left').transpose(I.Transpose.FLIP_LEFT_RIGHT),16,9+wig(t,4,40))
  if i==46:
   b(d,5,4,74,2,v);b(d,5,2,74,2,p[4])
   put(m,computer(t,'top'),14+wig(t,9,40),6)
  if i==47:
   b(d,7,6,2,60,v);b(d,7,64,70,2,v);b(d,5,6,2,62,p[4]);b(d,5,66,72,2,p[4])
   x=29+wig(t,3,20);y=42+u;guy(look=1,hands=False)
   paper(d,55,38);arm(d,[(x+11,51),(44,57),(49,52)])
   if 12<=t<27:hearts(d,59,22,t)
 return m
labels='全套小西装 白卷毛领带 轻巧眼镜装 股神上班 迷你办公室 随身小算盘 翻阅年报 读财经报 喝汽水思考 复古计算器 黑板估值 多手会计师 盯盘看走势 交叉核对 反方质疑 清点资产 定投存钱 压力测试 策略回测 盖章交卷 眼镜滑落 偷吃饼干 看报睡着 年报太重 领带绊脚 擦擦眼镜 数错硬币 汽水喷脸 伸手捡笔 背手散步 午后打盹 突然开窍 护住财报 假装忙碌 点点眼镜 护住卷毛 敲敲财报 藏起汽水 连戳生气 拎起护镜 拖动飘领带 摸头歪镜 落地整理 慢悠悠爬行 便携看盘 键盘办公 角落读简报 淡定看年报'.split()
titles=['今天穿哪套','开工，读财报','从估值到风控','交卷和小插曲','忙里偷个闲','灵感和小脾气','戳戳小墨仔','边框也能办公']
def mini(i,t):
 f=new();d=draw(f);u=wig(t);y=34+u
 if i==44:
  pet(f,t,42,37+u,'wink' if t%19<4 else '',look=1,hands=False,tx=wig(t,3))
  for q in (-1,1): arm(d,[(42+q*11,47),(42+q*17,49),(42+q*21,53+wig(t+q*3,4))])
 elif i==45:
  pet(f,t,y=y,look=1,mood='read',hands=False)
  r(d,41,40,28,25,v);put(f,prices(t),44,41)
  arm(d,[(30,44),(29,58),(43,60)]);arm(d,[(55,43),(74,45),(68,54+u)])
 elif i==46:
  pet(f,t,y=y,mood='read',look=u,hands=False)
  r(d,20,46,44,14,'#67609B');r(d,21,47,42,11,pale)
  for j in range(3):
   for b1 in range(9):b(d,24+4*b1,49+3*j,3,2,R if b1==t%9 else teal)
  for q in (-1,1):arm(d,[(42+q*12,43),(42+q*23,47),(42+q*18,55),(42+q*10+wig(t,4),50+wig(t+q,2,4))])
  if t%12<7:
   r(d,61,19,17,12,teal);b(d,64,24,8,2,mint);b(d,73,22,1,5,w)
 elif i==47:
  pet(f,t,y=y,look=1,hands=False,mood='joy' if t>21 else 'read')
  paper(d,54,40+u);arm(d,[(30,45),(28,52),(37,55),(47,54)])
  arm(d,[(55,45),(67,48),(62,53)])
  if t>=20:hearts(d,63,24,t)
 return f
def grip(d,x,y,vertical=True):
 if vertical:
  r(d,x,y-4,5,9,p[3]);b(d,x+1,y-2,2,4,p[5])
 else:
  r(d,x-4,y,9,5,p[3]);b(d,x-2,y+1,4,2,p[5])
def anchor(i,t):
 X=32 if i in (10,17) else 27 if i==11 else 38 if i==15 else 32+wig(t,3,15) if i==18 else 42
 Y=34 if i in (5,6,7,8,10,12,14,15,16,17,20,23,27,33,34,37,45,46,47,48) else 38
 if i in (25,30):X=round(42-11*cos(t*pi/20))
 if i==41:X=42+wig(t,8,40)
 if i in (40,41,43):Y=32
 return X,Y
def oldhang(i,t,m):
 # Rear arms stay anchored and support the body and larger props.
 out=new();d=draw(out);X,Y1=anchor(i,t)
 dx=wig(t,3,40);dy=wig(t+5,1,20)
 if i==11:dx=0
 if i in (11,19,32,36,40,41,43):dy=2
 if i in (25,30,41,34):dx=0
 if i==44:
  f=rails.top('topCrawl',t%12)
  # topCrawl body is turned away from the ledge
  ss=art.blank();glasses(draw(ss),28,28);hair(draw(ss),29,10)
  put(f,ss.transpose(I.Transpose.ROTATE_180),0,(t//2)%2)
  put(out,f,14+wig(t,11,40),3)
  return out
 for j in (-1,1):
  xx=min(75,max(8,X+j*(17 if i!=32 else 21)))
  arm(d,[(X+dx+j*11,Y1+dy+5),(X+dx+j*21,Y1-4),(xx+j*3,20+dy),(xx-j*2,10),(xx,6)])
  grip(d,xx,2,False)
 if i in (5,12,34,31,16,27,11,46):
  # Fold-out support in the ceiling configuration.
  l,r1=(11,72) if i not in [16,27,11,46] else (16,73) if i in [16,27] else (46,77) if i==11 else (21,63)
  h=(63 if i in (31,16,27) else 59 if i in (11,46) else 58)+dy
  arm(d,[(X+dx+11,Y1+5),(X+dx+14,49),(r1+dx,h-2),(r1+dx-4,h+2)])
  r(d,l+dx,h,r1-l+1,4,tan,coffee,1)
 put(out,m,dx,dy)
 return out
def oldside(i,t,m):
 out=new();d=draw(out);X,Y1=anchor(i,t)
 dx=0 if i in (11,18,28,29,38,45,46) else -3
 if X>=38 and i not in (25,30,41,14,5,12,34):dx=-6
 dy=wig(t,1,20)
 if i in (25,30,41,34):dx=0
 if i==44:
  put(out,act(44,t).crop((12,0,84,72)),6,0);return out
 if i in (1,2,3,4,21,25,30,32,35,36,39,42,43):
  # Feet meet the wall. Keep the crest toward the inside of the screen.
  f=m.transpose(I.Transpose.ROTATE_270)
  cx=72-Y1;cy=X;yy=36+wig(t,4,40)
  if i in (25,30):yy=36+wig(t,3,40)
  xx=32 if i in (25,36,43) else 29
  for j in (-1,1):
   off=wig(t+3*j,3)
   arm(d,[(xx-8,yy+j*10),(14,yy+j*15+off),(8,yy+j*14+off)])
   grip(d,4,yy+j*14+off)
  put(out,f,xx-cx,yy-cy)
  return out
 # Keep paper, drinks and instruments level while leaning inward.
 for j in (-1,1):
  xx=6;yy=Y1+j*10+wig(t+j*3,2,18)
  arm(d,[(X+dx-7,Y1+5+dy),(X+dx-19,Y1+3+j*6),(12,yy-j*3),(xx+2,yy)])
  grip(d,4,yy)
 if i in (5,12,34,31,16,27,11,46):
  h=(63 if i in (31,16,27) else 59 if i in (11,46) else 58)+dy
  line(d,[(6,h+8),(25,h)],coffee,3);r(d,4,h,72 if i!=11 else 75,4,tan,coffee,1)
 put(out,m,dx,dy)
 return out
def frameset(i,t):
 global _lean
 def render(n):
  global _lean
  _lean=n
  try:return mini(i,t) if i in [44,45,46,47] else act(i,t)
  finally:_lean=0
 base=render(0); u=wig(t)
 if i in (13,19) or (i==48 and t<14):
  lf=new();up=new()
  dd=draw(lf)
  cluster(dd,34,t,'side',False,3)
  line(dd,[(5,68),(27,58)],coffee,3)
  r(dd,4,58,67,5,tan,coffee,1)
  put(lf,computer(t,'floor',i==19),11,6)
  arm(dd,[(17,46),(12,53),(24,57),(35,57),(42,55)])
  hand(dd,42,54)
  put(up,computer(t,'top',i==19),14+wig(t,7,40),3)
  if i==13 and 12<=t<23:shine(draw(lf),41,13,t)
  if i==19:
   for obj,xx,yy in [(lf,62,4),(up,62,10)]:
    dd=draw(obj);r(dd,xx,yy,17,14,w);b(dd,xx+1,yy+1,15,4,R)
    for j in range(4):b(dd,xx+2+3*j,yy+6,2,5 if j==t%4 else 3,teal)
 else:
  global _onwall,_walltime
  _walltime=t
  _onwall=i in (1,2,3,4,21,25,30,32,35,36,39,42,43)
  lf=side(i,t,render(0 if _onwall else 1))
  _onwall=False
  up=oldhang(i,t,render(2))
 rt=lf.transpose(flip)
 if i==11:
  global _reverse
  _reverse=True
  rt=side(i,t,render(1)).transpose(flip)
  _reverse=False
 # Transparent app art. The inspection sheet's wall and shadow are not part of a sprite.
 if i==44: base=base.transform(base.size,I.Transform.AFFINE,(1,0,-wig(t,10,40),0,1,0),NN)
 yield from (base,lf,rt,up)

def side(i,t,m):
 if i==44:
  global _onwall
  _onwall=True;f=oldside(i,t,m);_onwall=False;return f
 out=new();d=draw(out)
 X,Y1=anchor(i,t)
 if i in (1,2,3,4,21,25,30,32,35,36,39,42,43):
  f=m.transpose(I.Transpose.ROTATE_270)
  cx=71-Y1;cy=X;yy=36+wig(t,2,40)
  if i in (25,30):yy=36+wig(t,3,40)
  xx=33 if i in (25,36,43) else 31
  if i==43:cx=71-tween(t,(0,24),(5,27),(10,43),(13,36),(16,39),(18,38));xx=31;yy=tween(t,(0,30),(5,32),(10,42),(14,38),(19,39),(39,38))
  if i==25:yy+=tween(t,(0,0),(12,0),(18,5),(23,3),(30,0))
  cluster(d,yy,t,moving=i in (25,30,43))
  put(out,f,xx-cx,yy-cy)
  return out
 if i==41:X=42
 dx=32-X
 if i in (5,12,34,6,14,20,31,34):dx=-4
 if i==11:dx=1
 if i in (10,17,18):dx=-1
 if i==24:dx=-4
 if i==40:dx=-6
 dy=0
 if i==41:dy=5+wig(t,5,40)
 if i==40:dy=1
 cy=Y1+dy+2
 if i==41:cy=32+dy+wig(t,2,20)
 if i==40:cy=tween(t,(0,38),(6,38),(13,30),(26,30),(33,41),(36,37),(39,38))
 cluster(d,cy,t,moving=i in [40,41])
 if i not in (5,12,34,31,16,27,11,46):
  # Curled tips just below the rear of the head, always behind the prop.
  arm(d,[(X+dx-2,cy+6),(X+dx-7,cy+15),(18,cy+19),(14,cy+15),(13,cy+13)])
  if i not in (24,20):arm(d,[(X+dx+4,cy+5),(X+dx+2,cy+14),(X+dx-3,cy+17)])
 if i in (5,12,34,31,16,27,11,46,29):
  h=(64 if i==29 else 62 if i in (16,27) else 59 if i in (11,46) else 58)+dy
  line(d,[(6,min(69,h+7)),(25,h)],coffee,3);r(d,4,h,68 if i not in (11,29) else 75,4,tan,coffee,1)
 if i==41:
  for j in range(2):b(d,55+j*4,cy-10 if t<20 else cy+3,1,5,v)
 put(out,m,dx,dy)
 return out
def cluster(d,center,t,kind='side',moving=False,base=3):
 # Two high tensile arms, lower compressed contacts, hidden roots behind the cheek.
 for j in (2,1,3,0):
  anchor_y=center+(-20,-11,1,11)[j]
  phase=(t+j*5)%20
  crawl=max(0,3-abs(phase-5)) if moving else 0
  X=base+2+crawl
  Y1=anchor_y+(wig(t+j*5,2,20) if moving else 0)
  pts=[
   [(27,center-1),(18,center-5),(12,Y1+8),(X+3,Y1+4),(X,Y1)],
   [(25,center+2),(17,center-1),(11,Y1+3),(X+1,Y1+3),(X,Y1)],
   [(23,center+5),(15,center+6),(12,Y1+2),(X+3,Y1-1),(X,Y1)],
   [(24,center+7),(17,center+14),(12,Y1+3),(X+3,Y1),(X,Y1)]
  ][j]
  arm(d,pts)
  o(d,X-2,Y1-3,5,7,k);o(d,X-1,Y1-2,3,5,p[3]);b(d,X-1,Y1-1,1,3,p[5])

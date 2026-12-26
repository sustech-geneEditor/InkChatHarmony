"""Original 56px mochi cuttlefish, reusable body parts and two hand-animated scenes."""
from PIL import Image, ImageDraw, ImageChops, ImageColor
import math

N=56
INK='#292149'
WHITE='#FFFDF7'
EYE='#211A40'
DARK='#1F1A39'
PEACH='#FF9EBB'
GOLD='#FFBD54'
LIGHT='#FFE899'
palettes=[
    ['#302650','#584591','#8369C2','#AB88ED','#C7A7FF','#E4CFFF','#F4EAFF','#FFFBFA'],
]
def mix(a,b,u):
    a=ImageColor.getrgb(a);b=ImageColor.getrgb(b)
    return '#%02x%02x%02x'%tuple(round(x*(1-u)+y*u) for x,y in zip(a,b))
def blank():
    return Image.new('RGBA',(N,N),(0,0,0,0))
def mask():
    return Image.new('L',(N,N),0)
def paste(im,shape,fill):
    im.paste(fill,(0,0,N,N),shape)
def dot(d,x,y,c):
    d.point((x,y),fill=c)
def box(d,x,y,w,h,c):
    d.rectangle((x,y,x+w-1,y+h-1),fill=c)
def oval(d,x,y,w,h,c):
    d.ellipse((x,y,x+w-1,y+h-1),fill=c)
def star(d,x,y,c,r=2):
    box(d,x-r,y,2*r+1,1,c)
    box(d,x,y-r,1,2*r+1,c)
    if r>=3:
        box(d,x-1,y-1,3,3,c)
    dot(d,x,y,WHITE)
def heart(d,x,y,c,s=0):
    for j,row in enumerate(('0110110','1111111','1111111','0111110','0011100','0001000')):
        for i,col in enumerate(row):
            if col=='1':dot(d,x+i,y+j,c)
    dot(d,x+1,y+1,'#FFE9EC')
def mv(m,x,y):
    cp=Image.new(m.mode,m.size)
    cp.paste(m,(x,y))
    return cp
def rim(im,m,c,deep=True):
    # step outline, softened diagonals
    dilate=ImageChops.lighter(ImageChops.lighter(mv(m,0,1),mv(m,0,-1)),ImageChops.lighter(mv(m,-1,0),mv(m,1,0)))
    if deep:
        dilate=ImageChops.lighter(dilate,mv(m,0,2))
    paste(im,dilate,c)
def paint(im,m,layer):
    im.paste(layer,(0,0),m)
def path(m,pts,c=255):
    ImageDraw.Draw(m).polygon(pts,fill=c)
def join(m,circles):
    d=ImageDraw.Draw(m)
    for (x1,y1,r1),(x2,y2,r2) in zip(circles,circles[1:]):
        n=max(1,abs(x2-x1),abs(y2-y1))
        for i in range(n+1):
            t=i/n
            x,y,r=round(x1*(1-t)+x2*t),round(y1*(1-t)+y2*t),round(r1*(1-t)+r2*t)
            oval(d,x-r,y-r,2*r+1,2*r+1,255)
def shade(im,m,c0,c1,c2,c3):
    paste(im,m,c0)
    paste(im,ImageChops.darker(m,mv(m,-1,-2)),c1)
    paste(im,ImageChops.darker(m,mv(m,-2,-4)),c2)
    paste(im,ImageChops.subtract(m,mv(m,1,1)),c3)
def mirror(x):
    return 55-x
def breeze(n):
    return (0,0,0,1,1,1,0,0,-1,-1,-1,0)[n%12]

# Each crest has its own outline; all other offsets use the same local anchors.
def mantle(v,cy,phase,side,back,mode):
    m=mask()
    d=ImageDraw.Draw(m)
    w=[36,30,32][v]-(4 if side else 0)
    h=[26,27,26][v]
    if mode=='mad':
        w+=2
    if mode=='sleep':
        w+=2;h-=5
    x=28-w//2
    y=cy+12-h
    oval(d,x,y,w,h,255)
    # Extend the cheeks to a soft flatter chin.
    oval(d,x+2,cy-5,w-4,17,255)
    if v!=0:
        oval(d,x,cy-9,w,19,255)
    if mode=='sleep':
        cy+=4
    if v==0:
        pts=[(16,cy-9),(22,cy-14),(25,cy-17),(28,cy-18),(32+phase,cy-18),(34+phase,cy-17),(34+phase,cy-16),(32,cy-15),(34,cy-14),(40,cy-8)]
    elif v==1:
        pts=[(14,cy-3),(17,cy-12),(22,cy-17),(28,cy-21),(33+phase,cy-23),(38+phase,cy-23),(40+phase,cy-22),(40+phase,cy-21),(37,cy-19),(36,cy-17),(36,cy-14),(40,cy-9),(42,cy-2)]
    else:
        pts=[(13,cy-4),(16,cy-12),(20,cy-17),(25,cy-20),(30+phase,cy-21),(35+phase,cy-21),(33,cy-18),(36,cy-18),(41+phase,cy-20),(42+phase,cy-19),(41,cy-15),(37,cy-12),(42,cy-6)]
    if side:pts=[(max(x-1,a-3),b) for a,b in pts]
    if back:pts=[(mirror(a),b) for a,b in pts]
    path(m,pts)
    return m,x,w,y

def wings(im,p,v,cy,n,mode,back,side):
    for flip in (False,True):
        if side and flip:continue
        f=blank();m=mask();d=ImageDraw.Draw(m)
        u=breeze(n+(1 if flip else 0))
        if mode in ('lift','mad'):u=-2
        if mode=='sleep':u=2
        if v==0:
            pts=[(15,-9),(10,-9+u),(7,-8+u),(4,-4+u),(4,1+u),(6,3+u),(8,3+u),(12,1+u),(17,1)]
        elif v==1:
            pts=[(19,-13),(14,-12),(10,-9+u),(8,-6+u),(4,-4+u),(2,-3+u),(2,-1+u),(4,1+u),(8,1+u),(6,4+u),(6,6+u),(9,7+u),(14,4+u),(17,3),(20,1)]
        else:
            pts=[(17,-10),(12,-9),(7,-11+u),(4,-11+u),(5,-7+u),(8,-4+u),(5,-4+u),(5,-2+u),(9,2+u),(16,3)]
        if side:
            pts=[(a+1,b) for a,b in pts]
        path(m,[(a,cy+b) for a,b in pts])
        rim(f,m,p[0])
        shade(f,m,p[1],p[2],p[3],p[5])
        d=ImageDraw.Draw(f)
        if v==0:
            box(d,7,cy-4+u,2,4,p[4]);box(d,9,cy-6+u,2,3,p[5])
        if v==1:
            box(d,6,cy-3+u,2,1,p[6]);box(d,8,cy-4+u,2,1,p[5]);dot(d,11,cy-6+u,p[6]);box(d,8,cy+3+u,2,1,p[4])
        if v==2:box(d,7,cy-9+u,2,2,p[5])
        if flip:f=f.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        im.alpha_composite(f)

def leg(im,p,pts,shine=True):
    m=mask();join(m,pts)
    rim(im,m,p[0],False)
    shade(im,m,p[1],p[2],p[3],p[4])
    x,y,r=pts[-1]
    d=ImageDraw.Draw(im)
    if shine:
        box(d,x-1,y-1,2,1,p[5])
        if r>=3:dot(d,x-2,y,p[5])
def feet(im,p,v,cy,n,mode,side):
    if mode=='lift':
        for flip in (False,True):
            f=blank();u=breeze(n+(6 if flip else 0))
            leg(f,p,[(15,cy+6,3),(15+u,cy+15,2),(12+u,cy+22,1)],False)
            if flip:f=f.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            im.alpha_composite(f)
    for flip in (False,True):
        f=blank()
        u=breeze(n+(5 if flip else 0))
        if mode=='lift':
            leg(f,p,[(19,cy+7,3),(19-u,cy+14,2),(17+2*u,cy+21,1)],False)
            leg(f,p,[(25,cy+8,3),(25+u,cy+17,2),(24+u,cy+23,2)])
        elif mode=='sleep':
            leg(f,p,[(20,cy+8,3),(15,cy+12,3),(10,cy+12,2)])
            leg(f,p,[(25,cy+9,3),(23,cy+12,3),(19,cy+12,3)])
        else:
            leg(f,p,[(19,cy+7,3),(17,cy+13,3),(14+u,cy+16,2)])
            if v==0:
                leg(f,p,[(25,cy+7,3),(24,cy+15,3),(23,cy+17+u,3)])
            elif v==1:
                leg(f,p,[(24,cy+8,3),(25,cy+13,3),(23+u,cy+18,2)])
            else:
                leg(f,p,[(25,cy+8,3),(24,cy+15,3),(21+u,cy+17,2)])
        if flip:f=f.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        if side:f=mv(f,2 if not flip else -1,0)
        im.alpha_composite(f)

def body(im,p,v,cy,n,mode,back,side):
    phase=breeze(n+2)
    m,x,w,top=mantle(v,cy,phase,side,back,mode)
    rim(im,m,p[0])
    skin=blank();d=ImageDraw.Draw(skin)
    d.rectangle((0,0,55,55),fill=p[1])
    oval(d,x,cy-33,w-1,43,p[2])
    oval(d,x,cy-31,w-2,39,p[3])
    oval(d,x+1,cy-29,w-4,33,p[4])
    # Wide left highlight, narrower reflected band on right-hand side.
    oval(d,x+2,cy-31,w-8,28,p[5])
    oval(d,x+5,cy-18,w-9,21,p[4])
    if v==1 and not back:
        path(skin,[(16,cy-10),(24,cy-17),(35+phase,cy-24),(42,cy-25),(42,cy-21),(33,cy-17),(31,cy-14),(25,cy-15)],p[5])
    if not back:
        cx=28+(8 if side else 0)
        width=[34,30,32][v]
        # Silky light face mask with warm highlights under the eyes.
        y=cy-6
        if mode=='sleep': y+=1
        oval(d,cx-width//2,y,width,17,p[5])
        oval(d,cx-width//2+1,y+1,width-2,16,p[6])
        oval(d,cx-width//2+2,y+2,width-4,14,p[7])
        if side:
            oval(d,26,y+1,9,14,p[4]);oval(d,30,y+1,7,14,p[6]);oval(d,32,y+2,10,13,p[7])
    else:
        for i in range(3):
            y=cy-6+4*i
            for j in range(10):
                h=j//3
                box(d,18+j,y+h,1,2,p[3-i//2]);box(d,37-j,y+h,1,2,p[3-i//2])
    # Gel rim and tiny scattered highlights.
    right=ImageChops.subtract(m,mv(m,-1,-1))
    topedge=ImageChops.subtract(m,mv(m,1,1))
    paste(skin,right,p[2]);paste(skin,topedge,p[5])
    if v==0:
        fx,fy=x+6,cy-11
    elif v==1:
        fx,fy=x+7,cy-13
    else:
        fx,fy=x+6,cy-13
    if mode=='sleep':fy+=4
    if back:fx+=3
    box(d,fx,fy,3,2,WHITE);box(d,fx-1,fy+1,2,2,WHITE)
    box(d,fx-2,fy+3,2,1,p[6])
    box(d,fx+5,fy-2,2,2,WHITE)
    box(d,x+w-4,cy-6,1,3,p[5])
    dot(d,x+w-5,cy-8,p[6])
    if not side and not back:
        if v==1:
            # paired brush strokes, based on the InkChat speech-bubble mark
            for i in range(7):
                box(d,26+i,cy-11-(i+1)//4,1,2 if i in (2,3,4,5) else 1,WHITE)
            for i in range(5):box(d,26+i,cy-8-(i+1)//4,1,1,WHITE)
        elif v==0:
            box(d,34,cy-10,2,2,p[5]);dot(d,37,cy-8,WHITE)
    paint(im,m,skin)
    if v==1 and not back and side:
        d=ImageDraw.Draw(im)
        box(d,33,cy-10,4,1,WHITE);box(d,34,cy-8,3,1,WHITE)
    if v==2:
        d=ImageDraw.Draw(im)
        sy=cy-10+(2 if mode=='sleep' else 0)
        sx=19 if back else 30 if side else 36
        for i in range(5):
            box(d,sx-1+i,sy-1-i//3,1,3,p[1])
        star(d,sx,sy-1,GOLD,3)

def face(im,p,v,cy,n,mode,side):
    d=ImageDraw.Draw(im)
    y=cy+1
    eyes=[(20,35),(21,34),(20,35)][v]
    happy=mode in ('love','hi','yay')
    for right in ([True] if side else [False,True]):
        cx=36 if side else eyes[int(right)]
        cheeks=cx+(-4 if side else 1 if right else -1)
        oval(d,cheeks-2,y+4,5 if mode!='love' else 6,3,'#FF9FBD' if mode!='love' else '#FF8EB2')
        box(d,cheeks-1,y+4,1,2,'#FFE0E7');dot(d,cheeks+1,y+4,WHITE)
        if mode=='sleep' or (mode=='love' and n<7):
            line=[(cx-3,y+1),(cx-2,y+2),(cx+1,y+2),(cx+2,y+1)]
            d.line(line,fill=EYE,width=1)
            box(d,cx-2,y+1,4,1,EYE)
        elif mode=='mad':
            for j in range(3):
                box(d,cx+(-3+2*j if not right else 1-2*j),y-2+j,2,2,EYE)
            box(d,cx-1,y,3,3,EYE)
        elif mode=='lift':
            oval(d,cx-3,y-3,7,7,EYE);oval(d,cx-2,y-2,5,5,WHITE);box(d,cx-1,y,2,3,EYE)
        elif mode=='love' and n>=7:
            oval(d,cx-2,y-2,5,5,EYE);box(d,cx-1,y-1,2,2,WHITE)
        elif happy or (v==2 and right and 5<=n<=8 and mode=='front'):
            d.line([(cx-3,y+1),(cx-1,y-1),(cx,y-1),(cx+2,y+1)],fill=EYE,width=2)
            if v==2 and not happy:
                box(d,cx-2,y+1,5,1,EYE)
        elif n==10 and mode not in ('work','side'):
            box(d,cx-2,y+1,5,2,EYE)
        else:
            h=6 if v==0 else 5
            cx+=1 if side else 0
            oval(d,cx-2,y-2,5,h,EYE)
            box(d,cx-1,y-1,2,2 if v==0 else 1,WHITE)
            dot(d,cx+1,y+h-4,p[3])
            if v==2 and not side:
                by=y-4+(0 if right else -1)
                d.line([(cx-2,by),(cx+1,by-1 if right else by+1)],fill=p[1],width=1)
    xx=27+(15 if side else 0)
    if mode in ('mad','lift','sleep'):
        if mode=='mad':
            d.line([(25,y+5),(27,y+3),(28,y+3),(30,y+5)],fill=p[0],width=2)
        elif mode=='lift':
            oval(d,25,y+2,6,6,EYE);box(d,27,y+5,2,2,PEACH)
        else:
            box(d,27,y+4,2,1,p[1])
    elif mode=='front' and v==2 and 5<=n<=8:
        d.line([(25,y+3),(28,y+4),(30,y+3)],fill=p[0],width=1)
        box(d,29,y+4,1,1,p[1])
    elif happy:
        oval(d,25,y+1,6,5,EYE);box(d,26,y+4,4,2,PEACH)

def arms(im,p,v,cy,n,mode,side,back):
    for flip in (False,True):
        f=blank()
        u=breeze(n+(5 if flip else 0))
        if mode=='lift':
            pts=[(16,cy+10,2),(11,cy+14,2),(8+u*3,cy+17+u,2)]
        elif mode=='sleep':
            pts=[(15,cy+10,3),(15,cy+12,3),(24,cy+12,3),(26,cy+12,2)]
        elif mode=='love':
            pts=[(14,cy+10,3),(12,cy+7+u,3),(15,cy+6+u,2)]
        elif mode=='mad':
            pts=[(15,cy+8,3),(9,cy+9+u,3),(10,cy+14+u,2),(14,cy+13,2)]
        elif mode=='yay' or (mode=='hi' and flip):
            pts=[(15,cy+9,3),(8,cy+7,3),(6-u,cy+1+2*u,3)]
        elif mode=='work':
            if v==0:pts=[(14,cy+7,3),(11,cy+11,3),(15,cy+14,2)]
            elif v==1 and flip:pts=[(16,cy+8,3),(12,cy+11,3),(17+u,cy+14-u,2)]
            else:pts=[(15,cy+7,3),(14,cy+10,2),(18+u,cy+14+u,2)]
        elif v==0:
            pts=[(16,cy+10,2),(14,cy+12,3),(10+u,cy+13,3),(8+u,cy+11,2)]
        elif v==1:
            pts=[(17,cy+10,2),(14,cy+14,3),(9,cy+15,2),(6,cy+14+u,2),(6,cy+12+u,1)]
        elif not flip:
            pts=[(16,cy+9,2),(11,cy+11,3),(7,cy+9+u,2),(6,cy+6+u,2)]
        else:
            pts=[(16,cy+10,2),(11,cy+12,3),(13,cy+14,2),(17,cy+13,2)]
        leg(f,p,pts)
        if side:
            if flip:continue
            f=mv(f,10,1)
        if flip:f=f.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        im.alpha_composite(f)

def inkdrop(d,x,y,p,r=2):
    if r==1:
        box(d,x,y-1,1,1,p[0]);box(d,x-1,y,3,2,p[1]);dot(d,x,y,p[5]);return
    pathpts=[(x,y-r-1),(x-r,y),(x-r,y+2),(x-r+1,y+3),(x+r-1,y+3),(x+r,y+2),(x+r,y)]
    d.polygon(pathpts,fill=p[1],outline=p[0])
    box(d,x-1,y,2,1,p[5])
def specs(d,p,y,n):
    for x in [15,30]:
        d.rounded_rectangle((x,y,x+10,y+9),radius=3,outline=p[0],width=1)
        box(d,x+1,y,9,1,p[0])
        box(d,x+2,y+2,1,2,WHITE)
        dot(d,x+3,y+1,WHITE)
        box(d,x+2,y+9,7,1,p[1])
    box(d,25,y+3,6,1,p[0])
    box(d,13,y+1,3,2,p[0]);box(d,40,y+1,3,2,p[0])

def desk(im,v,cy,n,p):
    d=ImageDraw.Draw(im)
    if v==0:
        # A book with a moving page corner and an apricot bookmark
        y=cy+11
        for flip in [False,True]:
            f=blank();dd=ImageDraw.Draw(f)
            dd.polygon([(11,y-1),(16,y-2),(23,y-2),(27,y),(28,y+1),(28,y+12),(11,y+10)],fill='#397792',outline=INK)
            dd.polygon([(12,y-1),(16,y-3),(23,y-3),(27,y-1),(27,y+9),(23,y+7),(12,y+7)],fill=WHITE,outline=INK)
            box(dd,13,y+2,13,5,'#A7E4D9');box(dd,13,y,13,2,'#62C5C3')
            box(dd,16,y-1,7,1,p[5])
            if flip:f=f.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            im.alpha_composite(f)
        box(d,33,y+1,3,7,INK);box(d,33,y,2,6,GOLD)
        if 2<=n<=9:
            x=[34,33,32,31,29,27,25,24][n-2]
            d.polygon([(27,y+8),(x,y+5),(x+1,y-6),(27,y)],fill='#FFF3D7',outline=p[1])
        for x in [10,41]:
            oval(d,x,y+3,5,6,p[0]);oval(d,x+1,y+4,3,4,p[3]);dot(d,x+1,y+4,p[5])
    elif v==1:
        y=cy+13
        d.polygon([(15,y),(37,y),(42,y+10),(11,y+10)],fill=p[2],outline=p[0])
        d.polygon([(15,y-2),(37,y-2),(41,y+8),(12,y+8)],fill='#FFFAED',outline=p[0])
        box(d,17,y+1,9,1,p[5]);box(d,16,y+3,6,1,p[5])
        box(d,15,y+5,3,1,p[4]);box(d,20,y+5,4,1,p[4])
        # a long arm turns into an ink pen
        u=breeze(n)
        x=26+int(n*0.8)
        sy=y+4+(n%3==0)
        if n>8:sy-=2
        d.line([(26,y+5),(min(34,x),y+5)],fill=p[0])
        leg(im,p,[(41,cy+9,3),(41,cy+13+u,3),(x+3,sy-4,2),(x,sy,1)],False)
        dot(d,x,sy+1,p[0]);dot(d,x+2,sy-2,p[4])
        # a tiny inkwell on the outer edge of the note
        box(d,6,y+3,6,5,p[0]);box(d,7,y+1,4,2,p[0]);box(d,7,y+4,4,2,p[2]);dot(d,7,y+4,WHITE)
        if n>5:
            d.line([(26,y+3),(29,y+2),(32,y+2)],fill=p[1],width=1)
        if n>=8:star(d,18,y-2,GOLD,2)
        box(d,11,y+1,5,3,p[1]);box(d,11,y+1,4,2,p[4])
    else:
        specs(d,p,cy-3+(1 if n>=9 else 0),n)
        y=cy+13
        d.polygon([(12,y-1),(43,y-1),(47,y+7),(47,y+10),(8,y+10),(8,y+7)],fill=p[1],outline=p[0])
        d.polygon([(13,y-1),(42,y-1),(46,y+7),(9,y+7)],fill=p[5],outline=p[0])
        for j in range(3):
            for i in range(6+j):
                x=14-j*2+i*4
                box(d,x,y+j*2+1,3,1,WHITE if (j+i+n)%5 else GOLD)
        box(d,21,y+5,13,1,WHITE)
        for i in range(2):
            u=(n//2+i)%2
            x=17+i*20+breeze(n+i*4)*2
            leg(im,p,[(13+i*29,cy+8,2),(x,cy+12+u*3,2)])
        star(d,46,cy-13+breeze(n),GOLD)
        if n>=7:star(d,9,cy-13,'#6DDACC')

def expression(im,v,cy,n,p,mode):
    d=ImageDraw.Draw(im)
    if mode=='sleep':
        for x,y,sz in [(39,14,4),(45,6,6)]:
            y+=breeze(n)
            box(d,x,y,sz,1,p[3]);box(d,x,y+sz-1,sz,1,p[3])
            for i in range(sz):dot(d,x+sz-1-i,y+i,p[3])
        if v==0:
            x=29;y=cy+3;r=2+(n//4)
            oval(d,x-r,y-r,2*r+1,2*r+1,'#73AFD9');oval(d,x-r+1,y-r+1,2*r-1,2*r-1,'#C6EEF6')
            dot(d,x-1,y-1,WHITE)
        if v==2:star(d,12,22+breeze(n),GOLD)
        if v==1:
            for x,y in [(10,20),(6,25)]:
                dot(d,x,y+breeze(n),p[3])
                star(d,x,y+breeze(n),p[4],1)
    elif mode=='lift':
        # Tiny splash to either side. Keep the brow and crest clear.
        for x in [6,46]:
            y=9+breeze(n)
            d.line([(x,y),(x+2 if x<12 else x-2,y+4)],fill='#9872DD',width=2)
            d.line([(x-3 if x<12 else x+3,y+6),(x,y+7)],fill='#9872DD',width=2)
        if v==2:inkdrop(d,49,39+breeze(n),p,1)
    elif mode=='love':
        u=breeze(n)
        heart(d,5,9-u,'#F05888');heart(d,42,7+u,'#FF709D')
        if v==0 or n>6:star(d,16,6+u,GOLD)
        if v==1:star(d,49,17+u,'#EC718A')
        if v==2:star(d,9,17+u,GOLD)
    elif mode=='mad':
        x,y=8,10+breeze(n)
        for dx in [-1,1]:
            for dy in [-1,1]:
                d.line([(x+dx,y+4*dy),(x+dx,y+2*dy),(x+dx*2,y+dy),(x+dx*4,y+dy)],fill='#EF4C6C',width=2)
        if v!=0 or n>6:
            inkdrop(d,48,13-breeze(n)*2,p,2)
            inkdrop(d,43,9-breeze(n),p,1)
        if n>=9:
            inkdrop(d,23,cy-5,p,2);dot(d,19,cy-3,p[1])
    elif mode=='hi':
        star(d,8,11+breeze(n),GOLD,3)
        if 2<=n<=9:
            fx=[35,42,43][v]+min(n-1,5)
            inkdrop(d,fx,8-abs(breeze(n))*3,p,1 if n in (2,9) else 2)
        if n>=4:star(d,46,12-breeze(n),'#8C78F4',2)
    elif mode=='mail':
        y=cy+9+breeze(n)
        d.rounded_rectangle((14,y,41,y+14),radius=2,fill=WHITE,outline=INK,width=1)
        d.line([(15,y+12),(25,y+4),(30,y+4),(40,y+12)],fill='#A596D9')
        d.polygon([(15,y+1),(40,y+1),(28,y+9)],fill='#E9E1FF',outline=p[1])
        heart(d,25,y+5,'#FC5D90')
        star(d,44,y+2,GOLD)
    elif mode=='yay':
        star(d,7,11+breeze(n),GOLD,3)
        star(d,47,15-breeze(n),'#60CFC5',2)
        if n>=5:heart(d,12,6-breeze(n),'#FE6596')
    elif mode=='work':
        desk(im,v,cy,n,p)

def sprite(v,mode='front',n=0):
    n=n%12
    im=blank()
    p=palettes[v].copy()
    if mode in ('love','mad'):
        for i in range(2,7):
            p[i]=mix(p[i],'#FF739B' if mode=='mad' else '#FEA1D6',.18+.10*(i-2)+.07*breeze(n))
    if mode=='sleep':
        for i in range(1,6):p[i]=mix(p[i],'#6158C0',.32)
    side=mode=='side'
    back=mode=='back'
    cy=[28,28,28][v]+breeze(n)
    if mode=='lift':cy=25+breeze(n)
    if mode=='sleep':cy=35+(1 if n>=6 else 0)
    if mode=='work':cy=26+(1 if n//3%2 else 0)
    if mode in ('hi','yay'):cy=28-abs(breeze(n))*2
    if mode=='mad':cy=28+(n%2)
    wings(im,p,v,cy,n,mode,back,side)
    feet(im,p,v,cy,n,mode,side)
    body(im,p,v,cy,n,mode,back,side)
    if not back:face(im,p,v,cy,n,mode,side)
    arms(im,p,v,cy,n,mode,side,back)
    expression(im,v,cy,n,p,mode)
    return im


def young(v,mode,cy,n,p,expressionMode=None):
    f=blank()
    wings(f,p,v,cy,n,mode,False,False)
    feet(f,p,v,cy,n,mode,False)
    body(f,p,v,cy,n,mode,False,False)
    face(f,p,v,cy,n,expressionMode or mode,False)
    arms(f,p,v,cy,n,mode,False,False)
    return f

def book(t):
    p=palettes[0];n=t%12
    if t<15:return sprite(0,'work',n)
    if t<22:
        y=26+(t-15)//2
        f=young(0,'work',y,n,p,'sleep' if t>=16 else 'front')
        desk(f,0,27,n,p)
        return f
    if t<42:
        f=young(0,'sleep',35+t//7%2,n,p)
        d=ImageDraw.Draw(f)
        # closed book as a pillow
        box(d,10,49,36,6,p[0]);box(d,11,49,34,4,'#47B6AF')
        box(d,14,50,31,2,WHITE);box(d,36,50,3,5,GOLD)
        if t<39:
            r=1+(t-22)//3
            x,y=29+r,39-r
            oval(d,x-r,y-r,2*r+1,2*r+1,'#73AFD9');oval(d,x-r+1,y-r+1,2*r-1,2*r-1,'#C6EEF6')
            box(d,x-r+1,y-1,1,2,WHITE);dot(d,x-r+2,y-2,WHITE)
            for x,y,w in [(38,15,4),(43,9,6)]:
                y+=breeze(n);box(d,x,y,w,1,p[3]);box(d,x,y+w-1,w,1,p[3])
                for i in range(w):dot(d,x+i,y+w-1-i,p[3])
        else:
            star(d,35,34,'#45B0C7',4-(t-39));star(d,41,28,'#6CC2D5',2)
            star(d,32,28,'#5CA2CD',1)
        return f
    if t<49:
        f=sprite(0,'lift',n)
        d=ImageDraw.Draw(f)
        box(d,10,51,36,4,p[0]);box(d,11,51,34,3,'#47B6AF')
        box(d,13,52,32,1,WHITE);box(d,36,52,3,3,GOLD)
        return f
    f=young(0,'work',26,n,p,'lift' if t<=53 else 'front')
    book=blank();desk(book,0,26,0,p)
    f.alpha_composite(book.crop((0,34,56,56)).transpose(Image.Transpose.ROTATE_180),dest=(0,32))
    d=ImageDraw.Draw(f)
    if t>54:
        inkdrop(d,45,11+breeze(n),['#3A6193','#79D2ED',*p[2:]])
        box(d,9,10,2,2,p[2]);box(d,13,10,2,2,p[2]);box(d,17,10,2,2,p[2])
    return f


p=palettes[0]
def glasses(im,cy,angle=0):
    d=ImageDraw.Draw(im)
    for i,x in enumerate((20,35)):
        y=cy+1+angle*i
        d.rounded_rectangle((x-5,y-5,x+5,y+5),radius=4,outline=p[0],width=1)
        box(d,x-3,y-4,2,1,WHITE);dot(d,x-4,y-3,WHITE)
        box(d,x-2,y+5,5,1,p[1])
        box(d,x+5 if i else x-7,y-3,3,2,p[0])
    d.line([(25,cy),(27,cy-1),(29,cy-1+angle),(30,cy+angle)],fill=p[0])
def pen(im,cy,i):
    d=ImageDraw.Draw(im)
    y=42
    d.polygon([(14,39),(38,39),(42,51),(11,51)],fill=p[2],outline=p[0])
    d.polygon([(14,38),(38,38),(41,49),(11,49)],fill='#FFFBEE',outline=p[0])
    for j in range(3):
        length=max(0,min(i-j*6,6))
        if length>0:
            x=17-j
            for k in range(length):box(d,x+k*2,41+j*3,1 if k==1 else 2,1,p[2])
    if i<18:
        x=17-i//6+2*(i%6);ey=41+i//6*3-(i%2)
    else:x,ey=[(28,46),(30,44),(33,40),(35,40)][min(3,i-18)]
    leg(im,p,[(40,cy+9,3),(40,42,3),(x+6,ey-2,2),(x+1,ey-1,1)],False)
    box(d,x,ey,2,1,p[0]);dot(d,x+3,ey-2,p[4])
    leg(im,p,[(15,cy+9,2),(11,41,3),(14,43,2)])
    box(d,4,46,6,6,p[0]);box(d,5,44,4,2,p[0]);box(d,5,47,4,2,p[2]);dot(d,6,47,p[6])
def seal(im,cy,t):
    y=cy+11
    d=ImageDraw.Draw(im)
    d.rounded_rectangle((14,y,41,y+14),radius=2,fill=WHITE,outline=INK,width=1)
    d.line([(15,y+12),(25,y+4),(30,y+4),(40,y+12)],fill='#A596D9')
    d.polygon([(15,y+1),(40,y+1),(28,y+9)],fill='#E9E1FF',outline=p[1])
    if t>=61:
        heart(d,25,y+5,p[1])
        if t>=64:star(d,36,y+2,GOLD,2)
    leg(im,p,[(13,cy+8,2),(11,cy+13,3),(15,cy+16,2)])
    if t<52 or t>=65:
        leg(im,p,[(42,cy+8,2),(44,cy+13,3),(40,cy+16,2)])
    else:
        x,ey=[(38,9),(35,6),(31,3),(28,2),(28,2),(28,3),(28,5),(28,9),(28,14),(28,18),(28,18),(29,18),(33,17)][t-52]
        leg(im,p,[(41,cy+9,2),(42,cy+13,3),(x,cy+ey,3)])
        if 56<=t<=61:box(d,x-1,cy+ey+2,3,1,p[0])

def film(t):
    n=t%12
    if t<=10:return sprite(0,'front',n)
    if t<=17:
        cy=28
        im=sprite(0,'front',0)
        g=[43,40,36,32,28,27,28][t-11]
        glasses(im,g)
        leg(im,p,[(41,36,2),(44,34,2),(41,g,2)])
        if t>=15:star(ImageDraw.Draw(im),42,20,GOLD,3 if t==16 else 2)
        return im
    if t<=41:
        cy=27+int(n//3%2>0)
        im=young(0,'work',cy,n,p)
        glasses(im,cy)
        pen(im,cy,t-18)
        if t in range(36,42):
            d=ImageDraw.Draw(im)
            x,y=[(27,44),(28,42),(29,39),(30,34),(29,31),(28,29)][t-36]
            inkdrop(d,x,y,p,1 if t<38 else 2)
            if t>=39:
                dot(d,x+3,y+3,p[1]);dot(d,x-3,y+2,p[1])
        return im
    if t<=69:
        cy=26+(1 if t>=46 else 0)
        im=young(0,'front',cy,n,p,'lift' if t<51 else 'sleep' if t<57 else 'front')
        d=ImageDraw.Draw(im)
        if 42<=t<=50:
            if t<46:glasses(im,cy-1,2)
            for x in (11,44):
                d.line([(x,13),(x+(2 if x<28 else -2),16)],fill=p[2],width=2)
            if t>=45:
                inkdrop(d,47,10+breeze(n),['#3A6193','#79D2ED',*p[2:]])
        if t<56:
            oval(d,25,cy-1,6,5,p[0]);box(d,26,cy,2,1,p[4])
            dot(d,31,cy-2,p[1]);dot(d,24,cy+3,p[1]);dot(d,27,cy-3,p[1])
        if t<47:pen(im,cy,22)
        else:seal(im,cy,t)
        if t>=62:
            star(d,11,12+breeze(n),GOLD,3)
            star(d,44,16-breeze(n),'#ED809A',2)
        return im
    if t<=85:
        cy=26+breeze(n)
        im=young(0,'front',cy,n,p,'yay')
        d=ImageDraw.Draw(im);seal(im,cy,t)
        heart(d,7,10+breeze(n),'#F36797');heart(d,42,7-breeze(n),'#FF86B1')
        star(d,37,8+breeze(n),GOLD,2)
        if t>=76:
            heart(d,25,cy+16,'#F05888')
        return im
    if t<92:
        im=sprite(0,'yay',n)
        e=blank()
        de=ImageDraw.Draw(e)
        de.rounded_rectangle((14,37,41,51),radius=2,fill=WHITE,outline=INK,width=1)
        de.line([(15,49),(25,41),(30,41),(40,49)],fill='#A596D9')
        de.polygon([(15,38),(40,38),(28,46)],fill='#E9E1FF',outline=p[1])
        heart(de,25,42,'#F05888')
        im.alpha_composite(mv(e,(t-86)*8,-(t-86)*6))
        return im
    return sprite(0,'front',(t-92)%12)

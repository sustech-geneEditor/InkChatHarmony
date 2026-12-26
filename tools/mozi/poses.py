"""Motion loops for the 56×56 cuttlefish. Frame numbers are local to each clip."""
import math
from PIL import Image, ImageDraw
from art import (blank, leg, p, box, oval, star, heart, inkdrop, breeze, young, sprite, mv,
                 WHITE, GOLD, INK, EYE, PEACH, specs, desk, expression)
from rails import top, wall, wall_letter, wall_tool, laptop, web_letter, snapshot, prop, letter, disk, BLUSH, GLASS, MINT

PROPS = ('watch','history','note','keyboard','error','wait','queued','switch','stamp',
         'abacus','stack','charge','low','spark','saved','observe','brake','read','think','pace',
         'busy','heart','celebrate','splat','sweat')
WALL = ('wallWalk','wallIdle','wallSleep','wallHeart','wallPress','mailLeft','mailRight',
        'wallLaptop','laptopTop','webMail','webMailMirror','webSweat','wallSweat')
CARDS = ('cardSleep','cardMail','cardBusy')
TOOLS = ('watch','web','history','note','keyboard','error','wait','queued','switch','stamp',
         'abacus','stack','charge','low','spark','saved','observe','brake','think','pace','busy')


def flatten(im, amount):
    # Compress at a fixed ground contact while expanding to the sides.
    w, h = 56+amount//3, 56-amount
    f = blank()
    f.paste(im.resize((w,h),Image.Resampling.NEAREST), ((56-w)//2,56-h))
    return f


def forward(n, mode='front', eyes=None, dy=0):
    return young(0, mode, 28+breeze(n)+dy, n, p, eyes)


def roll(f, deg):
    return f.rotate(deg, Image.Resampling.NEAREST)


def tools(a, n):
    u = breeze(n)
    if a=='read': return sprite(0,'work',n)
    if a=='web': return laptop(n)
    f = forward(n,'work','sleep' if a=='low' else 'lift' if a in ('error','brake') else 'front',-1)
    if a=='pace':
        f = mv(sprite(0,'side',n),-2,-abs(u))
    if a=='think':
        leg(f,p,[(13,37,3),(20,44,3),(27,37+u,2)])
    if a in ('watch','wait','error','saved','switch','charge','brake','stamp'):
        leg(f,p,[(40,33,3),(45,39,2),(39,42+u,2)])
    if a in ('busy','stack','queued','keyboard'):
        specs(ImageDraw.Draw(f),p,23+u,n)
    if a=='busy':
        leg(f,p,[(41,34,2),(48,24+u,2),(42,11+u,2)])
        f.alpha_composite(letter(n,True))
        f.alpha_composite(prop('sweat',n))
    f.alpha_composite(prop(a,n))
    return f


def travel(a,n):
    u=breeze(n)
    if a in ('spin','twirl'):
        if a=='spin':
            side=sprite(0,'side',n)
            return [sprite(0,'front',n),side,sprite(0,'back',n),side.transpose(Image.Transpose.FLIP_LEFT_RIGHT)][n//3]
        f=roll(mv(sprite(0,'yay',n),0,-2),-30*n)
        return f
    if a=='climb':
        return wall('wallWalk',n)
    if a=='glide':
        f=mv(forward(n,'lift','front',-3),0,3*u)
        for i in [0,1]:
            disk(ImageDraw.Draw(f),5+6*i,29-n*2+5*i,2, '#4CA1C9',GLASS)
        return f
    if a in ('flee','run','walk','sneak','return','tiptoe','slide','skate','wobble'):
        phase=n*2%12 if a in ('flee','run') else n
        k=breeze(phase)
        f=sprite(0,'side',phase)
        if a=='run': f=roll(mv(f,0,-abs(k)*3),-10)
        if a=='walk': f=mv(f,0,-abs(k))
        if a=='wobble': f=roll(f,12*k)
        if a=='tiptoe':
            f=mv(f,0,-4)
            for x in [20,32]:
                leg(f,p,[(x,39,3),(x,47+k,2),(x+3,50+k,1)])
        if a=='sneak':
            f=flatten(f,8+u)
            leg(f,p,[(15,37,2),(23,33,2),(38,34+u,2)])
        if a in ('flee','return'):
            f=mv(f,0,-abs(u)*2)
            if a=='flee':f.alpha_composite(prop('sweat',n))
            else:heart(ImageDraw.Draw(f),11,7+u,BLUSH)
        if a in ('skate','slide'):
            f=flatten(roll(f,-7),6+u) if a=='slide' else roll(f,6*u)
            d=ImageDraw.Draw(f)
            box(d,11,51,33,2,INK)
            box(d,14,50,27,1,GLASS)
            if a=='skate':
                for x in [17,38]:disk(d,x,53,2,INK,BLUSH)
            else:
                for i in range(3):box(d,4+i*3,45+i*3,4+u,1,MINT)
        if a in ('run','flee'):
            for j in range(3):
                box(ImageDraw.Draw(f),j%2*4,32+j*5,7+u+j,2,p[3])
        return f
    if a in ('held','swing','fall','startle'):
        f=sprite(0,'lift',n)
        if a=='swing':f=roll(f,9*u)
        if a=='fall':
            for i in [0,1,2,3]:
                box(ImageDraw.Draw(f),9+i*12,i%2*3,1,5+(i+n)%4,p[3])
        if a=='held':
            leg(f,p,[(15,33,2),(8+u,41,2),(5,47+2*u,1)])
            leg(f,p,[(40,33,2),(48-u,40,2),(50,47-2*u,1)])
        if a=='startle':
            f=mv(f,0,-abs(u)*4)
            star(ImageDraw.Draw(f),40,8+u,GOLD,4)
        return f
    if a=='hop':
        return mv(sprite(0,'yay',n),0,2-abs(u)*4)
    if a=='land':return flatten(forward(n,'front','sleep'),[13,11,9,7,5,3,1,0,1,2,1,0][n])
    if a=='bounce':return flatten(forward(n,'lift','front',-2),[0,2,6,9,11,9,6,3,0,1,1,0][n])
    if a=='flip':return roll(forward(n,'front','lift'),[0,30,80,140,175,180,180,185,225,279,325,360][n])
    if a=='dizzy':
        f=roll(forward(n,'front','sleep'),6*u)
        for i in range(3):
            ang=math.pi*(n/6+i*2/3)
            star(ImageDraw.Draw(f),28+round(17*math.sin(ang)),6+round(4*math.cos(ang)),GOLD,3)
        return f
    if a=='hide' or a=='peek':
        return mv(sprite(0,'front',n),0,18+u*5 if a=='hide' else 11+u*5)


def sleep_pose(a,n):
    u=breeze(n)
    if a=='yawn':
        f=forward(n,'sleep','sleep')
        oval(ImageDraw.Draw(f),25,31,6,5+u*3,EYE)
        return f
    if a=='wake':
        return sprite(0,'sleep',n) if n<4 else sprite(0,'lift',n) if n<9 else sprite(0,'front',n)
    if a=='nod':
        return forward(n,'front','sleep' if u>=0 else 'front',2*u)
    if a=='lie':
        return flatten(forward(n,'sleep','front'),9+u)
    f=sprite(0,'sleep',n)
    d=ImageDraw.Draw(f)
    if a=='night':
        d.polygon([(9,28),(14,20),(26,16),(40,12+u),(35,18),(43,25)],fill=p[2],outline=INK)
        d.line([(10,27),(22,24),(41,25)],fill=WHITE,width=3)
        disk(d,41,12+u,3,p[1],WHITE)
        star(d,24,20,GOLD,2)
    if a=='bubbles':
        for i in range(3):
            disk(d,6+7*i,31-((n+4*i)%12)*2,2+i%2,'#56B5DE',GLASS)
    if a=='snore':
        for r in (3,6,9):
            d.arc((37-r+u,39-r,37+r+u,39+r),-48,48,fill=p[2],width=2)
    if a=='pillow':
        d.rounded_rectangle((7,42+u,47,54),radius=4,fill='#FFD4E3',outline=INK)
        for x in [15,25,35]:heart(d,x,45+u,BLUSH)
    if a=='cover':
        d.rounded_rectangle((5,40-u,49,55),radius=5,fill='#73C5BC',outline=INK)
        box(d,7,41-u,41,4,GLASS)
        for x in [12,22,32,42]:star(d,x,49+u,WHITE,2)
    if a=='dream':
        disk(d,18,14+u,10,p[1],WHITE)
        disk(d,28,23+u,2,p[1],WHITE)
        heart(d,15,12+u,BLUSH)
    return f

def motion(a,n):
    if a.startswith('top'):return top(a,n)
    if a=='wallLaptop':return laptop(n,'left')
    if a=='laptopTop':return laptop(n,'top')
    if a=='webMail':return web_letter()
    if a=='webMailMirror':return web_letter().transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    if a in ('webSweat','wallSweat'):
        f=blank()
        x,y = (50,19) if a=='wallSweat' else (32,5)
        inkdrop(ImageDraw.Draw(f),x,y+breeze(n),[INK,GLASS,*p[2:]])
        return f
    if a in ('mailLeft','mailRight'):return wall_letter(n,a=='mailRight')
    if a.startswith('wall_'):return wall_tool(a[5:],n)
    if a in WALL:return wall(a,n)
    if a in CARDS or a=='edge':return snapshot(a,n)
    if a.startswith('prop_'):return prop(a[5:],n)
    if a=='letterSmall' or a=='letterBig':return letter(n,a=='letterSmall')
    if a=='read' or a in TOOLS:return tools(a,n)
    if a in ('sleep','night','bubbles','snore','pillow','cover','dream','nod','lie','yawn','wake'):
        return sleep_pose(a,n)
    f=travel(a,n)
    if f is not None:return f
    u=breeze(n)
    if a=='idle':return sprite(0,'front',n)
    if a=='hello':return sprite(0,'hi',n)
    if a=='wave':
        f=forward(n,'hi','front')
        leg(f,p,[(43,36,3),(50,29,3),(46+4*u,20,2)])
        return f
    if a=='mail':
        f=forward(n,'hi','yay',-2)
        f.alpha_composite(letter(n))
        return f
    if a=='blink':return forward(n,'front','sleep' if n in [2,3,7,8] else 'front')
    if a=='tilt':return roll(sprite(0,'front',n),[0,2,6,9,10,9,6,2,0,-2,-2,0][n])
    if a=='stare':return forward(n,'front','lift')
    if a=='celebrate':return sprite(0,'yay',n)
    if a=='heart':return sprite(0,'love',n)
    if a=='angry':return sprite(0,'mad',n)
    if a=='dance':return roll(mv(sprite(0,'yay',n),0,-abs(u)),10*u)
    if a=='fin':
        f=forward(n,'front','front')
        # Pull the tips of the fins up in alternating waves.
        for x in [0,45]:
            tip=f.crop((x,13,x+11,37))
            f.paste((0,0,0,0),(x,13,x+11,37))
            f.paste(tip,(x,13+(4 if x else -4)*u))
        return f
    if a=='peekBack':
        if n<6:return sprite(0,'back',n)
        return sprite(0,'side',n) if n<9 else sprite(0,'front',n)
    if a in ('puff','curl'):
        return flatten(forward(n,'mad' if a=='puff' else 'sleep','front' if a=='puff' else 'sleep'),5+u*4)
    if a=='sneeze':
        f=forward(n,'front','sleep' if n>=5 else 'front')
        if n>=5:
            f=flatten(f,8-(n-5))
            for i in [0,1,2]:inkdrop(ImageDraw.Draw(f),27+(i-1)*((n-4)*2),35+2*(n-5),p,1)
        return f
    if a=='shy':
        return forward(n,'love','love')
    if a=='double':
        f=roll(forward(n,'love','yay'),u*7)
        heart(ImageDraw.Draw(f),40,8+u,BLUSH)
        return f
    if a=='annoyed':
        f=forward(n,'mad','mad')
        for side in (-1,1):
            box(ImageDraw.Draw(f),26+side*16,9+u,4,2,BLUSH)
        return f
    if a in ('splat','warn'):
        f=forward(n,'mad','mad' if n<5 else 'lift')
        d=ImageDraw.Draw(f)
        if a=='warn':
            for i in [-1,0,1]:inkdrop(d,28+i*8,6+u*3,p,2 if i==0 else 1)
        else:
            f.alpha_composite(prop('splat',n))
        return f
    if a in ('pet','brush'):
        f=flatten(forward(n,'love','sleep'),2+u*2)
        if a=='pet':
            for x in (11,42):heart(ImageDraw.Draw(f),x,9-u,BLUSH)
        else:
            f=mv(f,3*u,0)
            star(ImageDraw.Draw(f),15+u*3,11,GOLD,3)
        return f
    if a=='reunion':
        f=forward(n,'yay','yay',-abs(u)*3)
        for x in (3,15,37,48):heart(ImageDraw.Draw(f),x,(x%6)+3+u,BLUSH)
        return f
    if a=='stretch':
        f=forward(n,'yay','sleep')
        for x,s in [(11,-1),(44,1)]:
            leg(f,p,[(x-s*4,35,3),(x,21,3),(x+3*s,10+u*5,2)])
        return f

    f=sprite(0,'front',n)
    d=ImageDraw.Draw(f)
    if a=='scratch':
        leg(f,p,[(41,35,3),(49,24,3),(39+u,16+u,2)])
        star(d,44,12+u,GOLD)
    elif a=='clash':
        for s in [-1,1]:
            leg(f,p,[(28+13*s,38,3),(28+10*s,43,3),(28+s*(5+u*3),40,3)])
        if u<0:star(d,28,38,GOLD,4)
    elif a=='curious':
        f=roll(f,-6)
        d=ImageDraw.Draw(f)
        d.line([(40,6+u),(42,3+u),(47,3+u),(49,6+u),(45,10+u),(45,12+u)],fill=p[1],width=2)
        box(d,44,15+u,3,2,p[1])
    elif a=='inkDrop':
        inkdrop(d,31+u*4,5+u*2,p,2)
        if u<0:star(d,37,4,GOLD)
    elif a=='juggle':
        for i in range(3):
            ang=math.pi*(n/6+2*i/3)
            inkdrop(d,28+round(21*math.cos(ang)),17-round(13*abs(math.sin(ang))),p)
    elif a=='clean':
        x,y=27+u*9,31-breeze(n+3)*2
        disk(d,24,32,3,p[0],p[1])
        leg(f,p,[(42,37,3),(39,40,2),(x+4,y,2)])
        d.rounded_rectangle((x-5,y-6,x+6,y+4),radius=2,fill=GLASS,outline=INK)
        box(d,x-1,y-5,2,8,WHITE)
    elif a in ('stretchArms','shrug'):
        for x,s in [(13,-1),(42,1)]:
            reach=5+u*3 if a=='stretchArms' else 6
            leg(f,p,[(x-s,37,3),(x+s*3,42,3),(x+s*reach,42 if a=='stretchArms' else 33+u*3,2)])
        if a=='shrug':box(d,26,34,4,1,INK)
    elif a=='boop':
        leg(f,p,[(15,37,3),(19,41,3),(26,45+u*3,4)])
        star(d,32,47+u,GOLD,3)
    elif a=='hug':
        for s in [-1,1]:
            leg(f,p,[(28+s*13,36,3),(28+s*15,43,3),(28-s*4,42+u*s,3)])
        heart(d,24,37-u,BLUSH)
    elif a=='wink':
        if 2<=n<=9:
            box(d,32,26+u,7,7,p[7])
            d.line([(38,27+u),(33,29+u),(38,31+u)],fill=EYE,width=2)
            star(d,44,10+u,GOLD,3)
    elif a=='ribbon':
        for s in [-1,1]:
            leg(f,p,[(28+s*12,36,2),(28+s*12,44,2),(28,40,2),(28+s*10,49+u,2)])
        disk(d,28,41,3,INK,BLUSH)
    elif a=='pout':
        d.line([(26+u,32),(29+u,33),(26+u,35)],fill=EYE,width=2)
        disk(d,8,13+u,3,p[2],p[6])
    elif a=='pencil':
        x=17+n*2
        d.line([(x,47),(x+10,35)],fill=INK,width=5)
        d.line([(x,47),(x+10,35)],fill=GOLD,width=3)
        box(d,14,48,3+n*2,2,p[1])
        leg(f,p,[(40,36,3),(41,43,2),(x+5,42,2)])
    elif a=='tea':
        y=36-u*3
        disk(d,37,y+5,4,INK,WHITE)
        d.rounded_rectangle((19,y,35,y+11),radius=3,fill=MINT,outline=INK)
        box(d,21,y+1,13,2,'#A76347')
        for i in range(3):
            x=23+i*4
            d.line([(x,y-2),(x+u,y-5),(x,y-8)],fill='#D9938D',width=1)
    elif a=='lantern':
        x=9+u*2
        d.line([(17,36),(x,38),(x,44)],fill=INK,width=2)
        disk(d,x,46,6,INK,'#FF9064')
        box(d,x-2,41,5,10,GOLD)
        box(d,x-3,51,7,2,INK)
    elif a in ('morning','sun'):
        x,y=(42,11+u) if a=='morning' else (14+u*3,10)
        for i in range(8):
            ang=i*math.pi/4+n*math.pi/24
            dotx,doty=round(math.cos(ang)*9),round(math.sin(ang)*9)
            box(d,x+dotx,y+doty,2,2,GOLD)
        disk(d,x,y,6,'#F58C54',GOLD)
        if a=='morning':leg(f,p,[(42,37,3),(49,33,3),(50,26+u*4,3)])
    else:
        raise KeyError(a)
    return f

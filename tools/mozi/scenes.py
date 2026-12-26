"""Interruptible 10 fps vignettes. No simulated data or callbacks enter the app."""
from art import (blank, leg, p, box, oval, star, heart, inkdrop, breeze, young, sprite, mv,
                 WHITE, GOLD, INK, EYE, PEACH, specs, desk, expression, book, film)
from rails import letter, prop, disk, browser, GLASS, MINT, BLUSH
from poses import motion, forward, flatten, roll
from PIL import ImageDraw


def math_scene(t):
    n=t%12
    if t<10:
        return film(10+t)
    f=forward(n,'work','lift' if 47<=t<61 else 'yay' if 38<=t<47 else 'front',-2)
    d=ImageDraw.Draw(f)
    specs(d,p,23+(t>=50)*3,n)
    # Work out several sums and discover that 1+1 was recorded as 3.
    d.rounded_rectangle((6,34,49,54),radius=2,fill='#275375',outline=INK,width=2)
    box(d,8,52,40,1,GOLD)
    glyphs = {'1':['010','110','010','010','111'],'2':['111','001','111','100','111'],
              '3':['111','001','111','001','111'],'+':['000','010','111','010','000'],
              '=':['000','111','000','111','000']}
    for i,c in enumerate('1+2=31+1='+('3' if t<61 else '2')):
        if t < 10+i*3:break
        x,y=10+(i%5)*7,38+7*(i//5)
        for j,row in enumerate(glyphs[c]):
            for k,bit in enumerate(row):
                if bit=='1':box(d,x+k,y+j,1,1,BLUSH if i==9 and 48<=t<61 else WHITE)
        if i==9 and 48<=t<61:d.ellipse((35,43,43,50),outline=BLUSH)
    if t<38:
        leg(f,p,[(43,31,2),(47,36,2),(x+3,y+1,2)])
    elif t<47 or t>=61:
        star(d,9,10+breeze(n),GOLD,3)
    else:
        f.alpha_composite(prop('sweat',n))
    return f


def ink_scene(t):
    n=t%12
    if t<10:return motion('annoyed',n)
    if t<17:return motion('warn',n)
    if t>=46:return motion('shy',n)
    f=forward(n,'front','lift' if t<36 else 'sleep')
    d=ImageDraw.Draw(f)
    if t<28:
        x=29+min(5,abs(t-17),abs(27-t))*4
        y=31-abs(5-abs(t-22))*4
        inkdrop(d,x,y,p,3)
        inkdrop(d,x-6,y-2,p,1)
    else:
        for i,(x,y) in enumerate([(26,32),(30,28),(22,28),(32,34)]):
            r=max(0,(6-i)-max(0,t-38))
            if r:disk(d,x,y,r,p[0],p[1])
        if t>=35:
            x=27+3*breeze(n)*3
            leg(f,p,[(42,37,3),(44,40,2),(x+3,33,2)])
            d.rounded_rectangle((x-6,25,x+6,37),radius=2,fill=MINT,outline=INK)
            box(d,x-2,27,3,9,WHITE)
            star(d,x-8,25,GOLD)
    return f


def busy_scene(t):
    n=t%12
    if t<12:return motion('keyboard',n)
    if t<33:
        f=motion('busy',n)
        leg(f,p,[(14,32,2),(5,30,2),(8,17,2)])
        tab=browser(n).resize((20,14),0)
        f.alpha_composite(tab,(0,6))
        if t>19:
            page=prop('read',n).crop((6,30,50,56)).resize((26,15),0)
            f.alpha_composite(page,(14,0))
        return f
    if t<56:
        f=forward(n,'lift','lift' if t<48 else 'sleep',-2)
        for k in range(4):
            s=1 if k%2 else -1
            r=min(1,(t-32)/7,(57-t)/6)
            y=40-k*5+breeze(n+k)
            leg(f,p,[(28+s*14,36,2),(28+s*21,y,2),(28-s*int(16*r),y-6,3),(28-s*int(21*r),y+3,2)])
        f.alpha_composite(prop('sweat',n))
        return f
    return motion('dizzy' if t<64 else 'celebrate',n)


def fall_scene(t):
    if t<9:return motion('land',t)
    if t<18:return motion('lie',t%12)
    if t<33:
        f=sprite(0,'side',t%12)
        if t<25:f=f.transpose(0)
        return flatten(f,5)
    if t<40:return motion('clean',t%12)
    return motion('wink',t%12)


def dream_scene(t):
    n=t%12
    if t>=71:return motion('wake',t-71+3)
    f=motion('sleep',n)
    if t<8:return f
    d=ImageDraw.Draw(f)
    if t>=65:
        for i in range(6):
            star(d,5+(i*9),8+((i%3)*6)+(t-65),MINT,3-(t-65)//2)
        return f
    # Draw a tiny original orange crab and its friend inside a single thought bubble.
    u=breeze(n)
    disk(d,19,25,2,p[2],WHITE)
    d.rounded_rectangle((3,1,52,22),radius=8,fill=WHITE,outline=p[2])
    if t<14:return f
    x=9+min(4,(t-14)//3)
    y=11+u
    box(d,x,y,13,7,'#A03937')
    box(d,x+1,y,11,6,'#FF8655')
    for s in (-1,1):
        cx=x+6+s*3
        box(d,cx,y+1,2,3,INK)
        box(d,cx-1,y+6,2,3,'#CD4938')
        arm=x+6+s*(8+int(t>55))
        box(d,arm-1,y-2,4,5,'#DC5034')
        box(d,arm,y-2,1,2,WHITE)
    mini=sprite(0,'yay',n).resize((17,17),0)
    f.alpha_composite(mini,(31,4-u))
    if 28<=t<56:heart(d,24,3+u,BLUSH)
    if t>=56:
        d.line([(x+15,y),(30,5),(29,2)],fill=INK,width=1)
        star(d,29,3,GOLD,2)
    return f


SCENES = dict(letterStory=film,mathStory=math_scene,bookStory=book,inkStory=ink_scene,
              busyStory=busy_scene,fallStory=fall_scene,crabStory=dream_scene)

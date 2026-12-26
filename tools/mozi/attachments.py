"""InkChat's paper desk. All page artwork is fictional and rendered locally."""
from PIL import Image, ImageDraw
from art import blank, box, oval, star, leg, p, INK, WHITE, GOLD, breeze
from rails import reader, laptop, disk, MINT, GLASS

TEAL = '#247D79'
ROSE = '#F36880'
PAPER = '#FFF9EB'
SHADOW = '#A89FC4'
VIOLET = '#62569B'


def terminal(n):
    im = Image.new('RGBA', (22,22), INK)
    d = ImageDraw.Draw(im)
    box(d,2,2,18,18,'#1B3750')
    box(d,2,2,18,3,VIOLET)
    for i,c in enumerate((ROSE,GOLD,MINT)):
        box(d,3+2*i,3,1,1,c)
    d.line([(4,7),(6,9),(4,11)], fill=GLASS)
    for j in range(2):
        box(d,8,7+j*3,4+j,2,[ROSE,MINT][j])
        box(d,13+j,7+j*3,4,2,[GOLD,WHITE][j])
    length = 2+min(7,n)
    box(d,6,14,length,2,GLASS)
    if n < 9: box(d,7+length,13,1,4,WHITE)
    else: box(d,4,17,5,1,MINT)
    return im


def sheet(d,x,y,w,h,fill=PAPER):
    d.rounded_rectangle((x,y,x+w-1,y+h-1),radius=2,fill=fill,outline=INK,width=2)


def landscape(d,x,y,n):
    box(d,x,y,19,13,'#82D5F0')
    oval(d,x+12,y+1,5,5,'#FFF4A2')
    box(d,x+2+n//4,y+2,4,2,WHITE)
    d.polygon([(x,y+10),(x+6,y+4),(x+14,y+12),(x,y+12)],fill='#478D9B')
    d.polygon([(x+5,y+12),(x+13,y+6),(x+18,y+11),(x+18,y+12)],fill='#38B78C')
    box(d,x,y+12,19,1,TEAL)


def stationery(f,action,n,x,y):
    d = ImageDraw.Draw(f)
    lift = [0,1,3,5,6,7,7,6,5,3,1,0][n]
    if action=='photo':
        sheet(d,x-2,y+1,25,23,WHITE)
        landscape(d,x+1,y+4,n)
        box(d,x+14,y+18,5,2,ROSE)
        if n in (2,3,4,9,10): star(d,x+2,y+3+int(n==4),WHITE,3)
    elif action in ('document','scan','fileDone','fileFail'):
        if action=='document':
            sheet(d,x+2,y-1,20,25,SHADOW)
        sheet(d,x,y-2,20,26)
        box(d,x+3,y+2,10,3,ROSE if action!='scan' else TEAL)
        for i,w in enumerate((13,11,14,8)):
            box(d,x+3,y+7+i*3,w,1,VIOLET if i%2==0 else SHADOW)
        if action=='scan':
            scan_y = y+2+lift*2
            box(d,x-2,scan_y-1,24,4,TEAL)
            box(d,x-1,scan_y,22,2,'#9EFFF1')
            box(d,x+n+2,scan_y,4,1,WHITE)
            for j in (y-3,y+20):
                box(d,x-1,j,3,5,TEAL)
                box(d,x+18,j,3,5,TEAL)
        elif action=='document':
            box(d,x+14,y-3,3,9,ROSE)
            if lift:
                d.polygon([(x+19-lift*2,y+21),(x+18,y+21-lift*2),(x+18,y+21)],fill='#E0DAFD',outline=VIOLET)
                d.line([(x+19-lift*2,y+21),(x+18,y+21-lift*2)],fill=INK)
            box(d,x+3,y+12,7+lift,2,'#FFC861')
        elif action=='fileDone':
            star(d,x+18,y-4, GOLD,2+int(lift>3))
            if n>4: star(d,x-3,y+2, MINT,2)
        else:
            if n<6: box(d,8,10-n,2,3,ROSE)
    elif action=='paging':
        # Little open book with a moving leaf and contrasting ribbon.
        sheet(d,x-4,y+2,26,21,TEAL)
        for j in (x-3,x+9):
            sheet(d,j,y,12,21)
            for k in range(4):
                box(d,j+3,y+5+k*3,6-(k%3),1,SHADOW)
        box(d,x+6,y+13,3,10,ROSE)
        u=[9,9,8,6,4,1,-1,-4,-6,-9,-9,-9][n]
        d.polygon([(x+9,y+2),(x+9+u,y-2-lift//2),(x+9+u,y+15-lift//2),(x+9,y+18)],
                  fill=WHITE,outline=VIOLET)
    elif action=='table':
        sheet(d,x-2,y-1,24,26)
        box(d,x+1,y+2,18,4,TEAL)
        for j in range(3):
            for k in range(3):
                xx,yy=x+1+k*6,y+7+j*4
                active=(j==n//4 and k==1)
                box(d,xx,yy,5,3,GOLD if active else ('#DAEAE9' if j%2==0 else '#BFE6DF'))
                box(d,xx+1,yy+1,1+(k+j)%3,1,INK if active else TEAL)
        box(d,x+4,y+20,14,2,VIOLET)
        box(d,x+4,y+20,n+2,2,ROSE)
    elif action=='consent':
        # Question bubble is supported by the arm, with a tiny nod, never floating over the eyes.
        sheet(d,x-2,y-3,24,23,'#F5FFFF')
        d.polygon([(x+1,y+16),(x+1,y+23),(x+9,y+16)],fill=INK)
        d.polygon([(x+3,y+15),(x+3,y+19),(x+8,y+15)],fill='#F5FFFF')
        off=lift//4
        box(d,x+6,y+1-off,8,3,TEAL)
        box(d,x+4,y+3-off,4,3,TEAL)
        box(d,x+12,y+3-off,4,5,TEAL)
        box(d,x+9,y+7-off,5,3,TEAL)
        box(d,x+8,y+9-off,4,3,TEAL)
        box(d,x+8,y+14-off,4,3,ROSE)
        if 3<=n<=7:star(d,x+2,y-5,GOLD,2)
    elif action=='importFile':
        sheet(d,x-2,y+2,24,22,'#D48245')
        sheet(d,x,y-5+lift,19,17,WHITE)
        for k in range(2): box(d,x+3,y-1+lift+4*k,10,2,SHADOW)
        sheet(d,x-3,y+9,25,16,GOLD)
        box(d,x+8,y+10,4,8,TEAL)
        d.polygon([(x+4,y+16),(x+15,y+16),(x+10,y+21)],fill=TEAL)
        if lift>4:star(d,x+17,y+2,ROSE,2)
    elif action=='folder':
        sheet(d,x-2,y+4,25,19,'#E49045')
        sheet(d,x-1,y+1,11,10,GOLD)
        sheet(d,x+2,y+4-lift,17,16)
        box(d,x+5,y+7-lift,10,2,TEAL)
        box(d,x+5,y+11-lift,7,1,SHADOW)
        d.polygon([(x-2,y+11),(x+3,y+11),(x+6,y+8),(x+23,y+8),(x+20,y+23),(x-2,y+23)],fill=GOLD,outline=INK,width=2)
        box(d,x+9,y+13,9,4,WHITE)
        box(d,x+11,y+14,5,2,'#CE7856')
    elif action=='files':
        for k, tint in enumerate((MINT,ROSE,'#9C87EC')):
            shift = [0,3,6,8,8,7,6,4,2,1,0,0][(n+4*k)%12]
            xx,yy=x-4+5*k,y+5-shift
            sheet(d,xx,yy,15,20)
            box(d,xx+2,yy+2,11,5,tint)
            box(d,xx+3,yy+10,9,1,VIOLET)
            box(d,xx+3,yy+13,6,1,SHADOW)
        star(d,x+12,y-5+(n//4),GOLD,2)


def file_motion(action,n,pose):
    if action == 'code':
        return laptop(n, pose, terminal(n))
    f=blank()
    side,top=pose=='left',pose=='top'
    # Rear holds start behind the mantle, connecting to the same rail as the toes.
    if top:
        for x,s in ((8,-1),(22,1)):
            leg(f,p,[(14,27,2),(x,13,2),(x-2*s,7,2),(x+2*s,2,2)])
            box(ImageDraw.Draw(f),x+2*s-2,0,5,1,p[5])
    for i,x in enumerate((8,14,20,26)):
        y=53 if side else (44+i%2 if top else 48+i%2)
        leg(f,p,[(12+i*4,31,3),(x,40+i%2,2),(x-1+breeze(n+2*i),y,2)])
    dy=[0,0,-1,-1,-2,-2,-2,-1,-1,0,0,0][n]
    if action=='fileDone':dy-=abs(breeze(n))
    x=31 if action in ('photo','folder','files') else 33
    if action=='fileFail': x+=breeze(n*2)
    y=20+dy
    if action in ('paging','table','importFile','consent'): x=32
    # Far arm supports the back; the near one curves up to point at the page.
    leg(f,p,[(20,30,2),(25,42,2),(34,46+dy,2),(45,45+dy,2),(46,40+dy,2)])
    stationery(f,action,n,x,y)
    tap=[0,1,2,3,4,3,2,1,0,0,0,0][n]
    tip = (x+5,y+10+tap) if action in ('document','scan','table','paging') else (x+3,y+17+breeze(n))
    leg(f,p,[(11,30,3),(12,40,3),(17,44,3),(24,45+dy,3),(30,y+18,2),(*tip,2)])
    leg(f,p,[(21,39,2),(23,49,2),(34,50,2),(42,y+24,2),(46,y+21,2)])
    f.alpha_composite(reader(n,top))
    if side:
        f = f.transpose(Image.Transpose.ROTATE_270)
    # Stamps stay upright relative to the phone, clear of the fingers on the page edge.
    if action in ('fileDone', 'fileFail'):
        cx, cy = x+12, y+10
        if side:
            cx, cy = f.width-1-cy, cx
        d = ImageDraw.Draw(f)
        disk(d,cx,cy,9,INK,TEAL if action=='fileDone' else '#DB536C')
        if action == 'fileDone':
            d.line([(cx-5,cy-1),(cx-1,cy+3),(cx+5,cy-4)],fill=WHITE,width=3)
        else:
            box(d,cx-1,cy-6,3,7,WHITE)
            box(d,cx-1,cy+3,3,3,WHITE)
    return f

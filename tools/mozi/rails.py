"""Handholds are drawn separately from the face. Props always use screen coordinates."""
from art import (blank, leg, p, box, oval, star, heart, inkdrop, breeze, young, wings, body, face, feet,
                 sprite, mv, Image, ImageDraw, WHITE, GOLD, INK, EYE)

BLUSH = '#FF6297'
MINT = '#78DED0'
GLASS = '#ABEFED'


def disk(d, x, y, r, color, inner):
    oval(d, x-r, y-r, 2*r+1, 2*r+1, color)
    oval(d, x-r+1, y-r+1, 2*r-1, 2*r-1, inner)


def letter(n, small=False):
    f = blank()
    d = ImageDraw.Draw(f)
    # Large seal for a real reply. A small badge leaves room for other tools.
    x, y, w, h = (33, 3, 21, 14) if small else (10, 34+breeze(n), 36, 20)
    d.rounded_rectangle((x, y, x+w, y+h), radius=2, fill='#FFF7E6', outline=INK)
    d.line([(x+1, y+h-1), (x+w//2, y+5), (x+w-1, y+h-1)], fill='#C5A2D8')
    d.polygon([(x+1,y+1),(x+w-1,y+1),(x+w//2,y+h//2+2)], fill='#E6DDFF', outline=p[1])
    heart(d, x+w//2-3, y+h//2-2, BLUSH)
    return f


def top(action, n):
    u = breeze(n)
    walk = action in ('topRush','topCrawl')
    sleeping = action == 'topSleep'
    grip = action == 'topGrip'
    turn = action == 'topTurnIn'
    hanging = action == 'topSlip'
    swing = (0,0,1,2,2,1,0,0,-1,-2,-2,-1)[n]
    sag = (0,0,0,1,2,4,5,4,2,0,-1,0)[n] if hanging else 0
    f = blank()
    cy = 27 + (2 if sleeping else 0)
    # Six short tentacles spread away from the crown. The two longer arms take the weight.
    core = blank()
    mode = 'sleep' if sleeping else 'lift' if action == 'topStartle' else 'front'
    eyes = 'lift' if (hanging and n in (4,5,6,7)) or action == 'topStartle' else (
        'love' if action == 'topHeart' else 'sleep' if sleeping or (action == 'topBlink' and 3<=n<=6) else 'front')
    wings(core,p,0,cy,n+6,mode,False,False)
    for i,x in enumerate((12,17,23,32,38,43)):
        off = breeze(n+i*2)
        leg(core,p,[(18+i*4,cy+6,3),(x,cy+11+off,2),(x+off,cy+15+off,2)])
    body(core,p,0,cy,n,mode,False,False)
    face(core,p,0,cy,n,eyes,False)
    if grip:
        f=mv(core,0,5-u)
    elif turn:
        # Keep at least one arm attached throughout the tuck and half-turn.
        a = (0,12,30,51,80,113,143,169,186,190,184,180)[n]
        s = (52,50,48,46,46,44,46,48,52,54,56,56)[n]
        small = core.resize((s,s),Image.Resampling.NEAREST)
        tmp = blank()
        tmp.alpha_composite(small,((56-s)//2,(56-s)//2))
        f = tmp.rotate(a,resample=Image.Resampling.NEAREST)
    else:
        body_shift = 2 if action == 'topLook' else 0
        bob = (n//2)%2 if walk else u
        dx = swing if action in ('topHang','topLook','topHeart','topSlip') else 0
        f = mv(core.transpose(Image.Transpose.ROTATE_180),dx,bob+body_shift+sag)
        if action == 'topTurn':
            f = mv(f,(0,1,2,2,1,0,-1,-2,-2,-1,0,0)[n],0)
    for i,sign in enumerate((-1,1)):
        phase = (n+6*i)%12
        rise = (0,0,1,3,3,1,0,0,0,0,0,0)[phase] if walk else 0
        reach = (0,1,3,5,6,5,4,3,2,1,0,-1)[phase] if walk else swing
        if hanging and i == 0:
            rise = (0,0,3,6,10,14,16,15,12,6,2,0)[n]
        if action == 'topRush' and rise:
            rise += 2
        if grip:
            rise = max(0,8-n-i*2)
        x = 28+sign*13+reach
        if action == 'topTurn':
            x += (0,0,2,3,4,3,2,0,-3,-3,-2,0)[n]*sign
        attach_y = 32 if grip else 28-n if turn else 22+sag
        median = 28+sign*(20 if grip or turn else 17)+swing
        leg(f,p,[(28+sign*15,attach_y,3),(median,12+sag,3),(x,6+rise,2),(x+sign*3,rise+1,2)])
        d = ImageDraw.Draw(f)
        box(d,x-1+sign*3,rise+1,3,1,p[6])
    d=ImageDraw.Draw(f)
    if sleeping:
        for i in range(2):
            x,y = 40+6*i,38-i*9+u
            d.line([(x,y),(x+4,y),(x,y+5),(x+4,y+5)],fill=p[2],width=2)
    if action == 'topHeart':
        heart(d,6,43-u,BLUSH)
        heart(d,43,38+u,'#EE78BA')
    if action in ('topStartle','topSlip'):
        for x in [6,48]:
            d.line([(x,35+u),(x-2 if x<12 else x+2,40+u)],fill='#E49446',width=2)
    if action == 'topLook':
        inkdrop(d,30+swing,48+u,p,1)
    return f


def wall(action, n):
    # Work in the cuttlefish's own coordinates. The soles of the arms sit on row 55.
    # After the quarter turn both eyes, cheeks, fins and the crest face into the chat.
    moving = action in ('wallWalk', 'wallCarry')
    working = action in ('wallHold', 'wallCarry')
    sleeping = action == 'wallSleep'
    happy = action == 'wallHeart'
    press = action == 'wallPress'
    cy = (35 if sleeping else 32) + (breeze(n*2) if moving else breeze(n))
    kind = 'sleep' if sleeping else 'front'
    eyes = 'love' if happy else 'sleep' if sleeping or (press and 2<=n<=7) else 'front'
    f=blank()
    # Fold the short arms behind the mantle when the lower pair is in use.
    # The skirt connects to the working arms at x=7..10 after the turn.
    if working:
        leg(f,p,[(15,cy+9,3),(20,cy+14,5),(29,cy+14,5),(35,cy+12,3)],False)
    for i,foot in enumerate(() if working else (13,19,25,31,37,43)):
        phase=(n+6*(i%2))%12
        reach=(0,1,2,3,3,2,1,1,0,-1,-1,-1)[phase] if moving else 0
        rise=(0,1,3,4,3,1,0,0,0,0,0,0)[phase] if moving else 0
        if sleeping: rise=(1,0,0,0,0,1)[i]
        root=18+4*i
        tip=foot+reach
        leg(f,p,[(root,cy+6,3),((root+tip)//2,cy+12,3),(tip,52-rise,2)],False)
        oval(ImageDraw.Draw(f),tip-2,52-rise,5,2,p[4])
    wings(f,p,0,cy,n,kind,False,False)
    body(f,p,0,cy,n,kind,False,False)
    face(f,p,0,cy,n,eyes,False)
    for i,s in enumerate((-1,1)):
        phase=(n+6*i)%12
        reach=(-2,0,2,4,5,5,4,3,2,1,0,-1)[phase] if moving else breeze(n+6*i)
        rise=(0,1,3,5,4,1,0,0,0,0,0,0)[phase] if moving else 0
        if working:
            x=17+s*8+reach
            leg(f,p,[(21+s*7,cy+12,3),(19+s*8,cy+14,3),(x,51-rise,3),(x+s*2,53-rise,2)])
        else:
            x=28+s*(17 if sleeping else 18)+reach
            leg(f,p,[(28+s*13,cy+9,3),(28+s*17,cy+13,3),(x,51-rise,3),(x+s*2,53-rise,2)])
        box(ImageDraw.Draw(f),x-1,51-rise,3,1,p[5])
    f=f.transpose(Image.Transpose.ROTATE_270)
    d=ImageDraw.Draw(f)
    if sleeping:
        for i in [0,1]:
            x,y=35+i*7,12-i*7+breeze(n)
            d.line([(x,y),(x+4,y),(x,y+4),(x+4,y+4)],fill=p[2],width=2)
    if happy:heart(d,39,7+breeze(n),BLUSH)
    if press:star(d,39,42+breeze(n),GOLD,3)
    return f


def wall_letter(n, right):
    f=blank()
    image=letter(n,True).crop((33,3,55,18))
    f.alpha_composite(image,(2 if right else 32,40+breeze(n)))
    return f


def wall_tool(a,n):
    # Keep a clear circle around the two vertical eyes; tools hang from the lower arm.
    f=blank()
    original=prop(a,n)
    if a in ('read','note','busy','keyboard','history','queued','stack','abacus','switch','stamp',
             'saved','observe','low','charge','spark'):
        tool=original.crop((0,28,56,56)).resize((37,18),Image.Resampling.NEAREST)
        f.alpha_composite(tool,(10,38))
        if a=='busy':f.alpha_composite(prop('sweat',n))
    elif a in ('watch','error','brake','wait'):
        tool=original.crop((24,24,56,56)).resize((21,21),Image.Resampling.NEAREST)
        f.alpha_composite(tool,(35,35))
    else:
        f=original
    return f


def snapshot(action,n):
    f = mv(sprite(0,'sleep' if action == 'cardSleep' else 'front',n),0,-5)
    d = ImageDraw.Draw(f)
    box(d,0,35,56,21,(0,0,0,0))
    box(d,0,35,56,2,p[1])
    box(d,0,37,56,1,p[5])
    for sign in (-1,1):
        x=28+sign*15
        leg(f,p,[(x,30,3),(x+sign*2,36,3),(x,40+breeze(n),3)])
    if action == 'cardMail':
        f.alpha_composite(letter(n,True))
    if action == 'cardBusy':
        inkdrop(d,46,10+breeze(n),[INK,MINT,*p[2:]])
    return f


def browser(n):
    """Pixel page in lid coordinates, including the moving caret and scrollbar."""
    page = Image.new('RGBA', (22, 22), INK)
    d = ImageDraw.Draw(page)
    box(d, 2, 2, 18, 18, '#F4FFFA')
    box(d, 2, 2, 18, 4, '#247D91')
    for i, color in enumerate(('#FF9276', '#FFDB69', '#9BF4BF')):
        box(d, 3+i*2, 3, 1, 2, color)
    box(d, 10, 3, 9, 2, '#B5EBE7')
    # A query is typed, results move up, then she pauses to read.
    for j in range(3):
        row = (j+max(0, n-3)//3) % 4
        y = 8+j*4
        box(d, 3, y, 3, 3, ('#8F78D0', '#DF775B', '#2BB59F', '#5988C9')[row])
        length = 2+n*2 if n < 4 and not j else (10, 7, 9, 6)[row]
        box(d, 7, y, length, 1, '#2B6077')
        if n < 4 and not j:
            box(d, 8+length, y-1, 1, 3, INK)
        else:
            box(d, 7, y+2, length-2, 1, '#91BBBF')
    box(d, 18, 7+min(8, n), 1, 4, '#318893')
    return page


def computer(n, screen=None):
    """A three-quarter view from behind her shoulder. The hinge is the common edge
    of the tilted display and the deck that projects toward the left foreground."""
    f = blank()
    d = ImageDraw.Draw(f)
    # Front lip and bevel. Back corners sit at (31,31), (52,39).
    d.polygon([(31,31),(52,39),(52,42),(37,53),(15,45),(15,42)], fill=INK)
    d.polygon([(16,42),(37,50),(51,40),(51,41),(37,51),(16,44)], fill='#737398')
    d.polygon([(31,31),(52,39),(37,50),(15,42)], fill='#D6E1EB', outline=INK)
    # The keyboard and trackpad follow the deck's two receding directions.
    for row in range(3):
        for i in range(6):
            x, y = 30+3*i-3*row, 34+i+2*row
            box(d,x,y,2,1,'#464869' if row < 2 else '#676997')
    d.polygon([(27,42),(33,44),(30,46),(24,44)], fill='#A6AFCE')
    d.line([(17,43),(36,50)], fill='#A6AFCE')
    # Keep text pixel sharp by shearing whole columns, then whole rows.
    page = browser(n) if screen is None else screen
    for x in range(22):
        for y in range(22):
            if x in (0, 21) and y == 0:
                continue
            yy = 10+y+round(x*8/21)
            xx = 31+x+round((35-yy)/8)
            f.putpixel((xx,yy), page.getpixel((x,y)))
    return f


def reader(n, hanging):
    """Side profile in laptop coordinates. Keep the whole face in front of the arms."""
    core = blank()
    wings(core,p,0,28,n,'front',False,True)
    body(core,p,0,28,n,'front',False,True)
    source = core.crop((4,9,45,42)).resize((30,25),Image.Resampling.NEAREST)
    # Restore the one-pixel contour that nearest neighbour can lose on diagonals.
    shell = blank()
    shell.alpha_composite(source,(1,1))
    mask = shell.getchannel('A')
    rim_color = (*bytes.fromhex(p[0][1:]),255)
    for y in range(1,26):
        for x in range(1,31):
            if mask.getpixel((x,y)) and any(not mask.getpixel(k) for k in ((x-1,y),(x+1,y),(x,y-1),(x,y+1))):
                shell.putpixel((x,y), rim_color)
    # The head leans in to read and looks down to type. Draw the eye at final size.
    d = ImageDraw.Draw(shell)
    oval(d,18,18,4,2,'#FF9FBD')
    box(d,19,18,1,1,'#FFE0E7')
    if n == 10:
        box(d,23,16,5,1,EYE)
    else:
        y = 15+int(n<=2)-int(5<=n<=8)
        oval(d,23,y-2,5,5,EYE)
        box(d,25,y-1,1,2,WHITE)
        box(d,26,y-1,1,1,WHITE)
        box(d,24,y+1,1,1,p[3])
    return mv(shell,int(4 <= n <= 8),(9 if hanging else 11)-breeze(n))


def laptop(n, pose='floor', screen=None):
    """The paws, gaze, hinge and screen all use the same local coordinates."""
    f = blank()
    side, hanging = pose == 'left', pose == 'top'
    # From the ceiling, two rear arms grip the edge while another carries the base.
    if hanging:
        for x,s in ((8,-1),(22,1)):
            leg(f,p,[(14,27,2),(x,13,2),(x-2*s,7,2),(x+2*s,2,2)])
            box(ImageDraw.Draw(f),x+2*s-2,0,5,1,p[5])
        leg(f,p,[(9,26,2),(4,36,2),(7,44,2),(16,49,2),(27,52,2),(34,51,2)])
        for i in range(3):
            leg(f,p,[(9+i*4,28,2),(7+i*4,36,2),(6+i*4,40+breeze(n+i*2),2)])
    elif side:
        # Plant two short arms and the computer against the same wall. The end
        # of a third arm curves under its front lip, away from her cheek.
        for i,x in enumerate((9,15,21)):
            rise = 2 if (i == 1 and 3 <= n <= 7) else 0
            leg(f,p,[(12+i*4,34,3),(x,45,2),(x-2+breeze(n+i*2),53-rise,2)])
        leg(f,p,[(19,36,2),(20,46,2),(28,51,2),(36,53,2)])
    else:
        for i,x in enumerate((9,15,21,26)):
            leg(f,p,[(12+i*4,34,3),(x,41+(i%2),2),(x-2+breeze(n+i*2),45+(i%2)*2,2)])
    f.alpha_composite(computer(n,screen))
    tap = (0,2,0,2,0,1,1,1,2,1,0,0)
    left, right = tap[n], tap[(n+1)%12]
    far = [(20,30,2),(23,37,2),(29,36,2)]
    near = [(10,29,2),(9,37,2)] if hanging else [(13,33,2),(13,39,2)]
    leg(f,p,far+[(32,33+right,2),(35,35+right,2)])
    leg(f,p,near+[(18,43,2),(22,44,2),(25,40+left,2),(29,38+left,2)])
    f.alpha_composite(reader(n,hanging))
    return f.transpose(Image.Transpose.ROTATE_270) if side else f


def web_letter():
    # The corner above the sloping screen stays free for a real unread badge.
    f = blank()
    f.alpha_composite(letter(0,True).crop((33,3,55,18)).resize((18,12),Image.Resampling.NEAREST),(37,0))
    return f


def prop(action, n):
    # The rail body is already in its final pose. Keep legible accessories upright.
    f = blank()
    d = ImageDraw.Draw(f)
    u = breeze(n)
    x,y = 38,39+u
    if action=='watch':
        box(d,x-4,y-9,9,22,INK)
        box(d,x-3,y-9,7,21,'#48B5B9')
        disk(d,x,y+1,8,INK,WHITE)
        d.line([(x,y-4),(x,y+1),(x+3+u,y+3)],fill=p[1],width=2)
        star(d,49,y-5,GOLD)
    elif action in ('think','pace'):
        for i in range(3):
            disk(d,6+i*7,8+(i-1)**2*2,2+(n//3==i),p[1],p[6] if action=='think' else GOLD)
    elif action in ('wait','error','flip','brake'):
        box(d,x-2,y+5,4,10,INK)
        d.rounded_rectangle((x-8,y-10,x+9,y+7),radius=3,fill=WHITE,outline=INK,width=2)
        if action=='wait':
            for dx in [-3,2]:
                box(d,x+dx,y-6,3,9,p[2])
        elif action=='brake':
            disk(d,x,y-1,6,BLUSH,BLUSH)
            box(d,x-4,y-2,9,3,WHITE)
        else:
            d.line([(x-3,y-4),(x-2,y-6),(x+3,y-6),(x+4,y-4),(x+4,y-2),(x,y),(x,y+1)],
                   fill=BLUSH,width=2)
            box(d,x-1,y+3,3,2,BLUSH)
    elif action in ('queued','history','stack'):
        for i in [0,1,2]:
            px,py=13+i*8,33-3*((n//3+i)%3)
            box(d,px,py,12,14,INK)
            box(d,px+1,py+1,10,12,WHITE)
            box(d,px+2,py+3,8,2,p[4])
        color = MINT if action=='queued' else '#E9A465' if action=='history' else p[4]
        box(d,10,40,36,14,INK)
        box(d,11,41,34,12,color)
        box(d,8,38,40,5,INK)
        box(d,9,39,38,3,color)
        box(d,23,45,10,5,INK)
        box(d,24,46,8,3,WHITE)
        if action=='history':
            d.polygon([(9,42),(3,35),(12,35),(19,41)],fill='#FFCF93',outline=INK)
        if action=='queued':
            star(d,44,32+u,GOLD,3)
    elif action in ('saved','switch','stamp'):
        x,y=26+u*6,33+(n//2 if action=='saved' else -u)
        box(d,x,y,17,15,INK)
        box(d,x+1,y+1,15,13,WHITE)
        if action=='switch':
            d.line([(x-12,y+5),(x+10,y+5),(x+7,y+2),(x+10,y+5),(x+7,y+8)],fill='#34B8AA',width=2)
        elif action=='stamp':
            heart(d,x+5,y+6,BLUSH)
            box(d,x+3,y-6+u*2,11,5,p[1])
            disk(d,x+8,y-7+u*2,4,INK,GOLD)
        else:
            d.line([(x+3,y+5),(x+6,y+8),(x+12,y+2)],fill='#38B995',width=2)
            d.polygon([(x-3,45),(x+20,45),(x+17,54),(x,54)],fill=p[2],outline=INK)
            if n>7:star(d,x+16,33,GOLD,3)
    elif action=='observe':
        box(d,13,39,30,13,INK)
        box(d,14,40,28,10,GLASS)
        box(d,16,43,6+n,2,p[1])
        box(d,23+n,42,1,6,INK)
    elif action=='abacus':
        box(d,13,y-4,31,18,INK)
        box(d,15,y-2,27,14,'#FFE9BC')
        for i in range(3):
            box(d,15,y+i*4,27,1,p[1])
            for j in range(3):
                box(d,17+j*5+(n//3+i)%3*4,y-1+i*4,4,3,BLUSH if i%2 else p[2])
    elif action in ('charge','low','spark'):
        x,y=19,40+u
        box(d,x,y,20,11,INK)
        box(d,x+1,y+1,18,9,WHITE)
        box(d,x+20,y+3,2,5,INK)
        box(d,x+2,y+2,3 if action=='low' else 16 if action=='spark' else 3+n,7,BLUSH if action=='low' else '#30C59B')
        if action!='low':
            d.line([(x,y+5),(7,y+5),(7,32),(4,32)],fill=INK,width=2)
            box(d,1,29,5,6,p[2])
            star(d,43,36+u,GOLD,3)
    elif action in ('heart','pet','shy','double','hug','wink','brush'):
        heart(d,5,9-u,BLUSH)
        if action not in ('shy','wink'):heart(d,41,8+u,'#FD84BB')
    elif action in ('annoyed','angry','splat','warn'):
        inkdrop(d,10+u,38-u*3,p,3)
        inkdrop(d,48,31+u,p,1)
        if action=='splat':
            disk(d,28,31,3+min(4,n//2),p[0],p[1])
    elif action in ('celebrate','reunion','morning','hello','dance','wave','wake'):
        star(d,7,13+u,GOLD,3)
        star(d,46,10-u,MINT,3)
        star(d,39,5+u,BLUSH)
    elif action in ('busy','keyboard'):
        from art import desk
        desk(f,2,27,n,p)
    elif action in ('note','read'):
        from art import desk
        desk(f,0 if action=='read' else 1,27,n,p)
    elif action=='sweat':
        inkdrop(d,8,10+u,[INK,GLASS,*p[2:]])
        inkdrop(d,4,17+u,[INK,GLASS,*p[2:]],1)
    return f

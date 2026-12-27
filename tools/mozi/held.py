"""Hand-drawn work poses for the three rails, in the final 56px screen grid."""
from PIL import Image, ImageDraw, ImageChops
from art import blank, p, box, leg, heart, breeze, INK, WHITE, GOLD
from rails import disk, BLUSH, GLASS, MINT

ACTIONS = ('observe', 'think', 'pace', 'watch', 'history', 'read', 'busy', 'wait',
           'queued', 'switch', 'brake', 'saved', 'mail', 'flip', 'error')
SIGNS = ('wait', 'brake', 'error', 'flip')
FILE_LIFT = (0, 0, 1, 2, 4, 5, 5, 4, 3, 2, 1, 0)
PAGE_TURN = (10, 10, 9, 7, 4, 1, -3, -6, -9, -9, -9, -9)
PAGE_LIFT = (0, 0, 1, 2, 3, 4, 3, 2, 1, 0, 0, 0)
SLIDE = (0, 0, 1, 2, 3, 4, 4, 3, 2, 1, 0, 0)
TEAL = '#20778A'
PAPER = '#FFF7E6'


def thought(n, edge, pacing):
    """Two diminishing bubbles lead back to the crest, away from the rail."""
    f = blank()
    d = ImageDraw.Draw(f)
    u = breeze(n)
    if edge == 'top':
        x, y = 46, 46 + u
        tail = [(36, 38), (39, 41)]
    else:
        x, y = 45, 10 + u
        tail = [(36, 20), (39, 16)]
    tint = '#FFE899' if pacing else '#E4CFFF'
    disk(d, *tail[0], 1, p[1], WHITE)
    disk(d, *tail[1], 2, p[1], tint)
    d.rounded_rectangle((x-8, y-5, x+8, y+5), 5, fill=WHITE, outline=INK)
    box(d, x-4, y+4, 9, 1, tint)
    for i in range(3):
        dy = (0, 1, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0)[(n-3*i) % 12]
        box(d, x-5+4*i, y-dy, 2, 2, '#D48245' if pacing else p[2])
    if pacing:
        for i in range(2):
            box(d, x-11, y-2+4*i, 2, 1, '#D48245')
    return f.transpose(Image.Transpose.FLIP_LEFT_RIGHT) if edge == 'right' else f


def sweat(n, edge):
    # A bead collects at the temple, elongates, then rolls down its outer edge.
    f = blank()
    d = ImageDraw.Draw(f)
    t = (0, 0, 0, 1, 1, 2, 2, 3, 4, 6, 8, 9)[n]
    x, y = (44 + t//4, 22 + t) if edge == 'top' else (30 + t//2, 14 + t)
    r = 1 if n in (0, 1, 10, 11) else 2
    disk(d, x, y, r+1, TEAL, '#73CDED')
    d.polygon([(x-r, y-1), (x, y-r-3), (x+r, y-1)], fill='#73CDED')
    d.line([(x-r-1, y), (x, y-r-3), (x+r+1, y)], fill=TEAL)
    box(d, x-1, y-1, 1, 2, WHITE)
    return f.transpose(Image.Transpose.FLIP_LEFT_RIGHT) if edge == 'right' else f


def wall_hands(action, n, right):
    """Keep the weight on the lowest arm, rooted in the wall-side skirt."""
    f = blank()
    u = breeze(n)
    # The outer arm swings under the prop and curls around its lower edge.
    # Anchors for the left wall are mirrored before shading on the right.
    def arm(points):
        leg(f, p, [(55-x if right else x, y, r) for x, y, r in points])

    if action in SIGNS:
        end = [(22, 51+u, 2), (29, 51+u, 2), (34, 50+u, 2)]
    elif action == 'watch':
        end = [(21, 50+u, 2), (25, 48+u, 2), (26, 46+u, 2)]
    elif action == 'busy':
        end = [(19, 49+u, 2), (23, 46+u+n//2%2*3, 2)]
    elif action == 'observe':
        end = [(18, 49+u, 2), (21, 47+u, 2)]
    else:
        end = [(19, 51+u, 2), (23, 51+u, 2), (25, 49+u, 2)]
    arm([(8, 30, 3), (6, 36, 3), (7, 43+u, 2), (11, 48+u, 2), (15, 50+u, 2)] + end)

    # Reach from the same skirt, across the near edge of the page or carton.
    # The other arm still carries its weight throughout the whole motion.
    if action == 'history':
        lift = FILE_LIFT[n]
        tip = [(23, 42, 1), (26, 42+u-lift//2, 1), (28, 42+u-lift, 1)]
    elif action == 'read':
        # Nudge a page past the spine, let it fall and return to the near edge.
        reach = -PAGE_TURN[n] if n <= 6 else (2, -2, -7, -10, -10)[n-7]
        tx = 31+reach
        tip = [(tx, 43+u-PAGE_LIFT[n], 1)]
    elif action == 'busy':
        tip = [(24, 42+u, 2), (30, 44+u+(1-n//2%2)*3, 2)]
    elif action == 'switch':
        tip = [(21, 43+u, 2), (22-SLIDE[n] if right else 25+SLIDE[n], 43+u, 1)]
    else:
        return f
    arm([(10, 32, 2), (10, 38, 2), (14, 43+u, 2), (18, 43+u, 1)] + tip)
    return f


def top_hands(action, n, y):
    """Two free arms curl in from the fins below the ceiling grips."""
    f = blank()

    def grip(side, w, level):
        x = 28+side*(w+2)
        leg(f, p, [(28+side*15, 33, 2), (x, level-5, 2), (x, level-1, 2),
                   (x-side, level+1, 2), (x-4*side, level+1, 2)])

    if action in SIGNS:
        grip(1, 10, y)
        leg(f, p, [(13, 33, 2), (15, y+3, 2), (20, y+7, 2), (24, y+8, 2), (28, y+7, 2)])
    elif action == 'history':
        grip(-1, 12, y+4)
        lift = FILE_LIFT[n]
        leg(f, p, [(43, 33, 2), (40, y-4, 2), (36, y-2-lift, 2), (32, y-3-lift, 1)])
    elif action == 'read':
        grip(-1, 13, y+4)
        reach = PAGE_TURN[n] if n < 9 else (-5, 2, 8)[n-9]
        leg(f, p, [(43, 33, 2), (41, y-6, 2), (35+reach//2, y-6-PAGE_LIFT[n]//2, 2),
                   (28+reach, y-4-PAGE_LIFT[n] if n < 9 else y-6, 1)])
    elif action == 'busy':
        for s in (-1, 1):
            tap = (n//2 + int(s == 1)) % 2
            leg(f, p, [(28+15*s, 33, 2), (28+13*s, y, 2), (28+10*s, y-2, 2),
                       (28+s*(6+breeze(n)), y-1+tap*3, 2)])
    elif action == 'switch':
        grip(-1, 12, y+2)
        grip(1, 11+SLIDE[n], y+1)
    else:
        width, dy = {'observe': (13, 1), 'watch': (11, 2), 'queued': (12, 4),
                     'saved': (11, 3), 'mail': (14, 2)}[action]
        for s in (-1, 1):
            grip(s, width, y+dy)
    return f


def timepiece(f, x, y, n):
    """The same 17px dial on both walls and the ceiling."""
    d = ImageDraw.Draw(f)
    d.rounded_rectangle((x-4, y-10, x+4, y+10), 2, fill=MINT, outline=INK)
    disk(d, x, y, 8, INK, TEAL)
    disk(d, x, y, 6, GLASS, WHITE)
    for dx, dy in [(0,-5), (0,5), (-5,0), (5,0)]:
        box(d, x+dx, y+dy, 1, 1, TEAL)
    d.line([(x-3, y-2), (x, y), (x, y-4)], fill=INK, width=2)
    dx, dy = [(0,-5),(2,-4),(4,-2),(5,0),(4,2),(2,4),
              (0,5),(-2,4),(-4,2),(-5,0),(-4,-2),(-2,-4)][n]
    d.line([(x, y), (x+dx, y+dy)], fill='#ED5435')


def paddle(f, x, y, action):
    d = ImageDraw.Draw(f)
    box(d, x-2, y+6, 5, 9, INK)
    box(d, x-1, y+7, 3, 7, '#E9A465')
    d.rounded_rectangle((x-9, y-8, x+9, y+8), 4, fill=WHITE, outline=INK, width=2)
    if action == 'brake':
        disk(d, x, y, 6, '#BD3F32', '#ED5435')
        box(d, x-4, y-1, 9, 3, WHITE)
    elif action == 'wait':
        for dx in (-4, 1):
            box(d, x+dx, y-4, 3, 9, p[2])
    elif action == 'flip':
        for s in (-1, 1):
            d.line([(x-4, y-s*4), (x+4, y+s*4)], fill='#E44865', width=3)
    else:
        d.line([(x-4,y-2),(x-3,y-4),(x+2,y-4),(x+4,y-2),
                (x+3,y),(x,y+1),(x,y+2)], fill='#D24C77', width=2)
        box(d, x-1, y+4, 3, 2, '#D24C77')


def archive(f, x, y, n, queue):
    # The front rim occludes the file as it slides in and out of the box.
    d = ImageDraw.Draw(f)
    color, shade = (MINT, TEAL) if queue else ('#FFCF93', '#D48245')
    box(d, x-12, y-3, 25, 12, INK)
    box(d, x-11, y-2, 23, 10, shade)
    lift = FILE_LIFT[n]
    if queue:
        lift = 5-lift
    for offset, level in [(-8, 2), (1, 2), (-4, lift)]:
        xx, yy = x+offset, y-4-level
        box(d, xx, yy, 9, 10, INK)
        box(d, xx+1, yy+1, 7, 8, WHITE)
        box(d, xx+2, yy+2, 5, 2, p[3] if offset != -4 else TEAL)
    box(d, x-12, y, 25, 10, INK)
    box(d, x-11, y+1, 23, 8, color)
    box(d, x-11, y+7, 23, 2, shade)
    if queue:
        box(d, x-13, y-1, 27, 4, INK)
        box(d, x-12, y, 25, 2, GLASS)
        for k in range(3):
            box(d, x-5+k*4, y+4, 3, 2, WHITE if n//4 == k else TEAL)
    else:
        for s in (-1, 1):
            d.polygon([(x+s, y), (x+12*s, y), (x+14*s, y+3), (x+3*s, y+3)],
                      fill='#FFE1A8', outline=INK)
        box(d, x-4, y+4, 9, 4, INK)
        box(d, x-3, y+5, 7, 2, PAPER)


def book(f, x, y, n, from_left):
    d = ImageDraw.Draw(f)
    # A bound spread with a ribbon, page block and a fold along the spine.
    for s in (-1, 1):
        d.polygon([(x, y-3), (x+13*s, y-5), (x+14*s, y+7), (x, y+9)],
                  fill=TEAL, outline=INK)
        d.polygon([(x, y-4), (x+5*s, y-5), (x+12*s, y-5),
                   (x+12*s, y+5), (x+5*s, y+5), (x, y+7)], fill=WHITE, outline=INK)
        for k in range(3):
            d.line([(x+3*s, y-2+k*3), (x+(10-k)*s, y-3+k*3)],
                   fill=TEAL if not k else '#82C9BD')
    box(d, x-6, y+4, 3, 5, GOLD)
    turn = -PAGE_TURN[n] if from_left else PAGE_TURN[n]
    lift = PAGE_LIFT[n]
    if 1 <= n <= 9:
        d.polygon([(x, y-3), (x+turn, y-4-lift), (x+turn, y+5-lift),
                   (x, y+6)], fill=PAPER, outline=p[1])
        if abs(turn) >= 5:
            d.line([(x+turn//3, y+1), (x+turn, y-lift)], fill='#D9B18F')


def papers(f, x, y, n, action):
    d = ImageDraw.Draw(f)
    if action == 'observe':
        d.rounded_rectangle((x-13,y-6,x+13,y+6), 3, fill=GLASS, outline=INK)
        box(d, x-10, y-4, 21, 1, WHITE)
        width = (3,3,5,7,9,10,12,13,14,14,14,14)[n]
        box(d, x-8, y, width, 2, p[1])
        if n < 9:
            box(d, x-7+width, y-2, 1, 6, TEAL)
        return
    offset = SLIDE[n]
    if action == 'switch':
        d.rounded_rectangle((x-12,y-5,x+6,y+8), 2, fill='#D7CAFA', outline=INK)
        box(d, x-9, y-2, 6, 1, p[2])
        box(d, x-9, y+1, 5, 1, p[2])
        cx = x+2+offset
        d.rounded_rectangle((cx-8,y-6,cx+8,y+6), 2, fill=WHITE, outline=INK)
        d.line([(cx-5,y-1),(cx+4,y-1)], fill=TEAL, width=2)
        d.line([(cx+1,y-5),(cx+5,y-1),(cx+1,y+3)], fill=TEAL, width=2)
    else:
        yy = y-6+offset//2
        d.rounded_rectangle((x-9,yy,x+9,y+7), 2, fill=WHITE, outline=INK)
        d.line([(x-5,yy+4),(x-2,yy+6),(x+5,yy+1)], fill='#208968', width=3)
        d.polygon([(x-12,y+3),(x+12,y+3),(x+10,y+9),(x-10,y+9)],fill=p[2],outline=INK)
        box(d, x-4, y+6, 9, 2, PAPER)


def envelope(f, x, y):
    d = ImageDraw.Draw(f)
    d.rounded_rectangle((x-14, y-5, x+14, y+8), 2, fill=PAPER, outline=INK)
    d.line([(x-13,y+7),(x,y-2),(x+13,y+7)], fill='#C5A2D8')
    d.polygon([(x-13,y-4),(x+13,y-4),(x,y+3)], fill='#E6DDFF', outline=p[1])
    heart(d, x-3, y-1, BLUSH)


def keyboard(f, x, y, n):
    d = ImageDraw.Draw(f)
    d.polygon([(x-12,y-4),(x+12,y-4),(x+15,y+6),(x+15,y+9),
               (x-15,y+9),(x-15,y+6)], fill=p[1], outline=INK)
    d.polygon([(x-12,y-4),(x+12,y-4),(x+14,y+6),(x-14,y+6)], fill=p[5], outline=INK)
    for j in range(3):
        for i in range(6):
            box(d,x-11+i*4,y-2+j*3,3,2, GOLD if (n+j)%6 == i else WHITE)


def work(action, n, edge, letter_only=False):
    """Compose the upright prop, then the gripping tips in front of it."""
    if action in ('think', 'pace'):
        return thought(n, edge, action == 'pace')
    top = edge == 'top'
    x = 28 if top else (31 if edge == 'left' else 24)
    y = (43 if top else 45) + breeze(n)
    center = 28 if top else (35 if edge == 'left' else 20)
    hands = top_hands(action, n, y) if top else wall_hands(action, n, edge == 'right')
    f = blank()
    if action == 'watch':
        timepiece(f, center, 42+breeze(n), n)
    elif action in SIGNS:
        paddle(f, center, 40+breeze(n), action)
    elif action in ('history', 'queued'):
        archive(f, x, y, n, action == 'queued')
    elif action == 'read':
        book(f, x, y, n, edge == 'left')
    elif action == 'busy':
        keyboard(f, x, y, n)
        f.alpha_composite(sweat(n, edge))
    elif action == 'mail':
        if not letter_only:
            return hands
        # The visible paper alone is tappable. Exclude every fingertip.
        envelope(f, x, y)
        f.putalpha(ImageChops.subtract(f.getchannel('A'), hands.getchannel('A')))
        return f
    else:
        papers(f, x, y, n, action)
    f.alpha_composite(hands)
    return f

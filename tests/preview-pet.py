"""Build the action sheet and animated preview from the same grids rendered by ArkUI."""
import json
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

BASE = Path(__file__).resolve().parents[1]
src = json.loads(subprocess.check_output(['node','--no-warnings','tests/pet-frames.mjs'],cwd=BASE))
frames = {item['id']:item['frames'] for item in src['frames']}
palette = [(0,0,0,0)] + [tuple(bytes.fromhex(c[1:]))+(255,) for c in src['colors'][1:]]
def grid(cells, scale):
    image = Image.new('RGBA',(24,24))
    image.putdata([palette[i] for i in cells])
    return image.resize((scale*24,scale*24),Image.Resampling.NEAREST)
def sprite(name, n, scale):
    return grid(frames[name][n], scale)

def font(size):
    for candidate in ('C:/Windows/Fonts/msyh.ttc','/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'):
        if Path(candidate).exists():
            return ImageFont.truetype(candidate,size)
    return ImageFont.load_default()

def sheet():
    img=Image.new('RGB',(1088,950),'#FFF9F1')
    pen=ImageDraw.Draw(img)
    pen.text((40,29),'墨仔的动作簿',font=font(32),fill='#442635')
    pen.text((1044,51),'墨聊   /   3.1     +     24 × 24 PX',font=font(18),fill='#995341',anchor='rm')
    pen.line((40,90,1048,90),fill='#F2D8C6',width=2)
    for i,pose in enumerate(src['frames']):
        x,y=54+(i%10)*100,102+(i//10)*139
        icon=sprite(pose['id'],3 if pose['id'] not in ('spin','dizzy') else 5,4)
        img.paste(icon,(x,y),icon)
        pen.text((x+48,y+112),pose['name'],font=font(15),fill='#604339',anchor='mm')
    img.save(BASE/'docs'/'mozi.png',optimize=True)

def motion():
    shots=[]
    for action in ['hello','scratch','web','read','keyboard','saved','celebrate','mail','pet','dizzy','night','edge']:
        for tick in range(10):
            im=Image.new('RGB',(328,220),'#FFF9F1')
            draw=ImageDraw.Draw(im)
            draw.rounded_rectangle((24,184,304,231),radius=22,fill='#F1E6D8')
            icon=sprite(action,tick,7)
            im.paste(icon,(80,19),icon)
            shots.append(im)
    shots[0].save(BASE/'docs'/'mozi.gif',save_all=True,append_images=shots[1:],duration=110,loop=0,disposal=2)
def interaction():
    shots=[]
    small,medium,title=font(13),font(16),font(24)
    background=Image.new('RGB',(368,574),'#FFFDFA')
    pen=ImageDraw.Draw(background)
    pen.text((22,28),'墨仔   /   互动演示',font=medium,fill='#714031',anchor='lm')
    pen.text((346,28),'墨聊  3.1',font=small,fill='#9E6554',anchor='rm')
    pen.line((22,54,346,54),fill='#EADBCF')
    pen.rounded_rectangle((14,496,354,552),radius=28,fill='#F1EEEA')
    pen.text((33,524),'给墨聊发消息',font=medium,fill='#87817D',anchor='lm')
    pen.ellipse((305,504,345,544),fill='#C9C6C2')
    pen.line((325,534,325,514),width=3,fill='white')
    pen.line((316,523,325,514,334,523),width=3,fill='white',joint='curve')
    messages=[
        (1640,'拖到右侧','身体跟着手指走'),
        (5240,'向上爬','松开后先抓稳边框'),
        (6120,'换到左侧','两边都可以停靠'),
        (9700,'向下爬','到达边界会掉头'),
        (10500,'拖回中间','离开边框'),
        (12320,'直直落下','落地轻弹一次')]
    bases={}
    for switch,heading,body in messages:
        bg=background.copy()
        pen=ImageDraw.Draw(bg)
        pen.text((184,261),heading,font=title,fill='#402834',anchor='mm')
        pen.text((184,298),body,font=small,fill='#936251',anchor='mm')
        bases[switch]=bg
    for frame in src['demo']:
        im=bases[next(key for key in bases if frame['t']<key)].copy()
        x,y=frame['x'],frame['y']
        icon=grid(frame['cells'],3)
        if frame['flip']:
            icon=icon.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        im.paste(icon,(x,y),icon)
        if frame['finger']:
            pen=ImageDraw.Draw(im)
            pen.ellipse((x+20,y+20,x+52,y+52),outline='#1D897D',width=2)
            pen.ellipse((x+32,y+32,x+40,y+40),fill='#FFF9F1',outline='#1D897D')
        shots.append(im)
    shots[0].save(BASE/'docs'/'mozi-drag.gif',save_all=True,append_images=shots[1:],duration=40,loop=0,disposal=1)

if __name__=='__main__':
    sheet()
    motion()
    interaction()

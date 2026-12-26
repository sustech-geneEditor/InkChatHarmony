"""Draw the 3.3 pose catalogue and interaction previews from actual ArkTS pixel data."""
import json
import subprocess
import base64
from functools import lru_cache
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT/'docs'
DATA = json.loads(subprocess.check_output(['node','--no-warnings','tests/mozi-frames.mjs'],cwd=ROOT))
INK = '#28223E'
MUTED = '#74668F'
PAPER = '#FBF9F6'
LILAC = '#EDE6FF'
ROSE = '#FFEDF2'


@lru_cache(None)
def font(size):
    for name in ['C:/Windows/Fonts/msyh.ttc','/System/Library/Fonts/PingFang.ttc',
                 '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc']:
        if Path(name).exists():return ImageFont.truetype(name,size)
    return ImageFont.load_default()


def paste(canvas,frame,x,y,size):
    sprite=Image.new('RGBA',(frame['size'],)*2)
    palette=[(0,0,0,0)]+[tuple(bytes.fromhex(c[1:]))+(255,) for c in frame['colors'][1:]]
    sprite.putdata([palette[i] for i in base64.b64decode(frame['cells'])])
    s=sprite.resize((size,size),Image.Resampling.NEAREST)
    canvas.paste(s,(x,y),s)


def gif(frames,path,ms):
    frames[0].save(path,save_all=True,append_images=frames[1:],loop=0,disposal=1,duration=ms,optimize=True)


def detail():
    shots=[]
    for i in range(12):
        c=Image.new('RGB',(912,582),PAPER)
        d=ImageDraw.Draw(c)
        d.text((30,26),'墨仔的边框动作',font=font(29),fill=INK)
        d.text((881,45),'墨聊   /   3.3',font=font(18),fill=MUTED,anchor='rm')
        for j,label in enumerate(['站立','左边框','右边框','上边框']):
            x=30+j*216
            d.text((x+101,95),label,fill=MUTED,font=font(18),anchor='mm')
            for idx,key in enumerate(['climb','search']):
                y=122+idx*220
                d.rounded_rectangle((x,y,x+202,y+206),radius=18,fill=LILAC if not idx else ROSE)
                px=[x+17,x+5,x+30,x+17][j]
                py=[y+28,y+18,y+18,y+5][j]
                line=[(x+21,y+188,x+181,y+188),(x+5,y+20,x+5,y+186),
                      (x+198,y+20,x+198,y+186),(x+21,y+5,x+181,y+5)][j]
                d.line(line,fill='#916EB6' if not idx else '#D5829C',width=3)
                paste(c,DATA[key][i][j],px,py,168)
        shots.append(c)
    shots[3].save(DOC/'mozi-rails.png')
    gif(shots,DOC/'mozi-rails.gif',110)


def gallery(s):
    arr=DATA[s]
    cols=10 if s=='squid' else 9
    c=Image.new('RGB',(cols*130+48,128+((len(arr)+cols-1)//cols)*150),PAPER)
    d=ImageDraw.Draw(c)
    d.text((32,28),'奶芋墨鱼' if s=='squid' else '像素螃蟹',font=font(31),fill=INK)
    d.text((c.width-32,52),f'墨聊 3.3    /    {len(arr)} 个动作',font=font(19),fill=MUTED,anchor='rm')
    d.line((32,92,c.width-32,92),fill='#E4DAEE',width=2)
    for idx,f in enumerate(arr):
        x,y=24+idx%cols*130,109+idx//cols*150
        color=ROSE if f['id'].endswith('Story') else LILAC if f['id'].startswith('top') else '#F4F0EF'
        d.rounded_rectangle((x+3,y,x+126,y+140),radius=18,fill=color)
        w=112 if s=='squid' else 96
        paste(c,f,x+65-w//2,y+54-w//2,w)
        d.text((x+65,y+120),f['name'],fill=INK,font=font(15),anchor='mm')
    c.save(DOC/f'mozi-{s}.png',optimize=True)


def demo():
    shots=[]
    for fr in DATA['demo']:
        t=fr['t']
        c=Image.new('RGB',(368,574),'#FFFEFD')
        d=ImageDraw.Draw(c)
        d.text((17,29),'墨仔   /   互动演示',font=font(16),anchor='lm',fill=INK)
        d.text((350,29),'墨聊   3.3',font=font(13),anchor='rm',fill=MUTED)
        d.line((0,59,368,59),fill='#DDD5EE',width=2)
        d.rounded_rectangle((14,502,354,558),radius=28,fill='#F1EEEE')
        d.line((33,530,51,530),fill=INK,width=2)
        d.line((42,521,42,539),fill=INK,width=2)
        d.text((66,530),'给墨聊发消息',font=font(16),anchor='lm',fill='#89838C')
        d.ellipse((305,510,345,550),fill='#CAC7CF')
        d.line((325,540,325,520),fill='white',width=3)
        d.line((316,529,325,520,334,529),fill='white',width=3)
        msg=next(m for limit,m in [(1700,'拖到左边框'),(4790,'侧过头，沿墙爬'),(5500,'拖到标题栏下方'),
              (8100,'翻身，倒挂横爬'),(10300,'打开电脑查资料'),(12100,'来信了！'),(13000,'拖到右边框'),
              (15400,'换一侧，继续走'),(16200,'拖回中间'),(17801,'松手，轻轻落下')] if t<limit)
        d.text((184,283),msg,font=font(21),fill=INK,anchor='mm')
        x,y=fr['x'],fr['y']
        paste(c,fr,x,y,72)
        if fr['down']:
            d.ellipse((x+19,y+20,x+47,y+48),outline='#9766DD',width=2)
            d.ellipse((x+30,y+31,x+36,y+37),fill='white',outline='#9766DD')
        shots.append(c)
    gif(shots,DOC/'mozi-interaction.gif',50)


def theatre():
    shots=[]
    for item in DATA['stories']:
        for f in item['frames']:
            c=Image.new('RGB',(300,300),PAPER)
            d=ImageDraw.Draw(c)
            d.rounded_rectangle((12,12,288,244),radius=20,fill=LILAC)
            paste(c,f,38,16,224)
            d.text((150,270),item['name'],anchor='mm',font=font(19),fill=INK)
            shots.append(c)
    gif(shots,DOC/'mozi-stories.gif',100)


def files():
    frames=[]
    for k in range(12):
        c=Image.new('RGB',(1128,176+122*len(DATA['files'])),PAPER)
        d=ImageDraw.Draw(c)
        d.text((30,20),'墨仔的附件工作台',font=font(31),fill=INK)
        d.text((1097,42),'墨聊  3.3',font=font(18),fill=MUTED,anchor='rm')
        for i, title in enumerate(('奶芋墨鱼','像素螃蟹')):
            d.text((384+480*i,89),title,font=font(18),fill=INK,anchor='mm')
        for i in range(8):
            x=144+120*i
            d.text((x+58,123),['站立','左边框','右边框','上边框'][i%4],font=font(14),fill=MUTED,anchor='mm')
        for j,row in enumerate(DATA['files']):
            y=151+j*122
            d.text((82,y+56),row['name'],font=font(17),fill=INK,anchor='mm')
            for i,fr in enumerate(row['frames'][k]):
                x=144+120*i
                d.rounded_rectangle((x,y,x+115,y+115),radius=10,fill=LILAC if i<4 else ROSE)
                size=112 if i<4 else 96
                px,py=x+(116-size)//2,y+(116-size)//2
                edge=[(px,py+size,px+size,py+size),(px-1,py,px-1,py+size),
                      (px+size,py,px+size,py+size),(px,py-1,px+size,py-1)][i%4]
                d.line(edge,fill='#B18CD9' if i<4 else '#E19380',width=2)
                paste(c,fr,px,py,size)
        frames.append(c)
    frames[3].save(DOC/'mozi-files.png',optimize=True)
    gif(frames,DOC/'mozi-files.gif',110)


if __name__=='__main__':
    files()
    detail()
    gallery('squid')
    gallery('crab')
    demo()
    theatre()

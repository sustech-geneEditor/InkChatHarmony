"""Reproduce the README workflow illustration. The example messages and pages are synthetic."""
from functools import lru_cache
from pathlib import Path
import runpy
from PIL import Image, ImageDraw, ImageFont, ImageFilter

base = runpy.run_path(str(Path(__file__).with_name("preview-mozi.py")))
DOC = base["DOC"]
S = 2
W, H = 1352, 934
BG = "#EFF3EF"
PAPER = "#FFFFFF"
SURFACE = "#F3F3F3"
INK = "#171717"
MUTE = "#666D69"
GREEN = "#17634F"
SOFT = "#DDEDE6"
LINE = "#DFE6E0"
WARN = "#A73525"
canvas = Image.new("RGB", (W*S,H*S), BG)
d = ImageDraw.Draw(canvas)
X = Y = 0


@lru_cache(None)
def font(size, bold):
    path = Path("C:/Windows/Fonts/") / ("msyhbd.ttc" if bold else "msyh.ttc")
    return ImageFont.truetype(str(path), size*S) if path.exists() else base["font"](size*S)


def point(x, y):
    return (round((x+X)*S), round((y+Y)*S))


def text(x,y,value,size=16,color=INK,align="lm",bold=False):
    d.text(point(x,y), value, fill=color, font=font(size,bold), anchor=align)


def rect(x,y,w,h,r=0,c=SURFACE,outline=None):
    d.rounded_rectangle((*point(x,y), *point(x+w,y+h)), r*S, fill=c,outline=outline,width=S)


def line(coords,color=INK,width=2):
    d.line([point(a,b) for a,b in coords], fill=color, width=round(width*S),joint="curve")


def button(x,y,w,h,label= '',c=SURFACE,fg=INK,size=14):
    rect(x,y,w,h,h/2,c)
    text(x+w/2,y+h/2-1,label,size,fg,"mm")


def pet(action,x,y,edge):
    frame=next(a["frames"][4][0] for a in base["DATA"]["files"] if a["action"]==action)
    base["paste"](canvas,frame,*point(x,y),edge*S)


def phone(i,label,desc):
    global X,Y
    X,Y=46+432*i,193
    text(0,-63,'0'+str(i+1),18,GREEN,bold=True)
    text(43,-64,label,21,bold=True)
    text(0,-30,desc,15,MUTE)
    shadow=Image.new('L',canvas.size)
    sd=ImageDraw.Draw(shadow)
    sd.rounded_rectangle((*point(2,7),*point(394,684)),36*S,fill=32)
    canvas.paste('#274637',(0,0,*canvas.size),shadow.filter(ImageFilter.GaussianBlur(11*S)))
    rect(0,0,396,682,36,PAPER,"#D9E2DB")
    rect(136,663,124,4,2,INK)


def header():
    line([(20,33),(41,33)]);line([(20,41),(35,41)])
    text(60,29,"墨聊",17,bold=True)
    line([(104,27),(108,31),(112,27)],width=1.5)
    text(60,51,"示例模型",12,MUTE)
    rect(352,27,18,18,4,PAPER,INK)
    line([(361,37),(374,24)],PAPER,5)
    line([(361,37),(374,24)],INK,2.5)


def composer(msg,active=False,stop=False):
    rect(14,585,368,56,28)
    line([(33,613),(52,613)]);line([(42.5,603.5),(42.5,622.5)])
    text(66,612,msg,16,INK if active else MUTE)
    rect(334,593,40,40,20,INK if active or stop else "#B6B9B7")
    if stop:
        rect(347,606,14,14,3,PAPER)
    else:
        line([(354,622),(354,604)],PAPER,2.5)
        line([(346,612),(354,604),(362,612)],PAPER,2.5)


def document(x,y,name,ext,subtitle,width=184,remove=True):
    rect(x,y,width,64,17)
    rect(x+8,y+9,40,46,9,PAPER)
    text(x+28,y+31,ext,12,WARN if ext=="PDF" else GREEN,"mm",True)
    text(x+57,y+21,name,14)
    text(x+57,y+43,subtitle,12,MUTE)
    if remove:
        text(x+width-17,y+31,"×",19,MUTE,"mm")


text(46,55,"墨聊",36,bold=True)
text(133,58,"3.3",29,GREEN,bold=True)
line([(206,39),(206,73)],"#BBCDC3",1)
text(233,56,"从一份实验报告开始",28,bold=True)
text(1306,57,"附件与阅读   /   界面示意",16,GREEN,"rm")
line([(46,100),(1306,100)],"#CBD9D0",1)
phone(0,"把资料加进草稿","文件各自显示进度，导入时可以继续写问题。")
header()
text(198,273,"有什么可以帮你的？",24,INK,"mm",True)
pet("importFile",22,412,90)
document(14,505,"实验指南.pdf","PDF","18 页 · 812 KB",190)
rect(212,505,170,64,17)
d.arc((*point(225,527),*point(245,547)),30,300,fill=GREEN,width=2*S)
text(255,526,"记录.xlsx",14)
text(255,548,"正在读取…",12,MUTE)
text(365,536,"×",19,MUTE,"mm")
composer("实验结果达到要求了吗？")
phone(1,"点回答出处，回到原页","阅读器保留位置，还可以接着问这一页。")
text(18,29,"实验指南.pdf",18,bold=True)
text(18,52,"PDF · 18 页 · 812 KB",12,MUTE)
text(373,39,"完成",15,GREEN,"rm")
rect(16,77,245,38,19)
text(31,96,"搜索文档文字",14,MUTE)
button(269,77,111,38,"查找下一个",SURFACE,GREEN,13)
rect(16,131,364,356,12)
rect(27,157,342,303,1,PAPER,LINE)
text(47,180,"实验 05    /    时序分析",12,GREEN,bold=True)
line([(47,199),(348,199)],LINE,1)
text(47,227,"触发器与时钟频率",20,bold=True)
text(47,266,"验收要求",14,INK,bold=True)
text(47,293,"输出正确，时钟频率不低于 100 MHz。",14)
for x,label in [(47,"CLK"),(163,"DFF"),(279,"OUT")]:
    rect(x,329,68,48,6,"#EDF6F1","#9AC4B1")
    text(x+34,353,label,14,GREEN,"mm",True)
    if x<279:
        line([(x+68,353),(x+115,353)],GREEN,1.5)
        line([(x+108,348),(x+115,353),(x+108,358)],GREEN,1.5)
text(198,405,"图 5.1   时钟信号路径",12,MUTE,"mm")
text(348,438,"18",12,MUTE,"rm")
text(198,508,"第 18 / 18 页",13,MUTE,"mm")
button(16,530,82,37,"上一页")
button(105,530,129,37,"页码",SURFACE,MUTE)
text(261,548,"跳转",14,GREEN,"mm")
button(294,530,86,37,"下一页",SURFACE,"#A9B0AC")
button(16,592,364,44,"询问第 18 页",INK,PAPER,16)
phone(2,"查网页前，先看检索词","可以只允许这次查询，或仅根据文件回答。")
header()
document(14,82,"实验指南.pdf","PDF","18 页 · 812 KB",180,False)
document(202,82,"记录.xlsx","表格","2 个工作表",180,False)
button(158,157,224,42,"实验结果达到要求了吗？",size=16)
text(20,232,"指南规定时钟频率至少为 100 MHz。",16)
text(300,232,"[F1]",16,GREEN)
line([(300,245),(333,245)],GREEN,1)
text(20,264,"第三组测得 112 MHz，满足要求。",16)
text(283,264,"[F2]",16,GREEN)
line([(283,277),(316,277)],GREEN,1)
button(136,300,246,42,"帮我查一下芯片的官方手册。",size=16)
pet("consent",20,315,77)
rect(14,393,368,177,18)
text(30,416,"想上网核实一下",16,bold=True)
text(30,442,"只向搜索服务发送以下检索词",12,MUTE)
text(30,467,"74HC74 官方手册",15,GREEN)
button(28,489,132,38,"查一下",INK,PAPER)
button(168,489,200,38,"本聊天都允许",PAPER,GREEN)
text(198,548,"只根据文件回答",14,MUTE,"mm")
composer("接着说，发出后排队",stop=True)
X=Y=0
text(46,908,"示例使用合成数据及应用内墨仔像素资源，画面为功能示意。",14,MUTE)
text(1306,908,"InkChat    /    HarmonyOS",14,MUTE,"rm")
canvas.resize((W,H),Image.Resampling.LANCZOS).save(DOC/'attachments-33.png',optimize=True)

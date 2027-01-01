from pathlib import Path
import itertools
import struct
from PIL import Image, ImageColor
import finance_studio as studio
from art import p

OUT = Path(__file__).resolve().parents[2] / 'entry/src/main/resources/rawfile/mozi_finance.bin'
W=H=84
ACTIONS=48
POSES=('floor','left','right','top')

def frames():
    for i in range(1,ACTIONS+1):
        values=[[] for _ in POSES]
        for t in range(40):
            for j,frame in enumerate(studio.frameset(i,t)):
                # Fixed translations, never normalise each frame by its own bounds.
                # A fixed grip stays at the same contact point during a bounce.
                copy=Image.new('RGBA',(84,84))
                copy.alpha_composite(frame, [(0,12),(-3,6),(3,6),(0,-2)][j])
                values[j].append(copy)
        for j,pose in enumerate(POSES):
            yield f'finance_{i:02d}_{pose}',values[j]

def compile_atlas():
    colors={None:0}
    for c in p: colors[ImageColor.getrgb(c)]=len(colors)
    pool={}
    clips={}
    for name,frameset in frames():
        ids=[]
        for frame in frameset:
            assert frame.size==(84,84) and frame.getbbox(),name
            pixels=[colors.setdefault((r,g,b) if alpha else None,len(colors))
                    for r,g,b,alpha in (frame.get_flattened_data() if hasattr(frame,'get_flattened_data') else frame.getdata())]
            encoded=bytearray()
            for color,group in itertools.groupby(pixels):
                n=sum(1 for _ in group)
                while n:
                    run=min(n,255)
                    encoded.extend((run,color))
                    n-=run
            ids.append(pool.setdefault(bytes(encoded),len(pool)))
        clips[name]=ids
    clips={'idle':[0],**clips}
    data=bytearray(struct.pack('<4sHHHH',b'MZ34',len(colors),len(clips),len(pool),W))
    data.extend(struct.pack('<H',H))
    for color in colors: data.extend(color or (0,0,0))
    for name,ids in clips.items():
        encoded=name.encode('ascii')
        assert len(encoded)<256 and len(ids)<256
        data.extend((len(encoded),len(ids)))
        data.extend(encoded)
        data.extend(struct.pack(f'<{len(ids)}H',*ids))
    at=0
    for grid in pool:
        data.extend(struct.pack('<I',at))
        at+=len(grid)
    data.extend(struct.pack('<I',at))
    for grid in pool:data.extend(grid)
    return data

if __name__=='__main__':
    result=compile_atlas()
    import sys
    if '--check' in sys.argv:
        assert OUT.exists() and OUT.read_bytes()==result,'stale Mozi finance atlas'
    else:
        OUT.parent.mkdir(parents=True,exist_ok=True)
        OUT.write_bytes(result)
    print(f'48 actions x 40 frames x 4 positions, {len(result):,} bytes')

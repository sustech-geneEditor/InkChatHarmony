"""Rebuild the self-contained indexed atlas with Python 3 and Pillow. No network or SDK required."""
from pathlib import Path
import ast
import re
import struct
import itertools
from PIL import Image, ImageColor
from art import p
from poses import motion, WALL, PROPS, CARDS
from scenes import SCENES
from held import ACTIONS, work, sweat
from rails import wall
from attachments import file_motion

ROOT = Path(__file__).resolve().parents[2]
PET = ROOT / 'entry/src/main/ets/core/pet'
OUT = ROOT / 'entry/src/main/resources/rawfile/mozi.bin'


def values(file, name):
    text = (PET/(file+'.ets')).read_text(encoding='utf-8')
    return ast.literal_eval(re.search(r'\b'+name+r': \w+\[\] = (\[.*?\]);',text,re.S).group(1))


def clips():
    basic = values('PetSprites','PET_ACTIONS')
    top = values('PetTimeline','TOP_ACTIONS')
    extras = values('PetTimeline','SQUID_EXTRAS')
    scenes = values('PetTimeline','STORIES')
    lengths = values('PetTimeline','STORY_LENGTHS')
    assert set(scenes) == set(SCENES)
    assert len(set(basic+top+extras+scenes)) == 120
    for a in basic+top+extras:
        yield a, [motion(a,n) for n in range(12)]
    for a in values('PetTimeline','FILE_ACTIONS'):
        for prefix,pose in (('', 'floor'), ('wallFile_', 'left'), ('topFile_', 'top')):
            yield prefix+a, [file_motion(a,n,pose) for n in range(12)]
    for a,count in zip(scenes,lengths,strict=True):
        yield a, [SCENES[a](n) for n in range(count)]
    for a in WALL+CARDS+('letterSmall','letterBig'):
        yield a, [motion(a,n) for n in range(12)]
    for a in ('wallHold', 'wallCarry'):
        yield a, [wall(a,n) for n in range(12)]
    for prefix, edge in (('prop_', 'top'), ('wall_', 'left'), ('right_', 'right')):
        for a in ACTIONS:
            yield prefix+a, [work(a,n,edge) for n in range(12)]
        yield prefix+'envelope', [work('mail',n,edge,True) for n in range(12)]
        yield prefix+'bead', [sweat(n,edge) for n in range(12)]
        if edge != 'right':
            for a in PROPS:
                if a not in ACTIONS:
                    yield prefix+a, [motion(prefix+a,n) for n in range(12)]


def compile_atlas():
    # Header, RGB palette (index zero is transparent), clip names and frame ids,
    # then offsets into a pool of unique run-length encoded pixel grids.
    colors={None:0}
    for c in p:colors[ImageColor.getrgb(c)]=len(colors)
    pool={}
    groups={}
    for name,frames in clips():
        ids=[]
        for frame in frames:
            assert frame.size==(56,56) and frame.getbbox(),name
            pixels=[]
            for r,g,b,alpha in frame.get_flattened_data() if hasattr(frame,'get_flattened_data') else frame.getdata():
                value=(r,g,b) if alpha else None
                assert alpha in (0,255)
                pixels.append(colors.setdefault(value,len(colors)))
            encoded=bytearray()
            for color,grp in itertools.groupby(pixels):
                count=sum(1 for _ in grp)
                while count>0:
                    run=min(count,255)
                    encoded.extend((run,color))
                    count-=run
            ids.append(pool.setdefault(bytes(encoded),len(pool)))
        assert name not in groups
        groups[name]=ids
    data=bytearray(struct.pack('<4sHHH',b'MZ32',len(colors),len(groups),len(pool)))
    for c in colors:data.extend(c or (0,0,0))
    for name,ids in groups.items():
        data.extend((len(name),len(ids)))
        data.extend(name.encode('ascii'))
        data.extend(struct.pack(f'<{len(ids)}H',*ids))
    offset=0
    for grid in pool:
        data.extend(struct.pack('<I',offset))
        offset+=len(grid)
    data.extend(struct.pack('<I',offset))
    for grid in pool:data.extend(grid)
    print(f'{len(groups)} clips, {len(pool)} unique frames, {len(colors)} colors, {len(data):,} bytes')
    return data


if __name__=='__main__':
    import sys
    atlas=compile_atlas()
    if '--check' in sys.argv:
        if OUT.read_bytes()!=atlas:
            raise SystemExit('Outdated atlas. Run python tools/mozi/build.py')
    else:
        OUT.parent.mkdir(exist_ok=True,parents=True)
        OUT.write_bytes(atlas)

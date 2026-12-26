// 墨仔 · original 24×24 palette sprites. All offsets are integer pixels.
// Actions share a shell, limbs and detachable props, drawn back to front.
export const PET_COLORS: string[] = [
  '', '#442635', '#BD3F32', '#ED5435', '#FF7746', '#FFAA67', '#FFE1A8', '#251F2B',
  '#FFF9E8', '#FD7888', '#F34868', '#854136', '#58B7B6', '#20778A', '#B6F3E2',
  '#FFC649', '#796094', '#C2AEED', '#F3EFE4', '#B6B6C5', '#7C839F', '#FDE365'
];

const MARKS = '.dkroabxwphutmgyvlecsz';

export class PetFrame {
  cells: number[] = new Array<number>(576).fill(0);

  dot(x: number, y: number, color: number): void {
    if (x >= 0 && x < 24 && y >= 0 && y < 24) {
      this.cells[y * 24 + x] = color;
    }
  }

  rect(x: number, y: number, w: number, h: number, color: number): void {
    for (let j = 0; j < h; j++) {
      for (let i = 0; i < w; i++) {
        this.dot(x + i, y + j, color);
      }
    }
  }

  stamp(x: number, y: number, rows: string[], flip: boolean = false): void {
    rows.forEach((row: string, j: number) => {
      for (let i = 0; i < row.length; i++) {
        const color = MARKS.indexOf(row.charAt(i));
        if (color > 0) {
          this.dot(x + (flip ? row.length - i - 1 : i), y + j, color);
        }
      }
    });
  }

  star(x: number, y: number, c: number = 15): void {
    this.rect(x - 1, y, 3, 1, c);
    this.rect(x, y - 1, 1, 3, c);
    this.dot(x, y, 6);
  }

  turn(n: number): void {
    const source = this.cells.slice();
    for (let i = 0; i < 576; i++) {
      const x = i % 24;
      const y = Math.floor(i / 24);
      const target = n === 2 ? 575 - i : n === 1 ? 24 * x + 23 - y : (23 - x) * 24 + y;
      this.cells[target] = source[i];
    }
  }
}

export const PET_ACTIONS: string[] = [
  'hello','idle','blink','tilt','stare','wave','scratch','walk','run','hop','spin','climb','fall','peek',
  'clash','sneak','hide','dance','lie','sleep','bubbles','wake','stretch','yawn','curious','shy','annoyed',
  'angry','flee','return','pet','heart','held','swing','bounce','dizzy','think','pace','watch','web','read',
  'history','note','keyboard','busy','celebrate','mail','brake','flip','error','night','charge','low',
  'morning','reunion','edge','observe','wait','saved','land'
];

export const PET_NAMES: string[] = [
  '出场','呼吸','眨眼','歪头','发呆','挥钳','挠头','横走','快跑','跳跃','转圈','爬墙','掉落','探头',
  '钳子打架','悄悄靠近','躲猫猫','跳舞','趴下','睡觉','吹泡泡','惊醒','伸懒腰','打哈欠','好奇','害羞','不耐烦',
  '气鼓鼓','逃跑','偷偷回来','抚摸','开心','被拎起','摇摆','反弹','晕乎乎','思考','踱步','看手表','联网查找','翻书',
  '翻纸箱','整理记忆','敲键盘','忙碌','庆祝','举信封','急刹车','翻肚皮','问号牌','睡帽','充电','低电量',
  '早安','久别重逢','扒边','观察输入','等待','收好纸条','落地'
];

const CLAW_OPEN = ['.dd..d', 'doad.d', 'daoddd', 'doorod', '.drrkd', '..ddd.'];
const CLAW_SHUT = ['..ddd.', '.daood', 'daord.', 'doorod', '.drrkd', '..ddd.'];
const SHELL = [
  '....dddddddd....',
  '..ddaaaaaaaodd..',
  '.dabbbooooooood.',
  'daoooooooorrrrod',
  'doooooooooooorod',
  'doooooooooooorod',
  'doooooooooooorod',
  'drooooooooooorrd',
  '.drrrooooorrrrd.',
  '..dkkrrrrrrkkd..',
  '...dddddddddd...'
];
const LETTER = ['ddddddddd','dwwwwwwwd','dudwwwdud','dwwuhuwwd','dwwhhhwwd','dwuwwwuwd','ddddddddd'];
const HEART = ['.hh.hh.','hphhhhh','hhhhhhh','.hhhhh.','..hhh..','...h...'];
const SWEAT = ['..m.', '.mgm', 'mggm','mggm','.mm.'];
const BOOK = ['.ttt...ttt.','twwwt.twwwt','twwwtutwwwt','tggwtutwggt','twwwtutwwwt','tmggtutggmt','.ttttutttt.'];
const LENS = ['..dddd..','.dgggmd.','dgwgggmd','dgggggmd','dmggggmd','.dmmmdk.','..dddkud','......du','.......d'];
const CLOCK = ['..ddd..','.dwwwd.','dwwxwwd','dwwxxwd','dwwwwwd','.dwwwd.','..ddd..'];
const QUESTION = ['.ddd.', 'dwwwd', 'dwdwd','..dwd','..wd.','.....','..w..'];

function isPose(action: string, choices: string[]): boolean {
  return choices.includes(action);
}

function limb(frame: PetFrame, x: number, y: number, right: boolean, step: number): void {
  const sign = right ? 1 : -1;
  for (let i = 0; i < 3; i++) {
    const knee = x + sign * i * 2;
    const h = (i + step) % 2;
    frame.rect(knee - 1, y - i + h, 3, 4, 1);
    frame.rect(knee, y - i + h, 1, 3, 3);
    frame.dot(knee + sign * 2, y + 3 - i + h, 1);
  }
}

function eyes(f: PetFrame, action: string, n: number, y: number, squint: boolean, happy: boolean): void {
  const annoyed = isPose(action, ['annoyed','angry','clash','brake']);
  const surprise = isPose(action, ['fall','wake','error','held','flee','busy']);
  const tilt = action === 'tilt' || action === 'think' || action === 'curious';
  const look = isPose(action, ['observe','sneak','return','peek','pace','stare']) ? (n < 5 ? -1 : 1) : 0;
  for (let i = 0; i < 2; i++) {
    const x = 8 + i * 6 + look;
    const ey = y + 4 + (tilt && n < 7 ? i - 1 : 0);
    if (action === 'dizzy' || action === 'flip') {
      f.stamp(x - 1, ey, ['x.x','.x.','x.x']);
    } else if (happy || action === 'pet') {
      f.stamp(x, ey + 1, ['.x.','x.x']);
    } else if (squint || (action === 'blink' && n >= 3 && n <= 6)) {
      f.rect(x, ey + 2, 3, 1, 7);
    } else if (annoyed) {
      f.stamp(x - 1, ey - 1, ['x..','.xx','..x','.xx'], i === 1);
    } else {
      f.rect(x, ey, 2, surprise ? 4 : 3, 7);
      f.dot(x, ey, 8);
    }
    if (isPose(action,['shy','pet','heart','dance','hello','reunion','celebrate'])) {
      f.rect(6 + 10 * i, y + 7, 2, 1, 9);
    }
  }
  if (surprise || isPose(action,['yawn','bubbles','curious'])) {
    f.rect(11, y + 7, 2, 2, 11);
  } else if (happy || action === 'pet' || action === 'hello') {
    f.stamp(10, y + 6, ['u..u','.uu.']);
  } else {
    f.rect(11, y + 7, 2, 1, annoyed ? 7 : 11);
  }
}

function claw(f: PetFrame, action: string, right: boolean, y: number, n: number): void {
  const wave = isPose(action, ['hello','wave','morning','reunion','scratch']);
  const lift = isPose(action, ['wake','hop','stretch','celebrate','spin']);
  const close = isPose(action, ['shy','clash','lie','sleep','bubbles','night','hide','pet','read','history','keyboard','busy','edge']);
  const tick = Math.floor(n / 2) % 2;
  const alt = (tick + (right ? 1 : 0)) % 2;
  const step = isPose(action, ['run','walk','flee','pace','sneak','return','climb','held','fall','swing','dance','brake']);
  let x = right ? 18 : 0;
  let cy = y + 3 + (step ? alt * 2 : 0);
  if (wave && right) {
    cy = y - 2 + tick * 2;
    x -= tick;
  } else if (lift) {
    cy = y - 2 + tick;
  } else if (close) {
    cy = y + 6;
    x += (right ? -1 : 1) * (action === 'clash' ? 3 + tick * 3 : 2);
    if (isPose(action,['keyboard','busy','read','history'])) {
      cy -= alt;
    }
  } else if (action === 'dance' || action === 'angry') {
    cy = y + alt * 4;
  } else if (action === 'tilt' || action === 'think') {
    cy += right ? 3 : -1;
  }
  if (action === 'scratch' && right) {
    x -= 3;
    cy -= 1;
  }
  if (action === 'edge') {
    cy = 15;
    x = right ? 15 : 3;
  }
  f.rect(right ? 18 : 3, Math.min(cy + 3, y + 5), 3, Math.max(2, Math.abs(y + 5 - (cy + 3)) + 2), 1);
  f.rect(right ? 19 : 4, Math.min(cy + 3, y + 5), 1, Math.max(1, Math.abs(y + 5 - cy - 3) + 1), 3);
  f.stamp(x, cy, (close || ((wave || action === 'angry') && tick)) ? CLAW_SHUT : CLAW_OPEN, right);
}

function accessories(f: PetFrame, action: string, n: number, y: number): void {
  const pulse = n < 5 ? 0 : 1;
  const alternate = Math.floor(n / 2) % 2;
  switch (action) {
    case 'hello':
    case 'morning':
      f.star(4 + alternate, 4, action === 'morning' ? 15 : 12);
      if (action === 'morning') {
        f.stamp(10, 0, ['..y..','.zyz.','yzzzy','.zyz.','..y..']);
      }
      break;
    case 'reunion':
    case 'heart':
    case 'pet':
      f.stamp(8 + pulse, 1 - pulse, HEART);
      if (action === 'reunion') {
        f.star(3, 5 + alternate);f.star(20, 2 + pulse);
      }
      break;
    case 'web':
      f.stamp(14 - Math.abs(5 - n), y + 3, LENS);
      f.dot(18 - Math.abs(5 - n), y + 4, 8);
      break;
    case 'read':
      f.stamp(7, 16, BOOK);
      if (n < 5) {
        f.stamp(8 + n, 14, ['ccc','cww','cww','cww','cww']);
      }
      break;
    case 'history':
      f.stamp(5, 16, ['ddddd...ddddd','daaaadddaaaad','.ddddddddddd.','.dyayabayayd.','.dyayabayayd.','.dyayybyyyyd.','.ddddddddddd.']);
      f.stamp(10 + pulse, 14 - alternate, ['.sss.','swwws','scccs','swwws']);
      break;
    case 'note':
    case 'saved':
      f.stamp(10, 14 + (action === 'saved' ? Math.min(n,6) : 0), ['.dddddd','dwwwwwd','dwwwwwd','dcsscwd','dwwwwwd','dcsscwd','ddddddd']);
      if (action === 'note') {
        f.stamp(13 + pulse, 12 + alternate, ['...hh','..dyh','.dyyd','dyyd.','dbd..','x....']);
      } else {
        f.stamp(8, 20, ['dddddddddd','drrrrrrrrd','.dkkkkkkd.','..dddddd..']);
        if (n > 4) {
          f.star(17, 7 - alternate);
        }
      }
      break;
    case 'busy':
    case 'keyboard':
      f.stamp(5, 18, ['.dddddddddddd.','dcwcwcwcwcwcwd','dwcwcwcwcwcwcd','dcwwcwwwwcwwcd','dssssssssssssd','.dddddddddddd.']);
      f.rect(6 + n, 19 + alternate, 2, 1, 12);
      if (action === 'busy') {
        f.stamp(2, 1 + pulse, SWEAT);
        f.stamp(19, 3 - pulse, SWEAT);
      }
      break;
    case 'mail':
      f.stamp(14, 1 + pulse, LETTER);
      f.star(11, 3 + alternate);
      break;
    case 'watch':
      f.stamp(14, 14 - pulse, CLOCK);
      f.dot(18 + pulse, 17 - pulse, 7);
      break;
    case 'error':
      f.rect(18, 5, 2, 14, 1);
      f.stamp(14, 0, ['ddddddddd','dkkkkkkkd','dkkkkkkkd','dkkkkkkkd','dkkkkkkkd','dkkkkkkkd','dkkkkkkkd','dkkkkkkkd','ddddddddd']);
      f.stamp(16, 1, QUESTION);
      break;
    case 'curious':
      f.stamp(16, pulse, ['.ddd.','d...d','....d','...d.','..d..','.....','..d..']);
      break;
    case 'think':
    case 'wait':
    case 'pace':
      for (let i = 0; i < 3; i++) {
        f.rect(7 + i * 4, 3 - (Math.floor(n / 3) === i ? 2 : 0), 2, 2, action === 'wait' ? 16 : 11);
      }
      break;
    case 'lie':
    case 'sleep':
    case 'bubbles':
    case 'night':
      if (action !== 'lie') {
        f.stamp(14, 5 - pulse, ['vvv','..v','.v.','v..','vvv']);
        f.stamp(18, 1 + pulse, ['vvvv','..v.','.v..','vvvv']);
      }
      if (action === 'bubbles') {
        f.stamp(2, 9 - n, ['.tt.','tgwt','tgwt','.tt.']);
      } else if (action === 'night') {
        f.stamp(3, 4, ['...wwww....','..vvllvv...','.vvlllvvv..','wwvlllvvvv.','wwvvvvvvvvv','..wwwwwwwww']);
      }
      break;
    case 'flee':
    case 'brake':
    case 'run':
      f.rect(0, 7 + alternate, 5, 1, 19);
      f.rect(2, 5 - alternate, 4, 1, 19);
      f.rect(0, 23, 3 + pulse, 1, 19);
      break;
    case 'annoyed':
      f.rect(16, 3, 5, 1, 1);f.rect(17, 5, 4, 1, 1);
      break;
    case 'angry':
      f.stamp(1, 1 + alternate, ['.cc..','ceec.','ceec.','.ccc.','..c..']);
      f.stamp(16, 1, ['..h.h..','..h.h..','hh...hh','.......','hh...hh','..h.h..','..h.h..']);
      break;
    case 'dizzy':
      f.star(3 + n, 3 + alternate);
      f.star(19 - n, 2 - alternate, 16);
      f.star(20, 6 + pulse);
      break;
    case 'dance':
      f.stamp(4 + alternate, 1, ['.vvv','.v..','.v..','vv..','vv..']);
      f.stamp(16, 1 + pulse, ['.ttt','.t..','.t..','tt..','tt..']);
      break;
    case 'clash':
      if (alternate) {
        f.star(12, 12, 15);
      }
      break;
    case 'low':
      f.stamp(7, 1, ['dddddddd.','dwwwwwwdd','dhhwwwwdd','dhhwwwwdd','dwwwwwwdd','dddddddd.']);
      break;
    case 'charge':
      f.stamp(9, 0, ['...yy','..zy.','.zy..','yzzzy','..zy.','.zy..','.y...']);
      f.stamp(16, 16, ['......d.','.....ddd','.....ddd','.....ttt','......t.','ttttttt.']);
      break;
    case 'celebrate':
      f.star(2 + alternate, 2 + pulse, 10);f.star(11, 2 - pulse);f.star(20, 3 + alternate, 12);
      f.dot(5, 3 + n, 16);f.dot(18, 4 + n, 15);
      break;
    case 'wake':
      f.stamp(10, 0, ['.yy.','.yy.','.yy.','....','.yy.']);
      break;
    case 'shy':
      f.rect(7, y + 6, 2, 2, 9);
      f.rect(15, y + 6, 2, 2, 9);
      break;
    case 'yawn':
      f.stamp(11, y + 6, ['uu','xx','uu']);
      break;
    case 'observe':
      f.stamp(7 + pulse, 19, ['ddddddddd','dwwwwwwwd','dsssswwwd','ddddddddd']);
      break;
  }
}

export function drawPet(action: string, tick: number, busy: boolean = false, mail: boolean = false): PetFrame {
  const f = new PetFrame();
  const n = Math.abs(tick) % 10;
  const feet = Math.floor(n / 2) % 2;
  const sleeping = isPose(action, ['sleep','night','bubbles','lie','low']);
  const moving = isPose(action, ['walk','run','pace','flee','return','climb','held','swing','dance','sneak','hello']);
  const happy = isPose(action, ['heart','celebrate','dance','reunion','morning','shy','stretch']);
  let y = 8 + (moving ? feet : (n < 5 ? 0 : 1));
  if (sleeping || action === 'land' || action === 'bounce' || action === 'brake') {
    y += 2;
  }
  if (action === 'hide') {
    y = 16 + feet;
  }
  if (action === 'peek') {
    y = 12 - Math.min(4, n);
  }
  if (action === 'edge') {
    y = 6;
  }
  if (action === 'hop' || action === 'stretch' || action === 'held' || action === 'celebrate' || action === 'fall') {
    y -= 2;
  }
  if (action !== 'edge') {
    const legs = Math.min(y + 9, 19);
    limb(f, 9, legs, false, moving ? feet : 1);
    limb(f, 14, legs, true, moving ? 1 - feet : 1);
  }
  f.stamp(4, y, SHELL);
  eyes(f, action, n, y, sleeping || action === 'yawn' || action === 'hide' || action === 'land' || (action === 'edge' && n === 8), happy);
  if (action === 'edge') {
    f.rect(0, 16, 24, 1, 11);
    f.rect(0, 17, 24, 1, 5);
  }
  claw(f, action, false, y, n);
  claw(f, action, true, y, n);
  accessories(f, action, n, y);
  if (busy && action !== 'busy') {
    f.stamp(0, 1 + feet, SWEAT);
  }
  if (mail && action !== 'mail') {
    f.stamp(14, 0, LETTER);
  }
  if (action === 'spin') {
    const phase = Math.floor(n / 2);
    if (phase > 0 && phase < 4) {
      f.turn(phase);
    }
  } else if (action === 'flip' && n >= 2 && n <= 6) {
    f.turn(2);
  } else if (action === 'climb') {
    f.turn(1);
  }
  return f;
}

// Paper props share the same anchor as both claws. The renderer turns this whole grid against a rail.
export function drawCrabFile(action: string, tick: number, busy: boolean): PetFrame {
  const n = Math.abs(tick) % 10;
  const rise = [0,0,1,1,2,2,1,1,0,0][n];
  const f = new PetFrame();
  const y = 6 - (n > 2 && n < 7 ? 1 : 0);
  limb(f, 8, 17, false, 1);
  limb(f, 15, 17, true, 1);
  f.stamp(4, y, SHELL);
  eyes(f, action, n, y, n === 8, action === 'fileDone');
  claw(f, 'read', false, y + 1, n);
  claw(f, 'read', true, y + 1, n);
  const bottom = 15 - rise;
  if (action === 'photo') {
    f.stamp(6, bottom, ['dddddddddddd','dwggggggggwd','dwgggggyggwd','dwgttgggggwd','dwmmmmgttgwd',
      'dwttttttttwd','dwwwwwwwhwwd','dddddddddddd']);
    f.star(14 - rise, 17 - rise, 8);
  } else if (action === 'importFile') {
    f.stamp(7, 12 + rise, ['dddddddddd','dwwwwwwwwd','dwmwwmmwwd','dwwwwwwwwd','dwwwwwwwwd']);
    f.stamp(5, 15, ['dddddddddddddd','dyyyyymmyyyyyd','dyyyyymmyyyyyd','dyyymmmmmmyyyd',
      'dyyyymmmmyyyyd','dyyyyymmyyyyyd','daaaaaaaaaaaad','dddddddddddddd']);
    if (rise > 0) { f.star(20, 11 - rise, 9); }
  } else if (action === 'table') {
    f.stamp(5, bottom, ['dddddddddddddd','dmmmmmmmmmmmmd','dwwtwwtwwtwwwd','dttttttttttttd',
      'dwwtwwtwwtwwwd','dttttttttttttd','dwwtwwtwwtwwwd','dddddddddddddd']);
    f.rect(9, bottom + 2 + 2 * Math.floor(n / 4), 2, 1, 15);
    f.rect(12, bottom + 2 + 2 * Math.floor(n / 4), 2, 1, 10);
  } else if (action === 'paging') {
    f.stamp(5, bottom, ['.ddddd..ddddd.','dwwwwwddwwwwwd','dwssswdlwssswd','dwwwwwdlwwwwwd',
      'dwsswwdlwsswwd','dwwwwwdhwwwwwd','dtttttdhtttttd','dddddddddddddd']);
    f.rect(15 - Math.floor(n * 0.8), bottom, 2, 6, 17);
  } else if (action === 'consent') {
    f.stamp(7, bottom, ['dddddddddd','dwwmmmmwwd','dwmwwwwmwd','dwwwwmmwwd','dwwwmwwwwd',
      'dwwwwwwwwd','dwwwhwwwwd','dddddddddd']);
    if (n > 4) { f.star(20, 5 + rise, 15); }
  } else if (action === 'folder') {
    f.stamp(7, 14 - rise, ['dddddddddd','dwwwwwwwwd','dwsswsswwd','dwwwwwwwwd','dwwwwwwwwd']);
    f.stamp(5, 16, ['dddddd........','dyyyyddddddddd','dybbbbbbbbbbyd','dyyyyywyyyyaad','dyyyyyyyyyaaad','dayyyyyyyaaard','.dddddddddddd.']);
  } else if (action === 'code') {
    f.stamp(5, bottom, ['dddddddddddddd','dxggxxxxxxlxxd','dxxggxxxllxxxd','dxggxxxxxxxxxd',
      'dxxppppxgggxxd','dxxxxxxxxxxxxd','dccccccccccccd','dddddddddddddd']);
    f.rect(8 + n, bottom + 5, 1, 1, 8);
  } else {
    if (action === 'files') {
      f.stamp(4, 14 - rise, ['dddddddd','dggggggd','dwwwwwwd','dwwwwwwd','dwwwwwwd','dddddddd']);
      f.stamp(12, 12 + rise, ['dddddddd','dppppppd','dwwwwwwd','dwwwwwwd','dwwwwwwd','dddddddd']);
    }
    f.stamp(7, bottom, ['dddddddddd','dwhhhwwwwd','dwwwwwwwwd','dwsssssswd','dwwwwwwwwd','dwsssswwwd','dwwwwwwwwd','dddddddddd']);
    if (action === 'scan') {
      f.rect(6, bottom + 1 + (n < 5 ? n : 9 - n), 12, 2, 13);
      f.rect(6, bottom + 1 + (n < 5 ? n : 9 - n), 12, 1, 14);
    } else if (action === 'document') {
      f.rect(9, bottom + 4, 3 + rise * 2, 1, 15);
      f.stamp(14, bottom + 5, ['..v','.vl','vll']);
    } else if (action === 'fileDone') {
      f.stamp(11, bottom + 1, ['.ttttt.','tttttwt','ttttwtt','twtwttt','ttwtttt','.ttttt.']);
      f.star(19, 8 - rise);
    } else if (action === 'fileFail') {
      f.stamp(11, bottom + 1, ['.hhhh.','hhwwhh','hhwwhh','hhhhhh','hhwwhh','.hhhh.']);
      f.stamp(2, 3 + rise, SWEAT);
    }
  }
  for (let i = 0; i < 2; i++) {
    const x = i ? 17 : 4;
    f.rect(x, bottom + 2, 3, 3, 1);
    f.rect(x, bottom + 2, 2, 2, 4);
    f.rect(i ? 15 : 6, 22, 3, 2, 1);
    f.rect(i ? 15 : 6, 22, 2, 1, 3);
  }
  if (busy) { f.stamp(1, 1, SWEAT); }
  return f;
}

// Short legs share the weight in pairs. Claws stay on the lip through the flip.
export function drawCrabTop(pose: string, tick: number, expression: string = 'idle'): PetFrame {
  const f = new PetFrame();
  const n = Math.abs(tick) % 10;
  const walking = pose === 'topCrawl' || pose === 'topRush';
  const step = Math.floor(n / 2) % 2;
  const slip = pose === 'topSlip' ? [0,0,1,2,3,3,2,1,0,0][n] : 0;
  let y = 6 - (walking ? step : n < 5 ? 0 : 1) - slip;
  if (pose === 'topLook') y -= 2;
  if (pose === 'topSleep') y += 2;
  if (pose === 'topGrip' || pose === 'topTurnIn') y = 7;
  const happy = pose === 'topHeart' || ['heart','celebrate','reunion','pet','shy','dance'].includes(expression);
  const look = pose === 'topStartle' ? 'wake' : pose === 'topBlink' ? 'blink' :
    pose === 'topTurn' ? 'observe' : expression;
  f.stamp(4, y, SHELL);
  eyes(f, look, n, y, pose === 'topSleep' || expression === 'sleep', happy);
  if (pose === 'topTurnIn') {
    if (n >= 2 && n <= 5) f.turn(1);
    else if (n >= 6) f.turn(2);
  } else if (pose !== 'topGrip') {
    f.turn(2);
  }
  for (let i = 0; i < 6; i++) {
    const lift = walking ? (i + step) % 2 : 0;
    const x = 6 + 2 * i + (walking ? step : 0);
    const y0 = (pose === 'topGrip' || pose === 'topTurnIn') ? 4 + step : lift * (pose === 'topRush' ? 3 : 2);
    f.rect(x, y0, 2, 9 + slip - y0, 1);
    f.rect(x, y0 + 1, 1, 7 + slip - y0, i % 2 === 0 ? 3 : 4);
  }
  for (let i = 0; i < 2; i++) {
    const x = i === 0 ? 0 : 18;
    const lifted = pose === 'topSlip' && !i ? slip * 2 : pose === 'topTurn' ? (i + step) % 2 : 0;
    f.rect(x + 2, 4 + lifted, 3, 10 + slip - lifted, 1);
    f.rect(x + 3, 5 + lifted, 1, 8 + slip - lifted, 3);
    const close = pose === 'topSleep' || (i + step) % 2 === 0;
    f.stamp(x, lifted, close ? CLAW_SHUT : CLAW_OPEN, i === 1);
  }
  if (pose === 'topHeart') f.stamp(8 + step, 17, HEART);
  if (pose === 'topSleep') f.stamp(18, 15 + step, ['vvvv','..v.','.v..','vvvv']);
  if (pose === 'topStartle' || pose === 'topSlip') f.star(3, 17 + step, 15);
  return f;
}

export function crabTools(action: string, tick: number, busy: boolean): PetFrame {
  const layer = new PetFrame();
  accessories(layer, action, tick % 10, 7);
  if (busy && action !== 'busy') layer.stamp(0, 2 + tick % 2, SWEAT);
  return layer;
}

export function crabLetter(left: boolean, bottom: boolean): PetFrame {
  const layer = new PetFrame();
  layer.stamp(left ? 1 : 14, bottom ? 17 : 0, LETTER);
  return layer;
}

export function crabCard(pose: string): PetFrame {
  const frame = drawPet('edge', 0, pose === 'busy', pose === 'mail');
  if (pose === 'sleep') {
    frame.rect(8, 10, 2, 3, 4);
    frame.rect(14, 10, 2, 3, 4);
    frame.rect(8, 12, 3, 1, 7);
    frame.rect(14, 12, 3, 1, 7);
    frame.stamp(15, 0, ['vvvv','..v.','.v..','vvvv']);
  }
  return frame;
}

// A separate side pose keeps both eyes upright. The legs grip the wall in
// alternating pairs. The right-hand pose is mirrored by the canvas renderer.
export function drawRail(action: string, tick: number, walking: boolean, mail: boolean, busy: boolean): PetFrame {
  const f = new PetFrame();
  const n = tick % 10;
  const step = walking ? Math.floor(n / 2) % 2 : 0;
  const bob = walking ? step : (n < 5 ? 0 : 1);
  const x = 2 + bob;
  for (let i = 0; i < 3; i++) {
    const y = 8 + i * 4 + (step + i) % 2;
    f.rect(0, y - 1, 5, 3, 1);
    f.rect(0, y, 4, 1, 3);
    f.dot(0, y - 2, 1);
  }
  f.stamp(x, 7, SHELL);
  const happy = isPose(action, ['celebrate','hello','heart','dance','pet','reunion','shy']);
  const resting = isPose(action, ['sleep','night','lie','bubbles','low']);
  eyes(f, action, n, 7, resting || (action === 'blink' && n < 6), happy);
  f.stamp(0, 2 + step, step ? CLAW_OPEN : CLAW_SHUT);
  f.stamp(0, 17 - step, step ? CLAW_SHUT : CLAW_OPEN);
  if (walking) {
    f.rect(6, 4 + step, 2, 2, 2);
    f.rect(6, 17 - step, 2, 2, 2);
  }
  accessories(f, action, n, 7);
  if (busy) {
    f.stamp(12, 1, SWEAT);
  }
  if (mail && action !== 'mail') {
    f.stamp(14, 0, LETTER);
  }
  return f;
}

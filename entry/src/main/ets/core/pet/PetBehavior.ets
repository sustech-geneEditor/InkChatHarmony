export const SQUID_CALM: string[] = [
  'fin','inkDrop','juggle','puff','curl','sneeze','peekBack','clean','stretchArms','shrug',
  'ribbon','pout','nod','pillow','cover','tea','pencil','abacus','stack','dream','snore'
];
export const SQUID_TRAVEL: string[] = ['slide','skate','twirl','glide','wobble','tiptoe'];
export const SQUID_TOUCH: string[] = ['boop','hug','wink','brush','startle','curious','wave','dance','clash'];
export const MOODS: string[] = [
  'normal','happy','shy','angry','anxious','thinking','proud','down','sad','sleepy','surprised','low','charging'
];
// Only the mantle midtones change. Keep the face, deep outline, eye highlights and props legible.
const TINTS: number[] = [
  0xc7a7ff,0xffa6db,0xff86bf,0xff5659,0x6a75f2,0x7771dd,0xffc359,0x9996af,0x89cae8,0x544b98,0xfffbef,0xaab2bc,0x68efd0
];

export function petMood(action: string): number {
  if (['heart','topHeart','pet','dance','hug','wave','reunion','morning','hello','brush','wink','letterStory'].includes(action)) return 1;
  if (['shy','double','boop'].includes(action)) return 2;
  if (['annoyed','angry','warn','pout','splat','inkStory'].includes(action)) return 3;
  if (['busy','busyStory','watch','pace','flee','brake','topSlip'].includes(action)) return 4;
  if (['think','web','read','history','note','abacus','keyboard','mathStory','wait','photo','scan','document','folder','code','files','importFile','paging','table','consent'].includes(action)) return 5;
  if (['celebrate','saved','stamp','mail','sun','fileDone'].includes(action)) return 6;
  if (['shrug','dizzy','fallStory'].includes(action)) return 7;
  if (['flip','error','fileFail'].includes(action)) return 8;
  if (['night','sleep','bubbles','snore','cover','pillow','dream','topSleep','crabStory','nod'].includes(action)) return 9;
  if (['held','swing','wake','startle','topStartle','fall'].includes(action)) return 10;
  if (action === 'low') return 11;
  if (['spark','charge'].includes(action)) return 12;
  return 0;
}

function tinted(value: number, mood: number, strength: number): number {
  const ratio = mood === 0 ? 0 : strength * 0.65;
  const target = TINTS[mood];
  let result = 0;
  for (let shift = 0; shift <= 16; shift += 8) {
    const source = (value >> shift) & 255;
    const dest = (target >> shift) & 255;
    result |= Math.round(source * (1 - ratio) + dest * ratio) << shift;
  }
  return result;
}

export function moodPalette(base: string[], from: number, to: number, step: number): string[] {
  if (to === 0 && (step === 3 || from === 0)) return base;
  const colors = base.slice();
  for (let i = 3; i <= 6; i++) {
    const v = Number.parseInt(base[i].slice(1), 16);
    const start = tinted(v, from, 1);
    const end = tinted(v, to, 1);
    let mix = 0;
    for (let shift = 0; shift <= 16; shift += 8) {
      mix |= Math.round((((start >> shift) & 255) * (3 - step) + ((end >> shift) & 255) * step) / 3) << shift;
    }
    colors[i] = '#' + mix.toString(16).padStart(6, '0');
  }
  return colors;
}

export class PetBehavior {
  mood: number = 0;
  from: number = 0;
  step: number = 3;
  private at: number = 0;

  update(action: string, now: number): void {
    const next = petMood(action);
    if (next !== this.mood) {
      this.from = this.mood;
      this.mood = next;
      this.at = now;
    }
    this.step = Math.min(3, Math.max(0, Math.floor((now - this.at) / 85)));
  }
}

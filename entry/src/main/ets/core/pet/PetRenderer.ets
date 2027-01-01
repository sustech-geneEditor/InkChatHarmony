import { SquidAtlas } from './SquidAtlas';
import { drawPet, drawCrabFile, drawRail, drawCrabTop, crabCard, crabTools, crabLetter, PET_COLORS } from './PetSprites';
import { petMood, moodPalette } from './PetBehavior';
import { FINANCE_IDS, TOP_ACTIONS, FILE_ACTIONS } from './PetTimeline';
import type { PetController } from './PetController';

export class PetLook {
  species: string = 'squid';
  action: string = 'idle';
  frame: number = 0;
  pose: string = '';
  stride: number = 0;
  mirror: boolean = false;
  walking: boolean = false;
  busy: boolean = false;
  mail: boolean = false;
  card: string = '';
  from: number = 0;
  mood: number = 0;
  step: number = 3;

  key(): string {
    if (this.card) return this.species + '-card-' + this.card;
    return this.species + '-' + this.action + '-' + this.frame + '-' + this.pose + '-' + this.stride +
      '-' + this.mirror + '-' + this.walking + '-' + this.busy + '-' + this.mail + '-' + this.from +
      '-' + this.mood + '-' + this.step;
  }
}

export function previewLook(species: string, action: string, frame: number, dock: string = 'floor'): PetLook {
  const look = new PetLook();
  look.species = species;
  look.action = action;
  look.frame = frame;
  look.stride = frame;
  look.mood = petMood(action);
  look.mail = action === 'mail';
  if (TOP_ACTIONS.includes(action)) look.pose = action;
  if ((species === 'squid' && action === 'web') || FILE_ACTIONS.includes(action) || FINANCE_IDS.includes(action)) {
    if (dock === 'left' || dock === 'right') look.pose = 'side';
    if (dock === 'top') look.pose = 'topHang';
    look.mirror = dock === 'right';
  }
  return look;
}

export function liveLook(pet: PetController, now: number): PetLook {
  const look = new PetLook();
  look.species = pet.settings.species;
  look.action = pet.action;
  look.frame = pet.frame;
  look.pose = pet.railPose(now);
  look.stride = pet.railFrame(now);
  if (look.species === 'squid' && look.pose === 'side' && pet.railMoving && pet.rail.direction < 0) {
    look.stride = (12 - look.stride) % 12;
  }
  look.mirror = look.pose === 'side' ? pet.settings.dock === 'right' :
    look.pose ? pet.rail.direction < 0 : pet.mirror;
  look.walking = pet.railMoving;
  look.busy = pet.busy;
  look.mail = pet.mail && !pet.body.held;
  look.from = pet.behavior.from;
  look.mood = pet.behavior.mood;
  look.step = pet.behavior.step;
  const finance = pet.investorLook(now);
  if (finance && look.pose !== 'topGrip' && look.pose !== 'topTurnIn') {
    look.action = finance;
    look.frame = pet.investorFrame(now);
  }
  if (pet.recent) look.card = pet.recentPose;
  return look;
}

// The final screen-space grid is also the hit mask. Never infer a letter's bounds from the species or direction.
export class PetImage {
  size: number;
  colors: string[];
  cells: Uint8Array;
  letter?: Uint8Array;

  constructor(size: number, colors: string[]) {
    this.size = size;
    this.colors = colors;
    this.cells = new Uint8Array(size * size);
  }

  over(pixels: Uint8Array, mirror: boolean = false): void {
    for (let i = 0; i < pixels.length; i++) {
      if (pixels[i]) {
        const j = mirror ? i + this.size - 1 - 2 * (i % this.size) : i;
        this.cells[j] = pixels[i];
      }
    }
  }

  withMail(pixels: Uint8Array): void {
    this.over(pixels);
    this.letter = pixels;
  }

  letterAt(x: number, y: number, width: number): boolean {
    if (!this.letter || x < 0 || y < 0 || x >= width || y >= width) return false;
    return this.letter[Math.floor(y * this.size / width) * this.size + Math.floor(x * this.size / width)] !== 0;
  }
}

export class PetRenderer {
  private atlas?: SquidAtlas;
  private financeAtlas?: SquidAtlas;
  private cards: Map<string, PetImage> = new Map<string, PetImage>();

  load(bytes: Uint8Array): void {
    this.atlas = new SquidAtlas(bytes);
    this.cards.clear();
  }

  loadFinance(bytes: Uint8Array): void {
    this.financeAtlas = new SquidAtlas(bytes);
  }

  financeReady(): boolean { return !!this.financeAtlas; }

  ready(): boolean {
    return !!this.atlas;
  }

  preload(species: string): void {
    ['edge','busy','sleep','mail'].forEach((name: string) => {
      const look = new PetLook();
      look.species = species;
      look.card = name;
      this.render(look);
    });
  }

  render(look: PetLook): PetImage {
    if (look.card) {
      const hit = this.cards.get(look.key());
      if (hit) return hit;
    }
    if (!look.card && !look.mail && look.species === 'squid' && this.financeAtlas && FINANCE_IDS.includes(look.action) &&
      look.pose !== 'topGrip' && look.pose !== 'topTurnIn') {
      const atlas = this.financeAtlas;
      const out = new PetImage(atlas.width, atlas.colors);
      const position = look.pose.startsWith('top') ? 'top' : look.pose === 'side' ? (look.mirror ? 'right' : 'left') : 'floor';
      out.over(atlas.frame(look.action + '_' + position, look.frame));
      return out;
    }
    const result = look.species === 'squid' && this.atlas ? this.squid(look, this.atlas) : this.crab(look);
    if (look.card) this.cards.set(look.key(), result);
    return result;
  }

  private crab(look: PetLook): PetImage {
    const out = new PetImage(24, PET_COLORS);
    const a = look.action;
    if (look.card) {
      out.over(new Uint8Array(crabCard(look.card).cells));
      return out;
    }
    const top = look.pose.startsWith('top');
    if (FILE_ACTIONS.includes(a) && look.pose !== 'topGrip' && look.pose !== 'topTurnIn') {
      const work = drawCrabFile(a, look.frame, look.busy);
      if (look.pose === 'side') { work.turn(1); }
      else if (top) { work.turn(2); }
      out.over(new Uint8Array(work.cells), look.mirror);
    } else if (look.pose) {
      const face = ['sleep','night','lie','bubbles','low','blink','pet','shy','dance','heart'].includes(a) ? a : 'idle';
      const frame = top ? drawCrabTop(look.pose, look.stride, a) :
        drawRail(face, look.stride, look.walking, false, false);
      out.over(new Uint8Array(frame.cells), look.mirror);
      if (a !== 'mail') out.over(new Uint8Array(crabTools(a, look.frame, look.busy).cells));
    } else {
      out.over(new Uint8Array(drawPet(a === 'mail' ? 'idle' : a, look.frame, look.busy).cells), look.mirror);
    }
    if (look.mail) out.withMail(new Uint8Array(crabLetter(look.pose === 'side' && look.mirror, top).cells));
    return out;
  }

  private squid(look: PetLook, atlas: SquidAtlas): PetImage {
    const out = new PetImage(56, moodPalette(atlas.colors, look.from, look.mood, look.step));
    if (look.card) {
      const pose = look.card === 'sleep' ? 'cardSleep' :
        look.card === 'mail' ? 'cardMail' : look.card === 'busy' ? 'cardBusy' : 'edge';
      out.over(atlas.frame(pose, 0));
      return out;
    }
    const a = look.action;
    if ((a === 'web' || FILE_ACTIONS.includes(a)) && look.pose !== 'topGrip' && look.pose !== 'topTurnIn') {
      // One composed scene per viewing angle. Mirroring the whole scene keeps
      // the display facing the reader and the fingertips on the keyboard.
      const top = look.pose.startsWith('top');
      const flip = !top && look.mirror;
      const scene = a === 'web' ? (top ? 'laptopTop' : look.pose === 'side' ? 'wallLaptop' : 'web') :
        (top ? 'topFile_' : look.pose === 'side' ? 'wallFile_' : '') + a;
      out.over(atlas.frame(scene, look.frame), flip);
      if (look.busy) out.over(atlas.frame(look.pose === 'side' ? 'wallSweat' : 'webSweat', look.frame), flip);
      if (look.mail) out.withMail(atlas.frame(flip ? 'webMailMirror' : 'webMail', 0));
      return out;
    }
    const side = look.pose === 'side';
    const showLetter = look.mail && (a === 'mail' || a === 'idle');
    const action = showLetter ? 'mail' : a === 'mail' ? 'idle' : a;
    const tailored = !!look.pose && atlas.has('right_' + action);
    const thinking = a === 'think' || a === 'pace';
    const prefix = side ? (look.mirror && tailored ? 'right_' : 'wall_') : 'prop_';
    if (look.pose) {
      // Stow the inner feet while the two free arms work. Keep the walking
      // stride independent of the page, file or other object in her hands.
      const sidePose = tailored && !thinking ? (look.walking ? 'wallCarry' : 'wallHold') :
        ['night','sleep','bubbles'].includes(a) ? 'wallSleep' :
        ['pet','brush','boop'].includes(a) ? 'wallPress' :
        ['heart','hug','shy','double'].includes(a) ? 'wallHeart' : look.walking ? 'wallWalk' : 'wallIdle';
      const body = side ? sidePose : look.pose;
      out.over(atlas.frame(body, look.stride), look.mirror);
      let prop = action;
      if (['reunion','morning','hello','dance','wave','wake'].includes(a)) prop = 'celebrate';
      if (['shy','pet','brush','double','hug','wink','boop'].includes(a)) prop = 'heart';
      if (['angry','annoyed','warn'].includes(a)) prop = 'splat';
      if (atlas.has(prefix + prop)) out.over(atlas.frame(prefix + prop, look.frame));
    } else {
      out.over(atlas.frame(a === 'mail' && !look.mail ? 'idle' : a, look.frame), look.mirror && a !== 'mail');
    }
    if (look.busy && a !== 'busy') {
      const bead = tailored ? prefix + 'bead' : 'prop_sweat';
      out.over(atlas.frame(bead, look.frame));
    }
    if (look.mail) {
      let letter = showLetter ? 'letterBig' : 'letterSmall';
      if (tailored && showLetter) letter = prefix + 'envelope';
      else if (tailored && side) letter = look.mirror !== thinking ? 'webMailMirror' : 'webMail';
      out.withMail(atlas.frame(letter, look.frame));
    }
    return out;
  }
}

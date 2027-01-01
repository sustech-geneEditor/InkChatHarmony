import { PetPhysics, PetRect, limitTo } from './PetPhysics';
import { PetPreferences, cleanPreferences } from './PetPreferences';

import { PetRail, onRail, snapRail } from './PetRail';
import { PetBehavior, SQUID_CALM, SQUID_TOUCH, SQUID_TRAVEL } from './PetBehavior';
import { PetTimeline, STORIES, motionFrame, FINANCE_IDS, FILE_ACTIONS } from './PetTimeline';

const CALM = ['blink','tilt','stare','wave','scratch','lie','bubbles','stretch','yawn','clash','curious','shy','dance','peek'];
const MOBILE = ['walk','run','hop','spin','climb','sneak','hide','dance','walk','hop'];
const SLEEP = ['sleep','night','bubbles'];
const TRANSIT = ['walk','run','sneak','return','flee','pace','climb'].concat(SQUID_TRAVEL);

export class PetController {
  settings: PetPreferences = new PetPreferences();
  body: PetPhysics = new PetPhysics();
  action: string = 'hello';
  frame: number = 0;
  mirror: boolean = false;
  busy: boolean = false;
  mail: boolean = false;
  paused: boolean = false;
  low: boolean = false;
  reading: boolean = false;
  scrolling: boolean = false;
  stage: string = '';
  lastTouch: number = 0;
  recent: boolean = false;
  recentPose: string = 'edge';
  notify: () => void = () => {};
  onPosition: (ratio: number) => void = () => {};
  onHaptic: () => void = () => {};
  private random: () => number;
  private since: number = 0;
  private currentAt: number = 0;
  private workAt: number = 0;
  private nextIdle: number = 0;
  private lastIdle: string = '';
  private automatic: string = '';
  private automaticUntil: number = 0;
  private special: string = '';
  private specialUntil: number = 0;
  private personal: string = '';
  private personalUntil: number = 0;
  private dizzyUntil: number = 0;
  private compressUntil: number = 0;
  private financeUntil: number = 0;
  private nextFinanceEgg: number = 0;
  private financeEggUntil: number = 0;
  private eggId: number = 21;
  private lastFinance: string = '';
  private financeStart: number = 0;
  private lastEgg: number = -1;
  private hour: number = 12;
  private charging: boolean = false;
  private down: boolean = false;
  private pressed: number = 0;
  private touchX: number = 0;
  private touchY: number = 0;
  private gripX: number = 0;
  private gripY: number = 0;
  private xLast: number = 0;
  private yLast: number = 0;
  private direction: number = 1;
  private reversals: number = 0;
  private stroke: boolean = false;
  private taps: number = 0;
  private lastTap: number = -10000;
  private target: number = 0;
  private returning: boolean = false;
  private onWall: boolean = false;
  private drift: number = 1;
  private dragMoved: boolean = false;
  private poseBefore: number = 0;
  private wasSleeping: boolean = false;
  private stillUntil: number = 0;
  rail: PetRail = new PetRail();
  behavior: PetBehavior = new PetBehavior();
  timeline: PetTimeline = new PetTimeline();
  railMoving: boolean = false;
  private pendingStory: string = '';
  private storyUntil: number = 0;
  private nextDream: number = 0;
  private busySince: number = 0;
  private attemptedBusy: boolean = false;
  private dedicatedSpace: boolean = false;
  private lastRailTrick: number = -120000;

  constructor(random: () => number = Math.random) {
    this.random = random;
  }

  configure(prefs: PetPreferences, now: number, reset: boolean = false): void {
    const wasSpecies = this.settings.species;
    const wasDock = this.settings.dock;
    this.settings = cleanPreferences(prefs);
    if (wasSpecies !== this.settings.species || reset || !this.settings.enabled) {
      this.timeline.cancel();
      this.pendingStory = '';
      this.automaticUntil = 0;
      this.personalUntil = 0;
      this.specialUntil = 0;
      this.taps = 0;
      this.returning = false;
      this.behavior = new PetBehavior();
    }
    this.body.avoid = this.settings.avoid;
    this.body.bounds(this.body.width, this.body.floor, this.settings.size);
    if (!reset && this.body.placed && !this.anchored() && this.settings.gravity) {
      this.body.grab(this.body.x, this.body.y);
      this.body.release(true);
      this.stillUntil = now + 2500;
    }
    if (!this.lastTouch || reset) {
      this.lastTouch = now;
      this.body.home(this.settings.position);
      this.restorePlace();
      this.schedule(now);
      const old = this.settings.lastVisit;
      const hour = new Date(now).getHours();
      this.react(old && now - old >= 86400000 ? 'reunion' : hour >= 6 && hour < 10 ? 'morning' : 'hello', now, 1450);
    }
    if (this.anchored() && !this.body.held) {
      this.restorePlace();
      if (this.docked() && (reset || wasDock !== this.settings.dock)) {
        this.rail.attach(this.body, this.settings.dock, now, false);
      }
    }
    if (!this.settings.work) {
      this.specialUntil = 0;
      this.stage = '';
      this.busy = false;
    }
    if (!this.settings.envelope) {
      this.mail = false;
    }
    if (!(this.body.dropping ? this.settings.gravity : this.settings.physics) && !this.body.grounded) {
      this.body.home(this.settings.position);
    }
    if (!this.settings.enabled) {
      this.cancelTouch();
    }
    this.notify();
  }

  docked(): boolean {
    return onRail(this.settings.dock);
  }

  anchored(): boolean {
    return this.settings.dock !== 'floor';
  }

  private vertical(): number {
    const b = this.body;
    return b.top + this.settings.vertical * Math.max(0, b.bottom() - b.top);
  }

  private restorePlace(): void {
    const b = this.body;
    if (b.held || !this.anchored()) return;
    if (this.docked()) {
      this.rail.place(b, this.settings.dock, this.settings.dock === 'top' ?
        this.settings.position * b.right() : this.vertical());
    } else {
      b.place(this.settings.position * b.right(), this.vertical());
    }
  }

  private savePlace(now: number): void {
    const b = this.body;
    const edge = snapRail(b, this.settings.dock);
    this.railMoving = false;
    this.rail.stop();
    if (edge) {
      const changed = this.settings.dock !== edge;
      this.settings.dock = edge;
      // The page moves the reserved lane on drop. Its previous badge coordinates are stale
      // until onPosition synchronously supplies the new layout.
      if (changed && this.dedicatedSpace) b.protectedAreas = [];
      this.rail.attach(b, edge, now);
      if (changed) this.onHaptic();
    } else {
      this.settings.dock = this.settings.gravity ? 'floor' : 'placed';
      b.release(this.settings.gravity);
      this.stillUntil = now + 2500;
    }
    this.recordPosition();
    this.onPosition(this.settings.position);
  }

  private recordPosition(): void {
    const b = this.body;
    this.settings.position = limitTo(b.x / Math.max(1, b.right()), 0, 1);
    this.settings.vertical = this.anchored() ?
      limitTo((b.y - b.top) / Math.max(1, b.bottom() - b.top), 0, 1) : 1;
  }

  private climb(dt: number, now: number): void {
    this.railMoving = false;
    if (!this.docked() || !this.settings.rail || !this.settings.roam || this.body.held || this.down ||
      this.scrolling || now < this.personalUntil || this.low || this.resting() ||
      (this.investor(now) && !!this.stage) || (this.settings.species === 'squid' && this.action === 'web') || FILE_ACTIONS.includes(this.action) ||
      ['topSlip','topLook','topStartle','topHeart'].includes(this.action)) {
      this.rail.stop();
      return;
    }
    const speed = [18, 30, 44][this.settings.energy] * (this.reading ? 0.45 : 1);
    if (this.rail.step(this.body, this.settings.dock, dt, now, speed)) {
      this.recordPosition();
    }
    this.railMoving = this.rail.moving;
  }

  // The anchor, stride and expression run on separate clocks. A new task never resets the feet.
  railPose(now: number): string {
    if (this.body.held) {
      return snapRail(this.body, this.settings.dock) === 'top' && this.dragMoved ? 'topGrip' : '';
    }
    if (!this.docked()) return '';
    if (this.settings.dock !== 'top') return 'side';
    const elapsed = now - this.rail.attachedAt;
    if (this.rail.attachedAt >= 0 && elapsed < 400) return 'topTurnIn';
    if (this.resting()) return 'topSleep';
    if (this.action === 'heart' || this.action === 'pet') return 'topHeart';
    if (this.action === 'wake' || this.action === 'startle') return 'topStartle';
    if (this.action === 'blink') return 'topBlink';
    if (this.action.startsWith('top')) return this.action;
    if (now < this.rail.turnUntil) return 'topTurn';
    return this.railMoving ? (this.settings.energy === 2 ? 'topRush' : 'topCrawl') : 'topHang';
  }

  railFrame(now: number): number {
    const count = this.settings.species === 'squid' ? 12 : 10;
    const pose = this.railPose(now);
    if (pose === 'topTurnIn') return limitTo(Math.floor((now - this.rail.attachedAt) * count / 400), 0, count - 1);
    if (pose === 'topTurn') return limitTo(Math.floor((650 + now - this.rail.turnUntil) * count / 650), 0, count - 1);
    return this.railMoving && (pose === 'side' || pose === 'topCrawl' || pose === 'topRush') ?
      Math.floor(this.rail.travel * count / (this.settings.size * 0.65)) % count : this.frame;
  }

  welcome(now: number): void {
    this.lastTouch = now;
    this.automaticUntil = 0;
    this.schedule(now);
    this.react('hello', now, 1250);
  }

  layout(width: number, floor: number, blocked: PetRect[], platforms: PetRect[], badges: PetRect[] = [],
    headerBottom: number = 60, dedicatedSpace: boolean = false): void {
    this.dedicatedSpace = dedicatedSpace;
    this.body.protectedAreas = badges;
    this.body.blocked = blocked;
    this.body.platforms = platforms;
    const initial = !this.currentAt;
    this.body.bounds(width, floor, this.settings.size, headerBottom);
    if (this.anchored()) {
      this.restorePlace();
    } else if (initial) {
      this.body.home(this.settings.position);
    }
  }

  environment(hour: number, low: boolean, charging: boolean, now: number): void {
    this.hour = hour;
    if (low) {
      this.timeline.cancel();
      this.pendingStory = '';
    }
    const changed = (!this.low && low) || (!this.charging && charging);
    this.low = low;
    this.charging = charging;
    if (changed && (this.lastEgg < 0 || now - this.lastEgg > 120000)) {
      this.react(low ? 'low' : 'charge', now, 2000);
      this.lastEgg = now;
    }
  }

  private schedule(now: number): void {
    const factor = (this.low ? 3 : 1) * (this.reading ? 2 : 1) * [3, 1.65, 1][this.settings.energy];
    this.nextIdle = now + (4000 + this.random() * 8000) * factor;
  }

  private react(action: string, now: number, duration: number): void {
    this.special = action;
    this.specialUntil = now + duration;
    this.notify();
  }

  private play(action: string, now: number, duration: number): void {
    this.personal = action;
    this.personalUntil = now + duration;
    this.lastTouch = now;
    this.notify();
  }

  // This public interface accepts no messages, tool arguments or model outputs.
  signal(kind: string, current: boolean, stage: string, count: number, unread: number, now: number): void {
    const wasBusy = this.busy;
    const wasStage = this.stage;
    this.mail = this.settings.envelope && unread > 0;
    this.busy = this.settings.work && count > 1;
    if (this.stage !== stage) {
      this.workAt = now;
    }
    this.stage = this.settings.work ? stage : '';
    if (this.busy !== wasBusy) {
      this.busySince = now;
      this.attemptedBusy = false;
    }
    if (this.mail || wasStage !== this.stage || this.busy !== wasBusy ||
      ['typing','begin','queued','done','learned','cut','stop','failed','network','timeout','expired','background'].includes(kind)) {
      this.timeline.cancel();
      this.pendingStory = '';
    }
    if (!this.settings.enabled || !this.settings.work) {
      return;
    }
    const squid = this.settings.species === 'squid';
    const finance = this.financeAction(stage);
    if (kind === 'stage' && finance && squid && this.settings.financeMode !== 'daily') {
      this.financeUntil = now + 25000;
      if (stage !== 'calcDone' || !this.lastFinance || now - this.financeStart > 1000) {
        this.lastFinance = finance;
        this.financeStart = now;
      }
    }
    if (['stop','cut','failed','expired','network','timeout'].includes(kind)) { this.lastFinance = ''; }
    if ((kind === 'fileDone' || kind === 'fileFail') && current) {
      this.react(kind, now, 1250);
    } else if (kind === 'queued' && current && squid) {
      if (this.special !== 'switch' || now >= this.specialUntil) this.react('queued', now, 850);
    } else if (kind === 'typing' && current) {
      this.lastTouch = now;
      this.react('observe', now, 550);
    } else if (kind === 'begin' && current) {
      this.lastTouch = now;
      this.react(squid && this.special === 'switch' && now < this.specialUntil ? 'switch' : 'hop', now, 450);
    } else if (kind === 'done') {
      this.lastTouch = now;
      if (this.special === 'saved' && now < this.specialUntil) {
        this.specialUntil = Math.min(now + 740, this.specialUntil);
        this.automatic = current ? 'celebrate' : (this.mail ? 'mail' : 'wave');
        this.automaticUntil = now + 1900;
      } else {
        this.react(current ? 'celebrate' : (this.mail ? 'mail' : 'wave'), now, 1450);
      }
      if (squid && current && this.canTell() && !this.stage && !this.mail && this.random() < 0.18) {
        this.requestStory('letterStory', now);
      }
    } else if (kind === 'learned') {
      this.react('saved', now, 1000);
    } else if (kind === 'stop' || kind === 'cut' || kind === 'revoked') {
      this.react(squid && kind === 'cut' ? 'switch' : 'brake', now, 720);
    } else if (kind === 'failed' || kind === 'timeout' || kind === 'expired' || kind === 'network') {
      if (kind !== 'failed' || this.special !== 'error' || now >= this.specialUntil) {
        this.react(kind === 'failed' ? 'flip' : 'error', now, 1200);
      }
    } else if ((kind === 'stage' || kind === 'attachments') && FILE_ACTIONS.includes(stage)) {
      this.react(stage, now, 1180);
    } else if (kind === 'stage' && (stage === 'read' || stage === 'web' || stage === 'history' || stage === 'note')) {
      this.react(this.working(now), now, 700);
    } else if (kind === 'read' && !this.mail && this.special === 'mail') {
      this.specialUntil = 0;
    }
  }

  private canTell(): boolean {
    return this.settings.species === 'squid' && !this.docked() && !this.down && !this.low &&
      !this.scrolling && !this.reading && !this.paused && !this.recent && !this.body.held && !this.body.hiddenEdge;
  }

  private requestStory(action: string, now: number): void {
    this.pendingStory = action;
    this.storyUntil = now + 3000;
  }

  private investor(now: number): boolean {
    return this.settings.species === 'squid' && (this.settings.financeMode === 'investor' ||
      (this.settings.financeMode === 'auto' && now < this.financeUntil && this.settings.work));
  }

  private financeAction(stage: string): string {
    switch (stage) {
      case 'annual': return 'finance_07';
      case 'abacus': return 'finance_06';
      case 'formulaCalc': return 'finance_10';
      case 'market': return 'finance_13';
      case 'accounting': return 'finance_12';
      case 'dcf': return 'finance_11';
      case 'dca': return 'finance_17';
      case 'portfolio': return 'finance_16';
      case 'risk': return 'finance_18';
      case 'backtest': return 'finance_19';
      case 'compare': return 'finance_14';
      case 'review': return 'finance_15';
      case 'calcDone': return 'finance_20';
      case 'calcMissing': return 'finance_24';
      default: return '';
    }
  }

  // This layer only changes the sprite, retaining the normal physics and gesture state.
  investorLook(now: number): string {
    if (!this.investor(now) || this.mail || this.recent || this.body.hiddenEdge) { return ''; }
    if (this.body.held) { return this.dragMoved ? 'finance_41' : 'finance_40'; }
    if (this.down) { return this.stroke ? 'finance_42' : 'finance_35'; }
    if (now < this.personalUntil) {
      if (this.personal === 'heart') { return 'finance_42'; }
      return FINANCE_IDS[34 + Math.min(4, Math.max(0, this.taps - 1))];
    }
    if (this.action === 'land' || this.action === 'bounce') { return 'finance_43'; }
    if (!this.body.grounded) { return ''; }
    if (this.lastFinance && now - this.financeStart < 1450) { return this.lastFinance; }
    if (this.stage && this.settings.work) {
      const current = this.financeAction(this.stage);
      if (current) { return current; }
      if (this.stage === 'write') { return this.docked() ? 'finance_46' : 'finance_05'; }
      if (this.stage === 'web') { return this.docked() ? 'finance_45' : 'finance_08'; }
      if (this.stage === 'think') { return 'finance_09'; }
      if (['document','paging'].includes(this.stage)) { return 'finance_48'; }
      return '';
    }
    if (this.action === 'celebrate') { return 'finance_20'; }
    if (this.action === 'hello') { return 'finance_04'; }
    if (this.railMoving || TRANSIT.includes(this.action)) { return this.docked() ? 'finance_44' : 'finance_30'; }
    if (this.resting()) { return 'finance_23'; }
    if (this.settings.financeEggs && !this.low && !this.reading && !this.scrolling && !this.stage) {
      if (!this.nextFinanceEgg) { this.nextFinanceEgg = now + 15000; }
      if (now >= this.nextFinanceEgg) {
        this.eggId = 21 + (this.eggId - 20 + Math.floor(this.random() * 13)) % 14;
        this.financeEggUntil = now + 4000;
        this.nextFinanceEgg = now + 60000 + this.random() * 40000;
      }
      if (now < this.financeEggUntil) { return FINANCE_IDS[this.eggId - 1]; }
    }
    if (this.docked()) { return this.settings.position > 0.9 ? 'finance_47' : 'finance_02'; }
    return this.low ? 'finance_03' : 'finance_01';
  }

  investorFrame(now: number): number {
    return Math.floor(Math.max(0, now - Math.max(this.since, this.financeStart)) / (this.low ? 200 : 100)) % 40;
  }

  private working(now: number): string {
    if (FILE_ACTIONS.includes(this.stage)) { return this.stage; }
    switch (this.stage) {
      case 'history': return 'history';
      case 'read': return 'read';
      case 'web': return 'web';
      case 'note': return 'note';
      case 'write': return this.busy ? 'busy' : 'keyboard';
      case 'suspended': return 'wait';
      case 'saving': return 'wait';
      default:
        if (now - this.workAt > 30000) {
          return 'watch';
        }
        return now - this.workAt > 10000 ? 'pace' : 'think';
    }
  }

  press(x: number, y: number, now: number, gripX: number = x - this.body.x, gripY: number = y - this.body.y): void {
    this.timeline.cancel();
    this.pendingStory = '';
    this.rail.stop();
    this.down = true;
    this.railMoving = false;
    this.wasSleeping = SLEEP.includes(this.action);
    this.pressed = now;
    this.touchX = x;
    this.gripX = gripX;
    this.gripY = gripY;
    this.xLast = x;
    this.touchY = y;
    this.yLast = y;
    this.reversals = 0;
    this.stroke = false;
    this.dragMoved = false;
    this.lastTouch = now;
    this.returning = false;
    this.onWall = false;
    this.automaticUntil = 0;
    this.notify();
  }

  move(x: number, y: number, now: number): void {
    if (!this.down) {
      return;
    }
    const dx = x - this.touchX;
    const dy = y - this.touchY;
    if (Math.abs(x - this.xLast) >= 2) {
      const direction = x < this.xLast ? -1 : 1;
      if (direction !== this.direction) {
        this.reversals++;
      }
      this.direction = direction;
    }
    this.xLast = x;
    this.yLast = y;
    this.lastTouch = now;
    if (!this.body.held && Math.abs(dx) < this.body.size * 0.6 && Math.abs(dy) < 14 &&
      this.reversals >= 2 && now - this.pressed >= 60) {
      this.stroke = true;
      this.play('pet', now, 1000);
    }
    if (this.stroke && Math.abs(dx) <= this.body.size && Math.abs(dy) <= 24) {
      const next = limitTo(this.body.x + this.direction * 1.5, 0, this.body.right());
      if (!this.anchored() && this.body.safe(next, this.body.y)) {
        this.body.x = next;
      }
      return;
    }
    if (!this.body.held && (Math.abs(dy) >= 6 || Math.abs(dx) >= 16 ||
      (Math.hypot(dx, dy) >= 6 && now - this.pressed >= 90))) {
      this.pickup();
    }
    if (this.body.held) {
      this.body.drag(x, y);
      this.dragMoved = this.dragMoved || Math.hypot(dx, dy) >= 6;
    }
  }

  private pickup(): void {
    this.stroke = false;
    this.body.grab(this.body.x + this.gripX, this.body.y + this.gripY);
    this.onHaptic();
  }

  release(now: number): void {
    if (!this.down) {
      return;
    }
    this.down = false;
    if (!this.stroke && !this.body.held && Math.hypot(this.xLast - this.touchX, this.yLast - this.touchY) >= 6) {
      this.pickup();
      this.body.drag(this.xLast, this.yLast);
    }
    if (this.body.held) {
      if (!this.dragMoved && Math.hypot(this.xLast - this.touchX, this.yLast - this.touchY) < 6) {
        this.cancelTouch(now);
      } else {
        this.savePlace(now);
      }
      this.personalUntil = 0;
      this.specialUntil = 0;
      this.automaticUntil = 0;
      this.dizzyUntil = 0;
      this.compressUntil = 0;
      this.lastTouch = now;
    } else if (this.stroke) {
      this.play('heart', now, 1100);
      this.onHaptic();
    } else {
      this.tap(now);
    }
    this.stroke = false;
    this.schedule(now);
  }

  cancelTouch(now: number = this.currentAt): void {
    this.currentAt = now;
    this.down = false;
    this.stroke = false;
    if (this.body.held) {
      this.body.release();
      if (this.anchored()) {
        this.restorePlace();
      } else {
        this.body.home(this.settings.position);
      }
    }
  }

  tap(now: number): void {
    this.onHaptic();
    this.taps = now - this.lastTap < 900 ? this.taps + 1 : 1;
    this.lastTap = now;
    if (this.wasSleeping || SLEEP.includes(this.action)) {
      this.wasSleeping = false;
      this.play('wake', now, 870);
    } else if (this.settings.species === 'squid') {
      if (this.taps >= 5) {
        this.taps = 0;
        if (this.canTell() && !this.stage && !this.mail) {
          this.personalUntil = 0;
          this.specialUntil = 0;
          this.timeline.start('inkStory', now, true);
        } else {
          this.play('splat', now, 1250);
        }
      } else if (this.taps >= 2) {
        this.play(this.taps === 2 ? 'double' : this.taps === 3 ? 'annoyed' : 'warn', now, 960);
      } else {
        this.play(SQUID_TOUCH[Math.floor(this.random() * SQUID_TOUCH.length)], now, 1100);
      }
    } else if (this.taps >= 5) {
      this.taps = 0;
      this.play('angry', now, 800);
      this.automatic = 'flee';
      this.automaticUntil = now + 2130;
      this.target = this.body.x < this.body.right() / 2 ? this.body.right() : 0;
      this.returning = true;
    } else if (this.taps >= 3) {
      this.play('annoyed', now, 940);
    } else {
      const choices = ['curious','wave','shy','heart','dance','clash'];
      this.play(choices[Math.floor(this.random() * choices.length)], now, 1150);
    }
    this.schedule(now);
  }

  windowPause(now: number): void {
    if (this.settings.enabled && this.settings.recent && !this.recent) {
      this.cancelTouch();
      this.timeline.cancel();
      this.rail.stop();
      this.poseBefore = this.body.x;
      this.recent = true;
      this.recentPose = this.mail ? 'mail' : this.stage ? 'busy' : SLEEP.includes(this.action) ? 'sleep' : 'edge';
      this.action = 'edge';
      this.frame = 0;
      this.currentAt = now;
      this.notify();
    }
  }

  windowResume(now: number): void {
    if (this.recent) {
      this.recent = false;
      this.body.home(this.settings.position);
      this.body.x = limitTo(this.poseBefore, 0, this.body.right());
      if (this.anchored()) {
        this.restorePlace();
      } else if (this.settings.physics && !this.reading && !this.body.blocked.length) {
        this.body.y = this.body.top;
        this.body.jump(0);
      } else {
        this.react('hop', now, 460);
      }
    }
    this.currentAt = now;
    this.notify();
  }

  private idle(now: number): string {
    if (this.returning && now >= this.automaticUntil) {
      this.returning = false;
      this.automatic = 'return';
      this.automaticUntil = now + 2400;
      this.target = this.settings.position * this.body.right();
    }
    if (this.automaticUntil > now) {
      return this.automatic;
    }
    const squid = this.settings.species === 'squid';
    if (now - this.lastTouch >= 90000) {
      if (this.canTell() && now - this.lastTouch >= 112000 && now >= this.nextDream) {
        this.nextDream = now + 180000;
        if (this.timeline.start('crabStory', now)) return 'crabStory';
      }
      return (this.hour >= 23 || this.hour < 6) ? 'night' : (Math.floor(now / 6000) % 4 === 1 ? 'bubbles' : 'sleep');
    }
    if (now >= this.nextIdle) {
      const roaming = !this.anchored() && this.settings.roam && !this.low && !this.reading && !this.scrolling;
      if (this.canTell() && this.settings.roam && this.random() < 0.10) {
        this.schedule(now);
        const scene = this.random() < 0.5 ? 'mathStory' : 'bookStory';
        if (this.timeline.start(scene, now)) return scene;
      }
      const moving = roaming && this.random() < [0.12, 0.32, 0.54][this.settings.energy];
      let pool: string[] = moving ? MOBILE : CALM;
      if (this.settings.dock === 'top') {
        pool = ['topLook','topBlink','blink','topHeart','topStartle'];
        if (this.settings.roam && this.settings.rail && !this.reading && !this.scrolling && !this.low &&
          now - this.lastRailTrick >= 120000) pool.push('topSlip');
      } else if (squid && !this.docked()) {
        pool = moving ? MOBILE.concat(SQUID_TRAVEL) : CALM.concat(SQUID_CALM);
        if (!moving) {
          pool.push(this.hour >= 19 || this.hour < 6 ? 'lantern' : 'sun');
          if (this.charging) pool.push('spark');
        }
      }
      let index = Math.floor(this.random() * pool.length);
      if (this.lastIdle === pool[index]) {
        index = (index + 1) % pool.length;
      }
      this.automatic = pool[index];
      if (this.automatic === 'topSlip') this.lastRailTrick = now;
      this.lastIdle = this.automatic;
      this.automaticUntil = now + 1250 + this.random() * 1700;
      this.target = this.random() * this.body.right();
      if (this.automatic === 'climb') {
        this.target = this.body.x > this.body.right() / 2 ? this.body.right() : 0;
      }
      if (this.automatic === 'hop' && this.settings.physics &&
        this.body.safe(this.body.x, this.body.y - 54) && this.body.safe(this.body.x, this.body.y - 27)) {
        this.body.jump(430, this.target - this.body.x);
      }
      this.schedule(now);
      return this.automatic;
    }
    return 'idle';
  }

  private choose(now: number): string {
    if (this.body.held) {
      return this.dragMoved && now - this.lastTouch < 230 ? 'swing' : 'held';
    }
    if (this.down) {
      return this.stroke ? 'pet' : 'curious';
    }
    if (now < this.personalUntil) {
      return this.personal;
    }
    if (now < this.dizzyUntil) {
      return 'dizzy';
    }
    if (now < this.compressUntil) {
      return this.body.grounded ? 'land' : 'bounce';
    }
    if (!this.body.grounded) {
      return this.body.vy < 0 ? 'hop' : 'fall';
    }
    if (this.body.hiddenEdge) {
      return 'peek';
    }
    if (now < this.specialUntil) {
      return this.special;
    }
    if (now < this.automaticUntil && ['celebrate','mail','flee','return'].includes(this.automatic)) {
      return this.automatic;
    }
    if (!this.canTell() || this.mail || (this.stage && (this.stage !== 'write' || !this.busy))) {
      this.timeline.cancel();
      this.pendingStory = '';
    } else if (this.timeline.active(now)) {
      return this.timeline.action;
    } else if (this.pendingStory) {
      const scene = this.pendingStory;
      this.pendingStory = '';
      if (!this.stage && now <= this.storyUntil && this.timeline.start(scene, now)) return scene;
    } else if (this.stage === 'write' && this.busy && !this.attemptedBusy && now - this.busySince >= 4200) {
      this.attemptedBusy = true;
      if (this.timeline.start('busyStory', now)) return 'busyStory';
    }
    if (this.stage && this.settings.work) {
      return this.working(now);
    }
    if (this.mail) {
      return 'mail';
    }
    return this.idle(now);
  }

  private walk(dt: number): void {
    const b = this.body;
    if (!b.grounded || b.held || b.hiddenEdge || this.currentAt < this.stillUntil) {
      return;
    }
    if (this.anchored()) {
      return;
    }
    if (!TRANSIT.includes(this.action) || this.reading || this.scrolling || this.low ||
      (!this.settings.roam && this.action !== 'return')) {
      if (this.onWall) {
        this.onWall = false;
        b.jump(0);
      }
      return;
    }
    if (this.action === 'pace') {
      const home = this.settings.position * b.right();
      const left = Math.max(0, home - b.size * 0.7);
      const right = Math.min(b.right(), home + b.size * 0.9);
      if (b.x >= right - 1) {
        this.drift = -1;
      } else if (b.x <= left + 1) {
        this.drift = 1;
      }
      this.target = this.drift === 1 ? right : left;
    }
    const distance = this.target - b.x;
    const speed: number = this.action === 'flee' || this.action === 'run' ? 320 :
      (this.action === 'sneak' ? 38 : this.action === 'pace' ? 55 : 145);
    const x = limitTo(b.x + limitTo(distance, -speed * dt, speed * dt), 0, b.right());
    if (b.safe(x, b.y)) {
      b.x = x;
    }
    if (Math.abs(distance) > 1) {
      this.mirror = distance < 0;
    }
    if (this.action === 'climb' && Math.abs(distance) < 2) {
      const next = Math.max(b.top, b.y - 92 * dt);
      if (b.safe(b.x, next)) {
        this.onWall = true;
        b.y = next;
      }
    }
  }

  tick(now: number): void {
    if (this.paused || !this.settings.enabled || this.recent) {
      this.railMoving = false;
      this.currentAt = now;
      return;
    }
    const dt = this.currentAt ? limitTo((now - this.currentAt) / 1000, 0, 1 / 15) : 0;
    this.currentAt = now;
    if (this.down && !this.stroke && !this.body.held && now - this.pressed >= 250) {
      this.pickup();
      this.body.drag(this.xLast, this.yLast);
    }
    this.body.advance(this.down ? 0 : dt);
    if (this.body.impact >= 720) {
      this.dizzyUntil = now + 1200;
      this.onHaptic();
    } else if (this.body.landed) {
      this.compressUntil = now + 145;
      if (this.body.grounded) {
        if (this.canTell() && !this.stage && !this.mail && this.random() < 0.22) {
          this.requestStory('fallStory', now);
        }
        this.settings.position = limitTo(this.body.x / Math.max(1, this.body.right()), 0, 1);
        this.onPosition(this.settings.position);
      }
    }
    const action = this.choose(now);
    if (this.action !== action || !this.since) {
      this.action = action;
      this.since = now;
      if (!TRANSIT.includes(action)) {
        this.mirror = false;
      }
    }
    this.walk(dt);
    this.climb(dt, now);
    const fps = this.low || SLEEP.includes(this.action) ? 4 : this.settings.energy === 2 ? 12 : 8;
    const elapsed = now - (STORIES.includes(action) ? this.timeline.since : this.since);
    this.frame = motionFrame(this.settings.species, action, elapsed, fps);
    this.behavior.update(action, now);
  }

  moving(): boolean {
    return !this.paused && !this.recent && this.settings.enabled &&
      (this.down || this.railMoving || (this.docked() && this.rail.attachedAt >= 0 &&
        this.currentAt < this.rail.attachedAt + 400) || !this.body.grounded || (!this.anchored() && TRANSIT.includes(this.action)));
  }

  resting(): boolean {
    return SLEEP.includes(this.action);
  }
}

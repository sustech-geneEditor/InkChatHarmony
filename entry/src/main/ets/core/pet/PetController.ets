import { PetPhysics, PetRect, limitTo } from './PetPhysics';
import { PetPreferences, cleanPreferences } from './PetPreferences';

const CALM = ['blink','tilt','stare','wave','scratch','lie','bubbles','stretch','yawn','clash','curious','shy','dance','peek'];
const MOBILE = ['walk','run','hop','spin','climb','sneak','hide','dance','walk','hop'];
const SLEEP = ['sleep','night','bubbles'];
const TRANSIT = ['walk','run','sneak','return','flee','pace','climb'];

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
  private railWait: number = 0;
  private stillUntil: number = 0;
  private railDirection: number = -1;
  railMoving: boolean = false;

  constructor(random: () => number = Math.random) {
    this.random = random;
  }

  configure(prefs: PetPreferences, now: number, reset: boolean = false): void {
    this.settings = cleanPreferences(prefs);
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
    return this.settings.dock === 'left' || this.settings.dock === 'right';
  }

  anchored(): boolean {
    return this.settings.dock !== 'floor';
  }

  private vertical(): number {
    const b = this.body;
    return b.top + this.settings.vertical * Math.max(0, b.bottom() - b.top);
  }

  private sideX(): number {
    return this.settings.dock === 'left' ? 0 : this.body.right();
  }

  private avoidBadge(y: number): number {
    const b = this.body;
    const x = this.sideX();
    const target = limitTo(y, b.top, b.bottom());
    const areas = b.protectedAreas;
    if (!areas.some((r: PetRect): boolean => r.overlaps(x, target, b.size))) {
      return target;
    }
    // Test all boundaries together. Adjacent badges may occupy the same gap.
    const positions: number[] = [b.top, b.bottom()];
    areas.forEach((r: PetRect) => { positions.push(r.y - b.size, r.y + r.height); });
    let best = b.bottom();
    let distance = Number.POSITIVE_INFINITY;
    positions.forEach((p: number) => {
      if (p >= b.top && p <= b.bottom() && Math.abs(target - p) < distance &&
        !areas.some((r: PetRect): boolean => r.overlaps(x, p, b.size))) {
        best = p;
        distance = Math.abs(target - p);
      }
    });
    return best;
  }

  private restorePlace(): void {
    if (!this.body.held && this.anchored()) {
      const side = this.docked();
      const y = side ? this.avoidBadge(this.vertical()) : this.vertical();
      this.body.place(side ? this.sideX() : this.settings.position * this.body.right(), y, !side);
    }
  }

  private savePlace(now: number): void {
    const b = this.body;
    const snap = 10;
    if (b.x <= snap || b.right() - b.x <= snap) {
      this.settings.dock = b.x <= snap ? 'left' : 'right';
      b.place(this.sideX(), this.avoidBadge(b.y), false);
    } else {
      this.settings.dock = this.settings.gravity ? 'floor' : 'placed';
      b.release(this.settings.gravity);
      this.stillUntil = now + 2500;
    }
    this.recordPosition();
    this.railMoving = false;
    this.railWait = now + 1200;
    this.railDirection = b.y < (b.top + b.bottom()) * 0.5 ? 1 : -1;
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
      now < this.railWait || this.scrolling || now < this.personalUntil || this.low || this.resting()) {
      return;
    }
    const b = this.body;
    const speed = [18, 30, 44][this.settings.energy] * (this.reading ? 0.45 : 1);
    // Start gently after gripping the side or turning around. Idle time is never travel time.
    const movingTime = Math.max(0, (now - this.railWait) / 1000);
    const ramp = Math.min(1, movingTime / 0.24);
    const next = b.y + this.railDirection * Math.min(dt, movingTime) * speed * ramp;
    if (b.bottom() <= b.top || dt <= 0) {
      return;
    }
    if ((this.railDirection < 0 && next <= b.top) || (this.railDirection > 0 && next >= b.bottom()) ||
      b.protectedAreas.some((r: PetRect): boolean => r.overlaps(this.sideX(), next, b.size))) {
      this.railDirection *= -1;
      this.railWait = now + 650;
      return;
    }
    b.y = next;
    b.x = this.sideX();
    this.recordPosition();
    this.railMoving = true;
  }

  welcome(now: number): void {
    this.lastTouch = now;
    this.automaticUntil = 0;
    this.schedule(now);
    this.react('hello', now, 1250);
  }

  layout(width: number, floor: number, blocked: PetRect[], platforms: PetRect[], badges: PetRect[] = []): void {
    this.body.protectedAreas = badges;
    this.body.blocked = blocked;
    this.body.platforms = platforms;
    const initial = !this.currentAt;
    this.body.bounds(width, floor, this.settings.size);
    if (this.anchored()) {
      this.restorePlace();
    } else if (initial) {
      this.body.home(this.settings.position);
    }
  }

  environment(hour: number, low: boolean, charging: boolean, now: number): void {
    this.hour = hour;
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
    this.mail = this.settings.envelope && unread > 0;
    this.busy = this.settings.work && count > 1;
    if (this.stage !== stage) {
      this.workAt = now;
    }
    this.stage = this.settings.work ? stage : '';
    if (!this.settings.enabled || !this.settings.work) {
      return;
    }
    if (kind === 'typing' && current) {
      this.lastTouch = now;
      this.react('observe', now, 550);
    } else if (kind === 'begin' && current) {
      this.lastTouch = now;
      this.react('hop', now, 450);
    } else if (kind === 'done') {
      this.lastTouch = now;
      if (this.special === 'saved' && now < this.specialUntil) {
        this.specialUntil = Math.min(now + 740, this.specialUntil);
        this.automatic = current ? 'celebrate' : (this.mail ? 'mail' : 'wave');
        this.automaticUntil = now + 1900;
      } else {
        this.react(current ? 'celebrate' : (this.mail ? 'mail' : 'wave'), now, 1450);
      }
    } else if (kind === 'learned') {
      this.react('saved', now, 1000);
    } else if (kind === 'stop' || kind === 'cut' || kind === 'revoked') {
      this.react('brake', now, 720);
    } else if (kind === 'failed' || kind === 'timeout' || kind === 'expired' || kind === 'network') {
      if (kind !== 'failed' || this.special !== 'error' || now >= this.specialUntil) {
        this.react(kind === 'failed' ? 'flip' : 'error', now, 1200);
      }
    } else if (kind === 'stage' && (stage === 'read' || stage === 'web' || stage === 'history' || stage === 'note')) {
      this.react(this.working(now), now, 700);
    } else if (kind === 'read' && !this.mail && this.special === 'mail') {
      this.specialUntil = 0;
    }
  }

  private working(now: number): string {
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
        this.cancelTouch();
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

  cancelTouch(): void {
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
    if (now - this.lastTouch >= 90000) {
      return (this.hour >= 23 || this.hour < 6) ? 'night' : (Math.floor(now / 6000) % 4 === 1 ? 'bubbles' : 'sleep');
    }
    if (now >= this.nextIdle) {
      const roaming = !this.anchored() && this.settings.roam && !this.low && !this.reading && !this.scrolling;
      const pool = roaming && this.random() < [0.12, 0.32, 0.54][this.settings.energy] ? MOBILE : CALM;
      let index = Math.floor(this.random() * pool.length);
      if (this.lastIdle === pool[index]) {
        index = (index + 1) % pool.length;
      }
      this.automatic = pool[index];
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
    this.frame = Math.floor(Math.max(0, now - this.since) * fps / 1000) % 10;
  }

  moving(): boolean {
    return !this.paused && !this.recent && this.settings.enabled &&
      (this.down || this.railMoving || !this.body.grounded || (!this.anchored() && TRANSIT.includes(this.action)));
  }

  resting(): boolean {
    return SLEEP.includes(this.action);
  }
}

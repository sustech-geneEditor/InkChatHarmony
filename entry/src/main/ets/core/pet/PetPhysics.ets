export const PET_GRAVITY = 1800;
export const PET_HORIZONTAL_LIMIT = 1600;
export const PET_VERTICAL_LIMIT = 1800;
export const PET_BOUNCE = 0.42;
export const PET_WALL = 0.55;
const STEP = 1 / 120;
// Manual releases start at rest. Cap the first bounce at 9 vp, even from the top.
const DROP_BOUNCE = 0.18;
const DROP_REBOUND_LIMIT = 180;

export function limitTo(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

export class PetRect {
  x: number;
  y: number;
  width: number;
  height: number;
  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }

  overlaps(x: number, y: number, size: number): boolean {
    return x < this.x + this.width && x + size > this.x && y < this.y + this.height && y + size > this.y;
  }
}

export class PetPhysics {
  x: number = 24;
  y: number = 480;
  vx: number = 0;
  vy: number = 0;
  floor: number = 640;
  width: number = 360;
  size: number = 72;
  top: number = 60;
  grounded: boolean = true;
  held: boolean = false;
  hiddenEdge: boolean = false;
  avoid: boolean = true;
  landed: boolean = false;
  impact: number = 0;
  platforms: PetRect[] = [];
  blocked: PetRect[] = [];
  // A direct manipulation ends at the finger, never with an inferred velocity.
  placed: boolean = false;
  dropping: boolean = false;
  protectedAreas: PetRect[] = [];
  private carry: number = 0;
  private grabbedX: number = 0;
  private grabbedY: number = 0;

  bounds(width: number, floor: number, size: number, headerBottom: number = this.top): void {
    this.width = Math.max(1, width);
    this.size = size;
    this.floor = Math.max(0, floor);
    this.top = limitTo(headerBottom, 0, Math.max(0, floor - size));
    this.x = limitTo(this.x, 0, this.right());
    this.y = limitTo(this.y, this.top, this.bottom());
    if (!this.held && this.grounded) {
      if (!this.placed) {
        this.y = this.bottom();
        this.settle();
      }
    }
  }

  right(): number {
    return Math.max(0, this.width - this.size);
  }

  bottom(): number {
    return Math.max(0, this.floor - this.size);
  }

  home(ratio: number = 0.12): void {
    this.x = Math.round(this.right() * limitTo(ratio, 0, 1));
    this.y = this.bottom();
    this.vx = 0;
    this.vy = 0;
    this.held = false;
    this.grounded = true;
    this.carry = 0;
    this.placed = false;
    this.dropping = false;
    this.settle();
  }

  safe(x: number, y: number): boolean {
    if (y < this.top || y > this.bottom() || x < 0 || x > this.right() || this.floor < this.size) {
      return false;
    }
    if (this.protectedAreas.some((r: PetRect): boolean => r.overlaps(x, y, this.size))) {
      return false;
    }
    return !this.avoid || !this.blocked.some((r: PetRect): boolean => r.overlaps(x, y, this.size));
  }

  floorAt(x: number, before: number, after: number): number {
    let floor = this.floor;
    this.platforms.forEach((platform: PetRect) => {
      const px = x + this.size * 0.5;
      if (px >= platform.x && px <= platform.x + platform.width &&
        before <= platform.y && after >= platform.y && platform.y < floor &&
        this.safe(x, platform.y - this.size)) {
        floor = platform.y;
      }
    });
    return floor;
  }

  settle(): void {
    this.hiddenEdge = false;
    if (!this.grounded || this.held || this.safe(this.x, this.y)) {
      return;
    }
    const start = this.x;
    const stride = Math.max(4, Math.floor(this.size / 6));
    for (let d = 0; d <= this.width + stride; d += stride) {
      const left = limitTo(start - d, 0, this.right());
      const right = limitTo(start + d, 0, this.right());
      if (this.safe(left, this.bottom()) || this.safe(right, this.bottom())) {
        this.x = this.safe(left, this.bottom()) ? left : right;
        this.y = this.bottom();
        return;
      }
    }
    this.hiddenEdge = true;
    this.x = start < this.width / 2 ? -this.size * 0.70 : this.width - this.size * 0.30;
    this.y = this.bottom();
  }

  private closest(x: number, y: number): void {
    if (this.safe(x, y)) {
      this.x = x;
      this.y = y;
      return;
    }
    // Project onto the nearest free boundary. A drag near a control should
    // nudge by a few pixels, not jump back to the composer.
    const xs: number[] = [x, 0, this.right()];
    const ys: number[] = [y, this.top, this.bottom()];
    const rects = this.avoid ? this.blocked.concat(this.protectedAreas) : this.protectedAreas;
    rects.forEach((r: PetRect) => {
      xs.push(limitTo(r.x - this.size, 0, this.right()), limitTo(r.x + r.width, 0, this.right()));
      ys.push(limitTo(r.y - this.size, this.top, this.bottom()), limitTo(r.y + r.height, this.top, this.bottom()));
    });
    let best = Number.POSITIVE_INFINITY;
    for (let j = 0; j < ys.length; j++) {
      for (let i = 0; i < xs.length; i++) {
        const distance = (xs[i] - x) * (xs[i] - x) + (ys[j] - y) * (ys[j] - y);
        if (distance < best && this.safe(xs[i], ys[j])) {
          this.x = xs[i];
          this.y = ys[j];
          best = distance;
        }
      }
    }
    if (!Number.isFinite(best)) {
      this.settle();
    }
  }

  place(x: number, y: number, check: boolean = true): void {
    this.grounded = true;
    this.held = false;
    this.hiddenEdge = false;
    this.placed = true;
    this.dropping = false;
    this.vx = 0;
    this.vy = 0;
    this.carry = 0;
    this.impact = 0;
    this.landed = false;
    this.x = limitTo(x, 0, this.right());
    this.y = limitTo(y, this.top, this.bottom());
    if (check) {
      this.closest(this.x, this.y);
    }
  }

  grab(x: number, y: number): void {
    this.held = true;
    this.grounded = false;
    this.hiddenEdge = false;
    this.vx = 0;
    this.vy = 0;
    this.grabbedX = x - this.x;
    this.grabbedY = y - this.y;
    this.placed = false;
    this.dropping = false;
    this.carry = 0;
  }

  drag(x: number, y: number): void {
    if (!this.held) {
      return;
    }
    this.x = limitTo(x - this.grabbedX, 0, this.right());
    this.y = limitTo(y - this.grabbedY, this.top, this.bottom());
  }

  release(gravity: boolean = false): void {
    if (!this.held) {
      return;
    }
    if (!gravity) {
      this.place(this.x, this.y);
      return;
    }
    // Drop straight to the composer. Chat rows and memory badges cannot catch a manual drop.
    this.jump(0, 0);
    this.dropping = this.y < this.bottom();
    if (!this.dropping) {
      this.grounded = true;
      this.settle();
    }
  }

  jump(speed: number = 420, vx: number = 0): void {
    this.placed = false;
    this.dropping = false;
    this.held = false;
    this.grounded = false;
    this.hiddenEdge = false;
    this.vy = -limitTo(speed, 0, PET_VERTICAL_LIMIT);
    this.vx = limitTo(vx, -PET_HORIZONTAL_LIMIT, PET_HORIZONTAL_LIMIT);
    this.carry = 0;
  }

  advance(seconds: number): void {
    this.impact = 0;
    this.landed = false;
    if (this.held || this.grounded || !Number.isFinite(seconds)) {
      return;
    }
    this.carry += limitTo(seconds, 0, STEP * 8);
    let steps = 0;
    while (this.carry >= STEP && steps < 8 && !this.grounded) {
      this.carry -= STEP;
      steps++;
      this.vy = Math.min(PET_VERTICAL_LIMIT, this.vy + PET_GRAVITY * STEP);
      this.x += this.vx * STEP;
      if (this.x < 0 || this.x > this.right()) {
        this.impact = Math.max(this.impact, Math.abs(this.vx));
        this.x = limitTo(this.x, 0, this.right());
        this.vx = -this.vx * PET_WALL;
      }
      const before = this.y + this.size;
      this.y += this.vy * STEP;
      if (this.y < this.top) {
        this.y = this.top;
        this.vy = Math.abs(this.vy) * PET_WALL;
      }
      const floor = this.dropping ? this.floor : this.floorAt(this.x, before, this.y + this.size);
      if (this.vy >= 0 && this.y + this.size >= floor) {
        this.y = Math.max(0, floor - this.size);
        this.landed = true;
        this.vy = this.dropping ? -Math.min(DROP_REBOUND_LIMIT, this.vy * DROP_BOUNCE) : -this.vy * PET_BOUNCE;
        this.vx *= 0.75;
        if (Math.abs(this.vy) < 70) {
          this.vy = 0;
          this.vx = 0;
          this.grounded = true;
          this.dropping = false;
          this.settle();
        }
      }
    }
  }
}

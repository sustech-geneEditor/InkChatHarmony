import { PetPhysics, PetRect, limitTo } from './PetPhysics';

const SNAP_DISTANCE: number = 10;
const CORNER_TOLERANCE: number = 2;

export function onRail(dock: string): boolean {
  return dock === 'top' || dock === 'left' || dock === 'right';
}

// Snap the sprite's edge, not the finger. A tie keeps the user's existing rail.
export function snapRail(body: PetPhysics, previous: string): string {
  const horizontal = body.x <= body.right() / 2 ? 'left' : 'right';
  const dx = Math.min(body.x, body.right() - body.x);
  const dy = body.y - body.top;
  if (dx > SNAP_DISTANCE && dy > SNAP_DISTANCE) {
    return '';
  }
  if (dx <= SNAP_DISTANCE && dy <= SNAP_DISTANCE && Math.abs(dx - dy) <= CORNER_TOLERANCE &&
    (previous === 'top' || previous === horizontal)) {
    return previous;
  }
  return dy < dx ? 'top' : horizontal;
}

// Each edge is a separate 1D path. A corner reverses velocity, never changes the dock.
export class PetRail {
  direction: number = 1;
  moving: boolean = false;
  attachedAt: number = -1;
  turnUntil: number = 0;
  travel: number = 0;
  private startAt: number = 0;
  private ramp: number = 0;

  private axis(b: PetPhysics, edge: string): number {
    return edge === 'top' ? b.x : b.y;
  }

  private minimum(b: PetPhysics, edge: string): number {
    return edge === 'top' ? 0 : b.top;
  }

  private maximum(b: PetPhysics, edge: string): number {
    return edge === 'top' ? b.right() : b.bottom();
  }

  private conflicts(b: PetPhysics, edge: string, value: number): boolean {
    const x = edge === 'top' ? value : edge === 'left' ? 0 : b.right();
    const y = edge === 'top' ? b.top : value;
    return b.protectedAreas.some((area: PetRect): boolean => area.overlaps(x, y, b.size));
  }

  place(b: PetPhysics, edge: string, requested: number): void {
    const min = this.minimum(b, edge);
    const max = this.maximum(b, edge);
    let at = limitTo(requested, min, max);
    let blocked = this.conflicts(b, edge, at);
    if (blocked) {
      // Evaluate all candidates together so adjacent badges cannot push the pet back and forth.
      const options: number[] = [min, max];
      b.protectedAreas.forEach((rect: PetRect) => {
        if (edge === 'top') {
          options.push(rect.x - b.size, rect.x + rect.width);
        } else {
          options.push(rect.y - b.size, rect.y + rect.height);
        }
      });
      let distance = Number.POSITIVE_INFINITY;
      options.forEach((p: number) => {
        if (p >= min && p <= max && Math.abs(requested - p) < distance && !this.conflicts(b, edge, p)) {
          at = p;
          blocked = false;
          distance = Math.abs(requested - p);
        }
      });
    }
    b.place(edge === 'top' ? at : edge === 'left' ? 0 : b.right(), edge === 'top' ? b.top : at, false);
    b.hiddenEdge = blocked;
  }

  attach(b: PetPhysics, edge: string, now: number, animate: boolean = true): void {
    this.place(b, edge, this.axis(b, edge));
    this.direction = this.axis(b, edge) <= (this.minimum(b, edge) + this.maximum(b, edge)) / 2 ? 1 : -1;
    this.attachedAt = animate ? now : -1;
    this.startAt = now + 1200;
    this.turnUntil = 0;
    this.travel = 0;
    this.stop();
  }

  stop(): void {
    this.moving = false;
    this.ramp = 0;
  }

  step(b: PetPhysics, edge: string, seconds: number, now: number, speed: number): boolean {
    const lo = this.minimum(b, edge);
    const hi = this.maximum(b, edge);
    const dt = Math.min(seconds, (now - this.startAt) / 1000);
    if (hi <= lo || dt <= 0 || b.hiddenEdge) {
      this.stop();
      return false;
    }
    this.ramp = Math.min(1, this.ramp + dt / 0.24);
    const current = this.axis(b, edge);
    const goal = current + this.direction * dt * speed * this.ramp;
    let next = limitTo(goal, lo, hi);
    const blocked = this.conflicts(b, edge, next);
    if (blocked) {
      next = current;
    }
    if (edge === 'top') {
      b.x = next;
      b.y = b.top;
    } else {
      b.x = edge === 'left' ? 0 : b.right();
      b.y = next;
    }
    this.travel += Math.abs(next - current);
    if (blocked || goal <= lo || goal >= hi) {
      this.direction *= -1;
      this.turnUntil = now + 650;
      this.startAt = this.turnUntil;
      this.stop();
    } else {
      this.moving = true;
    }
    return current !== next;
  }
}

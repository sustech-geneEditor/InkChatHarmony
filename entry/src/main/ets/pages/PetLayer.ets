import { displaySync } from '@kit.ArkGraphics2D';
import { batteryInfo } from '@kit.BasicServicesKit';
import { PetController } from '../core/pet/PetController';
import { PetRect, limitTo } from '../core/pet/PetPhysics';
import { drawPet, drawRail, PET_COLORS, PetFrame } from '../core/pet/PetSprites';
import { pulse } from './Haptics';

export class PetLayout {
  width: number = 0;
  floor: number = 0;
  blocked: PetRect[] = [];
  badges: PetRect[] = [];
  platforms: PetRect[] = [];
  scrolling: boolean = false;
  reading: boolean = false;
}

// Paint horizontal runs at integer device-pixel boundaries. No filtered bitmap resize.
function paintPet(ctx: CanvasRenderingContext2D, grid: PetFrame, size: number, mirror: boolean, density: number): void {
  ctx.clearRect(0, 0, size, size);
  const edges: number[] = [];
  for (let x = 0; x <= 24; x++) {
    edges.push(Math.round(size * density * x / 24) / density);
  }
  for (let y = 0; y < 24; y++) {
    let i = 0;
    while (i < 24) {
      const color = grid.cells[24 * y + i];
      let end = i + 1;
      while (end < 24 && grid.cells[24 * y + end] === color) {
        end++;
      }
      if (color) {
        const left = mirror ? 24 - end : i;
        const right = mirror ? 24 - i : end;
        ctx.fillStyle = PET_COLORS[color];
        ctx.fillRect(edges[left], edges[y], edges[right] - edges[left], edges[y + 1] - edges[y]);
      }
      i = end;
    }
  }
}

function edgeFrame(pose: string): PetFrame {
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

@Component
export struct PetLayer {
  controller: PetController = new PetController();
  @Prop @Watch('layoutChanged') field: PetLayout = new PetLayout();
  @Prop @Watch('layoutChanged') petSize: number = 72;
  onEnvelope: () => void = () => {};
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(false));
  private sync?: displaySync.DisplaySync;
  private running: boolean = false;
  private interval: number = -1;
  private lastDraw: string = '';
  private measuring: number = 0;
  private alive: boolean = false;
  private ready: boolean = false;
  private density: number = 1;
  private envelopeTap: boolean = false;
  private finger: number = -1;
  private offsetX: number = 0;
  private offsetY: number = 0;
  private reverseMail: boolean = false;
  private previous: number = 0;
  private edges: Map<string, PetFrame> = new Map<string, PetFrame>();
  @State private x: number = 0;
  @State private y: number = 0;
  @State private angle: number = 0;
  @State private squash: number = 1;
  @State private letter: boolean = false;
  @State private region: Rectangle[] = [];

  aboutToAppear(): void {
    this.alive = true;
    this.density = this.getUIContext().vp2px(1);
    this.controller.onHaptic = () => pulse(this.controller.settings.haptics);
    this.controller.notify = () => this.update();
    ['edge','busy','sleep','mail'].forEach((name: string) => { this.edges.set(name, edgeFrame(name)); });
    try {
      this.sync = displaySync.create();
      this.sync.setExpectedFrameRateRange({ min: 30, expected: 60, max: 60 });
      this.sync.on('frame', () => this.update());
    } catch {
      this.sync = undefined;
    }
    this.layoutChanged();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.ready = false;
    this.controller.notify = () => {};
    this.controller.onHaptic = () => {};
    this.controller.cancelTouch();
    this.rest();
    try {
      this.sync?.off('frame');
    } catch {
      // The window may have disappeared first.
    }
    this.sync = undefined;
    this.edges.clear();
  }

  private layoutChanged(): void {
    const field = this.field;
    if (field.width > 0 && field.floor > 0) {
      this.controller.reading = field.reading;
      this.controller.scrolling = field.scrolling;
      this.controller.layout(field.width, field.floor, field.blocked, field.scrolling ? [] : field.platforms, field.badges);
      this.update();
    }
  }

  private rest(): void {
    clearTimeout(this.interval);
    this.interval = -1;
    if (this.running) {
      this.running = false;
      try {
        this.sync?.stop();
      } catch {
        // A stopped display link needs no work.
      }
    }
  }

  private cadence(fast: boolean, delay: number): void {
    clearTimeout(this.interval);
    if (fast && this.sync) {
      if (!this.running) {
        try {
          this.sync.start();
          this.running = true;
        } catch {
          this.sync = undefined;
        }
      }
      if (this.running) {
        return;
      }
    }
    this.rest();
    this.interval = setTimeout(() => this.update(), fast ? 16 : delay);
  }

  private battery(now: number): void {
    if (now < this.measuring) {
      return;
    }
    this.measuring = now + 60000;
    try {
      const level = batteryInfo.batterySOC;
      this.controller.environment(new Date(now).getHours(), level > 0 && level <= 15,
        batteryInfo.chargingStatus === batteryInfo.BatteryChargeState.ENABLE, now);
    } catch {
      this.controller.environment(new Date(now).getHours(), false, false, now);
    }
  }

  private update(): void {
    const pet = this.controller;
    if (!this.ready || !this.alive || this.field.width <= 0 || !pet.settings.enabled || (pet.paused && !pet.recent)) {
      this.rest();
      return;
    }
    const now = Date.now();
    if (!pet.recent) {
      this.battery(now);
      pet.tick(now);
    }
    const b = pet.body;
    const rail = pet.docked() && !b.held && !pet.recent;
    const edge = pet.recent || (!pet.anchored() && pet.settings.topDock && pet.settings.recent && !pet.moving() && !pet.stage && pet.action === 'idle');
    const pose = pet.recent ? pet.recentPose : 'edge';
    const action = edge ? 'edge' : pet.action;
    const carrying = !edge && pet.mail && !b.held && !['spin','climb','flip'].includes(action);
    const key = edge ? pose + '-edge' : action + '-' + pet.frame + '-' + pet.mirror + '-' + carrying + '-' + pet.busy +
      '-' + (rail ? pet.settings.dock : '') + '-' + pet.railMoving;
    const dx = edge ? (pet.recent ? Math.round((this.field.width - this.petSize) / 2) :
      limitTo(54, 0, this.field.width - this.petSize)) : b.x;
    const dy = edge ? -Math.round(this.petSize * 0.18) : b.y;
    if (this.x !== dx) {
      this.x = dx;
    }
    if (this.y !== dy) {
      this.y = dy;
    }
    if (this.lastDraw !== key || this.previous !== this.petSize) {
      this.previous = this.petSize;
      this.lastDraw = key;
      const frame = edge ? (this.edges.get(pose) ?? edgeFrame(pose)) :
        (rail ? drawRail(action, pet.frame, pet.railMoving, carrying, pet.busy) :
          drawPet(action, pet.frame, pet.busy, carrying && action !== 'mail'));
      const reverse = rail ? pet.settings.dock === 'right' : !edge && pet.mirror && !carrying;
      this.reverseMail = rail && reverse;
      paintPet(this.ctx, frame, this.petSize, reverse, this.density);
      this.letter = carrying;
      // Use scanline runs to exclude every transparent gap, including between the legs.
      const hits: Rectangle[] = [];
      const unit = this.petSize / 24;
      for (let j = 0; j < 24; j++) {
        let start = -1;
        for (let i = 0; i <= 24; i++) {
          const filled = i < 24 && frame.cells[j * 24 + i] !== 0;
          if (!filled && start >= 0) {
            hits.push({ x: (reverse ? 24 - i : start) * unit, y: j * unit, width: (i - start) * unit, height: unit });
            start = -1;
          } else if (filled && start < 0) {
            start = i;
          }
        }
      }
      this.region = hits;
      this.angle = rail || b.held ? 0 :
        (action === 'tilt' || action === 'dance' ? (pet.frame < 5 ? -7 : 6) : 0);
      this.squash = action === 'bounce' || action === 'land' ? 0.84 : 1;
    }
    if (pet.recent || pet.paused) {
      this.rest();
      return;
    }
    this.cadence(pet.moving(), pet.resting() ? 500 : pet.low ? 250 : pet.settings.energy === 2 ? 83 : 125);
  }

  private touch(event: TouchEvent): void {
    const now = Date.now();
    const point = event.changedTouches[0] ?? event.touches[0];
    const pet = this.controller;
    if (!point || pet.recent || event.type === TouchType.Cancel) {
      this.finger = -1;
      pet.cancelTouch();
      this.envelopeTap = false;
      return;
    }
    if (event.type === TouchType.Down) {
      if (this.finger !== -1 && event.touches.length > 1) {
        return;
      }
      this.finger = point.id;
      this.offsetX = point.windowX - point.x - this.x;
      this.offsetY = point.windowY - point.y - this.y;
    } else if (point.id !== this.finger) {
      return;
    }
    const x = point.windowX - this.offsetX;
    const y = point.windowY - this.offsetY;
    if (event.type === TouchType.Down) {
      const localX = this.reverseMail ? this.petSize - point.x : point.x;
      this.envelopeTap = this.letter && localX >= this.petSize * 0.54 && point.y <= this.petSize * 0.42;
      if (!this.envelopeTap) {
        pet.press(x, y, now, point.x, point.y);
      }
    } else if (event.type === TouchType.Move && !this.envelopeTap) {
      pet.move(x, y, now);
    } else if (event.type === TouchType.Up) {
      this.finger = -1;
      if (this.envelopeTap) {
        this.envelopeTap = false;
        this.onEnvelope();
        return;
      }
      // The last move may be coalesced into the up event on a fast swipe.
      pet.move(x, y, now);
      pet.release(now);
    }
    this.update();
  }

  build() {
    Canvas(this.ctx).width(this.petSize).height(this.petSize)
      .position({ x: this.x, y: this.y })
      .responseRegion(this.region)
      .hitTestBehavior(HitTestMode.Block)
      .accessibilityText(this.controller.settings.name + (this.letter ? '，有新回复，点击信封查看' : '，点击玩耍，拖到两边可以沿边爬'))
      .rotate({ angle: this.angle })
      .scale({ x: 2 - this.squash, y: this.squash, centerY: '100%' })
      .onTouch((event: TouchEvent) => this.touch(event))
      .onReady(() => {
        this.ready = true;
        this.lastDraw = '';
        this.update();
      })
  }
}

@Component
export struct PetPreview {
  @Prop @Watch('draw') action: string = 'wave';
  @Prop @Watch('draw') petSize: number = 72;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(false));
  private timer: number = -1;
  private frame: number = 0;
  private ready: boolean = false;

  private draw(): void {
    if (this.ready) {
      paintPet(this.ctx, drawPet(this.action, this.frame), this.petSize, false, this.getUIContext().vp2px(1));
    }
  }

  aboutToDisappear(): void {
    this.ready = false;
    clearInterval(this.timer);
  }

  build() {
    Canvas(this.ctx).width(this.petSize).height(this.petSize).onReady(() => {
      this.ready = true;
      this.draw();
      clearInterval(this.timer);
      this.timer = setInterval(() => {
        this.frame = (this.frame + 1) % 10;
        this.draw();
      }, 100);
    })
  }
}

import { displaySync } from '@kit.ArkGraphics2D';
import { batteryInfo } from '@kit.BasicServicesKit';
import { PetController } from '../core/pet/PetController';
import { PetRect, limitTo } from '../core/pet/PetPhysics';
import { PetImage, PetRenderer, liveLook, previewLook } from '../core/pet/PetRenderer';
import { FINANCE_IDS, motionLength, STORIES } from '../core/pet/PetTimeline';
import { pulse } from './Haptics';

export class PetLayout {
  headerBottom: number = 60;
  listTop: number = 60;
  width: number = 0;
  floor: number = 0;
  blocked: PetRect[] = [];
  badges: PetRect[] = [];
  platforms: PetRect[] = [];
  scrolling: boolean = false;
  reading: boolean = false;
}

// Paint integer device-pixel runs. All previews and the live pet share a single bounded atlas.
const renderer = new PetRenderer();

function preparePet(ui: UIContext, species: string): void {
  if (species === 'squid' && !renderer.ready()) {
    try {
      const host = ui.getHostContext();
      if (host) renderer.load(host.resourceManager.getRawFileContentSync('mozi.bin'));
    } catch {
      // The original bundled crab remains available even if a resource cannot be opened.
    }
  }
}

function prepareFinance(ui: UIContext, action: string): void {
  if (!FINANCE_IDS.includes(action) || renderer.financeReady()) { return; }
  try {
    const host = ui.getHostContext();
    if (host) { renderer.loadFinance(host.resourceManager.getRawFileContentSync('mozi_finance.bin')); }
  } catch {
    // Keep the original pet available if this optional atlas is damaged.
  }
}

function paintPet(ctx: CanvasRenderingContext2D, image: PetImage, size: number, density: number,
  hitTest: boolean = false): Rectangle[] {
  ctx.clearRect(0, 0, size, size);
  const g = image.size;
  const edges: number[] = [];
  const hits: Rectangle[] = [];
  for (let x = 0; x <= g; x++) edges.push(Math.round(size * density * x / g) / density);
  for (let y = 0; y < g; y++) {
    let i = 0;
    let start = -1;
    while (i < g) {
      const color = image.cells[g * y + i];
      let end = i + 1;
      while (end < g && image.cells[g * y + end] === color) end++;
      if (color) {
        if (start < 0) start = i;
        ctx.fillStyle = image.colors[color];
        ctx.fillRect(edges[i], edges[y], edges[end] - edges[i], edges[y+1] - edges[y]);
      }
      if (hitTest && start >= 0 && (end === g || !image.cells[g*y+end])) {
        hits.push({ x: edges[start], y: edges[y], width: edges[end]-edges[start], height: edges[y+1]-edges[y] });
        start = -1;
      }
      i = end;
    }
  }
  return hits;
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
  private downX: number = 0;
  private downY: number = 0;
  private downAt: number = 0;
  private shown?: PetImage;
  private previous: number = 0;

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
    preparePet(this.getUIContext(), this.controller.settings.species);
    renderer.preload(this.controller.settings.species);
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
    this.shown = undefined;
  }

  private layoutChanged(): void {
    const field = this.field;
    if (field.width > 0 && field.floor > 0) {
      this.controller.reading = field.reading;
      this.controller.scrolling = field.scrolling;
      this.controller.layout(field.width, field.floor, field.blocked, field.scrolling ? [] : field.platforms,
        field.badges, field.headerBottom, true);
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
    if (pet.recent || pet.paused) {
      this.envelopeTap = false;
      this.finger = -1;
    } else if (this.envelopeTap) {
      this.rest();
      return;
    }
    if (!pet.recent) {
      this.battery(now);
      pet.tick(now);
    }
    const b = pet.body;
    const look = liveLook(pet, now);
    const idleCard = !pet.recent && !pet.anchored() && pet.settings.topDock && pet.settings.recent &&
      this.field.width / 2 >= 110 + this.petSize && !pet.moving() && !pet.stage && !pet.mail && pet.action === 'idle';
    if (idleCard) look.card = 'edge';
    const dx = look.card ? (pet.recent ? Math.round((this.field.width - this.petSize) / 2) :
      limitTo(54, 0, this.field.width - this.petSize)) : b.x;
    const dy = look.card ? -Math.round(this.petSize * 0.18) : b.y;
    if (this.x !== dx) this.x = dx;
    if (this.y !== dy) this.y = dy;
    const hide = b.hiddenEdge && pet.docked() && !b.held && !pet.recent;
    const key = hide ? 'no-safe-space' : look.key();
    if (this.lastDraw !== key || this.previous !== this.petSize) {
      this.previous = this.petSize;
      this.lastDraw = key;
      prepareFinance(this.getUIContext(), look.action);
      const frame = hide ? new PetImage(24, []) : renderer.render(look);
      this.shown = frame;
      this.letter = !!frame.letter;
      this.region = paintPet(this.ctx, frame, this.petSize, this.density, true);
      const tilt = look.species === 'crab' && !look.pose && !look.card && !this.letter && !b.held;
      this.angle = tilt && ['tilt','dance'].includes(look.action) ? (pet.frame < 5 ? -7 : 6) : 0;
      this.squash = tilt && ['bounce','land'].includes(look.action) ? 0.84 : 1;
    }
    if (pet.recent || pet.paused) {
      this.rest();
      return;
    }
    this.cadence(pet.moving(), pet.resting() ? 500 : pet.low ? 250 : STORIES.includes(pet.action) ?
      100 : pet.settings.energy === 2 ? 83 : 125);
  }

  private touch(event: TouchEvent): void {
    const now = Date.now();
    const point = event.changedTouches[0] ?? event.touches[0];
    const pet = this.controller;
    if (!point || pet.recent || event.type === TouchType.Cancel) {
      this.finger = -1;
      pet.cancelTouch(now);
      this.envelopeTap = false;
      this.update();
      return;
    }
    if (event.type === TouchType.Down) {
      if (this.finger !== -1 && this.finger !== point.id) {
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
      this.downX = x;
      this.downY = y;
      this.downAt = now;
      this.envelopeTap = !!this.shown?.letterAt(point.x, point.y, this.petSize);
      if (!this.envelopeTap) pet.press(x, y, now, point.x, point.y);
    } else {
      // A drag that starts on the envelope is still a drag. Use the original local grab offset.
      if (this.envelopeTap && Math.hypot(x - this.downX, y - this.downY) >= 6) {
        this.envelopeTap = false;
        pet.press(this.downX, this.downY, this.downAt, this.downX - this.x, this.downY - this.y);
      }
      if (!this.envelopeTap) pet.move(x, y, now);
      if (event.type === TouchType.Up) {
        this.finger = -1;
        if (this.envelopeTap) {
          this.envelopeTap = false;
          if (pet.mail && this.shown?.letterAt(x-this.x, y-this.y, this.petSize)) this.onEnvelope();
        } else {
          pet.release(now);
        }
      }
    }
    this.update();
  }

  build() {
    Canvas(this.ctx).width(this.petSize).height(this.petSize)
      .position({ x: this.x, y: this.y })
      .responseRegion(this.region)
      .hitTestBehavior(HitTestMode.Block)
      .accessibilityText(this.controller.settings.name + (this.letter ? '，有新回复，点击信封查看' : '，点击玩耍，拖到左右边框或标题栏下沿可以爬行'))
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
  @Prop @Watch('restart') action: string = 'wave';
  @Prop @Watch('restart') species: string = 'squid';
  @Prop @Watch('draw') dock: string = 'floor';
  @Prop @Watch('draw') petSize: number = 72;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(false));
  private timer: number = -1;
  private frame: number = 0;
  private ready: boolean = false;

  private draw(): void {
    if (!this.ready) return;
    prepareFinance(this.getUIContext(), this.action);
    const image = renderer.render(previewLook(this.species, this.action, this.frame, this.dock));
    paintPet(this.ctx, image, this.petSize, this.getUIContext().vp2px(1));
    if (this.species === 'squid' && (this.action === 'web' || FINANCE_IDS.includes(this.action))) {
      const s = this.petSize;
      this.ctx.fillStyle = '#A184E8';
      if (this.dock === 'left' || this.dock === 'right') {
        this.ctx.fillRect(this.dock === 'left' ? 0 : s - 1, 0, 1, s);
      } else {
        this.ctx.fillRect(0, this.dock === 'top' ? 0 : s - 1, s, 1);
      }
    }
  }

  private restart(): void {
    this.frame = 0;
    if (!this.ready) return;
    preparePet(this.getUIContext(), this.species);
    this.draw();
  }

  aboutToDisappear(): void {
    this.ready = false;
    clearInterval(this.timer);
  }

  build() {
    Canvas(this.ctx).width(this.petSize).height(this.petSize).onReady(() => {
      this.ready = true;
      this.restart();
      clearInterval(this.timer);
      this.timer = setInterval(() => {
        this.frame = (this.frame + 1) % motionLength(this.species, this.action);
        this.draw();
      }, 100);
    })
  }
}

import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { commonEventManager, power } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const MIN_BACKGROUND_MS = 15000;

// One transient grant per trip to the background, shared by every chat and tool.
export class BackgroundManager {
  foreground: boolean = true;
  locked: boolean = false;
  private grant: number = -1;
  private until: number = 0;
  private timer: number = -1;
  private epoch: number = 0;
  private subscriber?: commonEventManager.CommonEventSubscriber;
  private disposed: boolean = false;
  onExpire: () => void = () => {};
  onLock: () => void = () => {};

  async observe(): Promise<void> {
    try {
      const events: string[] = [commonEventManager.Support.COMMON_EVENT_SCREEN_OFF,
        commonEventManager.Support.COMMON_EVENT_SCREEN_LOCKED];
      const subscriber = await commonEventManager.createSubscriber({ events: events });
      if (this.disposed) {
        return;
      }
      this.subscriber = subscriber;
      commonEventManager.subscribe(subscriber, (error, data) => {
        if (!error && !this.disposed && data && events.includes(data.event)) {
          this.screenOff();
        }
      });
    } catch {
      // The per-call power and DEVICE_UNLOCKED checks still apply.
    }
  }

  screenOff(): void {
    if (!this.locked) {
      this.locked = true;
      this.onLock();
    }
  }

  available(): boolean {
    if (this.disposed || this.locked) {
      return false;
    }
    try {
      if (!power.isActive()) {
        this.screenOff();
        return false;
      }
    } catch {
      if (!this.foreground) {
        return false;
      }
    }
    return this.foreground || (this.grant >= 0 && this.until - Date.now() >= MIN_BACKGROUND_MS);
  }

  async authorize(): Promise<boolean> {
    if (!this.available()) {
      return false;
    }
    if (this.foreground) {
      return true;
    }
    const version = this.epoch;
    try {
      const remaining = await backgroundTaskManager.getRemainingDelayTime(this.grant);
      if (version === this.epoch) {
        this.until = Math.min(this.until, Date.now() + Math.max(0, remaining));
      }
      return this.available();
    } catch {
      return this.foreground && this.available();
    }
  }

  enterBackground(work: boolean): void {
    if (!this.foreground || this.disposed) {
      return;
    }
    this.foreground = false;
    if (!work) {
      return;
    }
    const version = ++this.epoch;
    const expire = (): void => {
      if (this.foreground || version !== this.epoch) {
        return;
      }
      this.release();
      this.onExpire();
    };
    try {
      const grant = backgroundTaskManager.requestSuspendDelay('完成已提交的墨聊对话', expire);
      this.grant = grant.requestId;
      this.until = Date.now() + grant.actualDelayTime;
      hilog.info(0x0001, 'InkTasks', 'background-grant-ms=%{public}d', grant.actualDelayTime);
      if (grant.actualDelayTime > 0 && this.grant >= 0) {
        this.timer = setTimeout(expire, Math.max(1, grant.actualDelayTime - 1000));
        return;
      }
    } catch {
      hilog.info(0x0001, 'InkTasks', 'background-grant-unavailable');
    }
    expire();
  }

  resume(): void {
    this.foreground = true;
    this.release();
    try {
      this.locked = !power.isActive();
    } catch {
      this.locked = false;
    }
  }

  release(): void {
    this.epoch++;
    clearTimeout(this.timer);
    this.timer = -1;
    const id = this.grant;
    this.grant = -1;
    this.until = 0;
    if (id >= 0) {
      try {
        backgroundTaskManager.cancelSuspendDelay(id);
      } catch {
        // Already reclaimed by the system.
      }
    }
  }

  destroy(): void {
    this.disposed = true;
    this.release();
    if (this.subscriber) {
      try {
        commonEventManager.unsubscribe(this.subscriber);
      } catch {
        // Best effort on ability destruction.
      }
      this.subscriber = undefined;
    }
  }
}

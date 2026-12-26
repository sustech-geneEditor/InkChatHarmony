import { TaskManager, bindTasks } from '../core/tasks/TaskManager';
import { UIAbility, Want, Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;
  private stage?: window.WindowStage;
  private tasks: TaskManager = new TaskManager();

  onCreate(want: Want): void {
    bindTasks(this.tasks);
    this.tasks.background.observe();
    this.onNewWant(want);
  }

  onNewWant(want: Want): void {
    const token = want.parameters?.['inkReply'];
    if (typeof token === 'string') {
      this.tasks.route(token);
    }
  }

  onForeground(): void {
    this.tasks.foregrounded();
  }

  onBackground(): void {
    this.tasks.backgrounded();
  }

  onWindowStageDestroy(): void {
    try {
      this.stage?.off('windowStageEvent');
    } catch {
      // A destroyed stage may already have detached the listener.
    }
    this.stage = undefined;
    this.mainWindow = undefined;
  }

  onDestroy(): void {
    this.tasks.destroy();
    bindTasks();
  }

  onConfigurationUpdate(config: Configuration): void {
    this.syncBars(config);
  }

  private syncBars(config: Configuration): void {
    const dark = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const paper = dark ? '#101010' : '#FFFFFF';
    const ink = dark ? '#F5F5F5' : '#171717';
    this.mainWindow?.setWindowSystemBarProperties({
      statusBarColor: paper, statusBarContentColor: ink,
      navigationBarColor: paper, navigationBarContentColor: ink
    }).catch(() => {});
  }

  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    try {
      this.stage = stage;
      stage.on('windowStageEvent', (event: window.WindowStageEventType) => {
        if (event === window.WindowStageEventType.PAUSED || event === window.WindowStageEventType.RESUMED) {
          this.tasks.pauseWindow(event === window.WindowStageEventType.PAUSED);
        }
      });
      const main = stage.getMainWindowSync();
      await main.setWindowLayoutFullScreen(false);
      this.mainWindow = main;
      this.syncBars(this.context.config);
    } catch {
      // Window decorations are optional, e.g. when opening in a floating window.
    }
    try {
      await stage.loadContent('pages/Index');
    } catch {
      // Surface an actionable startup diagnostic without including any request or account data.
      throw new Error('InkChat could not load the main page');
    }
  }
}

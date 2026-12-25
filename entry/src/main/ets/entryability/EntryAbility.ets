import { UIAbility, Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;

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

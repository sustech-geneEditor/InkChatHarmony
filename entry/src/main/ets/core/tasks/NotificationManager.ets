import { common, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { MemoryDatabase } from '../MemoryDatabase';
import { ReplyLink } from './TaskTypes';

export class NotificationOptions {
  enabled: boolean = true;
  summary: boolean = false;
  quiet: boolean = false;
  fromHour: number = 22;
  toHour: number = 8;
  asked: boolean = false;
}

export function quietAt(prefs: NotificationOptions, hour: number): boolean {
  if (!prefs.quiet) {
    return false;
  }
  return prefs.fromHour < prefs.toHour ? hour >= prefs.fromHour && hour < prefs.toHour :
    hour >= prefs.fromHour || hour < prefs.toHour;
}

export class NotificationManager {
  options: NotificationOptions = new NotificationOptions();
  allowed: boolean = false;
  private db?: MemoryDatabase;
  private context?: common.UIAbilityContext;

  attach(context: common.UIAbilityContext, db: MemoryDatabase): void {
    this.context = context;
    this.db = db;
    try {
      const raw = db.first("SELECT v FROM app_state WHERE k='notifications'");
      if (raw) {
        this.options = JSON.parse(raw) as NotificationOptions;
      }
    } catch {
      this.options = new NotificationOptions();
    }
  }

  save(options: NotificationOptions): void {
    this.db?.run('INSERT OR REPLACE INTO app_state(k,v) VALUES(?,?)', ['notifications', JSON.stringify(options)]);
    this.options = options;
  }

  async permission(ask: boolean = false): Promise<boolean> {
    try {
      this.allowed = await notificationManager.isNotificationEnabled();
      if (!this.allowed && ask && this.context && this.options.enabled) {
        this.options.asked = true;
        this.save(this.options);
        await notificationManager.requestEnableNotification(this.context);
        this.allowed = await notificationManager.isNotificationEnabled();
      }
    } catch {
      this.allowed = false;
    }
    return this.allowed;
  }

  async settings(): Promise<boolean> {
    try {
      if (this.context) {
        await notificationManager.openNotificationSettings(this.context);
      }
    } catch {
      return this.permission(true);
    }
    return this.permission();
  }

  async publish(link: ReplyLink, answer: string, valid: () => boolean): Promise<string> {
    const prefs = this.options;
    if (!prefs.enabled || quietAt(prefs, new Date().getHours()) || link.id <= 0) {
      return 'muted';
    }
    try {
      if (!await this.permission() || !valid()) {
        return 'local';
      }
      const agent = await wantAgent.getWantAgent({
        wants: [{ bundleName: 'com.inkchat.mobile', abilityName: 'EntryAbility', parameters: { inkReply: link.task } }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: link.id,
        wantAgentFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG, wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      if (!valid() || !this.options.enabled) {
        return 'local';
      }
      const body = this.options.summary ? answer.replace(/\s+/g, ' ').slice(0, 68) : '点击查看完整回答';
      await notificationManager.publish({
        id: link.id, notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
        tapDismissed: true, isAlertOnce: true, distributedOption: { isDistributed: false }, wantAgent: agent,
        content: { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: '有一条新回复', text: body } }
      });
      if (!valid()) {
        this.cancel(link.id);
        return 'read';
      }
      return 'published';
    } catch {
      return 'local';
    }
  }

  cancel(id: number): void {
    if (id > 0) {
      try {
        notificationManager.cancel(id).catch(() => {});
      } catch {
        // No notification was shown, or it was already dismissed.
      }
    }
  }
}

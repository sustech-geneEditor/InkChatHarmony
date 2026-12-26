import { PetPreferences } from '../core/pet/PetPreferences';
import { NotificationOptions } from '../core/tasks/NotificationManager';
import { PET_ACTIONS, PET_NAMES } from '../core/pet/PetSprites';
import { PetPreview } from './PetLayer';

@Component
export struct PetSettings {
  @Prop prefs: PetPreferences = new PetPreferences();
  @Prop alerts: NotificationOptions = new NotificationOptions();
  @Prop visible: boolean = true;
  @Prop allowed: boolean = false;
  @Prop warning: string = '';
  @State private preview: number = 0;
  @State private reset: boolean = false;
  onClose: () => void = () => {};
  onSave: (prefs: PetPreferences, alerts: NotificationOptions, reset: boolean) => void = () => {};
  onSystem: () => void = () => {};
  onPermission: () => void = () => {};

  @Builder
  SwitchRow(label: string, value: boolean, update: (value: boolean) => void) {
    Row({ space: 14 }) {
      Text(label).fontSize(15).fontColor($r('app.color.ink')).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: value }).selectedColor($r('app.color.source'))
        .accessibilityText(label).onChange((next: boolean) => update(next))
    }.width('100%').height(46)
  }

  @Builder
  GroupTitle(label: string) {
    Text(label).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium).fontSize(17)
      .width('100%').margin({ top: 10 })
  }

  @Builder
  TimeSetting(label: string, hour: number, update: (h: number) => void) {
    Row({ space: 8 }) {
      Text(label).fontSize(15).layoutWeight(1).fontColor($r('app.color.ink'))
      Button('−').width(36).height(36).padding(0).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
        .onClick(() => update((hour + 23) % 24))
      Text(hour.toString().padStart(2, '0') + ':00').fontSize(14).width(55).textAlign(TextAlign.Center)
        .fontColor($r('app.color.ink'))
      Button('＋').width(36).height(36).padding(0).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
        .onClick(() => update((hour + 1) % 24))
    }.height(44).width('100%')
  }

  build() {
    Column() {
      Row() {
        Button('取消').backgroundColor(Color.Transparent).fontColor($r('app.color.secondary')).onClick(() => this.onClose())
        Text('桌宠与通知').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        Button('保存').backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
          .onClick(() => this.onSave(this.prefs, this.alerts, this.reset))
      }.width('100%').justifyContent(FlexAlign.SpaceBetween).padding(12)
      if (this.warning) {
        Text(this.warning).fontSize(13).fontColor($r('app.color.warning')).padding({ left: 18, right: 18 })
      }
      Scroll() {
        Column({ space: 9 }) {
          Column({ space: 8 }) {
            Row() {
              Button('‹').padding(0).width(44).height(44).fontSize(28).accessibilityText('上一个动作')
                .backgroundColor($r('app.color.launch_background')).fontColor($r('app.color.ink'))
                .onClick(() => { this.preview = (this.preview + PET_ACTIONS.length - 1) % PET_ACTIONS.length; })
              Column() {
                if (this.visible) {
                  PetPreview({ action: PET_ACTIONS[this.preview], petSize: this.prefs.size })
                }
              }.height(102).layoutWeight(1).justifyContent(FlexAlign.Center)
              Button('›').padding(0).width(44).height(44).fontSize(28).accessibilityText('下一个动作')
                .backgroundColor($r('app.color.launch_background')).fontColor($r('app.color.ink'))
                .onClick(() => { this.preview = (this.preview + 1) % PET_ACTIONS.length; })
            }.width('100%')
            Text((this.prefs.name || '墨仔') + '  ·  ' + PET_NAMES[this.preview]).fontSize(17).fontColor($r('app.color.ink'))
            Text('动作预览  ' + (this.preview + 1) + ' / ' + PET_ACTIONS.length)
              .fontSize(12).fontColor($r('app.color.secondary'))
            Slider({ value: this.preview, min: 0, max: PET_ACTIONS.length - 1, step: 1 })
              .selectedColor('#EE603C').blockColor('#EE603C').onChange((value: number) => { this.preview = Math.round(value); })
          }.width('100%').padding(16).borderRadius(22).backgroundColor($r('app.color.surface'))
          this.SwitchRow('显示桌宠', this.prefs.enabled, (v: boolean) => { this.prefs.enabled = v; })
          if (this.prefs.enabled) {
            Row({ space: 10 }) {
              Text('名字').fontSize(15).fontColor($r('app.color.ink'))
              TextInput({ text: this.prefs.name, placeholder: '墨仔' }).maxLength(12).fontSize(15).layoutWeight(1).height(42)
                .fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
                .onChange((v: string) => { this.prefs.name = v; })
            }.width('100%')
            Text('桌宠大小   ' + this.prefs.size + ' vp').fontSize(15).fontColor($r('app.color.ink')).width('100%')
            Slider({ value: this.prefs.size, min: 48, max: 96, step: 1 })
              .selectedColor($r('app.color.source')).onChange((v: number) => { this.prefs.size = Math.round(v); })
            Row({ space: 8 }) {
              ForEach(['安静','普通','活泼'], (name: string, i: number) => {
                Button(name).fontSize(14).height(38).layoutWeight(1)
                  .backgroundColor(this.prefs.energy === i ? $r('app.color.ink') : $r('app.color.surface'))
                  .fontColor(this.prefs.energy === i ? $r('app.color.launch_background') : $r('app.color.ink'))
                  .onClick(() => { this.prefs.energy = i; })
              }, (name: string): string => name)
            }.width('100%')
            this.SwitchRow('自由活动', this.prefs.roam, (v: boolean) => { this.prefs.roam = v; })
            this.SwitchRow('贴边后沿边框上下走', this.prefs.rail, (v: boolean) => { this.prefs.rail = v; })
            this.SwitchRow('松手后自然下落', this.prefs.gravity, (v: boolean) => { this.prefs.gravity = v; })
            this.SwitchRow('自主跳跃与回弹', this.prefs.physics, (v: boolean) => { this.prefs.physics = v; })
            this.SwitchRow('AI 工作联动', this.prefs.work, (v: boolean) => { this.prefs.work = v; })
            this.SwitchRow('新回复信封', this.prefs.envelope, (v: boolean) => { this.prefs.envelope = v; })
            this.SwitchRow('智能避让', this.prefs.avoid, (v: boolean) => { this.prefs.avoid = v; })
            this.SwitchRow('多任务卡片扒边', this.prefs.recent, (v: boolean) => { this.prefs.recent = v; })
            if (this.prefs.recent) {
              this.SwitchRow('空闲时也趴在顶边', this.prefs.topDock, (v: boolean) => { this.prefs.topDock = v; })
              Text('系统截取卡片的时机因机型而异。若没看到扒边，可让它在空闲时提前趴好。')
                .width('100%').fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
            }
            Button(this.reset ? '保存后回到输入框左上方' : '恢复默认位置').width('100%').fontSize(14)
              .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
              .onClick(() => { this.reset = true; this.prefs.position = 0.12; this.prefs.vertical = 1; this.prefs.dock = 'floor'; })
            Text((this.prefs.gravity ? '松手后直直落到输入框上，轻弹一下。' : '拖到空白处松手就停。') +
              (this.prefs.rail && this.prefs.roam ? '拖到左右边框会沿边爬，' : '拖到左右边框会抓稳，') +
              '拖回中间就松开。轻划摸头，点信封看回复。')
              .width('100%').fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
          }
          this.SwitchRow('按键与桌宠触感', this.prefs.haptics, (v: boolean) => { this.prefs.haptics = v; })
          this.GroupTitle('后台回复')
          this.SwitchRow('每条回复单独通知', this.alerts.enabled, (v: boolean) => { this.alerts.enabled = v; })
          if (this.alerts.enabled) {
            if (!this.allowed) {
              Button('允许系统通知').width('100%').fontSize(14)
                .backgroundColor($r('app.color.source')).fontColor($r('app.color.launch_background'))
                .onClick(() => this.onPermission())
            }
            this.SwitchRow('通知中显示回答摘要', this.alerts.summary, (v: boolean) => { this.alerts.summary = v; })
            Text(this.alerts.summary ? '摘要可能出现在锁屏。临时聊天始终不发通知。' :
              '通知仅显示新回复提醒。临时聊天不发通知。')
              .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary')).width('100%')
            this.SwitchRow('免打扰时段', this.alerts.quiet, (v: boolean) => { this.alerts.quiet = v; })
            if (this.alerts.quiet) {
              this.TimeSetting('开始', this.alerts.fromHour, (v: number) => { this.alerts.fromHour = v; })
              this.TimeSetting('结束', this.alerts.toHour, (v: number) => { this.alerts.toHour = v; })
              if (this.alerts.fromHour === this.alerts.toHour) {
                Text('起止时间相同，全天静音').fontColor($r('app.color.secondary')).fontSize(13)
              }
            }
          }
          Button('系统通知、声音与振动  ›').width('100%').fontSize(14)
            .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).onClick(() => this.onSystem())
          Text('离开应用后，已提交的队列会在系统允许的时间内继续。锁屏时不发起新请求。')
            .fontSize(13).lineHeight(20).width('100%').fontColor($r('app.color.secondary'))
        }.width('100%').padding({ top: 8, left: 20, right: 20, bottom: 38 })
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
  }
}

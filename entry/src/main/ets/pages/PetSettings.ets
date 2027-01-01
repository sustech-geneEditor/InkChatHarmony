import { PetPreferences } from '../core/pet/PetPreferences';
import { NotificationOptions } from '../core/tasks/NotificationManager';
import { galleryIds, galleryNames, STORIES, FINANCE_IDS, FINANCE_NAMES, FILE_ACTIONS } from '../core/pet/PetTimeline';
import { PetPreview } from './PetLayer';

const WEB_DOCKS: string[] = ['floor', 'left', 'right', 'top'];
const WEB_DOCK_LABELS: string[] = ['站立', '左边框', '右边框', '上边框'];

@Component
export struct PetSettings {
  @Prop prefs: PetPreferences = new PetPreferences();
  @Prop alerts: NotificationOptions = new NotificationOptions();
  @Prop visible: boolean = true;
  @Prop allowed: boolean = false;
  @Prop warning: string = '';
  @State private financePage: boolean = false;
  @State private preview: number = 0;
  @State private webIndex: number = 0;
  @State private reset: boolean = false;
  onClose: () => void = () => {};
  onSave: (prefs: PetPreferences, alerts: NotificationOptions, reset: boolean) => void = () => {};
  onSystem: () => void = () => {};
  onPermission: () => void = () => {};

  private choose(species: string): void {
    if (this.prefs.species === species) return;
    this.preview = 0;
    this.financePage = false;
    this.prefs.species = species;
  }

  private count(): number {
    return this.financePage ? FINANCE_IDS.length : galleryIds(this.prefs.species).length;
  }

  private webActive(): boolean {
    return !this.financePage && this.prefs.species === 'squid' && galleryIds('squid')[this.preview] === 'web';
  }

  private fileActive(): boolean {
    return this.financePage || FILE_ACTIONS.includes(galleryIds(this.prefs.species)[this.preview]);
  }

  private previewFiles(): void {
    this.financePage = false;
    const ids = galleryIds(this.prefs.species);
    const index = FILE_ACTIONS.indexOf(ids[this.preview]);
    if (index < 0) { this.webIndex = Math.max(0, WEB_DOCKS.indexOf(this.prefs.dock)); }
    this.preview = ids.indexOf(FILE_ACTIONS[(index + 1) % FILE_ACTIONS.length]);
  }

  private previewWeb(): void {
    this.financePage = false;
    this.webIndex = this.webActive() ? (this.webIndex + 1) % WEB_DOCKS.length :
      Math.max(0, WEB_DOCKS.indexOf(this.prefs.dock));
    this.preview = galleryIds('squid').indexOf('web');
  }

  @Builder
  SpeciesCard(species: string, label: string, color: string) {
    Column({ space: 3 }) {
      Column() {
        if (this.visible) {
          PetPreview({ species: species, action: species === 'squid' ? 'hello' : 'wave', petSize: 64 })
        }
      }.height(68).justifyContent(FlexAlign.Center)
      Text((this.prefs.species === species ? '✓  ' : '') + label)
        .fontColor($r('app.color.ink')).fontSize(15)
        .fontWeight(this.prefs.species === species ? FontWeight.Medium : FontWeight.Regular)
    }.layoutWeight(1).height(118).justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.surface')).borderRadius(18)
      .border({ width: 2, color: this.prefs.species === species ? color : Color.Transparent })
      .accessibilityGroup(true)
      .accessibilityText(label + (this.prefs.species === species ? '，已选中' : '，点击选择'))
      .onClick(() => this.choose(species))
  }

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
          this.GroupTitle('选择桌宠')
          Row({ space: 12 }) {
            this.SpeciesCard('squid', '奶芋墨鱼', '#A184E8')
            this.SpeciesCard('crab', '像素螃蟹', '#EE603C')
          }.width('100%')
          Column({ space: 8 }) {
            if (this.prefs.species === 'squid') {
              Row({ space: 6 }) {
                ForEach(['日常动作','投资研究 · 48'], (label: string, i: number) => {
                  Button(label).fontSize(13).height(36).layoutWeight(1)
                    .backgroundColor(this.financePage === (i === 1) ? '#7960BA' : $r('app.color.launch_background'))
                    .fontColor(this.financePage === (i === 1) ? Color.White : $r('app.color.ink'))
                    .onClick(() => {
                      this.financePage = i === 1;
                      this.preview = 0;
                      this.webIndex = Math.max(0, WEB_DOCKS.indexOf(this.prefs.dock));
                    })
                })
              }.width('100%')
            }
            Row() {
              Button('‹').padding(0).width(44).height(44).fontSize(28).accessibilityText('上一个动作')
                .backgroundColor($r('app.color.launch_background')).fontColor($r('app.color.ink'))
                .onClick(() => { this.preview = (this.preview + this.count() - 1) % this.count(); })
              Column() {
                if (this.visible) {
                  PetPreview({ species: this.prefs.species, action: this.financePage ? FINANCE_IDS[this.preview] : (galleryIds(this.prefs.species)[this.preview] ?? 'idle'),
                    petSize: this.prefs.size, dock: WEB_DOCKS[this.webIndex] })
                }
              }.height(102).layoutWeight(1).justifyContent(FlexAlign.Center)
              Button('›').padding(0).width(44).height(44).fontSize(28).accessibilityText('下一个动作')
                .backgroundColor($r('app.color.launch_background')).fontColor($r('app.color.ink'))
                .onClick(() => { this.preview = (this.preview + 1) % this.count(); })
            }.width('100%')
            Text((this.prefs.name || '墨仔') + '  ·  ' + (this.financePage ? FINANCE_NAMES[this.preview] : (galleryNames(this.prefs.species)[this.preview] ?? ''))).fontSize(17).fontColor($r('app.color.ink'))
            Text('动作预览  ' + (this.preview + 1) + ' / ' + this.count() +
              (this.webActive() || this.fileActive() ? '  ·  ' + WEB_DOCK_LABELS[this.webIndex] : ''))
              .fontSize(12).fontColor($r('app.color.secondary'))
            Slider({ value: this.preview, min: 0, max: this.count() - 1, step: 1 })
              .selectedColor(this.prefs.species === 'squid' ? '#9D78E1' : '#EE603C')
              .blockColor(this.prefs.species === 'squid' ? '#9D78E1' : '#EE603C')
              .onChange((value: number) => { this.preview = Math.round(value); })
            if (!this.financePage) {
            Row({ space: 10 }) {
              Button('附件动作').fontSize(13).height(34).padding(0).layoutWeight(1)
                .fontColor($r('app.color.source')).backgroundColor($r('app.color.launch_background'))
                .onClick(() => this.previewFiles())
              Button('倒挂爬行').fontSize(13).height(34).padding(0).layoutWeight(1)
                .fontColor($r('app.color.ink')).backgroundColor($r('app.color.launch_background'))
                .onClick(() => { this.preview = galleryIds(this.prefs.species).indexOf('topCrawl'); })
              if (this.prefs.species === 'squid') {
                Button(this.webActive() ? '换个位置' : '查电脑').fontSize(13).height(34).padding(0).layoutWeight(1)
                  .fontColor($r('app.color.ink')).backgroundColor($r('app.color.launch_background'))
                  .onClick(() => this.previewWeb())
                Button('小剧场  ›').fontSize(13).height(34).padding(0).layoutWeight(1)
                  .fontColor($r('app.color.ink')).backgroundColor($r('app.color.launch_background'))
                  .onClick(() => {
                    const first = this.count() - STORIES.length;
                    this.preview = this.preview < first ? first : first + (this.preview - first + 1) % STORIES.length;
                  })
              }
            }.width('100%')
            }
            if (this.fileActive()) {
              Button('换个位置 · ' + WEB_DOCK_LABELS[this.webIndex]).fontSize(13).height(36)
                .fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                .onClick(() => { this.webIndex = (this.webIndex + 1) % WEB_DOCKS.length; })
            }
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
            this.SwitchRow('沿边框爬行', this.prefs.rail, (v: boolean) => { this.prefs.rail = v; })
            this.SwitchRow('松手后自然下落', this.prefs.gravity, (v: boolean) => { this.prefs.gravity = v; })
            this.SwitchRow('自主跳跃与回弹', this.prefs.physics, (v: boolean) => { this.prefs.physics = v; })
            if (this.prefs.species === 'squid') {
              this.GroupTitle('投资研究装扮')
              Row({ space: 6 }) {
                ForEach(['自动换装','日常装','小股神'], (label: string, i: number) => {
                  Button(label).fontSize(14).height(38).layoutWeight(1)
                    .backgroundColor(this.prefs.financeMode === ['auto','daily','investor'][i] ? '#7960BA' : $r('app.color.surface'))
                    .fontColor(this.prefs.financeMode === ['auto','daily','investor'][i] ? Color.White : $r('app.color.ink'))
                    .onClick(() => { this.prefs.financeMode = ['auto','daily','investor'][i]; })
                })
              }.width('100%')
              this.SwitchRow('投资研究彩蛋', this.prefs.financeEggs, (v: boolean) => { this.prefs.financeEggs = v; })
            }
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
              (this.prefs.rail && this.prefs.roam ? '拖到左右两边会上下爬，拖到标题栏下沿会倒挂横爬。' : '拖到左右边框或标题栏下沿会抓稳。') +
              '只沿当前边框活动，拖回中间就松开。轻划摸头，点信封看回复。')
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

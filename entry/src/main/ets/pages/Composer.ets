import { pulse } from './Haptics';

// Keep the visual circle independent of Button's default content padding.
@Component
export struct Composer {
  @Prop text: string = '';
  @Prop writing: boolean = false;
  @Prop canInterrupt: boolean = false;
  @Prop haptics: boolean = true;
  @Prop count: number = 0;
  @Prop busy: boolean = false;
  @Prop pending: boolean = false;
  onAddFiles: () => void = () => {};
  onDraft: (value: string) => void = () => {};
  onSend: (interrupt: boolean) => void = () => {};
  onStop: () => void = () => {};

  private hasContent(): boolean {
    return this.count > 0 || !!this.text.trim();
  }

  private action(): void {
    if ((this.busy || this.pending) && this.hasContent()) { return; }
    if (!this.hasContent() && !this.writing) {
      return;
    }
    pulse(this.haptics);
    if (!this.hasContent()) {
      this.onStop();
    } else {
      this.onSend(false);
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.writing && this.hasContent()) {
        Row({ space: 6 }) {
          Text('发送将加入队列').fontSize(12).fontColor($r('app.color.secondary')).layoutWeight(1)
          Button('停止').height(36).fontSize(13).fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
            .onClick(() => { pulse(this.haptics); this.onStop(); })
          if (this.canInterrupt && !this.pending && !this.busy) {
            Button('立即插话').height(36).fontSize(13).fontColor($r('app.color.source'))
              .backgroundColor($r('app.color.surface')).onClick(() => { pulse(this.haptics); this.onSend(true); })
          }
        }.width('100%').padding({ left: 10 })
      }
      Row({ space: 6 }) {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          Image($r('app.media.attach')).width(22).height(22).fillColor($r('app.color.ink'))
        }.width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('添加图片或文档')
          .enabled(!this.busy).onClick(() => { pulse(this.haptics); this.onAddFiles(); })
        TextArea({ text: this.text, placeholder: this.count ? '可补充问题，或直接发送' :
          (this.writing ? '接着说，发出后排队' : '给墨聊发消息') })
          .layoutWeight(1).fontSize(16).lineHeight(24).fontColor($r('app.color.ink'))
          .placeholderColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
          .padding({ top: 10, bottom: 10, left: 0, right: 2 }).constraintSize({ minHeight: 44, maxHeight: 140 })
          .onChange((value: string) => {
            this.text = value;
            this.onDraft(value);
          })
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Stack({ alignContent: Alignment.Center }) {
            Row().width(40).height(40).borderRadius(20)
              .backgroundColor(!this.pending && (this.writing || this.hasContent()) ? $r('app.color.ink') : $r('app.color.send_disabled'))
            Image($r('app.media.send')).width(24).height(24).objectFit(ImageFit.Contain)
              .fillColor($r('app.color.launch_background'))
              .opacity(this.writing && !this.hasContent() ? 0 : 1)
              .scale({ x: this.writing && !this.hasContent() ? 0.6 : 1, y: this.writing && !this.hasContent() ? 0.6 : 1 })
              .animation({ duration: 150, curve: Curve.EaseOut })
            Row().width(15).height(15).borderRadius(3.5).backgroundColor($r('app.color.launch_background'))
              .opacity(this.writing && !this.hasContent() ? 1 : 0)
              .scale({ x: this.writing && !this.hasContent() ? 1 : 0.55, y: this.writing && !this.hasContent() ? 1 : 0.55 })
              .animation({ duration: 150, curve: Curve.EaseOut })
          }.width(44).height(44)
        }.padding(0).width(44).height(44).borderRadius(22).backgroundColor(Color.Transparent)
          .enabled(!this.pending && (this.writing || this.hasContent()) && (!this.busy || !this.hasContent()))
          .accessibilityText(this.writing ? (this.hasContent() ? '排队发送' : '停止生成') : '发送')
          .onClick(() => this.action())
      }.width('100%').alignItems(VerticalAlign.Bottom).padding(6).borderRadius(28).backgroundColor($r('app.color.surface'))
    }.width('100%')
  }
}

import { SheetInfo, FilePage, FileCard, FileRef, FilePoint, fileLabel, fileTitle, fileIssue } from '../core/files/FileTypes';
import { DocumentReader } from '../core/files/DocumentReader';
import { previewPage, previewNumber, previewOffset, previewCount, jumpTarget, FileView, PreviewLine, PreviewCell } from '../core/files/Viewer';

@Component
export struct FileStrip {
  @Prop cards: FileCard[] = [];
  @Prop removable: boolean = false;
  @Prop disabled: boolean = false;
  thumbnail: (id: string) => string = () => '';
  onPreview: (ref: FileRef) => void = () => {};
  private caption(card: FileCard): string {
    if (card.ref.focus) {
      const unit = card.meta.kind === 'pdf' ? '页' : (card.meta.kind === 'word' ? '段' :
        (card.meta.kind === 'slides' ? '张幻灯片' : (card.meta.kind === 'sheet' ? '条数据' : '行')));
      return '第 ' + card.ref.focus + ' ' + unit + (card.ref.ocr ? ' · 仅文字' : '');
    }
    if (card.nativePdf) { return '整份 PDF 将发送给当前模型'; }
    return card.meta.previewIssue || (card.ref.ocr ? '仅文字' : (card.ref.detail ? '高清' : fileLabel(card.meta)));
  }

  onRetry: (id: string, replace: boolean) => void = () => {};
  onRemove: (id: string) => void = () => {};

  build() {
    List({ space: 8 }) {
      ForEach(this.cards, (card: FileCard) => {
        ListItem() {
          Row({ space: 4 }) {
            if (card.status !== 'ready') {
              if (card.status === 'failed' || card.status === 'password') {
                Column({ space: 2 }) {
                  Text(card.meta.name).fontSize(13).fontColor($r('app.color.ink')).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(card.error || '等待解锁').fontSize(11).fontColor($r('app.color.warning')).maxLines(2)
                }.alignItems(HorizontalAlign.Start).width(130)
                Button(card.status === 'password' ? '解锁' : '重试').fontSize(13).height(44).padding(5)
                  .fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                  .onClick(() => this.onRetry(card.meta.id, false))
                Button('重选').fontSize(13).height(44).padding(5).fontColor($r('app.color.source'))
                  .backgroundColor(Color.Transparent).onClick(() => this.onRetry(card.meta.id, true))
              } else {
                LoadingProgress().height(22).width(22).color($r('app.color.source'))
                Column({ space: 3 }) {
                  Text(card.meta.name).fontSize(13).fontColor($r('app.color.ink')).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(card.status === 'inspecting' ? '正在读取…' : '正在导入…').fontSize(12).fontColor($r('app.color.secondary'))
                }.alignItems(HorizontalAlign.Start).width(114)
              }
            } else {
            Row({ space: 9 }) {
              if (card.meta.kind === 'image' && !card.meta.previewIssue) {
                Image(this.thumbnail(card.meta.id)).width(48).height(48).objectFit(ImageFit.Cover).borderRadius(10)
                  .accessibilityText('预览图片')
              } else {
                Text(card.meta.kind === 'code' ? '</>' : fileTitle(card.meta.kind))
                  .fontSize(13).fontWeight(FontWeight.Bold).fontColor(card.meta.kind === 'pdf' ?
                    $r('app.color.warning') : $r('app.color.source')).width(44).height(48)
                  .backgroundColor($r('app.color.launch_background')).borderRadius(10).textAlign(TextAlign.Center)
              }
              if (card.meta.kind !== 'image' || card.ref.detail || card.ref.ocr || card.meta.previewIssue) {
                Column({ space: 4 }) {
                  Text(card.meta.name).fontColor($r('app.color.ink')).fontSize(14).fontWeight(FontWeight.Medium)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width(120)
                  Text(this.caption(card))
                    .fontSize(11).fontColor(card.nativePdf ? $r('app.color.warning') : $r('app.color.secondary')).maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).width(card.nativePdf ? 148 : 120)
                }.alignItems(HorizontalAlign.Start)
              }
            }.onClick(() => this.onPreview(card.ref)).accessibilityText('预览 ' + card.meta.name)
            }
            if (this.removable) {
              Button({ type: ButtonType.Circle }) {
                Image($r('app.media.attachment_close')).width(20).height(20).fillColor($r('app.color.secondary'))
              }.width(44).height(44).padding(0).flexShrink(0).backgroundColor(Color.Transparent)
                .accessibilityText('移除 ' + card.meta.name).onClick(() => this.onRemove(card.meta.id))
            }
          }.height(64).borderRadius(17).padding({ left: 8, right: this.removable ? 2 : 8 })
            .backgroundColor($r('app.color.surface')).enabled(!this.disabled)
        }
      }, (c: FileCard, index: number): string => c.meta.id + '/' + index + '/' + c.status + c.error + JSON.stringify(c.ref) + c.nativePdf)
    }.height(66).width('100%').listDirection(Axis.Horizontal).scrollBar(BarState.Off)
  }
}

@Component
export struct AttachmentSheet {
  @Prop prior: FileCard[] = [];
  @Prop choosing: boolean = false;
  @Prop fileWeb: boolean = false;
  onRevoke: () => void = () => {};
  onSettings: () => void = () => {};
  @Prop temporary: boolean = false;
  @Prop showPasteError: boolean = false;
  onChoose: (action: string) => void = () => {};
  onReuse: (ref: FileRef) => void = () => {};
  onClose: () => void = () => {};

  @Builder
  Choice(icon: Resource, title: string, action: string) {
    Column({ space: 9 }) {
      Image(icon).width(25).height(25).fillColor($r('app.color.source'))
      Text(title).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }.height(86).layoutWeight(1).justifyContent(FlexAlign.Center).borderRadius(18)
      .backgroundColor($r('app.color.surface')).onClick(() => this.onChoose(action))
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row().width('100%').height('100%').backgroundColor('#66000000').onClick(() => this.onClose())
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text(this.choosing ? '你想问哪份资料？' : '添加附件').fontSize(21).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
            Blank()
            if (!this.choosing) {
              Button('模型能力').fontSize(14).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                .onClick(() => this.onSettings())
            }
            Button('关闭').fontSize(14).fontColor($r('app.color.secondary')).backgroundColor(Color.Transparent)
              .onClick(() => this.onClose())
          }.width('100%')
          if (!this.choosing) {
          Row({ space: 10 }) {
            this.Choice($r('app.media.camera'), '拍照', 'camera')
            this.Choice($r('app.media.photos'), '相册', 'album')
            this.Choice($r('app.media.folder'), '文件', 'document')
          }.width('100%')
          Row({ space: 8 }) {
            Text(this.showPasteError ? '未获粘贴授权，请再试一次' : '从剪贴板添加截图').fontSize(14)
              .fontColor($r('app.color.secondary')).layoutWeight(1)
            PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
              .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
                if (result === PasteButtonOnClickResult.SUCCESS) { this.onChoose('paste'); }
                else { this.showPasteError = true; }
              })
          }.width('100%').height(48)
          }
          if (this.prior.length) {
            Text(this.choosing ? '选中后回到草稿，确认后再发送' : '本对话附件').fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).width('100%')
            List({ space: 8 }) {
              ForEach(this.prior, (card: FileCard) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Text(fileTitle(card.meta.kind)).fontSize(13).fontColor($r('app.color.source'))
                    Text(card.meta.name).layoutWeight(1).fontSize(15).fontColor($r('app.color.ink')).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.choosing ? '选择' : '添加').fontSize(14).fontColor($r('app.color.source'))
                  }.width('100%').height(48).padding({ left: 12, right: 12 }).borderRadius(14)
                    .backgroundColor($r('app.color.surface')).onClick(() => this.onReuse(card.ref))
                }
              }, (card: FileCard): string => card.meta.id)
            }.width('100%').height(Math.min(this.prior.length * 56, 168))
              .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
          }
          if (this.fileWeb && !this.choosing) {
            Button('本聊天已允许查公开资料 · 撤销').fontSize(14).fontColor($r('app.color.source'))
              .backgroundColor(Color.Transparent).onClick(() => this.onRevoke())
          }
          Text('支持图片、PDF、Word、PPT、Excel、文本和代码。默认发送相关内容，整份发送会在卡片中注明。' +
            (this.temporary ? '临时聊天结束后清除附件。' : ''))
            .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary')).width('100%')
        }.width('100%').padding({ left: 20, right: 20, top: 14, bottom: 26 })
      }.width('100%').constraintSize({ maxHeight: '90%' }).backgroundColor($r('app.color.launch_background'))
        .borderRadius({ topLeft: 26, topRight: 26 }).clip(true)
    }.height('100%').width('100%')
  }
}

@Component
export struct PasswordSheet {
  @Prop retry: boolean = false;
  @State private password: string = '';
  onAnswer: (password: string) => void = () => {};

  build() {
    Column({ space: 16 }) {
      Text(this.retry ? '密码不正确，请重试' : '解锁 PDF').fontSize(22).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink')).width('100%')
      Text('密码只用于本机打开文档，锁屏后需要重新输入。').width('100%').fontSize(14).fontColor($r('app.color.secondary'))
      TextInput({ text: this.password, placeholder: 'PDF 密码' }).type(InputType.Password).enableAutoFill(false)
        .onChange((s: string) => { this.password = s; })
      Row({ space: 10 }) {
        Button('取消').fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
          .onClick(() => { this.password = ''; this.onAnswer(''); })
        Button('解锁').fontColor($r('app.color.launch_background')).backgroundColor($r('app.color.ink'))
          .enabled(!!this.password).onClick(() => { this.onAnswer(this.password); this.password = ''; })
      }.width('100%').justifyContent(FlexAlign.End)
    }.padding(26).width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor($r('app.color.launch_background'))
  }
}

@Component
export struct FilePreview {
  @Prop card: FileCard;
  @Prop point: FilePoint;
  @Prop thread: string = '';
  @Prop draft: boolean = false;
  @Prop index: number = 0;
  @Prop count: number = 0;
  @State private view: FileView = new FileView();
  @State private busy: boolean = true;
  @State private issue: string = '';
  @State private zoom: number = 1;
  @State private whole: boolean = false;
  @State private jump: string = '';
  @State private jumpError: string = '';
  @State private panX: number = 0;
  @State private panY: number = 0;
  private originX: number = 0;
  private originY: number = 0;
  private frameWidth: number = 0;
  private frameHeight: number = 0;
  private ratio: number = 1;
  @State private query: string = '';
  @State private at: number = 1;
  private sequence: number = 0;
  onAsk: (position: number) => void = () => {};
  private scroller: Scroller = new Scroller();
  private startZoom: number = 1;
  reader?: DocumentReader;
  onClose: () => void = () => {};
  onAction: (action: string) => void = () => {};

  aboutToAppear(): void {
    this.load(previewNumber(this.card.meta, this.point));
  }

  aboutToDisappear(): void {
    this.sequence++;
    this.view = new FileView();
  }

  private move(x: number, y: number): void {
    const width = Math.min(this.frameWidth, this.frameHeight * this.ratio);
    const height = Math.min(this.frameHeight, this.frameWidth / this.ratio);
    this.panX = previewOffset(x, this.frameWidth, width, this.zoom);
    this.panY = previewOffset(y, this.frameHeight, height, this.zoom);
  }

  private beginMove(): void {
    this.startZoom = this.zoom;
    this.originX = this.panX;
    this.originY = this.panY;
  }

  private magnify(next: number, x: number, y: number): void {
    this.zoom = Math.max(1, Math.min(8, next));
    const factor = this.zoom / this.startZoom;
    this.move(this.originX * factor + (x - this.frameWidth / 2) * (1 - factor),
      this.originY * factor + (y - this.frameHeight / 2) * (1 - factor));
  }

  private goTo(): void {
    const target = jumpTarget(this.card.meta, this.jump);
    if (!target) {
      this.jumpError = this.card.meta.kind === 'pdf' ? '页码应在 1 到 ' + this.card.meta.pages + ' 之间' :
        '行号应在 1 到 ' + this.card.meta.lines + ' 之间';
      return;
    }
    this.load(previewNumber(this.card.meta, target), target);
  }

  private remember(value: number): void {
    if (this.card.meta.kind === 'image') { return; }
    this.at = value;
    try { this.reader?.store.rememberPosition(this.thread, this.card.meta.id, value); } catch {}
  }

  private async search(): Promise<void> {
    if (!this.reader || this.busy || !this.query.trim()) { return; }
    const epoch = ++this.sequence;
    this.busy = true;
    const key = this.query.toLowerCase().trim();
    const meta = this.card.meta;
    const point = new FilePoint();
    const pdf = meta.kind === 'pdf';
    const first = pdf && this.at < meta.pages ? this.at + 1 : 1;
    let fallback = 0;
    const match = (page: FilePage): boolean => {
      const offset = page.text.toLowerCase().indexOf(key);
      if (offset < 0) { return true; }
      if (pdf) { point.page = page.page; }
      else {
        const line = page.first + page.text.slice(0, offset).split('\n').length - 1;
        if (!fallback) { fallback = line; }
        let n = offset;
        while (n >= 0) {
          const found = page.first + page.text.slice(0, n).split('\n').length - 1;
          if (found > this.at) { point.first = found; point.last = found; break; }
          const newline = page.text.indexOf('\n', n);
          n = newline < 0 ? -1 : page.text.toLowerCase().indexOf(key, newline + 1);
        }
      }
      return !(point.page || point.first);
    };
    const live = (): boolean => this.sequence === epoch;
    try {
      await this.reader.scan(this.thread, meta, first, meta.pages, false, live, match);
      if (pdf && !point.page && first > 1) { await this.reader.scan(this.thread, meta, 1, first - 1, false, live, match); }
      if (!live()) { return; }
      if (!point.first && fallback) { point.first = fallback; point.last = fallback; }
      if (!point.first && !point.page) { this.jumpError = '可提取文字中未找到，扫描页可能没有文字层。'; return; }
      await this.load(previewNumber(meta, point), point);
    } catch (error) {
      if (live()) { this.jumpError = fileIssue(error as Error); }
    } finally {
      if (live()) { this.busy = false; }
    }
  }

  private async load(n: number, location?: FilePoint): Promise<void> {
    const epoch = ++this.sequence;
    this.busy = true;
    this.issue = '';
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.jumpError = '';
    try {
      if (!this.reader) { throw new Error('附件不可用。'); }
      const result = await previewPage(this.reader, this.thread, this.card.meta, location ?? this.point, n,
        (): boolean => this.sequence === epoch, this.whole);
      if (epoch !== this.sequence) { return; }
      this.view = result;
      this.remember(result.lines[result.focus]?.n ?? n);
      this.jump = '';
      if (result.lines.length) {
        setTimeout(() => {
          if (epoch === this.sequence) { this.scroller.scrollToIndex(result.focus, false, ScrollAlign.START); }
        }, 60);
      }
    } catch (error) {
      if (epoch === this.sequence) {
        const failed = new FileView();
        failed.number = n;
        failed.total = previewCount(this.card.meta);
        this.view = failed;
        this.issue = fileIssue(error as Error);
      }
    } finally {
      if (epoch === this.sequence) { this.busy = false; }
    }
  }

  private cellsAt(line: PreviewLine, change: number): void {
    line.at = Math.max(0, Math.min(line.cells.length - 1, line.at + change));
    const next = new FileView();
    next.number = this.view.number;
    next.total = this.view.total;
    next.caption = this.view.caption;
    next.focus = this.view.focus;
    next.lines = this.view.lines.slice();
    this.view = next;
  }

  @Builder
  Control(text: string, action: string, enabled: boolean) {
    Button(text).height(40).padding({ left: 10, right: 10 }).fontSize(14).fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
      .enabled(enabled).onClick(() => this.onAction(action))
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(this.card.meta.name).fontSize(18).fontWeight(FontWeight.Medium).maxLines(1).fontColor($r('app.color.ink'))
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(fileLabel(this.card.meta)).fontSize(12).fontColor($r('app.color.secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('完成').fontSize(15).fontColor($r('app.color.source')).backgroundColor(Color.Transparent).onClick(() => this.onClose())
      }.width('100%')
      if (this.card.meta.warning) {
        Text(this.card.meta.warning).fontSize(12).fontColor($r('app.color.secondary')).width('100%')
      }
      if (this.card.meta.kind !== 'image') {
        Row({ space: 6 }) {
          TextInput({ text: this.query, placeholder: '搜索文档文字' }).layoutWeight(1).height(36).fontSize(14)
            .maxLength(80).onChange((value: string) => { this.query = value; }).onSubmit(() => { this.search(); })
          Button(this.busy && this.query ? '取消' : '查找下一个').height(36).fontSize(13).fontColor($r('app.color.source'))
            .backgroundColor($r('app.color.surface')).enabled(!!this.query.trim())
            .onClick(() => { if (this.busy) { this.sequence++; this.busy = false; } else { this.search(); } })
        }.width('100%')
      }
      if (this.card.meta.outline?.length) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.card.meta.outline, (chapter: string) => {
              Button(chapter).height(34).fontSize(13).fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
                .onClick(() => { this.jump = chapter.split(' · ')[0]; this.goTo(); })
            }, (chapter: string, i: number): string => i + chapter)
          }
        }.width('100%').height(36).scrollable(ScrollDirection.Horizontal)
      }
      if (this.card.meta.sheets) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.card.meta.sheets, (sheet: SheetInfo) => {
              Button(sheet.name).fontSize(13).height(32).fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
                .onClick(() => { this.jump = sheet.first.toString(); this.goTo(); })
            }, (sheet: SheetInfo): string => sheet.name)
          }
        }.width('100%').height(36).scrollable(ScrollDirection.Horizontal)
      }
      if (this.busy || this.issue) {
        Text(this.issue || '正在本机打开…').fontSize(15).fontColor($r('app.color.secondary')).layoutWeight(1)
      } else if (this.view.image) {
        Stack() {
          Image(this.view.image).width('100%').height('100%').objectFit(ImageFit.Contain)
            .scale({ x: this.zoom, y: this.zoom }).translate({ x: this.panX, y: this.panY }).draggable(false)
            .onComplete((event) => {
              if (event && event.height > 0 && event.width > 0) {
                this.ratio = event.width / event.height;
                this.move(this.panX, this.panY);
              }
            })
        }.layoutWeight(1).width('100%').clip(true).borderRadius(12).backgroundColor($r('app.color.surface'))
          .onAreaChange((old: Area, area: Area) => {
            this.frameWidth = Number(area.width);
            this.frameHeight = Number(area.height);
            this.move(this.panX, this.panY);
          })
          .gesture(GestureGroup(GestureMode.Exclusive,
            PinchGesture().onActionStart(() => this.beginMove())
              .onActionUpdate((event: GestureEvent) => {
                this.magnify(this.startZoom * event.scale, event.pinchCenterX, event.pinchCenterY);
              }),
            PanGesture({ fingers: 1, distance: 5 }).onActionStart(() => this.beginMove())
              .onActionUpdate((event: GestureEvent) => {
                this.move(this.originX + event.offsetX, this.originY + event.offsetY);
              }).onActionEnd((event: GestureEvent) => {
                if (this.card.meta.kind === 'image' && this.zoom === 1 && Math.abs(event.offsetX) > 52 &&
                  Math.abs(event.offsetX) > Math.abs(event.offsetY)) {
                  this.onAction(event.offsetX < 0 ? 'nextImage' : 'previousImage');
                }
              }),
            TapGesture().onAction((event: GestureEvent) => {
              this.beginMove();
              this.magnify(this.zoom === 1 ? 2.5 : 1, event.fingerList[0]?.localX ?? this.frameWidth / 2,
                event.fingerList[0]?.localY ?? this.frameHeight / 2);
            })
          ))
      } else {
        List({ scroller: this.scroller }) {
          ForEach(this.view.lines, (line: PreviewLine) => {
            ListItem() {
              Row({ space: 8 }) {
                Text(line.row || line.n.toString()).fontSize(12).fontColor($r('app.color.secondary')).width(48).textAlign(TextAlign.End)
                if (this.card.meta.kind === 'sheet') {
                  Scroll() {
                    Row({ space: 2 }) {
                      if (line.at > 0) {
                        Button('‹').width(32).height(40).onClick(() => this.cellsAt(line, -12))
                      }
                      ForEach(line.cells.slice(line.at, line.at + 12), (cell: PreviewCell) => {
                        Column({ space: 3 }) {
                          Text(cell.address || line.sheet).fontWeight(FontWeight.Medium).fontSize(11)
                            .fontColor(cell.focus ? $r('app.color.launch_background') : $r('app.color.source'))
                          Text(cell.value).fontSize(14).fontColor(cell.focus ? $r('app.color.launch_background') : $r('app.color.ink'))
                            .copyOption(CopyOptions.LocalDevice)
                        }.alignItems(HorizontalAlign.Start).padding(8).constraintSize({ minWidth: 94, maxWidth: 240 })
                          .borderRadius(6).backgroundColor(cell.focus ? $r('app.color.ink') : $r('app.color.surface'))
                      }, (cell: PreviewCell, i: number): string => cell.address + i + '/' + line.at)
                      if (line.at + 12 < line.cells.length) {
                        Button('›').width(32).height(40).onClick(() => this.cellsAt(line, 12))
                      }
                    }
                  }.scrollable(ScrollDirection.Horizontal).layoutWeight(1).align(Alignment.Start)
                } else {
                  Text(line.text || ' ').fontSize(this.card.meta.kind === 'word' || this.card.meta.kind === 'slides' ? 17 : 14)
                    .fontFamily(this.card.meta.kind === 'code' ? 'monospace' : 'sans-serif').lineHeight(24).layoutWeight(1)
                    .fontColor(line.focus || line.n === this.at ? $r('app.color.source') : $r('app.color.ink'))
                    .copyOption(CopyOptions.LocalDevice)
                }
              }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 2, bottom: 2 })
                .onClick(() => this.remember(line.n))
                .backgroundColor(line.focus ? $r('app.color.surface') : Color.Transparent)
            }
          }, (line: PreviewLine): string => line.n + '/' + line.focus + '/' + this.view.number + '/' + (line.n === this.at) + '/' + line.at)
        }.layoutWeight(1).width('100%')
      }
      Text(this.jumpError || this.view.caption).fontColor(this.jumpError ? $r('app.color.warning') : $r('app.color.secondary')).fontSize(13)
      if (this.view.total > 1 || this.view.lines.length > 1) {
        Row({ space: 6 }) {
          Button('上一页').fontSize(13).padding({ left: 9, right: 9 }).enabled(!this.busy && this.view.number > 1).onClick(() => this.load(this.view.number - 1))
            .fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
          TextInput({ text: this.jump, placeholder: this.card.meta.kind === 'pdf' ? '页码' : '行号' }).type(InputType.Number)
            .fontSize(13).layoutWeight(1).maxLength(8).onChange((value: string) => { this.jump = value; this.jumpError = ''; })
            .onSubmit(() => { if (!this.busy) { this.goTo(); } })
          Button('跳转').fontSize(13).padding({ left: 9, right: 9 }).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
            .enabled(!this.busy && !!this.jump).onClick(() => this.goTo())
          Button('下一页').fontSize(13).padding({ left: 9, right: 9 }).enabled(!this.busy && this.view.number < this.view.total)
            .onClick(() => this.load(this.view.number + 1)).fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
        }.width('100%')
      } else if (this.point.region && this.point.region !== 'full') {
        Button(this.whole ? '查看引用区域' : '查看全图').onClick(() => { this.whole = !this.whole; this.load(1); })
          .fontColor($r('app.color.source')).backgroundColor($r('app.color.surface'))
      }
      if (this.card.meta.kind !== 'image' && !this.busy && !this.issue) {
        Button(this.card.meta.kind === 'pdf' ? '询问第 ' + this.at + ' 页' : '询问当前位置 · ' + this.at)
          .width('100%').height(42).backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
          .onClick(() => this.onAsk(this.at))
      }
      if (this.issue && !this.busy) {
        Button('重试打开').onClick(() => this.load(this.view.number))
      }
      if (this.draft) {
        Scroll() {
          Row({ space: 6 }) {
            if (this.card.ref.focus) { this.Control('取消指定位置', 'resetFocus', true) }
            if (this.card.meta.kind === 'pdf' && this.card.meta.pages <= 10 && !this.card.meta.protectedPdf && !this.card.meta.encrypted) {
              this.Control(this.card.ref.pagesOnly ? '✓ 仅按页' : '按页发送', 'pagesOnly', true)
            }
            if (this.count > 1) {
              this.Control('前移', 'before', this.index > 0)
              this.Control('后移', 'after', this.index < this.count - 1)
            }
            if (this.card.meta.kind === 'image' || this.card.meta.kind === 'pdf') {
              this.Control(!this.card.ref.ocr && !this.card.ref.detail ? '✓ 自动' : '自动', 'auto', true)
              this.Control(this.card.ref.detail ? '✓ 高清' : '高清', 'detail', true)
              this.Control(this.card.ref.ocr ? '✓ 仅文字' : '仅文字', 'ocr', true)
            }
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').height(44)
      } else {
        this.Control('添加到输入框', 'reuse', true)
      }
    }.width('100%').height('100%').padding(14).backgroundColor($r('app.color.launch_background'))
  }
}

import { FileCitation } from '../core/files/FileTypes';
import { FormulaReply } from './FormulaReply';
import { hasFormula } from '../core/Formula';
import { SearchInfo, SourceLink, SearchSpan, searchLabel, displaySpans, publicHost } from '../core/WebSearch';

@Component
export struct SearchReply {
  @Prop content: string;
  @Prop info: SearchInfo = new SearchInfo();
  @Prop web: boolean = true;
  @Prop files: FileCitation[] = [];
  onFile: (point: FileCitation) => void = () => {};
  onVisit: (link: SourceLink) => void = () => {};
  onList: (info: SearchInfo) => void = () => {};

  build() {
    Column({ space: 8 }) {
      if (this.web) {
        Text(searchLabel(this.info)).fontSize(13).lineHeight(20)
        .fontColor(this.info.completed && !this.info.interrupted ? $r('app.color.secondary') : $r('app.color.warning'))
      }
      if (hasFormula(this.content)) {
        FormulaReply({ content: this.content, info: this.info, onVisit: this.onVisit, files: this.files, onFile: this.onFile })
      } else {
        this.PlainText()
      }
      if (this.info.sources.length > 0) {
        this.SourcesButton()
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  PlainText() {
    Text() {
      ForEach(displaySpans(this.content, this.info, this.files), (part: SearchSpan) => {
        if (part.source < -1) {
          Span(part.text).fontWeight(FontWeight.Medium).fontColor($r('app.color.source'))
            .decoration({ type: TextDecorationType.Underline }).onClick(() => this.onFile(this.files[-2 - part.source]))
        } else if (part.source < 0) {
          Span(part.text)
        } else {
          Span(part.text).fontWeight(FontWeight.Medium).fontColor($r('app.color.source'))
            .decoration({ type: TextDecorationType.Underline })
            .onClick(() => this.onVisit(this.info.sources[part.source]))
        }
      }, (item: SearchSpan, index: number): string => index.toString() + '-' + item.source)
    }.fontSize(16).lineHeight(26).fontColor($r('app.color.ink')).width('100%').copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  SourcesButton() {
    Button('来源  ' + this.info.sources.length + '    ›').fontSize(14).height(36)
      .backgroundColor($r('app.color.surface')).fontColor($r('app.color.source'))
      .accessibilityText('查看 ' + this.info.sources.length + ' 个网页来源')
      .onClick(() => this.onList(this.info))
  }
}

@Component
export struct SourcePanel {
  @Prop info: SearchInfo;
  onVisit: (link: SourceLink) => void = () => {};
  onClose: () => void = () => {};

  @Builder
  LinkRow(source: SourceLink, number: number) {
    Row({ space: 12 }) {
      if (source.cited) {
        Text('[' + number + ']').fontSize(15).fontColor($r('app.color.source'))
      }
      Column({ space: 5 }) {
        Text(source.title).fontSize(16).lineHeight(23).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.ink')).width('100%')
        Text(publicHost(source.url)).fontSize(13).fontColor($r('app.color.source')).width('100%')
        Text(source.published ? '网页发布时间  ' + source.published : '网页发布时间不详')
          .fontSize(12).fontColor($r('app.color.secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text('↗').fontSize(17).fontColor($r('app.color.secondary'))
    }.width('100%').padding(14).borderRadius(16).backgroundColor($r('app.color.surface'))
      .accessibilityText('查看来源 ' + source.title + '，' + publicHost(source.url)).onClick(() => this.onVisit(source))
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('网页来源').layoutWeight(1).fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        Button('完成').height(40).backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink'))
          .onClick(() => this.onClose())
      }.width('100%')
      Text(searchLabel(this.info)).fontSize(14).fontColor($r('app.color.secondary')).width('100%')
      if (this.info.http) {
        Text('HTTP ' + this.info.http + '  ·  ' + (this.info.elapsedMs / 1000).toFixed(1) + ' 秒')
          .fontSize(12).fontColor($r('app.color.secondary')).width('100%')
      }
      if (this.info.at > 0) {
        Text('回答接收时间  ' + new Date(this.info.at).toLocaleString()).fontSize(12)
          .fontColor($r('app.color.secondary')).width('100%')
      }
      List({ space: 10 }) {
        ForEach(this.info.sources, (item: SourceLink, index: number) => {
          ListItem() {
            Column({ space: 10 }) {
              if (index === 0 || this.info.sources[index - 1].cited !== item.cited) {
                Text(item.cited ? '回答引用' : '其他查阅网页').fontWeight(FontWeight.Medium)
                  .fontSize(15).fontColor($r('app.color.ink')).width('100%').margin({ top: 8 })
              }
              this.LinkRow(item, index + 1)
            }.width('100%')
          }
        }, (item: SourceLink): string => item.url)
      }.width('100%').layoutWeight(1)
    }.width('100%').height('100%').padding(18).backgroundColor($r('app.color.launch_background'))
  }
}

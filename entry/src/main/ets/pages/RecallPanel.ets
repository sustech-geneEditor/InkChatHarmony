import { RecallCard } from '../core/MemoryRetriever';
import { MemoryUsage } from '../core/MemorySummarizer';
import { memoryDay } from '../core/MemoryDatabase';

@Component
export struct RecallPanel {
  @Prop view: string;
  @Prop cards: RecallCard[];
  @Prop usage: MemoryUsage;
  @Prop cost: number;
  @State private query: string = '';
  onClose: () => void = () => {};
  onSearch: (q: string) => void = () => {};
  onOpen: (card: RecallCard) => void = () => {};
  onForget: (card: RecallCard) => void = () => {};

  private title(): string {
    switch (this.view) {
      case 'recent': return '最近动态 · 7 天';
      case 'projects': return '项目与经历';
      case 'search': return '搜索历史记忆';
      case 'choose': return '想继续哪一段？';
      case 'usage': return '记忆用量';
      case 'evidence': return '画像依据';
      default: return '这次引用的记忆';
    }
  }

  private forget(card: RecallCard): void {
    this.getUIContext().showAlertDialog({
      title: '忘记这段经历？',
      message: '移除这轮问答的检索记录和失去依据的自动画像。原对话仍保留。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '忘记', fontColor: '#BB3024', action: () => this.onForget(card) }
    });
  }

  @Builder
  Line(label: string, value: string) {
    Row() {
      Text(label).fontSize(15).fontColor($r('app.color.secondary')).layoutWeight(1)
      Text(value).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }.width('100%').padding(12)
  }

  @Builder
  Statistics() {
    Column({ space: 6 }) {
      this.Line('今日整理 · 所有连接', this.usage.calls + ' / 3 次')
      this.Line('整理输入估算', this.usage.estimate + ' tokens')
      this.Line('有用量回执的整理', this.usage.metered + ' 次')
      this.Line('回执合计 · 输入 / 输出', this.usage.actualIn + ' / ' + this.usage.actualOut)
      this.Line('当前账号 · 待整理', this.usage.pending + ' 轮')
      this.Line('今日附带记忆估算', this.usage.context + ' tokens')
      Text('普通回复只统计当前账号额外附带的记忆。整理按本地日期计次，失败与取消也占次数。估算仅供参考，费用以服务商账单为准。')
        .fontSize(14).lineHeight(22).fontColor($r('app.color.secondary')).padding(12)
      Text(this.usage.local).fontColor($r('app.color.source')).fontSize(14).padding(12)
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.surface')).borderRadius(16)
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text(this.title()).fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1).fontColor($r('app.color.ink'))
        Button('关闭').backgroundColor(Color.Transparent).fontColor($r('app.color.secondary')).onClick(() => this.onClose())
      }.width('100%')
      if (this.view === 'usage') {
        Scroll() {
          this.Statistics()
        }.layoutWeight(1).align(Alignment.Top)
      } else {
        if (this.view === 'search') {
          Row({ space: 8 }) {
            TextInput({ text: this.query, placeholder: '关键词、报错编号或日期' }).layoutWeight(1).maxLength(128)
              .onChange((s: string) => { this.query = s; }).onSubmit(() => this.onSearch(this.query))
            Button('查找').fontSize(14).onClick(() => this.onSearch(this.query))
          }.width('100%')
        } else if (this.view === 'refs') {
          Text('发送时约 ' + this.cost + ' tokens · 仅展示仍可查看的来源').fontSize(13).fontColor($r('app.color.secondary'))
        } else if (this.view === 'choose') {
          Text('选择后会携带该段背景发送问题。关闭可返回修改。').fontSize(14).fontColor($r('app.color.secondary'))
        }
        if (!this.cards.length) {
          Text('暂无可显示的记录。').fontSize(15).fontColor($r('app.color.secondary')).padding(24)
        }
        List({ space: 12 }) {
          ForEach(this.cards, (card: RecallCard) => {
            ListItem() {
              Column({ space: 9 }) {
                Text(card.topic).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
                if (card.thread) {
                  Text(card.at ? memoryDay(card.at) : '时间不详').fontSize(12).fontColor($r('app.color.secondary'))
                }
                Text(card.excerpt).fontSize(15).lineHeight(22).fontColor($r('app.color.ink')).maxLines(6)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (card.digest) {
                  Text(card.digest).fontSize(14).lineHeight(21).fontColor($r('app.color.secondary'))
                }
                Row() {
                  Button(this.view === 'choose' ? '继续这段' : (card.thread ? '查看原文' : '管理画像'))
                    .fontSize(14).height(36).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
                    .onClick(() => this.onOpen(card))
                  Blank()
                  if (this.view !== 'choose' && card.thread) {
                    Button('忘记').fontSize(14).height(36).fontColor($r('app.color.warning'))
                      .backgroundColor(Color.Transparent).onClick(() => this.forget(card))
                  }
                }.width('100%')
              }.padding(14).width('100%').alignItems(HorizontalAlign.Start)
                .backgroundColor($r('app.color.surface')).borderRadius(16)
            }
          }, (card: RecallCard): string => card.id + card.digest)
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%').padding(18).backgroundColor($r('app.color.launch_background'))
  }
}

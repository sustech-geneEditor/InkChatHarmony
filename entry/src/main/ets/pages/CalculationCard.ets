import { CalculationCardData, DcfGrid, PlotData, PriceSource, recalculate } from '../core/finance/CalculationSession';
import { SourceLink } from '../core/WebSearch';
import { readable, revisedDCF } from '../core/finance/engine.js';

@Component
struct FinancePlot {
  @Prop plot: PlotData;
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private draw(): void {
    const ctx = this.ctx;
    const dual = this.plot.kind === 'dual' && this.plot.series.length === 2;
    const w = ctx.width - (dual ? 106 : 58);
    const h = ctx.height - 32;
    if (w <= 10 || h <= 10) { return; }
    const data = this.plot;
    const all: number[] = [];
    const colors = ['#388F80', '#9C79CF', '#D18B4A', '#5289C3', '#B96778', '#5C98AD', '#968051', '#858296'];
    data.series.forEach((v: number[], index: number) => {
      if (!dual || index === 0) { all.push(...v); }
    });
    const right = dual ? data.series[1] : all;
    const base = Math.min(...right);
    const range = Math.max(...right) - base || 1;
    const n = data.series[0].length;
    const bar = ['bar', 'stack', 'histogram'].includes(data.kind);
    const stacked = data.kind === 'stack';
    const positive = new Array<number>(n).fill(0);
    const negative = new Array<number>(n).fill(0);
    if (stacked) {
      data.series.forEach((v: number[]) => v.forEach((p: number, j: number) => {
        if (p > 0) { positive[j] += p; } else { negative[j] += p; }
      }));
      all.push(...positive, ...negative);
      positive.fill(0);
      negative.fill(0);
    }
    if (bar) { all.push(0); }
    const low = Math.min(...all);
    const high = Math.max(...all);
    const span = high - low || 1;
    const y = (p: number): number => 10 + h - h * (p - low) / span;
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    ctx.font = '10vp sans-serif';
    ctx.lineWidth = 1;
    for (let i = 0; i <= 4; i++) {
      const at = low + span * i / 4;
      ctx.fillStyle = '#858593';
      ctx.fillText(String(Number(at.toPrecision(4))), 0, y(at) + 3, 46);
      if (dual) {
        ctx.fillStyle = colors[1];
        ctx.fillText(String(Number((base + range * i / 4).toPrecision(4))), 56 + w, y(at) + 3, 46);
      }
      ctx.strokeStyle = '#8A8A962D';
      ctx.beginPath();
      ctx.moveTo(51, y(at));
      ctx.lineTo(51 + w, y(at));
      ctx.stroke();
    }
    const minX = Math.min(...data.x);
    const dx = Math.max(...data.x) - minX || 1;
    data.series.forEach((v: number[], i: number) => {
      const color = colors[i % colors.length];
      ctx.fillStyle = color;
      ctx.strokeStyle = color;
      ctx.lineWidth = 2;
      ctx.beginPath();
      v.forEach((p: number, j: number) => {
        if (dual && i === 1) { p = low + span * (p - base) / range; }
        const x = 51 + w * (data.x.length ? (data.x[j] - minX) / dx : j / Math.max(1, n - 1));
        if (data.kind === 'heatmap') {
          ctx.globalAlpha = 0.18 + 0.8 * (p - low) / span;
          ctx.fillStyle = colors[0];
          ctx.fillRect(51 + w * j / n, 10 + h * i / data.series.length, w / n - 1, h / data.series.length - 1);
          ctx.globalAlpha = 1;
        } else if (bar) {
          const step = w / n;
          const size = step * 0.8 / (stacked ? 1 : data.series.length);
          const offset = stacked ? (p > 0 ? positive[j] : negative[j]) : 0;
          ctx.fillRect(51 + step * (j + 0.1) + (stacked ? 0 : size * i), y(offset), size, y(offset + p) - y(offset));
          if (p > 0) { positive[j] += p; } else { negative[j] += p; }
        } else if (data.kind === 'scatter' || v.length === 1) {
          ctx.fillRect(x - 2, y(p) - 2, 4, 4);
        } else if (data.kind === 'box') {
          if (j === 2) {
            const center = 51 + w * (i + 0.5) / data.series.length;
            ctx.moveTo(center, y(v[0]));
            ctx.lineTo(center, y(v[4]));
            ctx.strokeRect(center - 9, y(v[3]), 18, y(v[1]) - y(v[3]));
            ctx.moveTo(center - 9, y(p));
            ctx.lineTo(center + 9, y(p));
          }
        } else if (j === 0) { ctx.moveTo(x, y(p)); } else { ctx.lineTo(x, y(p)); }
      });
      ctx.stroke();
    });
    ctx.fillStyle = '#858593';
    ctx.fillText(String(data.labels[0]), 51, h + 26, w * 0.44);
    ctx.textAlign = 'right';
    ctx.fillText(String(data.labels[n - 1]) + ' ' + data.unit, 51 + w, h + 26, w * 0.49);
    ctx.textAlign = 'left';
  }

  build() {
    Column() {
      Canvas(this.ctx).width('100%').height(158).onReady(() => this.draw())
      if (this.plot.legend.length) {
        Text(this.plot.legend.join('  ·  ')).fontSize(12).fontColor($r('app.color.secondary'))
      }
    }
  }
}

@Component
export struct CalculationCard {
  @Prop card: CalculationCardData;
  @State private open: boolean = false;
  @State private editing: boolean = false;
  @State private busy: boolean = false;
  @State private draft: string = '';
  @State private issue: string = '';
  @State private rateIndex: number = 2;
  @State private growthIndex: number = 2;
  onLink: (link: SourceLink) => void = () => {};
  onSave: (data: CalculationCardData) => void = () => {};

  private source(link: PriceSource): void {
    const item = new SourceLink();
    item.title = link.provider;
    item.url = link.url;
    this.onLink(item);
  }

  private percent(n: number): string {
    return String(Number((n * 100).toFixed(2))) + '%';
  }

  @Builder
  Matrix(grid: DcfGrid) {
    Column({ space: 4 }) {
      Text('每股估值 · 纵向看折现率，横向看永续增长率').fontSize(12).fontColor($r('app.color.secondary'))
      Row({ space: 3 }) {
        Text('折现率').fontSize(10).width(43).fontColor($r('app.color.secondary'))
        ForEach(grid.growths, (g: number) => {
          Text(this.percent(g)).textAlign(TextAlign.Center).fontSize(10).fontColor($r('app.color.secondary')).layoutWeight(1)
        })
      }.width('100%')
      ForEach(grid.rates, (rate: number, i: number) => {
        Row({ space: 3 }) {
          Text(this.percent(rate)).fontSize(11).fontColor($r('app.color.secondary')).width(43)
          ForEach(grid.cells[i], (cell: string, j: number) => {
            Text(cell).height(36).layoutWeight(1).textAlign(TextAlign.Center).fontSize(11)
              .minFontSize(8).maxFontSize(11).maxLines(1).borderRadius(6)
              .backgroundColor(i === this.rateIndex && j === this.growthIndex ? '#38796E' : '#2438796E')
              .fontColor(i === this.rateIndex && j === this.growthIndex ? Color.White : $r('app.color.ink'))
              .onClick(() => {
                if (cell !== '—') {
                  this.rateIndex = i;
                  this.growthIndex = j;
                }
              })
          }, (_cell: string, j: number) => String(j))
        }.width('100%')
      })
      Text('折现 ' + this.percent(grid.rates[this.rateIndex]) + '  ·  增长 ' + this.percent(grid.growths[this.growthIndex]) +
        '  ·  每股 ' + grid.cells[this.rateIndex][this.growthIndex]).fontSize(13).fontColor($r('app.color.ink'))
      if (this.card.input && (this.rateIndex !== 2 || this.growthIndex !== 2)) {
        Button('仅调整这两个参数 · 另存测算').height(36).fontSize(13).enabled(!this.busy)
          .onClick(() => {
            this.draft = revisedDCF(this.card.input, grid.rates[this.rateIndex], grid.growths[this.growthIndex]);
            this.updateValue();
          })
      }
    }.width('100%')
  }

  private async updateValue(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.issue = '';
    try {
      const data = await recalculate(this.card.name, this.draft);
      data.basis = '修改自 [' + this.card.id + '] · 仅本机重算';
      this.onSave(data);
      this.editing = false;
    } catch {
      this.issue = '请检查数字、单位及参数格式。引用原表时请回到聊天重新计算。';
    } finally { this.busy = false; }
  }

  @Builder
  Section(title: string, body: string) {
    Column({ space: 4 }) {
      Text(title).fontSize(12).fontColor($r('app.color.secondary'))
      Text(body).fontSize(14).lineHeight(22).fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 9 }) {
        Text('[' + this.card.id + ']').fontColor($r('app.color.source')).fontSize(14).fontWeight(FontWeight.Medium)
        Text(this.card.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).layoutWeight(1)
        Text(this.card.status + (this.open ? '  ⌃' : '  ⌄')).fontSize(12)
          .fontColor(['待核实','来源冲突','缺少数据'].includes(this.card.status) ? $r('app.color.warning') : $r('app.color.secondary'))
      }.width('100%').height(32).onClick(() => this.open = !this.open)
      if (this.card.chart) { FinancePlot({ plot: this.card.chart }) }
      if (this.open) {
        if (this.card.grid) { this.Matrix(this.card.grid) }
        if (this.issue) { Text(this.issue).fontColor($r('app.color.warning')).fontSize(13) }
        this.Section('结果与步骤', readable(this.card.summary))
        this.Section('计算方法', this.card.formula)
        this.Section('依据 · ' + new Date(this.card.time).toLocaleString(), this.card.basis + '\n' + this.card.precision)
        ForEach(this.card.links, (link: PriceSource) => {
          Button(link.provider + '  ↗').fontSize(13).height(34).backgroundColor(Color.Transparent)
            .fontColor($r('app.color.source')).onClick(() => this.source(link))
        })
        if (this.card.input) {
          this.Section('输入与假设', readable(this.card.input))
          if (this.card.name !== 'get_market_data' && !/"(ref|priceRefs|id)":/.test(this.card.input)) {
            if (this.editing) {
              TextArea({ text: this.draft }).height(110).fontSize(14).fontColor($r('app.color.ink'))
                .onChange((v: string) => this.draft = v)
              Text('利率填小数，如 3% 填 0.03。仅修改数字，保留原参数名。').fontSize(12).fontColor($r('app.color.secondary'))
              Row({ space: 8 }) {
                Button('取消').fontSize(13).backgroundColor(Color.Transparent).fontColor($r('app.color.secondary'))
                  .onClick(() => this.editing = false)
                Button('本机重算 · 保留原版').fontSize(13).enabled(!this.busy).onClick(() => this.updateValue())
              }
            } else {
              Button('调整参数  ›').fontSize(14).height(34).backgroundColor(Color.Transparent)
                .fontColor($r('app.color.source')).onClick(() => {
                  this.draft = this.card.input;
                  this.editing = true;
                })
            }
          }
        }
      } else {
        Text(readable(this.card.summary)).fontSize(14).lineHeight(21).fontColor($r('app.color.ink')).maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => this.open = true)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(16).backgroundColor($r('app.color.surface'))
  }
}

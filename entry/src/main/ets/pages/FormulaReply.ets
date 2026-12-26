import { FileCitation } from '../core/files/FileTypes';
import { webview } from '@kit.ArkWeb';
import { SearchInfo, SourceLink } from '../core/WebSearch';
import { formulaScript } from '../core/Formula';

@Component
export struct FormulaReply {
  @Prop @Watch('changed') content: string;
  @Prop info: SearchInfo = new SearchInfo();
  @Prop files: FileCitation[] = [];
  onFile: (point: FileCitation) => void = () => {};
  onVisit: (source: SourceLink) => void = () => {};
  @State private failed: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private timer: number = -1;
  private pending: boolean = false;
  private active: boolean = true;

  aboutToAppear(): void {
    this.active = true;
    this.timer = setTimeout(() => {
      if (!this.ready && this.active) {
        this.failed = true;
      }
    }, 5000);
  }

  aboutToDisappear(): void {
    this.active = false;
    clearTimeout(this.timer);
  }

  private changed(): void {
    if (this.ready && !this.pending && this.active && !this.failed) {
      this.paint();
    }
  }

  private async paint(): Promise<void> {
    this.pending = true;
    const value = this.content;
    try {
      const result = await this.controller.runJavaScript(formulaScript(value, this.info, this.files));
      if (this.active && result !== '1') {
        this.failed = true;
      }
    } catch {
      if (this.active) {
        this.failed = true;
      }
    } finally {
      this.pending = false;
      if (value !== this.content) {
        this.changed();
      }
    }
  }

  private intercept(request: WebResourceRequest): boolean {
    const url = request.getRequestUrl();
    if (!this.ready && /^(resource|file):\/\/.*\/math\/index\.html$/.test(url)) {
      return false;
    }
    const target = url.match(/^inkchat-cite:\/\/attachment\/([0-9]{1,3})$/);
    if (this.ready && target && request.isMainFrame() && request.isRequestGesture()) {
      const point = this.files[Number(target[1])];
      if (point) { this.onFile(point); }
      return true;
    }
    const match = url.match(/^inkchat-cite:\/\/source\/([0-9]{1,5})$/);
    if (this.ready && match && request.isMainFrame() && request.isRequestGesture()) {
      const index = Number(match[1]);
      const link = this.info.sources[index];
      if (link && link.cited) {
        this.onVisit(link);
      }
    }
    // Never let the local document navigate. Native source preview validates the real URL.
    return true;
  }

  build() {
    if (this.failed) {
      Text(this.content).width('100%').fontSize(16).lineHeight(26)
        .fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
    } else {
      Web({ src: $rawfile('math/index.html'), controller: this.controller,
        renderMode: RenderMode.SYNC_RENDER, incognitoMode: true })
        .width('100%').layoutMode(WebLayoutMode.FIT_CONTENT).backgroundColor(Color.Transparent)
        .javaScriptAccess(true).blockNetwork(true).onlineImageAccess(false).fileAccess(false)
        .domStorageAccess(false).databaseAccess(false).zoomAccess(false).darkMode(WebDarkMode.Auto)
        .onOverrideUrlLoading((request: WebResourceRequest): boolean => this.intercept(request))
        .onRenderExited(() => { this.failed = true; })
        .onPageEnd(() => {
          clearTimeout(this.timer);
          this.ready = true;
          this.changed();
        })
    }
  }
}

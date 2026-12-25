import { http } from '@kit.NetworkKit';
import { deviceInfo, BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Settings, Turn, bodyFor, endpoint, ReplyReader, statusHint, normalizeBase } from './Chat';
import { ProposalReader } from './MemoryProposals';
import { SearchReader, SearchInfo } from './WebSearch';

// One HttpRequest per generation. Late network callbacks become no-ops after stop().
export class Transport {
  private request: http.HttpRequest = http.createHttp();
  private reader: ReplyReader = new ReplyReader();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private ended: boolean = false;
  private status: number = 0;
  private started: number = Date.now();
  private bytes: number = 0;
  private closed: boolean = false;
  private timeout: number = -1;
  private redraw: number = -1;
  quotes: string[] = [];
  incompatible: boolean = false;
  searchStatus: (status: string) => void = () => {};
  searchCode(): number {
    return this.status;
  }

  usage(): number[] {
    return [this.reader.inputUsage, this.reader.outputUsage];
  }

  searchInfo(text: string, key: string, stopped: boolean): SearchInfo | undefined {
    if (!this.reader.search) {
      return undefined;
    }
    let info: SearchInfo;
    try {
      info = this.reader.search.result(text, key, stopped);
    } catch {
      info = new SearchInfo();
      info.interrupted = true;
    }
    info.http = this.status;
    info.elapsedMs = Math.max(0, Date.now() - this.started);
    return info;
  }
  private progress: (text: string) => void;
  private complete: (text: string, error: string, refused: boolean) => void;

  constructor(progress: (text: string) => void, complete: (text: string, error: string, refused: boolean) => void) {
    this.progress = progress;
    this.complete = complete;
  }

  start(config: Settings, key: string, turns: Turn[], context: string = '', propose: boolean = false,
    search: boolean = false, minimal: boolean = false, digest: boolean = false): void {
    if (deviceInfo.sdkApiVersion < 23) {
      this.finish('当前系统无法禁用自动跳转，请升级至 API 23 或更高版本。');
      return;
    }
    if (!config.base || normalizeBase(config.base) !== config.base || !config.model.trim() || !/^[!-~]+$/.test(key)) {
      this.finish('请检查 HTTPS 地址、模型 ID 和密钥。');
      return;
    }
    if (search && !config.responses) {
      this.finish('请先切换到支持网页搜索的 Responses 接口。');
      return;
    }
    if (search) {
      this.reader.search = new SearchReader();
    } else if (propose) {
      this.reader.proposals = new ProposalReader();
    }
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ' + key,
      'Accept': config.stream ? 'text/event-stream, application/json' : 'application/json'
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: bodyFor(config, turns, context, propose, search, minimal, digest),
      usingCache: false,
      maxRedirects: 0,
      connectTimeout: 15000,
      readTimeout: 120000
    };
    try {
      this.request.on('dataReceive', (chunk: ArrayBuffer) => {
        if (this.closed) {
          return;
        }
        this.bytes += chunk.byteLength;
        if (this.bytes > 4 * 1024 * 1024) {
          this.finish('响应超过 4 MiB，已停止。');
          return;
        }
        try {
          const hadSearch = this.reader.search?.active;
          this.reader.append(this.decoder.decodeToString(new Uint8Array(chunk), { stream: true }));
          if (!hadSearch && this.reader.search?.active) {
            this.searchStatus('正在搜索网页…');
          }
          if (this.redraw < 0 && this.reader.text.length > 0) {
            this.redraw = setTimeout(() => {
              this.redraw = -1;
              if (!this.closed) {
                this.progress(this.reader.text);
              }
            }, 80);
          }
        } catch {
          this.finish('响应解码失败，请尝试关闭流式输出。');
        }
      });
      this.request.on('dataEnd', () => {
        this.ended = true;
        this.checkEnd();
      });
      this.timeout = setTimeout(() => this.finish('请求超时，请检查网络并稍后再试。'), 180000);
      this.request.requestInStream(endpoint(config), options).then((code: number) => {
        this.status = code;
        this.checkEnd();
      }).catch((error: BusinessError) => this.finish(error.code === 2300047 ? statusHint(302) :
        '无法连接，请核对网络、地址、证书和服务状态。'));
    } catch {
      this.finish('无法发出请求，请检查地址和 API 配置。');
    }
  }

  stop(): void {
    this.finish('已停止生成。');
  }

  private checkEnd(): void {
    if (this.closed || this.status === 0) {
      return;
    }
    const message = statusHint(this.status);
    if (message) {
      this.incompatible = !!this.reader.proposals && (this.status === 400 || this.status === 422);
      this.reader.text = '';
      if (this.reader.search && (this.status === 400 || this.status === 422)) {
        this.finish('搜索请求被拒绝（HTTP ' + this.status.toString() + '）。请核对服务是否支持网页搜索及其参数，未自动重试。');
      } else {
        this.finish(message);
      }
    } else if (this.ended) {
      try {
        this.reader.append(this.decoder.decodeToString(new Uint8Array(0), { stream: false }));
        this.reader.finish();
        if (this.reader.proposals) {
          const quotes = this.reader.proposals.quotes();
          this.incompatible = this.reader.proposals.invalid || !this.reader.text.trim();
          if (!this.reader.issue && !this.reader.refused && !this.incompatible) {
            this.quotes = quotes;
          }
        }
        this.finish(this.reader.issue);
      } catch {
        this.finish('收到的结果不完整。');
      }
    }
  }

  private finish(error: string): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    clearTimeout(this.timeout);
    clearTimeout(this.redraw);
    try {
      this.request.destroy();
    } catch {
      // Ignore an already-closed network handle. Never log request details.
    }
    this.complete(this.reader.text, error, this.reader.refused);
  }
}

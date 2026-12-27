import { ToolCallReader } from './agent/ToolCallReader';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { http } from '@kit.NetworkKit';
import { deviceInfo, BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Settings, Turn, bodyFor, endpoint, ReplyReader, statusHint, normalizeBase } from './Chat';
import { ProposalReader } from './MemoryProposals';
import { SearchReader, SearchInfo } from './WebSearch';

function networkHint(code: number): string {
  switch (code) {
    case 2300005:
    case 2300006: return '域名解析失败，请检查网络和代理设置。';
    case 2300007: return '未能连接模型服务，请检查网络和服务地址。';
    case 2300028: return '网络请求超时，模型服务未能及时响应。';
    case 2300047: return statusHint(302);
    case 2300052: return '模型服务关闭了连接，没有返回数据。';
    case 2300016:
    case 2300018:
    case 2300055:
    case 2300056: return '与模型服务的连接中断。';
    case 2300058:
    case 2300059:
    case 2300060:
    case 2300077: return '安全连接或证书校验失败，请检查服务地址和系统时间。';
    case 2300998:
    case 2300997:
    case 2300996: return '系统网络策略阻止了本次请求。';
    default: return '网络请求失败，请检查服务状态。';
  }
}

// One HttpRequest per step. Late network callbacks become no-ops after stop().
export class Transport {
  private request: http.HttpRequest = http.createHttp();
  fileRequest: boolean = false;
  private rejectionTimer: number = -1;

  rejectedInput(): string {
    return this.fileRequest && [400, 415, 422].includes(this.status) ? this.reader.unsupportedFeature() : '';
  }

  private reader: ReplyReader = new ReplyReader();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private ended: boolean = false;
  private status: number = 0;
  private started: number = Date.now();
  private bytes: number = 0;
  private closed: boolean = false;
  private timeout: number = -1;
  private redraw: number = -1;
  private pulse: number = -1;
  private phase: string = 'connect';
  private lastProgress: number = Date.now();
  private receivedHeaders: boolean = false;
  private receivedText: number = 0;
  private networkCode: number = 0;
  private reason: string = 'response';

  private label(): string {
    switch (this.phase) {
      case 'connect': return '正在请求联网搜索';
      case 'headers': return '已连接，等待模型响应';
      case 'model': return '模型正在处理';
      case 'search': return '正在搜索网页';
      case 'sources': return '搜索已完成，正在整理来源';
      case 'answer': return '正在生成回答';
      default: return '正在确认响应状态';
    }
  }

  private refresh(): void {
    if (!this.closed) {
      const elapsed = Math.floor((Date.now() - this.started) / 1000);
      this.searchStatus(this.label() + '…' + (elapsed > 0 ? '  ' + elapsed + ' 秒' : ''));
    }
  }

  private advance(phase: string): void {
    if (!this.closed && this.phase !== phase) {
      this.phase = phase;
      this.lastProgress = Date.now();
      this.refresh();
    }
  }

  private tick(): void {
    if (this.closed) {
      return;
    }
    const waiting = Date.now() - this.lastProgress;
    const limit = this.phase === 'end' ? 8000 : this.phase === 'connect' ? 45000 :
      this.phase === 'answer' ? 45000 : 90000;
    if (waiting >= limit) {
      this.reason = 'idle';
      const message = this.phase === 'connect' ? '模型服务迟迟未返回响应头，请检查网络或服务状态。' :
        (this.phase === 'end' ? '未能确认 HTTP 状态，已保留收到的内容。' : '长时间未收到新进度，已停止等待。');
      this.finish(message);
      return;
    }
    this.refresh();
    this.pulse = setTimeout(() => this.tick(), 1000);
  }

  private networkFailure(code: number): void {
    if (this.closed) {
      return;
    }
    this.networkCode = Number.isSafeInteger(code) && code > 0 && code <= 99999999 ? code : 0;
    this.reason = 'network';
    this.finish(networkHint(this.networkCode) + (this.networkCode ? '（错误码 ' + this.networkCode + '）' : ''));
  }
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
    search: boolean = false, digest: boolean = false, timeHeader: string = ''): void {
    if (search && !config.responses) {
      this.finish('请先切换到支持网页搜索的 Responses 接口。');
      return;
    }
    if (search) {
      this.reader.search = new SearchReader();
    } else if (propose) {
      this.reader.proposals = new ProposalReader();
    }
    this.send(config, key, bodyFor(config, turns, context, propose, search, digest, timeHeader));
  }

  startPayload(config: Settings, key: string, payload: string): void {
    this.send(config, key, payload);
  }

  startAgent(config: Settings, key: string, payload: string, calls: ToolCallReader): void {
    this.reader.calls = calls;
    this.send(config, key, payload);
  }

  private send(config: Settings, key: string, payload: string): void {
    const search = !!this.reader.search;
    this.started = Date.now();
    this.lastProgress = this.started;
    if (deviceInfo.sdkApiVersion < 23) {
      this.finish('当前系统无法禁用自动跳转，请升级至 API 23 或更高版本。');
      return;
    }
    if (!config.base || normalizeBase(config.base) !== config.base || !config.model.trim() || !/^[!-~]+$/.test(key)) {
      this.finish('请检查 HTTPS 地址、模型 ID 和密钥。');
      return;
    }
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ' + key,
      'Accept': config.stream ? 'text/event-stream, application/json' : 'application/json'
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: payload,
      usingCache: false,
      maxRedirects: 0,
      connectTimeout: 15000,
      readTimeout: 120000
    };
    try {
      if (search) {
        this.request.on('headersReceive', () => {
          if (!this.closed && !this.receivedHeaders) {
            this.receivedHeaders = true;
            if (this.phase === 'connect') {
              this.advance('headers');
            }
          }
        });
        this.tick();
      }
      this.request.on('dataReceive', (chunk: ArrayBuffer) => {
        if (this.closed || this.ended) {
          return;
        }
        this.bytes += chunk.byteLength;
        if (this.bytes > 4 * 1024 * 1024) {
          this.finish('响应超过 4 MiB，已停止。');
          return;
        }
        try {
          this.reader.append(this.decoder.decodeToString(new Uint8Array(chunk), { stream: true }));
          const web = this.reader.search;
          if (this.reader.terminal() && (web || this.reader.calls)) {
            this.ended = true;
            if (web) {
              this.advance('end');
            }
            this.checkEnd();
            return;
          }
          if (web) {
            if (this.reader.text.length > this.receivedText) {
              this.receivedText = this.reader.text.length;
              this.lastProgress = Date.now();
              this.advance('answer');
            } else if (web.confirmed && !this.receivedText) {
              this.advance('sources');
            } else if (web.active && !this.receivedText) {
              this.advance('search');
            } else if (this.phase === 'connect' || this.phase === 'headers') {
              this.advance('model');
            }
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
        if (this.closed || this.ended) {
          return;
        }
        this.ended = true;
        if (search) {
          this.advance('end');
        }
        this.checkEnd();
      });
      this.timeout = setTimeout(() => {
        this.reason = 'timeout';
        this.finish('请求超时，请检查网络并稍后再试。');
      }, 180000);
      this.request.requestInStream(endpoint(config), options).then((code: number) => {
        if (!this.closed) {
          this.status = code;
          if (search && this.phase === 'connect') {
            this.advance('headers');
          }
          this.checkEnd();
        }
      }).catch((error: BusinessError) => this.networkFailure(error?.code ?? 0));
    } catch (error) {
      this.networkFailure((error as BusinessError).code);
    }
  }

  stop(): void {
    this.reason = 'stop';
    this.finish('已停止生成。');
  }

  private checkEnd(): void {
    if (this.closed || this.status === 0) {
      return;
    }
    const message = statusHint(this.status);
    if (message) {
      if (this.fileRequest && !this.ended && [400, 415, 422].includes(this.status)) {
        if (this.rejectionTimer < 0) {
          this.rejectionTimer = setTimeout(() => {
            this.ended = true;
            this.checkEnd();
          }, 500);
        }
        return;
      }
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
    clearTimeout(this.rejectionTimer);
    clearTimeout(this.pulse);
    if ((this.reader.search || this.reader.calls) && error && this.reason !== 'stop') {
      const seconds = Math.max(0, Math.round((Date.now() - this.started) / 1000));
      hilog.warn(0x0001, 'InkWeb', 'phase=%{public}s result=%{public}s code=%{public}d http=%{public}d seconds=%{public}d',
        this.phase, this.reason, this.networkCode, this.status, seconds);
      const stage = this.phase === 'connect' ? '连接阶段' : this.phase === 'headers' ? '等待响应' :
        this.phase === 'model' ? '模型处理' : this.phase === 'search' ? '网页搜索' :
        this.phase === 'sources' ? '整理来源' : this.phase === 'answer' ? '接收回答' : '确认状态';
      if (this.reader.search) {
        error += ' ' + stage + ' · ' + seconds + ' 秒';
      }
    }
    clearTimeout(this.redraw);
    try {
      this.request.destroy();
    } catch {
      // Ignore an already-closed network handle. Never log request details.
    }
    this.complete(this.reader.text, error, this.reader.refused);
  }
}

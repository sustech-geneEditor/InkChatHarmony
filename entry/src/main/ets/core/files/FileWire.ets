import { Turn, Settings, endpoint, usesHighReasoning } from '../Chat';
import type { AgentItem, ToolDefinition, ToolParameters } from '../agent/AgentTypes';
import type { MemoryDatabase } from '../MemoryDatabase';
import { explicitPage } from './FileText';
import { FileCard, FilePacket, NativeDocument } from './FileTypes';
import { FILE_GUIDE } from './FileTools';

// Count UTF-8 bytes at the wire boundary. Skip ASCII runs (in particular Base64)
// without allocating another large buffer. Non-BMP characters occupy two UTF-16 units.
export function fileBodyFits(body: string, max: number = 22 * 1024 * 1024): boolean {
  let size = body.length;
  if (size > max) { return false; }
  if (size * 3 <= max) { return true; }
  const unicode = /[\ud800-\udbff][\udc00-\udfff]|[^\x00-\x7f]/g;
  let next = unicode.exec(body);
  while (next) {
    size += next[0].charCodeAt(0) < 0x800 ? 1 : 2;
    if (size > max) { return false; }
    next = unicode.exec(body);
  }
  return true;
}

interface ChatPhoto {
  url: string;
}

export interface FilePart {
  type: string;
  text?: string;
  image_url?: string | ChatPhoto;
  filename?: string;
  file_data?: string;
  file?: NativeDocument;
}

export class FileMessage {
  role: string = 'user';
  content: FilePart[] = [];
}

// Build multimodal envelopes at the network boundary only. Never extend the archive Turn with data URLs.
export function pictureMessage(packet: FilePacket, question: string, responses: boolean): FileMessage {
  const result = new FileMessage();
  const text = packet.text + (question ? '\n\n用户问题：\n' + question : '');
  result.content.push({ type: responses ? 'input_text' : 'text', text: text });
  packet.images.forEach((url: string) => {
    if (!url.startsWith('data:image/jpeg;base64,')) { throw new Error('图片格式无效。'); }
    if (responses) {
      result.content.push({ type: 'input_image', image_url: url });
    } else {
      const photo: ChatPhoto = { url: url };
      result.content.push({ type: 'image_url', image_url: photo });
    }
  });
  for (const pdf of packet.pdfs) {
    if (!pdf.file_data.startsWith('data:application/pdf;base64,')) { throw new Error('PDF 格式无效。'); }
    if (responses) {
      result.content.push({ type: 'input_file', filename: pdf.filename, file_data: pdf.file_data });
    } else {
      result.content.push({ type: 'file', file: pdf });
    }
  }
  return result;
}

interface FileChatPayload {
  model: string;
  stream: boolean;
  messages: (Turn | FileMessage)[];
  reasoning_effort?: string;
}

export function chatFiles(config: Settings, turns: Turn[], packet: FilePacket): string {
  const input: (Turn | FileMessage)[] = [new Turn('system', FILE_GUIDE + '本次只能依据已提供的资料，不可调用工具。')];
  for (let i = 0; i < turns.length - 1; i++) { input.push(turns[i]); }
  input.push(pictureMessage(packet, turns[turns.length - 1].content, false));
  const payload: FileChatPayload = { model: config.model, stream: config.stream, messages: input };
  if (usesHighReasoning(config.model)) { payload.reasoning_effort = 'high'; }
  return JSON.stringify(payload);
}

interface ChatFunctionDefinition {
  name: string;
  description: string;
  parameters: ToolParameters;
  strict: boolean;
}
interface ChatDefinition {
  type: string;
  function: ChatFunctionDefinition;
}
interface ChatFunction {
  name: string;
  arguments: string;
}
interface ChatFunctionCall {
  id: string;
  type: string;
  function: ChatFunction;
}
interface ChatToolMessage {
  role: string;
  content: string;
  tool_calls?: ChatFunctionCall[];
  tool_call_id?: string;
}
interface ChatAgentPayload {
  model: string;
  stream: boolean;
  messages: (Turn | FileMessage | ChatToolMessage)[];
  tools?: ChatDefinition[];
  tool_choice?: string;
  parallel_tool_calls?: boolean;
  reasoning_effort?: string;
}

// A Chat Completions tool call has a different wire envelope from a Responses item.
export function chatAgentWire(config: Settings, guidance: string, input: (Turn | AgentItem | FileMessage)[],
  tools: ToolDefinition[]): string {
  const body: ChatAgentPayload = { model: config.model, stream: config.stream, messages: [new Turn('system', guidance)] };
  if (usesHighReasoning(config.model)) { body.reasoning_effort = 'high'; }
  if (tools.length) {
    body.tools = tools.map((def: ToolDefinition): ChatDefinition => {
      const fn: ChatFunctionDefinition = { name: def.name, description: def.description, parameters: def.parameters, strict: def.strict };
      return { type: 'function', function: fn };
    });
    body.tool_choice = 'auto';
    body.parallel_tool_calls = false;
  }
  for (const item of input) {
    if (item instanceof Turn || item instanceof FileMessage) {
      body.messages.push(item);
    } else if (item.type === 'function_call') {
      const fn: ChatFunction = { name: item.name ?? '', arguments: item.arguments ?? '{}' };
      const call: ChatFunctionCall = { id: item.call_id ?? '', type: 'function', function: fn };
      const msg: ChatToolMessage = { role: 'assistant', content: '', tool_calls: [call] };
      body.messages.push(msg);
    } else if (item.type === 'function_call_output' && typeof item.output === 'string') {
      const result: ChatToolMessage = { role: 'tool', content: item.output, tool_call_id: item.call_id };
      body.messages.push(result);
    } else { throw new Error('工具返回格式不兼容。'); }
  }
  return JSON.stringify(body);
}

export const FILE_FEATURES: string[] = ['vision', 'pdf', 'tools', 'toolImages', 'upload'];
export const FEATURE_LABELS: string[] = ['图片输入', '原生 PDF', '函数调用', '工具直接返回图片', '服务商文件引用'];
const NATIVE_PDF_LIMIT: number = 8 * 1024 * 1024;

function checkedStates(values: string[]): string[] {
  return FILE_FEATURES.map((name: string, i: number): string =>
    (values[i] === 'accepted' || values[i] === 'rejected') ? values[i] : 'unknown');
}

// The saved account space, normalized destination (including protocol) and model all have to match.
// Never issue a paid probe, retain provider error text, or infer unsupported features from HTTP status alone.
export class FileCapabilities {
  private records: Map<string, string[]> = new Map<string, string[]>();
  private db?: MemoryDatabase;
  private space: string = '';

  bind(db?: MemoryDatabase): void {
    this.clear();
    this.db = db;
    this.space = db?.space ?? '';
  }

  private key(config: Settings): string { return JSON.stringify([this.space, endpoint(config), config.model]); }

  values(config: Settings): string[] {
    if (this.db && this.space !== this.db.space) { return checkedStates([]); }
    const key = this.key(config);
    const present = this.records.get(key);
    if (present) { return present.slice(); }
    let states = checkedStates([]);
    try {
      const stored = this.db?.first('SELECT body FROM file_capabilities WHERE space=? AND destination=? AND model=?',
        [this.space, endpoint(config), config.model]);
      if (stored) {
        const parsed = JSON.parse(stored) as string[];
        if (Array.isArray(parsed)) { states = checkedStates(parsed); }
      }
    } catch { return states; }
    this.records.set(key, states);
    return states.slice();
  }

  configure(config: Settings, values: string[]): boolean {
    if (this.db && this.space !== this.db.space) { return false; }
    const checked = checkedStates(values);
    try {
      this.db?.run('INSERT OR REPLACE INTO file_capabilities(space,destination,model,body) VALUES(?,?,?,?)',
        [this.space, endpoint(config), config.model, JSON.stringify(checked)]);
    } catch { return false; }
    this.records.set(this.key(config), checked);
    return true;
  }

  state(config: Settings, feature: string): string {
    return this.values(config)[FILE_FEATURES.indexOf(feature)] ?? 'unknown';
  }

  imageState(config: Settings): string { return this.state(config, 'vision'); }
  localOnly(config: Settings): boolean {
    const known = this.state(config, 'tools');
    return known === 'rejected' || (!config.responses && known !== 'accepted');
  }

  nativePdf(config: Settings, card: FileCard, question: string): boolean {
    const meta = card.meta;
    return meta.kind === 'pdf' && card.status === 'ready' && !meta.protectedPdf && !meta.encrypted && meta.pages > 0 && meta.pages <= 10 &&
      meta.size > 0 && meta.size <= NATIVE_PDF_LIMIT && !card.ref.focus && !card.ref.ocr && !card.ref.pagesOnly &&
      !explicitPage(question, true) && !/页|按需|局部|片段|只读|只看|仅看|仅使用|不要上传|不上传|不要发|\bpages?\b|\bonly\b/i.test(question) &&
      this.state(config, 'pdf') === 'accepted';
  }

  observe(config: Settings, images: boolean, tools: boolean, status: number, rejected: string = '',
    pdf: boolean = false, toolImages: boolean = false): void {
    const before = this.values(config);
    const after = before.slice();
    const present = [images, pdf, tools, toolImages, false];
    for (let i = 0; i < present.length; i++) {
      if (!present[i]) { continue; }
      if (rejected && rejected === FILE_FEATURES[i]) { after[i] = 'rejected'; }
      else if (!rejected && status >= 200 && status < 300 && before[i] === 'unknown') { after[i] = 'accepted'; }
    }
    if (after.join() !== before.join()) { this.configure(config, after); }
  }

  clear(): void {
    this.records.clear();
    this.db = undefined;
    this.space = '';
  }
}

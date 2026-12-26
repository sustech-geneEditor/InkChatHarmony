import { Turn, Settings, endpoint, usesHighReasoning } from '../Chat';
import { FilePacket } from './FileTypes';
import { FILE_GUIDE } from './FileTools';

interface ChatPhoto {
  url: string;
}

export interface FilePart {
  type: string;
  text?: string;
  image_url?: string | ChatPhoto;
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
  return result;
}

interface FileChatPayload {
  model: string;
  stream: boolean;
  messages: (Turn | FileMessage)[];
  reasoning_effort?: string;
}

export function chatFiles(config: Settings, turns: Turn[], packet: FilePacket): string {
  const input: (Turn | FileMessage)[] = [new Turn('system', FILE_GUIDE + '本次只能依据已提供的摘录与图片，不可调用工具。')];
  for (let i = 0; i < turns.length - 1; i++) { input.push(turns[i]); }
  input.push(pictureMessage(packet, turns[turns.length - 1].content, false));
  const payload: FileChatPayload = { model: config.model, stream: config.stream, messages: input };
  if (usesHighReasoning(config.model)) { payload.reasoning_effort = 'high'; }
  return JSON.stringify(payload);
}

// A rejection can mean a gateway limitation. Never send a probe or automatically retry.
export class FileCapabilities {
  private vision: Map<string, string> = new Map<string, string>();
  private tools: Set<string> = new Set<string>();

  private key(config: Settings): string { return endpoint(config) + '\n' + config.model; }

  imageState(config: Settings): string { return this.vision.get(this.key(config)) ?? 'unknown'; }

  localOnly(config: Settings): boolean { return !config.responses || this.tools.has(this.key(config)); }

  observe(config: Settings, images: boolean, tools: boolean, status: number): void {
    const key = this.key(config);
    if (status >= 200 && status < 300) {
      if (images) { this.vision.set(key, 'accepted'); }
      if (tools) { this.tools.delete(key); }
    } else if (status === 400 || status === 415 || status === 422) {
      if (images) { this.vision.set(key, 'rejected'); }
      else if (tools) { this.tools.add(key); }
    }
  }

  clear(): void { this.vision.clear(); this.tools.clear(); }
}

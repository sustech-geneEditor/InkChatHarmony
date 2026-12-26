import { AgentItem } from './AgentTypes';

interface AgentOutput {
  output?: AgentItem[];
}

export interface AgentPacket extends AgentOutput {
  type?: string;
  response?: AgentOutput;
  item?: AgentItem;
  output_index?: number;
  item_id?: string;
  arguments?: string;
  delta?: string;
}

class FunctionParts {
  id: string = '';
  args: string = '';
  sealed: boolean = false;
}

// Accumulate events by output_index, never execute a delta. A completed response
// often repeats output_item.done. Keep the original wire items for stateless replay.
export class ToolCallReader {
  private items: Map<number, AgentItem> = new Map<number, AgentItem>();
  private parts: Map<number, FunctionParts> = new Map<number, FunctionParts>();
  private finalItems?: AgentItem[];
  private commentary: Set<number> = new Set<number>();
  invalid: boolean = false;
  pending: boolean = false;
  call?: AgentItem;
  replay: AgentItem[] = [];

  private collect(index: number, id: string, value: string, seal: boolean): void {
    this.pending = true;
    const p = this.parts.get(index) ?? new FunctionParts();
    if (typeof value !== 'string' || (id && p.id && p.id !== id) || value.length > 8192 ||
      (!seal && (p.sealed || p.args.length + value.length > 8192)) ||
      (seal && (p.sealed ? value !== p.args : !value.startsWith(p.args)))) {
      this.invalid = true;
      return;
    }
    p.id = id || p.id;
    p.args = seal ? value : p.args + value;
    p.sealed = seal;
    this.parts.set(index, p);
  }

  private record(index: number, item: AgentItem, done: boolean): void {
    if (!item || typeof item.type !== 'string') {
      this.invalid = true;
      return;
    }
    const old = this.items.get(index);
    if (old && (old.type !== item.type || (old.id && item.id && old.id !== item.id) ||
      (old.call_id && item.call_id && old.call_id !== item.call_id) ||
      (old.name && item.name && old.name !== item.name))) {
      this.invalid = true;
      return;
    }
    if (item.type === 'function_call') {
      this.pending = true;
      if (done || item.arguments) {
        this.collect(index, item.id ?? '', item.arguments ?? '', done);
      }
    }
    if (item.type === 'message' && item.phase === 'commentary') {
      this.commentary.add(index);
    }
    this.items.set(index, item);
  }

  hide(index: number): boolean {
    return this.pending || this.commentary.has(index);
  }

  accept(data: AgentPacket): void {
    if (this.invalid) {
      return;
    }
    const index = data.output_index ?? 0;
    if (!Number.isInteger(index) || index < 0 || index >= 128) {
      this.invalid = true;
      return;
    }
    if (data.item && (data.type === 'response.output_item.added' || data.type === 'response.output_item.done')) {
      this.record(index, data.item, data.type === 'response.output_item.done');
    }
    if (data.type === 'response.function_call_arguments.delta') {
      this.collect(index, data.item_id ?? '', data.delta ?? '', false);
    } else if (data.type === 'response.function_call_arguments.done') {
      this.collect(index, data.item_id ?? '', data.arguments ?? '', true);
    }
    const output = data.response?.output ?? data.output;
    if (output && (!data.type || data.type === 'response.completed' || data.type === 'response')) {
      if (!Array.isArray(output) || output.length > 128) {
        this.invalid = true;
        return;
      }
      if (output.length) {
        this.finalItems = output;
        output.forEach((item: AgentItem, i: number) => this.record(i, item, true));
      }
    }
  }

  finish(): void {
    if (this.invalid) {
      return;
    }
    const indices: number[] = [];
    this.items.forEach((item: AgentItem, index: number) => { indices.push(index); });
    indices.sort((a: number, b: number): number => a - b);
    this.replay = this.finalItems ?? indices.map((index: number): AgentItem => this.items.get(index) as AgentItem);
    if (!this.pending) {
      return;
    }
    if (this.parts.size !== 1 || this.items.size !== this.replay.length) {
      this.invalid = true;
      return;
    }
    this.replay.forEach((item: AgentItem, pos: number) => {
      if (!item || (item.status && item.status !== 'completed')) {
        this.invalid = true;
      } else if (item.type === 'function_call') {
        const p = this.parts.get(indices[pos]);
        if (this.call || !p?.sealed || (p.id && item.id && p.id !== item.id) || typeof item.call_id !== 'string' || !/^[\w.:-]{1,256}$/.test(item.call_id) ||
          typeof item.name !== 'string' || !item.name || item.name.length > 128) {
          this.invalid = true;
          return;
        }
        item.arguments = p.args;
        this.call = item;
      } else if (item.type === 'message' && item.role && item.role !== 'assistant') {
        this.invalid = true;
      } else if (item.type !== 'reasoning' && item.type !== 'message') {
        this.invalid = true;
      }
    });
    if (!this.call) {
      this.invalid = true;
    }
  }
}

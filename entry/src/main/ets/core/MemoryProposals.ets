// Optional structured channel. Model text can never execute a memory operation.
// A proposal contains a direct quote only. The app selects the category and requires confirmation.
interface Field {
  type: string;
  description: string;
}

interface Fields {
  evidence: Field;
}

interface ProposalSchema {
  type: string;
  properties: Fields;
  required: string[];
  additionalProperties: boolean;
}

export interface MemoryFunction {
  type?: string;
  name: string;
  description: string;
  parameters: ProposalSchema;
}

export interface ChatFunction {
  type: string;
  function: MemoryFunction;
}

const FUNCTION_NAME = 'propose_memory';

export function memoryFunction(responses: boolean): MemoryFunction {
  const fn: MemoryFunction = {
    name: FUNCTION_NAME,
    description: '可选。先正常回答用户。仅当最后一条用户消息明确描述本人的长期偏好时，同时提出一条原文摘录供用户确认。不要推测或包含隐私。无需等待结果。不要在可见回复里输出参数或宣称保存成功。',
    parameters: {
      type: 'object',
      properties: {
        evidence: { type: 'string', description: '从本次用户发言中逐字摘取完整的第一人称偏好，最多 120 字。' }
      },
      required: ['evidence'],
      additionalProperties: false
    }
  };
  if (responses) {
    fn.type = 'function';
  }
  return fn;
}

interface ArgValue {
  evidence?: string;
}

interface FnWire {
  name?: string;
  arguments?: string;
}

interface ChatCall {
  index?: number;
  function?: FnWire;
}

interface ChatFragment {
  tool_calls?: ChatCall[];
}

interface ChatChoice {
  message?: ChatFragment;
  delta?: ChatFragment;
}

interface CallOutput {
  id?: string;
  type?: string;
  name?: string;
  arguments?: string;
}

interface FinalOutput {
  output?: CallOutput[];
}

export interface ProposalPacket {
  type?: string;
  item?: CallOutput;
  item_id?: string;
  output_index?: number;
  arguments?: string;
  delta?: string;
  output?: CallOutput[];
  response?: FinalOutput;
  choices?: ChatChoice[];
}

class CallParts {
  name: string = '';
  args: string = '';
}

export class ProposalReader {
  private parts: Map<string, CallParts> = new Map<string, CallParts>();
  invalid: boolean = false;

  private record(id: string, name: string, args: string, replace: boolean): void {
    if (this.invalid || id.length > 200 || typeof args !== 'string' || typeof name !== 'string') {
      this.invalid = true;
      return;
    }
    const item = this.parts.get(id) ?? new CallParts();
    if (name && item.name && item.name !== name) {
      this.invalid = true;
      return;
    }
    item.name = name || item.name;
    if (replace) {
      if (item.args && item.args !== args) {
        this.invalid = true;
        return;
      }
      item.args = args;
    } else {
      item.args += args;
    }
    if (item.args.length > 2048 || item.name.length > 64) {
      this.invalid = true;
      return;
    }
    this.parts.set(id, item);
    if (this.parts.size > 2) {
      this.invalid = true;
    }
  }

  accept(data: ProposalPacket): void {
    if (this.invalid) {
      return;
    }
    try {
      const choice = data.choices?.[0];
      const fragment = choice?.delta ?? choice?.message;
      const calls = fragment?.tool_calls ?? [];
      for (let i = 0; i < calls.length; i++) {
        const fn = calls[i].function;
        if (fn) {
          this.record('chat-' + (calls[i].index ?? i), fn.name ?? '', fn.arguments ?? '', !choice?.delta);
        }
      }
      if (data.item?.type === 'function_call') {
        const item = data.item;
        this.record(item.id ?? 'resp-' + (data.output_index ?? 0), item.name ?? '', item.arguments ?? '',
          data.type === 'response.output_item.done');
      }
      if (data.type === 'response.function_call_arguments.delta' ||
        data.type === 'response.function_call_arguments.done') {
        const finalArgs = data.type === 'response.function_call_arguments.done';
        this.record(data.item_id ?? 'resp-' + (data.output_index ?? 0), '',
          finalArgs ? (data.arguments ?? '') : (data.delta ?? ''), finalArgs);
      }
      const outputs = data.response?.output ?? data.output ?? [];
      for (let n = 0; n < outputs.length; n++) {
        const item = outputs[n];
        if (item.type === 'function_call') {
          this.record(item.id ?? 'resp-' + n, item.name ?? '', item.arguments ?? '', true);
        }
      }
    } catch {
      this.invalid = true;
    }
  }

  quotes(): string[] {
    const result: string[] = [];
    this.parts.forEach((call: CallParts) => {
      if (this.invalid || call.name !== FUNCTION_NAME) {
        this.invalid = true;
        return;
      }
      try {
        const value = JSON.parse(call.args) as ArgValue;
        if (!value || typeof value.evidence !== 'string' || Object.keys(value).length !== 1 ||
          !value.evidence.trim()) {
          this.invalid = true;
          return;
        }
        result.push(value.evidence.trim());
      } catch {
        this.invalid = true;
      }
    });
    return this.invalid ? [] : result;
  }
}

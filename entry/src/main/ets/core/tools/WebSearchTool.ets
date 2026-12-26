import { AgentTool, ToolArguments, ToolContext, ToolParameters, ToolResult } from '../agent/AgentTypes';
import { Transport } from '../Transport';
import { Turn } from '../Chat';
import { sensitiveSearch } from '../WebSearch';

// A new isolated Responses request: no conversation prefix, identity, location,
// client tools or replay items. The configured provider executes hosted search.
export class WebSearchTool implements AgentTool {
  name: string = 'search_web';
  description: string = '核实公开的外部事实、近期变化和最新数据。一次检索一个主题。';
  parameters: ToolParameters = {
    type: 'object',
    properties: { query: { type: 'string', description: '独立的公开检索词，最多200字符，不含个人资料、聊天记录或持仓。' } },
    required: ['query'],
    additionalProperties: false
  };
  private active?: Transport;

  execute(args: ToolArguments, context: ToolContext): Promise<ToolResult> {
    return new Promise<ToolResult>((resolve) => {
      const task = new Transport(() => {}, (text: string, error: string, refused: boolean) => {
        this.active = undefined;
        const result = new ToolResult();
        result.http = task.searchCode();
        if (!error && !refused && !text.includes(context.key) && !sensitiveSearch(text)) {
          const info = task.searchInfo(text, context.key, false);
          if (info?.completed && !info.interrupted) {
            result.info = info;
            result.summary = text;
            result.status = info.sources.length ? 'success' : 'no_sources';
          } else {
            result.status = 'unconfirmed';
          }
        }
        resolve(result);
      });
      this.active = task;
      task.start(context.config, context.key, [new Turn('user', args.query)], '', false, true);
    });
  }

  cancel(): void {
    this.active?.stop();
    this.active = undefined;
  }
}

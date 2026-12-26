import { AgentTool, ToolDefinition } from './AgentTypes';

export class ToolRegistry {
  private tools: Map<string, AgentTool> = new Map<string, AgentTool>();

  register(tool: AgentTool): void {
    if (this.tools.has(tool.name)) {
      throw new Error('Duplicate tool');
    }
    this.tools.set(tool.name, tool);
  }

  get(name: string): AgentTool | undefined {
    return this.tools.get(name);
  }

  definitions(): ToolDefinition[] {
    const list: ToolDefinition[] = [];
    this.tools.forEach((tool: AgentTool) => {
      list.push({ type: 'function', name: tool.name, description: tool.description,
        parameters: tool.parameters, strict: true });
    });
    return list;
  }
}

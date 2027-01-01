import type { FilePart } from '../files/FileWire';
import { Settings } from '../Chat';
import { SearchInfo } from '../WebSearch';

// Transient Responses items. Never add these fields to Turn or the archive.
export interface AgentItem {
  type: string;
  id?: string;
  call_id?: string;
  name?: string;
  arguments?: string;
  output?: string | FilePart[];
  status?: string;
  phase?: string;
  role?: string;
  encrypted_content?: string;
}

export interface ToolArguments {
  query: string;
}

export interface ToolField {
  type: string;
  description: string;
  enum?: string[];
  items?: ToolParameters | ToolField;
  maxItems?: number;
  minItems?: number;
  minimum?: number;
  maximum?: number;
}

export interface ToolFields {
  params?: ToolField;
  id?: ToolField;
  query?: ToolField;
  start?: ToolField;
  end?: ToolField;
  page?: ToolField;
  region?: ToolField;
  sheet?: ToolField;
  range?: ToolField;
  operation?: ToolField;
  type?: ToolField;
  content?: ToolField;
  description?: ToolField;
  title?: ToolField;
  evidence?: ToolField;
  aliases?: ToolField;
  expected_version?: ToolField;
  items?: ToolField;
  limit?: ToolField;
}

export interface ToolParameters {
  type: string;
  properties: ToolFields;
  required: string[];
  additionalProperties: boolean;
}

export interface ToolDefinition {
  type: string;
  name: string;
  description: string;
  parameters: ToolParameters;
  strict: boolean;
}

export interface ToolContext {
  config: Settings;
  key: string;
}

export class ToolResult {
  status: string = 'failed';
  summary: string = '';
  info?: SearchInfo;
  http: number = 0;
}

export interface AgentTool {
  name: string;
  description: string;
  parameters: ToolParameters;
  execute(args: ToolArguments, context: ToolContext): Promise<ToolResult>;
  cancel(): void;
}

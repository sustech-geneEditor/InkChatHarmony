import { sensitiveSearch } from '../WebSearch';
import { recallSafe } from '../MemoryLearner';
import { ToolArguments } from './AgentTypes';

export const MAX_STEPS: number = 5;

const PRIVATE_DETAILS = /(?:我的|本人|个人|我家)(?:订单|住址|地址|手机|电话|病情|位置|账号|快递|账单|银行卡|简历|持仓|交易记录)|持仓成本|持仓均价|我的成本|我的资产|门牌号|身份证|验证码|密码|手机号|家庭住址|助记词|银行卡|病历|密钥|私钥|邮箱地址|[^\s@]+@[^\s@]+\.[^\s@]+|[0-9０-９]{11,}/i;

// Only permissions and privacy are decided locally. Subject, freshness and
// whether an ordinary follow-up needs research are up to the main model.
export function webPermission(text: string): string {
  if (sensitiveSearch(text) || PRIVATE_DETAILS.test(text) ||
    /(?:别|不必|不要|不用|禁止|请勿|无需|不允许|不能|不需要|不想|不准|不许|不)\s*(?:再|去|使用|进行|调用|用|帮我|给我|通过|打开|开启)?\s*(?:联网|上网|查|搜|检索|浏览|网络|网页|外部工具)|离线回答|(?:do not|don't|never|without|no)\s+(?:use |using )?(?:the )?(?:internet|web|brows|search)/i.test(text)) {
    return 'blocked';
  }
  if (/(?:请|允许|帮我|可以|需要|^)\s*(?:联网|上网)|(?:联网|上网)\s*(?:帮我)?(?:查|搜|检索|核实|找|看)|网页搜索|全网搜|网上查|查官网|搜索一下|帮我搜|搜一下|(?:帮我|请|^)(?:查一下|查一查|查查)|search (?:the )?web|look (?:it )?up online/i.test(text)) {
    return 'explicit';
  }
  return 'auto';
}

export function publicQuery(raw: string, key: string): ToolArguments | undefined {
  try {
    const parsed = JSON.parse(raw) as ToolArguments;
    if (!parsed || typeof parsed.query !== 'string' || Object.keys(parsed).length !== 1) {
      return undefined;
    }
    const q = parsed.query.trim().replace(/[。！？?]+$/, '').trim();
    const compact = q.replace(/[\s().（）-]/g, '');
    const secret = key.replace(/[\s().（）-]/g, '');
    const personal = /(?:我(?:是|叫|有|的|家|持有|买入|买了)|持仓成本|入手价|买入价|开户|流水号|账户|账号|个人资料|买了|成本价|银行卡|存款|仓位|密码|验证码|令牌|住址|用户偏好|身份证|聊天记录|历史对话|用户记忆)|[0-9０-９]+股(?!价|票|市|息|东|本|份|权)/i;
    const amounts = /(?:持仓|持股|持有|买入|余额|工资|年薪|月薪|收入|资产).{0,8}[0-9０-９]/;
    // Public dates are valid search terms. Never forward copied chat metadata.
    const timing = /time_context|本聊天两次用户发言|其他聊天最近可见用户发言|发送时距上次回复|上一回复在本条排队|(?:当前|本条发送)\s*\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\s+周[一二三四五六日]/i;
    const transcript = /[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff。！？；]|https?:|%[0-9a-f]{2}|[<>@{}]|(?:用户|助手|system|assistant|user|developer|tool)\s*[:：]/i;
    if (!q || parsed.query.length > 200 || !recallSafe(q, key, []) || sensitiveSearch(compact) ||
      (secret && compact.includes(secret)) || PRIVATE_DETAILS.test(q) || PRIVATE_DETAILS.test(compact) ||
      personal.test(compact) || amounts.test(compact) || transcript.test(q) || timing.test(q) ||
      /(?:my |personal )(?:address|portfolio|salary|account|balance|phone|holdings)/i.test(q)) {
      return undefined;
    }
    return { query: q.replace(/\s+/g, ' ') };
  } catch {
    return undefined;
  }
}

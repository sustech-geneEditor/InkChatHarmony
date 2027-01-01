import { PET_ACTIONS, PET_NAMES } from './PetSprites';

// The same catalogue drives the gallery, simulation clock and offline art compiler.
export const TOP_ACTIONS: string[] = [
  'topGrip','topTurnIn','topHang','topCrawl','topRush','topLook','topTurn','topBlink','topSleep','topHeart','topStartle','topSlip'
];
const TOP_NAMES: string[] = [
  '抓住顶边','翻身倒挂','倒挂轻晃','横向攀爬','加速换手','向下张望','顶角折返','倒挂眨眼','倒挂小睡','倒挂撒娇','赶紧抓牢','差点滑落'
];
const SQUID_EXTRAS: string[] = [
  'fin','inkDrop','juggle','puff','curl','sneeze','peekBack','clean','stretchArms','shrug',
  'slide','skate','twirl','glide','wobble','tiptoe',
  'double','warn','splat','boop','hug','wink','ribbon','pout','startle','brush',
  'dream','nod','snore','pillow','cover',
  'queued','switch','stamp','abacus','stack','pencil',
  'tea','lantern','spark','sun'
];
const EXTRA_NAMES: string[] = [
  '抖抖圆鳍','头顶小墨滴','墨滴杂耍','鼓成一团','缩起触手','打喷嚏','背身偷看','擦擦脸','伸长触手','摊手',
  '贴地滑行','溜冰','小陀螺','水中漂游','摇摇晃晃','踮脚走',
  '被夸害羞','准备喷墨','喷一口墨','戳戳手指','触手抱抱','单眼眨眨','触手蝴蝶结','噘嘴','吓了一跳','蹭蹭手心',
  '做个美梦','困到点头','打小呼噜','抱枕入睡','拉起被子',
  '收进待办篮','换一张纸','盖个小章','拨算盘','整理文件','削铅笔',
  '喝口热茶','小夜灯','充满电啦','晒太阳'
];
export const FINANCE_NAMES: string[] = '全套小西装 白卷毛领带 轻巧眼镜装 股神上班 迷你办公室 随身小算盘 翻阅年报 读财经报 喝汽水思考 复古计算器 黑板估值 多手会计师 盯盘看走势 交叉核对 反方质疑 清点资产 定投存钱 压力测试 策略回测 盖章交卷 眼镜滑落 偷吃饼干 看报睡着 年报太重 领带绊脚 擦擦眼镜 数错硬币 汽水喷脸 伸手捡笔 背手散步 午后打盹 突然开窍 护住财报 假装忙碌 点点眼镜 护住卷毛 敲敲财报 藏起汽水 连戳生气 拎起护镜 拖动飘领带 摸头歪镜 落地整理 慢悠悠爬行 便携看盘 键盘办公 角落读简报 淡定看年报'.split(' ');
export const FINANCE_IDS: string[] = FINANCE_NAMES.map((name: string, i: number): string =>
  'finance_' + (i + 1).toString().padStart(2, '0'));
export const STORIES: string[] = ['letterStory','mathStory','bookStory','inkStory','busyStory','fallStory','crabStory'];
const STORY_NAMES: string[] = ['爱心印章','聪明过头','偷懒被发现','喷墨翻车','多任务崩溃','我才没有摔倒','梦见小螃蟹'];
const STORY_LENGTHS: number[] = [100, 72, 64, 54, 72, 48, 80];
export const FILE_ACTIONS: string[] = [
  'photo','scan','document','folder','code','files','fileDone','fileFail','importFile','paging','table','consent'
];
const FILE_NAMES: string[] = [
  '捧起照片','扫描文字','逐页精读','翻找文件夹','读代码','整理多份资料','读完打勾','发现缺页','收进文件夹','连续翻书','核对表格','等你点头'
];
const SQUID_IDS = PET_ACTIONS.concat(TOP_ACTIONS, SQUID_EXTRAS, FILE_ACTIONS, STORIES);
const SQUID_NAMES = PET_NAMES.map((title: string, index: number): string =>
  PET_ACTIONS[index] === 'web' ? '查电脑' : index === 5 ? '挥触手' : index === 14 ? '触手打架' : index === 7 ? '小步走' : title)
  .concat(TOP_NAMES, EXTRA_NAMES, FILE_NAMES, STORY_NAMES);
const CRAB_IDS = PET_ACTIONS.concat(TOP_ACTIONS, FILE_ACTIONS);
const CRAB_NAMES = PET_NAMES.concat(TOP_NAMES, FILE_NAMES);

export function galleryIds(species: string): string[] {
  return species === 'squid' ? SQUID_IDS : CRAB_IDS;
}

export function galleryNames(species: string): string[] {
  return species === 'squid' ? SQUID_NAMES : CRAB_NAMES;
}

export function motionLength(species: string, action: string): number {
  if (FINANCE_IDS.includes(action)) return 40;
  const index = STORIES.indexOf(action);
  return index >= 0 ? STORY_LENGTHS[index] : species === 'squid' ? 12 : 10;
}

export function motionFrame(species: string, action: string, elapsed: number, fps: number): number {
  const count = motionLength(species, action);
  const scene = STORIES.includes(action);
  const frame = Math.floor(Math.max(0, elapsed) * (scene || FINANCE_IDS.includes(action) ? 10 : fps) / 1000);
  return scene ? Math.min(count - 1, frame) : frame % count;
}

// Only the running scene and its cooldown live here. A higher-priority event discards it immediately.
export class PetTimeline {
  action: string = '';
  since: number = 0;
  private last: string = '';
  private nextAt: number = 0;

  start(scene: string, now: number, explicit: boolean = false): boolean {
    if (!STORIES.includes(scene) || (!explicit && (now < this.nextAt || this.last === scene || this.active(now)))) {
      return false;
    }
    this.action = scene;
    this.since = now;
    this.nextAt = now + 120000;
    this.last = scene;
    return true;
  }

  active(now: number): boolean {
    if (this.action && now - this.since >= motionLength('squid', this.action) * 100) {
      this.cancel();
    }
    return !!this.action;
  }

  cancel(): void {
    this.action = '';
  }
}

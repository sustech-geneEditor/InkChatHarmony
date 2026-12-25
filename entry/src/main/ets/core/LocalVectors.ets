import { intelligence } from '@kit.ArkData';
import { deviceInfo } from '@kit.BasicServicesKit';
import { MemoryDatabase } from './MemoryDatabase';
import { safeSlice } from './MemoryLearner';

// No cloud model, model download endpoint or API fallback. This is an optional ranker.
export class LocalVectors {
  private model?: intelligence.TextEmbedding;
  private unavailable: boolean = false;
  private busy: boolean = false;
  private epoch: number = 0;
  private timer: number = -1;
  private idle: number = -1;
  private db: MemoryDatabase;

  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  status(): string {
    return this.unavailable ? '本机关键词和时间检索' : (this.model ? '本机语义与关键词检索' : '本机检索 · 按需加载语义模型');
  }

  stop(): void {
    this.epoch++;
    clearTimeout(this.timer);
    clearTimeout(this.idle);
    const model = this.model;
    this.model = undefined;
    if (model) {
      model.releaseModel().catch(() => {});
    }
  }

  private async vector(text: string, version: number): Promise<number[]> {
    if (deviceInfo.sdkApiVersion < 15 || !canIUse('SystemCapability.DistributedDataManager.DataIntelligence.Core')) {
      this.unavailable = true;
      return [];
    }
    if (!this.model) {
      const cfg: intelligence.ModelConfig = { version: intelligence.ModelVersion.BASIC_MODEL, isNpuAvailable: false };
      const loaded = await intelligence.getTextEmbeddingModel(cfg);
      if (version !== this.epoch) {
        return [];
      }
      await loaded.loadModel();
      if (version !== this.epoch) {
        await loaded.releaseModel();
        return [];
      }
      this.model = loaded;
    }
    clearTimeout(this.idle);
    this.idle = setTimeout(() => this.stop(), 45000);
    const vector = await this.model.getEmbedding(safeSlice(text, 500));
    if (version !== this.epoch || !Array.isArray(vector) || vector.length < 2 || vector.length > 4096 ||
      vector.some((n: number): boolean => !Number.isFinite(n))) {
      return [];
    }
    let sum = 0;
    vector.forEach((v: number) => { sum += v * v; });
    const length = Math.sqrt(sum);
    return length > 0 ? vector.map((v: number): number => Math.round(v / length * 10000)) : [];
  }

  // At most a small idle batch per interaction. Keep cold-start and unsupported devices off the send path.
  schedule(remaining: number = 6): void {
    if (remaining <= 0 || this.unavailable || this.busy) {
      return;
    }
    clearTimeout(this.timer);
    this.timer = setTimeout(() => { this.fill(remaining); }, 350);
  }

  private async fill(remaining: number): Promise<void> {
    if (this.busy || this.unavailable) {
      return;
    }
    const version = this.epoch;
    this.busy = true;
    let more = false;
    try {
      const space = this.db.space;
      const row = this.db.rows('SELECT mid,topic,excerpt FROM episodes WHERE space=? AND embedding=? ORDER BY at DESC LIMIT 1',
        [space, '']);
      if (row.length) {
        const vec = await this.vector(row[0][1] + ' ' + row[0][2], version);
        if (vec.length && version === this.epoch && this.db.space === space) {
          this.db.run('UPDATE episodes SET embedding=? WHERE mid=? AND space=?',
            [JSON.stringify(vec), row[0][0], space]);
          more = true;
        }
      }
    } catch {
      if (version === this.epoch) {
        this.unavailable = true;
        this.stop();
      }
    } finally {
      this.busy = false;
    }
    if (more) {
      this.schedule(remaining - 1);
    }
  }

  async rank(question: string): Promise<Map<string, number>> {
    const scores = new Map<string, number>();
    if (!this.model || this.busy || this.unavailable) {
      return scores;
    }
    const version = this.epoch;
    this.busy = true;
    let timeout = -1;
    try {
      const limit = new Promise<number[]>((resolve) => {
        timeout = setTimeout(() => { resolve([]); }, 150);
      });
      const vec = await Promise.race([this.vector(question, version), limit]);
      if (!vec.length || version !== this.epoch) {
        return scores;
      }
      const rows = this.db.rows('SELECT mid,embedding FROM episodes WHERE space=? AND embedding<>? ORDER BY at DESC LIMIT 256',
        [this.db.space, '']);
      rows.forEach((row: string[]) => {
        const saved = JSON.parse(row[1]) as number[];
        if (saved.length === vec.length) {
          let dot = 0;
          for (let i = 0; i < vec.length; i++) {
            dot += vec[i] * saved[i];
          }
          if (dot >= 76000000) {
            scores.set(row[0], dot / 100000000);
          }
        }
      });
    } catch {
      if (version === this.epoch) {
        this.unavailable = true;
        this.stop();
      }
    } finally {
      clearTimeout(timeout);
      this.busy = false;
    }
    return scores;
  }
}

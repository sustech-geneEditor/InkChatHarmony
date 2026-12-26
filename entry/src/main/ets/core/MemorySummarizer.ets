import { MemoryDatabase, memoryDay } from './MemoryDatabase';
import { util } from '@kit.ArkTS';

// Account-local counters only. No transport or scheduled requests.
export class MemoryUsage {
  calls: number = 0;
  context: number = 0;
  reads: number = 0;
  writes: number = 0;
  pending: number = 0;
  local: string = '';
}

export class MemorySummarizer {
  private db: MemoryDatabase;
  lastIssue: string = '';

  constructor(db: MemoryDatabase) {
    this.db = db;
  }

  usage(): MemoryUsage {
    const stats = new MemoryUsage();
    const row = this.db.rows('SELECT SUM(estimate),SUM(incoming),SUM(outgoing),COUNT(*) FROM memory_usage ' +
      'WHERE day=? AND space=? AND kind=?', [memoryDay(), this.db.space, 'agent'])[0];
    stats.context = Number(row[0]);
    stats.reads = Number(row[1]);
    stats.writes = Number(row[2]);
    stats.calls = Number(row[3]);
    return stats;
  }

  recordContext(estimate: number, reads: number = 0, writes: number = 0): void {
    if (estimate || reads || writes) {
      this.db.run('INSERT INTO memory_usage VALUES(?,?,?,?,?,?,?)',
        [util.generateRandomUUID(true), this.db.space, memoryDay(), 'agent', estimate, reads, writes]);
    }
  }
}

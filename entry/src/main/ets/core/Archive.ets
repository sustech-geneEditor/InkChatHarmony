import { readSnapshot, writeSnapshot } from './Snapshot';
import { Settings, Thread, Turn, normalizeBase } from './Chat';
import { restoreSearch } from './WebSearch';
import { validConnectionId } from './CredentialStore';

export class Archive {
  config: Settings = new Settings();
  threads: Thread[] = [];
  connectionId?: string;
  resumeId?: string;
}

// Small, local snapshots only. The settings form and the key are never serialized.
export function saveArchive(directory: string, config: Settings, history: Thread[], connectionId: string = '',
  resumeId?: string): void {
  const snapshot = new Archive();
  snapshot.resumeId = resumeId;
  if (validConnectionId(connectionId)) {
    snapshot.connectionId = connectionId;
  }
  snapshot.config = new Settings(config.base, config.model, config.responses, config.stream);
  snapshot.threads = history.filter((item: Thread): boolean => item.turns.length > 0).map((item: Thread): Thread => {
    const copy = new Thread();
    copy.id = item.id;
    copy.base = item.base;
    copy.title = item.title;
    copy.turns = item.turns.map((turn: Turn): Turn => {
      const message = new Turn(turn.role, turn.content);
      if (turn.role === 'assistant') {
        message.successful = turn.successful === true;
        if (turn.search) {
          message.search = restoreSearch(turn.search, turn.content);
        }
      }
      return message;
    });
    return copy;
  });
  let data = JSON.stringify(snapshot);
  if (data.length > 2000000) {
    snapshot.threads.forEach((thread: Thread) => {
      thread.turns.forEach((turn: Turn) => {
        if (turn.search) {
          turn.search = restoreSearch(turn.search, turn.content, false);
        }
      });
    });
    data = JSON.stringify(snapshot);
  }
  writeSnapshot(directory + '/inkchat.json', data);
}

export function loadArchive(directory: string): Archive {
  const data = readSnapshot(directory + '/inkchat.json');
  if (data === undefined) {
    return new Archive();
  }
  const archive = JSON.parse(data) as Archive;
  if (!archive.config || !Array.isArray(archive.threads) || typeof archive.config.base !== 'string' ||
    typeof archive.config.model !== 'string' || typeof archive.config.stream !== 'boolean' ||
    typeof archive.config.responses !== 'boolean') {
    throw new Error('Invalid archive');
  }
  if (!validConnectionId(archive.connectionId ?? '')) {
    archive.connectionId = undefined;
  }
  archive.config.base = normalizeBase(archive.config.base) || archive.config.base;
  archive.threads.forEach((item: Thread) => {
    if (!Array.isArray(item.turns) || typeof item.id !== 'string' || typeof item.title !== 'string' ||
      typeof item.base !== 'string') {
      throw new Error('Invalid conversation');
    }
    item.base = normalizeBase(item.base) || item.base;
    item.turns.forEach((turn: Turn) => {
      if ((turn.role !== 'assistant' && turn.role !== 'user') || typeof turn.content !== 'string') {
        throw new Error('Invalid message');
      }
      if (turn.role === 'assistant' && turn.search) {
        turn.search = restoreSearch(turn.search, turn.content);
      } else {
        turn.search = undefined;
      }
    });
  });
  return archive;
}

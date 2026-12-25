import { fileIo as fs } from '@kit.CoreFileKit';

// Local JSON snapshots only. Do not truncate the previous good file on interrupted writes.
export function readSnapshot(path: string): string | undefined {
  try {
    return fs.accessSync(path) ? fs.readTextSync(path) : undefined;
  } catch {
    throw new Error('Local read failed');
  }
}

export function writeSnapshot(path: string, data: string): void {
  if (data.length > 2000000) {
    throw new Error('Local snapshot is too large');
  }
  const temp = path + '.tmp';
  try {
    const handle = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(handle.fd, data);
      fs.fsyncSync(handle.fd);
    } finally {
      fs.closeSync(handle);
    }
    if (fs.readTextSync(temp) !== data) {
      throw new Error('Incomplete write');
    }
    fs.renameSync(temp, path);
  } catch {
    try {
      if (fs.accessSync(temp)) {
        fs.unlinkSync(temp);
      }
    } catch {
      // Keep the previous snapshot even if temporary file cleanup is unavailable.
    }
    throw new Error('Local write failed');
  }
}

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Settings, endpoint, normalizeBase } from './Chat';

const PREFIX = 'inkchat.v1.';
const MARKER = 'inkchat.connection.v1';

export function validConnectionId(id: string): boolean {
  return typeof id === 'string' && /^inkchat\.v1\.[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id);
}

export function validSecret(value: string): boolean {
  return typeof value === 'string' && /^[!-~]{1,1024}$/.test(value);
}

export function connectionError(code: number): string {
  switch (code) {
    case 24000002: return '未找到保存的密钥，请重新填写。';
    case 24000004:
    case 24000005: return '请设置安全锁屏密码并解锁手机后重试，也可以只在本次使用。';
    case 24000007:
    case 24000008:
    case 24000009: return '系统凭据异常，请清除后重新保存。';
    case 401:
    case 24000016: return '当前凭据或长度不受系统支持，可关闭记住开关后仅本次使用。';
    case 24000017:
    case 201: return '设备无法使用系统保险箱，可关闭记住开关后仅本次使用。';
    default: return '无法访问系统保险箱，请稍后重试。不会改为明文保存。';
  }
}

function encodeAsset(text: string): Uint8Array {
  return util.TextEncoder.create('utf-8').encodeInto(text);
}

// A picker can background the app and clear its foreground-only key. Compare a re-entry
// within this page lifetime without retaining the credential, or persisting a verifier.
export class SessionMatch {
  private salt: string = '';
  private mark: string = '';

  private digest(key: string): string {
    const data = encodeAsset(this.salt + '\n' + key);
    try {
      const md = cryptoFramework.createMd('SHA256');
      md.updateSync({ data: data });
      return new util.Base64Helper().encodeToStringSync(md.digestSync().data);
    } catch {
      return '';
    } finally {
      data.fill(0);
    }
  }

  set(key: string): void {
    this.salt = key ? util.generateRandomUUID(true) : '';
    this.mark = key ? this.digest(key) : '';
  }

  matches(key: string): boolean {
    return !!key && !!this.mark && this.digest(key) === this.mark;
  }
}

function decodeAsset(data: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(data);
}

// Discard OS diagnostic text. Callers only consume a numeric error code and a local message.
class VaultError extends Error {
  code: number;
  constructor(code: number) {
    super('Credential service error');
    this.code = code;
  }
}

// Only this schema goes into the protected SECRET field. Never pass this object to UI state or Archive.
export class StoredConnection {
  version: number = 1;
  destination: string = '';
  value: string = '';
  consent: boolean = false;
}

function target(config: Settings): string {
  if (!config.base || config.base !== normalizeBase(config.base)) {
    throw new Error('Invalid connection');
  }
  return endpoint(config);
}

// No data is silently migrated across destinations. A new alias is activated only
// after a verified write and successful commit of the non-secret archive pointer.
export class CredentialStore {
  available(): boolean {
    return canIUse('SystemCapability.Security.Asset');
  }

  private queryFor(id: string): asset.AssetMap {
    if (!validConnectionId(id)) {
      throw new Error('Invalid credential reference');
    }
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, encodeAsset(id));
    query.set(asset.Tag.DATA_LABEL_CRITICAL_1, encodeAsset(MARKER));
    return query;
  }

  // Only enumerate our own connection metadata, never secret values. An exact
  // lookup also verifies ownership before removing an alias from this app.
  async inventory(id: string = ''): Promise<string[]> {
    const query: asset.AssetMap = id ? this.queryFor(id) : new Map();
    query.set(asset.Tag.DATA_LABEL_CRITICAL_1, encodeAsset(MARKER));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
    query.set(asset.Tag.RETURN_LIMIT, 100);
    const ids: string[] = [];
    try {
      let offset = 0;
      while (true) {
        if (offset > 0) {
          query.set(asset.Tag.RETURN_OFFSET, offset);
        }
        const entries = await asset.query(query);
        entries.forEach((row: asset.AssetMap) => {
          const raw = row.get(asset.Tag.ALIAS);
          if (raw instanceof Uint8Array) {
            const alias = decodeAsset(raw);
            if (validConnectionId(alias)) {
              ids.push(alias);
            }
          }
        });
        if (id || entries.length < 100) {
          break;
        }
        offset += entries.length;
      }
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) {
        throw new VaultError((error as BusinessError).code);
      }
    }
    return ids;
  }

  async load(id: string, config: Settings): Promise<StoredConnection> {
    const expected = target(config);
    const query = this.queryFor(id);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    let entries: asset.AssetMap[];
    try {
      entries = await asset.query(query);
    } catch (error) {
      throw new VaultError((error as BusinessError).code);
    }
    const bytes = entries.length === 1 ? entries[0].get(asset.Tag.SECRET) : undefined;
    if (!(bytes instanceof Uint8Array)) {
      throw new Error('Missing credential');
    }
    try {
      const record = JSON.parse(decodeAsset(bytes)) as StoredConnection;
      if (record.version !== 1 || !validSecret(record.value) || typeof record.consent !== 'boolean' ||
        record.destination !== expected || expected !== target(config) || expected.includes(record.value) ||
        config.model.includes(record.value)) {
        throw new VaultError(24000007);
      }
      return record;
    } catch {
      throw new VaultError(24000007);
    } finally {
      bytes.fill(0);
    }
  }

  async create(config: Settings, value: string, consent: boolean): Promise<string> {
    const record = new StoredConnection();
    record.destination = target(config);
    if (!validSecret(value) || config.model.includes(value) || record.destination.includes(value)) {
      throw new Error('Invalid credential');
    }
    record.value = value;
    record.consent = consent;
    const id = PREFIX + util.generateRandomUUID(true).toLowerCase();
    const attributes = this.queryFor(id);
    const bytes = encodeAsset(JSON.stringify(record));
    attributes.set(asset.Tag.SECRET, bytes);
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
    attributes.set(asset.Tag.REQUIRE_PASSWORD_SET, true);
    attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    attributes.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
    attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.THROW_ERROR);
    try {
      await asset.add(attributes);
    } catch (error) {
      throw new VaultError((error as BusinessError).code);
    } finally {
      bytes.fill(0);
      record.value = '';
    }
    try {
      const checked = await this.load(id, config);
      if (checked.value !== value || checked.consent !== consent) {
        throw new Error('Credential verification failed');
      }
      checked.value = '';
      return id;
    } catch (error) {
      // We just created this unique alias. A failed readback must not make
      // rollback depend on the failing query service.
      await this.removeOwned(id);
      throw new VaultError((error as BusinessError).code);
    }
  }

  async allowMemory(id: string, config: Settings): Promise<void> {
    const record = await this.load(id, config);
    if (record.consent) {
      record.value = '';
      return;
    }
    record.consent = true;
    const bytes = encodeAsset(JSON.stringify(record));
    record.value = '';
    try {
      const fields: asset.AssetMap = new Map();
      fields.set(asset.Tag.SECRET, bytes);
      await asset.update(this.queryFor(id), fields);
    } catch (error) {
      throw new VaultError((error as BusinessError).code);
    } finally {
      bytes.fill(0);
    }
  }

  async remove(id: string): Promise<void> {
    if (!validConnectionId(id)) {
      throw new Error('Invalid credential reference');
    }
    if (!(await this.inventory(id)).includes(id)) {
      return;
    }
    await this.removeOwned(id);
    if ((await this.inventory(id)).includes(id)) {
      throw new Error('Removal not confirmed');
    }
  }

  private async removeOwned(id: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, encodeAsset(id));
    try {
      await asset.remove(query);
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) {
        throw new VaultError((error as BusinessError).code);
      }
    }
  }
}

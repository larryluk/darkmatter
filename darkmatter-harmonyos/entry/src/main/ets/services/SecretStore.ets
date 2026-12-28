import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

const HOST_PREFIX: string = 'wormhole.host.';
const KEY_PREFIX: string = 'wormhole.key.';
const ERR_DUPLICATED: number = 24000003;
// Asset Store rejects SECRET larger than 1024 bytes, so long secrets (PEM private keys) are split into chunks.
const CHUNK_BYTES: number = 900;
const MAX_CHUNKS: number = 16;

class SecretMark {
  digest: string = '';
  chunks: number = 0;
}

export class SecretStore {
  // What is currently stored per alias in this process (digest + chunk count). Lets save() skip
  // unchanged secrets and only clean up chunk slots that actually existed before.
  private static marks: Map<string, SecretMark> = new Map<string, SecretMark>();

  static hostAlias(id: string): string {
    return HOST_PREFIX + id;
  }

  static keyAlias(id: string): string {
    return KEY_PREFIX + id;
  }

  private static encode(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private static decode(data: Uint8Array): string {
    return util.TextDecoder.create('utf-8').decodeToString(data);
  }

  private static digest(bytes: Uint8Array): string {
    let h = 0x811c9dc5;
    for (let i = 0; i < bytes.length; i++) {
      h = Math.imul(h ^ bytes[i], 0x01000193) >>> 0;
    }
    return bytes.length + ':' + h.toString(16);
  }

  private static aliasMap(alias: string): asset.AssetMap {
    const map: asset.AssetMap = new Map<asset.Tag, asset.Value>();
    map.set(asset.Tag.ALIAS, SecretStore.encode(alias));
    return map;
  }

  private static putRaw(alias: string, bytes: Uint8Array): boolean {
    try {
      const attrs: asset.AssetMap = SecretStore.aliasMap(alias);
      attrs.set(asset.Tag.SECRET, bytes);
      attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      try {
        asset.addSync(attrs);
        return true;
      } catch (e) {
        const err = e as BusinessError;
        if (err.code === ERR_DUPLICATED) {
          const update: asset.AssetMap = new Map<asset.Tag, asset.Value>();
          update.set(asset.Tag.SECRET, bytes);
          asset.updateSync(SecretStore.aliasMap(alias), update);
          return true;
        }
      }
    } catch (e) {
    }
    return false;
  }

  private static getRaw(alias: string): Uint8Array | null {
    try {
      const query: asset.AssetMap = SecretStore.aliasMap(alias);
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const rows = asset.querySync(query);
      if (rows && rows.length > 0) {
        const secret = rows[0].get(asset.Tag.SECRET);
        if (secret instanceof Uint8Array) {
          return secret;
        }
      }
    } catch (e) {
    }
    return null;
  }

  private static removeRaw(alias: string): void {
    try {
      asset.removeSync(SecretStore.aliasMap(alias));
    } catch (e) {
    }
  }

  private static splitBytes(bytes: Uint8Array): Uint8Array[] {
    if (bytes.length <= CHUNK_BYTES) {
      return [bytes];
    }
    const chunks: Uint8Array[] = [];
    let start = 0;
    while (start < bytes.length) {
      let end = Math.min(start + CHUNK_BYTES, bytes.length);
      while (end < bytes.length && end > start && (bytes[end] & 0xC0) === 0x80) {
        end--;
      }
      if (end === start) {
        end = Math.min(start + CHUNK_BYTES, bytes.length);
      }
      chunks.push(bytes.slice(start, end));
      start = end;
    }
    return chunks;
  }

  private static clearChunkSlots(alias: string, from: number, to: number): void {
    let end = to;
    if (end > MAX_CHUNKS) {
      end = MAX_CHUNKS;
    }
    for (let i = from; i < end; i++) {
      SecretStore.removeRaw(alias + '#' + i);
    }
  }

  static put(alias: string, secret: string): boolean {
    if (!secret) {
      SecretStore.remove(alias);
      return true;
    }
    const bytes = SecretStore.encode(secret);
    const digest = SecretStore.digest(bytes);
    const prev = SecretStore.marks.get(alias);
    if (prev !== undefined && prev.digest === digest) {
      return true;
    }
    // Unknown previous layout (first write in this process): sweep all slots to stay correct.
    const prevChunks = prev !== undefined ? prev.chunks : MAX_CHUNKS;
    const chunks = SecretStore.splitBytes(bytes);
    if (chunks.length > MAX_CHUNKS) {
      return false;
    }
    const n = chunks.length;
    if (n === 1) {
      if (!SecretStore.putRaw(alias, chunks[0])) {
        return false;
      }
      SecretStore.clearChunkSlots(alias, 0, prevChunks);
    } else {
      for (let i = 0; i < n; i++) {
        if (!SecretStore.putRaw(alias + '#' + i, chunks[i])) {
          return false;
        }
      }
      SecretStore.clearChunkSlots(alias, n, prevChunks);
      SecretStore.removeRaw(alias);
    }
    const mark = new SecretMark();
    mark.digest = digest;
    mark.chunks = n;
    SecretStore.marks.set(alias, mark);
    return true;
  }

  static get(alias: string): string | null {
    const whole = SecretStore.getRaw(alias);
    if (whole !== null) {
      const mark = new SecretMark();
      mark.digest = SecretStore.digest(whole);
      mark.chunks = 1;
      SecretStore.marks.set(alias, mark);
      return SecretStore.decode(whole);
    }
    let out = '';
    let found = false;
    const parts: Uint8Array[] = [];
    for (let i = 0; i < MAX_CHUNKS; i++) {
      const part = SecretStore.getRaw(alias + '#' + i);
      if (part === null) {
        break;
      }
      parts.push(part);
      out += SecretStore.decode(part);
      found = true;
    }
    if (!found) {
      return null;
    }
    let total = 0;
    for (let i = 0; i < parts.length; i++) {
      total += parts[i].length;
    }
    const all = new Uint8Array(total);
    let off = 0;
    for (let i = 0; i < parts.length; i++) {
      all.set(parts[i], off);
      off += parts[i].length;
    }
    const mark = new SecretMark();
    mark.digest = SecretStore.digest(all);
    mark.chunks = parts.length;
    SecretStore.marks.set(alias, mark);
    return out;
  }

  static remove(alias: string): void {
    const prev = SecretStore.marks.get(alias);
    SecretStore.marks.delete(alias);
    SecretStore.removeRaw(alias);
    SecretStore.clearChunkSlots(alias, 0, prev !== undefined ? prev.chunks : MAX_CHUNKS);
  }
}

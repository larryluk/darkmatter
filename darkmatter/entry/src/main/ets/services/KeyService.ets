import ssh from 'libssh_core.so';
import { fileIo as fs, picker, fileUri } from '@kit.CoreFileKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { KeyInfo, PickedPem, newId, today } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { SshNative, KeyMaterial } from './SshNative';
import { SecretStore } from './SecretStore';

const MAX_PEM_BYTES: number = 131072;

export class KeyService {
  static async createKey(name: string, bits: number): Promise<KeyInfo> {
    const clean = name.trim();
    if (!clean) {
      throw new Error('请填写密钥名称');
    }
    let json = '';
    try {
      json = await ssh.generateRsaKey(bits);
    } catch (err) {
      throw new Error(SshNative.friendlyError(err));
    }
    const mat = JSON.parse(json) as KeyMaterial;
    const key: KeyInfo = {
      id: newId('k'),
      name: clean,
      bits: mat.bits,
      origin: '应用内创建',
      date: today(),
      fingerprint: mat.fingerprint,
      publicKey: mat.publicKey,
      privateKey: mat.privateKey
    };
    AppStore.keys.unshift(key);
    AppStore.formKeyId = key.id;
    AppStore.save();
    AppStore.bump();
    return key;
  }

  static async importKey(name: string, pem: string): Promise<KeyInfo> {
    const clean = name.trim();
    if (!clean) {
      throw new Error('请填写密钥名称');
    }
    if (!pem.trim()) {
      throw new Error('请粘贴私钥内容');
    }
    let json = '';
    try {
      json = await ssh.normalizeKey(pem);
    } catch (err) {
      throw new Error(SshNative.friendlyError(err));
    }
    const mat = JSON.parse(json) as KeyMaterial;
    const key: KeyInfo = {
      id: newId('k'),
      name: clean,
      bits: mat.bits,
      origin: '导入',
      date: today(),
      fingerprint: mat.fingerprint,
      publicKey: mat.publicKey,
      privateKey: mat.privateKey
    };
    AppStore.keys.unshift(key);
    AppStore.formKeyId = key.id;
    AppStore.save();
    AppStore.bump();
    return key;
  }

  static deleteKey(id: string): void {
    const next: KeyInfo[] = [];
    for (let i = 0; i < AppStore.keys.length; i++) {
      if (AppStore.keys[i].id !== id) {
        next.push(AppStore.keys[i]);
      }
    }
    AppStore.keys = next;
    if (AppStore.formKeyId === id) {
      AppStore.formKeyId = '';
    }
    if (AppStore.currentKeyId === id) {
      AppStore.currentKeyId = '';
    }
    SecretStore.remove(SecretStore.keyAlias(id));
    try {
      fs.unlinkSync(AppStore.filesDir + '/keys/' + id + '.pem');
    } catch (e) {
    }
    AppStore.save();
    AppStore.bump();
  }

  static async copyText(text: string): Promise<boolean> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch (err) {
      return false;
    }
  }

  static async pickPem(): Promise<PickedPem | null> {
    const ctx = AppStore.appCtx;
    if (ctx === null) {
      throw new Error('当前页面无法打开文件选择器，请重试');
    }
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    let uris: string[] = [];
    try {
      const view = new picker.DocumentViewPicker(ctx);
      uris = await view.select(options);
    } catch (err) {
      const e = err as BusinessError;
      if (e.code === 13900042 || e.code === 13900020) {
        return null;
      }
      throw new Error('无法打开文件选择器，请重试');
    }
    if (!uris || uris.length === 0) {
      return null;
    }
    const uriText = uris[0];
    let name = '';
    try {
      name = new fileUri.FileUri(uriText).name;
    } catch (e) {
      name = '';
    }
    if (name.toLowerCase().endsWith('.pem')) {
      name = name.substring(0, name.length - 4);
    }
    const pem = KeyService.readPickedPem(uriText);
    return { name: name, pem: pem };
  }

  private static readPickedPem(uriText: string): string {
    let file: fs.File;
    try {
      file = fs.openSync(uriText, fs.OpenMode.READ_ONLY);
    } catch (e) {
      throw new Error('无法读取选中的文件，请重试');
    }
    try {
      const size = fs.statSync(file.fd).size;
      if (size <= 0) {
        throw new Error('选中的文件内容为空');
      }
      if (size > MAX_PEM_BYTES) {
        throw new Error('私钥文件过大，请选择 128 KB 以内的 PEM 文件');
      }
      const buffer = new ArrayBuffer(size);
      const readLen = fs.readSync(file.fd, buffer, { offset: 0, length: size });
      if (readLen <= 0) {
        throw new Error('无法读取选中的文件，请重试');
      }
      const data = new Uint8Array(buffer, 0, Math.min(readLen, size));
      const text = util.TextDecoder.create('utf-8').decodeToString(data);
      if (!text.trim()) {
        throw new Error('选中的文件内容为空');
      }
      if (text.indexOf('\u0000') >= 0) {
        throw new Error('选中的不是文本格式的私钥文件');
      }
      return text.trim();
    } catch (e) {
      if (e instanceof Error) {
        throw e;
      }
      throw new Error('无法读取选中的文件，请重试');
    } finally {
      try {
        fs.closeSync(file);
      } catch (e) {
      }
    }
  }

  static async copyPublic(key: KeyInfo): Promise<boolean> {
    return KeyService.copyText(key.publicKey);
  }

  static async exportPrivate(key: KeyInfo): Promise<boolean> {
    const ctx = AppStore.appCtx;
    if (ctx === null) {
      return false;
    }
    let uris: string[] = [];
    try {
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [key.name + '.pem'];
      const view = new picker.DocumentViewPicker(ctx);
      uris = await view.save(options);
    } catch (err) {
      return false;
    }
    if (!uris || uris.length === 0) {
      return false;
    }
    try {
      const file = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, key.privateKey);
      fs.closeSync(file);
      return true;
    } catch (err) {
      return false;
    }
  }
}

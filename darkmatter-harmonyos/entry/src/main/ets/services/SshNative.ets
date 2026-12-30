import ssh from 'libssh_core.so';
import { Host, KeyInfo } from '../model/Types';

export interface SshHandle {
  readonly __ssh?: number;
}

export interface ForwardHandle {
  readonly __fwd?: number;
}

export interface ForwardStats {
  sent: number;
  read: number;
  clients: number;
}

export interface ProbeInfo {
  alive: boolean;
  serviceOpen: boolean;
  web: boolean;
  timedOut: boolean;
  fatal: boolean;
  webConclusive: boolean;
  scheme: string;
  title: string;
  status: number;
  latencyMs: number;
  error: string;
}

export interface KeyMaterial {
  privateKey: string;
  publicKey: string;
  fingerprint: string;
  bits: number;
}

export class SshNative {
  static findKey(keys: KeyInfo[], id: string): KeyInfo | null {
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].id === id) {
        return keys[i];
      }
    }
    return null;
  }

  static friendlyError(err: Object): string {
    const e = err as Error;
    let msg = e && e.message ? e.message : String(err);
    if (msg.indexOf('Password authentication failed') >= 0) {
      return '密码认证失败，请检查用户名和密码';
    }
    if (msg.indexOf('Key authentication failed') >= 0) {
      return '密钥认证失败，请确认公钥已加入远程主机的 authorized_keys';
    }
    if (msg.indexOf('DNS resolve failed') >= 0) {
      return '无法解析主机地址，请检查服务器地址';
    }
    if (msg.indexOf('TCP connect failed') >= 0) {
      return '无法连接到主机，请检查地址、端口与网络';
    }
    if (msg.indexOf('SSH handshake failed') >= 0) {
      return 'SSH 握手失败，无法建立安全连接';
    }
    if (msg.toLowerCase().indexOf('timeout') >= 0 || msg.indexOf('超时') >= 0) {
      return '连接超时，请检查网络后重试';
    }
    if (msg.indexOf('本地端口已被占用') >= 0) {
      return '本地端口已被占用，请更换本地端口';
    }
    if (msg.length > 160) {
      msg = msg.substring(0, 160);
    }
    return msg;
  }

  static readonly HOSTKEY_UNKNOWN: string = 'HOSTKEY_UNKNOWN:';
  static readonly HOSTKEY_MISMATCH: string = 'HOSTKEY_MISMATCH:';

  static hostKeyFingerprint(handle: SshHandle): string {
    try {
      const fp = ssh.getHostKeyFingerprint(handle) as string;
      return fp ? fp : '';
    } catch (e) {
      return '';
    }
  }

  // Read-only host key probe (handshake only, no auth). Resolves the same
  // Base64 SHA-256 fingerprint as hostKeyFingerprint(), or '' on failure.
  static probeHostKey(host: string, port: number, timeoutMs: number = 1000): Promise<string> {
    try {
      return ssh.probeHostKey(host, port, timeoutMs) as Promise<string>;
    } catch (e) {
      return Promise.resolve('');
    }
  }

  // Concurrent read-only host key batch probe (uses native worker threads).
  // Resolves "ip\tfp\n" lines for hosts whose key could be read.
  static probeHostKeyBatch(hosts: string[], port: number, timeoutMs: number = 1000,
    concurrency: number = 48): Promise<string> {
    try {
      return ssh.probeHostKeyBatch(hosts, port, timeoutMs, concurrency) as Promise<string>;
    } catch (e) {
      return Promise.resolve('');
    }
  }

  static async connectHost(host: Host, keys: KeyInfo[]): Promise<SshHandle> {
    const handle: SshHandle = ssh.createContext() as SshHandle;
    try {
      if (host.auth === 'key') {
        const key = SshNative.findKey(keys, host.keyId);
        if (!key) {
          throw new Error('请选择登录密钥');
        }
        await ssh.connectWithKey(handle, host.addr, host.port, host.user, key.privateKey, '', 15, 30);
      } else {
        await ssh.connect(handle, host.addr, host.port, host.user, host.password, 15, 30);
      }
      const fp = SshNative.hostKeyFingerprint(handle);
      const trusted = host.hostKey ? host.hostKey : '';
      if (fp.length > 0) {
        if (trusted.length === 0) {
          try {
            ssh.disconnect(handle);
          } catch (e2) {
          }
          throw new Error(SshNative.HOSTKEY_UNKNOWN + fp);
        }
        if (trusted !== fp) {
          try {
            ssh.disconnect(handle);
          } catch (e2) {
          }
          throw new Error(SshNative.HOSTKEY_MISMATCH + trusted + '|' + fp);
        }
      }
      return handle;
    } catch (err) {
      try {
        ssh.disconnect(handle);
      } catch (e2) {
      }
      throw new Error(SshNative.friendlyError(err));
    }
  }

  static isAlive(handle: SshHandle): boolean {
    try {
      return ssh.isAlive(handle) === true;
    } catch (e) {
      return false;
    }
  }

  static isForwardAlive(handle: ForwardHandle): boolean {
    try {
      return ssh.isForwardAlive(handle) === true;
    } catch (e) {
      return false;
    }
  }

  // wantHttp=false performs only a lightweight liveness check (open + close the
  // direct-tcpip channel, measure latency) without sending an HTTP request.
  static async probe(handle: SshHandle, remotePort: number, remoteHost: string, wantHttp: boolean = true): Promise<ProbeInfo> {
    const json: string = await ssh.probeService(handle, remotePort, 5000, remoteHost, wantHttp) as string;
    const result = JSON.parse(json) as ProbeInfo;
    return result;
  }

  // The forward attaches to the host's existing SSH session (sshHandle); no
  // credentials are passed or copied here anymore.
  static async startForward(forward: ForwardHandle, sshHandle: SshHandle, remoteHost: string, remotePort: number,
    localPort: number, allowLan: boolean): Promise<number> {
    try {
      const actual: number = await ssh.startForward(forward, sshHandle, remoteHost, remotePort, localPort,
        allowLan) as number;
      return actual;
    } catch (err) {
      throw new Error(SshNative.friendlyError(err));
    }
  }

  static attachForward(forward: ForwardHandle, sshHandle: SshHandle): boolean {
    try {
      return ssh.attachForward(forward, sshHandle) === true;
    } catch (e) {
      return false;
    }
  }

  static isForwardPaused(forward: ForwardHandle): boolean {
    try {
      return ssh.isForwardPaused(forward) === true;
    } catch (e) {
      return false;
    }
  }

  static forwardStats(forward: ForwardHandle): ForwardStats | null {
    try {
      return ssh.getForwardStats(forward) as ForwardStats;
    } catch (e) {
      return null;
    }
  }
}

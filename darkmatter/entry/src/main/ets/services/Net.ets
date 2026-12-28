import { connection } from '@kit.NetworkKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppStore } from '../store/AppStore';

export class Net {
  private static cached: string = '';
  private static netConn: connection.NetConnection | null = null;
  private static online: boolean = true;
  private static onUp: (() => void) | null = null;
  private static onDown: (() => void) | null = null;

  static isNetworkUp(): boolean {
    return Net.online;
  }

  static startWatch(onUp: () => void, onDown: () => void): void {
    Net.onUp = onUp;
    Net.onDown = onDown;
    if (Net.netConn !== null) {
      return;
    }
    try {
      const conn = connection.createNetConnection();
      conn.register((err: BusinessError) => {
        if (err && err.code) {
          return;
        }
      });
      conn.on('netAvailable', (_handle: connection.NetHandle) => {
        Net.refresh();
      });
      conn.on('netLost', (_handle: connection.NetHandle) => {
        Net.refresh();
      });
      Net.netConn = conn;
      Net.refresh();
    } catch (e) {
    }
  }

  private static refresh(): void {
    let up = true;
    try {
      const handle = connection.getDefaultNetSync();
      up = handle !== undefined && handle !== null && handle.netId !== 0;
    } catch (e) {
      up = Net.online;
    }
    const changed = up !== Net.online;
    Net.online = up;
    if (changed) {
      Net.cached = '';
    }
    if (up) {
      if (Net.onUp !== null) {
        Net.onUp();
      }
    } else if (Net.onDown !== null) {
      Net.onDown();
    }
  }

  static localIp(): string {
    if (Net.cached.length > 0) {
      return Net.cached;
    }
    try {
      const handle = connection.getDefaultNetSync();
      if (handle && handle.netId !== 0) {
        const props = connection.getConnectionPropertiesSync(handle);
        for (let i = 0; i < props.linkAddresses.length; i++) {
          const addr = props.linkAddresses[i].address;
          if (addr && addr.family === 1 && addr.address && addr.address !== '127.0.0.1') {
            Net.cached = addr.address;
            return Net.cached;
          }
        }
      }
    } catch (e) {
    }
    return '';
}

  static clearCache(): void {
    Net.cached = '';
  }

  static displayIp(): string {
    const ip = Net.localIp();
    return ip.length > 0 ? ip : '本机局域网 IP';
  }

  static openExternal(url: string): void {
    const ctx: common.UIAbilityContext | null = AppStore.appCtx;
    if (ctx === null) {
      return;
    }
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: url };
      ctx.startAbility(want).catch((e: Object) => {
        AppStore.toast('无法打开系统浏览器');
      });
    } catch (e) {
      AppStore.toast('无法打开系统浏览器');
    }
  }
}

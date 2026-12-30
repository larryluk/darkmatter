import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { promptAction } from '@kit.ArkUI';
import { Host, Tunnel, KeyInfo, Settings, PersistedState, HostKeyPrompt, IntranetService, IntranetAddResult, IntranetSyncMatch, HB_SECONDS, HB_OPTIONS, newId, isValidRemoteHost, INTRANET_HOST_ID, INTRANET_TAB_PREFIX } from '../model/Types';
import { Theme } from '../services/Theme';
import { SecretStore } from '../services/SecretStore';
import { WebTabs } from '../services/WebTabs';
import { SystemBar } from '../services/SystemBar';
import { IntranetProbe, ProbeOutcome } from '../services/IntranetProbe';
import { IntranetScan, DiscoveredHostKey } from '../services/IntranetScan';
import { intranetSyncBannerText, INTRANET_SYNC_MSG_NO_TRUSTED_HOSTS, INTRANET_SYNC_MSG_NO_SUBNETS, INTRANET_SYNC_MSG_SCANNING, INTRANET_SYNC_MSG_FAILED } from './IntranetSyncLogic';

export class AppStore {
  static hosts: Host[] = [];
  static tunnels: Tunnel[] = [];
  static keys: KeyInfo[] = [];
  static intranet: IntranetService[] = [];
  static settings: Settings = { themeMode: 'system', hbSeconds: 10, defaultLan: false, autoReconnect: true, idleMinutes: 0, intranetEnabled: false };
  // Host filter shared by the sidebar, the drawer and the home search chips.
  static pickedHostIds: string[] = [];
  static pickedTunnelIds: string[] = [];
  static systemDark: boolean = false;
  static version: number = 0;
  // Per-second runtime fields (hb/uptime/retryIn/ms) use this lighter counter so the
  // 1s ticker does not invalidate every view that binds to 'appVersion'.
  static tickVersion: number = 0;
  static initialized: boolean = false;
  static saveTimer: number = -1;
  static dirty: boolean = false;
  static filesDir: string = '';
  static appCtx: common.UIAbilityContext | null = null;
  static navStack: NavPathStack | null = null;

  static wide: boolean = false;
  static gridCols: number = 1;
  static screen: string = 'main';
  static drawerOpen: boolean = false;
  static sheet: string = '';
  static currentHostId: string = '';
  static currentTunnelId: string = '';
  static currentKeyId: string = '';
  static currentWebTunnelId: string = '';
  static currentIntranetId: string = '';
  static renameDraft: string = '';
  static webTabs: string[] = [];
  static webActiveTab: string = '';
  static webOpen: boolean = false;
  static webMounted: boolean = false;
  static formKeyId: string = '';
  static account: string = '';
  static editingHostId: string = '';
  static pendingHost: Host | null = null;
  static restoreDismissed: boolean = false;
  static hostKeyPrompt: HostKeyPrompt | null = null;
  static webCanBack: boolean = false;
  static webCanFwd: boolean = false;
  static webNavReq: string = '';
  // 内网「同步网页服务」运行状态（不持久化）。
  static intranetSyncState: string = 'idle'; // 'idle' | 'running' | 'done' | 'error'
  static intranetSyncError: string = '';
  static intranetSyncMatches: IntranetSyncMatch[] = [];
  static intranetSyncAdded: number = 0;
  static intranetSyncUpdated: number = 0;
  static intranetSyncScanned: number = 0;
  static intranetSyncTotal: number = 0;
  static intranetSyncRunning: boolean = false;
  // 首页横幅文本：扫描中（正在扫描内网网段，请稍候…，不可关闭）/ 完成文案 / 错误提示（可点击“好的”清除）。
  static intranetSyncBanner: string = '';
  static intranetSyncDiscovered: number = 0;

  static init(ctx: common.UIAbilityContext): void {
    AppStore.appCtx = ctx;
    AppStore.filesDir = ctx.filesDir;
    AppStore.systemDark = ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    if (!AppStore.initialized) {
      AppStore.initialized = true;
      AppStore.load();
      AppStore.version = 1;
      try {
        AppStorage.setOrCreate('appVersion', AppStore.version);
      } catch (e) {
      }
    }
    AppStore.applyTheme();
    AppStore.bump();
  }

  static bump(): void {
    AppStore.version++;
    try {
      AppStorage.setOrCreate('appVersion', AppStore.version);
    } catch (e) {
    }
  }

  static bumpTick(): void {
    AppStore.tickVersion++;
    try {
      AppStorage.setOrCreate('tickVersion', AppStore.tickVersion);
    } catch (e) {
    }
  }

  static setWide(value: boolean): void {
    AppStore.setLayout(value, AppStore.gridCols);
  }

  static setWidth(widthVp: number): void {
    const cols = widthVp >= 900 ? 3 : (widthVp >= 600 ? 2 : 1);
    if (AppStore.gridCols === cols) {
      return;
    }
    AppStore.gridCols = cols;
    AppStore.bump();
  }

  static setLayout(wide: boolean, cols: number): void {
    if (AppStore.wide === wide && AppStore.gridCols === cols) {
      return;
    }
    AppStore.wide = wide;
    AppStore.gridCols = cols;
    if (!wide) {
      AppStore.drawerOpen = false;
    }
    AppStore.bump();
  }

  static syncScreen(): void {
    let name = 'main';
    if (AppStore.navStack !== null) {
      const names = AppStore.navStack.getAllPathName();
      if (names.length > 0) {
        name = names[names.length - 1];
      }
    }
    AppStore.screen = name;
  }

  static setSystemDark(dark: boolean): void {
    if (AppStore.systemDark === dark) {
      return;
    }
    AppStore.systemDark = dark;
    if (AppStore.settings.themeMode === 'system') {
      AppStore.applyTheme();
      AppStore.bump();
    }
  }

  static setThemeMode(mode: string): void {
    AppStore.settings.themeMode = mode;
    AppStore.applyTheme();
    AppStore.save();
    AppStore.bump();
  }

  static applyTheme(): void {
    const mode = AppStore.settings.themeMode;
    const dark = mode === 'dark' || (mode === 'system' && AppStore.systemDark);
    Theme.setDark(dark);
    if (AppStore.appCtx !== null) {
      try {
        let colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
        if (mode === 'dark') {
          colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        } else if (mode === 'light') {
          colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
        }
        AppStore.appCtx.setColorMode(colorMode);
      } catch (e) {
      }
    }
    // Apply after setColorMode: the color mode change may reset system bar colors.
    SystemBar.apply();
  }

  static effectiveModeName(): string {
    const dark = AppStore.settings.themeMode === 'dark' ||
      (AppStore.settings.themeMode === 'system' && AppStore.systemDark);
    return dark ? '黑夜' : '白天';
  }

  static toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (e) {
    }
  }

  private static readStateFile(path: string): PersistedState | null {
    try {
      if (!fs.accessSync(path)) {
        return null;
      }
      const text = fs.readTextSync(path);
      if (!text || text.length === 0) {
        return null;
      }
      return JSON.parse(text) as PersistedState;
    } catch (e) {
      return null;
    }
  }

  static load(): void {
    if (!AppStore.filesDir) {
      return;
    }
    const path = AppStore.filesDir + '/wormhole_state.json';
    const bak = path + '.bak';
    const hadMain = fs.accessSync(path);
    const hadBak = hadMain ? false : fs.accessSync(bak);
    let state = AppStore.readStateFile(path);
    if (state === null) {
      state = AppStore.readStateFile(bak);
    }
    if (state !== null) {
      AppStore.hosts = state.hosts ? state.hosts : [];
      AppStore.tunnels = state.tunnels ? state.tunnels : [];
      AppStore.keys = state.keys ? state.keys : [];
      if (state.settings && state.settings.themeMode) {
        AppStore.settings = state.settings;
      }
      AppStore.intranet = AppStore.restoreIntranet(state.intranet);
      // Tunnels always start stopped after a cold start, so no web tab survives a restart.
      AppStore.webTabs = [];
      AppStore.webActiveTab = '';
      AppStore.webOpen = false;
      AppStore.webMounted = false;
    } else if (hadMain || hadBak) {
      // Both the main file and its backup were unreadable or corrupt: start clean.
      AppStore.hosts = [];
      AppStore.tunnels = [];
      AppStore.keys = [];
      AppStore.intranet = [];
      AppStore.webTabs = [];
      AppStore.webActiveTab = '';
    }
    AppStore.pickedHostIds = [];
    AppStore.pickedTunnelIds = [];
    AppStore.currentIntranetId = '';
    AppStore.normalizeSettings();
    let migrated = false;
    for (let i = 0; i < AppStore.hosts.length; i++) {
      const h = AppStore.hosts[i];
      h.up = false;
      if (!h.auth) {
        h.auth = 'password';
      }
      const secret = SecretStore.get(SecretStore.hostAlias(h.id));
      if (secret !== null) {
        h.password = secret;
      } else if (h.password) {
        migrated = true;
      }
    }
    for (let i = 0; i < AppStore.keys.length; i++) {
      const k = AppStore.keys[i];
      const secret = SecretStore.get(SecretStore.keyAlias(k.id));
      if (secret !== null) {
        k.privateKey = secret;
      } else if (k.privateKey) {
        migrated = true;
      } else {
        // Defensive: if the credential store lost the key, recover from the legacy sandbox file if one is left.
        try {
          const legacyPath = AppStore.filesDir + '/keys/' + k.name + '.pem';
          if (fs.accessSync(legacyPath)) {
            const pem = fs.readTextSync(legacyPath);
            if (pem && pem.indexOf('PRIVATE KEY') >= 0) {
              k.privateKey = pem;
              migrated = true;
            }
          }
        } catch (e) {
        }
      }
      if (k.privateKey) {
        try {
          fs.unlinkSync(AppStore.filesDir + '/keys/' + k.id + '.pem');
          fs.unlinkSync(AppStore.filesDir + '/keys/' + k.name + '.pem');
        } catch (e) {
        }
      }
    }
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      t.name = t.name ? t.name.trim() : '';
      t.status = 'off';
      t.probe = 'pending';
      t.web = null;
      t.ms = 0;
      t.hb = 0;
      t.uptime = 0;
      t.retryEnabled = t.retryEnabled !== false;
      t.retryIn = 0;
      t.retries = 0;
      t.reconnected = 0;
      t.lastUp = t.lastUp === true;
      t.rhost = t.rhost ? t.rhost.trim() : '';
    }
    if (migrated) {
      AppStore.save();
    }
  }

  // Coalesce bursts of mutations into one write. Callers keep calling save() as before.
  static save(): void {
    if (!AppStore.filesDir) {
      return;
    }
    AppStore.dirty = true;
    if (AppStore.saveTimer !== -1) {
      return;
    }
    AppStore.saveTimer = setTimeout(() => {
      AppStore.saveTimer = -1;
      AppStore.saveNow();
    }, 400);
  }

  static flushSave(): void {
    if (AppStore.saveTimer !== -1) {
      clearTimeout(AppStore.saveTimer);
      AppStore.saveTimer = -1;
    }
    if (AppStore.filesDir && AppStore.dirty) {
      AppStore.saveNow();
    }
  }

  static saveNow(): void {
    if (!AppStore.filesDir) {
      return;
    }
    const path = AppStore.filesDir + '/wormhole_state.json';
    const tmp = path + '.tmp';
    const bak = path + '.bak';
    const hosts: Host[] = [];
    for (let i = 0; i < AppStore.hosts.length; i++) {
      const h = AppStore.hosts[i];
      const hostStored = SecretStore.put(SecretStore.hostAlias(h.id), h.password);
      hosts.push({
        id: h.id, name: h.name, addr: h.addr, port: h.port, user: h.user, auth: h.auth,
        password: hostStored ? '' : h.password, keyId: h.keyId, up: h.up, hostKey: h.hostKey
      });
    }
    const keys: KeyInfo[] = [];
    for (let i = 0; i < AppStore.keys.length; i++) {
      const k = AppStore.keys[i];
      const keyStored = SecretStore.put(SecretStore.keyAlias(k.id), k.privateKey);
      keys.push({
        id: k.id, name: k.name, bits: k.bits, origin: k.origin, date: k.date,
        fingerprint: k.fingerprint, publicKey: k.publicKey, privateKey: keyStored ? '' : k.privateKey
      });
    }
    const state: PersistedState = {
      hosts: hosts,
      tunnels: AppStore.tunnels,
      keys: keys,
      settings: AppStore.settings,
      intranet: AppStore.intranet,
      webTabs: AppStore.webTabs,
      webActiveTab: AppStore.webActiveTab
    };
    try {
      const text = JSON.stringify(state);
      const file = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      try {
        fs.writeSync(file.fd, text);
        fs.fsyncSync(file.fd);
      } finally {
        fs.closeSync(file);
      }
      // Rotate the previous good file to .bak, then swap the freshly written temp file in.
      if (fs.accessSync(path)) {
        fs.renameSync(path, bak);
      }
      fs.renameSync(tmp, path);
      AppStore.dirty = false;
    } catch (e) {
      try {
        if (!fs.accessSync(path) && fs.accessSync(bak)) {
          fs.renameSync(bak, path);
        }
      } catch (e2) {
      }
    }
  }

  static normalizeSettings(): void {
    if (!AppStore.settings) {
      AppStore.settings = { themeMode: 'system', hbSeconds: 10, defaultLan: false, autoReconnect: true, idleMinutes: 0, intranetEnabled: false };
      return;
    }
    if (!AppStore.settings.themeMode) {
      AppStore.settings.themeMode = 'system';
    }
    if (HB_OPTIONS.indexOf(AppStore.settings.hbSeconds) < 0) {
      AppStore.settings.hbSeconds = HB_SECONDS;
    }
    if (AppStore.settings.defaultLan !== true) {
      AppStore.settings.defaultLan = false;
    }
    if (AppStore.settings.autoReconnect !== false) {
      AppStore.settings.autoReconnect = true;
    }
    if (AppStore.settings.intranetEnabled !== true) {
      AppStore.settings.intranetEnabled = false;
    }
    const idle = AppStore.settings.idleMinutes;
    if (typeof idle !== 'number' || !Number.isInteger(idle) || idle < 0) {
      AppStore.settings.idleMinutes = 0;
    } else if (idle > 1440) {
      AppStore.settings.idleMinutes = 1440;
    }
  }

  private static restoreIntranet(src: IntranetService[] | undefined): IntranetService[] {
    const out: IntranetService[] = [];
    if (!src) {
      return out;
    }
    for (let i = 0; i < src.length; i++) {
      const it = src[i];
      if (!it) {
        continue;
      }
      if (typeof it.id !== 'string' || it.id.length === 0) {
        continue;
      }
      if (typeof it.host !== 'string' || it.host.trim().length === 0) {
        continue;
      }
      const port = Number(it.port);
      if (!Number.isInteger(port) || port < 1 || port > 65535) {
        continue;
      }
      const scheme = it.scheme === 'https' ? 'https' : 'http';
      const title = typeof it.title === 'string' ? it.title : '';
      const name = typeof it.name === 'string' ? it.name : '';
      const sourceHostId = typeof it.sourceHostId === 'string' ? it.sourceHostId : '';
      const sourceTunnelId = typeof it.sourceTunnelId === 'string' ? it.sourceTunnelId : '';
      out.push({
        id: it.id, host: it.host.trim(), port: port, scheme: scheme, title: title,
        name: name, sourceHostId: sourceHostId, sourceTunnelId: sourceTunnelId
      });
    }
    return out;
  }

  static setHbSeconds(seconds: number): void {
    if (HB_OPTIONS.indexOf(seconds) < 0) {
      seconds = HB_SECONDS;
    }
    AppStore.settings.hbSeconds = seconds;
    AppStore.save();
    AppStore.bump();
  }

  static setDefaultLan(value: boolean): void {
    AppStore.settings.defaultLan = value;
    AppStore.save();
    AppStore.bump();
  }

  static setAutoReconnect(value: boolean): void {
    AppStore.settings.autoReconnect = value;
    AppStore.save();
    AppStore.bump();
  }

  static setIdleMinutes(minutes: number): void {
    let m = minutes;
    if (typeof m !== 'number' || !Number.isInteger(m) || m < 0) {
      m = 0;
    } else if (m > 1440) {
      m = 1440;
    }
    AppStore.settings.idleMinutes = m;
    AppStore.save();
    AppStore.bump();
  }

  static setIntranetEnabled(on: boolean): void {
    AppStore.settings.intranetEnabled = on === true;
    if (!AppStore.settings.intranetEnabled) {
      const next: string[] = [];
      for (let i = 0; i < AppStore.pickedHostIds.length; i++) {
        if (AppStore.pickedHostIds[i] !== INTRANET_HOST_ID) {
          next.push(AppStore.pickedHostIds[i]);
        }
      }
      AppStore.pickedHostIds = next;
    }
    AppStore.save();
    AppStore.bump();
  }

  static intranetEnabled(): boolean {
    return AppStore.settings.intranetEnabled === true;
  }

  static intranetForService(): IntranetService[] {
    return AppStore.intranetEnabled() ? AppStore.intranet : [];
  }

  static intranetById(id: string): IntranetService | null {
    for (let i = 0; i < AppStore.intranet.length; i++) {
      if (AppStore.intranet[i].id === id) {
        return AppStore.intranet[i];
      }
    }
    return null;
  }

  static findIntranet(host: string, port: number): IntranetService | null {
    const h = host.trim().toLowerCase();
    for (let i = 0; i < AppStore.intranet.length; i++) {
      const it = AppStore.intranet[i];
      if (it.host.toLowerCase() === h && it.port === port) {
        return it;
      }
    }
    return null;
  }

  // Unified display-name rules. Never falls back to writing page titles into name.
  static intranetDisplayName(s: IntranetService): string {
    const own = (s.name ?? '').trim();
    if (own.length > 0) {
      return own;
    }
    const sourceTunnelId = s.sourceTunnelId ?? '';
    if (sourceTunnelId.length > 0) {
      const t = AppStore.tunnel(sourceTunnelId);
      if (t !== null) {
        const tn = (t.name ?? '').trim();
        if (tn.length > 0) {
          return tn;
        }
      }
    }
    const title = (s.title ?? '').trim();
    if (title.length > 0) {
      return title;
    }
    return s.host + ':' + s.port;
  }

  // 某台主机来源的全部内网服务展示名（按 intranet 列表顺序、去重）。
  // 等价 macOS servicesByHost / Windows IntranetNamesForHostLocked / Android intranetNamesForHost。
  static intranetNamesForHost(hostId: string): string[] {
    const names: string[] = [];
    if (hostId.length === 0) {
      return names;
    }
    for (let i = 0; i < AppStore.intranet.length; i++) {
      const s = AppStore.intranet[i];
      if ((s.sourceHostId ?? '') !== hostId) {
        continue;
      }
      const n = AppStore.intranetDisplayName(s).trim();
      if (n.length > 0 && names.indexOf(n) < 0) {
        names.push(n);
      }
    }
    return names;
  }

  // Returns '' when neither a user name nor a probed web title exists; callers
  // then keep their existing default display (e.g. 127.0.0.1:<lp>).
  static tunnelDisplayName(t: Tunnel): string {
    const own = (t.name ?? '').trim();
    if (own.length > 0) {
      return own;
    }
    if (t.web !== null) {
      const wt = (t.web.title ?? '').trim();
      if (wt.length > 0) {
        return wt;
      }
    }
    return '';
  }

  static addIntranet(host: string, port: number, name: string = ''): Promise<IntranetAddResult> {
    const h = host.trim();
    const p = Number(port);
    if (h.length === 0) {
      return Promise.resolve(AppStore.intranetFail('请填写远程主机 IP'));
    }
    if (!isValidRemoteHost(h)) {
      return Promise.resolve(AppStore.intranetFail('请输入有效的 IP 或域名'));
    }
    if (!Number.isInteger(p) || p < 1 || p > 65535) {
      return Promise.resolve(AppStore.intranetFail('端口需为 1 到 65535 之间的整数'));
    }
    if (AppStore.findIntranet(h, p) !== null) {
      return Promise.resolve(AppStore.intranetFail('该内网地址已存在'));
    }
    return new Promise<IntranetAddResult>((resolve: (value: IntranetAddResult) => void) => {
      IntranetProbe.probe(h, p).then((outcome: ProbeOutcome) => {
        if (!outcome.ok) {
          resolve(AppStore.intranetFail(outcome.error));
          return;
        }
        if (AppStore.findIntranet(h, p) !== null) {
          resolve(AppStore.intranetFail('该内网地址已存在'));
          return;
        }
        const item: IntranetService = {
          id: newId('i'),
          host: h,
          port: p,
          scheme: outcome.scheme === 'https' ? 'https' : 'http',
          title: outcome.title,
          name: name.trim(),
          sourceHostId: '',
          sourceTunnelId: ''
        };
        AppStore.intranet.push(item);
        AppStore.save();
        AppStore.bump();
        resolve({ ok: true, error: '', id: item.id });
      }).catch((e: Object) => {
        resolve(AppStore.intranetFail('探测失败，请稍后重试'));
      });
    });
  }

  private static intranetFail(error: string): IntranetAddResult {
    return { ok: false, error: error, id: '' };
  }

  static openIntranetSync(): void {
    if (AppStore.intranetSyncRunning) {
      return;
    }
    AppStore.sheet = '';
    AppStore.intranetSyncBanner = '';
    AppStore.bump();
    AppStore.toast('正在扫描内网网段…');
    AppStore.syncIntranetWebServices();
  }

  static dismissIntranetSyncBanner(): void {
    if (AppStore.intranetSyncBanner.length > 0) {
      AppStore.intranetSyncBanner = '';
      AppStore.bump();
    }
  }

  private static normalizeFp(fp: string): string {
    let s = (fp ?? '').trim();
    if (s.toLowerCase().indexOf('sha256:') === 0) {
      s = s.substring(7);
    }
    while (s.length > 0 && s.charAt(s.length - 1) === '=') {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  private static ipValue(ip: string): number {
    const parts = ip.split('.');
    if (parts.length !== 4) {
      return 0;
    }
    let v = 0;
    for (let i = 0; i < 4; i++) {
      const n = Number(parts[i]);
      if (!Number.isInteger(n) || n < 0 || n > 255) {
        return 0;
      }
      v = v * 256 + n;
    }
    return v;
  }

  private static intranetSyncFail(message: string): void {
    AppStore.intranetSyncState = 'error';
    AppStore.intranetSyncError = message;
    AppStore.intranetSyncBanner = message;
    AppStore.bump();
  }

  // 内网「同步网页服务」：扫描本机 /24 网段，按主机密钥指纹匹配已保存主机，
  // 再按这些主机的隧道直连探测并 upsert 内网网页服务。绝不删除未扫到的条目。
  static async syncIntranetWebServices(): Promise<void> {
    if (AppStore.intranetSyncRunning) {
      return;
    }
    AppStore.intranetSyncRunning = true;
    AppStore.intranetSyncState = 'running';
    AppStore.intranetSyncError = '';
    AppStore.intranetSyncMatches = [];
    AppStore.intranetSyncAdded = 0;
    AppStore.intranetSyncUpdated = 0;
    AppStore.intranetSyncScanned = 0;
    AppStore.intranetSyncTotal = 0;
    AppStore.intranetSyncDiscovered = 0;
    AppStore.intranetSyncBanner = INTRANET_SYNC_MSG_SCANNING;
    AppStore.bump();
    try {
      const trusted: Host[] = [];
      for (let i = 0; i < AppStore.hosts.length; i++) {
        const h = AppStore.hosts[i];
        if ((h.hostKey ?? '').trim().length > 0) {
          trusted.push(h);
        }
      }
      if (trusted.length === 0) {
        AppStore.intranetSyncFail(INTRANET_SYNC_MSG_NO_TRUSTED_HOSTS);
        return;
      }
      // Always probe the standard SSH port too: saved hosts may be reached via
      // external port forwarding while their LAN sshd listens on 22.
      const ports: number[] = [22];
      for (let i = 0; i < trusted.length && ports.length < 16; i++) {
        const p = Number(trusted[i].port);
        if (Number.isInteger(p) && p >= 1 && p <= 65535 && ports.indexOf(p) < 0) {
          ports.push(p);
        }
      }
      const subnets = IntranetScan.localSubnets();
      if (subnets.length === 0) {
        AppStore.intranetSyncFail(INTRANET_SYNC_MSG_NO_SUBNETS);
        return;
      }
      const found = await IntranetScan.probeAll(subnets, ports, (done: number, total: number) => {
        AppStore.intranetSyncScanned = done;
        AppStore.intranetSyncTotal = total;
        AppStore.bump();
      });
      const uniq: DiscoveredHostKey[] = [];
      for (let i = 0; i < found.length; i++) {
        const item = found[i];
        let hit = -1;
        for (let j = 0; j < uniq.length; j++) {
          if (AppStore.normalizeFp(uniq[j].fp) === AppStore.normalizeFp(item.fp)) {
            hit = j;
            break;
          }
        }
        if (hit < 0) {
          uniq.push({ ip: item.ip, fp: item.fp });
        } else if (AppStore.ipValue(item.ip) < AppStore.ipValue(uniq[hit].ip)) {
          uniq[hit].ip = item.ip;
        }
      }
      const matches: IntranetSyncMatch[] = [];
      for (let i = 0; i < trusted.length; i++) {
        const h = trusted[i];
        const key = AppStore.normalizeFp(h.hostKey ?? '');
        if (key.length === 0) {
          continue;
        }
        let best = '';
        for (let j = 0; j < uniq.length; j++) {
          if (AppStore.normalizeFp(uniq[j].fp) === key) {
            if (best.length === 0 || AppStore.ipValue(uniq[j].ip) < AppStore.ipValue(best)) {
              best = uniq[j].ip;
            }
          }
        }
        if (best.length > 0) {
          matches.push({ hostId: h.id, hostName: h.name, ip: best, services: [] });
        }
      }
      if (matches.length === 0) {
        AppStore.intranetSyncMatches = [];
        AppStore.intranetSyncDiscovered = 0;
        AppStore.intranetSyncBanner = intranetSyncBannerText(0, 0, 0, 0);
        AppStore.intranetSyncState = 'done';
        AppStore.bump();
        return;
      }
      let added = 0;
      let updated = 0;
      let discovered = 0;
      const dedupe: string[] = [];
      for (let mi = 0; mi < matches.length; mi++) {
        const match = matches[mi];
        const h = AppStore.host(match.hostId);
        if (h === null) {
          continue;
        }
        const hAddr = (h.addr ?? '').toLowerCase();
        for (let ti = 0; ti < AppStore.tunnels.length; ti++) {
          const t = AppStore.tunnels[ti];
          if (t.hostId !== h.id) {
            continue;
          }
          const rhost = (t.rhost ?? '').trim();
          const rl = rhost.toLowerCase();
          let targetHost = rhost;
          if (rhost.length === 0 || rl === '127.0.0.1' || rl === 'localhost' || rl === hAddr) {
            targetHost = match.ip;
          }
          const targetPort = t.rp;
          const dedupeKey = targetHost.toLowerCase() + ':' + targetPort;
          if (dedupe.indexOf(dedupeKey) >= 0) {
            continue;
          }
          dedupe.push(dedupeKey);
          const outcome = await IntranetProbe.probe(targetHost, targetPort);
          if (!outcome.ok) {
            continue;
          }
          discovered++;
          const probeTitle = (outcome.title ?? '').trim();
          const webTitle = t.web !== null ? (t.web.title ?? '').trim() : '';
          const titleToUse = probeTitle.length > 0 ? probeTitle : webTitle;
          const scheme = outcome.scheme === 'https' ? 'https' : 'http';
          let existing: IntranetService | null = null;
          for (let ii = 0; ii < AppStore.intranet.length; ii++) {
            if (AppStore.intranet[ii].sourceTunnelId === t.id) {
              existing = AppStore.intranet[ii];
              break;
            }
          }
          if (existing !== null) {
            let changed = false;
            if (existing.host !== targetHost) {
              existing.host = targetHost;
              changed = true;
            }
            if (existing.port !== targetPort) {
              existing.port = targetPort;
              changed = true;
            }
            if (existing.scheme !== scheme) {
              existing.scheme = scheme;
              changed = true;
            }
            if (existing.title !== titleToUse) {
              existing.title = titleToUse;
              changed = true;
            }
            if ((existing.sourceHostId ?? '') !== h.id) {
              existing.sourceHostId = h.id;
              changed = true;
            }
            if (changed) {
              updated++;
              match.services.push(AppStore.intranetDisplayName(existing));
            }
            continue;
          }
          let adopt: IntranetService | null = null;
          for (let ii = 0; ii < AppStore.intranet.length; ii++) {
            const it = AppStore.intranet[ii];
            if (it.host.toLowerCase() === targetHost.toLowerCase() && it.port === targetPort) {
              adopt = it;
              break;
            }
          }
          if (adopt !== null) {
            let changed = false;
            if ((adopt.sourceHostId ?? '') !== h.id) {
              adopt.sourceHostId = h.id;
              changed = true;
            }
            if ((adopt.sourceTunnelId ?? '') !== t.id) {
              adopt.sourceTunnelId = t.id;
              changed = true;
            }
            if (adopt.scheme !== scheme) {
              adopt.scheme = scheme;
              changed = true;
            }
            if (adopt.title !== titleToUse) {
              adopt.title = titleToUse;
              changed = true;
            }
            if (changed) {
              updated++;
              match.services.push(AppStore.intranetDisplayName(adopt));
            }
          } else {
            const item: IntranetService = {
              id: newId('i'),
              host: targetHost,
              port: targetPort,
              scheme: scheme,
              title: titleToUse,
              name: '',
              sourceHostId: h.id,
              sourceTunnelId: t.id
            };
            AppStore.intranet.push(item);
            added++;
            match.services.push(AppStore.intranetDisplayName(item));
          }
        }
      }
      // 结果面板列出该主机来源的全部内网服务（含未变化的），与 macOS / Windows / Android 一致。
      for (let mi = 0; mi < matches.length; mi++) {
        matches[mi].services = AppStore.intranetNamesForHost(matches[mi].hostId);
      }
      AppStore.intranetSyncMatches = matches;
      AppStore.intranetSyncAdded = added;
      AppStore.intranetSyncUpdated = updated;
      AppStore.intranetSyncDiscovered = discovered;
      AppStore.intranetSyncBanner = intranetSyncBannerText(matches.length, added, updated, discovered);
      AppStore.intranetSyncState = 'done';
      if (added > 0 || updated > 0) {
        AppStore.save();
      }
      AppStore.bump();
    } catch (e) {
      AppStore.intranetSyncFail(INTRANET_SYNC_MSG_FAILED);
    } finally {
      AppStore.intranetSyncRunning = false;
    }
  }

  static deleteIntranet(id: string): void {
    const next: IntranetService[] = [];
    for (let i = 0; i < AppStore.intranet.length; i++) {
      if (AppStore.intranet[i].id !== id) {
        next.push(AppStore.intranet[i]);
      }
    }
    AppStore.intranet = next;
    AppStore.dropWebTab(INTRANET_TAB_PREFIX + id);
    if (AppStore.currentIntranetId === id) {
      AppStore.currentIntranetId = '';
    }
    AppStore.save();
    AppStore.bump();
  }

  static totalTunnelCount(): number {
    return AppStore.tunnels.length + (AppStore.intranetEnabled() ? AppStore.intranet.length : 0);
  }

  static webServiceCount(): number {
    return AppStore.connectedWebTunnels().length + AppStore.intranetForService().length;
  }

  static isIntranetTab(id: string): boolean {
    return id.indexOf(INTRANET_TAB_PREFIX) === 0;
  }

  static intranetIdOfTab(tabId: string): string {
    if (!AppStore.isIntranetTab(tabId)) {
      return '';
    }
    return tabId.substring(INTRANET_TAB_PREFIX.length);
  }

  static intranetTabId(id: string): string {
    return INTRANET_TAB_PREFIX + id;
  }

  static openIntranet(id: string): void {
    AppStore.openWebTab(INTRANET_TAB_PREFIX + id);
  }

  static applyIntranetFilter(): void {
    AppStore.pickedHostIds = [INTRANET_HOST_ID];
    AppStore.pickedTunnelIds = [];
    AppStore.bump();
  }

  static validPickedHosts(): string[] {
    const out: string[] = [];
    for (let i = 0; i < AppStore.pickedHostIds.length; i++) {
      const id = AppStore.pickedHostIds[i];
      if (id === INTRANET_HOST_ID) {
        if (AppStore.intranetEnabled()) {
          out.push(id);
        }
      } else if (AppStore.host(id) !== null) {
        out.push(id);
      }
    }
    return out;
  }

  static validPickedTunnels(): string[] {
    const out: string[] = [];
    for (let i = 0; i < AppStore.pickedTunnelIds.length; i++) {
      const id = AppStore.pickedTunnelIds[i];
      if (AppStore.tunnel(id) !== null) {
        out.push(id);
      }
    }
    return out;
  }

  static isHostPicked(id: string): boolean {
    if (id === INTRANET_HOST_ID && !AppStore.intranetEnabled()) {
      return false;
    }
    if (id !== INTRANET_HOST_ID && AppStore.host(id) === null) {
      return false;
    }
    return AppStore.pickedHostIds.indexOf(id) >= 0;
  }

  static togglePickedHost(id: string): void {
    if (!AppStore.isHostPicked(id) && id !== INTRANET_HOST_ID && AppStore.host(id) === null) {
      return;
    }
    if (id === INTRANET_HOST_ID && !AppStore.intranetEnabled()) {
      return;
    }
    let existed = false;
    const next: string[] = [];
    for (let i = 0; i < AppStore.pickedHostIds.length; i++) {
      const cur = AppStore.pickedHostIds[i];
      if (cur === id) {
        existed = true;
      } else {
        next.push(cur);
      }
    }
    if (!existed) {
      next.push(id);
    }
    AppStore.pickedHostIds = next;
    AppStore.bump();
  }

  static isTunnelPicked(id: string): boolean {
    return AppStore.pickedTunnelIds.indexOf(id) >= 0;
  }

  static togglePickedTunnel(id: string): void {
    if (AppStore.tunnel(id) === null) {
      return;
    }
    let existed = false;
    const next: string[] = [];
    for (let i = 0; i < AppStore.pickedTunnelIds.length; i++) {
      const cur = AppStore.pickedTunnelIds[i];
      if (cur === id) {
        existed = true;
      } else {
        next.push(cur);
      }
    }
    if (!existed) {
      next.push(id);
    }
    AppStore.pickedTunnelIds = next;
    AppStore.bump();
  }

  static clearPicked(): void {
    if (AppStore.pickedHostIds.length === 0 && AppStore.pickedTunnelIds.length === 0) {
      return;
    }
    AppStore.pickedHostIds = [];
    AppStore.pickedTunnelIds = [];
    AppStore.bump();
  }

  static prunePicked(): void {
    AppStore.pickedHostIds = AppStore.validPickedHosts();
    AppStore.pickedTunnelIds = AppStore.validPickedTunnels();
  }

  static hostOrPending(id: string): Host | null {
    const host = AppStore.host(id);
    if (host !== null) {
      return host;
    }
    const pending = AppStore.pendingHost;
    if (pending !== null && pending.id === id) {
      return pending;
    }
    return null;
  }

  static commitPendingHost(): Host | null {
    const pending = AppStore.pendingHost;
    if (pending === null) {
      return null;
    }
    AppStore.pendingHost = null;
    if (AppStore.host(pending.id) === null) {
      AppStore.hosts.push(pending);
      AppStore.save();
      AppStore.bump();
    }
    return pending;
  }

  static host(id: string): Host | null {
    for (let i = 0; i < AppStore.hosts.length; i++) {
      if (AppStore.hosts[i].id === id) {
        return AppStore.hosts[i];
      }
    }
    return null;
  }

  static tunnel(id: string): Tunnel | null {
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].id === id) {
        return AppStore.tunnels[i];
      }
    }
    return null;
  }

  static key(id: string): KeyInfo | null {
    for (let i = 0; i < AppStore.keys.length; i++) {
      if (AppStore.keys[i].id === id) {
        return AppStore.keys[i];
      }
    }
    return null;
  }

  static hostName(id: string): string {
    const h = AppStore.host(id);
    return h ? h.name : '—';
  }

  static hostTunnelCount(hostId: string): number {
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].hostId === hostId) {
        n++;
      }
    }
    return n;
  }

  static tunnelsForHost(hostId: string): Tunnel[] {
    const out: Tunnel[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].hostId === hostId) {
        out.push(AppStore.tunnels[i]);
      }
    }
    return out;
  }

  static addHost(name: string, addr: string, port: number, user: string, auth: string,
    password: string, keyId: string): Host {
    const host: Host = {
      id: newId('h'),
      name: name,
      addr: addr,
      port: port,
      user: user,
      auth: auth,
      password: password,
      keyId: keyId,
      up: false
    };
    AppStore.hosts.push(host);
    AppStore.save();
    AppStore.bump();
    return host;
  }

  static updateHost(host: Host): void {
    AppStore.save();
    AppStore.bump();
  }

  static addTunnel(hostId: string, rp: number, lp: number, lan: boolean, rhost: string, name: string = ''): Tunnel {
    const t: Tunnel = {
      id: newId('t'),
      hostId: hostId,
      name: name.trim(),
      rp: rp,
      lp: lp,
      rhost: rhost,
      lan: lan,
      status: 'off',
      probe: 'pending',
      web: null,
      ms: 0,
      hb: 0,
      uptime: 0,
      retryEnabled: AppStore.settings.autoReconnect !== false,
      retryIn: 0,
      retries: 0,
      reconnected: 0,
      lastUp: false
    };
    AppStore.tunnels.unshift(t);
    AppStore.save();
    AppStore.bump();
    return t;
  }
  static renameTunnel(id: string, name: string): void {
    const t = AppStore.tunnel(id);
    if (t === null) {
      return;
    }
    t.name = name.trim();
    AppStore.save();
    AppStore.bump();
  }
  static removeTunnel(id: string): void {
    const next: Tunnel[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].id !== id) {
        next.push(AppStore.tunnels[i]);
      }
    }
    AppStore.tunnels = next;
    AppStore.dropWebTab(id);
    const pk: string[] = [];
    for (let i = 0; i < AppStore.pickedTunnelIds.length; i++) {
      if (AppStore.pickedTunnelIds[i] !== id) {
        pk.push(AppStore.pickedTunnelIds[i]);
      }
    }
    AppStore.pickedTunnelIds = pk;
    AppStore.save();
    AppStore.bump();
  }
  static removeHost(id: string): void {
    const hosts: Host[] = [];
    for (let i = 0; i < AppStore.hosts.length; i++) {
      if (AppStore.hosts[i].id !== id) {
        hosts.push(AppStore.hosts[i]);
      }
    }
    AppStore.hosts = hosts;
    const tunnels: Tunnel[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].hostId !== id) {
        tunnels.push(AppStore.tunnels[i]);
      }
    }
    AppStore.tunnels = tunnels;
    SecretStore.remove(SecretStore.hostAlias(id));
    if (AppStore.currentHostId === id) {
      AppStore.currentHostId = '';
    }
    if (AppStore.currentTunnelId.length > 0 && AppStore.tunnel(AppStore.currentTunnelId) === null &&
      !AppStore.isIntranetTab(AppStore.currentTunnelId)) {
      AppStore.currentTunnelId = '';
    }
    if (AppStore.currentWebTunnelId.length > 0 && AppStore.tunnel(AppStore.currentWebTunnelId) === null &&
      !AppStore.isIntranetTab(AppStore.currentWebTunnelId)) {
      AppStore.currentWebTunnelId = '';
    }
    AppStore.prunePicked();
    AppStore.pruneWebTabs();
    AppStore.save();
    AppStore.bump();
  }
  static lastUpTunnels(): Tunnel[] {
    const out: Tunnel[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.lastUp === true && t.status !== 'up') {
        out.push(t);
      }
    }
    return out;
  }
  static dismissRestore(): void {
    if (!AppStore.restoreDismissed) {
      AppStore.restoreDismissed = true;
      AppStore.bump();
    }
  }
  static clearCredentials(): void {
    for (let i = 0; i < AppStore.hosts.length; i++) {
      const h = AppStore.hosts[i];
      SecretStore.remove(SecretStore.hostAlias(h.id));
      h.password = '';
    }
    for (let i = 0; i < AppStore.keys.length; i++) {
      const k = AppStore.keys[i];
      SecretStore.remove(SecretStore.keyAlias(k.id));
      k.privateKey = '';
    }
    AppStore.save();
    AppStore.bump();
  }
  static openDrawer(): void {
    AppStore.drawerOpen = true;
    AppStore.bump();
  }
  static closeDrawer(): void {
    if (AppStore.drawerOpen) {
      AppStore.drawerOpen = false;
      AppStore.bump();
    }
  }
  static openSheet(name: string): void {
    AppStore.sheet = name;
    AppStore.bump();
  }
  static closeSheet(): void {
    if (AppStore.sheet !== '') {
      AppStore.sheet = '';
      AppStore.bump();
    }
  }
  static selectHost(id: string): void {
    AppStore.currentHostId = id;
    AppStore.bump();
  }
  static selectTunnel(id: string): void {
    AppStore.currentTunnelId = id;
    AppStore.currentWebTunnelId = id;
    AppStore.bump();
  }
  static connectedWebTunnels(): Tunnel[] {
    const out: Tunnel[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up' && t.web !== null) {
        out.push(t);
      }
    }
    return out;
  }
  static webTabOpen(id: string): boolean {
    return AppStore.webTabs.indexOf(id) >= 0;
  }
  static webTabTitle(id: string): string {
    if (AppStore.isIntranetTab(id)) {
      const sid = AppStore.intranetIdOfTab(id);
      const it = AppStore.intranetById(sid);
      if (it === null) {
        return '内网网页';
      }
      return AppStore.intranetDisplayName(it);
    }
    const t = AppStore.tunnel(id);
    if (t === null) {
      return '网页服务';
    }
    const display = AppStore.tunnelDisplayName(t);
    if (display.length > 0) {
      return display;
    }
    const live = WebTabs.title(id);
    if (live.length > 0) {
      return live;
    }
    return '127.0.0.1:' + t.lp;
  }
  static showFab(): boolean {
    if (AppStore.wide || AppStore.screen !== 'main' || AppStore.webOpen || AppStore.drawerOpen || AppStore.sheet !== '') {
      return false;
    }
    if (AppStore.hostKeyPrompt !== null) {
      return false;
    }
    return AppStore.webServiceCount() > 0;
  }
  static openHostKeyPrompt(prompt: HostKeyPrompt): void {
    const cur = AppStore.hostKeyPrompt;
    if (cur !== null && cur.hostId === prompt.hostId && cur.fingerprint === prompt.fingerprint) {
      return;
    }
    AppStore.hostKeyPrompt = prompt;
    AppStore.bump();
  }
  static closeHostKeyPrompt(): void {
    if (AppStore.hostKeyPrompt !== null) {
      AppStore.hostKeyPrompt = null;
      AppStore.bump();
    }
  }
  static trustHostKey(hostId: string, fingerprint: string): void {
    const host = AppStore.host(hostId);
    if (host) {
      host.hostKey = fingerprint;
    }
    AppStore.hostKeyPrompt = null;
    AppStore.save();
    AppStore.bump();
  }
  static openWebTab(id: string): void {
    if (AppStore.isIntranetTab(id)) {
      const sid = AppStore.intranetIdOfTab(id);
      if (AppStore.intranetById(sid) === null) {
        return;
      }
    } else if (AppStore.tunnel(id) === null) {
      return;
    }
    if (AppStore.webTabs.indexOf(id) < 0) {
      AppStore.webTabs.push(id);
    }
    AppStore.webActiveTab = id;
    AppStore.currentTunnelId = id;
    AppStore.currentWebTunnelId = id;
    AppStore.webOpen = true;
    AppStore.webMounted = true;
    AppStore.drawerOpen = false;
    AppStore.sheet = '';
    AppStore.save();
    AppStore.bump();
  }
  static openWebWorkspace(): void {
    if (AppStore.webTabs.length === 0) {
      AppStore.openSheet('webservices');
      return;
    }
    if (AppStore.webTabs.indexOf(AppStore.webActiveTab) < 0) {
      AppStore.webActiveTab = AppStore.webTabs[AppStore.webTabs.length - 1];
    }
    AppStore.currentTunnelId = AppStore.webActiveTab;
    AppStore.currentWebTunnelId = AppStore.webActiveTab;
    AppStore.webOpen = true;
    AppStore.webMounted = true;
    AppStore.drawerOpen = false;
    AppStore.bump();
  }
  static requestWebNav(dir: string): void {
    AppStore.webNavReq = dir;
    AppStore.bump();
  }
  static closeWebWorkspace(): void {
    if (AppStore.webOpen) {
      AppStore.webOpen = false;
      AppStore.bump();
    }
  }
  static setWebActive(id: string): void {
    if (AppStore.webTabs.indexOf(id) < 0 || AppStore.webActiveTab === id) {
      return;
    }
    AppStore.webActiveTab = id;
    AppStore.currentTunnelId = id;
    AppStore.currentWebTunnelId = id;
    AppStore.bump();
  }
  static closeWebTab(id: string): void {
    const idx = AppStore.webTabs.indexOf(id);
    if (idx < 0) {
      return;
    }
    AppStore.webTabs.splice(idx, 1);
    WebTabs.clear(id);
    if (AppStore.webActiveTab === id) {
      if (AppStore.webTabs.length > 0) {
        const next = idx < AppStore.webTabs.length ? idx : AppStore.webTabs.length - 1;
        AppStore.webActiveTab = AppStore.webTabs[next];
      } else {
        AppStore.webActiveTab = '';
      }
    }
    if (AppStore.webTabs.length === 0) {
      AppStore.webOpen = false;
      AppStore.webMounted = false;
    }
    AppStore.currentTunnelId = AppStore.webActiveTab;
    AppStore.currentWebTunnelId = AppStore.webActiveTab;
    AppStore.save();
    AppStore.bump();
  }
  static dropWebTab(id: string): void {
    const idx = AppStore.webTabs.indexOf(id);
    if (idx < 0) {
      return;
    }
    AppStore.webTabs.splice(idx, 1);
    WebTabs.clear(id);
    if (AppStore.webActiveTab === id) {
      AppStore.webActiveTab = AppStore.webTabs.length > 0 ? AppStore.webTabs[AppStore.webTabs.length - 1] : '';
    }
    if (AppStore.webTabs.length === 0) {
      AppStore.webOpen = false;
      AppStore.webMounted = false;
    }
    if (AppStore.currentTunnelId === id) {
      AppStore.currentTunnelId = AppStore.webActiveTab;
    }
    if (AppStore.currentWebTunnelId === id) {
      AppStore.currentWebTunnelId = AppStore.webActiveTab;
    }
  }
  static pruneWebTabs(): void {
    const keep: string[] = [];
    for (let i = 0; i < AppStore.webTabs.length; i++) {
      const id = AppStore.webTabs[i];
      if (AppStore.isIntranetTab(id)) {
        if (AppStore.intranetById(AppStore.intranetIdOfTab(id)) !== null) {
          keep.push(id);
        }
      } else {
        const t = AppStore.tunnel(id);
        if (t !== null && t.status === 'up') {
          keep.push(id);
        }
      }
    }
    AppStore.webTabs = keep;
    if (AppStore.webTabs.indexOf(AppStore.webActiveTab) < 0) {
      AppStore.webActiveTab = keep.length > 0 ? keep[keep.length - 1] : '';
    }
    if (keep.length === 0) {
      AppStore.webOpen = false;
      AppStore.webMounted = false;
    }
    WebTabs.prune(keep);
  }
  static selectKey(id: string): void {
    AppStore.currentKeyId = id;
    AppStore.bump();
  }
  static go(name: string): void {
    if (AppStore.drawerOpen) {
      AppStore.drawerOpen = false;
    }
    if (AppStore.navStack !== null) {
      AppStore.navStack.pushPath({ name: name });
    }
    AppStore.syncScreen();
    AppStore.bump();
  }
  static openAddHost(): void {
    AppStore.editingHostId = '';
    AppStore.pendingHost = null;
    AppStore.resetHome();
    AppStore.go('addHost');
  }
  static back(): void {
    if (AppStore.navStack !== null) {
      AppStore.navStack.pop();
    }
    AppStore.syncScreen();
    AppStore.bump();
  }
  static resetHome(): void {
    if (AppStore.navStack !== null) {
      AppStore.navStack.clear();
    }
    AppStore.screen = 'main';
    AppStore.bump();
  }
}

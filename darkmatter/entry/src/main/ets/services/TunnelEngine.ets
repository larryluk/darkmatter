import ssh from 'libssh_core.so';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Host, Tunnel, WebInfo, HostKeyPrompt, TunnelEvent, HB_SECONDS, backoffFor, defaultScheme, effectiveRemoteHost, isWebPort } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { SshNative, ProbeInfo, SshHandle, ForwardHandle } from './SshNative';
import { KeepAlive } from './KeepAlive';
import { Net } from './Net';

const DOMAIN = 0x0000;
const PROBE_FAILS_TO_DOWN: number = 3;
const HOLD_WINDOW_MS: number = 90000;

interface ForwardEvent {
  event: string;
  reason: string;
}

class ProbeTask {
  tunnelId: string = '';
  http: boolean = false;
}

export interface HostTraffic {
  sent: number;
  read: number;
  available: boolean;
}

const MAX_EVENTS: number = 50;

function eventTimeText(): string {
  const d = new Date();
  const hh = d.getHours().toString().padStart(2, '0');
  const mm = d.getMinutes().toString().padStart(2, '0');
  const ss = d.getSeconds().toString().padStart(2, '0');
  return hh + ':' + mm + ':' + ss;
}

function engineErrorText(err: Object): string {
  const e = err as Error;
  if (e && e.message) {
    return e.message;
  }
  return String(err);
}

function parseHostKeyError(msg: string): HostKeyPrompt | null {
  if (msg.indexOf(SshNative.HOSTKEY_UNKNOWN) === 0) {
    const p: HostKeyPrompt = {
      hostId: '',
      hostName: '',
      fingerprint: msg.substring(SshNative.HOSTKEY_UNKNOWN.length),
      oldFingerprint: '',
      mismatch: false,
      retryTunnelId: ''
    };
    return p;
  }
  if (msg.indexOf(SshNative.HOSTKEY_MISMATCH) === 0) {
    const rest = msg.substring(SshNative.HOSTKEY_MISMATCH.length);
    const sep = rest.indexOf('|');
    const p: HostKeyPrompt = {
      hostId: '',
      hostName: '',
      fingerprint: sep >= 0 ? rest.substring(sep + 1) : rest,
      oldFingerprint: sep >= 0 ? rest.substring(0, sep) : '',
      mismatch: true,
      retryTunnelId: ''
    };
    return p;
  }
  return null;
}

export class TunnelEngine {

  private static control: Map<string, SshHandle> = new Map<string, SshHandle>();
  private static forwards: Map<string, ForwardHandle> = new Map<string, ForwardHandle>();
  private static busy: Set<string> = new Set<string>();
  private static probing: Set<string> = new Set<string>();
  private static connecting: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  // Per-host probe queue: one probe in flight per host, the rest wait instead of being dropped.
  private static probeQueues: Map<string, ProbeTask[]> = new Map<string, ProbeTask[]>();
  private static probeQueuedIds: Set<string> = new Set<string>();
  private static probeRunningHosts: Set<string> = new Set<string>();
  private static ticker: number = -1;
  private static shuttingDown: boolean = false;
  private static gens: Map<string, number> = new Map<string, number>();
  private static probeMisses: Map<string, number> = new Map<string, number>();
  private static waitStart: Map<string, number> = new Map<string, number>();
  // Per-host control session start timestamp (ms) and last activity timestamp (ms).
  private static controlStart: Map<string, number> = new Map<string, number>();
  private static lastActive: Map<string, number> = new Map<string, number>();
  // Per-tunnel in-memory event timeline (ring buffer, newest last).
  private static events: Map<string, TunnelEvent[]> = new Map<string, TunnelEvent[]>();
  private static lastProbeConclusion: Map<string, string> = new Map<string, string>();

  private static logEvent(tunnelId: string, text: string): void {
    let list = TunnelEngine.events.get(tunnelId);
    if (list === undefined) {
      list = [];
      TunnelEngine.events.set(tunnelId, list);
    }
    const ev: TunnelEvent = { time: eventTimeText(), text: text };
    list.push(ev);
    while (list.length > MAX_EVENTS) {
      list.splice(0, 1);
    }
  }

  /** Newest-first copy of a tunnel's event timeline (max 50 entries). */
  static eventsFor(tunnelId: string): TunnelEvent[] {
    const list = TunnelEngine.events.get(tunnelId);
    const out: TunnelEvent[] = [];
    if (list === undefined) {
      return out;
    }
    for (let i = list.length - 1; i >= 0; i--) {
      out.push(list[i]);
    }
    return out;
  }

  private static logProbeConclusion(id: string, key: string, text: string): void {
    if (TunnelEngine.lastProbeConclusion.get(id) === key) {
      return;
    }
    TunnelEngine.lastProbeConclusion.set(id, key);
    TunnelEngine.logEvent(id, text);
  }

  static hasControl(hostId: string): boolean {
    const h = TunnelEngine.control.get(hostId);
    if (h === undefined) {
      return false;
    }
    try {
      return SshNative.isAlive(h);
    } catch (e) {
      return false;
    }
  }

  static liveControlHosts(): string[] {
    const ids: string[] = [];
    TunnelEngine.control.forEach((handle: SshHandle, id: string) => {
      if (TunnelEngine.hasControl(id)) {
        ids.push(id);
      }
    });
    return ids;
  }

  static controlStartedAt(hostId: string): number {
    const t = TunnelEngine.controlStart.get(hostId);
    return t === undefined ? 0 : t;
  }

  static runningCount(hostId: string): number {
    let n = 0;
    const list = AppStore.tunnelsForHost(hostId);
    for (let i = 0; i < list.length; i++) {
      if (list[i].status === 'up') {
        n++;
      }
    }
    return n;
  }

  static hostTraffic(hostId: string): HostTraffic {
    let sent = 0;
    let read = 0;
    let any = false;
    const list = AppStore.tunnelsForHost(hostId);
    for (let i = 0; i < list.length; i++) {
      const fwd = TunnelEngine.forwards.get(list[i].id);
      if (fwd === undefined) {
        continue;
      }
      const st = SshNative.forwardStats(fwd);
      if (st !== null) {
        sent += st.sent;
        read += st.read;
        any = true;
      }
    }
    if (!any) {
      if (TunnelEngine.hasControl(hostId)) {
        return { sent: 0, read: 0, available: true };
      }
      return { sent: 0, read: 0, available: false };
    }
    return { sent: sent, read: read, available: true };
  }

  private static genOf(id: string): number {
    const g = TunnelEngine.gens.get(id);
    return g === undefined ? 0 : g;
  }

  private static cancelAttempt(id: string): void {
    TunnelEngine.gens.set(id, TunnelEngine.genOf(id) + 1);
  }

  static async connectHost(hostId: string): Promise<void> {
    const host = AppStore.hostOrPending(hostId);
    if (!host) {
      throw new Error('主机不存在');
    }
    TunnelEngine.dropControl(hostId);
    const handle = await SshNative.connectHost(host, AppStore.keys);
    TunnelEngine.control.set(host.id, handle);
    TunnelEngine.controlStart.set(host.id, Date.now());
    TunnelEngine.lastActive.set(host.id, Date.now());
    AppStore.commitPendingHost();
    host.up = true;
    AppStore.save();
    AppStore.bump();
  }

  private static dropControl(hostId: string): void {
    const old = TunnelEngine.control.get(hostId);
    if (old !== undefined) {
      TunnelEngine.control.delete(hostId);
      TunnelEngine.controlStart.delete(hostId);
      TunnelEngine.lastActive.delete(hostId);
      try {
        ssh.disconnect(old);
      } catch (e) {
      }
    }
    const host = AppStore.host(hostId);
    if (host) {
      host.up = false;
    }
    const list = AppStore.tunnelsForHost(hostId);
    for (let i = 0; i < list.length; i++) {
      if (list[i].status === 'up') {
        TunnelEngine.markDown(list[i]);
      }
    }
  }

  private static async ensureControl(host: Host): Promise<void> {
    const existing = TunnelEngine.control.get(host.id);
    if (existing !== undefined) {
      if (SshNative.isAlive(existing)) {
        return;
      }
      TunnelEngine.dropControl(host.id);
    }
    const pending = TunnelEngine.connecting.get(host.id);
    if (pending !== undefined) {
      await pending;
      const after = TunnelEngine.control.get(host.id);
      if (after !== undefined && SshNative.isAlive(after)) {
        return;
      }
    }
    const conn = TunnelEngine.connectControl(host);
    TunnelEngine.connecting.set(host.id, conn);
    try {
      await conn;
    } finally {
      if (TunnelEngine.connecting.get(host.id) === conn) {
        TunnelEngine.connecting.delete(host.id);
      }
    }
  }

  private static async connectControl(host: Host): Promise<void> {
    const handle = await SshNative.connectHost(host, AppStore.keys);
    TunnelEngine.control.set(host.id, handle);
    TunnelEngine.controlStart.set(host.id, Date.now());
    TunnelEngine.lastActive.set(host.id, Date.now());
    host.up = true;
    AppStore.bump();
  }

  private static cleanupForward(id: string): void {
    const handle = TunnelEngine.forwards.get(id);
    if (handle !== undefined) {
      TunnelEngine.forwards.delete(id);
      try {
        ssh.stopForward(handle);
      } catch (e) {
      }
    }
  }

  private static async openForward(t: Tunnel): Promise<void> {
    const host = AppStore.host(t.hostId);
    if (!host) {
      throw new Error('主机不存在');
    }
    await TunnelEngine.ensureControl(host);
    if (TunnelEngine.shuttingDown) {
      throw new Error('应用正在关闭');
    }
    const shared = TunnelEngine.control.get(host.id);
    if (shared === undefined || !SshNative.isAlive(shared)) {
      throw new Error('SSH 连接不可用');
    }

    const existing = TunnelEngine.forwards.get(t.id);
    if (existing !== undefined) {
      if (SshNative.isForwardAlive(existing)) {
        return;
      }
      if (SshNative.isForwardPaused(existing)) {
        if (SshNative.attachForward(existing, shared)) {
          return;
        }
      }
      TunnelEngine.cleanupForward(t.id);
    }

    const handle: ForwardHandle = ssh.createForward() as ForwardHandle;
    TunnelEngine.forwards.set(t.id, handle);
    ssh.setForwardListener(handle, (ev: string) => {
      TunnelEngine.onForwardEvent(t.id, handle, ev);
    });
    try {
      const actual = await SshNative.startForward(handle, shared, effectiveRemoteHost(t.rhost), t.rp, t.lp, t.lan);
      if (actual > 0) {
        t.lp = actual;
      }
    } catch (err) {
      TunnelEngine.forwards.delete(t.id);
      try {
        ssh.stopForward(handle);
      } catch (e2) {
      }
      throw new Error(SshNative.friendlyError(err));
    }
  }

  private static onForwardEvent(id: string, handle: ForwardHandle, eventJson: string): void {
    try {
      const ev = JSON.parse(eventJson) as ForwardEvent;
      if (ev.event !== 'sessionLost' && ev.event !== 'disconnected') {
        return;
      }
      if (TunnelEngine.forwards.get(id) !== handle) {
        // Event from a forward that has already been replaced; ignore it.
        return;
      }
      const t = AppStore.tunnel(id);
      if (!t || t.status !== 'up') {
        return;
      }
      hilog.info(DOMAIN, 'wormhole', 'forward session lost: id=%{public}s reason=%{public}s',
        id, ev.reason);
      TunnelEngine.markDown(t, ev.reason);
      if (!t.retryEnabled) {
        TunnelEngine.cleanupForward(id);
      }
    } catch (e) {
    }
  }

  private static markDown(t: Tunnel, reason: string = ''): void {
    if (t.status === 'up') {
      const why = reason && reason.length > 0 ? '：' + reason : '';
      TunnelEngine.logEvent(t.id, '连接断开' + why);
    }
    TunnelEngine.probeMisses.delete(t.id);
    t.status = 'down';
    t.hb = 0;
    if (!TunnelEngine.waitStart.has(t.id)) {
      TunnelEngine.waitStart.set(t.id, Date.now());
    }
    if (t.retryEnabled) {
      if (t.retries <= 0) {
        t.retries = 1;
      }
      t.retryIn = backoffFor(t.retries);
    } else {
      t.retryIn = 0;
      TunnelEngine.cleanupForward(t.id);
    }
    AppStore.bump();
  }

  static async startTunnel(id: string): Promise<boolean> {
    const existing = AppStore.tunnel(id);
    if (!existing) {
      return false;
    }
    if (existing.status === 'up') {
      return true;
    }
    if (TunnelEngine.busy.has(id) || TunnelEngine.shuttingDown) {
      return false;
    }
    TunnelEngine.busy.add(id);
    const gen = TunnelEngine.genOf(id);
    try {
      const t = existing;
      await TunnelEngine.openForward(t);
      const startedFwd = TunnelEngine.forwards.get(id);
      if (startedFwd === undefined || !SshNative.isForwardAlive(startedFwd)) {
        throw new Error('SSH 连接不可用');
      }
      const cur = AppStore.tunnel(id);
      if (!cur) {
        TunnelEngine.cleanupForward(id);
        return false;
      }
      if (TunnelEngine.shuttingDown) {
        TunnelEngine.cleanupForward(id);
        return false;
      }
      if (TunnelEngine.genOf(id) !== gen) {
        TunnelEngine.cleanupForward(id);
        return false;
      }
      cur.status = 'up';
      cur.hb = 0;
      cur.uptime = 0;
      cur.retryIn = 0;
      cur.retries = 0;
      cur.probe = 'pending';
      cur.web = null;
      cur.ms = 0;
      cur.lastUp = true;
      TunnelEngine.probeMisses.delete(id);
      TunnelEngine.waitStart.delete(id);
      TunnelEngine.lastActive.set(cur.hostId, Date.now());
      TunnelEngine.lastProbeConclusion.delete(id);
      TunnelEngine.logEvent(id, '隧道已启动');
      AppStore.save();
      AppStore.bump();
      TunnelEngine.probeTunnel(id);
      return true;
    } catch (err) {
      const msg = engineErrorText(err);
      const cur = AppStore.tunnel(id);
      if (cur) {
        cur.status = 'down';
        cur.hb = 0;
        cur.retries = cur.retries > 0 ? cur.retries : 1;
        cur.retryIn = cur.retryEnabled ? backoffFor(cur.retries) : 0;
        if (!TunnelEngine.waitStart.has(id)) {
          TunnelEngine.waitStart.set(id, Date.now());
        }
        if (!cur.retryEnabled) {
          TunnelEngine.cleanupForward(id);
        }
        TunnelEngine.lastActive.set(cur.hostId, Date.now());
        const hk = parseHostKeyError(msg);
        if (hk !== null) {
          const host = AppStore.host(cur.hostId);
          hk.hostId = cur.hostId;
          hk.hostName = host ? host.name : '';
          hk.retryTunnelId = id;
          AppStore.openHostKeyPrompt(hk);
          TunnelEngine.logEvent(id, '等待确认主机指纹');
        } else {
          TunnelEngine.logEvent(id, '启动失败：' + msg);
        }
        AppStore.bump();
      }
      const parsed = parseHostKeyError(msg);
      if (parsed !== null) {
        throw new Error(parsed.mismatch ? '主机指纹已变更，请确认后重试' : '请确认主机指纹后继续');
      }
      throw new Error(msg);
    } finally {
      TunnelEngine.busy.delete(id);
    }
  }

  static stopTunnel(id: string): void {
    TunnelEngine.cancelAttempt(id);
    const t = AppStore.tunnel(id);
    if (!t) {
      return;
    }
    t.status = 'off';
    t.hb = 0;
    t.uptime = 0;
    t.retryIn = 0;
    t.retries = 0;
    t.ms = 0;
    t.probe = 'pending';
    t.web = null;
    t.lastUp = false;
    TunnelEngine.lastActive.set(t.hostId, Date.now());
    TunnelEngine.lastProbeConclusion.delete(id);
    TunnelEngine.logEvent(id, '隧道已停止');
    TunnelEngine.probing.delete(id);
    TunnelEngine.dropQueuedProbe(id);
    TunnelEngine.probeMisses.delete(id);
    TunnelEngine.waitStart.delete(id);
    if (!TunnelEngine.busy.has(id)) {
      TunnelEngine.cleanupForward(id);
    }
    AppStore.dropWebTab(id);
    AppStore.save();
    AppStore.bump();
  }

  static deleteTunnel(id: string): void {
    TunnelEngine.cancelAttempt(id);
    if (!TunnelEngine.busy.has(id)) {
      TunnelEngine.cleanupForward(id);
    }
    TunnelEngine.probing.delete(id);
    TunnelEngine.dropQueuedProbe(id);
    TunnelEngine.probeMisses.delete(id);
    TunnelEngine.waitStart.delete(id);
    TunnelEngine.events.delete(id);
    TunnelEngine.lastProbeConclusion.delete(id);
    AppStore.removeTunnel(id);
  }

  static deleteHost(hostId: string): void {
    const tunnels = AppStore.tunnelsForHost(hostId);
    for (let i = 0; i < tunnels.length; i++) {
      TunnelEngine.deleteTunnel(tunnels[i].id);
    }
    TunnelEngine.probeQueues.delete(hostId);
    TunnelEngine.dropControl(hostId);
    AppStore.removeHost(hostId);
  }

  static disconnectHost(hostId: string): void {
    const tunnels = AppStore.tunnelsForHost(hostId);
    for (let i = 0; i < tunnels.length; i++) {
      if (tunnels[i].status !== 'off') {
        TunnelEngine.stopTunnel(tunnels[i].id);
      }
    }
    TunnelEngine.dropControl(hostId);
    AppStore.save();
    AppStore.bump();
    AppStore.toast('已断开会话');
  }

  static toggleRetry(id: string, enabled: boolean): void {
    const t = AppStore.tunnel(id);
    if (!t) {
      return;
    }
    t.retryEnabled = enabled;
    if (t.status === 'down') {
      if (enabled) {
        if (t.retries <= 0) {
          t.retries = 1;
        }
        t.retryIn = backoffFor(t.retries);
      } else {
        t.retryIn = 0;
        TunnelEngine.cleanupForward(id);
      }
    }
    AppStore.bump();
  }

  /** True when any tunnel is up or still trying to reconnect. */
  static hasActive(): boolean {
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up' || (t.status === 'down' && t.retryEnabled)) {
        return true;
      }
    }
    return false;
  }

  /**
   * Called when the app returns to the foreground: immediately re-check every
   * live tunnel instead of waiting for the next heartbeat tick, and retry any
   * down tunnel right away instead of waiting out its backoff.
   */
  static resumeFromBackground(): void {
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up') {
        t.hb = 0;
        TunnelEngine.probeMisses.delete(t.id);
        TunnelEngine.probeTunnel(t.id);
      } else if (t.status === 'down' && t.retryEnabled) {
        t.retryIn = 0;
        if (!TunnelEngine.busy.has(t.id)) {
          TunnelEngine.reconnect(t.id);
        }
      }
    }
    AppStore.bump();
  }

  static reconnectNow(id: string): void {
    const t = AppStore.tunnel(id);
    if (!t) {
      return;
    }
    if (t.status === 'up') {
      t.hb = 0;
      TunnelEngine.probeTunnel(id);
      AppStore.toast('正在发送心跳');
      AppStore.bump();
      return;
    }
    if (t.status === 'down') {
      t.retryIn = 0;
      TunnelEngine.logEvent(id, '手动重试');
      TunnelEngine.reconnect(id);
    }
  }

  private static async reconnect(id: string): Promise<void> {
    const t = AppStore.tunnel(id);
    if (!t || t.status !== 'down' || TunnelEngine.busy.has(id) || TunnelEngine.shuttingDown) {
      return;
    }
    TunnelEngine.busy.add(id);
    t.retryIn = 0;
    const attemptNo = t.retries > 0 ? t.retries : 1;
    TunnelEngine.lastActive.set(t.hostId, Date.now());
    TunnelEngine.logEvent(id, '自动重连尝试（第 ' + attemptNo + ' 次）');
    AppStore.bump();
    try {
      await TunnelEngine.openForward(t);
      const attachedFwd = TunnelEngine.forwards.get(id);
      if (attachedFwd === undefined || !SshNative.isForwardAlive(attachedFwd)) {
        throw new Error('SSH 连接不可用');
      }
      const cur = AppStore.tunnel(id);
      if (!cur) {
        TunnelEngine.cleanupForward(id);
        return;
      }
      if (cur.status === 'off' || TunnelEngine.shuttingDown) {
        TunnelEngine.cleanupForward(id);
        return;
      }
      if (cur.status !== 'down') {
        return;
      }
      cur.status = 'up';
      cur.hb = 0;
      cur.uptime = 0;
      cur.retryIn = 0;
      cur.retries = 0;
      cur.reconnected++;
      cur.ms = 0;
      cur.lastUp = true;
      TunnelEngine.probeMisses.delete(id);
      TunnelEngine.waitStart.delete(id);
      TunnelEngine.lastActive.set(cur.hostId, Date.now());
      TunnelEngine.lastProbeConclusion.delete(id);
      TunnelEngine.logEvent(id, '自动重连成功');
      AppStore.save();
      AppStore.bump();
      AppStore.toast('已自动重连');
      TunnelEngine.probeTunnel(id);
    } catch (err) {
      const cur = AppStore.tunnel(id);
      if (cur && cur.status === 'down') {
        const hk = parseHostKeyError(engineErrorText(err));
        if (hk !== null) {
          const host = AppStore.host(cur.hostId);
          hk.hostId = cur.hostId;
          hk.hostName = host ? host.name : '';
          hk.retryTunnelId = id;
          cur.retryIn = 0;
          AppStore.openHostKeyPrompt(hk);
          TunnelEngine.logEvent(id, '等待确认主机指纹');
        } else {
          cur.retries = cur.retries + 1;
          cur.retryIn = cur.retryEnabled ? backoffFor(cur.retries) : 0;
          if (!cur.retryEnabled) {
            TunnelEngine.cleanupForward(id);
          }
        }
        AppStore.bump();
      }
    } finally {
      TunnelEngine.busy.delete(id);
    }
  }

  // Lightweight liveness probe (no HTTP) unless the service type is still
  // unknown or the remote port is a well-known web port.
  private static probeTunnel(id: string): void {
    const t = AppStore.tunnel(id);
    if (!t || t.status !== 'up') {
      return;
    }
    const host = AppStore.host(t.hostId);
    if (!host) {
      return;
    }
    const wantHttp = t.probe === 'pending' || isWebPort(t.rp);
    TunnelEngine.enqueueProbe(host.id, id, wantHttp);
  }

  private static enqueueProbe(hostId: string, tunnelId: string, http: boolean): void {
    if (TunnelEngine.probeQueuedIds.has(tunnelId)) {
      if (http) {
        const q = TunnelEngine.probeQueues.get(hostId);
        if (q !== undefined) {
          for (let i = 0; i < q.length; i++) {
            if (q[i].tunnelId === tunnelId) {
              q[i].http = true;
            }
          }
        }
      }
      return;
    }
    let q = TunnelEngine.probeQueues.get(hostId);
    if (q === undefined) {
      q = [];
      TunnelEngine.probeQueues.set(hostId, q);
    }
    const task = new ProbeTask();
    task.tunnelId = tunnelId;
    task.http = http;
    q.push(task);
    TunnelEngine.probeQueuedIds.add(tunnelId);
    TunnelEngine.pumpProbeQueue(hostId);
  }

  private static pumpProbeQueue(hostId: string): void {
    if (TunnelEngine.probeRunningHosts.has(hostId)) {
      return;
    }
    const q = TunnelEngine.probeQueues.get(hostId);
    if (q === undefined || q.length === 0) {
      TunnelEngine.probeQueues.delete(hostId);
      return;
    }
    const task: ProbeTask = q[0];
    q.splice(0, 1);
    TunnelEngine.probeQueuedIds.delete(task.tunnelId);
    const t = AppStore.tunnel(task.tunnelId);
    if (!t || t.status !== 'up') {
      TunnelEngine.pumpProbeQueue(hostId);
      return;
    }
    const host = AppStore.host(t.hostId);
    if (!host) {
      TunnelEngine.pumpProbeQueue(hostId);
      return;
    }
    TunnelEngine.probeRunningHosts.add(hostId);
    TunnelEngine.probing.add(task.tunnelId);
    TunnelEngine.runProbe(task, t, host);
  }

  private static runProbe(task: ProbeTask, t: Tunnel, host: Host): void {
    const id = task.tunnelId;
    const fwd = TunnelEngine.forwards.get(id);
    if (fwd === undefined) {
      hilog.info(DOMAIN, 'wormhole', 'forward missing, marking down: id=%{public}s', id);
      TunnelEngine.markDown(t);
      TunnelEngine.finishProbe(host.id, id);
      return;
    }
    if (!SshNative.isForwardAlive(fwd)) {
      if (SshNative.isForwardPaused(fwd)) {
        // Session lost: the pump is paused and the listener stays bound for
        // reattach. Never tear it down from a probe.
        if (t.status === 'up') {
          TunnelEngine.markDown(t);
        }
      } else {
        hilog.info(DOMAIN, 'wormhole', 'forward dead, marking down: id=%{public}s', id);
        TunnelEngine.cleanupForward(id);
        TunnelEngine.markDown(t);
      }
      TunnelEngine.finishProbe(host.id, id);
      return;
    }
    let handle = TunnelEngine.control.get(host.id);
    if (handle !== undefined && !SshNative.isAlive(handle)) {
      TunnelEngine.dropControl(host.id);
      handle = undefined;
    }
    if (handle === undefined) {
      const hst: Host = host;
      TunnelEngine.ensureControl(hst).then(() => {
        const h2 = TunnelEngine.control.get(host.id);
        const cur = AppStore.tunnel(id);
        if (h2 === undefined || !cur || cur.status !== 'up') {
          TunnelEngine.finishProbe(host.id, id);
          return;
        }
        const f2 = TunnelEngine.forwards.get(id);
        if (f2 !== undefined && !SshNative.isForwardAlive(f2)) {
          if (!SshNative.isForwardPaused(f2) || !SshNative.attachForward(f2, h2)) {
            TunnelEngine.finishProbe(host.id, id);
            return;
          }
        }
        SshNative.probe(h2, cur.rp, effectiveRemoteHost(cur.rhost), task.http).then((p: ProbeInfo) => {
          TunnelEngine.applyProbe(id, p, task.http);
          TunnelEngine.finishProbe(host.id, id);
        }).catch((err: Object) => {
          TunnelEngine.finishProbe(host.id, id);
        });
      }).catch((err: Object) => {
        const cur = AppStore.tunnel(id);
        if (cur && cur.status === 'up') {
          TunnelEngine.markDown(cur);
        }
        TunnelEngine.finishProbe(host.id, id);
      });
      return;
    }
    SshNative.probe(handle, t.rp, effectiveRemoteHost(t.rhost), task.http).then((p: ProbeInfo) => {
      TunnelEngine.applyProbe(id, p, task.http);
      TunnelEngine.finishProbe(host.id, id);
    }).catch((err: Object) => {
      TunnelEngine.finishProbe(host.id, id);
    });
  }

  private static dropQueuedProbe(tunnelId: string): void {
    TunnelEngine.probeQueuedIds.delete(tunnelId);
    TunnelEngine.probeQueues.forEach((q: ProbeTask[]) => {
      for (let i = q.length - 1; i >= 0; i--) {
        if (q[i].tunnelId === tunnelId) {
          q.splice(i, 1);
        }
      }
    });
  }

  private static finishProbe(hostId: string, tunnelId: string): void {
    TunnelEngine.probeRunningHosts.delete(hostId);
    TunnelEngine.probing.delete(tunnelId);
    TunnelEngine.pumpProbeQueue(hostId);
  }

  private static applyProbe(id: string, p: ProbeInfo, withHttp: boolean): void {
    const cur = AppStore.tunnel(id);
    if (!cur || cur.status !== 'up') {
      return;
    }
    if (!p.alive) {
      if (p.fatal) {
        TunnelEngine.probeMisses.delete(id);
        TunnelEngine.logProbeConclusion(id, 'unreachable', '服务探测结论：服务不可用');
        TunnelEngine.dropControl(cur.hostId);
        return;
      }
      // Inconclusive (timeout) on a weak link: tolerate a few misses before
      // declaring the tunnel down so a short RTT spike never tears the WebView
      // session down.
      const misses = (TunnelEngine.probeMisses.get(id) ?? 0) + 1;
      TunnelEngine.probeMisses.set(id, misses);
      hilog.info(DOMAIN, 'wormhole', 'probe inconclusive: id=%{public}s miss=%{public}d/%{public}d',
        id, misses, PROBE_FAILS_TO_DOWN);
      if (misses >= PROBE_FAILS_TO_DOWN) {
        TunnelEngine.probeMisses.delete(id);
        TunnelEngine.dropControl(cur.hostId);
      }
      return;
    }
    TunnelEngine.probeMisses.delete(id);
    if (p.latencyMs > 0) {
      cur.ms = p.latencyMs;
    }
    const wasPending = cur.probe === 'pending';
    if (!withHttp || p.webConclusive) {
      cur.probe = 'done';
    }
    if (withHttp) {
      if (p.web) {
        if (p.webConclusive) {
          const title = (p.title && p.title.length > 0) ? p.title : '网页服务';
          const scheme = (p.scheme === 'https' || p.scheme === 'http') ? p.scheme : defaultScheme(cur.rp);
          const status = p.status > 0 ? p.status : 200;
          const web: WebInfo = { title: title, scheme: scheme, status: status };
          cur.web = web;
          TunnelEngine.logProbeConclusion(id, 'web', '服务探测结论：网页服务');
          if (wasPending) {
            AppStore.toast('探测完成：网页服务');
          }
        }
      } else if (p.webConclusive) {
        cur.web = null;
        TunnelEngine.logProbeConclusion(id, 'tcp', '服务探测结论：非网页服务（TCP）');
        if (wasPending) {
          AppStore.toast('探测完成：非网页服务（TCP）');
        }
      }
    }
    AppStore.bump();
  }

  static startTicker(): void {
    if (TunnelEngine.ticker !== -1) {
      return;
    }
    TunnelEngine.ticker = setInterval(() => {
      TunnelEngine.tick();
    }, 1000);
  }

  private static tick(): void {
    let changed = false;
    const hbSec = AppStore.settings.hbSeconds > 0 ? AppStore.settings.hbSeconds : HB_SECONDS;
    const online = Net.isNetworkUp();
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up') {
        t.uptime++;
        t.hb++;
        changed = true;
        if (t.hb >= hbSec) {
          t.hb = 0;
          if (online) {
            TunnelEngine.probeTunnel(t.id);
          }
        }
        TunnelEngine.waitStart.delete(t.id);
      } else if (t.status === 'down') {
        changed = true;
        if (t.retryEnabled && AppStore.hostKeyPrompt === null && online) {
          if (t.retryIn > 0) {
            t.retryIn--;
            if (t.retryIn <= 0 && !TunnelEngine.busy.has(t.id)) {
              TunnelEngine.reconnect(t.id);
            }
          } else if (!TunnelEngine.busy.has(t.id)) {
            TunnelEngine.reconnect(t.id);
          }
        }
        const started = TunnelEngine.waitStart.get(t.id);
        if (started !== undefined && Date.now() - started >= HOLD_WINDOW_MS) {
          TunnelEngine.waitStart.delete(t.id);
          TunnelEngine.cleanupForward(t.id);
        }
      } else if (t.status === 'off') {
        TunnelEngine.waitStart.delete(t.id);
        TunnelEngine.probeMisses.delete(t.id);
      }
    }
    if (!changed && TunnelEngine.liveControlHosts().length > 0) {
      // A live control session (even with every tunnel off) shows a per-second
      // duration on the sessions page.
      changed = true;
    }
    if (changed) {
      // Per-second counters only dirty the tick observable, not the whole UI.
      AppStore.bumpTick();
    }
    TunnelEngine.releaseIdleSessions();
    if (KeepAlive.isActive() && !TunnelEngine.hasActive()) {
      KeepAlive.end();
    }
  }

  private static hostHasPendingPrompt(hostId: string): boolean {
    const p = AppStore.hostKeyPrompt;
    return p !== null && p.hostId === hostId;
  }

  private static releaseIdleSessions(): void {
    const idleMinutes = AppStore.settings.idleMinutes;
    if (typeof idleMinutes !== 'number' || !Number.isInteger(idleMinutes) || idleMinutes <= 0) {
      return;
    }
    const now = Date.now();
    const limit = idleMinutes * 60000;
    const ids = TunnelEngine.liveControlHosts();
    for (let i = 0; i < ids.length; i++) {
      const hostId = ids[i];
      if (TunnelEngine.hostHasPendingPrompt(hostId)) {
        continue;
      }
      const list = AppStore.tunnelsForHost(hostId);
      let blocked = false;
      for (let j = 0; j < list.length; j++) {
        const t = list[j];
        if (t.status === 'up' || (t.status === 'down' && t.retryEnabled)) {
          blocked = true;
          break;
        }
      }
      if (blocked) {
        continue;
      }
      const last = TunnelEngine.lastActive.get(hostId);
      const lastAt = last === undefined ? TunnelEngine.controlStart.get(hostId) : last;
      if (lastAt === undefined || now - lastAt < limit) {
        continue;
      }
      const host = AppStore.host(hostId);
      const hostName = host ? host.name : '';
      TunnelEngine.dropControl(hostId);
      for (let k = 0; k < list.length; k++) {
        TunnelEngine.logEvent(list[k].id, 'SSH 会话因空闲已自动释放');
      }
      AppStore.toast('已自动释放空闲会话：' + hostName);
      AppStore.bump();
    }
  }

  /** Called by Net when the system reports a usable network again. */
  static onNetworkAvailable(): void {
    TunnelEngine.probeMisses.clear();
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up') {
        t.hb = 0;
        TunnelEngine.probeTunnel(t.id);
      } else if (t.status === 'down' && t.retryEnabled && AppStore.hostKeyPrompt === null &&
        !TunnelEngine.busy.has(t.id)) {
        t.retryIn = 0;
        TunnelEngine.reconnect(t.id);
      }
    }
    AppStore.bump();
  }

  /** Called by Net when the system reports no usable network. */
  static onNetworkLost(): void {
    // Do not tear anything down here: the SSH layer notices a dead socket and
    // the pump pauses while keeping local ports bound. Ticks defer probes and
    // reconnects until the network comes back (onNetworkAvailable).
  }

  static shutdown(): void {
    TunnelEngine.shuttingDown = true;
    if (TunnelEngine.ticker !== -1) {
      clearInterval(TunnelEngine.ticker);
      TunnelEngine.ticker = -1;
    }
    const fids: string[] = [];
    TunnelEngine.forwards.forEach((handle: ForwardHandle, id: string) => {
      fids.push(id);
    });
    for (let i = 0; i < fids.length; i++) {
      if (!TunnelEngine.busy.has(fids[i])) {
        TunnelEngine.cleanupForward(fids[i]);
      }
    }
    const cids: string[] = [];
    TunnelEngine.control.forEach((handle: SshHandle, id: string) => {
      cids.push(id);
    });
    for (let i = 0; i < cids.length; i++) {
      TunnelEngine.dropControl(cids[i]);
    }
    TunnelEngine.probing.clear();
    TunnelEngine.busy.clear();
    TunnelEngine.probeQueues.clear();
    TunnelEngine.probeQueuedIds.clear();
    TunnelEngine.probeRunningHosts.clear();
    TunnelEngine.connecting.clear();
    TunnelEngine.probeMisses.clear();
    TunnelEngine.waitStart.clear();
  }
}

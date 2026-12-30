export interface WebInfo {
  title: string;
  scheme: string;
  status: number;
}

export interface Host {
  id: string;
  name: string;
  addr: string;
  port: number;
  user: string;
  auth: string; // 'password' | 'key'
  password: string;
  keyId: string;
  up: boolean;
  hostKey?: string; // trusted SSH host-key fingerprint (SHA-256, base64)
}

export interface HostKeyPrompt {
  hostId: string;
  hostName: string;
  fingerprint: string;
  oldFingerprint: string;
  mismatch: boolean;
  retryTunnelId: string;
}

export interface Tunnel {
  id: string;
  hostId: string;
  name: string; // optional user-given tunnel name, '' means unnamed
  rp: number;
  lp: number;
  rhost: string; // optional remote host (IP/hostname) reachable from the SSH server; '' means 127.0.0.1
  lan: boolean;
  status: string; // 'up' | 'down' | 'off'
  probe: string; // 'pending' | 'done'
  web: WebInfo | null;
  ms: number;
  hb: number;
  uptime: number;
  retryEnabled: boolean;
  retryIn: number;
  retries: number;
  reconnected: number;
  lastUp: boolean;
}

export interface KeyInfo {
  id: string;
  name: string;
  bits: number;
  origin: string;
  date: string;
  fingerprint: string;
  publicKey: string;
  privateKey: string;
}

export interface PickedPem {
  name: string;
  pem: string;
}

export interface Settings {
  themeMode: string; // 'system' | 'light' | 'dark'
  hbSeconds: number; // heartbeat interval in seconds: 10 | 30 | 60
  defaultLan: boolean; // new mappings allow LAN access by default
  autoReconnect: boolean; // new tunnels auto reconnect by default
  idleMinutes: number; // auto-release idle SSH sessions after N minutes (0 = never)
  intranetEnabled: boolean; // show the fixed "内网" host in the sidebar
}

export interface IntranetService {
  id: string;
  host: string; // IP or domain without scheme/port/path
  port: number; // 1..65535
  scheme: string; // 'http' | 'https'
  title: string; // probed page title, may be ''
  name?: string; // user-given service name, never the probed page title
  sourceHostId?: string; // saved host id this service was synced from
  sourceTunnelId?: string; // tunnel id this service was synced from
}

export interface IntranetSyncMatch {
  hostId: string;
  hostName: string;
  ip: string;
  services: string[]; // display names of ALL intranet services sourced from this host (filled after sync; macOS servicesByHost parity)
}

export interface IntranetAddResult {
  ok: boolean;
  error: string;
  id: string;
}

export interface TunnelEvent {
  time: string; // HH:mm:ss
  text: string; // Chinese description
}

export interface PersistedState {
  hosts: Host[];
  tunnels: Tunnel[];
  keys: KeyInfo[];
  settings: Settings;
  intranet?: IntranetService[];
  webTabs?: string[];
  webActiveTab?: string;
}

export const INTRANET_HOST_ID: string = '__intranet__';
export const INTRANET_TAB_PREFIX: string = 'intranet:';

export const WEB_PORTS: number[] = [80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090];
export const HB_SECONDS: number = 10;
export const HB_OPTIONS: number[] = [10, 30, 60];

export function backoffFor(attempts: number): number {
  const idx = Math.min(Math.max(attempts - 1, 0), 2);
  const arr: number[] = [2, 4, 8];
  return arr[idx];
}

export function isWebPort(port: number): boolean {
  return WEB_PORTS.indexOf(port) >= 0;
}

export function isValidRemoteHost(v: string): boolean {
  const s = v.trim();
  if (s.length === 0 || s.length > 253) {
    return false;
  }
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    const ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 45 || c === 46 || c === 95;
    if (!ok) {
      return false;
    }
  }
  const parts = s.split('.');
  let allNumeric = true;
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    if (p.length === 0 || p.length > 63) {
      return false;
    }
    if (p.charCodeAt(0) === 45 || p.charCodeAt(p.length - 1) === 45) {
      return false;
    }
    let isNum = true;
    for (let j = 0; j < p.length; j++) {
      const c = p.charCodeAt(j);
      if (c < 48 || c > 57) {
        isNum = false;
        break;
      }
    }
    if (isNum) {
      if (p.length > 1 && p.charCodeAt(0) === 48) {
        return false;
      }
      if (Number(p) > 255) {
        return false;
      }
    } else {
      allNumeric = false;
    }
  }
  if (allNumeric && parts.length !== 4) {
    return false;
  }
  return true;
}

export function defaultScheme(port: number): string {
  return (port === 443 || port === 8443) ? 'https' : 'http';
}

export function effectiveRemoteHost(rhost: string): string {
  if (!rhost) {
    return '127.0.0.1';
  }
  const s = rhost.trim();
  return s.length > 0 ? s : '127.0.0.1';
}

export function newId(prefix: string): string {
  return prefix + Date.now().toString(36) + Math.floor(Math.random() * 900 + 100).toString(36);
}

export function today(): string {
  const d = new Date();
  const mm = (d.getMonth() + 1).toString().padStart(2, '0');
  const dd = d.getDate().toString().padStart(2, '0');
  return d.getFullYear() + '-' + mm + '-' + dd;
}

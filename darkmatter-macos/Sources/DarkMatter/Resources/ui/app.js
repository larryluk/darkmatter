'use strict';

/* ---------- 图标 ---------- */
var IC = {
  menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  more: '<circle cx="5" cy="12" r="1.5" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.5" fill="currentColor" stroke="none"/><circle cx="19" cy="12" r="1.5" fill="currentColor" stroke="none"/>',
  key: '<circle cx="8" cy="15" r="3.5"/><path d="M10.5 12.5L19 4M16 7l2.5 2.5M13.5 9.5l2 2"/>',
  server: '<rect x="4" y="5" width="16" height="6" rx="1.6"/><rect x="4" y="13" width="16" height="6" rx="1.6"/><path d="M7.6 8h.01M7.6 16h.01"/>',
  globe: '<circle cx="12" cy="12" r="8"/><path d="M4 12h16M12 4c2.5 2.3 3.8 5 3.8 8s-1.3 5.7-3.8 8c-2.5-2.3-3.8-5-3.8-8s1.3-5.7 3.8-8z"/>',
  refresh: '<path d="M19 12a7.07 7.07 0 1 1-2.07-5.07M13 7h4V3"/>',
  copy: '<rect x="9" y="9" width="10" height="10" rx="2"/><path d="M5 15V6.5A1.5 1.5 0 0 1 6.5 5H15"/>',
  eye: '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="2.8"/>',
  eyeoff: '<path d="M3 3l18 18M10.6 6.2A9.6 9.6 0 0 1 12 6c6 0 9.5 6 9.5 6a16 16 0 0 1-3 3.6M6.5 8.4A16 16 0 0 0 2.5 12s3.5 6 9.5 6a9.4 9.4 0 0 0 4-.9"/>',
  check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  chevr: '<path d="M9 6l6 6-6 6"/>',
  pulse: '<path d="M3 12h4l2-5 4 10 2-5h6"/>',
  arrow: '<path d="M5 12h14M13 6l6 6-6 6"/>',
  trash: '<path d="M4 7h16M9 7V5h6v2M6.5 7l.8 12h9.4l.8-12"/>',
  stop: '<rect x="6.5" y="6.5" width="11" height="11" rx="2"/>',
  play: '<path d="M8 5.5v13l10-6.5z"/>',
  ext: '<path d="M14 5h5v5M19 5l-8 8M18 14v4a1.5 1.5 0 0 1-1.5 1.5h-10A1.5 1.5 0 0 1 5 18V8a1.5 1.5 0 0 1 1.5-1.5H10"/>',
  warn: '<path d="M12 4.5l8.5 15h-17z"/><path d="M12 10v4M12 17h.01"/>',
  sliders: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
  logo: '<rect x="3" y="9" width="6.5" height="6" rx="1.6"/><rect x="14.5" y="9" width="6.5" height="6" rx="1.6"/><path d="M9.5 12h5"/>',
  up: '<path d="M12 15V4M7 9l5-5 5 5M5 19h14"/>',
  down: '<path d="M12 4v11M7 10l5 5 5-5M5 19h14"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>',
  x: '<path d="M6 6l12 12M18 6L6 18"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  paste: '<rect x="5" y="5" width="14" height="16" rx="2"/><path d="M9 5V4h6v1M8.5 10.5h7M8.5 14.5h7"/>',
  link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1.5 1.5"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1.5-1.5"/>',
  pen: '<path d="M4 20h4L18.5 9.5l-4-4L4 16v4z"/><path d="M13.5 6.5l4 4"/>'
};
function ic(n) {
  return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + (IC[n] || '') + '</svg>';
}

var WEB_PORTS = [80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090];
var RING = 138.2;
var HB_OPTIONS = [10, 30, 60];
var APP_VERSION = '1.2.2';
var INTRANET_ID = '__intranet__';
function defaultUpdateState() {
  return { currentVersion: APP_VERSION, ready: false, version: '', notes: '', checking: false, downloading: false, installing: false, error: '' };
}
function normalizeUpdate(u) {
  var d = defaultUpdateState();
  if (u && typeof u === 'object') {
    for (var k in d) {
      if (Object.prototype.hasOwnProperty.call(d, k) && u[k] !== undefined && u[k] !== null) d[k] = u[k];
    }
  }
  return d;
}

/* ---------- 数据与界面状态 ---------- */
var S = {
  hosts: [], tunnels: [], keys: [], defaultKeys: [], sessions: [], events: {}, intranet: [],
  settings: { themeMode: 'system', hbSeconds: 10, defaultLan: false, autoReconnect: true, idleMinutes: 0, intranetEnabled: false },
  meta: { version: APP_VERSION, lanIp: '127.0.0.1', platform: 'macOS', hostCount: 0, tunnelCount: 0, keyCount: 0 },
  update: defaultUpdateState()
};
var SYS = { dark: false };
var UI = {
  stack: [],
  drawer: false,
  sheet: null,
  sheetBusy: false,
  form: null,
  rules: { hostId: '', name: '', rhost: '', rp: '', lp: '', lan: false, err: '', errs: {}, note: '' },
  intra: { name: '', host: '', port: '', err: '', errs: {}, busy: false },
  intraSync: { running: false, result: null },
  intraSyncBanner: '',
  renameDraft: '',
  keyForm: { name: '', bits: 3072, busy: false, err: '' },
  impForm: { name: '', pem: '', busy: false, err: '' },
  filter: 'all',
  search: '',
  searchOpen: false,
  pickedHosts: [],
  pickedTunnels: [],
  sshPaste: { text: '', err: '' },
  idleDraft: null,
  restoreDismissed: false,
  hostKey: null,
  hostKeyBusy: false,
  toast: null,
  toastTimer: null,
  floatSide: 'right',
  floatY: 0.62,
  lastSave: 0
};
var lastSig = '';
var deferredRender = false;
var pointerDown = false;
var acRestoring = false;
var acFocusTimer = null;

/* ---------- 与原生桥 ---------- */
var NATIVE = !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.dm);
var bridge = NATIVE
  ? { send: function (p) { window.webkit.messageHandlers.dm.postMessage(p); } }
  : (typeof createMockBridge === 'function' ? createMockBridge() : { send: function () { } });
function send(cmd, data) {
  var p = { cmd: cmd };
  if (data) { for (var k in data) { if (Object.prototype.hasOwnProperty.call(data, k)) { p[k] = data[k]; } } }
  bridge.send(p);
}

/* ---------- 工具 ---------- */
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return c === '&' ? '&amp;' : c === '<' ? '&lt;' : c === '>' ? '&gt;' : '&quot;'; });
}
function host(id) { for (var i = 0; i < S.hosts.length; i++) { if (S.hosts[i].id === id) return S.hosts[i]; } return null; }
function tun(id) { for (var i = 0; i < S.tunnels.length; i++) { if (S.tunnels[i].id === id) return S.tunnels[i]; } return null; }
function findIntranet(id) { var arr = S.intranet || []; for (var i = 0; i < arr.length; i++) { if (arr[i].id === id) return arr[i]; } return null; }
function intranetEnabled() { return !!(S.settings && S.settings.intranetEnabled); }
function intranetList() { return intranetEnabled() ? (S.intranet || []) : []; }
function intranetText(s) { return (s.scheme === 'https' ? 'https' : 'http') + '://' + s.host + ':' + s.port; }
function intranetUrl(s) { return intranetText(s) + '/'; }
function tunnelDisplayName(t) {
  if (!t) return '';
  var n = String(t.name == null ? '' : t.name).trim();
  if (n) return n;
  if (t.web) {
    var wt = String(t.web.title == null ? '' : t.web.title).trim();
    if (wt) return wt;
  }
  return '';
}
function tunnelDefaultLabel(t) { return hostName(t.hostId) + ' :' + t.rp + '→:' + t.lp; }
function tunnelTitle(t) { return tunnelDisplayName(t) || tunnelDefaultLabel(t); }
/* 内网服务展示名：trim(name) -> 来源隧道名 -> trim(title) -> host:port */
function intranetDisplayName(s) {
  if (!s) return '';
  var n = String(s.name == null ? '' : s.name).trim();
  if (n) return n;
  if (s.sourceTunnelId) {
    var t = tun(s.sourceTunnelId);
    if (t) {
      var tn = String(t.name == null ? '' : t.name).trim();
      if (tn) return tn;
    }
  }
  var ti = String(s.title == null ? '' : s.title).trim();
  if (ti) return ti;
  return String(s.host || '') + ':' + String(s.port == null ? '' : s.port);
}
/* 内网同步结果：匹配主机数 / 主机对应的服务名（结果面板与横幅共用） */
function intraSyncMatchedCount(r) {
  return (r && r.matched && r.matched.length) ? r.matched.length : 0;
}
function intraSyncNamesFor(r, hostId) {
  var arr = (r && r.servicesByHost) || [];
  for (var i = 0; i < arr.length; i++) {
    if (arr[i] && arr[i].hostId === hostId) return arr[i].names || [];
  }
  return [];
}
/* 匹配主机行副标题：行首已显示 ip，服务回退展示名「ip:port」时改写成「port 端口」，避免 ip 重复 */
function intraSyncMatchSubtitle(ip, names) {
  var host = String(ip == null ? '' : ip);
  var part = host ? host + ':' : '';
  var shown = [];
  (names || []).forEach(function (raw) {
    var n = String(raw == null ? '' : raw).trim();
    if (!n) return;
    if (part && n.indexOf(part) === 0) {
      var rest = n.slice(part.length);
      if (/^[0-9]+$/.test(rest)) n = rest + ' 端口';
    }
    shown.push(n);
  });
  if (!host) return shown.join('、');
  return shown.length ? host + ' · ' + shown.join('、') : host;
}
/* 同步结束后的首页横幅文案：无匹配 / 有匹配无可访问服务 / 发现并新增或更新 */
function intraSyncBannerText(r) {
  if (!r || !r.ok) return (r && r.error) || '同步失败，请重试';
  var matched = intraSyncMatchedCount(r);
  if (matched === 0) return '未发现与已保存主机指纹一致的内网设备';
  var added = Number(r.added) || 0;
  var updated = Number(r.updated) || 0;
  var discovered = Number(r.discovered) || 0;
  var suffix = '';
  if (added > 0 && updated > 0) suffix = '（新增 ' + added + ' · 更新 ' + updated + '）';
  else if (added > 0) suffix = '（新增 ' + added + '）';
  else if (updated > 0) suffix = '（更新 ' + updated + '）';
  if (suffix) return '发现 ' + (discovered || (added + updated)) + ' 个网页服务' + suffix;
  if (discovered > 0) return '发现 ' + discovered + ' 个网页服务，均已在列表中';
  return '已匹配 ' + matched + ' 台主机，未发现可访问的网页服务';
}
function startIntraSync() {
  if (UI.intraSync && UI.intraSync.running) return;
  UI.intraSync = { running: true, result: null };
  UI.intraSyncBanner = '';
  render();
  toast('正在扫描内网网段…');
  send('syncIntranet');
}
function totalTunnelCount() { return S.tunnels.length + intranetList().length; }
function websCount() { return connectedWebs().length + intranetList().length; }
function hostLabel(id) {
  if (id === INTRANET_ID) return '内网';
  var h = host(id);
  return h ? h.name : '未知主机';
}
function key(id) {
  for (var i = 0; i < S.keys.length; i++) { if (S.keys[i].id === id) return S.keys[i]; }
  var dk = S.defaultKeys || [];
  for (var j = 0; j < dk.length; j++) { if (dk[j].id === id) return dk[j]; }
  return null;
}
function allKeys() { return S.keys.concat(S.defaultKeys || []); }
function keyTypeLabel(k) {
  var pk = (k && k.publicKey) || '';
  if (pk.indexOf('ssh-rsa') === 0) return 'RSA';
  if (pk.indexOf('ssh-ed25519') === 0) return 'ED25519';
  if (pk.indexOf('ecdsa-sha2-nistp256') === 0) return 'ECDSA P-256';
  if (pk.indexOf('ecdsa-sha2-nistp384') === 0) return 'ECDSA P-384';
  if (pk.indexOf('ecdsa-sha2-nistp521') === 0) return 'ECDSA P-521';
  if (pk.indexOf('sk-ssh-ed25519') === 0) return 'ED25519-SK';
  if (pk.indexOf('sk-ecdsa-sha2-nistp256') === 0) return 'ECDSA-SK';
  return 'RSA';
}
function keyMeta(k) { return keyTypeLabel(k) + ' ' + (k && k.bits || ''); }
function hostName(id) { var h = host(id); return h ? h.name : '未知主机'; }
function authName(h) { return h && h.auth === 'key' ? '密钥' : '密码'; }
function modeName(m) { return m === 'dark' ? '黑夜' : m === 'light' ? '白天' : '跟随系统'; }
function effectiveTheme() {
  if (S.settings.themeMode === 'dark') return 'dark';
  if (S.settings.themeMode === 'light') return 'light';
  return SYS.dark ? 'dark' : 'light';
}
function applyTheme() {
  document.documentElement.setAttribute('data-theme', effectiveTheme());
}
function hbSeconds() { var n = S.settings.hbSeconds; return n > 0 ? n : 10; }
function fmtDur(sec) {
  var m = Math.floor(sec / 60);
  if (m < 60) return m + ' 分 ' + (sec % 60) + ' 秒';
  return Math.floor(m / 60) + ' 小时 ' + (m % 60) + ' 分';
}
function effectiveRemote(t) { var s = (t.rhost || '').trim(); return s || '127.0.0.1'; }
function webUrl(t) {
  var scheme = t.web ? t.web.scheme : (t.rp === 443 || t.rp === 8443 ? 'https' : 'http');
  return scheme + '://127.0.0.1:' + t.lp;
}
function connectedWebs() {
  return S.tunnels.filter(function (t) { return t.status === 'up' && t.web; });
}
function backoffFor(attempts) {
  var arr = [2, 4, 8];
  var idx = Math.min(Math.max(attempts - 1, 0), 2);
  return arr[idx];
}
function hbPct(t) {
  if (t.status === 'down') {
    if (!t.retryEnabled) return 0;
    var b = backoffFor(Math.max(1, t.retries));
    return Math.max(0, Math.min(1, 1 - t.retryIn / b));
  }
  if (t.status === 'off') return 0;
  return Math.max(0, Math.min(1, t.hb / hbSeconds()));
}
function hbLeft(t) {
  if (t.status === 'down') return t.retryEnabled ? t.retryIn + 's' : '—';
  if (t.status === 'off') return '—';
  return Math.max(0, hbSeconds() - t.hb) + 's';
}
function msText(t) {
  if (t.status === 'down') return t.retryEnabled ? t.retryIn + 's 后重试' : '自动重连已关闭';
  if (t.status === 'off') return '';
  return t.ms + ' ms';
}
function heroSub(t) {
  if (t.status === 'down') return 'SSH 连接已断开';
  if (t.status === 'off') return '隧道已停止';
  return '已运行 ' + fmtDur(t.uptime);
}
function hb1Text(t) {
  if (t.status !== 'up') return '连接恢复后继续发送';
  if (t.probe === 'pending') return '等待首次探测';
  if (t.web) return '上次心跳 ' + t.ms + ' ms · 网页服务';
  return '上次心跳 ' + t.ms + ' ms · 非网页服务';
}
function hb2Text(t) {
  if (t.status !== 'up') return '心跳时顺带探测服务类型';
  if (t.probe === 'pending') return '首次心跳时探测是否为网页服务';
  if (t.web) return 'HTTP ' + t.web.status + ' · ' + t.web.title;
  return 'TCP 端口开放，心跳时顺带探测';
}
function fmtFingerprint(fp) {
  var raw = String(fp || '');
  if (raw.indexOf('SHA256:') === 0) raw = raw.substring(7);
  var out = '';
  for (var i = 0; i < raw.length; i += 4) {
    if (i > 0) out += ' ';
    out += raw.substring(i, i + 4);
  }
  return out;
}
function isValidRemoteHost(s) {
  if (!s) return true;
  if (s.length > 253) return false;
  if (s.indexOf(' ') >= 0 || s.indexOf('/') >= 0 || s.indexOf(String.fromCharCode(92)) >= 0) return false;
  if (/^[0-9.]+$/.test(s)) {
    var parts = s.split('.');
    if (parts.length !== 4) return false;
    for (var i = 0; i < 4; i++) {
      if (!/^[0-9]+$/.test(parts[i])) return false;
      var n = parseInt(parts[i], 10);
      if (n < 0 || n > 255) return false;
    }
    return true;
  }
  if (s.indexOf(':') >= 0) return /^[0-9a-fA-F:]+$/.test(s);
  var labels = s.split('.');
  if (labels.length < 2) return false;
  for (var j = 0; j < labels.length; j++) {
    var lb = labels[j];
    if (!lb || lb.length > 63) return false;
    if (lb.charAt(0) === '-' || lb.charAt(lb.length - 1) === '-') return false;
    if (!/^[A-Za-z0-9-]+$/.test(lb)) return false;
  }
  return true;
}
function parsePortStrict(raw) {
  var s = String(raw == null ? '' : raw).trim();
  if (!/^[0-9]+$/.test(s)) return null;
  var n = parseInt(s, 10);
  if (n < 1 || n > 65535) return null;
  return n;
}

/* ---------- 会话、流量与事件 ---------- */
function sessionInfo(hostId) {
  var list = S.sessions || [];
  for (var i = 0; i < list.length; i++) { if (list[i].hostId === hostId) return list[i]; }
  return null;
}
function fmtBytes(n) {
  if (n == null) return '—';
  var v = Number(n) || 0;
  if (v < 1024) return v + ' B';
  var units = ['KB', 'MB', 'GB', 'TB'];
  var i = -1;
  do { v /= 1024; i++; } while (v >= 1024 && i < units.length - 1);
  return (v >= 100 ? v.toFixed(0) : v.toFixed(1)) + ' ' + units[i];
}
function sessTrafficText(s) {
  if (!s || (s.sent == null && s.read == null)) return '—';
  return '↑ ' + fmtBytes(s.sent) + ' / ↓ ' + fmtBytes(s.read);
}
function sessUptimeText(s) {
  if (!s) return '—';
  return fmtDur(Math.max(0, s.uptime || 0));
}
function tunnelEvents(tunnelId) {
  var ev = (S.events && S.events[tunnelId]) || [];
  return ev.length > 50 ? ev.slice(ev.length - 50) : ev;
}
/* ---------- 粘贴 ssh -L 命令解析（纯函数） ---------- */
function parseSshCommand(text) {
  var usage = '请输入 ssh 命令，例如：ssh -L 3306:127.0.0.1:3306 user@host';
  var tokens = String(text == null ? '' : text).trim().split(/\s+/).filter(function (x) { return x !== ''; });
  if (!tokens.length) return { ok: false, error: usage };
  var first = tokens[0];
  if (!(first === 'ssh' || /(^|\/)ssh$/.test(first))) return { ok: false, error: usage };
  var forwards = [];
  var pos = [];
  var pFlag = null;
  var userFlag = '';
  for (var i = 1; i < tokens.length; i++) {
    var tk = tokens[i];
    if (tk === '-L') { if (i + 1 < tokens.length) forwards.push(tokens[++i]); }
    else if (/^-L./.test(tk)) { forwards.push(tk.substring(2)); }
    else if (tk === '-R' || /^-R./.test(tk) || tk === '-D' || /^-D./.test(tk)) { return { ok: false, error: '仅支持本地转发 -L' }; }
    else if (tk === '-p') { if (i + 1 < tokens.length) pFlag = tokens[++i]; }
    else if (/^-p./.test(tk)) { pFlag = tk.substring(2); }
    else if (tk === '-i' || tk === '-l' || tk === '-o') {
      if (i + 1 < tokens.length) { var val = tokens[++i]; if (tk === '-l') userFlag = val; }
    }
    else if (/^-i./.test(tk) || /^-o./.test(tk)) { /* 内联参数，跳过 */ }
    else if (/^-l./.test(tk)) { userFlag = tk.substring(2); }
    else if (/^-[NfCqvT46]+$/.test(tk)) { /* 无参开关，忽略 */ }
    else if (tk.charAt(0) === '-') { /* 其余选项忽略 */ }
    else { pos.push(tk); }
  }
  if (!forwards.length) return { ok: false, error: '命令中没有 -L 转发参数' };
  var spec = forwards[0];
  var bind = '';
  var seg = [];
  if (spec.indexOf(':::') === 0) {
    bind = '::';
    seg = spec.substring(3).split(':');
  } else {
    var parts0 = spec.split(':');
    if (parts0.length === 4) { bind = parts0[0]; seg = parts0.slice(1); }
    else if (parts0.length === 3) { seg = parts0; }
    else return { ok: false, error: '无法解析 -L 参数：' + spec };
  }
  if (seg.length !== 3) return { ok: false, error: '无法解析 -L 参数：' + spec };
  var lp = parsePortStrict(seg[0]);
  if (lp === null) return { ok: false, error: '本地端口需为 1 到 65535 之间的整数' };
  var rhostRaw = seg[1];
  var rp = parsePortStrict(seg[2]);
  if (rp === null) return { ok: false, error: '远程端口需为 1 到 65535 之间的整数' };
  var rhost = (rhostRaw === 'localhost' || rhostRaw === '127.0.0.1') ? '' : rhostRaw;
  if (rhost && !isValidRemoteHost(rhost)) return { ok: false, error: '远程主机地址无效：' + rhostRaw };
  var lan = bind === '0.0.0.0' || bind === '::' || bind === '*';
  var target = pos.length ? pos[pos.length - 1] : '';
  var res = {
    ok: true, lp: lp, rp: rp, rhost: rhost, lan: lan,
    warning: forwards.length > 1 ? '检测到多个 -L，已使用第一条' : '',
    target: target, targetUser: '', targetHost: '', targetPort: null
  };
  if (target) {
    var rest = target;
    var at = rest.lastIndexOf('@');
    if (at >= 0) { res.targetUser = rest.substring(0, at); rest = rest.substring(at + 1); }
    var ci = rest.lastIndexOf(':');
    if (ci >= 0 && /^[0-9]+$/.test(rest.substring(ci + 1))) {
      res.targetPort = parseInt(rest.substring(ci + 1), 10);
      rest = rest.substring(0, ci);
    }
    res.targetHost = rest;
    if (!res.targetUser && userFlag) { res.targetUser = userFlag; }
    res.targetUser = res.targetUser || '';
  }
  return res;
}
function sshPasteTargetDiff(r, hs) {
  if (!r || !r.target || !hs) return false;
  if (r.targetHost && r.targetHost !== hs.addr) return true;
  if (r.targetUser && r.targetUser !== hs.user) return true;
  if (r.targetPort != null && r.targetPort !== hs.port) return true;
  return false;
}

/* ---------- 提示条 ---------- */
function showToast(text) {
  UI.toast = text;
  var el = document.getElementById('toast-root');
  if (el) el.innerHTML = '<div class="toast">' + esc(text) + '</div>';
  if (UI.toastTimer) clearTimeout(UI.toastTimer);
  UI.toastTimer = setTimeout(function () {
    UI.toast = null;
    var e2 = document.getElementById('toast-root');
    if (e2) e2.innerHTML = '';
  }, 3000);
}
function toast(text) { showToast(text); }

/* ---------- 视图状态保存与渲染 ---------- */
function currentEntry() {
  return UI.stack.length ? UI.stack[UI.stack.length - 1] : { name: 'home' };
}
function captureView() {
  var scroll = {};
  var els = document.querySelectorAll('[data-scroll]');
  for (var i = 0; i < els.length; i++) {
    scroll[els[i].getAttribute('data-scroll')] = els[i].scrollTop;
  }
  var a = document.activeElement;
  var focus = null;
  if (a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA')) {
    var sel = null;
    if (a.id) sel = '#' + a.id;
    else if (a.getAttribute('data-field')) sel = '[data-field="' + a.getAttribute('data-field') + '"]';
    else if (a.getAttribute('data-nk')) sel = '[data-nk="' + a.getAttribute('data-nk') + '"]';
    else if (a.getAttribute('data-im')) sel = '[data-im="' + a.getAttribute('data-im') + '"]';
    else if (a.getAttribute('data-intra')) sel = '[data-intra="' + a.getAttribute('data-intra') + '"]';
    else if (a.getAttribute('data-tr-name')) sel = '[data-tr-name]';
    if (sel) {
      try { focus = { sel: sel, start: a.selectionStart, end: a.selectionEnd }; } catch (e) { focus = { sel: sel }; }
    }
  }
  return { scroll: scroll, focus: focus };
}
function restoreView(v) {
  if (!v) return;
  for (var key in v.scroll) {
    if (!Object.prototype.hasOwnProperty.call(v.scroll, key)) continue;
    var el = document.querySelector('[data-scroll="' + key + '"]');
    if (el) el.scrollTop = v.scroll[key];
  }
  if (v.focus) {
    var f = document.querySelector(v.focus.sel);
    if (f) {
      acRestoring = true;
      try { f.focus(); if (v.focus.start != null) f.setSelectionRange(v.focus.start, v.focus.end); } catch (e) { }
      acRestoring = false;
    }
  }
}
function isEditableFocused() {
  var a = document.activeElement;
  return !!(a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA') && !a.disabled && !a.readOnly);
}
function keySig(k) {
  return [k.id, k.name, k.bits, k.origin, k.date, k.fingerprint, k.publicKey, k.path || ''];
}
function structuralSig(st) {
  var s = st.settings || {};
  return JSON.stringify({
    hosts: st.hosts.map(function (h) { return [h.id, h.name, h.addr, h.port, h.user, h.auth, h.keyId, h.up, h.hostKeyFingerprint || '']; }),
    tunnels: st.tunnels.map(function (t) {
      return [t.id, t.hostId, t.name || '', t.rp, t.lp, t.rhost, t.lan, t.retryEnabled, t.status, t.probe,
        t.web ? [t.web.title, t.web.scheme, t.web.status].join('/') : '', t.retries, t.retryIn > 0 ? 1 : 0,
        t.reconnected, t.lastError || ''];
    }),
    intranet: (st.intranet || []).map(function (x) { return [x.id, x.host, x.port, x.scheme, x.title || '', x.name || '', x.sourceHostId || '', x.sourceTunnelId || '']; }),
    keys: (st.keys || []).map(keySig),
    defaultKeys: (st.defaultKeys || []).map(keySig),
    settings: [s.themeMode, s.hbSeconds, s.defaultLan, s.autoReconnect, s.idleMinutes || 0, s.intranetEnabled ? 1 : 0],
    sessions: (st.sessions || []).map(function (x) { return [x.hostId, x.startedAt, x.tunnelCount]; }),
    events: st.events || {}
  });
}
function render() {
  var view = captureView();
  var entry = currentEntry();
  if (entry.name !== 'home' || (!S.tunnels.length && !intranetList().length)) UI.searchOpen = false;
  var narrow = window.innerWidth <= 900;
  var h = '<div class="app">';
  h += sideHTML(entry);
  if (UI.drawer && narrow) h += '<div class="side-scrim" data-act="close-drawer"></div>';
  h += '<main class="main">' + screenHTML(entry) + '</main></div>';
  document.getElementById('app').innerHTML = h;
  document.getElementById('overlays').innerHTML = overlaysHTML();
  var tr = document.getElementById('toast-root');
  if (tr) tr.innerHTML = UI.toast ? '<div class="toast">' + esc(UI.toast) + '</div>' : '';
  applyTheme();
  restoreView(view);
  lastSig = structuralSig(S);
}
function patchRuntime() {
  var els = document.querySelectorAll('[data-hb]');
  for (var i = 0; i < els.length; i++) {
    var t = tun(els[i].getAttribute('data-hb'));
    if (t) els[i].style.width = (hbPct(t) * 100).toFixed(1) + '%';
  }
  els = document.querySelectorAll('[data-hbs]');
  for (var j = 0; j < els.length; j++) {
    var t2 = tun(els[j].getAttribute('data-hbs'));
    if (t2) els[j].textContent = hbLeft(t2);
  }
  els = document.querySelectorAll('[data-ms]');
  for (var k = 0; k < els.length; k++) {
    var t3 = tun(els[k].getAttribute('data-ms'));
    if (t3) els[k].textContent = msText(t3);
  }
  els = document.querySelectorAll('[data-ring]');
  for (var m = 0; m < els.length; m++) {
    var t4 = tun(els[m].getAttribute('data-ring'));
    if (t4) els[m].style.strokeDashoffset = (RING * (1 - hbPct(t4))).toFixed(1);
  }
  els = document.querySelectorAll('[data-hero-sub]');
  for (var n = 0; n < els.length; n++) {
    var t5 = tun(els[n].getAttribute('data-hero-sub'));
    if (t5) els[n].textContent = heroSub(t5);
  }
  els = document.querySelectorAll('[data-hb1]');
  for (var p = 0; p < els.length; p++) {
    var t6 = tun(els[p].getAttribute('data-hb1'));
    if (t6) els[p].textContent = hb1Text(t6);
  }
  els = document.querySelectorAll('[data-hb2]');
  for (var q = 0; q < els.length; q++) {
    var t7 = tun(els[q].getAttribute('data-hb2'));
    if (t7) els[q].textContent = hb2Text(t7);
  }
  els = document.querySelectorAll('[data-sess-up]');
  for (var r = 0; r < els.length; r++) {
    var s1 = sessionInfo(els[r].getAttribute('data-sess-up'));
    if (s1) els[r].textContent = '会话时长 ' + sessUptimeText(s1);
  }
  els = document.querySelectorAll('[data-sess-tr]');
  for (var s = 0; s < els.length; s++) {
    var s2 = sessionInfo(els[s].getAttribute('data-sess-tr'));
    if (s2) els[s].textContent = sessTrafficText(s2);
  }
  els = document.querySelectorAll('[data-sess-tc]');
  for (var u = 0; u < els.length; u++) {
    var s3 = sessionInfo(els[u].getAttribute('data-sess-tc'));
    if (s3) els[u].textContent = (s3.tunnelCount || 0) + ' 条运行中';
  }
}
function onState(st) {
  if (!st) return;
  var prevUpdate = S.update;
  S = st;
  S.update = normalizeUpdate(prevUpdate);
  S.defaultKeys = st.defaultKeys || [];
  S.sessions = st.sessions || [];
  S.events = st.events || {};
  S.intranet = st.intranet || [];
  if (!S.settings) S.settings = { themeMode: 'system', hbSeconds: 10, defaultLan: false, autoReconnect: true, idleMinutes: 0, intranetEnabled: false };
  if (S.settings.idleMinutes == null) S.settings.idleMinutes = 0;
  if (S.settings.intranetEnabled == null) S.settings.intranetEnabled = false;
  if (!S.meta) S.meta = { version: APP_VERSION, lanIp: '127.0.0.1', platform: 'macOS' };
  UI.pickedHosts = (UI.pickedHosts || []).filter(function (id) {
    if (id === INTRANET_ID) return !!S.settings.intranetEnabled;
    return !!host(id);
  });
  UI.pickedTunnels = (UI.pickedTunnels || []).filter(function (id) { return !!tun(id); });
  var sig = structuralSig(S);
  if (sig !== lastSig) {
    if (isEditableFocused() || pointerDown) { deferredRender = true; patchRuntime(); return; }
    render();
    return;
  }
  patchRuntime();
}
function flushDeferred() {
  if (!deferredRender) return;
  if (pointerDown) return;
  if (isEditableFocused()) return;
  deferredRender = false;
  render();
}

/* ---------- 页面框架 ---------- */
function mh(left, title, right, sub) {
  return '<div class="mhead">' + (left || '') + '<div class="mh-title">' + title + '</div>' + (sub ? '<div class="mh-sub">' + sub + '</div>' : '') + '<span class="sp"></span>' + (right || '') + '</div>';
}
function ib(act, icon, label, extra) {
  return '<button class="ib" data-act="' + act + '" aria-label="' + label + '"' + (extra || '') + '>' + ic(icon) + '</button>';
}
function menuBtn() {
  return '<button class="ib menu-narrow" data-act="open-drawer" aria-label="打开主机列表">' + ic('menu') + '</button>';
}
function screenHTML(entry) {
  switch (entry.name) {
    case 'addHost': return screenAddHost(entry);
    case 'rules': return screenRules(entry);
    case 'detail': return screenDetail(entry);
    case 'addIntranet': return screenAddIntranet();
    case 'keys': return screenKeys();
    case 'pubkey': return screenPubKey(entry);
    case 'settings': return screenSettings();
    case 'sessions': return screenSessions();
    default: return screenHome();
  }
}

/* ---------- 侧栏 ---------- */
function sideHTML(entry) {
  var picked = pickedHostIds();
  var running = S.tunnels.filter(function (t) { return t.status === 'up'; }).length;
  var h = '<aside class="side' + (UI.drawer ? ' open' : '') + '" id="side">';
  h += '<div class="side-head"><span class="logo"><img src="logo.png" alt=""></span><b>暗物质</b><span class="side-n">' + S.hosts.length + ' 台主机</span></div>';
  h += '<div class="side-stats">' + S.hosts.length + ' 台主机 · ' + totalTunnelCount() + ' 条隧道 · ' + running + ' 运行</div>';
  h += '<div class="side-scroll" data-scroll="side">';
  h += '<button class="sall' + (entry.name === 'home' && !hasPicked() ? ' on' : '') + '" data-act="go-home">' + ic('pulse') + '全部隧道<span class="n">' + totalTunnelCount() + '</span></button>';
  h += '<button class="sall' + (entry.name === 'sessions' ? ' on' : '') + '" data-act="go-sessions">' + ic('server') + '活动会话<span class="n">' + (S.sessions || []).length + '</span></button>';
  h += '<div class="side-sec"><span>主机</span><button class="tlink" data-act="add-host">' + ic('plus') + '添加主机</button></div>';
  if (!S.hosts.length) {
    h += '<div class="side-empty">还没有主机。点击上方「添加主机」，保存 SSH 连接信息后可在主机更多菜单中新建隧道。</div>';
  }
  if (intranetEnabled()) {
    var intranetOn = picked.indexOf(INTRANET_ID) >= 0;
    var icount = (S.intranet || []).length;
    h += '<div class="host-row' + (intranetOn ? ' on' : '') + '">';
    h += '<button class="host" data-act="host-tap" data-id="' + INTRANET_ID + '">';
    h += '<span class="h-ico">' + ic('globe') + '</span>';
    h += '<span class="h-main"><b>内网</b><small>' + (icount > 0 ? icount + ' 个网页服务' : '直接访问网页服务') + '</small></span>';
    h += '</button>';
    h += '<button class="host-more" data-act="host-menu" data-id="' + INTRANET_ID + '" aria-label="内网更多操作">' + ic('more') + '</button>';
    h += '</div>';
  }
  S.hosts.forEach(function (hs) {
    var n = S.tunnels.filter(function (t) { return t.hostId === hs.id; }).length;
    h += '<div class="host-row' + (picked.indexOf(hs.id) >= 0 ? ' on' : '') + '">';
    h += '<button class="host" data-act="host-tap" data-id="' + hs.id + '">';
    h += '<span class="h-ico">' + ic('server') + '<i class="dot' + (hs.up ? ' on' : '') + '"></i></span>';
    h += '<span class="h-main"><b>' + esc(hs.name) + '<em>' + authName(hs) + '</em></b><small>' + esc(hs.user) + '@' + esc(hs.addr) + ':' + hs.port + '</small></span>';
    if (hs.up) h += '<span class="h-off" style="color:var(--ok)">已连接</span>';
    else if (n > 0) h += '<span class="h-n" title="' + n + ' 条隧道">' + n + '</span><span class="h-off">未连接</span>';
    else h += '<span class="h-off">未连接</span>';
    h += '</button>';
    h += '<button class="host-more" data-act="host-menu" data-id="' + hs.id + '" aria-label="主机更多操作">' + ic('more') + '</button>';
    h += '</div>';
  });
  h += '</div>';
  h += '<div class="side-foot">';
  h += '<button class="d-item" data-act="go-keys">' + ic('key') + '密钥管理<span>' + allKeys().length + ' 把</span></button>';
  var updReady = !!(S.update && S.update.ready);
  h += '<button class="d-item" data-act="go-settings">' + ic('sliders') + '设置<span>外观 · ' + modeName(S.settings.themeMode) + '</span>' + (updReady ? '<i class="upd-dot" aria-label="有可用更新"></i>' : '') + '</button>';
  h += '</div></aside>';
  return h;
}

/* ---------- 首页 ---------- */
function tunnelMatchesSearch(t, q) {
  if (!q) return true;
  var hs = host(t.hostId);
  var fields = [t.name || '', tunnelDisplayName(t), t.web ? (t.web.title || '') : '', hs ? hs.name : '', hs ? hs.addr : '', hs ? hs.user : '', String(t.rp), String(t.lp), t.rhost || '', effectiveRemote(t)];
  for (var i = 0; i < fields.length; i++) {
    if (String(fields[i] || '').toLowerCase().indexOf(q) >= 0) return true;
  }
  return false;
}
function pickedHostIds() {
  return (UI.pickedHosts || []).filter(function (id) {
    if (id === INTRANET_ID) return intranetEnabled();
    return !!host(id);
  });
}
function pickedTunnelIds() {
  return (UI.pickedTunnels || []).filter(function (id) { return !!tun(id); });
}
function hasPicked() {
  return pickedHostIds().length > 0 || pickedTunnelIds().length > 0;
}
function togglePicked(arr, id) {
  var i = arr.indexOf(id);
  if (i >= 0) arr.splice(i, 1);
  else arr.push(id);
}
function pickTunnelText(t) {
  return tunnelTitle(t);
}
function pickTunnelState(t) {
  return t.status === 'down' ? '已断开' : t.status === 'off' ? '已停止' : '已连接';
}
function acCheckHTML(on) {
  return '<span class="ac-check" aria-hidden="true">' + (on ? ic('check') : '') + '</span>';
}
function acHostRowHTML(hs, on) {
  return '<button class="ac-row' + (on ? ' on' : '') + '" data-act="ac-toggle-host" data-id="' + esc(hs.id) + '" aria-pressed="' + (on ? 'true' : 'false') + '">' +
    acCheckHTML(on) +
    '<span class="ac-main"><span class="ac-line1"><b class="ac-name">' + esc(hs.name) + '</b>' +
    '<span class="ac-state' + (hs.up ? ' ok' : '') + '">' + (hs.up ? '已连接' : '未连接') + '</span></span>' +
    '<span class="ac-sub mono">' + esc(hs.user) + '@' + esc(hs.addr) + ':' + esc(hs.port) + '</span></span></button>';
}
function acIntranetRowHTML(on) {
  var n = (S.intranet || []).length;
  return '<button class="ac-row' + (on ? ' on' : '') + '" data-act="ac-toggle-host" data-id="' + INTRANET_ID + '" aria-pressed="' + (on ? 'true' : 'false') + '">' +
    acCheckHTML(on) +
    '<span class="ac-main"><span class="ac-line1"><b class="ac-name">内网</b>' +
    '<span class="ac-state">' + (n > 0 ? n + ' 个网页服务' : '直接访问网页服务') + '</span></span>' +
    '<span class="ac-sub">直接访问网页服务</span></span></button>';
}
function acTunnelRowHTML(t, on) {
  var hn = esc(hostName(t.hostId));
  var rem = effectiveRemote(t);
  var dn = tunnelDisplayName(t);
  var ports = '远程 :' + t.rp + ' → 本地 :' + t.lp;
  var title = dn || ports;
  var parts = [hn];
  if (dn) parts.push(esc(ports));
  if (rem !== '127.0.0.1') parts.push(esc(rem));
  parts.push(pickTunnelState(t));
  var sub = parts.join(' · ');
  return '<button class="ac-row' + (on ? ' on' : '') + '" data-act="ac-toggle-tunnel" data-id="' + esc(t.id) + '" aria-pressed="' + (on ? 'true' : 'false') + '">' +
    acCheckHTML(on) +
    '<span class="ac-main"><span class="ac-line1"><b class="ac-name' + (dn ? '' : ' mono') + '">' + esc(title) + '</b></span>' +
    '<span class="ac-sub">' + sub + '</span></span></button>';
}
function searchChipsHTML() {
  var hostIds = pickedHostIds();
  var tunnelIds = pickedTunnelIds();
  if (!hostIds.length && !tunnelIds.length) return '';
  var h = '<div class="ac-chips">';
  hostIds.forEach(function (id) {
    var text = hostLabel(id);
    h += '<span class="ac-chip"><span class="ac-chip-text">' + esc(text) + '</span>' +
      '<button class="ac-chip-x" data-act="ac-toggle-host" data-id="' + esc(id) + '" aria-label="取消选择 ' + esc(text) + '" title="取消选择">' + ic('close') + '</button></span>';
  });
  tunnelIds.forEach(function (id) {
    var text = pickTunnelText(tun(id));
    h += '<span class="ac-chip"><span class="ac-chip-text">' + esc(text) + '</span>' +
      '<button class="ac-chip-x" data-act="ac-toggle-tunnel" data-id="' + esc(id) + '" aria-label="取消选择 ' + esc(text) + '" title="取消选择">' + ic('close') + '</button></span>';
  });
  h += '<button class="ac-clear-sel" data-act="home-clear-selected" aria-label="清空已选" title="清空已选">清空已选</button>';
  h += '</div>';
  return h;
}
function searchDropdownHTML() {
  if (!UI.searchOpen) return '';
  var q = (UI.search || '').trim().toLowerCase();
  var hostIds = pickedHostIds();
  var tunnelIds = pickedTunnelIds();
  var h = '<div class="ac-panel">';
  if (!q) {
    h += '<div class="ac-title">已配置的主机</div>';
    if (!S.hosts.length && !intranetEnabled()) h += '<div class="ac-empty">还没有配置好的主机</div>';
    else {
      if (intranetEnabled()) h += acIntranetRowHTML(hostIds.indexOf(INTRANET_ID) >= 0);
      S.hosts.forEach(function (hs) { h += acHostRowHTML(hs, hostIds.indexOf(hs.id) >= 0); });
    }
  } else {
    h += '<div class="ac-title">相关隧道</div>';
    var matched = S.tunnels.filter(function (t) { return tunnelMatchesSearch(t, q); });
    if (!matched.length) h += '<div class="ac-empty">没有匹配的隧道</div>';
    else {
      matched.forEach(function (t) { h += acTunnelRowHTML(t, tunnelIds.indexOf(t.id) >= 0); });
    }
  }
  h += '</div>';
  return h;
}
function intranetMatchesSearch(s, q) {
  if (!q) return true;
  var fields = [s.name || '', s.host || '', String(s.port), s.title || '', intranetDisplayName(s)];
  if (s.sourceTunnelId) {
    var st = tun(s.sourceTunnelId);
    if (st) {
      fields.push(st.name || '');
      if (st.web) fields.push(st.web.title || '');
    }
  }
  for (var i = 0; i < fields.length; i++) {
    if (String(fields[i] || '').toLowerCase().indexOf(q) >= 0) return true;
  }
  return false;
}
function filterItems() {
  var f = UI.filter;
  var q = (UI.search || '').trim().toLowerCase();
  var pickedH = pickedHostIds();
  var pickedT = pickedTunnelIds();
  var anyPicked = pickedH.length > 0 || pickedT.length > 0;
  var out = [];
  S.tunnels.forEach(function (t) {
    if (!tunnelMatchesSearch(t, q)) return;
    if (anyPicked && pickedH.indexOf(t.hostId) < 0 && pickedT.indexOf(t.id) < 0) return;
    if (f === 'up' && t.status !== 'up') return;
    if (f === 'off' && t.status !== 'off') return;
    if (f === 'web' && !(t.status === 'up' && !!t.web)) return;
    out.push({ kind: 'tunnel', t: t });
  });
  intranetList().forEach(function (s) {
    if (!intranetMatchesSearch(s, q)) return;
    if (anyPicked && pickedH.indexOf(INTRANET_ID) < 0) return;
    if (f === 'up' || f === 'off') return;
    out.push({ kind: 'intranet', s: s });
  });
  return out;
}
function cardHTML(t) {
  var hs = host(t.hostId);
  var down = t.status === 'down';
  var off = t.status === 'off';
  var st = down
    ? '<span class="st warn"><i class="dot"></i>' + (t.retryEnabled ? '重连中 · 第 ' + Math.max(1, t.retries) + ' 次' : '已断开') + '</span>'
    : off
      ? '<span class="st off"><i class="dot"></i>已停止</span>'
      : '<span class="st"><i class="dot"></i>已连接</span>';
  var ms = '<span class="ms" data-ms="' + t.id + '">' + esc(msText(t)) + '</span>';
  var tag = down
    ? '<span class="tag warn">已断开</span>'
    : t.probe === 'pending'
      ? '<span class="tag">探测中</span>'
      : t.web
        ? '<span class="tag web">' + ic('globe') + '网页</span>'
        : '<span class="tag">TCP</span>';
  var quickIcon = t.status === 'up' ? 'stop' : 'play';
  var quickLabel = t.status === 'up' ? '停止隧道' : '启动隧道';
  var tnDisp = tunnelDisplayName(t);
  var nameLine = tnDisp ? '<div class="tname">' + esc(tnDisp) + '</div>' : '';
  return '<div class="card' + (down ? ' down' : '') + '" role="button" tabindex="0" data-act="open-tunnel" data-id="' + t.id + '">' +
    '<div class="t1">' + st + ms + '<span class="grow"></span>' + tag +
    '<button class="ib" style="width:32px;height:32px;border-radius:10px;background:var(--surface-2)" data-act="quick-toggle" data-id="' + t.id + '" aria-label="' + quickLabel + '" title="' + quickLabel + '">' + ic(quickIcon) + '</button></div>' +
    nameLine +
    '<div class="ports"><span class="pp"><em>远程</em><b>:' + t.rp + '</b></span><span class="to">' + ic('arrow') + '</span><span class="pp"><em>本地</em><b>:' + t.lp + '</b></span></div>' +
    '<div class="t3"><span class="who">' + esc(hs ? hs.name : '未知主机') + ' · ' + (t.lan ? '局域网可访问' : '仅本机访问') + '</span>' +
    '<span class="hbn">' + ic('pulse') + '<span data-hbs="' + t.id + '">' + esc(hbLeft(t)) + '</span></span></div>' +
    '<div class="hb"><i data-hb="' + t.id + '" style="width:' + (hbPct(t) * 100).toFixed(1) + '%"></i></div></div>';
}
function intranetCardHTML(s) {
  var dn = intranetDisplayName(s);
  return '<div class="card" role="button" tabindex="0" data-act="open-intranet" data-id="' + esc(s.id) + '">' +
    '<div class="t1"><span class="tag">内网</span><span class="tag web">' + ic('globe') + '网页</span><span class="grow"></span>' +
    '<button class="ib" style="width:32px;height:32px;border-radius:10px;background:var(--surface-2)" data-act="intranet-menu" data-id="' + esc(s.id) + '" aria-label="更多操作" title="更多操作">' + ic('more') + '</button></div>' +
    '<div class="iurl">' + esc(dn) + '</div>' +
    '<div class="t3"><span class="who mono">' + esc(intranetText(s)) + '</span></div>' +
    '</div>';
}
function screenHome() {
  var webs = websCount();
  var narrow = window.innerWidth <= 900;
  var left = narrow ? menuBtn() : '';
  var right = '<button class="btn sm" data-act="web-entry" aria-label="网页服务">' + ic('globe') + '网页 ' + webs + '</button>' +
    '<button class="ib" data-act="sheet-add" aria-label="添加主机">' + ic('plus') + '</button>';
  var h = mh(left, '隧道', right, filterItems().length + ' 条隧道 · ' + webs + ' 个网页服务');
  h += '<div class="mbody" data-scroll="main">';
  if (UI.intraSync && UI.intraSync.running) {
    h += '<div class="restore-banner"><span class="spin" style="width:16px;height:16px;flex:none" aria-hidden="true"></span>' +
      '<span class="rb-text">正在扫描内网网段，请稍候…</span></div>';
  } else if (UI.intraSyncBanner) {
    var irBanner = UI.intraSync && UI.intraSync.result;
    var canViewSync = !!(irBanner && irBanner.ok && intraSyncMatchedCount(irBanner) > 0);
    h += '<div class="restore-banner">' + ic('globe') + '<span class="rb-text">' + esc(UI.intraSyncBanner) + '</span>' +
      (canViewSync ? '<button class="rb-btn primary" data-act="intra-sync-result-open">查看</button>' : '') +
      '<button class="rb-btn' + (canViewSync ? '' : ' primary') + '" data-act="dismiss-intrasync-banner">好的</button></div>';
  }
  var allCount = S.tunnels.length + intranetList().length;
  if (!allCount) {
    var emptyTip = intranetEnabled()
      ? '添加主机后，可在侧边栏主机的「更多」菜单中新建隧道；<br>也可以在「内网」主机的「更多」菜单中添加或同步网页服务。'
      : '添加主机后，可在侧边栏主机的「更多」菜单中新建隧道，<br>远程服务就能在本地使用。';
    h += '<div class="empty tall"><div class="empty-ico"><img src="logo.png" alt=""></div><b>还没有隧道</b><p>' + emptyTip + '</p><button class="btn primary" data-act="add-host">添加主机</button></div>';
  } else {
    var lastUp = S.tunnels.filter(function (t) { return t.lastUp && t.status !== 'up'; }).length;
    if (lastUp > 0 && !UI.restoreDismissed) {
      h += '<div class="restore-banner">' + ic('refresh') + '<span class="rb-text">上次有 ' + lastUp + ' 条隧道在运行</span>' +
        '<button class="rb-btn" data-act="restore-ignore">忽略</button><button class="rb-btn primary" data-act="restore-go">恢复</button></div>';
    }
    var q = UI.search || '';
    var hasPickedNow = hasPicked();
    h += '<div class="home-search-area"><div class="searchbox" data-act="home-search-open"><span class="sb-ico">' + ic('search') + '</span>' +
      '<input id="home-search" data-search="1" type="text" value="' + esc(q) + '" placeholder="搜索隧道名、主机、端口或地址" autocomplete="off" spellcheck="false" aria-label="搜索隧道">' +
      ((q || hasPickedNow) ? '<button class="sb-clear" data-act="home-search-clear" aria-label="清除搜索">' + ic('close') + '</button>' : '') + '</div>';
    h += searchChipsHTML();
    h += searchDropdownHTML();
    h += '</div>';
    h += '<div class="filter-row"><div class="seg2" role="tablist" aria-label="筛选隧道">';
    var filters = [['all', '全部'], ['up', '已连接'], ['off', '已停止'], ['web', '网页']];
    filters.forEach(function (pair) {
      h += '<button class="' + (UI.filter === pair[0] ? 'on' : '') + '" data-act="set-filter" data-v="' + pair[0] + '">' + pair[1] + '</button>';
    });
    var items = filterItems();
    h += '</div><span class="cap">' + items.length + ' 条隧道</span></div>';
    var list = items;
    if (!list.length) {
      var filtered = !!q || UI.filter !== 'all' || hasPickedNow;
      h += '<div class="empty"><b>没有符合条件的隧道</b><p>' + (filtered ? '调整搜索词或筛选条件，或清除搜索/筛选。' : '添加一条新映射。') + '</p>' + (filtered ? '<button class="btn sm" data-act="home-clear-all">清除搜索与筛选</button>' : '') + '</div>';
    } else {
      h += '<div class="tgrid">' + list.map(function (it) { return it.kind === 'intranet' ? intranetCardHTML(it.s) : cardHTML(it.t); }).join('') + '</div>';
    }
    h += '<div class="hint" style="margin:14px 2px 0">带「网页」标签的隧道点开即用；其他服务请在本地通过 127.0.0.1:端口 连接。</div>';
    var rest = S.tunnels.filter(function (t) { return t.status !== 'up'; }).length;
    var startLabel = (rest === 1 && S.tunnels.length > 1) ? '启动其余 1 条' : '全部启动';
    if (S.tunnels.length) {
      h += '<div class="bottom-actions"><button class="btn" data-act="batch-stop">全部停止</button>' +
        '<button class="btn primary" data-act="batch-start">' + startLabel + '</button></div>';
    }
  }
  h += '</div>';
  if (allCount) {
    h += '<button class="float-web" id="floatWeb" aria-label="网页服务" style="' + (UI.floatSide === 'left' ? 'left:20px' : 'right:20px') + ';top:' + (UI.floatY * 100).toFixed(1) + '%">' +
      ic('globe') + '<span>网页服务</span><span class="fb-badge">' + webs + '</span></button>';
  }
  return h;
}

/* ---------- 添加/编辑主机 ---------- */
function newHostForm() {
  return { editingId: '', name: '', addr: '', port: '22', user: '', auth: 'password', pwd: '', keyId: '', showPwd: false, errors: {} };
}
function fieldRow(label, id, field, value, placeholder, type, error) {
  return '<div class="frow" style="flex-wrap:wrap"><label for="' + id + '">' + label + '</label>' +
    '<input id="' + id + '" data-field="' + field + '" type="' + (type || 'text') + '" value="' + esc(value) + '" placeholder="' + esc(placeholder) + '" autocomplete="off" spellcheck="false">' +
    (error ? '<div class="err" style="width:100%;padding-left:88px;margin:0">' + esc(error) + '</div>' : '') + '</div>';
}
function screenAddHost(entry) {
  var f = UI.form;
  var editing = !!(f && f.editingId);
  var h = mh(ib('back', 'back', '返回'), editing ? '编辑主机' : '添加主机');
  if (!f) {
    h += '<div class="mbody"><div class="empty"><p>正在读取主机信息…</p></div></div>';
    return h;
  }
  var e = f.errors || {};
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  h += '<div class="group">';
  h += fieldRow('名称', 'f-name', 'name', f.name, '备注名，例如 prod-server', 'text', e.name);
  h += fieldRow('地址', 'f-addr', 'addr', f.addr, 'IP 或域名', 'text', e.addr);
  h += fieldRow('端口', 'f-port', 'port', f.port, '22', 'number', e.port);
  h += fieldRow('用户名', 'f-user', 'user', f.user, '登录用户', 'text', e.user);
  h += '</div>';
  h += '<div class="sec">认证方式</div><div class="group">';
  h += '<div class="pad"><div class="seg2"><button class="' + (f.auth === 'password' ? 'on' : '') + '" data-act="auth" data-v="password">密码</button><button class="' + (f.auth === 'key' ? 'on' : '') + '" data-act="auth" data-v="key">密钥</button></div></div>';
  if (f.auth === 'password') {
    h += '<div class="frow" style="flex-wrap:wrap"><label for="f-pwd">密码</label>' +
      '<input id="f-pwd" data-field="pwd" type="' + (f.showPwd ? 'text' : 'password') + '" value="' + esc(f.pwd) + '" placeholder="登录密码" autocomplete="off">' +
      '<button class="ib sm" data-act="toggle-pwd" aria-label="' + (f.showPwd ? '隐藏密码' : '显示密码') + '" title="' + (f.showPwd ? '隐藏密码' : '显示密码') + '">' + ic(f.showPwd ? 'eyeoff' : 'eye') + '</button>' +
      (e.pwd ? '<div class="err" style="width:100%;padding-left:88px;margin:0">' + esc(e.pwd) + '</div>' : '') + '</div>';
  } else {
    var k = key(f.keyId);
    h += '<button class="frow link" data-act="open-sheet-keys"><span class="lb">密钥</span><span class="tx"><span class="val">' + (k ? esc(k.name) : '未选择密钥') + '</span><span class="sub">' + (k ? keyMeta(k) + ' · ' + k.origin : '点此选择') + '</span></span><span class="chev">' + ic('chevr') + '</span></button>';
    if (e.keyId) h += '<div class="err" style="padding:0 16px 8px;margin:0">' + esc(e.keyId) + '</div>';
    h += '<button class="frow link" data-act="open-sheet-newkey"><span class="ic">' + ic('plus') + '</span><span class="tx">创建 RSA 密钥对</span></button>';
    h += '<button class="frow link" data-act="open-sheet-import"><span class="ic">' + ic('up') + '</span><span class="tx">导入已有私钥</span></button>';
  }
  h += '</div>';
  h += '<div class="hint">' + (f.auth === 'key' ? '密钥登录需要先把公钥添加到远程主机的 ~/.ssh/authorized_keys。' : '密码加密保存在系统凭据库内，连接时用于 SSH 登录。') + '</div>';
  if (editing) h += '<div class="hint">保存后返回上一页；如主机已连接，将断开并需要重新连接。</div>';
  else h += '<div class="hint">保存后可在侧边栏主机的更多菜单中新建隧道。</div>';
  if (e.general) h += '<div class="err">' + esc(e.general) + '</div>';
  h += '</div></div>';
  h += '<div class="mfoot"><div class="inner"><button class="btn primary" data-act="submit-host" data-editing="' + (editing ? '1' : '') + '">保存</button></div></div>';
  return h;
}

/* ---------- 添加内网网页 ---------- */
function defaultIntra() {
  return { name: '', host: '', port: '', err: '', errs: {}, busy: false };
}
function screenAddIntranet() {
  var f = UI.intra || defaultIntra();
  var e = f.errs || {};
  var h = mh(ib('back', 'back', '返回'), '添加内网网页');
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  h += '<div class="group wide">';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="i-name">服务名</label><input id="i-name" data-intra="name" value="' + esc(f.name || '') + '" placeholder="选填，留空时显示网页标题" autocomplete="off" spellcheck="false"></div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="i-host">远程主机 IP</label><input id="i-host" data-intra="host" value="' + esc(f.host) + '" placeholder="IP 或域名，例如 192.168.1.10" autocomplete="off" spellcheck="false">' +
    (e.host ? '<div class="err" style="width:100%;padding-left:116px;margin:0">' + esc(e.host) + '</div>' : '') + '</div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="i-port">端口</label><input id="i-port" data-intra="port" type="number" value="' + esc(f.port) + '" placeholder="服务端口，例如 8080">' +
    (e.port ? '<div class="err" style="width:100%;padding-left:116px;margin:0">' + esc(e.port) + '</div>' : '') + '</div>';
  h += '</div>';
  h += '<div class="hint">内网模式不经过 SSH 隧道，直接访问该地址；只有探测到网页服务才会创建。</div>';
  if (f.err) h += '<div class="err">' + esc(f.err) + '</div>';
  h += '</div></div>';
  h += '<div class="mfoot"><div class="inner"><button class="btn primary" data-act="submit-intranet"' + (f.busy ? ' disabled' : '') + '>' + (f.busy ? '正在探测…' : '探测并添加') + '</button></div></div>';
  return h;
}

/* ---------- 映射规则 ---------- */
function defaultRules(hostId) {
  return { hostId: hostId, name: '', rhost: '', rp: '', lp: '', lan: !!S.settings.defaultLan, err: '', errs: {}, note: '' };
}
var SERVICE_TEMPLATES = [
  ['MySQL', 3306], ['PostgreSQL', 5432], ['Redis', 6379], ['MongoDB', 27017], ['Web', 8080]
];
function mapHTML() {
  var f = UI.rules;
  var hs = host(f.hostId);
  var rp = (f.rp || '').trim() || '—';
  var lp = (f.lp || '').trim() || (f.rp || '').trim() || '—';
  var remoteAddr = (f.rhost || '').trim() || '127.0.0.1';
  return '<div class="map"><div class="end"><small>本机</small><b class="mono">:' + esc(lp) + '</b><small>' + (f.lan ? '0.0.0.0 · 局域网 ' + esc(S.meta.lanIp) : '127.0.0.1') + '</small></div>' +
    '<div class="mid"><span>SSH 隧道</span><i></i></div>' +
    '<div class="end r"><small>远程主机</small><b class="mono">:' + esc(rp) + '</b><small>' + esc(remoteAddr) + '</small></div></div>';
}
function lanHint() {
  var f = UI.rules;
  var lp = (f.lp || '').trim() || (f.rp || '').trim() || '端口';
  return f.lan ? ('局域网设备可通过 ' + S.meta.lanIp + ':' + lp + ' 访问') : ('仅本机可通过 127.0.0.1:' + lp + ' 访问');
}
function updateMap() {
  var el = document.getElementById('map');
  if (el) el.innerHTML = mapHTML();
  var lh = document.getElementById('lanHint');
  if (lh) lh.textContent = lanHint();
}
function screenRules(entry) {
  var hs = host(entry.hostId);
  var h = mh(ib('back', 'back', '返回'), hs ? esc(hs.name) : '映射规则');
  if (!hs) {
    return h + '<div class="mbody"><div class="empty"><b>主机不存在</b><p>主机不存在，请返回重新添加。</p><button class="btn primary" data-act="go-home">返回隧道列表</button></div></div>';
  }
  var f = UI.rules;
  if (f.hostId !== hs.id) { UI.rules = defaultRules(hs.id); f = UI.rules; }
  var mine = S.tunnels.filter(function (t) { return t.hostId === hs.id; });
  var k = hs.auth === 'key' ? key(hs.keyId) : null;
  var right = (hs.up ? '<span class="st"><i class="dot"></i>已连接</span>' : '<span class="st warn"><i class="dot"></i>未连接</span>') + '<span class="mh-mono mono">' + esc(hs.user) + '@' + esc(hs.addr) + ':' + hs.port + '</span>';
  h += '<div class="mbody" data-scroll="main"><div class="cols2">';
  h += '<div>';
  h += '<div class="sec first">已有映射</div>';
  if (mine.length) {
    h += '<div class="group">';
    mine.forEach(function (t) {
      var tag = t.probe === 'pending' ? '<span class="tag">探测中</span>' : t.web ? '<span class="tag web">' + ic('globe') + '网页</span>' : '<span class="tag">TCP</span>';
      h += '<button class="frow link" data-act="open-tunnel" data-id="' + t.id + '"><span class="tx mono">远程 :' + t.rp + ' → 本地 :' + t.lp + '</span>' + tag + '<span class="chev">' + ic('chevr') + '</span></button>';
    });
    h += '</div>';
  } else {
    h += '<div class="group"><div class="frow"><span class="tx" style="color:var(--text-3)">这台主机还没有映射</span></div></div>';
  }
  h += '<div class="sec">新建映射</div><div class="group wide">';
  h += '<div class="tpl-block"><div class="tpl-label">常见服务模板</div><div class="chips">';
  SERVICE_TEMPLATES.forEach(function (tp) {
    h += '<button class="chip" data-act="apply-template" data-v="' + tp[1] + '">' + tp[0] + ' ' + tp[1] + '</button>';
  });
  h += '</div><div class="tpl-note">常用端口：22 SSH · 80/443 网页 · 3306 MySQL · 5432 PostgreSQL · 6379 Redis · 27017 MongoDB · 8080 常用网页或代理</div></div>';
  h += '<div class="frow tpl-paste" style="justify-content:flex-start"><button class="btn sm" data-act="open-ssh-paste" style="margin-left:116px">' + ic('paste') + '粘贴 ssh -L 命令</button></div>';
  if (f.note) h += '<div class="msg-box neutral" style="margin:0 16px 14px">' + esc(f.note) + '</div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="f-tun-name">隧道名</label><input id="f-tun-name" data-field="name" value="' + esc(f.name || '') + '" placeholder="选填，给这条隧道起个好记的名字" autocomplete="off" spellcheck="false"></div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="f-rhost">远程主机 IP</label><input id="f-rhost" data-field="rhost" value="' + esc(f.rhost) + '" placeholder="留空为 127.0.0.1" autocomplete="off" spellcheck="false">' + (f.errs.rhost ? '<div class="err" style="width:100%;padding-left:116px;margin:0">' + esc(f.errs.rhost) + '</div>' : '') + '</div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="f-rp">远程主机端口</label><input id="f-rp" data-field="rp" type="number" value="' + esc(f.rp) + '" placeholder="远程服务监听的端口"><div class="err" style="width:100%;padding-left:116px;margin:0;' + (f.errs.rp ? '' : 'display:none') + '" data-err="rp">' + esc(f.errs.rp || '') + '</div></div>';
  h += '<div class="frow" style="flex-wrap:wrap"><label for="f-lp">本地主机端口</label><input id="f-lp" data-field="lp" type="number" value="' + esc(f.lp) + '" placeholder="留空则与远程一致"><div class="err" style="width:100%;padding-left:116px;margin:0;' + (f.errs.lp ? '' : 'display:none') + '" data-err="lp">' + esc(f.errs.lp || '') + '</div></div>';
  h += '<div class="frow"><span class="lb">允许局域网访问</span><span class="tx"><span class="val" id="lanVal">' + (f.lan ? '已开启' : '已关闭') + '</span><span class="sub" id="lanHint">' + esc(lanHint()) + '</span></span><button class="switch" role="switch" aria-checked="' + (f.lan ? 'true' : 'false') + '" data-act="toggle-lan" aria-label="允许局域网访问"></button></div>';
  h += '</div>';
  if (f.err) h += '<div class="err">' + esc(f.err) + '</div>';
  h += '<div class="frow" style="min-height:0;padding-top:2px"><span class="tx mode-note">仅支持本地转发（-L）：本机端口 → SSH 隧道 → 远程主机端口</span></div>';
  h += '<div class="hint">保存后立即开启隧道，并每 ' + hbSeconds() + ' 秒发送一次心跳；首次心跳会探测该端口是否为网页服务。</div>';
  h += '</div>';
  h += '<div><div class="sec first">映射示意</div><div id="map">' + mapHTML() + '</div><div class="sec">连接信息</div><div class="group"><div class="kv"><label>主机</label><span class="mono">' + esc(hs.addr) + ':' + hs.port + '</span></div><div class="kv"><label>用户</label><span class="mono">' + esc(hs.user) + '</span></div><div class="kv"><label>认证</label><span>' + authName(hs) + (k ? ' · ' + keyMeta(k) : '') + (k ? ' · ' + esc(k.name) : '') + '</span></div></div></div>';
  h += '</div></div>';
  h += '<div class="mfoot"><div class="inner wide"><button class="btn primary" data-act="save-rule">保存并开启隧道</button></div></div>';
  return h;
}

/* ---------- 活动会话 ---------- */
function screenSessions() {
  var narrow = window.innerWidth <= 900;
  var left = narrow ? menuBtn() : '';
  var list = S.sessions || [];
  var h = mh(left + ib('back', 'back', '返回'), '活动会话', '', list.length + ' 个');
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  if (!list.length) {
    h += '<div class="empty tall"><div class="empty-ico">' + ic('server') + '</div><b>没有活动会话</b><p>启动隧道后，SSH 控制会话会显示在这里。</p></div>';
  } else {
    list.forEach(function (s) {
      var hs = host(s.hostId);
      var name = s.hostName || (hs ? hs.name : '未知主机');
      var addr = (s.user || (hs ? hs.user : '')) + '@' + (s.addr || (hs ? hs.addr : '')) + ':' + (s.port || (hs ? hs.port : 22));
      h += '<div class="group sess-card">';
      h += '<div class="sess-top"><span class="sess-ico">' + ic('server') + '</span><div class="sess-main"><b>' + esc(name) + '</b><small class="mono">' + esc(addr) + '</small></div>' +
        '<span class="st"><i class="dot"></i>已连接</span></div>';
      h += '<div class="sess-meta">';
      h += '<div class="sess-kv"><em>运行中</em><span data-sess-tc="' + esc(s.hostId) + '">' + (s.tunnelCount || 0) + ' 条运行中</span></div>';
      h += '<div class="sess-kv"><em>时长</em><span data-sess-up="' + esc(s.hostId) + '">会话时长 ' + esc(sessUptimeText(s)) + '</span></div>';
      h += '<div class="sess-kv"><em>流量</em><span class="mono" data-sess-tr="' + esc(s.hostId) + '">' + esc(sessTrafficText(s)) + '</span></div>';
      h += '</div>';
      h += '<div class="sess-foot"><button class="btn sm danger" data-act="disconnect-session" data-id="' + esc(s.hostId) + '">' + ic('stop') + '断开会话</button></div>';
      h += '</div>';
    });
    h += '<div class="hint">断开会话会停止该主机所有隧道并关闭 SSH 控制会话，不会删除主机和映射；再次启动映射时会重新建立连接。</div>';
  }
  h += '</div></div>';
  return h;
}

/* ---------- 隧道详情 ---------- */
function screenDetail(entry) {
  var t = tun(entry.tunnelId);
  var h = '';
  if (!t) {
    return mh(ib('back', 'back', '返回'), '隧道详情') + '<div class="mbody"><div class="empty"><b>映射不存在</b><p>该映射可能已被删除。</p><button class="btn primary" data-act="go-home">返回隧道列表</button></div></div>';
  }
  var hs = host(t.hostId) || { name: '未知主机', addr: '', user: '', port: 22, hostKeyFingerprint: '' };
  var down = t.status === 'down';
  var off = t.status === 'off';
  var st = down
    ? '<span class="st warn"><i class="dot"></i>' + (t.retryEnabled ? '重连中 · 第 ' + Math.max(1, t.retries) + ' 次' : '已断开') + '</span>'
    : off ? '<span class="st off"><i class="dot"></i>已停止</span>' : '<span class="st"><i class="dot"></i>已连接</span>';
  h += mh(ib('back', 'back', '返回'), '隧道详情', ib('open-tunnel-more', 'more', '更多操作', ' data-id="' + t.id + '"'));
  h += '<div class="mbody" data-scroll="main"><div class="cols2"><div>';
  var heroTitle = tunnelDisplayName(t);
  h += '<div class="hero">' + st + (heroTitle ? '<div class="hero-name">' + esc(heroTitle) + '</div>' : '') + '<div class="hero-ports mono">远程 :' + t.rp + ' → 本地 :' + t.lp + '</div><div class="hero-sub">' + esc(hs.name) + (effectiveRemote(t) !== '127.0.0.1' ? ' · ' + esc(effectiveRemote(t)) : '') + ' · <span data-hero-sub="' + t.id + '">' + esc(heroSub(t)) + '</span></div>';
  if (t.lastError && t.status !== 'up') h += '<div class="msg-box">失败原因：' + esc(t.lastError) + '</div>';
  h += '</div>';
  h += '<div class="group"><div class="hbcard"><div class="ring"><svg viewBox="0 0 64 64"><circle class="tr" cx="32" cy="32" r="22"/><circle class="pr" cx="32" cy="32" r="22" data-ring="' + t.id + '" style="stroke-dashoffset:' + (RING * (1 - hbPct(t))).toFixed(1) + '"/></svg><span class="mono" data-hbs="' + t.id + '">' + esc(hbLeft(t)) + '</span></div>' +
    '<div><b>每 ' + hbSeconds() + ' 秒发送一次心跳</b><small data-hb1="' + t.id + '">' + esc(hb1Text(t)) + '</small><small data-hb2="' + t.id + '">' + esc(hb2Text(t)) + '</small></div></div></div>';
  h += '<div class="group wide"><div class="frow"><span class="lb">断开后自动重连</span><span class="tx"><span class="val">' + (t.retryEnabled ? '已开启' : '已关闭') + '</span><span class="sub">已自动重连 ' + t.reconnected + ' 次 · 间隔 2 / 4 / 8 秒</span></span><button class="switch" role="switch" aria-checked="' + (t.retryEnabled ? 'true' : 'false') + '" data-act="toggle-retry" data-id="' + t.id + '" aria-label="断开后自动重连"></button></div>';
  h += '<button class="frow link" data-act="beat-now" data-id="' + t.id + '"' + (t.status === 'up' ? '' : ' disabled') + '><span class="ic">' + ic('pulse') + '</span><span class="tx" style="' + (t.status === 'up' ? '' : 'color:var(--text-3)') + '">立即发送心跳</span></button>';
  if (t.status !== 'up') h += '<div class="hint" style="margin:0;padding:0 16px 12px">隧道运行中才能发送心跳</div>';
  h += '</div>';
  if (t.status === 'up' && t.web) {
    h += '<button class="btn primary block" style="margin-bottom:16px" data-act="open-tunnel" data-id="' + t.id + '">' + ic('ext') + '在系统浏览器中打开 ' + esc(tunnelDisplayName(t) || t.web.title) + '</button>';
  }
  h += '</div><div>';
  h += '<div class="sec first">映射</div><div class="group">';
  h += '<div class="kv click" data-act="copy-addr" data-kind="local" data-id="' + t.id + '" role="button" tabindex="0"><label>本地</label><span class="mono">127.0.0.1:' + t.lp + '</span><span class="kv-copy">' + ic('copy') + '</span></div>';
  if (t.lan) h += '<div class="kv click" data-act="copy-addr" data-kind="lan" data-id="' + t.id + '" role="button" tabindex="0"><label>局域网</label><span class="mono">' + esc(S.meta.lanIp) + ':' + t.lp + '</span><span class="kv-copy">' + ic('copy') + '</span></div>';
  h += '<div class="kv click" data-act="copy-addr" data-kind="remote" data-id="' + t.id + '" role="button" tabindex="0"><label>远程</label><span class="mono">' + esc(effectiveRemote(t)) + ':' + t.rp + '</span><span class="kv-copy">' + ic('copy') + '</span></div>';
  h += '<div class="kv"><label>SSH</label><span class="mono">' + esc(hs.user) + '@' + esc(hs.addr) + ':' + hs.port + '</span></div>';
  var fp = hs.hostKeyFingerprint;
  h += '<div class="kv-note"><small>主机密钥指纹</small><span class="mono">' + (fp ? 'SHA256:' + esc(fmtFingerprint(fp)) : '尚未信任此主机（首次连接时确认指纹）') + '</span></div>';
  h += '</div><div class="sec">操作</div><div class="group">';
  var mainLabel = t.status === 'up' ? '停止隧道' : (t.status === 'down' ? '立即重连' : '启动隧道');
  var mainIcon = t.status === 'up' ? 'stop' : 'play';
  h += '<button class="frow link" data-act="rename-tunnel-open" data-id="' + t.id + '"><span class="ic">' + ic('pen') + '</span><span class="tx">修改隧道名' + (t.name ? '<span class="sub">' + esc(t.name) + '</span>' : '') + '</span></button>';
  h += '<button class="frow link" data-act="toggle-tunnel" data-id="' + t.id + '"><span class="ic">' + ic(mainIcon) + '</span><span class="tx">' + mainLabel + '</span></button>';
  h += '<button class="frow link danger" data-act="del-tunnel-open" data-id="' + t.id + '"><span class="ic">' + ic('trash') + '</span><span class="tx">删除映射</span></button>';
  h += '</div>';
  var evs = tunnelEvents(t.id);
  h += '<div class="sec">事件记录</div><div class="group events">';
  if (!evs.length) {
    h += '<div class="frow"><span class="tx" style="color:var(--text-3)">暂无事件</span></div>';
  } else {
    for (var ei = evs.length - 1; ei >= 0; ei--) {
      h += '<div class="ev-row"><span class="ev-time mono">' + esc(evs[ei].time || '') + '</span><span class="ev-text">' + esc(evs[ei].text || '') + '</span></div>';
    }
  }
  h += '</div></div></div></div>';
  return h;
}

/* ---------- 密钥 ---------- */
function screenKeys() {
  var narrow = window.innerWidth <= 900;
  var left = narrow ? menuBtn() : '';
  var h = mh(left + ib('back', 'back', '返回'), '密钥管理');
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  h += '<div class="hint" style="margin:0 0 14px">把公钥添加到远程主机的 ~/.ssh/authorized_keys 后，即可用对应私钥登录。</div>';
  if (!allKeys().length) {
    h += '<div class="empty"><div class="empty-ico">' + ic('key') + '</div><b>还没有密钥</b><p>创建 RSA 密钥对，或导入已有私钥。</p>' +
      '<div class="row2" style="max-width:420px;margin:0 auto 6px"><button class="btn" data-act="open-sheet-import">导入私钥</button><button class="btn primary" data-act="open-sheet-newkey">创建密钥对</button></div>' +
      '<div class="hint">私钥加密保存在系统凭据库，不会离开设备。</div></div>';
  } else {
    h += '<div class="row2"><button class="btn" data-act="open-sheet-import">导入私钥</button><button class="btn primary" data-act="open-sheet-newkey">创建密钥对</button></div>';
    h += '<div class="kgrid">';
    S.keys.forEach(function (k) {
      h += '<button class="kcard" data-act="open-pubkey" data-id="' + k.id + '"><span class="ic">' + ic('key') + '</span><span class="km"><b>' + esc(k.name) + '</b><small>' + keyMeta(k) + ' · ' + esc(k.origin) + ' · ' + esc(k.date) + '</small></span><span class="chev">' + ic('chevr') + '</span></button>';
    });
    (S.defaultKeys || []).forEach(function (k) {
      h += '<button class="kcard" data-act="open-pubkey" data-id="' + k.id + '"><span class="ic">' + ic('key') + '</span><span class="km"><b>' + esc(k.name) + '</b><small>' + keyMeta(k) + ' · ' + esc(k.origin) + ' · ' + esc(k.date) + '</small></span><span class="chev">' + ic('chevr') + '</span></button>';
    });
    h += '</div>';
    if ((S.defaultKeys || []).length > 0) h += '<div class="hint" style="margin-top:16px">已从 ~/.ssh 读取默认密钥，只读使用，不会复制或修改原文件。</div>';
    h += '<div class="hint" style="margin-top:16px">私钥加密保存在系统凭据库，不会离开设备。</div>';
  }
  h += '</div></div>';
  return h;
}
function screenPubKey(entry) {
  var k = key(entry.keyId);
  var h = mh(ib('back', 'back', '返回'), '公钥');
  if (!k) {
    return h + '<div class="mbody"><div class="empty"><b>密钥不存在</b><p>该密钥可能已被删除。</p><button class="btn primary" data-act="open-keys">返回密钥管理</button></div></div>';
  }
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  h += '<div class="pk-head"><div class="pk-name">' + esc(k.name) + '</div><div class="pk-meta">' + keyMeta(k) + ' · ' + esc(k.origin) + ' · ' + esc(k.date) + '</div></div>';
  h += '<div class="keybox mono">' + esc(k.publicKey) + '</div>';
  h += '<button class="btn primary block" style="margin-bottom:16px" data-act="copy-pub" data-id="' + k.id + '">' + ic('copy') + '复制公钥</button>';
  h += '<div class="hint">把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。</div>';
  h += '<div class="sec">指纹</div><div class="group"><div class="kv"><label>指纹</label><span class="mono" style="word-break:break-all">SHA256: ' + esc(fmtFingerprint(k.fingerprint)) + '</span></div></div>';
  if (k.origin === '默认密钥') {
    if (k.path) h += '<div class="sec">文件</div><div class="group"><div class="kv"><label>文件路径</label><span class="mono" style="word-break:break-all">' + esc(k.path) + '</span></div></div>';
    h += '<div class="hint">默认密钥由 ~/.ssh 管理，应用内不可导出或删除。</div>';
  } else {
    h += '<div class="sec">操作</div><div class="group"><button class="frow link" data-act="export-key-open" data-id="' + k.id + '"><span class="ic">' + ic('down') + '</span><span class="tx">导出私钥</span></button><button class="frow link danger" data-act="del-key-open" data-id="' + k.id + '"><span class="ic">' + ic('trash') + '</span><span class="tx">删除密钥</span></button></div>';
  }
  h += '</div></div>';
  return h;
}

/* ---------- 设置 ---------- */
function updateSectionHTML() {
  var u = normalizeUpdate(S.update);
  var cur = u.currentVersion || (S.meta && S.meta.version) || APP_VERSION;
  var busy = !!(u.checking || u.downloading || u.installing);
  var h = '<div class="sec">更新</div><div class="group">';
  if (u.ready) {
    var readySub = u.installing ? '正在安装更新…' : '已下载完成，点击立即更新';
    h += '<div class="frow"><span class="tx"><span class="val">发现新版本 v' + esc(u.version || '') + '</span><span class="sub">' + readySub + '</span></span>' +
      '<button class="btn sm primary" data-act="install-update"' + (busy ? ' disabled' : '') + '>' + (u.installing ? '安装中…' : '立即更新') + '</button></div>';
  }
  var status = '';
  if (u.checking) status = '正在检查…';
  else if (u.downloading) status = '正在下载更新…';
  else if (u.installing) status = '正在安装更新…';
  else if (u.error) status = u.error;
  h += '<div class="frow"><span class="tx"><span class="val">当前版本 v' + esc(cur) + '</span>' +
    (status ? '<span class="sub">' + esc(status) + '</span>' : '') + '</span>' +
    '<button class="btn sm" data-act="check-update"' + (busy ? ' disabled' : '') + '>检查更新</button></div>';
  h += '</div>';
  if (u.ready && u.notes) h += '<div class="hint upd-notes">' + esc(u.notes) + '</div>';
  return h;
}
function screenSettings() {
  var narrow = window.innerWidth <= 900;
  var left = narrow ? menuBtn() : '';
  var h = mh(left + ib('back', 'back', '返回'), '设置');
  h += '<div class="mbody" data-scroll="main"><div class="narrow">';
  h += '<div class="sec first">外观</div><div class="group">';
  var rows = [
    ['system', '跟随系统', '当前：' + (effectiveTheme() === 'dark' ? '黑夜' : '白天'), 'sys'],
    ['light', '白天', '浅色主题', 'day'],
    ['dark', '黑夜', '深色主题', 'night']
  ];
  rows.forEach(function (r) {
    h += '<button class="pick' + (S.settings.themeMode === r[0] ? ' on' : '') + '" data-act="set-theme" data-v="' + r[0] + '"><span class="radio"></span><span><b>' + r[1] + '</b><small>' + r[2] + '</small></span><span class="sw ' + r[3] + '"></span></button>';
  });
  h += '</div><div class="hint">默认跟随系统：系统切换到深色模式后，应用自动变为黑夜主题。手动选择后不再跟随系统。</div>';
  h += '<div class="sec">连接</div><div class="group">';
  h += '<div class="pad"><div style="margin-bottom:10px"><div style="font-size:15px;font-weight:500">心跳间隔</div><div style="font-size:12px;color:var(--text-3);margin-top:2px">隧道连接期间每隔这么久发送一次心跳，并顺带探测服务类型</div></div><div class="seg2">';
  HB_OPTIONS.forEach(function (n) {
    h += '<button class="' + (S.settings.hbSeconds === n ? 'on' : '') + '" data-act="set-hb" data-v="' + n + '">' + n + ' 秒</button>';
  });
  h += '</div></div>';
  h += '<div class="frow"><span class="tx"><span class="val">默认允许局域网访问</span><span class="sub">' + (S.settings.defaultLan ? '新建映射默认对局域网开放，可在映射里单独关闭' : '新建映射默认仅本机可访问，可在映射里单独开启') + '</span></span><button class="switch" role="switch" aria-checked="' + (S.settings.defaultLan ? 'true' : 'false') + '" data-act="toggle-default-lan" aria-label="新建映射默认局域网开放"></button></div>';
  h += '<div class="frow"><span class="tx"><span class="val">新隧道自动重连</span><span class="sub">连接意外断开后自动按 2 / 4 / 8 秒退避重连</span></span><button class="switch" role="switch" aria-checked="' + (S.settings.autoReconnect ? 'true' : 'false') + '" data-act="toggle-auto-reconnect" aria-label="新隧道自动重连"></button></div>';
  h += '<div class="frow"><span class="tx"><span class="val">启用内网模式</span><span class="sub">在侧边栏显示「内网」主机，直接访问内网网页服务，无需创建隧道</span></span><button class="switch" role="switch" aria-checked="' + (S.settings.intranetEnabled ? 'true' : 'false') + '" data-act="toggle-intranet" aria-label="启用内网模式"></button></div>';
  var idleMin = Number(S.settings.idleMinutes) || 0;
  var idleOn = idleMin > 0;
  var idleShown = UI.idleDraft != null ? UI.idleDraft : (idleOn ? String(idleMin) : '30');
  h += '<div class="frow"><span class="tx"><span class="val">空闲自动释放会话</span><span class="sub">' + (idleOn ? '主机没有运行中的隧道且空闲超过 ' + idleMin + ' 分钟后自动断开 SSH 会话' : '一直不释放') + '</span></span><button class="switch" role="switch" aria-checked="' + (idleOn ? 'true' : 'false') + '" data-act="toggle-idle-release" aria-label="空闲自动释放会话"></button></div>';
  if (idleOn) {
    h += '<div class="frow" style="flex-wrap:wrap"><label for="idle-min">空闲超过</label><input id="idle-min" data-idle="1" type="number" min="1" max="1440" value="' + esc(idleShown) + '" placeholder="30" style="max-width:120px"><span style="font-size:13px;color:var(--text-3)">分钟（1–1440）</span></div>';
    h += '<div class="hint" style="margin:0;padding:2px 16px 14px">「空闲」指该主机当前没有任何运行中的隧道；有隧道运行时不会释放会话。</div>';
  }
  h += '</div><div class="hint">「默认允许局域网访问」与「新隧道自动重连」只影响之后新建的映射，不会改动已有映射；已有隧道可在详情页单独调整自动重连。</div>';
  h += '<div class="sec">安全</div><div class="group"><div class="frow"><span class="tx"><span class="val" style="color:var(--danger)">清除所有凭据</span><span class="sub">删除已保存的主机密码与私钥，配置保留</span></span><button class="btn sm danger" data-act="open-clear-creds">清除</button></div></div>';
  h += '<div class="hint">主机密码与私钥保存在系统凭据库（Keychain）中，不会以明文写入应用数据文件。</div>';
  h += updateSectionHTML();
  h += '<div class="sec">密钥与关于</div><div class="group"><button class="frow link" data-act="open-keys-from-settings"><span class="ic">' + ic('key') + '</span><span class="tx">密钥管理</span><span class="sub" style="flex:none;margin:0">' + allKeys().length + ' 把</span><span class="chev">' + ic('chevr') + '</span></button></div>';
  h += '<div class="settings-about"><b>暗物质</b>版本 ' + esc(APP_VERSION) + ' · macOS（Intel）<br>远程服务本地访问与 SSH 隧道管理' +
    '<div class="about-more">更多平台请访问 <span class="about-link" role="link" tabindex="0" data-act="open-github" aria-label="在 GitHub 打开 larryluk/darkmatter"><svg viewBox="0 0 16 16" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0016 8c0-4.42-3.58-8-8-8z"/></svg><span>larryluk/darkmatter</span></span></div></div>';
  h += '</div></div>';
  return h;
}

/* ---------- 弹层 ---------- */
function sheetShell(title, sub, body) {
  return '<div class="scrim" data-act="close-sheet"></div><div class="sheet" role="dialog" aria-modal="true">' +
    '<h3>' + title + '</h3>' + (sub ? '<div class="sh-sub">' + sub + '</div>' : '') + body + '</div>';
}
function sheetHTML(sh) {
  if (!sh) return '';
  if (sh.kind === 'keys') {
    var b3 = '';
    if (!allKeys().length) {
      b3 += '<div class="group"><div class="frow"><span class="tx" style="color:var(--text-3)">还没有密钥，请先创建或导入</span></div></div>';
    } else {
      b3 += '<div class="group">';
      S.keys.forEach(function (k) {
        var on = UI.form && UI.form.keyId === k.id;
        b3 += '<button class="pick' + (on ? ' on' : '') + '" data-act="pick-key" data-id="' + k.id + '"><span class="radio"></span><span><b>' + esc(k.name) + '</b><small>' + keyMeta(k) + ' · ' + esc(k.origin) + '</small></span></button>';
      });
      (S.defaultKeys || []).forEach(function (k) {
        var on = UI.form && UI.form.keyId === k.id;
        b3 += '<button class="pick' + (on ? ' on' : '') + '" data-act="pick-key" data-id="' + k.id + '"><span class="radio"></span><span><b>' + esc(k.name) + '</b><small>' + keyMeta(k) + ' · ' + esc(k.origin) + '</small></span></button>';
      });
      b3 += '</div>';
    }
    b3 += '<div class="group"><button class="frow link" data-act="open-sheet-newkey"><span class="ic">' + ic('plus') + '</span><span class="tx">创建 RSA 密钥对</span></button>' +
      '<button class="frow link" data-act="open-sheet-import"><span class="ic">' + ic('up') + '</span><span class="tx">导入已有私钥</span></button></div>' +
      '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
    return sheetShell('选择密钥', '用私钥登录远程主机', b3);
  }
  if (sh.kind === 'newkey') {
    var kf = UI.keyForm;
    var b4 = '<div class="group"><div class="frow"><label for="nk-name">名称</label><input id="nk-name" data-nk="name" value="' + esc(kf.name) + '" placeholder="例如 id_rsa_work" autocomplete="off" spellcheck="false"></div>' +
      '<div class="frow"><span class="lb">长度</span><div class="seg2" style="flex:1">';
    [2048, 3072, 4096].forEach(function (b) {
      b4 += '<button class="' + (kf.bits === b ? 'on' : '') + '" data-act="nk-bits" data-v="' + b + '">' + b + '</button>';
    });
    b4 += '</div></div></div>';
    if (kf.err) b4 += '<div class="err" style="margin-top:10px">' + esc(kf.err) + '</div>';
    b4 += '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn primary" data-act="create-key"' + (kf.busy ? ' disabled' : '') + '>' + (kf.busy ? '创建中…' : '创建') + '</button></div>';
    return sheetShell('创建 RSA 密钥对', '私钥加密保存在系统凭据库，不会离开设备', b4);
  }
  if (sh.kind === 'importKey') {
    var im = UI.impForm;
    var b5 = '<div class="group"><div class="frow"><label for="im-name">名称</label><input id="im-name" data-im="name" value="' + esc(im.name) + '" placeholder="例如 id_rsa_backup" autocomplete="off" spellcheck="false"></div>' +
      '<div class="frow col"><label for="im-pem">私钥内容</label><textarea class="pem mono" id="im-pem" data-im="pem" placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false">' + esc(im.pem) + '</textarea></div></div>' +
      '<div class="group"><button class="frow link" data-act="pick-pem"><span class="ic">' + ic('up') + '</span><span class="tx">从文件选择私钥文件</span></button></div>';
    if (im.err) b5 += '<div class="err" style="margin-top:10px">' + esc(im.err) + '</div>';
    b5 += '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn primary" data-act="do-import"' + (im.busy ? ' disabled' : '') + '>' + (im.busy ? '导入中…' : '导入') + '</button></div>';
    return sheetShell('导入私钥', '粘贴或从文件选择 OpenSSH / PEM 格式的私钥', b5);
  }
  if (sh.kind === 'exportKey') {
    var k2 = key(sh.keyId);
    var b6 = '<div class="group"><div class="frow"><span class="tx"><b>' + esc(k2 ? k2.name : '') + '</b><span class="sub">' + keyMeta(k2) + ' · 明文 PEM</span></span></div></div>' +
      '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn primary" data-act="export-key-go" data-id="' + esc(sh.keyId) + '">导出</button></div>';
    return sheetShell('导出私钥？', '私钥将以明文 PEM 文件保存到你选择的位置，请妥善保管，不要分享给他人。', b6);
  }
  if (sh.kind === 'delKey') {
    var b7 = '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn danger" data-act="del-key-go" data-id="' + esc(sh.keyId) + '">删除</button></div>';
    return sheetShell('删除密钥？', '使用这把密钥的主机将无法再登录', b7);
  }
  if (sh.kind === 'hostMenu') {
    if (sh.hostId === INTRANET_ID) {
      var icountMenu = (S.intranet || []).length;
      var srun = !!(UI.intraSync && UI.intraSync.running);
      var bIntra = '<div class="group"><button class="frow link" data-act="sync-intranet-open"' + (srun ? ' disabled' : '') + '><span class="ic">' + ic('refresh') + '</span><span class="tx">同步网页服务</span></button>' +
        '<button class="frow link" data-act="open-add-intranet"><span class="ic">' + ic('plus') + '</span><span class="tx">添加网页服务</span></button></div>' +
        '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
      return sheetShell('内网', icountMenu > 0 ? icountMenu + ' 个网页服务' : '直接访问网页服务', bIntra);
    }
    var hs2 = host(sh.hostId);
    if (!hs2) return '';
    var b8 = '<div class="group"><button class="frow link" data-act="new-tunnel-host" data-id="' + hs2.id + '"><span class="ic">' + ic('pulse') + '</span><span class="tx">新建隧道</span></button>' +
      '<button class="frow link" data-act="edit-host" data-id="' + hs2.id + '"><span class="ic">' + ic('sliders') + '</span><span class="tx">编辑主机</span></button>' +
      '<button class="frow link danger" data-act="del-host-open" data-id="' + hs2.id + '"><span class="ic">' + ic('trash') + '</span><span class="tx">删除主机和映射</span></button></div>' +
      '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
    return sheetShell(esc(hs2.name), esc(hs2.addr) + ':' + hs2.port + ' · ' + (hs2.up ? '已连接' : '未连接'), b8);
  }
  if (sh.kind === 'intranetMenu') {
    var im1 = findIntranet(sh.intranetId);
    if (!im1) return '';
    var bim = '<div class="group"><button class="frow link danger" data-act="del-intranet-open" data-id="' + esc(im1.id) + '"><span class="ic">' + ic('trash') + '</span><span class="tx">删除</span></button></div>' +
      '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
    return sheetShell('内网网页', esc(intranetDisplayName(im1)) + ' · ' + esc(intranetText(im1)), bim);
  }
  if (sh.kind === 'delIntranet') {
    var im2 = findIntranet(sh.intranetId);
    if (!im2) return '';
    var bdel = '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn danger" data-act="del-intranet-go" data-id="' + esc(im2.id) + '">删除</button></div>';
    return sheetShell('删除内网网页？', '将删除 ' + esc(intranetDisplayName(im2)) + '（' + esc(intranetText(im2)) + '），且无法恢复', bdel);
  }
  if (sh.kind === 'syncResult') {
    var sr = (UI.intraSync && UI.intraSync.result) || null;
    var sbody = '';
    if (!sr) {
      sbody = '<div class="group"><div class="frow"><span class="tx" style="color:var(--text-2)">还没有同步结果</span></div></div>';
    } else if (!sr.ok) {
      sbody = '<div class="group"><div class="frow"><span class="tx">' + esc(sr.error || '同步失败，请重试') + '</span></div></div>';
    } else {
      var sm = sr.matched || [];
      if (!sm.length) {
        sbody = '<div class="group"><div class="frow"><span class="tx" style="color:var(--text-2)">未发现与已保存主机指纹一致的内网设备</span></div></div>';
      } else {
        sbody = '<div class="group">';
        sm.forEach(function (m) {
          var names = intraSyncNamesFor(sr, m.hostId);
          sbody += '<div class="frow"><span class="ic">' + ic('server') + '</span><span class="tx"><b>' + esc(m.hostName || '未知主机') + '</b>' +
            '<span class="sub">' + esc(intraSyncMatchSubtitle(m.ip, names)) + '</span></span></div>';
        });
        sbody += '</div>';
      }
    }
    sbody += '<div class="row2"><button class="btn" data-act="close-sheet">完成</button>' +
      '<button class="btn primary" data-act="intra-sync-again"' + ((UI.intraSync && UI.intraSync.running) ? ' disabled' : '') + '>重新同步</button></div>';
    return sheetShell('同步结果', esc((sr && sr.ok && sr.summary) || ''), sbody);
  }
  if (sh.kind === 'renameTunnel') {
    var t5 = tun(sh.tunnelId);
    if (!t5) return '';
    var draft5 = UI.renameDraft != null ? UI.renameDraft : (t5.name || '');
    var brt = '<div class="group"><div class="frow" style="flex-wrap:wrap"><label for="rt-name">隧道名</label><input id="rt-name" data-tr-name="1" value="' + esc(draft5) + '" placeholder="选填，给这条隧道起个好记的名字" autocomplete="off" spellcheck="false"></div></div>' +
      '<div class="hint" style="margin:-8px 4px 0">清空名字后恢复为未命名显示</div>' +
      '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn primary" data-act="rename-tunnel-save" data-id="' + esc(t5.id) + '">保存</button></div>';
    return sheetShell('修改隧道名', '', brt);
  }
  if (sh.kind === 'delHost') {
    var hs3 = host(sh.hostId);
    var n3 = S.tunnels.filter(function (t) { return t.hostId === sh.hostId; }).length;
    var msg3 = n3 > 0 ? '将同时删除该主机的所有映射（共 ' + n3 + ' 条），且无法恢复。' : '删除后无法恢复。';
    var b9 = '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn danger" data-act="del-host-go" data-id="' + esc(sh.hostId) + '">删除</button></div>';
    return sheetShell('删除主机？', msg3, b9);
  }
  if (sh.kind === 'delTunnel') {
    var t3 = tun(sh.tunnelId);
    if (!t3) return '';
    var msg4 = '远程 ' + effectiveRemote(t3) + ':' + t3.rp + ' → 本地 :' + t3.lp + ' 的映射将被删除，且无法恢复';
    var b10 = '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn danger" data-act="del-tunnel-go" data-id="' + t3.id + '">删除</button></div>';
    return sheetShell('删除映射？', msg4, b10);
  }
  if (sh.kind === 'tmore') {
    var t4 = tun(sh.tunnelId);
    if (!t4) return '';
    var label = t4.status === 'up' ? '停止隧道' : (t4.status === 'down' ? '立即重连' : '启动隧道');
    var icon = t4.status === 'up' ? 'stop' : 'play';
    var b11 = '<div class="group"><button class="frow link" data-act="toggle-tunnel" data-id="' + t4.id + '"><span class="ic">' + ic(icon) + '</span><span class="tx">' + label + '</span></button>' +
      '<button class="frow link danger" data-act="del-tunnel-open" data-id="' + t4.id + '"><span class="ic">' + ic('trash') + '</span><span class="tx">删除映射</span></button></div>' +
      '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
    return sheetShell('隧道操作', '', b11);
  }
  if (sh.kind === 'clearCreds') {
    var msg5 = '将删除 ' + S.hosts.length + ' 台主机的密码和 ' + S.keys.length + ' 把密钥的私钥，之后需要重新输入或导入。';
    var b12 = '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn danger" data-act="clear-creds-go">清除</button></div>';
    return sheetShell('清除所有凭据？', msg5, b12);
  }
  if (sh.kind === 'sshPaste') {
    var sp = UI.sshPaste || { text: '', err: '' };
    var bsp = '<div class="group"><div class="frow col"><label for="ssh-paste-text">ssh 命令</label>' +
      '<textarea class="pem mono" id="ssh-paste-text" data-ssh="1" placeholder="ssh -L 3306:127.0.0.1:3306 user@host" spellcheck="false">' + esc(sp.text) + '</textarea></div></div>';
    if (sp.err) bsp += '<div class="err" style="margin-top:10px">' + esc(sp.err) + '</div>';
    bsp += '<div class="hint" style="margin:10px 4px 0">支持 -L 本地转发，会自动识别 -p、-i、-l、-o 等参数；仅支持本地转发 -L。</div>';
    bsp += '<div class="row2"><button class="btn" data-act="close-sheet">取消</button><button class="btn primary" data-act="ssh-paste-parse">解析并填入</button></div>';
    return sheetShell('粘贴 ssh -L 命令', '粘贴完整的 ssh 命令，自动解析端口映射', bsp);
  }
  if (sh.kind === 'webservices') {
    var webs = connectedWebs();
    var intraWs = intranetList();
    var b13 = '';
    if (!webs.length && !intraWs.length) {
      b13 += '<div class="group"><div class="frow"><span class="tx" style="color:var(--text-3)">没有网页服务</span></div></div>';
    } else {
      b13 += '<div class="group">';
      webs.forEach(function (t) {
        b13 += '<button class="pick" data-act="open-web-by-id" data-id="' + t.id + '"><span class="ic" style="width:32px;height:32px;border-radius:10px;background:var(--surface-2);display:grid;place-items:center;color:var(--text-2)">' + ic('globe') + '</span><span><b>' + esc(tunnelDisplayName(t) || t.web.title) + '</b><small>' + esc(webUrl(t)) + ' · ' + esc(hostName(t.hostId)) + '</small></span><span class="chev" style="color:var(--text-3)">' + ic('ext') + '</span></button>';
      });
      intraWs.forEach(function (s) {
        b13 += '<button class="pick" data-act="open-intranet" data-id="' + esc(s.id) + '"><span class="ic" style="width:32px;height:32px;border-radius:10px;background:var(--surface-2);display:grid;place-items:center;color:var(--text-2)">' + ic('globe') + '</span><span><b>' + esc(intranetDisplayName(s)) + '</b><small>' + esc(intranetText(s)) + ' · 内网</small></span><span class="chev" style="color:var(--text-3)">' + ic('ext') + '</span></button>';
      });
      b13 += '</div>';
    }
    b13 += '<div class="hint" style="margin:0 0 12px">选择后将在系统默认浏览器中打开对应地址。</div>';
    b13 += '<div class="sheet-actions"><button class="btn block" data-act="close-sheet">取消</button></div>';
    return sheetShell('网页服务', '选择要在系统浏览器中打开的服务', b13);
  }
  return '';
}
function hostKeyHTML(p) {
  var mismatch = !!p.mismatch;
  var h = '<div class="scrim"></div><div class="hostkey" role="dialog" aria-modal="true">';
  h += '<div class="hk-ico' + (mismatch ? ' bad' : '') + '">' + ic('warn') + '</div>';
  h += '<h3>' + (mismatch ? '主机指纹已变更' : '确认主机指纹') + '</h3>';
  if (mismatch) {
    h += '<p class="hk-desc">主机「' + esc(p.hostName) + '」的密钥指纹与已信任的不同。若未经确认，可能存在中间人攻击，请先联系管理员核实。</p>';
    h += '<div class="hk-box"><small>已信任指纹</small><span class="mono">' + esc(p.oldFingerprint || '') + '</span></div>';
    h += '<div class="hk-box danger"><small>当前指纹</small><span class="mono">' + esc(p.fingerprint) + '</span></div>';
  } else {
    h += '<p class="hk-desc">首次连接主机「' + esc(p.hostName) + '」。请核对以下指纹，与服务器管理员确认一致后再信任。</p>';
    h += '<div class="hk-box"><small>SHA256 指纹</small><span class="mono">' + esc(p.fingerprint) + '</span></div>';
  }
  var dis = UI.hostKeyBusy ? ' disabled' : '';
  h += '<div class="row2"><button class="btn" data-act="hk-cancel"' + dis + '>取消</button><button class="btn ' + (mismatch ? 'danger' : 'primary') + '" data-act="hk-trust"' + dis + '>' + (mismatch ? '替换信任并继续' : '信任并继续') + '</button></div>';
  h += '</div>';
  return h;
}
function overlaysHTML() {
  var h = '';
  if (UI.sheet) h += sheetHTML(UI.sheet);
  if (UI.hostKey) h += hostKeyHTML(UI.hostKey);
  return h;
}

/* ---------- 原生事件 ---------- */
function onHostEdit(f) {
  if (!f) return;
  UI.sheet = null;
  UI.drawer = false;
  UI.form = {
    editingId: f.editingId || '', name: f.name || '', addr: f.addr || '', port: String(f.port || 22),
    user: f.user || '', auth: f.auth || 'password', pwd: f.password || '', keyId: f.keyId || '',
    showPwd: false, errors: {}
  };
  UI.stack.push({ name: 'addHost', editingId: f.editingId || '' });
  render();
}
function onPemPicked(r) {
  if (!r || r.cancelled) return;
  if (r.error) { showToast(r.error); return; }
  UI.impForm.pem = r.pem || '';
  if (!UI.impForm.name && r.name) UI.impForm.name = r.name;
  UI.impForm.err = '';
  showToast('已读取私钥文件');
  render();
}
window.dmReceive = function (ev) {
  if (!ev || !ev.type) return;
  if (ev.type === 'state') { onState(ev.state); return; }
  if (ev.type === 'updateState') { S.update = normalizeUpdate(ev.state); render(); return; }
  if (ev.type === 'toast') { showToast(ev.text || ''); return; }
  if (ev.type === 'systemTheme') { SYS.dark = !!ev.dark; applyTheme(); render(); return; }
  if (ev.type === 'hostKeyPrompt') { UI.hostKey = ev.prompt; UI.hostKeyBusy = false; render(); return; }
  if (ev.type === 'hostKeyResolved') { UI.hostKey = null; UI.hostKeyBusy = false; render(); return; }
  if (ev.type === 'connectState') { return; }
  if (ev.type === 'keyResult') {
    UI.keyForm.busy = false;
    UI.impForm.busy = false;
    var r = ev.result || {};
    if (r.ok) {
      UI.sheet = null;
      UI.keyForm.err = '';
      UI.impForm.err = '';
      if (currentEntry().name === 'addHost' && UI.form && r.keyId) UI.form.keyId = r.keyId;
    } else {
      if (UI.sheet && UI.sheet.kind === 'newkey') UI.keyForm.err = r.error || '密钥创建失败';
      if (UI.sheet && UI.sheet.kind === 'importKey') UI.impForm.err = r.error || '私钥导入失败';
    }
    render();
    return;
  }
  if (ev.type === 'hostEdit') { onHostEdit(ev.form); return; }
  if (ev.type === 'pemPicked') { onPemPicked(ev.result); return; }
  if (ev.type === 'tunnelAdded') {
    if (ev.ok) {
      UI.rules = defaultRules('');
      UI.stack = [];
    } else if (UI.rules) {
      UI.rules.err = ev.error || '保存失败，请重试';
    }
    render();
    return;
  }
  if (ev.type === 'intranetAdded') {
    if (ev.ok) {
      var svc = findIntranet(ev.id);
      UI.intra = defaultIntra();
      UI.stack = [];
      UI.drawer = false;
      UI.sheet = null;
      UI.pickedHosts = [INTRANET_ID];
      UI.pickedTunnels = [];
      UI.search = '';
      UI.filter = 'all';
      UI.searchOpen = false;
      showToast('已添加内网网页');
      render();
      if (svc) send('openExternal', { url: intranetUrl(svc) });
    } else {
      UI.intra.busy = false;
      UI.intra.err = ev.error || '添加失败，请重试';
      render();
    }
    return;
  }
  if (ev.type === 'intranetSync') {
    var ir = ev.result || { ok: false, error: '同步失败，请重试', matched: [], added: 0, updated: 0, discovered: 0 };
    UI.intraSync = { running: false, result: ir };
    UI.intraSyncBanner = intraSyncBannerText(ir);
    render();
    return;
  }
  if (ev.type === 'hostSaved') {
    if (ev.ok) {
      UI.form = null;
      UI.sheet = null;
      UI.drawer = false;
      if (ev.editing) {
        if (UI.stack.length) UI.stack.pop();
      } else {
        UI.stack = [];
      }
      render();
    } else {
      if (UI.form) {
        UI.form.saving = false;
        UI.form.errors = UI.form.errors || {};
        UI.form.errors.general = ev.error || '保存失败，请重试';
      }
      render();
    }
    return;
  }
};

/* ---------- 动作 ---------- */
function openAddHost() {
  UI.sheet = null;
  UI.drawer = false;
  UI.form = newHostForm();
  UI.stack.push({ name: 'addHost' });
  render();
}
function openRules(hostId) {
  UI.rules = defaultRules(hostId);
  UI.stack.push({ name: 'rules', hostId: hostId });
  UI.drawer = false;
  UI.sheet = null;
  render();
}
function submitIntranet() {
  var f = UI.intra || (UI.intra = defaultIntra());
  if (f.busy) return;
  var errs = {};
  var host = String(f.host || '').trim();
  var port = parsePortStrict(f.port);
  if (!host) errs.host = '请填写远程主机 IP';
  else if (host.indexOf('://') >= 0 || host.indexOf('/') >= 0 || host.indexOf(':') >= 0 || /\s/.test(host) || !isValidRemoteHost(host)) errs.host = '请输入有效的 IP 或域名';
  if (port === null) errs.port = '端口需为 1 到 65535 之间的整数';
  f.errs = errs;
  f.err = '';
  if (!errs.host && !errs.port) {
    var lower = host.toLowerCase();
    for (var i = 0; i < (S.intranet || []).length; i++) {
      if (String(S.intranet[i].host || '').toLowerCase() === lower && S.intranet[i].port === port) {
        f.err = '该内网地址已存在';
        break;
      }
    }
  }
  if (Object.keys(errs).length || f.err) {
    render();
    var fid = errs.host ? 'i-host' : errs.port ? 'i-port' : null;
    if (fid) setTimeout(function () { var el = document.getElementById(fid); if (el) el.focus(); }, 30);
    return;
  }
  f.busy = true;
  render();
  send('addIntranet', { host: host, port: port, name: String(f.name || '').trim() });
}
function submitHost() {
  var f = UI.form;
  if (!f) return;
  if (f.saving) return;
  var err = {};
  var name = f.name.trim();
  var addr = f.addr.trim();
  var user = f.user.trim();
  if (!name) err.name = '请填写名称';
  if (!addr) err.addr = '请填写主机地址';
  else if (!isValidRemoteHost(addr)) err.addr = '请输入有效的 IP 或域名';
  if (parsePortStrict(f.port) === null) err.port = '端口需为 1 到 65535 之间的整数';
  if (!user) err.user = '请填写用户名';
  if (f.auth === 'password' && !f.pwd) err.pwd = '请填写密码';
  if (f.auth === 'key' && !f.keyId) err.keyId = '请选择一把密钥';
  f.errors = err;
  var order = [['name', 'f-name'], ['addr', 'f-addr'], ['port', 'f-port'], ['user', 'f-user'], ['pwd', 'f-pwd']];
  var firstId = null;
  for (var i = 0; i < order.length; i++) {
    if (err[order[i][0]]) { firstId = order[i][1]; break; }
  }
  if (Object.keys(err).length) {
    render();
    if (firstId) setTimeout(function () { var el = document.getElementById(firstId); if (el) el.focus(); }, 30);
    return;
  }
  var port = parseInt(f.port, 10);
  f.saving = true;
  f.errors = {};
  var form = { editingId: f.editingId || null, name: name, addr: addr, port: port, user: user, auth: f.auth, password: f.auth === 'password' ? f.pwd : '', keyId: f.auth === 'key' ? f.keyId : '' };
  if (f.editingId) send('saveHostEdit', { form: form });
  else send('saveNewHost', { form: form });
  render();
}
function saveRule() {
  var f = UI.rules;
  if (!f || !f.hostId) return;
  var errs = {};
  var general = '';
  var rhost = f.rhost.trim();
  if (rhost && !isValidRemoteHost(rhost)) errs.rhost = '请输入有效的 IP 或域名，留空则为 127.0.0.1';
  var rp = parsePortStrict(f.rp);
  if (rp === null) errs.rp = '远程主机端口需在 1 到 65535 之间';
  var lpRaw = f.lp.trim();
  var lp = null;
  if (lpRaw === '') lp = rp;
  else {
    lp = parsePortStrict(lpRaw);
    if (lp === null) errs.lp = '本地主机端口需在 1 到 65535 之间';
  }
  if (rp !== null && lp !== null) {
    var local = null;
    for (var i = 0; i < S.tunnels.length; i++) {
      if (S.tunnels[i].lp === lp) { local = S.tunnels[i]; break; }
    }
    if (local) {
      general = '本地端口 ' + lp + ' 已被占用';
    } else {
      var eff = rhost || '127.0.0.1';
      for (var j = 0; j < S.tunnels.length; j++) {
        var t2 = S.tunnels[j];
        if (t2.hostId === f.hostId && ((t2.rhost || '').trim() || '127.0.0.1') === eff && t2.rp === rp) {
          general = '远程端口 ' + rp + ' 已有映射';
          break;
        }
      }
    }
  }
  f.errs = errs;
  f.err = general;
  if (Object.keys(errs).length || general) {
    render();
    var firstErr = errs.rhost ? 'f-rhost' : errs.rp ? 'f-rp' : errs.lp ? 'f-lp' : null;
    if (firstErr) setTimeout(function () { var el = document.getElementById(firstErr); if (el) el.focus(); }, 30);
    return;
  }
  send('addTunnel', { hostId: f.hostId, name: (f.name || '').trim(), rhost: rhost, rp: rp, lp: lp, lan: !!f.lan });
}
function back() {
  if (UI.stack.length) UI.stack.pop();
  UI.sheet = null;
  render();
}
function goHome() {
  UI.stack = [];
  UI.drawer = false;
  UI.sheet = null;
  UI.pickedHosts = [];
  UI.pickedTunnels = [];
  render();
}
function openSheetNewKey() {
  UI.keyForm = { name: '', bits: 3072, busy: false, err: '' };
  UI.sheet = { kind: 'newkey' };
  render();
}
function openSheetImport() {
  UI.impForm = { name: '', pem: '', busy: false, err: '' };
  UI.sheet = { kind: 'importKey' };
  render();
}
function handleAct(act, el) {
  var id = el.getAttribute('data-id') || '';
  var v = el.getAttribute('data-v') || '';
  var entry = currentEntry();
  switch (act) {
    case 'open-drawer': UI.drawer = true; render(); break;
    case 'close-drawer': UI.drawer = false; render(); break;
    case 'go-home': goHome(); break;
    case 'back': back(); break;
    case 'sheet-add': openAddHost(); break;
    case 'close-sheet': UI.sheet = null; render(); break;
    case 'add-host': UI.sheet = null; UI.drawer = false; openAddHost(); break;
    case 'host-tap': {
      if (id === INTRANET_ID && !intranetEnabled()) break;
      if (id !== INTRANET_ID && !host(id)) break;
      togglePicked(UI.pickedHosts, id);
      UI.stack = [];
      UI.drawer = false;
      UI.sheet = null;
      UI.searchOpen = false;
      render();
      break;
    }
    case 'host-menu': {
      if (id === INTRANET_ID && !intranetEnabled()) break;
      UI.sheet = { kind: 'hostMenu', hostId: id };
      render();
      break;
    }
    case 'new-tunnel-host': {
      UI.sheet = null;
      openRules(id);
      break;
    }
    case 'open-add-intranet': {
      UI.sheet = null;
      UI.drawer = false;
      UI.intra = defaultIntra();
      UI.stack.push({ name: 'addIntranet' });
      render();
      break;
    }
    case 'sync-intranet-open': {
      UI.sheet = null;
      startIntraSync();
      break;
    }
    case 'intra-sync-result-open': {
      UI.sheet = { kind: 'syncResult' };
      render();
      break;
    }
    case 'intra-sync-again': {
      UI.sheet = null;
      startIntraSync();
      break;
    }
    case 'dismiss-intrasync-banner': UI.intraSyncBanner = ''; render(); break;
    case 'submit-intranet': submitIntranet(); break;
    case 'intranet-menu': UI.sheet = { kind: 'intranetMenu', intranetId: id }; render(); break;
    case 'del-intranet-open': UI.sheet = { kind: 'delIntranet', intranetId: id }; render(); break;
    case 'del-intranet-go': {
      UI.sheet = null;
      send('deleteIntranet', { id: id });
      render();
      break;
    }
    case 'open-intranet': {
      var isvc = findIntranet(id);
      if (isvc) send('openExternal', { url: intranetUrl(isvc) });
      if (UI.sheet) { UI.sheet = null; render(); }
      break;
    }
    case 'rename-tunnel-open': {
      var tr = tun(id);
      if (!tr) break;
      UI.renameDraft = tr.name || '';
      UI.sheet = { kind: 'renameTunnel', tunnelId: id };
      render();
      break;
    }
    case 'rename-tunnel-save': {
      send('renameTunnel', { id: id, name: UI.renameDraft == null ? '' : String(UI.renameDraft) });
      UI.sheet = null;
      render();
      break;
    }
    case 'edit-host': {
      UI.sheet = null;
      UI.drawer = false;
      send('editHost', { hostId: id });
      break;
    }
    case 'del-host-open': UI.sheet = { kind: 'delHost', hostId: id }; render(); break;
    case 'del-host-go': {
      UI.sheet = null;
      send('deleteHost', { hostId: id });
      if ((entry.name === 'rules' && entry.hostId === id) || (entry.name === 'detail' && tun(entry.tunnelId) && tun(entry.tunnelId).hostId === id)) {
        UI.stack = [];
      }
      render();
      break;
    }
    case 'open-tunnel': {
      var t = tun(id);
      if (!t) break;
      if (t.status === 'up' && t.web) {
        send('openExternal', { url: webUrl(t) });
      } else {
        UI.stack.push({ name: 'detail', tunnelId: id });
        render();
      }
      break;
    }
    case 'quick-toggle': {
      var t2 = tun(id);
      if (!t2) break;
      if (t2.status === 'up') send('stopTunnel', { id: id });
      else send('startTunnel', { id: id });
      break;
    }
    case 'toggle-tunnel': {
      var t3 = tun(id);
      if (!t3) break;
      if (t3.status === 'up') send('stopTunnel', { id: id });
      else if (t3.status === 'down') send('reconnectNow', { id: id });
      else send('startTunnel', { id: id });
      UI.sheet = null;
      render();
      break;
    }
    case 'open-tunnel-more': UI.sheet = { kind: 'tmore', tunnelId: id }; render(); break;
    case 'del-tunnel-open': UI.sheet = { kind: 'delTunnel', tunnelId: id }; render(); break;
    case 'del-tunnel-go': {
      UI.sheet = null;
      send('deleteTunnel', { id: id });
      if (entry.name === 'detail' || entry.name === 'rules') UI.stack = [];
      render();
      break;
    }
    case 'toggle-retry': {
      var t4 = tun(id);
      if (!t4) break;
      send('toggleRetry', { id: id, enabled: !t4.retryEnabled });
      break;
    }
    case 'beat-now': {
      var t5 = tun(id);
      if (t5 && t5.status === 'up') send('sendHeartbeat', { id: id });
      break;
    }
    case 'copy-addr': {
      var t6 = tun(id);
      if (!t6) break;
      var kind = el.getAttribute('data-kind');
      var text = '';
      var msg = '';
      if (kind === 'local') { text = '127.0.0.1:' + t6.lp; msg = '已复制本地地址'; }
      else if (kind === 'lan') { text = S.meta.lanIp + ':' + t6.lp; msg = '已复制局域网地址'; }
      else { text = effectiveRemote(t6) + ':' + t6.rp; msg = '已复制远程地址'; }
      send('copyText', { text: text, toast: msg });
      break;
    }
    case 'set-filter': UI.filter = v; render(); break;
    case 'home-search-open': {
      UI.searchOpen = true;
      var hsInp = document.getElementById('home-search');
      if (hsInp && document.activeElement !== hsInp) { try { hsInp.focus(); } catch (e) { } }
      render();
      break;
    }
    case 'home-search-clear':
      UI.search = '';
      UI.pickedHosts = [];
      UI.pickedTunnels = [];
      UI.searchOpen = false;
      render();
      break;
    case 'home-clear-selected':
      UI.pickedHosts = [];
      UI.pickedTunnels = [];
      render();
      break;
    case 'ac-toggle-host':
      if (id === INTRANET_ID && !intranetEnabled()) break;
      togglePicked(UI.pickedHosts, id);
      render();
      break;
    case 'ac-toggle-tunnel':
      togglePicked(UI.pickedTunnels, id);
      render();
      break;
    case 'home-clear-all':
      UI.search = '';
      UI.filter = 'all';
      UI.pickedHosts = [];
      UI.pickedTunnels = [];
      UI.searchOpen = false;
      render();
      break;
    case 'go-sessions': UI.drawer = false; UI.stack.push({ name: 'sessions' }); render(); break;
    case 'disconnect-session':
      send('disconnectHostSession', { hostId: id });
      break;
    case 'apply-template': {
      var tpl = parsePortStrict(v);
      if (tpl === null) break;
      UI.rules.rp = String(tpl);
      UI.rules.lp = String(tpl);
      UI.rules.rhost = '';
      UI.rules.errs = {};
      UI.rules.err = '';
      UI.rules.note = '';
      render();
      break;
    }
    case 'open-ssh-paste':
      UI.sshPaste = { text: '', err: '' };
      UI.sheet = { kind: 'sshPaste' };
      render();
      break;
    case 'ssh-paste-parse': {
      var sp = UI.sshPaste || { text: '', err: '' };
      var parsed = parseSshCommand(sp.text);
      if (!parsed.ok) {
        UI.sshPaste.err = parsed.error || '无法解析命令';
        render();
        break;
      }
      var hs = host(UI.rules.hostId) || {};
      UI.rules.rhost = parsed.rhost || '';
      UI.rules.rp = String(parsed.rp);
      UI.rules.lp = String(parsed.lp);
      UI.rules.lan = !!parsed.lan;
      UI.rules.errs = {};
      UI.rules.err = '';
      var notes = [];
      if (parsed.warning) notes.push(parsed.warning);
      if (sshPasteTargetDiff(parsed, hs)) notes.push('命令中的主机 ' + (parsed.target || '') + ' 与当前主机不同，仅已填入端口映射');
      UI.rules.note = notes.join('；');
      UI.sheet = null;
      UI.sshPaste = { text: '', err: '' };
      showToast('已从命令导入映射');
      render();
      break;
    }
    case 'toggle-idle-release': {
      var cur = Number(S.settings.idleMinutes) || 0;
      UI.idleDraft = null;
      send('setIdleMinutes', { minutes: cur > 0 ? 0 : 30 });
      break;
    }
    case 'restore-ignore': UI.restoreDismissed = true; render(); break;
    case 'restore-go': UI.restoreDismissed = true; send('restoreLast'); render(); break;
    case 'batch-start': send('batchStart'); break;
    case 'batch-stop': send('batchStop'); break;
    case 'web-entry': UI.sheet = { kind: 'webservices' }; render(); break;
    case 'open-web-by-id': {
      UI.sheet = null;
      var t7 = tun(id);
      if (t7 && t7.status === 'up' && t7.web) send('openExternal', { url: webUrl(t7) });
      render();
      break;
    }
    case 'auth': if (UI.form) { UI.form.auth = v; UI.form.errors = {}; if (v === 'key' && !UI.form.keyId && S.defaultKeys && S.defaultKeys.length) UI.form.keyId = S.defaultKeys[0].id; render(); } break;
    case 'toggle-pwd': if (UI.form) { UI.form.showPwd = !UI.form.showPwd; render(); } break;
    case 'open-sheet-keys': UI.sheet = { kind: 'keys' }; render(); break;
    case 'open-sheet-newkey': openSheetNewKey(); break;
    case 'open-sheet-import': openSheetImport(); break;
    case 'pick-key': if (UI.form) { UI.form.keyId = id; UI.form.errors.keyId = ''; } UI.sheet = null; render(); break;
    case 'submit-host': submitHost(); break;
    case 'toggle-lan': UI.rules.lan = !UI.rules.lan; render(); break;
    case 'save-rule': saveRule(); break;
    case 'nk-bits': UI.keyForm.bits = parseInt(v, 10); render(); break;
    case 'create-key': {
      if (UI.keyForm.busy) break;
      var nm = (UI.keyForm.name || '').trim();
      if (!nm) { UI.keyForm.err = '请填写密钥名称'; render(); break; }
      UI.keyForm.busy = true;
      UI.keyForm.err = '';
      render();
      send('createKey', { name: nm, bits: UI.keyForm.bits });
      break;
    }
    case 'do-import': {
      if (UI.impForm.busy) break;
      var nm2 = (UI.impForm.name || '').trim();
      if (!nm2) { UI.impForm.err = '请填写密钥名称'; render(); break; }
      if (!(UI.impForm.pem || '').trim()) { UI.impForm.err = '请粘贴私钥内容'; render(); break; }
      UI.impForm.busy = true;
      UI.impForm.err = '';
      render();
      send('importKey', { name: nm2, pem: UI.impForm.pem });
      break;
    }
    case 'pick-pem': send('pickPem'); break;
    case 'open-pubkey': UI.stack.push({ name: 'pubkey', keyId: id }); render(); break;
    case 'copy-pub': {
      var k = key(id);
      if (k) send('copyText', { text: k.publicKey, toast: '已复制公钥' });
      break;
    }
    case 'export-key-open': UI.sheet = { kind: 'exportKey', keyId: id }; render(); break;
    case 'export-key-go': UI.sheet = null; send('exportKey', { keyId: id }); render(); break;
    case 'del-key-open': UI.sheet = { kind: 'delKey', keyId: id }; render(); break;
    case 'del-key-go': {
      UI.sheet = null;
      send('deleteKey', { keyId: id });
      if (entry.name === 'pubkey' && entry.keyId === id) UI.stack = [{ name: 'keys' }];
      render();
      break;
    }
    case 'go-keys': UI.drawer = false; UI.stack.push({ name: 'keys' }); render(); break;
    case 'open-keys': UI.stack = [{ name: 'keys' }]; render(); break;
    case 'open-keys-from-settings': UI.stack.push({ name: 'keys' }); render(); break;
    case 'go-settings': UI.drawer = false; UI.stack.push({ name: 'settings' }); render(); break;
    case 'check-update': send('checkUpdate'); break;
    case 'install-update': send('installUpdate'); break;
    case 'open-github': send('openExternal', { url: 'https://github.com/larryluk/darkmatter' }); break;
    case 'set-theme': UI.sheet = null; send('setThemeMode', { mode: v }); break;
    case 'set-hb': send('setHbSeconds', { seconds: parseInt(v, 10) }); break;
    case 'toggle-default-lan': send('setDefaultLan', { on: !S.settings.defaultLan }); break;
    case 'toggle-auto-reconnect': send('setAutoReconnect', { on: !S.settings.autoReconnect }); break;
    case 'toggle-intranet': {
      var nextIntra = !S.settings.intranetEnabled;
      if (!nextIntra) UI.pickedHosts = (UI.pickedHosts || []).filter(function (x) { return x !== INTRANET_ID; });
      send('setIntranetEnabled', { on: nextIntra });
      break;
    }
    case 'open-clear-creds': UI.sheet = { kind: 'clearCreds' }; render(); break;
    case 'clear-creds-go': {
      UI.sheet = null;
      send('clearCredentials');
      if (entry.name === 'pubkey' || entry.name === 'keys') UI.stack = entry.name === 'pubkey' ? [{ name: 'keys' }] : UI.stack;
      render();
      break;
    }
    case 'hk-cancel': {
      if (UI.hostKeyBusy || !UI.hostKey) break;
      UI.hostKeyBusy = true;
      send('answerHostKey', { id: UI.hostKey.id, trust: false });
      render();
      break;
    }
    case 'hk-trust': {
      if (UI.hostKeyBusy || !UI.hostKey) break;
      UI.hostKeyBusy = true;
      send('answerHostKey', { id: UI.hostKey.id, trust: true });
      render();
      break;
    }
    default: break;
  }
}

/* ---------- 事件绑定 ---------- */
var floatDrag = null;
document.addEventListener('click', function (e) {
  var el = e.target && e.target.closest ? e.target.closest('[data-act]') : null;
  if (!el) return;
  if (el.disabled) return;
  handleAct(el.getAttribute('data-act'), el);
});
document.addEventListener('focusin', function (e) {
  if (acRestoring) return;
  var el = e.target;
  if (!el || el.id !== 'home-search') return;
  if (currentEntry().name !== 'home' || UI.searchOpen) return;
  UI.searchOpen = true;
  if (acFocusTimer) clearTimeout(acFocusTimer);
  acFocusTimer = setTimeout(function () {
    acFocusTimer = null;
    if (!UI.searchOpen || currentEntry().name !== 'home') return;
    if (document.querySelector('.ac-panel')) return;
    render();
  }, 0);
});
document.addEventListener('mousedown', function (e) {
  var t = e.target;
  if (!t || !t.closest) return;
  if (t.closest('.ac-panel button, .ac-chips button, .searchbox .sb-clear')) e.preventDefault();
}, true);
document.addEventListener('click', function (e) {
  if (!UI.searchOpen) return;
  if (currentEntry().name !== 'home') { UI.searchOpen = false; return; }
  var t = e.target;
  if (t && t.closest && t.closest('.home-search-area')) return;
  UI.searchOpen = false;
  render();
}, true);
document.addEventListener('keydown', function (e) {
  if (e.key === 'Escape') {
    if (UI.hostKey) return;
    if (UI.sheet) { UI.sheet = null; render(); }
    else if (UI.drawer) { UI.drawer = false; render(); }
    else if (UI.searchOpen) { UI.searchOpen = false; render(); }
    return;
  }
  var role = e.target && e.target.getAttribute ? e.target.getAttribute('role') : '';
  if ((e.key === 'Enter' || e.key === ' ') && (role === 'button' || role === 'link')) {
    e.preventDefault();
    e.target.click();
  }
});
document.addEventListener('input', function (e) {
  var el = e.target;
  if (!el || !el.getAttribute) return;
  var field = el.getAttribute('data-field');
  if (field) {
    var entry = currentEntry();
    if (entry.name === 'addHost' && UI.form) {
      UI.form[field] = el.value;
    } else if (entry.name === 'rules') {
      UI.rules[field] = el.value;
      if (field === 'rhost' || field === 'rp' || field === 'lp') updateMap();
    }
    return;
  }
  var nk = el.getAttribute('data-nk');
  if (nk) { UI.keyForm[nk] = el.value; return; }
  var im = el.getAttribute('data-im');
  if (im) { UI.impForm[im] = el.value; return; }
  var intra = el.getAttribute('data-intra');
  if (intra) {
    if (!UI.intra) UI.intra = defaultIntra();
    UI.intra[intra] = el.value;
    return;
  }
  if (el.getAttribute('data-tr-name')) {
    UI.renameDraft = el.value;
    return;
  }
  if (el.getAttribute('data-search')) {
    UI.search = el.value;
    UI.searchOpen = true;
    render();
    return;
  }
  if (el.getAttribute('data-ssh')) {
    if (!UI.sshPaste) UI.sshPaste = { text: '', err: '' };
    UI.sshPaste.text = el.value;
    return;
  }
  if (el.getAttribute('data-idle')) {
    UI.idleDraft = el.value;
    return;
  }
});
document.addEventListener('change', function (e) {
  var el = e.target;
  if (!el || !el.getAttribute || !el.getAttribute('data-idle')) return;
  var raw = String(el.value == null ? '' : el.value).trim();
  var cur = Number(S.settings.idleMinutes) || 0;
  if (raw === '0') {
    UI.idleDraft = null;
    send('setIdleMinutes', { minutes: 0 });
    return;
  }
  var nIdle = parsePortStrict(raw);
  if (nIdle === null || nIdle > 1440) {
    UI.idleDraft = null;
    render();
    return;
  }
  UI.idleDraft = null;
  if (nIdle !== cur) send('setIdleMinutes', { minutes: nIdle });
});
document.addEventListener('pointerdown', function (e) {
  pointerDown = true;
  var t = e.target;
  var fw = t && t.closest ? t.closest('#floatWeb') : null;
  if (fw) {
    var rect = fw.getBoundingClientRect();
    floatDrag = { el: fw, dx: e.clientX - rect.left, dy: e.clientY - rect.top, moved: false, w: rect.width, h: rect.height, lastX: rect.left, lastY: rect.top };
    try { fw.setPointerCapture(e.pointerId); } catch (err) { }
    fw.style.cursor = 'grabbing';
  }
}, true);
document.addEventListener('pointermove', function (e) {
  if (!floatDrag) return;
  var d = floatDrag;
  var main = document.querySelector('.main');
  if (!main) return;
  var mr = main.getBoundingClientRect();
  var x = e.clientX - d.dx - mr.left;
  var y = e.clientY - d.dy - mr.top;
  if (Math.abs(x - (d.lastX - mr.left)) + Math.abs(y - (d.lastY - mr.top)) > 4) d.moved = true;
  x = Math.max(8, Math.min(mr.width - d.w - 8, x));
  y = Math.max(56, Math.min(mr.height - d.h - 8, y));
  d.el.style.left = x + 'px';
  d.el.style.right = 'auto';
  d.el.style.top = y + 'px';
  d.lastX = mr.left + x;
  d.lastY = mr.top + y;
});
document.addEventListener('pointerup', function (e) {
  pointerDown = false;
  setTimeout(flushDeferred, 40);
  if (!floatDrag) return;
  var d = floatDrag;
  floatDrag = null;
  d.el.style.cursor = 'grab';
  if (!d.moved) {
    UI.sheet = { kind: 'webservices' };
    render();
    return;
  }
  var main = document.querySelector('.main');
  if (!main) { render(); return; }
  var mr = main.getBoundingClientRect();
  var cx = d.lastX + d.w / 2;
  UI.floatSide = cx - mr.left < mr.width / 2 ? 'left' : 'right';
  UI.floatY = Math.max(0.1, Math.min(0.85, (d.lastY - mr.top) / mr.height));
  render();
}, true);
document.addEventListener('pointercancel', function () { pointerDown = false; floatDrag = null; }, true);
document.addEventListener('focusout', function () { setTimeout(flushDeferred, 30); }, true);
window.addEventListener('resize', function () { render(); });

/* ---------- 启动 ---------- */
function init() {
  applyTheme();
  render();
  send('ready');
}
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
else init();

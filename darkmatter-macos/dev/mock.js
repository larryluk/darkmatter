'use strict';
function createMockBridge() {
  var hosts = [
    { id: 'h1', name: 'prod-server', addr: '10.0.0.8', port: 22, user: 'root', auth: 'key', keyId: 'k1', hostKeyFingerprint: 'SHA256:9fK2xQ7dVn3rT8pLwZ1cYhB6mJ4sD0aE5uG8iO2kP4', up: true },
    { id: 'h2', name: 'dev-box', addr: '192.168.1.50', port: 22, user: 'ubuntu', auth: 'password', keyId: '', hostKeyFingerprint: '', up: false }
  ];
  var tunnels = [
    { id: 't1', hostId: 'h1', name: '文件服务', rp: 8080, lp: 8080, rhost: '', lan: true, retryEnabled: true, status: 'up', probe: 'done', web: { title: 'FileBrowser', scheme: 'http', status: 200 }, ms: 12, hb: 4, uptime: 738, retries: 0, retryIn: 0, reconnected: 0, lastUp: true, lastError: null },
    { id: 't2', hostId: 'h1', name: '', rp: 3300, lp: 3300, rhost: '', lan: false, retryEnabled: true, status: 'off', probe: 'pending', web: null, ms: 0, hb: 0, uptime: 0, retries: 0, retryIn: 0, reconnected: 0, lastUp: false, lastError: null }
  ];
  var intranet = [];
  var keys = [
    { id: 'k1', name: 'id_rsa_work', bits: 4096, origin: '应用内创建', date: '2026-11-02', fingerprint: 'SHA256:9fK2xQ7dVn3rT8pLwZ1cYhB6mJ4sD0aE5uG8iO2kP4', publicKey: 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDmockPublicKeyForPreviewOnlyxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' },
    { id: 'k2', name: 'id_rsa_home', bits: 2048, origin: '导入', date: '2026-10-18', fingerprint: 'SHA256:2bH7kL0pQ9wX3cV6nM1zR8tY4uJ5oI2eA7sD0fG6hJ', publicKey: 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQmockPublicKey2xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' }
  ];
  var defaultKeys = [
    { id: 'dk_demo', name: 'id_ed25519', bits: 256, origin: '默认密钥', date: '2026-12-21', fingerprint: 'SHA256:DemoDefaultKeyFingerprintAbCdEfGhIjKlMnOpQrStUv', publicKey: 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAImockDefaultPublicKeyForPreviewOnly', path: '/Users/demo/.ssh/id_ed25519' }
  ];
  var settings = { themeMode: 'system', hbSeconds: 10, defaultLan: false, autoReconnect: true, idleMinutes: 0, intranetEnabled: false };
  var seq = 100;
  var waitingKey = null;
  function findT(id) { for (var i = 0; i < tunnels.length; i++) if (tunnels[i].id === id) return tunnels[i]; return null; }
  function findH(id) { for (var i = 0; i < hosts.length; i++) if (hosts[i].id === id) return hosts[i]; return null; }
  function findK(id) { for (var i = 0; i < keys.length; i++) if (keys[i].id === id) return keys[i]; return null; }
  function findI(id) { for (var i = 0; i < intranet.length; i++) if (intranet[i].id === id) return intranet[i]; return null; }
  function emitState() {
    window.dmReceive({ type: 'state', state: { hosts: hosts, tunnels: tunnels, keys: keys, defaultKeys: defaultKeys, sessions: [], events: {}, intranet: intranet, settings: settings, meta: { version: '1.2.2', lanIp: '192.168.1.23', platform: 'macOS', hostCount: hosts.length, tunnelCount: tunnels.length, keyCount: keys.length + defaultKeys.length } } });
  }
  function toast(t) { window.dmReceive({ type: 'toast', text: t }); }
  function connData(s, phase, error) {
    return { sessionId: s.id, hostId: s.hostId || s.newId || null, hostName: s.name, addr: s.addr, port: s.port, user: s.user, auth: s.auth, steps: s.steps, phase: phase, error: error || null, isNew: s.isNew, editing: false };
  }
  function startConn(s) {
    seq++;
    s.id = 'c' + seq;
    s.steps = [1, 0, 0];
    window.dmReceive({ type: 'connectState', state: connData(s, 'connecting') });
    setTimeout(function () {
      if (waitingKey === 'pending') {
        waitingKey = { s: s, trust: function (ok) { if (!ok) { window.dmReceive({ type: 'connectState', state: connData(s, 'cancelled') }); } else { seq++; window.dmReceive({ type: 'connectState', state: connData(s, 'connecting') }); finishConn(s); } } };
        window.dmReceive({ type: 'hostKeyPrompt', prompt: { id: 'p' + seq, hostId: s.hostId || '', hostName: s.name, fingerprint: 'SHA256:MockNewHostKeyFingerprintAbCdEfGhIjKlMnOpQrStUvWxYz012345', oldFingerprint: '', mismatch: false, purpose: 'connect' } });
      } else { finishConn(s); }
    }, 500);
  }
  function finishConn(s) {
    s.steps = [2, 1, 0];
    window.dmReceive({ type: 'connectState', state: connData(s, 'connecting') });
    setTimeout(function () {
      s.steps = [2, 2, 1];
      window.dmReceive({ type: 'connectState', state: connData(s, 'connecting') });
      setTimeout(function () {
        s.steps = [2, 2, 2];
        var hid = s.hostId;
        if (!hid) {
          seq++;
          hid = 'h' + seq;
          hosts.push({ id: hid, name: s.name, addr: s.addr, port: s.port, user: s.user, auth: s.auth, keyId: s.keyId || '', hostKeyFingerprint: 'SHA256:MockNewHostKeyFingerprintAbCdEfGhIjKlMnOpQrStUvWxYz012345', up: true });
        } else {
          var h = findH(hid); if (h) h.up = true;
        }
        emitState();
        toast('已连接 ' + s.name);
        window.dmReceive({ type: 'connectState', state: connData({ id: s.id, hostId: hid, name: s.name, addr: s.addr, port: s.port, user: s.user, auth: s.auth, steps: [2, 2, 2], isNew: s.isNew }, 'success') });
        s.hostId = hid;
      }, 220);
    }, 220);
  }
  function startT(s, quiet) {
    s.status = 'up'; s.probe = 'pending'; s.web = null; s.ms = 0; s.hb = 0; s.uptime = 0; s.retries = 0; s.retryIn = 0; s.lastUp = true; s.lastError = null;
    emitState();
    if (!quiet) toast('隧道已启动');
    setTimeout(function () {
      s.probe = 'done';
      if (s.rp === 8080 || s.rp === 18080) { s.web = { title: 'FileBrowser', scheme: 'http', status: 200 }; s.ms = 12; toast('探测完成：网页服务'); }
      else { s.web = null; s.ms = 5; toast('探测完成：非网页服务（TCP）'); }
      emitState();
    }, 900);
  }
  function handle(p) {
    var cmd = p.cmd;
    if (cmd === 'ready') { emitState(); window.dmReceive({ type: 'systemTheme', dark: false }); return; }
    if (cmd === 'connectDraft') {
      var f = p.form;
      if (f.auth === 'password' && f.password === 'wrong') {
        seq++;
        var s0 = { id: 'c' + seq, name: f.name, addr: f.addr, port: f.port, user: f.user, auth: f.auth, steps: [1, 0, 0], isNew: true };
        window.dmReceive({ type: 'connectState', state: connData(s0, 'connecting') });
        setTimeout(function () { window.dmReceive({ type: 'connectState', state: connData(s0, 'failed', '密码认证失败，请检查用户名和密码') }); }, 700);
        return;
      }
      waitingKey = 'pending';
      startConn({ name: f.name, addr: f.addr, port: f.port, user: f.user, auth: f.auth, keyId: f.keyId, isNew: true });
      return;
    }
    if (cmd === 'connectHost') {
      var h = findH(p.hostId);
      if (!h) return;
      startConn({ hostId: h.id, name: h.name, addr: h.addr, port: h.port, user: h.user, auth: h.auth, isNew: false });
      return;
    }
    if (cmd === 'retryConnect') { return; }
    if (cmd === 'connectToEdit') {
      window.dmReceive({ type: 'hostEdit', form: { editingId: '', name: '测试甲', addr: '192.168.1.50', port: 22, user: 'ubuntu', auth: 'password', password: 'wrong', keyId: '' } });
      return;
    }
    if (cmd === 'answerHostKey') {
      window.dmReceive({ type: 'hostKeyResolved' });
      if (waitingKey && waitingKey !== 'pending') { var w = waitingKey; waitingKey = null; w.trust(!!p.trust); }
      return;
    }
    if (cmd === 'editHost') {
      var h2 = findH(p.hostId);
      if (h2) window.dmReceive({ type: 'hostEdit', form: { editingId: h2.id, name: h2.name, addr: h2.addr, port: h2.port, user: h2.user, auth: h2.auth, password: 'mock-password', keyId: h2.keyId || '' } });
      return;
    }
    if (cmd === 'saveHostEdit') {
      var f2 = p.form;
      var h3 = findH(f2.editingId);
      if (h3) {
        var wasUp = h3.up;
        h3.name = f2.name; h3.addr = f2.addr; h3.port = f2.port; h3.user = f2.user; h3.auth = f2.auth; h3.keyId = f2.keyId || '';
        if (wasUp) { h3.up = false; for (var i = 0; i < tunnels.length; i++) if (tunnels[i].hostId === h3.id) { tunnels[i].status = 'off'; tunnels[i].lastUp = false; } }
        emitState(); toast('主机已保存');
        window.dmReceive({ type: 'hostSaved', ok: true, error: null, editing: true });
      } else {
        window.dmReceive({ type: 'hostSaved', ok: false, error: '主机不存在', editing: true });
      }
      return;
    }
    if (cmd === 'saveNewHost') {
      var nf = p.form;
      if (!nf || !nf.name || !nf.addr) { toast('请填写名称'); window.dmReceive({ type: 'hostSaved', ok: false, error: '请填写名称', editing: false }); return; }
      seq++;
      hosts.push({ id: 'h' + seq, name: nf.name, addr: nf.addr, port: nf.port, user: nf.user, auth: nf.auth, keyId: nf.keyId || '', hostKeyFingerprint: '', up: false });
      emitState(); toast('主机已保存');
      window.dmReceive({ type: 'hostSaved', ok: true, error: null, editing: false });
      return;
    }
    if (cmd === 'deleteHost') {
      for (var j = tunnels.length - 1; j >= 0; j--) if (tunnels[j].hostId === p.hostId) tunnels.splice(j, 1);
      for (var k = hosts.length - 1; k >= 0; k--) if (hosts[k].id === p.hostId) hosts.splice(k, 1);
      emitState(); toast('已删除主机'); return;
    }
    if (cmd === 'createKey') {
      setTimeout(function () {
        seq++;
        var k = { id: 'k' + seq, name: p.name, bits: p.bits, origin: '应用内创建', date: '2026-12-21', fingerprint: 'SHA256:MockFingerprint' + seq + 'AbCdEfGhIjKlMnOpQrStUvWxYz', publicKey: 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDmockGeneratedKey' + seq + 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' };
        keys.unshift(k); emitState(); toast('密钥对已创建'); window.dmReceive({ type: 'keyResult', result: { ok: true, keyId: k.id, created: true } });
      }, 1200);
      return;
    }
    if (cmd === 'importKey') {
      setTimeout(function () {
        if (p.pem.indexOf('PRIVATE KEY') < 0) { toast('私钥导入失败，请检查私钥内容'); window.dmReceive({ type: 'keyResult', result: { ok: false, error: '私钥导入失败，请检查私钥内容' } }); return; }
        seq++;
        var k = { id: 'k' + seq, name: p.name, bits: 4096, origin: '导入', date: '2026-12-21', fingerprint: 'SHA256:MockImportFingerprint' + seq + 'AbCdEfGhIjKlMnOpQrStUvWxYz', publicKey: 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDmockImportedKey' + seq + 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' };
        keys.unshift(k); emitState(); toast('已导入密钥 ' + p.name); window.dmReceive({ type: 'keyResult', result: { ok: true, keyId: k.id, created: true } });
      }, 700);
      return;
    }
    if (cmd === 'deleteKey') {
      for (var dk = 0; dk < defaultKeys.length; dk++) if (defaultKeys[dk].id === p.keyId) { toast('默认密钥由 ~/.ssh 管理，无法在应用内删除'); return; }
      for (var i2 = keys.length - 1; i2 >= 0; i2--) if (keys[i2].id === p.keyId) keys.splice(i2, 1);
      emitState(); toast('已删除密钥'); return;
    }
    if (cmd === 'exportKey') { for (var dx = 0; dx < defaultKeys.length; dx++) if (defaultKeys[dx].id === p.keyId) { toast('默认密钥由 ~/.ssh 管理，无法在应用内导出'); return; } toast('私钥已导出'); return; }
    if (cmd === 'pickPem') {
      window.dmReceive({ type: 'pemPicked', result: { cancelled: false, name: 'id_rsa_import', pem: '-----BEGIN OPENSSH PRIVATE KEY-----\nMOCK\n-----END OPENSSH PRIVATE KEY-----' } });
      return;
    }
    if (cmd === 'copyText') { toast(p.toast || '已复制'); return; }
    if (cmd === 'openExternal') { toast('已在系统浏览器中打开 ' + p.url); return; }
    if (cmd === 'startTunnel') { var t = findT(p.id); if (t && t.status !== 'up') startT(t, false); return; }
    if (cmd === 'stopTunnel') { var t2 = findT(p.id); if (t2) { t2.status = 'off'; t2.lastUp = false; t2.web = null; t2.probe = 'pending'; t2.ms = 0; t2.hb = 0; t2.uptime = 0; emitState(); toast('隧道已停止'); } return; }
    if (cmd === 'reconnectNow') { var t3 = findT(p.id); if (t3) startT(t3, false); return; }
    if (cmd === 'sendHeartbeat') { toast('正在发送心跳'); return; }
    if (cmd === 'toggleRetry') { var t4 = findT(p.id); if (t4) { t4.retryEnabled = !!p.enabled; emitState(); } return; }
    if (cmd === 'batchStart') {
      var ids = []; for (var b = 0; b < tunnels.length; b++) if (tunnels[b].status !== 'up') ids.push(tunnels[b].id);
      if (!ids.length) { toast('所有隧道都已连接'); return; }
      ids.forEach(function (id) { var tt = findT(id); if (tt) startT(tt, true); });
      toast('已启动 ' + ids.length + ' 条隧道'); return;
    }
    if (cmd === 'batchStop') {
      var n = 0; for (var c = 0; c < tunnels.length; c++) if (tunnels[c].status !== 'off') { tunnels[c].status = 'off'; tunnels[c].lastUp = false; tunnels[c].web = null; tunnels[c].probe = 'pending'; n++; }
      emitState(); toast(n > 0 ? '已停止 ' + n + ' 条隧道' : '没有正在运行的隧道'); return;
    }
    if (cmd === 'restoreLast') { var ids2 = []; for (var d = 0; d < tunnels.length; d++) if (tunnels[d].lastUp) ids2.push(tunnels[d].id); ids2.forEach(function (id) { var tt = findT(id); if (tt) startT(tt, true); }); if (ids2.length) toast('已启动 ' + ids2.length + ' 条隧道'); return; }
    if (cmd === 'addTunnel') {
      if (!findH(p.hostId)) { window.dmReceive({ type: 'tunnelAdded', ok: false, error: '主机不存在' }); return; }
      for (var e = 0; e < tunnels.length; e++) {
        if (tunnels[e].lp === p.lp) { toast('本地端口 ' + p.lp + ' 已被占用'); window.dmReceive({ type: 'tunnelAdded', ok: false, error: '本地端口 ' + p.lp + ' 已被占用' }); return; }
        if (tunnels[e].hostId === p.hostId && (tunnels[e].rhost || '127.0.0.1') === (p.rhost || '127.0.0.1') && tunnels[e].rp === p.rp) { toast('远程端口 ' + p.rp + ' 已有映射'); window.dmReceive({ type: 'tunnelAdded', ok: false, error: '远程端口 ' + p.rp + ' 已有映射' }); return; }
      }
      seq++;
      var nt = { id: 't' + seq, hostId: p.hostId, name: p.name || '', rp: p.rp, lp: p.lp, rhost: p.rhost || '', lan: !!p.lan, retryEnabled: settings.autoReconnect, status: 'off', probe: 'pending', web: null, ms: 0, hb: 0, uptime: 0, retries: 0, retryIn: 0, reconnected: 0, lastUp: false, lastError: null };
      tunnels.push(nt); emitState(); toast('隧道已开启，正在探测服务'); window.dmReceive({ type: 'tunnelAdded', ok: true });
      startT(nt, true); return;
    }
    if (cmd === 'deleteTunnel') { for (var f3 = tunnels.length - 1; f3 >= 0; f3--) if (tunnels[f3].id === p.id) tunnels.splice(f3, 1); emitState(); toast('已删除映射'); return; }
    if (cmd === 'clearCredentials') { keys = []; for (var g = 0; g < hosts.length; g++) { hosts[g].up = false; } emitState(); toast('已清除所有凭据'); return; }
    if (cmd === 'setThemeMode') { settings.themeMode = p.mode; emitState(); return; }
    if (cmd === 'setHbSeconds') { settings.hbSeconds = p.seconds; emitState(); return; }
    if (cmd === 'setDefaultLan') { settings.defaultLan = !!p.on; emitState(); return; }
    if (cmd === 'setAutoReconnect') { settings.autoReconnect = !!p.on; emitState(); return; }
    if (cmd === 'setIntranetEnabled') { settings.intranetEnabled = !!p.on; emitState(); return; }
    if (cmd === 'renameTunnel') {
      var rt = findT(p.id);
      if (rt) { rt.name = String(p.name == null ? '' : p.name).trim(); emitState(); }
      return;
    }
    if (cmd === 'addIntranet') {
      var ah = String(p.host == null ? '' : p.host).trim();
      var ap = parseInt(p.port, 10);
      if (!ah) { window.dmReceive({ type: 'intranetAdded', ok: false, error: '请填写远程主机 IP' }); return; }
      if (ah.indexOf('://') >= 0 || ah.indexOf('/') >= 0 || ah.indexOf(':') >= 0) { window.dmReceive({ type: 'intranetAdded', ok: false, error: '请输入有效的 IP 或域名' }); return; }
      if (!(ap >= 1 && ap <= 65535)) { window.dmReceive({ type: 'intranetAdded', ok: false, error: '端口需为 1 到 65535 之间的整数' }); return; }
      for (var ai = 0; ai < intranet.length; ai++) if (intranet[ai].host.toLowerCase() === ah.toLowerCase() && intranet[ai].port === ap) { window.dmReceive({ type: 'intranetAdded', ok: false, error: '该内网地址已存在' }); return; }
      setTimeout(function () {
        if (ap === 1) { window.dmReceive({ type: 'intranetAdded', ok: false, error: '该地址不是网页服务，无法创建' }); return; }
        seq++;
        var item = { id: 'i' + seq, host: ah, port: ap, scheme: ap === 443 ? 'https' : 'http', title: '内网网页 ' + ap, name: String(p.name == null ? '' : p.name).trim(), sourceHostId: '', sourceTunnelId: '' };
        intranet.push(item); emitState();
        window.dmReceive({ type: 'intranetAdded', ok: true, id: item.id });
      }, 500);
      return;
    }
    if (cmd === 'deleteIntranet') {
      for (var di = intranet.length - 1; di >= 0; di--) if (intranet[di].id === p.id) intranet.splice(di, 1);
      emitState(); toast('已删除内网网页'); return;
    }
    if (cmd === 'syncIntranet') {
      setTimeout(function () {
        var added = 0, updated = 0, found = null;
        for (var si = 0; si < intranet.length; si++) if (intranet[si].sourceTunnelId === 't1') { found = intranet[si]; break; }
        if (found) {
          var changed = found.host !== '10.0.0.8' || found.title !== 'FileBrowser' || found.sourceHostId !== 'h1';
          found.host = '10.0.0.8'; found.port = 8080; found.scheme = 'http'; found.title = 'FileBrowser'; found.sourceHostId = 'h1'; found.sourceTunnelId = 't1';
          if (changed) updated++;
        } else {
          seq++;
          intranet.push({ id: 'i' + seq, host: '10.0.0.8', port: 8080, scheme: 'http', title: 'FileBrowser', name: '', sourceHostId: 'h1', sourceTunnelId: 't1' });
          added++;
        }
        if (added || updated) emitState();
        window.dmReceive({ type: 'intranetSync', result: { ok: true, error: null, matched: [{ hostId: 'h1', hostName: 'prod-server', ip: '10.0.0.8' }], added: added, updated: updated, discovered: 1, summary: '发现 1 台匹配主机 · 新增 ' + added + ' 个网页服务 · 更新 ' + updated + ' 个', servicesByHost: [{ hostId: 'h1', ip: '10.0.0.8', names: ['文件服务'] }] } });
      }, 700);
      return;
    }
  }
  setInterval(function () {
    for (var i = 0; i < tunnels.length; i++) {
      var t = tunnels[i];
      if (t.status === 'up') { t.hb++; t.uptime++; if (t.hb >= settings.hbSeconds) t.hb = 0; }
    }
    emitState();
  }, 1000);
  setTimeout(emitState, 80);
  return { send: handle };
}

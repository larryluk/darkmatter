(function () {
  'use strict';
  var checks = [];
  function log(t) { try { send('e2eLog', { text: '[' + new Date().toISOString() + '] ' + t }); } catch (e) { } }
  function done(ok, summary) { try { send('e2eDone', { ok: ok, summary: summary }); } catch (e) { } }
  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  async function waitFor(fn, label, timeout) {
    var t0 = Date.now();
    while (Date.now() - t0 < timeout) { try { if (fn()) return true; } catch (e) { } await sleep(100); }
    throw new Error('等待超时: ' + label);
  }
  function clickSel(sel) { var el = document.querySelector(sel); if (!el) throw new Error('找不到 ' + sel); el.click(); return el; }
  function assert(cond, msg) { if (!cond) throw new Error('断言失败: ' + msg); checks.push('PASS ' + msg); log('PASS ' + msg); }
  async function main() {
    await waitFor(function () { return typeof S !== 'undefined' && S.hosts.length === 1 && S.hosts[0].up === false; }, '读取已保存主机', 8000);
    await sleep(400);
    var oldFp = S.hosts[0].hostKeyFingerprint;
    log('已信任指纹=' + oldFp);
    clickSel('.host[data-id="' + S.hosts[0].id + '"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.mismatch === true; }, '指纹变更提示', 10000);
    assert(UI.hostKey.fingerprint !== UI.hostKey.oldFingerprint, '当前指纹与已信任指纹不同');
    var body = document.body.innerText;
    assert(body.indexOf('主机指纹已变更') >= 0, '提示标题「主机指纹已变更」');
    assert(body.indexOf('中间人攻击') >= 0, '提示包含中间人攻击风险说明');
    assert(body.indexOf('已信任指纹') >= 0 && body.indexOf('当前指纹') >= 0, '同时列出已信任与当前指纹');
    clickSel('[data-act="hk-cancel"]');
    await waitFor(function () { return !UI.hostKey && S.hosts[0].up === false; }, '取消后保持未连接', 4000);
    await waitFor(function () { return !UI.connect; }, '连接流程已取消', 4000);
    assert(S.hosts[0].up === false, '取消后主机仍未连接');
    assert(S.hosts[0].hostKeyFingerprint === oldFp, '取消不修改信任指纹');
    clickSel('.host[data-id="' + S.hosts[0].id + '"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.mismatch === true; }, '再次出现指纹变更提示', 10000);
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts[0].up === true; }, '替换信任并连接成功', 15000);
    assert(S.hosts[0].hostKeyFingerprint !== oldFp, '替换后信任指纹已更新');
    assert(S.hosts[0].hostKeyFingerprint.indexOf('SHA256:') === 0, '新指纹为 SHA256');
    log('新指纹=' + S.hosts[0].hostKeyFingerprint);
    done(true, JSON.stringify(checks));
  }
  setTimeout(function () { main().catch(function (e) { var msg = e && e.message ? e.message : String(e); log('FAIL ' + msg); done(false, JSON.stringify(checks) + ' || ERROR: ' + msg); }); }, 500);
})();

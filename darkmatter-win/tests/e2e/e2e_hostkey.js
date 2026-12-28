(function () {
  'use strict';
  // 注入脚本（document creation 时执行，页面脚本之前）：先自等待应用就绪，再驱动 UI；结束 send('e2eDone',{ok,summary})。
  // 主机/端口默认指向宿主机 mock fixture (172.16.123.1)，可用 window.__DM_E2E_CONFIG 覆盖。
  var CFG = (typeof window !== 'undefined' && window.__DM_E2E_CONFIG) || {};
  var HOST = CFG.host || '172.16.123.1';
  var SSH_PORT = CFG.sshPort || 2222;
  var WEB_PORT = CFG.webPort || 18080;
  var RAW_PORT = CFG.rawPort || 13300;
  var RAW_PORT2 = CFG.rawPort2 || 13302;
  var RAW_PORT3 = CFG.rawPort3 || 13305;
  var USER = CFG.user || 'tester';
  var PASS = CFG.password || 'secret';
  var checks = [];
  var finished = false;
  function log(t) { try { send('e2eLog', { text: '[' + new Date().toISOString() + '] ' + t }); } catch (e) { } }
  function done(ok, summary) { try { send('e2eDone', { ok: ok, summary: summary }); } catch (e) { } }
  function finish(ok, summary) { if (finished) return; finished = true; done(ok, summary); }
  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  async function waitFor(fn, label, timeout) {
    var t0 = Date.now();
    while (Date.now() - t0 < timeout) {
      try { if (fn()) return true; } catch (e) { }
      await sleep(100);
    }
    throw new Error('等待超时: ' + label);
  }
  async function waitAppReady() {
    await waitFor(function () {
      return (document.readyState === 'interactive' || document.readyState === 'complete') &&
        typeof window.S !== 'undefined' && typeof window.UI !== 'undefined' &&
        typeof window.send === 'function' && typeof window.render === 'function' &&
        typeof window.currentEntry === 'function' && typeof window.tun === 'function' &&
        typeof window.dmReceive === 'function';
    }, '应用初始化 (window.S / window.dmReceive / DOM)', 20000);
    await sleep(400);
  }
  function setInput(sel, val) {
    var el = document.querySelector(sel);
    if (!el) throw new Error('找不到输入框 ' + sel);
    el.focus();
    el.value = val;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function clickSel(sel) {
    var el = document.querySelector(sel);
    if (!el) throw new Error('找不到元素 ' + sel);
    el.click();
    return el;
  }
  function clickAct(act, extra) { return clickSel('[data-act="' + act + '"]' + (extra || '')); }
  function assert(cond, msg) {
    if (!cond) throw new Error('断言失败: ' + msg);
    checks.push('PASS ' + msg);
    log('PASS ' + msg);
  }
  function bodyText() { return document.body.innerText; }
  function runMain(main) {
    main().catch(function (e) {
      var msg = e && e.message ? e.message : String(e);
      log('FAIL ' + msg);
      finish(false, JSON.stringify(checks) + ' || ERROR: ' + msg);
    });
  }
  async function main() {
    await waitAppReady();
    await waitFor(function () { return currentEntry().name === 'home'; }, '首页就绪', 8000);
    if (S.hosts.length === 0) {
      // Phase A: 首次连接 → 未知指纹确认 → 信任后连接
      await sleep(200);
      clickSel('.side .tlink');
      await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '添加主机页', 3000);
      setInput('#f-name', '指纹测试机'); setInput('#f-addr', HOST); setInput('#f-port', String(SSH_PORT)); setInput('#f-user', USER); setInput('#f-pwd', PASS);
      clickSel('[data-act="submit-host"]');
      await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '首次指纹确认', 10000);
      assert(UI.hostKey.mismatch === false, '首次连接为未知指纹确认 (mismatch=false)');
      assert(UI.hostKey.fingerprint.indexOf('SHA256:') === 0, '首次指纹为 SHA256 格式: ' + UI.hostKey.fingerprint);
      assert(UI.hostKey.hostName === '指纹测试机', '指纹确认显示主机名');
      var fpA = UI.hostKey.fingerprint;
      clickSel('[data-act="hk-trust"]');
      await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '信任后连接成功', 15000);
      assert(S.hosts[0].hostKeyFingerprint === fpA, '信任后指纹保存为确认值');
      assert(!!S.hosts[0].hostKeyData && S.hosts[0].hostKeyType.indexOf('ssh-') === 0, '保存主机公钥数据与类型');
      log('指纹A=' + fpA);
      finish(true, 'phase=A ' + JSON.stringify(checks));
      return;
    }
    // Phase B: 主机密钥已变更 → 提示不一致 → 取消保持未连接/旧指纹 → 再次信任替换并连接
    await waitFor(function () { return S.hosts.length === 1 && S.hosts[0].up === false; }, '读取已保存主机', 8000);
    await sleep(400);
    var oldFp = S.hosts[0].hostKeyFingerprint;
    log('已信任指纹=' + oldFp);
    clickSel('.host[data-id="' + S.hosts[0].id + '"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.mismatch === true; }, '指纹变更提示', 12000);
    assert(UI.hostKey.fingerprint !== oldFp && UI.hostKey.oldFingerprint === oldFp, '当前指纹与已信任指纹不同');
    var body = bodyText();
    assert(body.indexOf('主机指纹已变更') >= 0, '提示标题「主机指纹已变更」');
    assert(body.indexOf('中间人攻击') >= 0, '提示包含中间人攻击风险说明');
    assert(body.indexOf('已信任指纹') >= 0 && body.indexOf('当前指纹') >= 0, '同时列出已信任与当前指纹');
    clickSel('[data-act="hk-cancel"]');
    await waitFor(function () { return !UI.hostKey && S.hosts[0].up === false; }, '取消后保持未连接', 5000);
    await waitFor(function () { return !UI.connect; }, '连接流程已取消', 5000);
    assert(S.hosts[0].up === false, '取消后主机仍未连接');
    assert(S.hosts[0].hostKeyFingerprint === oldFp, '取消不修改信任指纹');
    clickSel('.host[data-id="' + S.hosts[0].id + '"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.mismatch === true; }, '再次出现指纹变更提示', 12000);
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts[0].up === true; }, '替换信任并连接成功', 15000);
    assert(S.hosts[0].hostKeyFingerprint !== oldFp, '替换后信任指纹已更新');
    assert(S.hosts[0].hostKeyFingerprint.indexOf('SHA256:') === 0, '新指纹为 SHA256');
    log('新指纹=' + S.hosts[0].hostKeyFingerprint);
    finish(true, 'phase=B ' + JSON.stringify(checks));
  }
  runMain(main);
})();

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
  async function goHome() {
    if (currentEntry().name !== 'home') { clickSel('.sall'); await waitFor(function () { return currentEntry().name === 'home'; }, '回到首页', 4000); }
    await sleep(150);
  }
  async function addMapping(rp, lp, expectWeb) {
    if (currentEntry().name !== 'rules') {
      await goHome();
      clickSel('.host[data-id="' + S.hosts[0].id + '"]');
      await waitFor(function () { return currentEntry().name === 'rules'; }, '进入映射页', 5000);
      await sleep(150);
    }
    var before = S.tunnels.length;
    setInput('#f-rhost', '');
    setInput('#f-rp', String(rp));
    setInput('#f-lp', String(lp));
    clickSel('[data-act="save-rule"]');
    await waitFor(function () { return S.tunnels.length === before + 1 && currentEntry().name === 'home'; }, '保存映射并返回首页 rp=' + rp, 8000);
    var tid = S.tunnels[S.tunnels.length - 1].id;
    await waitFor(function () { var t = tun(tid); return t && t.status === 'up' && t.probe === 'done'; }, '隧道 up+探测完成 rp=' + rp, 20000);
    var t = tun(tid);
    if (expectWeb) assert(!!t.web && t.web.title === 'FileBrowser', '网页服务识别 rp=' + rp);
    else assert(!t.web, '非网页服务识别 rp=' + rp);
    return tid;
  }
  async function main() {
    await waitAppReady();
    await waitFor(function () { return S.hosts.length === 0 && S.tunnels.length === 0 && S.keys.length === 0 && currentEntry().name === 'home'; }, '初始空状态', 8000);
    await sleep(300);
    // 1. 创建密钥 test-key (RSA 2048)
    clickSel('[data-act="go-keys"]');
    await waitFor(function () { return currentEntry().name === 'keys'; }, '进入密钥管理', 3000);
    clickSel('[data-act="open-sheet-newkey"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'newkey'; }, '创建密钥面板', 2000);
    setInput('#nk-name', 'test-key');
    clickSel('[data-act="nk-bits"][data-v="2048"]');
    await sleep(150);
    clickSel('[data-act="create-key"]');
    await waitFor(function () { return S.keys.length === 1 && !UI.sheet; }, '创建密钥完成', 20000);
    assert(S.keys[0].name === 'test-key' && S.keys[0].bits === 2048, '创建密钥 test-key (2048)');
    // 2. 添加主机 测试主机（mock 主机）
    clickSel('.sall');
    await waitFor(function () { return currentEntry().name === 'home'; }, '回到首页', 3000);
    await sleep(200);
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '进入添加主机', 3000);
    setInput('#f-name', '测试主机');
    setInput('#f-addr', HOST);
    setInput('#f-port', String(SSH_PORT));
    setInput('#f-user', USER);
    setInput('#f-pwd', PASS);
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '主机指纹确认', 8000);
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '连接成功进入映射页', 15000);
    assert(S.hosts[0].name === '测试主机', '主机已保存');
    // 3. 三条隧道：web + 两个 raw（供重启恢复验证）
    await addMapping(WEB_PORT, 18081, true);
    await addMapping(RAW_PORT, 13301, false);
    await addMapping(RAW_PORT2, 13303, false);
    assert(S.hosts.length === 1 && S.tunnels.length === 3 && S.keys.length === 1, '种子状态: 1 主机 / 3 隧道 / 1 密钥');
    assert(S.tunnels.every(function (t) { return t.status === 'up' && t.probe === 'done'; }), '三条隧道均 up 且探测完成');
    finish(true, JSON.stringify(checks));
  }
  runMain(main);
})();

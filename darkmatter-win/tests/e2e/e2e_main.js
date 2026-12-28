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
    await waitFor(function () { return S.hosts.length === 0 && currentEntry().name === 'home'; }, '初始空状态', 8000);
    assert(bodyText().indexOf('还没有隧道') >= 0, '首次打开显示空状态「还没有隧道」');
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '进入添加主机', 3000);
    setInput('#f-name', '测试甲');
    setInput('#f-addr', HOST);
    setInput('#f-port', String(SSH_PORT));
    setInput('#f-user', USER);
    setInput('#f-pwd', PASS);
    clickAct('submit-host');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '主机指纹确认面板', 8000);
    assert(UI.hostKey.hostName === '测试甲' && UI.hostKey.fingerprint.indexOf('SHA256:') === 0, '首次连接弹出 SHA256 指纹确认');
    log('指纹: ' + UI.hostKey.fingerprint + ' mismatch=' + UI.hostKey.mismatch);
    clickAct('hk-trust');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '连接成功进入映射页', 15000);
    assert(S.hosts[0].name === '测试甲' && S.hosts[0].auth === 'password' && S.hosts[0].addr === HOST, '新主机已保存并连接');
    setInput('#f-rp', String(WEB_PORT));
    setInput('#f-lp', '18081');
    clickAct('toggle-lan');
    await sleep(200);
    assert(document.getElementById('lanHint').textContent.indexOf('局域网设备可通过') >= 0, '开启局域网后提示同步变化');
    clickAct('save-rule');
    await waitFor(function () { return S.tunnels.length === 1 && S.tunnels[0].status === 'up' && S.tunnels[0].probe === 'done'; }, '隧道启动并完成探测', 15000);
    var t = S.tunnels[0];
    assert(t.web && t.web.title === 'FileBrowser', '探测识别网页服务 FileBrowser');
    assert(t.rp === WEB_PORT && t.lp === 18081, '端口对 18080 → 18081 保存正确');
    assert(t.lan === true, '局域网访问已开启');
    assert(S.hosts[0].up === true, '主机保持已连接');
    await sleep(500);
    var body = bodyText();
    assert(body.indexOf('已连接') >= 0 && body.indexOf('网页') >= 0, '首页卡片显示已连接与网页标签');
    assert(body.indexOf(':' + WEB_PORT) >= 0 && body.indexOf(':18081') >= 0, '首页卡片显示端口对');
    finish(true, JSON.stringify(checks));
  }
  runMain(main);
})();

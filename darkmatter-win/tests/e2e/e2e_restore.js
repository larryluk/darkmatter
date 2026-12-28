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
    await waitFor(function () { return S.hosts.length === 1 && S.tunnels.length === 3 && S.keys.length === 1; }, '读取已保存数据', 8000);
    await sleep(500);
    assert(S.hosts[0].name === '测试主机' && S.hosts[0].up === false, '重启后主机保留且未连接');
    assert(S.keys.length === 1 && S.keys[0].name === 'test-key', '重启后密钥保留');
    assert(S.tunnels.every(function (t) { return t.status === 'off'; }), '重启后隧道统一为已停止');
    var body = bodyText();
    assert(body.indexOf('上次有 3 条隧道在运行') >= 0, '首页显示上次运行恢复提示');
    assert(!!document.querySelector('[data-act="restore-go"]') && !!document.querySelector('[data-act="restore-ignore"]'), '恢复提示包含忽略与恢复操作');
    clickSel('[data-act="restore-go"]');
    await waitFor(function () { return S.hosts[0].up === true && S.tunnels.every(function (t) { return t.status === 'up' && t.probe === 'done'; }); }, '恢复后隧道全部连接并完成探测', 30000);
    assert(true, '恢复后 3 条隧道重新连接并完成探测');
    var t = S.tunnels.filter(function (x) { return x.rp === WEB_PORT; })[0];
    assert(!!t && !!t.web && t.web.title === 'FileBrowser', '恢复后网页服务仍被识别');
    body = bodyText();
    assert(body.indexOf('上次有 3 条隧道在运行') < 0, '恢复后提示消失');
    finish(true, JSON.stringify(checks));
  }
  runMain(main);
})();

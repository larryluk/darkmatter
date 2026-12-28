(function () {
  'use strict';
  var checks = [];
  function log(t) { try { send('e2eLog', { text: '[' + new Date().toISOString() + '] ' + t }); } catch (e) { } }
  function done(ok, summary) { try { send('e2eDone', { ok: ok, summary: summary }); } catch (e) { } }
  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  async function waitFor(fn, label, timeout) {
    var t0 = Date.now();
    while (Date.now() - t0 < timeout) {
      try { if (fn()) return true; } catch (e) { }
      await sleep(100);
    }
    throw new Error('等待超时: ' + label);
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
  async function main() {
    await waitFor(function () { return typeof S !== 'undefined' && typeof render === 'function' && S.hosts.length === 0; }, '初始空状态', 8000);
    assert(document.body.innerText.indexOf('还没有隧道') >= 0, '首次打开显示空状态「还没有隧道」');
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '进入添加主机', 3000);
    setInput('#f-name', '测试甲');
    setInput('#f-addr', '127.0.0.1');
    setInput('#f-port', '2222');
    setInput('#f-user', 'tester');
    setInput('#f-pwd', 'secret');
    clickAct('submit-host');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '主机指纹确认面板', 8000);
    assert(UI.hostKey.hostName === '测试甲' && UI.hostKey.fingerprint.indexOf('SHA256:') === 0, '首次连接弹出 SHA256 指纹确认');
    log('指纹: ' + UI.hostKey.fingerprint + ' mismatch=' + UI.hostKey.mismatch);
    clickAct('hk-trust');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '连接成功进入映射页', 15000);
    assert(S.hosts[0].name === '测试甲' && S.hosts[0].auth === 'password', '新主机已保存并连接');
    setInput('#f-rp', '18080');
    setInput('#f-lp', '18081');
    clickAct('toggle-lan');
    await sleep(200);
    assert(document.getElementById('lanHint').textContent.indexOf('局域网设备可通过') >= 0, '开启局域网后提示同步变化');
    clickAct('save-rule');
    await waitFor(function () { return S.tunnels.length === 1 && S.tunnels[0].status === 'up' && S.tunnels[0].probe === 'done'; }, '隧道启动并完成探测', 15000);
    var t = S.tunnels[0];
    assert(t.web && t.web.title === 'FileBrowser', '探测识别网页服务 FileBrowser');
    assert(t.rp === 18080 && t.lp === 18081, '端口对 18080 → 18081 保存正确');
    assert(t.lan === true, '局域网访问已开启');
    assert(S.hosts[0].up === true, '主机保持已连接');
    await sleep(500);
    var body = document.body.innerText;
    assert(body.indexOf('已连接') >= 0 && body.indexOf('网页') >= 0, '首页卡片显示已连接与网页标签');
    assert(body.indexOf(':18080') >= 0 && body.indexOf(':18081') >= 0, '首页卡片显示端口对');
    done(true, JSON.stringify(checks));
  }
  setTimeout(function () {
    main().catch(function (e) {
      var msg = e && e.message ? e.message : String(e);
      log('FAIL ' + msg);
      done(false, JSON.stringify(checks) + ' || ERROR: ' + msg);
    });
  }, 400);
})();

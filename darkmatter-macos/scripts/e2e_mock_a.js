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
  function setInput(sel, val) { var el = document.querySelector(sel); if (!el) throw new Error('找不到 ' + sel); el.focus(); el.value = val; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); }
  function clickSel(sel) { var el = document.querySelector(sel); if (!el) throw new Error('找不到 ' + sel); el.click(); return el; }
  function assert(cond, msg) { if (!cond) throw new Error('断言失败: ' + msg); checks.push('PASS ' + msg); log('PASS ' + msg); }
  async function main() {
    await waitFor(function () { return typeof S !== 'undefined' && typeof render === 'function' && S.hosts.length === 0; }, '初始状态', 8000);
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '添加主机页', 3000);
    setInput('#f-name', '测试甲'); setInput('#f-addr', '127.0.0.1'); setInput('#f-port', '2222'); setInput('#f-user', 'tester'); setInput('#f-pwd', 'secret');
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '指纹确认', 8000);
    assert(UI.hostKey.mismatch === false, '首次连接为未知指纹确认');
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '连接成功', 15000);
    assert(S.hosts[0].hostKeyFingerprint.indexOf('SHA256:') === 0, '主机指纹已信任并保存');
    log('指纹A=' + S.hosts[0].hostKeyFingerprint);
    done(true, JSON.stringify(checks));
  }
  setTimeout(function () { main().catch(function (e) { var msg = e && e.message ? e.message : String(e); log('FAIL ' + msg); done(false, JSON.stringify(checks) + ' || ERROR: ' + msg); }); }, 500);
})();

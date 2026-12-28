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
  function clickSel(sel) { var el = document.querySelector(sel); if (!el) throw new Error('找不到元素 ' + sel); el.click(); return el; }
  function assert(cond, msg) { if (!cond) throw new Error('断言失败: ' + msg); checks.push('PASS ' + msg); log('PASS ' + msg); }
  async function main() {
    await waitFor(function () { return typeof S !== 'undefined' && S.hosts.length === 1 && S.tunnels.length === 3 && S.keys.length === 1; }, '读取已保存数据', 8000);
    await sleep(500);
    assert(S.hosts[0].name === '测试主机' && S.hosts[0].up === false, '重启后主机保留且未连接');
    assert(S.keys.length === 1 && S.keys[0].name === 'test-key', '重启后密钥保留');
    assert(S.tunnels.every(function (t) { return t.status === 'off'; }), '重启后隧道统一为已停止');
    var body = document.body.innerText;
    assert(body.indexOf('上次有 3 条隧道在运行') >= 0, '首页显示上次运行恢复提示');
    assert(!!document.querySelector('[data-act="restore-go"]') && !!document.querySelector('[data-act="restore-ignore"]'), '恢复提示包含忽略与恢复操作');
    clickSel('[data-act="restore-go"]');
    await waitFor(function () { return S.hosts[0].up === true && S.tunnels.every(function (t) { return t.status === 'up' && t.probe === 'done'; }); }, '恢复后隧道全部连接并完成探测', 30000);
    assert(true, '恢复后 3 条隧道重新连接并完成探测');
    var t = S.tunnels.filter(function (x) { return x.rp === 18080; })[0];
    assert(!!t && !!t.web && t.web.title === '暗物质测试网页', '恢复后网页服务仍被识别');
    body = document.body.innerText;
    assert(body.indexOf('上次有 3 条隧道在运行') < 0, '恢复后提示消失');
    done(true, JSON.stringify(checks));
  }
  setTimeout(function () {
    main().catch(function (e) {
      var msg = e && e.message ? e.message : String(e);
      log('FAIL ' + msg);
      done(false, JSON.stringify(checks) + ' || ERROR: ' + msg);
    });
  }, 500);
})();

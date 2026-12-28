(function () {
  'use strict';
  var PEM = __PEM_JSON__;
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
  async function openRulesOf(hostId) {
    clickSel('.host[data-id="' + hostId + '"]');
    await waitFor(function () { return currentEntry().name === 'rules' && currentEntry().hostId === hostId; }, '进入主机映射页', 4000);
    await sleep(150);
  }
  async function addMapping(rhost, rp, lp, expectWeb, titleNeedle) {
    var before = S.tunnels.length;
    setInput('#f-rhost', rhost || '');
    setInput('#f-rp', String(rp));
    setInput('#f-lp', String(lp));
    clickAct('save-rule');
    await waitFor(function () { return S.tunnels.length === before + 1 && currentEntry().name === 'home'; }, '保存映射并返回首页', 8000);
    var tid = S.tunnels[S.tunnels.length - 1].id;
    await waitFor(function () { var t = tun(tid); return t && t.status === 'up' && t.probe === 'done'; }, '隧道探测完成 rp=' + rp, 25000);
    var t = tun(tid);
    if (expectWeb) {
      assert(!!t.web && t.web.title.indexOf(titleNeedle) >= 0, '识别为网页服务: ' + (t.web ? t.web.title : 'null') + ' (rp=' + rp + ')');
    } else {
      assert(!t.web, '识别为非网页服务 (rp=' + rp + ')');
    }
    return tid;
  }
  async function main() {
    await waitFor(function () { return typeof S !== 'undefined' && typeof render === 'function' && typeof send === 'function'; }, '应用初始化', 8000);
    await sleep(300);
    clickSel('[data-act="go-keys"]');
    await waitFor(function () { return currentEntry().name === 'keys'; }, '进入密钥管理', 3000);
    clickAct('open-sheet-import');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'importKey'; }, '打开导入私钥面板', 2000);
    setInput('#im-name', 'test-key');
    setInput('#im-pem', PEM);
    clickAct('do-import');
    await waitFor(function () { return S.keys.length === 1 && !UI.sheet; }, '导入私钥完成', 10000);
    assert(S.keys[0].name === 'test-key' && S.keys[0].origin === '导入' && S.keys[0].bits === 2048, '导入 RSA 2048 私钥 test-key');
    clickSel('.sall');
    await waitFor(function () { return currentEntry().name === 'home'; }, '回到首页', 3000);
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '进入添加主机', 3000);
    setInput('#f-name', '测试主机');
    setInput('#f-addr', __HOST_JSON__);
    setInput('#f-port', '22');
    setInput('#f-user', 'root');
    clickAct('auth', '[data-v="key"]');
    await sleep(200);
    assert(!!document.querySelector('[data-act="open-sheet-keys"]'), '切到密钥认证后显示密钥选择行');
    clickAct('open-sheet-keys');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'keys'; }, '密钥选择面板', 2000);
    clickSel('[data-act="pick-key"][data-id="' + S.keys[0].id + '"]');
    await sleep(200);
    clickAct('submit-host');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '真实主机指纹确认', 15000);
    log('主机指纹: ' + UI.hostKey.fingerprint + ' name=' + UI.hostKey.hostName);
    assert(UI.hostKey.fingerprint.indexOf('SHA256:') === 0, '真实主机 SHA256 指纹确认');
    clickAct('hk-trust');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '真实主机连接成功', 30000);
    assert(S.hosts[0].name === '测试主机' && S.hosts[0].auth === 'key', '密钥认证主机已保存并连接');
    var hostId = S.hosts[0].id;
    await sleep(300);
    var tRedis = await addMapping('', 16379, 16379, false, '');
    log('Redis 隧道: ' + tRedis);
    await openRulesOf(hostId);
    var tMysql = await addMapping('', 3306, 13306, false, '');
    log('MySQL 隧道: ' + tMysql);
    await openRulesOf(hostId);
    var tWeb = await addMapping('', 18080, 18082, true, '暗物质测试网页');
    log('Web 隧道: ' + tWeb);
    await sleep(500);
    var body = document.body.innerText;
    assert(body.indexOf('3 条隧道') >= 0, '首页显示 3 条隧道');
    assert(body.indexOf('网页 1') >= 0, '首页显示网页 1');
    assert(body.indexOf(':16379') >= 0 && body.indexOf(':3306') >= 0 && body.indexOf(':18082') >= 0, '隧道卡片显示三组端口');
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

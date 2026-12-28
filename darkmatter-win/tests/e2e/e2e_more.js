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
  // 本机已被占用的端口：Windows 上 RPC(135) 始终在监听；macOS 可用 2222（mock SSH 本机监听）覆盖。
  var OCCUPIED_PORT = CFG.occupiedPort || 135;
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
  async function openRules() {
    if (currentEntry().name !== 'rules') {
      clickSel('.host[data-id="' + S.hosts[0].id + '"]');
      await waitFor(function () { return currentEntry().name === 'rules'; }, '进入映射页', 5000);
    }
    await sleep(150);
  }
  async function home() {
    if (currentEntry().name !== 'home') { clickSel('.sall'); await waitFor(function () { return currentEntry().name === 'home'; }, '回到首页', 4000); }
    await sleep(150);
  }
  async function addMapping(rhost, rp, lp, expectWeb) {
    var before = S.tunnels.length;
    setInput('#f-rhost', rhost || '');
    setInput('#f-rp', String(rp));
    setInput('#f-lp', String(lp));
    clickSel('[data-act="save-rule"]');
    await waitFor(function () { return S.tunnels.length === before + 1 && currentEntry().name === 'home'; }, '保存映射并返回首页 rp=' + rp, 8000);
    var tid = S.tunnels[S.tunnels.length - 1].id;
    await waitFor(function () { var t = tun(tid); return t && t.status === 'up' && t.probe === 'done'; }, '隧道 up+探测完成 rp=' + rp, 20000);
    var t = tun(tid);
    if (expectWeb) assert(!!t.web, '识别为网页服务 rp=' + rp);
    else assert(!t.web, '识别为非网页服务 rp=' + rp);
    return tid;
  }
  async function main() {
    await waitAppReady();
    await waitFor(function () { return S.hosts.length === 0 && currentEntry().name === 'home'; }, '初始空状态', 8000);
    await sleep(300);
    // 1. 错误密码
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '添加主机页', 3000);
    setInput('#f-name', '测试甲'); setInput('#f-addr', HOST); setInput('#f-port', String(SSH_PORT)); setInput('#f-user', USER); setInput('#f-pwd', 'wrongpass');
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '指纹确认', 8000);
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return UI.connect && UI.connect.phase === 'failed'; }, '连接失败页', 12000);
    assert(UI.connect.error === '密码认证失败，请检查用户名和密码', '错误密码提示正确: ' + UI.connect.error);
    assert(bodyText().indexOf('连接失败') >= 0, '页面标题变为连接失败');
    assert(!!document.querySelector('[data-act="connect-retry"]') && !!document.querySelector('[data-act="connect-edit"]'), '失败页提供重试与修改主机信息');
    assert(S.hosts.length === 0, '连接失败不保存新主机');
    clickSel('[data-act="connect-edit"]');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form && UI.form.name === '测试甲'; }, '修改主机信息回填', 4000);
    assert(UI.form.addr === HOST && UI.form.user === USER && UI.form.pwd === 'wrongpass', '失败后返回表单且内容保留');
    setInput('#f-pwd', PASS);
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return UI.hostKey && UI.hostKey.purpose === 'connect'; }, '再次指纹确认', 8000);
    clickSel('[data-act="hk-trust"]');
    await waitFor(function () { return currentEntry().name === 'rules' && S.hosts.length === 1 && S.hosts[0].up; }, '连接成功进入映射页', 15000);
    var hostId = S.hosts[0].id;
    assert(S.hosts[0].name === '测试甲', '主机保存成功');
    // 2. 重复主机
    await home();
    clickSel('.side .tlink');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form; }, '再次添加主机', 3000);
    setInput('#f-name', '测试甲2'); setInput('#f-addr', HOST); setInput('#f-port', String(SSH_PORT)); setInput('#f-user', USER); setInput('#f-pwd', PASS);
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return S.hosts.length === 1 && currentEntry().name === 'rules'; }, '重复主机直接进入映射页', 6000);
    assert(S.hosts.length === 1, '重复主机不新增');
    assert(UI.toast === '已存在相同主机，直接连接', '重复主机提示: ' + UI.toast);
    // 3. 映射校验
    await sleep(200);
    clickSel('[data-act="save-rule"]');
    await sleep(250);
    assert(bodyText().indexOf('远程主机端口需在 1 到 65535 之间') >= 0, '远程端口为空校验');
    setInput('#f-rhost', 'abc'); setInput('#f-rp', String(WEB_PORT)); setInput('#f-lp', '18081');
    clickSel('[data-act="save-rule"]');
    await sleep(250);
    assert(bodyText().indexOf('请输入有效的 IP 或域名，留空则为 127.0.0.1') >= 0, '远程地址格式校验');
    setInput('#f-rhost', ''); setInput('#f-rp', '0');
    clickSel('[data-act="save-rule"]');
    await sleep(250);
    assert(bodyText().indexOf('远程主机端口需在 1 到 65535 之间') >= 0, '远程端口越界校验');
    setInput('#f-rp', String(WEB_PORT)); setInput('#f-lp', '0');
    clickSel('[data-act="save-rule"]');
    await sleep(250);
    assert(bodyText().indexOf('本地主机端口需在 1 到 65535 之间') >= 0, '本地端口越界校验');
    var t1 = await addMapping('', WEB_PORT, 18081, true);
    var t = tun(t1);
    assert(t.web.title === 'FileBrowser', '网页服务标题 FileBrowser');
    assert(t.lan === false, '默认仅本机访问');
    // 4. 第二条映射 + 冲突
    await openRules();
    var t2 = await addMapping('', RAW_PORT, 13301, false);
    await openRules();
    setInput('#f-rhost', ''); setInput('#f-rp', String(RAW_PORT)); setInput('#f-lp', '13302');
    clickSel('[data-act="save-rule"]');
    await sleep(300);
    assert(bodyText().indexOf('远程端口 ' + RAW_PORT + ' 已有映射') >= 0, '远程端口重复校验');
    setInput('#f-rp', String(RAW_PORT)); setInput('#f-lp', '13301');
    clickSel('[data-act="save-rule"]');
    await sleep(300);
    assert(bodyText().indexOf('本地端口 13301 已被占用') >= 0, '本地端口冲突校验');
    setInput('#f-rp', String(RAW_PORT3)); setInput('#f-lp', String(OCCUPIED_PORT));
    clickSel('[data-act="save-rule"]');
    await waitFor(function () { return UI.rules.err && UI.rules.err.indexOf('本地端口已被占用') >= 0; }, '本地端口被其他程序占用提示', 4000);
    assert(true, '本地端口被占用提示: ' + UI.rules.err);
    clickSel('[data-act="back"]');
    await home();
    // 5. 筛选
    clickSel('[data-act="set-filter"][data-v="web"]');
    await sleep(150);
    assert(document.querySelectorAll('.card').length === 1, '网页筛选仅 1 条');
    clickSel('[data-act="set-filter"][data-v="off"]');
    await sleep(150);
    assert(document.querySelectorAll('.card').length === 0 && bodyText().indexOf('没有符合条件的隧道') >= 0, '已停止筛选空提示');
    clickSel('[data-act="set-filter"][data-v="all"]');
    await sleep(150);
    assert(document.querySelectorAll('.card').length === 2, '全部筛选 2 条');
    // 6. 批量启停
    clickSel('[data-act="batch-stop"]');
    await waitFor(function () { return S.tunnels.every(function (x) { return x.status === 'off'; }); }, '全部停止', 4000);
    assert(UI.toast === '已停止 2 条隧道', '全部停止提示: ' + UI.toast);
    await sleep(200);
    clickSel('[data-act="batch-stop"]');
    await sleep(250);
    assert(UI.toast === '没有正在运行的隧道', '无运行项提示: ' + UI.toast);
    clickSel('[data-act="batch-start"]');
    await waitFor(function () { return S.tunnels.every(function (x) { return x.status === 'up' && x.probe === 'done'; }); }, '全部启动并探测完成', 15000);
    assert(S.tunnels.every(function (x) { return x.status === 'up'; }), '全部启动后均连接');
    // 7. 快捷启停
    await sleep(300);
    clickSel('[data-act="quick-toggle"][data-id="' + t1 + '"]');
    await waitFor(function () { return tun(t1).status === 'off'; }, '快捷停止', 4000);
    assert(UI.toast === '隧道已停止', '快捷停止提示: ' + UI.toast);
    await sleep(200);
    clickSel('[data-act="quick-toggle"][data-id="' + t1 + '"]');
    await waitFor(function () { return tun(t1).status === 'up' && tun(t1).probe === 'done'; }, '快捷启动并探测', 12000);
    assert(tun(t1).status === 'up', '快捷启动后连接成功');
    // 8. 详情
    await sleep(300);
    clickSel('.card[data-id="' + t2 + '"]');
    await waitFor(function () { return currentEntry().name === 'detail'; }, '进入隧道详情', 3000);
    await sleep(200);
    var detail = bodyText();
    assert(detail.indexOf('远程 :' + RAW_PORT + ' → 本地 :13301') >= 0, '详情端口对');
    assert(detail.indexOf('每 10 秒发送一次心跳') >= 0, '详情心跳周期 10 秒');
    assert(detail.indexOf('断开后自动重连') >= 0, '详情自动重连开关');
    assert(detail.indexOf('SHA256:') >= 0 && detail.indexOf('主机密钥指纹') >= 0, '详情显示主机指纹');
    clickSel('[data-act="beat-now"]');
    await sleep(200);
    assert(UI.toast === '正在发送心跳', '立即心跳提示: ' + UI.toast);
    clickSel('[data-act="toggle-retry"]');
    await waitFor(function () { return tun(t2).retryEnabled === false; }, '关闭自动重连', 3000);
    clickSel('[data-act="toggle-retry"]');
    await waitFor(function () { return tun(t2).retryEnabled === true; }, '开启自动重连', 3000);
    assert(true, '自动重连开关可切换');
    clickSel('[data-act="toggle-tunnel"]');
    await waitFor(function () { return tun(t2).status === 'off'; }, '详情停止隧道', 4000);
    assert(UI.toast === '隧道已停止', '停止隧道提示');
    await sleep(200);
    clickSel('[data-act="toggle-tunnel"]');
    await waitFor(function () { return tun(t2).status === 'up' && tun(t2).probe === 'done'; }, '详情启动隧道', 12000);
    assert(tun(t2).status === 'up', '详情启动后连接成功');
    clickSel('[data-act="back"]');
    await home();
    // 9. 密钥创建/查看/删除/导入失败
    clickSel('[data-act="go-keys"]');
    await waitFor(function () { return currentEntry().name === 'keys'; }, '进入密钥管理', 3000);
    clickSel('[data-act="open-sheet-newkey"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'newkey'; }, '创建密钥面板', 2000);
    clickSel('[data-act="create-key"]');
    await sleep(200);
    assert(UI.keyForm.err === '请填写密钥名称', '密钥名称为空校验');
    setInput('#nk-name', '测试密钥');
    clickSel('[data-act="nk-bits"][data-v="4096"]');
    await sleep(150);
    clickSel('[data-act="create-key"]');
    await waitFor(function () { return S.keys.length === 1 && !UI.sheet; }, '创建密钥完成', 20000);
    assert(S.keys[0].name === '测试密钥' && S.keys[0].bits === 4096 && S.keys[0].origin === '应用内创建', '创建 4096 位 RSA 密钥');
    assert(UI.toast === '密钥对已创建', '创建密钥提示');
    await sleep(200);
    clickSel('.kcard');
    await waitFor(function () { return currentEntry().name === 'pubkey'; }, '进入公钥页', 3000);
    await sleep(200);
    var pk = bodyText();
    assert(pk.indexOf('复制公钥') >= 0 && pk.indexOf('把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。') >= 0, '公钥页按钮与使用提示');
    assert(pk.indexOf('SHA256:') >= 0, '公钥页显示指纹');
    clickSel('[data-act="copy-pub"]');
    await sleep(200);
    assert(UI.toast === '已复制公钥', '复制公钥提示');
    clickSel('[data-act="back"]');
    await waitFor(function () { return currentEntry().name === 'keys'; }, '返回密钥管理', 3000);
    clickSel('[data-act="open-sheet-import"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'importKey'; }, '导入私钥面板', 2000);
    setInput('#im-name', '坏密钥'); setInput('#im-pem', 'hello not a key');
    clickSel('[data-act="do-import"]');
    await waitFor(function () { return !!UI.impForm.err; }, '无效私钥错误提示', 6000);
    assert(UI.impForm.err.indexOf('私钥导入失败') >= 0, '无效私钥导入失败提示');
    clickSel('[data-act="close-sheet"]');
    await sleep(200);
    clickSel('.kcard');
    await waitFor(function () { return currentEntry().name === 'pubkey'; }, '进入公钥页', 3000);
    await sleep(200);
    clickSel('[data-act="del-key-open"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'delKey'; }, '删除密钥确认', 2000);
    assert(bodyText().indexOf('删除密钥？') >= 0 && bodyText().indexOf('使用这把密钥的主机将无法再登录') >= 0, '删除密钥确认内容');
    clickSel('[data-act="close-sheet"]');
    await sleep(200);
    assert(S.keys.length === 1, '取消删除密钥不生效');
    clickSel('[data-act="del-key-open"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'delKey'; }, '删除密钥确认', 2000);
    clickSel('[data-act="del-key-go"]');
    await waitFor(function () { return S.keys.length === 0; }, '删除密钥完成', 4000);
    assert(UI.toast === '已删除密钥', '删除密钥提示');
    // 10. 设置与默认值
    clickSel('[data-act="go-settings"]');
    await waitFor(function () { return currentEntry().name === 'settings'; }, '进入设置', 3000);
    await sleep(200);
    clickSel('[data-act="set-theme"][data-v="dark"]');
    await waitFor(function () { return S.settings.themeMode === 'dark'; }, '切换黑夜主题', 3000);
    assert(document.documentElement.getAttribute('data-theme') === 'dark', '黑夜主题立即生效');
    clickSel('[data-act="set-hb"][data-v="30"]');
    await waitFor(function () { return S.settings.hbSeconds === 30; }, '心跳间隔 30 秒', 3000);
    clickSel('[data-act="toggle-default-lan"]');
    await waitFor(function () { return S.settings.defaultLan === true; }, '默认允许局域网访问', 3000);
    clickSel('[data-act="toggle-auto-reconnect"]');
    await waitFor(function () { return S.settings.autoReconnect === false; }, '新隧道自动重连关闭', 3000);
    assert(true, '设置项修改成功');
    await home();
    clickSel('.host[data-id="' + hostId + '"]');
    await waitFor(function () { return currentEntry().name === 'rules'; }, '进入映射页', 4000);
    await sleep(200);
    assert(document.querySelector('[data-act="toggle-lan"]').getAttribute('aria-checked') === 'true', '新建映射继承默认局域网开启');
    var t3 = await addMapping('', RAW_PORT3, 13303, false);
    assert(tun(t3).retryEnabled === false, '新隧道继承自动重连关闭');
    clickSel('.card[data-id="' + t3 + '"]');
    await waitFor(function () { return currentEntry().name === 'detail'; }, '查看新隧道详情', 3000);
    await sleep(200);
    assert(bodyText().indexOf('每 30 秒发送一次心跳') >= 0, '详情心跳周期切换为 30 秒');
    clickSel('[data-act="back"]');
    await home();
    // 11. 清除凭据
    clickSel('[data-act="go-settings"]');
    await waitFor(function () { return currentEntry().name === 'settings'; }, '进入设置', 3000);
    await sleep(200);
    clickSel('[data-act="open-clear-creds"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'clearCreds'; }, '清除凭据确认', 2000);
    var clearText = bodyText();
    assert(clearText.indexOf('清除所有凭据？') >= 0 && clearText.indexOf('之后需要重新输入或导入') >= 0, '清除凭据确认内容');
    clickSel('[data-act="close-sheet"]');
    await sleep(200);
    clickSel('[data-act="open-clear-creds"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'clearCreds'; }, '清除凭据确认', 2000);
    clickSel('[data-act="clear-creds-go"]');
    await waitFor(function () { return UI.toast === '已清除所有凭据'; }, '清除凭据完成', 5000);
    assert(S.hosts.length === 1 && S.tunnels.length === 3 && S.keys.length === 0, '清除凭据保留主机/映射/设置');
    await home();
    clickSel('.host[data-id="' + hostId + '"]');
    await waitFor(function () { return UI.connect && UI.connect.phase === 'failed'; }, '清除凭据后连接失败', 10000);
    assert(UI.connect.error === '请填写密码', '清除凭据后需重新输入密码: ' + UI.connect.error);
    clickSel('[data-act="connect-edit"]');
    await waitFor(function () { return currentEntry().name === 'addHost' && UI.form && UI.form.editingId === hostId; }, '进入编辑主机', 4000);
    assert(UI.form.pwd === '', '清除后编辑表单密码为空');
    setInput('#f-name', '测试甲改');
    setInput('#f-pwd', PASS);
    clickSel('[data-act="submit-host"]');
    await waitFor(function () { return S.hosts[0].name === '测试甲改' && currentEntry().name === 'home'; }, '保存主机编辑', 5000);
    assert(UI.toast === '主机信息已保存', '编辑主机保存提示: ' + UI.toast);
    // 12. 删除主机
    clickSel('[data-act="host-menu"][data-id="' + hostId + '"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'hostMenu'; }, '主机更多操作', 2000);
    clickSel('[data-act="del-host-open"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'delHost'; }, '删除主机确认', 2000);
    var delText = bodyText();
    assert(delText.indexOf('删除主机？') >= 0 && delText.indexOf('共 3 条') >= 0 && delText.indexOf('无法恢复') >= 0, '删除主机确认包含映射数量');
    clickSel('[data-act="close-sheet"]');
    await sleep(200);
    assert(S.hosts.length === 1, '取消删除主机不生效');
    clickSel('[data-act="host-menu"][data-id="' + hostId + '"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'hostMenu'; }, '主机更多操作', 2000);
    clickSel('[data-act="del-host-open"]');
    await waitFor(function () { return UI.sheet && UI.sheet.kind === 'delHost'; }, '删除主机确认', 2000);
    clickSel('[data-act="del-host-go"]');
    await waitFor(function () { return S.hosts.length === 0 && S.tunnels.length === 0; }, '删除主机及全部映射', 5000);
    assert(UI.toast === '已删除主机', '删除主机提示');
    finish(true, JSON.stringify(checks));
  }
  runMain(main);
})();

# DarkMatter Windows 测试指南

本目录包含三部分：

| 路径 | 作用 |
| --- | --- |
| `tests/DarkMatter.Tests/` | net48 控制台测试运行器（无测试框架依赖，C# 7.3），移植自 `../darkmatter-macos/Tests/TestRunner/TestRunner.swift` |
| `tests/fixtures/` | Node 本地 mock 服务：`ssh_server.js`（ssh2：密码/公钥认证、tcpip 转发）与 `test_servers.js`（HTTP 网页 + 若干原始 TCP 服务） |
| `tests/e2e/` | 由 App 注入到 WebView 页面的 E2E 脚本（`DM_E2E_SCRIPT`），通过 UI 全局对象/`data-act` 驱动界面 |

所有测试只使用临时目录与 `MemorySecretStore`（或临时目录下的 `DpapiSecretStore`），不会读写真实用户状态或 `~/.ssh`。

## 1. 构建测试运行器（macOS 宿主）

需要 `~/.dotnet/dotnet`（.NET 8 SDK，`EnableWindowsTargeting` 已开启）：

```bash
~/.dotnet/dotnet build tests/DarkMatter.Tests/DarkMatter.Tests.csproj -c Release
```

产物在 `tests/DarkMatter.Tests/bin/Release/net48/`（`DarkMatter.Tests.exe` 及依赖 dll，`net48` 程序直接依赖 Windows 上的 .NET Framework 4.8，虚拟机无需安装 SDK）。

## 2. 在 Windows 虚拟机运行单元测试

VMware Fusion 虚拟机（自备）：路径/用户/SSH 密钥由环境变量 `DM_VMX` / `DM_VM_USER` / `DM_VM_KEY` 指定（见 `scripts/vm-lib.sh`）：

```bash
VMIP=$(/Applications/VMware\ Fusion.app/Contents/Library/vmrun -T fusion getGuestIPAddress "$DM_VMX" -wait)
ssh -i "$DM_VM_KEY" "$DM_VM_USER"@$VMIP 'cmd /c "if not exist C:\\Users\\%USERNAME%\\dmtest mkdir C:\\Users\\%USERNAME%\\dmtest"'
scp -i "$DM_VM_KEY" -r tests/DarkMatter.Tests/bin/Release/net48/* "$DM_VM_USER"@$VMIP:C:/Users/$DM_VM_USER/dmtest/
# 仅单元测试（跳过 live SSH）
ssh -i "$DM_VM_KEY" "$DM_VM_USER"@$VMIP 'cmd /c "cd /d C:\\Users\\%USERNAME%\\dmtest && set DM_SKIP_LIVE=1&& DarkMatter.Tests.exe"'
```

- 输出格式：每项 `PASS ...` / `FAIL ...`，结尾 `RESULT passes=<N> failures=<M>`；`failures>0` 时退出码为 1，并列出 `FAILED CHECKS:`。
- 可按组过滤：`DarkMatter.Tests.exe live-connect`（第一个参数或环境变量 `DM_TEST_ONLY`，按组名子串匹配，例如 `validation`、`state`、`secret`、`netutil`、`probe`、`keys`、`pem`、`defaultkeys`、`appcore-settings`、`appcore-keys`、`appcore-loadreset`、`appcore-network`、`appcore-intranet`、`live-connect`、`live-tunnels`、`live-lan`、`live-hostkey`、`live-idle`）。

### 环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `DM_SKIP_LIVE` | 未设置（运行 live） | `1` = 跳过所有需要 mock SSH 服务的 live 分组（此时 392 项单元检查全部通过，无需启动 fixture；全量含 live 共 560 项）。注：392/560 取自 v1.1.5 时期日志，当前 1.2.1 测试集新增 `appcore-intranet` 分组，需重跑后更新 |
| `DM_TEST_HOST` | `127.0.0.1` | live 测试连接的 SSH/网页/原始服务主机；VM 上指向 macOS 宿主请用 `172.16.123.1` |
| `DM_TEST_SSH_PORT` | `2222` | mock SSH 端口 |
| `DM_TEST_WEB_PORT` | `18080` | mock 网页服务端口（隧道远程端口 + 探测标题 `FileBrowser`） |
| `DM_TEST_RAW_PORT` | `13300` | mock 原始 TCP 服务端口（非网页探测） |
| `DM_TEST_USER` / `DM_TEST_PASSWORD` | `tester` / `secret` | mock SSH 密码账号 |
| `DM_TEST_KEY_USER` | `keyuser` | mock SSH 公钥认证账号（接受任意公钥） |
| `DM_SKIP_IDLE` | 未设置 | `1` = 跳过约 65 秒的空闲会话释放测试（live-idle） |

> 提示：Windows 对未监听回环端口的 RST 约 2 秒后才返回，因此 live/Probe 的“拒绝连接”用例使用默认 5 秒 TCP 超时，属预期行为。

## 3. Mock 服务（tests/fixtures）

```bash
cd tests/fixtures
npm install          # 安装 ssh2；node_modules 已被根 .gitignore 忽略，勿提交
```

生成 fixture 主机密钥（任意 ed25519/rsa 私钥均可）：

```bash
mkdir -p /tmp/dmtest
ssh-keygen -q -t ed25519 -N '' -C '' -f /tmp/dmtest/hostkey_a
ssh-keygen -q -t ed25519 -N '' -C '' -f /tmp/dmtest/hostkey_b
```

启动（macOS 宿主，`BIND_HOST=0.0.0.0` 让 VM 通过 `172.16.123.1` 访问；本机测试用默认 `127.0.0.1` 即可）：

```bash
BIND_HOST=0.0.0.0 HOST_KEY_FILE=/tmp/dmtest/hostkey_a PORT=2222 node tests/fixtures/ssh_server.js
BIND_HOST=0.0.0.0 WEB_PORT=18080 RAW_PORTS=13300,13302,13305 node tests/fixtures/test_servers.js
```

`ssh_server.js` 环境变量：`PORT`(2222)、`HOST_KEY_FILE`（必填，主机私钥）、`PASSWORD`(secret)、`USERNAME`(tester，密码认证)、`KEY_USER`(keyuser，公钥认证，接受任意公钥)、`BIND_HOST`(127.0.0.1)。

`test_servers.js` 环境变量：`WEB_PORT`(18080)、`WEB_TITLE`(FileBrowser，网页 `<title>`)、`RAW_PORT`(13300) 与 `RAW_PORTS`(默认 `13300,13302,13305`，逗号分隔的原始 TCP 服务端口列表，连接后回一行 `HELLO FROM RAW SERVICE <port>`)、`BIND_HOST`(127.0.0.1)。E2E 脚本依赖 13302（restore）与 13305（more），请保留默认列表或同步 `window.__DM_E2E_CONFIG`。

在 VM 上运行完整测试（单元 + live）：

```bash
ssh -i "$DM_VM_KEY" "$DM_VM_USER"@$VMIP 'cmd /c "cd /d C:\\Users\\%USERNAME%\\dmtest && set DM_TEST_HOST=172.16.123.1&& set DM_TEST_SSH_PORT=2222&& set DM_TEST_WEB_PORT=18080&& set DM_TEST_RAW_PORT=13300&& DarkMatter.Tests.exe"'
```

如果宿主 2222/18080/13300 已被占用，可换端口（例如 2322/18082/13310）并在测试和 E2E 配置中同步。

## 4. E2E 脚本（tests/e2e）

脚本由 App 通过 `DM_E2E_SCRIPT` 在文档创建阶段（页面脚本之前）注入。每个脚本都会：

1. 自等待：轮询直到 `document.readyState` 就绪且 `window.S`、`window.UI`、`window.send`、`window.render`、`window.currentEntry`、`window.tun`、`window.dmReceive` 均存在（最多 20 秒）；
2. 通过 `data-act` 选择器、`#f-*` 输入与 `UI.*`/`S` 全局状态驱动界面并断言（沿用 macOS UI 的控件与文案）；
3. 结束时调用 `send('e2eDone', { ok, summary })`，过程日志用 `send('e2eLog', { text })`。

App 侧环境变量（与 macOS 一致）：`DM_E2E_SCRIPT`（注入脚本路径）、`DM_E2E_OUT`（结果 JSON 输出路径，日志追加到 `<out>.log`）、`DM_E2E_QUIT=1`（完成后退出 App）、`DM_STATE_DIR`（隔离的状态目录，建议每个场景独立）、`DM_SSH_DIR`（隔离的 `~/.ssh` 目录）。

### 主机/端口配置

脚本顶部默认指向宿主 mock 服务：`HOST=172.16.123.1`、`SSH_PORT=2222`、`WEB_PORT=18080`、`RAW_PORT=13300`、`RAW_PORT2=13302`、`RAW_PORT3=13305`、`OCCUPIED_PORT=135`（本机已被占用的端口，用于 e2e_more 的端口占用校验；Windows 上 RPC 135 始终监听）、`USER=tester`、`PASS=secret`。可用 `window.__DM_E2E_CONFIG = { host, sshPort, webPort, rawPort, rawPort2, rawPort3, occupiedPort, user, password }` 覆盖（在注入 E2E 脚本之前注入该对象即可），或直接修改各脚本顶部变量。

### 场景与启动方式

在 VM 上把 `tests/e2e/*.js` 复制到 `C:\Users\%USERNAME%\dmtest\e2e\`；App 必须在已登录的交互式桌面会话中运行（例如 `schtasks /run` 或在该桌面直接启动）。每个场景用独立的 `DM_STATE_DIR` 保证初始为空白状态（不会触碰真实 `%APPDATA%\DarkMatter`）。

```bat
REM 示例：e2e_main（首次连接 + 指纹信任 + 网页映射探测）
set DM_STATE_DIR=C:\Users\%USERNAME%\dmtest\state-main
set DM_SSH_DIR=C:\Users\%USERNAME%\dmtest\ssh-main
set DM_E2E_SCRIPT=C:\Users\%USERNAME%\dmtest\e2e\e2e_main.js
set DM_E2E_OUT=C:\Users\%USERNAME%\dmtest\e2e_main_result.json
set DM_E2E_QUIT=1
"C:\path\to\DarkMatter.App.exe"
REM 等待 e2e_main_result.json 出现，内容 {"ok":true,"summary":"[...]"}
```

| 脚本 | 依赖 | 覆盖 |
| --- | --- | --- |
| `e2e_main.js` | 空白状态；mock 服务（web 18080） | 空状态「还没有隧道」→ 添加主机 → 首次 SHA256 指纹确认 → 连接成功 → 开启局域网 → 添加 18080→18081 映射 → 探测识别 `FileBrowser` → 首页卡片显示已连接/网页/端口对 |
| `e2e_more.js` | 空白状态；mock 服务（web 18080；raw 13300、13305） | 错误密码提示与失败页、重试/修改主机信息、重复主机直达、映射校验（端口/域名/远程重复/本地冲突/本地被占）、非网页探测、筛选、批量启停、快捷启停、隧道详情与心跳/重试开关、密钥创建（4096）/公钥页/无效导入/删除、设置项与继承（主题/心跳/默认局域网/自动重连）、清除凭据与重新编辑、删除主机 |
| `e2e_hostkey.js` | 同一 `DM_STATE_DIR` 连续两次启动；先 `hostkey_a` 后 `hostkey_b`（同端口） | 启动 1（`S.hosts.length===0`，Phase A）：首次连接未知指纹确认并信任；启动 2（已有主机，Phase B）：指纹变更提示（标题/中间人风险/已信任与当前指纹）→ 取消保持未连接且不改信任 → 再次连接并「信任」替换指纹后连上 |
| `e2e_restore_seed.js` → `e2e_restore.js` | 同一 `DM_STATE_DIR` 两次启动；mock 服务（web 18080；raw 13300、13302） | Seed：创建密钥 `test-key`(2048)、添加主机 `测试主机`、三条隧道（18080→18081、13300→13301、13302→13303）均 up 且探测完成；重启后 `e2e_restore.js`：主机保留未连接、隧道全部 `off`、「上次有 3 条隧道在运行」提示与忽略/恢复按钮 → 点击「恢复」→ 主机与 3 条隧道恢复 up+探测完成，网页标题仍为 `FileBrowser` |

`e2e_restore_seed.js` 是 Windows mock 环境对 macOS `e2e_restore.js` 前置状态（原依赖前一次真实主机配置）的补充：种子完成后用 `DM_E2E_QUIT=1` 退出，再以相同 `DM_STATE_DIR`、`DM_E2E_SCRIPT=...e2e_restore.js` 重新启动。

若某步失败，结果 JSON 为 `{"ok":false,"summary":"[...] || ERROR: 等待超时: ..."}`，`<out>.log` 内有逐条 PASS/FAIL 与原生日志。

## 5. 覆盖概览（tests/DarkMatter.Tests）

- `ValidationTests`：`DMValidation` 端口/远程主机/IPv6/域名/退避 2-4-8/默认协议/网页端口/时长/指纹分组/idle 归一化/Settings 与 PersistedState 归一化。
- `StateStoreTests`：状态保存与读回、camelCase 字段（含 `tunnel.name`、`settings.intranetEnabled`、`intranet`）、`.bak` 备份与损坏回退、旧版缺 `idleMinutes`/`name`/`intranetEnabled`/`intranet` 兼容、空/null/非法值归一化、state.json 不含私钥与 password 密钥字段。
- `SecretStoreTests`：`MemorySecretStore` 增删改查/隔离；`DpapiSecretStore`（Windows）DPAPI 加密落盘（无明文）、覆盖、重开读回、删除、特殊账号名不越目录、`DM_SECRET_DIR` 生效。
- `NetUtilTests`：空闲/占用端口（含仅 LAN 地址监听）、`TcpCheck` 命中/Refused/空主机 DnsFailure、`LanIpAddress`、`Sha256Fingerprint` 与 KeyTools 指纹一致。
- `ProbeTests`：超时常量、`ProbeFailureTracker` 连续 3 次失败/成功清零/独立计数/Reset/自定义上限、`ExtractTitle`、拒绝连接/HTTP 超时/非 HTTP/网页标题/wantHttp=false 分类。
- `KeyToolsTests`：RSA 2048/3072/4096 生成（PKCS#1 PEM、ssh-rsa 公钥、SHA256 指纹自校验、bits）、normalize 往返与首尾空白、非法位数与无效 PEM 文案、异步 API。
- `PemFileTests`：空文件/过大/恰好 128 KB/二进制 NUL/非法 UTF-8/纯空白/有效文件取名/`.PEM`/无扩展名/缺失文件文案。
- `DefaultKeysTests`：临时 ~/.ssh fixtures（真实 ED25519 OpenSSH 私钥 + KeyTools 生成的 RSA）扫描字段/排序/稳定 id（`dk_`+路径 SHA256 前 24 hex）/指纹/公钥、跳过隐藏（点前缀与 Windows Hidden 属性）、`.pub`、`config`、`known_hosts`、加密、空文件、重复指纹去重、reparse 符号链接（权限不足时 WARN 跳过）、缺失目录 signature 标记与稳定性；AppCore 集成：`DefaultKeys` 加载、`GetKey`/`IsDefaultKey`/`GetKeyPrivate` 原文、不进 SecretStore、snapshot/meta、state.json 无默认密钥、refresh 增删变化、`DeleteKey(default)` 提示、`ClearCredentials` 保留默认密钥。
- `AppCoreTests`（live-lan）：`lan=true` 隧道绑定 `0.0.0.0`，经 `127.0.0.1` 与 LAN IP 均能转发 HTTP 数据，停止后端口释放（回归 SSH.NET 在 .NET Framework 下无法直接绑定 0.0.0.0 的问题）。
- `AppCoreTests`（非 live）：设置项/主题事件/`SetSystemDark`/state.json 持久化与恢复；密钥创建/导入/删除/校验与持久化；重启加载归零（主机 `up=false`、隧道 `off`/计数清零/探测与错误清空、`lastUp` 与配置保留）；网络切换宽限（宽限期内不拆、恢复取消清理并复位 hb/retryIn、超时清理 `网络已断开`）；`appcore-intranet`：`setIntranetEnabled` 持久化、`addIntranet` 校验/直连 HTTP 探测成功/非网页服务/不可达/重复、`deleteIntranet`、`renameTunnel` 与 `addTunnel` 隧道名、`SaveHostAsync` 仅保存不连接。
- `AppCoreTests`（live，需 fixture 或 `DM_SKIP_LIVE=1` 跳过）：密码/密钥认证连接与指纹确认流程、连接步骤、会话列表、state.json 无凭据、编辑主机（运行中保存断开/未连接保存）、重复主机直达、断开/重连、错误密码文案、重试与修改主机回填；隧道校验/冲突/端口被占、网页与非网页探测、启停/心跳/重试开关/立即重连、批量启停、重启重置与 `RestoreLastAsync`、清除凭据、删除隧道/主机与端口释放、事件日志；主机指纹 mismatch 取消/替换（连接与隧道两种用途）；空闲 1 分钟自动释放会话（约 65 秒，`DM_SKIP_IDLE=1` 可跳过）。

说明：Windows 版没有 `ssh-keygen`/`nettop` 依赖，默认密钥解析与主机密钥获取均在 Core 内完成；`TrafficSample`/`SSHPaste` 等 macOS 专属功能不在本套件范围内。

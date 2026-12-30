# 暗物质 Windows 版 · QA 执行报告

日期：2026-12-26　｜　版本：1.2.1（文档对齐当前代码）　｜　平台：Windows 10 x64（22H2，19045.6466，VMware Fusion 虚拟机，DPI 192）　｜　构建：.NET Framework 4.8 / WinForms + WebView2（SDK 1.0.1518.46）/ SSH.NET 2026.0.1

> **口径说明（2026-12-28 核对）**：标题版本已对齐当前代码 1.2.1；但第 2 节的自动化测试结果写于 v1.1.5 时期 —— 核心测试日志 `docs/qa/windows-core-test-run.log` 中仍为 `AppCore.Version 1.1.5` 断言，且不含当前测试集新增的 `appcore-intranet` 分组（含内网模式、隧道名相关断言）。因此 560/392/168 不能当作 v1.2.1 基线，待 1.2.1 重新执行后更新。

目标平台：**Windows 7 SP1 及以上**（x64 / x86；Windows 7 通过 net48、Win7 兼容清单与 API 容错支持，WebView2 Runtime 需 109.x；本机实测环境为 Windows 10 x64）。

## 1. 结论

- Release 构建：Core / App / Tests 均 **0 警告、0 错误**；`dist/DarkMatter/` 与 `dist/DarkMatter-win-1.2.1.zip` 已生成。
- 核心自动化测试（Windows VM 实跑 .NET Framework 4.8）：**560 / 560 通过**（392 项单元/集成 + 168 项 live SSH / 隧道 / 宿主密钥 / 空闲释放 / LAN 转发，live 依赖宿主 mock 服务；该数字来自 v1.1.5 时期日志，尚未在 1.2.1 上重跑，见上方口径说明）。
- 真实 App E2E（WebView2 注入脚本、真实 UI 与原生核心、Windows 桌面会话）：**6 个场景 97 项断言全部通过**。
- 界面：与 macOS 版共用同一套 UI 源（`index.html` / `app.css` / `app.js`），按平台与功能差异维护；当前 `index.html`、`logo.png` 与 macOS 版一致，`app.css` / `app.js` 已有平台与功能差异，不再逐字节一致。Windows 实际界面截图见 `docs/screenshots/`。
- 未发现未解决的 P0 / P1 缺陷；已知未自动化项与平台限制见 §6。

## 2. 自动化验证结果

### 2.1 核心测试（tests/DarkMatter.Tests，net48）

| 范围 | 检查项 | 结果 |
| --- | --- | --- |
| 单元 / 集成（`DM_SKIP_LIVE=1`） | 校验、状态读写与备份、Memory/DPAPI 凭据存储、端口/网络工具、服务探测与失败阈值、RSA 密钥生成/导入、PEM 文件校验、默认密钥扫描、AppCore 设置/密钥/网络宽限 | **392 / 392 通过** |
| live：SSH 连接与主机密钥 | 密码/密钥认证、首次指纹确认、错误密码/重试/编辑、重复主机、指纹变更取消/替换、主机与隧道两种指纹确认用途 | 通过 |
| live：隧道与映射 | 参数/域名/端口校验、冲突/占用、网页与非网页探测、启停/心跳/重试开关/立即重连、批量启停、重启恢复、清除凭据、删除主机/隧道、事件日志与会话 | 通过 |
| live：空闲释放 | 1 分钟空闲自动释放控制会话 + toast | 通过 |
| live：LAN 转发（本轮新增回归） | `lan=true` 隧道绑定 `0.0.0.0`、本机 127.0.0.1 与 LAN IP 均可达并转发 HTTP 数据、停止后端口释放 | **11 / 11 通过** |
| **合计** | `RESULT passes=560 failures=0`（完整日志：`docs/qa/windows-core-test-run.log`） | **560 / 560** |

> 注：`docs/qa/windows-core-test-run.log` 为 v1.1.5 时期产物（含 `PASS AppCore.Version 1.1.5`），未包含当前测试集新增的 `appcore-intranet` 分组；当前 1.2.1 代码的基线需重跑后更新。

测试环境变量：`DM_TEST_HOST=172.16.123.1`、mock SSH 2222、网页 18080、原始 TCP 13300/13302/13305（`tests/fixtures`，`BIND_HOST=0.0.0.0`，VM 经宿主网关访问）。

### 2.2 真实 App E2E（DM_E2E_SCRIPT 注入，Windows 桌面会话）

| 场景脚本 | 覆盖 | 断言数 | 结果 | 结果文件 |
| --- | --- | --- | --- | --- |
| `e2e_main.js` | 首次空状态 → 添加主机 → 首次 SHA256 指纹确认 → 连接成功 → 开启局域网 → 添加 18080→18081 映射 → 探测 `FileBrowser` → 首页卡片（含 LAN 模式） | 10 | 通过 | `docs/qa/windows-e2e-results/e2e_main.json` |
| `e2e_more.js` | 错误密码/重试/修改信息、重复主机、映射各项校验与占用、网页/非网页探测、筛选、批量启停、快捷启停、详情/心跳/重试、密钥创建(4096)/公钥/删除/无效导入、主题/设置继承、清除凭据、编辑/删除主机 | 59 | 通过 | `e2e_more.json` |
| `e2e_hostkey.js`（Phase A） | 首次连接未知指纹确认并信任、保存指纹/公钥数据 | 5 | 通过 | `e2e_hostkey_a.json` |
| `e2e_hostkey.js`（Phase B） | 更换服务端主机密钥：指纹变更拦截、中间人提示、取消保持未连接且不改信任、替换信任后连接成功 | 8 | 通过 | `e2e_hostkey_b.json` |
| `e2e_restore_seed.js` | 种子：创建密钥 `test-key`、主机、三条映射（18080/13300/13302）全部 up 且探测完成 | 7 | 通过 | `e2e_restore_seed.json` |
| `e2e_restore.js` | 重启：主机/密钥保留、隧道归零、上次运行恢复提示 → 恢复 → 三条隧道重新连接并探测、提示消失 | 8 | 通过 | `e2e_restore.json` |
| **合计** | | **97** | **全部通过** | `dist/e2e-results/` 同步保留 |

E2E 使用独立状态目录（`DM_STATE_DIR` / `DM_SSH_DIR` / `DM_SECRET_DIR`），不触碰真实用户配置；`DM_E2E_QUIT=1` 在每个场景结束后退出 App。

### 2.3 界面与交互证据

- Windows 截图（Windows 10，192 DPI，实际运行 `DarkMatter.exe`，经 OCU 桌面抓取）：
  - `docs/screenshots/windows-home-restore.png`：首次重启后的恢复提示与 3 条已停止隧道。
  - `docs/screenshots/windows-home-connected.png`：恢复后 3 条隧道已连接，网页/ TCP 标签、延迟、心跳线与端口对。
  - `docs/screenshots/windows-settings.png`：设置页（外观/连接/空闲释放/安全）。
- macOS 参考截图：`docs/screenshots/macos-home-reference.png`（侧栏 + 双列卡片 + 网页服务浮动入口布局一致）。
- 界面文案/结构比对：与 macOS 版共用同一套 UI 源（`index.html` / `app.css` / `app.js`），当前存在平台文案与功能差异（如内网模式、隧道名等），不再声称与 macOS 版字节一致。
- 托盘状态面板与托盘动作在开发期用临时 harness 做过渲染/动作核对（light/dark、空状态、5 行滚动、批量与行按钮、tooltip；脚本未入库，不可复跑）；未做真实鼠标点击托盘图标的自动化。

### 2.4 补充 UI 烟测（Windows VM，开发期核对，脚本未入库）

- WebView2 桥接 shim（`window.webkit.messageHandlers.dm` → `chrome.webview.postMessage`）与 `window.dmReceive` 事件正常。
- `setThemeMode` dark/light/system 往返、系统主题注册表切换（实时广播 `WM_SETTINGCHANGE`）时 `SYS.dark` 与 `data-theme` 跟随；之后已恢复系统设置。
- 关闭主窗口（用户关闭/外部 WM_CLOSE）隐藏到托盘且进程存活；设置页显示 `· Windows`，无 `macOS`/`Keychain` 残留文案。

## 3. 构建与产物

```
dotnet build src/DarkMatter.Core/DarkMatter.Core.csproj -c Release   → 0 warnings, 0 errors
dotnet build src/DarkMatter.App/DarkMatter.App.csproj -c Release    → 0 warnings, 0 errors
dotnet build tests/DarkMatter.Tests/DarkMatter.Tests.csproj -c Release → 0 warnings, 0 errors
dist/DarkMatter/DarkMatter.exe（AnyCPU, ILONLY；net48）
dist/DarkMatter/ui/{index.html,app.css,app.js,logo.png}
dist/DarkMatter/runtimes/win-{x64,x86,arm64}/native/WebView2Loader.dll
dist/DarkMatter-win-1.2.1.zip
```

## 4. 功能验收矩阵（对应 docs/qa 模块）

| 模块 | 覆盖 | 验证方式 / 状态 |
| --- | --- | --- |
| 主机连接（01-HOST） | 添加/编辑/删除、密码与密钥认证、必填/端口校验、重复主机、首次指纹确认、变更拦截/替换、错误密码/重试/修改信息 | Core live 测试 + e2e_main / e2e_more / e2e_hostkey 通过 |
| 隧道与映射（02-TUNNEL） | 新建/校验/冲突/占用、启停、心跳、探测、退避重连、立即重连、批量、恢复、详情、搜索/筛选、场景模板、ssh -L 解析、活动会话/事件/空闲释放、LAN 访问 | Core live 测试 + e2e_more / e2e_restore / live-lan 通过；场景模板与 ssh -L 解析由共享 UI 的 app.js 实现，e2e_more 未覆盖（见 §6） |
| 网页服务（03-WEB） | 网页识别（标题/协议/状态）、网页入口打开系统浏览器、非网页与不明确分类 | Core probe 测试 + e2e_main/e2e_more 通过；macOS 版已不内置浏览器，原「应用内标签页/历史/刷新」类用例按平台适配为不适用 |
| 密钥管理（04-KEY） | 创建 RSA 2048/3072/4096、公钥/指纹、导入校验、PEM 文件读取、默认密钥扫描（只读）、删除确认、导出提示 | Core 测试 + e2e_more 通过；导出/选择的原生文件对话框本体需人工（见 §6） |
| 设置（05-SETTINGS） | 跟随系统/白天/黑夜、心跳 10/30/60、默认局域网、自动重连、空闲释放、清除凭据、版本/关于 | Core + e2e_more + §2.4 通过 |
| 稳定性与适配（06-STABILITY） | 重启状态保留/归零/恢复提示、重复操作、宽限断网恢复、长时间运行 | Core（重启/网络宽限/空闲释放）+ e2e_restore 通过；30 分钟长稳人工未跑 |
| 安全（07-SECURITY） | 凭据不落 state.json、DPAPI 密文存储、默认密钥只读不写、主机指纹校验/变更拦截、危险操作二次确认 | Core 测试（明文/泄漏断言、DPAPI）+ e2e_hostkey + e2e_more 通过 |

## 5. 本轮发现的缺陷与修复

1. **LAN 模式隧道启动失败（Windows 专属，P0）**：SSH.NET `ForwardedPortLocal` 在 .NET Framework 下用 `Dns.GetHostAddresses("0.0.0.0")` 解析绑定地址会抛 `ArgumentException`，导致 `lan=true` 的映射无法启动（macOS 版正常，qa 的既有测试未覆盖 LAN 启动）。
   - 修复：新增 `src/DarkMatter.Core/DmForwardedPortLocal.cs`（`lan=true` 时 SSH 转发绑定临时回环端口，用户端口由本地 `0.0.0.0` TCP 监听代理进 SSH 转发；非 LAN 仍直接监听 `127.0.0.1:lp`），`SSHService.AddForward` 改用该类型。
   - 复验：`live-lan` 11/11（loopback + LAN IP 数据转发 + 端口释放）；`e2e_main`（开启局域网）与 `e2e_more`（继承默认局域网）全部通过。
2. **默认密钥扫描未过滤 Windows Hidden 文件**（qa 发现）：`DefaultKeys` 增加 Windows 隐藏/系统属性与 reparse point 跳过，修复并复验。
3. **LAN 地址独占监听的端口占用未被识别**（qa 发现）：`NetUtil.IsLocalPortFree(port, true)` 增加 `GetActiveTcpListeners()` 检查，修复并复验。
4. **E2E 占用端口用例假设错误（测试脚本，非产品缺陷）**：`e2e_more.js` 原用宿主 mock SSH 端口 2222 作为本机占用端口，Windows VM 上 2222 并非本机监听；改为可配置 `occupiedPort`，默认 135（Windows RPC 始终监听）。
5. **VM E2E 编排脚本**：结果轮询改用 PowerShell `Test-Path`（避免 Windows OpenSSH 下 cmd 括号解析问题）；每次运行前清理旧结果文件，避免 `--preserve-state` 读到上次结果。

## 6. 未自动化 / 已知限制（未伪装为通过）

- **Windows 7 真机**：本机仅有 Windows 10 22H2 虚拟机；未在 Windows 7 SP1 真机运行。已做：`net48` 目标、Win7/8/8.1/10 `supportedOS` 清单、`dpiAware`、Win7 无深色模式按浅色、系统 API 版本判断；Win7 需安装 .NET Framework 4.8 与 WebView2 Runtime 109.x（可放 `WebView2Runtime/` 固定版目录）。
- **原生文件对话框**：`pickPem`（OpenFileDialog）与 `exportKey`（SaveFileDialog）未自动化点击；文件读取/保存核心逻辑由 Core 测试覆盖，对话框取消/选择路径需人工验证。
- **托盘真实鼠标交互**：NotifyIcon 创建/隐藏窗口后驻留由代码核对；通知区域图标的真实点击/弹出定位未自动化；托盘面板渲染与按钮动作来自开发期临时 harness（未入库，不可复跑）。
- **场景模板与 ssh -L 解析**：由共享 UI 的 `app.js` 实现，`e2e_more` 的 59 条断言未覆盖模板/ssh -L，需人工或补 E2E 验证。
- **docs/qa 用例文档现状**：本目录 `docs/qa/` 是共享的 141 条旧版用例，未做 Windows 平台适配（仍含手机/平板/应用内网页工作区等不适用描述），也未覆盖 1.2.1 新增的内网模式/隧道名/主机多选筛选；逐条结果未登记、没有 Windows 版执行追踪表（目录内只有 macOS 的 `TEST-EXECUTION-TRACKING-macOS.csv`）。
- **网络适配器真实断开**：网络恢复逻辑由 Core 宽限测试覆盖（断开宽限 2.5s、恢复/超时清理），未在 VM 真实禁用网卡。
- **长时间稳定性（30 分钟）+ 真实远程主机**：未跑；本地 mock 环境完成全流程。
- **流量统计**：macOS 使用 `nettop` 采样 `sent/read`；Windows 版不伪造数据，`SessionInfo.sent/read` 为空，界面显示为 `—`。
- **网页工作区**：与 macOS 版一致，不内置浏览器（系统默认浏览器打开），docs/qa/03-WEB 中应用内标签/历史/刷新类用例不适用。
- **Win7 WebView2 固定运行时**：仓库不内置约 100MB+ 的 Runtime 109 二进制；提供 `assets/WebView2Runtime` 打包入口与中文缺运行时提示，需在 Win7 机器上安装 Runtime 109 或放入固定版。

## 7. 证据索引

- 核心测试完整输出：`docs/qa/windows-core-test-run.log`（RESULT passes=560 failures=0）
- E2E 结果与日志：`docs/qa/windows-e2e-results/`（6 个结果 JSON + `<out>.log`）
- 界面截图：`docs/screenshots/windows-home-restore.png`、`windows-home-connected.png`、`windows-settings.png`、`macos-home-reference.png`
- 测试脚本与说明：`tests/README.md`、`tests/e2e/`、`tests/fixtures/`、`tests/DarkMatter.Tests/`
- 构建与 VM 脚本：`scripts/build.sh`、`scripts/build.ps1`、`scripts/vm-e2e.sh`、`scripts/start-fixtures.sh`、`scripts/ocu_client.py`

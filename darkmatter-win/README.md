# 暗物质 · Windows 版

鸿蒙端「暗物质」的 Windows 原生迁移实现（v1.2.2），功能与交互对齐 `../darkmatter-macos`。

- 目标平台：**Windows 7 SP1 及以上**（x64 / x86，Windows 10/11 已实测）
- 技术栈：.NET Framework 4.8 · C# 7.3 · WinForms · Microsoft Edge WebView2（SDK 1.0.1518.46）· SSH.NET 2026.0.1 · Windows DPAPI
- 界面：与 macOS 版共用同一套 UI 源（`index.html` / `app.css` / `app.js`），按平台与功能差异维护（不再逐字节一致），通过 WebView2 承载；JS 桥接协议与 macOS 版一致
- SSH：进程内 SSH.NET，不再依赖 `ssh.exe` / `ssh-agent` / `known_hosts` 临时文件；每主机一条连接，每条映射一个 `ForwardedPortLocal`
- 凭据：密码与私钥用 Windows DPAPI（CurrentUser）加密保存在 `%LOCALAPPDATA%\DarkMatter\secrets`；`state.json` 不含任何密码或私钥

## 功能清单（与 macOS v1.2.2 对齐）

- **主机管理**：添加 / 编辑 / 删除主机；密码或密钥认证；端口与必填校验；重复主机拒绝保存；保存后只保存主机、不自动连接（隧道启动时自动建立连接）；主机指纹首次确认、变更拦截与替换信任。首页 `+` 直接进入添加主机；「新建隧道」入口在侧边栏主机的「更多」菜单内。
- **内网模式**：设置页「启用内网模式」开启后，侧边栏最前显示固定主机「内网」。可在「添加内网网页」页填写远程主机 IP 与端口（直接对该地址 HTTP/HTTPS 探测，不经 SSH、不保存凭据，只有网页服务才允许创建）；内网条目显示在隧道列表与「网页服务」面板中，点击用系统默认浏览器打开；关闭开关隐藏但保留数据。
- **隧道名与主机筛选**：新建隧道可选填「隧道名」，隧道卡片与详情显示并可在详情「修改隧道名」中修改或清空，搜索匹配隧道名；点击侧边栏主机（含「内网」）多选筛选隧道列表（与搜索区已选主机同一状态、再次点击取消、「全部隧道」清空）。
- **映射规则**：远程主机（留空为 127.0.0.1）、远程端口、本地端口（默认同远程）、允许局域网访问；IP/域名/端口校验；本地端口冲突、远程重复映射、本地端口被其他程序占用提示；保存并立即开启隧道；场景模板与 `ssh -L` 命令解析导入（UI 内完成）。
- **隧道运行**：单条启停、全部启停、快捷启停、心跳（10/30/60 秒）与服务探测、延迟显示、断开后按 2/4/8 秒退避自动重连（可单条关闭）、立即重连、上次运行恢复提示、详情页运行时长/上次心跳/重连次数/主机密钥指纹/地址复制。
- **活动会话 / 事件 / 空闲释放**：每主机活动会话（运行时长、隧道数）、每条隧道最近 50 条连接事件、空闲超过设置分钟自动释放 SSH 会话（0 = 关闭）。流量字段在 Windows 版保持为空（macOS 用 `nettop` 采样，Windows 无等价物，不伪造数据）。
- **密钥管理**：创建 RSA 2048/3072/4096（默认 3072）、粘贴导入 OpenSSH/PEM RSA 私钥、文件导入（128 KB 上限与文本校验）、公钥复制、SHA256 指纹、导出私钥（明文提示 + 系统保存面板）、删除确认。自动读取 `%USERPROFILE%\.ssh` 下已有的未加密默认密钥（RSA / ED25519 / ECDSA），只读使用：不复制、不写入凭据库或 `state.json`，不可在应用内导出或删除；应用重新激活时自动刷新。
- **设置**：跟随系统/白天/黑夜三态外观；心跳间隔；新建映射默认局域网访问；新隧道自动重连；空闲会话自动释放；清除所有凭据（二次确认）；密钥管理与版本信息。
- **网页服务**：不内置浏览器。识别为网页的隧道可在首页卡片、详情页或「网页服务」面板中一键用系统默认浏览器打开 `http://127.0.0.1:<本地端口>`。
- **托盘后台运行**：关闭主窗口后隐藏到系统托盘（任务栏不再显示），连接与心跳继续；托盘左键弹出与 macOS 菜单栏 popover 等价的状态面板（隧道简要状态与映射信息、单独或全部启停、打开主窗口、退出）；托盘右键菜单提供打开主窗口/退出；退出应用关闭全部连接并持久化。
- **安全**：密码与私钥只保存在 DPAPI 密文存储；危险操作二次确认；主机指纹变更拦截；`state.json` 仅含非敏感配置。
- **应用内更新**：启动时后台每日检查一次共享发布清单 `update.json`（可在设置页手动「检查更新」）；发现新版本后静默下载并校验大小与 SHA256，校验通过才在侧栏「设置」显示小红点；设置页「更新」区块显示「发现新版本 vX / 已下载完成」与「立即更新」，点击后由隐藏的 PowerShell 辅助脚本等待进程退出、解压并 robocopy 覆盖安装目录后重启新版本。不弹窗、不自动 toast 提示新版本。

## 平台适配（macOS → Windows）

| 能力 | macOS 版 | Windows 版 |
| --- | --- | --- |
| 界面壳 | AppKit + WKWebView | WinForms + WebView2 |
| SSH / 转发 | 系统 `/usr/bin/ssh` ControlMaster + `-O forward` | SSH.NET `SshClient` + `ForwardedPortLocal`（进程内；LAN 模式经 `DmForwardedPortLocal` 本地代理绑定 `0.0.0.0`） |
| 主机指纹 | `ssh-keyscan` + 本地 SHA256 | SSH 握手 `HostKeyReceived` 捕获原始主机公钥并本地计算 SHA256 |
| 凭据库 | macOS Keychain | Windows DPAPI（CurrentUser）加密文件 |
| 密钥生成/校验 | `ssh-keygen` | BouncyCastle / SSH.NET（RSA 2048/3072/4096） |
| 文件选择 | NSOpenPanel / NSSavePanel | OpenFileDialog / SaveFileDialog |
| 后台运行 | 菜单栏 `NSStatusItem` + NSPopover | 系统托盘 `NotifyIcon` + 状态弹出面板 |
| 系统主题 | NSAppearance | 注册表 `AppsUseLightTheme` + `UserPreferenceChanged`（Win7 按浅色） |
| 网络恢复 | NWPathMonitor | `NetworkChange` 事件 + 2.5 秒宽限 |
| 网页服务 | 系统默认浏览器打开 | 系统默认浏览器打开（`UseShellExecute`） |

### Windows 7 兼容说明

- 目标框架 `.NET Framework 4.8`（Windows 7 SP1 可安装 .NET Framework 4.8）；已启用 Win7/8/8.1/10 `supportedOS` 清单与 DPI 声明。
- 新系统 API（深色标题栏 `DwmSetWindowAttribute`、系统深色模式）均按系统版本容错；Win7 下按浅色/系统默认外观工作。
- WebView2：Win7 最后受支持的 Runtime 是 **109.0.1518.78**，本项目固定使用 SDK `1.0.1518.46` 以兼容该运行时；Win10/11 使用系统已安装的 Evergreen Runtime。若目标机缺少运行时，应用会给出中文提示。可将 109 固定版运行时放到程序目录 `WebView2Runtime/`（构建脚本会自动打包 `assets/WebView2Runtime` 若存在）。

## 构建

前置：.NET SDK 8（仅用于在 macOS/Linux 交叉编译 net48）或 Windows 上的 .NET SDK / MSBuild；构建时通过 NuGet 还原 `Microsoft.NETFramework.ReferenceAssemblies.net48`。

```bash
# macOS 宿主机（已验证）
bash scripts/build.sh
# 或 Windows PowerShell
pwsh scripts/build.ps1
```

产物：`dist/DarkMatter/`（`DarkMatter.exe`、依赖 DLL、`ui/`、`runtimes/win-x64|x86|arm64/native/WebView2Loader.dll`）与 `dist/DarkMatter-win-1.2.2.zip`。

手动构建：`dotnet build src/DarkMatter.App/DarkMatter.App.csproj -c Release`。

## 验证结果（Windows 10 22H2 VM 实测）

- 核心自动化测试（net48，Windows VM）：**560 / 560 通过**（392 单元/集成 + 168 live SSH/隧道/主机指纹/空闲释放/LAN 转发）——该基线来自 v1.1.5 时期日志（`docs/qa/windows-core-test-run.log`），未含 1.2.1 新增的 `appcore-intranet` 分组，需在 1.2.1 上重跑后更新。
- 真实 App E2E（WebView2 注入，真实 UI + 原生核心）：**6 个场景 97 项断言全部通过**（首次连接/LAN/网页探测、主机指纹首次信任与变更替换、综合交互、重启恢复种子与恢复）。
- 构建：Core / App / Tests 均 0 警告 0 错误。
- 详细报告与截图：`docs/QA-EXECUTION-REPORT-Windows.md`、`docs/screenshots/`、`docs/qa/windows-e2e-results/`。

## 测试

```bash
# 宿主机启动 mock SSH / HTTP 测试服务（VM 通过 172.16.123.1 访问）
bash scripts/start-fixtures.sh start

# 在 Windows 虚拟机运行核心测试（详见 tests/README.md）
# DM_SKIP_LIVE=1 只跑非 live 用例；省略则连 mock SSH 服务跑集成用例

# 在 Windows 虚拟机运行真实 App E2E（脚本注入 WebView2，走真实界面与原生核心）
bash scripts/vm-e2e.sh e2e_main
bash scripts/vm-e2e.sh e2e_more
bash scripts/vm-e2e.sh e2e_hostkey
bash scripts/vm-e2e.sh e2e_restore_seed --preserve-state
bash scripts/vm-e2e.sh e2e_restore --preserve-state
```

VM 部署/启动辅助：`scripts/vm-app.sh deploy|start [--fresh]|stop`；VM 桌面截图与观察：`scripts/ocu_client.py call get_app_state '{"app":"DarkMatter"}' --save-image shot.png`（需先建立到 VM 8765 的 SSH 隧道）。

## 目录结构

```
src/DarkMatter.Core/    核心类库（net48）：AppCore + SSHService/SSH.NET、TunnelEngine、KeyTools、DefaultKeys、ProbeService、NetUtil、StateStore、DPAPI SecretStore
src/DarkMatter.App/     WinForms + WebView2 壳：Program/MainForm/桥接、TrayController/StatusPopupForm、ThemeManager、NetworkMonitor、ui 资源、manifest、图标
tests/DarkMatter.Tests/ net48 控制台测试运行器（参考 macOS TestRunner）
tests/fixtures/         Node ssh2 模拟 SSH 服务 + HTTP/TCP 测试服务
tests/e2e/              注入式真实 App E2E 脚本
scripts/                构建、VM 部署/E2E、fixtures、OCU 截图助手
dist/                   构建产物与 E2E 结果（不入库）
docs/                   产品/设计/QA 文档；Windows QA 报告见 docs/QA-EXECUTION-REPORT-Windows.md
```

## 数据与运行时文件

- 配置与状态：`%APPDATA%\DarkMatter\state.json`（备份 `state.json.bak`）
- 凭据密文：`%LOCALAPPDATA%\DarkMatter\secrets\*.bin`（DPAPI CurrentUser）
- WebView2 用户数据：`%LOCALAPPDATA%\DarkMatter\WebView2`
- 默认密钥目录：`%USERPROFILE%\.ssh`（只读扫描）
- 主机指纹与已知主机公钥存于 `state.json` 中的 `hostKeyFingerprint/hostKeyType/hostKeyData`（仅公钥数据，无凭据）
- 更新状态与下载包：`%APPDATA%\DarkMatter\update-state.json`、`%APPDATA%\DarkMatter\updates\`（可用 `DM_STATE_DIR` 覆盖数据根；清单地址可用 `DM_UPDATE_MANIFEST_URL` 覆盖以便本地测试）

## 已知差异与边界

- LAN 模式绑定实现：SSH.NET 的 `ForwardedPortLocal` 在 .NET Framework 下不能以 `0.0.0.0` 启动（`Dns.GetHostAddresses` 拒绝 Any 地址），因此 `DmForwardedPortLocal` 把 SSH 转发留在临时 `127.0.0.1` 端口，并用本地 `0.0.0.0:<本地端口>` TCP 监听代理进转发；非 LAN 仍直接监听 `127.0.0.1:<本地端口>`。`tests/DarkMatter.Tests live-lan` 与 `e2e_main`/`e2e_more` 已覆盖。
- 不内置网页浏览器工作区：网页服务通过系统默认浏览器打开（与 macOS 版一致）。
- 流量统计：Windows 版不采样字节数（`sent/read` 为空），其余会话/事件/空闲释放行为一致。
- Windows 7 未在真实 Win7 机器上运行（本机测试环境为 Windows 10 22H2）；通过 net48 目标、Win7 支持的依赖版本、清单与 API 容错保证兼容性，WebView2 109 Runtime 为 Win7 上必需。
- 托盘状态面板为原生 WinForms 实现，布局/文案/操作与 macOS `StatusPopoverViewController` 对齐；系统 chrome（窗口标题栏、菜单、托盘图标）按 Windows 规范呈现。
- 文档现状：`docs/qa/` 为共享的 141 条旧版用例（未做 Windows 适配，含手机/平板/应用内网页工作区等不适用描述，也未覆盖 1.2.1 新增的内网模式/隧道名/主机多选筛选），且没有 Windows 版执行追踪表（目录内仅有 macOS 的 `TEST-EXECUTION-TRACKING-macOS.csv`）；详见 `docs/QA-EXECUTION-REPORT-Windows.md` §6。

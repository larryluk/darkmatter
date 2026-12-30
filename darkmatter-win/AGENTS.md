# AGENTS.md

## 项目定位
- 暗物质 Windows 版：鸿蒙端 SSH 隧道工具的 Windows 原生重写。目标：Windows 7 SP1 及以上 / .NET Framework 4.8 / WinForms + WebView2 / SSH.NET；界面与交互对齐 `../darkmatter-macos`（v1.2.1）。
- 界面文案、toast、错误信息与文档均为中文；新增用户可见文案保持中文。
- 参考实现：`../darkmatter-macos`（Swift/AppKit/WKWebView）；产品与交互文档：`docs/`。

## 架构与入口
- `src/DarkMatter.Core`（net48 类库）：核心逻辑。`AppCore` 是状态与业务编排入口；`TunnelEngine`/`TunnelAdd` 负责隧道启停、心跳、探测、退避重连、网络切换、恢复；`SSHService` 用 SSH.NET 在进程内维护每主机一条 `SshClient` + 每条映射一个 `DmForwardedPortLocal`（`lan=false` 直接 `127.0.0.1:lp`；`lan=true` 用本地 `0.0.0.0:lp` TCP 代理到临时回环转发端口，规避 .NET Framework `Dns.GetHostAddresses("0.0.0.0")` 抛异常）；`KeyTools`/`DefaultKeys`/`PemFileReader` 负责 RSA 密钥生成、导入、默认密钥扫描；`ProbeService`/`NetUtil` 负责端口占用、TCP/HTTP 探测与错误分类；`StateStore` 读写 `%APPDATA%\DarkMatter\state.json`（备份 `.bak`）；`DpapiSecretStore` 用 Windows DPAPI（CurrentUser）加密保存凭据（文件位于 `%LOCALAPPDATA%\DarkMatter\secrets`）。
- `src/DarkMatter.Core/IAppCore.cs`、`Models.cs`、`CoreEvents.cs`、`Validation.cs`、`JsonUtil.cs`、`StateStore.cs`、`SecretStore.cs`、`AppCore.cs` 是已冻结的协作边界：App 只通过 `IAppCore` + `CoreEvent` 使用 Core，JSON 字段名必须与 macOS 版一致（camelCase）。
- `src/DarkMatter.App`（net48 WinExe，AnyCPU）：WinForms 壳 + WebView2（SDK 1.0.1518.46，兼容 Windows 7 上的 WebView2 Runtime 109）。`Program` 创建 `AppCore`/主窗体；`MainForm` 负责窗口、WebView2、JS 桥（`window.webkit.messageHandlers.dm` 注入 shim -> `chrome.webview.postMessage`）、文件面板、托盘与弹出面板、主题、网络监听、E2E 钩子。
- `src/DarkMatter.App/Resources/ui/index.html|app.css|app.js|logo.png` 与 macOS 版共用同一套 UI 源（按平台与功能差异维护，不再逐字节一致）；不引入构建步骤。JS 通过 `send(cmd, data)` 调原生，原生用 `ExecuteScriptAsync("window.dmReceive(...)")` 回推 `state/toast/systemTheme/hostKeyPrompt/hostKeyResolved/connectState/keyResult/hostEdit/pemPicked/tunnelAdded/intranetAdded/updateState`。
- 桥接命令全集见 `../darkmatter-macos/Sources/DarkMatter/AppDelegate.swift` 的 `handleCommand`；Core 方法全集见 `IAppCore`。

## 平台适配约定
- Win7 兼容：只使用 .NET Framework 4.8 与 Win7 可用的 Win32 API（DPI、系统深色模式、DwmSetWindowAttribute 等新 API 必须容错/按版本判断）。
- 外观：跟随系统/白天/黑夜三态由 UI 的 `data-theme` 与原生 `systemTheme` 事件共同完成；Win7 无系统深色模式，按浅色处理。
- 凭据：密码与私钥只存于 DPAPI 密文；`state.json` 不得包含密码或私钥；`~/.ssh` 默认私钥只读，不写入凭据库或 `state.json`，不可在应用内导出/删除。
- 关闭主窗口只隐藏到托盘，隧道与心跳继续运行；托盘退出/应用退出时 `core.Shutdown()` 关闭所有会话与转发并持久化。
- 网页服务不内置浏览器，统一用系统默认浏览器打开 `http://127.0.0.1:<本地端口>`。
- 隧道默认仅监听 `127.0.0.1`，开启局域网监听 `0.0.0.0`；远程主机留空等价 `127.0.0.1`；端口必须 1..65535。
- 主机指纹首次连接必须确认；已信任后指纹变更必须拦截并提供替换信任；`state.json` 只存公钥指纹与主机公钥数据。
- 版本号 1.2.2 出现在 `AppCore.Version`、`Resources/ui/app.js` 的 `APP_VERSION`、csproj/manifest、构建脚本、测试断言、README/文档等处，升级时同步。
- 应用内更新在 App 层由 `src/DarkMatter.App/UpdateManager.cs` 负责（不改 IAppCore 冻结边界）：数据目录 `%APPDATA%\DarkMatter`（或 `DM_STATE_DIR`）下 `updates/` 与 `update-state.json`；清单默认 `https://github.com/larryluk/darkmatter/releases/latest/download/update.json`，可用 `DM_UPDATE_MANIFEST_URL` 覆盖；原生推送 `updateState`（`SendJS(window.dmReceive({type:'updateState', state:{currentVersion, ready, version, notes, checking, downloading, error}}))`），JS 发送 `checkUpdate`/`installUpdate`；`installUpdate` 后由 `%TEMP%` 下的隐藏 PowerShell 脚本等待进程退出 → 解压 → robocopy /MIR → 启动新 `DarkMatter.exe`；永远不弹窗/自动 toast 提示新版本。

## 构建与测试
- 构建（macOS 宿主机也可，需 `~/.dotnet/dotnet` 8 SDK）：`dotnet build src/DarkMatter.App/DarkMatter.App.csproj -c Release`；脚本见 `scripts/build.sh`。
- 核心测试：`tests/DarkMatter.Tests`（net48 控制台运行器，Windows 上运行；可在 VM 通过 SSH 执行；组 filter 见 `tests/README.md`，含 `live-lan` 回归）。已有日志基线：`RESULT passes=560 failures=0`（含 live，fixture 位于宿主 2222/18080/13300/13302/13305）——该日志为 v1.1.5 时期执行，未含 1.2.1 新增的 `appcore-intranet` 分组，1.2.1 需重跑后更新。
- Windows 虚拟机（可选，自备测试机）：路径/用户/密钥/IP 通过 `DM_VMX` / `DM_VM_USER` / `DM_VM_KEY` / `DM_VM_IP_OVERRIDE` 环境变量配置（见 `scripts/vm-lib.sh`）；IP 每次用 `vmrun -T fusion getGuestIPAddress "$VMX" -wait` 获取；用户目录共享文件夹未启用，用 scp 传文件；交互式桌面自动化/截图可用 OCU 桥（127.0.0.1:8765，经 SSH 隧道）或 `schtasks /run` 在登录会话启动。
- 宿主 mock SSH/测试服务可用 `../darkmatter-macos/Tests/fixtures`（Node `ssh2`），VM 通过 172.16.123.1 访问。
- E2E 环境变量与 macOS 一致：`DM_STATE_DIR`、`DM_SSH_DIR`、`DM_E2E_SCRIPT`（注入脚本路径）、`DM_E2E_OUT`、`DM_E2E_QUIT=1`；结果 JSON `{ok, summary}`，日志追加到 `<out>.log`。E2E 场景：`scripts/vm-e2e.sh e2e_main|e2e_more|e2e_hostkey`（hostkey 两阶段，第二阶段 `--preserve-state` 且宿主换 hostkey_b）、`e2e_restore_seed` 后 `--preserve-state` 跑 `e2e_restore`。`e2e_more` 的占用端口默认 135（可用 `window.__DM_E2E_CONFIG.occupiedPort` 覆盖）。

## 不变量与易错点
- `state.json` 写入采用临时文件替换并保留 `.bak`；加载时主机 `up=false`、隧道状态归零（`off`/`pending`），`lastUp` 保留用于恢复提示。
- 隧道操作依赖 `busy` + `gens` 防重入与过滤过期回调；任何改动保持这套保护。
- 心跳/自动重连/退避（2/4/8 秒）/探测失败阈值（连续 3 次）/网络恢复宽限（2.5 秒）/空闲释放（分钟，0=关闭）与 macOS 版行为一致。
- 主机指纹：`SHA256:` + Base64(SHA256(raw host key blob)) 去 `=` 填充；keyType 取 SSH 协商名（如 `ssh-ed25519`、`ssh-rsa`、`ecdsa-sha2-nistp256`）；keyData 为 raw host key 的 Base64。
- 错误提示沿用 macOS 文案（可读 `SSHService.swift` 的 `SSHError`）；UI 控件/类名/提示语不要随意改动，UI 文件与 macOS 保持同源。
- 不要提交任何真实 VPN/主机/数据库凭据到本仓库。

# AGENTS.md

## 项目定位
- 暗物质 macOS 版：鸿蒙端 SSH 隧道工具的 macOS 原生重写。macOS 14+ / SwiftPM / AppKit + WKWebView + 系统 OpenSSH + Keychain，无第三方 Swift 依赖，无沙盒（ad-hoc 签名）。
- 界面文案、toast、错误信息与文档均为中文；新增用户可见文案保持中文。

## 架构与入口
- `Sources/DarkMatterKit`（库，不依赖 AppKit/WebKit）：核心逻辑。`AppCore`（`@MainActor`）是唯一状态与业务编排入口；`TunnelEngine.swift` / `TunnelAdd.swift` 是 `AppCore` 扩展，负责隧道启停、心跳、探测、退避重连、前后台与网络切换、恢复。状态变化后走 `persist()` + `emitState()` / `toast()`，原生事件由 `CoreEvent` + `onEvent` 传递。
- `UpdateManager.swift`（`@MainActor`）：应用内更新。读写应用数据目录 `update-state.json`（`lastCheckAt` / `readyVersion` / `readyFile` / `notes` / `readySha256` / `readySize`），启动时恢复 ready 并清理失效状态，每天（本地日历日）最多自动检查一次；从 `https://github.com/larryluk/darkmatter/releases/latest/download/update.json`（可用 `DM_UPDATE_MANIFEST_URL` 覆盖，适配本地自测）拉清单，语义化版本比较，静默下载到同目录 `updates/`（`.part` → rename），校验 `size` + SHA-256（CryptoKit）后才置 ready；任何情况下不弹窗/不自动 toast 新版本。
- `SSHService.swift` / `SSHService+Forward.swift`：调用系统 `/usr/bin/ssh`。每主机一个 ControlMaster（`-M -N -T -S /tmp/dm-<uid>-<hostId>.sock`），转发通过 `ssh -O forward|-O cancel -L ...` 注册/撤销；主机公钥由 `ssh-keyscan` 获取并本地计算 SHA256，连接强制 `StrictHostKeyChecking=yes` + `/tmp/dm-<uid>-known_hosts`。改 SSH/转发逻辑时保持 ControlMaster 生命周期与主机指纹变更流程。
- `ProbeService` / `NetUtil`：本地端口占用检测、TCP/HTTP(S) 探测与超时/断开分类（连续失败阈值 3，退避 2/4/8 秒）；`ProbeService.probeIntranet` 直接对 host:port 做 HTTP(S) 探测（不走 SSH/本地转发，只有合法 HTTP 响应才判定网页服务）；`Intranet.swift` 扩展处理内网条目校验/探测/删除（`addIntranet` / `deleteIntranet`）；`KeyTools` / `DefaultKeys`：`ssh-keygen` 密钥生成/导入校验与 `~/.ssh` 只读扫描；`StateStore` / `SecretStore` / `Models` / `Validation`：持久化、Keychain、数据模型与校验。
- `Sources/DarkMatter`：AppKit 壳。`AppDelegate` 负责窗口、WKWebView、JS bridge（`window.webkit.messageHandlers.dm` -> `handleCommand`）、文件面板、菜单栏、外观、网络监听、更新管理器的装配与 `checkUpdate` / `installUpdate` 命令（`installUpdate` 写独立辅助脚本：等 pid 退出 → `ditto -x -k` 解压 → 备份并替换 `Bundle.main.bundleURL`，失败回滚 → `xattr -dr com.apple.quarantine` → `open -n` 重启），以及 `DM_E2E_*` 测试钩子；`StatusBarController` / `StatusPopoverViewController` 是关闭窗口后的菜单栏常驻与 popover，不要按“关闭窗口即退出”假设改动。
- `Sources/DarkMatter/Resources/ui/index.html|app.css|app.js`：无框架、无构建步骤的静态前端。全局 `S` 为状态（含 `S.update = {currentVersion, ready, version, notes, checking, downloading, installing, error}`），`render()` 重绘；前端用 `send(cmd, data)` 调原生，原生通过 `window.dmReceive({...})` 回推 `state/toast/updateState/connectState/hostKeyPrompt/keyResult/hostEdit/tunnelAdded/intranetAdded/hostSaved/...`。新增原生命令要同时改 `app.js`、`AppDelegate.handleCommand` 和 `AppCore` 方法；新增事件要同时改 `CoreEvent` 与 `handleCoreEvent`。视觉规范见 `docs/DESIGN.md`：扁平、无阴影/渐变，颜色只用 `app.css` 浅/深两套语义变量，新增颜色必须同时在 `[data-theme="light"]` 和 `[data-theme="dark"]` 定义。
- `Tests/TestRunner/TestRunner.swift`：自研测试运行器（非 XCTest，不要找 `swift test` 用例）；`Tests/fixtures/` 为 Node `ssh2` 模拟 SSH 服务器与 HTTP/TCP 测试服务。`dev/preview.html` + `dev/mock.js` 可用浏览器直接预览 UI（mock bridge，不随 App 发布）。

## 构建与运行
```bash
bash scripts/build_app.sh release   # 构建 build/DarkMatter.app（x86_64；debug 会覆盖同一路径）
bash scripts/build_dmg.sh           # build/DarkMatter-<version>.dmg
bash scripts/build_arm64.sh         # arm64 交叉编译 + arm64 DMG（先有/自动构建 build/DarkMatter.app）
bash scripts/build_universal.sh     # lipo 通用 DMG（需 x86_64 与 arm64 产物）
bash scripts/package_release.sh     # 发布产物：build/DarkMatter-<version>-macos.zip（应用内更新）+ build/DarkMatter-<version>-universal.dmg（手动安装）
open build/DarkMatter.app
```
- 改 `Sources/DarkMatter/Resources/ui` 后必须重新运行 `build_app.sh`（脚本把 `ui/` 拷进 `build/DarkMatter.app/Contents/Resources/ui/`）；不要直接改 `build/` 里的副本，以 `Sources/` 为准。
- 版本号 1.2.2 重复写在 `scripts/build_app.sh` 的 Info.plist（`CFBundleShortVersionString` 与 `NSHumanReadableCopyright`，`CFBundleVersion` 为 122）、`Sources/DarkMatterKit/AppCore.swift` 的 `version`、`Sources/DarkMatterKit/Models.swift` 的 Meta 兜底版本、`Sources/DarkMatter/Resources/ui/app.js` 的 `APP_VERSION`、`Tests/TestRunner/TestRunner.swift` 的断言；升级时同步。

## 测试与验证
- 快速非 live 测试：`DM_SKIP_LIVE=1 swift run DarkMatterTestRunner`（当前 208 项 checks；退出码由 failures 决定，输出 `RESULT passes=... failures=...`）。受限沙箱下 `swift build` / `swift run` 需加 `--disable-sandbox`（或直接运行 `.build/release/DarkMatterTestRunner`）。
- 完整本地 live 单元/集成：先 `bash scripts/setup_testenv.sh`（向 `Tests/fixtures` npm 安装 `ssh2`，启动 127.0.0.1:2222 SSH 与 18080/13300 测试服务，并生成 `/tmp/dmtest/hostkey_a|b`），再 `swift run DarkMatterTestRunner`。模拟 SSH 默认用户 `tester` / 密码 `secret`，`keyuser` 接受任意公钥。
- 真实 App E2E：先构建 App 并运行 `setup_testenv.sh`，再 `bash scripts/run_e2e.sh [注入脚本] [结果 JSON]`（默认注入 `scripts/e2e_main.js`）。注意该脚本会 `pkill` 正在运行的 DarkMatter 并删除 `~/Library/Application Support/DarkMatter`，会破坏本机已有应用数据。
- E2E 注入：仅设置 `DM_E2E_SCRIPT`（脚本内容注入 WKWebView）、`DM_E2E_OUT`（结果 JSON，`.log` 为追加行日志）、`DM_E2E_QUIT=1` 时生效；`DM_STATE_DIR` / `DM_SSH_DIR` 可隔离状态与 `~/.ssh`。测试脚本运行在页面上下文，使用全局 `S` / `UI` / `currentEntry()`，调用 `send('e2eLog'|'e2eDone', ...)` 上报；结果写入 `{"ok":bool,"summary":...}`。E2E 使用真实 Keychain（service `com.darkmatter.macos`），清理状态目录不会清理 Keychain。
- 其他脚本：`scripts/run_hostkey_e2e.sh` 切换 `/tmp/dmtest/hostkey_a/b` 验证首次信任/指纹变更/取消/替换；`scripts/run_restore_e2e.sh` 依赖前一次真实主机配置状态（1 主机/3 隧道/密钥 `test-key`），不要当独立测试直接跑；`scripts/run_realhost_e2e.sh` 读取环境变量 `DM_REALHOST_PEM`（默认 `~/.ssh/dm-test-key.pem`）与 `DM_REALHOST_HOST`，需要自备真实测试主机，通常不可离线复现。`docs/QA-EXECUTION-REPORT-macOS.md` 由 `scripts/make_qa_report.py` 依据 `docs/qa/` 生成（当前 `docs/qa/` 共 141 条用例），记录人工/未自动化项。
- 已知过时：`docs/qa/01-HOST-TEST-CASES.md` 等仍沿用旧版「连接主机 / 正在连接 / 连接失败页」流程（当前保存主机后不自动连接，连接由启动隧道建立），文首有过时提示，执行前需改写；`scripts/e2e_main.js`、`e2e_more.js`、`e2e_mock_a.js`、`e2e_mock_b.js`、`e2e_realhost.template.js` 仍等待已不存在的 `UI.connect` / `UI.hostKey.purpose === 'connect'`，`docs/QA-EXECUTION-REPORT-macOS.md` 中相关 E2E「通过」仅为旧版记录，需重写脚本并在当前版本重跑。

## 不变量与易错点
- 凭据只保存于 Keychain（service `com.darkmatter.macos`，账号 `host.<id>` / `key.<id>`）；`state.json`（`~/Library/Application Support/DarkMatter/state.json`，备份 `.bak`）绝不能包含密码或私钥。单元测试用 `MemorySecretStore` 注入，避免污染真实 Keychain。
- 密码认证经 `askpass.sh` + 子进程环境变量 `DARKMATTER_SSH_PASSWORD` 传给 `ssh`（不落盘）；密钥认证经应用私有 `ssh-agent`（`/tmp/dm-agent-<uid>-app.sock`；注入自定义目录时为 `-test.sock`）。不要改为把凭据写成临时明文文件。
- `~/.ssh` 默认私钥只读：不得写入 Keychain/`state.json`，也不允许应用内导出或删除。仅扫描未加密、权限无 group/other、非隐藏/非符号链接、大小 ≤128 KB 且类型允许的普通文件，按指纹去重，`id` 由绝对路径 SHA256 派生（`dk_` + 24 hex）。只在启动和 App 激活（`handleForeground`）时刷新，运行中不实时监听文件变化。
- 加载状态时故意将 hosts 的 `up` 置 false、tunnels 重置为 `off`/`pending`；`lastUp` 用于首页“上次运行恢复提示”。隧道异步操作依赖 `busy` / `gens` 防重入与过滤过期回调，改启停/重连逻辑时保持这套保护。
- 隧道转发绑定默认 `127.0.0.1:<lp>`，开启局域网为 `0.0.0.0:<lp>`；远程主机留空等价 `127.0.0.1`，本地/远程端口必须 1..65535；新增映射会自动启动并探测。网页服务不在应用内打开，统一通过 `openExternal` 交给系统默认浏览器。
- 应用内更新只在下载且校验通过后显示小红点（侧栏设置按钮）与设置页更新区块，禁止为“发现新版本”弹窗或自动 toast；手动检查无更新才 toast「当前已是最新版本」。download 失败/校验失败必须清理 `.part` 且不置 ready。`update-state.json` 与 `updates/` 放在与 `state.json` 相同的应用数据目录；`DM_UPDATE_MANIFEST_URL` 仅用于本地自测覆盖。
- 默认目录模式下启动会执行 `AppCleanup.killStale()` 清理上次异常退出的 `/tmp/dm-<uid>-*` 与 `ssh -M -N -T` 残留；正常退出/SIGTERM 必须走 `core.shutdown()` 关闭全部控制连接并释放 ssh-agent。

# 暗物质 · macOS 版

鸿蒙端「暗物质」的 macOS 迁移实现（Intel x86_64，macOS 14+）。保留产品功能与测试用例要求的行为，按 macOS 平台重新实现：使用系统 OpenSSH 做 SSH/端口转发、Keychain 保存凭据、AppKit + WKWebView 呈现界面、系统浏览器打开网页服务。

## 功能清单

- **主机管理**：添加 / 编辑 / 删除主机；密码或密钥认证；端口与必填校验；重复主机提示；保存主机后不自动连接（连接由隧道启动自动建立）；主机指纹首次确认、变更拦截与替换信任。
- **映射规则**：隧道名（选填，可在隧道卡片与详情中显示并修改）、远程主机（留空为 127.0.0.1）、远程端口、本地端口（留空同远程）、允许局域网访问；IP/域名/端口校验；本地端口冲突、远程重复映射、本地端口被其他程序占用提示；保存并立即开启隧道。
- **内网模式**：设置页「启用内网模式」开关开启后，侧边栏最前显示固定主机「内网」；通过其「更多 → 添加网页服务」填写远程主机 IP 与端口，直接向 host:port 发起 HTTP(S) 探测（不走 SSH / 本地转发），只有探测到网页服务才保存；卡片点击用系统默认浏览器打开，支持删除确认；关闭开关保留数据但隐藏入口。
- **侧边栏主机筛选**：点击任一主机（含「内网」）多选筛选首页隧道，再点取消；与搜索区「已配置的主机」为同一选中状态并联动 chips；「全部隧道」清空主机筛选；状态筛选、搜索与主机筛选按 AND 叠加。
- **隧道运行**：单条启停、全部启停、快捷启停、心跳（10/30/60 秒）与服务探测、延迟显示、断开后按 2/4/8 秒退避自动重连（可单条关闭）、立即重连、上次运行恢复提示、详情页运行时长/上次心跳/重连次数/主机密钥指纹/地址复制。
- **密钥管理**：创建 RSA 2048/3072/4096（默认 3072）、粘贴导入 OpenSSH/PEM 私钥、文件导入（128 KB 上限与文本校验）、公钥复制、SHA256 指纹、导出私钥（明文提示 + 系统保存面板）、删除确认。自动读取 `~/.ssh` 下已有的未加密默认密钥（RSA / ED25519 / ECDSA），只读使用：不复制、不写入 Keychain 或 `state.json`，不可在应用内导出或删除；`~/.ssh` 变化在应用重新激活时自动刷新。
- **设置**：跟随系统/白天/黑夜三态外观；心跳间隔；新建映射默认局域网访问；新隧道自动重连；启用内网模式；空闲自动释放会话；清除所有凭据（二次确认）；密钥管理与版本信息；应用内「检查更新 / 立即更新」。
- **应用内更新**：启动时每天（本地日历日）最多自动检查一次 GitHub Releases 的 `update.json`；发现新版本后静默下载到应用数据目录 `updates/` 并校验大小与 SHA-256，校验通过才就绪；侧栏「设置」显示小红点，设置页「更新」区块显示 `发现新版本 vX` 与「立即更新」/「检查更新」按钮；任何情况下不弹窗、不自动 toast 提示新版本（手动检查无更新才 toast「当前已是最新版本」）。点击「立即更新」后应用退出，由独立脚本等待进程退出 → 解压 zip → 备份并替换 `DarkMatter.app`（失败回滚）→ 去 quarantine → 重新打开。
- **网页服务**：按要求 **不内置浏览器**。识别为网页的隧道可在首页卡片、详情页或「网页服务」面板中一键用系统默认浏览器打开本地地址（`http://127.0.0.1:<本地端口>`）；网页服务面板同时列出已启用的内网网页条目。
- **菜单栏后台运行**：关闭主窗口后隐藏窗口并转入菜单栏后台模式（Dock 图标隐藏，连接与心跳继续）；菜单栏显示应用图标，点击可查看隧道简要状态与映射信息、单独或全部启停隧道、打开主窗口或退出应用。
- **安全**：密码与私钥只保存在 macOS Keychain（服务名 `com.darkmatter.macos`，账户 `host.<id>` / `key.<id>`），`state.json` 只含非敏感配置；危险操作均二次确认。

## 相对鸿蒙端的平台适配

| 能力 | 鸿蒙端 | macOS 版 |
| --- | --- | --- |
| SSH / 转发 | libssh2（C++） | 系统 `/usr/bin/ssh`：每主机一个 ControlMaster 长连接，隧道用 `-O forward` / `-O cancel` 在 master 上注册/撤销；密钥经独立 `ssh-agent` 内存持有，密码经 `SSH_ASKPASS` 辅助脚本传递（不落盘） |
| 主机指纹 | libssh2 取指纹 | `ssh-keyscan` 取主机公钥，本地计算 SHA256 指纹并写入 `/tmp/dm-<uid>-known_hosts`，连接使用 `StrictHostKeyChecking=yes` |
| 凭据库 | Asset Store | macOS Keychain（Security.framework） |
| 网页服务 | 应用内 WebView 工作区（多标签/刷新/历史） | **系统默认浏览器打开**（用户明确调整，不内置浏览器） |
| 主题 | ArkUI ColorMode | AppKit NSAppearance + CSS 设计令牌（浅/深两套） |
| 布局 | 手机/平板 | 宽度 > 900 固定侧栏 + 双列卡片；≤ 900 抽屉式侧栏 + 单列 |
| 文件选择 | DocumentViewPicker | NSOpenPanel / NSSavePanel |
| 前后台/网络 | 移动端生命周期 | App 激活时立即检查心跳/重连；NWPathMonitor 监听断网/恢复并触发重连 |
| 后台运行 | KeepAlive | 关闭主窗口后隐藏窗口并驻留菜单栏，隧道与心跳继续运行；退出应用或按 Cmd+Q 时关闭全部连接 |
| 密钥生成/校验 | libssh2 / 自实现 | 系统 `ssh-keygen` |

## 构建与运行

前置：macOS 14+（本机 macOS 15.7.7 x86_64）、Xcode Command Line Tools（Swift 6.1）。无第三方 Swift 依赖。

```bash
bash scripts/build_app.sh release     # 产物：build/DarkMatter.app（Intel x86_64）
bash scripts/build_dmg.sh             # Intel x86_64 DMG：build/DarkMatter-1.2.2.dmg
bash scripts/build_arm64.sh           # Apple Silicon (arm64) DMG：build/DarkMatter-1.2.2-arm64.dmg
bash scripts/build_universal.sh       # 通用（x86_64 + arm64）DMG：build/DarkMatter-1.2.2-universal.dmg
bash scripts/package_release.sh       # 发布包：build/DarkMatter-1.2.2-macos.zip（应用内更新用，universal）+ build/DarkMatter-1.2.2-universal.dmg
open build/DarkMatter.app
```

安装：使用通用版 `DarkMatter-1.2.2-universal.dmg`（x86_64 + arm64），双击后把 DarkMatter.app 拖入 Applications（DMG 内含 Applications 快捷方式）。
- 应用图标：`Sources/DarkMatter/Resources/AppIcon.png`（构建时用 `sips` + `iconutil` 生成 `AppIcon.icns`）；界面侧栏/空状态复用 `Resources/ui/logo.png`。
- 仅调试构建：`bash scripts/build_app.sh debug`。

### 数据与运行时文件

- 配置与状态：`~/Library/Application Support/DarkMatter/state.json`（附 `state.json.bak`）
- 更新状态：`~/Library/Application Support/DarkMatter/update-state.json`（`lastCheckAt` / `readyVersion` / `readyFile` / `notes` / `readySha256` / `readySize`），已下载的更新包位于同目录 `updates/`
- 凭据：登录钥匙串，服务名 `com.darkmatter.macos`
- 运行时：`/tmp/dm-<uid>-<hostId>.sock`（ControlMaster）、`/tmp/dm-<uid>-known_hosts`（按已信任主机重建）、`/tmp/dm-agent-<uid>-app.sock`（ssh-agent）
- 应用启动会清理上次异常退出残留的 `ssh -M -N -T -S /tmp/dm-<uid>-` 进程与套接字；正常退出或 SIGTERM 会关闭全部控制连接。

## 目录结构

```
Package.swift                       SwiftPM：DarkMatter（App）+ DarkMatterKit（核心）+ DarkMatterTestRunner
Sources/DarkMatterKit/              Models / Validation / StateStore / SecretStore / ProcessRunner / NetUtil
                                    SSHAgent / SSHService(+Forward) / KeyTools / ProbeService / AppCore / TunnelEngine
                                    TunnelAdd / Intranet / SSHPaste / AppCleanup / UpdateManager
Sources/DarkMatter/                 AppDelegate（窗口、WebView、桥接、面板、网络监听）、StatusBarController / StatusPopoverViewController（菜单栏后台）、main.swift
Sources/DarkMatter/Resources/       AppIcon.png；ui/index.html、app.css、app.js、logo.png
Tests/TestRunner/TestRunner.swift   无 XCTest 依赖的测试入口（单元 + 本地 SSH 集成）
Tests/fixtures/                     Node 模拟 SSH 服务器（ssh2）、网页/TCP 测试服务
scripts/                            build_app.sh、package_release.sh、run_e2e.sh、run_realhost_e2e.sh、run_restore_e2e.sh、
                                    run_hostkey_e2e.sh、setup_testenv.sh、setup_remote_test.sh、cleanup_remote_test.sh、make_qa_report.py、
                                    make_realhost_e2e.py、build_dmg.sh、build_arm64.sh、build_universal.sh、e2e_*.js 等
dev/                                UI Mock 浏览器预览（preview.html + mock.js），不随 App 发布
docs/                               DESIGN.md、产品说明书、qa/ 测试用例；QA-EXECUTION-REPORT-macOS.md 为本机执行报告
build/DarkMatter.app                构建产物
build/DarkMatter-1.2.2-macos.zip     应用内更新包（zip 根含 DarkMatter.app，universal）
build/DarkMatter-1.2.2-universal.dmg 通用 DMG（x86_64 + arm64，手动安装）
```

## 测试

### 1. 单元与本地 SSH 集成测试

```bash
swift run DarkMatterTestRunner
```

- 需先启动本地模拟环境（测试脚本可通知环境变量 `DM_SKIP_LIVE=1` 跳过 live 部分）：
  - 模拟 SSH 服务器：`HOST_KEY_FILE=/tmp/dmtest/hostkey_a PORT=2222 NODE_PATH=<ssh2 所在 node_modules> node Tests/fixtures/ssh_server.js`（默认用户 `tester` / 密码 `secret`，`keyuser` 接受任意公钥）
  - 测试服务：`NODE_PATH=... WEB_PORT=18080 RAW_PORT=13300 node Tests/fixtures/test_servers.js`
  - `ssh2` 安装：`cd Tests/fixtures && npm install ssh2`（本机验证时使用 `/tmp/dmsshtest/node_modules`）
- 当前结果：`DM_SKIP_LIVE=1` 下 **208 / 208 通过**（校验、状态持久化、端口占用检测、密钥生成/导入、PEM 文件校验、`~/.ssh` 默认密钥扫描与只读解析、AppCore 默认密钥解析/清除凭据保留/刷新、隧道名序列化与旧 JSON 兼容、`intranetEnabled` 持久化、内网条目序列化与旧 state 兼容、`renameTunnel` / `setIntranetEnabled` / `addIntranet` 探测与删除行为、`saveNewHost` 仅保存不自动连接与凭据不入 state.json）；含 live SSH 时另叠加本地模拟环境用例（真实 OpenSSH 控制连接、端口转发、HTTP/TCP 探测、错误密码提示）。

### 2. 真实 App E2E（注入测试脚本，走真实界面与原生核心）

测试钩子：环境变量 `DM_E2E_SCRIPT` 指定注入脚本、`DM_E2E_OUT` 指定结果文件、`DM_E2E_QUIT=1` 完成后退出、`DM_STATE_DIR` / `DM_SSH_DIR` 指定隔离的状态与密钥目录。仅在设置了环境变量时生效。

更新自测：`DM_UPDATE_MANIFEST_URL` 可覆盖更新清单地址（默认 `https://github.com/larryluk/darkmatter/releases/latest/download/update.json`），配合本地 HTTP 服务可离线验证「清单 → 下载 → 校验 → ready」与 UI 状态。

| 脚本 | 覆盖 | 结果 |
| --- | --- | --- |
| `bash scripts/run_e2e.sh` | 首次空状态 → 添加密码主机 → 指纹确认 → 创建映射 → 启动并探测网页服务 → 首页卡片 | 过时，待重跑 |
| `bash scripts/run_realhost_e2e.sh` | 导入真实私钥 → 连接自备测试主机（密钥认证）→ 创建 Redis/MySQL/Web 三条隧道 → 服务识别 → 首页统计 | 可选（需自备主机，见 §3）；脚本过时，待重跑 |
| `bash scripts/run_restore_e2e.sh` | 关闭后重启：主机/密钥/映射保留、隧道回到已停止、恢复提示、恢复后全部重连并重新识别 | 通过（历史记录，待复验） |
| `bash scripts/run_hostkey_e2e.sh` | 首次信任；更换主机密钥后：指纹变更提示（已信任/当前指纹、中间人提示）、取消不建连不改信任、替换信任后连接成功 | 过时，待重跑 |
| `bash scripts/run_e2e.sh scripts/e2e_more.js /tmp/dmtest/e2e_more_result.json` | 错误密码/重试/修改信息、重复主机、映射校验与冲突、端口占用、筛选、批量启停、快捷启停、详情与心跳、密钥创建/复制/删除、设置项继承、清除凭据、编辑与删除主机 | 过时，待重跑 |

> 说明：上表 E2E 结果为此前版本界面下的历史记录。`scripts/e2e_main.js`、`e2e_more.js`、`e2e_mock_a.js`、`e2e_mock_b.js`、`e2e_realhost.template.js` 仍等待当前 `app.js` 已不存在的 `UI.connect` / `UI.hostKey.purpose === 'connect'`（当前主机保存后不自动连接，连接在启动隧道时建立），相关脚本已过时，需按现行界面重写并重跑；`run_restore_e2e.sh` 不依赖该连接流程，但需在当前版本复验。

### 3. 真实测试主机与测试服务（可选，自备测试主机）

真实主机 E2E 需要一个自有的测试主机（已运行 sshd，可选再跑 MySQL/Redis/Web 测试服务）和一把可登录该主机的 RSA 2048 私钥。**仓库不提供任何主机地址、私钥或凭据**；请把私钥放在仓库外的本地路径，并自行设置环境变量：

```bash
export DM_REALHOST_PEM="$HOME/.ssh/dm-test-key.pem"   # 可登录测试主机的 RSA 私钥
export DM_REALHOST_HOST="your-test-host.example.com"  # 你的测试主机地址
bash scripts/run_realhost_e2e.sh
```

测试主机上的可选测试服务（以 root 执行 `scripts/setup_remote_test.sh` 创建；脚本内口令仅为占位示例，请按需修改；`scripts/cleanup_remote_test.sh` 可清理）：

| 服务 | 监听 | 说明 |
| --- | --- | --- |
| Redis（独立测试实例，不影响现有 6379） | `127.0.0.1:16379` | 口令见 `setup_remote_test.sh`；systemd `dm-test-redis.service` |
| MySQL（复用现有 3306 实例） | `127.0.0.1:3306` | 测试库 `dm_test`；用户 `dm_test`（仅授权 `dm_test.*`）；表 `items` 含 1 行示例数据 |
| 网页测试服务 | `127.0.0.1:18080` | systemd `dm-test-web.service`；页面标题「暗物质测试网页」，另有 `/page2.html` |
| SSH | `22` | 你的测试主机（RSA 2048 私钥登录） |

本机隧道映射建议与已验证的本地访问（口令以 `setup_remote_test.sh` 内占位值为准）：

```bash
# 隧道：16379→16379、3306→13306、18080→18082
redis-cli -p 16379 -a dm_test_redis_pass --no-auth-warning ping          # PONG
mysql -h 127.0.0.1 -P 13306 -udm_test -pdm_test_db_pass -D dm_test -e 'select * from items;'
curl http://127.0.0.1:18082/                                          # 暗物质测试网页
```

### 4. 测试报告

- 自动化结果、141 条用例对照与平台差异说明见 `docs/QA-EXECUTION-REPORT-macOS.md`。
- 注意：`docs/qa/` 中部分用例（如 01-HOST 的旧版「连接主机 / 正在连接 / 连接失败」流程、03-WEB 的内置 WebView 工作区）已过时，文首有提示；执行前以当前实现与报告第 2 节说明为准。
- 未自动化的验收项（需人工或外部条件）：真机断网/网络切换、30 分钟稳定性、Host 上实施“远程服务关闭/不可达”的场景、系统保存面板（导出私钥）交互、辅助功能读屏、多设备局域网访问等，详见报告。

## 已知限制

- 不内置网页工作区/多标签（按用户要求改为系统浏览器）；原 TC-WEB 中依赖应用内 WebView 的用例在 macOS 版按「系统浏览器打开」适配，不再适用/需改写。
- 密码认证依赖 `SSH_ASKPASS` 环境变量传参（仅子进程可见），不落盘；`ssh-keyscan` 取主机指纹与最终连接之间有极短的 TOCTOU 窗口，连接时仍由 `StrictHostKeyChecking=yes` 与 `known_hosts` 兜底。
- 应用内创建与导入仅支持 RSA 私钥；`~/.ssh` 默认密钥读取额外支持 ED25519 / ECDSA（需私钥未加密且权限不得对 group/other 开放，如 600/400，否则跳过）。
- `~/.ssh` 默认密钥不会在运行中实时监听文件变化，只在应用启动和每次重新激活时刷新。
- 无沙盒/公证签名（本地开发构建，ad-hoc 签名）；重建应用后首次读取旧 Keychain 条目可能触发系统钥匙串授权提示。
- 不提供开机自启（登录项）；关闭主窗口后应用驻留菜单栏，需通过菜单栏图标打开主窗口或退出应用，退出后隧道不会继续运行。
- 真实主机 E2E 需要自备测试主机（见「真实测试主机与测试服务」）；仓库不提供任何主机地址、私钥或凭据。应用本地保存的测试主机/隧道配置位于 ~/Library/Application Support/DarkMatter，需要时可清空该目录或在界面删除主机。
- ARM64 包为在 Intel 主机上交叉编译的产物，已校验 Mach-O 架构（arm64）与 DMG 校验和，未在 Apple Silicon 真机上运行验证。
- 应用内更新使用 ad-hoc 签名；替换 .app 的辅助脚本需要当前用户对应用所在目录有写权限（通常拖入 `/Applications` 或用户目录下的应用均满足）。受限环境下 `scripts/package_release.sh` 的 `hdiutil create` 失败时会自动退回 `makehybrid + convert` 生成同内容 UDZO DMG。

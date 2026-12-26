# 暗物质 · DarkMatter

SSH 隧道管理工具：把远程主机上的服务端口通过 SSH 隧道映射到本机（或局域网）访问，支持主机管理、密钥管理、隧道启停 / 自动重连 / 心跳探测、网页服务快捷打开。

> 本仓库**仅用于发布安装包与更新清单**，不公开源代码。

## 下载

最新版本见 [Releases](../../releases/latest)。

| 平台 | 附件 | 说明 |
| --- | --- | --- |
| macOS | `DarkMatter-<版本>-universal.dmg` | 首次安装：打开 DMG，把「暗物质」拖进「应用程序」 |
| macOS | `DarkMatter-<版本>-macos.zip` | 应用内更新包（也可手动解压得到 `DarkMatter.app`） |
| Windows | `DarkMatter-win-<版本>.zip` | 解压后运行 `DarkMatter/DarkMatter.exe`（需 .NET Framework 4.8 与 WebView2 运行时） |
| Android | `DarkMatter-<版本>-android.apk` | 直接安装（需允许「安装未知应用」） |
| 通用 | `update.json` | 应用内更新的版本清单（供客户端自动读取，无需手动下载） |

## 应用内更新（macOS / Windows / Android）

- 应用每天首次启动时后台检查一次 GitHub Releases 上的更新清单（当天已检查则跳过）；设置页「检查更新」可随时手动检查。
- 发现新版本后自动静默下载对应平台的安装包并校验大小与 SHA-256；**下载校验完成之前不会提示**，也不弹窗。
- 下载完成后，只在侧边栏「设置」入口显示一个小红点；进入 设置 → 更新 可看到「发现新版本 vX.Y.Z」与「立即更新」按钮。
- macOS / Windows 点击后替换应用并重启；Android 调起系统安装器（需允许安装未知应用）。
- HarmonyOS 端通过华为应用市场更新。

## 当前版本

**v1.2.0** — 四端设置页底部新增「更多平台请访问 larryluk/darkmatter」链接入口；版本号统一 1.2.0（Android versionCode 7，macOS CFBundleVersion 120）。

更多平台请访问 [larryluk/darkmatter](https://github.com/larryluk/darkmatter)。

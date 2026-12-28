# 暗物质 · DarkMatter

暗物质是一个 SSH 隧道管理工具：把远程主机上的服务端口通过 SSH 隧道映射到本机（或局域网）访问，内置主机管理、密钥管理、隧道启停 / 自动重连 / 心跳探测、网页服务快捷打开等能力。仓库包含 macOS、Windows、Android、HarmonyOS 四个平台的原生客户端源码。

> 当前版本：**v1.2.1** · 最新安装包见 [GitHub Releases](https://github.com/larryluk/darkmatter/releases/latest)

> **许可**：本项目采用 **[GNU AGPL-3.0](LICENSE)**（GNU Affero General Public License v3.0）。允许自由使用、修改、分发与商业使用，但衍生作品（含通过网络向用户提供的服务）必须以同一许可开源；详见 [LICENSE](LICENSE) 与 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 客户端一览

| 平台 | 目录 | 技术栈 | 分发方式 |
| --- | --- | --- | --- |
| macOS | [`darkmatter-macos/`](darkmatter-macos/) | SwiftPM · AppKit + WKWebView + 系统 OpenSSH | GitHub Releases（`DarkMatter-<版本>-universal.dmg` 手动安装 / `DarkMatter-<版本>-macos.zip` 应用内更新） |
| Windows | [`darkmatter-win/`](darkmatter-win/) | .NET Framework 4.8 · WinForms + WebView2 + SSH.NET | GitHub Releases（`DarkMatter-win-<版本>.zip`，解压即用） |
| Android | [`darkmatter-android/`](darkmatter-android/) | Kotlin · Jetpack Compose + JSch | GitHub Releases（`DarkMatter-<版本>-android.apk`） |
| HarmonyOS | [`darkmatter-harmonyos/`](darkmatter-harmonyos/) | ArkTS/ArkUI + C++ N-API（libssh2） | 华为应用市场（AppGallery） |

## 下载

所有桌面端 / Android 安装包都发布在 [GitHub Releases](https://github.com/larryluk/darkmatter/releases/latest)。最新版本页面的附件同时带有应用内更新所需的 `update.json` 清单。

| 平台 | 附件 | 说明 |
| --- | --- | --- |
| macOS | `DarkMatter-<版本>-universal.dmg` | 首次安装：打开 DMG，把「暗物质」拖进「应用程序」 |
| macOS | `DarkMatter-<版本>-macos.zip` | 应用内更新用的包（也可手动解压得到 `DarkMatter.app`） |
| Windows | `DarkMatter-win-<版本>.zip` | 解压后运行 `DarkMatter/DarkMatter.exe`（需要 .NET Framework 4.8 与 WebView2 运行时） |
| Android | `DarkMatter-<版本>-android.apk` | 直接安装（需允许「安装未知应用」） |
| 通用 | `update.json` | 应用内更新的版本清单（不供用户手动下载） |

## 应用内更新（Desktop / Android）

macOS、Windows、Android 三端内置应用内更新，不需要自建文件服务器：版本清单与安装包都托管在本仓库的 GitHub Releases 上。

- **每天检查一次**：应用启动时若当天（本地日历日）还没有检查过，就在后台请求 `https://github.com/larryluk/darkmatter/releases/latest/download/update.json`；当天已检查则跳过。设置页的「检查更新」可随时手动检查。
- **静默下载**：发现新版本后自动下载对应平台的安装包到应用数据目录并校验大小与 SHA-256。**下载校验完成之前不提示**；下载失败不打扰用户，下一个检查周期再试。
- **不弹窗提示**：下载完成后，只在侧边栏「设置」入口显示一个小红点；点进 设置 → 更新 可以看到「发现新版本 vX.Y.Z」和「立即更新」按钮，点击后安装并重启（Android 走系统安装器确认）。
- 当前版本已在设置页「更新」区块展示，并带「检查更新」按钮。
- HarmonyOS 端走华为应用市场的更新能力（AppGallery Kit `updateManager` / 应用市场自动更新），不参与 GitHub 更新通道。

### 更新清单 `update.json` 格式

```json
{
  "version": "1.1.6",
  "notes": "更新说明",
  "releasedAt": "2026-12-26T22:00:00Z",
  "platforms": {
    "macos": {
      "version": "1.1.6",
      "url": "https://github.com/larryluk/darkmatter/releases/download/v1.1.6/DarkMatter-1.1.6-macos.zip",
      "size": 1234567,
      "sha256": "<hex>"
    },
    "android": {
      "version": "1.1.6",
      "versionCode": 6,
      "url": "https://github.com/larryluk/darkmatter/releases/download/v1.1.6/DarkMatter-1.1.6-android.apk",
      "size": 3000000,
      "sha256": "<hex>"
    },
    "windows": {
      "version": "1.1.6",
      "url": "https://github.com/larryluk/darkmatter/releases/download/v1.1.6/DarkMatter-win-1.1.6.zip",
      "size": 1234567,
      "sha256": "<hex>"
    }
  }
}
```

## 仓库结构

```
darkmatter-harmonyos/ HarmonyOS 原生版（ArkTS/ArkUI + C++ N-API，libssh2 + OpenSSL）
darkmatter-macos/     macOS 原生版（SwiftPM：DarkMatterKit + AppKit/WKWebView 壳 + 系统 OpenSSH）
darkmatter-win/       Windows 原生版（.NET Framework 4.8：DarkMatter.Core + WinForms/WebView2 壳 + SSH.NET）
darkmatter-android/   Android 原生版（Kotlin + Jetpack Compose + JSch）
docs/                 产品规范、设计文档、交互原型、QA 用例（共享基准）
scripts/release/      发布辅助脚本（生成 update.json 清单）
```

各平台目录下都有自己的 README / AGENTS.md，说明构建方式、测试方式和平台约定，动手前先读对应文件。

## 构建

- macOS（macOS 14+，Xcode Command Line Tools）：
  ```bash
  cd darkmatter-macos
  bash scripts/build_app.sh release
  bash scripts/package_release.sh   # 生成 zip 与 universal DMG
  ```
- Windows（.NET SDK 8，可跨平台编译 net48；测试建议在 Windows 上运行）：
  ```bash
  cd darkmatter-win
  bash scripts/build.sh             # 产物在 dist/DarkMatter/ 与 dist/DarkMatter-win-<版本>.zip
  ```
- Android（JDK 21 + Android SDK；compileSdk 37）：
  ```bash
  cd darkmatter-android
  JAVA_HOME=<jdk21> ./gradlew assembleRelease
  ```
- HarmonyOS：使用 DevEco Studio 构建 HAP / APP，通过华为应用市场发布；签名配置请在本机 DevEco 中生成，不要提交 `signingConfigs`（见 `darkmatter-harmonyos/AGENTS.md`）。

## 发布一个版本

1. 三端同步修改版本号（本文档示例以 1.1.6 为准），构建并打包：
   - `darkmatter-macos/build/DarkMatter-<版本>-macos.zip`（应用内更新用，zip 根含 `DarkMatter.app`）
   - `darkmatter-macos/build/DarkMatter-<版本>-universal.dmg`（手动安装）
   - `darkmatter-win/dist/DarkMatter-win-<版本>.zip`
   - `darkmatter-android/dist/DarkMatter-<版本>-android.apk`
2. 生成更新清单：
   ```bash
   python3 scripts/release/make_update_json.py \
     --version 1.1.6 --tag v1.1.6 --notes-file NOTES.md \
     --macos   darkmatter-macos/build/DarkMatter-1.1.6-macos.zip \
     --android darkmatter-android/dist/DarkMatter-1.1.6-android.apk \
     --windows darkmatter-win/dist/DarkMatter-win-1.1.6.zip \
     -o update.json
   ```
   生成时会自动填入 `size` 与 `sha256`，`url` 指向 `releases/download/<tag>/<文件名>`。
3. 创建 GitHub Release 并上传附件（包含 `update.json`），标记为 latest：
   ```bash
   gh release create v1.1.6 \
     --title "v1.1.6" --notes-file NOTES.md \
     update.json DarkMatter-1.1.6-macos.zip DarkMatter-1.1.6-universal.dmg \
     DarkMatter-win-1.1.6.zip DarkMatter-1.1.6-android.apk
   ```
   `releases/latest/download/update.json` 始终指向最近一次正式 Release 的清单，无需改动客户端。

## 安全说明

- 仓库不包含任何签名密钥库或密码：Android 的 `keystore.properties` / `*.p12`、HarmonyOS 的签名材料、macOS 的签名身份均只在本地保留（见 `.gitignore`）。
- Windows 端密码与私钥用 DPAPI 加密保存在 `%LOCALAPPDATA%\DarkMatter\secrets`；macOS 端使用 Keychain；Android 端使用 Android Keystore；`state.json` 不保存明文凭据。
- 应用内更新会校验安装包的 SHA-256（Android 还会由系统强制同签名覆盖安装）。
- 请不要在 Issue / PR 中粘贴私钥、密码、真实主机地址等个人信息；安全问题请按 [SECURITY.md](SECURITY.md) 私下报告。

## 许可

本项目采用 **[GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE)**，Copyright (c) 2026 DarkMatter authors。

- ✅ 允许自由使用、学习、修改、分发，也允许**商业使用**（OSI 认证的开源许可）。
- ⚠️ 强 copyleft：分发衍生作品，或通过网络向用户提供衍生作品的服务时，必须以 AGPL-3.0 公开对应源码（见许可证第 13 条）；分发时须保留许可与版权声明。
- ✅ 含专利授权条款（第 11 条）。
- 若要在不接受 AGPL 开源义务的场景下使用（如闭源商业产品 / 闭源 SaaS），需另行联系版权人取得商业授权（双许可）。
- 第三方组件（如 libssh2、OpenSSL、SSH.NET、JSch、Compose 等）仍适用各自许可，详见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 贡献与文档

- 贡献指南：[CONTRIBUTING.md](CONTRIBUTING.md)
- 安全问题报告：[SECURITY.md](SECURITY.md)
- 产品功能说明书：[`docs/暗物质产品功能说明书.md`](docs/暗物质产品功能说明书.md)
- 设计文档：[`docs/DESIGN.md`](docs/DESIGN.md)
- macOS 适配/QA：[`darkmatter-macos/README.md`](darkmatter-macos/README.md) · [`darkmatter-macos/docs/`](darkmatter-macos/docs/)
- Windows 适配/QA：[`darkmatter-win/README.md`](darkmatter-win/README.md) · [`darkmatter-win/docs/`](darkmatter-win/docs/)
- Android：[`darkmatter-android/README.md`](darkmatter-android/README.md) · [`darkmatter-android/docs/`](darkmatter-android/docs/)
- HarmonyOS：[`darkmatter-harmonyos/AGENTS.md`](darkmatter-harmonyos/AGENTS.md)

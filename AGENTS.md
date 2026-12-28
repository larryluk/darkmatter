# AGENTS.md

## 工作区结构

这是一个单 Git 仓库，包含暗物质（DarkMatter）四个平台的原生客户端；各平台目录相互独立，各自有专门的 `AGENTS.md` / README，动手前先读对应文件：

- `darkmatter-harmonyos/`：鸿蒙原生版（ArkTS/ArkUI + C++ N-API，bundle `com.lazytools.wormhole`），详见 `darkmatter-harmonyos/AGENTS.md`。
- `darkmatter-macos/`：macOS 原生版（SwiftPM，AppKit + WKWebView + 系统 OpenSSH），详见 `darkmatter-macos/AGENTS.md`。
- `darkmatter-android/`：Android 原生版（Kotlin + Jetpack Compose + JSch），详见 `darkmatter-android/README.md` 与 `darkmatter-android/docs/`。
- `darkmatter-win/`：Windows 原生版（.NET Framework 4.8，WinForms + WebView2 + SSH.NET），详见 `darkmatter-win/AGENTS.md`。

改一个平台的实现不会同步到另一个平台；涉及产品行为时以 `docs/暗物质产品功能说明书.md` 和各平台 QA 用例为准，不要假设各平台实现行为一致（例如网页服务：鸿蒙端有内置 WebView 工作区，其余三端用系统浏览器打开）。

## 文档与测试用例副本（易改错）

- 产品规范与设计：根 `docs/DESIGN.md`、`docs/暗物质产品功能说明书.md` 是共享基准，`darkmatter-android/docs/`、`darkmatter-macos/docs/`、`darkmatter-win/docs/` 下有相同副本；修改前确认要改的是哪一份，避免只改副本。
- QA 用例存在多份且内容已分叉：
  - `darkmatter-harmonyos/tests/docs/` 是鸿蒙版 128 条用例（唯一配套 `darkmatter-harmonyos/tests/tools/sync_tracking.py`）。
  - 根 `docs/qa/` 与 `darkmatter-android/docs/qa/` 相同，为 127 条版本。
  - `darkmatter-macos/docs/qa/` 是 macOS 适配的 127 条版本，另有 `TEST-EXECUTION-TRACKING-macOS.csv` 与 `docs/QA-EXECUTION-REPORT-macOS.md`。
  - `darkmatter-win/docs/qa/` 是 Windows 适配版本，另有 `docs/QA-EXECUTION-REPORT-Windows.md`。
  - 不要用一份覆盖另一份；更新鸿蒙用例后只在 `darkmatter-harmonyos/` 下运行 `python3 tests/tools/sync_tracking.py`（它只重写 `darkmatter-harmonyos/tests/docs/templates/TEST-EXECUTION-TRACKING.csv`）。
- 真实测试不是默认脚手架：鸿蒙端 `entry/src/test`、`ohosTest` 只有 Hypium 示例，验收依据是 QA 用例文档；macOS 端用自研 `DarkMatterTestRunner`（非 XCTest，不要找 `swift test` 用例）。macOS 的 `scripts/run_e2e.sh` 会 `pkill DarkMatter` 并删除本机应用数据，运行前确认。

## 不入库的生成物与私密信息

- 各平台的 `build/`、`.build/`、`dist/`、`output/`、`oh_modules/`、`node_modules/`、`.hvigor/`、`.gradle*/`、`bin/`、`obj/` 等都是生成物或依赖，不入库。
- 仓库**不包含**签名证书/密钥库、`keystore.properties`、`local.properties`、个人本机路径、测试主机凭据/私钥；不要把本机文件带进提交（根 `.gitignore` 已覆盖常见情况）。
- HarmonyOS 的 `build-profile.json5` 里 `signingConfigs` 必须保持为空：本机签名由 DevEco Studio 生成（会写进该文件），提交前确认不要带上。
- 提交前用 `git status --short` 检查，不要把 `*.pem` / `*.p12` / `*.p7b` / `*.keystore` / 真实 IP / 用户名 / 主机地址带进仓库。

## 许可

- 仓库采用 PolyForm Noncommercial License 1.0.0（仅限个人/非商业使用，禁止商用），详见 `LICENSE`；第三方组件许可见 `THIRD-PARTY-NOTICES.md`。

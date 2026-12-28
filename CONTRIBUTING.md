# 贡献指南

感谢关注暗物质（DarkMatter）。提交贡献前请先阅读本文件与 [`LICENSE`](LICENSE)。

## 许可

- 本项目采用 [PolyForm Noncommercial License 1.0.0](LICENSE)，**仅限个人/非商业用途，禁止商业使用**。
- 提交 PR / Issue / 补丁即表示你同意你的贡献以同一许可（PolyForm Noncommercial 1.0.0）发布，并确认你有权这样做。

## 开始之前

- 本仓库是四个平台原生客户端的集合（HarmonyOS / macOS / Android / Windows），各平台独立构建、行为可能有差异。
- 先读根目录的 [`AGENTS.md`](AGENTS.md) 与对应平台的 `README.md` / `AGENTS.md`。
- 产品行为以 [`docs/暗物质产品功能说明书.md`](docs/暗物质产品功能说明书.md) 与各平台 `docs/qa/` 用例为准。

## 开发与验证

- macOS：`cd darkmatter-macos && bash scripts/build_app.sh release`；测试 `DM_SKIP_LIVE=1 swift run DarkMatterTestRunner`（更多见 `darkmatter-macos/README.md`）。
- Windows：`cd darkmatter-win && bash scripts/build.sh`；测试见 `darkmatter-win/tests/README.md`。
- Android：`cd darkmatter-android && ./gradlew assembleRelease`；更新逻辑自测见 `tools/updatelogic-test/run.sh`（见 `darkmatter-android/README.md`）。
- HarmonyOS：用 DevEco Studio 构建；见 `darkmatter-harmonyos/AGENTS.md`。
- 只提交与改动相关的文件；不要提交构建产物、依赖目录、签名材料与任何本机私密信息。

## 提交 PR

- 说明改动的平台、原因与验证方式（跑了哪些测试/用例）。
- 如果新增第三方代码/资源，请补充 [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) 并确认许可兼容。
- 不要在 Issue / PR 里粘贴私钥、密码、token、真实主机地址等敏感信息。
- 安全问题请按 [`SECURITY.md`](SECURITY.md) 私下报告，不要公开开 Issue。

## 行为准则

- 保持尊重、对事不对人；不要发布骚扰、歧视或泄露他人隐私的内容。

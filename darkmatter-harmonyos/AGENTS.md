# AGENTS.md

## 项目概览

- HarmonyOS（Stage 模型）原生应用「暗物质」，SSH 隧道管理工具；bundle `com.lazytools.wormhole`，单模块 `entry`，ArkTS/ArkUI + C++ N-API。
- `entry/src/main/ets/`：全部页面与业务逻辑；`entry/src/main/cpp/`：原生 `libssh_core.so`（libssh2 + OpenSSL 静态库）。
- `tests/` 是人工 QA 文档与工具，不是应用源码。
- `targetSdkVersion` / `compatibleSdkVersion` 为 `6.1.1(24)`，`strictMode.caseSensitiveCheck = true`。

## 构建与工具链

工具链未加入 PATH，位于 `/Applications/DevEco-Studio.app/Contents/tools`。

```bash
# 构建 HAP（从仓库根目录执行）
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default assembleHap --analyze=normal --parallel --incremental

# 清理后重建：在同样参数前加 clean
```

- 产物：`entry/build/default/outputs/default/entry-default-signed.hap`。
- 签名配置（`build-profile.json5` 的 `signingConfigs`）不入库：请用 DevEco Studio → Project Structure → Signing Configs 在本机生成；提交前确认 `signingConfigs` 为空，且不要带入 `cert/` 下的证书与密钥库。
- 依赖只有 `@ohos/hypium`/`@ohos/hamock`（`devDependencies`）；应用无第三方 JS 包，不要引入 npm/yarn 流程。
- ArkTS 规则见 `code-linter.json5`（含安全类 AES/hash/RSA 等禁用规则）；C++ 配置见 `.clang-tidy`/`.clangd`（C++17）。
- 原生库只支持 `arm64-v8a`（`entry/build-profile.json5` 的 `abiFilters`，且 `third_party/openssl/` 仅有 `arm64-v8a` 静态库）；不要用 x86_64 模拟器构建验证。改 C++ 后需重新触发 native 编译，新增源文件要加入 `entry/src/main/cpp/CMakeLists.txt`。

## 代码约定

- 入口是 `pages/Index.ets` 单页 + `NavDestination` 切页；状态集中在静态单例 `AppStore`，视图通过 `@StorageLink('appVersion')` / `@StorageLink('tickVersion')` 刷新。修改持久字段后调用 `AppStore.save()` 并 `AppStore.bump()`；每秒变化字段（心跳/耗时/重试倒计时）用 `bumpTick()`，避免整页重绘。
- 所有用户可见文案为中文且直接写在代码里（无 i18n 框架）；保持现有中文提示风格。原生层返回英文错误码/关键词，由 `SshNative.friendlyError()` 转成中文提示。
- 密码、私钥通过 `SecretStore` 存入 HarmonyOS Asset Store（超过 1024 字节按 900 字节分片），持久化到 `wormhole_state.json` 时会剥离明文；不要把这些敏感字段写回普通 state 文件或日志。
- 隧道连接/转发统一由 `TunnelEngine` 管理：同一主机共享一个控制 SSH 会话，隧道转发附着在该会话上；会话断开时转发进入 paused 状态，新会话通过 `attachForward` 恢复。新增功能不要另建独立 SSH 会话或绕过 `TunnelEngine`。
- 原生层所有 libssh2 会话操作必须持有 `SshContext::ioMutex`（probe/forward 使用短锁分片）；跨线程回调通过 `napi_threadsafe_function`。新增 N-API 方法需同步更新：`ssh_napi.cpp` 注册表、`entry/src/main/cpp/types/libssh_core/Index.d.ts`、ArkTS 封装 `services/SshNative.ets`。
- 颜色令牌同时存在于 `Theme.ets`、`resources/base/element/color.json`、`resources/dark/element/color.json`；新增/调整颜色三处必须一致，UI 中优先使用 `$r('app.color.*')` 或 `Theme` 令牌。

## 测试与 QA 文档

- `entry/src/test/` 与 `entry/src/ohosTest/` 只有 Hypium 示例脚手架（默认 `assertContain`），不是真实测试套件。
- 真实验收依据是 `tests/docs/01-*` 到 `07-*` 的 142 条人工用例；先读 `tests/docs/00-TEST-OVERVIEW.md`（含前置状态 S0–S6 与执行约定）。用例文档是唯一依据，只描述用户可见行为，不写平台名和实现细节；部分用例正文仍沿用 v1.2.1 之前的旧流程（见各用例文件顶部过时提示），执行前按当前实现核对。
- `tests/docs/templates/TEST-EXECUTION-TRACKING.csv` 由脚本生成，不要手改用例内容；增删用例后在 `darkmatter-harmonyos/` 下运行 `python3 tests/tools/sync_tracking.py`（只重写该 CSV，保留 `Status` 非 `Not Started` 的旧行）。

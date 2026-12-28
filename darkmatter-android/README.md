# 暗物质 · Android 版

暗物质 SSH 隧道管理工具的 Android 原生客户端（Kotlin + Jetpack Compose + JSch），与 macOS / Windows / HarmonyOS 版功能对齐。

- 目标平台：Android 10+（minSdk 28，targetSdk / compileSdk 37）
- 技术栈：Kotlin · Jetpack Compose · AndroidX WebKit（内置 WebView 网页工作区）· JSch（`com.github.mwiede:jsch`）
- 版本：1.2.1（versionCode 8）

## 构建

前置：JDK 21 与 Android SDK（compileSdk 37）。Gradle Wrapper 为 9.9.4。

```bash
cd darkmatter-android
# SDK 路径二选一：设置 ANDROID_HOME，或在本机创建 local.properties（已被 .gitignore 忽略）
JAVA_HOME=<jdk21> ./gradlew assembleRelease
```

产物：`app/build/outputs/apk/release/`。

### 签名

`app/build.gradle.kts` 会在 `cert/signing/keystore.properties` 存在时启用 release 签名（字段：`storeFile` / `storePassword` / `keyAlias` / `keyPassword`）。
该文件、`cert/` 与 `local.properties` 都在 `.gitignore` 中，**不会入库**；请用你自己的 keystore 在本机创建，不要提交签名材料。

## 文档

- 产品功能说明书：[`docs/暗物质产品功能说明书.md`](docs/暗物质产品功能说明书.md)
- 设计文档：[`docs/DESIGN.md`](docs/DESIGN.md)
- QA 用例：[`docs/qa/`](docs/qa/)
- WebView 兼容性报告：[`docs/WebView兼容优化报告-2026-12-24.md`](docs/WebView兼容优化报告-2026-12-24.md)

## 更新逻辑自测

`tools/updatelogic-test/run.sh` 对 `update.json` 的版本比较与解析做 JVM 验证。需先完成一次 `./gradlew assembleRelease`，并按本机路径设置 `JAVA_HOME` 与 `JSON_JAR`（默认取 DevEco Studio 自带 jar）。

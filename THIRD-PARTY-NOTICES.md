# 第三方组件与许可

本项目自身代码采用 GNU AGPL-3.0（GNU Affero General Public License v3.0，见 [`LICENSE`](LICENSE)）。以下第三方组件仍适用各自许可，其许可不因本项目许可而改变。

## 随源码 / 二进制分发

| 组件 | 版本 | 位置 | 许可 |
| --- | --- | --- | --- |
| libssh2 | 1.11.1 | `darkmatter-harmonyos/entry/src/main/cpp/third_party/libssh2/` | BSD-3-Clause |
| OpenSSL（arm64-v8a 静态库与头文件） | 3.0.13 | `darkmatter-harmonyos/entry/src/main/cpp/third_party/openssl/` | Apache-2.0 |
| Gradle Wrapper | 9.9.4 | `darkmatter-android/gradle/wrapper/` | Apache-2.0（Gradle） |

## 构建时拉取的依赖（不随仓库分发）

| 平台 | 依赖 | 许可 |
| --- | --- | --- |
| macOS | 系统 OpenSSH（`/usr/bin/ssh`、`ssh-keygen`、`ssh-keyscan`） | OpenSSH 许可（BSD 风格） |
| macOS | AppKit / WebKit（系统框架） | Apple SDK 许可 |
| Windows | .NET Framework 4.8 | Microsoft 许可 |
| Windows | SSH.NET | MIT |
| Windows | Newtonsoft.Json | MIT |
| Windows | BouncyCastle.Cryptography | MIT |
| Windows | Microsoft.Web.WebView2 | Microsoft 许可 |
| Windows | Microsoft.NETFramework.ReferenceAssemblies.net48 | MIT |
| Android | AndroidX / Jetpack Compose / WebKit | Apache-2.0 |
| Android | com.github.mwiede:jsch | BSD 风格（JSch 许可） |
| 测试 | Node.js `ssh2`（`Tests/fixtures`、`tests/fixtures`，`npm install` 获取，不入库） | MIT |

> 以上清单用于提示，不构成法律意见；分发二进制或源码时请保留相应组件的许可文件。

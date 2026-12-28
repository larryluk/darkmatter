# 安全策略

## 报告漏洞

请不要在公开 Issue / PR 中披露安全问题。请使用本仓库的 GitHub 私密漏洞报告（Security → Report a vulnerability / Security Advisories）私下联系维护者。

报告时请尽量提供：

- 受影响的平台与版本；
- 复现步骤（不要附带真实凭据、私钥或主机地址）；
- 影响说明。

## 范围与约定

- 仓库**不包含**任何签名证书、密钥库、私钥或真实主机凭据；根目录 `.gitignore` 会阻止常见私密文件被提交。
- 应用在设计上不会把密码/私钥写入 `state.json`：macOS 用 Keychain，Windows 用 DPAPI，Android 用 Android Keystore，HarmonyOS 用 Asset Store。
- 应用内更新仅从本仓库的 GitHub Releases 拉取 `update.json` 与安装包，并校验大小与 SHA-256。
- 请勿在公开渠道披露未修复的漏洞细节；修复发布后会致谢（如你愿意）。

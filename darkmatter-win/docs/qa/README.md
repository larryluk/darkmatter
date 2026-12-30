# 暗物质 · 测试文档

**状态**：用例已编写完成，待执行　｜　创建日期：2026-12-21　｜　用例总数：141 条

---

## 文档索引

| 文档 | 说明 |
|------|------|
| `00-TEST-OVERVIEW.md` | 测试范围、环境与数据、前置状态编号、优先级规则、执行约定、发版门禁 |
| `01-HOST-TEST-CASES.md` | 主机连接用例（28 条） |
| `02-TUNNEL-TEST-CASES.md` | 隧道与映射用例（48 条） |
| `03-WEB-TEST-CASES.md` | 网页服务用例（14 条） |
| `04-KEY-TEST-CASES.md` | 密钥管理用例（18 条） |
| `05-SETTINGS-TEST-CASES.md` | 设置与外观用例（17 条） |
| `06-STABILITY-TEST-CASES.md` | 稳定性与适配用例（7 条） |
| `07-SECURITY-TEST-CASES.md` | 安全用例（9 条） |
| `templates/TEST-EXECUTION-TRACKING.csv` | 执行追踪表，已预置全部 141 条用例，状态均为「Not Started」 |
| `templates/BUG-TRACKING-TEMPLATE.csv` | 缺陷登记表 |
| `templates/WEEKLY-PROGRESS-REPORT.md` | 周报模板 |
| `MASTER-QA-PROMPT.md` | 交给 AI 自动执行测试的提示词 |

---

## 执行方式

1. 先读 `00-TEST-OVERVIEW.md`，按第 2 节准备测试主机与数据。
2. 按 P0 → P1 → P2 → P3 的顺序执行各文档中的用例。
3. 每执行完一条，立即在 `TEST-EXECUTION-TRACKING.csv` 中登记结果。
4. 用例失败时在 `BUG-TRACKING-TEMPLATE.csv` 登记缺陷，写明复现步骤、设备与版本、严重级别。

用例文档是唯一依据；追踪表只记录状态，不要在追踪表里修改用例内容。若用例文档有增删，重新生成追踪表：

> 同步脚本仅随鸿蒙版提供：在仓库根执行 `python3 darkmatter-harmonyos/tests/tools/sync_tracking.py`（它只重写 `darkmatter-harmonyos/tests/docs/templates/TEST-EXECUTION-TRACKING.csv`，保留 Status 非 Not Started 的旧行）。其他平台副本没有同步脚本，请按用例文档手工核对追踪表。

---

## 发版门禁

| 门禁 | 目标 | 当前 |
|------|------|------|
| 用例执行率 | 100% | 0 / 141 |
| 通过率 | ≥ 80% | 未开始 |
| P0 缺陷 | 0 | 0 |
| P1 缺陷 | ≤ 5 | 0 |
| 安全用例 | P0 级全部通过 | 未开始 |

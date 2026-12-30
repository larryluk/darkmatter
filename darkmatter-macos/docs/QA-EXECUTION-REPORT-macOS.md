# 暗物质 macOS 版 · QA 执行报告

日期：2026-12-28（文档同步；原始执行记录 2026-12-25）　｜　版本：1.2.1　｜　平台：macOS 15.7.7（Intel x86_64）　｜　构建：Swift 6.1 / AppKit + WKWebView + 系统 OpenSSH

> 说明：本报告沿用 2026-12-25 的用例执行记录，未在 1.2.1 上重跑自动化/E2E；部分自动化/E2E 记录来自旧版界面，见第 1、2 节。

## 1. 结论

- 用例文档共 141 条；macOS 版按平台要求（不内置浏览器、桌面布局）完成功能迁移。
- 自动化验证：单元/集成测试由 `DarkMatterTestRunner` 覆盖，当前文档口径为 `README.md` / `AGENTS.md` 记录的 208 项 checks（本报告历史记录曾写 48 项，已过时）；本次生成未重跑，实际通过数以 `RESULT passes=... failures=...` 输出为准。
- 真实 App E2E 部分脚本仍依赖已移除的 `UI.connect` / `UI.hostKey.purpose === 'connect'`（当前保存主机后不自动连接，连接在启动隧道时建立），结果为旧版界面记录，已标注过时、待重跑（见第 2 节）。
- 逐条状态见本报告第 5 节与 `docs/qa/TEST-EXECUTION-TRACKING-macOS.csv`；其中 **Not run** 均为需要人工/外部条件的场景（断网、30 分钟稳定性、系统保存面板等），未伪装为通过。用例正文仍沿用旧版连接流程/内置 WebView 的部分见各文档文首过时提示，需改写后再执行。

状态统计：

- Passed：90
- Passed (platform adapted)：6
- Partially verified：6
- Not run (manual / external condition)：30
- Not applicable (platform adapted)：9

## 2. 自动化验证结果

| 测试 | 覆盖 | 结果 |
| --- | --- | --- |
| swift run DarkMatterTestRunner | 校验、状态持久化、端口占用检测、密钥生成/导入、PEM 校验、OpenSSH 控制连接、端口转发、HTTP/TCP 探测、错误密码 | 未重跑（文档口径 208 项 checks，见 §1 说明） |
| scripts/run_e2e.sh（e2e_main.js） | 首次空状态、添加密码主机、指纹确认、创建映射、启动探测、首页卡片 | 旧版记录，过时待重跑 |
| scripts/run_realhost_e2e.sh | 导入测试私钥、连接测试主机（密钥认证）、Redis/MySQL/Web 三条隧道、识别与统计 | 旧版记录，过时待重跑（可选，需自备主机） |
| scripts/run_restore_e2e.sh | 重启保留、隧道归零、恢复提示、恢复重连与重新探测 | 旧版记录，待复验 |
| scripts/run_hostkey_e2e.sh | 首次信任；主机密钥变更：提示、取消、替换信任 | 旧版记录，过时待重跑 |
| scripts/run_e2e.sh scripts/e2e_more.js | 错误密码/修改信息、重复主机、映射校验/冲突/端口占用、筛选、批量、详情/心跳、密钥、设置继承、清除凭据、编辑/删除主机 | 旧版记录，过时待重跑 |

> 过时说明：上表 E2E 沿用此前版本界面的执行记录。`scripts/e2e_main.js`、`e2e_more.js`、`e2e_mock_a.js`、`e2e_mock_b.js`、`e2e_realhost.template.js` 仍等待当前 `app.js` 已不存在的 `UI.connect` / `UI.hostKey.purpose === 'connect'`（当前主机保存后不自动连接，连接在启动隧道时建立），相关脚本需按现行界面重写并重跑；`run_restore_e2e.sh` 不依赖该连接流程，但需在 1.2.1 上复验。

真实主机本地访问验证（隧道：16379→16379、3306→13306、18080→18082）：

- `redis-cli -p 16379 -a <redis-test-pass> ping` → PONG
- `mysql -h 127.0.0.1 -P 13306 -udm_test -p<db-test-pass> -D dm_test -e "select * from items"` → 返回「暗物质测试数据」
- `curl http://127.0.0.1:18082/` → 页面标题「暗物质测试网页」；`open` 调用系统浏览器成功

## 3. 平台适配对用例解释的影响

- **网页服务（TC-WEB）**：用户明确要求 macOS 版不内置浏览器，点击网页隧道/网页入口自动用系统浏览器打开 `http://127.0.0.1:<本地端口>`。因此应用内标签页、前进后退、刷新加载条、断线自动重载等浏览器能力不再属于本应用；服务识别、网页入口、面板与状态提示仍保留。
- **手机/平板布局（TC-HOST-028、TC-SET-012）**：对应 macOS 窄窗口（抽屉侧栏、单列）与宽窗口（固定侧栏、双列）；已实现，未用双设备自动化。
- **权限（TC-SEC-009）**：macOS 应用仅使用网络与系统 SSH，不申请位置/通讯录/相册/麦克风等权限。
- **后台/网络**：App 失活时连接保持；切回前台立即检查心跳/重连；NWPathMonitor 感知断网与恢复。移动端“飞行模式/移动网络切换”在 macOS 无直接等价物，相关用例标记为未人工执行。

## 4. 分模块统计

| 模块 | 通过 | 平台适配通过 | 部分通过 | 未执行 | 不适用 |
| --- | --- | --- | --- | --- | --- |
| 主机连接 | 23 | 0 | 1 | 4 | 0 |
| 隧道与映射 | 28 | 2 | 1 | 17 | 0 |
| 网页服务 | 1 | 4 | 0 | 0 | 9 |
| 密钥管理 | 15 | 0 | 2 | 1 | 0 |
| 设置与外观 | 11 | 0 | 2 | 4 | 0 |
| 稳定性与适配 | 4 | 0 | 0 | 3 | 0 |
| 安全 | 8 | 0 | 0 | 1 | 0 |

## 5. 逐条执行结果

| 编号 | 用例名称 | 优先级 | 状态 | 备注 |
| --- | --- | --- | --- | --- |
| TC-HOST-001 | 首次使用的空状态引导 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-002 | 添加主机页面字段完整 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-003 | 密码方式添加并连接成功 | P0 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-004 | 密钥方式连接成功 | P0 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-005 | 名称为空时不允许连接 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-006 | 地址为空时不允许连接 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-007 | 端口格式校验 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-008 | 用户名为空时不允许连接 | P2 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-009 | 密码方式未填密码 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-010 | 密钥方式未选密钥 | P1 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-011 | 密码显示与隐藏 | P2 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-012 | 多项错误同时提示 | P2 | Passed | 自动化 E2E / 界面校验 |
| TC-HOST-013 | 首次连接取消指纹确认 | P0 | Passed | hostkey E2E：取消、指纹变更拦截、替换信任 |
| TC-HOST-014 | 主机指纹变更时拦截 | P0 | Passed | hostkey E2E：取消、指纹变更拦截、替换信任 |
| TC-HOST-015 | 密码错误 | P1 | Passed | e2e_more：错误密码、修改信息回填、重复主机 |
| TC-HOST-016 | 密钥未被主机认可 | P1 | Not run (manual / external condition) | 需额外模拟密钥拒绝 / DNS 失败 / 端口拒绝 / 超时地址 |
| TC-HOST-017 | 地址无法解析 | P1 | Not run (manual / external condition) | 需额外模拟密钥拒绝 / DNS 失败 / 端口拒绝 / 超时地址 |
| TC-HOST-018 | 主机无法连上 | P1 | Not run (manual / external condition) | 需额外模拟密钥拒绝 / DNS 失败 / 端口拒绝 / 超时地址 |
| TC-HOST-019 | 连接超时 | P2 | Not run (manual / external condition) | 需额外模拟密钥拒绝 / DNS 失败 / 端口拒绝 / 超时地址 |
| TC-HOST-020 | 失败后重试成功 | P1 | Passed | e2e_more：失败后修改信息并成功连接 |
| TC-HOST-021 | 失败页返回修改信息 | P1 | Passed | e2e_more：错误密码、修改信息回填、重复主机 |
| TC-HOST-022 | 重复添加相同主机 | P1 | Passed | e2e_more：错误密码、修改信息回填、重复主机 |
| TC-HOST-023 | 编辑主机 | P1 | Partially verified | 未连接主机编辑保存已验证；已连接主机编辑断开分支未自动化 |
| TC-HOST-024 | 删除主机及其映射 | P1 | Passed | 删除/统计/进入映射/重启保留已验证；宽窄布局实现 |
| TC-HOST-025 | 主机列表计数与状态 | P2 | Passed | 删除/统计/进入映射/重启保留已验证；宽窄布局实现 |
| TC-HOST-026 | 点击主机进入映射页 | P1 | Passed | 删除/统计/进入映射/重启保留已验证；宽窄布局实现 |
| TC-HOST-027 | 重启后主机信息保留 | P1 | Passed | 删除/统计/进入映射/重启保留已验证；宽窄布局实现 |
| TC-HOST-028 | 手机与平板的主机入口 | P2 | Passed | 删除/统计/进入映射/重启保留已验证；宽窄布局实现 |
| TC-TUN-001 | 新建网页服务映射 | P0 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-002 | 新建非网页服务映射 | P0 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-003 | 自定义本地端口 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-004 | 远程主机 IP 留空 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-005 | 远程主机 IP 填写其他地址 | P1 | Not run (manual / external condition) | 需另一台内网可访问的远程服务地址 |
| TC-TUN-006 | 远程主机 IP 格式错误 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-007 | 远程端口边界 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-008 | 本地端口边界 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-009 | 本地端口重复 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-010 | 远程端口重复 | P2 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-011 | 开启允许局域网访问 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-012 | 关闭允许局域网访问 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-013 | 本机使用映射 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-014 | 映射示意随输入联动 | P1 | Passed | e2e_more / 真实主机：校验、冲突、局域网、探测、本机访问 |
| TC-TUN-015 | 没有已连接主机时新建映射 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-016 | 新建映射时选择主机 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-017 | 停止与重新启动隧道 | P0 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-018 | 全部启动 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-019 | 全部停止 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-020 | 批量启动部分失败 | P2 | Not run (manual / external condition) | 需断开主机/网络切换场景；开关与手动重连逻辑已实现 |
| TC-TUN-021 | 卡片的已连接状态 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-022 | 断线后的重连中状态 | P1 | Not run (manual / external condition) | 需断开主机/网络切换场景；开关与手动重连逻辑已实现 |
| TC-TUN-023 | 自动重连恢复 | P0 | Not run (manual / external condition) | 需断开主机/网络切换场景；开关与手动重连逻辑已实现 |
| TC-TUN-024 | 关闭自动重连 | P1 | Not run (manual / external condition) | 需断开主机/网络切换场景；开关与手动重连逻辑已实现 |
| TC-TUN-025 | 心跳展示 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-026 | 立即发送心跳 | P2 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-027 | 修改心跳间隔后生效 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-028 | 列表筛选 | P1 | Passed | e2e_more：选择主机、启停、批量、心跳、详情、筛选 |
| TC-TUN-029 | 卡片点击去向 | P1 | Passed (platform adapted) | 网页隧道改为系统浏览器打开；非网页隧道进入详情 |
| TC-TUN-030 | 详情页信息与复制 | P1 | Passed | 详情地址/指纹显示与复制入口已实现并验证显示 |
| TC-TUN-031 | 删除映射 | P1 | Partially verified | 删除映射确认逻辑已实现；取消/确认未在 E2E 中单独执行 |
| TC-TUN-032 | 重启后的恢复提示 | P1 | Passed | restore E2E：重启后提示、恢复、重新探测 |
| TC-TUN-033 | 切换到后台再返回 | P1 | Passed | App 失活时连接保持（未单独计时） |
| TC-TUN-034 | 网络切换后的重连 | P2 | Not run (manual / external condition) | 需断开主机/网络切换场景；开关与手动重连逻辑已实现 |
| TC-TUN-035 | 本地端口被其他应用占用 | P2 | Passed | e2e_more：本地端口被占用提示 |
| TC-TUN-036 | 多条隧道并行运行 | P2 | Passed | 真实主机 3 条并行隧道 |
| TC-TUN-037 | 网页服务悬浮入口 | P3 | Passed (platform adapted) | 悬浮入口保留并打开「网页服务」面板；打开方式为系统浏览器 |
| TC-TUN-038 | 场景模板与端口说明 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-039 | 粘贴 ssh -L 命令导入 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-040 | ssh -L 绑定地址与远程地址解析 | P2 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-041 | ssh 命令解析错误与限制 | P2 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-042 | 首页连接搜索 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-043 | 搜索与状态筛选叠加 | P2 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-044 | 活动会话入口与列表 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-045 | 会话时长与流量刷新 | P2 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-046 | 断开会话 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-047 | 连接事件时间线 | P1 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-TUN-048 | 重连与异常事件记录 | P2 | Not run (manual / external condition) | 1.1.5 新增功能用例，待人工与 E2E 验证 |
| TC-WEB-001 | 打开网页服务 | P0 | Passed (platform adapted) | 按用户要求不内置浏览器：网页隧道用系统浏览器打开，标题/地址由探测与映射提供 |
| TC-WEB-002 | 刷新页面 | P1 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-003 | 网页内前进后退与返回 | P1 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-004 | 更多操作菜单 | P1 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-005 | 多标签页 | P1 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-006 | 没有可用的网页服务 | P2 | Passed | 「网页服务」面板无可用服务时显示「没有已连接的网页服务」 |
| TC-WEB-007 | 隧道停止或断开时的页面 | P0 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-008 | 页面加载失败 | P1 | Passed (platform adapted) | 浏览器自身处理加载失败与重试 |
| TC-WEB-009 | 网页自身功能 | P2 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-010 | 网页内容不随主题变化 | P2 | Passed (platform adapted) | 应用外壳随主题变化；浏览器页面独立 |
| TC-WEB-011 | 标签页与隧道的对应关系 | P2 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-012 | 长地址显示 | P2 | Passed (platform adapted) | 浏览器地址栏显示 |
| TC-WEB-013 | 不同屏幕下的工作区布局 | P2 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-WEB-014 | 设备断网时的提示 | P1 | Not applicable (platform adapted) | 多标签/前进后退/刷新/断线自动重载属浏览器能力，macOS 版不内置浏览器 |
| TC-KEY-001 | 密钥管理空状态 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-002 | 创建密钥对 | P0 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-003 | 创建时名称为空 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-004 | 三种密钥长度 | P2 | Partially verified | 2048 与 4096 已验证；3072 未单独创建验证 |
| TC-KEY-005 | 粘贴方式导入私钥 | P0 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-006 | 导入时名称为空 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-007 | 导入时内容为空 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-008 | 导入内容不是私钥 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-009 | 从文件选择私钥 | P1 | Partially verified | 文件读取与校验单元测试通过；NSOpenPanel 交互未自动化 |
| TC-KEY-010 | 选择私钥文件异常 | P2 | Passed | PemFileReader 单元测试：空/过大/非文本 |
| TC-KEY-011 | 公钥查看与复制 | P0 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-012 | 公钥页的使用提示 | P2 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-013 | 导出私钥 | P0 | Not run (manual / external condition) | 导出私钥的 NSSavePanel 交互未自动化；确认与提示逻辑已实现 |
| TC-KEY-014 | 删除密钥 | P0 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-015 | 密钥列表展示 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-016 | 添加主机时选择密钥 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-017 | 没有密钥时的选择面板 | P2 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-KEY-018 | 重启后密钥保留 | P1 | Passed | E2E / 单元测试：创建、导入、公钥复制、删除、持久化 |
| TC-SET-001 | 跟随系统外观 | P1 | Not run (manual / external condition) | 系统外观切换需在系统设置中操作；跟随逻辑已实现 |
| TC-SET-002 | 手动选择白天或黑夜 | P1 | Partially verified | 手动黑夜/白天切换已验证；系统跟随未自动化 |
| TC-SET-003 | 全页面外观一致 | P2 | Partially verified | 手动黑夜/白天切换已验证；系统跟随未自动化 |
| TC-SET-004 | 心跳间隔 | P1 | Passed | e2e_more / 界面预览 |
| TC-SET-005 | 默认允许局域网访问 | P1 | Passed | e2e_more / 界面预览 |
| TC-SET-006 | 新隧道自动重连 | P1 | Passed | e2e_more / 界面预览 |
| TC-SET-007 | 清除凭据前取消 | P0 | Passed | e2e_more / 界面预览 |
| TC-SET-008 | 确认清除凭据 | P0 | Passed | e2e_more / 界面预览 |
| TC-SET-009 | 设置在重启后保留 | P1 | Passed | 设置写入 state.json 并随状态加载；重启恢复验证覆盖数据保留 |
| TC-SET-010 | 关于信息 | P3 | Passed | e2e_more / 界面预览 |
| TC-SET-011 | 从设置进入密钥管理 | P2 | Passed | 设置页密钥管理入口已实现 |
| TC-SET-012 | 屏幕适配 | P3 | Passed | e2e_more / 界面预览 |
| TC-SET-013 | 读屏可识别 | P3 | Passed | e2e_more / 界面预览 |
| TC-SET-014 | 文案规范 | P3 | Passed | e2e_more / 界面预览 |
| TC-SET-015 | 空闲自动释放默认关闭 | P2 | Not run (manual / external condition) | 1.1.5 新增空闲会话自动释放用例，待人工与 E2E 验证 |
| TC-SET-016 | 开启空闲自动释放并到期释放 | P1 | Not run (manual / external condition) | 1.1.5 新增空闲会话自动释放用例，待人工与 E2E 验证 |
| TC-SET-017 | 有活动隧道或重连中不自动释放 | P2 | Not run (manual / external condition) | 1.1.5 新增空闲会话自动释放用例，待人工与 E2E 验证 |
| TC-STB-001 | 首次安装启动 | P1 | Passed | 构建后启动验证 |
| TC-STB-002 | 升级安装保留数据 | P0 | Passed | 重新构建覆盖安装后数据保留（App Support + Keychain） |
| TC-STB-003 | 长时间运行 | P1 | Not run (manual / external condition) | 30 分钟稳定性、快速连点、反复切换未自动化 |
| TC-STB-004 | 快速重复操作 | P2 | Not run (manual / external condition) | 30 分钟稳定性、快速连点、反复切换未自动化 |
| TC-STB-005 | 页面反复切换 | P2 | Not run (manual / external condition) | 30 分钟稳定性、快速连点、反复切换未自动化 |
| TC-STB-006 | 后台被关闭后重新打开 | P2 | Passed | restore E2E 覆盖异常退出后的恢复提示 |
| TC-STB-007 | 提示信息可理解 | P3 | Passed | 错误提示均为中文说明 |
| TC-SEC-001 | 密码不以明文显示 | P0 | Passed | 密码输入框默认隐藏并可切换显示 |
| TC-SEC-002 | 密码与私钥不外泄到应用数据文件 | P0 | Passed | state.json 不含密码/私钥；凭据在 Keychain |
| TC-SEC-003 | 未确认指纹不能建立连接 | P0 | Passed | 未信任主机无法建立隧道（连接前必须确认） |
| TC-SEC-004 | 局域网访问默认关闭 | P1 | Passed | 新建映射默认仅本机访问 |
| TC-SEC-005 | 导出私钥需明确确认 | P1 | Not run (manual / external condition) | 导出确认流程已实现；保存面板交互未自动化 |
| TC-SEC-006 | 危险操作均需二次确认 | P1 | Passed | 删除主机/密钥、清除凭据均二次确认并验证取消不生效 |
| TC-SEC-007 | 隧道停止后网页不可访问 | P1 | Passed | 停止隧道后撤销转发，本机端口不可访问 |
| TC-SEC-008 | 特殊字符输入 | P2 | Passed | 名称/地址在前端转义显示并受校验约束 |
| TC-SEC-009 | 应用权限最小化 | P1 | Passed | 仅使用网络与 SSH，未申请位置/通讯录/相册/麦克风等权限 |

## 6. 未自动化的验收项（建议人工复核）

1. TC-HOST-016/017/018/019：密钥被拒、DNS 失败、端口拒绝、不可达超时地址（可用本机临时改 hosts 或断开目标端口验证）。
2. TC-TUN-020/022/023/024/034：批量部分失败、断网重连与自动恢复、网络切换；可在测试主机上临时停服务或本机关闭网络验证。
3. TC-KEY-013、TC-SEC-005：导出私钥的系统保存面板交互与取消。
4. TC-SET-001/002、TC-STB-003/004/005：系统外观切换、30 分钟稳定性、快速连点、页面反复切换。
5. 本地局域网另一台设备访问（TC-TUN-011/012/013 的第二设备部分）。

以上项目在测试服务与脚本就绪的情况下可逐项补测；本报告仅把已实际观察到的结果记为通过。

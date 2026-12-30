# SSH 隧道 · 设计规范（DESIGN.md）

> 适用范围：新增页面的视觉与交互参考。新页面动手前先过一遍 §1 原则与 §2 令牌，按 §5 骨架 + §6 组件拼装，交付前跑 §12 验收清单。
> 来源：2026-12-16 版交互原型（单文件见 `docs/SSH隧道-交互原型.html`，含 H5 网页服务与白天 / 黑夜 / 跟随系统三态主题）。文中类名即原型类名。
>
> **文档状态（2026-12-28 核实）**：本文是原型阶段的规范快照，部分内容已过时：
> - 原型制作工程（`src/tunnel/`、`output/`、`src/build_tunnel.py`、`src/shot_tunnel.js`、`/workspace` 命令）未随本仓库提供，§8.5、§13.10、§14 中相关路径与命令不可用；
> - v1.2.1 已移除「连接主机 / 正在连接」流程（§7 的 `connecting` 等、§8.4 相关状态），并新增内网模式、活动会话、隧道名等界面；
> - §11 仅为鸿蒙（ArkUI）实现对应；macOS / Windows / Android 的实现以各自源码为准。
> 页面与功能的当前口径以《暗物质产品功能说明书》为准。

---

## 1. 设计原则

一句话：**偏平、简约、鸿蒙原生的 SSH 隧道工具**。

| # | 原则 | 落地方式 |
|---|------|----------|
| 1 | 平：无阴影、无渐变 | 没有投影与渐变；层次只靠 1px 发丝线 `--line` + 圆角 + 四级表面（`--bg` / `--surface` / `--surface-2` / `--surface-3`）。`box-shadow` 只用于 0 模糊的描边（分段控件选中块 `0 0 0 1px var(--line)`、抽屉主机状态点的底圈） |
| 2 | 单一强调色 | 信号蓝 `--accent-solid` 只给主操作与当前选中；绿 / 琥珀 / 红只表状态，不做装饰 |
| 3 | 数据用等宽 | 端口、地址、密钥、指纹、代码一律 `.mono`（等宽字体 + tabular-nums） |
| 4 | 签名元素 | 每条隧道卡片必有：底部 2px 心跳线 + 「远程 :端口 → 本地 :端口」端口对 |
| 5 | 原生壳 + H5 分层 | 原生只做壳（导航、刷新、系统能力、状态点）；H5 内容自带视觉，不随原生主题反色 |

文案约定：按钮动词开头（连接 / 保存并开启隧道 / 立即重试 / 返回隧道列表）；toast 用「已…」或「请…」（已复制公钥 / 请填写密钥名称）；错误提示写明字段与范围（远程主机端口需在 1 到 65535 之间）；标题不加句号。

---

## 2. 设计令牌（CSS 变量，浅深两套同名）

| 令牌 | 浅色 | 深色 | 用途 |
|------|------|------|------|
| `--bg` | `#F3F4F6` | `#0D0F12` | 页面底色 |
| `--surface` | `#FFFFFF` | `#16191D` | 卡片、分组、抽屉、面板 |
| `--surface-2` | `#F3F4F6` | `#1E2227` | 次按钮底、:active 态、图标容器、分段底 |
| `--surface-3` | `#E7EAEE` | `#2A2F36` | 心跳线轨道、开关关态、雷达圈底 |
| `--line` | `#E4E7EB` | `#262B31` | 发丝线（分组边框、行分隔） |
| `--line-2` | `#D3D8DE` | `#363C45` | 强分隔、未选中 radio 边框、面板手柄 |
| `--text` | `#15181C` | `#E9ECEF` | 主文字 |
| `--text-2` | `#56606B` | `#9BA5B1` | 次要文字、标签 label |
| `--text-3` | `#66707C` | `#7C8693` | 辅助小字、占位符 |
| `--accent` | `#0A59F7` | `#5B93FF` | 文字 / 图标态的强调蓝 |
| `--accent-solid` | `#0A59F7` | `#2F6FF0` | 实心背景（主按钮、logo、开关开态、选中） |
| `--accent-soft` | `#E8EFFE` | `#172744` | 强调浅底（网页 tag、H5 上传钮底） |
| `--ok` / `--ok-dot` / `--ok-soft` | `#07733D` / `#10A35C` / `#E3F5EB` | `#34C77B` / `#34C77B` / `#12291E` | 已连接文字 / 圆点 / 浅底 |
| `--warn` / `--warn-dot` / `--warn-soft` | `#8F5300` / `#D98A00` / `#FDF1DC` | `#F0A43A` / `#F0A43A` / `#2C2212` | 重连、已断开、探测中 |
| `--danger` / `--danger-soft` | `#BF3030` / `#FCE9E9` | `#F26D6D` / `#2E1A1A` | 错误、删除 |
| `--seg-on` | `#FFFFFF` | `#2C323A` | 分段控件选中块底色 |
| `--scrim` | `rgba(15,18,22,.38)` | `rgba(0,0,0,.58)` | 遮罩 |
| `--toast-bg` / `--toast-fg` | `#1B1F24` / `#FFFFFF` | `#E9ECEF` / `#111418` | 反色提示条 |
| `--bezel` | `#0B0D10` | `#050607` | 设备边框 |

规则：

- 页面里只用语义变量，不写死十六进制色值；唯一例外是 H5 内嵌区域（见 §10），它自带色板且不随主题变化。
- 文字色与圆点色分离：`--ok / --warn / --danger` 已按 AA 压暗，圆点用 `--ok-dot / --warn-dot`。
- 深色下 `--accent`（文字 / 图标）比 `--accent-solid`（实心底）亮一档，保证白字按钮与蓝色文字都过 AA。
- 新增任何颜色必须同时在 `[data-theme="light"]` 与 `[data-theme="dark"]` 两套里定义。

```css
:root,[data-theme="light"]{
  --bg:#F3F4F6;--surface:#FFFFFF;--surface-2:#F3F4F6;--surface-3:#E7EAEE;
  --line:#E4E7EB;--line-2:#D3D8DE;
  --text:#15181C;--text-2:#56606B;--text-3:#66707C;
  --accent:#0A59F7;--accent-solid:#0A59F7;--accent-soft:#E8EFFE;
  --ok:#07733D;--ok-dot:#10A35C;--ok-soft:#E3F5EB;
  --warn:#8F5300;--warn-dot:#D98A00;--warn-soft:#FDF1DC;
  --danger:#BF3030;--danger-soft:#FCE9E9;
  --seg-on:#FFFFFF;
  --scrim:rgba(15,18,22,.38);--toast-bg:#1B1F24;--toast-fg:#FFFFFF;--bezel:#0B0D10;
  color-scheme:light;
}
[data-theme="dark"]{
  --bg:#0D0F12;--surface:#16191D;--surface-2:#1E2227;--surface-3:#2A2F36;
  --line:#262B31;--line-2:#363C45;
  --text:#E9ECEF;--text-2:#9BA5B1;--text-3:#7C8693;
  --accent:#5B93FF;--accent-solid:#2F6FF0;--accent-soft:#172744;
  --ok:#34C77B;--ok-dot:#34C77B;--ok-soft:#12291E;
  --warn:#F0A43A;--warn-dot:#F0A43A;--warn-soft:#2C2212;
  --danger:#F26D6D;--danger-soft:#2E1A1A;
  --seg-on:#2C323A;
  --scrim:rgba(0,0,0,.58);--toast-bg:#E9ECEF;--toast-fg:#111418;--bezel:#050607;
  color-scheme:dark;
}
```

---

## 3. 字体与字阶

- 正文栈：`"HarmonyOS Sans SC","HarmonyOS Sans","PingFang SC","Noto Sans CJK SC","Noto Sans SC","Microsoft YaHei",system-ui,sans-serif`
- 等宽栈（`.mono`）：`ui-monospace,"SF Mono","JetBrains Mono","Cascadia Mono",Menlo,Consolas,"DejaVu Sans Mono",monospace`，并加 `font-variant-numeric:tabular-nums`
- 基准：15px / 行高 1.45；`-webkit-font-smoothing:antialiased`
- 图标：24 viewBox，`stroke-width:1.7`，圆头圆角，`fill:none`；顶栏按钮内 svg 22，行内 20，小字旁 13–16

| 用途 | 字号 / 字重 | 颜色 | 类名 |
|------|-------------|------|------|
| 页面标题 | 20 / 600，字距 .2px | `--text` | `.tb-title` |
| 页内名称（密钥名） | 22 / 600 | `--text` | `.pk-name` |
| 弹层 / 抽屉标题 | 18 / 600 | `--text` | `.sheet h3`、`.d-name` |
| 空状态 / 错误标题 | 17 / 600 | `--text` | `.empty b`、`.werr b` |
| 主按钮 | 16 / 500 | 白 / `--text` | `.btn` |
| 正文、输入、主机名 | 15 / 400–500 | `--text` | `.frow input`、`.h-main b` |
| 表单 label | 14 / 400 | `--text-2` | `.frow > label` |
| 分段控件 | 14 / 400–500 | `--text` / `--text-2` | `.seg2 button` |
| 状态、区块标题、列表说明 | 13 / 400–500 | 状态色 / `--text-2` | `.st`、`.sec`、`.cap` |
| 提示文案 | 12.5 / 400，行高 1.55 | `--text-3` | `.hint`、`.sub` |
| 标签 chip | 12 / 500 | `--text-2`（web 用 accent） | `.tag` |
| 端口对（等宽） | 19 / 600 | `--text` | `.pp b` |
| 详情端口（等宽） | 21 / 600 | `--text` | `.hero-ports` |
| 心跳环数字 | 17 / 600 | `--text` | `.ring span` |
| toast | 14 / 400 | `--toast-fg` | `.toast` |

不换行规则：标题、主机名、地址、URL 一律 `white-space:nowrap;overflow:hidden;text-overflow:ellipsis`，且父级必须 `min-width:0`；只有 `.hint`、`.notes`、`.empty p`、`.werr p` 允许换行。

---

## 4. 圆角、尺寸、间距与动效

圆角只用这几档：

| 圆角 | 用途 |
|------|------|
| 8–10 | 品牌 logo 小底、H5 按钮 / 弹窗按钮、外层分段 |
| 12–14 | 图标按钮 `.ib`、抽屉行、列表图标容器、输入框、密钥框 |
| 16 | 卡片 `.card`、分组 `.group`、映射示意 `.map` |
| 18–22 | 空状态图标容器、H5 弹窗、toast（22） |
| 23 | 主按钮胶囊（高 46） |
| 28 | 抽屉右缘、底部面板上缘 |
| 34 / 44 | 手机屏 / 设备框 |

尺寸与触控：

- 画布：手机 360 × 780（设备框 380，含 10px 边），状态栏 36，顶部栏 52，底部固定区 `padding:12px 16px 28px`。
- 触控热区：图标按钮 44×44；列表行与表单项最小高度 ≥ 46（表单项 52）；开关 44×24；主按钮高 46；H5 内图标按钮 40×40 为下限。
- 抽屉宽 296；底部面板最大高 86%，`padding:8px 16px 30px`。
- 页面左右边距 16（`.scroll` 的 `padding:4px 16px 30px`）；卡片内边距 14–16。
- 区块标题 `.sec` 外边距 `20px 4px 8px`；分组 `.group` 之间 16。
- 分段控件：页面内 `.seg2` 高 36；外层原型顶栏 `.seg` 高 28。

动效：

| 场景 | 时长 / 曲线 |
|------|--------------|
| 抽屉滑入 | .26s cubic-bezier(.2,.8,.2,1) |
| 底部面板上滑 | .26s cubic-bezier(.2,.8,.2,1) |
| 页面进入 `.page.in` | .22s ease-out，translateX 14px + opacity |
| 遮罩淡入 | .2s ease-out |
| toast 进入 | .2s ease-out |
| 开关滑块 | .18s |
| 心跳线推进 | 每秒一次由 JS 改宽度；心跳完成加 `.beat` 闪 .9s（`--ok-dot` → `--surface-3`） |
| 心跳环 | 每秒更新 `stroke-dashoffset`（周长 138.2） |
| 网页加载条 `.wload i.go` | 1.1s ease-out |
| 减少动态 | `@media (prefers-reduced-motion:reduce)` 下全部动画关闭 |

---

## 5. 页面骨架

```html
<div class="phone">
  <div class="sb">状态栏 36：时间 / 信号 WiFi 电量</div>
  <div class="page">            <!-- 绝对定位：top 36 → 底部，flex 纵向 -->
    <div class="tb">左按钮 .ib / .tb-title / 右按钮 .ib</div>
    <div class="scroll">内容（flex:1，可滚动）</div>
    <div class="bottom">可选：固定底部主操作</div>
  </div>
</div>
```

规则：

- 每个页面左上角都有返回 `.ib[data-act=back]`（网页服务页是 `web-back`，详情页是 `back`）。
- 一屏只放一个主操作，位于 `.bottom` 的 `.btn.primary`；新页面沿用「顶部栏 + 滚动区分组 + 底部主按钮」三段式。
- 内容按「区块标题 `.sec` + 分组 `.group`」组织，一个 group 只放同类行；不使用卡片嵌套卡片。
- 列表类页面不加装饰性头部；页面名就是顶部栏标题。
- 特殊页（`connecting`、网页断线 `.werr`）用 `flex:1` 居中布局，不带底部按钮。
- 原型外层还有一层桌面外壳（`.top` 顶栏 + `.stage` 舞台 + 右侧 `.panel` 说明 + `.board` 总览），新增页面要同步登记到外层面板（见 §8 新增页面清单）。

---

## 6. 组件规范

### 6.1 顶部栏 `.tb` 与图标按钮 `.ib`

```html
<div class="tb">
  <button class="ib" data-act="back" aria-label="返回">←</button>
  <div class="tb-title">隧道</div>
  <button class="ib" data-act="add-host" aria-label="添加主机">＋</button>
</div>
```

- 高 52，`padding:0 6px`；标题 20/600 占据中间，单行省略。
- `.ib` 44×44、圆角 12、图标 22，`:active` 用 `--surface-2`；`.ib.sm` 36×36 只用于输入行内（密码眼睛）。
- 右侧最多 2 个按钮；更多低频操作收进 `more` → 底部面板（`.sheet`），不要塞进顶部栏。

### 6.2 隧道卡片 `.card`（签名组件）

```html
<div class="card" role="button" tabindex="0" data-act="open-tunnel" data-id="t1">
  <div class="t1">
    <span class="st"><i class="dot"></i>已连接</span><span class="ms">12 ms</span>
    <span class="grow"></span><span class="tag web">网页</span>
  </div>
  <div class="ports">
    <span class="pp"><em>远程</em><b>:8080</b></span>
    <span class="to">→</span>
    <span class="pp"><em>本地</em><b>:8080</b></span>
  </div>
  <div class="t3"><span class="who">prod-server · 局域网可访问</span><span class="hbn">心跳 <span data-hbs="t1">6s</span></span></div>
  <div class="hb"><i data-hb="t1" style="width:40%"></i></div>
</div>
```

- 四行固定：状态行 / 端口对 / 所属与倒计时 / 心跳线，不可调换顺序。
- 端口 19/600 等宽；「远程 / 本地」12px `--text-3`；心跳线 2px，轨道 `--surface-3`，进度 `--text-3`。
- 变体：
  - `up`：`.st` 绿 + 延迟 ms + `.tag`（网页 / TCP / 探测中）。
  - `down`：`.card.down`，`.st.warn`「重连中 · 第 N 次」，`.ms` 显示「Ns 后重试」，tag 用 `.tag.warn`「已断开」，心跳线进度换 `--warn-dot`。
  - `off`：`.st.off`「已停止」，无延迟，心跳线 0%。
- 整卡可点，用 `div[role=button][tabindex=0]`，不嵌套 button。

### 6.3 状态 `.st` 与标签 `.tag`

- `.st`：13/500 文字 + 7px 圆点；变体 `.st.warn`、`.st.off`。圆点颜色跟随 `--ok-dot / --warn-dot / --text-3`。
- `.tag`：高 22 胶囊、12/500；默认中性（`--surface-2` 底 `--text-2` 字）；`.tag.web`（`--accent-soft` 底 `--accent` 字 + 地球图标）；`.tag.warn`（`--warn-soft` 底 `--warn` 字）。
- 同一行里，状态表达「连接怎么样」，tag 表达「服务是什么」，不要互相重复。

### 6.4 分组 `.group`、区块标题 `.sec`、提示 `.hint`

- `.group`：`--surface` 底 + 1px `--line` + 圆角 16 + `overflow:hidden`，行间 1px `--line`，下外边距 16。
- `.wide` 修饰分组：左侧 label 宽 104（默认 76），用于「远程主机端口」这类长标签。
- `.sec`：13/500 `--text-2`，margin `20px 4px 8px`。
- `.hint`：12.5px `--text-3`，行高 1.55，说明放在分组下方（margin 负值贴紧）。

### 6.5 表单行 `.frow`

| 形态 | 结构 | 说明 |
|------|------|------|
| 输入 | `<label>` + `<input data-field=…>` | label 宽 76 / wide 104，输入高 36、15px，透明底 |
| 链接 | `.ic` + `.tx` + `.chev`，按钮 `data-act` | 用于进入子页、打开面板、打开资源 |
| 开关 | `.lb` + `.tx`（`.val` + `.sub`）+ `.switch` | `.lb` 宽度同上，`.tx` 里第一行是当前值 |
| 竖排 | `.frow.col` | 用于 textarea（如粘贴私钥） |

- 行高最小 52，`padding:8px 16px`，行间 1px `--line`。
- 危险操作用 `.frow.danger`（图标与文字转 `--danger`）。
- 错误提示 `.err`：12.5px `--danger`，放在按钮上方、`margin:-6px 0 14px`。

### 6.6 分段控件 `.seg2` 与开关 `.switch`

- 页面内分段：`.seg2`（`--surface-2` 底、圆角 12、内边距 3）+ 按钮高 36 + 选中 `.on`（`--seg-on` 底、`--text`、`font-weight:500`、1px `--line` 描边）。用于「密码 / 密钥」「2048 / 3072 / 4096」。
- 外层原型顶栏用 `.seg`（高 28），只出现在桌面外壳，不进手机页面。
- 开关：44×24 胶囊，`role=switch` + `aria-checked`；关态 `--surface-3`，开态 `--accent-solid`，滑块 20px 白色。

### 6.7 按钮 `.btn`

- `.btn`：高 46、胶囊 23、16/500、`--surface-2` 底；`:active` 降透明度 .86。
- `.btn.primary`：`--accent-solid` 底白字，一屏唯一；`.btn.danger`：`--danger-soft` 底 + `--danger` 字，不做实心红。
- `.row2`：两按钮并排，gap 10，等宽。
- 主按钮放 `.bottom` 或 `.sheet` 底部；破坏性操作优先放更多面板 / 详情页底部，不在主流程里并排出现。

### 6.8 底部面板 `.sheet`

```html
<div class="scrim" data-act="close-sheet"></div>
<div class="sheet" role="dialog" aria-modal="true">
  <div class="handle"></div>
  <h3>选择密钥</h3>
  <div class="sh-sub">用私钥登录远程主机</div>
  <div class="group">…选择行…</div>
  <button class="btn primary">…</button>
</div>
```

- 结构：遮罩 + 面板（手柄 36×4 / 标题 18/600 / 副标题 12.5 / 分组 / 主按钮或 `.row2`）。
- 现有用途：选择密钥、创建 RSA 密钥对、导入私钥、选择上传文件、隧道操作、网页更多、删除确认。
- 关闭：点遮罩、点取消、按 Esc；面板内不放大段说明，说明放 `.sh-sub`。

### 6.9 选择行 `.pick` 与键值行 `.kv`

- `.pick`：radio 20px（`--line-2` 圈，选中实心 `--accent-solid` 10px 圆点）+ 主标题 15/500 + 副标题 12 `--text-3`；行高 ≈ 60；行间 1px `--line`。
- 设置页的选择行末尾可带 44×28 主题色块 `.sw`（纯色左右拼合，不用渐变），选中时描边 `--accent-solid`。
- `.kv`：最小高 46，label 宽 64 14px `--text-2`，值 14px 可 `break-all`（用于地址、指纹、SSH 串）。

### 6.10 toast、空状态、连接进度、错误页

- toast：底部居中 `bottom:62px`，胶囊 22，`--toast-bg / --toast-fg`，**必须 `pointer-events:none`**，3 秒自动消失，同时只显示一条。
- 空状态 `.empty`：图标容器 72 圆角 22（`--surface` + `--line`）、标题 17/600、说明 13.5、唯一 primary 按钮（max-width 200）。
- 连接进度 `.steps`：每行高 44；`done`（绿勾）/ `now`（spin 圈）/ `wait`（灰点）；上方是 64 圆角 20 的图标容器、主机名 20/600、地址 13 等宽。
- 错误页 `.werr`：警告图标 40（`--warn`）+ 标题 17/600 + 说明 13.5 + 单个「立即重试」按钮；用于网页服务断线。

### 6.11 密钥、映射示意、心跳环

- `.keyrow`：36×36 图标容器（`--surface-2`）+ 名称 15/500 + 副标题 12 `--text-3`（`RSA 4096 · 应用内创建`）+ chev。
- `.keybox`：12/1.6 等宽、`break-all`，用于公钥纯文本。
- `.map`：三列（本机 / 隧道线 / 远程主机），端点大字 19/600 等宽，说明小字 12 `--text-3`。
- `.hero`：状态 + 端口对 21/600 + 副标题 13；`.ring` 64px（r=22，周长 138.2）中间放倒计时 17/600。

### 6.12 网页服务原生壳 `.wb` / `.wstage` / `.wbody`

```html
<div class="wb">
  <button class="ib" data-act="web-back">←</button>
  <div class="wb-addr">
    <div class="wb-title">FileBrowser</div>
    <div class="wb-url"><i class="dot"></i><span class="mono">http://127.0.0.1:8080</span></div>
  </div>
  <button class="ib" data-act="web-reload">刷新</button>
  <button class="ib" data-act="sheet" data-v="wmore">更多</button>
</div>
<div class="wload"><i></i></div>
<div class="wstage">
  <div class="wbody"><div class="h5">…H5 内容…</div></div>
  <!-- 新建文件夹弹窗等挂这里，不挂 .wbody 内 -->
</div>
```

- `.wb` 高 52：返回 44 + 标题 15/600 与地址 12 等宽（前带 7px 状态圆点）+ 刷新 + 更多；地址单行省略。
- `.wload` 2px 加载条，重载 / 首次进入时加 `.go`。
- `.wbody` 可滚动，`overflow-y:auto`，隐藏滚动条；`data-theme` 不影响 H5 内部颜色。

---

## 7. 页面清单

| 屏幕 key | 页面 | 顶部栏 | 内容骨架 | 主操作 |
|----------|------|--------|----------|--------|
| `main` | 主页 · 隧道列表 | 菜单 / 隧道 / 添加主机 | `.cap` 计数 + 隧道卡片列表 + `.hint` | 无（卡片即入口） |
| `drawer` | 侧边抽屉 | — | 头部 + 主机列表 + 底部两入口（密钥管理 / 设置） | 添加主机 |
| `addHost` | 添加主机 | 返回 / 添加主机 | 名称地址端口用户名 group + 认证方式 `.seg2` + 密钥或密码 | 连接 |
| `connecting` | 连接中 | 正在连接 | 居中：图标 + 主机 + 三步 `.steps` | 无 |
| `rules` | 映射规则 | 返回 / 主机名 | 连接条 + 已有映射 + 新建映射（远程端口、本地端口、局域网开关）+ `.map` + `.hint` | 保存并开启隧道 |
| `detail` | 隧道详情 | 返回 / 隧道详情 / 更多 | `.hero` + 心跳环卡 + 自动重连开关 + 立即心跳 + 映射 `.kv` + 停止 / 删除 | 无（行内操作） |
| `web` | 网页服务 | 原生壳 `.wb` | 断线 `.werr` 或 `.wstage` 内 H5 | — |
| `keys` | 密钥管理 | 返回 / 密钥管理 / 添加 | 提示 + `.keyrow` 列表 + 导入私钥 | 无 |
| `pubkey` | 公钥 | 返回 / 公钥 | 名称 + 公钥框 + 复制按钮 + 指纹 `.kv` + 导出 / 删除 | 复制公钥 |
| `settings` | 设置 | 返回 / 设置 | 外观 `.sec` + 三行 `.pick`（跟随系统 / 白天 / 黑夜）+ `.hint` | 无（点行即生效） |

右侧「操作流程」的 10 步顺序：`main` → `drawer` → `add` → `conn` → `rules` → `detail` → `web` → `keys` → `pub` → `settings`。新增页面按流程位置插入 `FLOW`。

「全部页面」总览 15 格：`main, drawer, drop, empty, add, pick, conn, rules, detail, web, webfile, webup, keys, pub, settings`（`drop / empty / pick / webfile / webup` 是状态快照，不单独进流程）。

---

## 8. 交互与状态约定

### 8.1 全局状态对象 S

`screen / stack / drawer / sheet / sheetErr / sel{tunnelId, hostId, keyId} / form{} / newKey{} / imp{} / conn / web{} / fs / theme / themeMode / toast / anim / webLoad`。页面函数一律读 `S` 生成 HTML 字符串，不直接操作 DOM（除补丁与焦点恢复）。

### 8.2 导航与命名

- `go(screen, sel)` 压栈进入，`back()` 出栈返回；抽屉与底部面板不压栈，关闭即恢复。
- 交互统一事件委托：`data-act` 指定动作名，`data-id` / `data-v` 传参，动作表 `ACT` 是唯一入口。
- 输入不走重绘：`data-field` 写 `S.form`、`data-nk` 写 `S.newKey`、`data-im` 写 `S.imp`、`data-h5` 写 `S.web`。
- 新增动作就在 `ACT` 加一项，命名用「对象-动词」（`h5-mkdir-go`、`web-exit`、`toggle-lan`）。

### 8.3 渲染策略

- `render()`：整页重绘 `#phone`，重绘前保存 `.scroll` 与 `.wbody` 的 scrollTop、活跃输入的 `data-*` 标识与选区，重绘后恢复；切换目录置 `S.web.top=true` 让列表归零。
- `patch()`：每秒只改心跳线宽度 `[data-hb]`、倒计时 `[data-hbs]`、延迟 `[data-ms]`、心跳环 `[data-ring]`，不重绘。
- 局部重绘：规则页输入只重绘 `#map`；H5 搜索只重绘 `#h5list`。
- `tick()` 每秒推进：心跳计时、断线重连倒计时、连接步骤、toast 消失、上传进度；有结构变化才 `render()`。

### 8.4 生命周期规则

- 隧道状态机：`up`（已连接）↔ `down`（重连中，倒计时结束自动回 `up`）→ `off`（已停止，不参与心跳与重连）。
- 心跳：10 秒一次（`HB = 10`），首次心跳顺带探测服务；网页端口集合 `80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090`，命中则 `web = { title: "FileBrowser", scheme: http 或 https(443/8443) }`。
- 自动重连：间隔 4 秒（`.backoff`），每断一次 `retries + 1`；详情页可关「断开后自动重连」。
- 新增隧道的 `probe = "pending"`，卡片 tag 显示「探测中」，首次心跳后变「网页」或「TCP」。
- 上传：H5 触发 → 原生 `sheet=upload` → 选中文件 → 每秒 +20%，文件行内显示「正在上传 N%」→ 100% 置「刚刚」并发 toast「上传完成」。
- 网页历史：进目录、开预览压栈；返回先出栈，栈空回隧道列表（`.wbody` 滚动位置不跨页保持）。
- 关闭规则：Esc 先关 sheet 再关 drawer；scrim 点击关闭。

### 8.5 新增一个页面（7 步清单）

1. 在 `src/tunnel/12-screens-b.js`（或新建分片）写 `screenXxx()`，用 `tb() / ib() / group / frow` 现有片段拼 HTML。
2. `SCREENS` 注册：`{ …, xxx: screenXxx }`。
3. 右侧面板登记：`FLOW` 加流程项、`CELLS` 加总览格、`NOTES.xxx` 写交互说明、`flowId()` 加映射。
4. 需要总览快照就在 `10-core.js` 的 `preset(id)` 加分支（固定一份状态）。
5. 交互在 `ACT` 加动作；表单输入加 `data-*` 并在 input 监听里写状态。
6. 需要新图标就加 `IC` 项（24 viewBox，stroke 1.7，圆头圆角，`fill:none`）。
7. 跑 `python3 src/build_tunnel.py && node src/shot_tunnel.js`，确认 `errors` 为空、`audit` 为空、`steps` 全 ok，并查看双主题截图。

---

## 9. 主题系统（白天 / 黑夜 / 跟随系统）

- 三态 `themeMode`：`system`（默认，跟随系统）/ `light`（白天）/ `dark`（黑夜）；生效值存在 `S.theme`，写到 `<html data-theme="light|dark">`，所有颜色走 §2 变量。
- 跟随系统：`matchMedia("(prefers-color-scheme: dark)")` 初始化并监听 `change`，系统切换时自动重渲染；手动选定 `light` 或 `dark` 后不再跟随，直到重新选择 `system`。
- 三个入口读写同一状态：外层原型顶栏 `.seg#themeseg`（跟随系统 / 白天 / 黑夜）、抽屉底部「设置」行右值（外观 · 跟随系统）、设置页三选一 `.pick`。
- 设置页 `settings`：`.sec`「外观」+ `.group` 三行 `.pick`（副标题：当前：白天 / 黑夜、浅色主题、深色主题），行尾 44×28 色块 `.sw`（`sys` 左白右黑、`day` 左白右浅灰、`night` 左深右更深，全部纯色拼合，禁止渐变），选中行色块描边 `--accent-solid`；下方 `.hint` 说明跟随规则。
- H5 内嵌区域不随主题反色（真实 WebView 里网页自带样式）；原型自身外壳、右侧面板、总览随 `data-theme` 切换。
- 验证方式：Playwright `await page.emulateMedia({ colorScheme: "dark" })` 后读 `document.documentElement.dataset.theme` 应为 `dark`；手动选黑夜后再模拟浅色系统，仍应为 `dark`。

---

## 10. H5 内嵌服务规范（示例：FileBrowser）

定位：**原生薄壳 + 网页内容**——网页服务不是原生重画，而是 Web 组件里真实运行的 H5；原型用 `S.fs` 示例文件系统模拟。

| 能力 | 归属 | 表现 |
|------|------|------|
| 返回 / 网页历史 | 原生 | 左上返回先回退网页历史（进目录、开预览压栈），栈空回隧道列表 |
| 刷新 / 更多 | 原生 | 更多：返回隧道列表、在系统浏览器打开、复制链接、查看隧道详情 |
| 上传 | 原生接管 | H5 点「上传」→ 底部「选择要上传的文件」面板（模拟系统选择器）→ 选中后行内进度 |
| 下载 | 原生接管 | toast「已开始下载 xxx」 |
| 目录导航、列表、预览、搜索、新建文件夹 | H5 | H5 自己的面包屑、搜索条、弹窗 |
| 隧道状态 | 原生 | 地址前圆点（`--ok-dot` / `--warn-dot`）；断线整块替换 `.werr`，恢复后自动加载 |

H5 色板（固定在 `.h5` 作用域，不随主题）：`--h-line:#ECEEF1; --h-bar:#F7F8FA; --h-t1:#1B1F24; --h-t2:#5F6975; --h-ac:#5F4DC0; --h-ac-soft:#EEEBFA`，页面底 `#fff`。

- 结构：`.h5-top`（46 高，logo 24 圆角 7 + 名称 + 搜索 + 头像 26）→ `.h5-bar`（44 高，面包屑 + 上传 `.h5-btn` 34 高 + 新建文件夹 `.h5-ib` 40）→ `.h5-search`（可选，输入 34 高）→ `#h5list` → `.h5-foot` 合计。
- 文件行 `.h5-row`：36 图标容器 + 名称 14.5/500 + 元信息 12（大小 · 时间 / 项数 · 时间）；目录带 chev；上传中加 `.h5-prog` 2px 进度条与「正在上传 N%」。
- 图标容器色：目录 `#FDF3DC/#8A5F00`、图片 `#E6F4EC/#0E7A45`、PDF `#FCE9E9/#B53636`、压缩包 `#ECEAF9/#5B49B8`、默认 `#EEF1F5/#56606B`。
- 预览 `.h5-preview`：文本用 `.h5-code`（12.5 等宽，行高 1.7，`pre-wrap`）；图片 320×180 示意；其他用 `.h5-filecard` + 下载按钮。
- 弹窗 `.h5-modal`：绝对定位铺满，**必须挂在 `.wstage`（position:relative）下**，不能放进可滚动的 `.wbody`，否则会随列表滚动跑掉。
- 空目录显示「此文件夹为空」+ 上传按钮；搜索无结果显示「没有匹配的文件」。

---

## 11. 鸿蒙（ArkUI）实现对应

| 原型 | ArkUI / 鸿蒙能力 |
|------|------------------|
| 页面栈与顶部栏 | `Navigation` + `NavPathStack` + `NavDestination`（title 自定义） |
| 侧边抽屉 | `SideSheet`（或 `bindSheet` 侧边） |
| 底部面板 | `bindSheet` |
| 分段控件 | `SegmentButton` |
| 开关 | `Toggle({ type: ToggleType.Switch })` |
| 更多 / 选择菜单 | `bindMenu` / `bindSheet` |
| 轻提示 | `promptAction.showToast` |
| 内嵌网页 | `Web` 组件 + `WebviewController`（加载 `http://127.0.0.1:端口`，注入 / 拦截上传下载） |
| 系统文件选择 | `DocumentViewPicker` / `PhotoViewPicker` |
| 主题 | `ConfigurationConstant.ColorMode` + `AppStorage` 监听；颜色用资源限定词 `color.json` / `dark/color.json`（同名两套） |
| 心跳与重连 | `setInterval` / `Timer`；`AppStorage` 存隧道状态 |
| 确认弹窗 | `AlertDialog` / `bindSheet` |

---

## 12. 验收清单（新页面交付前逐条过）

- [ ] 对比度：普通文字 ≥ 4.5:1，≥18.66px 粗体或 ≥24px 大字号 ≥ 3:1（浅色、深色两套都跑审计）。
- [ ] 触控热区 ≥ 44×44（原型最小 44；H5 内容下限 40）。
- [ ] 无文字截断：标题 / 主机名 / 地址 / URL 的 `scrollWidth ≤ clientWidth + 1`。
- [ ] 零 `pageerror`、零 `console.error`。
- [ ] 数值自洽：示例为 3 条隧道 / 2 个网页服务；端口对、延迟、探测结果与卡片 tag 一致；总览与流程中的数量口径一致。
- [ ] 新页面在「全部页面」总览与「操作流程」里有位置，`NOTES` 有交互说明。
- [ ] 双主题截图 + 关键交互真实点击全部通过（`node src/shot_tunnel.js` 输出 `errors: []`、`audit: {}`、`steps` 全 ok）。
- [ ] `prefers-reduced-motion` 下动画关闭。
- [ ] 模块用 `.mono` 等宽；主操作只有一个 primary。

---

## 13. 禁忌与踩坑

1. `<button>` 里不能再放 `<button>`：HTML 解析器会提前闭合外层。整块可点用 `div[role="button"][tabindex="0"]`（如隧道卡片、总览单元）。
2. 状态类名不要与容器类名同名：曾出现 `.board` 撞名导致整个舞台 `display:none`。
3. toast 必须 `pointer-events:none`，否则挡住底部按钮点不到。
4. 绝对定位弹窗不要放进滚动容器（H5 弹窗挂 `.wstage`，不挂 `.wbody`）。
5. 整页重绘前先记住输入焦点（`data-h5 / data-field / data-nk / data-im` 标识 + `selectionStart`）与滚动位置（`.scroll` / `.wbody`），重绘后恢复；换目录置 `S.web.top = true` 让列表归零。
6. 输入过程中不要整页重绘：搜索只重绘 `#h5list`，映射只重绘 `#map`。
7. 不用阴影 / 渐变做层次；不给状态色加第二种强调色；品牌蓝实心按钮上不放小字说明。
8. 小屏（≤420px）：外层顶栏允许 `flex-wrap` 换成两行；手机内页面固定 360 宽，不做响应式缩放。
9. 写含 `${}` 与反引号的渲染代码时，注意模板字符串拼接与转义；原型分片由 `build_tunnel.py` 直接拼接，分片文件里避免出现单引号与反斜杠，防止转义丢失。
10. 改完必须重新 `build_tunnel.py` 生成 `output/SSH隧道-交互原型.html` 再验证，不要只改源码。

---

## 14. 文件结构与构建

| 路径 | 内容 |
|------|------|
| `src/tunnel/shell.html` | 页面外壳：`#brand-logo`、`#viewseg`、`#themeseg`、`#phone`、`#panel`、`#board` |
| `src/tunnel/01-base.css` | 颜色 token（浅 / 深）+ 字体 + 桌面外壳（`.top / .seg / .stage`） |
| `src/tunnel/02-phone.css` | 设备框、状态栏、顶部栏、通用组件（分组、表单行、按钮、开关、分段、tag、toast、空状态） |
| `src/tunnel/03-screens.css` | 各页面专有样式（卡片、抽屉、面板、映射、H5、密钥、总览） |
| `src/tunnel/10-core.js` | 常量（`HB / LOCAL_IP / WEB_PORTS / RING`）、图标 `IC`、工具函数、示例数据 `fsData()`、`baseState()`、`preset()` |
| `src/tunnel/11-screens-a.js` | 主页、侧边抽屉、添加主机、连接中、映射规则 |
| `src/tunnel/12-screens-b.js` | 隧道详情、网页服务壳与 H5（`h5HTML`）、密钥、公钥、设置、底部面板、`SCREENS`、`phoneHTML` |
| `src/tunnel/13-panel.js` | 右侧说明面板（`FLOW / NOTES / SHEET_NOTES / CELLS`）、导航、主题、渲染、`ACT`、启动 |
| `src/build_tunnel.py` | 按文件名排序拼接 CSS / JS 到 `shell.html`，输出 `output/SSH隧道-交互原型.html` |
| `src/shot_tunnel.js` | Playwright 验证：15 状态 × 双主题截图、对比度审计、溢出检查、16 步真实交互 |
| `shots/` | 验证截图（`light-*.png`、`dark-*.png`、`board-*.png`、`sheet-*.png`、`narrow.png`） |
| `output/SSH隧道-交互原型.html` | 交付物（单文件、无依赖、可点击） |

```bash
cd /workspace
python3 src/build_tunnel.py      # 拼装单文件
node src/shot_tunnel.js          # 截图 + 审计 + 交互回归
```

环境注意：本机 Playwright 用自带 Chromium（不要传 `executablePath`），模块路径 `/usr/local/lib/node_modules/playwright`；截图轮通过冻结 `setInterval` 获得确定状态。
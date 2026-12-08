<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager 应用图标" />

# Antigravity Manager

**面向 macOS 26 的原生多账号配额驾驶舱、四宿主无感热切与零代理遥测中心**

<p>
  <a href="./README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="最新版本" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2026.0%2B%20%7C%20Apple%20Silicon-1C1C1E?style=flat-square" alt="支持平台" />
  <img src="https://img.shields.io/badge/Swift-6.2%20Strict%20Concurrency-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/Third--Party%20Deps-0-34C759?style=flat-square" alt="零第三方依赖" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT 协议" />
</p>

<p>
  <a href="#核心亮点">核心亮点</a> &nbsp;·&nbsp;
  <a href="#支持宿主">支持宿主</a> &nbsp;·&nbsp;
  <a href="#快捷键一览">快捷键</a> &nbsp;·&nbsp;
  <a href="#安装下载">安装下载</a> &nbsp;·&nbsp;
  <a href="#从源码构建">从源码构建</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">更新日志</a>
</p>

</div>

---

Antigravity Manager 是一款基于 **100% 原生 SwiftUI、AppKit 与 Swift 6 严格并发** 打造的 **macOS 26+** 桌面应用，**零第三方依赖**——融合 Gemini / Claude 5h & 7d 双池实时配额监控、本地四宿主无感热切、全局一键账号隐私打码（`⇧⌘P`）、ClaudeBar 风格悬浮菜单栏控制中心，以及带 2x Retina 海报导出的本地零代理动画遥测工作台。

> [!NOTE]
> **项目渊源**：本应用参考开源项目 **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** 的核心协议解析与双池配额模型，采用纯原生 Swift 6（`complete` 严格并发）与 macOS 26 Apple HIG 架构完整重构，所有本地数据与凭据独立存放于 `~/.antigravity_manager_swift/`（`0700 / 0600` 原子落盘）。

---

## 支持宿主

| 宿主 | 目标应用 / 运行时 | 凭据注入方式 | 热切与隔离特性 |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity 桌面端 | `state.vscdb`（原子 SQLite + Protobuf） | 跨过 2.x 冷却窗口热重载 `language_server`（异常自动回退干净重启）· 设备指纹隔离 |
| **IDE** | Antigravity IDE | `state.vscdb`（原子 SQLite + Protobuf） | 热切保留当前 IDE 工作区会话 · 独立设备指纹隔离 |
| **ACP** | VS Code / Cursor ACP 插件 | 本地认证配置同步 | 无需重启编辑器即时生效 |
| **CLI** | `agy` 命令行工具 | macOS Keychain（`security -i` stdin 管道） | 凭据不落命令行历史，即时完成 CLI 会话切换 |

---

## 核心亮点

### 1. 总览驾驶舱、动态仪表与 Smart Pick 智能调度
- **顶部实时状态胶囊与分绑识别**：居中 Liquid Glass 工具栏胶囊实时展示宿主运行态、主力账号与 Gemini/Claude 余量，自动感知四宿主分绑状态并支持下拉按单宿主快捷调度。
- **动态发丝线 KPI 指标带**：四列等宽核心指标内置动态配额圆环（可用账号、Gemini 均值、Claude 均值）与 24 小时迷你平滑波形图（今日 Token），数据变化自动数字滚动过渡。
- **双轨读数、6 种智能切号策略与 5h 低配额预警守护**：同步呈现 5h / 7d 双窗口进度条、小数级低余量读数（`0.1%` / `满额`）与重置倒计时，支持 **剩余配额最高**、**临近重置优先**、**订阅等级优先**、**均衡轮换 (LRU)**、**自定义优先级**、**随机均衡** 六种策略，结合 `综合均衡 / Claude 优先 / Gemini 优先` 偏好推荐最佳候选；高频自适应活跃账号监测（**20–45 秒**）持续追踪当前绑定账号的 **Gemini 5h** 与 **Claude 5h** 额度，到达自定义阈值（默认 `2%`，可设 `1%–50%`）时从 MacBook 物理刘海平滑弹出**灵动岛预警 HUD**（或在无刘海屏 / 关闭开关时自动弹出菜单栏），支持一键热切与倒计时自动切号（`5–30 秒` 内随时可取消）。

### 2. 账号工作台（Master-Detail）与全局隐私打码（`⇧⌘P`）
- **高密度列表 / 网格 + 原位右侧检查器**：支持表格与卡片网格无缝切换；单击行原位展开 `AccountInspectorView`（窄窗 `960×640` 下自动折叠侧栏），就地查看分模型配额、编辑优先级 `P1–P100` 与标签、生成/回滚硬件指纹或运行数据面封禁探针。
- **行内四宿主图标直切**：每行右侧嵌入 `App / IDE / ACP / CLI` 真实 macOS 应用图标，单击（或按 `⌥1–⌥4` / `⌥0`）即可对单一宿主完成无感热切与触觉反馈，自动拦截受限账号与未安装宿主。
- **全应用联动隐私打码（`⇧⌘P`）**：支持主窗口工具栏、账号页操作栏、菜单栏浮窗、右键菜单、设置页与快捷键 `⇧⌘P` 一键开启/关闭，同步隐藏邮箱、昵称、头像首字母、设备指纹 ID 与 Toast 提示；检查器支持对单账号临时明文查看，录屏与演示更安心。

### 3. MacBook 刘海灵动岛 HUD 与 ClaudeBar 风格菜单栏
- **原生 macOS 刘海灵动岛预警**：自动读取 `NSScreen.safeAreaInsets` 与 `auxiliaryTopLeft/RightArea` 贴合 MacBook 物理刘海尺寸与位置（非刘海屏自动降级为顶部居中灵动胶囊），采用无焦点抢占顶层浮窗与单次点击响应，全屏 IDE 下也能平滑展开提示、倒计时条、一键切号/取消与完成反馈胶囊。
- **Retina 纯单色复合状态栏图标**：实时渲染模板品牌标识 + Gemini / Claude 上下双微轨仪 + `12pt` 等宽瓶颈余量（取 `min(Gemini, Claude)`，低于 `20%` 直接标明 `G 0.1%` / `C 1.5%`），随 macOS 深浅色壁纸原生自适应。
- **无尖角悬浮毛玻璃面板（左键）**：`400pt` 宽自适应深浅色 `MenuBarPanel`，集成宿主与遥测统一单行胶囊导航（`⌘0–⌘5`）、全局同步隐私打码的活跃账号横幅与一键热切按钮、同步联动的 **5h 低配额询问卡**（关闭刘海提示时自动弹出兜底）、2×2 Bento 配额卡、单滚快切账号列表及带波浪入场动效的 24h 金色遥测图。
- **原生分层右键菜单（右键）**：提供 `sectionHeader` 分组标题、两行配额 `subtitle` 摘要、隐私打码勾选开关与「按宿主切换」四宿主二级子菜单。

### 4. 本地零代理动画遥测与 2x Retina 海报
- **只读本地日志分析**：不启动本地 HTTP 代理、不劫持任何系统流量，只读扫描本地既有会话日志，覆盖 **今日 / 7 天 / 30 天 / 全部** 四个维度。
- **多维交互式动画图表**：
  - **24 小时三模切换图**：支持 **柱状图**（级联波浪弹簧升起 + 峰值脉冲点 + 浮动数值气泡）、**平滑趋势曲线**（三次贝塞尔路径绘制动画 + 连续悬停追踪标尺）与 **缓存堆叠图**（缓存复用 vs 新增 Token 双色对比）。
  - **Token 结构环形图与速率波动曲线**：交互式环形图支持悬停放大分段（缓存复用 / 新增输入 / 模型输出 / 思考推理）并动态更新中心读数；右侧同步绘制近期会话 **生成速率（tok/s）与缓存命中（%）** 趋势曲线及均值参考虚线。
- **4 套主题 2x Retina 海报导出**：内置 `浅色精密`、`深邃黑曜`、`石墨灰岩`、`午夜石板` 四套排版，一键复制并导出 `1280×720@2x`（`2560×1440`）高清 PNG。

### 5. Google OAuth 2.0、焕新设置、Doctor 诊断与 Tamio 风格关于页
- **多方式授权与便携备份**：基于 `Network.framework` 实现一次性本地端口自动回调登录，同时支持手动授权码、Refresh Token 导入（兼容个人版与企业 GCP / Vertex 配置）及兼容原版格式的 JSON 备份导入/导出。
- **统一视觉设置与系统诊断（Doctor）**：采用 Apple 风格 `30pt` 彩色圆角方徽章（`AppleFeatureBadge`）分组卡片，内置账号打码实时预览胶囊、内联主题切换、后台轮询与默认智能切号配置、**5h 低配额阈值（`1%–50%`）与倒计时自动切号（含一键弹窗预览）**、四宿主（含 `agy` CLI）路径覆盖，以及带顶部健康汇总卡与一键复制报告的 Doctor 探针。
- **交互式关于页面**：参考 Tamio 关于页打造居中径向光晕交互图标、可点击复制版本号胶囊、更新日志弹窗、本地四宿主运行矩阵、可展开详情的 6 项核心能力、隐私承诺、MIT 许可与互动底栏。

---

## 快捷键一览

| 作用域 | 快捷键 | 功能 |
| :--- | :---: | :--- |
| **全局** | `⌘1` / `⌘2` / `⌘3` / `⌘4` | 切换 概览 / 账号 / 遥测 / 设置与诊断 |
| **全局** | `⇧⌘S` | 一键智能热切全部宿主 |
| **全局** | `⇧⌘P` | 开关全局账号隐私打码 |
| **全局** | `⌘R` / `⌘N` / `⌘,` | 刷新全部配额 / 添加 Google 账号 / 打开独立设置窗口 |
| **账号工作台** | `↑` / `↓` / `Space` / `↩` / `Esc` | 移动焦点行 / 开关检查器 / 收起检查器或清空筛选 |
| **账号工作台** | `⌥1–⌥4` / `⌥0` / `⌥R` | 将焦点账号直切至 `App` / `IDE` / `ACP` / `CLI` / 全部宿主 / 刷新配额 |
| **菜单栏面板** | `⌘0–⌘5` | 切换面板视图（全部 / App / IDE / ACP / CLI / 遥测） |

---

## 安装下载

预编译的 Apple Silicon 安装镜像发布在 **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)**：

| 平台 | 安装包 | 安装说明 |
| :--- | :--- | :--- |
| **macOS 26.0+（`arm64`）** | `AntigravityManager-<tag>-arm64.dmg` | 打开 DMG 后将 `AntigravityManager.app` 拖入 `/Applications` 即可。 |

> [!TIP]
> 发布的安装包为 ad-hoc 签名。首次打开如遇到系统安全提示，请右键 `AntigravityManager.app` → **打开**，或在终端执行：
> ```sh
> xattr -dr com.apple.quarantine /Applications/AntigravityManager.app
> ```

---

## 从源码构建

环境要求：**macOS 26.0+**、**Xcode 26+**（`Swift 6.2`），可选 **XcodeGen**（`brew install xcodegen`）。

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# 1. 运行 Swift 6 核心单元测试
swift test --package-path Packages/AntigravityCore

# 2. 生成工程、编译 Debug 并启动应用
./scripts/run.sh

# 3. 编译 Release、校验代码签名并打包 Retina DMG（输出至 dist/）
./scripts/package-dmg.sh
```

修改 `project.yml` 或新增源码文件后，运行 `xcodegen generate` 同步更新 `AntigravityManager.xcodeproj`。

<details>
<summary><strong>目录结构与本地隐私存储说明</strong></summary>

| 路径 | 说明 |
| :--- | :--- |
| `project.yml` | XcodeGen 工程声明（单一原生 macOS 26 Target，`SWIFT_STRICT_CONCURRENCY: complete`） |
| `Packages/AntigravityCore` | 三层 SwiftPM 核心库（`AntigravityDomain`、`AntigravityInfra`、`AntigravityCore`），零第三方依赖 |
| `App/Application` | `AntigravityManagerApp`、`MacAppDelegate`、`@Observable AppStore`、`MainWindowView` |
| `App/DesignSystem` | macOS 26 原生语义 Token、`AppleFeatureBadge`、动态配额圆环与波形组件、真实宿主图标缓存 |
| `App/Features/Dashboard` | 发丝线动态 KPI、主力账号双轨焦点、Smart Pick 调度面板与四宿主实况槽位 |
| `App/Features/Accounts` | Master-Detail 列表/网格、行内四宿主直切条、右侧原位检查器与 OAuth 接入面板 |
| `App/Features/Telemetry` | 24h 三模动画图、Token 环形图、速率趋势曲线、四维明细与 2x Retina 海报导出器 |
| `App/Features/Settings` | 统一分组设置页、Doctor 健康汇总与诊断探针、Tamio 风格交互式关于页 |
| `App/Features/MenuBar` | 复合模板 `NSStatusItem`、无尖角悬浮面板 `MenuBarPanel`、Bento 配额卡与原生右键菜单 |
| `App/Features/Notch` | 物理刘海几何检测、凹耳 `NotchIslandShape` 与无焦点抢占灵动岛预警 HUD |
| `scripts/` | `run.sh`（Debug 编译启动）与 `package-dmg.sh`（Release 编译、签名校验与 Retina DMG 打包） |

所有本地账号凭据、配置与指纹快照均独立保存在 `~/.antigravity_manager_swift/`（目录权限 `0700`，文件 `0600` 原子替换写入），与原版 `~/.antigravity_tools/` 互不干扰。

</details>

---

## 致谢与灵感参考

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — 核心协议解析、双池配额结构与备份格式兼容参考
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG 设置徽章、关于页交互结构与 README 排版风格参考
- **ClaudeBar** — 菜单栏悬浮控制中心与 Bento 卡片美学参考

## 开源协议

基于 **MIT License** 开源发布。

# Antigravity Manager

> 纯原生 **macOS 26 (SwiftUI + Swift 6)** 多账号配额监控、四宿主无感热切与本地零代理遥测工作台。

[![Platform](https://img.shields.io/badge/macOS-26.0%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.2%20Strict%20Concurrency-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![Dependencies](https://img.shields.io/badge/Third--Party%20Deps-0-22C55E)](#架构设计)
[![Version](https://img.shields.io/badge/Version-2.2.0-2563EB)](./CHANGELOG.md)

参考开源项目 [`lbjlaq/Antigravity-Manager`](https://github.com/lbjlaq/Antigravity-Manager) 的核心协议与思路，使用 **100% 原生 SwiftUI、AppKit 与 Swift 6 严格并发** 完整重构的 macOS 桌面应用。**零第三方依赖**，直接面向 Apple Silicon / macOS 26 原生构建，遵循 Apple macOS 26 人机界面规范（HIG），提供主窗口工作台与常驻菜单栏控制中心。

---

## 核心特性

- **原生 Apple macOS 26 界面**：基于 `NavigationSplitView`、系统语义色与原生控件（`.borderedProminent` / `.bordered` / 分段 `Picker` / Liquid Glass 工具栏与轻提示），原生适配浅色、深色、高对比度与自定义系统强调色，滚动区零实时模糊叠加。
- **总览控制台（Overview）**：顶部工具栏居中实时状态胶囊（自动识别多宿主分绑并支持按宿主快捷调度）与一键账号隐私打码按钮、无边框四列等宽 KPI 指标带（内置动态配额圆环与 24h 迷你波形图）、当前主力账号 Gemini / Claude 5h & 7d 双轨读数、6 种 `Smart Pick` 调度策略与本地四宿主实况槽位。
- **账号工作台（Master-Detail + 行内宿主直切）**：
  - 支持**高密度列表**与**精简卡片网格**切换，单击行在右侧原位展开 `AccountInspectorView`（查看分模型配额明细、编辑优先级 `P1–P100` 与标签、管理硬件指纹隔离及回滚、运行封禁探针，并支持隐私打码下对单账号临时明文查看），不跳离列表上下文。
  - 每行右侧嵌入 `App` / `IDE` / `ACP` / `CLI` 四枚真实 macOS 应用图标，单击即可对单一宿主完成无感热切并触发触感反馈；受限/封禁账号与未安装宿主自动拦截并提示。
  - 完整键盘效率支持（见下方快捷键表），在 `960×640` 窄窗展开检查器时自动折叠侧栏并在关闭后恢复。
- **全局账号隐私打码（`⇧⌘P`）**：主窗口、侧边栏、账号工作台、检查器设备指纹、Toast 通知与菜单栏浮窗/右键菜单统一联动打码，录屏或截图时一键隐藏邮箱与昵称。
- **原生菜单栏控制中心（Menu Bar）**：
  - 状态栏动态渲染 Retina 纯单色模板图标（品牌标记 + Gemini / Claude 上下双微轨 + `12pt` 等宽百分比），自动随壁纸与暗黑模式自适应。
  - **左键**打开参考 ClaudeBar 重构的无尖角悬浮毛玻璃面板 `MenuBarPanel`（400pt 宽，自适应深浅色、统一宿主与遥测单行胶囊导航 `⌘0–⌘5`、全局同步的活跃账号隐私打码与一键热切、2×2 Bento 配额卡、单滚快切列表与带波浪入场动效的 24h 金色遥测图）；**右键**展开原生 `NSMenu`（含 `sectionHeader`、两行 `subtitle` 配额摘要、隐私打码开关及「按宿主切换」四宿主二级子菜单）。
- **四宿主零代理无感热切**：原生实现 Protobuf Wire 编解码、SQLite (`state.vscdb`) 事务写入与 macOS Keychain（`security -i` stdin 管道）同步；`HostSwitchService` actor 优先重启 `language_server` 子进程实现不重启 IDE 热切，并保留完整重启选项。
- **Google OAuth 2.0 多方式接入**：支持 `NWListener` 本地临时端口自动回调登录、手动粘贴回调 URL/授权码、直接导入 Refresh Token，兼容标准个人版与企业 GCP / Vertex 客户端配置。
- **本地零代理动画遥测与 Retina 海报导出**：只读解析本地会话日志，提供今日 / 7 天 / 30 天维度、支持**柱状图 / 平滑趋势曲线 / 缓存堆叠**三模切换的 24 小时交互动画图、**Token 结构环形图**、**近期生成速率与缓存波动曲线**、模型/工具/工作区/实时流水四维分析，并内置 4 套主题（浅色精密 / 深邃黑曜 / 石墨灰岩 / 午夜石板）一键导出 `1280×720@2x`（`2560×1440`）Retina PNG 海报。
- **设置、系统诊断与关于**：采用统一 Apple 彩色圆角方徽章分组表单，涵盖外观主题、全局账号隐私打码（含实时预览）、后台轮询与默认智能切号策略、四宿主路径覆盖、便携式 JSON 导入/导出（兼容原版备份）、带顶部健康汇总卡的 Doctor 诊断探针以及参考 Tamio 打造的交互式「关于」页（含更新日志、核心能力详情、隐私承诺、MIT 许可与一键复制环境诊断摘要）。

---

## 快捷键一览

### 全局快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | 切换 概览 / 账号 / 遥测 / 设置与诊断 |
| `⇧⌘S` | 一键智能热切全部宿主 |
| `⇧⌘P` | 开关全局账号隐私打码 |
| `⌘R` | 刷新全部账号配额与宿主状态 |
| `⌘N` | 添加 Google 账号 |
| `⌘,` | 打开独立设置窗口 |

### 账号工作台快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `↑` / `↓` | 移动焦点行（检查器已打开时同步切换检视对象） |
| `Space` / `↩` | 开关 / 展开当前账号的右侧检查器 |
| `⌥1` / `⌥2` / `⌥3` / `⌥4` | 将当前焦点账号分别热切至 `App` / `IDE` / `ACP` / `CLI` |
| `⌥0` | 将当前焦点账号热切至全部宿主 |
| `⌥R` | 刷新当前焦点账号配额 |
| `Esc` | 收起检查器（已收起时重置筛选条件） |

---

## 支持的本地宿主

| 宿主 | 目标应用 / 运行时 | 注入方式 |
| :--- | :--- | :--- |
| **App** | Antigravity 桌面端 | `state.vscdb` (SQLite + Protobuf) + 设备指纹隔离 |
| **IDE** | Antigravity IDE | `state.vscdb` (SQLite + Protobuf) + 设备指纹隔离 |
| **ACP** | VS Code / Cursor ACP 插件 | 本地认证配置同步 |
| **CLI** | `agy` 命令行工具 | macOS Keychain (`security -i` stdin 管道) |

---

## 架构设计

核心算法与系统副作用通过本地 SwiftPM 包严格拆分为三层，全部开启 **Swift 6 Strict Concurrency (`complete`)**，无 `@unchecked Sendable`、无 `NSLock`、无阻塞主线程调用：

```text
AntigravityManager/
├── project.yml                           # XcodeGen 工程声明（单一原生 macOS 26 Target）
├── Packages/AntigravityCore/             # SwiftPM 三层核心库（swift-tools-version: 6.2，零第三方依赖）
│   ├── Sources/AntigravityDomain/        # 纯值模型与确定性算法（Protobuf / SmartPick / 配额聚合 / 遥测解析）
│   ├── Sources/AntigravityInfra/         # actor 存储与遥测缓存 · 异步 Process · SQLite · OAuth / Quota 客户端
│   ├── Sources/AntigravityCore/          # AccountService · QuotaService · HostSwitchService · TelemetryService
│   └── Tests/AntigravityCoreTests/       # 核心协议、异步热切与 OAuth 取消单元测试
├── App/
│   ├── Application/                      # AntigravityManagerApp · MacAppDelegate · AppStore (@Observable) · MainWindowView
│   ├── DesignSystem/                     # Apple macOS 26 语义 Token · 原生表面与双轨进度组件 · 真实宿主图标缓存
│   ├── Features/
│   │   ├── Sidebar/                      # 原生侧边栏与宿主快捷调度 Popover
│   │   ├── Dashboard/                    # 总览发丝线 KPI · 双轨焦点 · Smart Pick · 四宿主槽位
│   │   ├── Accounts/                     # Master-Detail 列表/网格 · 原位检查器 · OAuth 接入 Sheet
│   │   ├── Telemetry/                    # 24h 峰值柱图 · 四维明细 · 2x Retina 海报导出器
│   │   ├── Settings/                     # 通用设置 · 系统诊断 (Doctor) · 关于页
│   │   └── MenuBar/                      # NSStatusItem 复合模板图标 · 无尖角悬浮面板 MenuBarPanel · Bento 配额卡 · 原生右键菜单
│   └── Assets.xcassets/                  # AppIcon · 菜单栏模板图标 · 四宿主与模型池 Retina 图标
└── scripts/
    ├── run.sh                            # 生成工程、编译 Debug 并启动
    └── package-dmg.sh                    # 编译 Release、校验签名、生成 Retina 背景并打包验证 DMG
```

---

## 数据存储与隐私安全

- **完全独立目录**：所有本地数据保存在 `~/.antigravity_manager_swift/`，目录权限 `0700`，凭据与配置文件采用 `0600` 原子替换落盘，与原版 `~/.antigravity_tools/` 互不干扰。
- **零代理与本地遥测**：不启动任何本地 HTTP 代理、不劫持系统网络流量；遥测仅以只读方式解析本机既有会话日志。
- **备份兼容**：内置便携式 JSON 导入/导出，兼容原版 `Antigravity-Manager` 备份格式。

---

## 环境要求与构建

### 环境要求

- **macOS 26.0+**（推荐 Apple Silicon `arm64`）
- **Xcode 26+**（支持 Swift 6.2 与 macOS 26 SDK）
- **XcodeGen**（`brew install xcodegen`，可选；仓库已包含最新生成的 `.xcodeproj`）

### 常用命令

```bash
# 1. 运行 Swift 6 核心单元测试
cd Packages/AntigravityCore && swift test

# 2. 一键生成工程、编译 Debug 并启动应用
./scripts/run.sh

# 3. 编译 Release、校验代码签名并打包 DMG（输出至 dist/）
./scripts/package-dmg.sh
```

> 若从 GitHub Releases 下载 Ad-hoc 签名的 `.dmg`，首次打开时若系统提示无法验证开发者，可在 **系统设置 → 隐私与安全性** 中点击「仍要打开」，或执行 `xattr -cr /Applications/AntigravityManager.app` 后启动。

---

## 致谢

本项目协议解析、双池配额结构与部分思路参考自开源项目 [`lbjlaq/Antigravity-Manager`](https://github.com/lbjlaq/Antigravity-Manager)，在此表示感谢。

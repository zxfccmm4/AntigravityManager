# Antigravity Manager (Native macOS 26 · SwiftUI + Swift 6)

参考 [`lbjlaq/Antigravity-Manager`](https://github.com/lbjlaq/Antigravity-Manager)（`antigravity-manager` 分支）重构的 **纯原生 macOS 26 SwiftUI + Swift 6** 桌面端 Antigravity 账号管理与监控工具。零第三方依赖，单一原生 macOS Target，彻底去除 Mac Catalyst 与插件桥接。

## 特性概览

- **独立数据目录**：默认使用 `~/.antigravity_manager_swift/`（`0700` 目录 + `0600` 原子替换写入），与原版 `~/.antigravity_tools/` 完全隔离，并兼容导入/导出便携式 JSON 备份。
- **macOS 26 Liquid Glass 原生设计**：采用 `NavigationSplitView` 悬浮玻璃侧栏、`.scrollEdgeEffectStyle(.soft)`、`ConcentricRectangle` 同心圆角层级、`GlassEffectContainer` 悬浮快捷操作栏、Liquid Glass Toast HUD 与原生 `.buttonStyle(.glass / .glassProminent)` 控件。
- **仪表盘 (Dashboard)**：全局账号池与 Gemini/Claude 均值滚动数字 KPI、当前活跃账号 5h/7d 双池卡片、6 种 `Smart Pick` 选号策略一键热切，以及四宿主实时状态矩阵（`App · IDE · ACP · CLI`）。
- **多账号池 (Accounts)**：Bento 卡片网格 / 高密度列表双视图、工具栏原生搜索与 Liquid Glass 筛选胶囊、7 种排序、右键菜单、独立详情页（含全模型配额明细与硬件指纹隔离/历史回滚）。
- **Google OAuth 2.0**：actor 隔离的 `NWListener` 本地临时端口自动回调登录、手动粘贴回调 URL/授权码、直接导入 Refresh Token，兼容标准个人版与企业 GCP/Vertex 客户端。
- **零代理四宿主无感热切**：原生 Protobuf Wire + SQLite (`state.vscdb`) + Keychain (`security -i` stdin 管道) 注入；`HostSwitchService` actor 异步编排热切与完整重启回退，无 `Thread.sleep` 与 `waitUntilExit` 阻塞。
- **本地零代理遥测 (Telemetry)**：actor 缓存只读解析本地会话记录，展示 24 小时交互式柱状图（Liquid Glass 悬停检视气泡）、模型排行、工具调用、工作区与实时流水，并通过 SwiftUI `ImageRenderer` 一键导出 4 套主题的 `1280×720` PNG 分享海报。
- **原生菜单栏控制中心**：极薄 `NSStatusItem` + `NSPopover` 壳直接复用主窗口同一套 SwiftUI 视图与 `@Observable` `AppStore`，保留左键控制中心（一键切号 / 今日遥测）与右键极速切号 `NSMenu`。

## 架构分层

```text
AntigravityManager/
├── project.yml                           # XcodeGen 单一原生 macOS 26 Target（Swift 6）
├── Packages/AntigravityCore/             # SwiftPM 三层模块化核心（零第三方依赖）
│   ├── Sources/AntigravityDomain/        # 纯值模型 + 纯确定性算法（Protobuf / SmartPick / 配额合并 / 遥测解析）
│   ├── Sources/AntigravityInfra/         # actor 存储与遥测缓存 · 异步 Process · SQLite · OAuth / Quota 客户端
│   ├── Sources/AntigravityCore/          # AccountService · QuotaService · HostSwitchService · TelemetryService
│   └── Tests/AntigravityCoreTests/       # 核心协议、异步热切与 OAuth 取消单元测试
├── App/
│   ├── Application/                      # AntigravityManagerApp · MacAppDelegate · AppStore (@Observable) · MainWindowView
│   ├── DesignSystem/                     # macOS 26 Liquid Glass 组件与共享 DualWindowQuotaView
│   └── Features/                         # Sidebar · Dashboard · Accounts · Telemetry · Settings · MenuBar
└── scripts/
    ├── run.sh                            # 一键生成工程、编译原生 macOS Debug 并启动
    └── package-dmg.sh                    # 编译 Release、验证签名并打包 DMG
```

## 构建与运行

```bash
# 1. 运行 Swift 6 核心单元测试
cd Packages/AntigravityCore && swift test

# 2. 一键构建并启动原生 macOS 26 应用
./scripts/run.sh

# 3. 打包 Release DMG
./scripts/package-dmg.sh
```

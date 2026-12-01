# Antigravity Manager (Native Swift + UIKit)

参考 [`lbjlaq/Antigravity-Manager`](https://github.com/lbjlaq/Antigravity-Manager)（`antigravity-manager` 分支）构建的 **纯原生 Swift + UIKit (Mac Catalyst)** 桌面端 Antigravity 账号管理与监控工具。

## 特性概览

- **独立数据目录**：默认使用 `~/.antigravity_manager_swift/`（`0700` 目录 + `0600` 原子替换写入），与原版 `~/.antigravity_tools/` 完全隔离，同时支持兼容导入/导出 JSON 备份。
- **仪表盘 (Dashboard)**：全局账号池与 Gemini/Claude 均值 KPI、CoreGraphics 双环配额仪表盘、四宿主实时状态矩阵（`App · IDE · ACP · CLI`），以及 6 种 `Smart Pick` 选号策略一键热切。
- **多账号池 (Accounts)**：Bento 卡片网格 / 高密度列表双视图切换、搜索与订阅等级/异常筛选、标签与优先级管理、右键上下文菜单、5h/7d 双池点阵配额条与重置倒计时。
- **Google OAuth 2.0**：支持本地 `NWListener` 临时端口自动回调登录、手动粘贴回调 URL/授权码、直接导入 Refresh Token，兼容标准个人版与企业 GCP/Vertex 客户端。
- **零代理四宿主无感热切**：原生 Protobuf Wire + SQLite (`state.vscdb`) + Keychain (`security -i` stdin 管道) 注入，优先仅重启 `language_server` 子进程实现热切，超时自动回退完整重启。
- **硬件指纹隔离**：每账号独立生成并绑定 `machine_id` / `mac_machine_id` / `dev_device_id` / `sqm_id`，支持快照历史回滚与原始主机指纹恢复。
- **本地零代理遥测 (Telemetry)**：只读解析本地会话记录，展示 24 小时 Token 光谱、工具调用矩阵、模型排行榜（缓存命中率 / TPS / TTFT）、工作区汇总、实时流水，并支持一键生成 4 套深色主题的 `1280×720` PNG 分享海报。
- **macOS 菜单栏常驻浮窗**：通过内嵌 `MacBridge.bundle` 提供原生 `NSStatusItem` 与双模式 `NSPopover`（快捷切号 + 今日遥测）。

## 目录结构

```text
AntigravityManager/
├── project.yml                  # XcodeGen 工程定义（Mac Catalyst + MacBridge）
├── Packages/AntigravityCore/    # 纯 Swift 领域引擎 + XCTest 单元测试
├── App/                         # 原生 UIKit 界面层（零 Storyboard，代码 Auto Layout）
├── MacBridge/                   # 嵌入式 macOS AppKit 插件（菜单栏与进程管理）
├── Shared/MacBridgeProtocol.swift
└── scripts/run.sh               # 一键生成工程、编译并启动应用
```

## 构建与运行

```bash
# 1. 运行核心单元测试
cd Packages/AntigravityCore && swift test

# 2. 一键构建并启动 Mac Catalyst 应用
./scripts/run.sh

# 或在 Xcode 中直接打开工程：
open AntigravityManager.xcodeproj
```

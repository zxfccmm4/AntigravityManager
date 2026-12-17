<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager 应用图标" />

# Antigravity Manager

**跨平台多账号配额驾驶舱、双槽位 Keychain 四宿主无感热切、`agm` CLI 与零代理遥测中心**

<p>
  <a href="./README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="最新版本" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-1C1C1E?style=flat-square" alt="支持平台" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri-v2-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Swift-6.2%20Native%20macOS-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT 协议" />
</p>

<p>
  <a href="#核心亮点">核心亮点</a> &nbsp;·&nbsp;
  <a href="#支持宿主">支持宿主</a> &nbsp;·&nbsp;
  <a href="#agm-命令行工具">agm CLI</a> &nbsp;·&nbsp;
  <a href="#快捷键一览">快捷键</a> &nbsp;·&nbsp;
  <a href="#安装下载">安装下载</a> &nbsp;·&nbsp;
  <a href="#从源码构建">从源码构建</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">更新日志</a>
</p>

</div>

---

Antigravity Manager 是面向 **Antigravity** 的多账号配额驾驶舱、四宿主无感热切与本地零代理遥测工作台。自 **v2.5.0** 起，项目提供 **Rust + Tauri v2 跨平台桌面端**（`macOS / Windows / Linux`）与独立命令行 **`agm` CLI**，并与原生 **macOS Swift 6** 版本并行维护——双版本共享同一独立数据目录（`~/.antigravity_manager_swift/`，`0700 / 0600` 原子落盘），零成本互通。

> [!NOTE]
> **项目渊源与设计参考**：协议解析与双池配额模型参考 **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)**；Keychain 槽位写入、无弹窗凭据信任与锁定防覆盖守护参考 **[missuo/agyx](https://github.com/missuo/agyx)**。全程不开启本地 HTTP 代理，所有凭据与配置独立保存于 `~/.antigravity_manager_swift/`。

---

## 支持宿主

| 宿主 | 目标应用 / 运行时 | 凭据同步方式 | 热切与隔离特性 |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity 桌面端（2.x Hub & 1.x） | 双槽位 Keychain（`gemini/antigravity` 与 `gemini/antigravity-unified` + `~/.gemini/antigravity-unified-session`）及原子 SQLite `state.vscdb` | 写入带 32 字节随机 `writer_id` 的新鲜令牌，同步切换 unified/consumer 槽位标记并清理旧槽位；跨过 2.x 冷却窗口热重载 `language_server`（异常自动回退干净重启）· 设备指纹隔离 |
| **IDE** | Antigravity IDE | `state.vscdb`（原子 SQLite + Protobuf） | 热切保留当前 IDE 工作区会话 · 独立设备指纹隔离 |
| **ACP** | VS Code / Cursor ACP 插件 | 本地 `acp_token.json` 与 Keychain 同步 | 无需重启编辑器即时生效 |
| **CLI** | `agy` 命令行工具（1.5.30+） | 双槽位 Keychain（`security -i` stdin 管道，无 `-A` 授权弹窗）与 `~/.gemini/` 回退文件 | 凭据不落命令行历史，即时完成 CLI 会话切换 |

---

## 核心亮点

### 1. 双槽位 Keychain 无感热切与后台锁定守护（参考 `missuo/agyx`）
- **完整适配 Antigravity 2.41+ / `agy` 1.5.30+ 双槽位机制**：对齐 `language_server` 与 `agy` 的 `slottedTokenStorage` 逻辑。切换个人版账号时写入 `gemini/antigravity`（附带 32 字节随机 `writer_id`），同时清除 `~/.gemini/antigravity-unified-session`、`gemini/antigravity-unified` 及残留 standalone 回退文件；切换企业 GCP / Unified 账号时写入 `gemini/antigravity-unified`（含 `"unified": true`）并同步创建标记文件、清理旧槽位。
- **零弹窗 Keychain 就地更新**：macOS 下通过 `/usr/bin/security -i` stdin 管道执行 `add-generic-password -U`（不先删、不带 `-A`），与 `go-keyring` 信任策略一致，避免触发系统钥匙串反复弹窗并完整保留 `cdat` 时间戳。
- **后台 Keychain 锁定守护（`keep_keychain_pinned`）**：默认开启，每 8 秒仅检查 `cdat`/`mdat` 元数据（不读取密钥）。当运行中的 `language_server` 或 `agy` 会话在后台刷新 token 回写覆盖槽位（仅 `mdat` 变更）时，不杀进程自动将锁定账号写回；当用户主动重新登录新账号（`cdat` 变更）时，自动跟随新登录而不对抗。
- **真实活跃槽位检测与令牌保鲜**：宿主状态探测与 Doctor 诊断直接读取生效的 Keychain 槽位；切号前确保访问令牌至少剩余 10 分钟有效期，写入或刷新失败明确报错提示而非静默跳过。

### 2. 总览驾驶舱、可配置配额周期与 Smart Pick 智能调度
- **多周期视图切换（`5h` / `7d` / `最低值`）**：支持在概览指标、账号列表、系统托盘图标与设置页间同步切换显示周期。
- **顶部实时状态胶囊与 6 种智能切号策略**：自动感知四宿主分绑状态，结合 **剩余配额最高**、**临近重置优先**、**订阅等级优先**、**均衡轮换 (LRU)**、**自定义优先级**、**随机均衡** 与 `综合均衡 / Claude 优先 / Gemini 优先` 推荐最佳候选；单宿主热切仅排除该目标宿主当前绑定账号。
- **5h 低配额预警 HUD 与自动热切守护**：高频自适应监测（`20–45 秒`）持续追踪当前活跃账号的 Gemini 5h 与 Claude 5h 余量，达到阈值（`1%–50%`，默认 `2%`）时弹出无焦点顶部预警 HUD（Swift 版贴合 MacBook 刘海灵动岛，Tauri 版为悬浮预警胶囊），支持一键热切与可随时取消的倒计时自动切号。

### 3. 账号工作台（Master-Detail）与全局隐私打码（`⇧⌘P`）
- **列表 / 网格视图 + 右侧原位检查器**：单击账号即可查看分模型配额明细、调整 `P1–P100` 优先级与标签、生成/回滚独立硬件指纹或运行数据面封禁探针。
- **行内四宿主直切**：每行嵌入 `App / IDE / ACP / CLI` 真实图标，一键直切单个宿主，自动隔离封禁、人机验证或禁用账号。
- **全应用联动隐私打码（`⇧⌘P` / `Ctrl+Shift+P`）**：同步隐藏主窗口、托盘面板、预警 HUD 与 Toast 中的邮箱、昵称、头像首字母与设备指纹 ID；检查器内支持单账号临时明文查看。

### 4. 动态托盘控制中心与本地零代理遥测
- **动态双池托盘图标与悬浮控制面板**：实时渲染 Gemini / Claude 双池余量图标（Tauri 版基于 `tiny-skia`，Swift 版为模板 `NSStatusItem`），左键呼出悬浮切号面板，支持宿主范围切换、内联 Toast 提示与紧凑今日遥测视图。
- **零代理只读日志分析与 2x Retina 海报**：直接只读解析 `~/.gemini/antigravity` 本地会话日志，覆盖 **今日 / 7 天 / 30 天 / 全部**，提供 24 小时三模交互图表（柱状图 / 平滑面积曲线 / 缓存堆叠）、Token 结构环形图、速率与缓存命中趋势曲线，以及 4 套主题的 `1280×720@2x`（`2560×1440`）高清 PNG 海报导出。

### 5. Google OAuth 2.0、焕新设置与系统诊断（Doctor）
- **全量 Scope OAuth 登录与便携备份**：内置 `127.0.0.1` 一次性本地回调服务，对齐 `agy` 所需完整 scopes（`openid`、`email`、`profile`、`cloud-platform`、`aicode`、`cclog`、`experimentsandconfigs`）与 `prompt=consent select_account`，同时支持手动授权码、Refresh Token 导入及兼容格式的 JSON 备份导入/导出。
- **系统诊断（Doctor）**：一站式检测独立数据目录、本地 Hub 指纹（`v2.41.1`）、当前 Keychain 槽位与模式（`Consumer` / `Unified`）、四宿主运行状态与遥测目录，并支持一键复制诊断报告。

---

## `agm` 命令行工具

Rust Workspace 内置独立跨平台 CLI 工具 `agm`，全局支持 `--json` 与 `--masked` 参数：

```sh
agm --masked status                       # 查看本地四宿主状态与当前绑定账号
agm --masked doctor                       # 运行目录、Hub 指纹、Keychain 槽位与四宿主诊断
agm --masked accounts list                # 列出已保存账号与双池配额
agm switch <id-or-email> --target app     # 热切指定宿主（app|ide|acp|cli|all）
agm smart-switch --target app             # 按策略智能选号并立即热切
agm refresh --all                         # 刷新全部账号配额
agm probe-ban --all                       # 批量运行数据面封禁探针
agm telemetry --range today               # 查看本地只读遥测汇总
```

---

## 快捷键一览

| 作用域 | 快捷键 | 功能 |
| :--- | :---: | :--- |
| **全局** | `⌘1`–`⌘4` / `Ctrl+1`–`4` | 切换 概览 / 账号 / 遥测 / 设置与诊断 |
| **全局** | `⇧⌘S` / `Ctrl+Shift+S` | 一键智能热切全部宿主 |
| **全局** | `⇧⌘P` / `Ctrl+Shift+P` | 开关全局账号隐私打码 |
| **全局** | `⌘R` / `⌘N` / `⌘,` | 刷新全部配额 / 添加 Google 账号 / 打开设置 |
| **账号工作台** | `Esc` | 收起检查器、关闭弹窗或菜单 |

---

## 安装下载

**macOS / Windows / Linux** 三端预编译桌面安装包与独立 `agm` CLI 二进制发布在 **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)**：

| 平台 | 桌面安装包 | 独立 CLI |
| :--- | :--- | :--- |
| **macOS（`arm64`）** | `AntigravityManager-<version>-arm64.dmg` | `agm-<version>-macos-arm64.tar.gz` |
| **Windows（`x86_64`）** | `AntigravityManager-<version>-windows-x86_64-setup.exe` / `.msi` | `agm-<version>-windows-x86_64.zip` |
| **Linux（`x86_64`）** | `AntigravityManager-<version>-linux-amd64.deb` / `.AppImage` / `.rpm` | `agm-<version>-linux-x86_64.tar.gz` |

> [!TIP]
> 发布的 macOS 安装包为 ad-hoc 签名。首次打开如遇到系统安全提示，请右键 `Antigravity Manager.app` → **打开**，或在终端执行：
> ```sh
> xattr -dr com.apple.quarantine "/Applications/Antigravity Manager.app"
> ```

---

## 从源码构建

### Rust + Tauri v2 跨平台桌面端与 `agm` CLI（macOS / Windows / Linux）

环境要求：**Rust（stable）**、**Node.js 20+**、**pnpm**。

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# 1. 运行全部 Rust 单元测试与集成测试
cargo test --manifest-path rust/Cargo.toml --workspace

# 2. 安装前端依赖并启动开发模式
cd rust/apps/desktop && pnpm install && cd ../..
./rust/scripts/dev.sh

# 3. 一键运行测试、构建 Release 版 agm CLI 与当前平台桌面安装包
./rust/scripts/build.sh
```

### 原生 macOS Swift 6 版本（可选，macOS 26+）

环境要求：**macOS 26.0+**、**Xcode 26+**（`Swift 6.2`），可选 **XcodeGen**（`brew install xcodegen`）。

```sh
swift build --package-path Packages/AntigravityCore
./scripts/run.sh
./scripts/package-dmg.sh
```

<details>
<summary><strong>目录结构与本地隐私存储说明</strong></summary>

| 路径 | 说明 |
| :--- | :--- |
| `rust/crates/agm-domain` | 纯领域模型与无副作用算法（`ProtobufWire`、`QuotaParser`、`SmartPickEngine`、`LowQuotaMonitor`、`AccountPrivacyMask`、`DeviceFingerprintGenerator`、`TelemetryParser`） |
| `rust/crates/agm-infra` | 原子 `AccountStore`、SQLite `state.vscdb` 注入器、Google OAuth 2.0 回调服务、CloudCode 配额/封禁探针客户端、只读 JSONL 遥测仓库、跨平台 `SystemEnvironment` 与 Keychain 适配 |
| `rust/crates/agm-core` | `AccountService`、`QuotaService`、双槽位 Keychain `HostSwitchService`、`TelemetryService` 及集成测试 |
| `rust/crates/agm-cli` | 独立 `agm` CLI 工具（支持 `--json` 与 `--masked`） |
| `rust/apps/desktop` | Tauri v2 + React 19 + TypeScript + Tailwind CSS v4 桌面界面、`tiny-skia` 动态托盘、Keychain 锁定守护与预警 HUD |
| `Packages/AntigravityCore` | 原生 Swift 6 核心库（`AntigravityDomain`、`AntigravityInfra`、`AntigravityCore`） |
| `App/` | 原生 macOS 26 AppKit/SwiftUI 界面、悬浮菜单栏玻璃面板与 MacBook 刘海灵动岛 HUD |
| `.github/workflows/rust-release.yml` | macOS / Windows / Linux 三端 CI 测试与构建工作流 |

所有本地账号凭据、配置与指纹快照均独立保存在 `~/.antigravity_manager_swift/`（目录权限 `0700`，文件 `0600` 原子替换写入），Rust 版与 Swift 版 100% 互通，并与 `~/.antigravity_tools/` 完全隔离。

</details>

---

## 致谢与灵感参考

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — 核心协议解析、双池配额结构与备份格式兼容参考
- **[missuo/agyx](https://github.com/missuo/agyx)** — 无弹窗 `/usr/bin/security -i` Keychain 槽位写入、`writer_id` 外部切换同步与 `cdat`/`mdat` 锁定守护设计参考
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG 设置徽章、关于页交互结构与 README 排版风格参考
- **ClaudeBar** — 菜单栏悬浮控制中心与 Bento 卡片美学参考

## 开源协议

基于 **MIT License** 开源发布。

<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager" />

# Antigravity Manager

**跨平台多账号配额驾驶舱、双槽位 Keychain 四宿主无感热切、`agm` CLI 与零代理遥测中心**

<p>
  <a href="./README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="最新版本" /></a>
  <a href="https://github.com/zxfccmm4/AntigravityManager/actions/workflows/rust-release.yml"><img src="https://img.shields.io/github/actions/workflow/status/zxfccmm4/AntigravityManager/rust-release.yml?style=flat-square&label=CI" alt="CI 状态" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-1C1C1E?style=flat-square" alt="支持平台" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri-v2-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Swift-6.2%20macOS-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT 协议" />
</p>

<p>
  <a href="#安装下载">安装下载</a> &nbsp;·&nbsp;
  <a href="#核心功能">核心功能</a> &nbsp;·&nbsp;
  <a href="#热切原理">热切原理</a> &nbsp;·&nbsp;
  <a href="#agm-命令行工具">CLI</a> &nbsp;·&nbsp;
  <a href="#快捷键一览">快捷键</a> &nbsp;·&nbsp;
  <a href="#从源码构建">从源码构建</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">更新日志</a>
</p>

</div>

---

在一个轻量桌面控制台与命令行工具中统一管理你的 **Antigravity** 多账号——实时监控 **Gemini** / **Claude** 5h 与 7d 双池余量，在 **Antigravity App**、**Antigravity IDE**、**VS Code / Cursor ACP** 与 **`agy` CLI** 之间无感热切，守护 Keychain 活跃账号不被后台会话覆盖，并以**零代理、零流量劫持**的方式只读分析本地 Token 消耗。

项目提供两套 100% 数据互通的版本，共享同一独立凭据目录（`~/.antigravity_manager_swift/`，`0700 / 0600` 原子落盘）：

- **Rust + Tauri v2 桌面端与 `agm` CLI（推荐）** — 提供 **macOS / Windows / Linux** 三端预编译安装包与独立命令行工具。
- **原生 macOS Swift 6 版本** — 面向 macOS 26+ 的纯 AppKit/SwiftUI 原生版，带 MacBook 刘海灵动岛 HUD。

---

## 安装下载

从 **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)** 下载对应平台的桌面安装包或独立 CLI 二进制：

| 平台 | 桌面安装包 | 独立 `agm` CLI |
| :--- | :--- | :--- |
| **macOS（`arm64`）** | `AntigravityManager-<version>-arm64.dmg` | `agm-<version>-macos-arm64.tar.gz` |
| **Windows（`x86_64`）** | `AntigravityManager-<version>-windows-x86_64-setup.exe`<br>`AntigravityManager-<version>-windows-x86_64.msi` | `agm-<version>-windows-x86_64.zip` |
| **Linux（`x86_64`）** | `AntigravityManager-<version>-linux-amd64.deb`<br>`AntigravityManager-<version>-linux-x86_64.AppImage`<br>`AntigravityManager-<version>-linux-x86_64.rpm` | `agm-<version>-linux-x86_64.tar.gz` |

> [!TIP]
> **macOS 首次启动提示**：安装包为 ad-hoc 签名。若遇到系统安全拦截，请右键 `Antigravity Manager.app` → **打开**，或在终端执行：
> ```sh
> xattr -dr com.apple.quarantine "/Applications/Antigravity Manager.app"
> ```

---

## 支持宿主

| 宿主 | 目标应用 / 运行时 | 凭据存储方式 | 热切与隔离特性 |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity 桌面端（`2.x` Hub & `1.x`） | 双槽位 Keychain（`gemini/antigravity` 与 `gemini/antigravity-unified` + `~/.gemini/antigravity-unified-session`）及原子 SQLite `state.vscdb` | 写入带 32 字节随机 `writer_id` 的新鲜令牌，同步槽位标记文件，跨过 2.x 冷却期热重载 `language_server`（失败自动干净重启），隔离设备指纹 |
| **IDE** | Antigravity IDE | 原子 SQLite `state.vscdb`（Protobuf） | 保留当前 IDE 工作区会话，独立设备指纹隔离 |
| **ACP** | VS Code / Cursor ACP 插件 | `~/.gemini/antigravity-acp/acp_token.json` 与 Keychain | 无需重启编辑器即时生效 |
| **CLI** | `agy`（`1.5.30+`） | 双槽位 Keychain（`security -i` stdin 管道）与 `~/.gemini/` 回退文件 | 凭据不落命令行历史，即时切换 CLI 会话 |

---

## 核心功能

### 实时双池配额监控与 Smart Pick 调度
- **5h / 7d / 最低值多周期视图**：实时展示 **Gemini** 与 **Claude** 剩余百分比与重置倒计时，在概览、账号列表与系统托盘间自由切换 `5h`、`7d` 或 `min(5h, 7d)` 显示窗口。
- **6 种智能切号策略**：结合 **剩余配额最高**、**临近重置优先**、**订阅等级优先**、**均衡轮换 (LRU)**、**自定义优先级（`P1–P100`）**、**随机均衡** 与 `综合均衡 / Claude 优先 / Gemini 优先` 推荐最佳候选；单宿主热切仅排除该目标宿主当前绑定账号。
- **5h 低配额预警 HUD 与自动热切**：高频自适应监测（`20–45 秒`）持续追踪活跃绑定账号，低于阈值（`1%–50%`，默认 `2%`）时弹出无焦点顶部预警 HUD，支持一键热切与可随时取消的倒计时自动切号。

### 双槽位 Keychain 热切与后台锁定守护
- **完整兼容 Antigravity 2.41+ 与 `agy` 1.5.30+**：同步维护 `gemini/antigravity`、`gemini/antigravity-unified` 双槽位及 `~/.gemini/antigravity-unified-session` 标记文件，确保 `language_server` 与 `agy` 热切后立即切换到目标账号。
- **锁定所选账号防覆盖（`keep_keychain_pinned`）**：运行中的 `language_server` / `agy` 会话约每小时刷新一次 token 并把自身账号写回 Keychain。后台每 8 秒仅轮询 Keychain `cdat`/`mdat` 元数据（不读取密钥）：
  - 后台会话刷新覆盖（仅 `mdat` 变更）→ 不杀进程立即把锁定账号写回 Keychain。
  - 用户主动重新登录（`cdat` 变更）→ 自动跟随新登录账号而不对抗。
- **切前保鲜与封禁隔离**：切号前保证访问令牌至少剩余 10 分钟有效期，并自动通过数据面探针拦截已封禁、被撤销或需人机验证的账号。

### 账号工作台、隐私打码与托盘控制中心
- **Master-Detail 账号管理**：支持列表与网格双视图、行内四宿主图标直切（`App / IDE / ACP / CLI`）、右侧原位检查器（分模型明细、优先级与标签、硬件指纹历史回滚）以及兼容格式的 JSON 备份导入/导出。
- **全局一键隐私打码（`⇧⌘P` / `Ctrl+Shift+P`）**：主窗口、托盘面板、预警 HUD 与 Toast 同步打码邮箱、昵称与设备指纹；检查器内支持对单个账号临时明文查看。
- **动态托盘图标与悬浮切号面板**：实时渲染双池余量图标（Tauri 版采用 `tiny-skia`，Swift 版为模板 `NSStatusItem`），左键呼出悬浮面板，支持分宿主切换、内联 Toast 状态提示与紧凑今日遥测。

### 零代理本地遥测与 2x Retina 海报
- **只读本地日志分析**：直接解析 `~/.gemini/antigravity` 会话记录，覆盖 **今日 / 7 天 / 30 天 / 全部**——不启动本地代理、不安装证书、不上传任何数据。
- **交互图表与海报导出**：内置 24 小时三模图（柱状图 / 平滑面积曲线 / 缓存堆叠）、Token 结构环形图（缓存复用 / 新增输入 / 模型输出 / 思考推理）、速率与缓存命中趋势曲线，以及 4 套主题的 `1280×720@2x`（`2560×1440`）高清 PNG 海报导出。

### Google OAuth 2.0 与系统诊断（Doctor）
- **多方式账号接入**：内置 `127.0.0.1` 本地回调服务一键浏览器登录（完整申请 Antigravity/`agy` 所需 scopes 与 `prompt=consent select_account`），同时支持手动回调链接/授权码与 Refresh Token 导入（个人版与企业 GCP/Vertex）。
- **系统诊断（Doctor）**：集中检测数据目录、本地 Hub 指纹、当前 Keychain 槽位与模式（`Consumer` / `Unified`）、四宿主运行状态及遥测目录，支持一键复制报告。

---

## 热切原理

Antigravity 2.x（`language_server --subclient_type hub`）与 `agy` 1.5.30+ 不再读取 `state.vscdb`，而是通过双槽位路由器（`slottedTokenStorage`）加载认证凭据：

```text
~/.gemini/antigravity-unified-session 是否存在？
 ├── 存在   ──▶ Keychain: gemini / antigravity-unified   （Unified / 企业 GCP 模式）
 └── 不存在 ──▶ Keychain: gemini / antigravity           （Consumer 个人版模式）
```

执行热切时，Antigravity Manager 按以下四步完成无感切换：
1. **令牌保鲜与健康校验**：若访问令牌剩余有效期不足 10 分钟则先刷新，并验证账号未被封禁或撤销。
2. **零弹窗双槽位写入**：将凭据按 `go-keyring-base64:` 格式编码并附加 32 字节随机 `writer_id`；macOS 下通过 `/usr/bin/security -i` stdin 就地执行 `add-generic-password -U`（不先删、不加 `-A`，与 `go-keyring` 信任策略一致，避免反复弹窗）；Windows / Linux 通过系统原生 Keyring 写入。
3. **同步标记与清理旧槽位**：按目标账号类型创建或删除 `~/.gemini/antigravity-unified-session`，清理非活跃 Keychain 槽位及残留的 `~/.gemini/jetski-standalone-oauth-token*` 回退文件，并同步更新桌面宿主 `state.vscdb` 与设备指纹。
4. **热重载与锁定守护**：跨过 Antigravity 2.x 冷却期重启 `language_server`（若未拉起则自动执行干净重启），并将该账号写入锁定状态交由后台 `cdat`/`mdat` 守护进程保护。

---

## `agm` 命令行工具

每个 Release 均附带独立跨平台命令行 `agm`，全局支持 `--json` 与 `--masked` 参数：

```sh
# 环境状态与诊断
agm --masked status
agm --masked doctor

# 账号管理
agm --masked accounts list
agm accounts add-token "1//refresh-token..." [--enterprise] [--tags work,pro]
agm accounts unblock <id-or-email>
agm accounts delete <id-or-email>

# 配额刷新、封禁探针与热切
agm refresh --all
agm probe-ban --all
agm switch <id-or-email> --target app          # 目标: app | ide | acp | cli | all
agm smart-switch --target app --strategy max-quota --pool balanced

# 只读本地遥测与便携备份
agm telemetry --range today                    # 范围: today | 7d | 30d | all
agm backup export ./accounts-backup.json
agm backup import ./accounts-backup.json
```

---

## 快捷键一览

| 作用域 | macOS | Windows / Linux | 功能 |
| :--- | :---: | :---: | :--- |
| **系统全局** | `⇧⌘P` | `Ctrl+Shift+P` | 开关全局隐私打码 |
| **系统全局** | `⇧⌘S` | `Ctrl+Shift+S` | 一键智能热切全部宿主 |
| **主窗口** | `⌘1`–`⌘4` | `Ctrl+1`–`4` | 切换 概览 / 账号 / 遥测 / 设置 |
| **主窗口** | `⌘R` / `⌘N` / `⌘,` | `Ctrl+R` / `Ctrl+N` / `Ctrl+,` | 刷新全部配额 / 添加账号 / 打开设置 |
| **主窗口** | `Esc` | `Esc` | 收起检查器、弹窗或浮层 |

---

## 从源码构建

### Rust + Tauri v2 桌面端与 `agm` CLI（macOS / Windows / Linux）

环境要求：**Rust（stable）**、**Node.js 20+**、**pnpm**。Linux（Debian/Ubuntu）需先安装 Tauri 系统依赖：

```sh
sudo apt-get install -y build-essential libssl-dev libwebkit2gtk-4.1-dev \
  libayatana-appindicator3-dev librsvg2-dev patchelf libsecret-1-dev libxdo-dev
```

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# 运行全部单元测试与集成测试
cargo test --manifest-path rust/Cargo.toml --workspace

# 启动 Tauri v2 桌面端开发模式
cd rust/apps/desktop && pnpm install && cd ../..
./rust/scripts/dev.sh

# 运行测试并构建当前平台的 Release CLI 与桌面安装包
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
<summary><strong>目录结构与本地隐私存储</strong></summary>

| 路径 | 说明 |
| :--- | :--- |
| `rust/crates/agm-domain` | 纯领域模型与无副作用算法（`ProtobufWire`、`QuotaParser`、`SmartPickEngine`、`LowQuotaMonitor`、`AccountPrivacyMask`、`DeviceFingerprintGenerator`、`TelemetryParser`） |
| `rust/crates/agm-infra` | 原子落盘 `AccountStore`、SQLite `state.vscdb` 注入器、Google OAuth 2.0 回调服务、CloudCode 配额/封禁客户端、只读 JSONL 遥测仓库、跨平台 `SystemEnvironment` 与 Keychain 适配 |
| `rust/crates/agm-core` | `AccountService`、`QuotaService`、双槽位 Keychain `HostSwitchService`、`TelemetryService` 与集成测试 |
| `rust/crates/agm-cli` | 独立 `agm` CLI 工具（支持 `--json` 与 `--masked`） |
| `rust/apps/desktop` | Tauri v2 + React 19 + TypeScript + Tailwind CSS v4 桌面界面、`tiny-skia` 动态托盘、Keychain 锁定守护与顶部预警 HUD |
| `Packages/AntigravityCore` | 原生 Swift 6 核心库（`AntigravityDomain`、`AntigravityInfra`、`AntigravityCore`） |
| `App/` | 原生 macOS 26 AppKit/SwiftUI 界面、悬浮菜单栏玻璃面板与 MacBook 刘海灵动岛 HUD |
| `.github/workflows/rust-release.yml` | macOS / Windows / Linux 三端自动化测试、编译与 Release 上传工作流 |

**本地隐私存储**：所有账号凭据、配置与设备指纹快照均以原子替换方式保存在 `~/.antigravity_manager_swift/`（目录 `0700`，文件 `0600`），Rust 版与 Swift 版无缝共享，且与 `~/.antigravity_tools/` 完全隔离。

</details>

---

## 致谢

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — 核心协议解析、双池配额结构与备份格式兼容参考
- **[missuo/agyx](https://github.com/missuo/agyx)** — 零弹窗 `/usr/bin/security -i` Keychain 槽位读写、`writer_id` 外部切换同步与 `cdat`/`mdat` 锁定守护架构参考
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG 视觉风格与 README 排版参考
- **ClaudeBar** — 菜单栏悬浮控制中心设计灵感

## 开源协议

基于 **MIT License** 开源发布。

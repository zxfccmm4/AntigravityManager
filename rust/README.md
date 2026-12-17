# Antigravity Manager (Rust + Tauri v2 三端重构版)

面向 **macOS / Windows / Linux** 三端桌面的原生 Rust 重构版本，内置独立命令行二进制 **`agm`**，与原 Swift 版共享 `~/.antigravity_manager_swift/` 磁盘格式（零迁移成本、100% 兼容读写）。

## Workspace 结构

- `crates/agm-domain`：纯领域模型与无副作用算法（`ProtobufWire`、`QuotaParser`、`SmartPickEngine`、`LowQuotaMonitor`、`AccountPrivacyMask`、`DeviceFingerprintGenerator`、`TelemetryParser`）。
- `crates/agm-infra`：基础设施与三端 OS 适配（原子安全落盘 `AccountStore`、`rusqlite` 内置 SQLite `state.vscdb` 注入、Google OAuth 2.0 + `127.0.0.1` 回调服务、CloudCode 配额与封禁探针客户端、只读 JSONL 遥测仓库、macOS/Windows/Linux `SystemEnvironment`）。
- `crates/agm-core`：`AntigravityServices`（`AccountService`、`QuotaService`、支持 `gemini/antigravity` 与 `gemini/antigravity-unified` 双槽位及 `writer_id` 同步的 `HostSwitchService`、`TelemetryService`）及全量集成测试。
- `crates/agm-cli`：独立 `agm` CLI 工具，支持 `--json` 与 `--masked`。
- `apps/desktop`：Tauri v2 + React 19 + TypeScript + Tailwind CSS v4 桌面应用（主窗口、动态 `tiny-skia` 系统托盘与带内联 Toast 的悬浮控制面板、8 秒 Keychain 锁定防覆盖守护 `keep_keychain_pinned`、顶部低配额预警 HUD、24h 三模交互图表与 2x Retina 海报导出、全局快捷键）。

## 常用命令

```bash
# 运行全部 Rust 单元测试与集成测试
cargo test --manifest-path rust/Cargo.toml --workspace

# 运行独立 CLI
cargo run --manifest-path rust/Cargo.toml -p agm-cli -- --masked doctor
cargo run --manifest-path rust/Cargo.toml -p agm-cli -- --masked status
cargo run --manifest-path rust/Cargo.toml -p agm-cli -- telemetry --range today

# 启动 Tauri v2 桌面端开发模式
./rust/scripts/dev.sh

# 一键测试 + 构建 CLI 与当前平台安装包
./rust/scripts/build.sh
```

## 快捷键

- **全局**：`⇧⌘P` / `Ctrl+Shift+P` 开关全局隐私打码；`⇧⌘S` / `Ctrl+Shift+S` 一键智能热切全部宿主。
- **主窗口**：`⌘/Ctrl + 1..4` 切换页面；`⌘/Ctrl + R` 刷新全部配额；`⌘/Ctrl + N` 添加账号；`Esc` 收起弹窗或检查器。

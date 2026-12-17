<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager App Icon" />

# Antigravity Manager

**Cross-Platform Multi-Account Quota Cockpit, Slotted Keychain Four-Host Hot Switcher, `agm` CLI & Zero-Proxy Telemetry Hub**

<p>
  <strong>English</strong> &nbsp;·&nbsp; <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-1C1C1E?style=flat-square" alt="Platform" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri-v2-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Swift-6.2%20Native%20macOS-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
</p>

<p>
  <a href="#highlights">Highlights</a> &nbsp;·&nbsp;
  <a href="#supported-hosts">Supported Hosts</a> &nbsp;·&nbsp;
  <a href="#agm-cli">agm CLI</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="#build-from-source">Build</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">Changelog</a>
</p>

</div>

---

Antigravity Manager is a multi-account quota cockpit, four-host hot switcher, and zero-proxy local telemetry workbench for **Antigravity**. Starting in **v2.5.0**, it ships a **cross-platform Rust + Tauri v2 desktop app** (`macOS / Windows / Linux`) and a standalone **`agm` CLI** alongside the native **macOS Swift 6** edition — both sharing the exact same isolated credential store (`~/.antigravity_manager_swift/`, `0700 / 0600`) with zero migration cost.

> [!NOTE]
> **Upstream Inspiration**: Inspired by the protocol parsing and dual-pool quota model of **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** and the Keychain slot & pin-guard architecture of **[missuo/agyx](https://github.com/missuo/agyx)**. No local HTTP proxy is ever started, and all credentials stay isolated in `~/.antigravity_manager_swift/`.

---

## Supported Hosts

| Host | Target Application / Runtime | Credential Sync | Hot-Switch & Isolation |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity Desktop (2.x Hub & 1.x) | Slotted Keychain (`gemini/antigravity` & `gemini/antigravity-unified` + `~/.gemini/antigravity-unified-session`) & atomic SQLite `state.vscdb` | Writes fresh token with random 32-byte `writer_id`, synchronizes unified/consumer slot flag, reloads `language_server` past 2.x cooldown (clean restart fallback), device fingerprint isolation |
| **IDE** | Antigravity IDE | `state.vscdb` (atomic SQLite + Protobuf) | Preserves active IDE workspace on hot-switch · Device fingerprint isolation |
| **ACP** | VS Code / Cursor ACP Plugin | Local `acp_token.json` & Keychain sync | Instant credential sync without restarting the editor |
| **CLI** | `agy` CLI (1.5.30+) | Slotted Keychain (`security -i` stdin pipe, no `-A` prompts) & `~/.gemini/` JSON fallback | Immediate CLI session switch with zero shell history exposure |

---

## Highlights

### 1. Slotted Keychain Hot-Switch & Background Pin Guard (`agyx`-Aligned)
- **Dual-Slot Antigravity 2.x / `agy` Parity**: Mirrors `slottedTokenStorage` in Antigravity 2.41+ (`language_server`) and `agy` 1.5.30+. Switching to a personal consumer account writes `gemini/antigravity` with a random 32-byte `writer_id` and removes `~/.gemini/antigravity-unified-session` plus stale `antigravity-unified` / fallback files; switching to a Unified / Enterprise GCP account writes `gemini/antigravity-unified` (`"unified": true`) and updates the session flag.
- **Zero-Prompt Keychain Access**: Updates macOS Keychain in place via `/usr/bin/security -i` stdin without preemptive deletion or `-A`, matching `go-keyring` trust semantics so neither Antigravity nor `agy` triggers permission dialogs.
- **Background Pin Watcher (`keep_keychain_pinned`)**: Polls Keychain `cdat` / `mdat` metadata every 8 seconds without reading secrets. When a running `language_server` or `agy` session refreshes its token and overwrites the slot (`mdat` change only), the pinned account is automatically restored without killing running sessions; deliberate manual sign-ins (`cdat` change) are followed cleanly.
- **Accurate Live Slot Detection & Token Freshness**: Active host detection and System Doctor inspect the live Keychain slot directly, ensure at least 10 minutes of token validity before switching, and surface write/revocation errors explicitly instead of failing silently.

### 2. Overview Cockpit, Configurable Quota Window & Smart Pick
- **Configurable Display Window (`5h` / `7d` / `Bottleneck`)**: Switch seamlessly between 5-hour, 7-day, and bottleneck (`min(5h, 7d)`) views across Dashboard, Accounts, Menu Bar / Tray icon, and Settings.
- **Live Toolbar Capsule & 6 Smart Pick Strategies**: Displays running hosts, active account, split-host binding awareness, and recommends optimal candidates using **Max Quota**, **Expiring Soon**, **Tier First**, **Balanced LRU**, **Custom Priority**, or **Random** paired with `Balanced / Claude / Gemini` preference. Single-host hot-switch excludes only that target host's active account.
- **5h Low-Quota Alert HUD & Auto-Switch Guard**: Adaptive background polling (`20s–45s`) watches bound accounts' Gemini 5h & Claude 5h quotas against a customizable threshold (`1%–50%`, default `2%`), presenting a non-activating top alert HUD (MacBook Notch Dynamic Island in the Swift app / floating top HUD in Tauri) with one-click hot-switch and cancellable countdown auto-switch.

### 3. Accounts Master-Detail Workbench & Global Privacy Masking (`⇧⌘P`)
- **Table & Grid Views + Docked Inspector**: Switch between high-density list and card grid views; click any account to inspect per-model quotas, tune `P1–P100` priority and tags, generate/rollback isolated device fingerprints, or run data-plane ban probes.
- **Inline 4-Host Relay Switching**: Click any host icon (`App` / `IDE` / `ACP` / `CLI`) directly on a row or card to hot-switch that host while automatically blocking banned, validation-locked, or disabled accounts.
- **Global Privacy Masking (`⇧⌘P` / `Ctrl+Shift+P`)**: Masks emails, display names, avatar initials, and hardware fingerprint IDs across main window, tray panel, HUD, and toasts, with per-account temporary reveal inside the inspector.

### 4. Dynamic Tray / Menu Bar Control Center & Zero-Proxy Telemetry
- **Live Quota Tray Icon & Floating Panel**: Renders dual Gemini/Claude quota bars/rings dynamically (`tiny-skia` on Rust/Tauri, template `NSStatusItem` on Swift) with a floating quick-switch panel, per-host scope tabs, inline toast feedback, and a compact telemetry tab.
- **Zero-Proxy Read-Only Telemetry & 2x Retina Posters**: Reads local `~/.gemini/antigravity` conversation transcripts directly across `Today`, `7 Days`, `30 Days`, and `All Time`, featuring 24h 3-mode interactive charts (Bars / Area Curve / Cache Stacked), Token Composition Donut, TPS / Cache Hit trend curve, and 4-theme `1280×720@2x` (`2560×1440`) PNG poster export.

### 5. Google OAuth 2.0, Settings & System Doctor
- **Full-Scope OAuth & Portable Backups**: Built-in `127.0.0.1` ephemeral loopback callback server with full Antigravity/`agy` scopes (`openid`, `email`, `profile`, `cloud-platform`, `aicode`, `cclog`, `experimentsandconfigs`) and `prompt=consent select_account`, plus manual code/URL, direct Refresh Token import, and JSON backup import/export.
- **System Doctor**: Inspects isolated data storage, local Hub fingerprint (`v2.41.1`), live Keychain slot mode (`Consumer` / `Unified`), all 4 host runtimes, and read-only telemetry sources with one-click report copy.

---

## `agm` CLI

The Rust workspace builds a standalone cross-platform CLI (`agm`) with `--json` and `--masked` global flags:

```sh
agm --masked status                       # Show all 4 local hosts and live bound accounts
agm --masked doctor                       # Run storage, Hub fingerprint, Keychain slot & host diagnostics
agm --masked accounts list                # List saved accounts with quotas and status
agm switch <id-or-email> --target app     # Hot-switch a specific host (app|ide|acp|cli|all)
agm smart-switch --target app             # Smart Pick and hot-switch immediately
agm refresh --all                         # Refresh all account quotas
agm probe-ban --all                       # Run data-plane ban probe across all accounts
agm telemetry --range today               # Read-only local transcript telemetry summary
```

---

## Keyboard Shortcuts

| Scope | Shortcut | Action |
| :--- | :---: | :--- |
| **Global** | `⌘1`–`⌘4` / `Ctrl+1`–`4` | Switch between Overview / Accounts / Telemetry / Settings |
| **Global** | `⇧⌘S` / `Ctrl+Shift+S` | One-click Smart Switch across all hosts |
| **Global** | `⇧⌘P` / `Ctrl+Shift+P` | Toggle Global Account Privacy Masking |
| **Global** | `⌘R` / `⌘N` / `⌘,` | Refresh all quotas / Add Google account / Open Settings |
| **Accounts** | `Esc` | Collapse inspector, close modal, or dismiss popover |

---

## Install

Prebuilt installers and standalone `agm` CLI binaries for **macOS, Windows, and Linux** are published on **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)**:

| Platform | Desktop Installer | Standalone CLI |
| :--- | :--- | :--- |
| **macOS (`arm64`)** | `AntigravityManager-<version>-arm64.dmg` | `agm-<version>-macos-arm64.tar.gz` |
| **Windows (`x86_64`)** | `AntigravityManager-<version>-windows-x86_64-setup.exe` / `.msi` | `agm-<version>-windows-x86_64.zip` |
| **Linux (`x86_64`)** | `AntigravityManager-<version>-linux-amd64.deb` / `.AppImage` / `.rpm` | `agm-<version>-linux-x86_64.tar.gz` |

> [!TIP]
> Releases are signed ad hoc. On first launch on macOS, right-click `Antigravity Manager.app` → **Open**, or clear the quarantine attribute in Terminal:
> ```sh
> xattr -dr com.apple.quarantine "/Applications/Antigravity Manager.app"
> ```

---

## Build from Source

### Rust + Tauri v2 Desktop App & `agm` CLI (macOS / Windows / Linux)

Requires **Rust (stable)**, **Node.js 20+**, and **pnpm**.

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# 1. Run all Rust domain & core integration tests
cargo test --manifest-path rust/Cargo.toml --workspace

# 2. Install frontend deps & start dev mode
cd rust/apps/desktop && pnpm install && cd ../..
./rust/scripts/dev.sh

# 3. Build tests, release `agm` CLI, and native platform desktop installer
./rust/scripts/build.sh
```

### Native macOS Swift 6 Edition (Optional, macOS 26+)

Requires **macOS 26.0+**, **Xcode 26+** (`Swift 6.2`), and optionally **XcodeGen** (`brew install xcodegen`).

```sh
swift build --package-path Packages/AntigravityCore
./scripts/run.sh
./scripts/package-dmg.sh
```

<details>
<summary><strong>Repository Layout & Local Privacy Storage</strong></summary>

| Path | Description |
| :--- | :--- |
| `rust/crates/agm-domain` | Pure domain models & algorithms (`ProtobufWire`, `QuotaParser`, `SmartPickEngine`, `LowQuotaMonitor`, `AccountPrivacyMask`, `DeviceFingerprintGenerator`, `TelemetryParser`) |
| `rust/crates/agm-infra` | Atomic `AccountStore`, SQLite `state.vscdb` injector, Google OAuth 2.0 loopback server, CloudCode quota/ban client, read-only JSONL telemetry repo, cross-platform `SystemEnvironment` & Keychain adapter |
| `rust/crates/agm-core` | `AccountService`, `QuotaService`, slotted Keychain `HostSwitchService`, `TelemetryService`, and integration tests |
| `rust/crates/agm-cli` | Standalone `agm` CLI (`--json`, `--masked`) |
| `rust/apps/desktop` | Tauri v2 + React 19 + TypeScript + Tailwind CSS v4 desktop UI, `tiny-skia` tray renderer, pin watcher loop, and alert HUD |
| `Packages/AntigravityCore` | Native Swift 6 core package (`AntigravityDomain`, `AntigravityInfra`, `AntigravityCore`) |
| `App/` | Native macOS 26 AppKit/SwiftUI interface, Menu Bar glass panel, and Notch Dynamic Island HUD |
| `.github/workflows/rust-release.yml` | Cross-platform CI build & bundle workflow for macOS, Windows, and Linux |

All local credentials, configs, and fingerprint snapshots live exclusively in `~/.antigravity_manager_swift/` (`0700` directory, `0600` atomic file replacement), shared seamlessly between the Rust and Swift editions and completely isolated from `~/.antigravity_tools/`.

</details>

---

## Credits & Inspiration

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — Core protocol parsing, dual-pool quota model, and backup format compatibility
- **[missuo/agyx](https://github.com/missuo/agyx)** — Zero-prompt `/usr/bin/security -i` Keychain slot handling, `writer_id` session handoff, and `cdat`/`mdat` pin-guard design
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG Settings badges, interactive About screen structure, and README layout inspiration
- **ClaudeBar** — Floating Menu Bar control center and Bento card aesthetic inspiration

## License

Released under the **MIT License**.

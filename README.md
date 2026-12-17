<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager" />

# Antigravity Manager

**Cross-Platform Multi-Account Quota Cockpit, Slotted Keychain Four-Host Hot Switcher, `agm` CLI & Zero-Proxy Telemetry Hub**

<p>
  <strong>English</strong> &nbsp;·&nbsp; <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/zxfccmm4/AntigravityManager/actions/workflows/rust-release.yml"><img src="https://img.shields.io/github/actions/workflow/status/zxfccmm4/AntigravityManager/rust-release.yml?style=flat-square&label=CI" alt="CI Status" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20%7C%20Windows%20%7C%20Linux-1C1C1E?style=flat-square" alt="Platform" />
  <img src="https://img.shields.io/badge/Rust%20%2B%20Tauri-v2-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + Tauri v2" />
  <img src="https://img.shields.io/badge/Swift-6.2%20macOS-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
</p>

<p>
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="#features">Features</a> &nbsp;·&nbsp;
  <a href="#how-hot-switching-works">How It Works</a> &nbsp;·&nbsp;
  <a href="#agm-cli">CLI</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#build-from-source">Build</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">Changelog</a>
</p>

</div>

---

Manage all of your Google accounts for **Antigravity** in one lightweight desktop cockpit and CLI — monitor **Gemini** and **Claude** 5h/7d quotas in real time, hot-switch across **Antigravity App**, **Antigravity IDE**, **VS Code / Cursor ACP**, and **`agy` CLI**, protect your chosen Keychain session from background overwrites, and analyze local token usage with **zero proxy and zero traffic interception**.

Antigravity Manager ships in two interoperable editions sharing the exact same isolated data store (`~/.antigravity_manager_swift/`, `0700 / 0600`):

- **Rust + Tauri v2 Desktop App & `agm` CLI (Recommended)** — Cross-platform native installers for **macOS**, **Windows**, and **Linux**.
- **Native macOS Swift 6 App** — Pure AppKit/SwiftUI edition for macOS 26+ with MacBook Notch Dynamic Island HUD.

---

## Install

Download prebuilt installers and standalone CLI binaries from **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)**:

| Platform | Desktop Installer | Standalone `agm` CLI |
| :--- | :--- | :--- |
| **macOS (`arm64`)** | `AntigravityManager-<version>-arm64.dmg` | `agm-<version>-macos-arm64.tar.gz` |
| **Windows (`x86_64`)** | `AntigravityManager-<version>-windows-x86_64-setup.exe`<br>`AntigravityManager-<version>-windows-x86_64.msi` | `agm-<version>-windows-x86_64.zip` |
| **Linux (`x86_64`)** | `AntigravityManager-<version>-linux-amd64.deb`<br>`AntigravityManager-<version>-linux-x86_64.AppImage`<br>`AntigravityManager-<version>-linux-x86_64.rpm` | `agm-<version>-linux-x86_64.tar.gz` |

> [!TIP]
> **macOS first launch**: Releases are ad-hoc signed. If Gatekeeper warns on first open, right-click `Antigravity Manager.app` → **Open**, or run:
> ```sh
> xattr -dr com.apple.quarantine "/Applications/Antigravity Manager.app"
> ```

---

## Supported Hosts

| Host | Target Runtime | Credential Store | Hot-Switch Behavior |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity Desktop (`2.x` Hub & `1.x`) | Slotted Keychain (`gemini/antigravity` & `gemini/antigravity-unified` + `~/.gemini/antigravity-unified-session`) & atomic SQLite `state.vscdb` | Writes fresh token with random 32-byte `writer_id`, syncs slot flag, restarts `language_server` past 2.x cooldown (clean restart fallback), isolates device fingerprint |
| **IDE** | Antigravity IDE | Atomic SQLite `state.vscdb` (Protobuf) | Preserves active IDE workspace with isolated device fingerprint |
| **ACP** | VS Code / Cursor ACP | `~/.gemini/antigravity-acp/acp_token.json` & Keychain | Updates credentials immediately without restarting the editor |
| **CLI** | `agy` (`1.5.30+`) | Slotted Keychain (`security -i` stdin pipe) & `~/.gemini/` fallback | Instant session switch with zero shell history leakage |

---

## Features

### Real-Time Dual-Pool Quota & Smart Pick
- **5h / 7d / Bottleneck Views**: Monitor **Gemini** and **Claude** remaining quotas with reset countdowns and switch display windows (`5h`, `7d`, or `min(5h, 7d)`) across the dashboard, account list, and system tray.
- **6 Scheduling Strategies**: Pick the best replacement automatically using **Max Quota**, **Expiring Soon**, **Tier First**, **Balanced LRU**, **Custom Priority (`P1–P100`)**, or **Random**, combined with `Balanced / Claude / Gemini` preference.
- **5h Low-Quota Alert HUD & Auto-Switch**: Adaptive background polling (`20s–45s`) watches active bound accounts against your threshold (`1%–50%`, default `2%`). When breached, a non-activating top alert HUD pops up with one-click hot-switch and cancellable countdown auto-switch.

### Slotted Keychain Hot-Switch & Pin Guard
- **Antigravity 2.41+ & `agy` 1.5.30+ Ready**: Syncs both Keychain slots and the `~/.gemini/antigravity-unified-session` marker file so `language_server` and `agy` always load the intended account on hot-switch.
- **Stays on Your Chosen Account (`keep_keychain_pinned`)**: Running `language_server` / `agy` sessions refresh their tokens roughly once per hour and write their own account back to Keychain. A lightweight 8-second watcher polls Keychain `cdat`/`mdat` timestamps without touching secrets:
  - Background token refresh (`mdat` changed) → immediately restores your pinned account without killing running sessions.
  - Deliberate manual sign-in (`cdat` changed) → follows the new account cleanly.
- **Pre-Switch Health & Ban Guard**: Ensures at least 10 minutes of token freshness before switching and probes the data plane to isolate banned, revoked, or validation-locked accounts automatically.

### Accounts Workbench, Privacy Masking & Tray Control Center
- **Master-Detail Accounts View**: Switch between table and card grid views, trigger single-host relay switches inline (`App` / `IDE` / `ACP` / `CLI`), tune priority/tags, manage isolated hardware fingerprints with history rollback, and import/export portable JSON backups.
- **Global Privacy Masking (`⇧⌘P` / `Ctrl+Shift+P`)**: Hides emails, names, initials, and device IDs everywhere in one click (main window, tray panel, HUD, toasts), with temporary per-account reveal inside the inspector.
- **Dynamic Tray Icon & Floating Panel**: Live dual-pool tray icon (`tiny-skia` on desktop, template `NSStatusItem` on Swift) with a floating quick-switch popover, per-host scope tabs, inline toast feedback, and compact today's telemetry.

### Zero-Proxy Local Telemetry & Retina Posters
- **Read-Only Local Analytics**: Parses `~/.gemini/antigravity` transcripts directly across **Today**, **7 Days**, **30 Days**, and **All Time** — no local proxy server, no MITM certificates, no data leaves your machine.
- **Interactive Charts & Export**: 24-hour 3-mode chart (Bars / Smooth Area Curve / Cache Stacked), Token Composition Donut (`Cache`, `Input`, `Output`, `Thinking`), recent-turn TPS & cache-hit trend curve, and 4-theme `1280×720@2x` (`2560×1440`) Retina PNG poster export.

### OAuth 2.0 & System Doctor
- **Flexible Account Onboarding**: One-click browser OAuth via an ephemeral `127.0.0.1` callback server (requesting full Antigravity/`agy` scopes with `prompt=consent select_account`), manual callback URL/code paste, or direct Refresh Token import (personal & enterprise GCP/Vertex).
- **System Doctor**: Inspects data directory permissions, local Hub fingerprint, live Keychain slot (`Consumer` vs `Unified`), all 4 host runtimes, and telemetry sources, with one-click diagnostic report copy.

---

## How Hot-Switching Works

Antigravity 2.x (`language_server --subclient_type hub`) and `agy` 1.5.30+ authenticate through a two-slot Keychain router (`slottedTokenStorage`) rather than `state.vscdb`:

```text
~/.gemini/antigravity-unified-session exists?
 ├── YES ──▶ Keychain: gemini / antigravity-unified   (Unified / Enterprise GCP)
 └── NO  ──▶ Keychain: gemini / antigravity           (Consumer personal Google)
```

When you switch accounts:
1. **Token Freshness & Health**: Refreshes the OAuth token if less than 10 minutes remain and verifies the account is not banned or revoked.
2. **Zero-Prompt Slotted Write**: Encodes the payload in `go-keyring-base64:` format with a fresh 32-byte random `writer_id` and updates Keychain in place via `/usr/bin/security -i` (`add-generic-password -U`, no `-A` flag, no preemptive delete — matching `go-keyring` so macOS never prompts for Keychain access). On Windows and Linux, uses the native OS keyring via `keyring`.
3. **Slot Synchronization**: Creates or removes `~/.gemini/antigravity-unified-session`, clears the inactive Keychain slot and stale `~/.gemini/jetski-standalone-oauth-token*` fallback files, and injects `state.vscdb` / device fingerprint for desktop hosts that use it.
4. **Hot Reload & Pin Guard**: Restarts `language_server` past Antigravity 2.x's cooldown (falling back to a clean restart if needed) and records the pinned account for the background `cdat`/`mdat` watcher.

---

## `agm` CLI

Every release ships the standalone cross-platform `agm` binary with global `--json` and `--masked` flags:

```sh
# Environment & status
agm --masked status
agm --masked doctor

# Account management
agm --masked accounts list
agm accounts add-token "1//refresh-token..." [--enterprise] [--tags work,pro]
agm accounts unblock <id-or-email>
agm accounts delete <id-or-email>

# Quota, ban probe & switching
agm refresh --all
agm probe-ban --all
agm switch <id-or-email> --target app          # targets: app | ide | acp | cli | all
agm smart-switch --target app --strategy max-quota --pool balanced

# Read-only telemetry & portable backups
agm telemetry --range today                    # ranges: today | 7d | 30d | all
agm backup export ./accounts-backup.json
agm backup import ./accounts-backup.json
```

---

## Keyboard Shortcuts

| Scope | macOS | Windows / Linux | Action |
| :--- | :---: | :---: | :--- |
| **System Global** | `⇧⌘P` | `Ctrl+Shift+P` | Toggle global privacy masking |
| **System Global** | `⇧⌘S` | `Ctrl+Shift+S` | Smart switch all hosts |
| **Main Window** | `⌘1`–`⌘4` | `Ctrl+1`–`4` | Switch Dashboard / Accounts / Telemetry / Settings |
| **Main Window** | `⌘R` / `⌘N` / `⌘,` | `Ctrl+R` / `Ctrl+N` / `Ctrl+,` | Refresh all quotas / Add account / Open Settings |
| **Main Window** | `Esc` | `Esc` | Dismiss inspector, modal, or popover |

---

## Build from Source

### Rust + Tauri v2 Desktop App & `agm` CLI (macOS / Windows / Linux)

Requires **Rust (stable)**, **Node.js 20+**, and **pnpm**. On Linux (Debian/Ubuntu), install Tauri system packages first:

```sh
sudo apt-get install -y build-essential libssl-dev libwebkit2gtk-4.1-dev \
  libayatana-appindicator3-dev librsvg2-dev patchelf libsecret-1-dev libxdo-dev
```

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# Run all workspace unit & integration tests
cargo test --manifest-path rust/Cargo.toml --workspace

# Start Tauri v2 desktop app in dev mode
cd rust/apps/desktop && pnpm install && cd ../..
./rust/scripts/dev.sh

# Test and build Release CLI + native installer for your current OS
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
<summary><strong>Repository Layout & Local Storage</strong></summary>

| Path | Description |
| :--- | :--- |
| `rust/crates/agm-domain` | Pure domain models & algorithms (`ProtobufWire`, `QuotaParser`, `SmartPickEngine`, `LowQuotaMonitor`, `AccountPrivacyMask`, `DeviceFingerprintGenerator`, `TelemetryParser`) |
| `rust/crates/agm-infra` | Atomic `AccountStore`, SQLite `state.vscdb` injector, Google OAuth 2.0 loopback server, CloudCode quota/ban client, read-only JSONL telemetry repo, cross-platform `SystemEnvironment` & Keychain adapter |
| `rust/crates/agm-core` | `AccountService`, `QuotaService`, slotted Keychain `HostSwitchService`, `TelemetryService`, and integration tests |
| `rust/crates/agm-cli` | Standalone `agm` CLI (`--json`, `--masked`) |
| `rust/apps/desktop` | Tauri v2 + React 19 + TypeScript + Tailwind CSS v4 desktop UI, `tiny-skia` tray icon, Keychain pin watcher, and top alert HUD |
| `Packages/AntigravityCore` | Native Swift 6 core package (`AntigravityDomain`, `AntigravityInfra`, `AntigravityCore`) |
| `App/` | Native macOS 26 AppKit/SwiftUI app, floating Menu Bar glass panel, and Notch Dynamic Island HUD |
| `.github/workflows/rust-release.yml` | Cross-platform CI test, build & automated GitHub Release upload for macOS, Windows, and Linux |

**Local Privacy Storage**: All saved accounts, configs, and device fingerprint snapshots are stored atomically in `~/.antigravity_manager_swift/` (`0700` directory, `0600` files), shared identically by the Rust and Swift editions and fully isolated from `~/.antigravity_tools/`.

</details>

---

## Credits

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — Protocol parsing, dual-pool quota model, and backup format compatibility
- **[missuo/agyx](https://github.com/missuo/agyx)** — Zero-prompt `/usr/bin/security -i` Keychain slot access, `writer_id` external sync, and `cdat`/`mdat` pin-watcher architecture
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG visual direction and README structure
- **ClaudeBar** — Floating menu bar control center inspiration

## License

Released under the **MIT License**.

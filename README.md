<div align="center">

<img src="./App/Assets.xcassets/HostIconApp.imageset/HostIconApp@2x.png" width="104" height="104" alt="Antigravity Manager App Icon" />

# Antigravity Manager

**Native macOS 26 Multi-Account Quota Cockpit, Four-Host Hot Switcher & Zero-Proxy Telemetry Hub**

<p>
  <strong>English</strong> &nbsp;·&nbsp; <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <a href="https://github.com/zxfccmm4/AntigravityManager/releases/latest"><img src="https://img.shields.io/github/v/release/zxfccmm4/AntigravityManager?style=flat-square&color=007AFF&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2026.0%2B%20%7C%20Apple%20Silicon-1C1C1E?style=flat-square" alt="Platform" />
  <img src="https://img.shields.io/badge/Swift-6.2%20Strict%20Concurrency-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/Third--Party%20Deps-0-34C759?style=flat-square" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" />
</p>

<p>
  <a href="#highlights">Highlights</a> &nbsp;·&nbsp;
  <a href="#supported-hosts">Supported Hosts</a> &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="#build-from-source">Build</a> &nbsp;·&nbsp;
  <a href="./CHANGELOG.md">Changelog</a>
</p>

</div>

---

Antigravity Manager is a **100% native SwiftUI, AppKit, and Swift 6** desktop workspace built for **macOS 26+** with **zero third-party dependencies** — combining real-time Gemini & Claude 5h/7d dual-pool quota monitoring, hot-switching across four local hosts, global one-click privacy masking (`⇧⌘P`), a ClaudeBar-inspired floating Menu Bar control center, and zero-proxy animated local telemetry with 2x Retina poster export.

> [!NOTE]
> **Upstream Inspiration**: Inspired by the core protocol parsing and dual-pool quota model of **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)**, completely rewritten from scratch in native Swift 6 (`complete` strict concurrency) and macOS 26 Apple HIG with isolated local credential storage (`~/.antigravity_manager_swift/`, `0700 / 0600`).

---

## Supported Hosts

| Host | Target Application / Runtime | Credential Injection | Hot-Switch & Isolation |
| :--- | :--- | :--- | :--- |
| **App** | Antigravity Desktop | `state.vscdb` (atomic SQLite + Protobuf) | Restarts `language_server` past 2.x cooldown (clean restart fallback) · Device fingerprint isolation |
| **IDE** | Antigravity IDE | `state.vscdb` (atomic SQLite + Protobuf) | Preserves active IDE workspace on hot-switch · Device fingerprint isolation |
| **ACP** | VS Code / Cursor ACP Plugin | Local auth config sync | Instant credential update without restarting the editor |
| **CLI** | `agy` CLI | macOS Keychain (`security -i` stdin pipe) | Immediate CLI session switch with zero shell history exposure |

---

## Highlights

### 1. Overview Cockpit, Animated Gauges & Smart Pick
- **Live Toolbar Capsule & Split-Host Awareness**: Centered Liquid Glass toolbar pill shows live running state, active account, and Gemini/Claude percentages, automatically detects split-host bindings across `App / IDE / ACP / CLI`, and opens an inline per-host quick-dispatch popover.
- **Animated Hairline KPI Strip**: Four-column monospaced KPI band featuring animated circular quota rings (`Healthy Accounts`, `Gemini Avg`, `Claude Avg`) and a live animated 24-hour wave sparkline (`Today Tokens`).
- **Dual-Track Readouts, 6 Smart Pick Strategies & 5h Low-Quota Guard**: Displays 5h and 7d remaining windows with precise low-percentage readouts (`0.1%` / `满额`) and recommends optimal candidates using **Max Quota**, **Expiring Soon**, **Tier First**, **Balanced LRU**, **Custom Priority**, or **Random** combined with `Balanced / Claude / Gemini` pool preference. Adaptive active-account polling (**20s–45s**) continuously monitors bound accounts' **Gemini 5h** and **Claude 5h** quotas against a configurable threshold (default `2%`, customizable `1%–50%`): when reached, a native **macOS Notch Dynamic Island HUD** blooms out of the MacBook notch (or falls back to the Menu Bar panel) with one-click hot-switch and optional countdown auto-switch (`5–30s`, cancellable before switching).

### 2. Accounts Master-Detail Workbench & Global Privacy Masking (`⇧⌘P`)
- **High-Density List & Card Grid + Docked Inspector**: Switch smoothly between tabular list and card grid views. Clicking any row opens the right-hand `AccountInspectorView` in place (auto-collapsing the sidebar on narrow `960×640` windows) to inspect per-model quotas, tune `P1–P100` priority and tags, generate/rollback isolated hardware fingerprints, or run data-plane ban probes.
- **Inline 4-Host Relay Switching**: Every row embeds crisp real macOS app icons for `App`, `IDE`, `ACP`, and `CLI` — click any icon (or press `⌥1–⌥4` / `⌥0`) to hot-switch a single host with haptic feedback while automatically guarding restricted accounts and uninstalled hosts.
- **Unified Global Privacy Masking (`⇧⌘P`)**: Toggle masking from the toolbar, Accounts bar, Menu Bar panel, Settings, or `⇧⌘P` to hide account emails, display names, avatar initials, and hardware fingerprint IDs consistently across the main window, sidebar, dispatch menus, toasts, and Menu Bar. The inspector supports per-account temporary reveal without unmasking the rest of the screen.

### 3. MacBook Notch Dynamic Island HUD & ClaudeBar-Inspired Menu Bar
- **Native macOS Notch Alert HUD**: Reads physical display notch geometry via `NSScreen.safeAreaInsets` and `auxiliaryTopLeft/RightArea` to bloom smoothly out of the MacBook camera notch (or top-center pill on non-notch screens) as a non-activating, full-screen-compatible floating island with single-click interactive confirm/cancel controls, live countdown bar, and compact completion feedback pill.
- **Retina Monochrome Status Bar Icon**: Dynamically renders a template brand mark paired with stacked Gemini/Claude micro-gauge bars and a `12pt` monospaced bottleneck readout (`min(Gemini, Claude)`, switching to `G 0.1%` / `C 1.5%` under `20%`) that adapts natively to macOS Light/Dark wallpaper vibrancy.
- **Borderless Floating Glass Panel (Left Click)**: `400pt`-wide adaptive `MenuBarPanel` with a unified host + telemetry pill strip (`⌘0–⌘5`), synced privacy-masked active account banner with one-click Smart Switch, synchronized **5h low-quota alert card** (auto-pop fallback when Notch HUD is off), 2×2 Bento quota cards, single-scroll quick-switch list, and an animated 24h golden telemetry chart.
- **Native Layered `NSMenu` (Right Click)**: Features `sectionHeader` dividers, two-line quota subtitles, a privacy masking toggle, and per-host switching submenus.

### 4. Zero-Proxy Animated Telemetry & 2x Retina Posters
- **Read-Only Local Log Analytics**: Inspects local conversation logs directly with **no local HTTP proxy and zero network interception** across `Today`, `7 Days`, `30 Days`, and `All Time`.
- **Interactive Animated Charts**:
  - **24-Hour 3-Mode Chart**: Switch smoothly between **Staggered Wave Bars** (peak beacon + floating hover callout), **Smooth Bezier Area Curve** (animated stroke draw-in + continuous hover scrubber), and **Cache vs. Fresh Stacked Bars**.
  - **Token Composition Donut & Throughput Curve**: Animated multi-segment donut ring (`Cache`, `Input`, `Output`, `Thinking`) with hover expansion and rolling center metrics, paired with a recent-turns **TPS / Cache Hit** spline curve with average benchmark line.
- **4-Theme Retina Poster Export**: One-click export (`Daylight`, `Obsidian`, `Graphite`, `Midnight`) to clipboard and PNG at `1280×720@2x` (`2560×1440`).

### 5. Google OAuth 2.0, Settings, Doctor & Tamio-Style About
- **Multi-Mode OAuth & Portable Backups**: Built-in `Network.framework` ephemeral loopback callback server for one-click browser OAuth, plus manual redirect URL/code and direct Refresh Token import (supporting standard personal and enterprise GCP/Vertex profiles). Portable JSON backup import/export stays compatible with upstream `Antigravity-Manager` backups.
- **Polished Settings & System Doctor**: Grouped Apple HIG sections with uniform `30pt` tinted `AppleFeatureBadge` squircle icons, live privacy mask preview, polling interval & default Smart Pick configuration, **5h low-quota threshold (`1%–50%`), countdown auto-switch & one-click alert preview**, custom host path overrides (including `agy` CLI), and a Doctor tab with a top health summary banner and one-click report copy.
- **Interactive About Screen**: Modeled after Tamio's Apple-native About screen with an ambient-glow interactive App Icon, copyable version capsule, What's New sheet, live 4-host runtime matrix, expandable Core Capabilities, Privacy Commitments, MIT License sheet, and interactive footer.

---

## Keyboard Shortcuts

| Scope | Shortcut | Action |
| :--- | :---: | :--- |
| **Global** | `⌘1` / `⌘2` / `⌘3` / `⌘4` | Switch between Overview / Accounts / Telemetry / Settings |
| **Global** | `⇧⌘S` | One-click Smart Switch across all hosts |
| **Global** | `⇧⌘P` | Toggle Global Account Privacy Masking |
| **Global** | `⌘R` / `⌘N` / `⌘,` | Refresh all quotas / Add Google account / Open Settings |
| **Accounts** | `↑` / `↓` / `Space` / `↩` / `Esc` | Navigate rows / Toggle inspector / Collapse inspector or clear filter |
| **Accounts** | `⌥1–⌥4` / `⌥0` / `⌥R` | Hot-switch focused account to `App` / `IDE` / `ACP` / `CLI` / `All` / Refresh |
| **Menu Bar** | `⌘0–⌘5` | Switch panel tabs (`All` / `App` / `IDE` / `ACP` / `CLI` / `Telemetry`) |

---

## Install

Prebuilt Apple Silicon disk images are published on **[GitHub Releases](https://github.com/zxfccmm4/AntigravityManager/releases/latest)**:

| Platform | Package | Installation |
| :--- | :--- | :--- |
| **macOS 26.0+ (`arm64`)** | `AntigravityManager-<tag>-arm64.dmg` | Open the DMG and drag `AntigravityManager.app` into `/Applications`. |

> [!TIP]
> Releases are signed ad hoc. On first launch, right-click `AntigravityManager.app` → **Open**, or clear the quarantine flag in Terminal:
> ```sh
> xattr -dr com.apple.quarantine /Applications/AntigravityManager.app
> ```

---

## Build from Source

Requires **macOS 26.0+**, **Xcode 26+** (`Swift 6.2`), and optionally **XcodeGen** (`brew install xcodegen`).

```sh
git clone https://github.com/zxfccmm4/AntigravityManager.git
cd AntigravityManager

# 1. Run Swift 6 core unit tests
swift test --package-path Packages/AntigravityCore

# 2. Generate project, build Debug, and launch
./scripts/run.sh

# 3. Build Release, verify signature, and package Retina DMG into dist/
./scripts/package-dmg.sh
```

After editing `project.yml` or adding source files, run `xcodegen generate` to update `AntigravityManager.xcodeproj`.

<details>
<summary><strong>Repository Layout & Local Privacy Storage</strong></summary>

| Path | Description |
| :--- | :--- |
| `project.yml` | XcodeGen specification targeting native macOS 26 (`SWIFT_STRICT_CONCURRENCY: complete`) |
| `Packages/AntigravityCore` | Three-layer SwiftPM core (`AntigravityDomain`, `AntigravityInfra`, `AntigravityCore`) with zero third-party dependencies |
| `App/Application` | `AntigravityManagerApp`, `MacAppDelegate`, `@Observable AppStore`, `MainWindowView` |
| `App/DesignSystem` | Native macOS 26 semantic tokens, `AppleFeatureBadge`, animated quota rings/sparklines, cached real host icons |
| `App/Features/Dashboard` | Hairline KPI gauges, active dual-track spotlight, Smart Pick panel, and 4 local host tiles |
| `App/Features/Accounts` | Master-Detail list/grid, inline 4-host relay strip, docked `AccountInspectorView`, OAuth `AddAccountSheet` |
| `App/Features/Telemetry` | 3-mode animated 24h chart, Token Donut, Throughput Trend curve, 4-tab breakdown, 2x Retina poster exporter |
| `App/Features/Settings` | Unified grouped Settings, Doctor Diagnostics summary, and Tamio-inspired About view |
| `App/Features/MenuBar` | Composite template `NSStatusItem`, borderless floating `MenuBarPanel`, Bento cards, native right-click `NSMenu` |
| `App/Features/Notch` | Physical notch geometry detection, concave-ear `NotchIslandShape`, and non-activating Dynamic Island alert HUD |
| `scripts/` | `run.sh` (Debug build & launch) and `package-dmg.sh` (Release build, signature verify, Retina DMG packaging) |

All local credentials, configs, and fingerprint snapshots live exclusively in `~/.antigravity_manager_swift/` (`0700` directory, `0600` atomic file replacement), completely isolated from `~/.antigravity_tools/`.

</details>

---

## Credits & Inspiration

- **[lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)** — Core protocol parsing, dual-pool quota model, and backup format compatibility
- **[zxfccmm4/tamio](https://github.com/zxfccmm4/tamio)** — Apple HIG Settings badges, interactive About screen structure, and README layout inspiration
- **ClaudeBar** — Floating Menu Bar control center and Bento card aesthetic inspiration

## License

Released under the **MIT License**.

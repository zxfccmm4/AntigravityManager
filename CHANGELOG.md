# Changelog

All notable changes to **Antigravity Manager** are documented in this file.

## 2.6.1 - 2026-12-19

### Fixes
- **Per-Model Quota Breakdown & Active `quota_groups` Ordering**: Added `buildModelQuotaBreakdown` to filter `tab_*`, `*-disabled`, and unnamed internal routing aliases (`-tiered` / `-sonar`), deduplicate reasoning-tier variants (`(XHigh|High|Medium|Low)`) by model family (using minimum percentage and earliest reset time), and order active models dynamically from `quota_groups[].description` without the fixed `.slice(0, 8)` cutoff; legacy and auxiliary models (e.g. `Gemini 3.5 Flash Lite`) are now collapsed under an expand toggle. Also widened model bar color matching to include `gpt`.
- **Disabled Model Filtering in Quota Parser**: Skipped `*-disabled` entries and entries flagged `disabled` / `isDisabled` / `is_disabled` when parsing `fetchAvailableModels` dictionaries so accounts without access to a model no longer report phantom `100%` quota rows.

## 2.6.0 - 2026-12-19

### Features
- **13 Dynamic `tiny-skia` Menu Bar Icon Styles & Visual Picker**: Implemented 13 distinct tray icon renderers (`Dual Bars`, `Color Spectrum`, `Color Pills`, `Dual Percent` with `G{g} C{c}` title, `Battery Capsule`, `Segmented Blocks`, `Dual Rings`, `Vertical Columns`, `Dual-Window Matrix`, `Multi-Account Strip`, `Fleet Overview`, `Ring Only`, and `Minimal Icon`) matched 1:1 with a `6 + 7` live preview picker in Settings.
- **Redesigned Tray Control Center Popover**: Replaced the translucent popover background with an edge-to-edge opaque shell aligned to macOS's `10pt` window corner mask (fixing WKWebView background text bleed-through and outer border gaps), redesigned **Today's Telemetry** with a 24h interactive bar histogram, Token composition bar, top-3 model share bars, and top-4 frequent tool chips, and improved **Quick Switch** hierarchy and contrast.
- **macOS Dock Auto-Hide & Continuous Squircle Icons**: Automatically hides the app from the macOS Dock (`ActivationPolicy::Accessory`) when closing the main window in menu bar resident mode and restores it on reopen (`ActivationPolicy::Regular`); regenerated rounded squircle `.icns` / `.ico` / `.png` app icons.
- **Unified UI Polish**: Standardized typography, status dots, punctuation, and contrast across Dashboard, Accounts, Telemetry, Settings, Tray Panel, and Alert HUD.

### Fixes
- **Antigravity `2.42+` `aicode` Scope Probing, `gcp` `auth_method` & Keychain Tombstones**: Probed legacy accounts missing `https://www.googleapis.com/auth/aicode`, stopped hardcoding `"auth_method": "consumer"` for Unified/Enterprise GCP accounts (now `"gcp"`), parsed `has_token` and `aicode_scope_sign_out_attempted` from Keychain slots so tombstones are not masked by stale `state.vscdb` / `index.json`, and surfaced a warning toast on `aicode` sign-out tombstones.
- **Release Workflow Matrix**: Fixed invalid job-level matrix expression in `.github/workflows/rust-release.yml` so cross-platform macOS, Windows, and Linux builds run cleanly.

### Refactor
- **Rust-Only Root Workspace**: Removed the legacy macOS Swift edition and promoted the cross-platform Rust + Tauri v2 workspace to the repository root while preserving `~/.antigravity_manager_swift/` disk compatibility.

### Documentation
- **Bilingual README Refresh**: Rewrote and updated `README.md` and `README.zh-CN.md` with host matrix, hot-switch architecture, 13 tray icon styles, popover redesign, Dock auto-hide, and `aicode` scope handling.

## 2.5.0 - 2026-12-17

### Features
- **Cross-Platform Rust + Tauri v2 Desktop App & Standalone `agm` CLI**: Added a full cross-platform Rust workspace (`agm-domain`, `agm-infra`, `agm-core`, `agm-cli`) and Tauri v2 + React 19 desktop app for **macOS / Windows / Linux**, 100% disk-compatible with `~/.antigravity_manager_swift/` (`0700 / 0600` atomic writes). Includes dynamic `tiny-skia` tray icons, floating tray quick-switch panel with inline toast feedback, top low-quota alert HUD, 24h 3-mode interactive telemetry charts with 2x Retina PNG poster export, and a standalone `agm` CLI supporting `--json` and `--masked`.
- **Slotted Keychain Switching & Background Pin Watcher (`missuo/agyx`-Aligned)**: Implemented full `slottedTokenStorage` support for Antigravity 2.41+ (`language_server`) and `agy` 1.5.30+, routing consumer accounts to `gemini/antigravity` (removing `~/.gemini/antigravity-unified-session` and stale `antigravity-unified` / fallback files) and Unified / Enterprise GCP accounts to `gemini/antigravity-unified` (`"unified": true`). Added `keep_keychain_pinned` (default enabled) with an 8-second `cdat`/`mdat` metadata watcher that restores the pinned account if a running session's background token refresh overwrites Keychain while following deliberate manual sign-ins.
- **Configurable Quota Display Window (`5h` / `7d` / `Bottleneck`) & macOS Swift UI Redesign**: Added persistent `quota_display_window` selection across Dashboard, Accounts, Menu Bar / Tray icon, and Settings; redesigned the native macOS Swift interface with an AppKit-hosted window/panel architecture and synchronized slotted Keychain switching in `Packages/AntigravityCore`.

### Fixes
- **Hot-Switch Reliability on Antigravity 2.41+ & `agy` 1.5.30+**: Fixed hot-switching silently sticking to the previous account when `~/.gemini/antigravity-unified-session` existed; switched macOS Keychain writes to in-place `/usr/bin/security -i` without preemptive delete or `-A` (eliminating ACL prompts and preserving `cdat` stamps), added 32-byte random `writer_id` generation, propagated Keychain write errors instead of swallowing them, and ensured at least 10 minutes of access-token freshness before writing a slot.
- **Active Host Detection, Single-Host Smart Switch & OAuth Scopes**: Updated `detect_active_hosts` and System Doctor to read the active Keychain slot directly (falling back to `state.vscdb` / `google_accounts.json`); fixed single-host `smart_switch` excluding accounts bound to unrelated hosts; expanded OAuth scopes to match `agy` (`openid`, `email`, `profile`, `cloud-platform`, `aicode`, `cclog`, `experimentsandconfigs`) with `prompt=consent select_account`; surfaced toast notifications and live switching state inside the tray panel.

## 2.4.0 - 2026-12-08

### Features
- **Native macOS Notch Dynamic Island Alert HUD**: Added `NotchAlertController`, `NotchGeometry`, and concave-ear `NotchIslandShape` that align natively with the MacBook physical camera notch (falling back to a centered top pill on non-notch displays). When a bound account's 5h quota reaches the configured threshold, a non-activating full-screen-compatible island blooms smoothly out of the notch with single-click confirm/cancel buttons, flanking status wings, privacy-aware account transition strip, live draining countdown progress bar, compact completion feedback pill, and a `notch_alert_enabled` toggle in Settings.

### Fixes
- **Quota Parsing & Proto3 Zero-Value Accuracy**: Fixed proto3 omitted `remainingFraction` (`0.0`) being misparsed as `100%` when `resetTime` is present; preserved fractional precision below `10%` (`0.1%` / `1.5%`); excluded internal `tab_*` models and switched fallback pool aggregation to bottleneck `min()`; stopped fabricating rolling 5h countdowns on untouched `100%` buckets (displaying `满额` instead).
- **Upstream Fetch Reliability & 401 Refresh-Retry**: Added `cloudcode-pa.googleapis.com` as the third fallback endpoint, added a 350ms transient retry for `retrieveUserQuotaSummary` so `quotaGroups` are not dropped, and force-refreshed expired tokens once on HTTP 401 before disabling an account.
- **Adaptive Active-Account Polling & Bottleneck Readout**: Added an adaptive background monitor (`20s` when near threshold, `45s` while hosts run, `120s` idle) that continuously tracks active bound accounts and expired reset windows, updated breach matching to `<= threshold` (requiring replacement candidates `> threshold`), and switched the Menu Bar percentage from `(G + C) / 2` average to bottleneck `min(G, C)` (with explicit `G` / `C` tags below `20%`).

## 2.3.0 - 2026-12-08

### Features
- **5-Hour Low-Quota Alert & Countdown Auto-Switch**: Added `LowQuotaMonitor` and configurable `low_quota_alert_enabled`, `auto_switch_threshold_percent` (default `2%`, adjustable `1%–50%`), `auto_switch_on_depleted`, and `low_quota_auto_switch_delay_seconds` (`5–30s`). When either Gemini 5h or Claude 5h on an active bound account drops below the threshold, the Menu Bar panel automatically pops out with a confirmation prompt card (and a synchronized banner in the main window) offering immediate hot-switch, cancellation with per-window deduplication, or countdown-based automatic switching, plus a one-click preview trigger in Settings.

### Documentation
- **Tamio-Style Bilingual README**: Redesigned `README.md` (English) and added `README.zh-CN.md` (Simplified Chinese) with centered app icon hero, dynamic Release badge, host matrix, shortcut summary, and collapsible repository layout.

## 2.2.0 - 2026-12-08

### Features
- **Global Account Privacy Masking (`⇧⌘P`)**: Added persistent `mask_account_info` configuration with legacy `config.json` decoding compatibility and unified masking across the main toolbar, dispatch popovers, sidebar, dashboard, account table/grid/inspector (with per-account temporary reveal), toast notifications, menu bar panel, and right-click `NSMenu`.
- **Animated Telemetry & Dashboard Charts**: Upgraded the 24h telemetry chart with three animated interactive modes (staggered spring bars, smooth Bezier area curve with continuous hover scrubbing, and cache-vs-fresh stacked bars), added an interactive Token Composition Donut chart and Recent Throughput/Cache Trend curve, and added animated quota rings and a 24h wave sparkline to the Dashboard KPI strip and Menu Bar chart.
- **Settings, Diagnostics & Tamio-Inspired About Screen**: Rebuilt Settings with unified `AppleFeatureBadge` grouped cards, live privacy mask preview, default Smart Pick strategy/pool controls, CLI path override, and a Doctor health summary banner; redesigned About with an interactive glowing App Icon header, copyable version pill, What's New sheet, expandable Core Capabilities, Privacy Commitments, MIT License sheet, and interactive footer.

## 2.1.0 - 2026-12-07

### Features
- **ClaudeBar-Inspired Menu Bar Panel**: Replaced `NSPopover` with a borderless floating `MenuBarPanel` (`400pt` wide) featuring adaptive Dark/Light atmospheric gradients, a unified host + telemetry pill strip (`⌘0–⌘5`), an active account banner with persistent email privacy masking and one-click Smart Switch, a 2×2 Bento quota grid (Gemini/Claude 5h & 7d), a single-scroll quick-switch account list, an interactive 24h golden telemetry chart, and inline toast feedback.

### Fixes
- **Hot-Switch & Desktop Restart Reliability**: Extended `language_server` respawn polling past Antigravity 2.x's `2000ms` cooldown (`6000ms` window) so hot-switching completes via native reload without killing the host app; redesigned fallback/force restarts to gracefully quit via `NSRunningApplication`, escalate stubborn processes with `forceTerminate`/`SIGKILL` until zero processes remain, write `state.vscdb` inside an atomic SQLite transaction, and verify application relaunch.
- **Process Detection Precision**: Tightened desktop host and `agy` CLI process matching patterns to avoid false positives from helper flags.

## 2.0.0 - 2026-12-01

### Breaking Changes
- Migrated from Mac Catalyst + UIKit bridge to a pure native **macOS 26.0+** SwiftUI application (`arm64` / macOS 26 SDK, zero third-party dependencies).

### Features
- **Modular Swift 6 Core (`AntigravityCore`)**: Split core logic into `AntigravityDomain`, `AntigravityInfra`, and `AntigravityCore` with Swift 6 strict concurrency (`complete`), actor-isolated storage/telemetry/OAuth callback server, and non-blocking async host switching.
- **Apple macOS 26 HIG Interface**: Rebuilt all surfaces using native macOS semantic colors, `NavigationSplitView`, native segmented `Picker`, `.borderedProminent` / `.bordered` controls, unified toolbar live status capsule (with split-host binding awareness), and quiet window footer status bar.
- **Overview Cockpit**: Added frameless 4-column hairline KPI strip, asymmetric active-account dual-track quota readout (Gemini 5h/7d & Claude 5h/7d), Smart Pick dispatch panel with single-host menu, and 4 compact local host tiles (`App` / `IDE` / `ACP` / `CLI`).
- **Accounts Master-Detail Workbench**: Rebuilt account management with high-density table + clean grid views, docked right-side `AccountInspectorView` (narrow-window auto-collapse), inline 4-host real-icon relay switching with haptic feedback, and conflict-free keyboard shortcuts (`↑↓`, `Space` / `↩`, `⌥1–⌥4`, `⌥0`, `⌥R`, `Esc`).
- **Native Menu Bar Control Center**: Added Retina monochrome composite template status bar icon (brand glyph + Gemini/Claude dual micro-bar gauge + `12pt` tabular percentage), `344pt` Apple Control Center popover with adaptive height, and native right-click `NSMenu` with `sectionHeader`, two-line `subtitle`, and per-host submenus.
- **Telemetry & Retina Poster Export**: Rebuilt 24h peak-highlighted bar chart, 4-perspective breakdown tables, and 4 themes of `1280×720@2x` (`2560×1440`) Retina PNG share posters.
- **Settings & About**: Added 3-tab Settings (`General` / `System Diagnostics` / `About`) with custom host path overrides, JSON backup import/export, Doctor probes, and one-click environment diagnostics copy.

### Performance
- Eliminated 120Hz full-window backdrop redraws and stacked scroll-list live blur, cached resolved macOS app icons in memory, replaced `GeometryReader` progress bars with lightweight vector `Shape`, and cached active host lookups in `AppStore`.

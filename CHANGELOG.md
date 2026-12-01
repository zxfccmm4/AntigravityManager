# Changelog

All notable changes to **Antigravity Manager** are documented in this file.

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

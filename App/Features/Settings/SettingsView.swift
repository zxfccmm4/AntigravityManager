import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let isStandaloneWindow: Bool

    @State private var copiedDiagnosticsReport = false

    private var hasCustomHostPaths: Bool {
        let p = store.config.customPaths
        return !(p.appStorageDir?.isEmpty ?? true)
            || !(p.ideStorageDir?.isEmpty ?? true)
            || !(p.acpDir?.isEmpty ?? true)
            || !(p.agyCliPath?.isEmpty ?? true)
    }

    var body: some View {
        @Bindable var bindableStore = store

        ZStack {
            if isStandaloneWindow {
                PrecisionCanvasBackdrop()
            }

            VStack(spacing: 0) {
                topTabHeader(selection: $bindableStore.selectedSettingsTab)
                HairlineDivider()

                Group {
                    switch store.selectedSettingsTab {
                    case .general:
                        generalScrollView
                    case .diagnostics:
                        diagnosticsScrollView
                    case .about:
                        AboutSettingsView()
                    }
                }
                .id(store.selectedSettingsTab)
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: store.selectedSettingsTab)
            }
        }
        .navigationTitle("设置与诊断")
        .task(id: store.selectedSettingsTab) {
            if store.selectedSettingsTab == .diagnostics && store.diagnostics.isEmpty {
                await store.runDiagnostics()
            }
        }
        .task(id: copiedDiagnosticsReport) {
            guard copiedDiagnosticsReport else { return }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                copiedDiagnosticsReport = false
            }
        }
    }

    // MARK: - Top Tab Bar Header

    private func topTabHeader(selection: Binding<SettingsTab>) -> some View {
        HStack(spacing: 12) {
            Picker("", selection: selection) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.symbolName).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)

            Spacer(minLength: 8)

            switch store.selectedSettingsTab {
            case .general:
                if store.isAccountMasked {
                    Button {
                        store.toggleAccountMasking()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "eye.slash.fill")
                                .font(.caption2.weight(.semibold))
                            Text("隐私打码已开启")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(Color.purple)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.purple.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("点击关闭账号隐私打码 (⇧⌘P)")
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

            case .diagnostics:
                HStack(spacing: 8) {
                    if !store.diagnostics.isEmpty {
                        Button {
                            copyDiagnosticsReport()
                        } label: {
                            Label(
                                copiedDiagnosticsReport ? "已复制" : "复制报告",
                                systemImage: copiedDiagnosticsReport ? "checkmark.circle.fill" : "doc.on.doc"
                            )
                            .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        Task { await store.runDiagnostics() }
                    } label: {
                        Label("重新诊断", systemImage: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: store.isRunningDiagnostics)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(store.isRunningDiagnostics)
                }

            case .about:
                let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.1.0"
                Text("v\(version)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AppleTokens.elevatedSurface, in: Capsule())
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.isAccountMasked)
    }

    // MARK: - Tab 1: General Settings (Unified Apple HIG Grouped Cards)

    private var generalScrollView: some View {
        ScrollView {
            VStack(spacing: 18) {
                appearanceAndPrivacySection
                    .staggeredEntrance(index: 0)

                quotaAndSwitchSection
                    .staggeredEntrance(index: 1)

                lowQuotaGuardSection
                    .staggeredEntrance(index: 2)

                hostPathsSection
                    .staggeredEntrance(index: 3)

                storageAndBackupSection
                    .staggeredEntrance(index: 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 32)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    private var appearanceAndPrivacySection: some View {
        SettingsGroupedSection(
            title: "外观与隐私",
            footer: "开启隐私打码后，主窗口、侧边栏、账号检查器、轻提示与菜单栏将统一隐藏邮箱、昵称及设备指纹（快捷键 ⇧⌘P）。"
        ) {
            settingsControlRow(
                icon: "circle.lefthalf.filled",
                tint: .indigo,
                title: "外观主题",
                subtitle: "跟随 macOS 系统外观或固定浅色 / 深色模式"
            ) {
                Picker("", selection: Binding(
                    get: { store.config.theme },
                    set: { val in store.updateConfig { $0.theme = val } }
                )) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
            }

            insetRowDivider

            settingsControlRow(
                icon: store.isAccountMasked ? "eye.slash.fill" : "eye.fill",
                tint: .purple,
                title: "账号信息隐私打码",
                subtitle: "适合录屏、截图或演示时隐藏账号敏感信息"
            ) {
                HStack(spacing: 10) {
                    let sampleEmail = store.primaryActiveAccount?.email ?? "steve.chou@gmail.com"
                    Text(AccountPrivacyMask.maskEmail(sampleEmail, masked: store.isAccountMasked))
                        .font(.caption.weight(.medium).monospaced())
                        .foregroundStyle(store.isAccountMasked ? Color.purple : Color.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            (store.isAccountMasked ? Color.purple.opacity(colorScheme == .dark ? 0.18 : 0.10) : AppleTokens.elevatedSurface),
                            in: Capsule()
                        )
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 168, alignment: .trailing)
                        .contentTransition(.opacity)

                    Toggle("", isOn: Binding(
                        get: { store.config.maskAccountInfo },
                        set: { val in store.updateConfig { $0.maskAccountInfo = val } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }

            insetRowDivider

            settingsControlRow(
                icon: "menubar.rectangle",
                tint: .blue,
                title: "macOS 菜单栏常驻控制中心",
                subtitle: "状态栏实时监控双池余量，左键悬浮面板、右键分层切号"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.menuBarEnabled },
                    set: { val in store.updateConfig { $0.menuBarEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            insetRowDivider

            settingsControlRow(
                icon: "clock.badge.checkmark",
                tint: .teal,
                title: "余量显示周期",
                subtitle: store.config.quotaDisplayWindow.subtitle
            ) {
                Picker("", selection: Binding(
                    get: { store.config.quotaDisplayWindow },
                    set: { val in store.updateConfig { $0.quotaDisplayWindow = val } }
                )) {
                    ForEach(QuotaDisplayWindow.allCases) { window in
                        Text(window.shortTag).tag(window)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
            }

            if store.config.menuBarEnabled {
                insetRowDivider
                menuBarIconStylePickerRow
            }
        }
    }

    private var menuBarIconStylePickerRow: some View {
        let active = store.primaryActiveAccount
        let window = store.config.quotaDisplayWindow
        let gPct = active?.quota?.dualPoolSnapshot(for: .gemini).percent(for: window) ?? 68
        let cPct = active?.quota?.dualPoolSnapshot(for: .claude).percent(for: window) ?? 92
        let currentStyle = store.config.menuBarIconStyle

        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                AppleFeatureBadge(systemImage: "sparkles.rectangle.stack", tint: .indigo, size: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text("菜单栏图标样式")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("点击立即切换顶部状态栏展示风格，亦可右键菜单栏图标随时更换")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                SemanticMicroPill(text: currentStyle.displayName, color: Color.accentColor)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 152, maximum: 220), spacing: 9)],
                spacing: 9
            ) {
                ForEach(MenuBarIconStyle.allCases) { style in
                    let isSelected = style == currentStyle
                    let rendered = MenuBarStatusIconRenderer.render(
                        style: style,
                        geminiPercent: gPct,
                        claudePercent: cPct,
                        hasAccounts: true
                    )

                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                            store.updateConfig { $0.menuBarIconStyle = style }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            // Live Simulated macOS Menu Bar Pill Preview
                            HStack(spacing: 0) {
                                HStack(spacing: 0) {
                                    if let nsImg = rendered.image {
                                        Image(nsImage: nsImg)
                                            .renderingMode(nsImg.isTemplate ? .template : .original)
                                            .foregroundStyle(.primary)
                                    }
                                    if !rendered.title.isEmpty {
                                        Text(rendered.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(colorScheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(AppleTokens.subtleHairline, lineWidth: 0.6)
                                )

                                Spacer(minLength: 4)

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(style.displayName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(style.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? AppleTokens.selectedSurface : AppleTokens.elevatedSurface.opacity(0.65))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.accentColor.opacity(0.8) : AppleTokens.hairline,
                                    lineWidth: isSelected ? 1.4 : 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var quotaAndSwitchSection: some View {
        SettingsGroupedSection(
            title: "配额同步与调度策略",
            footer: "热切默认仅重启 language_server 子进程以保留 IDE 会话；若宿主长期未刷新登录态，可开启强制完整重启。"
        ) {
            settingsControlRow(
                icon: "arrow.triangle.2.circlepath",
                tint: .teal,
                title: "后台定时刷新配额",
                subtitle: "按设定间隔静默批量更新 Gemini / Claude 双池余量"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.quotaPollingEnabled },
                    set: { val in store.updateConfig { $0.quotaPollingEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            insetRowDivider

            settingsControlRow(
                icon: "timer",
                tint: .cyan,
                title: "轮询刷新间隔",
                subtitle: "控制后台定时轮询频率，兼顾时效与请求开销"
            ) {
                Picker("", selection: Binding(
                    get: { store.config.quotaPollingIntervalMinutes },
                    set: { val in store.updateConfig { $0.quotaPollingIntervalMinutes = val } }
                )) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { mins in
                        Text("\(mins) 分钟").tag(mins)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 112)
                .disabled(!store.config.quotaPollingEnabled)
            }
            .opacity(store.config.quotaPollingEnabled ? 1.0 : 0.55)

            insetRowDivider

            settingsControlRow(
                icon: "sunrise.fill",
                tint: .orange,
                title: "启动时自动刷新配额",
                subtitle: "打开应用后静默拉取全部账号最新配额快照"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.startupRefresh },
                    set: { val in store.updateConfig { $0.startupRefresh = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            insetRowDivider

            settingsControlRow(
                icon: "sparkles",
                tint: .pink,
                title: "默认智能切号策略",
                subtitle: "决定总览与菜单栏「一键热切」的候选排序依据"
            ) {
                Picker("", selection: Binding(
                    get: { store.config.defaultStrategy },
                    set: { val in store.updateConfig { $0.defaultStrategy = val } }
                )) {
                    ForEach(SwitchStrategy.allCases) { strategy in
                        Text(strategy.displayName).tag(strategy)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 148)
            }

            insetRowDivider

            settingsControlRow(
                icon: "slider.horizontal.3",
                tint: .blue,
                title: "默认模型池偏好",
                subtitle: "智能选号时优先侧重 Gemini、Claude 或双池综合均衡"
            ) {
                Picker("", selection: Binding(
                    get: { store.config.defaultPoolPreference },
                    set: { val in store.updateConfig { $0.defaultPoolPreference = val } }
                )) {
                    ForEach(ModelPoolPreference.allCases) { pref in
                        Text(pref.displayName).tag(pref)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 132)
            }

            insetRowDivider

            settingsControlRow(
                icon: "power",
                tint: .red,
                title: "切号默认强制完整重启宿主",
                subtitle: "关闭时优先仅重启 language_server 子进程实现无感热切"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.forceRestartOnSwitch },
                    set: { val in store.updateConfig { $0.forceRestartOnSwitch = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var lowQuotaGuardSection: some View {
        let alertEnabled = store.config.lowQuotaAlertEnabled
        let autoEnabled = store.config.autoSwitchOnDepleted
        let threshold = store.config.autoSwitchThresholdPercent
        let quickThresholds = [2, 5, 10, 15, 20]

        return SettingsGroupedSection(
            title: "5 小时低配额预警与刘海提示",
            footer: "后台每 20–45 秒自动静默监测当前活跃账号的 Gemini 5h 与 Claude 5h 剩余额度。任一项达到或低于设定阈值时，将从 MacBook 刘海（非刘海屏从顶部居中）弹出灵动岛提示并询问是否切换；开启自动切换后若在倒计时内未取消将自动热切。"
        ) {
            settingsControlRow(
                icon: "bell.badge.fill",
                tint: .orange,
                title: "5 小时低配额实时预警",
                subtitle: "实时监测当前活跃账号的 Gemini 5h 与 Claude 5h 剩余额度"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.lowQuotaAlertEnabled },
                    set: { val in store.updateConfig { $0.lowQuotaAlertEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            insetRowDivider

            settingsControlRow(
                icon: "macbook",
                tint: .indigo,
                title: "刘海灵动岛弹出提示",
                subtitle: "到达阈值时从屏幕顶部刘海弹出提示与切号按钮（不抢占当前窗口焦点）；关闭时改由菜单栏面板弹出"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.notchAlertEnabled },
                    set: { val in store.updateConfig { $0.notchAlertEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!alertEnabled)
            }
            .opacity(alertEnabled ? 1.0 : 0.55)

            insetRowDivider

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(systemImage: "gauge.with.dots.needle.0percent", tint: .red, size: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("5 小时预警阈值")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("当任一项 5h 额度 ≤ 此百分比时触发预警提示（可自定义 1%–50%）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 10)

                    HStack(spacing: 6) {
                        Text("\(threshold)%")
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(threshold <= 5 ? AppleTokens.critical : Color.primary)
                            .contentTransition(.numericText())
                            .frame(minWidth: 38, alignment: .trailing)

                        Stepper(
                            "",
                            value: Binding(
                                get: { store.config.autoSwitchThresholdPercent },
                                set: { val in store.updateConfig { $0.autoSwitchThresholdPercent = max(1, min(val, 50)) } }
                            ),
                            in: 1...50,
                            step: 1
                        )
                        .labelsHidden()
                    }
                }

                HStack(spacing: 6) {
                    Text("快捷设定")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    ForEach(quickThresholds, id: \.self) { preset in
                        let isSelected = threshold == preset
                        Button {
                            store.updateConfig { $0.autoSwitchThresholdPercent = preset }
                        } label: {
                            Text("\(preset)%")
                                .font(.caption2.weight(isSelected ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(isSelected ? .white : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    isSelected ? Color.accentColor : AppleTokens.elevatedSurface,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.leading, 42)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .disabled(!alertEnabled)
            .opacity(alertEnabled ? 1.0 : 0.55)

            insetRowDivider

            settingsControlRow(
                icon: "bolt.badge.clock.fill",
                tint: .pink,
                title: "到达界限后先提示并自动切换",
                subtitle: autoEnabled
                    ? "先弹出刘海 / 菜单栏提示到达界限并倒计时询问，未取消则自动热切"
                    : "关闭时仅弹出提示询问是否切换，等待您手动点击确认"
            ) {
                Toggle("", isOn: Binding(
                    get: { store.config.autoSwitchOnDepleted },
                    set: { val in store.updateConfig { $0.autoSwitchOnDepleted = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!alertEnabled)
            }
            .opacity(alertEnabled ? 1.0 : 0.55)

            insetRowDivider

            settingsControlRow(
                icon: "hourglass",
                tint: .indigo,
                title: "自动切换确认倒计时",
                subtitle: "提示弹窗停留等待您确认或取消自动切换的时长"
            ) {
                Picker("", selection: Binding(
                    get: { store.config.lowQuotaAutoSwitchDelaySeconds },
                    set: { val in store.updateConfig { $0.lowQuotaAutoSwitchDelaySeconds = val } }
                )) {
                    ForEach([5, 8, 10, 15, 30], id: \.self) { secs in
                        Text("\(secs) 秒").tag(secs)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 100)
                .disabled(!(alertEnabled && autoEnabled))
            }
            .opacity((alertEnabled && autoEnabled) ? 1.0 : 0.50)

            insetRowDivider

            settingsControlRow(
                icon: "sparkles.rectangle.stack.fill",
                tint: .blue,
                title: "预览刘海 / 菜单栏预警弹窗",
                subtitle: "按当前阈值与模式模拟触发一次弹出提示（不会改动真实宿主）"
            ) {
                Button("立即测试") {
                    store.triggerLowQuotaPreviewAlert()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var hostPathsSection: some View {
        SettingsGroupedSection(
            title: "四宿主路径覆盖",
            footer: "默认自动探测各宿主标准安装位置；如使用便携目录或自定义安装路径，可在此手动覆盖。"
        ) {
            hostPathRow(
                host: .app,
                title: "Antigravity App globalStorage",
                currentPath: store.config.customPaths.appStorageDir,
                chooseFiles: false
            ) { picked in
                store.updateConfig { $0.customPaths.appStorageDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            insetRowDivider

            hostPathRow(
                host: .ide,
                title: "Antigravity IDE globalStorage",
                currentPath: store.config.customPaths.ideStorageDir,
                chooseFiles: false
            ) { picked in
                store.updateConfig { $0.customPaths.ideStorageDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            insetRowDivider

            hostPathRow(
                host: .plugin,
                title: "VS Code / Cursor ACP 目录",
                currentPath: store.config.customPaths.acpDir,
                chooseFiles: false
            ) { picked in
                store.updateConfig { $0.customPaths.acpDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            insetRowDivider

            hostPathRow(
                host: .agy,
                title: "Antigravity CLI (agy) 路径",
                currentPath: store.config.customPaths.agyCliPath,
                chooseFiles: true
            ) { picked in
                store.updateConfig { $0.customPaths.agyCliPath = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            insetRowDivider

            settingsControlRow(
                icon: "arrow.counterclockwise",
                tint: .orange,
                title: "重置为自动探测",
                subtitle: hasCustomHostPaths ? "清除上方所有手动路径覆盖并重新扫描" : "当前全部宿主均使用默认自动探测"
            ) {
                Button("重置", role: .destructive) {
                    store.updateConfig { $0.customPaths = CustomHostPaths() }
                    Task {
                        await store.reloadLocalState()
                        await store.runDiagnostics()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasCustomHostPaths)
            }
        }
    }

    private var storageAndBackupSection: some View {
        SettingsGroupedSection(
            title: "独立数据与便携备份",
            footer: "所有凭据与配置以 0700 / 0600 权限原子落盘于独立私有目录，与原版 ~/.antigravity_tools/ 完全隔离。"
        ) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8.2, style: .continuous)
                        .fill(Color.blue.opacity(colorScheme == .dark ? 0.18 : 0.11))
                    UtilityAppIconView(kind: .finder, size: 20)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text("独立数据目录")
                            .font(.body.weight(.medium))
                        Text(AppFormatters.formatBytes(store.storageFootprintBytes))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(AppleTokens.elevatedSurface, in: Capsule())
                    }
                    Text(store.services.store.baseURL.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 10)

                Button("在访达中显示") {
                    store.revealDataDirectoryInFinder()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            insetRowDivider

            settingsControlRow(
                icon: "square.and.arrow.up.fill",
                tint: .blue,
                title: "导出便携式 JSON 备份",
                subtitle: "完整保存所有账号凭据、优先级、标签与设备指纹快照"
            ) {
                Button("导出…") {
                    exportBackupPanel()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            insetRowDivider

            settingsControlRow(
                icon: "square.and.arrow.down.fill",
                tint: .green,
                title: "导入 JSON 备份",
                subtitle: "支持本应用及原版 Antigravity-Manager 导出的 JSON 备份"
            ) {
                Button("导入…") {
                    importBackupPanel()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Tab 2: System Doctor Diagnostics

    private var diagnosticsScrollView: some View {
        let okCount = store.diagnostics.filter { $0.severity == .ok }.count
        let warnCount = store.diagnostics.filter { $0.severity == .warning }.count
        let errCount = store.diagnostics.filter { $0.severity == .error }.count

        return ScrollView {
            VStack(spacing: 18) {
                diagnosticsSummaryBanner(okCount: okCount, warnCount: warnCount, errCount: errCount)
                    .staggeredEntrance(index: 0)

                SettingsGroupedSection(
                    title: "检测项目 (\(store.diagnostics.count))",
                    footer: "Doctor 会只读检查四宿主安装与运行态、SQLite 可写性、Keychain 访问以及当前 Hub 指纹。"
                ) {
                    if store.diagnostics.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("正在运行系统诊断探针…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    } else {
                        ForEach(Array(store.diagnostics.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 {
                                insetRowDivider
                            }
                            diagnosticItemRow(item)
                        }
                    }
                }
                .staggeredEntrance(index: 1)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 32)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    private func diagnosticsSummaryBanner(okCount: Int, warnCount: Int, errCount: Int) -> some View {
        let overallTint: Color = {
            if store.isRunningDiagnostics || store.diagnostics.isEmpty { return .blue }
            if errCount > 0 { return AppleTokens.critical }
            if warnCount > 0 { return AppleTokens.warning }
            return AppleTokens.healthy
        }()

        let overallIcon: String = {
            if store.isRunningDiagnostics || store.diagnostics.isEmpty { return "stethoscope" }
            if errCount > 0 { return "xmark.octagon.fill" }
            if warnCount > 0 { return "exclamationmark.triangle.fill" }
            return "checkmark.shield.fill"
        }()

        let headline: String = {
            if store.isRunningDiagnostics || store.diagnostics.isEmpty { return "正在执行系统诊断…" }
            if errCount > 0 { return "检测到 \(errCount) 项异常需要处理" }
            if warnCount > 0 { return "环境基本就绪，有 \(warnCount) 项提醒" }
            return "全部 \(okCount) 项环境检查已通过"
        }()

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            HStack(spacing: 14) {
                AppleFeatureBadge(systemImage: overallIcon, tint: overallTint, size: 42)

                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    HStack(spacing: 8) {
                        SemanticMicroPill(text: "通过 \(okCount)", color: AppleTokens.healthy)
                        if warnCount > 0 {
                            SemanticMicroPill(text: "提醒 \(warnCount)", color: AppleTokens.warning)
                        }
                        if errCount > 0 {
                            SemanticMicroPill(text: "异常 \(errCount)", color: AppleTokens.critical)
                        }
                    }
                }

                Spacer(minLength: 8)
            }
        }
    }

    private func diagnosticItemRow(_ item: DiagnosticCheckItem) -> some View {
        let (sym, color, badgeText): (String, Color, String) = {
            switch item.severity {
            case .ok: return ("checkmark.circle.fill", AppleTokens.healthy, "正常")
            case .warning: return ("exclamationmark.triangle.fill", AppleTokens.warning, "提醒")
            case .error: return ("xmark.circle.fill", AppleTokens.critical, "异常")
            }
        }()

        return HStack(alignment: .top, spacing: 12) {
            AppleFeatureBadge(systemImage: sym, tint: color, size: 30)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 10)

            SemanticMicroPill(text: badgeText, color: color)
                .padding(.top, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Reusable Row Builders

    private var insetRowDivider: some View {
        HairlineDivider()
            .padding(.leading, 56)
    }

    private func settingsControlRow<Trailing: View>(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            AppleFeatureBadge(systemImage: icon, tint: tint, size: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func hostPathRow(
        host: TargetHost,
        title: String,
        currentPath: String?,
        chooseFiles: Bool,
        onUpdate: @escaping (String?) -> Void
    ) -> some View {
        let status = store.hostStatus(for: host)
        let installed = status?.installed == true
        let running = status?.running == true
        let dotColor = AppleTokens.hostTint(running: running, installed: installed)
        let isCustom = (currentPath?.isEmpty == false)

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8.2, style: .continuous)
                    .fill(AppleTokens.elevatedSurface)
                HostAppIconView(host: host, size: 20, showShadow: false)
                    .opacity(installed ? 1.0 : 0.42)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                    HStack(spacing: 4) {
                        StatusDot(color: dotColor, size: 5.5)
                        Text(running ? "运行中" : (installed ? "已就绪" : "未安装"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(AppleTokens.elevatedSurface, in: Capsule())
                }
                Text(isCustom ? currentPath! : "自动探测")
                    .font(.caption.monospaced())
                    .foregroundStyle(isCustom ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 10)

            HStack(spacing: 6) {
                if isCustom {
                    Button {
                        onUpdate(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("恢复自动探测")
                }

                Button(chooseFiles ? "选择文件…" : "选择目录…") {
                    if let selected = choosePathPanel(title: title, initialPath: currentPath, chooseFiles: chooseFiles) {
                        onUpdate(selected)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Panels & Actions

    private func choosePathPanel(title: String, initialPath: String?, chooseFiles: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = !chooseFiles
        panel.canChooseFiles = chooseFiles
        panel.allowsMultipleSelection = false
        if let initialPath, !initialPath.isEmpty {
            let url = URL(fileURLWithPath: initialPath)
            panel.directoryURL = chooseFiles ? url.deletingLastPathComponent() : url
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func exportBackupPanel() {
        Task {
            do {
                let data = try await store.exportBackupData()
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = "antigravity-accounts-backup.json"
                panel.title = "导出便携式 JSON 备份"
                if panel.runModal() == .OK, let url = panel.url {
                    try data.write(to: url, options: .atomic)
                    store.showToast("已导出账号备份", symbol: "square.and.arrow.up.fill", tone: .success)
                }
            } catch {
                store.showToast("导出失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
            }
        }
    }

    private func importBackupPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = "导入 JSON 备份（兼容原版）"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                if let data = try? Data(contentsOf: url) {
                    await store.importBackupData(data, overwriteExisting: true)
                }
            }
        }
    }

    private func copyDiagnosticsReport() {
        let lines = store.diagnostics.map { item -> String in
            let tag: String = switch item.severity {
            case .ok: "[OK]"
            case .warning: "[WARN]"
            case .error: "[ERR]"
            }
            return "\(tag) \(item.title): \(item.detail)"
        }
        let report = "Antigravity Manager Doctor Report\n" + lines.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            copiedDiagnosticsReport = true
        }
        store.showToast("已复制系统诊断报告到剪贴板", symbol: "doc.on.doc.fill", tone: .success)
    }
}

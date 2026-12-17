import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsSwiftUIView: View {
    let store: AppStore
    @Environment(\.colorScheme) private var scheme

    private var pageTitle: String {
        switch store.selectedSettingsTab {
        case .general: return "通用设置"
        case .diagnostics: return "系统诊断"
        case .about: return "关于本机"
        }
    }

    private var pageSubtitle: String {
        switch store.selectedSettingsTab {
        case .general: return "外观主题、13 种菜单栏样式、同步策略与低配额预警"
        case .diagnostics: return "本地宿主路径、凭证状态与网络连通性自检"
        case .about: return Host.current().localizedName ?? "Mac"
        }
    }

    var body: some View {
        @Bindable var bindableStore = store

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                PulsePageHeader(title: pageTitle, subtitle: pageSubtitle) {
                    HStack(spacing: 8) {
                        PulsePillSegmented(
                            options: SettingsTab.allCases,
                            selection: $bindableStore.selectedSettingsTab,
                            label: \.rawValue
                        )

                        if store.selectedSettingsTab == .diagnostics {
                            PulseCircleButton(
                                symbol: "doc.on.doc",
                                helpText: "复制诊断报告",
                                isDisabled: store.diagnostics.isEmpty
                            ) {
                                let report = store.diagnostics.map { "[\($0.severity.rawValue.uppercased())] \($0.title): \($0.detail)" }.joined(separator: "\n")
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(report, forType: .string)
                                store.showToast("诊断报告已复制到剪贴板")
                            }

                            PulseCircleButton(
                                symbol: "arrow.clockwise",
                                helpText: "重新运行诊断",
                                isDisabled: store.isRunningDiagnostics
                            ) {
                                Task { await store.runDiagnostics() }
                            }
                        }
                    }
                }
                .padding(.top, 2)

                switch store.selectedSettingsTab {
                case .general:
                    generalContent
                case .diagnostics:
                    diagnosticsContent
                case .about:
                    aboutContent
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background(PulseTheme.canvasBackground(scheme))
        .task(id: store.selectedSettingsTab) {
            if store.selectedSettingsTab == .diagnostics && store.diagnostics.isEmpty {
                await store.runDiagnostics()
            }
        }
    }

    // MARK: - General

    private var generalContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "menubar.rectangle", title: "外观与菜单栏", tint: PulseTheme.blue)

                    controlRow(title: "外观主题", subtitle: "跟随 macOS 系统外观或固定浅色 / 深色") {
                        Picker("", selection: Binding(
                            get: { store.config.theme },
                            set: { val in store.updateConfig { $0.theme = val } }
                        )) {
                            ForEach(AppThemeMode.allCases) { m in Text(m.displayName).tag(m) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 186)
                    }

                    Divider().opacity(0.14)

                    controlRow(title: "账号信息隐私打码", subtitle: "录屏或演示时隐藏邮箱与昵称 (⇧⌘P)") {
                        Toggle("", isOn: Binding(
                            get: { store.config.maskAccountInfo },
                            set: { val in store.updateConfig { $0.maskAccountInfo = val } }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    Divider().opacity(0.14)

                    controlRow(title: "macOS 菜单栏常驻", subtitle: "顶部状态栏实时显示 Gemini / Claude 双池余量") {
                        Toggle("", isOn: Binding(
                            get: { store.config.menuBarEnabled },
                            set: { val in store.updateConfig { $0.menuBarEnabled = val } }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    Divider().opacity(0.14)

                    controlRow(title: "余量显示周期", subtitle: store.config.quotaDisplayWindow.subtitle) {
                        Picker("", selection: Binding(
                            get: { store.config.quotaDisplayWindow },
                            set: { val in store.updateConfig { $0.quotaDisplayWindow = val } }
                        )) {
                            ForEach(QuotaDisplayWindow.allCases) { w in Text(w.shortTag).tag(w) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 186)
                    }

                    if store.config.menuBarEnabled {
                        Divider().opacity(0.14)
                        menuBarStyleGrid
                    }
                }
            }

            HStack(alignment: .top, spacing: 12) {
                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "arrow.triangle.2.circlepath", title: "同步与切号策略", tint: PulseTheme.green)

                        controlRow(title: "后台定时刷新", subtitle: "静默更新全部账号双池余量") {
                            Toggle("", isOn: Binding(
                                get: { store.config.quotaPollingEnabled },
                                set: { val in store.updateConfig { $0.quotaPollingEnabled = val } }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "轮询刷新间隔", subtitle: "平衡实时性与网络开销") {
                            Picker("", selection: Binding(
                                get: { store.config.quotaPollingIntervalMinutes },
                                set: { val in store.updateConfig { $0.quotaPollingIntervalMinutes = val } }
                            )) {
                                ForEach([5, 10, 15, 30, 60], id: \.self) { m in Text("\(m) 分钟").tag(m) }
                            }
                            .labelsHidden()
                            .frame(width: 108)
                            .disabled(!store.config.quotaPollingEnabled)
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "智能切号策略", subtitle: "决定「一键热切」候选排序") {
                            Picker("", selection: Binding(
                                get: { store.config.defaultStrategy },
                                set: { val in store.updateConfig { $0.defaultStrategy = val } }
                            )) {
                                ForEach(SwitchStrategy.allCases) { s in Text(s.displayName).tag(s) }
                            }
                            .labelsHidden()
                            .frame(width: 136)
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "切号强制重启宿主", subtitle: "关闭时优先无感热切") {
                            Toggle("", isOn: Binding(
                                get: { store.config.forceRestartOnSwitch },
                                set: { val in store.updateConfig { $0.forceRestartOnSwitch = val } }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "bell.badge.fill", title: "5 小时低配额预警", tint: PulseTheme.amber)

                        controlRow(title: "启用低配额预警", subtitle: "活跃账号 5h 余量跌破阈值时提醒") {
                            Toggle("", isOn: Binding(
                                get: { store.config.lowQuotaAlertEnabled },
                                set: { val in store.updateConfig { $0.lowQuotaAlertEnabled = val } }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "刘海浮窗提示", subtitle: "从屏幕顶部刘海弹出通知") {
                            Toggle("", isOn: Binding(
                                get: { store.config.notchAlertEnabled },
                                set: { val in store.updateConfig { $0.notchAlertEnabled = val } }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(!store.config.lowQuotaAlertEnabled)
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "预警触发阈值", subtitle: "5h 余量 ≤ 此值时触发") {
                            HStack(spacing: 6) {
                                Text("\(store.config.autoSwitchThresholdPercent)%")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .monospacedDigit()
                                Stepper("", value: Binding(
                                    get: { store.config.autoSwitchThresholdPercent },
                                    set: { val in store.updateConfig { $0.autoSwitchThresholdPercent = max(1, min(50, val)) } }
                                ), in: 1...50)
                                .labelsHidden()
                            }
                        }

                        Divider().opacity(0.14)

                        controlRow(title: "预览预警弹窗", subtitle: "不改动任何宿主配置") {
                            pulseSmallButton("测试弹窗") {
                                store.triggerLowQuotaPreviewAlert()
                            }
                        }
                    }
                }
            }

            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "externaldrive.fill", title: "数据与备份", tint: PulseTheme.slate)

                    controlRow(
                        title: "本地数据与备份",
                        subtitle: "当前占用 \(AppFormatters.formatBytes(store.storageFootprintBytes)) · 共 \(store.accounts.count) 个账号"
                    ) {
                        HStack(spacing: 8) {
                            pulseSmallButton("导出备份…") { exportBackup() }
                            pulseSmallButton("导入备份…") { importBackup() }
                            pulseSmallButton("在访达中显示") { store.revealDataDirectoryInFinder() }
                        }
                    }
                }
            }
        }
    }

    private var menuBarStyleGrid: some View {
        let previewCtx = buildPreviewContext()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("菜单栏显示样式（共 \(MenuBarIconStyle.allCases.count) 种 · 点击立即切换）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                PulseStatusPill(text: store.config.menuBarIconStyle.displayName, tint: PulseTheme.blue)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 320), spacing: 8)], spacing: 8) {
                ForEach(MenuBarIconStyle.allCases) { style in
                    let isSelected = style == store.config.menuBarIconStyle
                    let rendered = MenuBarStatusIconRenderer.render(style: style, context: previewCtx)

                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            store.updateConfig { $0.menuBarIconStyle = style }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                HStack(spacing: 2) {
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
                                    }
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 26)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(scheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.06))
                                )

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(style.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(style.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(scheme == .dark ? 0.16 : 0.08) : PulseTheme.cardElevatedBackground(scheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.75) : PulseTheme.cardBorder(scheme), lineWidth: isSelected ? 1.1 : 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsContent: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "stethoscope", title: "本地环境与宿主连接诊断", tint: PulseTheme.amber) {
                    Text(store.isRunningDiagnostics ? "扫描中…" : "\(store.diagnostics.count) 项检测")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if store.diagnostics.isEmpty {
                    Text(store.isRunningDiagnostics ? "正在检测本地宿主与网络环境…" : "暂无诊断记录")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.diagnostics.enumerated()), id: \.element.id) { idx, item in
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(item.severity == .ok ? PulseTheme.green : (item.severity == .warning ? PulseTheme.amber : PulseTheme.red))
                                    .frame(width: 7.5, height: 7.5)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(item.detail)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 9)

                            if idx < store.diagnostics.count - 1 {
                                Divider().opacity(0.14)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - About (Exact Pulse "关于本机" Layout)

    private var aboutContent: some View {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.1.0"
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let hostName = Host.current().localizedName ?? "Mac"
        let twoCols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        return VStack(alignment: .leading, spacing: 12) {
            // Top Hero Identity Banner Card (Exact Pulse Screenshot 3 top card)
            PulseCard(padding: 22) {
                HStack(spacing: 20) {
                    if let img = AppIconResolver.brandIcon(size: 64) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(PulseTheme.blue.opacity(0.18))
                            Image(systemName: "bolt.shield.fill")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(PulseTheme.blue)
                        }
                        .frame(width: 64, height: 64)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("Antigravity Manager")
                            .font(.system(size: 21, weight: .bold))
                        Text("多宿主 AI 账号配额监控、智能热切与本地零代理遥测控制中心")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            PulseStatusPill(text: "Version \(version) (\(build))", tint: PulseTheme.blue, showDot: true)
                            PulseStatusPill(text: "\(store.healthyAccountCount)/\(store.accounts.count) 账号可用", tint: PulseTheme.green, showDot: true)
                            PulseStatusPill(text: "\(store.runningHostsCount) 宿主运行中", tint: PulseTheme.cyan, showDot: true)
                        }
                        .padding(.top, 2)
                    }

                    Spacer()
                }
            }

            // 2×2 Pulse Key-Value System Grid (Exact Pulse Screenshot 3 middle/bottom cards)
            LazyVGrid(columns: twoCols, spacing: 12) {
                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "person.2.fill", title: "账号与配额", tint: PulseTheme.blue)
                        VStack(spacing: 9) {
                            PulseKeyValueRow(label: "总账号数", value: "\(store.accounts.count)")
                            PulseKeyValueRow(label: "可用账号", value: "\(store.healthyAccountCount)", valueColor: PulseTheme.green)
                            PulseKeyValueRow(label: "受限 / 封禁", value: "\(store.bannedAccountCount)", valueColor: store.bannedAccountCount > 0 ? PulseTheme.red : .primary)
                            PulseKeyValueRow(label: "Gemini 均额", value: AppFormatters.quotaPercent(store.avgGeminiPercentage))
                            PulseKeyValueRow(label: "Claude 均额", value: AppFormatters.quotaPercent(store.avgClaudePercentage))
                            PulseKeyValueRow(label: "显示周期", value: store.config.quotaDisplayWindow.displayName)
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "desktopcomputer", title: "运行环境", tint: PulseTheme.slate)
                        VStack(spacing: 9) {
                            PulseKeyValueRow(label: "系统", value: osVersion)
                            PulseKeyValueRow(label: "电脑名称", value: hostName)
                            PulseKeyValueRow(label: "处理器核心", value: "\(ProcessInfo.processInfo.processorCount) 逻辑核心")
                            PulseKeyValueRow(label: "物理内存", value: AppFormatters.formatBytes(ProcessInfo.processInfo.physicalMemory))
                            PulseKeyValueRow(label: "已安装宿主", value: "\(store.installedHostsCount) / 4")
                            PulseKeyValueRow(label: "菜单栏样式", value: store.config.menuBarIconStyle.displayName)
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "waveform.path.ecg", title: "今日遥测", tint: PulseTheme.cyan)
                        VStack(spacing: 9) {
                            PulseKeyValueRow(label: "总 Token 消耗", value: AppFormatters.compactCount(store.todayTelemetry.totalTokens))
                            PulseKeyValueRow(label: "缓存命中率", value: "\(Int(store.todayTelemetry.cacheHitRate.rounded()))%")
                            PulseKeyValueRow(label: "平均输出速率", value: "\(Int(store.todayTelemetry.avgTps.rounded())) tok/s")
                            PulseKeyValueRow(label: "扫描会话", value: "\(store.todayTelemetry.scannedFiles) 个")
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: 12) {
                        PulseCardHeader(icon: "externaldrive.fill", title: "存储与同步", tint: PulseTheme.amber)
                        VStack(spacing: 9) {
                            PulseKeyValueRow(label: "本地数据占用", value: AppFormatters.formatBytes(store.storageFootprintBytes))
                            PulseKeyValueRow(label: "后台轮询", value: store.config.quotaPollingEnabled ? "每 \(store.config.quotaPollingIntervalMinutes) 分钟" : "已关闭")
                            PulseKeyValueRow(label: "低配额预警", value: store.config.lowQuotaAlertEnabled ? "≤ \(store.config.autoSwitchThresholdPercent)%" : "已关闭")
                            PulseKeyValueRow(label: "最近同步", value: AppFormatters.relativeDate(date: store.lastRefreshDate))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func controlRow<Control: View>(title: String, subtitle: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 10)
            control()
        }
    }

    private func pulseSmallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(PulseTheme.cardElevatedBackground(scheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.6)
                )
        }
        .buttonStyle(.plain)
    }

    private func buildPreviewContext() -> MenuBarStatusIconRenderer.RenderContext {
        let isDark = scheme == .dark
        guard !store.accounts.isEmpty else { return .preview(isDarkAppearance: isDark) }
        let active = store.primaryActiveAccount
        let win = store.config.quotaDisplayWindow
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
        var ordered: [Account] = []
        if let active { ordered.append(active) }
        for acc in store.healthyAccountsSorted where acc.id != active?.id { ordered.append(acc) }
        return MenuBarStatusIconRenderer.RenderContext(
            geminiPercent: gSnap.percent(for: win),
            claudePercent: cSnap.percent(for: win),
            geminiFiveHour: gSnap.fiveHourPercent,
            geminiWeekly: gSnap.weeklyPercent,
            claudeFiveHour: cSnap.fiveHourPercent,
            claudeWeekly: cSnap.weeklyPercent,
            healthyCount: store.healthyAccountCount,
            totalCount: store.accounts.count,
            fleetAvgGemini: store.avgGeminiPercentage,
            fleetAvgClaude: store.avgClaudePercentage,
            topAccounts: ordered.prefix(3).map { acc in
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                return MenuBarStatusIconRenderer.AccountQuotaSlot(
                    shortLabel: acc.email.first.map { String($0).uppercased() } ?? "A",
                    geminiPercent: gs.percent(for: win),
                    claudePercent: cs.percent(for: win),
                    isActive: acc.id == active?.id
                )
            },
            hasAccounts: true,
            isDarkAppearance: isDark
        )
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "antigravity-accounts-backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let data = try await store.exportBackupData()
                    try data.write(to: url)
                    store.showToast("已导出备份：\(url.lastPathComponent)")
                } catch {
                    store.showToast("导出失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
                }
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            Task { await store.importBackupData(data) }
        }
    }
}

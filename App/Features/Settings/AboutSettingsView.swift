import AntigravityCore
import AppKit
import SwiftUI

/// Apple-native About screen inspired by Tamio's AboutView & Apple HIG:
/// - Interactive App Icon header with ambient radial glow, spring wiggle feedback,
///   interactive version copy pill, and colored-dot capability highlights
/// - Overview, Release & System Diagnostics (What's New, Release Notes, Copy System Info, Data Dir)
/// - Live 4-Host Ecosystem & Runtime Matrix
/// - Uniform 30pt tinted squircle badges across Core Capabilities (with detail sheet),
///   Connect, Special Thanks, and Privacy / MIT License sheets
/// - Interactive Made-With-Love footer with bouncing heart + copyright
struct AboutSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var loveCount = 0
    @State private var copiedDiagnostics = false
    @State private var showingWhatsNew = false
    @State private var selectedCapability: AboutCapability?
    @State private var showingPrivacyPolicy = false
    @State private var showingLicense = false

    private var shortVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.1.0"
    }

    private var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "2"
    }

    private var formattedVersion: String {
        let base = (buildNumber == shortVersion || buildNumber.isEmpty) ? shortVersion : "\(shortVersion) (\(buildNumber))"
        #if DEBUG
        return "\(base) · Debug"
        #else
        return base
        #endif
    }

    private var osVersionText: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private var architectureText: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #else
        return "Intel (x86_64)"
        #endif
    }

    private var compactDiagnosticsLine: String {
        let fp = store.services.quotaClient.fingerprint
        return "Antigravity Manager \(formattedVersion) · \(osVersionText) · \(architectureText) · Hub v\(fp.version)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                AboutHeroHeaderView(
                    formattedVersion: formattedVersion,
                    diagnosticsSummary: fullDiagnosticsSummary()
                )
                .padding(.top, 6)
                .staggeredEntrance(index: 0)

                overviewSection
                    .staggeredEntrance(index: 1)

                releaseSection
                    .staggeredEntrance(index: 2)

                ecosystemAndRuntimeSection
                    .staggeredEntrance(index: 3)

                capabilitiesSection
                    .staggeredEntrance(index: 4)

                connectSection
                    .staggeredEntrance(index: 5)

                acknowledgementsSection
                    .staggeredEntrance(index: 6)

                legalSection
                    .staggeredEntrance(index: 7)

                footerView
                    .padding(.top, 4)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .sheet(isPresented: $showingWhatsNew) {
            AboutWhatsNewSheet(currentVersion: shortVersion)
        }
        .sheet(item: $selectedCapability) { capability in
            AboutCapabilityDetailSheet(capability: capability) { url in
                store.openURLInBrowser(url)
            }
        }
        .sheet(isPresented: $showingPrivacyPolicy) {
            AboutPrivacyPolicySheet()
        }
        .sheet(isPresented: $showingLicense) {
            AboutLicenseSheet()
        }
        .task(id: copiedDiagnostics) {
            guard copiedDiagnostics else { return }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                copiedDiagnostics = false
            }
        }
    }

    // MARK: - Overview Section

    private var overviewSection: some View {
        SettingsGroupedSection(title: "简介") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Antigravity Manager 是一款纯原生 macOS 26 多账号配额监控、四宿主无感热切与本地零代理遥测中心——集成 Gemini / Claude 双池实时监控、Smart Pick 智能调度、ClaudeBar 风格悬浮菜单栏面板、动画多维遥测图表与全局隐私打码。")
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                Text("基于 Swift 6 严格并发与 Apple 原生框架零第三方依赖构建，在参考 lbjlaq/Antigravity-Manager 核心协议之上持续演进原生桌面体验。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    // MARK: - Release & System Info Section

    private var releaseSection: some View {
        SettingsGroupedSection(title: "版本与系统") {
            SettingsInteractiveRow(action: {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                showingWhatsNew = true
            }) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(systemImage: "sparkles", tint: .indigo, size: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("新功能与更新日志")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("查看近期版本特性与核心架构改进")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Text("v\(shortVersion)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            insetDivider

            aboutLinkRow(
                AboutLinkItem(
                    title: "发行说明 (GitHub Releases)",
                    subtitle: "github.com/zxfccmm4/AntigravityManager/releases",
                    icon: .symbol("doc.plaintext.fill", tint: .blue),
                    url: URL(string: "https://github.com/zxfccmm4/AntigravityManager/releases")
                )
            )

            insetDivider

            SettingsInteractiveRow(action: {
                copyDiagnosticsSummary()
            }) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(
                        systemImage: copiedDiagnostics ? "checkmark.circle.fill" : "cpu.fill",
                        tint: copiedDiagnostics ? AppleTokens.healthy : .teal,
                        size: 30
                    )
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("复制系统与环境信息")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(compactDiagnosticsLine)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 8)

                    if copiedDiagnostics {
                        Text("已复制")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppleTokens.healthy)
                    } else {
                        Image(systemName: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            insetDivider

            SettingsInteractiveRow(action: {
                store.revealDataDirectoryInFinder()
            }) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(systemImage: "folder.fill", tint: .orange, size: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("打开独立数据目录")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("\(store.services.store.baseURL.path) · \(AppFormatters.formatBytes(store.storageFootprintBytes))")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Live Ecosystem & Runtime Matrix

    private var ecosystemAndRuntimeSection: some View {
        let fp = store.services.quotaClient.fingerprint

        return SettingsGroupedSection(title: "本地宿主生态与运行时") {
            VStack(spacing: 0) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(TargetHost.individualHosts) { host in
                        let status = store.hostStatus(for: host)
                        let running = status?.running == true
                        let installed = status?.installed == true
                        let dotColor = AppleTokens.hostTint(running: running, installed: installed)

                        HStack(spacing: 9) {
                            HostAppIconView(host: host, size: 22, showShadow: false)
                                .opacity(installed ? 1.0 : 0.35)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(host.displayName)
                                    .font(.callout.weight(.semibold))
                                HStack(spacing: 4) {
                                    StatusDot(color: dotColor, size: 5.5)
                                    Text(running ? "运行中" : (installed ? "已就绪" : "未安装"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            AppleTokens.elevatedSurface.opacity(0.75),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                }
                .padding(14)

                HairlineDivider()

                HStack(spacing: 0) {
                    runtimeMetricCell(title: "出站 Hub 指纹", value: "v\(fp.version) · CL \(fp.changelist)")
                    HairlineDivider(vertical: true).frame(height: 28)
                    runtimeMetricCell(title: "当前账号池", value: "\(store.healthyAccountCount)/\(store.accounts.count) 可用")
                    HairlineDivider(vertical: true).frame(height: 28)
                    runtimeMetricCell(title: "核心架构", value: "Swift 6 · 零三方依赖")
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func runtimeMetricCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Core Capabilities Section

    private var capabilitiesSection: some View {
        SettingsGroupedSection(title: "核心能力") {
            ForEach(Array(AboutCapability.all.enumerated()), id: \.element.id) { idx, capability in
                if idx > 0 {
                    insetDivider
                }
                SettingsInteractiveRow(action: {
                    selectedCapability = capability
                }) {
                    HStack(spacing: 12) {
                        AppleFeatureBadge(systemImage: capability.systemImage, tint: capability.tint, size: 30)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(capability.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(capability.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    // MARK: - Connect Section

    private var connectSection: some View {
        SettingsGroupedSection(title: "联系与反馈") {
            ForEach(Array(AboutLinkItem.social.enumerated()), id: \.element.id) { idx, link in
                if idx > 0 {
                    insetDivider
                }
                aboutLinkRow(link)
            }
        }
    }

    // MARK: - Special Thanks Section

    private var acknowledgementsSection: some View {
        SettingsGroupedSection(title: "特别鸣谢") {
            ForEach(Array(AboutLinkItem.acknowledgements.enumerated()), id: \.element.id) { idx, link in
                if idx > 0 {
                    insetDivider
                }
                aboutLinkRow(link)
            }
        }
    }

    // MARK: - Legal & Privacy Section

    private var legalSection: some View {
        SettingsGroupedSection(
            title: "隐私与许可",
            footer: "所有 Google 账号凭据、Token 与设备指纹均以 0700 / 0600 权限严格保存在您的本机私有目录，绝不上传至任何第三方服务器。"
        ) {
            SettingsInteractiveRow(action: {
                showingPrivacyPolicy = true
            }) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(systemImage: "hand.raised.fill", tint: .blue, size: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("隐私承诺")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("本地零代理直连、零遥测上报与全局账号打码")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            insetDivider

            SettingsInteractiveRow(action: {
                showingLicense = true
            }) {
                HStack(spacing: 12) {
                    AppleFeatureBadge(systemImage: "doc.text.fill", tint: .indigo, size: 30)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("开源许可协议")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("MIT License")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Interactive Footer (Made with love by Steve)

    private var footerView: some View {
        VStack(spacing: 6) {
            Button {
                loveCount += 1
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.red)
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : loveCount)
                    Text("Made with love by Steve")
                        .foregroundStyle(.secondary)
                }
                .font(.footnote.weight(.medium))
            }
            .buttonStyle(.plain)

            Text("© 2026 Steve · MIT License")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private var insetDivider: some View {
        HairlineDivider()
            .padding(.leading, 56)
    }

    private func aboutLinkRow(_ link: AboutLinkItem) -> some View {
        SettingsInteractiveRow(action: link.url.map { url in
            { store.openURLInBrowser(url) }
        }) {
            HStack(spacing: 12) {
                linkBadge(link.icon)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(link.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subtitle = link.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                if link.url != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder
    private func linkBadge(_ icon: AboutLinkItem.Icon) -> some View {
        switch icon {
        case .symbol(let name, let tint):
            AppleFeatureBadge(systemImage: name, tint: tint, size: 30)
        case .monochrome(let name):
            ZStack {
                RoundedRectangle(cornerRadius: 8.25, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                Image(systemName: name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .frame(width: 30, height: 30)
            .overlay(
                RoundedRectangle(cornerRadius: 8.25, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            )
        }
    }

    private func fullDiagnosticsSummary() -> String {
        let fp = store.services.quotaClient.fingerprint
        let hostSummary = store.hostStatuses.map {
            "\($0.host.displayName): installed=\($0.installed), running=\($0.running)"
        }.joined(separator: " | ")

        return """
        Antigravity Manager v\(formattedVersion)
        OS: \(osVersionText) (\(architectureText))
        Hub Fingerprint: v\(fp.version) CL \(fp.changelist) [\(fp.source)]
        Accounts: \(store.healthyAccountCount)/\(store.accounts.count) healthy
        Hosts: \(hostSummary)
        Data Dir: \(store.services.store.baseURL.path)
        """
    }

    private func copyDiagnosticsSummary() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullDiagnosticsSummary(), forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            copiedDiagnostics = true
        }
        store.showToast("已复制版本与环境信息到剪贴板", symbol: "doc.on.doc.fill", tone: .success)
    }
}

// MARK: - Hero Header (Tamio AboutHeaderView Style)

private struct AboutHeroHeaderView: View {
    let formattedVersion: String
    let diagnosticsSummary: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var iconTapCount = 0
    @State private var iconWiggling = false
    @State private var copyTrigger = 0
    @State private var copiedVersion = false

    private let highlights: [(label: String, tint: Color)] = [
        ("Swift 6 原生", .indigo),
        ("四宿主热切", .green),
        ("双池配额", .purple),
        ("零代理遥测", .teal),
    ]

    var body: some View {
        let logoSize: CGFloat = 86
        let cornerRadius = logoSize * 0.2237

        VStack(spacing: 8) {
            Button {
                iconTapCount += 1
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                guard !reduceMotion else { return }
                withAnimation(.spring(duration: 0.22, bounce: 0.5)) {
                    iconWiggling = true
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.accentColor.opacity(colorScheme == .dark ? 0.30 : 0.14),
                                    Color.clear,
                                ],
                                center: .center,
                                startRadius: logoSize * 0.15,
                                endRadius: logoSize * 0.68
                            )
                        )
                        .frame(width: logoSize * 1.42, height: logoSize * 1.42)

                    appIconArtwork(size: logoSize, cornerRadius: cornerRadius)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.15), radius: 12, y: 5)
                        .rotationEffect(.degrees(iconWiggling && !reduceMotion ? 8 : 0))
                        .scaleEffect(iconWiggling && !reduceMotion ? 1.05 : 1.0)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            .task(id: iconTapCount) {
                guard iconTapCount > 0, !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.45, bounce: 0.55)) {
                    iconWiggling = false
                }
            }

            VStack(spacing: 4) {
                Text("Antigravity Manager")
                    .font(.title2.bold())
                    .foregroundStyle(.primary)

                Text("原生 macOS 26 · Swift 6 多账号调度与遥测中心")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                copyVersion()
            } label: {
                HStack(spacing: 6) {
                    Text("Version \(formattedVersion)")
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)

                    Image(systemName: copiedVersion ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copiedVersion ? AppleTokens.healthy : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))

                    if copiedVersion {
                        Text("已复制")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppleTokens.healthy)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(AppleTokens.surfaceBackground, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        copiedVersion
                            ? AppleTokens.healthy.opacity(0.50)
                            : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09),
                        lineWidth: 0.7
                    )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    copyVersion()
                } label: {
                    Label("复制版本号", systemImage: "doc.on.doc")
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(diagnosticsSummary, forType: .string)
                    copyTrigger += 1
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        copiedVersion = true
                    }
                } label: {
                    Label("复制完整环境信息", systemImage: "cpu")
                }
            }
            .help("点击复制版本号，右键可复制完整环境信息")
            .padding(.top, 2)

            HStack(spacing: 6) {
                ForEach(highlights, id: \.label) { item in
                    HStack(spacing: 4.5) {
                        Circle()
                            .fill(item.tint)
                            .frame(width: 5.5, height: 5.5)
                        Text(item.label)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 4)
                    .background(AppleTokens.surfaceBackground, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07),
                            lineWidth: 0.6
                        )
                    )
                    .fixedSize()
                }
            }
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .task(id: copyTrigger) {
            guard copyTrigger > 0 else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                copiedVersion = false
            }
        }
    }

    @ViewBuilder
    private func appIconArtwork(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let appIcon = NSApp.applicationIconImage {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            BrandMarkIcon(size: size)
                .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(colorScheme == .dark ? 0.16 : 0.10), lineWidth: 0.6)
                }
        }
    }

    private func copyVersion() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Antigravity Manager \(formattedVersion)", forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        copyTrigger += 1
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            copiedVersion = true
        }
    }
}

// MARK: - Models

private struct AboutCapability: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let detail: String
    let highlights: [String]
    let systemImage: String
    let tint: Color
    let docsURL: URL?

    static let all: [AboutCapability] = [
        AboutCapability(
            id: "hotswitch",
            title: "四宿主无感热切",
            subtitle: "覆盖 App / IDE / ACP / CLI，支持多宿主分绑与热重载",
            detail: "原生实现 Protobuf Wire 编解码、SQLite state.vscdb 原子事务注入与 macOS Keychain stdin 管道同步。切号优先重载 language_server 子进程以保留 IDE 会话，并支持按需完整重启宿主。",
            highlights: [
                "支持 Antigravity App、Antigravity IDE、VS Code / Cursor ACP 与 agy CLI",
                "账号列表行内嵌入四宿主图标，单击即可对单一宿主无感热切"
            ],
            systemImage: "bolt.circle.fill",
            tint: .indigo,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutCapability(
            id: "quota",
            title: "双池配额与 Smart Pick",
            subtitle: "Gemini & Claude 5h / 7d 实时追踪与 6 种智能调度策略",
            detail: "同步解析每个账号的 Gemini 与 Claude 5 小时及 7 天窗口剩余配额与重置倒计时，结合剩余最高、临近重置优先、订阅等级优先、均衡轮换与自定义优先级策略推荐最佳候选。",
            highlights: [
                "概览仪表盘提供动画配额圆环、双轨读数与一键智能调度",
                "支持后台静默轮询与数据面封禁探针检测"
            ],
            systemImage: "gauge.with.dots.needle.67percent",
            tint: .blue,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutCapability(
            id: "menubar",
            title: "悬浮菜单栏控制中心",
            subtitle: "Retina 双微轨状态图标、毛玻璃 Bento 浮窗与原生右键菜单",
            detail: "状态栏实时绘制纯单色模板品牌图标与 Gemini / Claude 双微轨；左键展开自适应深浅色的悬浮毛玻璃控制中心，右键展开原生 macOS 分组切号菜单。",
            highlights: [
                "2×2 Bento 配额卡、单滚快切账号列表与 ⌘0–⌘5 快捷切换",
                "菜单栏与主窗口实时共享账号隐私打码状态"
            ],
            systemImage: "menubar.rectangle",
            tint: .purple,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutCapability(
            id: "telemetry",
            title: "零代理动画遥测与海报",
            subtitle: "24 小时三模交互图、Token 环形构成、速率走势与 2x 海报导出",
            detail: "无需开启本地代理，只读解析本机既有会话日志，统计今日 / 7 天 / 30 天 Token 消耗、缓存命中率、平均/峰值速率与工具调用，并内置 4 套主题一键导出 2560×1440 Retina 海报。",
            highlights: [
                "24 小时支持柱状图、平滑面积曲线与缓存堆叠三种动画视图",
                "内置 Token 构成环形图与近期生成速率波动曲线"
            ],
            systemImage: "chart.bar.xaxis",
            tint: .orange,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutCapability(
            id: "privacy",
            title: "隐私打码与设备指纹隔离",
            subtitle: "全局一键打码 (⇧⌘P)、独立硬件指纹生成与 0600 原子存储",
            detail: "为每个账号绑定独立的 machineId / devDeviceId / sqmId 硬件指纹并保留历史回滚记录；支持快捷键 ⇧⌘P 一键隐藏全应用邮箱、昵称与硬件标识，便于截图和演示。",
            highlights: [
                "检查器内支持对单个账号临时明文查看，不影响全局隐私状态",
                "本地目录 0700、文件 0600 原子替换，避免凭据泄露或半写入损坏"
            ],
            systemImage: "lock.shield.fill",
            tint: .teal,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutCapability(
            id: "oauth",
            title: "Google OAuth 与便携备份",
            subtitle: "本地回调自动登录、Refresh Token 导入与原版 JSON 兼容",
            detail: "内置基于 Network.framework 的一次性本地回调服务器，一键浏览器登录即可自动换取凭据与双池配额；同时兼容手动授权码、Refresh Token 以及原版 Antigravity-Manager 备份格式。",
            highlights: [
                "兼容标准个人账号与企业 GCP / Vertex 客户端配置",
                "便携式 JSON 导出/导入，轻松完成跨机迁移"
            ],
            systemImage: "person.badge.key.fill",
            tint: .green,
            docsURL: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
    ]
}

private struct AboutLinkItem: Identifiable {
    enum Icon {
        case symbol(String, tint: Color)
        case monochrome(String)
    }

    let title: String
    var subtitle: String? = nil
    let icon: Icon
    let url: URL?

    var id: String { title }

    static let social: [AboutLinkItem] = [
        AboutLinkItem(
            title: "GitHub 仓库",
            subtitle: "zxfccmm4/AntigravityManager",
            icon: .monochrome("chevron.left.forwardslash.chevron.right"),
            url: URL(string: "https://github.com/zxfccmm4/AntigravityManager")
        ),
        AboutLinkItem(
            title: "报告问题与建议",
            subtitle: "github.com/zxfccmm4/AntigravityManager/issues",
            icon: .symbol("ladybug.fill", tint: .orange),
            url: URL(string: "https://github.com/zxfccmm4/AntigravityManager/issues")
        ),
        AboutLinkItem(
            title: "Follow on X",
            subtitle: "@st7evechou",
            icon: .monochrome("at"),
            url: URL(string: "https://twitter.com/st7evechou")
        ),
        AboutLinkItem(
            title: "Join Telegram",
            subtitle: "@st7eve",
            icon: .symbol("paperplane.fill", tint: .blue),
            url: URL(string: "https://t.me/st7eve")
        ),
        AboutLinkItem(
            title: "发送反馈邮件",
            subtitle: "zxfccmm@gmail.com",
            icon: .symbol("envelope.fill", tint: .indigo),
            url: URL(string: "mailto:zxfccmm@gmail.com?subject=Feedback%20for%20Antigravity%20Manager")
        ),
    ]

    static let acknowledgements: [AboutLinkItem] = [
        AboutLinkItem(
            title: "lbjlaq/Antigravity-Manager",
            subtitle: "原版核心协议解析、双池配额结构与设计思路参考",
            icon: .monochrome("chevron.left.forwardslash.chevron.right"),
            url: URL(string: "https://github.com/lbjlaq/Antigravity-Manager")
        ),
        AboutLinkItem(
            title: "Tamio & ClaudeBar",
            subtitle: "Apple HIG 关于页结构、设置徽章规范与菜单栏浮窗美学灵感",
            icon: .symbol("sparkles", tint: .purple),
            url: URL(string: "https://github.com/zxfccmm4/tamio")
        ),
        AboutLinkItem(
            title: "Swift 6 & macOS 26 SDK",
            subtitle: "SwiftUI · AppKit · Network · SQLite3 零第三方依赖原生技术栈",
            icon: .symbol("swift", tint: .orange),
            url: URL(string: "https://www.swift.org")
        ),
    ]
}

// MARK: - Capability Detail Sheet (Inspired by Tamio AboutCapabilityDetailView)

private struct AboutCapabilityDetailSheet: View {
    let capability: AboutCapability
    let onOpenURL: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 8) {
                        AppleFeatureBadge(systemImage: capability.systemImage, tint: capability.tint, size: 56)
                            .padding(.bottom, 2)
                            .accessibilityHidden(true)

                        Text(capability.title)
                            .font(.title2.bold())
                            .foregroundStyle(.primary)

                        Text(capability.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    SettingsGroupedSection(title: "功能概述") {
                        Text(capability.detail)
                            .font(.callout)
                            .lineSpacing(3)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                    }

                    SettingsGroupedSection(title: "亮点特性") {
                        VStack(spacing: 0) {
                            ForEach(Array(capability.highlights.enumerated()), id: \.offset) { idx, item in
                                if idx > 0 {
                                    HairlineDivider().padding(.leading, 40)
                                }
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(capability.tint)
                                        .padding(.top, 1)
                                    Text(item)
                                        .font(.callout)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                    }
                }
                .padding(20)
            }

            HairlineDivider()

            HStack {
                if let docsURL = capability.docsURL {
                    Button {
                        onOpenURL(docsURL)
                    } label: {
                        Label("访问项目主页", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }

                Spacer()

                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(AppleTokens.canvasBackground)
        .frame(width: 480, height: 470)
    }
}

// MARK: - What's New Sheet

private struct AboutWhatsNewSheet: View {
    let currentVersion: String
    @Environment(\.dismiss) private var dismiss

    private struct ReleaseEntry: Identifiable {
        let id: String
        let icon: String
        let tint: Color
        let title: String
        let detail: String
    }

    private let entries: [ReleaseEntry] = [
        .init(
            id: "masking",
            icon: "eye.slash.fill",
            tint: .purple,
            title: "全局账号隐私打码",
            detail: "支持工具栏、账号页、菜单栏与 ⇧⌘P 一键隐藏邮箱、昵称与设备指纹，检查器支持单账号临时明文查看。"
        ),
        .init(
            id: "charts",
            icon: "waveform.path.ecg",
            tint: .blue,
            title: "全新交互动画图表",
            detail: "24 小时遥测支持柱状图、平滑面积曲线与缓存堆叠三模切换，新增 Token 构成环形图、速率波动曲线与总览配额圆环。"
        ),
        .init(
            id: "settings",
            icon: "sparkles",
            tint: .indigo,
            title: "焕新设置、诊断与关于页",
            detail: "引入 Apple 风格圆角彩色徽章分组表单、Doctor 健康总览卡与交互式关于页面。"
        ),
        .init(
            id: "menubar",
            icon: "menubar.rectangle",
            tint: .orange,
            title: "ClaudeBar 风格悬浮菜单栏",
            detail: "无尖角悬浮毛玻璃面板、2×2 Bento 配额卡、单滚快切与改进后的 Antigravity 2.x 热切可靠性。"
        ),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        AppleFeatureBadge(systemImage: "sparkles", tint: .indigo, size: 52)
                        Text("更新日志")
                            .font(.title2.bold())
                        Text("Antigravity Manager v\(currentVersion)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    SettingsGroupedSection {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 {
                                HairlineDivider().padding(.leading, 56)
                            }
                            HStack(alignment: .top, spacing: 12) {
                                AppleFeatureBadge(systemImage: item.icon, tint: item.tint, size: 30)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.callout.weight(.semibold))
                                    Text(item.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineSpacing(2.5)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        }
                    }
                }
                .padding(20)
            }

            HairlineDivider()

            HStack {
                Spacer()
                Button("好") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(AppleTokens.canvasBackground)
        .frame(width: 480, height: 470)
    }
}

// MARK: - Privacy Policy Sheet (Inspired by TamioPrivacyPolicyView)

private struct AboutPrivacyPolicySheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct CommitmentItem: Identifiable {
        let id: Int
        let icon: String
        let tint: Color
        let title: String
        let text: String
    }

    private let commitments: [CommitmentItem] = [
        .init(
            id: 1,
            icon: "key.fill",
            tint: .orange,
            title: "本机私有权限落盘",
            text: "所有 OAuth Refresh Token、账号配置与设备指纹仅保存在本机 ~/.antigravity_manager_swift 目录（0700 目录权限与 0600 原子写入）。"
        ),
        .init(
            id: 2,
            icon: "network",
            tint: .blue,
            title: "零代理直连无中转",
            text: "不启动任何本地 HTTP 代理、不劫持系统流量，配额查询与 OAuth 授权仅直接与 Google 官方端点通信。"
        ),
        .init(
            id: 3,
            icon: "chart.bar.doc.horizontal.fill",
            tint: .purple,
            title: "只读本地遥测解析",
            text: "遥测模块仅以只读方式扫描本机已有会话日志，不会向外部服务器上传任何对话内容或统计数据。"
        ),
        .init(
            id: 4,
            icon: "eye.slash.fill",
            tint: .teal,
            title: "全局账号隐私打码",
            text: "随时通过工具栏按钮或 ⇧⌘P 一键隐藏邮箱、昵称与硬件标识，安心进行屏幕共享或截图。"
        ),
        .init(
            id: 5,
            icon: "hand.raised.fill",
            tint: .green,
            title: "零追踪与零上报",
            text: "Antigravity Manager 不集成任何第三方分析 SDK、崩溃追踪器或广告遥测组件。"
        ),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 8) {
                        AppleFeatureBadge(systemImage: "hand.raised.fill", tint: .blue, size: 54)
                        Text("隐私承诺")
                            .font(.title2.bold())
                        Text("为纯本地、零代理的私密账号调度而设计。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    SettingsGroupedSection {
                        ForEach(Array(commitments.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 {
                                HairlineDivider().padding(.leading, 56)
                            }
                            HStack(alignment: .top, spacing: 12) {
                                AppleFeatureBadge(systemImage: item.icon, tint: item.tint, size: 30)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.callout.weight(.semibold))
                                    Text(item.text)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineSpacing(2.5)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        }
                    }
                }
                .padding(20)
            }

            HairlineDivider()

            HStack {
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(AppleTokens.canvasBackground)
        .frame(width: 520, height: 540)
    }
}

// MARK: - MIT License Sheet

private struct AboutLicenseSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let licenseText = """
    MIT License

    Copyright (c) 2026 Steve

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        AppleFeatureBadge(systemImage: "doc.text.fill", tint: .indigo, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MIT License")
                                .font(.headline)
                            Text("Antigravity Manager")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(licenseText)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            AppleTokens.surfaceBackground,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(AppleTokens.hairline, lineWidth: 0.75)
                        )
                }
                .padding(20)
            }

            HairlineDivider()

            HStack {
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(AppleTokens.canvasBackground)
        .frame(width: 500, height: 440)
    }
}

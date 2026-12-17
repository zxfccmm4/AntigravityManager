import AntigravityCore
import AppKit
import SwiftUI

/// Refined Pulse-style macOS Sidebar:
/// - Vibrant 20×20 colored rounded-square icon tiles for every item (including Local Hosts)
/// - Hover highlights + full-width Apple Blue selection pill + right-aligned live readouts
/// - Native NSMenu quick-switch popup on host click (avoids SwiftUI Menu stripping custom styles)
/// - Crisp bottom identity card with live green dot & Settings gear
struct SidebarSwiftUIView: View {
    let store: AppStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3) {
                    // Primary Navigation
                    SidebarNavRow(
                        icon: "square.grid.2x2.fill",
                        badgeColor: Color(red: 0.45, green: 0.47, blue: 0.52),
                        title: "概览",
                        trailing: nil,
                        isSelected: store.selectedSection == .dashboard
                    ) {
                        store.selectedSection = .dashboard
                    }

                    SidebarNavRow(
                        icon: "person.2.fill",
                        badgeColor: Color(red: 0.36, green: 0.48, blue: 0.94),
                        title: "账号池",
                        trailing: store.accounts.isEmpty ? nil : "\(store.healthyAccountCount)/\(store.accounts.count)",
                        isSelected: store.selectedSection == .accounts
                    ) {
                        store.selectedSection = .accounts
                    }

                    SidebarNavRow(
                        icon: "waveform.path.ecg",
                        badgeColor: Color(red: 0.58, green: 0.38, blue: 0.94),
                        title: "遥测",
                        trailing: store.todayTelemetry.totalTokens > 0 ? AppFormatters.compactCount(store.todayTelemetry.totalTokens) : nil,
                        isSelected: store.selectedSection == .telemetry
                    ) {
                        store.selectedSection = .telemetry
                    }

                    // Section: Local Hosts (Vibrant Pulse Hardware-style colored badges!)
                    sectionHeader("本地宿主")

                    ForEach(TargetHost.individualHosts) { host in
                        SidebarHostRow(
                            host: host,
                            status: store.hostStatus(for: host),
                            badgeColor: hostBadgeColor(host),
                            symbol: hostSymbol(host),
                            boundEmail: store.menuBarDisplayEmail(store.hostStatus(for: host)?.activeEmail),
                            canSwitch: store.hostStatus(for: host)?.installed == true && !store.healthyAccountsSorted.isEmpty && store.switchingHost == nil
                        ) {
                            presentHostSwitchMenu(for: host)
                        }
                    }

                    // Section: System
                    sectionHeader("系统")

                    SidebarNavRow(
                        icon: "slider.horizontal.3",
                        badgeColor: PulseTheme.blue,
                        title: "通用设置",
                        trailing: nil,
                        isSelected: store.selectedSection == .settings && store.selectedSettingsTab == .general
                    ) {
                        store.selectedSettingsTab = .general
                        store.selectedSection = .settings
                    }

                    SidebarNavRow(
                        icon: "stethoscope",
                        badgeColor: PulseTheme.amber,
                        title: "系统诊断",
                        trailing: store.diagnostics.isEmpty ? nil : "\(store.diagnostics.count)",
                        isSelected: store.selectedSection == .settings && store.selectedSettingsTab == .diagnostics
                    ) {
                        store.selectedSettingsTab = .diagnostics
                        store.selectedSection = .settings
                    }

                    SidebarNavRow(
                        icon: "desktopcomputer",
                        badgeColor: Color(red: 0.45, green: 0.47, blue: 0.52),
                        title: "关于本机",
                        trailing: nil,
                        isSelected: store.selectedSection == .settings && store.selectedSettingsTab == .about
                    ) {
                        store.selectedSettingsTab = .about
                        store.selectedSection = .settings
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }

            // Bottom Identity Footer
            Divider()
                .opacity(scheme == .dark ? 0.14 : 0.16)
                .padding(.horizontal, 12)

            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(PulseTheme.green.opacity(0.16))
                    Circle()
                        .fill(PulseTheme.green)
                        .frame(width: 6.5, height: 6.5)
                }
                .frame(width: 18, height: 18)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(store.primaryActiveAccount.map { store.menuBarDisplayEmail($0.email) } ?? "Antigravity")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text("\(store.healthyAccountCount)/\(store.accounts.count) 账号 · \(store.runningHostsCount) 宿主运行")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    store.selectedSettingsTab = .general
                    store.selectedSection = .settings
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.0001))
                        )
                }
                .buttonStyle(.plain)
                .help("打开通用设置")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 3)
    }

    private func hostBadgeColor(_ host: TargetHost) -> Color {
        switch host {
        case .app: return PulseTheme.blue
        case .ide: return PulseTheme.green
        case .plugin: return PulseTheme.pink
        case .agy: return PulseTheme.amber
        case .all: return PulseTheme.cyan
        }
    }

    private func hostSymbol(_ host: TargetHost) -> String {
        switch host {
        case .app: return "macwindow"
        case .ide: return "chevron.left.forwardslash.chevron.right"
        case .plugin: return "puzzlepiece.extension.fill"
        case .agy: return "terminal.fill"
        case .all: return "bolt.fill"
        }
    }

    private func presentHostSwitchMenu(for host: TargetHost) {
        let healthy = store.healthyAccountsSorted
        guard store.hostStatus(for: host)?.installed == true, !healthy.isEmpty else { return }

        let menu = NSMenu()
        let headerItem = NSMenuItem.sectionHeader(title: "切换 \(host.fullTitle) 绑定账号")
        menu.addItem(headerItem)

        let currentEmail = store.hostStatus(for: host)?.activeEmail?.lowercased()
        let coordinator = SidebarMenuCoordinator { accountId in
            Task { await store.switchAccount(id: accountId, target: host) }
        }

        for acc in healthy.prefix(12) {
            let item = NSMenuItem(
                title: store.menuBarDisplayEmail(acc.email),
                action: #selector(SidebarMenuCoordinator.selectAccount(_:)),
                keyEquivalent: ""
            )
            item.target = coordinator
            item.representedObject = acc.id
            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow)
            let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow)
            item.subtitle = "\(acc.tier.rawValue) · G \(AppFormatters.quotaPercent(g)) · C \(AppFormatters.quotaPercent(c))"
            item.state = (currentEmail == acc.email.lowercased()) ? .on : .off
            menu.addItem(item)
        }

        // Retain coordinator for the duration of the synchronous modal menu tracking
        withExtendedLifetime(coordinator) {
            if let event = NSApp.currentEvent, let view = event.window?.contentView {
                NSMenu.popUpContextMenu(menu, with: event, for: view)
            } else {
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
        }
    }
}

// MARK: - Sidebar Navigation Row

private struct SidebarNavRow: View {
    let icon: String
    let badgeColor: Color
    let title: String
    let trailing: String?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.22) : badgeColor)
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce.byLayer, value: isSelected)
                }
                .frame(width: 20, height: 20)

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white.opacity(0.92) : Color.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Sidebar Local Host Row (Vibrant Colored Badge + Live Status)

private struct SidebarHostRow: View {
    let host: TargetHost
    let status: HostActiveStatus?
    let badgeColor: Color
    let symbol: String
    let boundEmail: String?
    let canSwitch: Bool
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        let installed = status?.installed == true
        let running = status?.running == true

        Button(action: onTap) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(badgeColor.opacity(installed ? 1.0 : 0.35))
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 20, height: 20)

                Text(host.displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(installed ? .primary : .secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    if running {
                        Circle()
                            .fill(PulseTheme.green)
                            .frame(width: 5.5, height: 5.5)
                    }
                    Text(running ? "运行中" : (installed ? "已就绪" : "未安装"))
                        .font(.system(size: 11, weight: running ? .medium : .regular))
                        .foregroundStyle(running ? PulseTheme.green : .secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(isHovered && canSwitch ? Color.primary.opacity(0.06) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSwitch)
        .onHover { isHovered = $0 }
        .help(boundEmail.map { "\(host.fullTitle) · 当前绑定 \($0)（点击快速切号）" } ?? "\(host.fullTitle)（点击切换账号）")
    }
}

@MainActor
private final class SidebarMenuCoordinator: NSObject {
    private let onSelect: (String) -> Void

    init(onSelect: @escaping (String) -> Void) {
        self.onSelect = onSelect
    }

    @objc func selectAccount(_ sender: NSMenuItem) {
        if let accountId = sender.representedObject as? String {
            onSelect(accountId)
        }
    }
}

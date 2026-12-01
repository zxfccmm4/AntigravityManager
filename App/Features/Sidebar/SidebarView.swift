import AntigravityCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var bindableStore = store

        List(selection: Binding<NavigationSection?>(
            get: { bindableStore.selectedSection },
            set: { if let next = $0 { bindableStore.selectedSection = next } }
        )) {
            Section {
                ForEach(NavigationSection.allCases, id: \.self) { section in
                    Label {
                        Text(section.title)
                            .font(.system(size: 13, weight: .medium))
                    } icon: {
                        Image(systemName: section.symbolName)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .badge(badgeText(for: section))
                    .tag(section)
                }
            } header: {
                HStack(spacing: 8) {
                    BrandMarkIcon(size: 20)
                    Text("Antigravity")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .textCase(nil)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }

            Section {
                ForEach(TargetHost.individualHosts) { host in
                    SidebarHostRow(host: host)
                        .selectionDisabled(true)
                }
            } header: {
                Text("本地宿主")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .textCase(nil)
            }
        }
        .listStyle(.sidebar)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    private func badgeText(for section: NavigationSection) -> String? {
        switch section {
        case .accounts where !store.accounts.isEmpty:
            return "\(store.accounts.count)"
        case .telemetry where store.todayTelemetry.totalTokens > 0:
            return AppFormatters.compactCount(store.todayTelemetry.totalTokens)
        default:
            return nil
        }
    }
}

private struct SidebarHostRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let host: TargetHost

    @State private var isPopoverPresented = false
    @State private var isHovered = false

    private var status: HostActiveStatus? {
        store.hostStatus(for: host)
    }

    var body: some View {
        let running = status?.running == true
        let installed = status?.installed == true
        let dotColor = AppleTokens.hostTint(running: running, installed: installed)
        let canSwitch = installed && !store.accounts.isEmpty

        Button {
            guard canSwitch else { return }
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 8) {
                HostAppIconView(host: host, size: 18, showShadow: false)
                    .frame(width: 18, height: 18)
                    .opacity(installed ? 1.0 : 0.38)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(host.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(installed ? .primary : .secondary)
                        Spacer(minLength: 4)
                        StatusDot(color: dotColor, size: 6)
                    }

                    Text(status?.activeEmail ?? (installed ? "未绑定" : "未安装"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered && canSwitch ? AppleTokens.hoverSurface(colorScheme) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(installed ? "点击快速切换 \(host.fullTitle) 绑定账号" : "未检测到 \(host.fullTitle)，可在「设置」指定路径")
        .popover(isPresented: $isPopoverPresented, arrowEdge: .trailing) {
            HostQuickSwitchPopover(host: host) {
                isPopoverPresented = false
            }
            .environment(store)
        }
    }
}

struct HostQuickSwitchPopover: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let host: TargetHost
    let onDismiss: () -> Void

    var body: some View {
        let currentEmail = store.hostStatus(for: host)?.activeEmail?.lowercased()

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HostAppIconView(host: host, size: 22, showShadow: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.fullTitle)
                        .font(.system(size: 13, weight: .semibold))
                    Text("选择要无感热切的账号")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let rec = store.recommendation {
                Button {
                    onDismiss()
                    Task { await store.smartSwitch(target: host) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11))
                        Text("智能推荐：\(rec.account.displayTitle)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MattePrimaryButtonStyle(compact: true))
            }

            HairlineDivider()

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.healthyAccountsSorted.prefix(12)) { acc in
                        let isBound = currentEmail == acc.email.lowercased()
                        let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                        let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

                        Button {
                            onDismiss()
                            Task { await store.switchAccount(id: acc.id, target: host) }
                        } label: {
                            HStack(spacing: 8) {
                                StatusDot(color: isBound ? AppleTokens.healthy : Color.clear, size: 6)
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(acc.email)
                                        .font(.system(size: 12, weight: isBound ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    HStack(spacing: 8) {
                                        Text("G \(fmt(gs.fiveHourPercent))/\(fmt(gs.weeklyPercent))")
                                            .foregroundStyle(AppleTokens.geminiTint)
                                        Text("C \(fmt(cs.fiveHourPercent))/\(fmt(cs.weeklyPercent))")
                                            .foregroundStyle(AppleTokens.claudeTint)
                                    }
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                }
                                Spacer(minLength: 4)
                                TierPillBadge(tier: acc.tier)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isBound ? AppleTokens.selectedSurface(colorScheme) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .frame(width: 288)
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

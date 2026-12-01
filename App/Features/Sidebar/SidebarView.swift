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
                            .font(.body.weight(.medium))
                    } icon: {
                        Image(systemName: section.symbolName)
                            .symbolRenderingMode(.hierarchical)
                    }
                    .badge(badgeText(for: section))
                    .tag(section)
                }
            } header: {
                HStack(spacing: 10) {
                    BrandMarkIcon(size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Antigravity")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("Liquid Glass · 26")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .textCase(nil)
                .padding(.bottom, 8)
            }

            Section("本地宿主") {
                ForEach(TargetHost.individualHosts) { host in
                    SidebarHostRow(host: host)
                        .selectionDisabled(true)
                }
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
    let host: TargetHost

    @State private var isPopoverPresented = false
    @State private var isHovered = false

    private var status: HostActiveStatus? {
        store.hostStatuses.first(where: { $0.host == host })
    }

    var body: some View {
        let running = status?.running == true
        let installed = status?.installed == true
        let tint = AppleTokens.hostTint(running: running, installed: installed)

        Button {
            guard !store.accounts.isEmpty else { return }
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    HostAppIconView(host: host, size: 24, showShadow: false)
                        .frame(width: 24, height: 24)
                        .opacity(installed ? 1.0 : 0.50)
                    LivePulseDot(color: tint, pulsing: running, size: 5.5)
                        .offset(x: 3, y: 3)
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(host.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if running {
                            Text("运行中")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    Text(status?.activeEmail ?? (installed ? "未绑定账号" : "未检测到"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                if !store.accounts.isEmpty {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isHovered ? .primary : .tertiary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $isPopoverPresented, arrowEdge: .trailing) {
            SidebarHostQuickSwitchPopover(host: host) {
                isPopoverPresented = false
            }
            .environment(store)
        }
    }
}

private struct SidebarHostQuickSwitchPopover: View {
    @Environment(AppStore.self) private var store
    let host: TargetHost
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                HostAppIconView(host: host, size: 26, showShadow: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.fullTitle)
                        .font(.subheadline.weight(.bold))
                    Text("选择要无感热切的账号")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if store.recommendation != nil {
                Button {
                    onDismiss()
                    Task { await store.smartSwitch(target: host) }
                } label: {
                    Label("一键智能推荐热切", systemImage: "bolt.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
                .controlSize(.small)
            }

            Divider()

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(store.healthyAccountsSorted.prefix(10)) { acc in
                        let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                        let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                        Button {
                            onDismiss()
                            Task { await store.switchAccount(id: acc.id, target: host) }
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(acc.email)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text("G \(fmt(gs.fiveHourPercent))/\(fmt(gs.weeklyPercent)) · C \(fmt(cs.fiveHourPercent))/\(fmt(cs.weeklyPercent))")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                SemanticCapsuleBadge(
                                    text: acc.tier.rawValue,
                                    color: AppleTokens.tierColor(for: acc.tier)
                                )
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5.5)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .frame(width: 280)
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

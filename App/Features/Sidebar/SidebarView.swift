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
                ForEach(NavigationSection.allCases) { section in
                    NavigationLink(value: section) {
                        Label {
                            Text(section.title)
                                .font(.body.weight(.medium))
                        } icon: {
                            Image(systemName: section.symbolName)
                                .symbolRenderingMode(.hierarchical)
                        }
                    }
                    .badge(badgeText(for: section))
                }
            } header: {
                HStack(spacing: 8) {
                    BrandMarkIcon(size: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Antigravity")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("macOS 26 Native")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .textCase(nil)
                .padding(.bottom, 6)
            }

            Section("本地宿主") {
                ForEach(TargetHost.individualHosts) { host in
                    SidebarHostRow(host: host)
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

    private var status: HostActiveStatus? {
        store.hostStatuses.first(where: { $0.host == host })
    }

    var body: some View {
        let running = status?.running == true
        let installed = status?.installed == true
        let tint = AppleTokens.hostTint(running: running, installed: installed)

        Menu {
            if store.recommendation != nil {
                Button {
                    Task { await store.smartSwitch(target: host) }
                } label: {
                    Label("智能推荐并热切 \(host.displayName)", systemImage: "bolt.fill")
                }
                Divider()
            }

            let healthy = store.healthyAccountsSorted
            if healthy.isEmpty {
                Text("暂无可用账号")
            } else {
                ForEach(healthy.prefix(10)) { acc in
                    Button {
                        Task { await store.switchAccount(id: acc.id, target: host) }
                    } label: {
                        Text(acc.email)
                    }
                }
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: host.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(host.displayName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        LivePulseDot(color: tint, pulsing: running, size: 6)
                    }
                    Text(status?.activeEmail ?? (installed ? "未绑定账号" : "未检测到"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(store.accounts.isEmpty)
    }
}

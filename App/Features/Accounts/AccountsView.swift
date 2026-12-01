import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AccountsView: View {
    private enum FilterScope: String, CaseIterable, Identifiable {
        case all = "全部"
        case ultra = "ULTRA"
        case pro = "PRO"
        case free = "FREE"
        case restricted = "受限"

        var id: String { rawValue }
    }

    private enum DisplayMode: String, CaseIterable {
        case grid
        case list
    }

    @Environment(AppStore.self) private var store
    @State private var searchQuery: String = ""
    @State private var filterScope: FilterScope = .all
    @State private var sortOrder: AccountSortOrder = .quotaDesc
    @State private var displayMode: DisplayMode = .grid
    @State private var navigationPath: [String] = []
    @Namespace private var scopeNS

    private var filteredAccounts: [Account] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.accounts.filter { acc in
            if !q.isEmpty {
                let hit = acc.email.lowercased().contains(q)
                    || (acc.name ?? "").lowercased().contains(q)
                    || acc.tags.contains { $0.lowercased().contains(q) }
                if !hit { return false }
            }
            switch filterScope {
            case .all: return true
            case .ultra: return acc.tier == .ultra
            case .pro: return acc.tier == .pro
            case .free: return acc.tier == .free
            case .restricted: return acc.isRestricted
            }
        }
        return SmartPickEngine.sort(filtered, by: sortOrder, preference: store.config.defaultPoolPreference)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if filteredAccounts.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            filterAndControlsBar
                            if displayMode == .grid {
                                LazyVGrid(
                                    columns: [GridItem(.adaptive(minimum: 310, maximum: 460), spacing: 14)],
                                    spacing: 14
                                ) {
                                    ForEach(filteredAccounts) { acc in
                                        AccountGridCardView(
                                            account: acc,
                                            activeHosts: store.activeHosts(for: acc),
                                            onOpenDetail: { navigationPath.append(acc.id) }
                                        )
                                    }
                                }
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(filteredAccounts) { acc in
                                        AccountListRowView(
                                            account: acc,
                                            activeHosts: store.activeHosts(for: acc),
                                            onOpenDetail: { navigationPath.append(acc.id) }
                                        )
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 14)
                        .padding(.bottom, 86)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                }
            }
            .navigationTitle("账号")
            .searchable(text: $searchQuery, placement: .toolbar, prompt: "搜索邮箱、名称或标签")
            .navigationDestination(for: String.self) { accountId in
                AccountDetailView(accountId: accountId)
            }
            .onAppear {
                if let pendingId = store.selectedAccountDetailId {
                    store.selectedAccountDetailId = nil
                    if navigationPath.last != pendingId {
                        navigationPath.append(pendingId)
                    }
                }
            }
            .onChange(of: store.selectedAccountDetailId) { _, nextId in
                guard let nextId else { return }
                store.selectedAccountDetailId = nil
                if navigationPath.last != nextId {
                    navigationPath.append(nextId)
                }
            }
        }
    }

    // MARK: - macOS 26 Liquid Glass Scope Pills & Controls

    private var filterAndControlsBar: some View {
        HStack(spacing: 10) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(FilterScope.allCases) { scope in
                        let selected = filterScope == scope
                        Button {
                            withAnimation(.spring(duration: 0.24, bounce: 0.16)) {
                                filterScope = scope
                            }
                        } label: {
                            Text(scope.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            selected ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .glassEffectID(scope.rawValue, in: scopeNS)
                    }
                }
            }

            Spacer(minLength: 8)

            Menu {
                ForEach(AccountSortOrder.allCases) { order in
                    Button {
                        sortOrder = order
                    } label: {
                        if order == sortOrder {
                            Label(order.displayName, systemImage: "checkmark")
                        } else {
                            Text(order.displayName)
                        }
                    }
                }
            } label: {
                Label(sortOrder.displayName, systemImage: "arrow.up.arrow.down")
            }
            .buttonStyle(.glass)
            .controlSize(.small)

            Button {
                withAnimation(.spring(duration: 0.26, bounce: 0.12)) {
                    displayMode = displayMode == .grid ? .list : .grid
                }
            } label: {
                Image(systemName: displayMode == .grid ? "list.bullet" : "square.grid.2x2")
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help(displayMode == .grid ? "切换为高密度列表" : "切换为 Bento 卡片网格")

            Menu {
                Button {
                    store.isAddAccountSheetPresented = true
                } label: {
                    Label("添加 Google 账号", systemImage: "person.badge.plus")
                }

                Button {
                    Task { await store.refreshAllQuotas() }
                } label: {
                    Label("刷新全部配额", systemImage: "arrow.clockwise")
                }

                Divider()

                Button {
                    exportBackupPanel()
                } label: {
                    Label("导出账号备份 JSON", systemImage: "square.and.arrow.up")
                }

                Button {
                    importBackupPanel()
                } label: {
                    Label("导入 JSON 备份（兼容原版）", systemImage: "square.and.arrow.down")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }

    // MARK: - Empty States

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 0) {
            if !store.accounts.isEmpty {
                filterAndControlsBar
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
            }

            Spacer()

            if !searchQuery.isEmpty || filterScope != .all {
                ContentUnavailableView(
                    "没有匹配的账号",
                    systemImage: "magnifyingglass",
                    description: Text("尝试调整筛选条件或清空搜索关键词。")
                )
            } else {
                ContentUnavailableView {
                    VStack(spacing: 12) {
                        BrandMarkIcon(size: 56)
                        Text("尚未添加账号")
                            .font(.title2.weight(.semibold))
                    }
                } description: {
                    Text("通过 Google OAuth 授权或粘贴 Refresh Token 添加账号，即可开启 5h/7d 双池配额监控与四宿主热切。")
                        .frame(maxWidth: 400)
                } actions: {
                    HStack(spacing: 10) {
                        Button {
                            store.isAddAccountSheetPresented = true
                        } label: {
                            Label("添加 Google 账号", systemImage: "plus")
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)

                        Button {
                            importBackupPanel()
                        } label: {
                            Label("导入 JSON 备份", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            }

            Spacer()
        }
    }

    // MARK: - Native macOS Backup Import / Export Panels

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
                    store.showToast("已导出账号备份至 \(url.lastPathComponent)", symbol: "square.and.arrow.up.fill", tone: .success)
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
                } else {
                    store.showToast("无法读取所选备份文件", symbol: "exclamationmark.triangle.fill", tone: .error)
                }
            }
        }
    }
}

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

    private enum DisplayMode: String, CaseIterable, Identifiable {
        case list
        case grid

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    let onRequestNarrowSidebarCollapse: (Bool) -> Void

    @State private var searchQuery: String = ""
    @State private var filterScope: FilterScope = .all
    @State private var sortOrder: AccountSortOrder = .quotaDesc
    @State private var displayMode: DisplayMode = .list
    @State private var selectedAccountId: String?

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
        GeometryReader { proxy in
            let totalWidth = proxy.size.width
            let inspectorOpen = selectedAccountId != nil
            let listWidth = inspectorOpen ? max(380, totalWidth - 312) : totalWidth
            let isTableNarrow = listWidth < 660

            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !store.accounts.isEmpty {
                        controlsHeaderBar
                        HairlineDivider()
                    }

                    if filteredAccounts.isEmpty {
                        emptyStateView
                    } else if displayMode == .list {
                        accountTableList(narrow: isTableNarrow)
                    } else {
                        accountGridCanvas
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let selectedId = selectedAccountId {
                    AccountInspectorView(accountId: selectedId) {
                        closeInspector()
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: selectedAccountId != nil)
            .onChange(of: selectedAccountId) { _, nextId in
                let shouldCollapseSidebar = (nextId != nil) && (totalWidth < 920)
                onRequestNarrowSidebarCollapse(shouldCollapseSidebar)
            }
            .onChange(of: totalWidth) { _, newWidth in
                if selectedAccountId != nil && newWidth < 900 {
                    onRequestNarrowSidebarCollapse(true)
                } else if selectedAccountId == nil {
                    onRequestNarrowSidebarCollapse(false)
                }
            }
        }
        .navigationTitle("账号")
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "搜索邮箱或标签")
        .onAppear {
            consumePendingDetailNavigation()
        }
        .onChange(of: store.selectedAccountDetailId) { _, _ in
            consumePendingDetailNavigation()
        }
        .onDisappear {
            onRequestNarrowSidebarCollapse(false)
        }
    }

    // MARK: - Top Filter & View Switcher Bar (Search Stays in Toolbar, Zero Overflow)

    private var controlsHeaderBar: some View {
        HStack(spacing: 10) {
            PrecisionSegmentedControl(
                options: FilterScope.allCases,
                selection: $filterScope,
                title: \.rawValue,
                compact: true
            )

            Spacer(minLength: 6)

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
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 10.5))
                    Text(sortOrder.displayName)
                        .lineLimit(1)
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    AppleTokens.elevatedSurface(colorScheme),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)

            // List / Grid Compact Switcher
            HStack(spacing: 2) {
                viewModeButton(mode: .list, symbol: "list.bullet", help: "高密度列表（默认）")
                viewModeButton(mode: .grid, symbol: "square.grid.2x2", help: "卡片网格")
            }
            .padding(2)
            .background(
                AppleTokens.elevatedSurface(colorScheme),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
            )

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
                    Label("导出便携式 JSON 备份", systemImage: "square.and.arrow.up")
                }

                Button {
                    importBackupPanel()
                } label: {
                    Label("导入 JSON 备份（兼容原版）", systemImage: "square.and.arrow.down")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        AppleTokens.elevatedSurface(colorScheme),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)
            .help("更多操作与备份")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppleTokens.canvasBackground(colorScheme))
    }

    private func viewModeButton(mode: DisplayMode, symbol: String, help: String) -> some View {
        let active = displayMode == mode
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                displayMode = mode
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .frame(width: 24, height: 20)
                .background(
                    active ? AppleTokens.surfaceBackground(colorScheme) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Master-Detail Table List View

    private func accountTableList(narrow: Bool) -> some View {
        VStack(spacing: 0) {
            // Sticky Column Header
            HStack(spacing: 12) {
                Text("账号与等级 (\(filteredAccounts.count))")
                    .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    ModelPoolIconView(pool: .gemini, size: 13)
                    Text("Gemini")
                }
                .frame(width: narrow ? 96 : 138, alignment: .leading)

                HStack(spacing: 4) {
                    ModelPoolIconView(pool: .claude, size: 13)
                    Text("Claude")
                }
                .frame(width: narrow ? 96 : 138, alignment: .leading)

                Text("宿主直切")
                    .frame(width: 136, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(AppleTokens.canvasBackground(colorScheme))

            HairlineDivider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredAccounts) { acc in
                        AccountTableRowView(
                            account: acc,
                            activeHosts: store.activeHosts(for: acc),
                            isSelected: selectedAccountId == acc.id,
                            narrowMode: narrow,
                            onSelect: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selectedAccountId = (selectedAccountId == acc.id) ? nil : acc.id
                                }
                            }
                        )
                        HairlineDivider()
                            .padding(.leading, 52)
                    }
                }
                .background(AppleTokens.surfaceBackground(colorScheme))
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
    }

    // MARK: - Clean Precision Grid Mode

    private var accountGridCanvas: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 320, maximum: 460), spacing: 12)],
                spacing: 12
            ) {
                ForEach(filteredAccounts) { acc in
                    AccountGridCardView(
                        account: acc,
                        activeHosts: store.activeHosts(for: acc),
                        isSelected: selectedAccountId == acc.id,
                        onOpenDetail: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedAccountId = (selectedAccountId == acc.id) ? nil : acc.id
                            }
                        }
                    )
                }
            }
            .padding(20)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Empty States (Always Preserves Filter Bar When Filtered)

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()

            if !searchQuery.isEmpty || filterScope != .all {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("没有匹配的账号")
                    .font(.system(size: 15, weight: .semibold))
                Text("尝试更换筛选条件或清空搜索关键词。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Button("重置筛选") {
                    searchQuery = ""
                    filterScope = .all
                }
                .buttonStyle(HairlineSecondaryButtonStyle())
                .padding(.top, 4)
            } else {
                BrandMarkIcon(size: 48)
                Text("尚未添加账号")
                    .font(.system(size: 16, weight: .semibold))
                Text("通过 Google OAuth 授权或 Refresh Token 导入，即可实时监控双池配额并一键热切本地四宿主。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)

                HStack(spacing: 10) {
                    Button {
                        store.isAddAccountSheetPresented = true
                    } label: {
                        Label("添加 Google 账号", systemImage: "plus")
                    }
                    .buttonStyle(MattePrimaryButtonStyle())

                    Button {
                        importBackupPanel()
                    } label: {
                        Label("导入 JSON 备份", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle())
                }
                .padding(.top, 4)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func closeInspector() {
        withAnimation(.easeOut(duration: 0.16)) {
            selectedAccountId = nil
        }
        onRequestNarrowSidebarCollapse(false)
    }

    private func consumePendingDetailNavigation() {
        if let pendingId = store.selectedAccountDetailId {
            store.selectedAccountDetailId = nil
            selectedAccountId = pendingId
        }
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

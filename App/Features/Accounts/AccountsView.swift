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

    let onRequestNarrowSidebarCollapse: (Bool) -> Void

    @State private var searchQuery: String = ""
    @State private var filterScope: FilterScope = .all
    @State private var sortOrder: AccountSortOrder = .quotaDesc
    @State private var displayMode: DisplayMode = .list
    @State private var focusedAccountId: String?
    @State private var selectedAccountId: String?
    @FocusState private var isListFocused: Bool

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

    private var activeKeyboardAccount: Account? {
        if let id = focusedAccountId ?? selectedAccountId,
           let acc = filteredAccounts.first(where: { $0.id == id }) {
            return acc
        }
        return nil
    }

    var body: some View {
        GeometryReader { proxy in
            let totalWidth = proxy.size.width
            let inspectorOpen = selectedAccountId != nil
            let listWidth = inspectorOpen ? max(380, totalWidth - 312) : totalWidth
            let isTableNarrow = listWidth < 660

            HStack(spacing: 0) {
                ScrollViewReader { scrollProxy in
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

                        if !filteredAccounts.isEmpty && listWidth >= 520 {
                            keyboardShortcutHintBar
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable(true)
                    .focusEffectDisabled(true)
                    .focused($isListFocused)
                    .onKeyPress(.upArrow) {
                        moveFocus(delta: -1, scrollProxy: scrollProxy)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        moveFocus(delta: 1, scrollProxy: scrollProxy)
                        return .handled
                    }
                    .onKeyPress(.space) {
                        toggleInspectorForFocused()
                        return .handled
                    }
                    .onKeyPress(.return) {
                        openInspectorForFocused()
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        handleEscape()
                        return .handled
                    }
                }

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
        .background {
            keyboardShortcutBridge
        }
        .navigationTitle("账号")
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "搜索邮箱或标签")
        .onAppear {
            consumePendingDetailNavigation()
            if focusedAccountId == nil, let first = filteredAccounts.first {
                focusedAccountId = first.id
            }
            isListFocused = true
        }
        .onChange(of: store.selectedAccountDetailId) { _, _ in
            consumePendingDetailNavigation()
        }
        .onChange(of: filteredAccounts.map(\.id)) { _, ids in
            if let current = focusedAccountId, !ids.contains(current) {
                focusedAccountId = ids.first
            } else if focusedAccountId == nil {
                focusedAccountId = ids.first
            }
        }
        .onDisappear {
            onRequestNarrowSidebarCollapse(false)
        }
    }

    // MARK: - Hidden Option+Key Shortcut Bridge (Zero Conflict with Global ⌘1–⌘4 Navigation)

    private var keyboardShortcutBridge: some View {
        Group {
            Button("") { triggerKeyboardHostSwitch(.app) }
                .keyboardShortcut("1", modifiers: .option)
            Button("") { triggerKeyboardHostSwitch(.ide) }
                .keyboardShortcut("2", modifiers: .option)
            Button("") { triggerKeyboardHostSwitch(.plugin) }
                .keyboardShortcut("3", modifiers: .option)
            Button("") { triggerKeyboardHostSwitch(.agy) }
                .keyboardShortcut("4", modifiers: .option)
            Button("") { triggerKeyboardHostSwitch(.all) }
                .keyboardShortcut("0", modifiers: .option)
            Button("") { triggerKeyboardRefreshFocused() }
                .keyboardShortcut("r", modifiers: .option)
        }
        .labelsHidden()
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }

    // MARK: - Keyboard Actions

    private func moveFocus(delta: Int, scrollProxy: ScrollViewProxy) {
        let items = filteredAccounts
        guard !items.isEmpty else { return }

        let nextId: String
        if let current = focusedAccountId ?? selectedAccountId,
           let idx = items.firstIndex(where: { $0.id == current }) {
            let clamped = min(max(idx + delta, 0), items.count - 1)
            nextId = items[clamped].id
        } else {
            nextId = (delta >= 0 ? items.first : items.last)!.id
        }

        focusedAccountId = nextId
        if selectedAccountId != nil {
            selectedAccountId = nextId
        }
        withAnimation(.easeOut(duration: 0.14)) {
            scrollProxy.scrollTo(nextId, anchor: .center)
        }
    }

    private func toggleInspectorForFocused() {
        guard let targetId = focusedAccountId ?? filteredAccounts.first?.id else { return }
        focusedAccountId = targetId
        withAnimation(.easeOut(duration: 0.16)) {
            selectedAccountId = (selectedAccountId == targetId) ? nil : targetId
        }
    }

    private func openInspectorForFocused() {
        guard let targetId = focusedAccountId ?? filteredAccounts.first?.id else { return }
        focusedAccountId = targetId
        withAnimation(.easeOut(duration: 0.16)) {
            selectedAccountId = targetId
        }
    }

    private func handleEscape() {
        if selectedAccountId != nil {
            closeInspector()
        } else if !searchQuery.isEmpty || filterScope != .all {
            searchQuery = ""
            filterScope = .all
        }
    }

    private func triggerKeyboardHostSwitch(_ target: TargetHost) {
        guard let acc = activeKeyboardAccount else {
            store.showToast("请先用 ↑↓ 或点击选中一个账号", symbol: "keyboard", tone: .info)
            return
        }
        if let reason = acc.restrictionReason {
            store.showToast("无法切换：\(reason)", symbol: "exclamationmark.triangle.fill", tone: .warning)
            return
        }
        if target != .all, store.hostStatus(for: target)?.installed != true {
            store.showToast("未检测到 \(target.fullTitle)，可在「设置」指定路径", symbol: "exclamationmark.circle", tone: .warning)
            return
        }
        guard store.switchingHost == nil else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        Task { await store.switchAccount(id: acc.id, target: target) }
    }

    private func triggerKeyboardRefreshFocused() {
        guard let acc = activeKeyboardAccount else { return }
        guard !store.refreshingAccountIds.contains(acc.id) else { return }
        Task { await store.refreshQuota(accountId: acc.id) }
    }

    // MARK: - Top Native Filter & View Switcher Bar

    private var controlsHeaderBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $filterScope) {
                ForEach(FilterScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)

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
                Label(sortOrder.displayName, systemImage: "arrow.up.arrow.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()

            Button {
                store.toggleAccountMasking()
            } label: {
                Label(
                    store.isAccountMasked ? "已打码" : "打码",
                    systemImage: store.isAccountMasked ? "eye.slash.fill" : "eye"
                )
                .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.bordered)
            .tint(store.isAccountMasked ? Color.accentColor : nil)
            .controlSize(.small)
            .fixedSize()
            .help(store.isAccountMasked ? "点击取消账号隐私打码 (⇧⌘P)" : "隐藏邮箱、昵称与设备指纹 (⇧⌘P)")

            Picker("", selection: $displayMode) {
                Image(systemName: "list.bullet").tag(DisplayMode.list)
                Image(systemName: "square.grid.2x2").tag(DisplayMode.grid)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 68)
            .help("切换列表 / 网格视图")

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
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .help("更多操作与备份")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(AppleTokens.canvasBackground)
    }

    // MARK: - Master-Detail Table List View

    private func accountTableList(narrow: Bool) -> some View {
        VStack(spacing: 0) {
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
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(AppleTokens.canvasBackground)

            HairlineDivider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredAccounts) { acc in
                        AccountTableRowView(
                            account: acc,
                            activeHosts: store.activeHosts(for: acc),
                            isSelected: selectedAccountId == acc.id,
                            isFocused: focusedAccountId == acc.id,
                            narrowMode: narrow,
                            onSelect: {
                                focusedAccountId = acc.id
                                isListFocused = true
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selectedAccountId = (selectedAccountId == acc.id) ? nil : acc.id
                                }
                            }
                        )
                        .id(acc.id)

                        HairlineDivider()
                            .padding(.leading, 52)
                    }
                }
                .background(AppleTokens.surfaceBackground)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
    }

    // MARK: - Clean Native Grid Mode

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
                        isFocused: focusedAccountId == acc.id,
                        onOpenDetail: {
                            focusedAccountId = acc.id
                            isListFocused = true
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedAccountId = (selectedAccountId == acc.id) ? nil : acc.id
                            }
                        }
                    )
                    .id(acc.id)
                }
            }
            .padding(18)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Subtle Keyboard Shortcut Hint Strip

    private var keyboardShortcutHintBar: some View {
        VStack(spacing: 0) {
            HairlineDivider()
            HStack(spacing: 12) {
                keyHint(keys: "↑↓", label: "选择")
                keyHint(keys: "Space", label: "检查器")
                keyHint(keys: "⌥1–4", label: "直切 App/IDE/ACP/CLI")
                keyHint(keys: "⌥0", label: "全部热切")
                keyHint(keys: "⌥R", label: "刷新")
                if selectedAccountId != nil {
                    keyHint(keys: "Esc", label: "收起")
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(AppleTokens.canvasBackground)
        }
    }

    private func keyHint(keys: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.caption2.weight(.semibold).monospaced())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(AppleTokens.elevatedSurface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Empty States (Always Preserves Filter Bar When Filtered)

    private var emptyStateView: some View {
        Group {
            if !searchQuery.isEmpty || filterScope != .all {
                ContentUnavailableView {
                    Label("没有匹配的账号", systemImage: "magnifyingglass")
                } description: {
                    Text("尝试更换筛选条件或清空搜索关键词。")
                } actions: {
                    Button("重置筛选") {
                        searchQuery = ""
                        filterScope = .all
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                ContentUnavailableView {
                    VStack(spacing: 12) {
                        BrandMarkIcon(size: 52)
                        Text("尚未添加账号")
                    }
                } description: {
                    Text("通过 Google OAuth 授权或 Refresh Token 导入，即可实时监控双池配额并一键热切本地四宿主。")
                        .frame(maxWidth: 380)
                } actions: {
                    HStack(spacing: 10) {
                        Button {
                            store.isAddAccountSheetPresented = true
                        } label: {
                            Label("添加 Google 账号", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)

                        Button {
                            importBackupPanel()
                        } label: {
                            Label("导入 JSON 备份", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func closeInspector() {
        withAnimation(.easeOut(duration: 0.16)) {
            selectedAccountId = nil
        }
        onRequestNarrowSidebarCollapse(false)
        isListFocused = true
    }

    private func consumePendingDetailNavigation() {
        if let pendingId = store.selectedAccountDetailId {
            store.selectedAccountDetailId = nil
            focusedAccountId = pendingId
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

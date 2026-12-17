import AntigravityCore
import AppKit
import Observation

@MainActor
final class AccountsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private enum ColID {
        static let account = NSUserInterfaceItemIdentifier("col.account")
        static let gemini = NSUserInterfaceItemIdentifier("col.gemini")
        static let claude = NSUserInterfaceItemIdentifier("col.claude")
        static let status = NSUserInterfaceItemIdentifier("col.status")
    }

    private let store: AppStore
    private var isObserving = false

    private var sortOrder: AccountSortOrder = .quotaDesc
    private var searchQuery: String = ""
    private var displayedAccounts: [Account] = []

    // Toolbar strip
    private let searchField = NSSearchField()
    private let sortPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let probeAllBtn = NSButton(title: "封禁检测", target: nil, action: nil)
    private let addBtn = NSButton(title: "添加账号", target: nil, action: nil)

    // Split view: Table + Inspector
    private let splitView = NSSplitView()
    private let tableView = NSTableView()
    private let inspectorView: AccountInspectorView

    init(store: AppStore) {
        self.store = store
        self.inspectorView = AccountInspectorView(store: store)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView()
        view = root

        // Top control bar
        searchField.placeholderString = "搜索邮箱、标签或订阅等级"
        searchField.borderShape = .capsule
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true

        sortPopUp.controlSize = .regular
        for order in AccountSortOrder.allCases {
            sortPopUp.addItem(withTitle: order.displayName)
            sortPopUp.lastItem?.representedObject = order.rawValue
        }
        sortPopUp.target = self
        sortPopUp.action = #selector(sortChanged(_:))

        probeAllBtn.bezelStyle = .glass
        probeAllBtn.borderShape = .capsule
        probeAllBtn.target = self
        probeAllBtn.action = #selector(probeAllAction)

        addBtn.bezelStyle = .glass
        addBtn.borderShape = .capsule
        addBtn.bezelColor = .controlAccentColor
        addBtn.tintProminence = .primary
        addBtn.keyEquivalent = ""
        addBtn.target = self
        addBtn.action = #selector(addAccountAction)

        let topBar = AppleUI.hStack(spacing: 10)
        topBar.addArrangedSubview(searchField)
        topBar.addArrangedSubview(sortPopUp)
        topBar.addArrangedSubview(AppleUI.spacer())
        topBar.addArrangedSubview(probeAllBtn)
        topBar.addArrangedSubview(addBtn)

        let topSep = AppleUI.hairline()

        // TableView
        let cAcc = NSTableColumn(identifier: ColID.account)
        cAcc.title = "账号"
        cAcc.width = 240
        cAcc.minWidth = 170

        let cGem = NSTableColumn(identifier: ColID.gemini)
        cGem.title = "Gemini (5h / 7d)"
        cGem.width = 140
        cGem.minWidth = 110

        let cCla = NSTableColumn(identifier: ColID.claude)
        cCla.title = "Claude (5h / 7d)"
        cCla.width = 140
        cCla.minWidth = 110

        let cStat = NSTableColumn(identifier: ColID.status)
        cStat.title = "状态"
        cStat.width = 96
        cStat.minWidth = 80

        tableView.addTableColumn(cAcc)
        tableView.addTableColumn(cGem)
        tableView.addTableColumn(cCla)
        tableView.addTableColumn(cStat)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.rowHeight = 54
        tableView.intercellSpacing = NSSize(width: 8, height: 4)
        tableView.style = .inset
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self

        let tableScroll = NSScrollView()
        tableScroll.documentView = tableView
        tableScroll.hasVerticalScroller = true
        tableScroll.autohidesScrollers = true
        tableScroll.borderType = .noBorder
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        // SplitView
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.translatesAutoresizingMaskIntoConstraints = false
        splitView.addArrangedSubview(tableScroll)
        splitView.addArrangedSubview(inspectorView)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        splitView.setHoldingPriority(.defaultHigh, forSubviewAt: 1)

        inspectorView.widthAnchor.constraint(greaterThanOrEqualToConstant: 290).isActive = true
        inspectorView.widthAnchor.constraint(lessThanOrEqualToConstant: 380).isActive = true

        view.addSubview(topBar)
        view.addSubview(topSep)
        view.addSubview(splitView)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),

            topSep.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topSep.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),

            splitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: topSep.bottomAnchor),
            splitView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        isObserving = true
        observeStore()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        isObserving = false
    }

    private func observeStore() {
        reloadAccounts()
        withObservationTracking {
            _ = store.accounts
            _ = store.hostStatuses
            _ = store.selectedAccountDetailId
            _ = store.config.quotaDisplayWindow
            _ = store.config.maskAccountInfo
            _ = store.isProbingAllBans
            _ = store.isRefreshingAll
            _ = store.switchingHost
            _ = store.refreshingAccountIds
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.observeStore()
            }
        }
    }

    private func reloadAccounts() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.accounts.filter { acc in
            guard !q.isEmpty else { return true }
            return acc.email.lowercased().contains(q)
                || acc.tier.rawValue.lowercased().contains(q)
                || acc.tags.contains(where: { $0.lowercased().contains(q) })
        }
        displayedAccounts = SmartPickEngine.sort(filtered, by: sortOrder, preference: store.config.defaultPoolPreference)
        tableView.reloadData()

        probeAllBtn.isEnabled = !store.isProbingAllBans && !store.isRefreshingAll && !store.accounts.isEmpty
        probeAllBtn.title = store.isProbingAllBans ? "检测中…" : "封禁检测"

        let selectedId = store.selectedAccountDetailId ?? displayedAccounts.first?.id
        if let selectedId, let row = displayedAccounts.firstIndex(where: { $0.id == selectedId }) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            inspectorView.update(account: displayedAccounts[row])
        } else {
            inspectorView.update(account: nil)
        }
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        displayedAccounts.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let colId = tableColumn?.identifier, row < displayedAccounts.count else { return nil }
        let acc = displayedAccounts[row]
        let cell = NSTableCellView()

        switch colId {
        case ColID.account:
            let avatar = AppleAvatarView(size: 30)
            avatar.text = acc.email
            avatar.isMasked = store.isAccountMasked
            avatar.tint = acc.isRestricted ? .systemRed : ApplePalette.tierColor(for: acc.tier)

            let emailLbl = AppleUI.label(store.displayEmail(acc.email), size: 12.5, weight: .semibold, lineBreakMode: .byTruncatingMiddle)
            let tierBadge = AppleBadgeView()
            tierBadge.configure(text: acc.tier.rawValue, color: ApplePalette.tierColor(for: acc.tier))

            let top = AppleUI.hStack(spacing: 6)
            top.addArrangedSubview(emailLbl)
            top.addArrangedSubview(tierBadge)

            let bound = store.activeHosts(for: acc)
            let subText = bound.isEmpty ? "备用 · 优先级 \(acc.priority)" : "已绑：\(bound.map(\.displayName).joined(separator: " · "))"
            let subLbl = AppleUI.label(subText, size: 10.5, color: bound.isEmpty ? .tertiaryLabelColor : .controlAccentColor)

            let col = AppleUI.vStack(spacing: 2)
            col.addArrangedSubview(top)
            col.addArrangedSubview(subLbl)

            let rowStack = AppleUI.hStack(spacing: 10)
            rowStack.addArrangedSubview(avatar)
            rowStack.addArrangedSubview(col)

            cell.addSubview(rowStack)
            NSLayoutConstraint.activate([
                rowStack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                rowStack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                rowStack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

        case ColID.gemini:
            let snap = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
            addQuotaCellContent(to: cell, snapshot: snap, tint: ApplePalette.geminiTint)

        case ColID.claude:
            let snap = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
            addQuotaCellContent(to: cell, snapshot: snap, tint: ApplePalette.claudeTint)

        case ColID.status:
            let badge = AppleBadgeView()
            if let restricted = acc.restrictionBadgeText {
                badge.configure(text: restricted, color: .systemRed)
            } else {
                let win = store.config.quotaDisplayWindow
                let g = acc.quota?.dualPoolSnapshot(for: .gemini).percent(for: win)
                let c = acc.quota?.dualPoolSnapshot(for: .claude).percent(for: win)
                let worst = QuotaHealthLevel.worst([QuotaHealthLevel(percent: g), QuotaHealthLevel(percent: c)].filter { $0 != .unknown })
                badge.configure(text: worst.badgeText, color: ApplePalette.statusColor(for: worst))
            }
            cell.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

        default:
            break
        }
        return cell
    }

    private func addQuotaCellContent(to cell: NSTableCellView, snapshot: DualPoolWindowSnapshot, tint: NSColor) {
        let win = store.config.quotaDisplayWindow
        let primary = snapshot.percent(for: win)
        let secondaryTag = win == .weekly ? "5h" : "7d"
        let secondary = win == .weekly ? snapshot.fiveHourPercent : snapshot.weeklyPercent

        let pLbl = AppleUI.label(AppFormatters.quotaPercent(primary), size: 12, weight: .semibold, color: ApplePalette.quotaTextColor(for: primary), monospacedDigits: true)
        let sLbl = AppleUI.label("\(secondaryTag) \(AppFormatters.quotaPercent(secondary))", size: 10, color: .secondaryLabelColor, monospacedDigits: true)

        let top = AppleUI.hStack(spacing: 4)
        top.addArrangedSubview(pLbl)
        top.addArrangedSubview(AppleUI.spacer())
        top.addArrangedSubview(sLbl)

        let bar = AppleProgressBarView()
        bar.barHeight = 4
        bar.progress = (primary ?? 0) / 100.0
        bar.barTint = ApplePalette.barColor(for: primary, poolTint: tint)

        let stack = AppleUI.vStack(spacing: 4)
        stack.addArrangedSubview(top)
        stack.addArrangedSubview(bar)

        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        if row >= 0, row < displayedAccounts.count {
            let acc = displayedAccounts[row]
            store.selectedAccountDetailId = acc.id
            inspectorView.update(account: acc)
        }
    }

    // MARK: - Search & Actions

    func controlTextDidChange(_ obj: Notification) {
        searchQuery = searchField.stringValue
        reloadAccounts()
    }

    @objc private func sortChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let next = AccountSortOrder(rawValue: raw) {
            sortOrder = next
            reloadAccounts()
        }
    }

    @objc private func probeAllAction() {
        Task { await store.probeAllBans() }
    }

    @objc private func addAccountAction() {
        store.isAddAccountSheetPresented = true
    }
}

// MARK: - Native Right-Side Account Inspector

@MainActor
private final class AccountInspectorView: NSView {
    private let store: AppStore
    private var currentAccount: Account?

    private let documentView = FlippedView()
    private let stack = AppleUI.vStack(spacing: 12)
    private let emptyLabel = AppleUI.label("选择一个账号查看详情与切号", size: 13, color: .secondaryLabelColor)

    private let avatarView = AppleAvatarView(size: 36)
    private let emailLabel = AppleUI.label("", size: 14, weight: .bold, lineBreakMode: .byTruncatingMiddle)
    private let tierBadge = AppleBadgeView()
    private let metaLabel = AppleUI.label("", size: 11, color: .secondaryLabelColor, maxLines: 2)
    private let restrictionBanner = AppleCardView()
    private let restrictionLabel = AppleUI.label("", size: 11.5, weight: .medium, color: .systemRed, maxLines: 3)

    private let geminiCard = AppleCardView()
    private let claudeCard = AppleCardView()
    private let geminiSection = ApplePoolSectionView(pool: .gemini, poolName: "Gemini")
    private let claudeSection = ApplePoolSectionView(pool: .claude, poolName: "Claude")

    private lazy var switchAllBtn = AppleButton(title: "切至全部宿主", symbol: "bolt.fill", variant: .primary, height: 30) { [weak self] in
        guard let id = self?.currentAccount?.id else { return }
        Task { await self?.store.switchAccount(id: id, target: .all) }
    }
    private lazy var refreshBtn = AppleButton(title: "刷新配额", symbol: "arrow.clockwise", variant: .secondary, height: 28) { [weak self] in
        guard let id = self?.currentAccount?.id else { return }
        Task { await self?.store.refreshQuota(accountId: id) }
    }
    private lazy var probeBtn = AppleButton(title: "封禁探针", symbol: "checkmark.shield", variant: .secondary, height: 28) { [weak self] in
        guard let id = self?.currentAccount?.id else { return }
        Task { await self?.store.probeBan(accountId: id) }
    }
    private lazy var toggleDisableBtn = AppleButton(title: "禁用账号", symbol: "pause.circle", variant: .secondary, height: 28) { [weak self] in
        guard let acc = self?.currentAccount else { return }
        Task { await self?.store.setAccountDisabled(id: acc.id, disabled: !acc.disabled) }
    }
    private lazy var unblockBtn = AppleButton(title: "解除锁定", symbol: "lock.open", variant: .secondary, height: 28) { [weak self] in
        guard let id = self?.currentAccount?.id else { return }
        Task { await self?.store.unblockAccount(id: id) }
    }
    private lazy var deleteBtn = AppleButton(title: "删除账号", symbol: "trash", variant: .destructive, height: 28) { [weak self] in
        self?.deleteAction()
    }

    init(store: AppStore) {
        self.store = store
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        documentView.translatesAutoresizingMaskIntoConstraints = false
        let scroll = AppleUI.scrollView(documentView: documentView)
        documentView.addSubview(stack)
        addSubview(scroll)
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            documentView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -24),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        let titleLine = AppleUI.hStack(spacing: 6)
        titleLine.addArrangedSubview(emailLabel)
        titleLine.addArrangedSubview(tierBadge)

        let titleCol = AppleUI.vStack(spacing: 2)
        titleCol.addArrangedSubview(titleLine)
        titleCol.addArrangedSubview(metaLabel)

        let headerRow = AppleUI.hStack(spacing: 10)
        headerRow.addArrangedSubview(avatarView)
        headerRow.addArrangedSubview(titleCol)

        restrictionBanner.borderTint = .systemRed.withAlphaComponent(0.6)
        restrictionBanner.addSubview(restrictionLabel)
        NSLayoutConstraint.activate([
            restrictionLabel.leadingAnchor.constraint(equalTo: restrictionBanner.leadingAnchor, constant: 10),
            restrictionLabel.trailingAnchor.constraint(equalTo: restrictionBanner.trailingAnchor, constant: -10),
            restrictionLabel.topAnchor.constraint(equalTo: restrictionBanner.topAnchor, constant: 8),
            restrictionLabel.bottomAnchor.constraint(equalTo: restrictionBanner.bottomAnchor, constant: -8)
        ])

        geminiSection.onSelectWindow = { [weak self] w in self?.store.updateConfig { $0.quotaDisplayWindow = w } }
        claudeSection.onSelectWindow = { [weak self] w in self?.store.updateConfig { $0.quotaDisplayWindow = w } }
        geminiCard.addSubview(geminiSection)
        claudeCard.addSubview(claudeSection)
        NSLayoutConstraint.activate([
            geminiSection.leadingAnchor.constraint(equalTo: geminiCard.leadingAnchor, constant: 13),
            geminiSection.trailingAnchor.constraint(equalTo: geminiCard.trailingAnchor, constant: -13),
            geminiSection.topAnchor.constraint(equalTo: geminiCard.topAnchor, constant: 11),
            geminiSection.bottomAnchor.constraint(equalTo: geminiCard.bottomAnchor, constant: -11),

            claudeSection.leadingAnchor.constraint(equalTo: claudeCard.leadingAnchor, constant: 13),
            claudeSection.trailingAnchor.constraint(equalTo: claudeCard.trailingAnchor, constant: -13),
            claudeSection.topAnchor.constraint(equalTo: claudeCard.topAnchor, constant: 11),
            claudeSection.bottomAnchor.constraint(equalTo: claudeCard.bottomAnchor, constant: -11)
        ])

        // Per-host switch buttons
        let hostBtnRow = AppleUI.hStack(spacing: 6)
        hostBtnRow.distribution = .fillEqually
        for host in TargetHost.individualHosts {
            let b = AppleButton(title: host.displayName, variant: .secondary, height: 26, horizontalPadding: 8) { [weak self] in
                guard let id = self?.currentAccount?.id else { return }
                Task { await self?.store.switchAccount(id: id, target: host) }
            }
            hostBtnRow.addArrangedSubview(b)
        }

        let actionRow1 = AppleUI.hStack(spacing: 8)
        actionRow1.distribution = .fillEqually
        actionRow1.addArrangedSubview(refreshBtn)
        actionRow1.addArrangedSubview(probeBtn)

        let actionRow2 = AppleUI.hStack(spacing: 8)
        actionRow2.distribution = .fillEqually
        actionRow2.addArrangedSubview(toggleDisableBtn)
        actionRow2.addArrangedSubview(unblockBtn)

        stack.addArrangedSubview(headerRow)
        stack.addArrangedSubview(restrictionBanner)
        stack.addArrangedSubview(geminiCard)
        stack.addArrangedSubview(claudeCard)
        stack.addArrangedSubview(AppleUI.sectionTitle("快速切号"))
        stack.addArrangedSubview(switchAllBtn)
        stack.addArrangedSubview(hostBtnRow)
        stack.addArrangedSubview(AppleUI.hairline())
        stack.addArrangedSubview(AppleUI.sectionTitle("账号操作"))
        stack.addArrangedSubview(actionRow1)
        stack.addArrangedSubview(actionRow2)
        stack.addArrangedSubview(deleteBtn)

        for v in [headerRow, restrictionBanner, geminiCard, claudeCard, switchAllBtn, hostBtnRow, actionRow1, actionRow2, deleteBtn] as [NSView] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    func update(account: Account?) {
        currentAccount = account
        guard let acc = account else {
            stack.isHidden = true
            emptyLabel.isHidden = false
            return
        }
        stack.isHidden = false
        emptyLabel.isHidden = true

        avatarView.text = acc.email
        avatarView.isMasked = store.isAccountMasked
        avatarView.tint = acc.isRestricted ? .systemRed : ApplePalette.tierColor(for: acc.tier)
        emailLabel.stringValue = store.displayEmail(acc.email)
        tierBadge.configure(text: acc.tier.rawValue, color: ApplePalette.tierColor(for: acc.tier))
        let bound = store.activeHosts(for: acc)
        let boundText = bound.isEmpty ? "当前未绑定宿主" : "已绑定：\(bound.map(\.displayName).joined(separator: " · "))"
        metaLabel.stringValue = "\(boundText) · 优先级 \(acc.priority) · 上次使用 \(AppFormatters.relativeDate(timestamp: acc.lastUsed))"

        if acc.isRestricted {
            restrictionBanner.isHidden = false
            restrictionLabel.stringValue = "\(acc.restrictionBadgeText ?? "受限")：\(acc.restrictionReason ?? "无法切换")"
        } else {
            restrictionBanner.isHidden = true
        }

        geminiSection.update(
            snapshot: acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot(),
            displayWindow: store.config.quotaDisplayWindow
        )
        claudeSection.update(
            snapshot: acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot(),
            displayWindow: store.config.quotaDisplayWindow
        )

        let canSwitch = !acc.isRestricted && store.switchingHost == nil
        switchAllBtn.isEnabled = canSwitch
        refreshBtn.isEnabled = !store.refreshingAccountIds.contains(acc.id)
        toggleDisableBtn.title = acc.disabled ? "启用账号" : "禁用账号"
        unblockBtn.isHidden = !acc.isRestricted
    }

    @objc private func switchAllAction() {
        guard let id = currentAccount?.id else { return }
        Task { await store.switchAccount(id: id, target: .all) }
    }

    @objc private func switchSingleHost(_ sender: NSButton) {
        let hosts = TargetHost.individualHosts
        guard let id = currentAccount?.id, sender.tag >= 0, sender.tag < hosts.count else { return }
        let host = hosts[sender.tag]
        Task { await store.switchAccount(id: id, target: host) }
    }

    @objc private func refreshAction() {
        guard let id = currentAccount?.id else { return }
        Task { await store.refreshQuota(accountId: id) }
    }

    @objc private func probeAction() {
        guard let id = currentAccount?.id else { return }
        Task { await store.probeBan(accountId: id) }
    }

    @objc private func toggleDisableAction() {
        guard let acc = currentAccount else { return }
        Task { await store.setAccountDisabled(id: acc.id, disabled: !acc.disabled) }
    }

    @objc private func unblockAction() {
        guard let id = currentAccount?.id else { return }
        Task { await store.unblockAccount(id: id) }
    }

    @objc private func deleteAction() {
        guard let acc = currentAccount else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "确认删除账号？"
        alert.informativeText = "将从本地移除 \(store.displayEmail(acc.email))，此操作不可撤销。"
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await store.deleteAccounts(ids: [acc.id]) }
        }
    }
}

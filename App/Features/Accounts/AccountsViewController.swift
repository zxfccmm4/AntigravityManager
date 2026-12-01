import AntigravityCore
import UIKit
import UniformTypeIdentifiers

/// 纯 Apple 原生账号管理页：
/// - 默认网格卡片视图，突出展示 Gemini / Claude 的 5h 与 7d 双窗口配额及重置倒计时
/// - 原地更新可见卡片，刷新时零跳动、零结构变化
/// - 支持原生 UISearchController + Scope 筛选、列表/网格平滑切换与 Zoom 转场详情
final class AccountsViewController: UIViewController, UICollectionViewDelegate, UISearchResultsUpdating, UISearchBarDelegate, UIDocumentPickerDelegate {
    private enum FilterScope: Int, CaseIterable {
        case all, ultra, pro, free, restricted

        var title: String {
            switch self {
            case .all: return "全部"
            case .ultra: return "ULTRA"
            case .pro: return "PRO"
            case .free: return "FREE"
            case .restricted: return "受限"
            }
        }
    }

    private enum DisplayMode {
        case grid
        case list
    }

    private let coordinator: ManagerCoordinator
    private var observerId: UUID?
    private var snapshot: ManagerStateSnapshot
    private var displayedAccounts: [Account] = []
    private var lastAppliedIds: [String] = []
    private var didRunEntranceAnimation = false

    private var filterScope: FilterScope = .all
    private var sortOrder: AccountSortOrder = .quotaDesc
    private var displayMode: DisplayMode = .grid
    private var searchQuery: String = ""

    private let searchController = UISearchController(searchResultsController: nil)
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    private var sortBarItem: UIBarButtonItem!
    private var modeBarItem: UIBarButtonItem!

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        self.snapshot = coordinator.currentSnapshot()
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let observerId {
            let coord = coordinator
            Task { @MainActor in coord.removeObserver(observerId) }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "账号"
        view.backgroundColor = AppleStyle.groupedBackground

        setupNavigationAndSearch()
        setupCollectionView()
        applyFiltersAndReload(animated: false)

        observerId = coordinator.addObserver { [weak self] next in
            guard let self else { return }
            self.snapshot = next
            self.applyFiltersAndReload(animated: false, allowInPlaceUpdate: true)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didRunEntranceAnimation else { return }
        didRunEntranceAnimation = true
        animateCardEntrance()
    }

    private func animateCardEntrance() {
        let cells = collectionView.visibleCells.sorted { a, b in
            if abs(a.frame.minY - b.frame.minY) > 12 { return a.frame.minY < b.frame.minY }
            return a.frame.minX < b.frame.minX
        }
        for (idx, cell) in cells.prefix(9).enumerated() {
            cell.alpha = 0
            cell.transform = CGAffineTransform(translationX: 0, y: 14)
            AppleStyle.springAnimate(duration: 0.44, bounce: 0.14, delay: Double(idx) * 0.03) {
                cell.alpha = 1
                cell.transform = .identity
            }
        }
    }

    private func setupNavigationAndSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchBar.placeholder = "搜索邮箱、名称或标签"
        searchController.searchBar.scopeButtonTitles = FilterScope.allCases.map(\.title)
        searchController.searchBar.delegate = self
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        sortBarItem = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), menu: makeSortMenu())
        modeBarItem = UIBarButtonItem(
            image: UIImage(systemName: displayMode == .grid ? "list.bullet" : "square.grid.2x2"),
            style: .plain,
            target: self,
            action: #selector(toggleDisplayMode)
        )
        let moreMenu = UIMenu(children: [
            UIAction(title: "添加 Google 账号", image: UIImage(systemName: "person.badge.plus")) { _ in
                NotificationCenter.default.post(name: .antigravityRequestAddAccount, object: nil)
            },
            UIAction(title: "刷新全部配额", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
                Task { @MainActor in await self?.coordinator.refreshAllQuotas() }
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "导出账号备份 JSON", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                    self?.exportBackup()
                },
                UIAction(title: "导入 JSON 备份（兼容原版）", image: UIImage(systemName: "square.and.arrow.down")) { [weak self] _ in
                    self?.importBackup()
                }
            ])
        ])
        let moreItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: moreMenu)
        navigationItem.rightBarButtonItems = [moreItem, modeBarItem, sortBarItem]
    }

    private func makeSortMenu() -> UIMenu {
        UIMenu(title: "排序方式", children: AccountSortOrder.allCases.map { order in
            UIAction(title: order.displayName, state: order == sortOrder ? .on : .off) { [weak self] _ in
                self?.sortOrder = order
                self?.sortBarItem.menu = self?.makeSortMenu()
                self?.applyFiltersAndReload(animated: true)
            }
        })
    }

    private func setupCollectionView() {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = AppleStyle.groupedBackground
        collectionView.contentInsetAdjustmentBehavior = .automatic
        collectionView.contentInset.bottom = 84
        AppleStyle.applyScrollEdgeEffects(to: collectionView)
        collectionView.delegate = self
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let listReg = UICollectionView.CellRegistration<AccountNativeListCell, String> { [weak self] cell, _, accountId in
            guard let self, let acc = self.displayedAccounts.first(where: { $0.id == accountId }) else { return }
            cell.configure(
                account: acc,
                activeHosts: self.activeHosts(for: acc),
                switchMenu: self.makeSwitchMenu(for: acc),
                onRefresh: { [weak self] in self?.performRefresh(accountId: acc.id) },
                animated: false
            )
            cell.accessories = [.disclosureIndicator()]
        }

        let cardReg = UICollectionView.CellRegistration<AccountNativeGridCell, String> { [weak self] cell, _, accountId in
            guard let self, let acc = self.displayedAccounts.first(where: { $0.id == accountId }) else { return }
            cell.configure(
                account: acc,
                activeHosts: self.activeHosts(for: acc),
                switchMenu: self.makeSwitchMenu(for: acc),
                onRefresh: { [weak self] in self?.performRefresh(accountId: acc.id) },
                animated: false
            )
        }

        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) { [weak self] cv, indexPath, id in
            if self?.displayMode == .grid {
                return cv.dequeueConfiguredReusableCell(using: cardReg, for: indexPath, item: id)
            } else {
                return cv.dequeueConfiguredReusableCell(using: listReg, for: indexPath, item: id)
            }
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { [weak self] _, env in
            guard let self else { return nil }
            if self.displayMode == .list {
                var listConfig = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
                listConfig.backgroundColor = AppleStyle.groupedBackground

                listConfig.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                    guard let self, indexPath.item < self.displayedAccounts.count else { return nil }
                    let acc = self.displayedAccounts[indexPath.item]
                    let switchAction = UIContextualAction(style: .normal, title: "热切") { _, _, done in
                        self.performSwitch(accountId: acc.id, host: .all)
                        done(true)
                    }
                    switchAction.backgroundColor = .systemBlue
                    switchAction.image = UIImage(systemName: "bolt.fill")

                    let refreshAction = UIContextualAction(style: .normal, title: "刷新") { _, _, done in
                        self.performRefresh(accountId: acc.id)
                        done(true)
                    }
                    refreshAction.backgroundColor = .systemTeal
                    refreshAction.image = UIImage(systemName: "arrow.clockwise")
                    return UISwipeActionsConfiguration(actions: [switchAction, refreshAction])
                }

                listConfig.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                    guard let self, indexPath.item < self.displayedAccounts.count else { return nil }
                    let acc = self.displayedAccounts[indexPath.item]
                    let deleteAction = UIContextualAction(style: .destructive, title: "删除") { _, _, done in
                        try? self.coordinator.deleteAccounts(ids: [acc.id])
                        done(true)
                    }
                    deleteAction.image = UIImage(systemName: "trash")

                    let disableAction = UIContextualAction(style: .normal, title: acc.disabled ? "启用" : "禁用") { _, _, done in
                        try? self.coordinator.setAccountDisabled(id: acc.id, disabled: !acc.disabled)
                        done(true)
                    }
                    disableAction.backgroundColor = acc.disabled ? .systemGreen : .systemOrange
                    return UISwipeActionsConfiguration(actions: [deleteAction, disableAction])
                }

                let section = NSCollectionLayoutSection.list(using: listConfig, layoutEnvironment: env)
                section.contentInsetsReference = .safeArea
                return section
            } else {
                let width = env.container.effectiveContentSize.width
                let columns = width >= 1060 ? 3 : (width >= 620 ? 2 : 1)
                let fixedCardHeight: CGFloat = 296
                let item = NSCollectionLayoutItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .absolute(fixedCardHeight))
                )
                let group = NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(fixedCardHeight)),
                    repeatingSubitem: item,
                    count: columns
                )
                group.interItemSpacing = .fixed(14)
                let section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = 14
                section.contentInsetsReference = .safeArea
                section.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 24, trailing: 20)
                return section
            }
        }
    }

    private func activeHosts(for account: Account) -> [TargetHost] {
        snapshot.hostStatuses.compactMap { status in
            if status.matchedAccountId == account.id || status.activeEmail?.lowercased() == account.email.lowercased() {
                return status.host
            }
            return nil
        }
    }

    private func applyFiltersAndReload(animated: Bool, allowInPlaceUpdate: Bool = false) {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = snapshot.accounts.filter { acc in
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

        displayedAccounts = SmartPickEngine.sort(filtered, by: sortOrder, preference: snapshot.config.defaultPoolPreference)
        updateEmptyState()

        let newIds = displayedAccounts.map(\.id)
        if allowInPlaceUpdate && newIds == lastAppliedIds && !newIds.isEmpty {
            updateVisibleCellsInPlace()
            return
        }

        lastAppliedIds = newIds
        var diff = NSDiffableDataSourceSnapshot<Int, String>()
        diff.appendSections([0])
        diff.appendItems(newIds)
        dataSource.apply(diff, animatingDifferences: animated) { [weak self] in
            self?.updateVisibleCellsInPlace()
        }
    }

    private func updateVisibleCellsInPlace() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let id = dataSource.itemIdentifier(for: indexPath),
                  let acc = displayedAccounts.first(where: { $0.id == id }),
                  let cell = collectionView.cellForItem(at: indexPath) else { continue }
            let hosts = activeHosts(for: acc)
            let menu = makeSwitchMenu(for: acc)
            if let gridCell = cell as? AccountNativeGridCell {
                gridCell.configure(
                    account: acc,
                    activeHosts: hosts,
                    switchMenu: menu,
                    onRefresh: { [weak self] in self?.performRefresh(accountId: acc.id) },
                    animated: true
                )
            } else if let listCell = cell as? AccountNativeListCell {
                listCell.configure(
                    account: acc,
                    activeHosts: hosts,
                    switchMenu: menu,
                    onRefresh: { [weak self] in self?.performRefresh(accountId: acc.id) },
                    animated: true
                )
            }
        }
    }

    private func updateEmptyState() {
        if !displayedAccounts.isEmpty {
            contentUnavailableConfiguration = nil
            return
        }
        if !searchQuery.isEmpty || filterScope != .all {
            var cfg = UIContentUnavailableConfiguration.search()
            cfg.text = "没有匹配的账号"
            cfg.secondaryText = "尝试调整筛选条件或清空搜索关键词。"
            contentUnavailableConfiguration = cfg
        } else {
            var cfg = UIContentUnavailableConfiguration.empty()
            cfg.image = AppleStyle.brandMarkImage ?? UIImage(systemName: "person.2.badge.key")
            cfg.imageProperties.maximumSize = CGSize(width: 64, height: 64)
            cfg.text = "尚未添加账号"
            cfg.secondaryText = "通过 Google OAuth 授权或粘贴 Refresh Token 添加账号，即可进行 5h/7d 双池配额监控与四宿主热切。"
            cfg.button = AppleStyle.glassButtonConfiguration(prominent: true, title: "添加 Google 账号", symbol: "plus", size: .medium)
            cfg.buttonProperties.primaryAction = UIAction { _ in
                NotificationCenter.default.post(name: .antigravityRequestAddAccount, object: nil)
            }
            contentUnavailableConfiguration = cfg
        }
    }

    // MARK: - Search & Mode

    func updateSearchResults(for searchController: UISearchController) {
        searchQuery = searchController.searchBar.text ?? ""
        applyFiltersAndReload(animated: true)
    }

    func searchBar(_ searchBar: UISearchBar, selectedScopeButtonIndexDidChange selectedScope: Int) {
        filterScope = FilterScope(rawValue: selectedScope) ?? .all
        applyFiltersAndReload(animated: true)
    }

    @objc private func toggleDisplayMode() {
        displayMode = displayMode == .grid ? .list : .grid
        modeBarItem.image = UIImage(systemName: displayMode == .grid ? "list.bullet" : "square.grid.2x2")
        UIView.transition(with: collectionView, duration: 0.24, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.collectionView.setCollectionViewLayout(self.makeLayout(), animated: false)
            var snap = self.dataSource.snapshot()
            snap.reloadItems(snap.itemIdentifiers)
            self.dataSource.apply(snap, animatingDifferences: false)
        }
    }

    // MARK: - Actions & Context Menu

    private func makeSwitchMenu(for acc: Account) -> UIMenu {
        UIMenu(title: "切换宿主", children: TargetHost.allCases.map { host in
            UIAction(title: host.fullTitle, image: UIImage(systemName: host.symbolName)) { [weak self] _ in
                self?.performSwitch(accountId: acc.id, host: host)
            }
        })
    }

    private func performSwitch(accountId: String, host: TargetHost) {
        Task { @MainActor in
            do {
                try await coordinator.switchAccount(id: accountId, target: host)
            } catch {
                NotificationCenter.default.post(name: .antigravityShowToast, object: "切号失败：\(error.localizedDescription)")
            }
        }
    }

    private func performRefresh(accountId: String) {
        Task { @MainActor in
            do {
                _ = try await coordinator.refreshQuota(accountId: accountId)
                NotificationCenter.default.post(name: .antigravityShowToast, object: "配额已刷新")
            } catch {
                NotificationCenter.default.post(name: .antigravityShowToast, object: "刷新失败：\(error.localizedDescription)")
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard indexPath.item < displayedAccounts.count else { return }
        let acc = displayedAccounts[indexPath.item]
        let detail = AccountDetailViewController(coordinator: coordinator, accountId: acc.id)
        if displayMode == .grid {
            detail.preferredTransition = .zoom { [weak self] _ in
                guard let self, let idx = self.displayedAccounts.firstIndex(where: { $0.id == acc.id }) else { return nil }
                return self.collectionView.cellForItem(at: IndexPath(item: idx, section: 0))
            }
        }
        navigationController?.pushViewController(detail, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard indexPath.item < displayedAccounts.count else { return nil }
        let acc = displayedAccounts[indexPath.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            let switchMenu = self.makeSwitchMenu(for: acc)
            let refresh = UIAction(title: "刷新配额", image: UIImage(systemName: "arrow.clockwise")) { _ in
                self.performRefresh(accountId: acc.id)
            }
            let probe = UIAction(title: "运行封禁探针", image: UIImage(systemName: "shield.lefthalf.filled")) { _ in
                Task { @MainActor in _ = try? await self.coordinator.probeBan(accountId: acc.id) }
            }
            let disable = UIAction(
                title: acc.disabled ? "启用账号" : "禁用账号",
                image: UIImage(systemName: acc.disabled ? "checkmark.circle" : "pause.circle")
            ) { _ in
                try? self.coordinator.setAccountDisabled(id: acc.id, disabled: !acc.disabled)
            }
            let delete = UIAction(title: "删除账号", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                try? self.coordinator.deleteAccounts(ids: [acc.id])
            }
            return UIMenu(children: [switchMenu, refresh, probe, disable, delete])
        }
    }

    // MARK: - Backup

    private func exportBackup() {
        do {
            let data = try coordinator.exportBackup()
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity-accounts-backup.json")
            try data.write(to: tmp, options: .atomic)
            present(UIDocumentPickerViewController(forExporting: [tmp], asCopy: true), animated: true)
        } catch {
            NotificationCenter.default.post(name: .antigravityShowToast, object: "导出失败：\(error.localizedDescription)")
        }
    }

    private func importBackup() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json])
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            _ = try coordinator.importBackup(data: data, overwriteExisting: true)
        } catch {
            NotificationCenter.default.post(name: .antigravityShowToast, object: "导入失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - Redesigned Apple Account Grid Card (Prominent 5h / 7d Dual-Window Panels, Fixed Height)

private final class AccountNativeGridCell: InteractiveAppleCardCell {
    private let monogram = AccountMonogramView(size: 34)
    private let emailLabel = UILabel()
    private let metaLabel = UILabel()
    private let tierBadge = NativeCapsuleBadge()
    private let statusBadge = NativeCapsuleBadge()
    private let geminiPanel = DualWindowQuotaCardView(compact: true)
    private let claudePanel = DualWindowQuotaCardView(compact: true)
    private let syncLabel = UILabel()
    private let refreshButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)

    private var onRefresh: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        emailLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        emailLabel.textColor = .label
        emailLabel.lineBreakMode = .byTruncatingMiddle

        metaLabel.font = .preferredFont(forTextStyle: .caption2)
        metaLabel.textColor = .secondaryLabel
        metaLabel.lineBreakMode = .byTruncatingTail

        let titleRow = UIStackView(arrangedSubviews: [emailLabel, UIView(), tierBadge])
        titleRow.axis = .horizontal
        titleRow.spacing = 6
        titleRow.alignment = .center

        let textCol = UIStackView(arrangedSubviews: [titleRow, metaLabel])
        textCol.axis = .vertical
        textCol.spacing = 2

        let header = UIStackView(arrangedSubviews: [monogram, textCol])
        header.axis = .horizontal
        header.spacing = 10
        header.alignment = .center

        syncLabel.font = .preferredFont(forTextStyle: .caption2)
        syncLabel.textColor = .tertiaryLabel

        refreshButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: nil, symbol: "arrow.clockwise", size: .mini)
        refreshButton.addTarget(self, action: #selector(handleRefresh), for: .touchUpInside)

        switchButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: "一键切号", symbol: "bolt.fill", size: .mini)
        switchButton.showsMenuAsPrimaryAction = true

        let footer = UIStackView(arrangedSubviews: [statusBadge, syncLabel, UIView(), refreshButton, switchButton])
        footer.axis = .horizontal
        footer.spacing = 6
        footer.alignment = .center

        let stack = UIStackView(arrangedSubviews: [header, geminiPanel, claudePanel, UIView(), footer])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        account: Account,
        activeHosts: [TargetHost],
        switchMenu: UIMenu,
        onRefresh: @escaping () -> Void,
        animated: Bool
    ) {
        self.onRefresh = onRefresh
        monogram.configure(email: account.email, tier: account.tier, restricted: account.isRestricted)
        emailLabel.text = account.email
        tierBadge.configure(text: account.tier.rawValue, color: AppleStyle.tierColor(for: account.tier))

        if let reason = account.restrictionReason {
            baseAccentBorderColor = .systemRed
            metaLabel.text = reason
            metaLabel.textColor = .systemRed
            statusBadge.isHidden = false
            statusBadge.configure(text: account.banned ? "封禁" : "受限", color: .systemRed)
            syncLabel.isHidden = true
        } else {
            baseAccentBorderColor = activeHosts.isEmpty ? nil : .systemGreen
            metaLabel.textColor = .secondaryLabel
            let tagStr = account.tags.isEmpty ? "优先级 P\(account.priority)" : "P\(account.priority) · " + account.tags.map { "#\($0)" }.joined(separator: " ")
            metaLabel.text = tagStr

            if activeHosts.isEmpty {
                statusBadge.isHidden = true
                syncLabel.isHidden = false
                syncLabel.text = "同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))"
            } else {
                statusBadge.isHidden = false
                statusBadge.configure(text: "● " + activeHosts.map(\.displayName).joined(separator: "·"), color: .systemGreen)
                syncLabel.isHidden = true
            }
        }

        let empty = DualPoolWindowSnapshot()
        geminiPanel.configure(
            poolName: "Gemini",
            symbol: "sparkles",
            tint: AppleStyle.geminiTint,
            snapshot: account.quota?.dualPoolSnapshot(for: .gemini) ?? empty,
            animated: animated
        )
        claudePanel.configure(
            poolName: "Claude",
            symbol: "brain.head.profile",
            tint: AppleStyle.claudeTint,
            snapshot: account.quota?.dualPoolSnapshot(for: .claude) ?? empty,
            animated: animated
        )
        switchButton.menu = switchMenu
    }

    @objc private func handleRefresh() {
        refreshButton.imageView?.playSingleSpin()
        onRefresh?()
    }
}

// MARK: - Redesigned Native Inset-Grouped Account List Row (Dual 5h/7d Panels Side by Side)

private final class AccountNativeListCell: UICollectionViewListCell {
    private let monogram = AccountMonogramView(size: 32)
    private let emailLabel = UILabel()
    private let metaLabel = UILabel()
    private let tierBadge = NativeCapsuleBadge()
    private let statusBadge = NativeCapsuleBadge()
    private let geminiPanel = DualWindowQuotaCardView(compact: true)
    private let claudePanel = DualWindowQuotaCardView(compact: true)
    private let refreshButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)
    private var onRefresh: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        emailLabel.font = .preferredFont(forTextStyle: .headline)
        emailLabel.textColor = .label
        emailLabel.lineBreakMode = .byTruncatingMiddle

        metaLabel.font = .preferredFont(forTextStyle: .caption1)
        metaLabel.textColor = .secondaryLabel

        refreshButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: nil, symbol: "arrow.clockwise", size: .mini)
        refreshButton.addTarget(self, action: #selector(handleRefresh), for: .touchUpInside)

        switchButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: "切号", symbol: "bolt.fill", size: .mini)
        switchButton.showsMenuAsPrimaryAction = true

        let header = UIStackView(arrangedSubviews: [monogram, emailLabel, tierBadge, statusBadge, UIView(), refreshButton, switchButton])
        header.axis = .horizontal
        header.spacing = 7
        header.alignment = .center

        let meters = UIStackView(arrangedSubviews: [geminiPanel, claudePanel])
        meters.axis = .horizontal
        meters.distribution = .fillEqually
        meters.spacing = 12

        let stack = UIStackView(arrangedSubviews: [header, metaLabel, meters])
        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        account: Account,
        activeHosts: [TargetHost],
        switchMenu: UIMenu,
        onRefresh: @escaping () -> Void,
        animated: Bool
    ) {
        self.onRefresh = onRefresh
        monogram.configure(email: account.email, tier: account.tier, restricted: account.isRestricted)
        emailLabel.text = account.email
        tierBadge.configure(text: account.tier.rawValue, color: AppleStyle.tierColor(for: account.tier))

        if let reason = account.restrictionReason {
            statusBadge.isHidden = false
            statusBadge.configure(text: account.banned ? "封禁" : "受限", color: .systemRed)
            metaLabel.text = reason
            metaLabel.textColor = .systemRed
        } else {
            metaLabel.textColor = .secondaryLabel
            if activeHosts.isEmpty {
                statusBadge.isHidden = true
            } else {
                statusBadge.isHidden = false
                statusBadge.configure(text: "● " + activeHosts.map(\.displayName).joined(separator: "·"), color: .systemGreen)
            }
            var meta: [String] = ["P\(account.priority)", "同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))"]
            if !account.tags.isEmpty {
                meta.append(account.tags.map { "#\($0)" }.joined(separator: " "))
            }
            metaLabel.text = meta.joined(separator: " · ")
        }

        let empty = DualPoolWindowSnapshot()
        geminiPanel.configure(poolName: "Gemini", symbol: "sparkles", tint: AppleStyle.geminiTint, snapshot: account.quota?.dualPoolSnapshot(for: .gemini) ?? empty, animated: animated)
        claudePanel.configure(poolName: "Claude", symbol: "brain.head.profile", tint: AppleStyle.claudeTint, snapshot: account.quota?.dualPoolSnapshot(for: .claude) ?? empty, animated: animated)
        switchButton.menu = switchMenu
    }

    @objc private func handleRefresh() {
        refreshButton.imageView?.playSingleSpin()
        onRefresh?()
    }
}

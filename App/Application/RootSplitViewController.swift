import AntigravityCore
import UIKit

enum NavigationSection: Int, CaseIterable, Hashable {
    case dashboard
    case accounts
    case telemetry
    case settings

    var title: String {
        switch self {
        case .dashboard: return "概览"
        case .accounts: return "账号"
        case .telemetry: return "遥测"
        case .settings: return "设置与诊断"
        }
    }

    var symbolName: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .accounts: return "person.2"
        case .telemetry: return "chart.bar.xaxis"
        case .settings: return "gear"
        }
    }
}

final class RootSplitViewController: UISplitViewController {
    private let coordinator: ManagerCoordinator
    private let sidebarVC: SidebarViewController

    private lazy var dashboardNav = makeDetailNav(DashboardViewController(coordinator: coordinator))
    private lazy var accountsNav = makeDetailNav(AccountsViewController(coordinator: coordinator))
    private lazy var telemetryNav = makeDetailNav(TelemetryViewController(coordinator: coordinator))
    private lazy var settingsNav = makeDetailNav(SettingsViewController(coordinator: coordinator))

    private var selectedSection: NavigationSection = .dashboard
    private let hudView = LiquidGlassHUDView()
    private let floatingDock = LiquidGlassActionDock()
    private var hudHideWorkItem: DispatchWorkItem?
    private var observerId: UUID?

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        self.sidebarVC = SidebarViewController(coordinator: coordinator)
        super.init(style: .doubleColumn)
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
        primaryBackgroundStyle = .sidebar
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        presentsWithGesture = true
        #if targetEnvironment(macCatalyst)
        displayModeButtonVisibility = .never
        #else
        displayModeButtonVisibility = .automatic
        #endif
        minimumPrimaryColumnWidth = 216
        maximumPrimaryColumnWidth = 268
        preferredPrimaryColumnWidth = 236

        sidebarVC.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        sidebarVC.onSelectHost = { [weak self] host in
            self?.presentQuickHostAction(for: host)
        }

        let sidebarNav = UINavigationController(rootViewController: sidebarVC)
        setViewController(sidebarNav, for: .primary)
        selectSection(.dashboard, animated: false)

        setupHUD()
        setupFloatingGlassDock()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAddAccountNotification),
            name: .antigravityRequestAddAccount,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleToastNotification(_:)),
            name: .antigravityShowToast,
            object: nil
        )

        var lastMessage: String?
        observerId = coordinator.addObserver { [weak self] snapshot in
            self?.floatingDock.setRefreshing(snapshot.isRefreshingAll)
            self?.floatingDock.setSmartSwitchEnabled(snapshot.recommendation != nil)
            if let msg = snapshot.statusMessage, msg != lastMessage {
                lastMessage = msg
                self?.showHUD(message: msg, symbol: "checkmark.circle.fill", tint: .systemGreen)
            }
        }
    }

    private func makeDetailNav(_ root: UIViewController) -> UINavigationController {
        let nav = UINavigationController(rootViewController: root)
        nav.navigationBar.prefersLargeTitles = true
        return nav
    }

    func selectSection(_ section: NavigationSection, animated: Bool = true) {
        let changed = selectedSection != section
        selectedSection = section
        sidebarVC.highlight(section: section)
        let target: UIViewController
        switch section {
        case .dashboard: target = dashboardNav
        case .accounts: target = accountsNav
        case .telemetry: target = telemetryNav
        case .settings: target = settingsNav
        }
        setViewController(target, for: .secondary)

        if animated && changed {
            target.view.alpha = 0.0
            target.view.transform = CGAffineTransform(translationX: 0, y: 6)
            AppleStyle.springAnimate(duration: 0.30, bounce: 0.08) {
                target.view.alpha = 1.0
                target.view.transform = .identity
            }
        }
    }

    private func presentAddAccount() {
        let vc = AddAccountViewController(coordinator: coordinator)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 520, height: 540)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    private func presentQuickHostAction(for host: TargetHost) {
        let snap = coordinator.currentSnapshot()
        let alert = UIAlertController(
            title: host.fullTitle,
            message: "选择要切换至此宿主的账号",
            preferredStyle: .actionSheet
        )
        if snap.recommendation != nil {
            alert.addAction(UIAlertAction(title: "⚡ 智能选号并热切", style: .default) { [weak self] _ in
                Task { @MainActor in
                    do {
                        _ = try await self?.coordinator.smartSwitch(target: host)
                    } catch {
                        self?.showHUD(message: error.localizedDescription, symbol: "exclamationmark.triangle.fill", tint: .systemOrange)
                    }
                }
            })
        }
        for acc in snap.accounts.filter({ !$0.isRestricted }).prefix(8) {
            alert.addAction(UIAlertAction(title: acc.email, style: .default) { [weak self] _ in
                Task { @MainActor in
                    do {
                        try await self?.coordinator.switchAccount(id: acc.id, target: host)
                    } catch {
                        self?.showHUD(message: error.localizedDescription, symbol: "exclamationmark.triangle.fill", tint: .systemOrange)
                    }
                }
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: 244, y: 260, width: 1, height: 1)
        }
        present(alert, animated: true)
    }

    @objc private func handleAddAccountNotification() {
        presentAddAccount()
    }

    @objc private func handleToastNotification(_ note: Notification) {
        if let msg = note.object as? String {
            showHUD(message: msg, symbol: "info.circle.fill", tint: .systemBlue)
        }
    }

    // MARK: - macOS 26 Liquid Glass HUD & Floating Quick-Action Dock

    private func setupHUD() {
        hudView.translatesAutoresizingMaskIntoConstraints = false
        hudView.alpha = 0
        hudView.transform = CGAffineTransform(translationX: 0, y: 18).scaledBy(x: 0.92, y: 0.92)
        view.addSubview(hudView)
        NSLayoutConstraint.activate([
            hudView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            hudView.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            hudView.widthAnchor.constraint(lessThanOrEqualToConstant: 440)
        ])
    }

    private func setupFloatingGlassDock() {
        floatingDock.translatesAutoresizingMaskIntoConstraints = false
        floatingDock.onSmartSwitch = { [weak self] in
            Task { @MainActor in
                do {
                    _ = try await self?.coordinator.smartSwitch(target: .all)
                } catch {
                    self?.showHUD(message: error.localizedDescription, symbol: "exclamationmark.triangle.fill", tint: .systemOrange)
                }
            }
        }
        floatingDock.onRefresh = { [weak self] in
            Task { @MainActor in
                await self?.coordinator.refreshAllQuotas()
            }
        }
        floatingDock.onAddAccount = { [weak self] in
            self?.presentAddAccount()
        }
        view.addSubview(floatingDock)
        NSLayoutConstraint.activate([
            floatingDock.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -22),
            floatingDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20)
        ])
    }

    func showHUD(message: String, symbol: String, tint: UIColor = .label) {
        hudHideWorkItem?.cancel()
        hudView.configure(message: message, symbol: symbol, tint: tint)
        AppleStyle.springAnimate(duration: 0.44, bounce: 0.25) {
            self.hudView.alpha = 1
            self.hudView.transform = .identity
        }
        let work = DispatchWorkItem { [weak self] in
            AppleStyle.springAnimate(duration: 0.30, bounce: 0) {
                self?.hudView.alpha = 0
                self?.hudView.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.95, y: 0.95)
            }
        }
        hudHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }
}

// MARK: - Native Apple Sidebar (Custom Pill Cells — Zero Vibrancy Crash, Zero Flicker)

private final class SidebarViewController: UIViewController, UICollectionViewDelegate {
    private enum SidebarSection: Int, CaseIterable, Hashable {
        case main
        case hosts
    }

    private enum SidebarItem: Hashable {
        case nav(NavigationSection)
        case hostHeader
        case host(TargetHost)
    }

    private struct SidebarMetadataSignature: Equatable {
        let accountCount: Int
        let telemetryTokens: UInt64
        let hostStates: [String]
    }

    private let coordinator: ManagerCoordinator
    var onSelectSection: ((NavigationSection) -> Void)?
    var onSelectHost: ((TargetHost) -> Void)?

    private var collectionView: UICollectionView?
    private var dataSource: UICollectionViewDiffableDataSource<SidebarSection, SidebarItem>?
    private var selectedSection: NavigationSection = .dashboard
    private var latestSnapshot: ManagerStateSnapshot
    private var lastSignature: SidebarMetadataSignature
    private var observerId: UUID?

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        let initial = coordinator.currentSnapshot()
        self.latestSnapshot = initial
        self.lastSignature = Self.makeSignature(from: initial)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let observerId {
            let coord = coordinator
            Task { @MainActor in coord.removeObserver(observerId) }
        }
    }

    private static func makeSignature(from snapshot: ManagerStateSnapshot) -> SidebarMetadataSignature {
        SidebarMetadataSignature(
            accountCount: snapshot.accounts.count,
            telemetryTokens: snapshot.todayTelemetry.totalTokens,
            hostStates: snapshot.hostStatuses.map { "\($0.host.rawValue)|\($0.running)|\($0.installed)|\($0.activeEmail ?? "")" }
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        navigationItem.titleView = SidebarBrandTitleView()
        navigationController?.navigationBar.prefersLargeTitles = false

        setupCollectionView()
        applyInitialSnapshot()
        highlight(section: selectedSection)

        observerId = coordinator.addObserver { [weak self] snapshot in
            guard let self else { return }
            self.latestSnapshot = snapshot
            let sig = Self.makeSignature(from: snapshot)
            if sig != self.lastSignature {
                self.lastSignature = sig
                self.updateVisibleCellsInPlace()
            }
        }
    }

    private func setupCollectionView() {
        let layout = UICollectionViewCompositionalLayout { sectionIndex, _ in
            let height: CGFloat = sectionIndex == SidebarSection.main.rawValue ? 38 : 46
            let item = NSCollectionLayoutItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(height))
            )
            let group = NSCollectionLayoutGroup.vertical(
                layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(height)),
                subitems: [item]
            )
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = sectionIndex == SidebarSection.main.rawValue ? 4 : 3
            section.contentInsets = NSDirectionalEdgeInsets(
                top: sectionIndex == SidebarSection.main.rawValue ? 8 : 14,
                leading: 10,
                bottom: 6,
                trailing: 10
            )
            return section
        }

        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.translatesAutoresizingMaskIntoConstraints = false
        cv.backgroundColor = .clear
        cv.delegate = self
        AppleStyle.applyScrollEdgeEffects(to: cv)
        view.addSubview(cv)
        self.collectionView = cv

        NSLayoutConstraint.activate([
            cv.topAnchor.constraint(equalTo: view.topAnchor),
            cv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cv.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let navReg = UICollectionView.CellRegistration<SidebarNavPillCell, NavigationSection> { [weak self] cell, _, section in
            guard let self else { return }
            self.configureNavCell(cell, section: section)
        }

        let headerReg = UICollectionView.CellRegistration<SidebarHeaderCell, String> { cell, _, title in
            cell.configure(title: title)
        }

        let hostReg = UICollectionView.CellRegistration<SidebarHostPillCell, TargetHost> { [weak self] cell, _, host in
            guard let self else { return }
            self.configureHostCell(cell, host: host)
        }

        dataSource = UICollectionViewDiffableDataSource<SidebarSection, SidebarItem>(collectionView: cv) { cv, indexPath, item in
            switch item {
            case .nav(let section):
                return cv.dequeueConfiguredReusableCell(using: navReg, for: indexPath, item: section)
            case .hostHeader:
                return cv.dequeueConfiguredReusableCell(using: headerReg, for: indexPath, item: "本地宿主")
            case .host(let host):
                return cv.dequeueConfiguredReusableCell(using: hostReg, for: indexPath, item: host)
            }
        }
    }

    private func configureNavCell(_ cell: SidebarNavPillCell, section: NavigationSection) {
        var badge: String?
        switch section {
        case .accounts:
            badge = "\(latestSnapshot.accounts.count)"
        case .telemetry where latestSnapshot.todayTelemetry.totalTokens > 0:
            badge = AppFormatters.compactCount(latestSnapshot.todayTelemetry.totalTokens)
        default:
            break
        }
        cell.configure(
            title: section.title,
            symbol: section.symbolName,
            badgeText: badge,
            isSelectedRow: section == selectedSection
        )
    }

    private func configureHostCell(_ cell: SidebarHostPillCell, host: TargetHost) {
        let status = latestSnapshot.hostStatuses.first(where: { $0.host == host })
        cell.configure(host: host, status: status)
    }

    private func applyInitialSnapshot() {
        guard let dataSource else { return }
        var snap = NSDiffableDataSourceSnapshot<SidebarSection, SidebarItem>()
        snap.appendSections([.main, .hosts])
        snap.appendItems(NavigationSection.allCases.map { .nav($0) }, toSection: .main)
        snap.appendItems([.hostHeader] + TargetHost.individualHosts.map { .host($0) }, toSection: .hosts)
        dataSource.apply(snap, animatingDifferences: false)
    }

    private func updateVisibleCellsInPlace() {
        guard let cv = collectionView, let ds = dataSource else { return }
        for indexPath in cv.indexPathsForVisibleItems {
            guard let item = ds.itemIdentifier(for: indexPath),
                  let cell = cv.cellForItem(at: indexPath) else { continue }
            switch item {
            case .nav(let section):
                if let c = cell as? SidebarNavPillCell { configureNavCell(c, section: section) }
            case .host(let host):
                if let c = cell as? SidebarHostPillCell { configureHostCell(c, host: host) }
            case .hostHeader:
                break
            }
        }
    }

    func highlight(section: NavigationSection) {
        selectedSection = section
        updateVisibleCellsInPlace()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let item = dataSource?.itemIdentifier(for: indexPath) else { return }
        switch item {
        case .nav(let section):
            selectedSection = section
            highlight(section: section)
            onSelectSection?(section)
        case .host(let host):
            onSelectHost?(host)
        case .hostHeader:
            break
        }
    }
}

// MARK: - Sidebar Custom Pill Cells

private final class SidebarNavPillCell: UICollectionViewCell {
    private let pillBackground = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let badgeLabel = UILabel()
    private var isSelectedRow = false
    private var isHovered = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        pillBackground.layer.cornerRadius = 10
        pillBackground.layer.cornerCurve = .continuous
        pillBackground.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pillBackground)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18)
        ])

        titleLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        badgeLabel.font = AppleStyle.tabularFont(size: 11.5, weight: .semibold)
        badgeLabel.textColor = .secondaryLabel
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [iconView, titleLabel, UIView(), badgeLabel])
        stack.axis = .horizontal
        stack.spacing = 9
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        pillBackground.addSubview(stack)

        NSLayoutConstraint.activate([
            pillBackground.topAnchor.constraint(equalTo: contentView.topAnchor),
            pillBackground.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            pillBackground.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pillBackground.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            stack.topAnchor.constraint(equalTo: pillBackground.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: pillBackground.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: pillBackground.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: pillBackground.trailingAnchor, constant: -10)
        ])

        contentView.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, symbol: String, badgeText: String?, isSelectedRow: Bool) {
        self.isSelectedRow = isSelectedRow
        let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: isSelectedRow ? .semibold : .medium)
        iconView.image = UIImage(systemName: symbol, withConfiguration: cfg)
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 13.5, weight: isSelectedRow ? .semibold : .medium)
        badgeLabel.text = badgeText
        badgeLabel.isHidden = (badgeText == nil)
        updateAppearance()
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if !isHovered { isHovered = true; updateAppearance() }
        case .ended, .cancelled, .failed:
            if isHovered { isHovered = false; updateAppearance() }
        default:
            break
        }
    }

    private func updateAppearance() {
        if isSelectedRow {
            pillBackground.backgroundColor = UIColor.tintColor.withAlphaComponent(0.16)
            iconView.tintColor = .tintColor
            titleLabel.textColor = .tintColor
            badgeLabel.textColor = .tintColor
        } else if isHovered {
            pillBackground.backgroundColor = UIColor.label.withAlphaComponent(0.06)
            iconView.tintColor = .label
            titleLabel.textColor = .label
            badgeLabel.textColor = .secondaryLabel
        } else {
            pillBackground.backgroundColor = .clear
            iconView.tintColor = .secondaryLabel
            titleLabel.textColor = .label
            badgeLabel.textColor = .secondaryLabel
        }
    }
}

private final class SidebarHeaderCell: UICollectionViewCell {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 11.5, weight: .semibold)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String) {
        label.text = title
    }
}

private final class SidebarHostPillCell: UICollectionViewCell {
    private let pillBackground = UIView()
    private let iconView = UIImageView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let pulseDot = LivePulseDotView(size: 7)
    private var isHovered = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        pillBackground.layer.cornerRadius = 10
        pillBackground.layer.cornerCurve = .continuous
        pillBackground.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pillBackground)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16)
        ])

        nameLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        nameLabel.textColor = .label

        subLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subLabel.textColor = .secondaryLabel
        subLabel.lineBreakMode = .byTruncatingMiddle

        let textCol = UIStackView(arrangedSubviews: [nameLabel, subLabel])
        textCol.axis = .vertical
        textCol.spacing = 1

        let stack = UIStackView(arrangedSubviews: [iconView, textCol, UIView(), pulseDot])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        pillBackground.addSubview(stack)

        NSLayoutConstraint.activate([
            pillBackground.topAnchor.constraint(equalTo: contentView.topAnchor),
            pillBackground.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            pillBackground.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pillBackground.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            stack.topAnchor.constraint(equalTo: pillBackground.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: pillBackground.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: pillBackground.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: pillBackground.trailingAnchor, constant: -10)
        ])

        contentView.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(host: TargetHost, status: HostActiveStatus?) {
        let running = status?.running == true
        let installed = status?.installed == true
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        iconView.image = UIImage(systemName: host.symbolName, withConfiguration: cfg)
        iconView.tintColor = running ? .systemGreen : .secondaryLabel
        nameLabel.text = host.displayName
        subLabel.text = status?.activeEmail ?? (running ? "运行中" : (installed ? "已安装" : "未检测"))
        let dotColor: UIColor = running ? .systemGreen : (installed ? .systemOrange : .quaternaryLabel)
        pulseDot.configure(color: dotColor, pulsing: running)
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if !isHovered {
                isHovered = true
                pillBackground.backgroundColor = UIColor.label.withAlphaComponent(0.06)
            }
        case .ended, .cancelled, .failed:
            if isHovered {
                isHovered = false
                pillBackground.backgroundColor = .clear
            }
        default:
            break
        }
    }
}

// MARK: - macOS 26 UIGlassEffect HUD Capsule

private final class LiquidGlassHUDView: UIVisualEffectView {
    private let iconView = UIImageView()
    private let label = UILabel()

    init() {
        let glass = UIGlassEffect(style: .regular)
        glass.isInteractive = true
        super.init(effect: glass)
        layer.cornerCurve = .continuous
        clipsToBounds = true

        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)

        label.font = .preferredFont(forTextStyle: .subheadline).withWeight(.medium)
        label.textColor = .label
        label.numberOfLines = 2

        let stack = UIStackView(arrangedSubviews: [iconView, label])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func configure(message: String, symbol: String, tint: UIColor) {
        iconView.image = UIImage(systemName: symbol)
        iconView.tintColor = tint
        iconView.playSpringBounce()
        label.text = message
    }
}

// MARK: - macOS 26 UIGlassContainerEffect Floating Quick-Action Dock

private final class LiquidGlassActionDock: UIVisualEffectView {
    var onSmartSwitch: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onAddAccount: (() -> Void)?

    private let smartButton = UIButton(type: .system)
    private let refreshButton = UIButton(type: .system)
    private let addButton = UIButton(type: .system)
    private var isRefreshing = false

    init() {
        let container = UIGlassContainerEffect()
        container.spacing = 10
        super.init(effect: container)

        smartButton.configuration = AppleStyle.glassButtonConfiguration(prominent: true, title: "智能切号", symbol: "bolt.fill", size: .medium)
        smartButton.addTarget(self, action: #selector(tapSmart), for: .touchUpInside)

        refreshButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: nil, symbol: "arrow.clockwise", size: .medium)
        refreshButton.addTarget(self, action: #selector(tapRefresh), for: .touchUpInside)

        addButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: nil, symbol: "plus", size: .medium)
        addButton.addTarget(self, action: #selector(tapAdd), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [refreshButton, addButton, smartButton])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSmartSwitchEnabled(_ enabled: Bool) {
        smartButton.isEnabled = enabled
    }

    func setRefreshing(_ refreshing: Bool) {
        guard isRefreshing != refreshing else { return }
        isRefreshing = refreshing
        refreshButton.imageView?.setContinuousSpin(refreshing)
    }

    @objc private func tapSmart() {
        smartButton.imageView?.playSpringBounce()
        onSmartSwitch?()
    }

    @objc private func tapRefresh() {
        refreshButton.imageView?.playSingleSpin()
        onRefresh?()
    }

    @objc private func tapAdd() {
        addButton.imageView?.playSpringBounce()
        onAddAccount?()
    }
}

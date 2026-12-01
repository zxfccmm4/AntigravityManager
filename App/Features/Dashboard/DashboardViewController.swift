import AntigravityCore
import UIKit

/// Apple Health / Control Center + macOS 26 Liquid Glass 风格概览页。
/// 采用原地平滑更新机制（零结构跳动），突出展示当前活跃账号 5h/7d 双窗口与四宿主实时状态卡片。
final class DashboardViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Int, CaseIterable, Hashable {
        case metrics
        case spotlight
        case hosts

        var title: String? {
            switch self {
            case .metrics: return nil
            case .spotlight: return "活跃账号与智能调度"
            case .hosts: return "本地四宿主"
            }
        }

        var subtitle: String? {
            switch self {
            case .hosts: return "实时检测运行状态，支持单宿主独立无感热切"
            default: return nil
            }
        }
    }

    private enum Item: Hashable {
        case metric(MetricKind)
        case activeAccount
        case smartPick
        case host(TargetHost)
    }

    private enum MetricKind: Int, CaseIterable, Hashable {
        case accounts
        case gemini
        case claude
        case telemetry
    }

    private let coordinator: ManagerCoordinator
    private var observerId: UUID?
    private var snapshot: ManagerStateSnapshot
    private var didApplyInitialSnapshot = false
    private var didRunEntranceAnimation = false

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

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
        title = "概览"
        view.backgroundColor = AppleStyle.groupedBackground

        setupCollectionView()
        applyInitialSnapshot()

        observerId = coordinator.addObserver { [weak self] next in
            guard let self else { return }
            self.snapshot = next
            self.updateVisibleCellsInPlace()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didRunEntranceAnimation else { return }
        didRunEntranceAnimation = true
        animateEntrance()
    }

    private func animateEntrance() {
        let sortedCells = collectionView.visibleCells.sorted { a, b in
            if abs(a.frame.minY - b.frame.minY) > 12 {
                return a.frame.minY < b.frame.minY
            }
            return a.frame.minX < b.frame.minX
        }
        for (idx, cell) in sortedCells.enumerated() {
            cell.alpha = 0
            cell.transform = CGAffineTransform(translationX: 0, y: 12)
            AppleStyle.springAnimate(duration: 0.46, bounce: 0.14, delay: Double(idx) * 0.035) {
                cell.alpha = 1
                cell.transform = .identity
            }
        }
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

        let metricReg = UICollectionView.CellRegistration<SummaryMetricCell, MetricKind> { [weak self] cell, _, kind in
            guard let self else { return }
            self.configureMetricCell(cell, kind: kind, animated: false)
        }

        let activeReg = UICollectionView.CellRegistration<ActiveAccountCardCell, Void> { [weak self] cell, _, _ in
            guard let self else { return }
            self.configureActiveCell(cell, animated: false)
        }

        let smartReg = UICollectionView.CellRegistration<SmartPickCardCell, Void> { [weak self] cell, _, _ in
            guard let self else { return }
            self.configureSmartPickCell(cell)
        }

        let hostReg = UICollectionView.CellRegistration<HostStatusCardCell, TargetHost> { [weak self] cell, _, host in
            guard let self else { return }
            self.configureHostCell(cell, host: host)
        }

        let headerReg = UICollectionView.SupplementaryRegistration<NativeSectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, indexPath in
            if let sec = Section(rawValue: indexPath.section), let title = sec.title {
                view.configure(title: title, subtitle: sec.subtitle)
            }
        }

        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { cv, indexPath, item in
            switch item {
            case .metric(let kind):
                return cv.dequeueConfiguredReusableCell(using: metricReg, for: indexPath, item: kind)
            case .activeAccount:
                return cv.dequeueConfiguredReusableCell(using: activeReg, for: indexPath, item: ())
            case .smartPick:
                return cv.dequeueConfiguredReusableCell(using: smartReg, for: indexPath, item: ())
            case .host(let host):
                return cv.dequeueConfiguredReusableCell(using: hostReg, for: indexPath, item: host)
            }
        }

        dataSource.supplementaryViewProvider = { cv, kind, indexPath in
            guard kind == UICollectionView.elementKindSectionHeader else { return nil }
            return cv.dequeueConfiguredReusableSupplementary(using: headerReg, for: indexPath)
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { sectionIndex, env in
            guard let sectionType = Section(rawValue: sectionIndex) else { return nil }
            let width = env.container.effectiveContentSize.width

            switch sectionType {
            case .metrics:
                let columns = width >= 760 ? 4 : 2
                let item = NSCollectionLayoutItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .absolute(118))
                )
                let group = NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(118)),
                    repeatingSubitem: item,
                    count: columns
                )
                group.interItemSpacing = .fixed(12)
                let section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = 12
                section.contentInsetsReference = .safeArea
                section.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 8, trailing: 20)
                return section

            case .spotlight:
                let item = NSCollectionLayoutItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(170))
                )
                let group = NSCollectionLayoutGroup.vertical(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(170)),
                    subitems: [item]
                )
                let section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = 12
                section.contentInsetsReference = .safeArea
                section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 20, bottom: 10, trailing: 20)
                let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(40))
                section.boundarySupplementaryItems = [
                    NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
                ]
                return section

            case .hosts:
                let columns = width >= 860 ? 4 : 2
                let item = NSCollectionLayoutItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .absolute(108))
                )
                let group = NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(108)),
                    repeatingSubitem: item,
                    count: columns
                )
                group.interItemSpacing = .fixed(12)
                let section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = 12
                section.contentInsetsReference = .safeArea
                section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 20, bottom: 20, trailing: 20)
                let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(50))
                section.boundarySupplementaryItems = [
                    NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
                ]
                return section
            }
        }
    }

    private func applyInitialSnapshot() {
        guard !didApplyInitialSnapshot else { return }
        didApplyInitialSnapshot = true
        var diff = NSDiffableDataSourceSnapshot<Section, Item>()
        diff.appendSections([.metrics, .spotlight, .hosts])
        diff.appendItems(MetricKind.allCases.map { .metric($0) }, toSection: .metrics)
        diff.appendItems([.activeAccount, .smartPick], toSection: .spotlight)
        diff.appendItems(TargetHost.individualHosts.map { .host($0) }, toSection: .hosts)
        dataSource.apply(diff, animatingDifferences: false)
    }

    /// Updates all visible cells in-place without triggering UICollectionView layout recalculation jumps.
    private func updateVisibleCellsInPlace() {
        guard isViewLoaded, didApplyInitialSnapshot else { return }
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let item = dataSource.itemIdentifier(for: indexPath),
                  let cell = collectionView.cellForItem(at: indexPath) else { continue }
            switch item {
            case .metric(let kind):
                if let c = cell as? SummaryMetricCell {
                    configureMetricCell(c, kind: kind, animated: true)
                }
            case .activeAccount:
                if let c = cell as? ActiveAccountCardCell {
                    configureActiveCell(c, animated: true)
                }
            case .smartPick:
                if let c = cell as? SmartPickCardCell {
                    configureSmartPickCell(c)
                }
            case .host(let host):
                if let c = cell as? HostStatusCardCell {
                    configureHostCell(c, host: host)
                }
            }
        }
    }

    private func configureMetricCell(_ cell: SummaryMetricCell, kind: MetricKind, animated: Bool) {
        let snap = snapshot
        switch kind {
        case .accounts:
            let healthy = snap.healthyAccountCount
            let total = snap.accounts.count
            let ratio = total > 0 ? CGFloat(healthy) / CGFloat(total) : 0
            cell.configure(
                title: "可用账号",
                symbol: "person.2.fill",
                tint: .systemBlue,
                numericValue: Double(healthy),
                formatter: { "\(Int($0.rounded()))/\(total)" },
                subtitle: total == 0 ? "尚未添加账号" : "健康 \(healthy) · 受限 \(total - healthy)",
                progress: ratio,
                animated: animated
            )
        case .gemini:
            let pct = snap.avgGeminiPercentage
            cell.configure(
                title: "Gemini 均值",
                symbol: "sparkles",
                tint: AppleStyle.geminiTint,
                numericValue: pct,
                formatter: { "\(Int($0.rounded()))%" },
                subtitle: "健康账号有效池余量",
                progress: CGFloat(pct / 100.0),
                animated: animated
            )
        case .claude:
            let pct = snap.avgClaudePercentage
            cell.configure(
                title: "Claude 均值",
                symbol: "brain.head.profile",
                tint: AppleStyle.claudeTint,
                numericValue: pct,
                formatter: { "\(Int($0.rounded()))%" },
                subtitle: "健康账号有效池余量",
                progress: CGFloat(pct / 100.0),
                animated: animated
            )
        case .telemetry:
            let t = snap.todayTelemetry
            cell.configure(
                title: "今日 Token",
                symbol: "waveform.path.ecg",
                tint: .systemGreen,
                numericValue: Double(t.totalTokens),
                formatter: { AppFormatters.compactCount(UInt64(max(0, $0))) },
                subtitle: String(format: "缓存 %.1f%% · %.0f tok/s", t.cacheHitRate, t.avgTps),
                progress: CGFloat(min(max(t.cacheHitRate / 100.0, 0), 1)),
                animated: animated
            )
        }
    }

    private func configureActiveCell(_ cell: ActiveAccountCardCell, animated: Bool) {
        let active = snapshot.primaryActiveAccount
        let activeHosts = active.map { acc in
            snapshot.hostStatuses.compactMap { s -> TargetHost? in
                (s.matchedAccountId == acc.id || s.activeEmail?.lowercased() == acc.email.lowercased()) ? s.host : nil
            }
        } ?? []
        cell.configure(account: active, activeHosts: activeHosts, animated: animated)
    }

    private func configureSmartPickCell(_ cell: SmartPickCardCell) {
        cell.configure(
            snapshot: snapshot,
            onChangeStrategy: { [weak self] strategy in
                try? self?.coordinator.updateConfig { $0.defaultStrategy = strategy }
            },
            onChangePool: { [weak self] pref in
                try? self?.coordinator.updateConfig { $0.defaultPoolPreference = pref }
            },
            onSmartSwitch: { [weak self] in
                self?.performSmartSwitch(target: .all)
            }
        )
    }

    private func configureHostCell(_ cell: HostStatusCardCell, host: TargetHost) {
        let status = snapshot.hostStatuses.first(where: { $0.host == host })
        cell.configure(
            host: host,
            status: status,
            switchMenu: makeHostSwitchMenu(for: host),
            hasAccounts: !snapshot.accounts.isEmpty
        )
    }

    private func makeHostSwitchMenu(for host: TargetHost) -> UIMenu {
        var actions: [UIMenuElement] = []
        if snapshot.recommendation != nil {
            actions.append(UIAction(title: "智能推荐热切", image: UIImage(systemName: "bolt.fill")) { [weak self] _ in
                self?.performSmartSwitch(target: host)
            })
        }
        let healthy = snapshot.accounts.filter { !$0.isRestricted }
        if !healthy.isEmpty {
            let pickMenu = UIMenu(options: .displayInline, children: healthy.prefix(10).map { acc in
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                let g5 = gs.fiveHourPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                let g7 = gs.weeklyPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                let c5 = cs.fiveHourPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                let c7 = cs.weeklyPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                return UIAction(title: acc.email, subtitle: "\(acc.tier.rawValue) · G \(g5)/\(g7) · C \(c5)/\(c7)") { [weak self] _ in
                    self?.performSwitch(accountId: acc.id, target: host)
                }
            })
            actions.append(pickMenu)
        }
        return UIMenu(title: "切换 \(host.displayName)", children: actions)
    }

    private func performSmartSwitch(target: TargetHost) {
        Task { @MainActor in
            do {
                _ = try await coordinator.smartSwitch(target: target)
            } catch {
                NotificationCenter.default.post(name: .antigravityShowToast, object: error.localizedDescription)
            }
        }
    }

    private func performSwitch(accountId: String, target: TargetHost) {
        Task { @MainActor in
            do {
                try await coordinator.switchAccount(id: accountId, target: target)
            } catch {
                NotificationCenter.default.post(name: .antigravityShowToast, object: error.localizedDescription)
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        if case .activeAccount = item, let acc = snapshot.primaryActiveAccount {
            let detail = AccountDetailViewController(coordinator: coordinator, accountId: acc.id)
            navigationController?.pushViewController(detail, animated: true)
        }
    }
}

// MARK: - Interactive Summary Metric Cell (Apple Health Style)

private final class SummaryMetricCell: InteractiveAppleCardCell {
    private let iconTile = SettingsIconView(symbolName: "sparkles", backgroundColor: .systemBlue, size: 24)
    private let titleLabel = UILabel()
    private let valueLabel = AnimatedCounterLabel()
    private let subtitleLabel = UILabel()
    private let progressBar = SmoothCapsuleProgressBar(height: 5)

    override init(frame: CGRect) {
        super.init(frame: frame)

        titleLabel.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        titleLabel.textColor = .secondaryLabel

        let header = UIStackView(arrangedSubviews: [iconTile, titleLabel, UIView()])
        header.axis = .horizontal
        header.spacing = 7
        header.alignment = .center

        valueLabel.font = AppleStyle.roundedTabularFont(size: 27, weight: .bold)
        valueLabel.textColor = .label
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.72

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.lineBreakMode = .byTruncatingTail

        let stack = UIStackView(arrangedSubviews: [header, valueLabel, progressBar, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        title: String,
        symbol: String,
        tint: UIColor,
        numericValue: Double,
        formatter: @escaping (Double) -> String,
        subtitle: String,
        progress: CGFloat,
        animated: Bool
    ) {
        iconTile.update(symbolName: symbol, backgroundColor: tint)
        titleLabel.text = title
        valueLabel.setAnimatedValue(numericValue, formatter: formatter)
        subtitleLabel.text = subtitle
        progressBar.setProgress(progress, tint: tint, animated: animated)
    }
}

// MARK: - Active Account Spotlight Card (Dual 5h/7d Windows)

private final class ActiveAccountCardCell: InteractiveAppleCardCell {
    private let monogram = AccountMonogramView(size: 38)
    private let titleLabel = UILabel()
    private let tierBadge = NativeCapsuleBadge()
    private let hostBadge = NativeCapsuleBadge()
    private let subtitleLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let geminiPanel = DualWindowQuotaCardView(compact: false)
    private let claudePanel = DualWindowQuotaCardView(compact: false)

    override init(frame: CGRect) {
        super.init(frame: frame)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .label
        titleLabel.lineBreakMode = .byTruncatingMiddle

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = .secondaryLabel

        chevron.tintColor = .tertiaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)

        let nameRow = UIStackView(arrangedSubviews: [titleLabel, tierBadge, hostBadge, UIView()])
        nameRow.axis = .horizontal
        nameRow.spacing = 6
        nameRow.alignment = .center

        let metaCol = UIStackView(arrangedSubviews: [nameRow, subtitleLabel])
        metaCol.axis = .vertical
        metaCol.spacing = 2

        let header = UIStackView(arrangedSubviews: [monogram, metaCol, chevron])
        header.axis = .horizontal
        header.spacing = 12
        header.alignment = .center

        let metersRow = UIStackView(arrangedSubviews: [geminiPanel, claudePanel])
        metersRow.axis = .horizontal
        metersRow.distribution = .fillEqually
        metersRow.spacing = 12

        let stack = UIStackView(arrangedSubviews: [header, metersRow])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(account: Account?, activeHosts: [TargetHost], animated: Bool) {
        let empty = DualPoolWindowSnapshot()
        if let acc = account {
            baseAccentBorderColor = activeHosts.isEmpty ? nil : .systemGreen
            monogram.configure(email: acc.email, tier: acc.tier, restricted: acc.isRestricted)
            titleLabel.text = acc.email
            tierBadge.isHidden = false
            tierBadge.configure(text: acc.tier.rawValue, color: AppleStyle.tierColor(for: acc.tier))
            if activeHosts.isEmpty {
                hostBadge.isHidden = true
            } else {
                hostBadge.isHidden = false
                hostBadge.configure(text: "● " + activeHosts.map(\.displayName).joined(separator: "·"), color: .systemGreen)
            }
            subtitleLabel.text = "当前活跃账号 · 优先级 P\(acc.priority) · 上次同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))"
            chevron.isHidden = false
            geminiPanel.configure(poolName: "Gemini", symbol: "sparkles", tint: AppleStyle.geminiTint, snapshot: acc.quota?.dualPoolSnapshot(for: .gemini) ?? empty, animated: animated)
            claudePanel.configure(poolName: "Claude", symbol: "brain.head.profile", tint: AppleStyle.claudeTint, snapshot: acc.quota?.dualPoolSnapshot(for: .claude) ?? empty, animated: animated)
        } else {
            baseAccentBorderColor = nil
            monogram.configure(email: "A", tier: .free, restricted: false)
            titleLabel.text = "尚未绑定活跃账号"
            tierBadge.isHidden = true
            hostBadge.isHidden = true
            subtitleLabel.text = "点击工具栏「+」通过 Google OAuth 或 Refresh Token 添加首个账号"
            chevron.isHidden = true
            geminiPanel.configure(poolName: "Gemini", symbol: "sparkles", tint: AppleStyle.geminiTint, snapshot: empty, animated: false)
            claudePanel.configure(poolName: "Claude", symbol: "brain.head.profile", tint: AppleStyle.claudeTint, snapshot: empty, animated: false)
        }
    }
}

// MARK: - Smart Pick Card Cell

private final class SmartPickCardCell: InteractiveAppleCardCell {
    private let iconTile = SettingsIconView(symbolName: "bolt.fill", backgroundColor: .systemIndigo, size: 36)
    private let titleLabel = UILabel()
    private let reasonLabel = UILabel()
    private let strategyButton = UIButton(type: .system)
    private let poolButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)
    private var onSmartSwitch: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .label
        titleLabel.lineBreakMode = .byTruncatingMiddle

        reasonLabel.font = .preferredFont(forTextStyle: .footnote)
        reasonLabel.textColor = .secondaryLabel
        reasonLabel.numberOfLines = 1
        reasonLabel.lineBreakMode = .byTruncatingTail

        let textCol = UIStackView(arrangedSubviews: [titleLabel, reasonLabel])
        textCol.axis = .vertical
        textCol.spacing = 2

        strategyButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: "策略", size: .small)
        strategyButton.showsMenuAsPrimaryAction = true

        poolButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: "偏好", size: .small)
        poolButton.showsMenuAsPrimaryAction = true

        switchButton.configuration = AppleStyle.glassButtonConfiguration(prominent: true, title: "一键智能热切", symbol: "bolt.fill", size: .small)
        switchButton.addTarget(self, action: #selector(handleSwitch), for: .touchUpInside)

        let controls = UIStackView(arrangedSubviews: [strategyButton, poolButton, UIView(), switchButton])
        controls.axis = .horizontal
        controls.spacing = 8
        controls.alignment = .center

        let header = UIStackView(arrangedSubviews: [iconTile, textCol])
        header.axis = .horizontal
        header.spacing = 12
        header.alignment = .center

        let stack = UIStackView(arrangedSubviews: [header, controls])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        snapshot: ManagerStateSnapshot,
        onChangeStrategy: @escaping (SwitchStrategy) -> Void,
        onChangePool: @escaping (ModelPoolPreference) -> Void,
        onSmartSwitch: @escaping () -> Void
    ) {
        self.onSmartSwitch = onSmartSwitch

        if let rec = snapshot.recommendation {
            titleLabel.text = "推荐切换：\(rec.account.email)"
            reasonLabel.text = "\(rec.account.tier.rawValue) · \(rec.reason)"
            switchButton.isEnabled = true
        } else {
            titleLabel.text = "Smart Pick 智能推荐"
            reasonLabel.text = "添加健康账号后将自动按策略推荐最佳切换目标"
            switchButton.isEnabled = false
        }

        strategyButton.configuration?.title = "策略：\(snapshot.config.defaultStrategy.displayName)"
        strategyButton.menu = UIMenu(children: SwitchStrategy.allCases.map { s in
            UIAction(title: s.displayName, state: s == snapshot.config.defaultStrategy ? .on : .off) { _ in
                onChangeStrategy(s)
            }
        })

        poolButton.configuration?.title = "偏好：\(snapshot.config.defaultPoolPreference.displayName)"
        poolButton.menu = UIMenu(children: ModelPoolPreference.allCases.map { p in
            UIAction(title: p.displayName, state: p == snapshot.config.defaultPoolPreference ? .on : .off) { _ in
                onChangePool(p)
            }
        })
    }

    @objc private func handleSwitch() {
        iconTile.bounce()
        switchButton.imageView?.playSpringBounce()
        onSmartSwitch?()
    }
}

// MARK: - Interactive Control Center Host Card Cell

private final class HostStatusCardCell: InteractiveAppleCardCell {
    private let iconTile = SettingsIconView(symbolName: "macwindow", backgroundColor: .systemGray, size: 30)
    private let nameLabel = UILabel()
    private let pulseDot = LivePulseDotView(size: 7)
    private let stateLabel = UILabel()
    private let emailLabel = UILabel()
    private let switchButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)

        nameLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        nameLabel.textColor = .label
        nameLabel.lineBreakMode = .byTruncatingTail

        stateLabel.font = .preferredFont(forTextStyle: .caption2).withWeight(.semibold)

        let statusRow = UIStackView(arrangedSubviews: [pulseDot, stateLabel])
        statusRow.axis = .horizontal
        statusRow.spacing = 5
        statusRow.alignment = .center

        let titleCol = UIStackView(arrangedSubviews: [nameLabel, statusRow])
        titleCol.axis = .vertical
        titleCol.spacing = 2

        switchButton.configuration = AppleStyle.glassButtonConfiguration(prominent: false, title: "切号", symbol: "bolt.fill", size: .mini)
        switchButton.showsMenuAsPrimaryAction = true

        let topRow = UIStackView(arrangedSubviews: [iconTile, titleCol, UIView(), switchButton])
        topRow.axis = .horizontal
        topRow.spacing = 9
        topRow.alignment = .center

        emailLabel.font = AppleStyle.tabularFont(size: 11.5, weight: .medium)
        emailLabel.textColor = .secondaryLabel
        emailLabel.lineBreakMode = .byTruncatingMiddle

        let stack = UIStackView(arrangedSubviews: [topRow, emailLabel])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(host: TargetHost, status: HostActiveStatus?, switchMenu: UIMenu, hasAccounts: Bool) {
        let running = status?.running == true
        let installed = status?.installed == true
        let tint: UIColor = running ? .systemGreen : (installed ? .systemBlue : .systemGray3)

        baseAccentBorderColor = running ? .systemGreen : nil
        iconTile.update(symbolName: host.symbolName, backgroundColor: tint)
        nameLabel.text = host.displayName
        pulseDot.configure(color: tint, pulsing: running)
        stateLabel.text = running ? "运行中" : (installed ? "已安装" : "未检测")
        stateLabel.textColor = running ? .systemGreen : (installed ? .secondaryLabel : .tertiaryLabel)
        emailLabel.text = status?.activeEmail ?? "未绑定账号"

        switchButton.menu = switchMenu
        switchButton.isEnabled = hasAccounts
    }
}

import AntigravityCore
import UIKit

/// Apple 屏幕使用时间 / macOS 26 Liquid Glass 风格本地遥测页。
/// 支持平滑滚动数字、24 小时柱状图悬停/点击检视气泡、平滑弹簧进度条与零跳动刷新。
final class TelemetryViewController: UIViewController {
    private enum Section: Int, CaseIterable, Hashable {
        case kpis
        case hourlyChart
        case breakdown
    }

    private enum Perspective: Int, CaseIterable {
        case models
        case tools
        case workspaces
        case ledger

        var title: String {
            switch self {
            case .models: return "模型排行"
            case .tools: return "工具调用"
            case .workspaces: return "工作区"
            case .ledger: return "实时流水"
            }
        }
    }

    private enum KPIKind: Int, CaseIterable, Hashable {
        case tokens, cacheRate, speed, turns
    }

    private enum Item: Hashable {
        case kpi(KPIKind)
        case chart
        case perspectivePicker
        case modelRow(String)
        case toolRow(String)
        case workspaceRow(String)
        case ledgerRow(String)
        case emptyRow(String)
    }

    private let coordinator: ManagerCoordinator
    private var selectedRange: TelemetryRange = .today
    private var perspective: Perspective = .models
    private var snapshot: TelemetrySnapshot = .empty(range: .today)
    private var didRunEntranceAnimation = false

    private let rangeSegment = UISegmentedControl(items: TelemetryRange.allCases.map(\.displayName))
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "遥测"
        view.backgroundColor = AppleStyle.groupedBackground

        setupNavBar()
        setupCollectionView()
        applySnapshot(animated: false)
        reloadData()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didRunEntranceAnimation else { return }
        didRunEntranceAnimation = true
        let kpiCells = collectionView.visibleCells
            .compactMap { $0 as? TelemetryKPICell }
            .sorted { $0.frame.minX < $1.frame.minX }
        for (idx, cell) in kpiCells.enumerated() {
            cell.alpha = 0
            cell.transform = CGAffineTransform(translationX: 0, y: 12)
            AppleStyle.springAnimate(duration: 0.44, bounce: 0.14, delay: Double(idx) * 0.04) {
                cell.alpha = 1
                cell.transform = .identity
            }
        }
    }

    private func setupNavBar() {
        rangeSegment.selectedSegmentIndex = 0
        rangeSegment.addTarget(self, action: #selector(rangeChanged), for: .valueChanged)
        navigationItem.titleView = rangeSegment

        let exportBtn = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            style: .plain,
            target: self,
            action: #selector(exportReportCard)
        )
        let refreshBtn = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(reloadData)
        )
        navigationItem.rightBarButtonItems = [exportBtn, refreshBtn]
    }

    private func setupCollectionView() {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = AppleStyle.groupedBackground
        collectionView.contentInsetAdjustmentBehavior = .automatic
        collectionView.contentInset.bottom = 84
        AppleStyle.applyScrollEdgeEffects(to: collectionView)
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let kpiReg = UICollectionView.CellRegistration<TelemetryKPICell, KPIKind> { [weak self] cell, _, kind in
            guard let self else { return }
            self.configureKPICell(cell, kind: kind)
        }

        let chartReg = UICollectionView.CellRegistration<NativeHourlyBarChartCell, Void> { [weak self] cell, _, _ in
            guard let snap = self?.snapshot else { return }
            cell.configure(buckets: snap.hourlyBuckets)
        }

        let pickerReg = UICollectionView.CellRegistration<PerspectivePickerCell, Void> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(titles: Perspective.allCases.map(\.title), selectedIndex: self.perspective.rawValue) { [weak self] idx in
                self?.perspective = Perspective(rawValue: idx) ?? .models
                self?.applySnapshot(animated: true)
            }
        }

        let shareRowReg = UICollectionView.CellRegistration<TelemetryProgressRowCell, (String, String, String, CGFloat, UIColor)> { cell, _, info in
            cell.configure(title: info.0, subtitle: info.1, trailing: info.2, ratio: info.3, tint: info.4)
        }

        let emptyReg = UICollectionView.CellRegistration<UICollectionViewListCell, String> { cell, _, text in
            var cfg = UIListContentConfiguration.cell()
            cfg.text = text
            cfg.textProperties.color = .secondaryLabel
            cfg.textProperties.alignment = .center
            cell.contentConfiguration = cfg
        }

        let headerReg = UICollectionView.SupplementaryRegistration<NativeSectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, indexPath in
            if indexPath.section == Section.hourlyChart.rawValue {
                view.configure(title: "24 小时用量分布", subtitle: "悬停或点按任意时段柱条可检视详细消耗与缓存命中率")
            } else if indexPath.section == Section.breakdown.rawValue {
                view.configure(title: "多维明细分析")
            }
        }

        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { [weak self] cv, indexPath, item in
            guard let self else { return nil }
            switch item {
            case .kpi(let kind):
                return cv.dequeueConfiguredReusableCell(using: kpiReg, for: indexPath, item: kind)
            case .chart:
                return cv.dequeueConfiguredReusableCell(using: chartReg, for: indexPath, item: ())
            case .perspectivePicker:
                return cv.dequeueConfiguredReusableCell(using: pickerReg, for: indexPath, item: ())
            case .modelRow(let id):
                let maxT = max(1, self.snapshot.models.first?.totalTokens ?? 1)
                if let m = self.snapshot.models.first(where: { $0.id == id }) {
                    let sub = String(format: "缓存 %.1f%% · 均值 %.1f tok/s (峰值 %.1f) · %llu 轮", m.cacheHitRate, m.avgTps, m.peakTps, m.turns)
                    return cv.dequeueConfiguredReusableCell(using: shareRowReg, for: indexPath, item: (m.model, sub, AppFormatters.compactCount(m.totalTokens), CGFloat(m.totalTokens) / CGFloat(maxT), .systemBlue))
                }
                return cv.dequeueConfiguredReusableCell(using: emptyReg, for: indexPath, item: "—")
            case .toolRow(let name):
                let maxC = max(1, self.snapshot.tools.first?.calls ?? 1)
                if let t = self.snapshot.tools.first(where: { $0.name == name }) {
                    let sub = t.errors > 0 ? "异常 \(t.errors) 次" : "执行正常"
                    return cv.dequeueConfiguredReusableCell(using: shareRowReg, for: indexPath, item: (t.name, sub, "\(t.calls) 次", CGFloat(t.calls) / CGFloat(maxC), t.errors > 0 ? .systemOrange : .systemIndigo))
                }
                return cv.dequeueConfiguredReusableCell(using: emptyReg, for: indexPath, item: "—")
            case .workspaceRow(let ws):
                let maxW = max(1, self.snapshot.workspaces.first?.totalTokens ?? 1)
                if let w = self.snapshot.workspaces.first(where: { $0.workspace == ws }) {
                    let sub = "\(w.sessions) 个会话 · \(w.turns) 轮 · 主力 \(w.topModel)"
                    return cv.dequeueConfiguredReusableCell(using: shareRowReg, for: indexPath, item: ("会话组 \(w.workspace)", sub, AppFormatters.compactCount(w.totalTokens), CGFloat(w.totalTokens) / CGFloat(maxW), .systemTeal))
                }
                return cv.dequeueConfiguredReusableCell(using: emptyReg, for: indexPath, item: "—")
            case .ledgerRow(let id):
                if let turn = self.snapshot.recentTurns.first(where: { $0.id == id }) {
                    let sub = String(format: "%@ · 缓存 %.1f%% · %.1f tok/s", turn.timeLabel, turn.cacheHitRate, turn.tps)
                    let ratio = CGFloat(min(max(turn.cacheHitRate / 100.0, 0), 1))
                    return cv.dequeueConfiguredReusableCell(using: shareRowReg, for: indexPath, item: (turn.model, sub, AppFormatters.compactCount(turn.totalTokens), ratio, .systemGreen))
                }
                return cv.dequeueConfiguredReusableCell(using: emptyReg, for: indexPath, item: "—")
            case .emptyRow(let text):
                return cv.dequeueConfiguredReusableCell(using: emptyReg, for: indexPath, item: text)
            }
        }

        dataSource.supplementaryViewProvider = { cv, kind, indexPath in
            guard kind == UICollectionView.elementKindSectionHeader else { return nil }
            return cv.dequeueConfiguredReusableSupplementary(using: headerReg, for: indexPath)
        }
    }

    private func configureKPICell(_ cell: TelemetryKPICell, kind: KPIKind) {
        let snap = snapshot
        switch kind {
        case .tokens:
            cell.configure(
                title: "总 Token",
                symbol: "sum",
                tint: .systemBlue,
                numericValue: Double(snap.totalTokens),
                formatter: { AppFormatters.compactCount(UInt64(max(0, $0))) },
                footnote: "输入 \(AppFormatters.compactCount(snap.totalInputTokens)) · 输出 \(AppFormatters.compactCount(snap.totalOutputTokens))"
            )
        case .cacheRate:
            cell.configure(
                title: "缓存命中率",
                symbol: "bolt.shield.fill",
                tint: .systemGreen,
                numericValue: snap.cacheHitRate,
                formatter: { String(format: "%.1f%%", $0) },
                footnote: "缓存复用 \(AppFormatters.compactCount(snap.totalCacheTokens))"
            )
        case .speed:
            cell.configure(
                title: "生成速率",
                symbol: "speedometer",
                tint: .systemOrange,
                numericValue: snap.avgTps,
                formatter: { String(format: "%.1f tok/s", $0) },
                footnote: "平均 TTFT \(snap.avgTtftMs) ms"
            )
        case .turns:
            cell.configure(
                title: "会话轮次",
                symbol: "bubble.left.and.text.bubble.right.fill",
                tint: .systemPurple,
                numericValue: Double(snap.totalTurns),
                formatter: { "\(Int($0.rounded()))" },
                footnote: "扫描 \(snap.scannedFiles) 个本地日志"
            )
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { sectionIndex, env in
            guard let sec = Section(rawValue: sectionIndex) else { return nil }
            let width = env.container.effectiveContentSize.width

            switch sec {
            case .kpis:
                let cols = width >= 760 ? 4 : 2
                let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1.0 / CGFloat(cols)), heightDimension: .absolute(108)))
                let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(108)), repeatingSubitem: item, count: cols)
                group.interItemSpacing = .fixed(12)
                let layoutSection = NSCollectionLayoutSection(group: group)
                layoutSection.interGroupSpacing = 12
                layoutSection.contentInsetsReference = .safeArea
                layoutSection.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 8, trailing: 20)
                return layoutSection

            case .hourlyChart, .breakdown:
                var cfg = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
                cfg.backgroundColor = AppleStyle.groupedBackground
                cfg.headerMode = .supplementary
                let layoutSection = NSCollectionLayoutSection.list(using: cfg, layoutEnvironment: env)
                layoutSection.contentInsetsReference = .safeArea
                return layoutSection
            }
        }
    }

    private func updateKPIsAndChartInPlace() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let item = dataSource.itemIdentifier(for: indexPath),
                  let cell = collectionView.cellForItem(at: indexPath) else { continue }
            switch item {
            case .kpi(let kind):
                if let c = cell as? TelemetryKPICell { configureKPICell(c, kind: kind) }
            case .chart:
                if let c = cell as? NativeHourlyBarChartCell { c.configure(buckets: snapshot.hourlyBuckets) }
            default:
                break
            }
        }
    }

    private func applySnapshot(animated: Bool) {
        var diff = NSDiffableDataSourceSnapshot<Section, Item>()
        diff.appendSections([.kpis, .hourlyChart, .breakdown])
        diff.appendItems(KPIKind.allCases.map { .kpi($0) }, toSection: .kpis)
        diff.appendItems([.chart], toSection: .hourlyChart)

        var rows: [Item] = [.perspectivePicker]
        switch perspective {
        case .models:
            if snapshot.models.isEmpty {
                rows.append(.emptyRow("当前时间范围暂无模型用量记录"))
            } else {
                rows.append(contentsOf: snapshot.models.prefix(20).map { .modelRow($0.id) })
            }
        case .tools:
            if snapshot.tools.isEmpty {
                rows.append(.emptyRow("当前时间范围暂无 Agent 工具调用记录"))
            } else {
                rows.append(contentsOf: snapshot.tools.prefix(20).map { .toolRow($0.name) })
            }
        case .workspaces:
            if snapshot.workspaces.isEmpty {
                rows.append(.emptyRow("当前时间范围暂无工作区会话记录"))
            } else {
                rows.append(contentsOf: snapshot.workspaces.prefix(20).map { .workspaceRow($0.workspace) })
            }
        case .ledger:
            if snapshot.recentTurns.isEmpty {
                rows.append(.emptyRow("当前时间范围暂无实时流水记录"))
            } else {
                rows.append(contentsOf: snapshot.recentTurns.prefix(50).map { .ledgerRow($0.id) })
            }
        }
        diff.appendItems(rows, toSection: .breakdown)
        dataSource.apply(diff, animatingDifferences: animated) { [weak self] in
            self?.updateKPIsAndChartInPlace()
        }
    }

    @objc private func reloadData() {
        let range = selectedRange
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.snapshot = await self.coordinator.fetchTelemetry(range: range)
            self.applySnapshot(animated: false)
        }
    }

    @objc private func rangeChanged() {
        selectedRange = TelemetryRange.allCases[rangeSegment.selectedSegmentIndex]
        reloadData()
    }

    @objc private func exportReportCard() {
        let image = renderCleanAppleReportImage(snapshot: snapshot)
        UIPasteboard.general.image = image
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity-telemetry-\(selectedRange.rawValue).png")
        try? image.pngData()?.write(to: url)
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        present(picker, animated: true)
        NotificationCenter.default.post(name: .antigravityShowToast, object: "已复制 1280×720 遥测报告到剪贴板")
    }

    private func renderCleanAppleReportImage(snapshot: TelemetrySnapshot) -> UIImage {
        let size = CGSize(width: 1280, height: 720)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let isDark = traitCollection.userInterfaceStyle == .dark
            let bg = isDark ? UIColor(white: 0.10, alpha: 1) : UIColor(white: 0.96, alpha: 1)
            let card = isDark ? UIColor(white: 0.16, alpha: 1) : UIColor.white
            let fg = isDark ? UIColor.white : UIColor.black
            let sub = isDark ? UIColor(white: 0.65, alpha: 1) : UIColor(white: 0.42, alpha: 1)

            bg.setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            if let brand = AppleStyle.brandMarkImage {
                brand.draw(in: CGRect(x: 64, y: 52, width: 42, height: 42))
            }
            ("Antigravity Manager · \(snapshot.range.displayName)本地遥测" as NSString).draw(
                at: CGPoint(x: 118, y: 54),
                withAttributes: [.font: UIFont.systemFont(ofSize: 34, weight: .bold), .foregroundColor: fg]
            )

            let kpis = [
                ("总 Token", AppFormatters.compactCount(snapshot.totalTokens), UIColor.systemBlue),
                ("缓存命中率", String(format: "%.1f%%", snapshot.cacheHitRate), UIColor.systemGreen),
                ("平均速率", String(format: "%.1f tok/s", snapshot.avgTps), UIColor.systemOrange),
                ("统计轮次", "\(snapshot.totalTurns)", UIColor.systemPurple)
            ]
            for (i, item) in kpis.enumerated() {
                let rect = CGRect(x: 64 + i * 292, y: 132, width: 272, height: 122)
                card.setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: 18).fill()
                (item.0 as NSString).draw(at: CGPoint(x: rect.minX + 20, y: rect.minY + 20), withAttributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: item.2])
                (item.1 as NSString).draw(at: CGPoint(x: rect.minX + 20, y: rect.minY + 52), withAttributes: [.font: AppleStyle.tabularFont(size: 34, weight: .bold), .foregroundColor: fg])
            }

            let chartBox = CGRect(x: 64, y: 286, width: 1152, height: 356)
            card.setFill()
            UIBezierPath(roundedRect: chartBox, cornerRadius: 20).fill()
            ("24 小时用量分布" as NSString).draw(at: CGPoint(x: 88, y: 310), withAttributes: [.font: UIFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: fg])

            let maxVal = max(1, snapshot.hourlyBuckets.map(\.totalTokens).max() ?? 1)
            let area = CGRect(x: 88, y: 360, width: 1104, height: 244)
            let barW = (area.width - 23 * 10) / 24.0
            for b in snapshot.hourlyBuckets {
                let h = max(6, area.height * CGFloat(b.totalTokens) / CGFloat(maxVal))
                let r = CGRect(x: area.minX + CGFloat(b.hour) * (barW + 10), y: area.maxY - h, width: barW, height: h)
                UIColor.systemBlue.setFill()
                UIBezierPath(roundedRect: r, cornerRadius: barW / 2).fill()
            }

            ("Zero-Proxy Local Telemetry · Native Swift + UIKit (macOS 26)" as NSString).draw(
                at: CGPoint(x: 64, y: 668),
                withAttributes: [.font: UIFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: sub]
            )
        }
    }
}

// MARK: - Telemetry Interactive KPI Cell (Squircle Icon + Hover Lift + Rolling Counter)

private final class TelemetryKPICell: InteractiveAppleCardCell {
    private let iconTile = SettingsIconView(symbolName: "sum", backgroundColor: .systemBlue, size: 22)
    private let titleLabel = UILabel()
    private let valueLabel = AnimatedCounterLabel()
    private let footnoteLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        titleLabel.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        titleLabel.textColor = .secondaryLabel
        let head = UIStackView(arrangedSubviews: [iconTile, titleLabel, UIView()])
        head.axis = .horizontal
        head.spacing = 7
        head.alignment = .center

        valueLabel.font = AppleStyle.roundedTabularFont(size: 25, weight: .bold)
        valueLabel.textColor = .label
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.72

        footnoteLabel.font = .preferredFont(forTextStyle: .caption1)
        footnoteLabel.textColor = .secondaryLabel
        footnoteLabel.lineBreakMode = .byTruncatingTail

        let stack = UIStackView(arrangedSubviews: [head, valueLabel, footnoteLabel])
        stack.axis = .vertical
        stack.spacing = 6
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
        footnote: String
    ) {
        iconTile.update(symbolName: symbol, backgroundColor: tint)
        titleLabel.text = title
        valueLabel.setAnimatedValue(numericValue, formatter: formatter)
        footnoteLabel.text = footnote
    }
}

/// Interactive 24h Apple Screen Time Bar Chart with macOS 26 Liquid Glass Inspector Callout.
private final class NativeHourlyBarChartCell: UICollectionViewListCell {
    private let calloutGlass: UIVisualEffectView
    private let calloutLabel = UILabel()
    private let barsStack = UIStackView()

    private var columns: [UIView] = []
    private var totalHeights: [NSLayoutConstraint] = []
    private var cacheHeights: [NSLayoutConstraint] = []
    private var buckets: [HourlyTelemetryBucket] = []
    private var focusedHour: Int?
    private let maxBarHeight: CGFloat = 136

    override init(frame: CGRect) {
        let glass = UIGlassEffect(style: .regular)
        glass.isInteractive = false
        calloutGlass = UIVisualEffectView(effect: glass)
        super.init(frame: frame)

        calloutGlass.layer.cornerRadius = 11
        calloutGlass.layer.cornerCurve = .continuous
        calloutGlass.clipsToBounds = true
        calloutGlass.translatesAutoresizingMaskIntoConstraints = false

        calloutLabel.font = AppleStyle.tabularFont(size: 12, weight: .medium)
        calloutLabel.textColor = .label
        calloutLabel.text = "全天 24 小时分布 · 悬停或点按柱条检视单时段"
        calloutLabel.translatesAutoresizingMaskIntoConstraints = false
        calloutGlass.contentView.addSubview(calloutLabel)
        NSLayoutConstraint.activate([
            calloutLabel.topAnchor.constraint(equalTo: calloutGlass.contentView.topAnchor, constant: 6),
            calloutLabel.bottomAnchor.constraint(equalTo: calloutGlass.contentView.bottomAnchor, constant: -6),
            calloutLabel.leadingAnchor.constraint(equalTo: calloutGlass.contentView.leadingAnchor, constant: 12),
            calloutLabel.trailingAnchor.constraint(equalTo: calloutGlass.contentView.trailingAnchor, constant: -12)
        ])

        barsStack.axis = .horizontal
        barsStack.distribution = .fillEqually
        barsStack.alignment = .bottom
        barsStack.spacing = 5
        barsStack.translatesAutoresizingMaskIntoConstraints = false

        for h in 0..<24 {
            let col = UIView()
            col.tag = h
            col.translatesAutoresizingMaskIntoConstraints = false
            col.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleBarHover(_:))))
            col.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleBarTap(_:))))
            columns.append(col)

            let track = UIView()
            track.backgroundColor = .quaternarySystemFill
            track.layer.cornerRadius = 5
            track.layer.cornerCurve = .continuous
            track.translatesAutoresizingMaskIntoConstraints = false

            let totalBar = UIView()
            totalBar.backgroundColor = .systemBlue
            totalBar.layer.cornerRadius = 5
            totalBar.layer.cornerCurve = .continuous
            totalBar.translatesAutoresizingMaskIntoConstraints = false

            let cacheBar = UIView()
            cacheBar.backgroundColor = .systemGreen
            cacheBar.layer.cornerRadius = 5
            cacheBar.layer.cornerCurve = .continuous
            cacheBar.translatesAutoresizingMaskIntoConstraints = false

            let lbl = UILabel()
            lbl.text = (h % 6 == 0) ? String(format: "%02d", h) : ""
            lbl.font = AppleStyle.tabularFont(size: 10, weight: .medium)
            lbl.textColor = .tertiaryLabel
            lbl.textAlignment = .center
            lbl.translatesAutoresizingMaskIntoConstraints = false

            col.addSubview(track)
            col.addSubview(totalBar)
            col.addSubview(cacheBar)
            col.addSubview(lbl)

            let th = totalBar.heightAnchor.constraint(equalToConstant: 4)
            let ch = cacheBar.heightAnchor.constraint(equalToConstant: 0)
            totalHeights.append(th)
            cacheHeights.append(ch)

            let trackWidth = track.widthAnchor.constraint(equalTo: col.widthAnchor, multiplier: 0.56)
            trackWidth.priority = .defaultHigh

            NSLayoutConstraint.activate([
                track.topAnchor.constraint(equalTo: col.topAnchor),
                track.centerXAnchor.constraint(equalTo: col.centerXAnchor),
                track.widthAnchor.constraint(lessThanOrEqualToConstant: 24),
                trackWidth,
                track.heightAnchor.constraint(equalToConstant: maxBarHeight),

                totalBar.bottomAnchor.constraint(equalTo: track.bottomAnchor),
                totalBar.centerXAnchor.constraint(equalTo: track.centerXAnchor),
                totalBar.widthAnchor.constraint(equalTo: track.widthAnchor),
                th,

                cacheBar.bottomAnchor.constraint(equalTo: track.bottomAnchor),
                cacheBar.centerXAnchor.constraint(equalTo: track.centerXAnchor),
                cacheBar.widthAnchor.constraint(equalTo: track.widthAnchor),
                ch,

                lbl.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 6),
                lbl.leadingAnchor.constraint(equalTo: col.leadingAnchor),
                lbl.trailingAnchor.constraint(equalTo: col.trailingAnchor),
                lbl.bottomAnchor.constraint(equalTo: col.bottomAnchor)
            ])
            barsStack.addArrangedSubview(col)
        }

        contentView.addSubview(calloutGlass)
        contentView.addSubview(barsStack)
        NSLayoutConstraint.activate([
            calloutGlass.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            calloutGlass.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            calloutGlass.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),

            barsStack.topAnchor.constraint(equalTo: calloutGlass.bottomAnchor, constant: 14),
            barsStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            barsStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            barsStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(buckets: [HourlyTelemetryBucket]) {
        self.buckets = buckets
        let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
        for b in buckets where b.hour >= 0 && b.hour < 24 {
            let tRatio = CGFloat(b.totalTokens) / CGFloat(maxVal)
            let cRatio = CGFloat(b.cacheTokens) / CGFloat(maxVal)
            totalHeights[b.hour].constant = b.totalTokens > 0 ? max(6, maxBarHeight * tRatio) : 4
            cacheHeights[b.hour].constant = b.cacheTokens > 0 ? min(totalHeights[b.hour].constant, max(4, maxBarHeight * cRatio)) : 0
        }
        updateCalloutSummary()
        AppleStyle.springAnimate(duration: 0.56, bounce: 0.16) {
            self.contentView.layoutIfNeeded()
        }
    }

    @objc private func handleBarHover(_ gesture: UIHoverGestureRecognizer) {
        guard let hour = gesture.view?.tag else { return }
        switch gesture.state {
        case .began, .changed:
            setFocusedHour(hour)
        case .ended, .cancelled:
            if focusedHour == hour { setFocusedHour(nil) }
        default:
            break
        }
    }

    @objc private func handleBarTap(_ gesture: UITapGestureRecognizer) {
        guard let hour = gesture.view?.tag else { return }
        setFocusedHour(focusedHour == hour ? nil : hour)
    }

    private func setFocusedHour(_ hour: Int?) {
        guard focusedHour != hour else { return }
        focusedHour = hour
        updateCalloutSummary()
        AppleStyle.springAnimate(duration: 0.28, bounce: 0.24) {
            for col in self.columns {
                if let hour {
                    let selected = col.tag == hour
                    col.alpha = selected ? 1.0 : 0.42
                    col.transform = selected ? CGAffineTransform(scaleX: 1.08, y: 1.03) : .identity
                } else {
                    col.alpha = 1.0
                    col.transform = .identity
                }
            }
        }
    }

    private func updateCalloutSummary() {
        if let hour = focusedHour, let b = buckets.first(where: { $0.hour == hour }) {
            let cachePct = b.totalTokens > 0 ? (Double(b.cacheTokens) / Double(b.totalTokens) * 100.0) : 0
            calloutLabel.text = String(
                format: "%02d:00–%02d:59  ·  总消耗 %@  ·  缓存复用 %@ (%.0f%%)  ·  %llu 轮",
                hour, hour,
                AppFormatters.compactCount(b.totalTokens),
                AppFormatters.compactCount(b.cacheTokens),
                cachePct,
                b.turns
            )
        } else {
            let peak = buckets.max { $0.totalTokens < $1.totalTokens }
            if let peak, peak.totalTokens > 0 {
                calloutLabel.text = String(
                    format: "峰值时段 %02d:00 (%@)  ·  悬停柱条检视任意小时",
                    peak.hour,
                    AppFormatters.compactCount(peak.totalTokens)
                )
            } else {
                calloutLabel.text = "全天 24 小时分布 · 蓝色为总消耗，绿色为缓存复用"
            }
        }
    }
}

private final class PerspectivePickerCell: UICollectionViewListCell {
    private let segment = UISegmentedControl()
    private var onChange: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        segment.addTarget(self, action: #selector(changed), for: .valueChanged)
        segment.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(segment)
        NSLayoutConstraint.activate([
            segment.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            segment.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            segment.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            segment.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(titles: [String], selectedIndex: Int, onChange: @escaping (Int) -> Void) {
        self.onChange = onChange
        if segment.numberOfSegments != titles.count {
            segment.removeAllSegments()
            for (i, t) in titles.enumerated() {
                segment.insertSegment(withTitle: t, at: i, animated: false)
            }
        }
        if segment.selectedSegmentIndex != selectedIndex {
            segment.selectedSegmentIndex = selectedIndex
        }
    }

    @objc private func changed() {
        onChange?(segment.selectedSegmentIndex)
    }
}

private final class TelemetryProgressRowCell: UICollectionViewListCell {
    private let titleLabel = UILabel()
    private let trailingLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let progressBar = SmoothCapsuleProgressBar(height: 5)

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        titleLabel.textColor = .label
        titleLabel.lineBreakMode = .byTruncatingMiddle

        trailingLabel.font = AppleStyle.tabularFont(size: 13, weight: .semibold)
        trailingLabel.textColor = .label

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = .secondaryLabel

        let top = UIStackView(arrangedSubviews: [titleLabel, UIView(), trailingLabel])
        top.axis = .horizontal
        top.spacing = 8
        top.alignment = .firstBaseline

        let stack = UIStackView(arrangedSubviews: [top, progressBar, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, subtitle: String, trailing: String, ratio: CGFloat, tint: UIColor) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        trailingLabel.text = trailing
        progressBar.setProgress(ratio, tint: tint, animated: true)
    }
}

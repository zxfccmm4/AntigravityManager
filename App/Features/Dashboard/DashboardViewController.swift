import AntigravityCore
import AppKit
import Observation

@MainActor
final class DashboardViewController: NSViewController {
    private let store: AppStore
    private var isObserving = false

    private let documentView = FlippedView()
    private let rootStack = AppleUI.vStack(spacing: 16)

    // Header period picker
    private let periodSegment = NSSegmentedControl()

    // KPI values & visual gauges
    private let kpiAccountsRing = AppleRingGaugeView(size: 38, lineWidth: 3.8)
    private let kpiAccountsValue = AppleUI.label("0/0", size: 24, weight: .bold, rounded: true)
    private let kpiAccountsSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)

    private let kpiGeminiRing = AppleRingGaugeView(size: 38, lineWidth: 3.8)
    private let kpiGeminiValue = AppleUI.label("—", size: 24, weight: .bold, rounded: true)

    private let kpiClaudeRing = AppleRingGaugeView(size: 38, lineWidth: 3.8)
    private let kpiClaudeValue = AppleUI.label("—", size: 24, weight: .bold, rounded: true)

    private let kpiTokensValue = AppleUI.label("0", size: 24, weight: .bold, rounded: true)
    private let kpiTokensSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)
    private let kpiSparkline = AppleMiniSparklineView(height: 24)

    // Active & Smart Pick banner
    private let activeAvatar = AppleAvatarView(size: 40)
    private let activeEmailLabel = AppleUI.label("尚未绑定账号", size: 16, weight: .bold, lineBreakMode: .byTruncatingMiddle)
    private let activeTierBadge = AppleBadgeView()
    private let activeSubtitleLabel = AppleUI.label("", size: 12, color: .secondaryLabelColor)
    private let smartPickLabel = AppleUI.label("", size: 11.5, color: .secondaryLabelColor)
    private lazy var smartSwitchBtn = AppleButton(title: "一键智能热切", symbol: "bolt.fill", variant: .primary, height: 30, horizontalPadding: 13) { [weak self] in
        Task { await self?.store.smartSwitch(target: .all) }
    }
    private lazy var refreshBtn = AppleButton(title: "刷新全部", symbol: "arrow.clockwise", variant: .secondary, height: 30, horizontalPadding: 12) { [weak self] in
        Task { await self?.store.refreshAllQuotas() }
    }

    // Dual pool precision sections (CodexBar style with pace marker)
    private let geminiCard = AppleCardView()
    private let claudeCard = AppleCardView()
    private let geminiSection = ApplePoolSectionView(pool: .gemini, poolName: "Gemini")
    private let claudeSection = ApplePoolSectionView(pool: .claude, poolName: "Claude")

    // Host grid
    private let hostsStack = AppleUI.hStack(spacing: 12, alignment: .top)

    init(store: AppStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView()
        view = root

        documentView.translatesAutoresizingMaskIntoConstraints = false
        let scroll = AppleUI.scrollView(documentView: documentView)
        documentView.addSubview(rootStack)
        view.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            documentView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            rootStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            rootStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -24),
            rootStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 20),
            rootStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -28)
        ])

        buildContent()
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
        reloadData()
        withObservationTracking {
            _ = store.accounts
            _ = store.hostStatuses
            _ = store.config
            _ = store.todayTelemetry
            _ = store.isRefreshingAll
            _ = store.switchingHost
            _ = store.lastRefreshDate
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.observeStore()
            }
        }
    }

    private func buildContent() {
        // 0. Page Hero Header
        periodSegment.segmentCount = QuotaDisplayWindow.allCases.count
        periodSegment.segmentStyle = .rounded
        periodSegment.borderShape = .capsule
        periodSegment.controlSize = .small
        for (i, w) in QuotaDisplayWindow.allCases.enumerated() {
            periodSegment.setLabel(w.displayName, forSegment: i)
        }
        periodSegment.target = self
        periodSegment.action = #selector(periodChanged(_:))

        let pageHeader = AppleUI.pageHeader(
            title: "配额与宿主总览",
            subtitle: "实时监控 Gemini / Claude 双池余量与本地 4 宿主状态",
            trailing: periodSegment
        )

        // 1. KPI Strip with Ring Gauges & Sparkline
        kpiAccountsRing.centerImage = AppIconResolver.symbol("person.2.fill", pointSize: 13, weight: .semibold, tint: .systemIndigo)
        kpiGeminiRing.centerImage = AppIconResolver.poolIcon(.gemini, size: 16)
        kpiClaudeRing.centerImage = AppIconResolver.poolIcon(.claude, size: 16)

        let kpiRow = AppleUI.hStack(spacing: 12, alignment: .top)
        kpiRow.distribution = .fillEqually
        kpiRow.addArrangedSubview(makeRingKPICard(ring: kpiAccountsRing, title: "健康账号", valueLabel: kpiAccountsValue, subLabel: kpiAccountsSub))
        kpiRow.addArrangedSubview(makeRingKPICard(ring: kpiGeminiRing, title: "Gemini 均额", valueLabel: kpiGeminiValue, subLabel: AppleUI.label("全池健康账号均值", size: 10.5, color: .tertiaryLabelColor)))
        kpiRow.addArrangedSubview(makeRingKPICard(ring: kpiClaudeRing, title: "Claude 均额", valueLabel: kpiClaudeValue, subLabel: AppleUI.label("全池健康账号均值", size: 10.5, color: .tertiaryLabelColor)))
        kpiRow.addArrangedSubview(makeSparklineKPICard(title: "今日 Token", valueLabel: kpiTokensValue, subLabel: kpiTokensSub, sparkline: kpiSparkline))

        // 2. Active Account & Smart Pick Spotlight Card
        let activeCard = AppleCardView(style: .spotlight, cornerRadius: 16)

        let titleLine = AppleUI.hStack(spacing: 8)
        titleLine.addArrangedSubview(activeEmailLabel)
        titleLine.addArrangedSubview(activeTierBadge)

        let leftCol = AppleUI.vStack(spacing: 3)
        leftCol.addArrangedSubview(titleLine)
        leftCol.addArrangedSubview(activeSubtitleLabel)
        leftCol.addArrangedSubview(smartPickLabel)

        let btnCol = AppleUI.hStack(spacing: 8)
        btnCol.addArrangedSubview(refreshBtn)
        btnCol.addArrangedSubview(smartSwitchBtn)

        let activeRow = AppleUI.hStack(spacing: 13)
        activeRow.addArrangedSubview(activeAvatar)
        activeRow.addArrangedSubview(leftCol)
        activeRow.addArrangedSubview(AppleUI.spacer())
        activeRow.addArrangedSubview(btnCol)

        activeCard.addSubview(activeRow)
        NSLayoutConstraint.activate([
            activeRow.leadingAnchor.constraint(equalTo: activeCard.leadingAnchor, constant: 16),
            activeRow.trailingAnchor.constraint(equalTo: activeCard.trailingAnchor, constant: -16),
            activeRow.topAnchor.constraint(equalTo: activeCard.topAnchor, constant: 14),
            activeRow.bottomAnchor.constraint(equalTo: activeCard.bottomAnchor, constant: -14)
        ])

        // 3. Dual Pool Precision Cards Side-by-Side
        geminiSection.onSelectWindow = { [weak self] win in
            self?.store.updateConfig { $0.quotaDisplayWindow = win }
        }
        claudeSection.onSelectWindow = { [weak self] win in
            self?.store.updateConfig { $0.quotaDisplayWindow = win }
        }

        geminiCard.addSubview(geminiSection)
        claudeCard.addSubview(claudeSection)
        NSLayoutConstraint.activate([
            geminiSection.leadingAnchor.constraint(equalTo: geminiCard.leadingAnchor, constant: 15),
            geminiSection.trailingAnchor.constraint(equalTo: geminiCard.trailingAnchor, constant: -15),
            geminiSection.topAnchor.constraint(equalTo: geminiCard.topAnchor, constant: 13),
            geminiSection.bottomAnchor.constraint(equalTo: geminiCard.bottomAnchor, constant: -13),

            claudeSection.leadingAnchor.constraint(equalTo: claudeCard.leadingAnchor, constant: 15),
            claudeSection.trailingAnchor.constraint(equalTo: claudeCard.trailingAnchor, constant: -15),
            claudeSection.topAnchor.constraint(equalTo: claudeCard.topAnchor, constant: 13),
            claudeSection.bottomAnchor.constraint(equalTo: claudeCard.bottomAnchor, constant: -13)
        ])

        let poolRow = AppleUI.hStack(spacing: 12, alignment: .top)
        poolRow.distribution = .fillEqually
        poolRow.addArrangedSubview(geminiCard)
        poolRow.addArrangedSubview(claudeCard)

        // 4. Local Hosts Matrix
        hostsStack.distribution = .fillEqually

        rootStack.addArrangedSubview(pageHeader)
        rootStack.addArrangedSubview(kpiRow)
        rootStack.addArrangedSubview(activeCard)
        rootStack.addArrangedSubview(AppleUI.sectionTitle("当前账号双池配额（点击 5h / 7d 可切换状态栏显示周期）"))
        rootStack.addArrangedSubview(poolRow)
        rootStack.addArrangedSubview(AppleUI.sectionTitle("本地宿主绑定状态"))
        rootStack.addArrangedSubview(hostsStack)

        NSLayoutConstraint.activate([
            pageHeader.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            kpiRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            activeCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            poolRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            hostsStack.widthAnchor.constraint(equalTo: rootStack.widthAnchor)
        ])
    }

    private func makeRingKPICard(ring: AppleRingGaugeView, title: String, valueLabel: NSTextField, subLabel: NSTextField) -> NSView {
        let card = AppleCardView()
        let textCol = AppleUI.vStack(spacing: 2)
        textCol.addArrangedSubview(AppleUI.label(title, size: 11.5, weight: .semibold, color: .secondaryLabelColor))
        textCol.addArrangedSubview(valueLabel)
        textCol.addArrangedSubview(subLabel)

        let row = AppleUI.hStack(spacing: 12)
        row.addArrangedSubview(ring)
        row.addArrangedSubview(textCol)
        row.addArrangedSubview(AppleUI.spacer())

        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13)
        ])
        return card
    }

    private func makeSparklineKPICard(title: String, valueLabel: NSTextField, subLabel: NSTextField, sparkline: AppleMiniSparklineView) -> NSView {
        let card = AppleCardView()
        let header = AppleUI.hStack(spacing: 6)
        header.addArrangedSubview(AppleUI.label(title, size: 11.5, weight: .semibold, color: .secondaryLabelColor))
        header.addArrangedSubview(AppleUI.spacer())
        header.addArrangedSubview(subLabel)

        let stack = AppleUI.vStack(spacing: 4)
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(valueLabel)
        stack.addArrangedSubview(sparkline)

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sparkline.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return card
    }

    private func reloadData() {
        if let idx = QuotaDisplayWindow.allCases.firstIndex(of: store.config.quotaDisplayWindow) {
            periodSegment.selectedSegment = idx
        }

        let healthyCount = store.healthyAccountCount
        let totalCount = store.accounts.count
        kpiAccountsValue.stringValue = "\(healthyCount)/\(totalCount)"
        kpiAccountsSub.stringValue = store.bannedAccountCount > 0
            ? "\(store.bannedAccountCount) 封禁 · \(store.runningHostsCount) 运行"
            : "\(store.runningHostsCount) 宿主运行中"
        kpiAccountsRing.progress = totalCount > 0 ? Double(healthyCount) / Double(totalCount) : 0
        kpiAccountsRing.tint = store.bannedAccountCount > 0 ? .systemOrange : .systemIndigo

        let hasAccounts = !store.accounts.isEmpty
        kpiGeminiValue.stringValue = hasAccounts ? AppFormatters.quotaPercent(store.avgGeminiPercentage) : "—"
        kpiGeminiValue.textColor = hasAccounts ? ApplePalette.quotaTextColor(for: store.avgGeminiPercentage) : .tertiaryLabelColor
        kpiGeminiRing.progress = hasAccounts ? store.avgGeminiPercentage / 100.0 : 0
        kpiGeminiRing.tint = ApplePalette.barColor(for: hasAccounts ? store.avgGeminiPercentage : nil, poolTint: ApplePalette.geminiTint)

        kpiClaudeValue.stringValue = hasAccounts ? AppFormatters.quotaPercent(store.avgClaudePercentage) : "—"
        kpiClaudeValue.textColor = hasAccounts ? ApplePalette.quotaTextColor(for: store.avgClaudePercentage) : .tertiaryLabelColor
        kpiClaudeRing.progress = hasAccounts ? store.avgClaudePercentage / 100.0 : 0
        kpiClaudeRing.tint = ApplePalette.barColor(for: hasAccounts ? store.avgClaudePercentage : nil, poolTint: ApplePalette.claudeTint)

        let t = store.todayTelemetry
        kpiTokensValue.stringValue = AppFormatters.compactCount(t.totalTokens)
        kpiTokensSub.stringValue = "缓存 \(Int(t.cacheHitRate.rounded()))%"
        kpiSparkline.buckets = t.hourlyBuckets

        let active = store.primaryActiveAccount
        if let active {
            activeAvatar.text = active.email
            activeAvatar.isMasked = store.isAccountMasked
            activeAvatar.tint = active.isRestricted ? .systemRed : ApplePalette.tierColor(for: active.tier)
            activeEmailLabel.stringValue = store.displayEmail(active.email)
            activeTierBadge.isHidden = false
            if let badge = active.restrictionBadgeText {
                activeTierBadge.configure(text: badge, color: .systemRed)
                activeSubtitleLabel.stringValue = active.restrictionReason ?? "账号受限，建议立即切换"
                activeSubtitleLabel.textColor = .systemRed
            } else {
                activeTierBadge.configure(text: active.tier.rawValue, color: ApplePalette.tierColor(for: active.tier))
                activeSubtitleLabel.stringValue = store.isSplitHostBound
                    ? "当前为多宿主分绑状态"
                    : "全部已安装宿主同步使用该账号"
                activeSubtitleLabel.textColor = .secondaryLabelColor
            }
            geminiSection.update(
                snapshot: active.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot(),
                displayWindow: store.config.quotaDisplayWindow
            )
            claudeSection.update(
                snapshot: active.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot(),
                displayWindow: store.config.quotaDisplayWindow
            )
        } else {
            activeEmailLabel.stringValue = "尚未添加账号"
            activeTierBadge.isHidden = true
            activeSubtitleLabel.stringValue = "点击右上角「+」添加 Google 账号"
            activeSubtitleLabel.textColor = .secondaryLabelColor
            geminiSection.update(snapshot: DualPoolWindowSnapshot(), displayWindow: store.config.quotaDisplayWindow)
            claudeSection.update(snapshot: DualPoolWindowSnapshot(), displayWindow: store.config.quotaDisplayWindow)
        }

        if let rec = store.recommendation {
            smartPickLabel.stringValue = "智能推荐：\(store.displayEmail(rec.account.email))（\(rec.reason)）"
        } else {
            smartPickLabel.stringValue = "暂无可推荐的备用健康账号"
        }

        smartSwitchBtn.isEnabled = store.recommendation != nil && store.switchingHost == nil
        smartSwitchBtn.title = store.switchingHost != nil ? "切号中…" : "一键智能热切"
        refreshBtn.isEnabled = !store.isRefreshingAll
        refreshBtn.title = store.isRefreshingAll ? "同步中…" : "刷新全部"

        // Rebuild host matrix cards
        for v in hostsStack.arrangedSubviews {
            hostsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for host in TargetHost.individualHosts {
            hostsStack.addArrangedSubview(makeHostCard(for: host))
        }
    }

    private func makeHostCard(for host: TargetHost) -> NSView {
        let status = store.hostStatus(for: host)
        let installed = status?.installed == true
        let running = status?.running == true

        let card = AppleCardView()
        let icon = NSImageView()
        icon.image = AppIconResolver.icon(for: host, size: 22)
        icon.alphaValue = installed ? 1.0 : 0.4
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22)
        ])

        let dot = AppleStatusDotView(size: running ? 9 : 7)
        dot.dotColor = ApplePalette.hostStatusColor(running: running, installed: installed)
        dot.showHalo = running

        let stateLbl = AppleUI.label(running ? "运行中" : (installed ? "已安装" : "未检测到"), size: 10.5, weight: .medium, color: running ? .systemGreen : .secondaryLabelColor)

        let top = AppleUI.hStack(spacing: 6)
        top.addArrangedSubview(icon)
        top.addArrangedSubview(AppleUI.label(host.displayName, size: 13, weight: .semibold))
        top.addArrangedSubview(AppleUI.spacer())
        top.addArrangedSubview(dot)
        top.addArrangedSubview(stateLbl)

        let boundEmail = store.displayEmail(status?.activeEmail) ?? (installed ? "未绑定账号" : "未检测到路径")
        let emailLbl = AppleUI.label(boundEmail, size: 11.5, color: .secondaryLabelColor, lineBreakMode: .byTruncatingMiddle)

        let switchBtn = AppleUI.glassButton(title: "切换账号", symbol: "arrow.triangle.2.circlepath", controlSize: .small, target: self, action: #selector(hostSwitchButtonClicked(_:)))
        switchBtn.tag = TargetHost.individualHosts.firstIndex(of: host) ?? 0
        switchBtn.isEnabled = installed && !store.healthyAccountsSorted.isEmpty && store.switchingHost == nil

        let stack = AppleUI.vStack(spacing: 8)
        stack.addArrangedSubview(top)
        stack.addArrangedSubview(emailLbl)
        stack.addArrangedSubview(switchBtn)

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -11),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            emailLbl.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return card
    }

    @objc private func periodChanged(_ sender: NSSegmentedControl) {
        let all = QuotaDisplayWindow.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            store.updateConfig { $0.quotaDisplayWindow = all[sender.selectedSegment] }
        }
    }

    @objc private func triggerSmartSwitch() {
        Task { await store.smartSwitch(target: .all) }
    }

    @objc private func triggerRefresh() {
        Task { await store.refreshAllQuotas() }
    }

    @objc private func hostSwitchButtonClicked(_ sender: NSButton) {
        let hosts = TargetHost.individualHosts
        guard sender.tag >= 0, sender.tag < hosts.count else { return }
        let host = hosts[sender.tag]
        let healthy = store.healthyAccountsSorted
        guard !healthy.isEmpty else { return }

        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "切换 \(host.fullTitle)"))
        let currentEmail = store.hostStatus(for: host)?.activeEmail?.lowercased()
        for acc in healthy {
            let item = NSMenuItem(title: store.menuBarDisplayEmail(acc.email), action: #selector(selectAccountForHost(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (acc.id, host)
            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow)
            let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow)
            item.subtitle = "\(acc.tier.rawValue) · G \(AppFormatters.quotaPercent(g)) · C \(AppFormatters.quotaPercent(c))"
            item.state = (currentEmail == acc.email.lowercased()) ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func selectAccountForHost(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? (String, TargetHost) else { return }
        Task { await store.switchAccount(id: pair.0, target: pair.1) }
    }
}

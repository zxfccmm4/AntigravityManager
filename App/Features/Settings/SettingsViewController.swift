import AntigravityCore
import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
final class SettingsViewController: NSViewController {
    private let store: AppStore
    private var isObserving = false

    private let tabSegment = NSSegmentedControl()
    private let documentView = FlippedView()
    private let rootStack = AppleUI.vStack(spacing: 16)

    // Tab containers
    private let generalStack = AppleUI.vStack(spacing: 14)
    private let diagnosticsStack = AppleUI.vStack(spacing: 12)
    private let aboutStack = AppleUI.vStack(spacing: 14)

    // General controls
    private let themeSegment = NSSegmentedControl()
    private let maskSwitch = NSSwitch()
    private let menuBarSwitch = NSSwitch()
    private let windowSegment = NSSegmentedControl()
    private let styleGridStack = AppleUI.vStack(spacing: 8)
    private let pollingSwitch = NSSwitch()
    private let intervalPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let startupRefreshSwitch = NSSwitch()
    private let strategyPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let poolPrefPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let forceRestartSwitch = NSSwitch()

    private let lowQuotaSwitch = NSSwitch()
    private let notchSwitch = NSSwitch()
    private let autoSwitchToggle = NSSwitch()
    private let thresholdStepper = NSStepper()
    private let thresholdValueLabel = AppleUI.label("2%", size: 12.5, weight: .semibold, monospacedDigits: true)
    private let previewAlertBtn = NSButton(title: "预览预警弹窗", target: nil, action: nil)

    private let storageInfoLabel = AppleUI.label("", size: 11.5, color: .secondaryLabelColor)

    // Diagnostics
    private let diagRunBtn = NSButton(title: "重新诊断", target: nil, action: nil)
    private let diagCopyBtn = NSButton(title: "复制报告", target: nil, action: nil)
    private let diagListStack = AppleUI.vStack(spacing: 6)

    init(store: AppStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView()
        view = root

        tabSegment.segmentCount = SettingsTab.allCases.count
        tabSegment.segmentStyle = .rounded
        tabSegment.borderShape = .capsule
        for (i, tab) in SettingsTab.allCases.enumerated() {
            tabSegment.setLabel(tab.rawValue, forSegment: i)
        }
        tabSegment.target = self
        tabSegment.action = #selector(tabChanged(_:))

        let topBar = AppleUI.hStack(spacing: 12)
        topBar.addArrangedSubview(tabSegment)
        topBar.addArrangedSubview(AppleUI.spacer())

        let topSep = AppleUI.hairline()

        documentView.translatesAutoresizingMaskIntoConstraints = false
        let scroll = AppleUI.scrollView(documentView: documentView)
        documentView.addSubview(rootStack)

        view.addSubview(topBar)
        view.addSubview(topSep)
        view.addSubview(scroll)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),

            topSep.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topSep.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),

            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topSep.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            documentView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            rootStack.centerXAnchor.constraint(equalTo: documentView.centerXAnchor),
            rootStack.widthAnchor.constraint(lessThanOrEqualToConstant: 740),
            rootStack.leadingAnchor.constraint(greaterThanOrEqualTo: documentView.leadingAnchor, constant: 24),
            rootStack.trailingAnchor.constraint(lessThanOrEqualTo: documentView.trailingAnchor, constant: -24),
            rootStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 18),
            rootStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -32)
        ])

        buildGeneralTab()
        buildDiagnosticsTab()
        buildAboutTab()

        rootStack.addArrangedSubview(generalStack)
        rootStack.addArrangedSubview(diagnosticsStack)
        rootStack.addArrangedSubview(aboutStack)

        for s in [generalStack, diagnosticsStack, aboutStack] {
            s.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
        }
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
        syncFromStore()
        withObservationTracking {
            _ = store.selectedSettingsTab
            _ = store.config
            _ = store.accounts
            _ = store.diagnostics
            _ = store.isRunningDiagnostics
            _ = store.storageFootprintBytes
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.observeStore()
            }
        }
    }

    // MARK: - General Tab

    private func buildGeneralTab() {
        // Appearance & Menu Bar Card
        themeSegment.segmentCount = AppThemeMode.allCases.count
        themeSegment.segmentStyle = .rounded
        themeSegment.borderShape = .capsule
        for (i, m) in AppThemeMode.allCases.enumerated() { themeSegment.setLabel(m.displayName, forSegment: i) }
        themeSegment.target = self
        themeSegment.action = #selector(themeChanged(_:))

        maskSwitch.controlSize = .small
        maskSwitch.target = self
        maskSwitch.action = #selector(maskSwitchChanged(_:))

        menuBarSwitch.controlSize = .small
        menuBarSwitch.target = self
        menuBarSwitch.action = #selector(menuBarSwitchChanged(_:))

        windowSegment.segmentCount = QuotaDisplayWindow.allCases.count
        windowSegment.segmentStyle = .rounded
        windowSegment.borderShape = .capsule
        for (i, w) in QuotaDisplayWindow.allCases.enumerated() { windowSegment.setLabel(w.shortTag, forSegment: i) }
        windowSegment.target = self
        windowSegment.action = #selector(windowSegmentChanged(_:))

        let appearanceCard = makeGroupedCard(rows: [
            makeControlRow(icon: "circle.lefthalf.filled", tint: .systemIndigo, title: "外观主题", subtitle: "跟随 macOS 系统外观或固定浅色 / 深色", control: themeSegment),
            makeControlRow(icon: "eye.slash.fill", tint: .systemPurple, title: "账号信息隐私打码", subtitle: "录屏或演示时隐藏邮箱与昵称 (⇧⌘P)", control: maskSwitch),
            makeControlRow(icon: "menubar.rectangle", tint: .systemBlue, title: "macOS 菜单栏常驻", subtitle: "状态栏实时显示 Gemini / Claude 双池余量", control: menuBarSwitch),
            makeControlRow(icon: "clock.badge.checkmark", tint: .systemTeal, title: "余量显示周期", subtitle: "选择状态栏与列表默认展示 5h、7d 或最低瓶颈", control: windowSegment),
            makeStylePickerRow()
        ])

        // Quota & Strategy Card
        pollingSwitch.controlSize = .small
        pollingSwitch.target = self
        pollingSwitch.action = #selector(pollingChanged(_:))

        for mins in [5, 10, 15, 30, 60] {
            intervalPopUp.addItem(withTitle: "\(mins) 分钟")
            intervalPopUp.lastItem?.tag = mins
        }
        intervalPopUp.target = self
        intervalPopUp.action = #selector(intervalChanged(_:))

        startupRefreshSwitch.controlSize = .small
        startupRefreshSwitch.target = self
        startupRefreshSwitch.action = #selector(startupRefreshChanged(_:))

        for s in SwitchStrategy.allCases {
            strategyPopUp.addItem(withTitle: s.displayName)
            strategyPopUp.lastItem?.representedObject = s.rawValue
        }
        strategyPopUp.target = self
        strategyPopUp.action = #selector(strategyChanged(_:))

        for p in ModelPoolPreference.allCases {
            poolPrefPopUp.addItem(withTitle: p.displayName)
            poolPrefPopUp.lastItem?.representedObject = p.rawValue
        }
        poolPrefPopUp.target = self
        poolPrefPopUp.action = #selector(poolPrefChanged(_:))

        forceRestartSwitch.controlSize = .small
        forceRestartSwitch.target = self
        forceRestartSwitch.action = #selector(forceRestartChanged(_:))

        let quotaCard = makeGroupedCard(rows: [
            makeControlRow(icon: "arrow.triangle.2.circlepath", tint: .systemTeal, title: "后台定时刷新配额", subtitle: "按间隔静默更新全部账号双池余量", control: pollingSwitch),
            makeControlRow(icon: "timer", tint: .systemCyan, title: "轮询刷新间隔", subtitle: "平衡时效性与网络请求开销", control: intervalPopUp),
            makeControlRow(icon: "sunrise.fill", tint: .systemOrange, title: "启动时自动刷新", subtitle: "应用打开时自动拉取最新配额快照", control: startupRefreshSwitch),
            makeControlRow(icon: "sparkles", tint: .systemPink, title: "默认智能切号策略", subtitle: "决定「一键热切」候选排序依据", control: strategyPopUp),
            makeControlRow(icon: "slider.horizontal.3", tint: .systemBlue, title: "默认模型池偏好", subtitle: "智能选号时优先侧重 Gemini、Claude 或综合均衡", control: poolPrefPopUp),
            makeControlRow(icon: "power", tint: .systemRed, title: "切号强制重启宿主", subtitle: "关闭时优先仅重启 language_server 实现无感热切", control: forceRestartSwitch)
        ])

        // Low-Quota Guard Card
        lowQuotaSwitch.controlSize = .small
        lowQuotaSwitch.target = self
        lowQuotaSwitch.action = #selector(lowQuotaChanged(_:))

        notchSwitch.controlSize = .small
        notchSwitch.target = self
        notchSwitch.action = #selector(notchChanged(_:))

        autoSwitchToggle.controlSize = .small
        autoSwitchToggle.target = self
        autoSwitchToggle.action = #selector(autoSwitchChanged(_:))

        thresholdStepper.minValue = 1
        thresholdStepper.maxValue = 50
        thresholdStepper.increment = 1
        thresholdStepper.valueWraps = false
        thresholdStepper.target = self
        thresholdStepper.action = #selector(thresholdChanged(_:))

        let thresholdCtrl = AppleUI.hStack(spacing: 6)
        thresholdCtrl.addArrangedSubview(thresholdValueLabel)
        thresholdCtrl.addArrangedSubview(thresholdStepper)

        previewAlertBtn.bezelStyle = .glass
        previewAlertBtn.borderShape = .capsule
        previewAlertBtn.controlSize = .small
        previewAlertBtn.target = self
        previewAlertBtn.action = #selector(previewAlertAction)

        let guardCard = makeGroupedCard(rows: [
            makeControlRow(icon: "bell.badge.fill", tint: .systemOrange, title: "5 小时低配额预警", subtitle: "活跃账号任一 5h 额度达到阈值时弹出提示", control: lowQuotaSwitch),
            makeControlRow(icon: "macbook", tint: .systemIndigo, title: "刘海浮窗提示", subtitle: "从屏幕顶部刘海弹出原生通知；关闭时改由菜单栏弹出", control: notchSwitch),
            makeControlRow(icon: "gauge.with.dots.needle.0percent", tint: .systemRed, title: "预警阈值", subtitle: "当 5h 余量 ≤ 此百分比时触发提醒", control: thresholdCtrl),
            makeControlRow(icon: "bolt.circle.fill", tint: .systemGreen, title: "倒计时自动热切", subtitle: "开启后倒计时结束若未取消将自动切号", control: autoSwitchToggle),
            makeControlRow(icon: "play.circle.fill", tint: .controlAccentColor, title: "测试预警效果", subtitle: "模拟一次 5h 低配额提醒（不会改动宿主）", control: previewAlertBtn)
        ])

        // Storage & Backup Card
        let exportBtn = AppleUI.glassButton(title: "导出备份…", controlSize: .small, target: self, action: #selector(exportBackupAction))
        let importBtn = AppleUI.glassButton(title: "导入备份…", controlSize: .small, target: self, action: #selector(importBackupAction))
        let revealBtn = AppleUI.glassButton(title: "在访达中显示", controlSize: .small, target: self, action: #selector(revealDataDirAction))

        let storageBtns = AppleUI.hStack(spacing: 8)
        storageBtns.addArrangedSubview(exportBtn)
        storageBtns.addArrangedSubview(importBtn)
        storageBtns.addArrangedSubview(revealBtn)

        let storageCard = makeGroupedCard(rows: [
            makeControlRow(icon: "externaldrive.fill", tint: .systemGray, title: "本地数据与备份", subtitle: "本地加密存储账号与配置，支持一键导出迁移", control: storageBtns),
            storageInfoLabel
        ])

        generalStack.addArrangedSubview(AppleUI.sectionTitle("外观与菜单栏"))
        generalStack.addArrangedSubview(appearanceCard)
        generalStack.addArrangedSubview(AppleUI.sectionTitle("配额同步与切号策略"))
        generalStack.addArrangedSubview(quotaCard)
        generalStack.addArrangedSubview(AppleUI.sectionTitle("5 小时低配额预警"))
        generalStack.addArrangedSubview(guardCard)
        generalStack.addArrangedSubview(AppleUI.sectionTitle("数据与备份"))
        generalStack.addArrangedSubview(storageCard)

        for card in [appearanceCard, quotaCard, guardCard, storageCard] {
            card.widthAnchor.constraint(equalTo: generalStack.widthAnchor).isActive = true
        }
    }

    private func makeStylePickerRow() -> NSView {
        let stack = AppleUI.vStack(spacing: 8)
        stack.addArrangedSubview(AppleUI.label("菜单栏显示样式（点击立即生效）", size: 12.5, weight: .medium))
        stack.addArrangedSubview(styleGridStack)
        styleGridStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func rebuildStylePickerGrid() {
        for v in styleGridStack.arrangedSubviews {
            styleGridStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let active = store.primaryActiveAccount
        let win = store.config.quotaDisplayWindow
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        let previewCtx: MenuBarStatusIconRenderer.RenderContext = {
            if store.accounts.isEmpty {
                return .preview(isDarkAppearance: isDark)
            }
            var ordered: [Account] = []
            if let active { ordered.append(active) }
            for acc in store.healthyAccountsSorted where acc.id != active?.id { ordered.append(acc) }
            let slots = ordered.prefix(3).map { acc in
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                return MenuBarStatusIconRenderer.AccountQuotaSlot(
                    shortLabel: acc.email.first.map { String($0).uppercased() } ?? "A",
                    geminiPercent: gs.percent(for: win),
                    claudePercent: cs.percent(for: win),
                    isActive: acc.id == active?.id
                )
            }
            return MenuBarStatusIconRenderer.RenderContext(
                geminiPercent: gSnap.percent(for: win),
                claudePercent: cSnap.percent(for: win),
                geminiFiveHour: gSnap.fiveHourPercent,
                geminiWeekly: gSnap.weeklyPercent,
                claudeFiveHour: cSnap.fiveHourPercent,
                claudeWeekly: cSnap.weeklyPercent,
                healthyCount: store.healthyAccountCount,
                totalCount: store.accounts.count,
                fleetAvgGemini: store.avgGeminiPercentage,
                fleetAvgClaude: store.avgClaudePercentage,
                topAccounts: slots,
                hasAccounts: true,
                isDarkAppearance: isDark
            )
        }()

        let styles = MenuBarIconStyle.allCases
        for chunkStart in stride(from: 0, to: styles.count, by: 2) {
            let row = AppleUI.hStack(spacing: 8, alignment: .top)
            row.distribution = .fillEqually
            for idx in chunkStart..<min(chunkStart + 2, styles.count) {
                let style = styles[idx]
                let isSelected = style == store.config.menuBarIconStyle
                let rendered = MenuBarStatusIconRenderer.render(style: style, context: previewCtx)
                row.addArrangedSubview(makeStyleOptionCard(style: style, presentation: rendered, isSelected: isSelected))
            }
            if chunkStart + 1 == styles.count {
                row.addArrangedSubview(NSView())
            }
            styleGridStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: styleGridStack.widthAnchor).isActive = true
        }
    }

    private func makeStyleOptionCard(style: MenuBarIconStyle, presentation: MenuBarStatusIconRenderer.Presentation, isSelected: Bool) -> NSView {
        let card = AppleCardView(style: isSelected ? .spotlight : .standard, cornerRadius: 12)
        card.borderTint = isSelected ? .controlAccentColor : nil

        // Simulated macOS Menu Bar pill housing the live rendered status image + native title
        let menuBarPill = AppleCardView(style: .inset, cornerRadius: 7)
        let pillContent = AppleUI.hStack(spacing: 2)
        if let img = presentation.image {
            let previewImg = NSImageView()
            previewImg.image = img
            previewImg.translatesAutoresizingMaskIntoConstraints = false
            pillContent.addArrangedSubview(previewImg)
        }
        if !presentation.title.isEmpty {
            let titleLbl = AppleUI.label(presentation.title, size: 11.5, weight: .medium, color: .labelColor, monospacedDigits: true)
            pillContent.addArrangedSubview(titleLbl)
        }
        menuBarPill.addSubview(pillContent)
        NSLayoutConstraint.activate([
            menuBarPill.heightAnchor.constraint(equalToConstant: 28),
            pillContent.leadingAnchor.constraint(equalTo: menuBarPill.leadingAnchor, constant: 9),
            pillContent.trailingAnchor.constraint(equalTo: menuBarPill.trailingAnchor, constant: -9),
            pillContent.centerYAnchor.constraint(equalTo: menuBarPill.centerYAnchor)
        ])

        let check = NSImageView()
        check.image = isSelected ? AppIconResolver.symbol("checkmark.circle.fill", pointSize: 14, tint: .controlAccentColor) : nil
        check.translatesAutoresizingMaskIntoConstraints = false

        let top = AppleUI.hStack(spacing: 6)
        top.addArrangedSubview(menuBarPill)
        top.addArrangedSubview(AppleUI.spacer())
        top.addArrangedSubview(check)

        let title = AppleUI.label(style.displayName, size: 12.5, weight: .semibold)
        let sub = AppleUI.label(style.subtitle, size: 10.5, color: .secondaryLabelColor)

        let stack = AppleUI.vStack(spacing: 5)
        stack.addArrangedSubview(top)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)

        let clickBtn = NSButton(title: "", target: self, action: #selector(selectStyleCard(_:)))
        clickBtn.isTransparent = true
        clickBtn.tag = MenuBarIconStyle.allCases.firstIndex(of: style) ?? 0
        clickBtn.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(stack)
        card.addSubview(clickBtn)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            clickBtn.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            clickBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            clickBtn.topAnchor.constraint(equalTo: card.topAnchor),
            clickBtn.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return card
    }

    // MARK: - Diagnostics Tab

    private func buildDiagnosticsTab() {
        diagRunBtn.bezelStyle = .glass
        diagRunBtn.borderShape = .capsule
        diagRunBtn.bezelColor = .controlAccentColor
        diagRunBtn.tintProminence = .primary
        diagRunBtn.target = self
        diagRunBtn.action = #selector(runDiagnosticsAction)

        diagCopyBtn.bezelStyle = .glass
        diagCopyBtn.borderShape = .capsule
        diagCopyBtn.target = self
        diagCopyBtn.action = #selector(copyDiagnosticsAction)

        let header = AppleUI.hStack(spacing: 8)
        header.addArrangedSubview(AppleUI.sectionTitle("本地环境与宿主连接诊断"))
        header.addArrangedSubview(AppleUI.spacer())
        header.addArrangedSubview(diagCopyBtn)
        header.addArrangedSubview(diagRunBtn)

        let card = AppleCardView()
        card.addSubview(diagListStack)
        NSLayoutConstraint.activate([
            diagListStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            diagListStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            diagListStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            diagListStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])

        diagnosticsStack.addArrangedSubview(header)
        diagnosticsStack.addArrangedSubview(card)
        header.widthAnchor.constraint(equalTo: diagnosticsStack.widthAnchor).isActive = true
        card.widthAnchor.constraint(equalTo: diagnosticsStack.widthAnchor).isActive = true
    }

    // MARK: - About Tab

    private func buildAboutTab() {
        let card = AppleCardView()
        let icon = NSImageView(image: AppIconResolver.brandIcon(size: 56) ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 56),
            icon.heightAnchor.constraint(equalToConstant: 56)
        ])

        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.1.0"
        let stack = AppleUI.vStack(spacing: 8, alignment: .centerX)
        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(AppleUI.label("Antigravity Manager", size: 18, weight: .bold))
        stack.addArrangedSubview(AppleUI.label("Version \(version) · Pure AppKit macOS Native", size: 12, color: .secondaryLabelColor))
        stack.addArrangedSubview(AppleUI.label("多宿主 AI 账号配额监控、智能热切与本地零代理遥测控制中心", size: 12, color: .secondaryLabelColor))

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -28)
        ])

        aboutStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: aboutStack.widthAnchor).isActive = true
    }

    // MARK: - Helpers

    private func makeGroupedCard(rows: [NSView]) -> NSView {
        let card = AppleCardView()
        let stack = AppleUI.vStack(spacing: 10)
        for (idx, row) in rows.enumerated() {
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            if idx < rows.count - 1 {
                let sep = AppleUI.hairline()
                stack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])
        return card
    }

    private func makeControlRow(icon: String, tint: NSColor, title: String, subtitle: String, control: NSView) -> NSView {
        let iconTile = AppleIconTileView(symbol: icon, tint: tint, size: 28, iconPointSize: 13)
        let left = AppleUI.vStack(spacing: 2)
        left.addArrangedSubview(AppleUI.label(title, size: 13, weight: .medium))
        left.addArrangedSubview(AppleUI.label(subtitle, size: 11, color: .secondaryLabelColor, maxLines: 2))
        let row = AppleUI.hStack(spacing: 11)
        row.addArrangedSubview(iconTile)
        row.addArrangedSubview(left)
        row.addArrangedSubview(AppleUI.spacer())
        row.addArrangedSubview(control)
        return row
    }

    // MARK: - Sync

    private func syncFromStore() {
        let tab = store.selectedSettingsTab
        if let idx = SettingsTab.allCases.firstIndex(of: tab) {
            tabSegment.selectedSegment = idx
        }
        generalStack.isHidden = tab != .general
        diagnosticsStack.isHidden = tab != .diagnostics
        aboutStack.isHidden = tab != .about

        if tab == .diagnostics && store.diagnostics.isEmpty && !store.isRunningDiagnostics {
            Task { await store.runDiagnostics() }
        }

        let cfg = store.config
        if let i = AppThemeMode.allCases.firstIndex(of: cfg.theme) { themeSegment.selectedSegment = i }
        maskSwitch.state = cfg.maskAccountInfo ? .on : .off
        menuBarSwitch.state = cfg.menuBarEnabled ? .on : .off
        if let i = QuotaDisplayWindow.allCases.firstIndex(of: cfg.quotaDisplayWindow) { windowSegment.selectedSegment = i }

        pollingSwitch.state = cfg.quotaPollingEnabled ? .on : .off
        intervalPopUp.selectItem(withTag: cfg.quotaPollingIntervalMinutes)
        intervalPopUp.isEnabled = cfg.quotaPollingEnabled
        startupRefreshSwitch.state = cfg.startupRefresh ? .on : .off
        if let i = SwitchStrategy.allCases.firstIndex(of: cfg.defaultStrategy) { strategyPopUp.selectItem(at: i) }
        if let i = ModelPoolPreference.allCases.firstIndex(of: cfg.defaultPoolPreference) { poolPrefPopUp.selectItem(at: i) }
        forceRestartSwitch.state = cfg.forceRestartOnSwitch ? .on : .off

        lowQuotaSwitch.state = cfg.lowQuotaAlertEnabled ? .on : .off
        notchSwitch.state = cfg.notchAlertEnabled ? .on : .off
        notchSwitch.isEnabled = cfg.lowQuotaAlertEnabled
        autoSwitchToggle.state = cfg.autoSwitchOnDepleted ? .on : .off
        autoSwitchToggle.isEnabled = cfg.lowQuotaAlertEnabled
        thresholdStepper.integerValue = cfg.autoSwitchThresholdPercent
        thresholdValueLabel.stringValue = "\(cfg.autoSwitchThresholdPercent)%"

        storageInfoLabel.stringValue = "当前数据目录占用：\(AppFormatters.formatBytes(store.storageFootprintBytes)) · 共 \(store.accounts.count) 个账号"

        rebuildStylePickerGrid()
        rebuildDiagnosticsList()
    }

    private func rebuildDiagnosticsList() {
        diagRunBtn.isEnabled = !store.isRunningDiagnostics
        diagRunBtn.title = store.isRunningDiagnostics ? "诊断中…" : "重新诊断"
        diagCopyBtn.isEnabled = !store.diagnostics.isEmpty

        for v in diagListStack.arrangedSubviews {
            diagListStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if store.diagnostics.isEmpty {
            diagListStack.addArrangedSubview(AppleUI.label(store.isRunningDiagnostics ? "正在检测本地宿主与网络环境…" : "暂无诊断记录", size: 12, color: .secondaryLabelColor))
            return
        }

        for (idx, item) in store.diagnostics.enumerated() {
            let color: NSColor = switch item.severity {
            case .ok: .systemGreen
            case .warning: .systemOrange
            case .error: .systemRed
            }
            let dot = AppleStatusDotView(size: 8)
            dot.dotColor = color

            let textCol = AppleUI.vStack(spacing: 2)
            textCol.addArrangedSubview(AppleUI.label(item.title, size: 12.5, weight: .semibold))
            textCol.addArrangedSubview(AppleUI.label(item.detail, size: 11, color: .secondaryLabelColor, maxLines: 3))

            let row = AppleUI.hStack(spacing: 10, alignment: .top)
            row.addArrangedSubview(dot)
            row.addArrangedSubview(textCol)
            diagListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: diagListStack.widthAnchor).isActive = true

            if idx < store.diagnostics.count - 1 {
                let sep = AppleUI.hairline()
                diagListStack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: diagListStack.widthAnchor).isActive = true
            }
        }
    }

    // MARK: - Actions

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        let all = SettingsTab.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            store.selectedSettingsTab = all[sender.selectedSegment]
        }
    }

    @objc private func themeChanged(_ sender: NSSegmentedControl) {
        let all = AppThemeMode.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            store.updateConfig { $0.theme = all[sender.selectedSegment] }
        }
    }

    @objc private func maskSwitchChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.maskAccountInfo = sender.state == .on }
    }

    @objc private func menuBarSwitchChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.menuBarEnabled = sender.state == .on }
    }

    @objc private func windowSegmentChanged(_ sender: NSSegmentedControl) {
        let all = QuotaDisplayWindow.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            store.updateConfig { $0.quotaDisplayWindow = all[sender.selectedSegment] }
        }
    }

    @objc private func selectStyleCard(_ sender: NSButton) {
        let all = MenuBarIconStyle.allCases
        if sender.tag >= 0, sender.tag < all.count {
            store.updateConfig { $0.menuBarIconStyle = all[sender.tag] }
        }
    }

    @objc private func pollingChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.quotaPollingEnabled = sender.state == .on }
    }

    @objc private func intervalChanged(_ sender: NSPopUpButton) {
        let mins = sender.selectedTag()
        if mins > 0 { store.updateConfig { $0.quotaPollingIntervalMinutes = mins } }
    }

    @objc private func startupRefreshChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.startupRefresh = sender.state == .on }
    }

    @objc private func strategyChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let s = SwitchStrategy(rawValue: raw) {
            store.updateConfig { $0.defaultStrategy = s }
        }
    }

    @objc private func poolPrefChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let p = ModelPoolPreference(rawValue: raw) {
            store.updateConfig { $0.defaultPoolPreference = p }
        }
    }

    @objc private func forceRestartChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.forceRestartOnSwitch = sender.state == .on }
    }

    @objc private func lowQuotaChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.lowQuotaAlertEnabled = sender.state == .on }
    }

    @objc private func notchChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.notchAlertEnabled = sender.state == .on }
    }

    @objc private func autoSwitchChanged(_ sender: NSSwitch) {
        store.updateConfig { $0.autoSwitchOnDepleted = sender.state == .on }
    }

    @objc private func thresholdChanged(_ sender: NSStepper) {
        let val = max(1, min(50, sender.integerValue))
        store.updateConfig { $0.autoSwitchThresholdPercent = val }
    }

    @objc private func previewAlertAction() {
        store.triggerLowQuotaPreviewAlert()
    }

    @objc private func exportBackupAction() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "antigravity-accounts-backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let data = try await store.exportBackupData()
                    try data.write(to: url)
                    store.showToast("已导出备份：\(url.lastPathComponent)")
                } catch {
                    store.showToast("导出失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
                }
            }
        }
    }

    @objc private func importBackupAction() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            Task { await store.importBackupData(data) }
        }
    }

    @objc private func revealDataDirAction() {
        store.revealDataDirectoryInFinder()
    }

    @objc private func runDiagnosticsAction() {
        Task { await store.runDiagnostics() }
    }

    @objc private func copyDiagnosticsAction() {
        let report = store.diagnostics
            .map { "[\($0.severity.rawValue.uppercased())] \($0.title): \($0.detail)" }
            .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        store.showToast("诊断报告已复制到剪贴板")
    }
}

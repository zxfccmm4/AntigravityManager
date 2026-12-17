import AntigravityCore
import AppKit
import UniformTypeIdentifiers

@MainActor
final class TelemetryViewController: NSViewController {
    private let store: AppStore
    private var selectedRange: TelemetryRange = .today
    private var snapshot: TelemetrySnapshot = .empty(range: .today)

    private let documentView = FlippedView()
    private let rootStack = AppleUI.vStack(spacing: 16)

    private let rangeSegment = NSSegmentedControl()
    private let refreshBtn = NSButton(title: "刷新", target: nil, action: nil)
    private let exportBtn = NSButton(title: "导出 JSON…", target: nil, action: nil)

    private let totalTokensVal = AppleUI.label("0", size: 26, weight: .bold, rounded: true)
    private let totalTokensSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)
    private let cacheRateVal = AppleUI.label("0%", size: 26, weight: .bold, rounded: true)
    private let cacheRateSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)
    private let avgTpsVal = AppleUI.label("0 tok/s", size: 26, weight: .bold, rounded: true)
    private let avgTpsSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)
    private let turnsVal = AppleUI.label("0", size: 26, weight: .bold, rounded: true)
    private let turnsSub = AppleUI.label("", size: 11, color: .secondaryLabelColor)

    private let chartHoverLabel = AppleUI.label("24 小时 Token 用量分布", size: 12, weight: .semibold, color: .secondaryLabelColor)
    private let hourlyChart = AppleHourlyBarChartView()
    private let modelsStack = AppleUI.vStack(spacing: 8)

    init(store: AppStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView()
        view = root

        // Top controls
        rangeSegment.segmentCount = TelemetryRange.allCases.count
        rangeSegment.segmentStyle = .rounded
        rangeSegment.borderShape = .capsule
        for (i, r) in TelemetryRange.allCases.enumerated() {
            rangeSegment.setLabel(r.displayName, forSegment: i)
        }
        rangeSegment.selectedSegment = 0
        rangeSegment.target = self
        rangeSegment.action = #selector(rangeChanged(_:))

        refreshBtn.bezelStyle = .glass
        refreshBtn.borderShape = .capsule
        refreshBtn.target = self
        refreshBtn.action = #selector(refreshAction)

        exportBtn.bezelStyle = .glass
        exportBtn.borderShape = .capsule
        exportBtn.target = self
        exportBtn.action = #selector(exportJSONAction)

        let topBar = AppleUI.hStack(spacing: 10)
        topBar.addArrangedSubview(rangeSegment)
        topBar.addArrangedSubview(AppleUI.spacer())
        topBar.addArrangedSubview(refreshBtn)
        topBar.addArrangedSubview(exportBtn)

        let topSep = AppleUI.hairline()

        // Scrollable content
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
            rootStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            rootStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -24),
            rootStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 18),
            rootStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -28)
        ])

        buildCards()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        loadSelectedRange()
    }

    private func buildCards() {
        let kpiRow = AppleUI.hStack(spacing: 12, alignment: .top)
        kpiRow.distribution = .fillEqually
        kpiRow.addArrangedSubview(makeKPI(symbol: "flame.fill", tint: .systemOrange, title: "总 Token 消耗", value: totalTokensVal, sub: totalTokensSub))
        kpiRow.addArrangedSubview(makeKPI(symbol: "bolt.shield.fill", tint: .systemGreen, title: "缓存命中率", value: cacheRateVal, sub: cacheRateSub))
        kpiRow.addArrangedSubview(makeKPI(symbol: "speedometer", tint: .systemBlue, title: "平均输出速率", value: avgTpsVal, sub: avgTpsSub))
        kpiRow.addArrangedSubview(makeKPI(symbol: "bubble.left.and.bubble.right.fill", tint: .systemIndigo, title: "对话轮次", value: turnsVal, sub: turnsSub))

        let chartCard = AppleCardView()
        let chartStack = AppleUI.vStack(spacing: 10)
        chartStack.addArrangedSubview(chartHoverLabel)
        chartStack.addArrangedSubview(hourlyChart)
        chartCard.addSubview(chartStack)
        NSLayoutConstraint.activate([
            chartStack.leadingAnchor.constraint(equalTo: chartCard.leadingAnchor, constant: 16),
            chartStack.trailingAnchor.constraint(equalTo: chartCard.trailingAnchor, constant: -16),
            chartStack.topAnchor.constraint(equalTo: chartCard.topAnchor, constant: 14),
            chartStack.bottomAnchor.constraint(equalTo: chartCard.bottomAnchor, constant: -14),
            hourlyChart.widthAnchor.constraint(equalTo: chartStack.widthAnchor),
            hourlyChart.heightAnchor.constraint(equalToConstant: 160)
        ])

        hourlyChart.onHoverBucket = { [weak self] bucket in
            guard let self else { return }
            if let b = bucket {
                self.chartHoverLabel.stringValue = String(
                    format: "%02d:00 · 总计 %@ Tokens · 缓存 %@ · %llu 轮",
                    b.hour,
                    AppFormatters.compactCount(b.totalTokens),
                    AppFormatters.compactCount(b.cacheTokens),
                    b.turns
                )
            } else {
                self.chartHoverLabel.stringValue = "24 小时 Token 用量分布（移动鼠标查看详情）"
            }
        }

        let modelsCard = AppleCardView()
        let mStack = AppleUI.vStack(spacing: 10)
        mStack.addArrangedSubview(AppleUI.sectionTitle("模型消耗排行"))
        mStack.addArrangedSubview(modelsStack)
        modelsCard.addSubview(mStack)
        NSLayoutConstraint.activate([
            mStack.leadingAnchor.constraint(equalTo: modelsCard.leadingAnchor, constant: 16),
            mStack.trailingAnchor.constraint(equalTo: modelsCard.trailingAnchor, constant: -16),
            mStack.topAnchor.constraint(equalTo: modelsCard.topAnchor, constant: 14),
            mStack.bottomAnchor.constraint(equalTo: modelsCard.bottomAnchor, constant: -14),
            modelsStack.widthAnchor.constraint(equalTo: mStack.widthAnchor)
        ])

        rootStack.addArrangedSubview(kpiRow)
        rootStack.addArrangedSubview(chartCard)
        rootStack.addArrangedSubview(modelsCard)
        NSLayoutConstraint.activate([
            kpiRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            chartCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            modelsCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor)
        ])
    }

    private func makeKPI(symbol: String, tint: NSColor, title: String, value: NSTextField, sub: NSTextField) -> NSView {
        let card = AppleCardView()
        let iconTile = AppleIconTileView(symbol: symbol, tint: tint, size: 26, iconPointSize: 12.5)
        let top = AppleUI.hStack(spacing: 8)
        top.addArrangedSubview(iconTile)
        top.addArrangedSubview(AppleUI.label(title, size: 12, weight: .semibold, color: .secondaryLabelColor))
        top.addArrangedSubview(AppleUI.spacer())

        let s = AppleUI.vStack(spacing: 6)
        s.addArrangedSubview(top)
        s.addArrangedSubview(value)
        s.addArrangedSubview(sub)
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            s.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13),
            top.widthAnchor.constraint(equalTo: s.widthAnchor)
        ])
        return card
    }

    private func loadSelectedRange() {
        let range = selectedRange
        refreshBtn.isEnabled = false
        Task {
            let snap = await store.fetchTelemetry(range: range)
            snapshot = snap
            applySnapshot(snap)
            refreshBtn.isEnabled = true
        }
    }

    private func applySnapshot(_ t: TelemetrySnapshot) {
        totalTokensVal.stringValue = AppFormatters.compactCount(t.totalTokens)
        totalTokensSub.stringValue = "输入 \(AppFormatters.compactCount(t.totalInputTokens)) · 输出 \(AppFormatters.compactCount(t.totalOutputTokens))"
        cacheRateVal.stringValue = "\(Int(t.cacheHitRate.rounded()))%"
        cacheRateSub.stringValue = "节省 \(AppFormatters.compactCount(t.totalCacheTokens)) Tokens"
        avgTpsVal.stringValue = "\(Int(t.avgTps.rounded())) tok/s"
        avgTpsSub.stringValue = t.avgTtftMs > 0 ? "平均首字延迟 \(t.avgTtftMs) ms" : "本地零代理统计"
        turnsVal.stringValue = "\(t.totalTurns)"
        turnsSub.stringValue = "扫描 \(t.scannedFiles) 个本地会话"

        hourlyChart.buckets = t.hourlyBuckets

        for v in modelsStack.arrangedSubviews {
            modelsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if t.models.isEmpty {
            modelsStack.addArrangedSubview(AppleUI.label("该时间段暂无模型调用记录", size: 12, color: .tertiaryLabelColor))
        } else {
            let maxVal = max(1, t.models.first?.totalTokens ?? 1)
            for model in t.models.prefix(8) {
                let isClaude = model.model.lowercased().contains("claude")
                let titleRow = AppleUI.hStack(spacing: 8)
                titleRow.addArrangedSubview(AppleUI.monospacedLabel(model.model, size: 11.5, weight: .medium, color: .labelColor))
                titleRow.addArrangedSubview(AppleUI.spacer())
                titleRow.addArrangedSubview(AppleUI.label("\(AppFormatters.compactCount(model.totalTokens)) · \(model.turns) 轮", size: 11, color: .secondaryLabelColor, monospacedDigits: true))

                let bar = AppleProgressBarView()
                bar.barHeight = 5
                bar.progress = Double(model.totalTokens) / Double(maxVal)
                bar.barTint = isClaude ? ApplePalette.claudeTint : ApplePalette.geminiTint

                let item = AppleUI.vStack(spacing: 4)
                item.addArrangedSubview(titleRow)
                item.addArrangedSubview(bar)
                modelsStack.addArrangedSubview(item)
                NSLayoutConstraint.activate([
                    item.widthAnchor.constraint(equalTo: modelsStack.widthAnchor),
                    titleRow.widthAnchor.constraint(equalTo: item.widthAnchor),
                    bar.widthAnchor.constraint(equalTo: item.widthAnchor)
                ])
            }
        }
    }

    @objc private func rangeChanged(_ sender: NSSegmentedControl) {
        let all = TelemetryRange.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            selectedRange = all[sender.selectedSegment]
            loadSelectedRange()
        }
    }

    @objc private func refreshAction() {
        loadSelectedRange()
    }

    @objc private func exportJSONAction() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "antigravity-telemetry-\(selectedRange.rawValue).json"
        if panel.runModal() == .OK, let url = panel.url {
            let payload: [String: Any] = [
                "range": selectedRange.rawValue,
                "total_tokens": snapshot.totalTokens,
                "input_tokens": snapshot.totalInputTokens,
                "output_tokens": snapshot.totalOutputTokens,
                "cache_tokens": snapshot.totalCacheTokens,
                "cache_hit_rate": snapshot.cacheHitRate,
                "avg_tps": snapshot.avgTps,
                "avg_ttft_ms": snapshot.avgTtftMs,
                "total_turns": snapshot.totalTurns,
                "scanned_files": snapshot.scannedFiles,
                "models": snapshot.models.map { [
                    "model": $0.model,
                    "total_tokens": $0.totalTokens,
                    "turns": $0.turns
                ] }
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: url)
                store.showToast("已导出遥测数据：\(url.lastPathComponent)")
            }
        }
    }
}

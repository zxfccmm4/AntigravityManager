import AntigravityCore
import AppKit

// MARK: - CodexBar-Inspired Precision Quota Gauge Bar (With Live Reset-Window Pace Marker)

/// Full-width macOS native horizontal quota bar featuring:
/// - Smooth rounded track & semantic fill
/// - Optional **time-pace marker** (vertical tick showing where the current clock sits
///   inside the 5h or 7d window, so you immediately see if burn rate is ahead or behind pace)
final class ApplePaceQuotaBarView: NSView {
    var remainingFraction: Double = 0 { didSet { needsDisplay = true } }
    /// Expected remaining fraction based on time left until reset (nil when unknown or full).
    var expectedRemainingFraction: Double? = nil { didSet { needsDisplay = true } }
    var barTint: NSColor = .systemBlue { didSet { needsDisplay = true } }
    var barHeight: CGFloat = 8 {
        didSet {
            heightConstraint?.constant = barHeight
            needsDisplay = true
        }
    }

    private var heightConstraint: NSLayoutConstraint?

    init(height: CGFloat = 8) {
        self.barHeight = height
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let hc = heightAnchor.constraint(equalToConstant: height)
        hc.isActive = true
        heightConstraint = hc
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let radius = bounds.height / 2.0

        // Track
        let trackColor = isDark
            ? NSColor.white.withAlphaComponent(0.11)
            : NSColor.black.withAlphaComponent(0.075)
        trackColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        // Fill
        let clamped = min(max(remainingFraction.isFinite ? remainingFraction : 0, 0), 1)
        if clamped > 0.004 {
            let fillW = min(bounds.width, max(bounds.height, bounds.width * CGFloat(clamped)))
            let fillRect = NSRect(x: 0, y: 0, width: fillW, height: bounds.height)
            let path = NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius)
            if let grad = NSGradient(starting: barTint.withAlphaComponent(0.84), ending: barTint) {
                grad.draw(in: path, angle: 0)
            } else {
                barTint.setFill()
                path.fill()
            }
        }

        // Time-elapsed pace tick marker (CodexBar signature detail)
        if let pace = expectedRemainingFraction, pace > 0.03, pace < 0.97, bounds.width > 40 {
            let tickX = min(max(bounds.width * CGFloat(pace), 2), bounds.width - 2)
            let tickRect = NSRect(x: tickX - 0.9, y: 0.5, width: 1.8, height: bounds.height - 1.0)
            let tickColor = isDark
                ? NSColor.white.withAlphaComponent(0.85)
                : NSColor.black.withAlphaComponent(0.55)
            tickColor.setFill()
            NSBezierPath(roundedRect: tickRect, xRadius: 0.9, yRadius: 0.9).fill()
        }
    }
}

// MARK: - CodexBar-Style Single Quota Window Row (Full-Width, Breathable, Zero Box Clutter)

final class AppleQuotaMetricRowView: NSView {
    private let titleLabel = AppleUI.label("", size: 12, weight: .semibold)
    private let percentLabel = AppleUI.label("—", size: 13.5, weight: .bold, monospacedDigits: true)
    private let barView = ApplePaceQuotaBarView(height: 7.5)
    private let paceLabel = AppleUI.label("", size: 10.5, color: .secondaryLabelColor, monospacedDigits: true)
    private let resetLabel = AppleUI.label("", size: 10.5, color: .tertiaryLabelColor, monospacedDigits: true)

    private var isHovered = false { didSet { needsDisplay = true } }
    private var trackingAreaRef: NSTrackingArea?
    var onTap: (() -> Void)?

    init(title: String) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous

        titleLabel.stringValue = title

        let topRow = AppleUI.hStack(spacing: 6)
        topRow.addArrangedSubview(titleLabel)
        topRow.addArrangedSubview(AppleUI.spacer())
        topRow.addArrangedSubview(percentLabel)

        let botRow = AppleUI.hStack(spacing: 6)
        botRow.addArrangedSubview(paceLabel)
        botRow.addArrangedSubview(AppleUI.spacer())
        botRow.addArrangedSubview(resetLabel)

        let stack = AppleUI.vStack(spacing: 5)
        stack.addArrangedSubview(topRow)
        stack.addArrangedSubview(barView)
        stack.addArrangedSubview(botRow)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            topRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            barView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            botRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(
        percent: Double?,
        resetISO: String?,
        windowDurationSeconds: TimeInterval,
        poolTint: NSColor,
        isPrimaryWindow: Bool
    ) {
        titleLabel.textColor = isPrimaryWindow ? .labelColor : .secondaryLabelColor
        percentLabel.stringValue = percent.map { "\(AppFormatters.quotaPercent($0)) 剩余" } ?? "暂无数据"
        percentLabel.textColor = ApplePalette.quotaTextColor(for: percent)

        barView.barHeight = isPrimaryWindow ? 7.5 : 5.5
        barView.remainingFraction = (percent ?? 0) / 100.0
        barView.barTint = ApplePalette.barColor(for: percent, poolTint: isPrimaryWindow ? poolTint : poolTint.withAlphaComponent(0.60))

        // Compute expected remaining fraction from reset countdown for pace indicator
        let expectedRemaining: Double? = {
            guard let pct = percent, pct < 99.5,
                  let resetDate = AppFormatters.parseISO(resetISO),
                  windowDurationSeconds > 0 else { return nil }
            let remainingSecs = resetDate.timeIntervalSinceNow
            guard remainingSecs > 0, remainingSecs < windowDurationSeconds else { return nil }
            return min(max(remainingSecs / windowDurationSeconds, 0), 1)
        }()
        barView.expectedRemainingFraction = expectedRemaining

        if let pct = percent {
            let used = max(0, min(100, 100 - pct))
            if pct >= 99.5 {
                paceLabel.stringValue = "满额可用"
                paceLabel.textColor = .systemGreen
            } else if let exp = expectedRemaining {
                let delta = (pct / 100.0) - exp
                if delta < -0.15 {
                    paceLabel.stringValue = "已用 \(Int(used.rounded()))% · 消耗偏快"
                    paceLabel.textColor = .systemOrange
                } else if delta > 0.15 {
                    paceLabel.stringValue = "已用 \(Int(used.rounded()))% · 余量充裕"
                    paceLabel.textColor = .secondaryLabelColor
                } else {
                    paceLabel.stringValue = "已用 \(Int(used.rounded()))% · 节奏平稳"
                    paceLabel.textColor = .secondaryLabelColor
                }
            } else {
                paceLabel.stringValue = "已用 \(Int(used.rounded()))%"
                paceLabel.textColor = .secondaryLabelColor
            }
        } else {
            paceLabel.stringValue = "等待同步"
            paceLabel.textColor = .tertiaryLabelColor
        }

        if let cd = AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent) {
            resetLabel.stringValue = cd == "满额" ? "当前满额" : "\(cd) 后重置"
            resetLabel.textColor = cd == "满额" ? .systemGreen : .tertiaryLabelColor
        } else {
            resetLabel.stringValue = "—"
            resetLabel.textColor = .tertiaryLabelColor
        }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = isHovered
            ? (isDark ? NSColor.white.withAlphaComponent(0.065) : NSColor.black.withAlphaComponent(0.04)).cgColor
            : NSColor.clear.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { if onTap != nil { isHovered = true } }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseUp(with event: NSEvent) { onTap?() }
}

// MARK: - Unified CodexBar-Style Pool Section (Header + 5h & 7d Precision Gauges, Frameless or Card)

final class ApplePoolSectionView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = AppleUI.label("", size: 13, weight: .bold)
    private let statusBadge = AppleBadgeView()
    private let fiveRow: AppleQuotaMetricRowView
    private let weekRow: AppleQuotaMetricRowView

    var onSelectWindow: ((QuotaDisplayWindow) -> Void)?
    private let pool: AppIconResolver.PoolKind

    init(pool: AppIconResolver.PoolKind, poolName: String) {
        self.pool = pool
        self.fiveRow = AppleQuotaMetricRowView(title: "5 小时会话额度")
        self.weekRow = AppleQuotaMetricRowView(title: "7 天周期额度")
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = AppIconResolver.poolIcon(pool, size: 16)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16)
        ])
        nameLabel.stringValue = poolName

        let header = AppleUI.hStack(spacing: 6)
        header.addArrangedSubview(iconView)
        header.addArrangedSubview(nameLabel)
        header.addArrangedSubview(AppleUI.spacer())
        header.addArrangedSubview(statusBadge)

        fiveRow.onTap = { [weak self] in self?.onSelectWindow?(.fiveHour) }
        weekRow.onTap = { [weak self] in self?.onSelectWindow?(.weekly) }

        let stack = AppleUI.vStack(spacing: 4)
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(fiveRow)
        stack.addArrangedSubview(weekRow)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            fiveRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            weekRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(snapshot: DualPoolWindowSnapshot, displayWindow: QuotaDisplayWindow) {
        let headline = snapshot.percent(for: displayWindow)
        let level = QuotaHealthLevel(percent: headline)
        statusBadge.configure(text: level.badgeText, color: ApplePalette.statusColor(for: level))

        let primaryIsWeekly: Bool = {
            switch displayWindow {
            case .fiveHour: return snapshot.fiveHourPercent == nil && snapshot.weeklyPercent != nil
            case .weekly: return snapshot.weeklyPercent != nil
            case .bottleneck:
                guard let f = snapshot.fiveHourPercent, let w = snapshot.weeklyPercent else { return snapshot.weeklyPercent != nil }
                return w < f
            }
        }()

        fiveRow.update(
            percent: snapshot.fiveHourPercent,
            resetISO: snapshot.fiveHourResetTime,
            windowDurationSeconds: 5 * 3600,
            poolTint: pool.tint,
            isPrimaryWindow: !primaryIsWeekly
        )
        weekRow.isHidden = snapshot.weeklyPercent == nil && displayWindow != .weekly
        weekRow.update(
            percent: snapshot.weeklyPercent,
            resetISO: snapshot.weeklyResetTime,
            windowDurationSeconds: 7 * 86400,
            poolTint: pool.tint,
            isPrimaryWindow: primaryIsWeekly
        )
    }
}

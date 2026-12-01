import AntigravityCore
import UIKit

// MARK: - Apple Native Semantic Colors, Liquid Glass & Spring Motion (macOS 26 / iOS 26)

enum AppleStyle {
    static var accent: UIColor { .tintColor }
    static let geminiTint: UIColor = .systemBlue
    static let claudeTint: UIColor = .systemOrange
    static let healthy: UIColor = .systemGreen
    static let warning: UIColor = .systemOrange
    static let critical: UIColor = .systemRed
    static let ultraTint: UIColor = .systemPurple
    static let enterpriseTint: UIColor = .systemTeal

    static let groupedBackground: UIColor = .systemGroupedBackground
    static let cardBackground: UIColor = .secondarySystemGroupedBackground
    static let insetPanelBackground: UIColor = .tertiarySystemFill
    static let tertiaryFill: UIColor = .tertiarySystemFill

    static func quotaColor(for percent: Double) -> UIColor {
        if percent >= 50 { return .systemGreen }
        if percent >= 20 { return .systemOrange }
        return .systemRed
    }

    static func tierColor(for tier: SubscriptionTier) -> UIColor {
        switch tier {
        case .ultra: return .systemPurple
        case .pro: return .systemBlue
        case .enterprise: return .systemTeal
        case .free: return .secondaryLabel
        }
    }

    static func tabularFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func roundedTabularFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded) {
            let monoSettings: [[UIFontDescriptor.FeatureKey: Int]] = [
                [
                    .type: kNumberSpacingType,
                    .selector: kMonospacedNumbersSelector
                ]
            ]
            let finalDesc = desc.addingAttributes([.featureSettings: monoSettings])
            return UIFont(descriptor: finalDesc, size: size)
        }
        return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func springAnimate(
        duration: TimeInterval = 0.40,
        bounce: CGFloat = 0.18,
        delay: TimeInterval = 0,
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        UIView.animate(
            springDuration: duration,
            bounce: bounce,
            initialSpringVelocity: 0,
            delay: delay,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: animations,
            completion: completion
        )
    }

    static func snappySpring(
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        springAnimate(duration: 0.28, bounce: 0.22, animations: animations, completion: completion)
    }

    /// macOS 26 / iOS 26 progressive soft scroll edge glass blur
    static func applyScrollEdgeEffects(to scrollView: UIScrollView) {
        scrollView.topEdgeEffect.style = .soft
        scrollView.bottomEdgeEffect.style = .soft
    }

    /// macOS 26 / iOS 26 native Liquid Glass button configuration
    static func glassButtonConfiguration(
        prominent: Bool = false,
        title: String? = nil,
        symbol: String? = nil,
        size: UIButton.Configuration.Size = .small
    ) -> UIButton.Configuration {
        var cfg = prominent ? UIButton.Configuration.prominentGlass() : UIButton.Configuration.glass()
        cfg.title = title
        if let symbol {
            cfg.image = UIImage(systemName: symbol)
            cfg.imagePadding = 6
        }
        cfg.buttonSize = size
        cfg.cornerStyle = .capsule
        return cfg
    }

    /// Official Antigravity rainbow arch mark from Assets.xcassets
    static var brandMarkImage: UIImage? {
        UIImage(named: "BrandMark")
    }
}

// MARK: - Formatting Utilities

enum AppFormatters {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()

    static func compactCount(_ value: UInt64) -> String {
        let d = Double(value)
        if d >= 1_000_000_000 { return String(format: "%.2fB", d / 1_000_000_000) }
        if d >= 1_000_000 { return String(format: "%.2fM", d / 1_000_000) }
        if d >= 1_000 { return String(format: "%.1fK", d / 1_000) }
        return "\(value)"
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: Int64(bytes))
    }

    static func countdown(fromISO isoString: String?) -> String? {
        guard let isoString, !isoString.isEmpty else { return nil }
        guard let target = isoFrac.date(from: isoString) ?? isoPlain.date(from: isoString) else {
            return nil
        }
        let secs = Int(target.timeIntervalSinceNow)
        if secs <= 0 { return "即将重置" }
        let days = secs / 86400
        let hours = (secs % 86400) / 3600
        let mins = (secs % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(max(1, mins))m"
    }

    static func relativeDate(timestamp: Int64) -> String {
        guard timestamp > 0 else { return "从未" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Smooth Rolling Counter Label (CADisplayLink)

final class AnimatedCounterLabel: UILabel {
    private var displayLink: CADisplayLink?
    private var startValue: Double = 0
    private var targetValue: Double = 0
    private var startTime: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0.45
    private var formatter: ((Double) -> String)?
    private var hasInitializedValue = false

    deinit {
        displayLink?.invalidate()
    }

    func setAnimatedValue(_ newValue: Double, duration: CFTimeInterval = 0.45, formatter: @escaping (Double) -> String) {
        self.formatter = formatter
        if !hasInitializedValue || abs(newValue - targetValue) < 0.001 {
            hasInitializedValue = true
            targetValue = newValue
            startValue = newValue
            text = formatter(newValue)
            return
        }
        startValue = targetValue
        targetValue = newValue
        self.duration = duration
        startTime = CACurrentMediaTime()

        displayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick() {
        let elapsed = CACurrentMediaTime() - startTime
        let progress = min(max(elapsed / duration, 0), 1)
        let eased = 1.0 - pow(1.0 - progress, 3.0)
        let current = startValue + (targetValue - startValue) * eased
        text = formatter?(current)
        if progress >= 1 {
            displayLink?.invalidate()
            displayLink = nil
            text = formatter?(targetValue)
        }
    }
}

// MARK: - Smooth Spring-Animated Capsule Progress Bar

final class SmoothCapsuleProgressBar: UIView {
    private let trackView = UIView()
    private let fillView = UIView()
    private var currentProgress: CGFloat = 0
    private var barHeight: CGFloat

    init(height: CGFloat = 6) {
        self.barHeight = height
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        trackView.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        trackView.layer.cornerCurve = .continuous
        trackView.clipsToBounds = true
        addSubview(trackView)

        fillView.backgroundColor = .systemBlue
        fillView.layer.cornerCurve = .continuous
        trackView.addSubview(fillView)

        heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        trackView.frame = bounds
        trackView.layer.cornerRadius = bounds.height / 2
        fillView.layer.cornerRadius = bounds.height / 2
        updateFillFrame(animated: false)
    }

    func setProgress(_ progress: CGFloat, tint: UIColor, animated: Bool = true) {
        let clamped = min(max(progress, 0), 1)
        let changed = abs(clamped - currentProgress) > 0.002 || fillView.backgroundColor != tint
        currentProgress = clamped
        guard changed else { return }

        if animated && bounds.width > 0 {
            AppleStyle.springAnimate(duration: 0.46, bounce: 0.12) {
                self.fillView.backgroundColor = tint
                self.updateFillFrame(animated: false)
            }
        } else {
            fillView.backgroundColor = tint
            updateFillFrame(animated: false)
        }
    }

    private func updateFillFrame(animated: Bool) {
        let targetW: CGFloat
        if currentProgress <= 0.001 {
            targetW = 0
        } else {
            targetW = max(bounds.height, bounds.width * currentProgress)
        }
        fillView.frame = CGRect(x: 0, y: 0, width: targetW, height: bounds.height)
    }
}

// MARK: - High-Visibility Dual-Window (5h / 7d) Quota Block

final class DualWindowQuotaCardView: UIView {
    private let iconView = UIImageView()
    private let poolTitleLabel = UILabel()
    private let effectiveLabel = UILabel()

    private let row5h: WindowMeterRow
    private let row7d: WindowMeterRow

    private var poolTint: UIColor = .systemBlue

    init(compact: Bool = false) {
        self.row5h = WindowMeterRow(windowTag: "5h", tagTint: .systemBlue, compact: compact)
        self.row7d = WindowMeterRow(windowTag: "7d", tagTint: .systemIndigo, compact: compact)
        super.init(frame: .zero)

        backgroundColor = UIColor.tertiarySystemFill.withAlphaComponent(0.55)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor

        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: compact ? 11 : 12.5, weight: .semibold)

        poolTitleLabel.font = .preferredFont(forTextStyle: compact ? .caption1 : .footnote).withWeight(.semibold)
        poolTitleLabel.textColor = .label

        effectiveLabel.font = AppleStyle.roundedTabularFont(size: compact ? 13 : 14.5, weight: .bold)
        effectiveLabel.textAlignment = .right
        effectiveLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let header = UIStackView(arrangedSubviews: [iconView, poolTitleLabel, UIView(), effectiveLabel])
        header.axis = .horizontal
        header.spacing = 6
        header.alignment = .center

        let stack = UIStackView(arrangedSubviews: [header, row5h, row7d])
        stack.axis = .vertical
        stack.spacing = compact ? 6 : 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let padV: CGFloat = compact ? 8 : 10
        let padH: CGFloat = compact ? 10 : 12
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: padV),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padH),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padH),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padV)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
        }
    }

    func configure(
        poolName: String,
        symbol: String,
        tint: UIColor,
        snapshot: DualPoolWindowSnapshot,
        animated: Bool = true
    ) {
        self.poolTint = tint
        iconView.image = UIImage(systemName: symbol)
        iconView.tintColor = tint
        poolTitleLabel.text = poolName

        if let eff = snapshot.effectivePercent {
            effectiveLabel.text = "\(Int(eff.rounded()))%"
            effectiveLabel.textColor = AppleStyle.quotaColor(for: eff)
        } else {
            effectiveLabel.text = "—"
            effectiveLabel.textColor = .tertiaryLabel
        }

        row5h.configure(
            percent: snapshot.fiveHourPercent,
            resetISO: snapshot.fiveHourResetTime,
            accentTint: tint,
            animated: animated
        )
        row7d.configure(
            percent: snapshot.weeklyPercent,
            resetISO: snapshot.weeklyResetTime,
            accentTint: tint,
            animated: animated
        )
    }

    // MARK: - Single Window Row (5h or 7d)

    private final class WindowMeterRow: UIView {
        private let tagContainer = UIView()
        private let tagLabel = UILabel()
        private let bar: SmoothCapsuleProgressBar
        private let percentLabel = UILabel()
        private let resetLabel = UILabel()

        init(windowTag: String, tagTint: UIColor, compact: Bool) {
            self.bar = SmoothCapsuleProgressBar(height: compact ? 5.5 : 6.5)
            super.init(frame: .zero)

            tagContainer.layer.cornerRadius = 5
            tagContainer.layer.cornerCurve = .continuous
            tagContainer.backgroundColor = tagTint.withAlphaComponent(0.14)
            tagContainer.translatesAutoresizingMaskIntoConstraints = false

            tagLabel.text = windowTag
            tagLabel.font = .monospacedSystemFont(ofSize: compact ? 9.5 : 10.5, weight: .bold)
            tagLabel.textColor = tagTint
            tagLabel.textAlignment = .center
            tagLabel.translatesAutoresizingMaskIntoConstraints = false
            tagContainer.addSubview(tagLabel)

            NSLayoutConstraint.activate([
                tagContainer.widthAnchor.constraint(equalToConstant: compact ? 26 : 28),
                tagContainer.heightAnchor.constraint(equalToConstant: compact ? 17 : 18),
                tagLabel.centerXAnchor.constraint(equalTo: tagContainer.centerXAnchor),
                tagLabel.centerYAnchor.constraint(equalTo: tagContainer.centerYAnchor)
            ])

            percentLabel.font = AppleStyle.tabularFont(size: compact ? 11.5 : 12.5, weight: .bold)
            percentLabel.textAlignment = .right
            percentLabel.translatesAutoresizingMaskIntoConstraints = false
            percentLabel.widthAnchor.constraint(equalToConstant: compact ? 34 : 38).isActive = true

            resetLabel.font = AppleStyle.tabularFont(size: compact ? 10 : 10.5, weight: .medium)
            resetLabel.textColor = .secondaryLabel
            resetLabel.textAlignment = .right
            resetLabel.translatesAutoresizingMaskIntoConstraints = false
            resetLabel.widthAnchor.constraint(equalToConstant: compact ? 44 : 50).isActive = true

            let stack = UIStackView(arrangedSubviews: [tagContainer, bar, percentLabel, resetLabel])
            stack.axis = .horizontal
            stack.spacing = compact ? 6 : 8
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: topAnchor),
                stack.leadingAnchor.constraint(equalTo: leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func configure(percent: Double?, resetISO: String?, accentTint: UIColor, animated: Bool) {
            if let pct = percent {
                let rounded = Int(pct.rounded())
                let healthColor = AppleStyle.quotaColor(for: pct)
                percentLabel.text = "\(rounded)%"
                percentLabel.textColor = healthColor
                bar.setProgress(CGFloat(pct / 100.0), tint: healthColor, animated: animated)
                tagContainer.backgroundColor = healthColor.withAlphaComponent(0.15)
                tagLabel.textColor = healthColor
            } else {
                percentLabel.text = "—"
                percentLabel.textColor = .tertiaryLabel
                bar.setProgress(0, tint: accentTint.withAlphaComponent(0.3), animated: false)
                tagContainer.backgroundColor = UIColor.secondaryLabel.withAlphaComponent(0.10)
                tagLabel.textColor = .secondaryLabel
            }

            if let cd = AppFormatters.countdown(fromISO: resetISO) {
                resetLabel.text = cd
                resetLabel.textColor = .secondaryLabel
            } else {
                resetLabel.text = "—"
                resetLabel.textColor = .quaternaryLabel
            }
        }
    }
}

// MARK: - Live Breathing Pulse Dot

final class LivePulseDotView: UIView {
    private let coreDot = UIView()
    private let haloDot = UIView()
    private var isPulsing = false

    init(size: CGFloat = 8) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        haloDot.layer.cornerRadius = size / 2
        haloDot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(haloDot)

        coreDot.layer.cornerRadius = size / 2
        coreDot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(coreDot)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            haloDot.topAnchor.constraint(equalTo: topAnchor),
            haloDot.bottomAnchor.constraint(equalTo: bottomAnchor),
            haloDot.leadingAnchor.constraint(equalTo: leadingAnchor),
            haloDot.trailingAnchor.constraint(equalTo: trailingAnchor),
            coreDot.topAnchor.constraint(equalTo: topAnchor),
            coreDot.bottomAnchor.constraint(equalTo: bottomAnchor),
            coreDot.leadingAnchor.constraint(equalTo: leadingAnchor),
            coreDot.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(color: UIColor, pulsing: Bool) {
        coreDot.backgroundColor = color
        haloDot.backgroundColor = color.withAlphaComponent(0.45)

        if pulsing && !isPulsing {
            isPulsing = true
            haloDot.isHidden = false
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1.0
            scale.toValue = 2.2
            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.65
            opacity.toValue = 0.0
            let group = CAAnimationGroup()
            group.animations = [scale, opacity]
            group.duration = 1.8
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = false
            haloDot.layer.add(group, forKey: "pulse")
        } else if !pulsing && isPulsing {
            isPulsing = false
            haloDot.layer.removeAnimation(forKey: "pulse")
            haloDot.isHidden = true
        } else if !pulsing {
            haloDot.isHidden = true
        }
    }
}

// MARK: - Account Monogram Badge

final class AccountMonogramView: UIView {
    private let label = UILabel()

    init(size: CGFloat = 36) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = size * 0.28
        layer.cornerCurve = .continuous

        label.font = AppleStyle.roundedTabularFont(size: size * 0.42, weight: .bold)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(email: String, tier: SubscriptionTier, restricted: Bool) {
        let prefix = email.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1).uppercased()
        label.text = prefix.isEmpty ? "A" : prefix
        let tint: UIColor = restricted ? .systemRed : AppleStyle.tierColor(for: tier)
        backgroundColor = tint.withAlphaComponent(0.15)
        label.textColor = tint
    }
}

// MARK: - Interactive Pointer Hover & Spring Press Card Base Cell

class InteractiveAppleCardCell: UICollectionViewCell {
    private var isHovered = false
    private let hoverBorderLayer = CALayer()
    var baseAccentBorderColor: UIColor? {
        didSet { updateBorderAppearance() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.backgroundColor = AppleStyle.cardBackground
        contentView.layer.cornerRadius = 16
        contentView.layer.cornerCurve = .continuous
        contentView.layer.shadowColor = UIColor.black.cgColor
        contentView.layer.shadowOpacity = 0.04
        contentView.layer.shadowRadius = 8
        contentView.layer.shadowOffset = CGSize(width: 0, height: 2)

        hoverBorderLayer.cornerRadius = 16
        hoverBorderLayer.cornerCurve = .continuous
        hoverBorderLayer.borderWidth = 1.0
        hoverBorderLayer.borderColor = UIColor.separator.withAlphaComponent(0.22).cgColor
        contentView.layer.addSublayer(hoverBorderLayer)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        contentView.addGestureRecognizer(hover)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverBorderLayer.frame = contentView.bounds
        CATransaction.commit()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            updateBorderAppearance()
        }
    }

    override var isHighlighted: Bool {
        didSet {
            updateTransformAndRim()
        }
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if !isHovered {
                isHovered = true
                updateTransformAndRim()
            }
        case .ended, .cancelled, .failed:
            if isHovered {
                isHovered = false
                updateTransformAndRim()
            }
        default:
            break
        }
    }

    private func updateBorderAppearance() {
        let rimColor: UIColor
        if isHovered {
            rimColor = (baseAccentBorderColor ?? UIColor.label).withAlphaComponent(baseAccentBorderColor != nil ? 0.55 : 0.18)
        } else if let accent = baseAccentBorderColor {
            rimColor = accent.withAlphaComponent(0.38)
        } else {
            rimColor = UIColor.separator.withAlphaComponent(0.22)
        }
        hoverBorderLayer.borderColor = rimColor.cgColor
        hoverBorderLayer.borderWidth = baseAccentBorderColor != nil ? 1.25 : 1.0
    }

    private func updateTransformAndRim() {
        let scale: CGFloat
        let shadowOpacity: Float
        let shadowRadius: CGFloat
        if isHighlighted {
            scale = 0.985
            shadowOpacity = 0.03
            shadowRadius = 4
        } else if isHovered {
            scale = 1.01
            shadowOpacity = 0.10
            shadowRadius = 14
        } else {
            scale = 1.0
            shadowOpacity = 0.04
            shadowRadius = 8
        }

        AppleStyle.springAnimate(duration: 0.28, bounce: 0.22) {
            self.contentView.transform = CGAffineTransform(scaleX: scale, y: scale)
            self.contentView.layer.shadowOpacity = shadowOpacity
            self.contentView.layer.shadowRadius = shadowRadius
            self.updateBorderAppearance()
        }
    }
}

// MARK: - Sidebar Brand Title View

final class SidebarBrandTitleView: UIView {
    init() {
        super.init(frame: .zero)
        let icon = UIImageView(image: AppleStyle.brandMarkImage)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20)
        ])

        let label = UILabel()
        label.text = "Antigravity"
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .label

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.spacing = 7
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

// MARK: - Native Apple Capsule Badge

final class NativeCapsuleBadge: UIView {
    private let label = UILabel()

    init(text: String = "", color: UIColor = .systemBlue) {
        super.init(frame: .zero)
        layer.cornerCurve = .continuous
        label.font = UIFont.preferredFont(forTextStyle: .caption2).withTraits(.traitBold)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        ])
        configure(text: text, color: color)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func configure(text: String, color: UIColor) {
        label.text = text
        label.textColor = color
        backgroundColor = color.withAlphaComponent(0.14)
    }
}

// MARK: - Native System Settings Style Icon Tile

final class SettingsIconView: UIView {
    private let iconView = UIImageView()
    private let symbolConfig: UIImage.SymbolConfiguration

    init(symbolName: String, backgroundColor: UIColor, size: CGFloat = 28) {
        self.symbolConfig = UIImage.SymbolConfiguration(pointSize: size * 0.50, weight: .semibold)
        super.init(frame: .zero)
        self.backgroundColor = backgroundColor
        layer.cornerRadius = size * 0.25
        layer.cornerCurve = .continuous

        iconView.image = UIImage(systemName: symbolName, withConfiguration: symbolConfig)
        iconView.tintColor = .white
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(symbolName: String? = nil, backgroundColor: UIColor) {
        self.backgroundColor = backgroundColor
        if let symbolName {
            iconView.image = UIImage(systemName: symbolName, withConfiguration: symbolConfig)
        }
    }

    func bounce() {
        iconView.playSpringBounce()
    }
}

extension UIView {
    func playSpringBounce() {
        transform = CGAffineTransform(scaleX: 0.82, y: 0.82)
        AppleStyle.springAnimate(duration: 0.36, bounce: 0.42) {
            self.transform = .identity
        }
    }

    func playSingleSpin() {
        let anim = CABasicAnimation(keyPath: "transform.rotation.z")
        anim.fromValue = 0
        anim.toValue = CGFloat.pi * 2
        anim.duration = 0.52
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(anim, forKey: "singleSpin")
    }

    func setContinuousSpin(_ spinning: Bool) {
        let key = "continuousSpin"
        if spinning {
            guard layer.animation(forKey: key) == nil else { return }
            let anim = CABasicAnimation(keyPath: "transform.rotation.z")
            anim.fromValue = 0
            anim.toValue = CGFloat.pi * 2
            anim.duration = 0.9
            anim.repeatCount = .infinity
            anim.isRemovedOnCompletion = false
            layer.add(anim, forKey: key)
        } else {
            layer.removeAnimation(forKey: key)
        }
    }
}

// MARK: - Section Header Supplementary View

final class NativeSectionHeaderView: UICollectionReusableView {
    static let reuseIdentifier = "NativeSectionHeaderView"

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .title3).withTraits(.traitBold)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true

        subtitleLabel.font = .preferredFont(forTextStyle: .footnote)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, subtitle: String? = nil) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = (subtitle == nil || subtitle?.isEmpty == true)
    }
}

// MARK: - UIFont Trait & Weight Helpers

extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }

    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: pointSize, weight: weight)
        return UIFontMetrics.default.scaledFont(for: base)
    }
}

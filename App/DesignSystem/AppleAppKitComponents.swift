import AntigravityCore
import AppKit

// MARK: - Top-Down Flipped Container View (For NSScrollView Documents)

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Native macOS 26 AppKit UI Factories

@MainActor
enum AppleUI {
    static func label(
        _ text: String = "",
        size: CGFloat = 13,
        weight: NSFont.Weight = .regular,
        color: NSColor = .labelColor,
        monospacedDigits: Bool = false,
        rounded: Bool = false,
        lineBreakMode: NSLineBreakMode = .byTruncatingTail,
        maxLines: Int = 1
    ) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        if rounded {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let roundedFont = NSFont(descriptor: desc, size: size) {
                tf.font = roundedFont
            } else {
                tf.font = base
            }
        } else if monospacedDigits {
            tf.font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        } else {
            tf.font = NSFont.systemFont(ofSize: size, weight: weight)
        }
        tf.textColor = color
        tf.lineBreakMode = lineBreakMode
        tf.maximumNumberOfLines = maxLines
        tf.cell?.truncatesLastVisibleLine = true
        tf.translatesAutoresizingMaskIntoConstraints = false
        return tf
    }

    static func monospacedLabel(
        _ text: String = "",
        size: CGFloat = 11,
        weight: NSFont.Weight = .medium,
        color: NSColor = .secondaryLabelColor
    ) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.font = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        tf.textColor = color
        tf.lineBreakMode = .byTruncatingMiddle
        tf.maximumNumberOfLines = 1
        tf.translatesAutoresizingMaskIntoConstraints = false
        return tf
    }

    static func vStack(spacing: CGFloat = 8, alignment: NSLayoutConstraint.Attribute = .leading) -> NSStackView {
        let s = NSStackView()
        s.orientation = .vertical
        s.spacing = spacing
        s.alignment = alignment
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    static func hStack(spacing: CGFloat = 8, alignment: NSLayoutConstraint.Attribute = .centerY) -> NSStackView {
        let s = NSStackView()
        s.orientation = .horizontal
        s.spacing = spacing
        s.alignment = alignment
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    static func spacer() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        v.setContentHuggingPriority(.defaultLow, for: .vertical)
        return v
    }

    static func hairline() -> NSView {
        HairlineSeparatorView()
    }

    static func sectionTitle(_ text: String) -> NSTextField {
        label(text, size: 12, weight: .semibold, color: .secondaryLabelColor)
    }

    static func pageHeader(title: String, subtitle: String? = nil, trailing: NSView? = nil) -> NSView {
        let titleLbl = label(title, size: 22, weight: .bold)
        let col = vStack(spacing: 2)
        col.addArrangedSubview(titleLbl)
        if let subtitle {
            col.addArrangedSubview(label(subtitle, size: 12, color: .secondaryLabelColor))
        }
        let row = hStack(spacing: 12, alignment: .centerY)
        row.addArrangedSubview(col)
        row.addArrangedSubview(spacer())
        if let trailing {
            row.addArrangedSubview(trailing)
        }
        return row
    }

    static func scrollView(documentView: NSView, drawsBackground: Bool = false) -> NSScrollView {
        let sv = NSScrollView()
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = false
        sv.autohidesScrollers = true
        sv.drawsBackground = drawsBackground
        sv.borderType = .noBorder
        sv.documentView = documentView
        sv.translatesAutoresizingMaskIntoConstraints = false
        return sv
    }

    /// Native macOS 26 Liquid Glass `NSButton` factory.
    static func glassButton(
        title: String = "",
        symbol: String? = nil,
        prominent: Bool = false,
        destructive: Bool = false,
        capsule: Bool = true,
        controlSize: NSControl.ControlSize = .regular,
        target: AnyObject?,
        action: Selector?
    ) -> NSButton {
        let btn = NSButton()
        btn.title = title
        btn.bezelStyle = .glass
        btn.controlSize = controlSize
        btn.borderShape = title.isEmpty ? .circle : (capsule ? .capsule : .roundedRectangle)
        if let symbol {
            let pt: CGFloat = controlSize == .small ? 11.5 : 13
            btn.image = AppIconResolver.symbol(symbol, pointSize: pt, weight: .medium)
            btn.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        if prominent {
            btn.bezelColor = .controlAccentColor
            btn.tintProminence = .primary
        } else if destructive {
            btn.contentTintColor = .systemRed
            btn.tintProminence = .secondary
        }
        btn.target = target
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }
}

// MARK: - Closure-Backed Native macOS 26 Glass Button Wrapper

final class AppleButton: NSButton {
    enum Variant {
        case primary
        case secondary
        case ghost
        case destructive
    }

    var variant: Variant { didSet { applyStyle() } }
    var symbolName: String? { didSet { applyIcon() } }
    var onAction: (() -> Void)?

    private let iconPointSize: CGFloat

    init(
        title: String = "",
        symbol: String? = nil,
        variant: Variant = .secondary,
        height: CGFloat = 28,
        horizontalPadding: CGFloat = 10,
        iconPointSize: CGFloat = 11.5,
        onAction: (() -> Void)? = nil
    ) {
        self.variant = variant
        self.symbolName = symbol
        self.iconPointSize = iconPointSize
        self.onAction = onAction
        super.init(frame: .zero)
        self.title = title
        self.translatesAutoresizingMaskIntoConstraints = false
        self.controlSize = height <= 26 ? .small : .regular
        self.target = self
        self.action = #selector(handleClick)
        applyStyle()
        applyIcon()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func applyStyle() {
        switch variant {
        case .primary:
            bezelStyle = .glass
            borderShape = title.isEmpty ? .circle : .capsule
            bezelColor = .controlAccentColor
            tintProminence = .primary
            isBordered = true
            contentTintColor = nil

        case .secondary:
            bezelStyle = .glass
            borderShape = title.isEmpty ? .circle : .capsule
            bezelColor = nil
            tintProminence = .automatic
            isBordered = true
            contentTintColor = nil

        case .ghost:
            bezelStyle = .accessoryBarAction
            borderShape = title.isEmpty ? .circle : .capsule
            bezelColor = nil
            isBordered = true
            contentTintColor = nil

        case .destructive:
            bezelStyle = .glass
            borderShape = title.isEmpty ? .circle : .capsule
            bezelColor = nil
            tintProminence = .secondary
            isBordered = true
            contentTintColor = .systemRed
        }
    }

    private func applyIcon() {
        guard let symbolName else {
            image = nil
            imagePosition = .noImage
            return
        }
        image = AppIconResolver.symbol(symbolName, pointSize: iconPointSize, weight: .medium)
        imagePosition = title.isEmpty ? .imageOnly : .imageLeading
    }

    @objc private func handleClick() {
        onAction?()
    }
}

// MARK: - Subtle Apple Hairline Separator

private final class HairlineSeparatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 0.5).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(isDark ? 0.30 : 0.20).cgColor
    }
}

// MARK: - macOS 26 Native Grouped Surface & Control Center Tile

final class AppleCardView: NSView {
    enum Style {
        case standard      // Clean macOS 26 grouped card (16pt radius, crisp elevation)
        case popoverTile   // Subtle translucent Control Center module inside NSGlassEffectView
        case inset         // Recessed inner surface (e.g., menu bar preview pill)
        case spotlight     // Soft accent-tinted hero spotlight card
    }

    var style: Style { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat { didSet { needsDisplay = true; layer?.cornerRadius = cornerRadius } }
    var borderTint: NSColor? { didSet { needsDisplay = true } }
    var fillOverride: NSColor? { didSet { needsDisplay = true } }

    init(style: Style = .standard, cornerRadius: CGFloat = 16) {
        self.style = style
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous

        if let fillOverride {
            layer.backgroundColor = fillOverride.cgColor
        } else {
            switch style {
            case .standard:
                layer.backgroundColor = (isDark
                    ? NSColor.white.withAlphaComponent(0.055)
                    : NSColor.white.withAlphaComponent(0.96)).cgColor
            case .popoverTile:
                layer.backgroundColor = (isDark
                    ? NSColor.white.withAlphaComponent(0.08)
                    : NSColor.white.withAlphaComponent(0.48)).cgColor
            case .inset:
                layer.backgroundColor = (isDark
                    ? NSColor.black.withAlphaComponent(0.28)
                    : NSColor.black.withAlphaComponent(0.055)).cgColor
            case .spotlight:
                layer.backgroundColor = (isDark
                    ? NSColor.controlAccentColor.withAlphaComponent(0.11)
                    : NSColor.controlAccentColor.withAlphaComponent(0.055)).cgColor
            }
        }

        if let borderTint {
            layer.borderColor = borderTint.cgColor
            layer.borderWidth = 1.0
        } else {
            switch style {
            case .standard:
                layer.borderColor = (isDark
                    ? NSColor.white.withAlphaComponent(0.09)
                    : NSColor.black.withAlphaComponent(0.055)).cgColor
                layer.borderWidth = 0.5
            case .popoverTile:
                layer.borderColor = (isDark
                    ? NSColor.white.withAlphaComponent(0.12)
                    : NSColor.white.withAlphaComponent(0.65)).cgColor
                layer.borderWidth = 0.5
            case .inset:
                layer.borderColor = (isDark
                    ? NSColor.white.withAlphaComponent(0.07)
                    : NSColor.black.withAlphaComponent(0.06)).cgColor
                layer.borderWidth = 0.5
            case .spotlight:
                layer.borderColor = NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.30 : 0.18).cgColor
                layer.borderWidth = 0.75
            }
        }

        if (style == .standard || style == .spotlight) && !isDark {
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.045
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: -2)
        } else {
            layer.shadowOpacity = 0
        }
    }
}

// MARK: - Circular Monogram Avatar View

final class AppleAvatarView: NSView {
    var text: String = "A" { didSet { needsDisplay = true } }
    var tint: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    var isMasked: Bool = false { didSet { needsDisplay = true } }

    init(size: CGFloat = 32) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(ovalIn: bounds)
        let topColor = tint.blended(withFraction: 0.22, of: .white) ?? tint
        let botColor = tint.blended(withFraction: 0.18, of: .black) ?? tint
        if let grad = NSGradient(starting: topColor, ending: botColor) {
            grad.draw(in: path, angle: -90)
        } else {
            tint.setFill()
            path.fill()
        }

        if isMasked {
            if let img = AppIconResolver.symbol("person.fill", pointSize: bounds.height * 0.44, weight: .bold, tint: .white) {
                let sz = img.size
                img.draw(in: NSRect(
                    x: (bounds.width - sz.width) / 2.0,
                    y: (bounds.height - sz.height) / 2.0,
                    width: sz.width,
                    height: sz.height
                ))
            }
        } else {
            let initial = String(text.prefix(1)).uppercased()
            let base = NSFont.systemFont(ofSize: bounds.height * 0.44, weight: .bold)
            let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: bounds.height * 0.44) } ?? base
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let sz = (initial as NSString).size(withAttributes: attr)
            (initial as NSString).draw(
                at: NSPoint(x: (bounds.width - sz.width) / 2.0, y: (bounds.height - sz.height) / 2.0 + 0.5),
                withAttributes: attr
            )
        }
    }
}

// MARK: - Anti-Aliased Circular Ring Progress Gauge (Apple Watch / Battery Widget Style)

final class AppleRingGaugeView: NSView {
    var progress: Double = 0 { didSet { needsDisplay = true } }
    var tint: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    var lineWidth: CGFloat = 4.2 { didSet { needsDisplay = true } }
    var centerImage: NSImage? { didSet { needsDisplay = true } }
    var centerText: String? { didSet { needsDisplay = true } }

    init(size: CGFloat = 42, lineWidth: CGFloat = 4.2) {
        self.lineWidth = lineWidth
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let radius = (min(bounds.width, bounds.height) - lineWidth) / 2.0 - 0.5

        // Track ring
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
        track.lineWidth = lineWidth
        (isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).setStroke()
        track.stroke()

        // Progress arc
        let clamped = min(max(progress.isFinite ? progress : 0, 0), 1)
        if clamped > 0.005 {
            let startAngle: CGFloat = 90
            let sweep = max(10, 360 * CGFloat(clamped))
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: startAngle - sweep, clockwise: true)
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            tint.setStroke()
            arc.stroke()
        }

        // Center image or text
        if let centerImage {
            let iconSize = min(bounds.width, bounds.height) * 0.46
            centerImage.draw(in: NSRect(
                x: center.x - iconSize / 2.0,
                y: center.y - iconSize / 2.0,
                width: iconSize,
                height: iconSize
            ))
        } else if let centerText, !centerText.isEmpty {
            let font = NSFont.monospacedDigitSystemFont(ofSize: bounds.height * 0.26, weight: .bold)
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let sz = (centerText as NSString).size(withAttributes: attr)
            (centerText as NSString).draw(at: NSPoint(x: center.x - sz.width / 2.0, y: center.y - sz.height / 2.0), withAttributes: attr)
        }
    }
}

// MARK: - Smooth Mini Wave Sparkline (For Dashboard Today Token KPI)

final class AppleMiniSparklineView: NSView {
    var buckets: [HourlyTelemetryBucket] = [] { didSet { needsDisplay = true } }
    var tint: NSColor = .systemOrange { didSet { needsDisplay = true } }

    init(height: CGFloat = 28) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        guard buckets.count >= 2, bounds.width > 4, bounds.height > 4 else { return }
        let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
        let hasData = (buckets.map(\.totalTokens).max() ?? 0) > 0
        guard hasData else {
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 2, width: bounds.width, height: 2), xRadius: 1, yRadius: 1).fill()
            return
        }

        let padY: CGFloat = 3
        let usableH = max(2, bounds.height - padY * 2)
        let stepX = bounds.width / CGFloat(buckets.count - 1)
        let pts: [NSPoint] = buckets.enumerated().map { idx, b in
            let ratio = CGFloat(b.totalTokens) / CGFloat(maxVal)
            return NSPoint(x: CGFloat(idx) * stepX, y: padY + usableH * ratio)
        }

        let line = NSBezierPath()
        line.move(to: pts[0])
        for i in 1..<pts.count {
            let p0 = pts[i - 1]
            let p1 = pts[i]
            let midX = (p0.x + p1.x) * 0.5
            line.curve(to: p1, controlPoint1: NSPoint(x: midX, y: p0.y), controlPoint2: NSPoint(x: midX, y: p1.y))
        }

        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: pts.last!.x, y: 0))
        area.line(to: NSPoint(x: pts.first!.x, y: 0))
        area.close()

        if let grad = NSGradient(starting: tint.withAlphaComponent(0.28), ending: tint.withAlphaComponent(0.01)) {
            grad.draw(in: area, angle: -90)
        }

        line.lineWidth = 1.7
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        tint.setStroke()
        line.stroke()
    }
}

// MARK: - macOS 26 System Settings Icon Tile

final class AppleIconTileView: NSView {
    private let iconView = NSImageView()
    private let tint: NSColor

    init(symbol: String, tint: NSColor, size: CGFloat = 28, iconPointSize: CGFloat = 13.5) {
        self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = AppIconResolver.symbol(symbol, pointSize: iconPointSize, weight: .semibold, tint: tint)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.cornerRadius = bounds.height * 0.28
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = tint.withAlphaComponent(isDark ? 0.22 : 0.12).cgColor
    }
}

// MARK: - Translucent Semantic Pill Badge

final class AppleBadgeView: NSView {
    private let textField = AppleUI.label("", size: 10, weight: .semibold)
    private var tint: NSColor = .secondaryLabelColor

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(textField)
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7.5),
            textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7.5),
            textField.topAnchor.constraint(equalTo: topAnchor, constant: 2.5),
            textField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2.5)
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(text: String, color: NSColor) {
        textField.stringValue = text
        textField.textColor = color
        tint = color
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer.cornerRadius = bounds.height / 2.0
        layer.backgroundColor = tint.withAlphaComponent(isDark ? 0.22 : 0.13).cgColor
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2.0
    }
}

// MARK: - Native Rounded Progress Bar

final class AppleProgressBarView: NSView {
    var progress: Double = 0 { didSet { needsDisplay = true } }
    var barTint: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    var barHeight: CGFloat = 6 {
        didSet {
            heightConstraint?.constant = barHeight
            needsDisplay = true
        }
    }

    private var heightConstraint: NSLayoutConstraint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        let hc = heightAnchor.constraint(equalToConstant: barHeight)
        hc.isActive = true
        heightConstraint = hc
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let radius = bounds.height / 2.0

        let trackColor = isDark
            ? NSColor.white.withAlphaComponent(0.11)
            : NSColor.black.withAlphaComponent(0.07)
        trackColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let clamped = min(max(progress.isFinite ? progress : 0, 0), 1)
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
    }
}

// MARK: - Status Indicator Dot (Optional Live Halo)

final class AppleStatusDotView: NSView {
    var dotColor: NSColor = .systemGreen { didSet { needsDisplay = true } }
    var showHalo: Bool = false { didSet { needsDisplay = true } }

    init(size: CGFloat = 7) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if showHalo {
            dotColor.withAlphaComponent(0.26).setFill()
            NSBezierPath(ovalIn: bounds).fill()
            let inset = bounds.width * 0.22
            dotColor.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset)).fill()
        } else {
            dotColor.setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
    }
}

// MARK: - Compact Bento Pool Card with Ring Gauge (For 2-Column Side-by-Side Menu Bar Grid)

final class AppleBentoPoolCardView: NSView {
    private let card: AppleCardView
    private let ringView = AppleRingGaugeView(size: 38, lineWidth: 3.8)
    private let titleLabel = AppleUI.label("", size: 12.5, weight: .semibold)
    private let heroPercentLabel = AppleUI.label("—", size: 22, weight: .bold, rounded: true)
    private let statusBadge = AppleBadgeView()
    private let fiveRow = CompactPoolTrackRow(tag: "5h")
    private let weekRow = CompactPoolTrackRow(tag: "7d")

    var onSelectWindow: ((QuotaDisplayWindow) -> Void)?
    private let pool: AppIconResolver.PoolKind

    init(pool: AppIconResolver.PoolKind, poolName: String, cardStyle: AppleCardView.Style = .popoverTile) {
        self.pool = pool
        self.card = AppleCardView(style: cardStyle, cornerRadius: 15)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        titleLabel.stringValue = poolName
        ringView.centerImage = AppIconResolver.poolIcon(pool, size: 17)

        let titleCol = AppleUI.vStack(spacing: 1)
        titleCol.addArrangedSubview(titleLabel)
        titleCol.addArrangedSubview(heroPercentLabel)

        let topRow = AppleUI.hStack(spacing: 9)
        topRow.addArrangedSubview(ringView)
        topRow.addArrangedSubview(titleCol)
        topRow.addArrangedSubview(AppleUI.spacer())
        topRow.addArrangedSubview(statusBadge)

        fiveRow.onTap = { [weak self] in self?.onSelectWindow?(.fiveHour) }
        weekRow.onTap = { [weak self] in self?.onSelectWindow?(.weekly) }

        let tracks = AppleUI.vStack(spacing: 4)
        tracks.addArrangedSubview(fiveRow)
        tracks.addArrangedSubview(weekRow)

        let root = AppleUI.vStack(spacing: 9)
        root.addArrangedSubview(topRow)
        root.addArrangedSubview(tracks)

        card.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            root.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
            root.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            root.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            topRow.widthAnchor.constraint(equalTo: root.widthAnchor),
            tracks.widthAnchor.constraint(equalTo: root.widthAnchor),
            fiveRow.widthAnchor.constraint(equalTo: tracks.widthAnchor),
            weekRow.widthAnchor.constraint(equalTo: tracks.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(snapshot: DualPoolWindowSnapshot, displayWindow: QuotaDisplayWindow) {
        let headline = snapshot.percent(for: displayWindow)
        let level = QuotaHealthLevel(percent: headline)
        let ringColor = ApplePalette.barColor(for: headline, poolTint: pool.tint)

        ringView.progress = (headline ?? 0) / 100.0
        ringView.tint = ringColor
        heroPercentLabel.stringValue = AppFormatters.quotaPercent(headline)
        heroPercentLabel.textColor = ApplePalette.quotaTextColor(for: headline)
        statusBadge.configure(text: level.badgeText, color: ApplePalette.statusColor(for: level))

        let activeIsWeekly: Bool = {
            switch displayWindow {
            case .fiveHour: return snapshot.fiveHourPercent == nil && snapshot.weeklyPercent != nil
            case .weekly: return snapshot.weeklyPercent != nil
            case .bottleneck:
                guard let f = snapshot.fiveHourPercent, let w = snapshot.weeklyPercent else { return snapshot.weeklyPercent != nil }
                return w < f
            }
        }()

        fiveRow.update(percent: snapshot.fiveHourPercent, resetISO: snapshot.fiveHourResetTime, poolTint: pool.tint, isHighlighted: !activeIsWeekly)
        weekRow.isHidden = snapshot.weeklyPercent == nil && displayWindow != .weekly
        weekRow.update(percent: snapshot.weeklyPercent, resetISO: snapshot.weeklyResetTime, poolTint: pool.tint, isHighlighted: activeIsWeekly)
    }
}

private final class CompactPoolTrackRow: NSView {
    private let tagLabel: NSTextField
    private let bar = AppleProgressBarView()
    private let pctLabel = AppleUI.label("—", size: 10.5, weight: .semibold, monospacedDigits: true)
    private let cdLabel = AppleUI.label("", size: 9.5, color: .tertiaryLabelColor, monospacedDigits: true)
    var onTap: (() -> Void)?

    init(tag: String) {
        self.tagLabel = AppleUI.monospacedLabel(tag, size: 9.5, weight: .semibold, color: .secondaryLabelColor)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        pctLabel.alignment = .right
        cdLabel.alignment = .right

        let row = AppleUI.hStack(spacing: 5)
        row.addArrangedSubview(tagLabel)
        row.addArrangedSubview(bar)
        row.addArrangedSubview(pctLabel)
        row.addArrangedSubview(cdLabel)

        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
            tagLabel.widthAnchor.constraint(equalToConstant: 16),
            pctLabel.widthAnchor.constraint(equalToConstant: 32)
        ])
        toolTip = "点击切换状态栏主周期为 \(tag)"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(percent: Double?, resetISO: String?, poolTint: NSColor, isHighlighted: Bool) {
        tagLabel.textColor = isHighlighted ? .labelColor : .tertiaryLabelColor
        bar.barHeight = isHighlighted ? 5.0 : 3.5
        bar.progress = (percent ?? 0) / 100.0
        bar.barTint = ApplePalette.barColor(for: percent, poolTint: isHighlighted ? poolTint : poolTint.withAlphaComponent(0.45))
        pctLabel.stringValue = AppFormatters.quotaPercent(percent)
        pctLabel.textColor = percent == nil ? .tertiaryLabelColor : (isHighlighted ? ApplePalette.quotaTextColor(for: percent) : .secondaryLabelColor)

        let cd = AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent)
        cdLabel.isHidden = cd == nil
        cdLabel.stringValue = cd ?? ""
        cdLabel.textColor = cd == "满额" ? .systemGreen : .tertiaryLabelColor
    }

    override func mouseUp(with event: NSEvent) { onTap?() }
}

// MARK: - Full-Width Dual-Track Pool Quota Card (For Dashboard & Account Inspector)

final class ApplePoolCardView: NSView {
    private let card: AppleCardView
    private let ringView = AppleRingGaugeView(size: 40, lineWidth: 4.0)
    private let titleLabel = AppleUI.label("", size: 14, weight: .semibold)
    private let windowTag = AppleBadgeView()
    private let heroPercentLabel = AppleUI.label("—", size: 26, weight: .bold, rounded: true)
    private let statusBadge = AppleBadgeView()

    private let fiveHourRow = PoolTrackRowView(tag: "5h")
    private let weeklyRow = PoolTrackRowView(tag: "7d")

    var onSelectWindow: ((QuotaDisplayWindow) -> Void)?

    private let pool: AppIconResolver.PoolKind
    private let poolName: String

    init(pool: AppIconResolver.PoolKind, poolName: String, cardStyle: AppleCardView.Style = .standard) {
        self.pool = pool
        self.poolName = poolName
        self.card = AppleCardView(style: cardStyle, cornerRadius: cardStyle == .popoverTile ? 14 : 16)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        ringView.centerImage = AppIconResolver.poolIcon(pool, size: 18)
        titleLabel.stringValue = poolName

        let header = AppleUI.hStack(spacing: 9)
        header.addArrangedSubview(ringView)
        header.addArrangedSubview(titleLabel)
        header.addArrangedSubview(windowTag)
        header.addArrangedSubview(AppleUI.spacer())
        header.addArrangedSubview(heroPercentLabel)
        header.addArrangedSubview(statusBadge)

        let tracksStack = AppleUI.vStack(spacing: 5)
        tracksStack.addArrangedSubview(fiveHourRow)
        tracksStack.addArrangedSubview(weeklyRow)

        fiveHourRow.onTap = { [weak self] in self?.onSelectWindow?(.fiveHour) }
        weeklyRow.onTap = { [weak self] in self?.onSelectWindow?(.weekly) }

        let root = AppleUI.vStack(spacing: 10)
        root.addArrangedSubview(header)
        root.addArrangedSubview(tracksStack)

        card.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 15),
            root.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -15),
            root.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            root.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13),
            header.widthAnchor.constraint(equalTo: root.widthAnchor),
            tracksStack.widthAnchor.constraint(equalTo: root.widthAnchor),
            fiveHourRow.widthAnchor.constraint(equalTo: tracksStack.widthAnchor),
            weeklyRow.widthAnchor.constraint(equalTo: tracksStack.widthAnchor)
        ])
    }

    func update(snapshot: DualPoolWindowSnapshot, displayWindow: QuotaDisplayWindow) {
        let headline = snapshot.percent(for: displayWindow)
        let level = QuotaHealthLevel(percent: headline)
        let statusColor = ApplePalette.statusColor(for: level)

        ringView.progress = (headline ?? 0) / 100.0
        ringView.tint = ApplePalette.barColor(for: headline, poolTint: pool.tint)
        windowTag.configure(text: displayWindow.shortTag, color: .secondaryLabelColor)
        heroPercentLabel.stringValue = AppFormatters.quotaPercent(headline)
        heroPercentLabel.textColor = ApplePalette.quotaTextColor(for: headline)
        statusBadge.configure(text: level.badgeText, color: statusColor)

        let activeIsWeekly: Bool = {
            switch displayWindow {
            case .fiveHour: return snapshot.fiveHourPercent == nil && snapshot.weeklyPercent != nil
            case .weekly: return snapshot.weeklyPercent != nil
            case .bottleneck:
                guard let five = snapshot.fiveHourPercent, let week = snapshot.weeklyPercent else { return snapshot.weeklyPercent != nil }
                return week < five
            }
        }()

        fiveHourRow.update(percent: snapshot.fiveHourPercent, resetISO: snapshot.fiveHourResetTime, poolTint: pool.tint, isHighlighted: !activeIsWeekly)
        weeklyRow.isHidden = snapshot.weeklyPercent == nil && displayWindow != .weekly
        weeklyRow.update(percent: snapshot.weeklyPercent, resetISO: snapshot.weeklyResetTime, poolTint: pool.tint, isHighlighted: activeIsWeekly)
    }
}

private final class PoolTrackRowView: NSView {
    private let tagLabel: NSTextField
    private let progressBar = AppleProgressBarView()
    private let percentLabel = AppleUI.label("—", size: 11.5, weight: .semibold, monospacedDigits: true)
    private let countdownLabel = AppleUI.label("—", size: 10.5, weight: .regular, color: .tertiaryLabelColor, monospacedDigits: true)

    private var isHovered = false { didSet { needsDisplay = true } }
    private var isHighlightedTrack = false { didSet { needsDisplay = true } }
    private var trackingAreaRef: NSTrackingArea?

    var onTap: (() -> Void)?

    init(tag: String) {
        self.tagLabel = AppleUI.monospacedLabel(tag, size: 10.5, weight: .semibold, color: .secondaryLabelColor)
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        percentLabel.alignment = .right
        countdownLabel.alignment = .right

        let row = AppleUI.hStack(spacing: 8)
        row.addArrangedSubview(tagLabel)
        row.addArrangedSubview(progressBar)
        row.addArrangedSubview(percentLabel)
        row.addArrangedSubview(countdownLabel)

        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            tagLabel.widthAnchor.constraint(equalToConstant: 20),
            percentLabel.widthAnchor.constraint(equalToConstant: 40),
            countdownLabel.widthAnchor.constraint(equalToConstant: 50)
        ])

        toolTip = "点击切换状态栏主显示周期为 \(tag)"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isHovered {
            layer?.backgroundColor = (isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.045)).cgColor
        } else if isHighlightedTrack {
            layer?.backgroundColor = (isDark ? NSColor.white.withAlphaComponent(0.04) : NSColor.black.withAlphaComponent(0.025)).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func update(percent: Double?, resetISO: String?, poolTint: NSColor, isHighlighted: Bool) {
        isHighlightedTrack = isHighlighted
        tagLabel.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: isHighlighted ? .bold : .medium)
        tagLabel.textColor = isHighlighted ? .labelColor : .tertiaryLabelColor

        progressBar.barHeight = isHighlighted ? 6.5 : 4.5
        progressBar.progress = (percent ?? 0) / 100.0
        progressBar.barTint = ApplePalette.barColor(for: percent, poolTint: isHighlighted ? poolTint : poolTint.withAlphaComponent(0.50))

        percentLabel.stringValue = AppFormatters.quotaPercent(percent)
        percentLabel.textColor = percent == nil
            ? .tertiaryLabelColor
            : (isHighlighted ? ApplePalette.quotaTextColor(for: percent) : .secondaryLabelColor)

        let cd = AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent)
        countdownLabel.stringValue = cd ?? "—"
        countdownLabel.textColor = cd == "满额" ? .systemGreen : .tertiaryLabelColor
    }

    override func mouseUp(with event: NSEvent) { onTap?() }
}

// MARK: - CoreGraphics 24-Hour Bar Chart

final class AppleHourlyBarChartView: NSView {
    var buckets: [HourlyTelemetryBucket] = [] { didSet { needsDisplay = true } }
    var onHoverBucket: ((HourlyTelemetryBucket?) -> Void)?

    private var hoveredHour: Int? {
        didSet {
            if oldValue != hoveredHour {
                needsDisplay = true
                let bucket = hoveredHour.flatMap { h in buckets.first(where: { $0.hour == h }) }
                onHoverBucket?(bucket)
            }
        }
    }

    private var trackingAreaRef: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard !buckets.isEmpty, bounds.width > 0 else { return }
        let idx = Int((pt.x / bounds.width) * CGFloat(buckets.count))
        hoveredHour = (idx >= 0 && idx < buckets.count) ? buckets[idx].hour : nil
    }

    override func mouseExited(with event: NSEvent) { hoveredHour = nil }

    override func draw(_ dirtyRect: NSRect) {
        let axisHeight: CGFloat = 17
        let topPad: CGFloat = 8
        let chartRect = NSRect(x: 0, y: axisHeight, width: bounds.width, height: max(10, bounds.height - axisHeight - topPad))

        let gridColor = NSColor.separatorColor.withAlphaComponent(0.28)
        gridColor.setStroke()
        for frac in [0.0, 0.5, 1.0] {
            let y = chartRect.minY + chartRect.height * CGFloat(frac)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: y))
            path.line(to: NSPoint(x: bounds.width, y: y))
            path.lineWidth = 0.5
            path.stroke()
        }

        let count = max(1, buckets.count)
        let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
        let slotW = chartRect.width / CGFloat(count)
        let gap: CGFloat = max(2.5, slotW * 0.25)
        let barW = max(2.5, slotW - gap)

        for (index, bucket) in buckets.enumerated() {
            let ratio = Double(bucket.totalTokens) / Double(maxVal)
            let barH: CGFloat = bucket.totalTokens > 0 ? max(4, chartRect.height * CGFloat(ratio)) : 2
            let x = CGFloat(index) * slotW + gap / 2.0
            let rect = NSRect(x: x, y: chartRect.minY, width: barW, height: barH)
            let path = NSBezierPath(roundedRect: rect, xRadius: min(3, barW / 2), yRadius: min(3, barW / 2))

            if bucket.totalTokens == 0 {
                NSColor.quaternaryLabelColor.setFill()
                path.fill()
            } else if hoveredHour == bucket.hour {
                if let grad = NSGradient(starting: NSColor.controlAccentColor.withAlphaComponent(0.75), ending: NSColor.controlAccentColor) {
                    grad.draw(in: path, angle: 90)
                }
            } else {
                let alpha: CGFloat = hoveredHour != nil ? 0.30 : 0.85
                if let grad = NSGradient(starting: NSColor.systemBlue.withAlphaComponent(alpha * 0.65), ending: NSColor.systemBlue.withAlphaComponent(alpha)) {
                    grad.draw(in: path, angle: 90)
                }
            }
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        for (text, frac) in [("00:00", 0.0), ("06:00", 0.25), ("12:00", 0.50), ("18:00", 0.75), ("23:00", 1.0)] {
            let size = (text as NSString).size(withAttributes: attrs)
            let rawX = bounds.width * frac - size.width * frac
            let x = min(max(0, rawX), bounds.width - size.width)
            (text as NSString).draw(at: NSPoint(x: x, y: 1), withAttributes: attrs)
        }
    }
}

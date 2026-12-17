import AntigravityCore
import AppKit

/// Pure AppKit macOS Status Bar renderer (shared by `NSStatusItem`, Context Menu & Settings preview).
/// Supports 13 distinct styles including dual-window 5h/7d matrix, multi-account strip,
/// fleet overview, color pills, vertical equalizer columns, and segmented blocks.
@MainActor
enum MenuBarStatusIconRenderer {
    struct AccountQuotaSlot {
        let shortLabel: String
        let geminiPercent: Double?
        let claudePercent: Double?
        let isActive: Bool
    }

    struct RenderContext {
        let geminiPercent: Double?
        let claudePercent: Double?
        let geminiFiveHour: Double?
        let geminiWeekly: Double?
        let claudeFiveHour: Double?
        let claudeWeekly: Double?
        let healthyCount: Int
        let totalCount: Int
        let fleetAvgGemini: Double?
        let fleetAvgClaude: Double?
        let topAccounts: [AccountQuotaSlot]
        let hasAccounts: Bool
        let isDarkAppearance: Bool

        static func preview(
            geminiPercent: Double? = 78,
            claudePercent: Double? = 46,
            geminiWeekly: Double? = 92,
            claudeWeekly: Double? = 74,
            healthyCount: Int = 3,
            totalCount: Int = 4,
            isDarkAppearance: Bool = true
        ) -> RenderContext {
            RenderContext(
                geminiPercent: geminiPercent,
                claudePercent: claudePercent,
                geminiFiveHour: geminiPercent,
                geminiWeekly: geminiWeekly,
                claudeFiveHour: claudePercent,
                claudeWeekly: claudeWeekly,
                healthyCount: healthyCount,
                totalCount: totalCount,
                fleetAvgGemini: 86,
                fleetAvgClaude: 72,
                topAccounts: [
                    AccountQuotaSlot(shortLabel: "A", geminiPercent: geminiPercent, claudePercent: claudePercent, isActive: true),
                    AccountQuotaSlot(shortLabel: "B", geminiPercent: 98, claudePercent: 92, isActive: false),
                    AccountQuotaSlot(shortLabel: "C", geminiPercent: 64, claudePercent: 80, isActive: false)
                ],
                hasAccounts: true,
                isDarkAppearance: isDarkAppearance
            )
        }
    }

    struct Presentation {
        let image: NSImage?
        let title: String
    }

    static func render(style: MenuBarIconStyle, context: RenderContext) -> Presentation {
        guard context.hasAccounts else {
            return Presentation(image: loadBaseTemplateIcon(size: 16), title: "")
        }

        let gPct = normalizePercent(context.geminiPercent)
        let cPct = normalizePercent(context.claudePercent)
        let isDark = context.isDarkAppearance

        switch style {
        case .dualBars:
            return Presentation(
                image: drawCodexBarDualGaugeIcon(geminiPercent: gPct, claudePercent: cPct),
                title: " G \(compactPercentText(gPct)) · C \(compactPercentText(cPct))"
            )

        case .colorSpectrum:
            return Presentation(
                image: drawStackedDualMeters(geminiPercent: gPct, claudePercent: cPct, colored: true, isDarkAppearance: isDark),
                title: ""
            )

        case .colorPills:
            return Presentation(
                image: drawColorPillsImage(geminiPercent: gPct, claudePercent: cPct, isDarkAppearance: isDark),
                title: ""
            )

        case .dualWindowMatrix:
            return Presentation(
                image: drawDualWindowMatrixTemplate(
                    g5: normalizePercent(context.geminiFiveHour ?? gPct),
                    g7: normalizePercent(context.geminiWeekly),
                    c5: normalizePercent(context.claudeFiveHour ?? cPct),
                    c7: normalizePercent(context.claudeWeekly)
                ),
                title: ""
            )

        case .multiAccountStrip:
            return Presentation(
                image: drawMultiAccountStripImage(
                    slots: context.topAccounts,
                    isDarkAppearance: isDark
                ),
                title: ""
            )

        case .fleetOverview:
            return Presentation(
                image: drawFleetOverviewTemplate(
                    activeG: gPct,
                    activeC: cPct,
                    fleetAvgG: normalizePercent(context.fleetAvgGemini),
                    fleetAvgC: normalizePercent(context.fleetAvgClaude),
                    healthyCount: context.healthyCount,
                    totalCount: context.totalCount
                ),
                title: ""
            )

        case .dualPercent:
            return Presentation(
                image: loadBaseTemplateIcon(size: 15),
                title: " G \(compactPercentText(gPct))  C \(compactPercentText(cPct))"
            )

        case .dualRings:
            return Presentation(
                image: drawDualRingsWithNumbersTemplate(geminiPercent: gPct, claudePercent: cPct),
                title: ""
            )

        case .batteryCapsule:
            return Presentation(
                image: drawStackedBatteryCapsulesTemplate(geminiPercent: gPct, claudePercent: cPct),
                title: ""
            )

        case .verticalColumns:
            return Presentation(
                image: drawVerticalColumnsImage(geminiPercent: gPct, claudePercent: cPct, isDarkAppearance: isDark),
                title: ""
            )

        case .segmentedBlocks:
            return Presentation(
                image: drawSegmentedBlocksTemplate(geminiPercent: gPct, claudePercent: cPct),
                title: ""
            )

        case .ringOnly:
            return Presentation(
                image: drawCompactLabeledBarsTemplate(geminiPercent: gPct, claudePercent: cPct),
                title: ""
            )

        case .minimalIcon:
            return Presentation(
                image: loadBaseTemplateIcon(size: 16),
                title: ""
            )
        }
    }

    static func symbolTemplateImage(_ symbolName: String, pointSize: CGFloat) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Antigravity Manager")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    static func loadBaseTemplateIcon(size: CGFloat) -> NSImage? {
        if let img = NSImage(named: "MenuBarIconTemplate") {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: size, height: size)
            copy.isTemplate = true
            return copy
        }
        return symbolTemplateImage("a.circle.fill", pointSize: size - 2)
    }

    // MARK: - Formatting Helpers

    private static func normalizePercent(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, 0), 100)
    }

    private static func compactPercentText(_ value: Double?) -> String {
        guard let value else { return "—" }
        if value <= 0.001 { return "0%" }
        if value < 1.0 { return "<1%" }
        return "\(Int(value.rounded()))%"
    }

    private static func compactNumberOnly(_ value: Double?) -> String {
        guard let value else { return "—" }
        if value <= 0.001 { return "0" }
        if value < 1.0 { return "<1" }
        return "\(Int(value.rounded()))"
    }

    private static func geminiColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0.34, green: 0.68, blue: 1.0, alpha: 1.0)
            : NSColor(calibratedRed: 0.14, green: 0.46, blue: 0.92, alpha: 1.0)
    }

    private static func claudeColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0.98, green: 0.56, blue: 0.38, alpha: 1.0)
            : NSColor(calibratedRed: 0.88, green: 0.40, blue: 0.22, alpha: 1.0)
    }

    // MARK: - 0. CodexBar-Style Crisp Vector Dual-Bar Gauge Icon (Paired with Native macOS Title)

    private static func drawCodexBarDualGaugeIcon(
        geminiPercent: Double?,
        claudePercent: Double?
    ) -> NSImage {
        let totalW: CGFloat = 20
        let totalH: CGFloat = 18
        let barW: CGFloat = 18
        let topH: CGFloat = 4.6
        let botH: CGFloat = 3.8
        let gap: CGFloat = 2.8

        let image = NSImage(size: NSSize(width: totalW, height: totalH), flipped: true) { _ in
            let startX: CGFloat = 1.0
            let totalBarsH = topH + gap + botH
            let topY = (totalH - totalBarsH) / 2.0
            let botY = topY + topH + gap

            drawCapsuleBar(
                x: startX,
                y: topY,
                width: barW,
                height: topH,
                ratio: (geminiPercent ?? 0) / 100.0,
                track: NSColor.black.withAlphaComponent(0.24),
                fill: NSColor.black
            )
            drawCapsuleBar(
                x: startX,
                y: botY,
                width: barW,
                height: botH,
                ratio: (claudePercent ?? 0) / 100.0,
                track: NSColor.black.withAlphaComponent(0.24),
                fill: NSColor.black
            )
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 1 & 2. Stacked Dual-Row Meters (`colorSpectrum`)

    private static func drawStackedDualMeters(
        geminiPercent: Double?,
        claudePercent: Double?,
        colored: Bool,
        isDarkAppearance: Bool
    ) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 1.5
        let labelW: CGFloat = 9.0
        let gapAfterLabel: CGFloat = 3.0
        let barW: CGFloat = 24.0
        let barH: CGFloat = 3.6
        let gapAfterBar: CGFloat = 3.5
        let pctW: CGFloat = 26.5
        let totalWidth = padX + labelW + gapAfterLabel + barW + gapAfterBar + pctW + padX

        let inkPrimary = colored
            ? (isDarkAppearance ? NSColor.white.withAlphaComponent(0.95) : NSColor.black.withAlphaComponent(0.88))
            : NSColor.black
        let inkMuted = colored
            ? (isDarkAppearance ? NSColor.white.withAlphaComponent(0.55) : NSColor.black.withAlphaComponent(0.45))
            : NSColor.black.withAlphaComponent(0.55)
        let trackFill = colored
            ? (isDarkAppearance ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.14))
            : NSColor.black.withAlphaComponent(0.24)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let rows: [(tag: String, percent: Double?, centerY: CGFloat, baseColor: NSColor)] = [
                ("G", geminiPercent, 5.2, geminiColor(isDark: isDarkAppearance)),
                ("C", claudePercent, 14.8, claudeColor(isDark: isDarkAppearance))
            ]

            let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
            let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
            let rightAlign = NSMutableParagraphStyle()
            rightAlign.alignment = .right

            for row in rows {
                let ratio = (row.percent ?? 0) / 100.0
                let barFill: NSColor = {
                    if !colored { return NSColor.black }
                    guard let p = row.percent else { return inkMuted }
                    return semanticNSColor(percent: p, base: row.baseColor, isDark: isDarkAppearance)
                }()
                let tagColor: NSColor = colored ? barFill : NSColor.black.withAlphaComponent(0.82)
                let pctColor: NSColor = {
                    guard let p = row.percent else { return inkMuted }
                    if colored && p < 15 { return semanticNSColor(percent: p, base: row.baseColor, isDark: isDarkAppearance) }
                    return inkPrimary
                }()

                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: tagColor]
                let tagSize = (row.tag as NSString).size(withAttributes: tagAttr)
                (row.tag as NSString).draw(
                    at: NSPoint(x: padX + (labelW - tagSize.width) / 2.0, y: row.centerY - tagSize.height / 2.0 - 0.3),
                    withAttributes: tagAttr
                )

                let barX = padX + labelW + gapAfterLabel
                drawCapsuleBar(x: barX, y: row.centerY - barH / 2.0, width: barW, height: barH, ratio: row.percent == nil ? 0 : ratio, track: trackFill, fill: barFill)

                let pctText = compactPercentText(row.percent)
                let pctAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: pctColor, .paragraphStyle: rightAlign]
                let pctSize = (pctText as NSString).size(withAttributes: pctAttr)
                (pctText as NSString).draw(
                    in: NSRect(x: barX + barW + gapAfterBar, y: row.centerY - pctSize.height / 2.0 - 0.3, width: pctW, height: pctSize.height),
                    withAttributes: pctAttr
                )
            }
            return true
        }
        image.isTemplate = !colored
        return image
    }

    // MARK: - 3. Color Pills (`colorPills`): `[G 82%] [C 45%]`

    private static func drawColorPillsImage(
        geminiPercent: Double?,
        claudePercent: Double?,
        isDarkAppearance: Bool
    ) -> NSImage {
        let totalHeight: CGFloat = 20
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        let gStr = "G \(compactPercentText(geminiPercent))"
        let cStr = "C \(compactPercentText(claudePercent))"
        let gW = (gStr as NSString).size(withAttributes: [.font: font]).width + 11
        let cW = (cStr as NSString).size(withAttributes: [.font: font]).width + 11
        let gap: CGFloat = 4.0
        let padX: CGFloat = 1.5
        let totalWidth = padX + gW + gap + cW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let pillH: CGFloat = 16.0
            let pillY: CGFloat = (totalHeight - pillH) / 2.0

            let drawPill: (String, Double?, NSColor, CGFloat, CGFloat) -> Void = { text, pct, base, x, w in
                let tint = pct.map { semanticNSColor(percent: $0, base: base, isDark: isDarkAppearance) }
                    ?? (isDarkAppearance ? NSColor.white.withAlphaComponent(0.5) : NSColor.black.withAlphaComponent(0.45))
                let bg = tint.withAlphaComponent(isDarkAppearance ? 0.24 : 0.14)
                let border = tint.withAlphaComponent(isDarkAppearance ? 0.55 : 0.38)
                let rect = NSRect(x: x, y: pillY, width: w, height: pillH)
                let path = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)
                bg.setFill()
                path.fill()
                border.setStroke()
                path.lineWidth = 0.75
                path.stroke()

                let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: tint]
                let sz = (text as NSString).size(withAttributes: attr)
                (text as NSString).draw(at: NSPoint(x: x + (w - sz.width) / 2.0, y: pillY + (pillH - sz.height) / 2.0 - 0.3), withAttributes: attr)
            }

            drawPill(gStr, geminiPercent, geminiColor(isDark: isDarkAppearance), padX, gW)
            drawPill(cStr, claudePercent, claudeColor(isDark: isDarkAppearance), padX + gW + gap, cW)
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - 4. Dual Window 5h + 7d Matrix (`dualWindowMatrix`)
    // Row 1: `G 82·95`  (5h · 7d)
    // Row 2: `C 45·70`  (5h · 7d)

    private static func drawDualWindowMatrixTemplate(
        g5: Double?,
        g7: Double?,
        c5: Double?,
        c7: Double?
    ) -> NSImage {
        let totalHeight: CGFloat = 20
        let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
        let numFont = NSFont.monospacedDigitSystemFont(ofSize: 8.8, weight: .semibold)
        let subFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .regular)

        let padX: CGFloat = 1.5
        let labelW: CGFloat = 9.0
        let col1W: CGFloat = 22.0
        let sepW: CGFloat = 5.0
        let col2W: CGFloat = 22.0
        let totalWidth = padX + labelW + 2.5 + col1W + sepW + col2W + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let right = NSMutableParagraphStyle()
            right.alignment = .right
            let center = NSMutableParagraphStyle()
            center.alignment = .center

            let rows: [(String, Double?, Double?, CGFloat)] = [
                ("G", g5, g7, 5.2),
                ("C", c5, c7, 14.8)
            ]

            for (tag, v5, v7, cy) in rows {
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.85)]
                let tagSize = (tag as NSString).size(withAttributes: tagAttr)
                (tag as NSString).draw(at: NSPoint(x: padX, y: cy - tagSize.height / 2.0 - 0.3), withAttributes: tagAttr)

                let x1 = padX + labelW + 2.5
                let t5 = compactPercentText(v5)
                let a5: [NSAttributedString.Key: Any] = [
                    .font: numFont,
                    .foregroundColor: v5 == nil ? NSColor.black.withAlphaComponent(0.42) : NSColor.black,
                    .paragraphStyle: right
                ]
                let s5 = (t5 as NSString).size(withAttributes: a5)
                (t5 as NSString).draw(in: NSRect(x: x1, y: cy - s5.height / 2.0 - 0.3, width: col1W, height: s5.height), withAttributes: a5)

                let xSep = x1 + col1W
                let dotAttr: [NSAttributedString.Key: Any] = [
                    .font: subFont,
                    .foregroundColor: NSColor.black.withAlphaComponent(0.45),
                    .paragraphStyle: center
                ]
                ("·" as NSString).draw(in: NSRect(x: xSep, y: cy - s5.height / 2.0 - 0.3, width: sepW, height: s5.height), withAttributes: dotAttr)

                let x2 = xSep + sepW
                let t7 = compactPercentText(v7)
                let a7: [NSAttributedString.Key: Any] = [
                    .font: subFont,
                    .foregroundColor: v7 == nil ? NSColor.black.withAlphaComponent(0.35) : NSColor.black.withAlphaComponent(0.68),
                    .paragraphStyle: right
                ]
                (t7 as NSString).draw(in: NSRect(x: x2, y: cy - s5.height / 2.0 - 0.3, width: col2W, height: s5.height), withAttributes: a7)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 5. Multi-Account Strip (`multiAccountStrip`): Up to 3 Accounts Side-by-Side!

    private static func drawMultiAccountStripImage(
        slots: [AccountQuotaSlot],
        isDarkAppearance: Bool
    ) -> NSImage {
        let visible = Array(slots.prefix(3))
        guard !visible.isEmpty else {
            return loadBaseTemplateIcon(size: 16) ?? NSImage()
        }

        let totalHeight: CGFloat = 20
        let padX: CGFloat = 2.0
        let slotW: CGFloat = 36.0
        let slotGap: CGFloat = 5.0
        let totalWidth = padX * 2 + CGFloat(visible.count) * slotW + CGFloat(max(0, visible.count - 1)) * slotGap

        let inkPrimary = isDarkAppearance ? NSColor.white.withAlphaComponent(0.95) : NSColor.black.withAlphaComponent(0.88)
        let inkMuted = isDarkAppearance ? NSColor.white.withAlphaComponent(0.45) : NSColor.black.withAlphaComponent(0.42)
        let trackFill = isDarkAppearance ? NSColor.white.withAlphaComponent(0.20) : NSColor.black.withAlphaComponent(0.13)
        let dividerColor = isDarkAppearance ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.18)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let numFont = NSFont.monospacedDigitSystemFont(ofSize: 8.2, weight: .semibold)
            let right = NSMutableParagraphStyle()
            right.alignment = .right

            for (idx, slot) in visible.enumerated() {
                let x = padX + CGFloat(idx) * (slotW + slotGap)

                // Active account left indicator accent bar
                if slot.isActive {
                    let indColor = isDarkAppearance ? NSColor.systemGreen : NSColor(calibratedRed: 0.12, green: 0.68, blue: 0.32, alpha: 1.0)
                    indColor.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 3.0, width: 2.0, height: 14.0), xRadius: 1.0, yRadius: 1.0).fill()
                }

                let innerX = x + (slot.isActive ? 4.0 : 1.0)
                let barW: CGFloat = 14.0
                let numW: CGFloat = slotW - (slot.isActive ? 4.0 : 1.0) - barW - 2.0

                let rows: [(Double?, CGFloat, NSColor)] = [
                    (slot.geminiPercent, 5.2, geminiColor(isDark: isDarkAppearance)),
                    (slot.claudePercent, 14.8, claudeColor(isDark: isDarkAppearance))
                ]

                for (pct, cy, base) in rows {
                    let fill = pct.map { semanticNSColor(percent: $0, base: base, isDark: isDarkAppearance) } ?? inkMuted
                    drawCapsuleBar(x: innerX, y: cy - 1.7, width: barW, height: 3.4, ratio: (pct ?? 0) / 100.0, track: trackFill, fill: fill)

                    let txt = compactNumberOnly(pct)
                    let attr: [NSAttributedString.Key: Any] = [
                        .font: numFont,
                        .foregroundColor: pct == nil ? inkMuted : ((pct ?? 100) < 15 ? fill : inkPrimary),
                        .paragraphStyle: right
                    ]
                    let sz = (txt as NSString).size(withAttributes: attr)
                    (txt as NSString).draw(
                        in: NSRect(x: innerX + barW + 1.5, y: cy - sz.height / 2.0 - 0.3, width: numW, height: sz.height),
                        withAttributes: attr
                    )
                }

                if idx < visible.count - 1 {
                    let divX = x + slotW + slotGap / 2.0
                    dividerColor.setFill()
                    NSBezierPath(roundedRect: NSRect(x: divX, y: 4.0, width: 0.8, height: 12.0), xRadius: 0.4, yRadius: 0.4).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - 6. Fleet Pool Overview (`fleetOverview`): Active + Fleet Avg & Healthy Count

    private static func drawFleetOverviewTemplate(
        activeG: Double?,
        activeC: Double?,
        fleetAvgG: Double?,
        fleetAvgC: Double?,
        healthyCount: Int,
        totalCount: Int
    ) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 1.5
        let labelW: CGFloat = 9.0
        let barW: CGFloat = 18.0
        let pctW: CGFloat = 25.0
        let badgeW: CGFloat = 28.0
        let totalWidth = padX + labelW + 2.5 + barW + 3.0 + pctW + 4.0 + badgeW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
            let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 8.8, weight: .semibold)
            let subFont = NSFont.monospacedDigitSystemFont(ofSize: 8.2, weight: .medium)
            let right = NSMutableParagraphStyle()
            right.alignment = .right

            let rows: [(String, Double?, String, CGFloat)] = [
                ("G", activeG, "\(healthyCount)/\(totalCount)", 5.2),
                ("C", activeC, "池\(compactNumberOnly(min(fleetAvgG ?? 0, fleetAvgC ?? 0)))%", 14.8)
            ]

            for (tag, pct, meta, cy) in rows {
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.85)]
                let tagSz = (tag as NSString).size(withAttributes: tagAttr)
                (tag as NSString).draw(at: NSPoint(x: padX, y: cy - tagSz.height / 2.0 - 0.3), withAttributes: tagAttr)

                let bx = padX + labelW + 2.5
                drawCapsuleBar(x: bx, y: cy - 1.7, width: barW, height: 3.4, ratio: (pct ?? 0) / 100.0, track: NSColor.black.withAlphaComponent(0.24), fill: NSColor.black)

                let pText = compactPercentText(pct)
                let pAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: pct == nil ? NSColor.black.withAlphaComponent(0.45) : NSColor.black, .paragraphStyle: right]
                let pSz = (pText as NSString).size(withAttributes: pAttr)
                (pText as NSString).draw(in: NSRect(x: bx + barW + 3.0, y: cy - pSz.height / 2.0 - 0.3, width: pctW, height: pSz.height), withAttributes: pAttr)

                let mAttr: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: NSColor.black.withAlphaComponent(0.65), .paragraphStyle: right]
                let mSz = (meta as NSString).size(withAttributes: mAttr)
                (meta as NSString).draw(in: NSRect(x: bx + barW + 3.0 + pctW + 4.0, y: cy - mSz.height / 2.0 - 0.3, width: badgeW, height: mSz.height), withAttributes: mAttr)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 7. Single-Line Dual Percent (`dualPercent`)

    private static func drawInlineDualPercentTemplate(geminiPercent: Double?, claudePercent: Double?) -> NSImage {
        let totalHeight: CGFloat = 20
        let labelFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
        let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        let gText = compactPercentText(geminiPercent)
        let cText = compactPercentText(claudePercent)

        let gLabelW = ("G" as NSString).size(withAttributes: [.font: labelFont]).width
        let cLabelW = ("C" as NSString).size(withAttributes: [.font: labelFont]).width
        let gPctW = (gText as NSString).size(withAttributes: [.font: pctFont]).width
        let cPctW = (cText as NSString).size(withAttributes: [.font: pctFont]).width

        let padX: CGFloat = 2.0
        let innerGap: CGFloat = 2.5
        let gBlockW = gLabelW + innerGap + gPctW
        let cBlockW = cLabelW + innerGap + cPctW
        let dividerGap: CGFloat = 6.0
        let totalWidth = padX + gBlockW + dividerGap + 1.0 + dividerGap + cBlockW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let textY: CGFloat = 1.5
            let barY: CGFloat = 16.0
            let barH: CGFloat = 2.4

            let drawBlock: (String, String, Double?, CGFloat, CGFloat) -> Void = { tag, text, pct, x, width in
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.75)]
                let pctAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: pct == nil ? NSColor.black.withAlphaComponent(0.45) : NSColor.black]
                let tagSize = (tag as NSString).size(withAttributes: tagAttr)
                let pctSize = (text as NSString).size(withAttributes: pctAttr)
                (tag as NSString).draw(at: NSPoint(x: x, y: textY + (pctSize.height - tagSize.height) / 2.0), withAttributes: tagAttr)
                (text as NSString).draw(at: NSPoint(x: x + tagSize.width + innerGap, y: textY), withAttributes: pctAttr)

                drawCapsuleBar(x: x, y: barY, width: width, height: barH, ratio: (pct ?? 0) / 100.0, track: NSColor.black.withAlphaComponent(0.22), fill: NSColor.black)
            }

            drawBlock("G", gText, geminiPercent, padX, gBlockW)
            let divX = padX + gBlockW + dividerGap
            NSColor.black.withAlphaComponent(0.26).setFill()
            NSBezierPath(roundedRect: NSRect(x: divX, y: 4.5, width: 1.0, height: 11.0), xRadius: 0.5, yRadius: 0.5).fill()
            drawBlock("C", cText, claudePercent, divX + 1.0 + dividerGap, cBlockW)
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 8. Dual Labeled Rings (`dualRings`)

    private static func drawDualRingsWithNumbersTemplate(geminiPercent: Double?, claudePercent: Double?) -> NSImage {
        let totalHeight: CGFloat = 20
        let diameter: CGFloat = 14.5
        let lineWidth: CGFloat = 2.0
        let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)
        let innerFont = NSFont.systemFont(ofSize: 7.5, weight: .heavy)

        let gText = compactPercentText(geminiPercent)
        let cText = compactPercentText(claudePercent)
        let gTextW = (gText as NSString).size(withAttributes: [.font: pctFont]).width
        let cTextW = (cText as NSString).size(withAttributes: [.font: pctFont]).width

        let padX: CGFloat = 1.5
        let ringTextGap: CGFloat = 3.0
        let pairGap: CGFloat = 7.0
        let totalWidth = padX + diameter + ringTextGap + gTextW + pairGap + diameter + ringTextGap + cTextW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            let cy = totalHeight / 2.0
            let radius = (diameter - lineWidth) / 2.0

            let drawPair: (String, String, Double?, CGFloat) -> Void = { tag, text, pct, startX in
                let center = NSPoint(x: startX + diameter / 2.0, y: cy)
                drawRingArc(center: center, radius: radius, lineWidth: lineWidth, ratio: (pct ?? 0) / 100.0)

                let tagAttr: [NSAttributedString.Key: Any] = [.font: innerFont, .foregroundColor: NSColor.black.withAlphaComponent(0.85)]
                let tagSize = (tag as NSString).size(withAttributes: tagAttr)
                (tag as NSString).draw(at: NSPoint(x: center.x - tagSize.width / 2.0, y: center.y - tagSize.height / 2.0 + 0.2), withAttributes: tagAttr)

                let pctAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: pct == nil ? NSColor.black.withAlphaComponent(0.45) : NSColor.black]
                let pctSize = (text as NSString).size(withAttributes: pctAttr)
                (text as NSString).draw(at: NSPoint(x: startX + diameter + ringTextGap, y: cy - pctSize.height / 2.0 + 0.3), withAttributes: pctAttr)
            }

            drawPair("G", gText, geminiPercent, padX)
            drawPair("C", cText, claudePercent, padX + diameter + ringTextGap + gTextW + pairGap)
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 9. Stacked Dual Battery Capsules (`batteryCapsule`)

    private static func drawStackedBatteryCapsulesTemplate(geminiPercent: Double?, claudePercent: Double?) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 1.5
        let labelW: CGFloat = 9.0
        let gapAfterLabel: CGFloat = 2.5
        let bodyW: CGFloat = 22.0
        let bodyH: CGFloat = 7.2
        let capW: CGFloat = 1.6
        let capGap: CGFloat = 0.8
        let gapAfterCap: CGFloat = 3.5
        let pctW: CGFloat = 26.5
        let totalWidth = padX + labelW + gapAfterLabel + bodyW + capGap + capW + gapAfterCap + pctW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
            let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
            let rightAlign = NSMutableParagraphStyle()
            rightAlign.alignment = .right

            for row in [("G", geminiPercent, CGFloat(5.2)), ("C", claudePercent, CGFloat(14.8))] {
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.82)]
                let tagSize = (row.0 as NSString).size(withAttributes: tagAttr)
                (row.0 as NSString).draw(at: NSPoint(x: padX + (labelW - tagSize.width) / 2.0, y: row.2 - tagSize.height / 2.0 - 0.3), withAttributes: tagAttr)

                let bx = padX + labelW + gapAfterLabel
                let by = row.2 - bodyH / 2.0
                let shellRect = NSRect(x: bx + 0.5, y: by + 0.5, width: bodyW - 1.0, height: bodyH - 1.0)
                let shellPath = NSBezierPath(roundedRect: shellRect, xRadius: 2.0, yRadius: 2.0)
                shellPath.lineWidth = 1.0
                NSColor.black.withAlphaComponent(0.62).setStroke()
                shellPath.stroke()

                let capH: CGFloat = 3.2
                NSColor.black.withAlphaComponent(0.55).setFill()
                NSBezierPath(roundedRect: NSRect(x: bx + bodyW + capGap, y: row.2 - capH / 2.0, width: capW, height: capH), xRadius: 0.7, yRadius: 0.7).fill()

                let ratio = (row.1 ?? 0) / 100.0
                if row.1 != nil && ratio > 0.01 {
                    let inset: CGFloat = 2.0
                    let innerMaxW = bodyW - inset * 2.0
                    let fillW = min(innerMaxW, max(2.0, innerMaxW * CGFloat(ratio)))
                    NSColor.black.setFill()
                    NSBezierPath(roundedRect: NSRect(x: bx + inset, y: by + inset, width: fillW, height: bodyH - inset * 2.0), xRadius: 1.0, yRadius: 1.0).fill()
                }

                let pctText = compactPercentText(row.1)
                let pctAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: row.1 == nil ? NSColor.black.withAlphaComponent(0.45) : NSColor.black, .paragraphStyle: rightAlign]
                let pctSize = (pctText as NSString).size(withAttributes: pctAttr)
                (pctText as NSString).draw(in: NSRect(x: bx + bodyW + capGap + capW + gapAfterCap, y: row.2 - pctSize.height / 2.0 - 0.3, width: pctW, height: pctSize.height), withAttributes: pctAttr)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 10. Vertical Equalizer Columns (`verticalColumns`)

    private static func drawVerticalColumnsImage(
        geminiPercent: Double?,
        claudePercent: Double?,
        isDarkAppearance: Bool
    ) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 2.0
        let colW: CGFloat = 5.5
        let colGap: CGFloat = 3.0
        let pctW: CGFloat = 26.0
        let totalWidth = padX + colW + colGap + colW + 4.0 + pctW + padX

        let inkPrimary = isDarkAppearance ? NSColor.white.withAlphaComponent(0.95) : NSColor.black.withAlphaComponent(0.88)
        let inkMuted = isDarkAppearance ? NSColor.white.withAlphaComponent(0.48) : NSColor.black.withAlphaComponent(0.45)
        let trackFill = isDarkAppearance ? NSColor.white.withAlphaComponent(0.20) : NSColor.black.withAlphaComponent(0.14)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            let colH: CGFloat = 15.0
            let colY: CGFloat = (totalHeight - colH) / 2.0

            let drawCol: (CGFloat, Double?, NSColor) -> Void = { x, pct, base in
                let trackRect = NSRect(x: x, y: colY, width: colW, height: colH)
                trackFill.setFill()
                NSBezierPath(roundedRect: trackRect, xRadius: 2.0, yRadius: 2.0).fill()

                let ratio = (pct ?? 0) / 100.0
                if pct != nil && ratio > 0.01 {
                    let fillH = min(colH, max(3.0, colH * CGFloat(ratio)))
                    let fillColor = semanticNSColor(percent: pct ?? 0, base: base, isDark: isDarkAppearance)
                    fillColor.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: colY, width: colW, height: fillH), xRadius: 2.0, yRadius: 2.0).fill()
                }
            }

            drawCol(padX, geminiPercent, geminiColor(isDark: isDarkAppearance))
            drawCol(padX + colW + colGap, claudePercent, claudeColor(isDark: isDarkAppearance))

            let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 8.8, weight: .semibold)
            let right = NSMutableParagraphStyle()
            right.alignment = .right
            let tx = padX + colW * 2 + colGap + 4.0

            let gTxt = compactPercentText(geminiPercent)
            let cTxt = compactPercentText(claudePercent)
            let gAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: geminiPercent == nil ? inkMuted : inkPrimary, .paragraphStyle: right]
            let cAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: claudePercent == nil ? inkMuted : inkPrimary, .paragraphStyle: right]
            let sz = (gTxt as NSString).size(withAttributes: gAttr)
            (gTxt as NSString).draw(in: NSRect(x: tx, y: 10.2, width: pctW, height: sz.height), withAttributes: gAttr)
            (cTxt as NSString).draw(in: NSRect(x: tx, y: 1.0, width: pctW, height: sz.height), withAttributes: cAttr)
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - 11. Segmented 5-Block Meter (`segmentedBlocks`)

    private static func drawSegmentedBlocksTemplate(geminiPercent: Double?, claudePercent: Double?) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 1.5
        let labelW: CGFloat = 9.0
        let gapAfterLabel: CGFloat = 2.5
        let blocksCount = 5
        let blockW: CGFloat = 4.2
        let blockGap: CGFloat = 1.4
        let blockH: CGFloat = 4.2
        let blocksTotalW = CGFloat(blocksCount) * blockW + CGFloat(blocksCount - 1) * blockGap
        let pctW: CGFloat = 26.0
        let totalWidth = padX + labelW + gapAfterLabel + blocksTotalW + 3.5 + pctW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)
            let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
            let right = NSMutableParagraphStyle()
            right.alignment = .right

            for row in [("G", geminiPercent, CGFloat(5.2)), ("C", claudePercent, CGFloat(14.8))] {
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.85)]
                let tagSz = (row.0 as NSString).size(withAttributes: tagAttr)
                (row.0 as NSString).draw(at: NSPoint(x: padX, y: row.2 - tagSz.height / 2.0 - 0.3), withAttributes: tagAttr)

                let bx0 = padX + labelW + gapAfterLabel
                let filledBlocks = row.1.map { Int(($0 / 20.0).rounded(.up)) } ?? 0
                for i in 0..<blocksCount {
                    let bx = bx0 + CGFloat(i) * (blockW + blockGap)
                    let rect = NSRect(x: bx, y: row.2 - blockH / 2.0, width: blockW, height: blockH)
                    let isFilled = row.1 != nil && i < filledBlocks && (row.1 ?? 0) > 0.5
                    (isFilled ? NSColor.black : NSColor.black.withAlphaComponent(0.22)).setFill()
                    NSBezierPath(roundedRect: rect, xRadius: 1.1, yRadius: 1.1).fill()
                }

                let pTxt = compactPercentText(row.1)
                let pAttr: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: row.1 == nil ? NSColor.black.withAlphaComponent(0.45) : NSColor.black, .paragraphStyle: right]
                let pSz = (pTxt as NSString).size(withAttributes: pAttr)
                (pTxt as NSString).draw(in: NSRect(x: bx0 + blocksTotalW + 3.5, y: row.2 - pSz.height / 2.0 - 0.3, width: pctW, height: pSz.height), withAttributes: pAttr)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 12. Compact Labeled Dual Bars (`ringOnly`)

    private static func drawCompactLabeledBarsTemplate(geminiPercent: Double?, claudePercent: Double?) -> NSImage {
        let totalHeight: CGFloat = 20
        let padX: CGFloat = 1.5
        let labelW: CGFloat = 8.5
        let gap: CGFloat = 2.5
        let barW: CGFloat = 20.0
        let barH: CGFloat = 3.6
        let totalWidth = padX + labelW + gap + barW + padX

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: true) { _ in
            let labelFont = NSFont.systemFont(ofSize: 8.0, weight: .bold)
            for row in [("G", geminiPercent, CGFloat(5.2)), ("C", claudePercent, CGFloat(14.8))] {
                let tagAttr: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.82)]
                let tagSize = (row.0 as NSString).size(withAttributes: tagAttr)
                (row.0 as NSString).draw(at: NSPoint(x: padX + (labelW - tagSize.width) / 2.0, y: row.2 - tagSize.height / 2.0 - 0.3), withAttributes: tagAttr)
                drawCapsuleBar(x: padX + labelW + gap, y: row.2 - barH / 2.0, width: barW, height: barH, ratio: (row.1 ?? 0) / 100.0, track: NSColor.black.withAlphaComponent(0.24), fill: NSColor.black)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Vector Primitives

    private static func drawCapsuleBar(
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        ratio: Double,
        track: NSColor,
        fill: NSColor
    ) {
        let trackRect = NSRect(x: x, y: y, width: width, height: height)
        track.setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: height / 2, yRadius: height / 2).fill()

        let clamped = min(max(ratio, 0), 1)
        if clamped > 0.01 {
            let fillW = min(width, max(height, width * CGFloat(clamped)))
            let fillRect = NSRect(x: x, y: y, width: fillW, height: height)
            fill.setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: height / 2, yRadius: height / 2).fill()
        }
    }

    private static func drawRingArc(center: NSPoint, radius: CGFloat, lineWidth: CGFloat, ratio: Double) {
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
        track.lineWidth = lineWidth
        NSColor.black.withAlphaComponent(0.24).setStroke()
        track.stroke()

        let clamped = min(max(ratio, 0), 1)
        guard clamped > 0.01 else { return }

        let startAngle: CGFloat = 90
        let sweep = max(12, 360 * CGFloat(clamped))
        let endAngle = startAngle - sweep
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        NSColor.black.setStroke()
        arc.stroke()
    }

    private static func semanticNSColor(percent: Double, base: NSColor, isDark: Bool) -> NSColor {
        if percent < 15 {
            return isDark
                ? NSColor(calibratedRed: 1.0, green: 0.38, blue: 0.42, alpha: 1.0)
                : NSColor(calibratedRed: 0.88, green: 0.20, blue: 0.24, alpha: 1.0)
        }
        if percent < 30 {
            return isDark
                ? NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.24, alpha: 1.0)
                : NSColor(calibratedRed: 0.86, green: 0.50, blue: 0.04, alpha: 1.0)
        }
        return base
    }
}

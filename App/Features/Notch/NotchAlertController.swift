import AntigravityCore
import AppKit
import Observation
import SwiftUI

// MARK: - Physical Display Notch Geometry

struct NotchGeometry: Equatable {
    let screenFrame: CGRect
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let notchCenterX: CGFloat

    @MainActor
    static func detect() -> NotchGeometry {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else {
            return NotchGeometry(
                screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                hasPhysicalNotch: false,
                notchWidth: 180,
                notchHeight: 0,
                notchCenterX: 720
            )
        }

        let safeTop = screen.safeAreaInsets.top
        let hasNotch = safeTop > 0

        let detectedWidth: CGFloat
        let detectedCenterX: CGFloat
        if hasNotch,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            detectedWidth = max(160, min(right.minX - left.maxX, 260))
            detectedCenterX = (left.maxX + right.minX) * 0.5
        } else {
            detectedWidth = 186
            detectedCenterX = screen.frame.midX
        }

        return NotchGeometry(
            screenFrame: screen.frame,
            hasPhysicalNotch: hasNotch,
            notchWidth: detectedWidth,
            notchHeight: hasNotch ? safeTop : 0,
            notchCenterX: detectedCenterX
        )
    }
}

// MARK: - First-Mouse NSHostingView (Single-Click Interactive Buttons in Non-Activating Panel)

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

// MARK: - Non-Activating Top-Over-Notch Floating Panel

@MainActor
final class NotchAlertPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Notch Alert Controller

@MainActor
final class NotchAlertController: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private var panel: NotchAlertPanel?
    private var isObserving = true
    private var hideWorkItem: DispatchWorkItem?

    private let canvasWidth: CGFloat = 468
    private let canvasHeight: CGFloat = 276
    private var lastGeometry: NotchGeometry?

    init(store: AppStore, onOpenMainWindow: @escaping () -> Void) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        startObservingStore()
    }

    @objc private func handleScreenParametersDidChange(_ notification: Notification) {
        repositionIfVisible()
    }

    private func startObservingStore() {
        syncFromStore()
        withObservationTracking {
            _ = store.config.notchAlertEnabled
            _ = store.activeLowQuotaAlert
            _ = store.lowQuotaCountdownRemaining
            _ = store.notchFeedbackMessage
            _ = store.lowQuotaPanelPopTrigger
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.startObservingStore()
            }
        }
    }

    private func syncFromStore() {
        let shouldShowAlert = store.config.notchAlertEnabled && store.activeLowQuotaAlert != nil
        let shouldShowFeedback = store.config.notchAlertEnabled && store.notchFeedbackMessage != nil

        if shouldShowAlert || shouldShowFeedback {
            hideWorkItem?.cancel()
            hideWorkItem = nil
            showPanelIfNeeded(playHaptic: shouldShowAlert)
        } else {
            scheduleHideAfterRetract()
        }
    }

    private func showPanelIfNeeded(playHaptic: Bool) {
        let geometry = NotchGeometry.detect()
        if let existing = panel, lastGeometry != geometry {
            updatePanelContent(existing, geometry: geometry)
        }
        let p = panel ?? makePanel(geometry: geometry)
        positionPanel(p, geometry: geometry)

        if !p.isVisible {
            if playHaptic {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
            p.orderFrontRegardless()
        } else {
            p.orderFrontRegardless()
        }
    }

    private func scheduleHideAfterRetract() {
        guard let panel, panel.isVisible else { return }
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.store.activeLowQuotaAlert == nil && self.store.notchFeedbackMessage == nil {
                self.panel?.orderOut(nil)
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: work)
    }

    private func makePanel(geometry: NotchGeometry) -> NotchAlertPanel {
        let p = NotchAlertPanel()
        updatePanelContent(p, geometry: geometry)
        positionPanel(p, geometry: geometry)
        panel = p
        return p
    }

    private func updatePanelContent(_ panel: NotchAlertPanel, geometry: NotchGeometry) {
        lastGeometry = geometry
        let rootView = NotchDynamicIslandHostView(
            geometry: geometry,
            onOpenMain: { [weak self] in
                self?.onOpenMainWindow()
            }
        )
        .environment(store)

        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }

    private func repositionIfVisible() {
        guard let panel, panel.isVisible else { return }
        let geometry = NotchGeometry.detect()
        if lastGeometry != geometry {
            updatePanelContent(panel, geometry: geometry)
        }
        positionPanel(panel, geometry: geometry)
    }

    private func positionPanel(_ panel: NotchAlertPanel, geometry: NotchGeometry) {
        let x = round(geometry.notchCenterX - canvasWidth * 0.5)
        let y = geometry.screenFrame.maxY - canvasHeight
        panel.setFrame(NSRect(x: x, y: y, width: canvasWidth, height: canvasHeight), display: true)
    }
}

// MARK: - Authentic MacBook Notch Shape (Concave Top Ears + Continuous Bottom Corners)

private struct NotchIslandShape: Shape {
    var topEarRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topEarRadius, bottomCornerRadius) }
        set {
            topEarRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let ear = min(topEarRadius, rect.width * 0.15, rect.height * 0.45)
        let bottom = min(bottomCornerRadius, (rect.width - ear * 2) * 0.45, rect.height - ear)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + ear, y: rect.minY + ear),
            control: CGPoint(x: rect.minX + ear, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + ear, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + ear + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + ear, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - ear - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - ear, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - ear, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Dynamic Island SwiftUI View

private struct NotchDynamicIslandHostView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let geometry: NotchGeometry
    let onOpenMain: () -> Void

    @State private var isExpanded = false
    @State private var isHoveringIsland = false
    @State private var pulseRing = false

    private enum DisplayMode: Equatable {
        case hidden
        case alert(UUID)
        case feedback(UUID)
    }

    private var mode: DisplayMode {
        if store.config.notchAlertEnabled, let alert = store.activeLowQuotaAlert {
            return .alert(alert.id)
        }
        if store.config.notchAlertEnabled, let fb = store.notchFeedbackMessage {
            return .feedback(fb.id)
        }
        return .hidden
    }

    private var topEar: CGFloat {
        geometry.hasPhysicalNotch ? 13 : 0
    }

    private var topSafeClearance: CGFloat {
        geometry.hasPhysicalNotch ? max(geometry.notchHeight, 32) : 10
    }

    private var targetWidth: CGFloat {
        switch mode {
        case .alert:
            return isExpanded ? 426 : (geometry.notchWidth + topEar * 2)
        case .feedback:
            return isExpanded ? 316 : (geometry.notchWidth + topEar * 2)
        case .hidden:
            return geometry.notchWidth + topEar * 2
        }
    }

    private var targetHeight: CGFloat {
        switch mode {
        case .alert:
            guard isExpanded else { return max(geometry.notchHeight, 32) }
            let base: CGFloat = store.activeLowQuotaAlert?.autoSwitchEnabled == true
                && store.activeLowQuotaAlert?.recommendedCandidate != nil ? 198 : 172
            return topSafeClearance + base
        case .feedback:
            guard isExpanded else { return max(geometry.notchHeight, 32) }
            return topSafeClearance + 46
        case .hidden:
            return max(geometry.notchHeight, 28)
        }
    }

    private var activeAccent: Color {
        if let alert = store.activeLowQuotaAlert {
            let isAuto = alert.autoSwitchEnabled && alert.recommendedCandidate != nil
            return isAuto ? Color(red: 1.0, green: 0.32, blue: 0.42) : Color(red: 1.0, green: 0.68, blue: 0.22)
        }
        if let fb = store.notchFeedbackMessage {
            return fb.tone.color
        }
        return .clear
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear

            islandContainer
                .padding(.top, geometry.hasPhysicalNotch ? 0 : 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: mode) { _, newMode in
            syncExpansion(for: newMode)
        }
        .onAppear {
            syncExpansion(for: mode)
        }
    }

    private var islandContainer: some View {
        let bottomRadius: CGFloat = isExpanded ? 24 : 11

        return ZStack(alignment: .top) {
            if geometry.hasPhysicalNotch {
                NotchIslandShape(topEarRadius: topEar, bottomCornerRadius: bottomRadius)
                    .fill(Color.black)
                    .overlay {
                        NotchIslandShape(topEarRadius: topEar, bottomCornerRadius: bottomRadius)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.clear,
                                        activeAccent.opacity(isExpanded ? 0.42 : 0),
                                        Color.white.opacity(isExpanded ? 0.14 : 0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    }
                    .shadow(color: .black.opacity(isExpanded ? 0.52 : 0), radius: 22, y: 10)
                    .shadow(color: activeAccent.opacity(isExpanded ? 0.22 : 0), radius: 14, y: 4)
            } else {
                RoundedRectangle(cornerRadius: bottomRadius, style: .continuous)
                    .fill(Color.black.opacity(0.96))
                    .overlay {
                        RoundedRectangle(cornerRadius: bottomRadius, style: .continuous)
                            .strokeBorder(activeAccent.opacity(isExpanded ? 0.45 : 0.12), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(isExpanded ? 0.48 : 0), radius: 20, y: 8)
                    .shadow(color: activeAccent.opacity(isExpanded ? 0.22 : 0), radius: 12, y: 3)
            }

            if isExpanded {
                Group {
                    if let alert = store.activeLowQuotaAlert {
                        alertContent(alert)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    } else if let fb = store.notchFeedbackMessage {
                        feedbackContent(fb)
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                    }
                }
            }
        }
        .frame(width: targetWidth, height: targetHeight, alignment: .top)
        .opacity(mode == .hidden && !isExpanded ? 0 : 1)
        .onHover { isHoveringIsland = $0 }
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.78),
            value: isExpanded
        )
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.80),
            value: mode
        )
    }

    // MARK: - Expanded Alert Body

    private func alertContent(_ alert: LowQuotaAlertPayload) -> some View {
        let isAuto = alert.autoSwitchEnabled && alert.recommendedCandidate != nil
        let remaining = store.lowQuotaCountdownRemaining
        let totalSecs = max(1, alert.autoSwitchDelaySeconds)
        let progress = remaining.map { Double(max(0, $0)) / Double(totalSecs) } ?? 0
        let accent = activeAccent
        let isSwitching = store.switchingHost != nil

        return VStack(spacing: 0) {
            // Top wing row flanking the physical camera notch
            if geometry.hasPhysicalNotch {
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        ZStack {
                            if !reduceMotion {
                                Circle()
                                    .fill(accent.opacity(pulseRing ? 0.0 : 0.42))
                                    .frame(width: 18, height: 18)
                                    .scaleEffect(pulseRing ? 1.55 : 0.8)
                            }
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(accent)
                        }
                        Text("配额预警")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, topEar + 12)

                    Spacer()
                        .frame(width: geometry.notchWidth)

                    HStack(spacing: 5) {
                        if isAuto, let sec = remaining {
                            Text("\(sec)s")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(accent, in: Capsule())
                        } else {
                            let minPct = alert.breaches.map(\.currentPercent).min() ?? 0
                            Text(AppFormatters.quotaPercent(minPct))
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(accent.opacity(0.18), in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, topEar + 12)
                }
                .frame(height: topSafeClearance)
            } else {
                Spacer().frame(height: topSafeClearance)
            }

            // Expanded card content below the camera housing
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    if !geometry.hasPhysicalNotch {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(accent)
                    }

                    Text("5 小时额度已到达 \(alert.thresholdPercent)% 界限")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 4)

                    if alert.isPreview {
                        Text("预览")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.78, green: 0.62, blue: 1.0))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.28), in: Capsule())
                    }

                    Text(alert.breachSummaryText)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(accent.opacity(0.18), in: Capsule())
                }

                // Current -> Recommended Transition Strip
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前账号")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.48))
                        Text(store.menuBarDisplayEmail(alert.account.email))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let candidate = alert.recommendedCandidate {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text("推荐切换（\(alert.scopeLabel)）")
                                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.48))
                                Text(candidate.account.tier.rawValue)
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.14), in: Capsule())
                            }
                            Text(store.menuBarDisplayEmail(candidate.account.email))
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.42, green: 0.94, blue: 0.68))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text("暂无可用健康备用账号")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.60))
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                )

                // Live Countdown Progress Bar (Auto-Switch Mode)
                if isAuto, let sec = remaining {
                    VStack(spacing: 4) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.14))
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 1.0, green: 0.70, blue: 0.24), accent, Color(red: 0.92, green: 0.24, blue: 0.58)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(0, geo.size.width * CGFloat(progress)))
                                    .animation(.linear(duration: 0.95), value: progress)
                            }
                        }
                        .frame(height: 4.5)

                        HStack {
                            Text("倒计时 \(sec) 秒后自动热切，点击右侧可取消")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.62))
                            Spacer()
                        }
                    }
                }

                // Action Row
                HStack(spacing: 8) {
                    if alert.recommendedCandidate != nil {
                        Button {
                            Task { await store.confirmLowQuotaSwitch(isAutoTriggered: false) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(isSwitching ? "正在热切…" : "立即切换账号")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7.5)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.98, green: 0.44, blue: 0.36), Color(red: 0.86, green: 0.25, blue: 0.56)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSwitching)

                        Button {
                            store.dismissLowQuotaAlert(userCancelled: true)
                        } label: {
                            Text(isAuto ? "取消自动切换" : "暂不切换")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7.5)
                                .background(Color.white.opacity(0.12), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            store.dismissLowQuotaAlert(userCancelled: false)
                            store.isAddAccountSheetPresented = true
                            onOpenMain()
                        } label: {
                            Label("添加备用账号", systemImage: "person.badge.plus")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(accent, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.dismissLowQuotaAlert(userCancelled: true)
                        } label: {
                            Text("知道了")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7.5)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        onOpenMain()
                    } label: {
                        Image(systemName: "macwindow")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.10), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("打开 Antigravity Manager 主窗口")
                }
            }
            .padding(.horizontal, topEar + 16)
            .padding(.top, geometry.hasPhysicalNotch ? 4 : 6)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Compact Completion Feedback Pill

    private func feedbackContent(_ fb: ToastMessage) -> some View {
        VStack(spacing: 0) {
            Spacer().frame(height: topSafeClearance)

            HStack(spacing: 8) {
                Image(systemName: fb.symbol)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(fb.tone.color)
                Text(fb.message)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, topEar + 16)
            .frame(height: 44)
        }
    }

    private func syncExpansion(for currentMode: DisplayMode) {
        switch currentMode {
        case .alert, .feedback:
            if !isExpanded {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                    isExpanded = true
                }
            }
            if !reduceMotion {
                pulseRing = false
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                    pulseRing = true
                }
            }
        case .hidden:
            isExpanded = false
            pulseRing = false
        }
    }
}

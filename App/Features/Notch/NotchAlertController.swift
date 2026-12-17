import AntigravityCore
import AppKit
import Observation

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
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Pure AppKit Notch Alert Controller

@MainActor
final class NotchAlertController: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private var panel: NotchAlertPanel?
    private var contentVC: NotchAlertViewController?
    private var isObserving = true

    private let panelWidth: CGFloat = 416
    private let panelHeight: CGFloat = 152

    init(store: AppStore, onOpenMainWindow: @escaping () -> Void) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        startObservingStore()
    }

    @objc private func handleScreenChange() {
        positionPanelIfVisible()
    }

    private func startObservingStore() {
        syncFromStore()
        withObservationTracking {
            _ = store.config.notchAlertEnabled
            _ = store.activeLowQuotaAlert
            _ = store.lowQuotaCountdownRemaining
            _ = store.notchFeedbackMessage
            _ = store.switchingHost
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.startObservingStore()
            }
        }
    }

    private func syncFromStore() {
        let shouldShow = store.config.notchAlertEnabled
            && (store.activeLowQuotaAlert != nil || store.notchFeedbackMessage != nil)

        if shouldShow {
            ensurePanel()
            contentVC?.refresh()
            positionPanelIfVisible(forceShow: true)
        } else {
            panel?.orderOut(nil)
        }
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let p = NotchAlertPanel()
        let vc = NotchAlertViewController(store: store, onOpenMainWindow: onOpenMainWindow)
        p.contentViewController = vc
        panel = p
        contentVC = vc
    }

    private func positionPanelIfVisible(forceShow: Bool = false) {
        guard let panel else { return }
        if !forceShow && !panel.isVisible { return }
        let geo = NotchGeometry.detect()
        let topOffset: CGFloat = geo.hasPhysicalNotch ? (geo.notchHeight + 6) : 34
        let origin = NSPoint(
            x: geo.notchCenterX - panelWidth / 2.0,
            y: geo.screenFrame.maxY - topOffset - panelHeight
        )
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: panelWidth, height: panelHeight)), display: true)
        if forceShow && !panel.isVisible {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            panel.orderFrontRegardless()
        }
    }
}

// MARK: - Pure AppKit Notch Alert ViewController

@MainActor
private final class NotchAlertViewController: NSViewController {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void

    private let titleLabel = AppleUI.label("", size: 13, weight: .semibold, color: .white)
    private let subtitleLabel = AppleUI.label("", size: 11.5, color: NSColor.white.withAlphaComponent(0.78), maxLines: 2)
    private let countdownBar = AppleProgressBarView()
    private let confirmBtn = NSButton(title: "立即热切", target: nil, action: nil)
    private let cancelBtn = NSButton(title: "暂不切换", target: nil, action: nil)
    private let buttonRow = AppleUI.hStack(spacing: 8)

    init(store: AppStore, onOpenMainWindow: @escaping () -> Void) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = 22
        glass.appearance = NSAppearance(named: .darkAqua)

        let inner = FirstMouseView()
        glass.contentView = inner
        view = glass

        confirmBtn.bezelStyle = .glass
        confirmBtn.borderShape = .capsule
        confirmBtn.bezelColor = .controlAccentColor
        confirmBtn.tintProminence = .primary
        confirmBtn.controlSize = .small
        confirmBtn.target = self
        confirmBtn.action = #selector(confirmAction)

        cancelBtn.bezelStyle = .glass
        cancelBtn.borderShape = .capsule
        cancelBtn.controlSize = .small
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelAction)

        buttonRow.addArrangedSubview(confirmBtn)
        buttonRow.addArrangedSubview(cancelBtn)
        buttonRow.addArrangedSubview(AppleUI.spacer())

        countdownBar.barHeight = 4
        countdownBar.barTint = .systemOrange

        let icon = NSImageView(image: AppIconResolver.symbol("exclamationmark.triangle.fill", pointSize: 16, tint: .systemOrange) ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false

        let header = AppleUI.hStack(spacing: 8)
        header.addArrangedSubview(icon)
        header.addArrangedSubview(titleLabel)
        header.addArrangedSubview(AppleUI.spacer())

        let stack = AppleUI.vStack(spacing: 8)
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(subtitleLabel)
        stack.addArrangedSubview(countdownBar)
        stack.addArrangedSubview(buttonRow)

        inner.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: inner.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: inner.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: inner.bottomAnchor, constant: -14),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subtitleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            countdownBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func refresh() {
        guard isViewLoaded else { return }
        if let alert = store.activeLowQuotaAlert {
            let isAuto = alert.autoSwitchEnabled && alert.recommendedCandidate != nil
            if isAuto, let sec = store.lowQuotaCountdownRemaining {
                titleLabel.stringValue = "5 小时额度预警 · \(sec)s 后自动热切"
                countdownBar.isHidden = false
                countdownBar.progress = Double(max(0, sec)) / Double(max(1, alert.autoSwitchDelaySeconds))
            } else {
                titleLabel.stringValue = "5 小时额度已达界限"
                countdownBar.isHidden = true
            }
            let candText = alert.recommendedCandidate.map { "推荐热切至 \(store.menuBarDisplayEmail($0.account.email))" } ?? "暂无高于阈值的备用账号"
            subtitleLabel.stringValue = "\(store.menuBarDisplayEmail(alert.account.email)) · \(alert.breachSummaryText) · \(candText)"
            buttonRow.isHidden = false
            confirmBtn.isEnabled = alert.recommendedCandidate != nil && store.switchingHost == nil
            confirmBtn.title = store.switchingHost != nil ? "切换中…" : "立即热切"
            cancelBtn.title = isAuto ? "取消自动切换" : "暂不切换"
        } else if let feedback = store.notchFeedbackMessage {
            titleLabel.stringValue = "Antigravity Manager"
            subtitleLabel.stringValue = feedback.message
            countdownBar.isHidden = true
            buttonRow.isHidden = true
        }
    }

    @objc private func confirmAction() {
        Task { await store.confirmLowQuotaSwitch(isAutoTriggered: false) }
    }

    @objc private func cancelAction() {
        store.dismissLowQuotaAlert(userCancelled: true)
    }
}

private final class FirstMouseView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

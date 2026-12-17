import AntigravityCore
import AppKit
import Observation
import SwiftUI

@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate {
    private let store: AppStore
    private let splitVC = NSSplitViewController()
    private let sidebarVC: SidebarViewController
    private let detailContainerVC: MainDetailContainerViewController
    private var isObserving = true
    private var presentedAddSheet: AddAccountSheetController?

    init(store: AppStore) {
        self.store = store
        self.sidebarVC = SidebarViewController(store: store)
        self.detailContainerVC = MainDetailContainerViewController(store: store)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Antigravity Manager"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 980, height: 650)
        window.toolbarStyle = .unifiedCompact
        window.titlebarSeparatorStyle = .none
        window.setFrameAutosaveName("AntigravityManagerMainWindow")
        window.center()

        super.init(window: window)

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        sidebarItem.minimumThickness = 196
        sidebarItem.maximumThickness = 236
        sidebarItem.canCollapse = true

        let detailItem = NSSplitViewItem(viewController: detailContainerVC)
        detailItem.minimumThickness = 760

        splitVC.addSplitViewItem(sidebarItem)
        splitVC.addSplitViewItem(detailItem)
        window.contentViewController = splitVC

        let toolbar = NSToolbar(identifier: "AntigravityPulseToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar

        observeStore()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func observeStore() {
        syncSheets()
        withObservationTracking {
            _ = store.isAddAccountSheetPresented
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.observeStore()
            }
        }
    }

    private func syncSheets() {
        if store.isAddAccountSheetPresented {
            if presentedAddSheet == nil {
                let sheet = AddAccountSheetController(store: store) { [weak self] in
                    self?.presentedAddSheet = nil
                    self?.store.isAddAccountSheetPresented = false
                }
                presentedAddSheet = sheet
                detailContainerVC.presentAsSheet(sheet)
            }
        } else if let sheet = presentedAddSheet {
            detailContainerVC.dismiss(sheet)
            presentedAddSheet = nil
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar]
    }
}

// MARK: - Detail Container (Pulse Matte Canvas + Active SwiftUI View + Low-Quota Banner + Floating Toast)

@MainActor
private final class MainDetailContainerViewController: NSViewController {
    private let store: AppStore
    private var isObserving = false

    private let contentHostView = NSView()
    private var activeChildVC: NSViewController?
    private var activeSection: NavigationSection?

    private lazy var dashboardVC: NSViewController = NSHostingController(rootView: DashboardSwiftUIView(store: store))
    private lazy var accountsVC: NSViewController = NSHostingController(rootView: AccountsSwiftUIView(store: store))
    private lazy var telemetryVC: NSViewController = NSHostingController(rootView: TelemetrySwiftUIView(store: store))
    private lazy var settingsVC: NSViewController = NSHostingController(rootView: SettingsSwiftUIView(store: store))

    // Low-quota top banner
    private let alertBanner = AppleCardView()
    private let alertLabel = AppleUI.label("", size: 12, weight: .medium)
    private let alertSwitchBtn = NSButton(title: "立即切换", target: nil, action: nil)
    private let alertDismissBtn = NSButton(title: "忽略", target: nil, action: nil)

    // Floating toast pill
    private let toastGlass = NSGlassEffectView()
    private let toastIcon = NSImageView()
    private let toastLabel = AppleUI.label("", size: 12, weight: .medium)

    init(store: AppStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = DetailCanvasView()
        view = root

        contentHostView.translatesAutoresizingMaskIntoConstraints = false

        // Alert banner
        alertBanner.cornerRadius = 0
        alertBanner.borderTint = .systemOrange.withAlphaComponent(0.5)
        alertSwitchBtn.bezelStyle = .rounded
        alertSwitchBtn.controlSize = .small
        alertSwitchBtn.target = self
        alertSwitchBtn.action = #selector(confirmLowQuota)

        alertDismissBtn.bezelStyle = .rounded
        alertDismissBtn.controlSize = .small
        alertDismissBtn.target = self
        alertDismissBtn.action = #selector(dismissLowQuota)

        let alertRow = AppleUI.hStack(spacing: 10)
        alertRow.addArrangedSubview(NSImageView(image: AppIconResolver.symbol("exclamationmark.triangle.fill", pointSize: 13, tint: .systemOrange) ?? NSImage()))
        alertRow.addArrangedSubview(alertLabel)
        alertRow.addArrangedSubview(AppleUI.spacer())
        alertRow.addArrangedSubview(alertSwitchBtn)
        alertRow.addArrangedSubview(alertDismissBtn)
        alertBanner.addSubview(alertRow)
        NSLayoutConstraint.activate([
            alertRow.leadingAnchor.constraint(equalTo: alertBanner.leadingAnchor, constant: 18),
            alertRow.trailingAnchor.constraint(equalTo: alertBanner.trailingAnchor, constant: -18),
            alertRow.topAnchor.constraint(equalTo: alertBanner.topAnchor, constant: 8),
            alertRow.bottomAnchor.constraint(equalTo: alertBanner.bottomAnchor, constant: -8)
        ])
        alertBanner.isHidden = true

        let mainStack = AppleUI.vStack(spacing: 0)
        mainStack.addArrangedSubview(alertBanner)
        mainStack.addArrangedSubview(contentHostView)

        view.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mainStack.topAnchor.constraint(equalTo: view.topAnchor),
            mainStack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            alertBanner.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            contentHostView.widthAnchor.constraint(equalTo: mainStack.widthAnchor)
        ])

        // Floating toast pill overlay
        toastGlass.style = .regular
        toastGlass.cornerRadius = 18
        toastGlass.translatesAutoresizingMaskIntoConstraints = false

        let toastContent = NSView()
        let toastRow = AppleUI.hStack(spacing: 7)
        toastRow.addArrangedSubview(toastIcon)
        toastRow.addArrangedSubview(toastLabel)
        toastContent.addSubview(toastRow)
        NSLayoutConstraint.activate([
            toastRow.leadingAnchor.constraint(equalTo: toastContent.leadingAnchor, constant: 14),
            toastRow.trailingAnchor.constraint(equalTo: toastContent.trailingAnchor, constant: -14),
            toastRow.topAnchor.constraint(equalTo: toastContent.topAnchor, constant: 8),
            toastRow.bottomAnchor.constraint(equalTo: toastContent.bottomAnchor, constant: -8)
        ])
        toastGlass.contentView = toastContent
        toastGlass.isHidden = true
        view.addSubview(toastGlass)
        NSLayoutConstraint.activate([
            toastGlass.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastGlass.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -24)
        ])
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
        syncState()
        withObservationTracking {
            _ = store.selectedSection
            _ = store.activeLowQuotaAlert
            _ = store.lowQuotaCountdownRemaining
            _ = store.currentToast
            _ = store.switchingHost
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.observeStore()
            }
        }
    }

    private func syncState() {
        if activeSection != store.selectedSection {
            switchToSection(store.selectedSection)
        }

        if let alert = store.activeLowQuotaAlert {
            alertBanner.isHidden = false
            let secText = store.lowQuotaCountdownRemaining.map { " · \($0)s 后自动切换" } ?? ""
            alertLabel.stringValue = "5 小时低配额预警：\(store.displayEmail(alert.account.email)) (\(alert.breachSummaryText))\(secText)"
            alertSwitchBtn.isEnabled = alert.recommendedCandidate != nil && store.switchingHost == nil
        } else {
            alertBanner.isHidden = true
        }

        if let toast = store.currentToast {
            toastGlass.isHidden = false
            toastGlass.tintColor = toast.tone.nsColor.withAlphaComponent(0.14)
            toastIcon.image = AppIconResolver.symbol(toast.symbol, pointSize: 12.5, tint: toast.tone.nsColor)
            toastLabel.stringValue = toast.message
        } else {
            toastGlass.isHidden = true
        }
    }

    private func switchToSection(_ section: NavigationSection) {
        activeSection = section
        let target: NSViewController
        switch section {
        case .dashboard: target = dashboardVC
        case .accounts: target = accountsVC
        case .telemetry: target = telemetryVC
        case .settings: target = settingsVC
        }

        if let current = activeChildVC {
            current.view.removeFromSuperview()
            current.removeFromParent()
        }

        addChild(target)
        target.view.translatesAutoresizingMaskIntoConstraints = false
        contentHostView.addSubview(target.view)
        NSLayoutConstraint.activate([
            target.view.leadingAnchor.constraint(equalTo: contentHostView.leadingAnchor),
            target.view.trailingAnchor.constraint(equalTo: contentHostView.trailingAnchor),
            target.view.topAnchor.constraint(equalTo: contentHostView.topAnchor),
            target.view.bottomAnchor.constraint(equalTo: contentHostView.bottomAnchor)
        ])
        activeChildVC = target
    }

    @objc private func confirmLowQuota() {
        Task { await store.confirmLowQuotaSwitch(isAutoTriggered: false) }
    }

    @objc private func dismissLowQuota() {
        store.dismissLowQuotaAlert(userCancelled: true)
    }
}

private final class DetailCanvasView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (isDark
            ? NSColor(calibratedRed: 0.086, green: 0.090, blue: 0.098, alpha: 1.0)
            : NSColor(calibratedRed: 0.949, green: 0.953, blue: 0.961, alpha: 1.0)).cgColor
    }
}

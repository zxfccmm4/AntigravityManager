import AppKit

/// Authentic macOS 26 (Tahoe) Control Center-style borderless floating Liquid Glass panel.
/// Sits 6pt below the menu bar status item with zero legacy arrow chrome,
/// dismisses cleanly on outside click, Escape, resign key, or Space change.
@MainActor
final class MenuBarGlassPanel: NSPanel, NSWindowDelegate {
    private static let verticalGap: CGFloat = 6

    private weak var anchorView: NSView?
    private var outsideClickMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var suppressAutoCloseUntil: Date?

    init(contentViewController: NSViewController, size: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        delegate = self
        self.contentViewController = contentViewController
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        closePanel()
    }

    var isShown: Bool { isVisible }

    func show(below anchor: NSView?, suppressAutoCloseDuration: TimeInterval = 0) {
        anchorView = anchor
        suppressAutoCloseUntil = suppressAutoCloseDuration > 0
            ? Date().addingTimeInterval(suppressAutoCloseDuration)
            : nil

        place()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)

        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.closePanel() }
            }
        }
        startOutsideClickMonitor()
    }

    func closePanel() {
        suppressAutoCloseUntil = nil
        stopOutsideClickMonitor()
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        orderOut(nil)
    }

    private func closeUnlessClickIsOnAnchor(_ event: NSEvent) {
        if let until = suppressAutoCloseUntil, Date() < until { return }
        if let anchorWindow = anchorView?.window, event.window === anchorWindow { return }
        closePanel()
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.closeUnlessClickIsOnAnchor(event)
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if let until = suppressAutoCloseUntil, Date() < until { return }
        if let event = NSApp.currentEvent,
           event.type == .leftMouseDown || event.type == .rightMouseDown {
            closeUnlessClickIsOnAnchor(event)
            return
        }
        closePanel()
    }

    private func place() {
        guard let anchorView, let anchorWindow = anchorView.window else {
            center()
            return
        }
        let itemFrame = anchorWindow.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
        let screen = anchorWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? itemFrame
        let size = frame.size

        var x = itemFrame.midX - size.width / 2.0
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let y = max(visible.minY + 8, itemFrame.minY - Self.verticalGap - size.height)
        setFrameOrigin(NSPoint(x: x, y: y))
    }
}

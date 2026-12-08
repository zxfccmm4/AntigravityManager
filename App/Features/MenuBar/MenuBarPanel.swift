import AppKit
import SwiftUI

/// Borderless floating menu bar panel modeled after ClaudeBar's `MenuBarPanel`:
/// sits directly below the status item with zero arrow-beak chrome, adapts its height
/// smoothly to its SwiftUI content, and dismisses cleanly on outside click, Escape,
/// or active macOS Space change.
@MainActor
final class MenuBarPanel: NSPanel, NSWindowDelegate {
    private static let verticalGap: CGFloat = 6

    private var contentBuilder: (() -> AnyView)?
    private weak var anchorView: NSView?
    private var spaceObserver: NSObjectProtocol?
    private var outsideClickMonitor: Any?
    private var suppressAutoCloseUntil: Date?

    init() {
        super.init(
            contentRect: .zero,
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
    }

    func setContent(_ builder: @escaping () -> AnyView) {
        self.contentBuilder = builder
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    var isShown: Bool { isVisible }

    func show(below anchor: NSView?, suppressAutoCloseDuration: TimeInterval = 0) {
        guard let contentBuilder else { return }
        self.anchorView = anchor
        self.suppressAutoCloseUntil = suppressAutoCloseDuration > 0
            ? Date().addingTimeInterval(suppressAutoCloseDuration)
            : nil

        let hosting = NSHostingView(rootView: contentBuilder())
        hosting.sizingOptions = [.intrinsicContentSize, .minSize, .maxSize]
        contentView = hosting

        let fitted = hosting.fittingSize
        if fitted.width > 0, fitted.height > 0 {
            setContentSize(fitted)
        }
        place()

        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)

        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.close()
                }
            }
        }
        startOutsideClickMonitor()
    }

    func bringToFront(suppressAutoCloseDuration: TimeInterval = 0) {
        if suppressAutoCloseDuration > 0 {
            suppressAutoCloseUntil = Date().addingTimeInterval(suppressAutoCloseDuration)
        }
        place()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        suppressAutoCloseUntil = nil
        stopOutsideClickMonitor()
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        orderOut(nil)
        contentView = nil
    }

    private func closeUnlessClickIsOnAnchor(_ event: NSEvent) {
        if let until = suppressAutoCloseUntil, Date() < until {
            return
        }
        if let anchorWindow = anchorView?.window, event.window === anchorWindow {
            return
        }
        close()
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

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if let until = suppressAutoCloseUntil, Date() < until {
            return
        }
        if let event = NSApp.currentEvent,
           event.type == .leftMouseDown || event.type == .rightMouseDown {
            closeUnlessClickIsOnAnchor(event)
            return
        }
        close()
    }

    func windowDidResize(_ notification: Notification) {
        place()
    }

    // MARK: - Placement

    private func place() {
        guard let anchorView, let anchorWindow = anchorView.window else {
            center()
            return
        }
        let itemFrame = anchorWindow.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
        let screen = anchorWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? itemFrame
        let size = frame.size

        var x = itemFrame.midX - size.width / 2
        x = min(max(x, visible.minX + Self.verticalGap), visible.maxX - size.width - Self.verticalGap)
        let y = itemFrame.minY - Self.verticalGap - size.height
        let origin = NSPoint(x: x, y: max(visible.minY + Self.verticalGap, y))

        guard frame.origin != origin else { return }
        setFrameOrigin(origin)
    }
}

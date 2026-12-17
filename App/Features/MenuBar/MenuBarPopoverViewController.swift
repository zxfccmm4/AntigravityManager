import AntigravityCore
import AppKit
import SwiftUI

/// Hosts `MenuBarSwiftUIView` inside a crisp Pulse-inspired obsidian/porcelain panel.
@MainActor
final class MenuBarPopoverViewController: NSViewController {
    private let store: AppStore
    private let onOpenMain: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    init(
        store: AppStore,
        onOpenMain: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.store = store
        self.onOpenMain = onOpenMain
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let hosting = NSHostingView(
            rootView: MenuBarSwiftUIView(
                store: store,
                onOpenMain: onOpenMain,
                onOpenSettings: onOpenSettings,
                onQuit: onQuit
            )
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 344, height: 596)
        view = hosting
    }

    func refreshContent() {}
}

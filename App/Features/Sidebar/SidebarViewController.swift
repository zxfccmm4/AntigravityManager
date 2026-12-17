import AppKit
import SwiftUI

@MainActor
final class SidebarViewController: NSViewController {
    private let store: AppStore

    init(store: AppStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let hosting = NSHostingView(rootView: SidebarSwiftUIView(store: store))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        view = root
    }
}

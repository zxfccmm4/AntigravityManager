import AppKit

@main
@MainActor
enum AppKitMain {
    private static let appDelegate = MacAppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = appDelegate
        app.run()
    }
}

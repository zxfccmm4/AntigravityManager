import Foundation

@objc(AGMacBridgeDelegate)
public protocol MacBridgeDelegate: NSObjectProtocol {
    func macBridgeDidRequestOpenMainWindow()
    func macBridgeDidRequestRefresh()
    func macBridgeDidRequestSmartSwitch()
    func macBridgeDidRequestSwitchAccount(_ accountId: String, targetHost: String)
    func macBridgeDidRequestQuit()
}

@objc(AGMacBridgePlugin)
public protocol MacBridgePlugin: NSObjectProtocol {
    func setupMenuBar(enabled: Bool, delegate: MacBridgeDelegate)
    func setMenuBarEnabled(_ enabled: Bool)
    func updateMenuBarSnapshot(_ payload: NSDictionary)

    func runCommand(_ executable: String, arguments: [String], stdin: String?) -> NSDictionary
    func findProcessPIDs(matchingPattern pattern: String) -> [NSNumber]
    func terminateProcesses(_ pids: [NSNumber], force: Bool)
    func launchApplication(named appName: String) -> Bool
    func openFolderInFinder(_ path: String)
    func openURLInBrowser(_ urlString: String)
    func activateMainApp()
}

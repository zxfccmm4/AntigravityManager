import AntigravityCore
import AppKit

@MainActor
final class AddAccountSheetController: NSViewController {
    private enum Mode: Int, CaseIterable {
        case autoOAuth = 0
        case manualCode = 1
        case refreshToken = 2

        var title: String {
            switch self {
            case .autoOAuth: return "自动 OAuth 登录"
            case .manualCode: return "手动授权码"
            case .refreshToken: return "Refresh Token"
            }
        }
    }

    private let store: AppStore
    private let onDismiss: () -> Void

    private var mode: Mode = .autoOAuth
    private var selectedProfile: OAuthClientProfile = .standard
    private var generatedAuthURL: URL?
    private var currentRedirectURI: String = OAuthClient.defaultManualRedirectURI
    private var oauthTask: Task<Void, Never>?

    private let modeSegment = NSSegmentedControl()
    private let profileSegment = NSSegmentedControl()
    private let statusLabel = AppleUI.label("正在启动本地回调监听…", size: 11.5, color: .secondaryLabelColor, maxLines: 2)
    private let spinner = NSProgressIndicator()
    private let openBrowserBtn = NSButton(title: "在浏览器中打开 Google 授权页", target: nil, action: nil)
    private let inputField = NSTextField()
    private let tagsField = NSTextField()
    private let submitBtn = NSButton(title: "添加账号", target: nil, action: nil)

    private let autoContainer = AppleUI.vStack(spacing: 10)
    private let manualContainer = AppleUI.vStack(spacing: 8)

    init(store: AppStore, onDismiss: @escaping () -> Void) {
        self.store = store
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 490, height: 340))
        view = root

        let titleLbl = AppleUI.label("添加 Google 账号", size: 15, weight: .semibold)
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"

        let header = AppleUI.hStack(spacing: 10)
        header.addArrangedSubview(titleLbl)
        header.addArrangedSubview(AppleUI.spacer())
        header.addArrangedSubview(cancelBtn)

        modeSegment.segmentCount = Mode.allCases.count
        modeSegment.segmentStyle = .rounded
        for m in Mode.allCases { modeSegment.setLabel(m.title, forSegment: m.rawValue) }
        modeSegment.selectedSegment = 0
        modeSegment.target = self
        modeSegment.action = #selector(modeChanged(_:))

        profileSegment.segmentCount = OAuthClientProfile.allCases.count
        profileSegment.segmentStyle = .rounded
        for (i, p) in OAuthClientProfile.allCases.enumerated() {
            profileSegment.setLabel(p.displayName, forSegment: i)
        }
        profileSegment.selectedSegment = 0
        profileSegment.target = self
        profileSegment.action = #selector(profileChanged(_:))

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.translatesAutoresizingMaskIntoConstraints = false

        openBrowserBtn.bezelStyle = .rounded
        openBrowserBtn.target = self
        openBrowserBtn.action = #selector(openBrowserAction)

        let statusRow = AppleUI.hStack(spacing: 8)
        statusRow.addArrangedSubview(statusLabel)
        statusRow.addArrangedSubview(AppleUI.spacer())
        statusRow.addArrangedSubview(spinner)

        autoContainer.addArrangedSubview(statusRow)
        autoContainer.addArrangedSubview(openBrowserBtn)
        statusRow.widthAnchor.constraint(equalTo: autoContainer.widthAnchor).isActive = true

        inputField.placeholderString = "粘贴完整回调 URL、授权码或 Refresh Token"
        inputField.translatesAutoresizingMaskIntoConstraints = false
        manualContainer.addArrangedSubview(AppleUI.label("凭据内容", size: 11.5, weight: .medium, color: .secondaryLabelColor))
        manualContainer.addArrangedSubview(inputField)
        inputField.widthAnchor.constraint(equalTo: manualContainer.widthAnchor).isActive = true

        tagsField.placeholderString = "可选标签，多个用逗号分隔（例如：主力, Ultra）"
        tagsField.translatesAutoresizingMaskIntoConstraints = false

        submitBtn.bezelStyle = .rounded
        submitBtn.keyEquivalent = "\r"
        submitBtn.target = self
        submitBtn.action = #selector(submitAction)

        let footer = AppleUI.hStack(spacing: 8)
        footer.addArrangedSubview(AppleUI.spacer())
        footer.addArrangedSubview(submitBtn)

        let stack = AppleUI.vStack(spacing: 12)
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(AppleUI.hairline())
        stack.addArrangedSubview(modeSegment)
        stack.addArrangedSubview(profileSegment)
        stack.addArrangedSubview(autoContainer)
        stack.addArrangedSubview(manualContainer)
        stack.addArrangedSubview(AppleUI.label("账号标签（可选）", size: 11.5, weight: .medium, color: .secondaryLabelColor))
        stack.addArrangedSubview(tagsField)
        stack.addArrangedSubview(AppleUI.spacer())
        stack.addArrangedSubview(footer)

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            modeSegment.widthAnchor.constraint(equalTo: stack.widthAnchor),
            autoContainer.widthAnchor.constraint(equalTo: stack.widthAnchor),
            manualContainer.widthAnchor.constraint(equalTo: stack.widthAnchor),
            tagsField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        syncModeUI()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        oauthTask?.cancel()
        oauthTask = nil
    }

    private func syncModeUI() {
        let isAuto = mode == .autoOAuth
        autoContainer.isHidden = !isAuto
        manualContainer.isHidden = isAuto
        submitBtn.isHidden = isAuto

        oauthTask?.cancel()
        oauthTask = nil

        if isAuto {
            startLoopbackOAuth()
        } else {
            spinner.stopAnimation(nil)
            inputField.placeholderString = mode == .manualCode
                ? "粘贴授权回调完整 URL 或授权码"
                : "粘贴 Google OAuth Refresh Token"
        }
    }

    private func startLoopbackOAuth() {
        let profile = selectedProfile
        spinner.startAnimation(nil)
        statusLabel.stringValue = "正在启动本地回调监听…"
        openBrowserBtn.isEnabled = false

        oauthTask = Task { [weak self] in
            guard let self else { return }
            let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let server = LocalOAuthCallbackServer(expectedState: state)
            defer {
                self.spinner.stopAnimation(nil)
                Task { await server.cancel() }
            }
            do {
                let redirectURI = try await server.start()
                self.currentRedirectURI = redirectURI
                self.generatedAuthURL = OAuthClient.buildAuthURL(redirectURI: redirectURI, state: state, profile: profile)
                self.openBrowserBtn.isEnabled = true
                self.statusLabel.stringValue = "正在监听 \(redirectURI)，浏览器完成授权后自动保存"

                let code = try await server.waitForCode()
                self.statusLabel.stringValue = "已收到授权回调，正在换取凭据与双池配额…"
                _ = try await self.store.completeOAuthCode(
                    rawCodeOrURL: code,
                    redirectURI: redirectURI,
                    profile: profile,
                    tags: self.parsedTags()
                )
                self.onDismiss()
            } catch is CancellationError {
                return
            } catch let err as OAuthError where err == .callbackCancelled {
                return
            } catch {
                self.statusLabel.stringValue = "授权失败：\(error.localizedDescription)"
            }
        }
    }

    private func parsedTags() -> [String] {
        tagsField.stringValue
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        mode = Mode(rawValue: sender.selectedSegment) ?? .autoOAuth
        syncModeUI()
    }

    @objc private func profileChanged(_ sender: NSSegmentedControl) {
        let all = OAuthClientProfile.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            selectedProfile = all[sender.selectedSegment]
            if mode == .autoOAuth {
                syncModeUI()
            }
        }
    }

    @objc private func openBrowserAction() {
        if let url = generatedAuthURL {
            store.openURLInBrowser(url)
        }
    }

    @objc private func submitAction() {
        let trimmed = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        submitBtn.isEnabled = false
        let currentMode = mode
        let profile = selectedProfile
        let redirect = currentRedirectURI
        let tags = parsedTags()

        Task {
            defer { submitBtn.isEnabled = true }
            do {
                if currentMode == .manualCode {
                    _ = try await store.completeOAuthCode(rawCodeOrURL: trimmed, redirectURI: redirect, profile: profile, tags: tags)
                } else {
                    _ = try await store.addAccountWithRefreshToken(refreshToken: trimmed, profile: profile, tags: tags)
                }
                onDismiss()
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = "添加账号失败"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    @objc private func cancelAction() {
        oauthTask?.cancel()
        onDismiss()
    }
}

import AntigravityCore
import UIKit

/// Apple Settings 风格的原生 `UITableView(style: .insetGrouped)` 添加账号表单。
final class AddAccountViewController: UITableViewController {
    private enum Mode: Int, CaseIterable {
        case autoOAuth
        case manualCode
        case refreshToken

        var title: String {
            switch self {
            case .autoOAuth: return "自动授权"
            case .manualCode: return "手动授权码"
            case .refreshToken: return "Refresh Token"
            }
        }
    }

    private let coordinator: ManagerCoordinator
    private var mode: Mode = .autoOAuth
    private var selectedProfile: OAuthClientProfile = .standard
    private var callbackServer: LocalOAuthCallbackServer?
    private var waitTask: Task<Void, Never>?
    private var generatedAuthURL: URL?
    private var currentRedirectURI: String = OAuthClient.defaultManualRedirectURI
    private var statusText: String = "正在启动本地回调监听..."
    private var isListening = false
    private var isSubmitting = false

    private let modeSegment = UISegmentedControl(items: Mode.allCases.map(\.title))
    private let clientSegment = UISegmentedControl(items: ["标准个人版", "企业 GCP / Vertex"])
    private let inputTextView = UITextView()
    private let tagsField = UITextField()

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        waitTask?.cancel()
        callbackServer?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "添加 Google 账号"
        tableView.backgroundColor = AppleStyle.groupedBackground
        tableView.keyboardDismissMode = .interactive

        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        updateRightBarButton()

        modeSegment.selectedSegmentIndex = 0
        modeSegment.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        clientSegment.selectedSegmentIndex = 0
        clientSegment.addTarget(self, action: #selector(clientChanged), for: .valueChanged)

        inputTextView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        inputTextView.backgroundColor = .clear
        inputTextView.textColor = .label
        inputTextView.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)

        tagsField.placeholder = "可选标签，逗号分隔（如 vip, work）"
        tagsField.font = .preferredFont(forTextStyle: .body)
        tagsField.clearButtonMode = .whileEditing

        startLocalOAuthSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        waitTask?.cancel()
        callbackServer?.cancel()
    }

    private func updateRightBarButton() {
        if mode == .autoOAuth {
            navigationItem.rightBarButtonItem = nil
        } else {
            let item = UIBarButtonItem(title: isSubmitting ? "验证中..." : "添加", style: .prominent, target: self, action: #selector(handleSubmit))
            item.isEnabled = !isSubmitting
            navigationItem.rightBarButtonItem = item
        }
    }

    // MARK: - OAuth Loopback Session

    private func startLocalOAuthSession() {
        waitTask?.cancel()
        callbackServer?.cancel()

        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let server = LocalOAuthCallbackServer(expectedState: state)
        self.callbackServer = server
        self.isListening = true
        self.statusText = "正在分配本地一次性回调端口..."
        tableView.reloadData()

        waitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let redirectURI = try await server.start()
                self.currentRedirectURI = redirectURI
                let url = OAuthClient.buildAuthURL(redirectURI: redirectURI, state: state, profile: self.selectedProfile)
                self.generatedAuthURL = url
                self.statusText = "正在监听 \(redirectURI)，完成登录后将自动保存"
                self.tableView.reloadData()

                let code = try await server.waitForCode()
                self.statusText = "已收到授权回调，正在换取凭据与双池配额..."
                self.tableView.reloadData()

                _ = try await self.coordinator.completeOAuthCode(
                    rawCodeOrURL: code,
                    redirectURI: redirectURI,
                    profile: self.selectedProfile,
                    tags: self.parsedTags()
                )
                self.isListening = false
                self.dismiss(animated: true)
            } catch is CancellationError {
                self.isListening = false
            } catch {
                self.isListening = false
                if case OAuthError.callbackCancelled = error { return }
                self.statusText = "授权失败：\(error.localizedDescription)"
                self.tableView.reloadData()
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "授权模式与客户端"
        case 1:
            switch mode {
            case .autoOAuth: return "浏览器 OAuth 授权"
            case .manualCode: return "粘贴回调 URL 或授权码"
            case .refreshToken: return "粘贴 Google OAuth Refresh Token"
            }
        default: return "标签（可选）"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        switch mode {
        case .autoOAuth:
            return "支持在任意浏览器打开授权链接；如果浏览器未自动跳转，可切换至「手动授权码」粘贴回调地址。"
        case .manualCode:
            return "请先复制「自动授权」中的最新链接完成登录，再将浏览器地址栏完整 URL 粘贴到上方输入框。"
        case .refreshToken:
            return "Refresh Token 通常以 1// 开头，验证通过后将自动获取邮箱、订阅等级与 5h/7d 配额。"
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return mode == .autoOAuth ? 3 : 1
        default: return 1
        }
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 1 && mode != .autoOAuth { return 118 }
        return UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = AppleStyle.cardBackground

        switch indexPath.section {
        case 0:
            cell.selectionStyle = .none
            let control = indexPath.row == 0 ? modeSegment : clientSegment
            control.removeFromSuperview()
            control.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(control)
            NSLayoutConstraint.activate([
                control.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
                control.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
                control.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 14),
                control.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -14)
            ])

        case 1:
            if mode == .autoOAuth {
                switch indexPath.row {
                case 0:
                    cell.selectionStyle = .none
                    var cfg = UIListContentConfiguration.subtitleCell()
                    cfg.text = "回调监听状态"
                    cfg.secondaryText = statusText
                    cfg.secondaryTextProperties.color = .secondaryLabel
                    cfg.secondaryTextProperties.numberOfLines = 2
                    cell.contentConfiguration = cfg
                    if isListening {
                        let spinner = UIActivityIndicatorView(style: .medium)
                        spinner.startAnimating()
                        cell.accessoryView = spinner
                    }
                case 1:
                    var cfg = UIListContentConfiguration.cell()
                    cfg.text = "在默认浏览器中打开授权"
                    cfg.textProperties.color = .tintColor
                    cfg.image = UIImage(systemName: "safari")
                    cfg.imageProperties.tintColor = .tintColor
                    cell.contentConfiguration = cfg
                default:
                    var cfg = UIListContentConfiguration.subtitleCell()
                    cfg.text = "复制授权链接"
                    cfg.textProperties.color = .tintColor
                    cfg.secondaryText = generatedAuthURL?.absoluteString ?? "正在生成..."
                    cfg.secondaryTextProperties.color = .secondaryLabel
                    cfg.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle
                    cfg.image = UIImage(systemName: "doc.on.doc")
                    cfg.imageProperties.tintColor = .tintColor
                    cell.contentConfiguration = cfg
                }
            } else {
                cell.selectionStyle = .none
                inputTextView.removeFromSuperview()
                inputTextView.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(inputTextView)
                NSLayoutConstraint.activate([
                    inputTextView.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 4),
                    inputTextView.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -4),
                    inputTextView.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 14),
                    inputTextView.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -14)
                ])
            }

        default:
            cell.selectionStyle = .none
            tagsField.removeFromSuperview()
            tagsField.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(tagsField)
            NSLayoutConstraint.activate([
                tagsField.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
                tagsField.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
                tagsField.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                tagsField.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16)
            ])
        }

        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 && mode == .autoOAuth else { return }
        if indexPath.row == 1, let url = generatedAuthURL {
            coordinator.systemBridge.openURLInBrowser(url)
        } else if indexPath.row == 2, let text = generatedAuthURL?.absoluteString {
            UIPasteboard.general.string = text
            NotificationCenter.default.post(name: .antigravityShowToast, object: "已复制 OAuth 授权链接")
        }
    }

    // MARK: - Actions

    @objc private func modeChanged() {
        mode = Mode(rawValue: modeSegment.selectedSegmentIndex) ?? .autoOAuth
        updateRightBarButton()
        tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
    }

    @objc private func clientChanged() {
        selectedProfile = clientSegment.selectedSegmentIndex == 0 ? .standard : .enterpriseGcp
        startLocalOAuthSession()
    }

    @objc private func handleSubmit() {
        let rawInput = inputTextView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else {
            presentAlert(title: "输入不能为空", message: mode == .manualCode ? "请粘贴回调 URL 或授权码。" : "请粘贴 Refresh Token。")
            return
        }

        isSubmitting = true
        updateRightBarButton()
        let tags = parsedTags()
        let redirect = currentRedirectURI
        let profile = selectedProfile
        let currentMode = mode

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isSubmitting = false
                self.updateRightBarButton()
            }
            do {
                if currentMode == .manualCode {
                    _ = try await self.coordinator.completeOAuthCode(rawCodeOrURL: rawInput, redirectURI: redirect, profile: profile, tags: tags)
                } else {
                    _ = try await self.coordinator.addAccountWithRefreshToken(refreshToken: rawInput, profile: profile, tags: tags)
                }
                self.dismiss(animated: true)
            } catch {
                self.presentAlert(title: "添加账号失败", message: error.localizedDescription)
            }
        }
    }

    private func parsedTags() -> [String] {
        (tagsField.text ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func presentAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

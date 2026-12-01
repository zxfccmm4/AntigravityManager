import AntigravityCore
import UIKit

/// Apple System Settings + Health 风格的原生账号详情、5h/7d 双池明细、四宿主切换与硬件指纹管理页。
/// 采用差量比对刷新，后台配额轮询时绝不打断编辑或导致滚动跳动。
final class AccountDetailViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case overview
        case hostSwitch
        case metadata
        case fingerprint
        case models
        case maintenance

        var title: String? {
            switch self {
            case .overview: return "账号与 5h / 7d 双池配额"
            case .hostSwitch: return "四宿主快速切换"
            case .metadata: return "标签与调度优先级"
            case .fingerprint: return "硬件指纹隔离"
            case .models: return "全模型配额明细"
            case .maintenance: return "维护与安全操作"
            }
        }
    }

    private let coordinator: ManagerCoordinator
    private let accountId: String
    private var observerId: UUID?
    private var account: Account?
    private var deviceHistory: [DeviceProfileSnapshot] = []
    private var forceRestartOnSwitch = false

    private let tagsField = UITextField()
    private let prioritySlider = UISlider()
    private let priorityValueLabel = UILabel()

    init(coordinator: ManagerCoordinator, accountId: String) {
        self.coordinator = coordinator
        self.accountId = accountId
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let observerId {
            let coord = coordinator
            Task { @MainActor in coord.removeObserver(observerId) }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "账号详情"
        navigationItem.largeTitleDisplayMode = .never
        tableView.backgroundColor = AppleStyle.groupedBackground
        tableView.keyboardDismissMode = .interactive
        tableView.contentInset.bottom = 84
        AppleStyle.applyScrollEdgeEffects(to: tableView)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(handleRefreshSelf)
        )

        tagsField.placeholder = "标签，逗号分隔（例如 vip, claude）"
        tagsField.font = .preferredFont(forTextStyle: .body)
        tagsField.clearButtonMode = .whileEditing

        prioritySlider.minimumValue = 1
        prioritySlider.maximumValue = 100
        prioritySlider.addTarget(self, action: #selector(priorityChanged), for: .valueChanged)
        priorityValueLabel.font = AppleStyle.tabularFont(size: 14, weight: .semibold)
        priorityValueLabel.textColor = .secondaryLabel

        observerId = coordinator.addObserver { [weak self] snap in
            guard let self else { return }
            guard let found = snap.accounts.first(where: { $0.id == self.accountId }) else { return }
            let newHistory = self.coordinator.storage.loadDeviceHistory(accountId: found.id)
            let changed = (found != self.account) || (newHistory != self.deviceHistory)
            guard changed else { return }

            let isInitial = self.account == nil
            self.account = found
            self.deviceHistory = newHistory
            self.title = found.displayTitle
            if !self.tagsField.isFirstResponder {
                self.tagsField.text = found.tags.joined(separator: ", ")
            }
            if !self.prioritySlider.isTracking {
                self.prioritySlider.value = Float(found.priority)
                self.priorityValueLabel.text = "P\(found.priority)"
            }

            if isInitial {
                self.tableView.reloadData()
            } else {
                UIView.performWithoutAnimation {
                    let offset = self.tableView.contentOffset
                    self.tableView.reloadSections(IndexSet([Section.overview.rawValue, Section.fingerprint.rawValue, Section.models.rawValue, Section.maintenance.rawValue]), with: .none)
                    self.tableView.layoutIfNeeded()
                    self.tableView.contentOffset = offset
                }
            }
        }
    }

    // MARK: - Table Data Source

    override func numberOfSections(in tableView: UITableView) -> Int {
        account == nil ? 0 : Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section)?.title
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let acc = account, let sec = Section(rawValue: section) else { return 0 }
        switch sec {
        case .overview: return 3
        case .hostSwitch: return TargetHost.allCases.count + 1
        case .metadata: return 3
        case .fingerprint: return 3 + min(deviceHistory.count, 4)
        case .models: return max(1, acc.quota?.models.count ?? 0)
        case .maintenance: return 5
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let acc = account, let sec = Section(rawValue: indexPath.section) else { return UITableViewCell() }
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = AppleStyle.cardBackground

        switch sec {
        case .overview:
            cell.selectionStyle = .none
            if indexPath.row == 0 {
                let monogram = AccountMonogramView(size: 40)
                monogram.configure(email: acc.email, tier: acc.tier, restricted: acc.isRestricted)

                let emailLbl = UILabel()
                emailLbl.text = acc.email
                emailLbl.font = .preferredFont(forTextStyle: .headline)
                emailLbl.lineBreakMode = .byTruncatingMiddle

                let tierPill = NativeCapsuleBadge(text: acc.tier.rawValue, color: AppleStyle.tierColor(for: acc.tier))

                let topRow = UIStackView(arrangedSubviews: [emailLbl, tierPill, UIView()])
                topRow.axis = .horizontal
                topRow.spacing = 8
                topRow.alignment = .center

                let subLbl = UILabel()
                let project = acc.token.projectId ?? "默认 Project"
                let state = acc.restrictionReason ?? "状态正常"
                subLbl.text = "\(project) · \(state) · 同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))"
                subLbl.font = .preferredFont(forTextStyle: .caption1)
                subLbl.textColor = acc.isRestricted ? .systemRed : .secondaryLabel

                let textCol = UIStackView(arrangedSubviews: [topRow, subLbl])
                textCol.axis = .vertical
                textCol.spacing = 3

                let row = UIStackView(arrangedSubviews: [monogram, textCol])
                row.axis = .horizontal
                row.spacing = 12
                row.alignment = .center
                row.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(row)
                NSLayoutConstraint.activate([
                    row.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 12),
                    row.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -12),
                    row.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                    row.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16)
                ])
            } else {
                let isGemini = indexPath.row == 1
                let panel = DualWindowQuotaCardView(compact: false)
                let empty = DualPoolWindowSnapshot()
                panel.configure(
                    poolName: isGemini ? "Gemini 配额池" : "Claude 配额池",
                    symbol: isGemini ? "sparkles" : "brain.head.profile",
                    tint: isGemini ? AppleStyle.geminiTint : AppleStyle.claudeTint,
                    snapshot: acc.quota?.dualPoolSnapshot(for: isGemini ? .gemini : .claude) ?? empty,
                    animated: false
                )
                panel.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(panel)
                NSLayoutConstraint.activate([
                    panel.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
                    panel.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
                    panel.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 14),
                    panel.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -14)
                ])
            }

        case .hostSwitch:
            if indexPath.row < TargetHost.allCases.count {
                let host = TargetHost.allCases[indexPath.row]
                configureIconRow(
                    cell,
                    symbol: host.symbolName,
                    iconBg: host == .all ? .systemBlue : .systemIndigo,
                    title: "切换至 \(host.fullTitle)",
                    subtitle: nil,
                    titleColor: host == .all ? .tintColor : .label
                )
                cell.accessoryType = .disclosureIndicator
            } else {
                cell.selectionStyle = .none
                configureIconRow(
                    cell,
                    symbol: "power",
                    iconBg: .systemOrange,
                    title: "强制完整重启宿主",
                    subtitle: "关闭时优先仅重启 language_server 实现无感热切"
                )
                let sw = UISwitch()
                sw.isOn = forceRestartOnSwitch
                sw.addAction(UIAction { [weak self] a in
                    self?.forceRestartOnSwitch = (a.sender as? UISwitch)?.isOn ?? false
                }, for: .valueChanged)
                cell.accessoryView = sw
            }

        case .metadata:
            if indexPath.row == 0 {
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
            } else if indexPath.row == 1 {
                cell.selectionStyle = .none
                prioritySlider.removeFromSuperview()
                priorityValueLabel.removeFromSuperview()
                let lbl = UILabel()
                lbl.text = "调度优先级"
                lbl.font = .preferredFont(forTextStyle: .body)
                let stack = UIStackView(arrangedSubviews: [lbl, prioritySlider, priorityValueLabel])
                stack.axis = .horizontal
                stack.spacing = 12
                stack.alignment = .center
                stack.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(stack)
                NSLayoutConstraint.activate([
                    stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
                    stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
                    stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                    stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16)
                ])
            } else {
                var cfg = UIListContentConfiguration.cell()
                cfg.text = "保存标签与优先级"
                cfg.textProperties.color = .tintColor
                cfg.textProperties.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
                cfg.textProperties.alignment = .center
                cell.contentConfiguration = cfg
            }

        case .fingerprint:
            if indexPath.row == 0 {
                cell.selectionStyle = .none
                var cfg = UIListContentConfiguration.subtitleCell()
                cfg.text = "当前绑定硬件指纹"
                if let fp = acc.deviceProfile {
                    cfg.secondaryText = "machine_id: \(fp.machineId)\ndev_device_id: \(fp.devDeviceId)\nsqm_id: \(fp.sqmId)"
                } else {
                    cfg.secondaryText = "尚未绑定独立设备指纹"
                }
                cfg.secondaryTextProperties.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                cfg.secondaryTextProperties.color = .secondaryLabel
                cfg.secondaryTextProperties.numberOfLines = 0
                cell.contentConfiguration = cfg
            } else if indexPath.row == 1 {
                configureIconRow(cell, symbol: "cpu", iconBg: .systemBlue, title: "生成并绑定全新独立指纹", subtitle: nil, titleColor: .tintColor)
            } else if indexPath.row == 2 {
                configureIconRow(cell, symbol: "arrow.uturn.backward", iconBg: .systemOrange, title: "恢复主机原始指纹（App / IDE）", subtitle: nil, titleColor: .systemOrange)
            } else {
                let snap = deviceHistory[indexPath.row - 3]
                var cfg = UIListContentConfiguration.subtitleCell()
                cfg.text = "历史快照：\(snap.label)"
                cfg.secondaryText = "\(snap.profile.devDeviceId.prefix(16))… · \(AppFormatters.relativeDate(timestamp: snap.createdAt))"
                cfg.secondaryTextProperties.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                cfg.secondaryTextProperties.color = .secondaryLabel
                cell.contentConfiguration = cfg
                cell.accessoryType = .disclosureIndicator
            }

        case .models:
            cell.selectionStyle = .none
            let models = acc.quota?.models ?? []
            if models.isEmpty {
                var cfg = UIListContentConfiguration.cell()
                cfg.text = "暂无模型明细（点击右上角刷新）"
                cfg.textProperties.color = .secondaryLabel
                cell.contentConfiguration = cfg
            } else {
                let m = models[indexPath.row]
                let nameLbl = UILabel()
                nameLbl.text = m.displayName ?? m.name
                nameLbl.font = .monospacedSystemFont(ofSize: 12.5, weight: .semibold)
                nameLbl.lineBreakMode = .byTruncatingMiddle

                let pctLbl = UILabel()
                let cd = AppFormatters.countdown(fromISO: m.resetTime).map { " · \($0)" } ?? ""
                pctLbl.text = "\(Int(m.percentage.rounded()))%\(cd)"
                pctLbl.font = AppleStyle.tabularFont(size: 12.5, weight: .bold)
                pctLbl.textColor = AppleStyle.quotaColor(for: m.percentage)
                pctLbl.setContentCompressionResistancePriority(.required, for: .horizontal)

                let top = UIStackView(arrangedSubviews: [nameLbl, UIView(), pctLbl])
                top.axis = .horizontal
                top.spacing = 8
                top.alignment = .center

                let bar = SmoothCapsuleProgressBar(height: 5)
                bar.setProgress(CGFloat(m.percentage / 100.0), tint: AppleStyle.quotaColor(for: m.percentage), animated: false)

                let col = UIStackView(arrangedSubviews: [top, bar])
                col.axis = .vertical
                col.spacing = 6
                col.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(col)
                NSLayoutConstraint.activate([
                    col.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
                    col.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
                    col.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                    col.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16)
                ])
            }

        case .maintenance:
            switch indexPath.row {
            case 0:
                configureIconRow(cell, symbol: "arrow.clockwise", iconBg: .systemBlue, title: "刷新当前账号配额", subtitle: nil, titleColor: .tintColor)
            case 1:
                configureIconRow(cell, symbol: "shield.lefthalf.filled", iconBg: .systemOrange, title: "运行数据面封禁探针", subtitle: nil)
            case 2:
                configureIconRow(cell, symbol: "lock.open", iconBg: .systemGreen, title: "解除 403 / 验证锁定", subtitle: nil)
            case 3:
                configureIconRow(cell, symbol: acc.disabled ? "checkmark.circle" : "pause.circle", iconBg: .systemIndigo, title: acc.disabled ? "重新启用账号" : "暂停/禁用账号", subtitle: nil)
            default:
                configureIconRow(cell, symbol: "trash", iconBg: .systemRed, title: "删除此账号", subtitle: nil, titleColor: .systemRed)
            }
        }

        return cell
    }

    private func configureIconRow(
        _ cell: UITableViewCell,
        symbol: String,
        iconBg: UIColor,
        title: String,
        subtitle: String?,
        titleColor: UIColor = .label
    ) {
        let iconTile = SettingsIconView(symbolName: symbol, backgroundColor: iconBg, size: 28)
        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .preferredFont(forTextStyle: .body)
        titleLbl.textColor = titleColor

        let textCol: UIView
        if let subtitle, !subtitle.isEmpty {
            let subLbl = UILabel()
            subLbl.text = subtitle
            subLbl.font = .preferredFont(forTextStyle: .caption1)
            subLbl.textColor = .secondaryLabel
            subLbl.numberOfLines = 2
            let col = UIStackView(arrangedSubviews: [titleLbl, subLbl])
            col.axis = .vertical
            col.spacing = 2
            textCol = col
        } else {
            textCol = titleLbl
        }

        let row = UIStackView(arrangedSubviews: [iconTile, textCol])
        row.axis = .horizontal
        row.spacing = 12
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 9),
            row.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -9),
            row.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16)
        ])
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let acc = account, let sec = Section(rawValue: indexPath.section) else { return }

        switch sec {
        case .hostSwitch:
            guard indexPath.row < TargetHost.allCases.count else { return }
            let host = TargetHost.allCases[indexPath.row]
            let force = forceRestartOnSwitch
            Task { @MainActor in
                do {
                    try await coordinator.switchAccount(id: acc.id, target: host, forceRestart: force)
                } catch {
                    NotificationCenter.default.post(name: .antigravityShowToast, object: error.localizedDescription)
                }
            }

        case .metadata where indexPath.row == 2:
            var updated = acc
            updated.tags = (tagsField.text ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            updated.priority = Int(prioritySlider.value.rounded())
            try? coordinator.updateAccount(updated)
            NotificationCenter.default.post(name: .antigravityShowToast, object: "已保存标签与优先级")

        case .fingerprint:
            if indexPath.row == 1 {
                let profile = DeviceFingerprintManager.generateProfile()
                _ = try? coordinator.bindNewDeviceProfile(accountId: acc.id, profile: profile, label: "Generated")
            } else if indexPath.row == 2 {
                let sheet = UIAlertController(title: "恢复主机原始指纹", message: nil, preferredStyle: .actionSheet)
                for h in [TargetHost.app, TargetHost.ide] {
                    sheet.addAction(UIAlertAction(title: h.fullTitle, style: .default) { [weak self] _ in
                        do {
                            try self?.coordinator.restoreOriginalHostDevice(for: h)
                        } catch {
                            NotificationCenter.default.post(name: .antigravityShowToast, object: error.localizedDescription)
                        }
                    })
                }
                sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
                sheet.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
                present(sheet, animated: true)
            } else if indexPath.row >= 3 {
                let snap = deviceHistory[indexPath.row - 3]
                _ = try? coordinator.bindNewDeviceProfile(accountId: acc.id, profile: snap.profile, label: "Restored")
            }

        case .maintenance:
            switch indexPath.row {
            case 0: handleRefreshSelf()
            case 1: Task { @MainActor in _ = try? await coordinator.probeBan(accountId: acc.id) }
            case 2: try? coordinator.unblockAccount(id: acc.id)
            case 3: try? coordinator.setAccountDisabled(id: acc.id, disabled: !acc.disabled)
            default: confirmDelete()
            }

        default:
            break
        }
    }

    @objc private func handleRefreshSelf() {
        Task { @MainActor in
            _ = try? await coordinator.refreshQuota(accountId: accountId)
        }
    }

    @objc private func priorityChanged() {
        priorityValueLabel.text = "P\(Int(prioritySlider.value.rounded()))"
    }

    private func confirmDelete() {
        let alert = UIAlertController(title: "确认删除账号？", message: "仅从本应用独立目录移除此账号记录。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            try? self.coordinator.deleteAccounts(ids: [self.accountId])
            self.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }
}

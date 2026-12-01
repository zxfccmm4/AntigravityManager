import AntigravityCore
import UIKit
import UniformTypeIdentifiers

/// Apple macOS 系统设置风格的原生 `UITableView(style: .insetGrouped)` 设置与诊断页。
/// 仅在 `config` 实际变更时局部刷新，彻底杜绝配额刷新期间的表格跳动。
final class SettingsViewController: UITableViewController, UIDocumentPickerDelegate {
    private enum Section: Int, CaseIterable {
        case appearanceAndDaemon
        case hostPaths
        case storage
        case doctor

        var title: String {
            switch self {
            case .appearanceAndDaemon: return "外观与后台守护"
            case .hostPaths: return "四宿主路径覆盖"
            case .storage: return "独立数据与备份"
            case .doctor: return "系统诊断 (Doctor)"
            }
        }
    }

    private let coordinator: ManagerCoordinator
    private var observerId: UUID?
    private var config: AppConfig
    private var diagnostics: [DiagnosticCheckItem] = []

    init(coordinator: ManagerCoordinator) {
        self.coordinator = coordinator
        self.config = coordinator.config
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
        title = "设置与诊断"
        tableView.backgroundColor = AppleStyle.groupedBackground
        tableView.contentInset.bottom = 84
        AppleStyle.applyScrollEdgeEffects(to: tableView)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "重新诊断",
            style: .plain,
            target: self,
            action: #selector(runDoctor)
        )

        observerId = coordinator.addObserver { [weak self] snap in
            guard let self else { return }
            guard snap.config != self.config else { return }
            self.config = snap.config
            UIView.performWithoutAnimation {
                self.tableView.reloadSections(IndexSet([Section.appearanceAndDaemon.rawValue, Section.hostPaths.rawValue]), with: .none)
            }
        }
        runDoctor()
    }

    @objc private func runDoctor() {
        diagnostics = coordinator.runDiagnostics()
        tableView.reloadSections(IndexSet(integer: Section.doctor.rawValue), with: .automatic)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section)?.title
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .appearanceAndDaemon: return 6
        case .hostPaths: return 4
        case .storage: return 4
        case .doctor: return max(1, diagnostics.count)
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = AppleStyle.cardBackground

        switch Section(rawValue: indexPath.section)! {
        case .appearanceAndDaemon:
            configureDaemonCell(cell, row: indexPath.row)
        case .hostPaths:
            configureHostPathCell(cell, row: indexPath.row)
        case .storage:
            configureStorageCell(cell, row: indexPath.row)
        case .doctor:
            configureDoctorCell(cell, row: indexPath.row)
        }
        return cell
    }

    private func buildIconRow(
        in cell: UITableViewCell,
        symbol: String,
        iconBg: UIColor,
        title: String,
        subtitle: String?,
        titleColor: UIColor = .label
    ) {
        let tile = SettingsIconView(symbolName: symbol, backgroundColor: iconBg, size: 28)
        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .preferredFont(forTextStyle: .body)
        titleLbl.textColor = titleColor

        let textView: UIView
        if let subtitle, !subtitle.isEmpty {
            let subLbl = UILabel()
            subLbl.text = subtitle
            subLbl.font = .preferredFont(forTextStyle: .caption1)
            subLbl.textColor = .secondaryLabel
            subLbl.numberOfLines = 0
            let col = UIStackView(arrangedSubviews: [titleLbl, subLbl])
            col.axis = .vertical
            col.spacing = 2
            textView = col
        } else {
            textView = titleLbl
        }

        let row = UIStackView(arrangedSubviews: [tile, textView])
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

    private func configureDaemonCell(_ cell: UITableViewCell, row: Int) {
        cell.selectionStyle = .none
        switch row {
        case 0:
            buildIconRow(in: cell, symbol: "circle.lefthalf.filled", iconBg: .systemIndigo, title: "外观主题", subtitle: "跟随系统或手动固定浅色/深色外观")
            cell.accessoryView = makePopUpButton(
                options: AppThemeMode.allCases.map { ($0.displayName, $0 == config.theme) }
            ) { [weak self] idx in
                try? self?.coordinator.updateConfig { $0.theme = AppThemeMode.allCases[idx] }
            }

        case 1:
            buildIconRow(in: cell, symbol: "menubar.rectangle", iconBg: .systemBlue, title: "macOS 菜单栏常驻一键切号", subtitle: "在系统菜单栏常驻显示 5h/7d 余量，支持左键面板与右键极速切号")
            cell.accessoryView = makeSwitch(isOn: config.menuBarEnabled) { [weak self] on in
                try? self?.coordinator.updateConfig { $0.menuBarEnabled = on }
            }

        case 2:
            buildIconRow(in: cell, symbol: "arrow.triangle.2.circlepath", iconBg: .systemGreen, title: "后台定时刷新配额", subtitle: "按设定间隔静默批量更新双池余量与重置倒计时")
            cell.accessoryView = makeSwitch(isOn: config.quotaPollingEnabled) { [weak self] on in
                try? self?.coordinator.updateConfig { $0.quotaPollingEnabled = on }
            }

        case 3:
            buildIconRow(in: cell, symbol: "timer", iconBg: .systemOrange, title: "轮询刷新间隔", subtitle: "控制后台定时轮询频率")
            let intervals = [5, 10, 15, 30, 60]
            cell.accessoryView = makePopUpButton(
                options: intervals.map { ("\($0) 分钟", $0 == config.quotaPollingIntervalMinutes) }
            ) { [weak self] idx in
                try? self?.coordinator.updateConfig { $0.quotaPollingIntervalMinutes = intervals[idx] }
            }

        case 4:
            buildIconRow(in: cell, symbol: "sunrise.fill", iconBg: .systemYellow, title: "启动时自动刷新配额", subtitle: "打开应用后静默批量拉取最新配额")
            cell.accessoryView = makeSwitch(isOn: config.startupRefresh) { [weak self] on in
                try? self?.coordinator.updateConfig { $0.startupRefresh = on }
            }

        default:
            buildIconRow(in: cell, symbol: "power", iconBg: .systemRed, title: "切号默认强制完整重启宿主", subtitle: "关闭时优先仅重启 language_server 子进程实现热切")
            cell.accessoryView = makeSwitch(isOn: config.forceRestartOnSwitch) { [weak self] on in
                try? self?.coordinator.updateConfig { $0.forceRestartOnSwitch = on }
            }
        }
    }

    private func configureHostPathCell(_ cell: UITableViewCell, row: Int) {
        let rows: [(String, String, UIColor, String?)] = [
            ("Antigravity App globalStorage", "macwindow", .systemBlue, config.customPaths.appStorageDir),
            ("Antigravity IDE globalStorage", "chevron.left.forwardslash.chevron.right", .systemIndigo, config.customPaths.ideStorageDir),
            ("ACP Plugin 目录", "puzzlepiece.extension", .systemTeal, config.customPaths.acpDir),
            ("重置为自动探测", "arrow.counterclockwise", .systemRed, nil)
        ]
        let (title, sym, color, val) = rows[row]
        if row == 3 {
            buildIconRow(in: cell, symbol: sym, iconBg: color, title: title, subtitle: "清除所有手动路径覆盖", titleColor: .systemRed)
        } else {
            let sub = (val?.isEmpty == false) ? val : "自动探测"
            buildIconRow(in: cell, symbol: sym, iconBg: color, title: title, subtitle: sub)
            cell.accessoryType = .disclosureIndicator
        }
    }

    private func configureStorageCell(_ cell: UITableViewCell, row: Int) {
        switch row {
        case 0:
            buildIconRow(
                in: cell,
                symbol: "folder.fill",
                iconBg: .systemBlue,
                title: "独立数据目录（在访达中显示）",
                subtitle: "\(coordinator.storage.baseURL.path) · \(AppFormatters.formatBytes(coordinator.storage.storageFootprintBytes()))"
            )
            cell.accessoryType = .disclosureIndicator
        case 1:
            buildIconRow(in: cell, symbol: "square.and.arrow.up", iconBg: .systemGreen, title: "导出便携式 JSON 备份", subtitle: "保存全部账号凭据、标签与指纹快照")
            cell.accessoryType = .disclosureIndicator
        case 2:
            buildIconRow(in: cell, symbol: "square.and.arrow.down", iconBg: .systemTeal, title: "导入 JSON 备份", subtitle: "兼容导入本应用及原版 Antigravity-Manager 备份")
            cell.accessoryType = .disclosureIndicator
        default:
            cell.selectionStyle = .none
            var cfg = UIListContentConfiguration.subtitleCell()
            cfg.text = "Antigravity Manager (Native Swift + UIKit)"
            cfg.secondaryText = "v1.0.0 · macOS 26 Liquid Glass · 独立存储目录"
            cfg.secondaryTextProperties.color = .secondaryLabel
            cfg.image = AppleStyle.brandMarkImage ?? UIImage(systemName: "info.circle")
            cfg.imageProperties.maximumSize = CGSize(width: 28, height: 28)
            cell.contentConfiguration = cfg
        }
    }

    private func configureDoctorCell(_ cell: UITableViewCell, row: Int) {
        cell.selectionStyle = .none
        guard row < diagnostics.count else {
            var cfg = UIListContentConfiguration.cell()
            cfg.text = "正在诊断..."
            cell.contentConfiguration = cfg
            return
        }
        let item = diagnostics[row]
        let (sym, color): (String, UIColor) = {
            switch item.severity {
            case .ok: return ("checkmark", .systemGreen)
            case .warning: return ("exclamationmark", .systemOrange)
            case .error: return ("xmark", .systemRed)
            }
        }()
        buildIconRow(in: cell, symbol: sym, iconBg: color, title: item.title, subtitle: item.detail)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .hostPaths:
            switch indexPath.row {
            case 0: promptPath(title: "Antigravity App globalStorage 路径", current: config.customPaths.appStorageDir) { [weak self] s in
                try? self?.coordinator.updateConfig { $0.customPaths.appStorageDir = s.isEmpty ? nil : s }
            }
            case 1: promptPath(title: "Antigravity IDE globalStorage 路径", current: config.customPaths.ideStorageDir) { [weak self] s in
                try? self?.coordinator.updateConfig { $0.customPaths.ideStorageDir = s.isEmpty ? nil : s }
            }
            case 2: promptPath(title: "ACP Plugin 路径", current: config.customPaths.acpDir) { [weak self] s in
                try? self?.coordinator.updateConfig { $0.customPaths.acpDir = s.isEmpty ? nil : s }
            }
            default:
                try? coordinator.updateConfig { $0.customPaths = CustomHostPaths() }
                runDoctor()
            }

        case .storage:
            if indexPath.row == 0 {
                coordinator.systemBridge.openFolderInFinder(coordinator.storage.baseURL.path)
            } else if indexPath.row == 1 {
                if let data = try? coordinator.exportBackup() {
                    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity-accounts-backup.json")
                    try? data.write(to: tmp, options: .atomic)
                    present(UIDocumentPickerViewController(forExporting: [tmp], asCopy: true), animated: true)
                }
            } else if indexPath.row == 2 {
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json])
                picker.delegate = self
                present(picker, animated: true)
            }

        default:
            break
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) {
            _ = try? coordinator.importBackup(data: data, overwriteExisting: true)
        }
    }

    private func makeSwitch(isOn: Bool, onChange: @escaping (Bool) -> Void) -> UISwitch {
        let sw = UISwitch()
        sw.isOn = isOn
        sw.addAction(UIAction { a in
            if let s = a.sender as? UISwitch { onChange(s.isOn) }
        }, for: .valueChanged)
        return sw
    }

    private func makePopUpButton(options: [(String, Bool)], onSelect: @escaping (Int) -> Void) -> UIButton {
        var cfg = UIButton.Configuration.plain()
        cfg.indicator = .popup
        cfg.buttonSize = .small
        let btn = UIButton(configuration: cfg)
        btn.showsMenuAsPrimaryAction = true
        btn.changesSelectionAsPrimaryAction = true
        btn.menu = UIMenu(children: options.enumerated().map { idx, item in
            UIAction(title: item.0, state: item.1 ? .on : .off) { _ in onSelect(idx) }
        })
        btn.sizeToFit()
        return btn
    }

    private func promptPath(title: String, current: String?, onSave: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = current
            tf.placeholder = "留空则自动探测"
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in
            onSave(alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        })
        present(alert, animated: true)
    }
}

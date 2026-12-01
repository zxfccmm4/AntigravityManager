import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let isStandaloneWindow: Bool

    var body: some View {
        @Bindable var bindableStore = store

        ZStack {
            if isStandaloneWindow {
                PrecisionCanvasBackdrop()
            }

            VStack(spacing: 0) {
                HStack {
                    PrecisionSegmentedControl(
                        options: SettingsTab.allCases,
                        selection: $bindableStore.selectedSettingsTab,
                        title: \.rawValue,
                        symbol: \.symbolName,
                        compact: false
                    )

                    Spacer()

                    if store.selectedSettingsTab == .diagnostics {
                        Button {
                            Task { await store.runDiagnostics() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11))
                                    .symbolEffect(.rotate, isActive: store.isRunningDiagnostics)
                                Text("重新诊断")
                            }
                        }
                        .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
                        .disabled(store.isRunningDiagnostics)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)

                HairlineDivider()

                Group {
                    switch store.selectedSettingsTab {
                    case .general:
                        generalForm
                    case .diagnostics:
                        diagnosticsForm
                    case .about:
                        AboutSettingsView()
                    }
                }
                .id(store.selectedSettingsTab)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.14), value: store.selectedSettingsTab)
            }
        }
        .navigationTitle("设置与诊断")
        .task(id: store.selectedSettingsTab) {
            if store.selectedSettingsTab == .diagnostics && store.diagnostics.isEmpty {
                await store.runDiagnostics()
            }
        }
    }

    // MARK: - Tab 1: General & Storage

    private var generalForm: some View {
        Form {
            appearanceAndDaemonSection
            hostPathsSection
            storageAndBackupSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Tab 2: System Doctor

    private var diagnosticsForm: some View {
        Form {
            Section("系统诊断 (Doctor)") {
                if store.diagnostics.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在运行系统诊断…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(store.diagnostics) { item in
                        let (sym, color): (String, Color) = {
                            switch item.severity {
                            case .ok: return ("checkmark.circle.fill", AppleTokens.healthy)
                            case .warning: return ("exclamationmark.triangle.fill", AppleTokens.warning)
                            case .error: return ("xmark.circle.fill", AppleTokens.critical)
                            }
                        }()
                        HStack(spacing: 11) {
                            Image(systemName: sym)
                                .font(.system(size: 14))
                                .foregroundStyle(color)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: .medium))
                                Text(item.detail)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Sections

    private var appearanceAndDaemonSection: some View {
        Section("外观与后台守护") {
            Picker(selection: Binding(
                get: { store.config.theme },
                set: { val in store.updateConfig { $0.theme = val } }
            )) {
                ForEach(AppThemeMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            } label: {
                settingsRowLabel(symbol: "circle.lefthalf.filled", title: "外观主题", subtitle: "跟随系统或手动固定浅色 / 深色模式")
            }

            Toggle(isOn: Binding(
                get: { store.config.menuBarEnabled },
                set: { val in store.updateConfig { $0.menuBarEnabled = val } }
            )) {
                settingsRowLabel(symbol: "menubar.rectangle", title: "macOS 菜单栏常驻一键切号", subtitle: "状态栏实时显示 5h/7d 余量，支持左键面板与右键极速切号")
            }

            Toggle(isOn: Binding(
                get: { store.config.quotaPollingEnabled },
                set: { val in store.updateConfig { $0.quotaPollingEnabled = val } }
            )) {
                settingsRowLabel(symbol: "arrow.triangle.2.circlepath", title: "后台定时刷新配额", subtitle: "按设定间隔静默批量更新双池余量与重置倒计时")
            }

            Picker(selection: Binding(
                get: { store.config.quotaPollingIntervalMinutes },
                set: { val in store.updateConfig { $0.quotaPollingIntervalMinutes = val } }
            )) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { mins in
                    Text("\(mins) 分钟").tag(mins)
                }
            } label: {
                settingsRowLabel(symbol: "timer", title: "轮询刷新间隔", subtitle: "控制后台定时轮询频率")
            }
            .disabled(!store.config.quotaPollingEnabled)

            Toggle(isOn: Binding(
                get: { store.config.startupRefresh },
                set: { val in store.updateConfig { $0.startupRefresh = val } }
            )) {
                settingsRowLabel(symbol: "sunrise", title: "启动时自动刷新配额", subtitle: "打开应用后静默批量拉取最新配额")
            }

            Toggle(isOn: Binding(
                get: { store.config.forceRestartOnSwitch },
                set: { val in store.updateConfig { $0.forceRestartOnSwitch = val } }
            )) {
                settingsRowLabel(symbol: "power", title: "切号默认强制完整重启宿主", subtitle: "关闭时优先仅重启 language_server 子进程实现热切")
            }
        }
    }

    private var hostPathsSection: some View {
        Section("四宿主路径覆盖") {
            hostPathRow(
                host: .app,
                title: "Antigravity App globalStorage",
                currentPath: store.config.customPaths.appStorageDir
            ) { picked in
                store.updateConfig { $0.customPaths.appStorageDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            hostPathRow(
                host: .ide,
                title: "Antigravity IDE globalStorage",
                currentPath: store.config.customPaths.ideStorageDir
            ) { picked in
                store.updateConfig { $0.customPaths.ideStorageDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            hostPathRow(
                host: .plugin,
                title: "VS Code / Cursor ACP 目录",
                currentPath: store.config.customPaths.acpDir
            ) { picked in
                store.updateConfig { $0.customPaths.acpDir = picked }
                Task { await store.reloadLocalState(); await store.runDiagnostics() }
            }

            HStack {
                settingsRowLabel(symbol: "arrow.counterclockwise", title: "重置为自动探测", subtitle: "清除所有手动路径覆盖")
                Spacer()
                Button("重置", role: .destructive) {
                    store.updateConfig { $0.customPaths = CustomHostPaths() }
                    Task {
                        await store.reloadLocalState()
                        await store.runDiagnostics()
                    }
                }
                .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
            }
        }
    }

    private func hostPathRow(
        host: TargetHost,
        title: String,
        currentPath: String?,
        onUpdate: @escaping (String?) -> Void
    ) -> some View {
        HStack(spacing: 11) {
            HostAppIconView(host: host, size: 22, showShadow: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                Text((currentPath?.isEmpty == false) ? currentPath! : "自动探测")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("选择目录…") {
                if let selected = chooseDirectoryPanel(title: title, initialPath: currentPath) {
                    onUpdate(selected)
                }
            }
            .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
        }
    }

    private var storageAndBackupSection: some View {
        Section("独立数据与备份") {
            HStack(spacing: 11) {
                UtilityAppIconView(kind: .finder, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("独立数据目录")
                        .font(.system(size: 13))
                    Text("\(store.services.store.baseURL.path) · \(AppFormatters.formatBytes(store.storageFootprintBytes))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("在访达中显示") {
                    store.revealDataDirectoryInFinder()
                }
                .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
            }

            HStack {
                settingsRowLabel(
                    symbol: "square.and.arrow.up",
                    title: "导出便携式 JSON 备份",
                    subtitle: "保存全部账号凭据、标签与指纹快照"
                )
                Spacer()
                Button("导出…") {
                    exportBackupPanel()
                }
                .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
            }

            HStack {
                settingsRowLabel(
                    symbol: "square.and.arrow.down",
                    title: "导入 JSON 备份",
                    subtitle: "兼容导入本应用及原版 Antigravity-Manager 备份"
                )
                Spacer()
                Button("导入…") {
                    importBackupPanel()
                }
                .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
            }
        }
    }

    // MARK: - Helpers

    private func settingsRowLabel(symbol: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
    }

    private func chooseDirectoryPanel(title: String, initialPath: String?) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let initialPath, !initialPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: initialPath, isDirectory: true)
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func exportBackupPanel() {
        Task {
            do {
                let data = try await store.exportBackupData()
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = "antigravity-accounts-backup.json"
                panel.title = "导出便携式 JSON 备份"
                if panel.runModal() == .OK, let url = panel.url {
                    try data.write(to: url, options: .atomic)
                    store.showToast("已导出账号备份", symbol: "square.and.arrow.up.fill", tone: .success)
                }
            } catch {
                store.showToast("导出失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
            }
        }
    }

    private func importBackupPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = "导入 JSON 备份（兼容原版）"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                if let data = try? Data(contentsOf: url) {
                    await store.importBackupData(data, overwriteExisting: true)
                }
            }
        }
    }
}

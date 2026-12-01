import AntigravityCore
import SwiftUI

struct AccountDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let accountId: String

    @State private var tagsText: String = ""
    @State private var priorityValue: Double = 50
    @State private var forceRestartOnSwitch: Bool = false
    @State private var deviceHistory: [DeviceProfileSnapshot] = []
    @State private var isDeleteAlertPresented = false
    @State private var hasLoadedEditor = false

    private var account: Account? {
        store.account(by: accountId)
    }

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(accountId)
    }

    var body: some View {
        ZStack {
            AmbientLiquidBackdrop()

            Group {
                if let acc = account {
                    Form {
                        overviewSection(acc)
                        hostSwitchSection(acc)
                        metadataSection(acc)
                        fingerprintSection(acc)
                        modelsSection(acc)
                        maintenanceSection(acc)
                    }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                    .navigationTitle(acc.displayTitle)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                Task { await store.refreshQuota(accountId: acc.id) }
                            } label: {
                                Label("刷新配额", systemImage: "arrow.clockwise")
                                    .symbolEffect(.rotate, isActive: isRefreshing)
                            }
                            .disabled(isRefreshing)
                        }
                    }
                    .alert("确认删除账号？", isPresented: $isDeleteAlertPresented) {
                        Button("取消", role: .cancel) {}
                        Button("删除", role: .destructive) {
                            Task {
                                await store.deleteAccounts(ids: [acc.id])
                                dismiss()
                            }
                        }
                    } message: {
                        Text("仅从本应用独立目录移除此账号记录，不影响远程 Google 账号。")
                    }
                    .task(id: acc.id) {
                        if !hasLoadedEditor {
                            hasLoadedEditor = true
                            tagsText = acc.tags.joined(separator: ", ")
                            priorityValue = Double(acc.priority)
                            forceRestartOnSwitch = store.config.forceRestartOnSwitch
                        }
                        deviceHistory = await store.loadDeviceHistory(accountId: acc.id)
                    }
                } else {
                    ContentUnavailableView(
                        "未找到账号",
                        systemImage: "person.slash",
                        description: Text("该账号可能已被移除。")
                    )
                }
            }
        }
    }

    // MARK: - Sections

    private func overviewSection(_ acc: Account) -> some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = acc.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = acc.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return Section("账号与 5h / 7d 双池配额") {
            HStack(spacing: 14) {
                DualRingQuotaGauge(
                    geminiPercent: gSnap.effectivePercent,
                    claudePercent: cSnap.effectivePercent,
                    size: 58
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(acc.email)
                            .font(.headline)
                            .textSelection(.enabled)
                        SemanticCapsuleBadge(text: acc.tier.rawValue, color: AppleTokens.tierColor(for: acc.tier))
                    }
                    let project = acc.token.projectId ?? "默认 Project"
                    let state = acc.restrictionReason ?? "状态正常"
                    Text("\(project) · \(state) · 同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))")
                        .font(.caption)
                        .foregroundStyle(acc.isRestricted ? .red : .secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)

            DualWindowQuotaView(
                pool: .gemini,
                poolName: "Gemini 配额池",
                tint: AppleTokens.geminiTint,
                snapshot: gSnap,
                compact: false
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))

            DualWindowQuotaView(
                pool: .claude,
                poolName: "Claude 配额池",
                tint: AppleTokens.claudeTint,
                snapshot: cSnap,
                compact: false
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
        }
    }

    private func hostSwitchSection(_ acc: Account) -> some View {
        Section("四宿主快速切换") {
            ForEach(TargetHost.allCases) { host in
                Button {
                    Task {
                        await store.switchAccount(id: acc.id, target: host, forceRestart: forceRestartOnSwitch)
                    }
                } label: {
                    HStack(spacing: 12) {
                        HostAppIconView(host: host, size: 28, showShadow: true)
                        Text("切换至 \(host.fullTitle)")
                            .font(.body.weight(host == .all ? .semibold : .regular))
                            .foregroundStyle(host == .all ? Color.accentColor : Color.primary)
                        Spacer()
                        Image(systemName: "bolt.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.switchingHost != nil)
            }

            Toggle(isOn: $forceRestartOnSwitch) {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: "power", tint: .orange, size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("强制完整重启宿主")
                        Text("关闭时优先仅重启 language_server 实现无感热切")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func metadataSection(_ acc: Account) -> some View {
        Section("标签与调度优先级") {
            TextField("标签（逗号分隔，如 vip, claude）", text: $tagsText)

            HStack(spacing: 12) {
                Text("调度优先级")
                Slider(value: $priorityValue, in: 1...100, step: 1)
                Text("P\(Int(priorityValue.rounded()))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }

            HStack {
                Spacer()
                Button("保存标签与优先级") {
                    var updated = acc
                    updated.tags = tagsText
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    updated.priority = Int(priorityValue.rounded())
                    Task {
                        await store.updateAccount(updated)
                    }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
            }
        }
    }

    private func fingerprintSection(_ acc: Account) -> some View {
        Section("硬件指纹隔离") {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前绑定硬件指纹")
                    .font(.subheadline.weight(.medium))
                if let fp = acc.deviceProfile {
                    Text("machine_id: \(fp.machineId)\ndev_device_id: \(fp.devDeviceId)\nsqm_id: \(fp.sqmId)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else {
                    Text("尚未绑定独立设备指纹")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)

            HStack(spacing: 10) {
                Button {
                    let profile = DeviceFingerprintGenerator.generateProfile()
                    Task {
                        deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: profile, label: "Generated")
                    }
                } label: {
                    Label("生成并绑定新指纹", systemImage: "cpu")
                }
                .buttonStyle(.glass)
                .controlSize(.small)

                Menu {
                    ForEach([TargetHost.app, .ide]) { host in
                        Button("恢复 \(host.fullTitle) 原始指纹") {
                            Task { await store.restoreOriginalHostDevice(for: host) }
                        }
                    }
                } label: {
                    Label("恢复主机原始指纹", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }

            ForEach(deviceHistory.prefix(4)) { snap in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("历史快照：\(snap.label)")
                            .font(.subheadline)
                        Text("\(snap.profile.devDeviceId.prefix(16))… · \(AppFormatters.relativeDate(timestamp: snap.createdAt))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("回滚") {
                        Task {
                            deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: snap.profile, label: "Restored")
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                }
            }
        }
    }

    private func modelsSection(_ acc: Account) -> some View {
        let models = acc.quota?.models ?? []
        return Section("全模型配额明细") {
            if models.isEmpty {
                Text("暂无模型明细（点击右上角刷新）")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(models) { model in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(model.displayName ?? model.name)
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            let cd = AppFormatters.countdown(fromISO: model.resetTime).map { " · \($0)" } ?? ""
                            Text("\(Int(model.percentage.rounded()))%\(cd)")
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(AppleTokens.quotaColor(for: model.percentage))
                        }
                        CapsuleProgressBar(
                            progress: model.percentage / 100.0,
                            tint: AppleTokens.quotaColor(for: model.percentage),
                            height: 5
                        )
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func maintenanceSection(_ acc: Account) -> some View {
        Section("维护与安全操作") {
            Button {
                Task { await store.probeBan(accountId: acc.id) }
            } label: {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: "shield.lefthalf.filled", tint: .orange, size: 26)
                    Text("运行数据面封禁探针")
                }
            }
            .buttonStyle(.plain)

            Button {
                Task { await store.unblockAccount(id: acc.id) }
            } label: {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: "lock.open", tint: .green, size: 26)
                    Text("解除 403 / 验证锁定")
                }
            }
            .buttonStyle(.plain)

            Button {
                Task { await store.setAccountDisabled(id: acc.id, disabled: !acc.disabled) }
            } label: {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: acc.disabled ? "checkmark.circle" : "pause.circle", tint: .indigo, size: 26)
                    Text(acc.disabled ? "重新启用账号" : "暂停/禁用账号")
                }
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                isDeleteAlertPresented = true
            } label: {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: "trash", tint: .red, size: 26)
                    Text("删除此账号")
                        .foregroundStyle(.red)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

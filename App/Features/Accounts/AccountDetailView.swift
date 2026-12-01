import AntigravityCore
import SwiftUI

/// Docked Right-Side Precision Account Inspector (OrbStack / Linear style, zero page push, preserves list context).
struct AccountInspectorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    let accountId: String
    let onClose: () -> Void

    @State private var tagsText: String = ""
    @State private var priorityValue: Double = 50
    @State private var forceRestartOnSwitch: Bool = false
    @State private var deviceHistory: [DeviceProfileSnapshot] = []
    @State private var isDeleteAlertPresented = false

    private var account: Account? {
        store.account(by: accountId)
    }

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(accountId)
    }

    var body: some View {
        HStack(spacing: 0) {
            HairlineDivider(vertical: true)

            Group {
                if let acc = account {
                    VStack(spacing: 0) {
                        inspectorHeader(acc)
                        HairlineDivider()

                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                quotaSection(acc)
                                HairlineDivider()
                                hostBindingSection(acc)
                                HairlineDivider()
                                metadataSection(acc)
                                HairlineDivider()
                                modelsSection(acc)
                                HairlineDivider()
                                fingerprintSection(acc)
                                HairlineDivider()
                                maintenanceSection(acc)
                            }
                            .padding(16)
                        }
                        .scrollEdgeEffectStyle(.soft, for: .vertical)
                    }
                    .background(AppleTokens.surfaceBackground(colorScheme))
                    .alert("确认删除账号？", isPresented: $isDeleteAlertPresented) {
                        Button("取消", role: .cancel) {}
                        Button("删除", role: .destructive) {
                            Task {
                                await store.deleteAccounts(ids: [acc.id])
                                onClose()
                            }
                        }
                    } message: {
                        Text("仅从本应用独立目录移除此账号记录，不影响远程 Google 账号。")
                    }
                    .task(id: acc.id) {
                        tagsText = acc.tags.joined(separator: ", ")
                        priorityValue = Double(acc.priority)
                        forceRestartOnSwitch = store.config.forceRestartOnSwitch
                        deviceHistory = await store.loadDeviceHistory(accountId: acc.id)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "person.slash")
                            .font(.system(size: 22))
                            .foregroundStyle(.tertiary)
                        Text("账号已移除")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppleTokens.surfaceBackground(colorScheme))
                }
            }
        }
        .frame(width: 312)
    }

    // MARK: - Header

    private func inspectorHeader(_ acc: Account) -> some View {
        HStack(spacing: 9) {
            AccountMonogramView(
                email: acc.email,
                restricted: acc.isRestricted,
                size: 30,
                isActive: !store.activeHosts(for: acc).isEmpty
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(acc.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    TierPillBadge(tier: acc.tier)
                }

                Text(acc.email)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 4)

            Button {
                Task { await store.refreshQuota(accountId: acc.id) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .symbolEffect(.rotate, isActive: isRefreshing)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)
            .help("刷新该账号配额")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("关闭检查器")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Quota Section

    private func quotaSection(_ acc: Account) -> some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = acc.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = acc.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                inspectorLabel("双池配额")
                Spacer()
                Text("同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            if let reason = acc.restrictionReason {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(reason)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(AppleTokens.critical)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    AppleTokens.critical.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            }

            DualTrackPoolView(
                pool: .gemini,
                poolName: "Gemini",
                tint: AppleTokens.geminiTint,
                snapshot: gSnap,
                compact: true
            )

            DualTrackPoolView(
                pool: .claude,
                poolName: "Claude",
                tint: AppleTokens.claudeTint,
                snapshot: cSnap,
                compact: true
            )
        }
    }

    // MARK: - 4-Host Quick Binding

    private func hostBindingSection(_ acc: Account) -> some View {
        let boundHosts = store.activeHosts(for: acc)

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                inspectorLabel("四宿主热切绑定")
                Spacer()
                if !acc.isRestricted {
                    Button("全部热切") {
                        Task { await store.switchAccount(id: acc.id, target: .all, forceRestart: forceRestartOnSwitch) }
                    }
                    .buttonStyle(MattePrimaryButtonStyle(compact: true))
                    .disabled(store.switchingHost != nil)
                }
            }

            VStack(spacing: 5) {
                ForEach(TargetHost.individualHosts) { host in
                    let status = store.hostStatus(for: host)
                    let installed = status?.installed == true
                    let isBound = boundHosts.contains(host)

                    HStack(spacing: 9) {
                        HostAppIconView(host: host, size: 19, showShadow: false)
                            .opacity(installed ? 1.0 : 0.35)

                        Text(host.fullTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(installed ? .primary : .secondary)

                        Spacer()

                        if isBound {
                            HStack(spacing: 4) {
                                StatusDot(color: AppleTokens.healthy, size: 5.5)
                                Text("已绑定")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        } else if installed && !acc.isRestricted {
                            Button("热切") {
                                Task {
                                    await store.switchAccount(id: acc.id, target: host, forceRestart: forceRestartOnSwitch)
                                }
                            }
                            .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
                            .disabled(store.switchingHost != nil)
                        } else {
                            Text(installed ? "受限" : "未安装")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        AppleTokens.elevatedSurface(colorScheme).opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                }
            }

            Toggle("切号时强制完整重启宿主", isOn: $forceRestartOnSwitch)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Metadata (Tags & Priority)

    private func metadataSection(_ acc: Account) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            inspectorLabel("调度优先级与标签")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("优先级")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Slider(value: $priorityValue, in: 1...100, step: 1)
                    Text("P\(Int(priorityValue.rounded()))")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .frame(width: 34, alignment: .trailing)
                }

                TextField("标签（逗号分隔，如 vip, claude）", text: $tagsText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))

                HStack {
                    Spacer()
                    Button("保存更改") {
                        var updated = acc
                        updated.tags = tagsText
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        updated.priority = Int(priorityValue.rounded())
                        Task { await store.updateAccount(updated) }
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
                }
            }
        }
    }

    // MARK: - Per-Model Breakdown

    private func modelsSection(_ acc: Account) -> some View {
        let models = acc.quota?.models ?? []

        return VStack(alignment: .leading, spacing: 8) {
            inspectorLabel("分模型配额明细 (\(models.count))")

            if models.isEmpty {
                Text("暂无模型明细，点击右上角刷新。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 8) {
                    ForEach(models) { model in
                        let isClaude = model.name.lowercased().contains("claude")
                        let tint = AppleTokens.poolBarColor(
                            percent: model.percentage,
                            poolTint: isClaude ? AppleTokens.claudeTint : AppleTokens.geminiTint
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(model.displayName ?? model.name)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                if let cd = AppFormatters.countdown(fromISO: model.resetTime) {
                                    Text(cd)
                                        .font(.system(size: 10))
                                        .monospacedDigit()
                                        .foregroundStyle(.tertiary)
                                }
                                Text("\(Int(model.percentage.rounded()))%")
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(AppleTokens.quotaTextColor(for: model.percentage))
                            }
                            PrecisionProgressBar(progress: model.percentage / 100.0, tint: tint, height: 3)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Device Fingerprint

    private func fingerprintSection(_ acc: Account) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            inspectorLabel("设备指纹隔离")

            if let fp = acc.deviceProfile {
                VStack(alignment: .leading, spacing: 3) {
                    Text("machine: \(fp.machineId)")
                    Text("device:  \(fp.devDeviceId)")
                    Text("sqm:     \(fp.sqmId)")
                }
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    AppleTokens.elevatedSurface(colorScheme).opacity(0.6),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            } else {
                Text("尚未绑定独立硬件指纹")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 6) {
                Button("生成新指纹") {
                    let profile = DeviceFingerprintGenerator.generateProfile()
                    Task {
                        deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: profile, label: "Generated")
                    }
                }
                .buttonStyle(HairlineSecondaryButtonStyle(compact: true))

                Menu("恢复主机指纹") {
                    ForEach([TargetHost.app, .ide]) { host in
                        Button("恢复 \(host.fullTitle) 原始指纹") {
                            Task { await store.restoreOriginalHostDevice(for: host) }
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize()
            }

            if !deviceHistory.isEmpty {
                VStack(spacing: 4) {
                    ForEach(deviceHistory.prefix(3)) { snap in
                        HStack {
                            Text("\(snap.label) · \(snap.profile.devDeviceId.prefix(10))…")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("回滚") {
                                Task {
                                    deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: snap.profile, label: "Restored")
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Maintenance & Danger Zone

    private func maintenanceSection(_ acc: Account) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            inspectorLabel("诊断与维护")

            inspectorActionRow(symbol: "shield.lefthalf.filled", title: "运行数据面封禁探针") {
                Task { await store.probeBan(accountId: acc.id) }
            }

            inspectorActionRow(symbol: "lock.open", title: "解除 403 / 验证锁定") {
                Task { await store.unblockAccount(id: acc.id) }
            }

            inspectorActionRow(
                symbol: acc.disabled ? "checkmark.circle" : "pause.circle",
                title: acc.disabled ? "重新启用账号" : "暂停/禁用账号"
            ) {
                Task { await store.setAccountDisabled(id: acc.id, disabled: !acc.disabled) }
            }

            inspectorActionRow(symbol: "trash", title: "删除此账号", destructive: true) {
                isDeleteAlertPresented = true
            }
        }
    }

    private func inspectorLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func inspectorActionRow(
        symbol: String,
        title: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
            }
            .foregroundStyle(destructive ? AppleTokens.critical : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                AppleTokens.elevatedSurface(colorScheme).opacity(0.5),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

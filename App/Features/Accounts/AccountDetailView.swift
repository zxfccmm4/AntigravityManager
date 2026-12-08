import AntigravityCore
import SwiftUI

/// Native macOS Right-Side Account Inspector Panel (preserves list context with Apple semantic controls).
struct AccountInspectorView: View {
    @Environment(AppStore.self) private var store

    let accountId: String
    let onClose: () -> Void

    @State private var tagsText: String = ""
    @State private var priorityValue: Double = 50
    @State private var forceRestartOnSwitch: Bool = false
    @State private var deviceHistory: [DeviceProfileSnapshot] = []
    @State private var isDeleteAlertPresented = false
    @State private var revealSensitiveLocally = false

    private var effectiveMasked: Bool {
        store.isAccountMasked && !revealSensitiveLocally
    }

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
                    .background(AppleTokens.surfaceBackground)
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
                        revealSensitiveLocally = false
                        tagsText = acc.tags.joined(separator: ", ")
                        priorityValue = Double(acc.priority)
                        forceRestartOnSwitch = store.config.forceRestartOnSwitch
                        deviceHistory = await store.loadDeviceHistory(accountId: acc.id)
                    }
                } else {
                    ContentUnavailableView("账号已移除", systemImage: "person.slash")
                        .background(AppleTokens.surfaceBackground)
                }
            }
        }
        .frame(width: 312)
    }

    // MARK: - Header

    private func inspectorHeader(_ acc: Account) -> some View {
        let masked = effectiveMasked
        let shownTitle = AccountPrivacyMask.maskDisplayTitle(for: acc, masked: masked)
        let shownEmail = AccountPrivacyMask.maskEmail(acc.email, masked: masked)

        return HStack(spacing: 9) {
            AccountMonogramView(
                email: acc.email,
                restricted: acc.isRestricted,
                size: 30,
                isActive: !store.activeHosts(for: acc).isEmpty,
                masked: masked
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(shownTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    TierPillBadge(tier: acc.tier)
                }

                Group {
                    if masked {
                        Text(shownEmail)
                    } else {
                        Text(shownEmail)
                            .textSelection(.enabled)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            if store.isAccountMasked {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        revealSensitiveLocally.toggle()
                    }
                } label: {
                    Image(systemName: revealSensitiveLocally ? "eye.fill" : "eye.slash")
                        .foregroundStyle(revealSensitiveLocally ? Color.accentColor : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .help(revealSensitiveLocally ? "重新隐藏此账号详情" : "临时明文查看此账号详情")
            }

            Button {
                Task { await store.refreshQuota(accountId: acc.id) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: isRefreshing)
            }
            .buttonStyle(.borderless)
            .disabled(isRefreshing)
            .help("刷新该账号配额")

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.borderless)
            .help("关闭检查器 (Esc)")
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
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if let reason = acc.restrictionReason {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: acc.banned ? "exclamationmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppleTokens.critical)
                        Text(acc.restrictionBadgeText ?? "账号受限")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppleTokens.critical)
                        if let code = acc.bannedCode, !code.isEmpty {
                            Text(code)
                                .font(.caption2.weight(.semibold).monospaced())
                                .foregroundStyle(AppleTokens.critical.opacity(0.9))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(AppleTokens.critical.opacity(0.14), in: Capsule())
                        }
                        Spacer()
                    }

                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(AppleTokens.critical.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)

                    if let appeal = acc.banAppealUrl, let url = URL(string: appeal) {
                        Button {
                            store.openURLInBrowser(url)
                        } label: {
                            Label("提交官方申诉", systemImage: "arrow.up.right.square")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(AppleTokens.critical)
                        .controlSize(.small)
                    } else if let val = acc.validationUrl, let url = URL(string: val) {
                        Button {
                            store.openURLInBrowser(url)
                        } label: {
                            Label("前往验证账号", systemImage: "arrow.up.right.square")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(AppleTokens.warning)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppleTokens.critical.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            DualTrackPoolView(
                pool: .gemini,
                poolName: "Gemini",
                tint: AppleTokens.geminiTint,
                snapshot: gSnap,
                compact: true,
                displayWindow: store.config.quotaDisplayWindow
            )

            DualTrackPoolView(
                pool: .claude,
                poolName: "Claude",
                tint: AppleTokens.claudeTint,
                snapshot: cSnap,
                compact: true,
                displayWindow: store.config.quotaDisplayWindow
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
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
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
                            .font(.callout.weight(.medium))
                            .foregroundStyle(installed ? .primary : .secondary)

                        Spacer()

                        if isBound {
                            HStack(spacing: 4) {
                                StatusDot(color: AppleTokens.healthy, size: 5.5)
                                Text("已绑定")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        } else if installed && !acc.isRestricted {
                            Button("热切") {
                                Task {
                                    await store.switchAccount(id: acc.id, target: host, forceRestart: forceRestartOnSwitch)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(store.switchingHost != nil)
                        } else {
                            Text(installed ? "受限" : "未安装")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(AppleTokens.elevatedSurface.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            Toggle("切号时强制完整重启宿主", isOn: $forceRestartOnSwitch)
                .toggleStyle(.checkbox)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Metadata (Tags & Priority)

    private func metadataSection(_ acc: Account) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            inspectorLabel("调度优先级与标签")

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("优先级")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $priorityValue, in: 1...100, step: 1)
                    Text("P\(Int(priorityValue.rounded()))")
                        .font(.caption.weight(.semibold).monospaced())
                        .frame(width: 34, alignment: .trailing)
                }

                TextField("标签（逗号分隔，如 vip, claude）", text: $tagsText)
                    .textFieldStyle(.roundedBorder)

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
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                    .font(.caption)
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
                                    .font(.caption.weight(.medium).monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                if let cd = AppFormatters.countdown(fromISO: model.resetTime, remainingPercent: model.percentage) {
                                    Text(cd)
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.tertiary)
                                }
                                Text(AppFormatters.quotaPercent(model.percentage))
                                    .font(.caption.weight(.semibold))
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
                let masked = effectiveMasked
                VStack(alignment: .leading, spacing: 3) {
                    Text("machine: \(AccountPrivacyMask.maskIdentifier(fp.machineId, masked: masked))")
                    Text("device:  \(AccountPrivacyMask.maskIdentifier(fp.devDeviceId, masked: masked))")
                    Text("sqm:     \(AccountPrivacyMask.maskIdentifier(fp.sqmId, masked: masked))")
                }
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppleTokens.elevatedSurface.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text("尚未绑定独立硬件指纹")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 8) {
                Button("生成新指纹") {
                    let profile = DeviceFingerprintGenerator.generateProfile()
                    Task {
                        deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: profile, label: "Generated")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu("恢复主机指纹") {
                    ForEach([TargetHost.app, .ide]) { host in
                        Button("恢复 \(host.fullTitle) 原始指纹") {
                            Task { await store.restoreOriginalHostDevice(for: host) }
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
            }

            if !deviceHistory.isEmpty {
                VStack(spacing: 5) {
                    ForEach(deviceHistory.prefix(3)) { snap in
                        let devPreview = effectiveMasked
                            ? AccountPrivacyMask.maskIdentifier(snap.profile.devDeviceId, masked: true)
                            : "\(snap.profile.devDeviceId.prefix(10))…"
                        HStack {
                            Text("\(snap.label) · \(devPreview)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("回滚") {
                                Task {
                                    deviceHistory = await store.bindNewDeviceProfile(accountId: acc.id, profile: snap.profile, label: "Restored")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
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
            HStack {
                inspectorLabel("诊断与维护")
                Spacer()
                if let checkedAt = acc.banCheckedAt {
                    Text("检测 \(AppFormatters.relativeDate(timestamp: checkedAt))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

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
            .font(.caption.weight(.semibold))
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
                    .font(.callout)
                Spacer()
            }
            .foregroundStyle(destructive ? AppleTokens.critical : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(AppleTokens.elevatedSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

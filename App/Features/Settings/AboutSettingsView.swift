import AntigravityCore
import AppKit
import SwiftUI

/// Precision macOS 26 About View: quiet monochrome spec ledger, real host ecosystem icons, and 1-click diagnostics copy.
struct AboutSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
    }

    private var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    private var osVersionText: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private var architectureText: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #else
        return "Intel (x86_64)"
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroHeaderCard
                hostEcosystemCard
                runtimeInfoCard
                linksAndActionsCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Centered Brand Header

    private var heroHeaderCard: some View {
        PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 24, leading: 24, bottom: 22, trailing: 24)
        ) {
            VStack(spacing: 11) {
                BrandMarkIcon(size: 64)

                VStack(spacing: 4) {
                    Text("Antigravity Manager")
                        .font(.system(size: 20, weight: .semibold))
                    Text("原生 macOS 26 SwiftUI · Swift 6 零代理多账号调度中心")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 6) {
                    neutralSpecTag("v\(appVersion) (\(buildNumber))")
                    neutralSpecTag(architectureText)
                    neutralSpecTag("零第三方依赖")
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func neutralSpecTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                AppleTokens.elevatedSurface(colorScheme),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
            )
    }

    // MARK: - 4-Host Ecosystem Matrix

    private var hostEcosystemCard: some View {
        PrecisionSurface(cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 11) {
                Text("支持的本地宿主生态")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(TargetHost.individualHosts) { host in
                        let status = store.hostStatus(for: host)
                        let running = status?.running == true
                        let installed = status?.installed == true
                        let dotColor = AppleTokens.hostTint(running: running, installed: installed)

                        HStack(spacing: 9) {
                            HostAppIconView(host: host, size: 24, showShadow: false)
                                .opacity(installed ? 1.0 : 0.35)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(host.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                HStack(spacing: 4) {
                                    StatusDot(color: dotColor, size: 5.5)
                                    Text(running ? "运行中" : (installed ? "已就绪" : "未安装"))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            AppleTokens.elevatedSurface(colorScheme).opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                }
            }
        }
    }

    // MARK: - Hairline Spec Table

    private var runtimeInfoCard: some View {
        let fp = store.services.quotaClient.fingerprint
        return PrecisionSurface(cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 9) {
                Text("架构与环境信息")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                infoRow(label: "界面框架", value: "SwiftUI Native (macOS 26+)")
                HairlineDivider()
                infoRow(label: "核心引擎", value: "AntigravityCore (Swift 6 Strict Concurrency)")
                HairlineDivider()
                infoRow(label: "操作系统", value: "\(osVersionText) · \(architectureText)")
                HairlineDivider()
                infoRow(label: "出站 Hub 指纹", value: "v\(fp.version) · CL \(fp.changelist) (\(fp.source))")
                HairlineDivider()
                infoRow(label: "独立数据目录", value: "\(store.services.store.baseURL.path) (\(AppFormatters.formatBytes(store.storageFootprintBytes)))")
                HairlineDivider()
                infoRow(label: "当前账号池", value: "\(store.healthyAccountCount)/\(store.accounts.count) 可用")
            }
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    // MARK: - Credits & Quick Actions

    private var linksAndActionsCard: some View {
        PrecisionSurface(cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Text("致谢与工具")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("本应用参考开源项目 lbjlaq/Antigravity-Manager 的核心协议与理念，采用纯原生 Swift 6 与 macOS 26 原生架构完整重构，所有凭据仅存储于本地私有目录（0700 / 0600 原子落盘）。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)

                HStack(spacing: 8) {
                    Button {
                        if let url = URL(string: "https://github.com/lbjlaq/Antigravity-Manager") {
                            store.openURLInBrowser(url)
                        }
                    } label: {
                        Label("参考项目仓库", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle(compact: true))

                    Button {
                        store.revealDataDirectoryInFinder()
                    } label: {
                        Label("打开数据目录", systemImage: "folder")
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle(compact: true))

                    Spacer()

                    Button {
                        copyDiagnosticsSummary()
                    } label: {
                        Label("复制版本与环境信息", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(MattePrimaryButtonStyle(compact: true))
                }
            }
        }
    }

    private func copyDiagnosticsSummary() {
        let fp = store.services.quotaClient.fingerprint
        let hostSummary = store.hostStatuses.map {
            "\($0.host.displayName): installed=\($0.installed), running=\($0.running)"
        }.joined(separator: " | ")

        let text = """
        Antigravity Manager v\(appVersion) (\(buildNumber))
        OS: \(osVersionText) (\(architectureText))
        Hub Fingerprint: v\(fp.version) CL \(fp.changelist) [\(fp.source)]
        Accounts: \(store.healthyAccountCount)/\(store.accounts.count) healthy
        Hosts: \(hostSummary)
        Data Dir: \(store.services.store.baseURL.path)
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.showToast("已复制版本与环境信息到剪贴板", symbol: "doc.on.doc.fill", tone: .success)
    }
}

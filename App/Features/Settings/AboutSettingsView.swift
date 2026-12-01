import AntigravityCore
import AppKit
import SwiftUI

/// 原生 macOS 26 / iOS 26 风格「关于」页面：
/// 展示应用版本与运行时信息、支持宿主生态矩阵、开源参考链接及一键复制诊断信息。
struct AboutSettingsView: View {
    @Environment(AppStore.self) private var store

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
            VStack(spacing: 20) {
                heroHeaderCard
                hostEcosystemCard
                runtimeInfoCard
                linksAndActionsCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    // MARK: - Centered Hero Header

    private var heroHeaderCard: some View {
        AppleSurfaceCard(
            accentGlow: .blue,
            cornerRadius: 24,
            padding: EdgeInsets(top: 26, leading: 24, bottom: 24, trailing: 24)
        ) {
            VStack(spacing: 12) {
                BrandMarkIcon(size: 76)
                    .shadow(color: .blue.opacity(0.20), radius: 14, y: 6)

                VStack(spacing: 5) {
                    Text("Antigravity Manager")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("纯原生 macOS 26 SwiftUI · Swift 6 零代理多账号调度中心")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 8) {
                    SemanticCapsuleBadge(text: "v\(appVersion) (\(buildNumber))", color: .blue)
                    SemanticCapsuleBadge(text: architectureText, color: .indigo)
                    SemanticCapsuleBadge(text: "零第三方依赖", color: .green)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Supported 4-Host Ecosystem

    private var hostEcosystemCard: some View {
        AppleSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Text("支持的本地宿主生态")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(TargetHost.individualHosts) { host in
                        let status = store.hostStatuses.first(where: { $0.host == host })
                        let running = status?.running == true
                        let installed = status?.installed == true
                        let tint = AppleTokens.hostTint(running: running, installed: installed)

                        HStack(spacing: 9) {
                            HostAppIconView(host: host, size: 28, showShadow: false)
                                .opacity(installed ? 1.0 : 0.48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(host.displayName)
                                    .font(.caption.weight(.semibold))
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(tint)
                                        .frame(width: 6, height: 6)
                                    Text(running ? "运行中" : (installed ? "已就绪" : "未检测"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Runtime & Stack Information

    private var runtimeInfoCard: some View {
        let fp = store.services.quotaClient.fingerprint
        return AppleSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("架构与环境信息")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)

                infoRow(label: "界面框架", value: "SwiftUI + Liquid Glass (macOS 26+)")
                Divider().opacity(0.45)
                infoRow(label: "核心引擎", value: "AntigravityCore (Swift 6 Strict Concurrency)")
                Divider().opacity(0.45)
                infoRow(label: "操作系统", value: "\(osVersionText) · \(architectureText)")
                Divider().opacity(0.45)
                infoRow(label: "出站 Hub 指纹", value: "v\(fp.version) · CL \(fp.changelist) (\(fp.source))")
                Divider().opacity(0.45)
                infoRow(label: "独立数据目录", value: "\(store.services.store.baseURL.path) (\(AppFormatters.formatBytes(store.storageFootprintBytes)))")
                Divider().opacity(0.45)
                infoRow(label: "当前账号池", value: "\(store.healthyAccountCount)/\(store.accounts.count) 可用")
            }
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    // MARK: - Credits & Quick Actions

    private var linksAndActionsCard: some View {
        AppleSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Text("致谢与工具")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)

                Text("本应用参考开源项目 lbjlaq/Antigravity-Manager 的核心协议与理念，采用纯原生 Swift 6 与 macOS 26 Liquid Glass 设计语言完整重构，所有凭据仅存储于本地私有目录（0700 / 0600 原子落盘）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)

                HStack(spacing: 10) {
                    Button {
                        if let url = URL(string: "https://github.com/lbjlaq/Antigravity-Manager") {
                            store.openURLInBrowser(url)
                        }
                    } label: {
                        Label("访问参考项目仓库", systemImage: "safari")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                    Button {
                        store.revealDataDirectoryInFinder()
                    } label: {
                        Label("打开独立数据目录", systemImage: "folder")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                    Spacer()

                    Button {
                        copyDiagnosticsSummary()
                    } label: {
                        Label("复制版本与环境信息", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .controlSize(.small)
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

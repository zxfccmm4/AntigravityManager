import AntigravityCore
import AppKit
import SwiftUI

struct AddAccountSheet: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case autoOAuth = "自动授权"
        case manualCode = "手动授权码"
        case refreshToken = "Refresh Token"

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .autoOAuth
    @State private var selectedProfile: OAuthClientProfile = .standard
    @State private var rawInput: String = ""
    @State private var tagsInput: String = ""
    @State private var generatedAuthURL: URL?
    @State private var currentRedirectURI: String = OAuthClient.defaultManualRedirectURI
    @State private var statusText: String = "正在启动本地回调监听..."
    @State private var isListening = false
    @State private var isSubmitting = false
    @State private var errorAlertMessage: String?

    var body: some View {
        ZStack {
            PrecisionCanvasBackdrop()

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    BrandMarkIcon(size: 24)
                    Text("添加 Google 账号")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button("取消") {
                        dismiss()
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                HairlineDivider()

                Form {
                    Section("授权模式与客户端") {
                        PrecisionSegmentedControl(
                            options: Mode.allCases,
                            selection: $mode,
                            title: \.rawValue,
                            compact: true
                        )
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 4, trailing: 6))

                        PrecisionSegmentedControl(
                            options: OAuthClientProfile.allCases,
                            selection: $selectedProfile,
                            title: \.displayName,
                            compact: true
                        )
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 6, trailing: 6))
                    }

                    if mode == .autoOAuth {
                        Section {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("回调监听状态")
                                        .font(.system(size: 13, weight: .medium))
                                    Text(statusText)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isListening {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                            }

                            Button {
                                if let url = generatedAuthURL {
                                    store.openURLInBrowser(url)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    UtilityAppIconView(kind: .safari, size: 18)
                                    Text("在默认浏览器中打开授权")
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(MattePrimaryButtonStyle())
                            .disabled(generatedAuthURL == nil)

                            Button {
                                if let text = generatedAuthURL?.absoluteString {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(text, forType: .string)
                                    store.showToast("已复制 OAuth 授权链接", symbol: "doc.on.doc.fill", tone: .info)
                                }
                            } label: {
                                HStack {
                                    Label("复制授权链接", systemImage: "doc.on.doc")
                                    Spacer()
                                    Text(generatedAuthURL?.absoluteString ?? "正在生成...")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: 230, alignment: .trailing)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(HairlineSecondaryButtonStyle())
                            .disabled(generatedAuthURL == nil)
                        } header: {
                            Text("浏览器 OAuth 授权")
                        } footer: {
                            Text("支持在任意浏览器打开授权链接；若未自动跳转，可切换至「手动授权码」粘贴回调地址。")
                        }
                    } else {
                        Section {
                            TextEditor(text: $rawInput)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 96)
                        } header: {
                            Text(mode == .manualCode ? "粘贴回调 URL 或授权码" : "粘贴 Google OAuth Refresh Token")
                        } footer: {
                            Text(
                                mode == .manualCode
                                    ? "请先在「自动授权」打开或复制最新链接完成登录，再将浏览器地址栏完整 URL 粘贴到上方输入框。"
                                    : "Refresh Token 通常以 1// 开头，验证通过后将自动获取邮箱、订阅等级与 5h/7d 配额。"
                            )
                        }
                    }

                    Section("标签（可选）") {
                        TextField("逗号分隔，例如 vip, work", text: $tagsInput)
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .animation(.easeOut(duration: 0.16), value: mode)

                if mode != .autoOAuth {
                    HairlineDivider()
                    HStack {
                        Spacer()
                        Button {
                            submitManualOrToken()
                        } label: {
                            if isSubmitting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("验证中…")
                                }
                            } else {
                                Text("验证并添加账号")
                            }
                        }
                        .buttonStyle(MattePrimaryButtonStyle())
                        .disabled(isSubmitting || rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
            }
        }
        .frame(width: 540, height: 540)
        .alert("添加账号失败", isPresented: Binding(
            get: { errorAlertMessage != nil },
            set: { if !$0 { errorAlertMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorAlertMessage ?? "")
        }
        .task(id: selectedProfile) {
            await runLoopbackOAuthSession(profile: selectedProfile)
        }
    }

    private func parsedTags() -> [String] {
        tagsInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func runLoopbackOAuthSession(profile: OAuthClientProfile) async {
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let server = LocalOAuthCallbackServer(expectedState: state)
        isListening = true
        statusText = "正在分配本地一次性回调端口..."

        defer {
            isListening = false
            Task { await server.cancel() }
        }

        do {
            let redirectURI = try await server.start()
            currentRedirectURI = redirectURI
            generatedAuthURL = OAuthClient.buildAuthURL(redirectURI: redirectURI, state: state, profile: profile)
            statusText = "正在监听 \(redirectURI)，完成登录后将自动保存"

            let code = try await server.waitForCode()
            statusText = "已收到授权回调，正在换取凭据与双池配额..."

            _ = try await store.completeOAuthCode(
                rawCodeOrURL: code,
                redirectURI: redirectURI,
                profile: profile,
                tags: parsedTags()
            )
            dismiss()
        } catch is CancellationError {
            return
        } catch let err as OAuthError where err == .callbackCancelled {
            return
        } catch {
            statusText = "授权失败：\(error.localizedDescription)"
        }
    }

    private func submitManualOrToken() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSubmitting = true
        let currentMode = mode
        let profile = selectedProfile
        let redirect = currentRedirectURI
        let tags = parsedTags()

        Task {
            defer { isSubmitting = false }
            do {
                if currentMode == .manualCode {
                    _ = try await store.completeOAuthCode(rawCodeOrURL: trimmed, redirectURI: redirect, profile: profile, tags: tags)
                } else {
                    _ = try await store.addAccountWithRefreshToken(refreshToken: trimmed, profile: profile, tags: tags)
                }
                dismiss()
            } catch {
                errorAlertMessage = error.localizedDescription
            }
        }
    }
}

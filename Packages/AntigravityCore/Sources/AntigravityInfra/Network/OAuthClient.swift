import AntigravityDomain
import Foundation
import Network

public enum OAuthClientProfile: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case standard = "antigravity"
    case enterpriseGcp = "antigravity_gcp"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard: return "标准个人版"
        case .enterpriseGcp: return "企业 GCP / Vertex"
        }
    }

    public var clientId: String {
        switch self {
        case .standard:
            return "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
        case .enterpriseGcp:
            return "884354919052-36trc1jjb3tguiac32ov6cod268c5blh.apps.googleusercontent.com"
        }
    }

    public var clientSecret: String {
        switch self {
        case .standard:
            return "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"
        case .enterpriseGcp:
            return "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"
        }
    }

    public var isGcpTos: Bool {
        self == .enterpriseGcp
    }

    public static func from(key: String?) -> OAuthClientProfile {
        guard let key = key?.lowercased() else { return .standard }
        if key.contains("gcp") || key.contains("vertex") {
            return .enterpriseGcp
        }
        return .standard
    }
}

public struct GoogleUserInfo: Codable, Equatable, Sendable {
    public let email: String
    public let name: String?
    public let givenName: String?
    public let familyName: String?
    public let picture: String?

    enum CodingKeys: String, CodingKey {
        case email, name, picture
        case givenName = "given_name"
        case familyName = "family_name"
    }

    public var displayName: String? {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        let parts = [givenName, familyName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

public enum OAuthError: LocalizedError, Equatable, Sendable {
    case invalidURL
    case missingRefreshToken
    case httpError(Int, String)
    case callbackCancelled
    case callbackStateMismatch
    case callbackError(String)
    case listenerFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "无法构造 Google OAuth 链接"
        case .missingRefreshToken: return "Google 未返回 refresh_token，请重新确认授权"
        case .httpError(let code, let body): return "OAuth 请求失败 (HTTP \(code)): \(body)"
        case .callbackCancelled: return "OAuth 授权已取消"
        case .callbackStateMismatch: return "OAuth state 校验不匹配，已拒绝回调"
        case .callbackError(let err): return "Google 返回授权错误: \(err)"
        case .listenerFailed(let msg): return "本地回调端口监听失败: \(msg)"
        }
    }
}

public final class OAuthClient: Sendable {
    public static let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
    public static let tokenURL = "https://oauth2.googleapis.com/token"
    public static let userInfoURL = "https://www.googleapis.com/oauth2/v2/userinfo"
    public static let defaultManualRedirectURI = "http://localhost:1/oauth-callback"

    public static let scopes: [String] = [
        "openid",
        "email",
        "profile",
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/aicode",
        "https://www.googleapis.com/auth/cclog",
        "https://www.googleapis.com/auth/experimentsandconfigs"
    ]

    public static func isPermanentRevocationError(status: Int, body: String) -> Bool {
        guard status == 400 || status == 401 else { return false }
        let lower = body.lowercased()
        return lower.contains("invalid_grant")
            || lower.contains("unauthorized_client")
            || lower.contains("invalid_client")
            || lower.contains("account_disabled")
            || lower.contains("user_disabled")
            || lower.contains("deleted_client")
    }

    private let session: URLSession

    public init(session: URLSession = AntigravityURLSession.shared) {
        self.session = session
    }

    public static func buildAuthURL(
        redirectURI: String,
        state: String,
        profile: OAuthClientProfile = .standard
    ) -> URL? {
        var components = URLComponents(string: authURL)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: profile.clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent select_account")
        ]
        return components?.url
    }

    public static func extractCode(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed),
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
           !code.isEmpty {
            return code
        }
        if let range = trimmed.range(of: "code=") {
            let suffix = trimmed[range.upperBound...]
            let rawCode = suffix.split(separator: "&", maxSplits: 1).first?
                .split(separator: "#", maxSplits: 1).first
                .map(String.init) ?? String(suffix)
            return rawCode.removingPercentEncoding ?? rawCode
        }
        return trimmed
    }

    public func exchangeCode(
        _ code: String,
        redirectURI: String,
        profile: OAuthClientProfile = .standard
    ) async throws -> TokenInfo {
        guard let url = URL(string: Self.tokenURL) else { throw OAuthError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncoded([
            ("client_id", profile.clientId),
            ("client_secret", profile.clientSecret),
            ("code", code),
            ("grant_type", "authorization_code"),
            ("redirect_uri", redirectURI)
        ])

        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw OAuthError.httpError(status, String(data: data, encoding: .utf8) ?? "")
        }

        let payload = try JSONDecoder().decode(GoogleTokenResponse.self, from: data)
        guard let refreshToken = payload.refreshToken, !refreshToken.isEmpty else {
            throw OAuthError.missingRefreshToken
        }

        let now = Int64(Date().timeIntervalSince1970)
        let expiresIn = payload.expiresIn ?? 3600
        return TokenInfo(
            accessToken: payload.accessToken,
            refreshToken: refreshToken,
            expiresIn: expiresIn,
            tokenType: payload.tokenType ?? "Bearer",
            expiryTimestamp: now + expiresIn,
            projectId: nil,
            idToken: payload.idToken,
            oauthClientKey: profile.rawValue,
            isGcpTos: profile.isGcpTos
        )
    }

    public func refreshAccessToken(
        refreshToken: String,
        profile: OAuthClientProfile = .standard
    ) async throws -> TokenInfo {
        guard let url = URL(string: Self.tokenURL) else { throw OAuthError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncoded([
            ("client_id", profile.clientId),
            ("client_secret", profile.clientSecret),
            ("refresh_token", refreshToken),
            ("grant_type", "refresh_token")
        ])

        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw OAuthError.httpError(status, String(data: data, encoding: .utf8) ?? "")
        }

        let payload = try JSONDecoder().decode(GoogleTokenResponse.self, from: data)
        let now = Int64(Date().timeIntervalSince1970)
        let expiresIn = payload.expiresIn ?? 3600
        return TokenInfo(
            accessToken: payload.accessToken,
            refreshToken: payload.refreshToken ?? refreshToken,
            expiresIn: expiresIn,
            tokenType: payload.tokenType ?? "Bearer",
            expiryTimestamp: now + expiresIn,
            projectId: nil,
            idToken: payload.idToken,
            oauthClientKey: profile.rawValue,
            isGcpTos: profile.isGcpTos
        )
    }

    public func fetchUserInfo(accessToken: String) async throws -> GoogleUserInfo {
        guard let url = URL(string: Self.userInfoURL) else { throw OAuthError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw OAuthError.httpError(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(GoogleUserInfo.self, from: data)
    }

    private func formEncoded(_ pairs: [(String, String)]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=/?:")
        let encoded = pairs.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return encoded.data(using: .utf8)
    }
}

private struct GoogleTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int64?
    let tokenType: String?
    let idToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case idToken = "id_token"
    }
}

// MARK: - Ephemeral Loopback OAuth Callback Server (Actor-Isolated, Swift 6 Strict Concurrency)

public actor LocalOAuthCallbackServer {
    private let queue = DispatchQueue(label: "com.antigravity.manager.oauth.callback")
    private var listener: NWListener?
    private let expectedState: String
    private var readyContinuation: CheckedContinuation<String, Error>?
    private var codeContinuation: CheckedContinuation<String, Error>?
    private var bufferedResult: Result<String, Error>?
    private var completed = false

    public private(set) var redirectURI: String = ""

    public init(expectedState: String) {
        self.expectedState = expectedState
    }

    public func start() async throws -> String {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params)
        self.listener = listener
        let expected = expectedState
        let connQueue = queue

        return try await withCheckedThrowingContinuation { cont in
            self.readyContinuation = cont

            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let port = listener?.port?.rawValue
                    Task { await self.handleListenerReady(port: port) }
                case .failed(let err):
                    let message = err.localizedDescription
                    Task { await self.handleListenerFailed(message: message) }
                case .cancelled:
                    Task { await self.handleListenerCancelled() }
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                guard let server = self else {
                    connection.cancel()
                    return
                }
                Self.handleIncomingConnection(connection, on: connQueue, expectedState: expected) { result in
                    Task { await server.finish(with: result) }
                }
            }

            listener.start(queue: connQueue)
        }
    }

    public func waitForCode() async throws -> String {
        if let bufferedResult {
            return try bufferedResult.get()
        }
        if completed {
            throw OAuthError.callbackCancelled
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                if let bufferedResult {
                    cont.resume(with: bufferedResult)
                } else if completed {
                    cont.resume(throwing: OAuthError.callbackCancelled)
                } else {
                    self.codeContinuation = cont
                }
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    public func cancel() {
        finish(with: .failure(OAuthError.callbackCancelled))
    }

    private func handleListenerReady(port: UInt16?) {
        guard let cont = readyContinuation else { return }
        readyContinuation = nil
        if let port {
            let uri = "http://127.0.0.1:\(port)/oauth-callback"
            redirectURI = uri
            cont.resume(returning: uri)
        } else {
            let err = OAuthError.listenerFailed("未能获取本地监听端口")
            cont.resume(throwing: err)
            finish(with: .failure(err))
        }
    }

    private func handleListenerFailed(message: String) {
        let err = OAuthError.listenerFailed(message)
        if let cont = readyContinuation {
            readyContinuation = nil
            cont.resume(throwing: err)
        }
        finish(with: .failure(err))
    }

    private func handleListenerCancelled() {
        if let cont = readyContinuation {
            readyContinuation = nil
            cont.resume(throwing: OAuthError.callbackCancelled)
        }
    }

    private func finish(with result: Result<String, Error>) {
        guard !completed else { return }
        completed = true
        bufferedResult = result

        if let ready = readyContinuation {
            readyContinuation = nil
            ready.resume(throwing: OAuthError.callbackCancelled)
        }

        let cont = codeContinuation
        codeContinuation = nil
        let activeListener = listener
        listener = nil

        activeListener?.cancel()
        cont?.resume(with: result)
    }

    private nonisolated static func handleIncomingConnection(
        _ connection: NWConnection,
        on queue: DispatchQueue,
        expectedState: String,
        onFinish: @escaping @Sendable (Result<String, Error>) -> Void
    ) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
            guard let data, let requestText = String(data: data, encoding: .utf8),
                  let firstLine = requestText.components(separatedBy: "\r\n").first else {
                sendResponse(connection: connection, status: "400 Bad Request", html: errorHTML("无效的回调请求"))
                return
            }

            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                sendResponse(connection: connection, status: "400 Bad Request", html: errorHTML("无效的 HTTP 请求"))
                return
            }

            let target = String(parts[1])
            guard let components = URLComponents(string: "http://127.0.0.1\(target)") else {
                sendResponse(connection: connection, status: "400 Bad Request", html: errorHTML("无法解析回调参数"))
                return
            }

            if components.path == "/favicon.ico" {
                sendResponse(connection: connection, status: "404 Not Found", html: "")
                return
            }

            let items = components.queryItems ?? []
            if let errorParam = items.first(where: { $0.name == "error" })?.value {
                sendResponse(connection: connection, status: "200 OK", html: errorHTML("Google 授权失败: \(errorParam)"))
                onFinish(.failure(OAuthError.callbackError(errorParam)))
                return
            }

            let state = items.first(where: { $0.name == "state" })?.value
            guard state == expectedState else {
                sendResponse(connection: connection, status: "400 Bad Request", html: errorHTML("State 校验失败，请重新发起授权"))
                onFinish(.failure(OAuthError.callbackStateMismatch))
                return
            }

            guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
                sendResponse(connection: connection, status: "400 Bad Request", html: errorHTML("回调缺少 code 参数"))
                return
            }

            sendResponse(connection: connection, status: "200 OK", html: successHTML())
            onFinish(.success(code))
        }
    }

    private nonisolated static func sendResponse(connection: NWConnection, status: String, html: String) {
        let bodyData = Data(html.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var responseData = Data(header.utf8)
        responseData.append(bodyData)
        connection.send(content: responseData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private nonisolated static func successHTML() -> String {
        """
        <!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>Antigravity Manager</title>
        <style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0f172a;color:#f8fafc;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}.card{background:#1e293b;border:1px solid #334155;border-radius:16px;padding:32px 40px;text-align:center;max-width:420px;box-shadow:0 20px 50px rgba(0,0,0,.4)}h1{font-size:20px;margin:0 0 10px;color:#34d399}p{font-size:14px;color:#cbd5e1;margin:0}</style></head>
        <body><div class="card"><h1>授权成功</h1><p>已将 Google OAuth 凭证传回 Antigravity Manager，你可以关闭此页面并返回应用。</p></div></body></html>
        """
    }

    private nonisolated static func errorHTML(_ message: String) -> String {
        """
        <!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>Antigravity Manager</title>
        <style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0f172a;color:#f8fafc;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}.card{background:#1e293b;border:1px solid #334155;border-radius:16px;padding:32px 40px;text-align:center;max-width:420px}h1{font-size:20px;margin:0 0 10px;color:#fb7185}p{font-size:14px;color:#cbd5e1;margin:0}</style></head>
        <body><div class="card"><h1>授权未完成</h1><p>\(message)</p></div></body></html>
        """
    }
}

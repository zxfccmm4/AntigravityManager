use std::time::Duration;

use agm_domain::TokenInfo;
use chrono::Utc;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::{Mutex, oneshot};
use url::Url;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum OAuthClientProfile {
    #[default]
    #[serde(rename = "antigravity")]
    Standard,
    #[serde(rename = "antigravity_gcp")]
    EnterpriseGcp,
}

impl OAuthClientProfile {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Standard => "antigravity",
            Self::EnterpriseGcp => "antigravity_gcp",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Standard => "标准个人版",
            Self::EnterpriseGcp => "企业 GCP / Vertex",
        }
    }

    pub fn client_id(self) -> &'static str {
        match self {
            Self::Standard => {
                "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
            }
            Self::EnterpriseGcp => {
                "884354919052-36trc1jjb3tguiac32ov6cod268c5blh.apps.googleusercontent.com"
            }
        }
    }

    pub fn client_secret(self) -> &'static str {
        match self {
            Self::Standard => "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",
            Self::EnterpriseGcp => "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",
        }
    }

    pub fn is_gcp_tos(self) -> bool {
        self == Self::EnterpriseGcp
    }

    pub fn from_key(key: Option<&str>) -> Self {
        let Some(k) = key else { return Self::Standard };
        let lower = k.to_lowercase();
        if lower.contains("gcp") || lower.contains("vertex") {
            Self::EnterpriseGcp
        } else {
            Self::Standard
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GoogleUserInfo {
    pub email: String,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub given_name: Option<String>,
    #[serde(default)]
    pub family_name: Option<String>,
    #[serde(default)]
    pub picture: Option<String>,
}

impl GoogleUserInfo {
    pub fn display_name(&self) -> Option<String> {
        if let Some(name) = self.name.as_deref().map(str::trim)
            && !name.is_empty()
        {
            return Some(name.to_string());
        }
        let parts: Vec<&str> = [self.given_name.as_deref(), self.family_name.as_deref()]
            .into_iter()
            .flatten()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        if parts.is_empty() {
            None
        } else {
            Some(parts.join(" "))
        }
    }
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum OAuthError {
    #[error("无法构造 Google OAuth 链接")]
    InvalidUrl,
    #[error("Google 未返回 refresh_token，请重新确认授权")]
    MissingRefreshToken,
    #[error("OAuth 请求失败 (HTTP {0}): {1}")]
    HttpError(u16, String),
    #[error("OAuth 授权已取消")]
    CallbackCancelled,
    #[error("OAuth state 校验不匹配，已拒绝回调")]
    CallbackStateMismatch,
    #[error("Google 返回授权错误: {0}")]
    CallbackError(String),
    #[error("本地回调端口监听失败: {0}")]
    ListenerFailed(String),
    #[error("网络请求失败: {0}")]
    Network(String),
}

#[derive(Deserialize)]
struct GoogleTokenResponse {
    access_token: String,
    refresh_token: Option<String>,
    expires_in: Option<i64>,
    token_type: Option<String>,
    id_token: Option<String>,
    scope: Option<String>,
}

#[derive(Clone)]
pub struct OAuthClient {
    client: Client,
    token_url: String,
    user_info_url: String,
}

impl Default for OAuthClient {
    fn default() -> Self {
        Self::new()
    }
}

impl OAuthClient {
    pub const AUTH_URL: &'static str = "https://accounts.google.com/o/oauth2/v2/auth";
    pub const TOKEN_URL: &'static str = "https://oauth2.googleapis.com/token";
    pub const USER_INFO_URL: &'static str = "https://www.googleapis.com/oauth2/v2/userinfo";
    pub const DEFAULT_MANUAL_REDIRECT_URI: &'static str = "http://localhost:1/oauth-callback";

    pub const SCOPES: [&'static str; 7] = [
        "openid",
        "email",
        "profile",
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/aicode",
        "https://www.googleapis.com/auth/cclog",
        "https://www.googleapis.com/auth/experimentsandconfigs",
    ];

    pub fn new() -> Self {
        let client = Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(20))
            .pool_max_idle_per_host(24)
            .build()
            .expect("reqwest client");
        Self {
            client,
            token_url: Self::TOKEN_URL.to_string(),
            user_info_url: Self::USER_INFO_URL.to_string(),
        }
    }

    pub fn with_endpoints(token_url: impl Into<String>, user_info_url: impl Into<String>) -> Self {
        let mut s = Self::new();
        s.token_url = token_url.into();
        s.user_info_url = user_info_url.into();
        s
    }

    pub fn is_permanent_revocation_error(status: u16, body: &str) -> bool {
        if status != 400 && status != 401 {
            return false;
        }
        let lower = body.to_lowercase();
        lower.contains("invalid_grant")
            || lower.contains("unauthorized_client")
            || lower.contains("invalid_client")
            || lower.contains("account_disabled")
            || lower.contains("user_disabled")
            || lower.contains("deleted_client")
    }

    pub fn parse_granted_scopes(raw: Option<&str>) -> Option<Vec<String>> {
        let scopes: Vec<String> = raw?
            .split_whitespace()
            .map(str::to_string)
            .collect();
        if scopes.is_empty() {
            None
        } else {
            Some(scopes)
        }
    }

    pub fn build_auth_url(
        redirect_uri: &str,
        state: &str,
        profile: OAuthClientProfile,
    ) -> Result<Url, OAuthError> {
        let mut url = Url::parse(Self::AUTH_URL).map_err(|_| OAuthError::InvalidUrl)?;
        url.query_pairs_mut()
            .append_pair("client_id", profile.client_id())
            .append_pair("redirect_uri", redirect_uri)
            .append_pair("response_type", "code")
            .append_pair("scope", &Self::SCOPES.join(" "))
            .append_pair("state", state)
            .append_pair("access_type", "offline")
            .append_pair("prompt", "consent select_account");
        Ok(url)
    }

    pub fn extract_code(input: &str) -> String {
        let trimmed = input.trim();
        if let Ok(url) = Url::parse(trimmed)
            && let Some((_, code)) = url.query_pairs().find(|(k, _)| k == "code")
                && !code.is_empty()
            {
                return code.into_owned();
            }
        if let Some(idx) = trimmed.find("code=") {
            let suffix = &trimmed[idx + 5..];
            let raw = suffix
                .split('&')
                .next()
                .unwrap_or(suffix)
                .split('#')
                .next()
                .unwrap_or(suffix);
            let dummy = format!("http://localhost/?code={raw}");
            if let Ok(url) = Url::parse(&dummy)
                && let Some((_, decoded)) = url.query_pairs().find(|(k, _)| k == "code")
            {
                return decoded.into_owned();
            }
            return raw.to_string();
        }
        trimmed.to_string()
    }

    pub async fn exchange_code(
        &self,
        code: &str,
        redirect_uri: &str,
        profile: OAuthClientProfile,
    ) -> Result<TokenInfo, OAuthError> {
        let form = [
            ("client_id", profile.client_id()),
            ("client_secret", profile.client_secret()),
            ("code", code),
            ("grant_type", "authorization_code"),
            ("redirect_uri", redirect_uri),
        ];
        let resp = self
            .client
            .post(&self.token_url)
            .timeout(Duration::from_secs(10))
            .form(&form)
            .send()
            .await
            .map_err(|e| OAuthError::Network(e.to_string()))?;

        let status = resp.status().as_u16();
        let body = resp.text().await.unwrap_or_default();
        if !(200..300).contains(&status) {
            return Err(OAuthError::HttpError(status, body));
        }

        let payload: GoogleTokenResponse =
            serde_json::from_str(&body).map_err(|e| OAuthError::Network(e.to_string()))?;
        let refresh_token = payload
            .refresh_token
            .filter(|s| !s.is_empty())
            .ok_or(OAuthError::MissingRefreshToken)?;

        let now = Utc::now().timestamp();
        let expires_in = payload.expires_in.unwrap_or(3600);
        Ok(TokenInfo {
            access_token: payload.access_token,
            refresh_token,
            expires_in,
            token_type: payload.token_type.unwrap_or_else(|| "Bearer".to_string()),
            expiry_timestamp: now + expires_in,
            project_id: None,
            id_token: payload.id_token,
            oauth_client_key: Some(profile.as_str().to_string()),
            is_gcp_tos: profile.is_gcp_tos(),
            granted_scopes: Self::parse_granted_scopes(payload.scope.as_deref()),
        })
    }

    pub async fn refresh_access_token(
        &self,
        refresh_token: &str,
        profile: OAuthClientProfile,
    ) -> Result<TokenInfo, OAuthError> {
        let form = [
            ("client_id", profile.client_id()),
            ("client_secret", profile.client_secret()),
            ("refresh_token", refresh_token),
            ("grant_type", "refresh_token"),
        ];
        let resp = self
            .client
            .post(&self.token_url)
            .timeout(Duration::from_secs(10))
            .form(&form)
            .send()
            .await
            .map_err(|e| OAuthError::Network(e.to_string()))?;

        let status = resp.status().as_u16();
        let body = resp.text().await.unwrap_or_default();
        if !(200..300).contains(&status) {
            return Err(OAuthError::HttpError(status, body));
        }

        let payload: GoogleTokenResponse =
            serde_json::from_str(&body).map_err(|e| OAuthError::Network(e.to_string()))?;
        let now = Utc::now().timestamp();
        let expires_in = payload.expires_in.unwrap_or(3600);
        Ok(TokenInfo {
            access_token: payload.access_token,
            refresh_token: payload
                .refresh_token
                .unwrap_or_else(|| refresh_token.to_string()),
            expires_in,
            token_type: payload.token_type.unwrap_or_else(|| "Bearer".to_string()),
            expiry_timestamp: now + expires_in,
            project_id: None,
            id_token: payload.id_token,
            oauth_client_key: Some(profile.as_str().to_string()),
            is_gcp_tos: profile.is_gcp_tos(),
            granted_scopes: Self::parse_granted_scopes(payload.scope.as_deref()),
        })
    }

    pub async fn fetch_user_info(&self, access_token: &str) -> Result<GoogleUserInfo, OAuthError> {
        let resp = self
            .client
            .get(&self.user_info_url)
            .timeout(Duration::from_secs(15))
            .bearer_auth(access_token)
            .send()
            .await
            .map_err(|e| OAuthError::Network(e.to_string()))?;

        let status = resp.status().as_u16();
        let body = resp.text().await.unwrap_or_default();
        if !(200..300).contains(&status) {
            return Err(OAuthError::HttpError(status, body));
        }
        serde_json::from_str(&body).map_err(|e| OAuthError::Network(e.to_string()))
    }
}

pub struct LocalOAuthCallbackServer {
    redirect_uri: String,
    result_rx: Mutex<Option<oneshot::Receiver<Result<String, OAuthError>>>>,
    cancel_tx: Mutex<Option<oneshot::Sender<()>>>,
}

impl LocalOAuthCallbackServer {
    pub async fn start(expected_state: String) -> Result<Self, OAuthError> {
        let listener = TcpListener::bind("127.0.0.1:0")
            .await
            .map_err(|e| OAuthError::ListenerFailed(e.to_string()))?;
        let port = listener
            .local_addr()
            .map_err(|e| OAuthError::ListenerFailed(e.to_string()))?
            .port();
        let redirect_uri = format!("http://127.0.0.1:{port}/oauth-callback");

        let (result_tx, result_rx) = oneshot::channel();
        let (cancel_tx, mut cancel_rx) = oneshot::channel();

        tokio::spawn(async move {
            let mut result_tx = Some(result_tx);
            loop {
                tokio::select! {
                    _ = &mut cancel_rx => {
                        if let Some(tx) = result_tx.take() {
                            let _ = tx.send(Err(OAuthError::CallbackCancelled));
                        }
                        break;
                    }
                    accepted = listener.accept() => {
                        let Ok((mut stream, _)) = accepted else {
                            break;
                        };
                        let mut buf = vec![0u8; 16384];
                        let n = stream.read(&mut buf).await.unwrap_or(0);
                        if n == 0 {
                            continue;
                        }
                        let req_text = String::from_utf8_lossy(&buf[..n]);
                        let outcome = Self::handle_request(&req_text, &expected_state);
                        match outcome {
                            RequestDecision::Ignore(status, html) => {
                                Self::write_http_response(&mut stream, status, &html).await;
                            }
                            RequestDecision::Finish(status, html, res) => {
                                Self::write_http_response(&mut stream, status, &html).await;
                                if let Some(tx) = result_tx.take() {
                                    let _ = tx.send(res);
                                }
                                break;
                            }
                        }
                    }
                }
            }
        });

        Ok(Self {
            redirect_uri,
            result_rx: Mutex::new(Some(result_rx)),
            cancel_tx: Mutex::new(Some(cancel_tx)),
        })
    }

    pub fn redirect_uri(&self) -> &str {
        &self.redirect_uri
    }

    pub async fn wait_for_code(&self) -> Result<String, OAuthError> {
        let rx = self.result_rx.lock().await.take();
        match rx {
            Some(rx) => rx.await.unwrap_or(Err(OAuthError::CallbackCancelled)),
            None => Err(OAuthError::CallbackCancelled),
        }
    }

    pub async fn cancel(&self) {
        if let Some(tx) = self.cancel_tx.lock().await.take() {
            let _ = tx.send(());
        }
    }

    fn handle_request(req_text: &str, expected_state: &str) -> RequestDecision {
        let Some(first_line) = req_text.lines().next() else {
            return RequestDecision::Ignore("400 Bad Request", Self::error_html("无效的回调请求"));
        };
        let parts: Vec<&str> = first_line.split_whitespace().collect();
        if parts.len() < 2 {
            return RequestDecision::Ignore("400 Bad Request", Self::error_html("无效的 HTTP 请求"));
        }
        let target = parts[1];
        let Ok(url) = Url::parse(&format!("http://127.0.0.1{target}")) else {
            return RequestDecision::Ignore("400 Bad Request", Self::error_html("无法解析回调参数"));
        };
        if url.path() == "/favicon.ico" {
            return RequestDecision::Ignore("404 Not Found", String::new());
        }

        let mut error_param: Option<String> = None;
        let mut state_param: Option<String> = None;
        let mut code_param: Option<String> = None;
        for (k, v) in url.query_pairs() {
            match k.as_ref() {
                "error" => error_param = Some(v.into_owned()),
                "state" => state_param = Some(v.into_owned()),
                "code" => code_param = Some(v.into_owned()),
                _ => {}
            }
        }

        if let Some(err) = error_param {
            return RequestDecision::Finish(
                "200 OK",
                Self::error_html(&format!("Google 授权失败: {err}")),
                Err(OAuthError::CallbackError(err)),
            );
        }

        if state_param.as_deref() != Some(expected_state) {
            return RequestDecision::Finish(
                "400 Bad Request",
                Self::error_html("State 校验失败，请重新发起授权"),
                Err(OAuthError::CallbackStateMismatch),
            );
        }

        match code_param.filter(|c| !c.is_empty()) {
            Some(code) => RequestDecision::Finish("200 OK", Self::success_html(), Ok(code)),
            None => RequestDecision::Ignore("400 Bad Request", Self::error_html("回调缺少 code 参数")),
        }
    }

    async fn write_http_response(stream: &mut tokio::net::TcpStream, status: &str, html: &str) {
        let body = html.as_bytes();
        let header = format!(
            "HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            body.len()
        );
        let _ = stream.write_all(header.as_bytes()).await;
        let _ = stream.write_all(body).await;
        let _ = stream.shutdown().await;
    }

    fn success_html() -> String {
        r#"<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>Antigravity Manager</title>
<style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0f172a;color:#f8fafc;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}.card{background:#1e293b;border:1px solid #334155;border-radius:16px;padding:32px 40px;text-align:center;max-width:420px;box-shadow:0 20px 50px rgba(0,0,0,.4)}h1{font-size:20px;margin:0 0 10px;color:#34d399}p{font-size:14px;color:#cbd5e1;margin:0}</style></head>
<body><div class="card"><h1>授权成功</h1><p>已将 Google OAuth 凭证传回 Antigravity Manager，你可以关闭此页面并返回应用。</p></div></body></html>"#.to_string()
    }

    fn error_html(message: &str) -> String {
        format!(
            r#"<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>Antigravity Manager</title>
<style>body{{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0f172a;color:#f8fafc;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}}.card{{background:#1e293b;border:1px solid #334155;border-radius:16px;padding:32px 40px;text-align:center;max-width:420px}}h1{{font-size:20px;margin:0 0 10px;color:#fb7185}}p{{font-size:14px;color:#cbd5e1;margin:0}}</style></head>
<body><div class="card"><h1>授权未完成</h1><p>{message}</p></div></body></html>"#
        )
    }
}

enum RequestDecision {
    Ignore(&'static str, String),
    Finish(&'static str, String, Result<String, OAuthError>),
}

use std::collections::HashSet;
use std::fs::File;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::Duration;

use agm_domain::{AccountBanInfo, BanProbeOutcome, QuotaFetchResult, QuotaParser, SubscriptionTier};
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::system::UserEnvironment;

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct HubFingerprint {
    pub version: String,
    pub changelist: String,
    pub user_agent: String,
    pub source: String,
    pub detected_path: Option<String>,
}

impl HubFingerprint {
    pub const BASELINE_VERSION: &'static str = "2.33.0";
    pub const BASELINE_CL: &'static str = "1023160026";

    pub fn build_user_agent(version: &str, changelist: &str) -> String {
        format!(
            "antigravity/hub/{version} (aidev_client; os_type=windows; arch=amd64; cl={changelist})"
        )
    }

    pub fn baseline() -> Self {
        Self {
            version: Self::BASELINE_VERSION.to_string(),
            changelist: Self::BASELINE_CL.to_string(),
            user_agent: Self::build_user_agent(Self::BASELINE_VERSION, Self::BASELINE_CL),
            source: "baseline".to_string(),
            detected_path: None,
        }
    }

    pub fn is_acceptable_hub_version(version: &str) -> bool {
        let parts: Vec<&str> = version.split('.').collect();
        parts.len() == 3
            && parts[0] == "2"
            && parts
                .iter()
                .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()))
    }

    pub fn detect_local() -> Self {
        #[cfg(target_os = "macos")]
        {
            let candidates = [
                PathBuf::from("/Applications/Antigravity.app"),
                UserEnvironment::home_dir().join("Applications/Antigravity.app"),
            ];
            for app_path in candidates {
                let plist_path = app_path.join("Contents/Info.plist");
                if let Some(version) = Self::extract_plist_short_version(&plist_path)
                    && Self::is_acceptable_hub_version(&version)
                {
                    let ls_path = app_path.join("Contents/Resources/bin/language_server");
                    if let Some(cl) = Self::extract_changelist(&ls_path) {
                        return Self {
                            user_agent: Self::build_user_agent(&version, &cl),
                            version,
                            changelist: cl,
                            source: "local".to_string(),
                            detected_path: Some(ls_path.to_string_lossy().into_owned()),
                        };
                    }
                }
            }
        }

        #[cfg(target_os = "windows")]
        {
            let mut roots = Vec::new();
            if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
                roots.push(PathBuf::from(&local_app).join("Programs\\Antigravity"));
                roots.push(PathBuf::from(local_app).join("Antigravity"));
            }
            if let Ok(pf) = std::env::var("ProgramFiles") {
                roots.push(PathBuf::from(pf).join("Antigravity"));
            }
            for root in roots {
                let pkg = root.join("resources\\app\\package.json");
                let ls = root.join("resources\\bin\\language_server.exe");
                if let Some(version) = Self::extract_package_json_version(&pkg)
                    && Self::is_acceptable_hub_version(&version)
                    && let Some(cl) = Self::extract_changelist(&ls)
                {
                    return Self {
                        user_agent: Self::build_user_agent(&version, &cl),
                        version,
                        changelist: cl,
                        source: "local".to_string(),
                        detected_path: Some(ls.to_string_lossy().into_owned()),
                    };
                }
            }
        }

        #[cfg(target_os = "linux")]
        {
            let roots = [
                PathBuf::from("/opt/Antigravity"),
                PathBuf::from("/usr/share/antigravity"),
                UserEnvironment::home_dir().join(".local/share/antigravity"),
            ];
            for root in roots {
                let pkg = root.join("resources/app/package.json");
                let ls = root.join("resources/bin/language_server");
                if let Some(version) = Self::extract_package_json_version(&pkg)
                    && Self::is_acceptable_hub_version(&version)
                    && let Some(cl) = Self::extract_changelist(&ls)
                {
                    return Self {
                        user_agent: Self::build_user_agent(&version, &cl),
                        version,
                        changelist: cl,
                        source: "local".to_string(),
                        detected_path: Some(ls.to_string_lossy().into_owned()),
                    };
                }
            }
        }

        Self::baseline()
    }

    #[cfg(target_os = "macos")]
    fn extract_plist_short_version(plist_path: &Path) -> Option<String> {
        let text = std::fs::read_to_string(plist_path).ok()?;
        let key_idx = text.find("<key>CFBundleShortVersionString</key>")?;
        let after = &text[key_idx..];
        let start = after.find("<string>")? + "<string>".len();
        let rest = &after[start..];
        let end = rest.find("</string>")?;
        Some(rest[..end].trim().to_string())
    }

    #[cfg(not(target_os = "macos"))]
    fn extract_package_json_version(pkg_path: &Path) -> Option<String> {
        let bytes = std::fs::read(pkg_path).ok()?;
        let val: Value = serde_json::from_slice(&bytes).ok()?;
        val.get("version")
            .and_then(Value::as_str)
            .map(str::to_string)
    }

    fn extract_changelist(path: &Path) -> Option<String> {
        let mut file = File::open(path).ok()?;
        let needle = b"changelist ";
        let chunk_size = 4 * 1024 * 1024;
        let mut chunk = vec![0u8; chunk_size];
        let mut carry = Vec::<u8>::new();

        loop {
            let n = file.read(&mut chunk).ok()?;
            if n == 0 {
                break;
            }
            let mut buffer = Vec::with_capacity(carry.len() + n);
            buffer.extend_from_slice(&carry);
            buffer.extend_from_slice(&chunk[..n]);

            let mut pos = 0;
            while let Some(rel) = buffer[pos..]
                .windows(needle.len())
                .position(|w| w == needle)
            {
                let start = pos + rel + needle.len();
                let mut idx = start;
                let mut digits = String::new();
                while idx < buffer.len() && buffer[idx].is_ascii_digit() {
                    digits.push(buffer[idx] as char);
                    idx += 1;
                }
                if (8..=12).contains(&digits.len()) {
                    return Some(digits);
                }
                pos = start;
            }

            if n < chunk_size {
                break;
            }
            let overlap = buffer.len().min(128);
            carry = buffer[buffer.len() - overlap..].to_vec();
        }
        None
    }
}

#[derive(Clone)]
pub struct QuotaEndpoints {
    pub load_project: Vec<String>,
    pub fetch_models: Vec<String>,
    pub quota_summary: Vec<String>,
    pub ban_probe: Vec<String>,
}

impl Default for QuotaEndpoints {
    fn default() -> Self {
        Self {
            load_project: vec![
                "https://daily-cloudcode-pa.googleapis.com/v1internal:loadCodeAssist".to_string(),
                "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:loadCodeAssist"
                    .to_string(),
                "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist".to_string(),
            ],
            fetch_models: vec![
                "https://daily-cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels"
                    .to_string(),
                "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:fetchAvailableModels"
                    .to_string(),
                "https://cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels".to_string(),
            ],
            quota_summary: vec![
                "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary"
                    .to_string(),
                "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary"
                    .to_string(),
                "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary"
                    .to_string(),
            ],
            ban_probe: vec![
                "https://daily-cloudcode-pa.googleapis.com/v1internal:generateContent".to_string(),
                "https://cloudcode-pa.googleapis.com/v1internal:generateContent".to_string(),
            ],
        }
    }
}

struct EndpointOutcome {
    data: Option<Vec<u8>>,
    status: u16,
    error_body: String,
    network_error: Option<String>,
}

#[derive(Clone)]
pub struct QuotaClient {
    client: Client,
    pub fingerprint: HubFingerprint,
    endpoints: QuotaEndpoints,
}

impl Default for QuotaClient {
    fn default() -> Self {
        Self::new(HubFingerprint::detect_local())
    }
}

impl QuotaClient {
    pub const PREFERRED_BAN_PROBE_MODELS: [&'static str; 5] = [
        "gemini-2.5-flash-lite",
        "gemini-3.1-flash-lite",
        "gemini-3.5-flash-lite",
        "gemini-2.5-flash",
        "gemini-3-flash",
    ];

    pub fn new(fingerprint: HubFingerprint) -> Self {
        let client = Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(20))
            .pool_max_idle_per_host(24)
            .build()
            .expect("reqwest client");
        Self {
            client,
            fingerprint,
            endpoints: QuotaEndpoints::default(),
        }
    }

    pub fn with_endpoints(fingerprint: HubFingerprint, endpoints: QuotaEndpoints) -> Self {
        let mut s = Self::new(fingerprint);
        s.endpoints = endpoints;
        s
    }

    pub fn select_probe_models(available_models: &[String]) -> Vec<String> {
        let available_set: HashSet<String> =
            available_models.iter().map(|m| m.to_lowercase()).collect();
        let mut ordered = Vec::new();
        for &preferred in &Self::PREFERRED_BAN_PROBE_MODELS {
            if available_set.contains(preferred) {
                ordered.push(preferred.to_string());
            }
        }
        for &preferred in &Self::PREFERRED_BAN_PROBE_MODELS {
            if !ordered.iter().any(|x| x == preferred) {
                ordered.push(preferred.to_string());
            }
        }
        ordered.truncate(2);
        ordered
    }

    pub async fn fetch_project_and_tier(
        &self,
        access_token: &str,
    ) -> (Option<String>, Option<String>, Option<String>) {
        let body = serde_json::to_vec(&json!({ "metadata": { "ideType": "ANTIGRAVITY" } }))
            .unwrap_or_default();
        for endpoint in &self.endpoints.load_project {
            let Some((status, data)) = self
                .post_raw_json(endpoint, access_token, &body, Duration::from_secs(10))
                .await
            else {
                continue;
            };
            if (200..300).contains(&status)
                && let Ok(obj) = serde_json::from_slice::<Value>(&data)
            {
                let pid = obj
                    .get("cloudaicompanionProject")
                    .and_then(Value::as_str)
                    .map(str::to_string);
                let raw_tier = obj
                    .get("paidTier")
                    .and_then(|t| t.get("id"))
                    .and_then(Value::as_str)
                    .or_else(|| {
                        obj.get("currentTier")
                            .and_then(|t| t.get("id"))
                            .and_then(Value::as_str)
                    })
                    .map(str::to_string);
                let normalized = raw_tier
                    .as_deref()
                    .map(|r| SubscriptionTier::from_raw(Some(r)).as_str().to_string());
                return (pid, normalized, raw_tier);
            }
            if status == 401 || status == 403 {
                return (None, None, None);
            }
        }
        (None, None, None)
    }

    pub async fn fetch_quota_safe(
        &self,
        access_token: &str,
        project_id: Option<&str>,
        include_models: bool,
    ) -> QuotaFetchResult {
        let payload = match project_id {
            Some(pid) => json!({ "project": pid }),
            None => json!({}),
        };
        let body = serde_json::to_vec(&payload).unwrap_or_default();

        let (mut summary_res, mut models_res) = if include_models {
            tokio::join!(
                self.post_first_ok(
                    &self.endpoints.quota_summary,
                    access_token,
                    &body,
                    Duration::from_secs(10)
                ),
                self.post_first_ok(
                    &self.endpoints.fetch_models,
                    access_token,
                    &body,
                    Duration::from_secs(10)
                )
            )
        } else {
            let s = self
                .post_first_ok(
                    &self.endpoints.quota_summary,
                    access_token,
                    &body,
                    Duration::from_secs(10),
                )
                .await;
            let m = EndpointOutcome {
                data: None,
                status: 0,
                error_body: String::new(),
                network_error: None,
            };
            (s, m)
        };

        let mut summary_json = summary_res
            .data
            .as_deref()
            .and_then(|d| serde_json::from_slice::<Value>(d).ok());
        let mut models_json = models_res
            .data
            .as_deref()
            .and_then(|d| serde_json::from_slice::<Value>(d).ok());

        if !include_models {
            let needs_models_backfill = match &summary_json {
                None => summary_res.status != 401 && summary_res.status != 403,
                Some(sj) => {
                    let parsed = QuotaParser::parse_single_quota_json(sj);
                    parsed.quota_groups.unwrap_or_default().iter().any(|g| {
                        g.buckets.iter().any(|b| {
                            b.is_five_hour_window()
                                && b.percentage() < 99.9
                                && b.reset_time.trim().is_empty()
                        })
                    })
                }
            };
            if needs_models_backfill {
                models_res = self
                    .post_first_ok(
                        &self.endpoints.fetch_models,
                        access_token,
                        &body,
                        Duration::from_secs(10),
                    )
                    .await;
                models_json = models_res
                    .data
                    .as_deref()
                    .and_then(|d| serde_json::from_slice::<Value>(d).ok());
            }
        }

        if summary_json.is_none()
            && models_json.is_some()
            && summary_res.status != 401
            && summary_res.status != 403
        {
            tokio::time::sleep(Duration::from_millis(250)).await;
            summary_res = self
                .post_first_ok(
                    &self.endpoints.quota_summary,
                    access_token,
                    &body,
                    Duration::from_secs(10),
                )
                .await;
            summary_json = summary_res
                .data
                .as_deref()
                .and_then(|d| serde_json::from_slice::<Value>(d).ok());
        }

        if summary_json.is_some() || models_json.is_some() {
            let merged =
                QuotaParser::merge_quota_responses(summary_json.as_ref(), models_json.as_ref());
            return QuotaFetchResult::Success(merged);
        }

        let status = if summary_res.status != 0 {
            summary_res.status
        } else {
            models_res.status
        };
        let err_body = if !summary_res.error_body.is_empty() {
            summary_res.error_body
        } else {
            models_res.error_body
        };
        let net_err = summary_res.network_error.or(models_res.network_error);

        if status == 401 {
            return QuotaFetchResult::Unauthorized;
        }
        if status == 403 {
            if let Some(ban_info) = AccountBanInfo::classify_upstream(403, &err_body) {
                return QuotaFetchResult::Banned(ban_info);
            }
            let lower = err_body.to_lowercase();
            if lower.contains("validation_required") || lower.contains("verify your account") {
                return QuotaFetchResult::NeedDisable {
                    reason: "账号需要人机验证 (403)".to_string(),
                    is_forbidden: false,
                    validation_url: QuotaParser::extract_first_url(&err_body),
                };
            }
            if err_body.contains("UNSUPPORTED_LOCATION") {
                return QuotaFetchResult::NeedDisable {
                    reason: "当前地区不支持 Gemini Code Assist (403)".to_string(),
                    is_forbidden: true,
                    validation_url: None,
                };
            }
            if err_body.contains("SUBSCRIPTION_REQUIRED") {
                return QuotaFetchResult::NeedDisable {
                    reason: "账号缺少有效订阅或计费权限 (403)".to_string(),
                    is_forbidden: true,
                    validation_url: None,
                };
            }
            return QuotaFetchResult::NeedDisable {
                reason: "Google 账号拒绝访问 (403)".to_string(),
                is_forbidden: true,
                validation_url: None,
            };
        }

        if let Some(net_err) = net_err {
            return QuotaFetchResult::TransientError(net_err);
        }
        let preview: String = err_body.chars().take(200).collect();
        QuotaFetchResult::TransientError(format!("配额查询失败 (HTTP {status}): {preview}"))
    }

    pub async fn probe_account_ban(
        &self,
        access_token: &str,
        project_id: Option<&str>,
        available_models: &[String],
        timeout: Duration,
    ) -> BanProbeOutcome {
        let candidate_models = Self::select_probe_models(available_models);

        for endpoint in &self.endpoints.ban_probe {
            let mut hit_network_or_server_failure = false;
            for model in &candidate_models {
                let req_payload = json!({
                    "project": project_id.unwrap_or("aicode-consumers"),
                    "model": model,
                    "request": {
                        "contents": [{"role": "user", "parts": [{"text": "hi"}]}],
                        "generationConfig": {"maxOutputTokens": 1}
                    }
                });
                let body = serde_json::to_vec(&req_payload).unwrap_or_default();
                let Some((status, data)) = self
                    .post_raw_json(endpoint, access_token, &body, timeout)
                    .await
                else {
                    hit_network_or_server_failure = true;
                    break;
                };

                let text = String::from_utf8_lossy(&data);
                let outcome = QuotaParser::classify_ban_probe_response(status, &text);
                if outcome != BanProbeOutcome::Unknown {
                    return outcome;
                }
                if status == 404 {
                    continue;
                }
                if status >= 500 {
                    hit_network_or_server_failure = true;
                    break;
                }
                break;
            }
            if !hit_network_or_server_failure {
                break;
            }
        }
        BanProbeOutcome::Unknown
    }

    async fn post_first_ok(
        &self,
        endpoints: &[String],
        access_token: &str,
        body: &[u8],
        timeout: Duration,
    ) -> EndpointOutcome {
        let mut last_status = 0;
        let mut last_err_body = String::new();
        let mut last_net_err = None;

        for endpoint in endpoints {
            let res = self
                .client
                .post(endpoint)
                .timeout(timeout)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("User-Agent", &self.fingerprint.user_agent)
                .header("Content-Type", "application/json")
                .body(body.to_vec())
                .send()
                .await;

            match res {
                Ok(resp) => {
                    let status = resp.status().as_u16();
                    last_status = status;
                    let bytes = resp.bytes().await.map(|b| b.to_vec()).unwrap_or_default();
                    if (200..300).contains(&status)
                        && serde_json::from_slice::<Value>(&bytes)
                            .ok()
                            .is_some_and(|v| v.is_object())
                    {
                        return EndpointOutcome {
                            data: Some(bytes),
                            status,
                            error_body: String::new(),
                            network_error: None,
                        };
                    }
                    last_err_body = String::from_utf8_lossy(&bytes).into_owned();
                    if status == 401 || status == 403 {
                        return EndpointOutcome {
                            data: None,
                            status,
                            error_body: last_err_body,
                            network_error: None,
                        };
                    }
                }
                Err(e) => {
                    last_net_err = Some(e.to_string());
                }
            }
        }

        EndpointOutcome {
            data: None,
            status: last_status,
            error_body: last_err_body,
            network_error: last_net_err,
        }
    }

    async fn post_raw_json(
        &self,
        endpoint: &str,
        access_token: &str,
        body: &[u8],
        timeout: Duration,
    ) -> Option<(u16, Vec<u8>)> {
        let resp = self
            .client
            .post(endpoint)
            .timeout(timeout)
            .header("Authorization", format!("Bearer {access_token}"))
            .header("User-Agent", &self.fingerprint.user_agent)
            .header("Content-Type", "application/json")
            .body(body.to_vec())
            .send()
            .await
            .ok()?;
        let status = resp.status().as_u16();
        let bytes = resp.bytes().await.ok()?.to_vec();
        Some((status, bytes))
    }
}

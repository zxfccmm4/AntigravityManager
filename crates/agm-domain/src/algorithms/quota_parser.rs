use std::sync::LazyLock;

use chrono::Utc;
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::models::account::{ModelQuota, QuotaBucket, QuotaGroup, QuotaSummary, parse_rfc3339_utc};

static URL_REGEX: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r#"https?://[^\s"'<>)}\]]+"#).expect("valid url regex"));

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct AccountBanInfo {
    pub code: String,
    pub message: String,
    pub appeal_url: Option<String>,
}

impl AccountBanInfo {
    pub fn classify_upstream(status: u16, body: &str) -> Option<Self> {
        if status != 403 {
            return None;
        }
        let lower = body.to_lowercase();

        if lower.contains("validation_required")
            || lower.contains("validation_url")
            || lower.contains("verify your account")
            || lower.contains("further action is required")
        {
            return None;
        }

        let ban_codes = [
            "tos_violation",
            "terms_of_service_violation",
            "policy_violation",
            "abuse_detected",
            "account_suspended",
            "account_banned",
            "user_disabled",
            "account_disabled",
            "consumer_suspended",
        ];
        let ban_phrases = [
            "violation of terms of service",
            "violation of the terms of service",
            "service has been disabled in this account",
            "account has been suspended",
            "account is suspended",
            "account has been disabled",
            "access has been revoked",
            "submit an appeal",
        ];

        let matched_code = ban_codes.iter().copied().find(|c| lower.contains(c));
        let matched_phrase = ban_phrases.iter().any(|p| lower.contains(p));
        if matched_code.is_none() && !matched_phrase {
            return None;
        }

        let mut message: String = body.trim().chars().take(500).collect();
        let mut code = matched_code
            .map(str::to_uppercase)
            .unwrap_or_else(|| "TOS_VIOLATION".to_string());
        let mut appeal_url: Option<String> = None;

        if let Ok(root) = serde_json::from_str::<Value>(body) {
            let err_obj = root.get("error").unwrap_or(&root);
            if let Some(m) = err_obj.get("message").and_then(Value::as_str)
                && !m.is_empty() {
                    message = m.to_string();
                }
            if let Some(details) = err_obj.get("details").and_then(Value::as_array) {
                for detail in details {
                    if let Some(reason) = detail.get("reason").and_then(Value::as_str)
                        && !reason.is_empty() {
                            code = reason.to_string();
                        }
                    if let Some(url) = detail
                        .get("metadata")
                        .and_then(|m| m.get("appeal_url"))
                        .and_then(Value::as_str)
                    {
                        appeal_url = Some(url.to_string());
                    }
                }
            }
        }

        Some(Self {
            code,
            message,
            appeal_url,
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum BanProbeOutcome {
    Banned {
        info: AccountBanInfo,
    },
    ValidationRequired {
        url: Option<String>,
        message: String,
    },
    Forbidden {
        code: String,
        message: String,
    },
    Unauthorized,
    NotBanned,
    Unknown,
}

#[derive(Debug, Clone, PartialEq)]
pub enum QuotaFetchResult {
    Success(QuotaSummary),
    Unauthorized,
    Banned(AccountBanInfo),
    NeedDisable {
        reason: String,
        is_forbidden: bool,
        validation_url: Option<String>,
    },
    TransientError(String),
}

pub struct QuotaParser;

impl QuotaParser {
    pub fn classify_ban_probe_response(status: u16, body: &str) -> BanProbeOutcome {
        if (200..300).contains(&status) {
            return if body.contains("\"candidates\"") {
                BanProbeOutcome::NotBanned
            } else {
                BanProbeOutcome::Unknown
            };
        }
        if status == 429 {
            return BanProbeOutcome::NotBanned;
        }
        if status == 401 {
            return BanProbeOutcome::Unauthorized;
        }
        if status == 403 {
            if let Some(info) = AccountBanInfo::classify_upstream(status, body) {
                return BanProbeOutcome::Banned { info };
            }
            let lower = body.to_lowercase();
            if lower.contains("validation_required")
                || lower.contains("validation_url")
                || lower.contains("verify your account")
                || lower.contains("further action is required")
            {
                return BanProbeOutcome::ValidationRequired {
                    url: Self::extract_first_url(body),
                    message: "账号需要人机验证 (403)".to_string(),
                };
            }
            if body.contains("UNSUPPORTED_LOCATION") {
                return BanProbeOutcome::Forbidden {
                    code: "UNSUPPORTED_LOCATION".to_string(),
                    message: "当前地区不支持 Gemini Code Assist (403)".to_string(),
                };
            }
            if body.contains("SUBSCRIPTION_REQUIRED") {
                return BanProbeOutcome::Forbidden {
                    code: "SUBSCRIPTION_REQUIRED".to_string(),
                    message: "账号缺少有效订阅或计费权限 (403)".to_string(),
                };
            }
            if lower.contains("permission_denied") {
                let message = Self::extract_error_message(body)
                    .unwrap_or_else(|| "Google 账号拒绝访问 (403)".to_string());
                return BanProbeOutcome::Forbidden {
                    code: "PERMISSION_DENIED".to_string(),
                    message,
                };
            }
        }
        BanProbeOutcome::Unknown
    }

    pub fn extract_error_message(body: &str) -> Option<String> {
        let root = serde_json::from_str::<Value>(body).ok()?;
        let err_obj = root.get("error").unwrap_or(&root);
        let msg = err_obj.get("message")?.as_str()?.trim();
        if msg.is_empty() {
            None
        } else {
            Some(msg.to_string())
        }
    }

    pub fn merge_quota_responses(
        summary_json: Option<&Value>,
        models_json: Option<&Value>,
    ) -> QuotaSummary {
        let mut combined = summary_json
            .map(Self::parse_single_quota_json)
            .unwrap_or_default();

        if let Some(mj) = models_json {
            let from_models = Self::parse_single_quota_json(mj);
            if combined.models.is_empty() && !from_models.models.is_empty() {
                combined.models = from_models.models;
            }
            if combined.quota_groups.is_none() && from_models.quota_groups.is_some() {
                combined.quota_groups = from_models.quota_groups;
            }
            if combined.subscription_tier.is_none() {
                combined.subscription_tier = from_models.subscription_tier;
            }
            if combined.gemini_percentage.is_none() {
                combined.gemini_percentage = from_models.gemini_percentage;
            }
            if combined.claude_percentage.is_none() {
                combined.claude_percentage = from_models.claude_percentage;
            }
        }

        let now = Utc::now();
        let now_ms = now.timestamp_millis();

        if let Some(groups) = combined.quota_groups.as_mut() {
            for group in groups.iter_mut() {
                let g_name = group.display_name.to_lowercase();
                let g_desc = group
                    .description
                    .as_deref()
                    .unwrap_or_default()
                    .to_lowercase();
                let is_claude = g_name.contains("claude")
                    || g_desc.contains("claude")
                    || g_name.contains("3p")
                    || g_desc.contains("3p");
                let is_gemini = (g_name.contains("gemini") || g_desc.contains("gemini"))
                    && !g_name.contains("argon");

                for bucket in &mut group.buckets {
                    if bucket.observed_at.is_none() {
                        bucket.observed_at = Some(now_ms);
                    }
                    if bucket.is_five_hour_window()
                        && bucket.percentage() < 99.9
                        && bucket.reset_time.trim().is_empty()
                    {
                        let candidate = combined.models.iter().find_map(|model| {
                            let lower = model.name.to_lowercase();
                            let matches = (is_claude
                                && (lower.contains("claude") || lower.contains("gpt")))
                                || (is_gemini
                                    && lower.contains("gemini")
                                    && !lower.starts_with("tab_"));
                            if !matches {
                                return None;
                            }
                            let reset = model.reset_time.as_deref()?.trim();
                            if reset.is_empty() {
                                return None;
                            }
                            let dt = parse_rfc3339_utc(reset)?;
                            let diff = (dt - now).num_seconds();
                            if diff > 0 && diff <= 24 * 3600 {
                                Some(reset.to_string())
                            } else {
                                None
                            }
                        });
                        if let Some(rst) = candidate {
                            bucket.reset_time = rst;
                        }
                    }
                }
            }
        }

        if combined.quota_groups.is_some() {
            combined.gemini_percentage = combined.effective_gemini_percentage();
            combined.claude_percentage = combined.effective_claude_percentage();
        }
        combined.last_updated = now.timestamp();
        combined
    }

    fn parse_f64(raw: Option<&Value>) -> Option<f64> {
        let v = raw?;
        if let Some(f) = v.as_f64() {
            return Some(f);
        }
        if let Some(i) = v.as_i64() {
            return Some(i as f64);
        }
        if let Some(u) = v.as_u64() {
            return Some(u as f64);
        }
        v.as_str()?.trim().parse::<f64>().ok()
    }

    fn parse_i64(raw: Option<&Value>) -> Option<i64> {
        let v = raw?;
        if let Some(i) = v.as_i64() {
            return Some(i);
        }
        if let Some(u) = v.as_u64() {
            return i64::try_from(u).ok();
        }
        v.as_str()?.trim().parse::<i64>().ok()
    }

    pub fn parse_single_quota_json(json: &Value) -> QuotaSummary {
        let mut models: Vec<ModelQuota> = Vec::new();
        let mut gemini_pct: Option<f64> = None;
        let mut claude_pct: Option<f64> = None;

        if let Some(arr) = json.get("models").and_then(Value::as_array) {
            for item in arr {
                let name = item
                    .get("name")
                    .and_then(Value::as_str)
                    .unwrap_or_default()
                    .to_string();
                let pct = Self::parse_f64(item.get("percentage"))
                    .unwrap_or(0.0)
                    .clamp(0.0, 100.0);
                let reset = item
                    .get("resetTime")
                    .or_else(|| item.get("reset_time"))
                    .and_then(Value::as_str)
                    .map(str::to_string);
                let display = item
                    .get("displayName")
                    .or_else(|| item.get("display_name"))
                    .and_then(Value::as_str)
                    .map(str::to_string);

                let lower = name.to_lowercase();
                if !lower.starts_with("tab_") {
                    if lower.contains("claude") || lower.contains("gpt") {
                        claude_pct = Some(claude_pct.map_or(pct, |cur| cur.min(pct)));
                    } else if lower.contains("gemini") {
                        gemini_pct = Some(gemini_pct.map_or(pct, |cur| cur.min(pct)));
                    }
                }
                models.push(ModelQuota {
                    name,
                    percentage: pct,
                    reset_time: reset,
                    display_name: display,
                });
            }
        } else if let Some(dict) = json.get("models").and_then(Value::as_object) {
            for (model_id, item) in dict {
                let display = item
                    .get("displayName")
                    .and_then(Value::as_str)
                    .map(str::to_string);
                let lower = model_id.to_lowercase();
                let is_disabled = lower.ends_with("-disabled")
                    || item
                        .get("disabled")
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                    || item
                        .get("isDisabled")
                        .and_then(Value::as_bool)
                        .unwrap_or(false)
                    || item
                        .get("is_disabled")
                        .and_then(Value::as_bool)
                        .unwrap_or(false);
                if is_disabled {
                    continue;
                }
                let is_internal_unmetered = lower.starts_with("tab_");
                let mut pct = 100.0;
                let mut reset: Option<String> = None;
                let mut has_quota_signal = false;

                if let Some(qinfo) = item.get("quotaInfo").and_then(Value::as_object) {
                    reset = qinfo
                        .get("resetTime")
                        .or_else(|| qinfo.get("reset_time"))
                        .and_then(Value::as_str)
                        .map(str::to_string);
                    if let Some(frac) = Self::parse_f64(
                        qinfo
                            .get("remainingFraction")
                            .or_else(|| qinfo.get("remaining_fraction")),
                    ) {
                        pct = (frac * 100.0).clamp(0.0, 100.0);
                        has_quota_signal = true;
                    } else if reset.as_deref().is_some_and(|r| !r.trim().is_empty()) {
                        // Proto3 JSON omits remainingFraction when it equals 0.0 (exhausted model).
                        pct = 0.0;
                        has_quota_signal = true;
                    }
                }

                if has_quota_signal && !is_internal_unmetered {
                    if lower.contains("claude") || lower.contains("gpt") {
                        claude_pct = Some(claude_pct.map_or(pct, |cur| cur.min(pct)));
                    } else if lower.contains("gemini") {
                        gemini_pct = Some(gemini_pct.map_or(pct, |cur| cur.min(pct)));
                    }
                }

                models.push(ModelQuota {
                    name: model_id.clone(),
                    percentage: pct,
                    reset_time: reset,
                    display_name: display,
                });
            }
            models.sort_by(|a, b| a.name.cmp(&b.name));
        }

        let sub_tier = json
            .get("subscriptionTier")
            .or_else(|| json.get("subscription_tier"))
            .and_then(Value::as_str)
            .map(str::to_string);

        let raw_groups = json
            .get("groups")
            .or_else(|| json.get("quotaGroups"))
            .or_else(|| json.get("quota_groups"))
            .and_then(Value::as_array);

        let groups = raw_groups.filter(|g| !g.is_empty()).map(|raw| {
            let now_ms = Utc::now().timestamp_millis();
            raw.iter()
                .map(|g| {
                    let buckets = g
                        .get("buckets")
                        .and_then(Value::as_array)
                        .map(|arr| {
                            arr.iter()
                                .map(|b| {
                                    let raw_frac = Self::parse_f64(
                                        b.get("remainingFraction")
                                            .or_else(|| b.get("remaining_fraction")),
                                    )
                                    .unwrap_or(0.0);
                                    QuotaBucket {
                                        bucket_id: b
                                            .get("bucketId")
                                            .or_else(|| b.get("bucket_id"))
                                            .and_then(Value::as_str)
                                            .unwrap_or_default()
                                            .to_string(),
                                        window: b
                                            .get("window")
                                            .and_then(Value::as_str)
                                            .unwrap_or_default()
                                            .to_string(),
                                        remaining_fraction: raw_frac.clamp(0.0, 1.0),
                                        reset_time: b
                                            .get("resetTime")
                                            .or_else(|| b.get("reset_time"))
                                            .and_then(Value::as_str)
                                            .unwrap_or_default()
                                            .to_string(),
                                        observed_at: Some(
                                            Self::parse_i64(
                                                b.get("observedAt")
                                                    .or_else(|| b.get("observed_at")),
                                            )
                                            .unwrap_or(now_ms),
                                        ),
                                        display_name: b
                                            .get("displayName")
                                            .or_else(|| b.get("display_name"))
                                            .and_then(Value::as_str)
                                            .map(str::to_string),
                                        description: b
                                            .get("description")
                                            .and_then(Value::as_str)
                                            .map(str::to_string),
                                    }
                                })
                                .collect()
                        })
                        .unwrap_or_default();

                    QuotaGroup {
                        display_name: g
                            .get("displayName")
                            .or_else(|| g.get("display_name"))
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_string(),
                        description: g
                            .get("description")
                            .and_then(Value::as_str)
                            .map(str::to_string),
                        buckets,
                    }
                })
                .collect()
        });

        QuotaSummary {
            gemini_percentage: gemini_pct,
            claude_percentage: claude_pct,
            subscription_tier: sub_tier.clone(),
            raw_tier: sub_tier,
            is_forbidden: false,
            forbidden_reason: None,
            quota_groups: groups,
            models,
            last_updated: Utc::now().timestamp(),
        }
    }

    pub fn extract_first_url(text: &str) -> Option<String> {
        let m = URL_REGEX.find(text)?;
        let raw = m
            .as_str()
            .trim_end_matches(['.', ',', ';', ':', '!', '?']);
        if raw.is_empty() {
            None
        } else {
            Some(raw.to_string())
        }
    }
}

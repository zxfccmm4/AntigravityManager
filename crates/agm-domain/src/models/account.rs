use chrono::{DateTime, Utc};
use serde::{Deserialize, Deserializer, Serialize};
use uuid::Uuid;

use crate::models::config::{ModelPoolPreference, QuotaDisplayWindow};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TargetHost {
    App,
    Ide,
    Plugin,
    Agy,
    All,
}

impl TargetHost {
    pub const INDIVIDUAL: [TargetHost; 4] = [
        TargetHost::App,
        TargetHost::Ide,
        TargetHost::Plugin,
        TargetHost::Agy,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::App => "app",
            Self::Ide => "ide",
            Self::Plugin => "plugin",
            Self::Agy => "agy",
            Self::All => "all",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::App => "App",
            Self::Ide => "IDE",
            Self::Plugin => "ACP",
            Self::Agy => "CLI",
            Self::All => "全部",
        }
    }

    pub fn full_title(self) -> &'static str {
        match self {
            Self::App => "Antigravity App",
            Self::Ide => "Antigravity IDE",
            Self::Plugin => "VS Code / Cursor ACP",
            Self::Agy => "Antigravity CLI (agy)",
            Self::All => "全部 4 宿主",
        }
    }
}

fn default_expires_in() -> i64 {
    3600
}

fn default_token_type() -> String {
    "Bearer".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct TokenInfo {
    #[serde(default)]
    pub access_token: String,
    #[serde(default)]
    pub refresh_token: String,
    #[serde(default = "default_expires_in")]
    pub expires_in: i64,
    #[serde(default = "default_token_type")]
    pub token_type: String,
    #[serde(default)]
    pub expiry_timestamp: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub project_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub id_token: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub oauth_client_key: Option<String>,
    #[serde(default)]
    pub is_gcp_tos: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub granted_scopes: Option<Vec<String>>,
}

impl TokenInfo {
    pub const AICODE_SCOPE: &'static str = "https://www.googleapis.com/auth/aicode";

    pub fn new(access_token: impl Into<String>, refresh_token: impl Into<String>) -> Self {
        let now = Utc::now().timestamp();
        Self {
            access_token: access_token.into(),
            refresh_token: refresh_token.into(),
            expires_in: 3600,
            token_type: "Bearer".to_string(),
            expiry_timestamp: now + 3600,
            project_id: None,
            id_token: None,
            oauth_client_key: Some("antigravity".to_string()),
            is_gcp_tos: false,
            granted_scopes: None,
        }
    }

    pub fn has_aicode_scope(&self) -> Option<bool> {
        self.granted_scopes
            .as_ref()
            .map(|scopes| scopes.iter().any(|s| s == Self::AICODE_SCOPE))
    }

    pub fn is_expired_or_expiring_soon(&self) -> bool {
        !self.is_fresh_for_slot(300)
    }

    pub fn is_fresh_for_slot(&self, min_remaining_secs: i64) -> bool {
        if self.access_token.is_empty() {
            return false;
        }
        let now = Utc::now().timestamp();
        let expiry_secs = if self.expiry_timestamp > 10_000_000_000 {
            self.expiry_timestamp / 1000
        } else {
            self.expiry_timestamp
        };
        expiry_secs > now + min_remaining_secs
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct DeviceProfile {
    pub machine_id: String,
    pub mac_machine_id: String,
    pub dev_device_id: String,
    pub sqm_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct DeviceProfileSnapshot {
    pub id: String,
    pub label: String,
    pub created_at: i64,
    pub profile: DeviceProfile,
}

impl DeviceProfileSnapshot {
    pub fn new(label: impl Into<String>, profile: DeviceProfile) -> Self {
        Self {
            id: Uuid::new_v4().to_string(),
            label: label.into(),
            created_at: Utc::now().timestamp(),
            profile,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct QuotaBucket {
    #[serde(default, alias = "bucketId")]
    pub bucket_id: String,
    #[serde(default)]
    pub window: String,
    #[serde(default, alias = "remainingFraction")]
    pub remaining_fraction: f64,
    #[serde(default, alias = "resetTime")]
    pub reset_time: String,
    #[serde(default, alias = "observedAt", skip_serializing_if = "Option::is_none")]
    pub observed_at: Option<i64>,
    #[serde(default, alias = "displayName", skip_serializing_if = "Option::is_none")]
    pub display_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description: Option<String>,
}

impl QuotaBucket {
    pub fn percentage(&self) -> f64 {
        (self.remaining_fraction * 100.0).clamp(0.0, 100.0)
    }

    pub fn is_five_hour_window(&self) -> bool {
        let w = self.window.to_lowercase();
        let b = self.bucket_id.to_lowercase();
        let d = self
            .display_name
            .as_deref()
            .unwrap_or_default()
            .to_lowercase();
        w == "5h"
            || w == "five_hour"
            || w == "5_hour"
            || w.contains("5h")
            || b.ends_with("-5h")
            || b.contains("five_hour")
            || d.contains("five hour")
            || d.contains("5-hour")
    }

    pub fn is_weekly_window(&self) -> bool {
        let w = self.window.to_lowercase();
        let b = self.bucket_id.to_lowercase();
        let d = self
            .display_name
            .as_deref()
            .unwrap_or_default()
            .to_lowercase();
        w == "weekly"
            || w == "7d"
            || w == "seven_day"
            || w.contains("week")
            || b.ends_with("-weekly")
            || b.ends_with("-7d")
            || d.contains("weekly")
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct QuotaGroup {
    #[serde(default, alias = "displayName")]
    pub display_name: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description: Option<String>,
    #[serde(default)]
    pub buckets: Vec<QuotaBucket>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct ModelQuota {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub percentage: f64,
    #[serde(default, alias = "resetTime", skip_serializing_if = "Option::is_none")]
    pub reset_time: Option<String>,
    #[serde(default, alias = "displayName", skip_serializing_if = "Option::is_none")]
    pub display_name: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct DualPoolWindowSnapshot {
    pub five_hour_percent: Option<f64>,
    pub five_hour_reset_time: Option<String>,
    pub weekly_percent: Option<f64>,
    pub weekly_reset_time: Option<String>,
}

impl DualPoolWindowSnapshot {
    pub fn effective_percent(&self) -> Option<f64> {
        match (self.five_hour_percent, self.weekly_percent) {
            (Some(a), Some(b)) => Some(a.min(b)),
            (Some(a), None) => Some(a),
            (None, Some(b)) => Some(b),
            (None, None) => None,
        }
    }

    pub fn percent_for(&self, window: QuotaDisplayWindow) -> Option<f64> {
        match window {
            QuotaDisplayWindow::FiveHour => self.five_hour_percent.or(self.weekly_percent),
            QuotaDisplayWindow::Weekly => self.weekly_percent.or(self.five_hour_percent),
            QuotaDisplayWindow::Bottleneck => self.effective_percent(),
        }
    }

    pub fn reset_time_for(&self, window: QuotaDisplayWindow) -> Option<&str> {
        match window {
            QuotaDisplayWindow::FiveHour => {
                if self.five_hour_percent.is_some() {
                    self.five_hour_reset_time.as_deref()
                } else {
                    self.weekly_reset_time.as_deref()
                }
            }
            QuotaDisplayWindow::Weekly => {
                if self.weekly_percent.is_some() {
                    self.weekly_reset_time.as_deref()
                } else {
                    self.five_hour_reset_time.as_deref()
                }
            }
            QuotaDisplayWindow::Bottleneck => match (self.five_hour_percent, self.weekly_percent) {
                (Some(a), Some(b)) => {
                    if a <= b {
                        self.five_hour_reset_time.as_deref()
                    } else {
                        self.weekly_reset_time.as_deref()
                    }
                }
                (Some(_), None) => self.five_hour_reset_time.as_deref(),
                (None, Some(_)) => self.weekly_reset_time.as_deref(),
                (None, None) => None,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct QuotaSummary {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub gemini_percentage: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub claude_percentage: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub subscription_tier: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub raw_tier: Option<String>,
    #[serde(default)]
    pub is_forbidden: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub forbidden_reason: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub quota_groups: Option<Vec<QuotaGroup>>,
    #[serde(default)]
    pub models: Vec<ModelQuota>,
    #[serde(default)]
    pub last_updated: i64,
}

pub fn parse_rfc3339_utc(raw: &str) -> Option<DateTime<Utc>> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    DateTime::parse_from_rfc3339(trimmed)
        .ok()
        .map(|dt| dt.with_timezone(&Utc))
}

impl QuotaSummary {
    pub fn dual_pool_snapshot(&self, pool: ModelPoolPreference) -> DualPoolWindowSnapshot {
        if let Some(groups) = &self.quota_groups {
            for group in groups {
                let name = group.display_name.to_lowercase();
                let desc = group
                    .description
                    .as_deref()
                    .unwrap_or_default()
                    .to_lowercase();
                let bucket_ids: Vec<String> = group
                    .buckets
                    .iter()
                    .map(|b| b.bucket_id.to_lowercase())
                    .collect();

                let is_claude = name.contains("claude")
                    || desc.contains("claude")
                    || name.contains("3p")
                    || desc.contains("3p")
                    || bucket_ids
                        .iter()
                        .any(|id| id.contains("claude") || id.contains("3p"));
                let is_gemini = (name.contains("gemini")
                    || desc.contains("gemini")
                    || bucket_ids.iter().any(|id| id.contains("gemini")))
                    && !name.contains("argon");

                let matches = match pool {
                    ModelPoolPreference::Claude => is_claude,
                    ModelPoolPreference::Gemini => is_gemini,
                    ModelPoolPreference::Balanced => is_claude || is_gemini,
                };

                if matches {
                    let b5 = group.buckets.iter().find(|b| b.is_five_hour_window());
                    let bw = group.buckets.iter().find(|b| b.is_weekly_window());
                    if b5.is_some() || bw.is_some() {
                        return DualPoolWindowSnapshot {
                            five_hour_percent: b5.map(QuotaBucket::percentage),
                            five_hour_reset_time: b5
                                .filter(|b| !b.reset_time.is_empty())
                                .map(|b| b.reset_time.clone()),
                            weekly_percent: bw.map(QuotaBucket::percentage),
                            weekly_reset_time: bw
                                .filter(|b| !b.reset_time.is_empty())
                                .map(|b| b.reset_time.clone()),
                        };
                    }
                }
            }
        }

        let fallback_pct = if pool == ModelPoolPreference::Claude {
            self.effective_claude_percentage()
        } else {
            self.effective_gemini_percentage()
        };

        let fallback_reset = self
            .models
            .iter()
            .filter(|m| {
                let l = m.name.to_lowercase();
                if l.starts_with("tab_") {
                    return false;
                }
                let matches = if pool == ModelPoolPreference::Claude {
                    l.contains("claude") || l.contains("gpt")
                } else {
                    l.contains("gemini")
                };
                matches
                    && m.reset_time
                        .as_deref()
                        .is_some_and(|rt| !rt.trim().is_empty())
            })
            .min_by(|a, b| a.percentage.total_cmp(&b.percentage))
            .and_then(|m| m.reset_time.clone());

        DualPoolWindowSnapshot {
            five_hour_percent: fallback_pct,
            five_hour_reset_time: fallback_reset,
            weekly_percent: None,
            weekly_reset_time: None,
        }
    }

    pub fn gemini_percentage_for(&self, window: QuotaDisplayWindow) -> Option<f64> {
        self.dual_pool_snapshot(ModelPoolPreference::Gemini)
            .percent_for(window)
    }

    pub fn claude_percentage_for(&self, window: QuotaDisplayWindow) -> Option<f64> {
        self.dual_pool_snapshot(ModelPoolPreference::Claude)
            .percent_for(window)
    }

    pub fn effective_gemini_percentage(&self) -> Option<f64> {
        if let Some(groups) = &self.quota_groups {
            for group in groups {
                let name = group.display_name.to_lowercase();
                let desc = group
                    .description
                    .as_deref()
                    .unwrap_or_default()
                    .to_lowercase();
                if (name.contains("gemini") || desc.contains("gemini")) && !name.contains("argon") {
                    let b5 = group
                        .buckets
                        .iter()
                        .find(|b| b.is_five_hour_window())
                        .map(QuotaBucket::percentage);
                    let bw = group
                        .buckets
                        .iter()
                        .find(|b| b.is_weekly_window())
                        .map(QuotaBucket::percentage);
                    if let Some(eff) = (DualPoolWindowSnapshot {
                        five_hour_percent: b5,
                        five_hour_reset_time: None,
                        weekly_percent: bw,
                        weekly_reset_time: None,
                    })
                    .effective_percent()
                    {
                        return Some(eff);
                    }
                }
            }
        }
        if let Some(p) = self.gemini_percentage {
            return Some(p);
        }
        self.models
            .iter()
            .filter(|m| {
                let l = m.name.to_lowercase();
                l.contains("gemini") && !l.starts_with("tab_")
            })
            .map(|m| m.percentage)
            .min_by(f64::total_cmp)
    }

    pub fn effective_claude_percentage(&self) -> Option<f64> {
        if let Some(groups) = &self.quota_groups {
            for group in groups {
                let name = group.display_name.to_lowercase();
                let desc = group
                    .description
                    .as_deref()
                    .unwrap_or_default()
                    .to_lowercase();
                if name.contains("claude")
                    || desc.contains("claude")
                    || name.contains("3p")
                    || desc.contains("3p")
                {
                    let b5 = group
                        .buckets
                        .iter()
                        .find(|b| b.is_five_hour_window())
                        .map(QuotaBucket::percentage);
                    let bw = group
                        .buckets
                        .iter()
                        .find(|b| b.is_weekly_window())
                        .map(QuotaBucket::percentage);
                    if let Some(eff) = (DualPoolWindowSnapshot {
                        five_hour_percent: b5,
                        five_hour_reset_time: None,
                        weekly_percent: bw,
                        weekly_reset_time: None,
                    })
                    .effective_percent()
                    {
                        return Some(eff);
                    }
                }
            }
        }
        if let Some(p) = self.claude_percentage {
            return Some(p);
        }
        self.models
            .iter()
            .filter(|m| {
                let l = m.name.to_lowercase();
                (l.contains("claude") || l.contains("gpt")) && !l.starts_with("tab_")
            })
            .map(|m| m.percentage)
            .min_by(f64::total_cmp)
    }

    pub fn has_expired_reset_window(&self, now: DateTime<Utc>) -> bool {
        if self.last_updated <= 0 {
            return false;
        }
        let Some(updated_date) = DateTime::from_timestamp(self.last_updated, 0) else {
            return false;
        };
        if let Some(groups) = &self.quota_groups {
            for group in groups {
                for bucket in &group.buckets {
                    if bucket.percentage() < 99.9 && !bucket.reset_time.is_empty()
                        && let Some(reset_date) = parse_rfc3339_utc(&bucket.reset_time)
                            && reset_date <= now && updated_date < reset_date {
                                return true;
                            }
                }
            }
        }
        false
    }

    pub fn normalized_tier(&self) -> SubscriptionTier {
        SubscriptionTier::from_raw(
            self.subscription_tier
                .as_deref()
                .or(self.raw_tier.as_deref()),
        )
    }

    pub fn earliest_reset_date(&self, now: DateTime<Utc>) -> Option<DateTime<Utc>> {
        let mut dates: Vec<DateTime<Utc>> = Vec::new();
        if let Some(groups) = &self.quota_groups {
            for group in groups {
                for bucket in &group.buckets {
                    if let Some(dt) = parse_rfc3339_utc(&bucket.reset_time) {
                        dates.push(dt);
                    }
                }
            }
        }
        for model in &self.models {
            if let Some(rt) = model.reset_time.as_deref()
                && let Some(dt) = parse_rfc3339_utc(rt) {
                    dates.push(dt);
                }
        }
        dates.into_iter().filter(|d| *d > now).min()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SubscriptionTier {
    #[serde(rename = "ULTRA")]
    Ultra,
    #[serde(rename = "PRO")]
    Pro,
    #[serde(rename = "ENTERPRISE")]
    Enterprise,
    #[serde(rename = "FREE")]
    Free,
}

impl SubscriptionTier {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ultra => "ULTRA",
            Self::Pro => "PRO",
            Self::Enterprise => "ENTERPRISE",
            Self::Free => "FREE",
        }
    }

    pub fn rank(self) -> i32 {
        match self {
            Self::Ultra => 4,
            Self::Pro => 3,
            Self::Enterprise => 2,
            Self::Free => 1,
        }
    }

    pub fn from_raw(raw: Option<&str>) -> Self {
        let Some(raw) = raw else { return Self::Free };
        let upper = raw.trim().to_uppercase();
        if upper.contains("ULTRA") || upper.contains("HELIUM") {
            return Self::Ultra;
        }
        if upper.contains("ENTERPRISE") || upper.contains("PAYGO") {
            return Self::Enterprise;
        }
        if upper.contains("PRO") || upper.contains("PREMIUM") || upper.contains("STANDARD") {
            return Self::Pro;
        }
        Self::Free
    }
}

fn default_uuid() -> String {
    Uuid::new_v4().to_string()
}

fn default_priority() -> i32 {
    50
}

fn default_now_secs() -> i64 {
    Utc::now().timestamp()
}

fn deserialize_clamped_priority<'de, D>(deserializer: D) -> Result<i32, D::Error>
where
    D: Deserializer<'de>,
{
    let val = Option::<i32>::deserialize(deserializer)?.unwrap_or(50);
    Ok(val.clamp(1, 100))
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Account {
    #[serde(default = "default_uuid")]
    pub id: String,
    pub email: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(
        default = "default_priority",
        deserialize_with = "deserialize_clamped_priority"
    )]
    pub priority: i32,
    pub token: TokenInfo,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub device_profile: Option<DeviceProfile>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub quota: Option<QuotaSummary>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub disabled: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub disabled_reason: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub disabled_at: Option<i64>,
    #[serde(default)]
    pub banned: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub banned_reason: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub banned_at: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub banned_code: Option<String>,
    #[serde(default)]
    pub validation_blocked: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub validation_blocked_until: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub validation_url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ban_appeal_url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ban_checked_at: Option<i64>,
    #[serde(default = "default_now_secs")]
    pub created_at: i64,
    #[serde(default)]
    pub last_used: i64,
}

impl Account {
    pub fn new(email: impl Into<String>, token: TokenInfo) -> Self {
        Self {
            id: Uuid::new_v4().to_string(),
            email: email.into(),
            name: None,
            priority: 50,
            token,
            device_profile: None,
            quota: None,
            tags: Vec::new(),
            disabled: false,
            disabled_reason: None,
            disabled_at: None,
            banned: false,
            banned_reason: None,
            banned_at: None,
            banned_code: None,
            validation_blocked: false,
            validation_blocked_until: None,
            validation_url: None,
            ban_appeal_url: None,
            ban_checked_at: None,
            created_at: Utc::now().timestamp(),
            last_used: 0,
        }
    }

    pub fn is_restricted(&self) -> bool {
        self.disabled
            || self.banned
            || self.validation_blocked
            || self.quota.as_ref().is_some_and(|q| q.is_forbidden)
    }

    pub fn restriction_badge_text(&self) -> Option<&'static str> {
        if self.banned {
            return Some("已封禁");
        }
        if self.validation_blocked {
            return Some("需验证");
        }
        if self.quota.as_ref().is_some_and(|q| q.is_forbidden) {
            return Some("拒绝访问");
        }
        if self.disabled {
            return Some("已禁用");
        }
        None
    }

    pub fn restriction_reason(&self) -> Option<String> {
        if self.banned {
            if let Some(reason) = self.banned_reason.as_deref().map(str::trim)
                && !reason.is_empty() {
                    return Some(reason.to_string());
                }
            if let Some(code) = self.banned_code.as_deref()
                && !code.is_empty() {
                    return Some(format!("账号已被封禁 ({code})"));
                }
            return Some("账号已被封禁 (TOS_VIOLATION)".to_string());
        }
        if let Some(q) = &self.quota
            && q.is_forbidden {
                return Some(
                    q.forbidden_reason
                        .clone()
                        .unwrap_or_else(|| "Forbidden (403)".to_string()),
                );
            }
        if self.validation_blocked {
            return Some("账号需要人机验证 (403)".to_string());
        }
        if self.disabled {
            return Some(
                self.disabled_reason
                    .clone()
                    .unwrap_or_else(|| "账号已禁用".to_string()),
            );
        }
        None
    }

    pub fn display_title(&self) -> String {
        if let Some(name) = self.name.as_deref().map(str::trim)
            && !name.is_empty() {
                return name.to_string();
            }
        self.email
            .split('@')
            .next()
            .map(str::to_string)
            .unwrap_or_else(|| self.email.clone())
    }

    pub fn tier(&self) -> SubscriptionTier {
        self.quota
            .as_ref()
            .map(QuotaSummary::normalized_tier)
            .unwrap_or(SubscriptionTier::Free)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountSummary {
    pub id: String,
    pub email: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(default = "default_priority")]
    pub priority: i32,
    #[serde(default)]
    pub disabled: bool,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub created_at: i64,
    #[serde(default)]
    pub last_used: i64,
}

impl From<&Account> for AccountSummary {
    fn from(account: &Account) -> Self {
        Self {
            id: account.id.clone(),
            email: account.email.clone(),
            name: account.name.clone(),
            priority: account.priority,
            disabled: account.disabled,
            tags: account.tags.clone(),
            created_at: account.created_at,
            last_used: account.last_used,
        }
    }
}

fn default_index_version() -> String {
    "2.0".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountIndexFile {
    #[serde(default = "default_index_version")]
    pub version: String,
    #[serde(default)]
    pub accounts: Vec<AccountSummary>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_account_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_classic_account_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_ide_account_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_agy_account_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_acp_account_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pinned_keychain_account_id: Option<String>,
}

impl Default for AccountIndexFile {
    fn default() -> Self {
        Self {
            version: "2.0".to_string(),
            accounts: Vec::new(),
            current_account_id: None,
            current_classic_account_id: None,
            current_ide_account_id: None,
            current_agy_account_id: None,
            current_acp_account_id: None,
            pinned_keychain_account_id: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AccountBackupBundle {
    pub format_version: String,
    pub exported_at: i64,
    pub source: String,
    pub accounts: Vec<Account>,
}

impl AccountBackupBundle {
    pub fn new(accounts: Vec<Account>) -> Self {
        Self {
            format_version: "1.0".to_string(),
            exported_at: Utc::now().timestamp(),
            source: "AntigravityManager-Rust".to_string(),
            accounts,
        }
    }
}

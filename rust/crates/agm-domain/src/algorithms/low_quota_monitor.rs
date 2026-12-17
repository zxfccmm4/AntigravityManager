use std::collections::{HashMap, HashSet};

use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::algorithms::smart_pick::{
    AccountSelectionFilter, SmartPickEngine, SmartPickRecommendation,
};
use crate::models::account::{Account, TargetHost};
use crate::models::config::{AppConfig, ModelPoolPreference};
use crate::models::telemetry::HostActiveStatus;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LowQuotaPoolKind {
    #[serde(rename = "gemini5h")]
    Gemini5h,
    #[serde(rename = "claude5h")]
    Claude5h,
}

impl LowQuotaPoolKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Gemini5h => "gemini5h",
            Self::Claude5h => "claude5h",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Gemini5h => "Gemini 5h",
            Self::Claude5h => "Claude 5h",
        }
    }

    pub fn pool_preference(self) -> ModelPoolPreference {
        match self {
            Self::Gemini5h => ModelPoolPreference::Gemini,
            Self::Claude5h => ModelPoolPreference::Claude,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LowQuotaBreach {
    pub pool: LowQuotaPoolKind,
    pub current_percent: f64,
    pub reset_time_iso: Option<String>,
}

impl LowQuotaBreach {
    pub fn formatted_summary(&self) -> String {
        let pct_str = if self.current_percent <= 0.001 {
            "0%".to_string()
        } else if self.current_percent < 10.0
            && (self.current_percent - self.current_percent.round()).abs() >= 0.05
        {
            format!("{:.1}%", self.current_percent)
        } else {
            format!("{}%", self.current_percent.round() as i64)
        };
        format!("{} {pct_str}", self.pool.display_name())
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LowQuotaAlertPayload {
    pub id: String,
    pub fingerprint: String,
    pub account: Account,
    pub affected_hosts: Vec<TargetHost>,
    pub switch_target: TargetHost,
    pub breaches: Vec<LowQuotaBreach>,
    pub threshold_percent: i32,
    pub recommended_candidate: Option<SmartPickRecommendation>,
    pub auto_switch_enabled: bool,
    pub auto_switch_delay_seconds: i32,
    pub is_preview: bool,
}

impl LowQuotaAlertPayload {
    pub fn breach_summary_text(&self) -> String {
        self.breaches
            .iter()
            .map(LowQuotaBreach::formatted_summary)
            .collect::<Vec<_>>()
            .join(" · ")
    }

    pub fn scope_label(&self) -> String {
        if self.switch_target == TargetHost::All {
            return "全部宿主".to_string();
        }
        if self.affected_hosts.len() == 1 {
            return self.affected_hosts[0].full_title().to_string();
        }
        self.affected_hosts
            .iter()
            .map(|h| h.display_name())
            .collect::<Vec<_>>()
            .join(" / ")
    }
}

pub struct LowQuotaMonitor;

impl LowQuotaMonitor {
    pub fn five_hour_breaches(account: &Account, threshold_percent: i32) -> Vec<LowQuotaBreach> {
        let Some(quota) = &account.quota else {
            return Vec::new();
        };
        let threshold = f64::from(threshold_percent.clamp(1, 50));
        let mut breaches = Vec::new();

        let g_snap = quota.dual_pool_snapshot(ModelPoolPreference::Gemini);
        if let Some(g5) = g_snap.five_hour_percent
            && g5 <= threshold {
                breaches.push(LowQuotaBreach {
                    pool: LowQuotaPoolKind::Gemini5h,
                    current_percent: g5,
                    reset_time_iso: g_snap.five_hour_reset_time,
                });
            }

        let c_snap = quota.dual_pool_snapshot(ModelPoolPreference::Claude);
        if let Some(c5) = c_snap.five_hour_percent
            && c5 <= threshold {
                breaches.push(LowQuotaBreach {
                    pool: LowQuotaPoolKind::Claude5h,
                    current_percent: c5,
                    reset_time_iso: c_snap.five_hour_reset_time,
                });
            }

        breaches
    }

    pub fn fingerprint(
        account_id: &str,
        breaches: &[LowQuotaBreach],
        threshold_percent: i32,
    ) -> String {
        let mut sorted: Vec<&LowQuotaBreach> = breaches.iter().collect();
        sorted.sort_by_key(|b| b.pool.as_str());
        let parts = sorted
            .into_iter()
            .map(|b| {
                format!(
                    "{}:{}",
                    b.pool.as_str(),
                    b.reset_time_iso.as_deref().unwrap_or("none")
                )
            })
            .collect::<Vec<_>>()
            .join(",");
        format!("{account_id}|t={threshold_percent}|{parts}")
    }

    pub fn evaluate(
        accounts: &[Account],
        host_statuses: &[HostActiveStatus],
        config: &AppConfig,
        dismissed_fingerprints: &HashSet<String>,
    ) -> Option<LowQuotaAlertPayload> {
        if !config.low_quota_alert_enabled {
            return None;
        }
        let threshold = config.auto_switch_threshold_percent.clamp(1, 50);

        let mut account_by_id: HashMap<&str, &Account> = HashMap::new();
        let mut account_by_email: HashMap<String, &Account> = HashMap::new();
        for acc in accounts {
            account_by_id.entry(acc.id.as_str()).or_insert(acc);
            account_by_email
                .entry(acc.email.to_lowercase())
                .or_insert(acc);
        }

        let mut ordered_statuses: Vec<&HostActiveStatus> = host_statuses.iter().collect();
        ordered_statuses.sort_by(|lhs, rhs| {
            rhs.running
                .cmp(&lhs.running)
                .then_with(|| rhs.installed.cmp(&lhs.installed))
        });

        let mut hosts_by_account_id: HashMap<&str, Vec<TargetHost>> = HashMap::new();
        let mut account_order: Vec<&str> = Vec::new();
        let mut total_bound_hosts: usize = 0;

        for status in ordered_statuses.into_iter().filter(|s| s.installed) {
            let matched = status
                .matched_account_id
                .as_deref()
                .and_then(|id| account_by_id.get(id).copied())
                .or_else(|| {
                    status
                        .active_email
                        .as_deref()
                        .and_then(|e| account_by_email.get(&e.to_lowercase()).copied())
                });
            let Some(acc) = matched else { continue };
            total_bound_hosts += 1;
            if !hosts_by_account_id.contains_key(acc.id.as_str()) {
                account_order.push(acc.id.as_str());
            }
            hosts_by_account_id
                .entry(acc.id.as_str())
                .or_default()
                .push(status.host);
        }

        for account_id in account_order {
            let Some(&account) = account_by_id.get(account_id) else {
                continue;
            };
            let breaches = Self::five_hour_breaches(account, threshold);
            if breaches.is_empty() {
                continue;
            }

            let fp = Self::fingerprint(&account.id, &breaches, threshold);
            if dismissed_fingerprints.contains(&fp) {
                continue;
            }

            let affected_hosts = hosts_by_account_id
                .get(account.id.as_str())
                .cloned()
                .unwrap_or_default();
            let switch_target = if total_bound_hosts > 0 && affected_hosts.len() >= total_bound_hosts
            {
                TargetHost::All
            } else if affected_hosts.len() == 1 {
                affected_hosts[0]
            } else {
                TargetHost::All
            };

            let candidate = Self::pick_replacement_candidate(
                accounts,
                &account.id,
                &breaches,
                threshold,
                config,
            );

            return Some(LowQuotaAlertPayload {
                id: Uuid::new_v4().to_string(),
                fingerprint: fp,
                account: account.clone(),
                affected_hosts,
                switch_target,
                breaches,
                threshold_percent: threshold,
                recommended_candidate: candidate,
                auto_switch_enabled: config.auto_switch_on_depleted,
                auto_switch_delay_seconds: config.low_quota_auto_switch_delay_seconds,
                is_preview: false,
            });
        }

        None
    }

    pub fn recovered_account_ids(
        accounts: &[Account],
        threshold_percent: i32,
    ) -> HashSet<String> {
        accounts
            .iter()
            .filter(|acc| {
                acc.quota.is_some() && Self::five_hour_breaches(acc, threshold_percent).is_empty()
            })
            .map(|acc| acc.id.clone())
            .collect()
    }

    pub fn pick_replacement_candidate(
        accounts: &[Account],
        excluding_account_id: &str,
        breaches: &[LowQuotaBreach],
        threshold_percent: i32,
        config: &AppConfig,
    ) -> Option<SmartPickRecommendation> {
        let threshold = f64::from(threshold_percent.clamp(1, 50));
        let pool_pref = if breaches.len() == 1 {
            breaches[0].pool.pool_preference()
        } else {
            config.default_pool_preference
        };

        let qualifying: Vec<Account> = accounts
            .iter()
            .filter(|candidate| {
                if candidate.id == excluding_account_id || candidate.is_restricted() {
                    return false;
                }
                let Some(quota) = &candidate.quota else {
                    return false;
                };
                for breach in breaches {
                    let pct = match breach.pool {
                        LowQuotaPoolKind::Gemini5h => {
                            quota.dual_pool_snapshot(ModelPoolPreference::Gemini).five_hour_percent
                        }
                        LowQuotaPoolKind::Claude5h => {
                            quota.dual_pool_snapshot(ModelPoolPreference::Claude).five_hour_percent
                        }
                    };
                    if !pct.is_some_and(|v| v > threshold) {
                        return false;
                    }
                }
                true
            })
            .cloned()
            .collect();

        let mut exclude = HashSet::new();
        exclude.insert(excluding_account_id.to_string());

        let filter = AccountSelectionFilter {
            strategy: config.default_strategy,
            prefer_pool: pool_pref,
            required_tag: None,
            healthy_only: true,
            min_quota_percentage: None,
            exclude_account_ids: exclude,
        };

        SmartPickEngine::pick_best(&qualifying, &filter)
            .or_else(|| SmartPickEngine::pick_best(accounts, &filter))
    }
}

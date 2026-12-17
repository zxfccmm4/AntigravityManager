use std::cmp::Ordering;
use std::collections::HashSet;

use chrono::{DateTime, Utc};
use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};

use crate::models::account::Account;
use crate::models::config::{AccountSortOrder, ModelPoolPreference, SwitchStrategy};

#[derive(Debug, Clone)]
pub struct AccountSelectionFilter {
    pub strategy: SwitchStrategy,
    pub prefer_pool: ModelPoolPreference,
    pub required_tag: Option<String>,
    pub healthy_only: bool,
    pub min_quota_percentage: Option<f64>,
    pub exclude_account_ids: HashSet<String>,
}

impl Default for AccountSelectionFilter {
    fn default() -> Self {
        Self {
            strategy: SwitchStrategy::MaxQuota,
            prefer_pool: ModelPoolPreference::Balanced,
            required_tag: None,
            healthy_only: true,
            min_quota_percentage: None,
            exclude_account_ids: HashSet::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SmartPickRecommendation {
    pub account: Account,
    pub effective_score: f64,
    pub reason: String,
}

pub struct SmartPickEngine;

impl SmartPickEngine {
    pub fn effective_quota(account: &Account, preference: ModelPoolPreference) -> f64 {
        let Some(quota) = &account.quota else {
            return 0.0;
        };
        let g = quota.effective_gemini_percentage();
        let c = quota.effective_claude_percentage();
        match preference {
            ModelPoolPreference::Claude => c.or(g).unwrap_or(0.0),
            ModelPoolPreference::Gemini => g.or(c).unwrap_or(0.0),
            ModelPoolPreference::Balanced => match (g, c) {
                (Some(gv), Some(cv)) => gv * 0.5 + cv * 0.5,
                (Some(gv), None) => gv,
                (None, Some(cv)) => cv,
                (None, None) => 0.0,
            },
        }
    }

    pub fn pick_best(
        accounts: &[Account],
        filter: &AccountSelectionFilter,
    ) -> Option<SmartPickRecommendation> {
        let candidates: Vec<&Account> = accounts
            .iter()
            .filter(|acc| {
                if filter.exclude_account_ids.contains(&acc.id) {
                    return false;
                }
                if filter.healthy_only && acc.is_restricted() {
                    return false;
                }
                if let Some(tag) = filter.required_tag.as_deref().map(str::trim)
                    && !tag.is_empty() && !acc.tags.iter().any(|t| t.eq_ignore_ascii_case(tag)) {
                        return false;
                    }
                if let Some(min_q) = filter.min_quota_percentage
                    && Self::effective_quota(acc, filter.prefer_pool) < min_q {
                        return false;
                    }
                true
            })
            .collect();

        if candidates.is_empty() {
            return None;
        }

        let now = Utc::now();
        let (chosen, reason): (&Account, String) = match filter.strategy {
            SwitchStrategy::MaxQuota => {
                let best = candidates
                    .iter()
                    .copied()
                    .max_by(|a, b| {
                        let qa = Self::effective_quota(a, filter.prefer_pool);
                        let qb = Self::effective_quota(b, filter.prefer_pool);
                        match qa.total_cmp(&qb) {
                            Ordering::Equal => match a.tier().rank().cmp(&b.tier().rank()) {
                                Ordering::Equal => b.last_used.cmp(&a.last_used),
                                other => other,
                            },
                            other => other,
                        }
                    })
                    .expect("non-empty candidates");
                let pct = Self::effective_quota(best, filter.prefer_pool).round() as i64;
                (best, format!("剩余配额最高（{pct}%）"))
            }
            SwitchStrategy::ExpiringSoon => {
                let with_quota: Vec<&Account> = candidates
                    .iter()
                    .copied()
                    .filter(|a| Self::effective_quota(a, filter.prefer_pool) >= 5.0)
                    .collect();
                let pool = if with_quota.is_empty() {
                    &candidates
                } else {
                    &with_quota
                };
                let best = pool
                    .iter()
                    .copied()
                    .min_by(|a, b| {
                        let da = a
                            .quota
                            .as_ref()
                            .and_then(|q| q.earliest_reset_date(now))
                            .unwrap_or(DateTime::<Utc>::MAX_UTC);
                        let db = b
                            .quota
                            .as_ref()
                            .and_then(|q| q.earliest_reset_date(now))
                            .unwrap_or(DateTime::<Utc>::MAX_UTC);
                        match da.cmp(&db) {
                            Ordering::Equal => Self::effective_quota(b, filter.prefer_pool)
                                .total_cmp(&Self::effective_quota(a, filter.prefer_pool)),
                            other => other,
                        }
                    })
                    .expect("non-empty pool");
                (best, "临近配额重置窗口，优先消化余量".to_string())
            }
            SwitchStrategy::TierFirst => {
                let best = candidates
                    .iter()
                    .copied()
                    .max_by(|a, b| match a.tier().rank().cmp(&b.tier().rank()) {
                        Ordering::Equal => {
                            let qa = Self::effective_quota(a, filter.prefer_pool);
                            let qb = Self::effective_quota(b, filter.prefer_pool);
                            match qa.total_cmp(&qb) {
                                Ordering::Equal => a.priority.cmp(&b.priority),
                                other => other,
                            }
                        }
                        other => other,
                    })
                    .expect("non-empty candidates");
                (
                    best,
                    format!("{} 等级优先且余量充足", best.tier().as_str()),
                )
            }
            SwitchStrategy::LeastUsed => {
                let with_quota: Vec<&Account> = candidates
                    .iter()
                    .copied()
                    .filter(|a| Self::effective_quota(a, filter.prefer_pool) > 0.0)
                    .collect();
                let pool = if with_quota.is_empty() {
                    &candidates
                } else {
                    &with_quota
                };
                let best = pool
                    .iter()
                    .copied()
                    .min_by(|a, b| match a.last_used.cmp(&b.last_used) {
                        Ordering::Equal => Self::effective_quota(b, filter.prefer_pool)
                            .total_cmp(&Self::effective_quota(a, filter.prefer_pool)),
                        other => other,
                    })
                    .expect("non-empty pool");
                (best, "最久未使用（LRU 均衡轮换）".to_string())
            }
            SwitchStrategy::Priority => {
                let best = candidates
                    .iter()
                    .copied()
                    .max_by(|a, b| match a.priority.cmp(&b.priority) {
                        Ordering::Equal => Self::effective_quota(a, filter.prefer_pool)
                            .total_cmp(&Self::effective_quota(b, filter.prefer_pool)),
                        other => other,
                    })
                    .expect("non-empty candidates");
                (best, format!("自定义优先级最高（P{}）", best.priority))
            }
            SwitchStrategy::Random => {
                let with_quota: Vec<&Account> = candidates
                    .iter()
                    .copied()
                    .filter(|a| Self::effective_quota(a, filter.prefer_pool) > 0.0)
                    .collect();
                let pool = if with_quota.is_empty() {
                    &candidates
                } else {
                    &with_quota
                };
                let mut rng = rand::thread_rng();
                let best = pool.choose(&mut rng).copied().unwrap_or(candidates[0]);
                (best, "从可用池中随机均衡选取".to_string())
            }
        };

        let score = Self::effective_quota(chosen, filter.prefer_pool);
        Some(SmartPickRecommendation {
            account: chosen.clone(),
            effective_score: score,
            reason,
        })
    }

    pub fn sort(
        accounts: &[Account],
        order: AccountSortOrder,
        preference: ModelPoolPreference,
    ) -> Vec<Account> {
        let mut sorted = accounts.to_vec();
        sorted.sort_by(|a, b| {
            let cmp = match order {
                AccountSortOrder::QuotaDesc => Self::effective_quota(b, preference)
                    .total_cmp(&Self::effective_quota(a, preference)),
                AccountSortOrder::QuotaAsc => Self::effective_quota(a, preference)
                    .total_cmp(&Self::effective_quota(b, preference)),
                AccountSortOrder::PriorityDesc => b.priority.cmp(&a.priority),
                AccountSortOrder::LastUsedAsc => a.last_used.cmp(&b.last_used),
                AccountSortOrder::LastUsedDesc => b.last_used.cmp(&a.last_used),
                AccountSortOrder::CreatedAtDesc => b.created_at.cmp(&a.created_at),
                AccountSortOrder::EmailAsc => a.email.to_lowercase().cmp(&b.email.to_lowercase()),
            };
            match cmp {
                Ordering::Equal => a.email.to_lowercase().cmp(&b.email.to_lowercase()),
                other => other,
            }
        });
        sorted
    }
}

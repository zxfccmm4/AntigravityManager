use std::sync::Arc;
use std::time::Duration;

use agm_domain::{Account, BanProbeOutcome, QuotaFetchResult};
use agm_infra::{
    AccountStore, OAuthClient, OAuthClientProfile, OAuthError, QuotaClient, StorageError,
};
use chrono::Utc;
use thiserror::Error;
use tokio::sync::Semaphore;

#[derive(Debug, Error)]
pub enum QuotaServiceError {
    #[error(transparent)]
    Storage(#[from] StorageError),
    #[error(transparent)]
    OAuth(#[from] OAuthError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BanCheckPolicy {
    Always,
    IfStale { max_age_seconds: i64 },
    Never,
}

#[derive(Debug, Clone)]
pub struct QuotaRefreshOutcome {
    pub account: Account,
    pub transient_warning: Option<String>,
    pub newly_banned: bool,
    pub newly_restricted: bool,
}

#[derive(Debug, Clone)]
pub struct BatchRefreshSummary {
    pub succeeded: usize,
    pub total: usize,
    pub updated_accounts: Vec<Account>,
    pub newly_banned_accounts: Vec<Account>,
    pub newly_restricted_accounts: Vec<Account>,
}

#[derive(Clone)]
pub struct QuotaService {
    pub store: Arc<AccountStore>,
    pub oauth_client: OAuthClient,
    pub quota_client: QuotaClient,
}

impl QuotaService {
    pub fn new(
        store: Arc<AccountStore>,
        oauth_client: OAuthClient,
        quota_client: QuotaClient,
    ) -> Self {
        Self {
            store,
            oauth_client,
            quota_client,
        }
    }

    pub fn apply_ban_probe_outcome(outcome: &BanProbeOutcome, acc: &mut Account, now: i64) {
        match outcome {
            BanProbeOutcome::Banned { info } => {
                acc.banned = true;
                acc.banned_code = Some(info.code.clone());
                acc.banned_reason = Some(info.message.clone());
                acc.banned_at = acc.banned_at.or(Some(now));
                acc.ban_appeal_url = info.appeal_url.clone();
                acc.ban_checked_at = Some(now);
                acc.validation_blocked = false;
                acc.validation_url = None;
            }
            BanProbeOutcome::ValidationRequired { url, .. } => {
                acc.validation_blocked = true;
                acc.validation_url = url.clone().or_else(|| acc.validation_url.clone());
                acc.banned = false;
                acc.banned_code = None;
                acc.banned_reason = None;
                acc.banned_at = None;
                acc.ban_appeal_url = None;
                acc.ban_checked_at = Some(now);
            }
            BanProbeOutcome::Forbidden { code, message } => {
                acc.disabled = true;
                acc.disabled_reason = Some(message.clone());
                acc.disabled_at = acc.disabled_at.or(Some(now));
                let mut q = acc.quota.clone().unwrap_or_default();
                q.is_forbidden = true;
                q.forbidden_reason = Some(format!("{code}: {message}"));
                q.last_updated = now;
                acc.quota = Some(q);
                acc.ban_checked_at = Some(now);
            }
            BanProbeOutcome::NotBanned => {
                acc.banned = false;
                acc.banned_code = None;
                acc.banned_reason = None;
                acc.banned_at = None;
                acc.ban_appeal_url = None;
                acc.validation_blocked = false;
                acc.validation_url = None;
                if let Some(q) = acc.quota.as_mut()
                    && q.is_forbidden
                {
                    q.is_forbidden = false;
                    q.forbidden_reason = None;
                }
                if acc.disabled && acc.disabled_reason.as_deref() != Some("手动禁用") {
                    acc.disabled = false;
                    acc.disabled_reason = None;
                    acc.disabled_at = None;
                }
                acc.ban_checked_at = Some(now);
            }
            BanProbeOutcome::Unauthorized | BanProbeOutcome::Unknown => {}
        }
    }

    fn should_run_ban_check(account: &Account, policy: BanCheckPolicy, now: i64) -> bool {
        match policy {
            BanCheckPolicy::Always => true,
            BanCheckPolicy::Never => false,
            BanCheckPolicy::IfStale { max_age_seconds } => {
                let Some(last_check) = account.ban_checked_at else {
                    return true;
                };
                let effective_max_age = if account.banned {
                    max_age_seconds.max(3600)
                } else {
                    max_age_seconds
                };
                (now - last_check) >= effective_max_age
            }
        }
    }

    pub async fn refresh_quota(
        &self,
        account_id: &str,
        ban_check_policy: BanCheckPolicy,
        include_models: bool,
        persist: bool,
    ) -> Result<QuotaRefreshOutcome, QuotaServiceError> {
        let mut acc = self.store.load_account(account_id).await?;
        let was_banned = acc.banned;
        let was_restricted = acc.is_restricted();
        let now = Utc::now().timestamp();
        let profile = OAuthClientProfile::from_key(acc.token.oauth_client_key.as_deref());

        let mut did_refresh_token = false;
        if acc.token.is_expired_or_expiring_soon() {
            match self
                .oauth_client
                .refresh_access_token(&acc.token.refresh_token, profile)
                .await
            {
                Ok(refreshed) => {
                    acc.token.access_token = refreshed.access_token;
                    acc.token.expires_in = refreshed.expires_in;
                    acc.token.expiry_timestamp = refreshed.expiry_timestamp;
                    if let Some(idt) = refreshed.id_token {
                        acc.token.id_token = Some(idt);
                    }
                    if refreshed.granted_scopes.is_some() {
                        acc.token.granted_scopes = refreshed.granted_scopes;
                    }
                    did_refresh_token = true;
                }
                Err(OAuthError::HttpError(status, body))
                    if OAuthClient::is_permanent_revocation_error(status, &body) =>
                {
                    acc.disabled = true;
                    acc.disabled_reason = Some(format!("OAuth 凭据已失效或被撤销 (HTTP {status})"));
                    acc.disabled_at = acc.disabled_at.or(Some(now));
                    if persist {
                        self.store.save_account(&acc).await?;
                    }
                    let newly_restricted = !was_restricted && acc.is_restricted();
                    return Ok(QuotaRefreshOutcome {
                        account: acc,
                        transient_warning: None,
                        newly_banned: false,
                        newly_restricted,
                    });
                }
                Err(err) => return Err(QuotaServiceError::OAuth(err)),
            }
        }

        let has_project_id = acc
            .token
            .project_id
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty());
        let has_tier = acc
            .quota
            .as_ref()
            .and_then(|q| q.subscription_tier.as_deref())
            .is_some_and(|s| !s.trim().is_empty());
        let tier_stale = (now - acc.quota.as_ref().map_or(0, |q| q.last_updated)) > 21_600;
        let needs_load_code_assist = !has_project_id || !has_tier || tier_stale;
        let run_ban_check = Self::should_run_ban_check(&acc, ban_check_policy, now);
        let cached_model_names: Vec<String> = acc
            .quota
            .as_ref()
            .map(|q| q.models.iter().map(|m| m.name.clone()).collect())
            .unwrap_or_default();

        let mut meta: (Option<String>, Option<String>, Option<String>) =
            (acc.token.project_id.clone(), None, None);

        let (mut result, mut ban_outcome) = if !has_project_id {
            meta = self
                .quota_client
                .fetch_project_and_tier(&acc.token.access_token)
                .await;
            if let Some(pid) = &meta.0 {
                acc.token.project_id = Some(pid.clone());
            }
            let token = acc.token.access_token.clone();
            let pid = acc.token.project_id.clone();
            tokio::join!(
                self.quota_client
                    .fetch_quota_safe(&token, pid.as_deref(), include_models),
                async {
                    if run_ban_check {
                        Some(
                            self.quota_client
                                .probe_account_ban(
                                    &token,
                                    pid.as_deref(),
                                    &cached_model_names,
                                    Duration::from_secs(8),
                                )
                                .await,
                        )
                    } else {
                        None
                    }
                }
            )
        } else {
            let token = acc.token.access_token.clone();
            let pid = acc.token.project_id.clone();
            let (q_res, m_res, b_res) = tokio::join!(
                self.quota_client
                    .fetch_quota_safe(&token, pid.as_deref(), include_models),
                async {
                    if needs_load_code_assist {
                        Some(self.quota_client.fetch_project_and_tier(&token).await)
                    } else {
                        None
                    }
                },
                async {
                    if run_ban_check {
                        Some(
                            self.quota_client
                                .probe_account_ban(
                                    &token,
                                    pid.as_deref(),
                                    &cached_model_names,
                                    Duration::from_secs(8),
                                )
                                .await,
                        )
                    } else {
                        None
                    }
                }
            );
            if let Some(m) = m_res {
                if let Some(pid) = &m.0 {
                    acc.token.project_id = Some(pid.clone());
                }
                meta = m;
            }
            (q_res, b_res)
        };

        let quota_unauthorized = matches!(result, QuotaFetchResult::Unauthorized);
        let ban_unauthorized = ban_outcome == Some(BanProbeOutcome::Unauthorized);

        if (quota_unauthorized || ban_unauthorized) && !did_refresh_token {
            match self
                .oauth_client
                .refresh_access_token(&acc.token.refresh_token, profile)
                .await
            {
                Ok(refreshed) => {
                    acc.token.access_token = refreshed.access_token;
                    acc.token.expires_in = refreshed.expires_in;
                    acc.token.expiry_timestamp = refreshed.expiry_timestamp;
                    if let Some(idt) = refreshed.id_token {
                        acc.token.id_token = Some(idt);
                    }
                    let token = acc.token.access_token.clone();
                    let pid = acc.token.project_id.clone();
                    let (m2, q2, b2) = tokio::join!(
                        async {
                            if needs_load_code_assist {
                                Some(self.quota_client.fetch_project_and_tier(&token).await)
                            } else {
                                None
                            }
                        },
                        async {
                            if quota_unauthorized {
                                self.quota_client
                                    .fetch_quota_safe(&token, pid.as_deref(), include_models)
                                    .await
                            } else {
                                result
                            }
                        },
                        async {
                            if run_ban_check && (ban_unauthorized || quota_unauthorized) {
                                Some(
                                    self.quota_client
                                        .probe_account_ban(
                                            &token,
                                            pid.as_deref(),
                                            &cached_model_names,
                                            Duration::from_secs(8),
                                        )
                                        .await,
                                )
                            } else {
                                ban_outcome
                            }
                        }
                    );
                    if let Some(m2) = m2 {
                        if let Some(new_pid) = &m2.0 {
                            acc.token.project_id = Some(new_pid.clone());
                        }
                        meta = m2;
                    }
                    result = q2;
                    ban_outcome = b2;
                }
                Err(OAuthError::HttpError(status, body))
                    if OAuthClient::is_permanent_revocation_error(status, &body) =>
                {
                    result = QuotaFetchResult::NeedDisable {
                        reason: format!("OAuth 凭据已失效或被撤销 (HTTP {status})"),
                        is_forbidden: false,
                        validation_url: None,
                    };
                    ban_outcome = None;
                }
                Err(err) => {
                    result = QuotaFetchResult::TransientError(format!("Token 刷新失败: {err}"));
                    ban_outcome = None;
                }
            }
        }

        let mut warning = None;
        let previous_models = acc
            .quota
            .as_ref()
            .map(|q| q.models.clone())
            .unwrap_or_default();
        let mut quota_marked_restricted = false;

        match result {
            QuotaFetchResult::Success(mut summary) => {
                if summary.subscription_tier.is_none() {
                    summary.subscription_tier = meta
                        .1
                        .or_else(|| acc.quota.as_ref().and_then(|q| q.subscription_tier.clone()));
                }
                if summary.raw_tier.is_none() {
                    summary.raw_tier = meta
                        .2
                        .or_else(|| acc.quota.as_ref().and_then(|q| q.raw_tier.clone()));
                }
                if summary.models.is_empty() && !previous_models.is_empty() {
                    summary.models = previous_models;
                }
                acc.quota = Some(summary);
            }
            QuotaFetchResult::Banned(info) => {
                quota_marked_restricted = true;
                Self::apply_ban_probe_outcome(&BanProbeOutcome::Banned { info }, &mut acc, now);
                let mut q = acc.quota.clone().unwrap_or_default();
                q.last_updated = now;
                acc.quota = Some(q);
            }
            QuotaFetchResult::Unauthorized => {
                quota_marked_restricted = true;
                acc.disabled = true;
                acc.disabled_reason = Some("Token 已过期或被撤销 (401)".to_string());
                acc.disabled_at = acc.disabled_at.or(Some(now));
                let mut q = acc.quota.clone().unwrap_or_default();
                q.last_updated = now;
                acc.quota = Some(q);
            }
            QuotaFetchResult::NeedDisable {
                reason,
                is_forbidden,
                validation_url,
            } => {
                quota_marked_restricted = true;
                if let Some(url) = validation_url {
                    acc.validation_blocked = true;
                    acc.validation_url = Some(url);
                } else {
                    acc.disabled = true;
                    acc.disabled_reason = Some(reason.clone());
                    acc.disabled_at = acc.disabled_at.or(Some(now));
                }
                let mut q = acc.quota.clone().unwrap_or_default();
                q.is_forbidden = is_forbidden;
                if is_forbidden {
                    q.forbidden_reason = Some(reason);
                }
                q.last_updated = now;
                acc.quota = Some(q);
            }
            QuotaFetchResult::TransientError(msg) => {
                warning = Some(format!("{} 配额刷新暂不可用: {msg}", acc.email));
            }
        }

        if let Some(outcome) = ban_outcome {
            if outcome == BanProbeOutcome::NotBanned && quota_marked_restricted {
                acc.ban_checked_at = Some(now);
            } else {
                Self::apply_ban_probe_outcome(&outcome, &mut acc, now);
            }
        }

        if persist {
            self.store.save_account(&acc).await?;
        }

        let newly_banned = !was_banned && acc.banned;
        let newly_restricted = !was_restricted && acc.is_restricted();
        Ok(QuotaRefreshOutcome {
            account: acc,
            transient_warning: warning,
            newly_banned,
            newly_restricted,
        })
    }

    pub async fn refresh_all_quotas<F>(
        &self,
        account_ids: &[String],
        max_concurrency: usize,
        ban_check_policy: BanCheckPolicy,
        on_account_refreshed: Option<Arc<F>>,
    ) -> BatchRefreshSummary
    where
        F: Fn(Account) + Send + Sync + 'static,
    {
        let concurrency = max_concurrency.clamp(1, 16);
        let sem = Arc::new(Semaphore::new(concurrency));
        let mut handles = Vec::with_capacity(account_ids.len());

        for id_ref in account_ids {
            let id = id_ref.clone();
            let service = self.clone();
            let sem = sem.clone();
            let cb = on_account_refreshed.clone();
            handles.push(tokio::spawn(async move {
                let _permit = sem.acquire_owned().await.ok()?;
                let outcome = service
                    .refresh_quota(&id, ban_check_policy, true, false)
                    .await
                    .ok()?;
                if let Some(callback) = cb {
                    callback(outcome.account.clone());
                }
                Some(outcome)
            }));
        }

        let mut succeeded = 0usize;
        let mut updated_accounts = Vec::new();
        let mut newly_banned_accounts = Vec::new();
        let mut newly_restricted_accounts = Vec::new();

        for handle in handles {
            if let Ok(Some(outcome)) = handle.await {
                succeeded += 1;
                if outcome.newly_banned {
                    newly_banned_accounts.push(outcome.account.clone());
                }
                if outcome.newly_restricted {
                    newly_restricted_accounts.push(outcome.account.clone());
                }
                updated_accounts.push(outcome.account);
            }
        }

        if !updated_accounts.is_empty() {
            let _ = self.store.save_accounts_batch(&updated_accounts).await;
        }

        BatchRefreshSummary {
            succeeded,
            total: account_ids.len(),
            updated_accounts,
            newly_banned_accounts,
            newly_restricted_accounts,
        }
    }

    pub async fn probe_ban(
        &self,
        account_id: &str,
        persist: bool,
    ) -> Result<(Account, BanProbeOutcome), QuotaServiceError> {
        let mut acc = self.store.load_account(account_id).await?;
        let now = Utc::now().timestamp();
        let profile = OAuthClientProfile::from_key(acc.token.oauth_client_key.as_deref());
        let mut did_refresh_token = false;

        if acc.token.is_expired_or_expiring_soon() {
            match self
                .oauth_client
                .refresh_access_token(&acc.token.refresh_token, profile)
                .await
            {
                Ok(refreshed) => {
                    acc.token.access_token = refreshed.access_token;
                    acc.token.expiry_timestamp = refreshed.expiry_timestamp;
                    if let Some(idt) = refreshed.id_token {
                        acc.token.id_token = Some(idt);
                    }
                    if refreshed.granted_scopes.is_some() {
                        acc.token.granted_scopes = refreshed.granted_scopes;
                    }
                    did_refresh_token = true;
                }
                Err(OAuthError::HttpError(status, body))
                    if OAuthClient::is_permanent_revocation_error(status, &body) =>
                {
                    acc.disabled = true;
                    acc.disabled_reason = Some(format!("OAuth 凭据已失效或被撤销 (HTTP {status})"));
                    acc.disabled_at = acc.disabled_at.or(Some(now));
                    if persist {
                        self.store.save_account(&acc).await?;
                    }
                    return Ok((acc, BanProbeOutcome::Unauthorized));
                }
                Err(err) => return Err(QuotaServiceError::OAuth(err)),
            }
        }

        let models: Vec<String> = acc
            .quota
            .as_ref()
            .map(|q| q.models.iter().map(|m| m.name.clone()).collect())
            .unwrap_or_default();

        let mut outcome = self
            .quota_client
            .probe_account_ban(
                &acc.token.access_token,
                acc.token.project_id.as_deref(),
                &models,
                Duration::from_secs(8),
            )
            .await;

        if outcome == BanProbeOutcome::Unauthorized && !did_refresh_token {
            match self
                .oauth_client
                .refresh_access_token(&acc.token.refresh_token, profile)
                .await
            {
                Ok(refreshed) => {
                    acc.token.access_token = refreshed.access_token;
                    acc.token.expiry_timestamp = refreshed.expiry_timestamp;
                    if let Some(idt) = refreshed.id_token {
                        acc.token.id_token = Some(idt);
                    }
                    outcome = self
                        .quota_client
                        .probe_account_ban(
                            &acc.token.access_token,
                            acc.token.project_id.as_deref(),
                            &models,
                            Duration::from_secs(8),
                        )
                        .await;
                }
                Err(OAuthError::HttpError(status, body))
                    if OAuthClient::is_permanent_revocation_error(status, &body) =>
                {
                    acc.disabled = true;
                    acc.disabled_reason = Some(format!("OAuth 凭据已失效或被撤销 (HTTP {status})"));
                    acc.disabled_at = acc.disabled_at.or(Some(now));
                    if persist {
                        self.store.save_account(&acc).await?;
                    }
                    return Ok((acc, BanProbeOutcome::Unauthorized));
                }
                Err(_) => {
                    outcome = BanProbeOutcome::Unknown;
                }
            }
        }

        if outcome == BanProbeOutcome::Unauthorized {
            acc.disabled = true;
            acc.disabled_reason = Some("Token 已过期或被撤销 (401)".to_string());
            acc.disabled_at = acc.disabled_at.or(Some(now));
        } else {
            Self::apply_ban_probe_outcome(&outcome, &mut acc, now);
        }

        if persist {
            self.store.save_account(&acc).await?;
        }
        Ok((acc, outcome))
    }

    pub async fn probe_all_bans<F>(
        &self,
        account_ids: &[String],
        max_concurrency: usize,
        on_account_updated: Option<Arc<F>>,
    ) -> BatchRefreshSummary
    where
        F: Fn(Account) + Send + Sync + 'static,
    {
        let concurrency = max_concurrency.clamp(1, 16);
        let sem = Arc::new(Semaphore::new(concurrency));
        let mut handles = Vec::with_capacity(account_ids.len());

        for id_ref in account_ids {
            let id = id_ref.clone();
            let service = self.clone();
            let sem = sem.clone();
            let cb = on_account_updated.clone();
            handles.push(tokio::spawn(async move {
                let _permit = sem.acquire_owned().await.ok()?;
                let before = service.store.load_account(&id).await.ok()?;
                let (after, _) = service.probe_ban(&id, false).await.ok()?;
                if let Some(callback) = cb {
                    callback(after.clone());
                }
                let newly_banned = !before.banned && after.banned;
                let newly_restricted = !before.is_restricted() && after.is_restricted();
                Some((after, newly_banned, newly_restricted))
            }));
        }

        let mut succeeded = 0usize;
        let mut updated_accounts = Vec::new();
        let mut newly_banned_accounts = Vec::new();
        let mut newly_restricted_accounts = Vec::new();

        for handle in handles {
            if let Ok(Some((acc, new_ban, new_rest))) = handle.await {
                succeeded += 1;
                if new_ban {
                    newly_banned_accounts.push(acc.clone());
                }
                if new_rest {
                    newly_restricted_accounts.push(acc.clone());
                }
                updated_accounts.push(acc);
            }
        }

        if !updated_accounts.is_empty() {
            let _ = self.store.save_accounts_batch(&updated_accounts).await;
        }

        BatchRefreshSummary {
            succeeded,
            total: account_ids.len(),
            updated_accounts,
            newly_banned_accounts,
            newly_restricted_accounts,
        }
    }
}

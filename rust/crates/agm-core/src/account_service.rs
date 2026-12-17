use std::sync::Arc;

use agm_domain::{
    Account, AppConfig, DeviceFingerprintGenerator, DeviceProfile, DeviceProfileSnapshot,
    QuotaFetchResult, QuotaSummary, TokenInfo,
};
use agm_infra::{AccountStore, OAuthClient, OAuthClientProfile, OAuthError, QuotaClient, StorageError};
use chrono::Utc;
use thiserror::Error;

use crate::quota_service::QuotaService;

#[derive(Debug, Error)]
pub enum AccountServiceError {
    #[error(transparent)]
    Storage(#[from] StorageError),
    #[error(transparent)]
    OAuth(#[from] OAuthError),
}

#[derive(Clone)]
pub struct AccountService {
    pub store: Arc<AccountStore>,
    pub oauth_client: OAuthClient,
    pub quota_client: QuotaClient,
}

impl AccountService {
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

    pub async fn list_accounts(&self) -> Vec<Account> {
        self.store.list_accounts().await
    }

    pub async fn load_config(&self) -> AppConfig {
        self.store.load_config().await
    }

    pub async fn save_config(&self, config: &AppConfig) -> Result<(), AccountServiceError> {
        self.store.save_config(config).await?;
        Ok(())
    }

    pub async fn storage_footprint_bytes(&self) -> u64 {
        self.store.storage_footprint_bytes().await
    }

    pub async fn load_device_history(&self, account_id: &str) -> Vec<DeviceProfileSnapshot> {
        self.store.load_device_history(account_id).await
    }

    pub async fn add_account_with_refresh_token(
        &self,
        refresh_token: &str,
        profile: OAuthClientProfile,
        tags: Vec<String>,
    ) -> Result<Account, AccountServiceError> {
        let token = self
            .oauth_client
            .refresh_access_token(refresh_token.trim(), profile)
            .await?;
        self.finalize_account_creation(token, tags).await
    }

    pub async fn complete_oauth_code(
        &self,
        raw_code_or_url: &str,
        redirect_uri: &str,
        profile: OAuthClientProfile,
        tags: Vec<String>,
    ) -> Result<Account, AccountServiceError> {
        let code = OAuthClient::extract_code(raw_code_or_url);
        let token = self
            .oauth_client
            .exchange_code(&code, redirect_uri, profile)
            .await?;
        self.finalize_account_creation(token, tags).await
    }

    async fn finalize_account_creation(
        &self,
        mut token: TokenInfo,
        tags: Vec<String>,
    ) -> Result<Account, AccountServiceError> {
        let user_info = self.oauth_client.fetch_user_info(&token.access_token).await?;
        let (project_id, tier, raw_tier) = self
            .quota_client
            .fetch_project_and_tier(&token.access_token)
            .await;
        token.project_id = project_id;

        let (quota_res, ban_outcome) = tokio::join!(
            self.quota_client.fetch_quota_safe(
                &token.access_token,
                token.project_id.as_deref(),
                true
            ),
            self.quota_client.probe_account_ban(
                &token.access_token,
                token.project_id.as_deref(),
                &[],
                std::time::Duration::from_secs(8)
            )
        );

        let now = Utc::now().timestamp();
        let mut disabled = false;
        let mut disabled_reason = None;
        let mut banned = false;
        let mut banned_code = None;
        let mut banned_reason = None;
        let mut ban_appeal_url = None;
        let mut validation_blocked = false;
        let mut validation_url = None;

        let quota_summary = match quota_res {
            QuotaFetchResult::Success(mut summary) => {
                if summary.subscription_tier.is_none() {
                    summary.subscription_tier = tier;
                }
                if summary.raw_tier.is_none() {
                    summary.raw_tier = raw_tier;
                }
                Some(summary)
            }
            QuotaFetchResult::Banned(info) => {
                banned = true;
                banned_code = Some(info.code);
                banned_reason = Some(info.message);
                ban_appeal_url = info.appeal_url;
                Some(QuotaSummary {
                    subscription_tier: tier,
                    raw_tier,
                    last_updated: now,
                    ..Default::default()
                })
            }
            QuotaFetchResult::NeedDisable {
                reason,
                is_forbidden,
                validation_url: val_url,
            } => {
                if let Some(url) = val_url {
                    validation_blocked = true;
                    validation_url = Some(url);
                } else {
                    disabled = true;
                    disabled_reason = Some(reason.clone());
                }
                Some(QuotaSummary {
                    subscription_tier: tier,
                    raw_tier,
                    is_forbidden,
                    forbidden_reason: if is_forbidden { Some(reason) } else { None },
                    last_updated: now,
                    ..Default::default()
                })
            }
            QuotaFetchResult::Unauthorized => {
                disabled = true;
                disabled_reason = Some("Token 已过期或被撤销 (401)".to_string());
                Some(QuotaSummary {
                    subscription_tier: tier,
                    raw_tier,
                    last_updated: now,
                    ..Default::default()
                })
            }
            QuotaFetchResult::TransientError(_) => Some(QuotaSummary {
                subscription_tier: tier,
                raw_tier,
                last_updated: now,
                ..Default::default()
            }),
        };

        let cleaned_tags: Vec<String> = tags
            .into_iter()
            .map(|t| t.trim().to_string())
            .filter(|t| !t.is_empty())
            .collect();

        let mut new_account = Account::new(user_info.email.clone(), token);
        new_account.name = user_info.display_name();
        new_account.device_profile = Some(DeviceFingerprintGenerator::generate_profile());
        new_account.quota = quota_summary;
        new_account.tags = cleaned_tags;
        new_account.disabled = disabled;
        new_account.disabled_reason = disabled_reason;
        new_account.disabled_at = if disabled { Some(now) } else { None };
        new_account.banned = banned;
        new_account.banned_reason = banned_reason;
        new_account.banned_at = if banned { Some(now) } else { None };
        new_account.banned_code = banned_code;
        new_account.validation_blocked = validation_blocked;
        new_account.validation_url = validation_url;
        new_account.ban_appeal_url = ban_appeal_url;

        QuotaService::apply_ban_probe_outcome(&ban_outcome, &mut new_account, now);
        Ok(self.store.upsert_account_by_email(new_account).await?)
    }

    pub async fn update_account(&self, account: &Account) -> Result<(), AccountServiceError> {
        self.store.save_account(account).await?;
        Ok(())
    }

    pub async fn delete_accounts(&self, ids: &[String]) -> Result<(), AccountServiceError> {
        self.store.delete_accounts(ids).await?;
        Ok(())
    }

    pub async fn reorder_accounts(&self, ids: &[String]) -> Result<(), AccountServiceError> {
        self.store.reorder_accounts(ids).await?;
        Ok(())
    }

    pub async fn unblock_account(&self, id: &str) -> Result<Account, AccountServiceError> {
        let mut acc = self.store.load_account(id).await?;
        acc.disabled = false;
        acc.disabled_reason = None;
        acc.disabled_at = None;
        acc.validation_blocked = false;
        acc.validation_blocked_until = None;
        acc.validation_url = None;
        acc.banned = false;
        acc.banned_reason = None;
        acc.banned_code = None;
        acc.banned_at = None;
        acc.ban_appeal_url = None;
        acc.ban_checked_at = None;
        if let Some(q) = acc.quota.as_mut() {
            q.is_forbidden = false;
            q.forbidden_reason = None;
        }
        self.store.save_account(&acc).await?;
        Ok(acc)
    }

    pub async fn set_account_disabled(
        &self,
        id: &str,
        disabled: bool,
        reason: Option<String>,
    ) -> Result<Account, AccountServiceError> {
        let mut acc = self.store.load_account(id).await?;
        acc.disabled = disabled;
        acc.disabled_reason = if disabled {
            Some(reason.unwrap_or_else(|| "手动禁用".to_string()))
        } else {
            None
        };
        acc.disabled_at = if disabled {
            Some(Utc::now().timestamp())
        } else {
            None
        };
        self.store.save_account(&acc).await?;
        Ok(acc)
    }

    pub async fn bind_new_device_profile(
        &self,
        account_id: &str,
        profile: DeviceProfile,
        label: &str,
    ) -> Result<Vec<DeviceProfileSnapshot>, AccountServiceError> {
        Ok(self
            .store
            .bind_device_profile(profile, label, account_id)
            .await?)
    }

    pub async fn export_backup(&self) -> Result<Vec<u8>, AccountServiceError> {
        Ok(self.store.export_backup_data().await?)
    }

    pub async fn import_backup(
        &self,
        data: &[u8],
        overwrite_existing: bool,
    ) -> Result<usize, AccountServiceError> {
        Ok(self
            .store
            .import_backup_data(data, overwrite_existing)
            .await?)
    }
}

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use agm_domain::{
    Account, AppConfig, BanProbeOutcome, DeviceFingerprintGenerator, DiagnosticCheckItem,
    DiagnosticSeverity, HostActiveStatus, TargetHost,
};
use agm_infra::{
    AccountStore, HubFingerprint, KeychainStamps, OAuthClient, OAuthClientProfile, OAuthError,
    QuotaClient, SqliteError, SqliteStateInjector, StorageError, SystemEnvironment,
    UserEnvironment,
};
use base64::Engine;
use base64::engine::general_purpose::{STANDARD as BASE64, URL_SAFE_NO_PAD as BASE64URL};
use chrono::{DateTime, SecondsFormat, Utc};
use serde_json::{Value, json};
use thiserror::Error;
use tokio::sync::Mutex;
use uuid::Uuid;

use crate::quota_service::QuotaService;

#[derive(Debug, Error)]
pub enum SwitchError {
    #[error("未检测到 {0} 的本地配置目录")]
    HostStorageNotFound(String),
    #[error("写入系统凭据库失败: {0}")]
    KeychainWriteFailed(String),
    #[error("写入 state.vscdb 失败: {0}")]
    DatabaseInjectionFailed(String),
    #[error("没有可用的健康账号可供智能切换")]
    NoHealthyAccountAvailable,
    #[error("账号 {email} 无法切换：{reason}")]
    AccountRestricted { email: String, reason: String },
    #[error("账号 {email} 的 OAuth 授权缺少 {scope}，切换后会被 Antigravity 自动退出登录，请在「添加账号」中重新授权该邮箱")]
    MissingRequiredScope { email: String, scope: String },
    #[error(transparent)]
    Storage(#[from] StorageError),
}

impl From<SqliteError> for SwitchError {
    fn from(value: SqliteError) -> Self {
        Self::DatabaseInjectionFailed(value.to_string())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SwitchTimingConfiguration {
    pub poll_interval_ms: u64,
    pub language_server_exit_timeout_ms: u64,
    pub language_server_force_kill_after_ms: u64,
    pub language_server_respawn_timeout_ms: u64,
    pub graceful_quit_timeout_ms: u64,
    pub force_kill_wait_timeout_ms: u64,
    pub post_exit_settle_ms: u64,
    pub launch_verify_timeout_ms: u64,
    pub launch_retry_delay_ms: u64,
}

impl Default for SwitchTimingConfiguration {
    fn default() -> Self {
        Self {
            poll_interval_ms: 100,
            language_server_exit_timeout_ms: 2000,
            language_server_force_kill_after_ms: 1400,
            language_server_respawn_timeout_ms: 6000,
            graceful_quit_timeout_ms: 3500,
            force_kill_wait_timeout_ms: 3000,
            post_exit_settle_ms: 300,
            launch_verify_timeout_ms: 3000,
            launch_retry_delay_ms: 350,
        }
    }
}

/// Lightweight metadata snapshot of the active Keychain slot (does not read secrets).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct KeychainSlotObservation {
    pub slot_account: String,
    pub unified_flag_present: bool,
    pub stamps: Option<KeychainStamps>,
}

/// Decoded non-secret fields from the active `gemini/antigravity*` Keychain slot.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct KeychainSlotData {
    pub slot_account: String,
    pub email: Option<String>,
    pub auth_method: Option<String>,
    pub unified: bool,
    pub writer_id: Option<String>,
    pub has_token: bool,
    pub aicode_scope_sign_out_attempted: bool,
}

/// 零代理四宿主无感热切服务（Mutex 串行化切号防竞态，支持 macOS / Windows / Linux）。
pub struct HostSwitchService {
    pub store: Arc<AccountStore>,
    pub system: Arc<dyn SystemEnvironment>,
    pub oauth_client: OAuthClient,
    pub quota_client: Option<QuotaClient>,
    home_dir: PathBuf,
    timing: SwitchTimingConfiguration,
    switch_lock: Mutex<()>,
}

impl HostSwitchService {
    pub const KEYCHAIN_SERVICE: &'static str = "gemini";
    pub const LEGACY_KEYCHAIN_ACCOUNT: &'static str = "antigravity";
    pub const UNIFIED_KEYCHAIN_ACCOUNT: &'static str = "antigravity-unified";
    const GO_KEYRING_BASE64_PREFIX: &'static str = "go-keyring-base64:";
    const GO_KEYRING_HEX_PREFIX: &'static str = "go-keyring-encoded:";
    const SLOT_FRESH_MIN_SECONDS: i64 = 600;
    pub fn new(
        store: Arc<AccountStore>,
        system: Arc<dyn SystemEnvironment>,
        oauth_client: OAuthClient,
        quota_client: Option<QuotaClient>,
        home_dir: Option<PathBuf>,
        timing: SwitchTimingConfiguration,
    ) -> Self {
        Self {
            store,
            system,
            oauth_client,
            quota_client,
            home_dir: home_dir.unwrap_or_else(UserEnvironment::home_dir),
            timing,
            switch_lock: Mutex::new(()),
        }
    }

    fn host_patterns(host: TargetHost) -> (&'static str, &'static str, &'static str) {
        #[cfg(target_os = "macos")]
        {
            if host == TargetHost::Ide {
                (
                    r"Antigravity IDE\.app/",
                    r"Antigravity IDE\.app/Contents/MacOS/",
                    r"Antigravity IDE\.app/.*language_server",
                )
            } else {
                (
                    r"Antigravity\.app/",
                    r"Antigravity\.app/Contents/MacOS/",
                    r"Antigravity\.app/.*language_server",
                )
            }
        }
        #[cfg(target_os = "windows")]
        {
            if host == TargetHost::Ide {
                (
                    r"(?i)Antigravity\s*IDE(\\|/|\.exe)",
                    r"(?i)Antigravity\s*IDE\.exe",
                    r"(?i)Antigravity\s*IDE.*language_server",
                )
            } else {
                (
                    r"(?i)Antigravity(\\|/|\.exe)",
                    r"(?i)Antigravity\.exe",
                    r"(?i)Antigravity.*language_server",
                )
            }
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            if host == TargetHost::Ide {
                (
                    r"(?i)antigravity[-_\s]ide",
                    r"(?i)/antigravity[-_\s]ide(\s|$)",
                    r"(?i)antigravity[-_\s]ide.*language_server",
                )
            } else {
                (
                    r"(?i)antigravity(/|\s|$)",
                    r"(?i)/antigravity(\s|$)",
                    r"(?i)antigravity.*language_server",
                )
            }
        }
    }

    pub fn resolve_storage_directory(
        &self,
        host: TargetHost,
        config: &AppConfig,
    ) -> Option<PathBuf> {
        let app_base = UserEnvironment::app_config_base_dir(&self.home_dir);
        match host {
            TargetHost::App => {
                if let Some(custom) = config
                    .custom_paths
                    .app_storage_dir
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    return Some(PathBuf::from(custom));
                }
                let candidates: Vec<PathBuf> = ["Antigravity", "antigravity"]
                    .iter()
                    .map(|name| app_base.join(name).join("User/globalStorage"))
                    .collect();
                candidates
                    .iter()
                    .find(|d| d.join("state.vscdb").exists())
                    .or_else(|| candidates.iter().find(|d| d.exists()))
                    .or_else(|| candidates.first())
                    .cloned()
            }
            TargetHost::Ide => {
                if let Some(custom) = config
                    .custom_paths
                    .ide_storage_dir
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    return Some(PathBuf::from(custom));
                }
                let candidates: Vec<PathBuf> = [
                    "Antigravity IDE",
                    "antigravity-ide",
                    "antigravity_ide",
                    "AntigravityIDE",
                ]
                .iter()
                .map(|name| app_base.join(name).join("User/globalStorage"))
                .collect();
                candidates
                    .iter()
                    .find(|d| d.join("state.vscdb").exists())
                    .or_else(|| candidates.iter().find(|d| d.exists()))
                    .or_else(|| candidates.first())
                    .cloned()
            }
            TargetHost::Plugin => {
                if let Some(custom) = config
                    .custom_paths
                    .acp_dir
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    return Some(PathBuf::from(custom));
                }
                Some(self.home_dir.join(".gemini/antigravity-acp"))
            }
            TargetHost::Agy => Some(self.home_dir.join(".gemini")),
            TargetHost::All => None,
        }
    }

    pub async fn switch_account(
        &self,
        id: &str,
        target: TargetHost,
        force_restart: Option<bool>,
        verify_health: bool,
    ) -> Result<Account, SwitchError> {
        let _guard = self.switch_lock.lock().await;
        let mut acc = self.store.load_account(id).await?;
        let now = Utc::now().timestamp();

        if acc.is_restricted() {
            return Err(SwitchError::AccountRestricted {
                email: acc.email.clone(),
                reason: acc
                    .restriction_reason()
                    .unwrap_or_else(|| "账号已封禁或受限".to_string()),
            });
        }

        let profile = OAuthClientProfile::from_key(acc.token.oauth_client_key.as_deref());
        let needs_scope_probe = verify_health
            && profile == OAuthClientProfile::Standard
            && !acc.token.is_gcp_tos
            && acc.token.granted_scopes.is_none()
            && !acc.token.refresh_token.trim().is_empty();
        let did_refresh_token = self
            .ensure_fresh_token_for_switch(&mut acc, now, needs_scope_probe)
            .await?;
        Self::ensure_required_consumer_scope(&acc, profile)?;

        if verify_health
            && let Some(quota_client) = &self.quota_client
            && !acc.token.access_token.is_empty()
        {
            let needs_probe = acc
                .ban_checked_at
                .is_none_or(|checked| (now - checked) > 600);
            if needs_probe {
                let models: Vec<String> = acc
                    .quota
                    .as_ref()
                    .map(|q| q.models.iter().map(|m| m.name.clone()).collect())
                    .unwrap_or_default();
                let mut outcome = quota_client
                    .probe_account_ban(
                        &acc.token.access_token,
                        acc.token.project_id.as_deref(),
                        &models,
                        Duration::from_secs(6),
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
                            if refreshed.granted_scopes.is_some() {
                                acc.token.granted_scopes = refreshed.granted_scopes;
                                let _ = self.store.save_account(&acc).await;
                            }
                            Self::ensure_required_consumer_scope(&acc, profile)?;
                            outcome = quota_client
                                .probe_account_ban(
                                    &acc.token.access_token,
                                    acc.token.project_id.as_deref(),
                                    &models,
                                    Duration::from_secs(6),
                                )
                                .await;
                        }
                        Err(OAuthError::HttpError(status, body))
                            if OAuthClient::is_permanent_revocation_error(status, &body) =>
                        {
                            acc.disabled = true;
                            acc.disabled_reason =
                                Some(format!("OAuth 凭据已失效或被撤销 (HTTP {status})"));
                            acc.disabled_at = acc.disabled_at.or(Some(now));
                            let _ = self.store.save_account(&acc).await;
                            return Err(SwitchError::AccountRestricted {
                                email: acc.email.clone(),
                                reason: acc
                                    .restriction_reason()
                                    .unwrap_or_else(|| "OAuth 凭据已失效".to_string()),
                            });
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
                    let _ = self.store.save_account(&acc).await;
                    return Err(SwitchError::AccountRestricted {
                        email: acc.email.clone(),
                        reason: acc
                            .restriction_reason()
                            .unwrap_or_else(|| "Token 已失效 (401)".to_string()),
                    });
                }

                if outcome != BanProbeOutcome::Unknown {
                    QuotaService::apply_ban_probe_outcome(&outcome, &mut acc, now);
                    let _ = self.store.save_account(&acc).await;
                    if acc.is_restricted() {
                        return Err(SwitchError::AccountRestricted {
                            email: acc.email.clone(),
                            reason: acc
                                .restriction_reason()
                                .unwrap_or_else(|| "账号已被上游封禁或受限".to_string()),
                        });
                    }
                }
            }
        }

        let config = self.store.load_config().await;
        let should_force = force_restart.unwrap_or(config.force_restart_on_switch);
        self.execute_switch(&acc, target, should_force, &config)
            .await?;

        self.store.record_active_account(&acc.id, target).await?;
        acc.last_used = Utc::now().timestamp();
        let _ = self.store.save_account(&acc).await;
        Ok(acc)
    }

    /// Re-writes only the Keychain slot and CLI files without restarting any running app.
    /// Used by the `agyx`-style pin watcher when a running session refreshes its token and
    /// overwrites the shared Keychain slot.
    pub async fn restore_keychain_slot_only(&self, id: &str) -> Result<Account, SwitchError> {
        let _guard = self.switch_lock.lock().await;
        let mut acc = self.store.load_account(id).await?;
        let now = Utc::now().timestamp();

        if acc.is_restricted() {
            return Err(SwitchError::AccountRestricted {
                email: acc.email.clone(),
                reason: acc
                    .restriction_reason()
                    .unwrap_or_else(|| "账号已封禁或受限".to_string()),
            });
        }

        let profile = OAuthClientProfile::from_key(acc.token.oauth_client_key.as_deref());
        let _ = self.ensure_fresh_token_for_switch(&mut acc, now, false).await?;
        Self::ensure_required_consumer_scope(&acc, profile)?;
        self.write_system_keychain(&acc).await?;
        let _ = self.write_cli_file_credentials(&acc);
        Ok(acc)
    }

    fn ensure_required_consumer_scope(
        acc: &Account,
        profile: OAuthClientProfile,
    ) -> Result<(), SwitchError> {
        if profile == OAuthClientProfile::Standard
            && !acc.token.is_gcp_tos
            && acc.token.has_aicode_scope() == Some(false)
        {
            return Err(SwitchError::MissingRequiredScope {
                email: acc.email.clone(),
                scope: agm_domain::TokenInfo::AICODE_SCOPE.to_string(),
            });
        }
        Ok(())
    }

    async fn ensure_fresh_token_for_switch(
        &self,
        acc: &mut Account,
        now: i64,
        force_refresh: bool,
    ) -> Result<bool, SwitchError> {
        if !force_refresh && acc.token.is_fresh_for_slot(Self::SLOT_FRESH_MIN_SECONDS) {
            return Ok(false);
        }
        if acc.token.refresh_token.trim().is_empty() {
            if acc.token.access_token.trim().is_empty() {
                return Err(SwitchError::KeychainWriteFailed(format!(
                    "{} 缺少有效的 OAuth 凭据，请重新登录",
                    acc.email
                )));
            }
            return Ok(false);
        }

        let profile = OAuthClientProfile::from_key(acc.token.oauth_client_key.as_deref());
        match self
            .oauth_client
            .refresh_access_token(&acc.token.refresh_token, profile)
            .await
        {
            Ok(refreshed) => {
                acc.token.access_token = refreshed.access_token;
                if !refreshed.refresh_token.is_empty() {
                    acc.token.refresh_token = refreshed.refresh_token;
                }
                acc.token.expires_in = refreshed.expires_in;
                acc.token.expiry_timestamp = refreshed.expiry_timestamp;
                if let Some(idt) = refreshed.id_token {
                    acc.token.id_token = Some(idt);
                }
                if refreshed.granted_scopes.is_some() {
                    acc.token.granted_scopes = refreshed.granted_scopes;
                }
                let _ = self.store.save_account(acc).await;
                Ok(true)
            }
            Err(OAuthError::HttpError(status, body))
                if OAuthClient::is_permanent_revocation_error(status, &body) =>
            {
                acc.disabled = true;
                acc.disabled_reason = Some(format!("OAuth 凭据已失效或被撤销 (HTTP {status})"));
                acc.disabled_at = acc.disabled_at.or(Some(now));
                let _ = self.store.save_account(acc).await;
                Err(SwitchError::AccountRestricted {
                    email: acc.email.clone(),
                    reason: acc
                        .restriction_reason()
                        .unwrap_or_else(|| "OAuth 凭据已失效".to_string()),
                })
            }
            Err(err) => {
                if acc.token.access_token.trim().is_empty() || !acc.token.is_fresh_for_slot(0) {
                    return Err(SwitchError::KeychainWriteFailed(format!(
                        "刷新 {} 的访问令牌失败: {err}",
                        acc.email
                    )));
                }
                Ok(false)
            }
        }
    }

    pub async fn restore_original_host_device(&self, host: TargetHost) -> Result<(), SwitchError> {
        let original = self
            .store
            .load_original_device_profile()
            .await
            .ok_or_else(|| {
                SwitchError::Storage(StorageError::AccountNotFound(
                    "尚未记录原始主机设备指纹".to_string(),
                ))
            })?;
        let config = self.store.load_config().await;
        let dir = self
            .resolve_storage_directory(host, &config)
            .ok_or_else(|| SwitchError::HostStorageNotFound(host.full_title().to_string()))?;
        let storage_json = dir.join("storage.json");
        let existing = fs::read(&storage_json).ok();
        let merged = DeviceFingerprintGenerator::merge_profile_into_storage_json(
            &original,
            existing.as_deref(),
        )
        .map_err(|e| SwitchError::Storage(StorageError::EncodingFailed(e.to_string())))?;
        AccountStore::atomic_write_secure(&merged, &storage_json)?;
        Ok(())
    }

    async fn execute_switch(
        &self,
        account: &Account,
        target: TargetHost,
        force_restart: bool,
        config: &AppConfig,
    ) -> Result<(), SwitchError> {
        match target {
            TargetHost::App => {
                self.switch_desktop_host(
                    account,
                    TargetHost::App,
                    "Antigravity",
                    force_restart,
                    config,
                )
                .await
            }
            TargetHost::Ide => {
                self.switch_desktop_host(
                    account,
                    TargetHost::Ide,
                    "Antigravity IDE",
                    force_restart,
                    config,
                )
                .await
            }
            TargetHost::Plugin => self.switch_acp_plugin(account, config).await,
            TargetHost::Agy => self.switch_cli_agy(account).await,
            TargetHost::All => {
                let mut first_err: Option<SwitchError> = None;
                let mut err_count = 0usize;
                for host in TargetHost::INDIVIDUAL {
                    if let Err(err) =
                        Box::pin(self.execute_switch(account, host, force_restart, config)).await
                    {
                        err_count += 1;
                        if first_err.is_none() {
                            first_err = Some(err);
                        }
                    }
                }
                if err_count == TargetHost::INDIVIDUAL.len()
                    && let Some(err) = first_err
                {
                    return Err(err);
                }
                Ok(())
            }
        }
    }

    async fn switch_desktop_host(
        &self,
        account: &Account,
        host: TargetHost,
        app_name: &str,
        force_restart: bool,
        config: &AppConfig,
    ) -> Result<(), SwitchError> {
        let storage_dir = self
            .resolve_storage_directory(host, config)
            .ok_or_else(|| SwitchError::HostStorageNotFound(app_name.to_string()))?;

        let bundle_id = if host == TargetHost::App {
            Some("com.google.antigravity")
        } else {
            None
        };
        let (app_pattern, main_process_pattern, ls_pattern) = Self::host_patterns(host);

        let initial_pids = self.system.find_process_pids(app_pattern).await;
        let is_workspace_running = self
            .system
            .is_application_running(app_name, bundle_id)
            .await;
        let is_running = !initial_pids.is_empty() || is_workspace_running;

        if is_running && !force_restart {
            self.apply_all_desktop_credentials(host, &storage_dir, account)
                .await?;

            let killed_pids = self.system.find_process_pids(ls_pattern).await;
            if !killed_pids.is_empty() {
                let killed_set: HashSet<i32> = killed_pids.iter().copied().collect();
                self.system.terminate_processes(&killed_pids, false).await;

                self.wait_for_pids_to_exit(
                    &killed_set,
                    ls_pattern,
                    self.timing.language_server_exit_timeout_ms,
                    self.timing.language_server_force_kill_after_ms,
                )
                .await;

                // Re-apply only if the exiting language_server overwrote the slot or slot state is unknown.
                if self.should_reapply_after_exit(host, account).await {
                    self.apply_all_desktop_credentials(host, &storage_dir, account)
                        .await?;
                }

                let respawned = self
                    .wait_for_language_server_respawn(
                        &killed_set,
                        ls_pattern,
                        app_pattern,
                        app_name,
                        bundle_id,
                        self.timing.language_server_respawn_timeout_ms,
                    )
                    .await;
                if respawned {
                    return Ok(());
                }
            }

            self.perform_clean_desktop_restart(
                account,
                host,
                &storage_dir,
                app_name,
                bundle_id,
                app_pattern,
                main_process_pattern,
            )
            .await
        } else if is_running && force_restart {
            self.perform_clean_desktop_restart(
                account,
                host,
                &storage_dir,
                app_name,
                bundle_id,
                app_pattern,
                main_process_pattern,
            )
            .await
        } else {
            self.apply_all_desktop_credentials(host, &storage_dir, account)
                .await?;
            if self
                .system
                .installed_application_path(app_name, bundle_id)
                .await
                .is_some()
            {
                let _ = self
                    .launch_and_verify_application(app_name, bundle_id, app_pattern)
                    .await;
            }
            Ok(())
        }
    }

    async fn should_reapply_after_exit(&self, host: TargetHost, account: &Account) -> bool {
        if host != TargetHost::App {
            return true;
        }
        match self.read_active_keychain_slot().await {
            Some(slot) => {
                let expected_unified = Self::account_uses_unified_slot(account);
                let email_matches = slot
                    .email
                    .as_deref()
                    .is_some_and(|e| e.eq_ignore_ascii_case(&account.email));
                !email_matches || slot.unified != expected_unified || !slot.has_token
            }
            None => true,
        }
    }

    async fn apply_all_desktop_credentials(
        &self,
        host: TargetHost,
        storage_dir: &Path,
        account: &Account,
    ) -> Result<(), SwitchError> {
        self.apply_host_credentials(storage_dir, account).await?;
        let should_write_keychain =
            host == TargetHost::App || !storage_dir.join("state.vscdb").exists();
        if should_write_keychain {
            self.write_system_keychain(account).await?;
            self.write_cli_file_credentials(account)?;
        }
        Ok(())
    }

    async fn perform_clean_desktop_restart(
        &self,
        account: &Account,
        host: TargetHost,
        storage_dir: &Path,
        app_name: &str,
        bundle_id: Option<&str>,
        app_pattern: &str,
        main_process_pattern: &str,
    ) -> Result<(), SwitchError> {
        let asked_gracefully = self.system.request_graceful_quit(app_name, bundle_id).await;
        if !asked_gracefully {
            let main_pids = self.system.find_process_pids(main_process_pattern).await;
            if !main_pids.is_empty() {
                self.system.terminate_processes(&main_pids, false).await;
            } else {
                let fallback_pids = self.system.find_process_pids(app_pattern).await;
                if !fallback_pids.is_empty() {
                    self.system.terminate_processes(&fallback_pids, false).await;
                }
            }
        }

        let exited_gracefully = self
            .wait_for_all_host_processes_to_exit(
                app_name,
                bundle_id,
                app_pattern,
                self.timing.graceful_quit_timeout_ms,
                false,
            )
            .await;

        if !exited_gracefully {
            self.system
                .force_terminate_application(app_name, bundle_id)
                .await;
            let stubborn = self.system.find_process_pids(app_pattern).await;
            if !stubborn.is_empty() {
                self.system.terminate_processes(&stubborn, true).await;
            }

            let exited_after_force = self
                .wait_for_all_host_processes_to_exit(
                    app_name,
                    bundle_id,
                    app_pattern,
                    self.timing.force_kill_wait_timeout_ms,
                    true,
                )
                .await;

            if !exited_after_force {
                let stragglers = self.system.find_process_pids(app_pattern).await;
                if !stragglers.is_empty() {
                    self.system.terminate_processes(&stragglers, true).await;
                }
            }
        }

        if self.timing.post_exit_settle_ms > 0 {
            tokio::time::sleep(Duration::from_millis(self.timing.post_exit_settle_ms)).await;
        }

        self.apply_all_desktop_credentials(host, storage_dir, account)
            .await?;
        let _ = self
            .launch_and_verify_application(app_name, bundle_id, app_pattern)
            .await;
        Ok(())
    }

    async fn wait_for_pids_to_exit(
        &self,
        target_pids: &HashSet<i32>,
        pattern: &str,
        timeout_ms: u64,
        force_kill_after_ms: u64,
    ) {
        let step = self.timing.poll_interval_ms.max(1);
        let mut elapsed = 0u64;
        let mut escalated = false;

        while elapsed < timeout_ms {
            let current = self.system.find_process_pids(pattern).await;
            let remaining: Vec<i32> = current
                .into_iter()
                .filter(|p| target_pids.contains(p))
                .collect();
            if remaining.is_empty() {
                return;
            }
            if !escalated && elapsed >= force_kill_after_ms {
                escalated = true;
                self.system.terminate_processes(&remaining, true).await;
            }
            tokio::time::sleep(Duration::from_millis(step)).await;
            elapsed += step;
        }

        let remaining: Vec<i32> = self
            .system
            .find_process_pids(pattern)
            .await
            .into_iter()
            .filter(|p| target_pids.contains(p))
            .collect();
        if !remaining.is_empty() {
            self.system.terminate_processes(&remaining, true).await;
        }
    }

    async fn wait_for_language_server_respawn(
        &self,
        killed_set: &HashSet<i32>,
        ls_pattern: &str,
        app_pattern: &str,
        app_name: &str,
        bundle_id: Option<&str>,
        timeout_ms: u64,
    ) -> bool {
        let step = self.timing.poll_interval_ms.max(1);
        let mut elapsed = 0u64;

        while elapsed < timeout_ms {
            let current_ls = self.system.find_process_pids(ls_pattern).await;
            if current_ls.iter().any(|p| !killed_set.contains(p)) {
                return true;
            }
            let app_pids = self.system.find_process_pids(app_pattern).await;
            let running = self
                .system
                .is_application_running(app_name, bundle_id)
                .await;
            if app_pids.is_empty() && !running {
                return false;
            }
            tokio::time::sleep(Duration::from_millis(step)).await;
            elapsed += step;
        }
        false
    }

    async fn wait_for_all_host_processes_to_exit(
        &self,
        app_name: &str,
        bundle_id: Option<&str>,
        app_pattern: &str,
        timeout_ms: u64,
        reap_stragglers: bool,
    ) -> bool {
        let step = self.timing.poll_interval_ms.max(1);
        let mut elapsed = 0u64;

        while elapsed < timeout_ms {
            let pids = self.system.find_process_pids(app_pattern).await;
            let running = self
                .system
                .is_application_running(app_name, bundle_id)
                .await;
            if pids.is_empty() && !running {
                return true;
            }
            if reap_stragglers && elapsed > 0 && elapsed.is_multiple_of(step * 4) {
                if running {
                    self.system
                        .force_terminate_application(app_name, bundle_id)
                        .await;
                }
                if !pids.is_empty() {
                    self.system.terminate_processes(&pids, true).await;
                }
            }
            tokio::time::sleep(Duration::from_millis(step)).await;
            elapsed += step;
        }

        let final_pids = self.system.find_process_pids(app_pattern).await;
        let final_running = self
            .system
            .is_application_running(app_name, bundle_id)
            .await;
        final_pids.is_empty() && !final_running
    }

    async fn launch_and_verify_application(
        &self,
        app_name: &str,
        bundle_id: Option<&str>,
        app_pattern: &str,
    ) -> bool {
        for attempt in 0..2 {
            let _ = self.system.launch_application(app_name).await;
            let step = self.timing.poll_interval_ms.max(1);
            let mut elapsed = 0u64;
            while elapsed < self.timing.launch_verify_timeout_ms {
                let running = self
                    .system
                    .is_application_running(app_name, bundle_id)
                    .await;
                let pids = self.system.find_process_pids(app_pattern).await;
                if running || !pids.is_empty() {
                    return true;
                }
                tokio::time::sleep(Duration::from_millis(step)).await;
                elapsed += step;
            }
            if attempt == 0 && self.timing.launch_retry_delay_ms > 0 {
                tokio::time::sleep(Duration::from_millis(self.timing.launch_retry_delay_ms)).await;
            }
        }
        false
    }

    async fn apply_host_credentials(
        &self,
        storage_dir: &Path,
        account: &Account,
    ) -> Result<(), SwitchError> {
        let storage_json = storage_dir.join("storage.json");
        if let Ok(existing_data) = fs::read(&storage_json)
            && let Some(current_device) =
                DeviceFingerprintGenerator::decode_profile_from_storage_json(&existing_data)
        {
            let _ = self
                .store
                .save_original_device_profile_if_needed(&current_device)
                .await;
        }
        if let Some(profile) = &account.device_profile
            && storage_dir.exists()
        {
            let existing = fs::read(&storage_json).ok();
            if let Ok(merged) = DeviceFingerprintGenerator::merge_profile_into_storage_json(
                profile,
                existing.as_deref(),
            ) {
                let _ = AccountStore::atomic_write_secure(&merged, &storage_json);
            }
        }

        let db_path = storage_dir.join("state.vscdb");
        if db_path.exists() {
            SqliteStateInjector::inject_sqlite_state(&db_path, account)?;
        }
        Ok(())
    }

    async fn switch_acp_plugin(
        &self,
        account: &Account,
        config: &AppConfig,
    ) -> Result<(), SwitchError> {
        let acp_dir = self
            .resolve_storage_directory(TargetHost::Plugin, config)
            .ok_or_else(|| SwitchError::HostStorageNotFound("ACP Plugin".to_string()))?;

        let profile = OAuthClientProfile::from_key(account.token.oauth_client_key.as_deref());
        let token_payload = json!({
            "client_id": profile.client_id(),
            "client_secret": profile.client_secret(),
            "refresh_token": account.token.refresh_token,
            "token_uri": OAuthClient::TOKEN_URL,
            "scopes": [
                "https://www.googleapis.com/auth/cloud-platform",
                "https://www.googleapis.com/auth/userinfo.email",
                "https://www.googleapis.com/auth/aicode"
            ],
            "project_id": account.token.project_id.as_deref().unwrap_or("")
        });
        let token_bytes = serde_json::to_vec(&token_payload)
            .map_err(|e| SwitchError::Storage(StorageError::EncodingFailed(e.to_string())))?;
        AccountStore::atomic_write_secure(&token_bytes, &acp_dir.join("acp_token.json"))?;

        let settings_path = acp_dir.join("settings.json");
        let mut settings = fs::read(&settings_path)
            .ok()
            .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default();
        let mut auth = settings
            .get("auth")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        auth.insert("type".to_string(), Value::String("oauth-personal".to_string()));
        settings.insert("auth".to_string(), Value::Object(auth));
        let settings_bytes = serde_json::to_vec_pretty(&Value::Object(settings))
            .map_err(|e| SwitchError::Storage(StorageError::EncodingFailed(e.to_string())))?;
        AccountStore::atomic_write_secure(&settings_bytes, &settings_path)?;

        if let Ok(token_str) = std::str::from_utf8(&token_bytes) {
            let _ = self
                .system
                .write_keychain_generic_password("gemini", "antigravity-acp", token_str)
                .await;
        }

        let pids = self.system.find_process_pids("agy_acp_server").await;
        if !pids.is_empty() {
            self.system.terminate_processes(&pids, false).await;
        }
        Ok(())
    }

    async fn switch_cli_agy(&self, account: &Account) -> Result<(), SwitchError> {
        self.write_system_keychain(account).await?;
        self.write_cli_file_credentials(account)?;
        Ok(())
    }

    fn unified_session_flag_path(&self) -> PathBuf {
        self.home_dir.join(".gemini/antigravity-unified-session")
    }

    fn cli_unified_session_flag_path(&self) -> PathBuf {
        self.home_dir
            .join(".gemini/antigravity-cli-unified-session")
    }

    fn standalone_token_fallback_paths(&self) -> [PathBuf; 2] {
        [
            self.home_dir.join(".gemini/jetski-standalone-oauth-token"),
            self.home_dir
                .join(".gemini/jetski-standalone-oauth-token-unified"),
        ]
    }

    pub fn account_uses_unified_slot(account: &Account) -> bool {
        let profile = OAuthClientProfile::from_key(account.token.oauth_client_key.as_deref());
        profile == OAuthClientProfile::EnterpriseGcp || account.token.is_gcp_tos
    }

    fn generate_writer_id() -> String {
        let mut bytes = [0u8; 32];
        bytes[..16].copy_from_slice(Uuid::new_v4().as_bytes());
        bytes[16..].copy_from_slice(Uuid::new_v4().as_bytes());
        BASE64URL.encode(bytes)
    }

    pub fn decode_go_keyring_secret(raw: &str) -> Option<String> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }
        if let Some(b64) = trimmed.strip_prefix(Self::GO_KEYRING_BASE64_PREFIX) {
            let decoded = BASE64.decode(b64.trim()).ok()?;
            return String::from_utf8(decoded).ok();
        }
        if let Some(hex) = trimmed.strip_prefix(Self::GO_KEYRING_HEX_PREFIX) {
            let hex_bytes = hex.trim().as_bytes();
            let mut out = Vec::with_capacity(hex_bytes.len() / 2);
            let mut i = 0;
            while i + 1 < hex_bytes.len() {
                let pair = std::str::from_utf8(&hex_bytes[i..i + 2]).ok()?;
                let byte = u8::from_str_radix(pair, 16).ok()?;
                out.push(byte);
                i += 2;
            }
            return String::from_utf8(out).ok();
        }
        Some(trimmed.to_string())
    }

    fn parse_keychain_slot_json(slot_account: &str, raw_secret: &str) -> Option<KeychainSlotData> {
        let decoded = Self::decode_go_keyring_secret(raw_secret)?;
        let value: Value = serde_json::from_str(&decoded).ok()?;
        let email = value
            .get("id_token_email")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| s.contains('@'))
            .map(str::to_string);
        let auth_method = value
            .get("auth_method")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let unified = value
            .get("unified")
            .and_then(Value::as_bool)
            .unwrap_or(slot_account == Self::UNIFIED_KEYCHAIN_ACCOUNT);
        let writer_id = value
            .get("writer_id")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let has_token = value.get("token").is_some_and(|t| {
            t.get("access_token")
                .and_then(Value::as_str)
                .is_some_and(|s| !s.trim().is_empty())
                || t.get("refresh_token")
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.trim().is_empty())
        });
        let aicode_scope_sign_out_attempted = value
            .get("aicode_scope_sign_out_attempted_at")
            .and_then(Value::as_str)
            .is_some_and(|s| !s.trim().is_empty());
        Some(KeychainSlotData {
            slot_account: slot_account.to_string(),
            email,
            auth_method,
            unified,
            writer_id,
            has_token,
            aicode_scope_sign_out_attempted,
        })
    }

    /// Reads only Keychain metadata stamps (`cdat`/`mdat`) + unified flag presence without reading secrets.
    pub async fn observe_keychain_slot(&self) -> KeychainSlotObservation {
        let unified_flag_present = self.unified_session_flag_path().exists();
        let slot_account = if unified_flag_present {
            Self::UNIFIED_KEYCHAIN_ACCOUNT
        } else {
            Self::LEGACY_KEYCHAIN_ACCOUNT
        };
        let stamps = self
            .system
            .read_keychain_item_stamps(Self::KEYCHAIN_SERVICE, slot_account)
            .await;
        KeychainSlotObservation {
            slot_account: slot_account.to_string(),
            unified_flag_present,
            stamps,
        }
    }

    /// Reads the active `gemini/antigravity*` Keychain slot using the same `slottedTokenStorage`
    /// flag rule as Antigravity 2.x (`language_server`) and `agy`.
    pub async fn read_active_keychain_slot(&self) -> Option<KeychainSlotData> {
        let unified_flag_present = self.unified_session_flag_path().exists();
        let (primary, fallback) = if unified_flag_present {
            (Self::UNIFIED_KEYCHAIN_ACCOUNT, Self::LEGACY_KEYCHAIN_ACCOUNT)
        } else {
            (Self::LEGACY_KEYCHAIN_ACCOUNT, Self::UNIFIED_KEYCHAIN_ACCOUNT)
        };

        if let Some(raw) = self
            .system
            .read_keychain_generic_password(Self::KEYCHAIN_SERVICE, primary)
            .await
            && let Some(parsed) = Self::parse_keychain_slot_json(primary, &raw)
        {
            return Some(parsed);
        }

        if let Some(raw) = self
            .system
            .read_keychain_generic_password(Self::KEYCHAIN_SERVICE, fallback)
            .await
            && let Some(parsed) = Self::parse_keychain_slot_json(fallback, &raw)
        {
            return Some(parsed);
        }

        None
    }

    fn write_cli_file_credentials(&self, account: &Account) -> Result<(), SwitchError> {
        let gemini_dir = self.home_dir.join(".gemini");
        let expiry_secs = if account.token.expiry_timestamp > 10_000_000_000 {
            account.token.expiry_timestamp / 1000
        } else if account.token.expiry_timestamp > 0 {
            account.token.expiry_timestamp
        } else {
            Utc::now().timestamp() + 3600
        };

        let oauth_creds = json!({
            "access_token": account.token.access_token,
            "refresh_token": account.token.refresh_token,
            "token_type": "Bearer",
            "expiry_date": expiry_secs * 1000,
            "id_token": account.token.id_token.as_deref().unwrap_or("")
        });
        if let Ok(data) = serde_json::to_vec_pretty(&oauth_creds) {
            AccountStore::atomic_write_secure(&data, &gemini_dir.join("oauth_creds.json"))?;
        }

        let active_obj = json!({
            "active": account.email,
            "old": []
        });
        if let Ok(data) = serde_json::to_vec_pretty(&active_obj) {
            AccountStore::atomic_write_secure(&data, &gemini_dir.join("google_accounts.json"))?;
        }
        Ok(())
    }

    async fn write_system_keychain(&self, account: &Account) -> Result<(), SwitchError> {
        let now = Utc::now().timestamp();
        let raw_expiry = if account.token.expiry_timestamp > 0 {
            account.token.expiry_timestamp
        } else {
            now + 3600
        };
        let expiry_secs = if raw_expiry > 10_000_000_000 {
            raw_expiry / 1000
        } else {
            raw_expiry
        };
        let expiry_str = DateTime::from_timestamp(expiry_secs, 0)
            .unwrap_or_else(Utc::now)
            .to_rfc3339_opts(SecondsFormat::Secs, true);
        let expires_in = (expiry_secs - now).max(60);
        let token_type = if account.token.token_type.trim().is_empty() {
            "Bearer"
        } else {
            account.token.token_type.as_str()
        };

        let is_unified = Self::account_uses_unified_slot(account);
        let auth_method = if is_unified { "gcp" } else { "consumer" };
        let mut payload = json!({
            "token": {
                "access_token": account.token.access_token,
                "token_type": token_type,
                "refresh_token": account.token.refresh_token,
                "expiry": expiry_str,
                "expires_in": expires_in
            },
            "auth_method": auth_method,
            "id_token_email": account.email,
            "writer_id": Self::generate_writer_id()
        });
        if is_unified && let Some(obj) = payload.as_object_mut() {
            obj.insert("unified".to_string(), Value::Bool(true));
        }

        let json_data = serde_json::to_vec(&payload)
            .map_err(|e| SwitchError::KeychainWriteFailed(format!("序列化槽位凭据失败: {e}")))?;
        let encoded = format!("{}{}", Self::GO_KEYRING_BASE64_PREFIX, BASE64.encode(json_data));

        let (target_slot, stale_slot) = if is_unified {
            (Self::UNIFIED_KEYCHAIN_ACCOUNT, Self::LEGACY_KEYCHAIN_ACCOUNT)
        } else {
            (Self::LEGACY_KEYCHAIN_ACCOUNT, Self::UNIFIED_KEYCHAIN_ACCOUNT)
        };

        let wrote = self
            .system
            .write_keychain_generic_password(Self::KEYCHAIN_SERVICE, target_slot, &encoded)
            .await;
        if !wrote {
            return Err(SwitchError::KeychainWriteFailed(format!(
                "无法写入 Keychain 槽位 {}/{target_slot}",
                Self::KEYCHAIN_SERVICE
            )));
        }

        // Synchronize `slottedTokenStorage` unified session marker file & clear inactive slot
        // so `Antigravity.app` 2.x (`language_server`) and `agy` read the exact slot we wrote.
        let unified_flag = self.unified_session_flag_path();
        let cli_unified_flag = self.cli_unified_session_flag_path();
        if is_unified {
            AccountStore::atomic_write_secure(&[], &unified_flag).map_err(|e| {
                SwitchError::KeychainWriteFailed(format!(
                    "无法创建 unified session 标记文件 {}: {e}",
                    unified_flag.display()
                ))
            })?;
        } else {
            for flag in [&unified_flag, &cli_unified_flag] {
                if let Err(err) = fs::remove_file(flag)
                    && err.kind() != std::io::ErrorKind::NotFound
                {
                    return Err(SwitchError::KeychainWriteFailed(format!(
                        "无法清理 unified session 标记文件 {}: {err}",
                        flag.display()
                    )));
                }
            }
        }

        let _ = self
            .system
            .delete_keychain_generic_password(Self::KEYCHAIN_SERVICE, stale_slot)
            .await;

        for fallback_file in self.standalone_token_fallback_paths() {
            let _ = fs::remove_file(fallback_file);
        }

        Ok(())
    }

    pub async fn detect_active_hosts(
        &self,
        accounts: &[Account],
        config: &AppConfig,
    ) -> Vec<HostActiveStatus> {
        let index = self.store.load_index().await;
        let mut email_map: HashMap<String, String> = HashMap::new();
        let mut id_map: HashMap<String, String> = HashMap::new();
        for acc in accounts {
            email_map
                .entry(acc.email.to_lowercase())
                .or_insert_with(|| acc.id.clone());
            id_map
                .entry(acc.id.clone())
                .or_insert_with(|| acc.email.clone());
        }

        let (app_pat, _, _) = Self::host_patterns(TargetHost::App);
        let (ide_pat, _, _) = Self::host_patterns(TargetHost::Ide);

        let (
            app_pids,
            app_ws,
            ide_pids,
            ide_ws,
            acp_pids,
            agy_pids,
            app_installed_url,
            ide_installed_url,
            keychain_slot,
        ) = tokio::join!(
            self.system.find_process_pids(app_pat),
            self.system
                .is_application_running("Antigravity", Some("com.google.antigravity")),
            self.system.find_process_pids(ide_pat),
            self.system.is_application_running("Antigravity IDE", None),
            self.system.find_process_pids("agy_acp_server"),
            self.system.find_process_pids(r"(^|/|\\)agy(\.exe)?( |$)"),
            self.system
                .installed_application_path("Antigravity", Some("com.google.antigravity")),
            self.system
                .installed_application_path("Antigravity IDE", None),
            self.read_active_keychain_slot(),
        );

        let keychain_signed_out = keychain_slot.as_ref().is_some_and(|s| !s.has_token);
        let keychain_email = keychain_slot.and_then(|s| s.email);
        let is_app_running = !app_pids.is_empty() || app_ws;
        let is_ide_running = !ide_pids.is_empty() || ide_ws;
        let is_acp_running = !acp_pids.is_empty();
        let is_agy_running = !agy_pids.is_empty();

        TargetHost::INDIVIDUAL
            .into_iter()
            .map(|host| {
                let dir = self.resolve_storage_directory(host, config);
                let storage_path = dir.as_ref().map(|d| d.to_string_lossy().into_owned());
                match host {
                    TargetHost::App => {
                        let app_exists = app_installed_url.is_some()
                            || dir.as_ref().is_some_and(|d| d.join("state.vscdb").exists());
                        let db_email = dir
                            .as_ref()
                            .and_then(|d| SqliteStateInjector::read_active_email(&d.join("state.vscdb")));
                        let fallback = index
                            .current_classic_account_id
                            .as_ref()
                            .and_then(|id| id_map.get(id).cloned());
                        // Antigravity 2.x Hub reads auth exclusively from the Keychain slot;
                        // if Keychain holds a signed-out tombstone, report unauthenticated instead
                        // of masking it with stale state.vscdb / index.json entries.
                        let (email, matched) = if keychain_signed_out {
                            (None, None)
                        } else {
                            let email = keychain_email.clone().or(db_email).or(fallback);
                            let matched = match email.as_ref() {
                                Some(e) => email_map.get(&e.to_lowercase()).cloned(),
                                None => index.current_classic_account_id.clone(),
                            };
                            (email, matched)
                        };
                        HostActiveStatus {
                            host,
                            installed: app_exists,
                            running: is_app_running,
                            active_email: email,
                            matched_account_id: matched,
                            storage_path,
                        }
                    }
                    TargetHost::Ide => {
                        let ide_exists = ide_installed_url.is_some()
                            || dir.as_ref().is_some_and(|d| d.join("state.vscdb").exists());
                        let db_email = dir
                            .as_ref()
                            .and_then(|d| SqliteStateInjector::read_active_email(&d.join("state.vscdb")));
                        let fallback = index
                            .current_ide_account_id
                            .as_ref()
                            .and_then(|id| id_map.get(id).cloned());
                        let email = db_email.or_else(|| keychain_email.clone()).or(fallback);
                        let matched = match email.as_ref() {
                            Some(e) => email_map.get(&e.to_lowercase()).cloned(),
                            None => index.current_ide_account_id.clone(),
                        };
                        HostActiveStatus {
                            host,
                            installed: ide_exists,
                            running: is_ide_running,
                            active_email: email,
                            matched_account_id: matched,
                            storage_path,
                        }
                    }
                    TargetHost::Plugin => {
                        let installed = dir
                            .as_ref()
                            .is_some_and(|d| d.join("acp_token.json").exists());
                        let email = index
                            .current_acp_account_id
                            .as_ref()
                            .and_then(|id| id_map.get(id).cloned());
                        HostActiveStatus {
                            host,
                            installed,
                            running: is_acp_running,
                            active_email: email,
                            matched_account_id: index.current_acp_account_id.clone(),
                            storage_path,
                        }
                    }
                    TargetHost::Agy => {
                        let active_file = self.home_dir.join(".gemini/google_accounts.json");
                        let file_email = fs::read(&active_file)
                            .ok()
                            .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
                            .and_then(|v| v.get("active").and_then(Value::as_str).map(str::to_string))
                            .filter(|s| s.contains('@'));
                        let custom_cli_exists = config
                            .custom_paths
                            .agy_cli_path
                            .as_deref()
                            .is_some_and(|p| !p.trim().is_empty() && Path::new(p).exists());
                        let cli_installed = active_file.exists()
                            || custom_cli_exists
                            || Path::new("/usr/local/bin/agy").exists()
                            || Path::new("/opt/homebrew/bin/agy").exists()
                            || self.home_dir.join(".local/bin/agy").exists()
                            || self.home_dir.join(".local/bin/agy.exe").exists();
                        let (email, matched) = if keychain_signed_out {
                            (None, None)
                        } else {
                            let email = keychain_email
                                .clone()
                                .or(file_email)
                                .or_else(|| {
                                    index
                                        .current_agy_account_id
                                        .as_ref()
                                        .and_then(|id| id_map.get(id).cloned())
                                });
                            let matched = match email.as_ref() {
                                Some(e) => email_map.get(&e.to_lowercase()).cloned(),
                                None => index.current_agy_account_id.clone(),
                            };
                            (email, matched)
                        };
                        HostActiveStatus {
                            host,
                            installed: cli_installed,
                            running: is_agy_running,
                            active_email: email,
                            matched_account_id: matched,
                            storage_path,
                        }
                    }
                    TargetHost::All => unreachable!(),
                }
            })
            .collect()
    }

    pub async fn run_diagnostics(
        &self,
        config: &AppConfig,
        fingerprint: &HubFingerprint,
    ) -> Vec<DiagnosticCheckItem> {
        let mut items = Vec::new();
        let data_exists = self.store.base_dir().exists();
        items.push(DiagnosticCheckItem::new(
            "独立数据目录",
            format!(
                "{}（原子落盘存储，0700/0600）",
                self.store.base_dir().display()
            ),
            if data_exists {
                DiagnosticSeverity::Ok
            } else {
                DiagnosticSeverity::Error
            },
        ));

        items.push(DiagnosticCheckItem::new(
            "出站 Hub 指纹",
            format!(
                "v{} · CL {}（来源：{}）",
                fingerprint.version, fingerprint.changelist, fingerprint.source
            ),
            if fingerprint.source == "local" {
                DiagnosticSeverity::Ok
            } else {
                DiagnosticSeverity::Warning
            },
        ));

        let slot = self.read_active_keychain_slot().await;
        let unified_flag = self.unified_session_flag_path().exists();
        items.push(DiagnosticCheckItem::new(
            "系统凭据槽位（Keychain）",
            match &slot {
                Some(s) if !s.has_token && s.aicode_scope_sign_out_attempted => format!(
                    "{}/{} · 模式：{} · 已退出登录（检测到缺少 aicode 作用域触发自动登出）",
                    Self::KEYCHAIN_SERVICE,
                    s.slot_account,
                    if unified_flag { "Unified" } else { "Consumer" },
                ),
                Some(s) if !s.has_token => format!(
                    "{}/{} · 模式：{} · 未包含有效令牌（可能已退出登录）",
                    Self::KEYCHAIN_SERVICE,
                    s.slot_account,
                    if unified_flag { "Unified" } else { "Consumer" },
                ),
                Some(s) => format!(
                    "{}/{} · 模式：{} · 邮箱：{}",
                    Self::KEYCHAIN_SERVICE,
                    s.slot_account,
                    if unified_flag { "Unified" } else { "Consumer" },
                    agm_domain::AccountPrivacyMask::mask_email(
                        s.email.as_deref().unwrap_or("未解析"),
                        config.mask_account_info
                    )
                ),
                None => format!(
                    "未读取到 {}/antigravity* 凭据（unified 标记：{}）",
                    Self::KEYCHAIN_SERVICE,
                    if unified_flag { "存在" } else { "不存在" }
                ),
            },
            if slot.as_ref().is_some_and(|s| s.has_token) {
                DiagnosticSeverity::Ok
            } else {
                DiagnosticSeverity::Warning
            },
        ));

        let accounts = self.store.list_accounts().await;
        let hosts = self.detect_active_hosts(&accounts, config).await;
        for status in hosts {
            let detail = if status.installed {
                let run_label = if status.running { "运行中" } else { "未运行" };
                let acc_label = status
                    .active_email
                    .as_deref()
                    .map(|e| agm_domain::AccountPrivacyMask::mask_email(e, config.mask_account_info))
                    .unwrap_or_else(|| "未绑定账号".to_string());
                let path = status.storage_path.as_deref().unwrap_or("-");
                format!("{run_label} · 当前：{acc_label} · 路径：{path}")
            } else {
                format!(
                    "未检测到安装或配置目录（{}）",
                    status.storage_path.as_deref().unwrap_or("-")
                )
            };
            items.push(DiagnosticCheckItem::new(
                status.host.full_title(),
                detail,
                if status.installed {
                    DiagnosticSeverity::Ok
                } else {
                    DiagnosticSeverity::Warning
                },
            ));
        }

        let gemini_dir = self.home_dir.join(".gemini/antigravity");
        let has_telemetry =
            gemini_dir.join("conversations").exists() || gemini_dir.join("brain").exists();
        items.push(DiagnosticCheckItem::new(
            "本地零代理遥测数据源",
            if has_telemetry {
                format!("已发现 {}（只读解析）", gemini_dir.display())
            } else {
                "暂未发现本地会话记录目录".to_string()
            },
            if has_telemetry {
                DiagnosticSeverity::Ok
            } else {
                DiagnosticSeverity::Warning
            },
        ));

        items
    }
}

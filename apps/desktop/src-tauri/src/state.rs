use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Duration;

use agm_core::{AntigravityServices, BanCheckPolicy, KeychainSlotObservation, SwitchError};
use agm_domain::{
    Account, AccountPrivacyMask, AccountSelectionFilter, AppConfig, DiagnosticCheckItem,
    HostActiveStatus, LowQuotaAlertPayload, LowQuotaBreach, LowQuotaMonitor, LowQuotaPoolKind,
    ModelPoolPreference, SmartPickEngine, SmartPickRecommendation, TargetHost, TelemetryRange,
    TelemetrySnapshot, TokenInfo,
};
use agm_infra::{HubFingerprint, LocalOAuthCallbackServer};
use chrono::{Duration as ChronoDuration, Utc};
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter};
use tokio::sync::{Mutex, RwLock};
use tokio::task::AbortHandle;
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ToastEvent {
    pub id: String,
    pub message: String,
    pub tone: String, // "success" | "info" | "warning" | "error"
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppSnapshot {
    pub accounts: Vec<Account>,
    pub host_statuses: Vec<HostActiveStatus>,
    pub config: AppConfig,
    pub today_telemetry: TelemetrySnapshot,
    pub is_refreshing_all: bool,
    pub is_probing_all_bans: bool,
    pub refreshing_account_ids: Vec<String>,
    pub switching_host: Option<TargetHost>,
    pub last_refresh_timestamp: Option<i64>,
    pub storage_footprint_bytes: u64,
    pub diagnostics: Vec<DiagnosticCheckItem>,
    pub is_running_diagnostics: bool,
    pub active_low_quota_alert: Option<LowQuotaAlertPayload>,
    pub low_quota_countdown_remaining: Option<i32>,
    pub recommendation: Option<SmartPickRecommendation>,
    pub hub_fingerprint: HubFingerprint,
    pub data_dir: String,
    pub platform: String,
    pub app_version: String,
}

impl AppSnapshot {
    pub fn primary_active_account(&self) -> Option<&Account> {
        for host in TargetHost::INDIVIDUAL {
            if let Some(acc) = self.account_for_host(host) {
                return Some(acc);
            }
        }
        self.accounts.first()
    }

    pub fn account_for_host(&self, host: TargetHost) -> Option<&Account> {
        let status = self.host_statuses.iter().find(|h| h.host == host)?;
        if let Some(id) = status.matched_account_id.as_deref()
            && let Some(acc) = self.accounts.iter().find(|a| a.id == id)
        {
            return Some(acc);
        }
        if let Some(email) = status.active_email.as_deref()
            && let Some(acc) = self
                .accounts
                .iter()
                .find(|a| a.email.eq_ignore_ascii_case(email))
        {
            return Some(acc);
        }
        None
    }

    pub fn distinct_bound_account_ids(&self) -> Vec<String> {
        let mut seen = HashSet::new();
        let mut ids = Vec::new();
        for status in &self.host_statuses {
            if let Some(acc) = self.account_for_host(status.host)
                && seen.insert(acc.id.clone())
            {
                ids.push(acc.id.clone());
            }
        }
        ids
    }

    pub fn recompute_recommendation(&mut self) {
        let active_ids: HashSet<String> = self
            .host_statuses
            .iter()
            .filter_map(|s| s.matched_account_id.clone())
            .collect();
        let exclude = if self.accounts.len() > 1 {
            active_ids
        } else {
            HashSet::new()
        };
        self.recommendation = SmartPickEngine::pick_best(
            &self.accounts,
            &AccountSelectionFilter {
                strategy: self.config.default_strategy,
                prefer_pool: self.config.default_pool_preference,
                healthy_only: true,
                exclude_account_ids: exclude,
                ..Default::default()
            },
        )
        .or_else(|| {
            SmartPickEngine::pick_best(
                &self.accounts,
                &AccountSelectionFilter {
                    strategy: self.config.default_strategy,
                    prefer_pool: self.config.default_pool_preference,
                    healthy_only: true,
                    ..Default::default()
                },
            )
        });
    }
}

pub struct AppState {
    pub services: AntigravityServices,
    pub inner: RwLock<AppSnapshot>,
    dismissed_fingerprints: Mutex<HashSet<String>>,
    pub active_oauth_server: Mutex<Option<Arc<LocalOAuthCallbackServer>>>,
    polling_handles: Mutex<Vec<AbortHandle>>,
    countdown_handle: Mutex<Option<AbortHandle>>,
    last_keychain_observation: Mutex<Option<KeychainSlotObservation>>,
}

impl AppState {
    pub fn new(services: AntigravityServices) -> Arc<Self> {
        let fingerprint = services.quota_client.fingerprint.clone();
        let data_dir = services.store.base_dir().to_string_lossy().into_owned();
        let snapshot = AppSnapshot {
            accounts: Vec::new(),
            host_statuses: Vec::new(),
            config: AppConfig::default(),
            today_telemetry: TelemetrySnapshot::empty(TelemetryRange::Today),
            is_refreshing_all: false,
            is_probing_all_bans: false,
            refreshing_account_ids: Vec::new(),
            switching_host: None,
            last_refresh_timestamp: None,
            storage_footprint_bytes: 0,
            diagnostics: Vec::new(),
            is_running_diagnostics: false,
            active_low_quota_alert: None,
            low_quota_countdown_remaining: None,
            recommendation: None,
            hub_fingerprint: fingerprint,
            data_dir,
            platform: std::env::consts::OS.to_string(),
            app_version: env!("CARGO_PKG_VERSION").to_string(),
        };
        Arc::new(Self {
            services,
            inner: RwLock::new(snapshot),
            dismissed_fingerprints: Mutex::new(HashSet::new()),
            active_oauth_server: Mutex::new(None),
            polling_handles: Mutex::new(Vec::new()),
            countdown_handle: Mutex::new(None),
            last_keychain_observation: Mutex::new(None),
        })
    }

    pub async fn snapshot(&self) -> AppSnapshot {
        self.inner.read().await.clone()
    }

    pub async fn emit_state(self: &Arc<Self>, app: &AppHandle) {
        let snap = self.snapshot().await;
        let _ = app.emit("state://updated", &snap);
        crate::tray::refresh_tray(app, &snap);
        crate::hud::sync_hud_window(app, &snap);
    }

    pub fn emit_toast(app: &AppHandle, message: impl Into<String>, tone: &str) {
        let _ = app.emit(
            "toast://show",
            ToastEvent {
                id: Uuid::new_v4().to_string(),
                message: message.into(),
                tone: tone.to_string(),
            },
        );
    }

    pub async fn bootstrap(self: &Arc<Self>, app: AppHandle) {
        let config = self.services.account_service.load_config().await;
        {
            let mut st = self.inner.write().await;
            st.config = config.clone();
        }
        self.reload_local_state(&app).await;
        let initial_obs = self.services.switch_service.observe_keychain_slot().await;
        *self.last_keychain_observation.lock().await = Some(initial_obs);
        self.restart_polling(app.clone()).await;

        let has_accounts = !self.inner.read().await.accounts.is_empty();
        if config.startup_refresh && has_accounts {
            let state = self.clone();
            let app_clone = app.clone();
            tokio::spawn(async move {
                state.refresh_all_quotas(&app_clone, true).await;
            });
        } else {
            self.evaluate_low_quota_alert(&app, true).await;
        }

        let state = self.clone();
        let app_clone = app.clone();
        tokio::spawn(async move {
            state.refresh_today_telemetry(&app_clone).await;
        });
    }

    pub async fn reload_local_state(self: &Arc<Self>, app: &AppHandle) {
        let config = self.inner.read().await.config.clone();
        let accounts = self.services.account_service.list_accounts().await;
        let hosts = self
            .services
            .switch_service
            .detect_active_hosts(&accounts, &config)
            .await;
        let footprint = self
            .services
            .account_service
            .storage_footprint_bytes()
            .await;

        {
            let mut st = self.inner.write().await;
            st.accounts = accounts;
            st.host_statuses = hosts;
            st.storage_footprint_bytes = footprint;
            st.recompute_recommendation();
        }
        self.emit_state(app).await;
    }

    pub async fn refresh_today_telemetry(self: &Arc<Self>, app: &AppHandle) {
        let snap = self
            .services
            .telemetry_service
            .load_snapshot(TelemetryRange::Today)
            .await;
        {
            let mut st = self.inner.write().await;
            st.today_telemetry = snap;
        }
        self.emit_state(app).await;
    }

    pub async fn restart_polling(self: &Arc<Self>, app: AppHandle) {
        {
            let mut handles = self.polling_handles.lock().await;
            for h in handles.drain(..) {
                h.abort();
            }
        }

        let config = self.inner.read().await.config.clone();
        let mut new_handles = Vec::new();

        if config.quota_polling_enabled {
            let minutes = config.quota_polling_interval_minutes.max(1) as u64;
            let state = self.clone();
            let app_clone = app.clone();
            let jh = tokio::spawn(async move {
                loop {
                    tokio::time::sleep(Duration::from_secs(minutes * 60)).await;
                    if !state.inner.read().await.accounts.is_empty() {
                        state.refresh_all_quotas(&app_clone, true).await;
                    }
                    state.refresh_today_telemetry(&app_clone).await;
                }
            });
            new_handles.push(jh.abort_handle());
        }

        if config.quota_polling_enabled || config.low_quota_alert_enabled {
            let state = self.clone();
            let app_clone = app.clone();
            let jh = tokio::spawn(async move {
                loop {
                    let interval = state.compute_active_monitor_interval_secs().await;
                    tokio::time::sleep(Duration::from_secs(interval)).await;
                    state.refresh_active_accounts_silently(&app_clone).await;
                }
            });
            new_handles.push(jh.abort_handle());
        }

        // `agyx`-style lightweight Keychain watcher (polls metadata stamps every 8s
        // without touching secrets unless `cdat`/`mdat` or unified session flag changes).
        {
            let state = self.clone();
            let app_clone = app.clone();
            let jh = tokio::spawn(async move {
                loop {
                    tokio::time::sleep(Duration::from_secs(8)).await;
                    state.watch_keychain_slot_tick(&app_clone).await;
                }
            });
            new_handles.push(jh.abort_handle());
        }

        *self.polling_handles.lock().await = new_handles;
    }

    async fn watch_keychain_slot_tick(self: &Arc<Self>, app: &AppHandle) {
        let (is_switching, keep_pinned) = {
            let st = self.inner.read().await;
            (st.switching_host.is_some(), st.config.keep_keychain_pinned)
        };
        if is_switching {
            return;
        }

        let obs = self.services.switch_service.observe_keychain_slot().await;
        let prev = {
            let mut guard = self.last_keychain_observation.lock().await;
            if guard.as_ref() == Some(&obs) {
                return;
            }
            let old = guard.clone();
            *guard = Some(obs.clone());
            old
        };

        let Some(prev) = prev else {
            return;
        };

        let new_sign_in = match (&obs.stamps, &prev.stamps) {
            (Some(cur), Some(old)) => cur.created.is_some() && cur.created != old.created,
            (Some(cur), None) => cur.created.is_some(),
            _ => false,
        };

        let slot = self.services.switch_service.read_active_keychain_slot().await;
        if slot
            .as_ref()
            .is_some_and(|s| !s.has_token && s.aicode_scope_sign_out_attempted)
        {
            Self::emit_toast(
                app,
                "检测到 Antigravity 因缺少 aicode 授权作用域自动退出登录，请在「添加账号」中重新授权该账号后再切换",
                "warning",
            );
        }
        let Some(slot_email) = slot.and_then(|s| s.email) else {
            self.reload_local_state(app).await;
            return;
        };

        let accounts = self.services.account_service.list_accounts().await;
        let matched_slot_acc = accounts
            .iter()
            .find(|a| a.email.eq_ignore_ascii_case(&slot_email));

        let index = self.services.store.load_index().await;
        let pinned_acc = index
            .pinned_keychain_account_id
            .as_deref()
            .and_then(|pid| accounts.iter().find(|a| a.id == pid));

        if let Some(pin) = pinned_acc
            && !pin.email.eq_ignore_ascii_case(&slot_email)
        {
            if new_sign_in {
                // Deliberate new manual sign-in inside Antigravity / agy: follow it.
                let next_pin = matched_slot_acc.map(|a| a.id.as_str());
                let _ = self.services.store.set_pinned_keychain_account(next_pin).await;
            } else if keep_pinned && !pin.is_restricted() {
                // Running session's token refresh overwrote the shared Keychain slot:
                // restore the pinned account immediately (just like `missuo/agyx`).
                if self
                    .services
                    .switch_service
                    .restore_keychain_slot_only(&pin.id)
                    .await
                    .is_ok()
                {
                    let updated_obs = self.services.switch_service.observe_keychain_slot().await;
                    *self.last_keychain_observation.lock().await = Some(updated_obs);
                }
            }
        } else if new_sign_in
            && let Some(acc) = matched_slot_acc
        {
            let _ = self
                .services
                .store
                .set_pinned_keychain_account(Some(&acc.id))
                .await;
        }

        self.reload_local_state(app).await;
    }

    async fn compute_active_monitor_interval_secs(&self) -> u64 {
        let st = self.inner.read().await;
        if st.accounts.is_empty() {
            return 60;
        }
        if !st.host_statuses.iter().any(|h| h.running) {
            return 120;
        }
        let threshold = f64::from(st.config.auto_switch_threshold_percent);
        let active_ids: HashSet<String> = st.distinct_bound_account_ids().into_iter().collect();
        let min_five_hour = st
            .accounts
            .iter()
            .filter(|a| active_ids.contains(&a.id))
            .filter_map(|a| a.quota.as_ref())
            .flat_map(|q| {
                [
                    q.dual_pool_snapshot(ModelPoolPreference::Gemini)
                        .five_hour_percent,
                    q.dual_pool_snapshot(ModelPoolPreference::Claude)
                        .five_hour_percent,
                ]
            })
            .flatten()
            .min_by(f64::total_cmp);

        if min_five_hour.is_some_and(|v| v <= (threshold + 10.0).max(15.0)) {
            20
        } else {
            45
        }
    }

    async fn refresh_active_accounts_silently(self: &Arc<Self>, app: &AppHandle) {
        let (accounts, config, busy) = {
            let st = self.inner.read().await;
            (
                st.accounts.clone(),
                st.config.clone(),
                st.accounts.is_empty() || st.is_refreshing_all || st.switching_host.is_some(),
            )
        };
        if busy {
            return;
        }

        let latest_hosts = self
            .services
            .switch_service
            .detect_active_hosts(&accounts, &config)
            .await;
        let (target_ids, bound_set) = {
            let mut st = self.inner.write().await;
            st.host_statuses = latest_hosts;
            st.recompute_recommendation();
            let mut ids = st.distinct_bound_account_ids();
            let bound: HashSet<String> = ids.iter().cloned().collect();
            if ids.is_empty()
                && let Some(primary) = st.primary_active_account()
            {
                ids.push(primary.id.clone());
            }
            let now = Utc::now();
            for acc in &st.accounts {
                if ids.len() >= bound.len() + 2 {
                    break;
                }
                if !ids.contains(&acc.id)
                    && !acc.is_restricted()
                    && acc
                        .quota
                        .as_ref()
                        .is_some_and(|q| q.has_expired_reset_window(now))
                {
                    ids.push(acc.id.clone());
                }
            }
            let refreshing: HashSet<&str> = st
                .refreshing_account_ids
                .iter()
                .map(String::as_str)
                .collect();
            let pending: Vec<String> = ids
                .into_iter()
                .filter(|id| !refreshing.contains(id.as_str()))
                .collect();
            (pending, bound)
        };

        if target_ids.is_empty() {
            return;
        }

        let mut handles = Vec::new();
        for id in target_ids {
            let qs = self.services.quota_service.clone();
            handles.push(tokio::spawn(async move {
                qs.refresh_quota(
                    &id,
                    BanCheckPolicy::IfStale {
                        max_age_seconds: 180,
                    },
                    false,
                    true,
                )
                .await
                .ok()
            }));
        }

        let mut outcomes = Vec::new();
        for h in handles {
            if let Ok(Some(o)) = h.await {
                outcomes.push(o);
            }
        }

        if !outcomes.is_empty() {
            {
                let mut st = self.inner.write().await;
                st.last_refresh_timestamp = Some(Utc::now().timestamp());
            }
            self.reload_local_state(app).await;

            let masked = self.inner.read().await.config.mask_account_info;
            if let Some(banned) = outcomes
                .iter()
                .find(|o| o.newly_banned && bound_set.contains(&o.account.id))
            {
                let label = AccountPrivacyMask::compact_menu_bar_email(&banned.account.email, masked);
                Self::emit_toast(
                    app,
                    format!("当前活跃账号 {label} 已被上游封禁，请立即热切"),
                    "error",
                );
            } else if let Some(rest) = outcomes
                .iter()
                .find(|o| o.newly_restricted && bound_set.contains(&o.account.id))
            {
                let label = AccountPrivacyMask::compact_menu_bar_email(&rest.account.email, masked);
                Self::emit_toast(
                    app,
                    format!("当前活跃账号 {label} 受限不可用，请切换账号"),
                    "warning",
                );
            }
            self.evaluate_low_quota_alert(app, true).await;
        }
    }

    pub async fn update_config(
        self: &Arc<Self>,
        app: &AppHandle,
        next_raw: AppConfig,
    ) -> Result<AppConfig, String> {
        let next = next_raw.clamped();
        let prev = {
            let mut st = self.inner.write().await;
            let prev = st.config.clone();
            st.config = next.clone();
            st.recompute_recommendation();
            prev
        };

        self.services
            .account_service
            .save_config(&next)
            .await
            .map_err(|e| e.to_string())?;
        self.restart_polling(app.clone()).await;
        self.emit_state(app).await;

        if !next.low_quota_alert_enabled {
            let is_real_alert = self
                .inner
                .read()
                .await
                .active_low_quota_alert
                .as_ref()
                .is_some_and(|a| !a.is_preview);
            if is_real_alert {
                self.clear_low_quota_state(app).await;
            }
        } else if prev.low_quota_alert_enabled != next.low_quota_alert_enabled
            || prev.auto_switch_threshold_percent != next.auto_switch_threshold_percent
        {
            self.evaluate_low_quota_alert(app, true).await;
        }

        Ok(next)
    }

    pub fn evaluate_low_quota_alert<'a>(
        self: &'a Arc<Self>,
        app: &'a AppHandle,
        pop_hud: bool,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = ()> + Send + 'a>> {
        Box::pin(async move {
        let (accounts, host_statuses, config, switching) = {
            let st = self.inner.read().await;
            (
                st.accounts.clone(),
                st.host_statuses.clone(),
                st.config.clone(),
                st.switching_host.is_some(),
            )
        };

        let recovered = LowQuotaMonitor::recovered_account_ids(
            &accounts,
            config.auto_switch_threshold_percent,
        );
        if !recovered.is_empty() {
            let mut dismissed = self.dismissed_fingerprints.lock().await;
            dismissed.retain(|fp| {
                fp.split('|')
                    .next()
                    .is_none_or(|acc_id| !recovered.contains(acc_id))
            });
        }

        if !config.low_quota_alert_enabled {
            if self
                .inner
                .read()
                .await
                .active_low_quota_alert
                .as_ref()
                .is_some_and(|a| !a.is_preview)
            {
                self.clear_low_quota_state(app).await;
            }
            return;
        }
        if switching {
            return;
        }

        let dismissed = self.dismissed_fingerprints.lock().await.clone();
        let next_alert =
            LowQuotaMonitor::evaluate(&accounts, &host_statuses, &config, &dismissed);

        let Some(next_alert) = next_alert else {
            if self
                .inner
                .read()
                .await
                .active_low_quota_alert
                .as_ref()
                .is_some_and(|a| !a.is_preview)
            {
                self.clear_low_quota_state(app).await;
            }
            return;
        };

        if let Some(existing) = &self.inner.read().await.active_low_quota_alert
            && !existing.is_preview
            && existing.fingerprint == next_alert.fingerprint
        {
            return;
        }

        self.present_low_quota_alert(app, next_alert, pop_hud).await;
        })
    }

    pub async fn present_low_quota_alert(
        self: &Arc<Self>,
        app: &AppHandle,
        alert: LowQuotaAlertPayload,
        _pop_hud: bool,
    ) {
        if let Some(h) = self.countdown_handle.lock().await.take() {
            h.abort();
        }

        let auto_countdown =
            alert.auto_switch_enabled && alert.recommended_candidate.is_some();
        let delay_secs = alert.auto_switch_delay_seconds.max(3);
        let alert_id = alert.id.clone();

        {
            let mut st = self.inner.write().await;
            st.active_low_quota_alert = Some(alert);
            st.low_quota_countdown_remaining = if auto_countdown {
                Some(delay_secs)
            } else {
                None
            };
        }
        self.emit_state(app).await;

        if auto_countdown {
            let state = self.clone();
            let app_clone = app.clone();
            let jh = tokio::spawn(async move {
                let mut remaining = delay_secs;
                while remaining > 0 {
                    tokio::time::sleep(Duration::from_secs(1)).await;
                    let still_active = state
                        .inner
                        .read()
                        .await
                        .active_low_quota_alert
                        .as_ref()
                        .is_some_and(|a| a.id == alert_id);
                    if !still_active {
                        return;
                    }
                    remaining -= 1;
                    {
                        let mut st = state.inner.write().await;
                        st.low_quota_countdown_remaining = Some(remaining);
                    }
                    state.emit_state(&app_clone).await;
                }
                let still_active = state
                    .inner
                    .read()
                    .await
                    .active_low_quota_alert
                    .as_ref()
                    .is_some_and(|a| a.id == alert_id);
                if still_active {
                    let _ = Box::pin(state.confirm_low_quota_switch(&app_clone, true)).await;
                }
            });
            *self.countdown_handle.lock().await = Some(jh.abort_handle());
        }
    }

    pub async fn clear_low_quota_state(self: &Arc<Self>, app: &AppHandle) {
        if let Some(h) = self.countdown_handle.lock().await.take() {
            h.abort();
        }
        {
            let mut st = self.inner.write().await;
            st.active_low_quota_alert = None;
            st.low_quota_countdown_remaining = None;
        }
        self.emit_state(app).await;
    }

    pub async fn confirm_low_quota_switch(
        self: &Arc<Self>,
        app: &AppHandle,
        is_auto: bool,
    ) -> Result<(), String> {
        let Some(alert) = self.inner.read().await.active_low_quota_alert.clone() else {
            return Ok(());
        };
        let masked = self.inner.read().await.config.mask_account_info;
        self.clear_low_quota_state(app).await;

        if alert.is_preview {
            if let Some(cand) = alert.recommended_candidate {
                let label = AccountPrivacyMask::mask_email(&cand.account.email, masked);
                let msg = if is_auto {
                    format!("预览：倒计时结束，将自动热切至 {label}")
                } else {
                    format!("预览：已确认热切至 {label}（未改动宿主）")
                };
                Self::emit_toast(app, msg, "info");
            } else {
                Self::emit_toast(app, "模拟演示：弹窗流程正常（当前无备用健康账号）", "info");
            }
            return Ok(());
        }

        let Some(candidate) = alert.recommended_candidate else {
            let msg = SwitchError::NoHealthyAccountAvailable.to_string();
            Self::emit_toast(app, &msg, "warning");
            return Err(msg);
        };

        if alert.switch_target == TargetHost::All || alert.affected_hosts.len() <= 1 {
            self.switch_account(app, &candidate.account.id, alert.switch_target, None)
                .await?;
        } else {
            for host in &alert.affected_hosts {
                self.switch_account(app, &candidate.account.id, *host, None)
                    .await?;
            }
        }

        if is_auto {
            let label = AccountPrivacyMask::mask_email(&candidate.account.email, masked);
            Self::emit_toast(
                app,
                format!(
                    "5h 额度达到 {}% 界限，已自动热切至 {label}",
                    alert.threshold_percent
                ),
                "success",
            );
        }
        Ok(())
    }

    pub async fn dismiss_low_quota_alert(
        self: &Arc<Self>,
        app: &AppHandle,
        user_cancelled: bool,
    ) {
        let Some(alert) = self.inner.read().await.active_low_quota_alert.clone() else {
            return;
        };
        self.clear_low_quota_state(app).await;
        if !alert.is_preview {
            self.dismissed_fingerprints
                .lock()
                .await
                .insert(alert.fingerprint);
        }
        if user_cancelled && alert.auto_switch_enabled && alert.recommended_candidate.is_some() {
            Self::emit_toast(
                app,
                "已取消本次自动切号，当前 5h 重置窗口内不再重复提醒",
                "info",
            );
        }
    }

    pub async fn trigger_low_quota_preview(self: &Arc<Self>, app: &AppHandle) {
        let st = self.inner.read().await;
        let threshold = st.config.auto_switch_threshold_percent.clamp(1, 50);
        let simulated_pct = f64::from((threshold - 1).max(0));
        let preview_account = st.primary_active_account().cloned().unwrap_or_else(|| {
            let mut acc = Account::new("demo.primary@gmail.com", TokenInfo::new("", ""));
            acc.id = "preview-active".to_string();
            acc.name = Some("Demo Primary".to_string());
            acc
        });

        let breaches = vec![LowQuotaBreach {
            pool: LowQuotaPoolKind::Claude5h,
            current_percent: simulated_pct,
            reset_time_iso: Some((Utc::now() + ChronoDuration::hours(3)).to_rfc3339()),
        }];

        let candidate = LowQuotaMonitor::pick_replacement_candidate(
            &st.accounts,
            &preview_account.id,
            &breaches,
            threshold,
            &st.config,
        )
        .or_else(|| {
            let mut standby = Account::new("demo.standby@gmail.com", TokenInfo::new("", ""));
            standby.id = "preview-standby".to_string();
            standby.name = Some("Standby Pro".to_string());
            Some(SmartPickRecommendation {
                account: standby,
                effective_score: 96.0,
                reason: "剩余配额最高（96%）".to_string(),
            })
        });

        let alert = LowQuotaAlertPayload {
            id: Uuid::new_v4().to_string(),
            fingerprint: format!("preview-{}", Uuid::new_v4()),
            account: preview_account,
            affected_hosts: TargetHost::INDIVIDUAL.to_vec(),
            switch_target: TargetHost::All,
            breaches,
            threshold_percent: threshold,
            recommended_candidate: candidate,
            auto_switch_enabled: st.config.auto_switch_on_depleted,
            auto_switch_delay_seconds: st.config.low_quota_auto_switch_delay_seconds,
            is_preview: true,
        };
        drop(st);

        self.present_low_quota_alert(app, alert, true).await;
    }

    pub async fn refresh_quota(
        self: &Arc<Self>,
        app: &AppHandle,
        account_id: &str,
    ) -> Result<Account, String> {
        {
            let mut st = self.inner.write().await;
            if st.refreshing_account_ids.iter().any(|x| x == account_id) {
                return Err("该账号正在刷新中".to_string());
            }
            st.refreshing_account_ids.push(account_id.to_string());
        }
        self.emit_state(app).await;

        let res = self
            .services
            .quota_service
            .refresh_quota(account_id, BanCheckPolicy::Always, true, true)
            .await;

        {
            let mut st = self.inner.write().await;
            st.refreshing_account_ids.retain(|x| x != account_id);
        }

        match res {
            Ok(outcome) => {
                {
                    let mut st = self.inner.write().await;
                    st.last_refresh_timestamp = Some(Utc::now().timestamp());
                }
                self.reload_local_state(app).await;
                let masked = self.inner.read().await.config.mask_account_info;
                let email = AccountPrivacyMask::mask_email(&outcome.account.email, masked);
                if outcome.account.banned {
                    let code = outcome
                        .account
                        .banned_code
                        .as_deref()
                        .unwrap_or("TOS_VIOLATION");
                    Self::emit_toast(
                        app,
                        format!("{email} 检测到上游封禁（{code}），已禁止切换"),
                        "error",
                    );
                } else if outcome.account.validation_blocked {
                    Self::emit_toast(app, format!("{email} 需要人机验证，暂不可切换"), "warning");
                } else if let Some(w) = outcome.transient_warning {
                    Self::emit_toast(app, w, "warning");
                } else {
                    Self::emit_toast(app, format!("已刷新 {email} 配额"), "success");
                }
                self.evaluate_low_quota_alert(app, true).await;
                Ok(outcome.account)
            }
            Err(e) => {
                self.emit_state(app).await;
                let msg = format!("刷新失败：{e}");
                Self::emit_toast(app, &msg, "error");
                Err(msg)
            }
        }
    }

    pub async fn refresh_all_quotas(self: &Arc<Self>, app: &AppHandle, silent: bool) {
        let (target_ids, concurrency) = {
            let mut st = self.inner.write().await;
            if st.is_refreshing_all {
                return;
            }
            st.is_refreshing_all = true;
            (
                st.accounts.iter().map(|a| a.id.clone()).collect::<Vec<_>>(),
                st.config.refresh_concurrency.max(12) as usize,
            )
        };
        self.emit_state(app).await;

        let policy = if silent {
            BanCheckPolicy::IfStale {
                max_age_seconds: 600,
            }
        } else {
            BanCheckPolicy::Always
        };

        let summary = self
            .services
            .quota_service
            .refresh_all_quotas(
                &target_ids,
                concurrency,
                policy,
                None::<Arc<fn(Account)>>,
            )
            .await;

        {
            let mut st = self.inner.write().await;
            st.is_refreshing_all = false;
            st.last_refresh_timestamp = Some(Utc::now().timestamp());
        }
        self.reload_local_state(app).await;

        let state_bg = self.clone();
        let app_bg = app.clone();
        tokio::spawn(async move {
            state_bg.refresh_today_telemetry(&app_bg).await;
        });

        let (bound_ids, banned_count) = {
            let st = self.inner.read().await;
            (
                st.distinct_bound_account_ids()
                    .into_iter()
                    .collect::<HashSet<_>>(),
                st.accounts.iter().filter(|a| a.banned).count(),
            )
        };

        if !summary.newly_banned_accounts.is_empty() {
            let active_banned = summary
                .newly_banned_accounts
                .iter()
                .any(|a| bound_ids.contains(&a.id));
            if !silent || active_banned {
                Self::emit_toast(
                    app,
                    format!(
                        "检测到 {} 个账号已被上游封禁，已自动隔离禁止切换",
                        summary.newly_banned_accounts.len()
                    ),
                    "error",
                );
            }
        } else if !silent {
            if banned_count > 0 {
                Self::emit_toast(
                    app,
                    format!(
                        "配额刷新完成（{}/{} · {banned_count} 个已封禁）",
                        summary.succeeded, summary.total
                    ),
                    "success",
                );
            } else {
                Self::emit_toast(
                    app,
                    format!("配额刷新完成（{}/{}）", summary.succeeded, summary.total),
                    "success",
                );
            }
        }

        self.evaluate_low_quota_alert(app, true).await;
    }

    pub async fn probe_ban(
        self: &Arc<Self>,
        app: &AppHandle,
        account_id: &str,
    ) -> Result<Account, String> {
        match self.services.quota_service.probe_ban(account_id, true).await {
            Ok((acc, outcome)) => {
                self.reload_local_state(app).await;
                let masked = self.inner.read().await.config.mask_account_info;
                let email = AccountPrivacyMask::mask_email(&acc.email, masked);
                match outcome {
                    agm_domain::BanProbeOutcome::Banned { info } => {
                        Self::emit_toast(
                            app,
                            format!("{email} 检测到上游封禁（{}），已禁止切换", info.code),
                            "error",
                        );
                    }
                    agm_domain::BanProbeOutcome::ValidationRequired { message, .. } => {
                        Self::emit_toast(app, format!("{email} {message}"), "warning");
                    }
                    agm_domain::BanProbeOutcome::Forbidden { code, .. } => {
                        Self::emit_toast(
                            app,
                            format!("{email} 访问受限（{code}），已禁止切换"),
                            "error",
                        );
                    }
                    agm_domain::BanProbeOutcome::Unauthorized => {
                        Self::emit_toast(app, format!("{email} 凭据已失效 (401)，已禁用"), "error");
                    }
                    agm_domain::BanProbeOutcome::NotBanned => {
                        Self::emit_toast(
                            app,
                            format!("{email} 数据面探针正常，未被封禁"),
                            "success",
                        );
                    }
                    agm_domain::BanProbeOutcome::Unknown => {
                        Self::emit_toast(
                            app,
                            format!("{email} 探针返回不确定状态，保持原状"),
                            "warning",
                        );
                    }
                }
                Ok(acc)
            }
            Err(e) => {
                let msg = format!("探针失败：{e}");
                Self::emit_toast(app, &msg, "error");
                Err(msg)
            }
        }
    }

    pub async fn probe_all_bans(self: &Arc<Self>, app: &AppHandle) {
        let (ids, concurrency) = {
            let mut st = self.inner.write().await;
            if st.is_probing_all_bans || st.is_refreshing_all {
                return;
            }
            st.is_probing_all_bans = true;
            (
                st.accounts.iter().map(|a| a.id.clone()).collect::<Vec<_>>(),
                st.config.refresh_concurrency.max(12) as usize,
            )
        };
        self.emit_state(app).await;

        let summary = self
            .services
            .quota_service
            .probe_all_bans(&ids, concurrency, None::<Arc<fn(Account)>>)
            .await;

        {
            let mut st = self.inner.write().await;
            st.is_probing_all_bans = false;
        }
        self.reload_local_state(app).await;

        let banned_count = self
            .inner
            .read()
            .await
            .accounts
            .iter()
            .filter(|a| a.banned)
            .count();
        if banned_count > 0 {
            Self::emit_toast(
                app,
                format!(
                    "封禁检测完成（{}/{}），共发现 {banned_count} 个已封禁账号",
                    summary.succeeded, summary.total
                ),
                "warning",
            );
        } else {
            Self::emit_toast(
                app,
                format!("封禁检测完成（{}/{}），全部账号正常", summary.succeeded, summary.total),
                "success",
            );
        }
    }

    pub async fn switch_account(
        self: &Arc<Self>,
        app: &AppHandle,
        id: &str,
        target: TargetHost,
        force_restart: Option<bool>,
    ) -> Result<Account, String> {
        {
            let mut st = self.inner.write().await;
            st.switching_host = Some(target);
        }
        self.emit_state(app).await;

        let res = self
            .services
            .switch_service
            .switch_account(id, target, force_restart, true)
            .await;

        {
            let mut st = self.inner.write().await;
            st.switching_host = None;
        }

        let masked = self.inner.read().await.config.mask_account_info;
        match res {
            Ok(acc) => {
                let obs = self.services.switch_service.observe_keychain_slot().await;
                *self.last_keychain_observation.lock().await = Some(obs);
                self.reload_local_state(app).await;
                if self
                    .inner
                    .read()
                    .await
                    .active_low_quota_alert
                    .as_ref()
                    .is_some_and(|a| !a.is_preview)
                {
                    Box::pin(self.evaluate_low_quota_alert(app, false)).await;
                }
                let label = AccountPrivacyMask::mask_email(&acc.email, masked);
                Self::emit_toast(
                    app,
                    format!("已将 {} 切换至 {label}", target.full_title()),
                    "success",
                );
                Ok(acc)
            }
            Err(SwitchError::AccountRestricted { email, reason }) => {
                self.reload_local_state(app).await;
                let label = AccountPrivacyMask::mask_email(&email, masked);
                let msg = format!("无法切换 {label}：{reason}");
                Self::emit_toast(app, &msg, "error");
                Err(msg)
            }
            Err(e @ SwitchError::MissingRequiredScope { .. }) => {
                self.reload_local_state(app).await;
                let msg = e.to_string();
                Self::emit_toast(app, &msg, "warning");
                Err(msg)
            }
            Err(e) => {
                self.emit_state(app).await;
                let msg = format!("切号失败：{e}");
                Self::emit_toast(app, &msg, "error");
                Err(msg)
            }
        }
    }

    pub async fn smart_switch(
        self: &Arc<Self>,
        app: &AppHandle,
        target: TargetHost,
    ) -> Result<Account, String> {
        {
            let mut st = self.inner.write().await;
            if st.switching_host.is_some() {
                return Err("正在切换宿主中".to_string());
            }
            st.switching_host = Some(target);
        }
        self.emit_state(app).await;

        let (accounts, hosts, config) = {
            let st = self.inner.read().await;
            (st.accounts.clone(), st.host_statuses.clone(), st.config.clone())
        };
        // Only exclude accounts currently active on the TARGET host(s), so switching a single
        // host is never blocked by an account bound to a different host.
        let active_ids: HashSet<String> = hosts
            .iter()
            .filter(|h| match target {
                TargetHost::All => h.installed,
                single => h.host == single,
            })
            .filter_map(|h| h.matched_account_id.clone())
            .collect();
        let primary_active_id: Option<String> = hosts
            .iter()
            .find(|h| match target {
                TargetHost::All => h.installed && h.matched_account_id.is_some(),
                single => h.host == single && h.matched_account_id.is_some(),
            })
            .and_then(|h| h.matched_account_id.clone());
        let mut excluded = if accounts.len() > 1 {
            active_ids.clone()
        } else {
            HashSet::new()
        };
        let mut skipped_restricted = 0usize;

        for _ in 0..accounts.len().max(1) {
            let current_accounts = self.inner.read().await.accounts.clone();
            let restricted_only: HashSet<String> = excluded.difference(&active_ids).cloned().collect();
            let rec = SmartPickEngine::pick_best(
                &current_accounts,
                &AccountSelectionFilter {
                    strategy: config.default_strategy,
                    prefer_pool: config.default_pool_preference,
                    healthy_only: true,
                    exclude_account_ids: excluded.clone(),
                    ..Default::default()
                },
            )
            .or_else(|| {
                let mut fallback_excl = restricted_only.clone();
                if let Some(pid) = &primary_active_id {
                    fallback_excl.insert(pid.clone());
                }
                SmartPickEngine::pick_best(
                    &current_accounts,
                    &AccountSelectionFilter {
                        strategy: config.default_strategy,
                        prefer_pool: config.default_pool_preference,
                        healthy_only: true,
                        exclude_account_ids: fallback_excl,
                        ..Default::default()
                    },
                )
            })
            .or_else(|| {
                SmartPickEngine::pick_best(
                    &current_accounts,
                    &AccountSelectionFilter {
                        strategy: config.default_strategy,
                        prefer_pool: config.default_pool_preference,
                        healthy_only: true,
                        exclude_account_ids: restricted_only,
                        ..Default::default()
                    },
                )
            });

            let Some(rec) = rec else {
                self.inner.write().await.switching_host = None;
                self.emit_state(app).await;
                let msg = SwitchError::NoHealthyAccountAvailable.to_string();
                Self::emit_toast(app, &msg, "warning");
                return Err(msg);
            };

            match self
                .services
                .switch_service
                .switch_account(&rec.account.id, target, None, true)
                .await
            {
                Ok(acc) => {
                    let obs = self.services.switch_service.observe_keychain_slot().await;
                    *self.last_keychain_observation.lock().await = Some(obs);
                    self.inner.write().await.switching_host = None;
                    self.reload_local_state(app).await;
                    if self
                        .inner
                        .read()
                        .await
                        .active_low_quota_alert
                        .as_ref()
                        .is_some_and(|a| !a.is_preview)
                    {
                        self.evaluate_low_quota_alert(app, false).await;
                    }
                    let label = AccountPrivacyMask::mask_email(&acc.email, config.mask_account_info);
                    if skipped_restricted > 0 {
                        Self::emit_toast(
                            app,
                            format!("已跳过 {skipped_restricted} 个封禁/受限账号，切换至 {label}"),
                            "success",
                        );
                    } else {
                        Self::emit_toast(
                            app,
                            format!("已将 {} 切换至 {label}", target.full_title()),
                            "success",
                        );
                    }
                    return Ok(acc);
                }
                Err(SwitchError::AccountRestricted { .. }) => {
                    skipped_restricted += 1;
                    excluded.insert(rec.account.id);
                    self.reload_local_state(app).await;
                }
                Err(e) => {
                    self.inner.write().await.switching_host = None;
                    self.emit_state(app).await;
                    let msg = format!("切号失败：{e}");
                    Self::emit_toast(app, &msg, "error");
                    return Err(msg);
                }
            }
        }

        self.inner.write().await.switching_host = None;
        self.emit_state(app).await;
        let msg = SwitchError::NoHealthyAccountAvailable.to_string();
        Self::emit_toast(app, &msg, "warning");
        Err(msg)
    }

    pub async fn run_diagnostics(self: &Arc<Self>, app: &AppHandle) -> Vec<DiagnosticCheckItem> {
        let config = {
            let mut st = self.inner.write().await;
            st.is_running_diagnostics = true;
            st.config.clone()
        };
        self.emit_state(app).await;

        let items = self
            .services
            .switch_service
            .run_diagnostics(&config, &self.services.quota_client.fingerprint)
            .await;

        {
            let mut st = self.inner.write().await;
            st.diagnostics = items.clone();
            st.is_running_diagnostics = false;
        }
        self.emit_state(app).await;
        items
    }
}

pub fn build_active_hosts_map(
    accounts: &[Account],
    hosts: &[HostActiveStatus],
) -> HashMap<String, Vec<TargetHost>> {
    let email_to_id: HashMap<String, String> = accounts
        .iter()
        .map(|a| (a.email.to_lowercase(), a.id.clone()))
        .collect();
    let mut map: HashMap<String, Vec<TargetHost>> = HashMap::new();
    for h in hosts {
        let matched = h.matched_account_id.clone().or_else(|| {
            h.active_email
                .as_ref()
                .and_then(|e| email_to_id.get(&e.to_lowercase()).cloned())
        });
        if let Some(id) = matched {
            map.entry(id).or_default().push(h.host);
        }
    }
    map
}

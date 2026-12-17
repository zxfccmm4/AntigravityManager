use std::fs;
use std::path::PathBuf;
use std::sync::Arc;

use agm_domain::{
    Account, AppConfig, DeviceFingerprintGenerator, DeviceProfile, DeviceProfileSnapshot,
    DiagnosticCheckItem, TargetHost, TelemetryRange, TelemetrySnapshot,
};
use agm_infra::{LocalOAuthCallbackServer, OAuthClient, OAuthClientProfile};
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager, State};
use uuid::Uuid;

use crate::state::{AppSnapshot, AppState};
use crate::tray::show_main_window;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OAuthStartResult {
    pub auth_url: String,
    pub redirect_uri: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OAuthProgressEvent {
    pub status: String, // "listening" | "exchanging" | "success" | "error" | "cancelled"
    pub message: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ManualOAuthInput {
    pub raw_code_or_url: String,
    pub redirect_uri: Option<String>,
    pub profile: OAuthClientProfile,
    pub tags: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RefreshTokenInput {
    pub refresh_token: String,
    pub profile: OAuthClientProfile,
    pub tags: Vec<String>,
}

#[tauri::command]
pub async fn get_app_snapshot(state: State<'_, Arc<AppState>>) -> Result<AppSnapshot, String> {
    Ok(state.snapshot().await)
}

#[tauri::command]
pub async fn reload_local_state(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<AppSnapshot, String> {
    state.reload_local_state(&app).await;
    Ok(state.snapshot().await)
}

#[tauri::command]
pub async fn update_config(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    config: AppConfig,
) -> Result<AppConfig, String> {
    state.update_config(&app, config).await
}

#[tauri::command]
pub async fn toggle_privacy_mask(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<bool, String> {
    let mut cfg = state.inner.read().await.config.clone();
    cfg.mask_account_info = !cfg.mask_account_info;
    let enabled = cfg.mask_account_info;
    state.update_config(&app, cfg).await?;
    AppState::emit_toast(
        &app,
        if enabled {
            "已开启账号隐私打码"
        } else {
            "已关闭账号隐私打码"
        },
        "info",
    );
    Ok(enabled)
}

#[tauri::command]
pub async fn build_manual_oauth_url(profile: OAuthClientProfile) -> Result<OAuthStartResult, String> {
    let state_token = Uuid::new_v4().to_string();
    let redirect_uri = OAuthClient::DEFAULT_MANUAL_REDIRECT_URI.to_string();
    let url = OAuthClient::build_auth_url(&redirect_uri, &state_token, profile)
        .map_err(|e| e.to_string())?;
    Ok(OAuthStartResult {
        auth_url: url.to_string(),
        redirect_uri,
    })
}

#[tauri::command]
pub async fn start_auto_oauth(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    profile: OAuthClientProfile,
    tags: Vec<String>,
) -> Result<OAuthStartResult, String> {
    if let Some(prev) = state.active_oauth_server.lock().await.take() {
        prev.cancel().await;
    }

    let expected_state = Uuid::new_v4().to_string();
    let server = Arc::new(
        LocalOAuthCallbackServer::start(expected_state.clone())
            .await
            .map_err(|e| e.to_string())?,
    );
    let redirect_uri = server.redirect_uri().to_string();
    let auth_url = OAuthClient::build_auth_url(&redirect_uri, &expected_state, profile)
        .map_err(|e| e.to_string())?
        .to_string();

    *state.active_oauth_server.lock().await = Some(server.clone());

    let _ = app.emit(
        "oauth://progress",
        OAuthProgressEvent {
            status: "listening".to_string(),
            message: format!("正在监听本地回调 {redirect_uri}…"),
        },
    );

    let st_bg = state.inner().clone();
    let app_bg = app.clone();
    let redirect_clone = redirect_uri.clone();
    tokio::spawn(async move {
        match server.wait_for_code().await {
            Ok(code) => {
                let _ = app_bg.emit(
                    "oauth://progress",
                    OAuthProgressEvent {
                        status: "exchanging".to_string(),
                        message: "已收到回调授权码，正在换取凭据并拉取配额…".to_string(),
                    },
                );
                match st_bg
                    .services
                    .account_service
                    .complete_oauth_code(&code, &redirect_clone, profile, tags)
                    .await
                {
                    Ok(saved) => {
                        st_bg.reload_local_state(&app_bg).await;
                        AppState::emit_toast(&app_bg, format!("已添加账号 {}", saved.email), "success");
                        let _ = app_bg.emit(
                            "oauth://progress",
                            OAuthProgressEvent {
                                status: "success".to_string(),
                                message: format!("已添加账号 {}", saved.email),
                            },
                        );
                    }
                    Err(err) => {
                        let msg = err.to_string();
                        AppState::emit_toast(&app_bg, format!("OAuth 授权失败：{msg}"), "error");
                        let _ = app_bg.emit(
                            "oauth://progress",
                            OAuthProgressEvent {
                                status: "error".to_string(),
                                message: msg,
                            },
                        );
                    }
                }
            }
            Err(agm_infra::OAuthError::CallbackCancelled) => {
                let _ = app_bg.emit(
                    "oauth://progress",
                    OAuthProgressEvent {
                        status: "cancelled".to_string(),
                        message: "OAuth 监听已取消".to_string(),
                    },
                );
            }
            Err(err) => {
                let msg = err.to_string();
                let _ = app_bg.emit(
                    "oauth://progress",
                    OAuthProgressEvent {
                        status: "error".to_string(),
                        message: msg,
                    },
                );
            }
        }
        *st_bg.active_oauth_server.lock().await = None;
    });

    Ok(OAuthStartResult {
        auth_url,
        redirect_uri,
    })
}

#[tauri::command]
pub async fn cancel_auto_oauth(state: State<'_, Arc<AppState>>) -> Result<(), String> {
    if let Some(prev) = state.active_oauth_server.lock().await.take() {
        prev.cancel().await;
    }
    Ok(())
}

#[tauri::command]
pub async fn complete_oauth_code(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    input: ManualOAuthInput,
) -> Result<Account, String> {
    let redirect = input
        .redirect_uri
        .unwrap_or_else(|| OAuthClient::DEFAULT_MANUAL_REDIRECT_URI.to_string());
    let saved = state
        .services
        .account_service
        .complete_oauth_code(&input.raw_code_or_url, &redirect, input.profile, input.tags)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已添加账号 {}", saved.email), "success");
    Ok(saved)
}

#[tauri::command]
pub async fn add_account_refresh_token(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    input: RefreshTokenInput,
) -> Result<Account, String> {
    let saved = state
        .services
        .account_service
        .add_account_with_refresh_token(&input.refresh_token, input.profile, input.tags)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已添加账号 {}", saved.email), "success");
    Ok(saved)
}

#[tauri::command]
pub async fn update_account(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    account: Account,
    silent: Option<bool>,
) -> Result<(), String> {
    state
        .services
        .account_service
        .update_account(&account)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    if !silent.unwrap_or(false) {
        AppState::emit_toast(&app, "已保存账号更改", "success");
    }
    Ok(())
}

#[tauri::command]
pub async fn delete_accounts(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    ids: Vec<String>,
) -> Result<(), String> {
    let count = ids.len();
    state
        .services
        .account_service
        .delete_accounts(&ids)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已删除 {count} 个账号"), "info");
    Ok(())
}

#[tauri::command]
pub async fn reorder_accounts(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    ids: Vec<String>,
) -> Result<(), String> {
    state
        .services
        .account_service
        .reorder_accounts(&ids)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    Ok(())
}

#[tauri::command]
pub async fn unblock_account(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    id: String,
) -> Result<Account, String> {
    let acc = state
        .services
        .account_service
        .unblock_account(&id)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, "已解除账号锁定状态", "success");
    Ok(acc)
}

#[tauri::command]
pub async fn set_account_disabled(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    id: String,
    disabled: bool,
    reason: Option<String>,
) -> Result<Account, String> {
    let acc = state
        .services
        .account_service
        .set_account_disabled(&id, disabled, reason)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(
        &app,
        if disabled { "已禁用账号" } else { "已启用账号" },
        "info",
    );
    Ok(acc)
}

#[tauri::command]
pub async fn refresh_quota(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    account_id: String,
) -> Result<Account, String> {
    state.inner().refresh_quota(&app, &account_id).await
}

#[tauri::command]
pub async fn refresh_all_quotas(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    silent: Option<bool>,
) -> Result<(), String> {
    state
        .inner()
        .refresh_all_quotas(&app, silent.unwrap_or(false))
        .await;
    Ok(())
}

#[tauri::command]
pub async fn probe_ban(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    account_id: String,
) -> Result<Account, String> {
    state.inner().probe_ban(&app, &account_id).await
}

#[tauri::command]
pub async fn probe_all_bans(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    state.inner().probe_all_bans(&app).await;
    Ok(())
}

#[tauri::command]
pub async fn switch_account(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    id: String,
    target: TargetHost,
    force_restart: Option<bool>,
) -> Result<Account, String> {
    state
        .inner()
        .switch_account(&app, &id, target, force_restart)
        .await
}

#[tauri::command]
pub async fn smart_switch(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    target: Option<TargetHost>,
) -> Result<Account, String> {
    state
        .inner()
        .smart_switch(&app, target.unwrap_or(TargetHost::All))
        .await
}

#[tauri::command]
pub async fn load_device_history(
    state: State<'_, Arc<AppState>>,
    account_id: String,
) -> Result<Vec<DeviceProfileSnapshot>, String> {
    Ok(state
        .services
        .account_service
        .load_device_history(&account_id)
        .await)
}

#[tauri::command]
pub async fn generate_and_bind_device_profile(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    account_id: String,
    label: Option<String>,
) -> Result<Vec<DeviceProfileSnapshot>, String> {
    let profile = DeviceFingerprintGenerator::generate_profile();
    let lbl = label.unwrap_or_else(|| "Generated".to_string());
    let history = state
        .services
        .account_service
        .bind_new_device_profile(&account_id, profile, &lbl)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已生成并绑定新设备指纹（{lbl}）"), "success");
    Ok(history)
}

#[tauri::command]
pub async fn bind_device_profile(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    account_id: String,
    profile: DeviceProfile,
    label: Option<String>,
) -> Result<Vec<DeviceProfileSnapshot>, String> {
    let lbl = label.unwrap_or_else(|| "Restored".to_string());
    let history = state
        .services
        .account_service
        .bind_new_device_profile(&account_id, profile, &lbl)
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已回滚设备指纹（{lbl}）"), "success");
    Ok(history)
}

#[tauri::command]
pub async fn restore_original_host_device(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    host: TargetHost,
) -> Result<(), String> {
    state
        .services
        .switch_service
        .restore_original_host_device(host)
        .await
        .map_err(|e| e.to_string())?;
    AppState::emit_toast(
        &app,
        format!("已为 {} 恢复原始主机指纹", host.full_title()),
        "success",
    );
    Ok(())
}

#[tauri::command]
pub async fn fetch_telemetry(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    range: TelemetryRange,
) -> Result<TelemetrySnapshot, String> {
    let snap = state.services.telemetry_service.load_snapshot(range).await;
    if range == TelemetryRange::Today {
        state.inner.write().await.today_telemetry = snap.clone();
        state.emit_state(&app).await;
    }
    Ok(snap)
}

#[tauri::command]
pub async fn run_diagnostics(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<Vec<DiagnosticCheckItem>, String> {
    Ok(state.inner().run_diagnostics(&app).await)
}

#[tauri::command]
pub async fn confirm_low_quota_switch(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    state.inner().confirm_low_quota_switch(&app, false).await
}

#[tauri::command]
pub async fn dismiss_low_quota_alert(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    state.inner().dismiss_low_quota_alert(&app, true).await;
    Ok(())
}

#[tauri::command]
pub async fn trigger_low_quota_preview(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    state.inner().trigger_low_quota_preview(&app).await;
    Ok(())
}

#[tauri::command]
pub async fn export_backup_to_file(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    path: String,
) -> Result<usize, String> {
    let data = state
        .services
        .account_service
        .export_backup()
        .await
        .map_err(|e| e.to_string())?;
    fs::write(&path, &data).map_err(|e| e.to_string())?;
    AppState::emit_toast(&app, format!("已导出备份 ({} bytes)", data.len()), "success");
    Ok(data.len())
}

#[tauri::command]
pub async fn import_backup_from_file(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    path: String,
    overwrite_existing: Option<bool>,
) -> Result<usize, String> {
    let data = fs::read(&path).map_err(|e| e.to_string())?;
    let count = state
        .services
        .account_service
        .import_backup(&data, overwrite_existing.unwrap_or(true))
        .await
        .map_err(|e| e.to_string())?;
    state.reload_local_state(&app).await;
    AppState::emit_toast(&app, format!("已导入 {count} 个账号"), "success");
    Ok(count)
}

#[tauri::command]
pub async fn save_png_base64_to_file(
    app: AppHandle,
    path: String,
    png_base64: String,
) -> Result<usize, String> {
    use base64::Engine;
    let cleaned = png_base64
        .strip_prefix("data:image/png;base64,")
        .unwrap_or(&png_base64);
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(cleaned)
        .map_err(|e| format!("PNG 解码失败: {e}"))?;
    fs::write(&path, &bytes).map_err(|e| e.to_string())?;
    AppState::emit_toast(&app, "已导出 2x Retina 遥测海报", "success");
    Ok(bytes.len())
}

#[tauri::command]
pub async fn reveal_data_directory(state: State<'_, Arc<AppState>>) -> Result<(), String> {
    let dir = PathBuf::from(state.services.store.base_dir());
    state.services.system.open_folder(&dir).await;
    Ok(())
}

#[tauri::command]
pub async fn open_external_url(
    state: State<'_, Arc<AppState>>,
    url: String,
) -> Result<(), String> {
    state.services.system.open_url(&url).await;
    Ok(())
}

#[tauri::command]
pub async fn open_main_window(app: AppHandle) -> Result<(), String> {
    show_main_window(&app);
    if let Some(panel) = app.get_webview_window(crate::tray::TRAY_PANEL_LABEL) {
        let _ = panel.hide();
    }
    Ok(())
}

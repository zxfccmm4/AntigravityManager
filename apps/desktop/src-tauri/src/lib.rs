pub mod commands;
pub mod hud;
pub mod state;
pub mod tray;

use agm_core::AntigravityServices;
use agm_domain::TargetHost;
use tauri::{Manager, WindowEvent};
use tauri_plugin_global_shortcut::{Code, GlobalShortcutExt, Modifiers, Shortcut, ShortcutState};

use crate::state::AppState;

pub fn run() {
    let _ = tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .try_init();

    let services = AntigravityServices::make_live();
    let app_state = AppState::new(services);
    let state_for_setup = app_state.clone();
    let state_for_shortcut = app_state.clone();

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(move |app, shortcut, event| {
                    if event.state() != ShortcutState::Pressed {
                        return;
                    }
                    let st = state_for_shortcut.clone();
                    let app_handle = app.clone();
                    if shortcut.matches(Modifiers::SUPER | Modifiers::SHIFT, Code::KeyP)
                        || shortcut.matches(Modifiers::CONTROL | Modifiers::SHIFT, Code::KeyP)
                    {
                        tauri::async_runtime::spawn(async move {
                            let mut cfg = st.inner.read().await.config.clone();
                            cfg.mask_account_info = !cfg.mask_account_info;
                            let enabled = cfg.mask_account_info;
                            if st.update_config(&app_handle, cfg).await.is_ok() {
                                AppState::emit_toast(
                                    &app_handle,
                                    if enabled {
                                        "已开启账号隐私打码"
                                    } else {
                                        "已关闭账号隐私打码"
                                    },
                                    "info",
                                );
                            }
                        });
                    } else if shortcut.matches(Modifiers::SUPER | Modifiers::SHIFT, Code::KeyS)
                        || shortcut.matches(Modifiers::CONTROL | Modifiers::SHIFT, Code::KeyS)
                    {
                        tauri::async_runtime::spawn(async move {
                            let _ = st.smart_switch(&app_handle, TargetHost::All).await;
                        });
                    }
                })
                .build(),
        )
        .manage(app_state)
        .setup(move |app| {
            let handle = app.handle().clone();

            // Register global shortcuts cleanly (ignore errors if taken by another app)
            #[cfg(target_os = "macos")]
            let mods = Modifiers::SUPER | Modifiers::SHIFT;
            #[cfg(not(target_os = "macos"))]
            let mods = Modifiers::CONTROL | Modifiers::SHIFT;

            let _ = handle
                .global_shortcut()
                .register(Shortcut::new(Some(mods), Code::KeyP));
            let _ = handle
                .global_shortcut()
                .register(Shortcut::new(Some(mods), Code::KeyS));

            if let Err(err) = tray::setup_tray(&handle, state_for_setup.clone()) {
                tracing::warn!("tray setup skipped: {err}");
            }

            if let Some(main_win) = handle.get_webview_window("main") {
                let st_close = state_for_setup.clone();
                let win_clone = main_win.clone();
                let app_for_close = handle.clone();
                main_win.on_window_event(move |event| {
                    if let WindowEvent::CloseRequested { api, .. } = event {
                        let tray_enabled = tauri::async_runtime::block_on(async {
                            st_close.inner.read().await.config.menu_bar_enabled
                        });
                        if tray_enabled {
                            api.prevent_close();
                            let _ = win_clone.hide();
                            // Hide from macOS Dock while living in the menu bar.
                            #[cfg(target_os = "macos")]
                            let _ = app_for_close
                                .set_activation_policy(tauri::ActivationPolicy::Accessory);
                        }
                    }
                });
            }

            let st_boot = state_for_setup.clone();
            let handle_boot = handle.clone();
            tauri::async_runtime::spawn(async move {
                st_boot.bootstrap(handle_boot).await;
            });

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::get_app_snapshot,
            commands::reload_local_state,
            commands::update_config,
            commands::toggle_privacy_mask,
            commands::build_manual_oauth_url,
            commands::start_auto_oauth,
            commands::cancel_auto_oauth,
            commands::complete_oauth_code,
            commands::add_account_refresh_token,
            commands::update_account,
            commands::delete_accounts,
            commands::reorder_accounts,
            commands::unblock_account,
            commands::set_account_disabled,
            commands::refresh_quota,
            commands::refresh_all_quotas,
            commands::probe_ban,
            commands::probe_all_bans,
            commands::switch_account,
            commands::smart_switch,
            commands::load_device_history,
            commands::generate_and_bind_device_profile,
            commands::bind_device_profile,
            commands::restore_original_host_device,
            commands::fetch_telemetry,
            commands::run_diagnostics,
            commands::confirm_low_quota_switch,
            commands::dismiss_low_quota_alert,
            commands::trigger_low_quota_preview,
            commands::export_backup_to_file,
            commands::import_backup_from_file,
            commands::save_png_base64_to_file,
            commands::reveal_data_directory,
            commands::open_external_url,
            commands::open_main_window,
        ])
        .build(tauri::generate_context!())
        .expect("error while building Antigravity Manager")
        .run(|app_handle, event| {
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Reopen {
                has_visible_windows: false,
                ..
            } = event
            {
                tray::show_main_window(app_handle);
            }
            #[cfg(not(target_os = "macos"))]
            let _ = (app_handle, event);
        });
}

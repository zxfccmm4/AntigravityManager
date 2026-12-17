use tauri::{AppHandle, Manager, PhysicalPosition, WebviewUrl, WebviewWindowBuilder};

use crate::state::AppSnapshot;

pub const ALERT_HUD_LABEL: &str = "alert-hud";

pub fn sync_hud_window(app: &AppHandle, snap: &AppSnapshot) {
    let should_show = snap.active_low_quota_alert.is_some() && snap.config.notch_alert_enabled;

    if !should_show {
        if let Some(win) = app.get_webview_window(ALERT_HUD_LABEL) {
            let _ = win.hide();
        }
        return;
    }

    if let Some(win) = app.get_webview_window(ALERT_HUD_LABEL) {
        position_top_center(&win);
        let _ = win.show();
        return;
    }

    let builder = WebviewWindowBuilder::new(
        app,
        ALERT_HUD_LABEL,
        WebviewUrl::App("index.html?view=hud".into()),
    )
    .title("Low Quota Alert")
    .inner_size(430.0, 146.0)
    .resizable(false)
    .decorations(false)
    .transparent(true)
    .always_on_top(true)
    .skip_taskbar(true)
    .focused(false)
    .visible(false);

    if let Ok(win) = builder.build() {
        position_top_center(&win);
        let _ = win.show();
    }
}

fn position_top_center(win: &tauri::WebviewWindow) {
    let Ok(Some(monitor)) = win.primary_monitor() else {
        return;
    };
    let scale = monitor.scale_factor();
    let hud_w = (430.0 * scale) as i32;
    let mon_pos = monitor.position();
    let mon_size = monitor.size();

    let x = mon_pos.x + (mon_size.width as i32 - hud_w) / 2;
    #[cfg(target_os = "macos")]
    let top_offset = (10.0 * scale) as i32;
    #[cfg(not(target_os = "macos"))]
    let top_offset = (16.0 * scale) as i32;

    let y = mon_pos.y + top_offset;
    let _ = win.set_position(PhysicalPosition::new(x, y));
}

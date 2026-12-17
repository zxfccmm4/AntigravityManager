use std::sync::Arc;

use agm_domain::{AccountPrivacyMask, MenuBarIconStyle, TargetHost};
use tauri::image::Image;
use tauri::menu::{CheckMenuItemBuilder, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{
    AppHandle, Manager, PhysicalPosition, WebviewUrl, WebviewWindowBuilder, WindowEvent,
};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, Rect, Stroke, Transform};

use crate::state::{AppSnapshot, AppState};

pub const TRAY_ID: &str = "agm-main-tray";
pub const TRAY_PANEL_LABEL: &str = "tray-panel";

pub fn setup_tray(app: &AppHandle, state: Arc<AppState>) -> tauri::Result<()> {
    let snap = tauri::async_runtime::block_on(state.snapshot());
    let menu = build_tray_menu(app, &snap)?;
    let (rgba, width, height) = render_tray_icon(&snap);
    let icon = Image::new_owned(rgba, width, height);

    let state_menu = state.clone();
    let state_click = state.clone();

    TrayIconBuilder::with_id(TRAY_ID)
        .icon(icon)
        .tooltip(format_tray_tooltip(&snap))
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(move |app_handle, event| {
            let id = event.id().as_ref().to_string();
            let st = state_menu.clone();
            let app = app_handle.clone();
            tauri::async_runtime::spawn(async move {
                handle_tray_menu_event(&app, &st, &id).await;
            });
        })
        .on_tray_icon_event(move |tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                rect,
                ..
            } = event
            {
                let app = tray.app_handle().clone();
                let _ = &state_click;
                toggle_tray_panel(&app, rect.position, rect.size);
            }
        })
        .build(app)?;

    Ok(())
}

pub fn refresh_tray(app: &AppHandle, snap: &AppSnapshot) {
    let Some(tray) = app.tray_by_id(TRAY_ID) else {
        return;
    };
    let _ = tray.set_visible(snap.config.menu_bar_enabled);
    if !snap.config.menu_bar_enabled {
        if let Some(panel) = app.get_webview_window(TRAY_PANEL_LABEL) {
            let _ = panel.hide();
        }
        return;
    }

    let (rgba, width, height) = render_tray_icon(snap);
    let _ = tray.set_icon(Some(Image::new_owned(rgba, width, height)));
    let _ = tray.set_tooltip(Some(format_tray_tooltip(snap)));

    #[cfg(target_os = "macos")]
    {
        let title = format_macos_tray_title(snap);
        let _ = tray.set_title(title.as_deref());
    }

    if let Ok(menu) = build_tray_menu(app, snap) {
        let _ = tray.set_menu(Some(menu));
    }
}

fn format_macos_tray_title(snap: &AppSnapshot) -> Option<String> {
    if snap.config.menu_bar_icon_style == MenuBarIconStyle::MinimalIcon
        || snap.config.menu_bar_icon_style == MenuBarIconStyle::RingOnly
    {
        return None;
    }
    let acc = snap.primary_active_account()?;
    let quota = acc.quota.as_ref()?;
    let g = quota.gemini_percentage_for(snap.config.quota_display_window);
    let c = quota.claude_percentage_for(snap.config.quota_display_window);
    match (g, c) {
        (Some(gv), Some(cv)) => {
            if gv < 20.0 || cv < 20.0 {
                if gv <= cv {
                    Some(format!("G {}", fmt_short_pct(gv)))
                } else {
                    Some(format!("C {}", fmt_short_pct(cv)))
                }
            } else {
                Some(fmt_short_pct(gv.min(cv)))
            }
        }
        (Some(gv), None) => Some(fmt_short_pct(gv)),
        (None, Some(cv)) => Some(fmt_short_pct(cv)),
        (None, None) => None,
    }
}

fn fmt_short_pct(p: f64) -> String {
    if p <= 0.05 {
        "0%".to_string()
    } else if p < 10.0 && (p - p.round()).abs() >= 0.05 {
        format!("{p:.1}%")
    } else {
        format!("{}%", p.round() as i64)
    }
}

fn format_tray_tooltip(snap: &AppSnapshot) -> String {
    let Some(acc) = snap.primary_active_account() else {
        return "Antigravity Manager".to_string();
    };
    let email = AccountPrivacyMask::compact_menu_bar_email(&acc.email, snap.config.mask_account_info);
    let g = acc
        .quota
        .as_ref()
        .and_then(|q| q.gemini_percentage_for(snap.config.quota_display_window))
        .map(fmt_short_pct)
        .unwrap_or_else(|| "-".to_string());
    let c = acc
        .quota
        .as_ref()
        .and_then(|q| q.claude_percentage_for(snap.config.quota_display_window))
        .map(fmt_short_pct)
        .unwrap_or_else(|| "-".to_string());
    format!("Antigravity Manager · {email} · G {g} / C {c}")
}

fn build_tray_menu(app: &AppHandle, snap: &AppSnapshot) -> tauri::Result<tauri::menu::Menu<tauri::Wry>> {
    let summary_text = match snap.primary_active_account() {
        Some(acc) => {
            let email = AccountPrivacyMask::compact_menu_bar_email(
                &acc.email,
                snap.config.mask_account_info,
            );
            let g = acc
                .quota
                .as_ref()
                .and_then(|q| q.gemini_percentage_for(snap.config.quota_display_window))
                .map(fmt_short_pct)
                .unwrap_or_else(|| "-".to_string());
            let c = acc
                .quota
                .as_ref()
                .and_then(|q| q.claude_percentage_for(snap.config.quota_display_window))
                .map(fmt_short_pct)
                .unwrap_or_else(|| "-".to_string());
            format!("{email}  (G {g} · C {c})")
        }
        None => "暂无已绑定账号".to_string(),
    };

    let summary_item = MenuItemBuilder::with_id("tray:summary", summary_text)
        .enabled(false)
        .build(app)?;
    let show_main = MenuItemBuilder::with_id("tray:open-main", "打开主窗口").build(app)?;
    let smart_switch =
        MenuItemBuilder::with_id("tray:smart-switch", "一键智能热切全部宿主").build(app)?;
    let refresh_all = MenuItemBuilder::with_id("tray:refresh-all", "刷新全部配额").build(app)?;
    let mask_toggle = CheckMenuItemBuilder::with_id("tray:toggle-mask", "全局隐私打码")
        .checked(snap.config.mask_account_info)
        .build(app)?;

    let mut host_sub = SubmenuBuilder::with_id(app, "tray:hosts", "按宿主智能热切");
    for host in TargetHost::INDIVIDUAL {
        let item = MenuItemBuilder::with_id(
            format!("tray:smart-host:{}", host.as_str()),
            format!("热切 {}", host.full_title()),
        )
        .build(app)?;
        host_sub = host_sub.item(&item);
    }
    let host_submenu = host_sub.build()?;

    let quit = MenuItemBuilder::with_id("tray:quit", "退出 Antigravity Manager").build(app)?;

    MenuBuilder::new(app)
        .item(&summary_item)
        .separator()
        .item(&show_main)
        .item(&smart_switch)
        .item(&host_submenu)
        .item(&refresh_all)
        .separator()
        .item(&mask_toggle)
        .separator()
        .item(&quit)
        .build()
}

async fn handle_tray_menu_event(app: &AppHandle, state: &Arc<AppState>, id: &str) {
    match id {
        "tray:open-main" => show_main_window(app),
        "tray:smart-switch" => {
            let _ = state.smart_switch(app, TargetHost::All).await;
        }
        "tray:refresh-all" => {
            state.refresh_all_quotas(app, false).await;
        }
        "tray:toggle-mask" => {
            let mut cfg = state.inner.read().await.config.clone();
            cfg.mask_account_info = !cfg.mask_account_info;
            let _ = state.update_config(app, cfg).await;
        }
        "tray:quit" => {
            app.exit(0);
        }
        other if other.starts_with("tray:smart-host:") => {
            let host_key = other.trim_start_matches("tray:smart-host:");
            let host = match host_key {
                "app" => TargetHost::App,
                "ide" => TargetHost::Ide,
                "plugin" => TargetHost::Plugin,
                "agy" => TargetHost::Agy,
                _ => TargetHost::All,
            };
            let _ = state.smart_switch(app, host).await;
        }
        _ => {}
    }
}

pub fn show_main_window(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
}

pub fn toggle_tray_panel(
    app: &AppHandle,
    click_pos: tauri::Position,
    click_size: tauri::Size,
) {
    if let Some(existing) = app.get_webview_window(TRAY_PANEL_LABEL) {
        if existing.is_visible().unwrap_or(false) {
            let _ = existing.hide();
            return;
        }
        position_tray_panel(&existing, click_pos, click_size);
        let _ = existing.show();
        let _ = existing.set_focus();
        return;
    }

    let builder = WebviewWindowBuilder::new(
        app,
        TRAY_PANEL_LABEL,
        WebviewUrl::App("index.html?view=tray".into()),
    )
    .title("Antigravity Control Center")
    .inner_size(400.0, 560.0)
    .resizable(false)
    .decorations(false)
    .transparent(true)
    .always_on_top(true)
    .skip_taskbar(true)
    .visible(false);

    if let Ok(win) = builder.build() {
        let win_clone = win.clone();
        win.on_window_event(move |event| {
            if let WindowEvent::Focused(false) = event {
                let _ = win_clone.hide();
            }
        });
        position_tray_panel(&win, click_pos, click_size);
        let _ = win.show();
        let _ = win.set_focus();
    }
}

fn position_tray_panel(
    win: &tauri::WebviewWindow,
    click_pos: tauri::Position,
    click_size: tauri::Size,
) {
    let scale = win.scale_factor().unwrap_or(1.0);
    let panel_w = (400.0 * scale) as i32;
    let panel_h = (560.0 * scale) as i32;

    let (cx, cy) = match click_pos {
        tauri::Position::Physical(p) => (p.x, p.y),
        tauri::Position::Logical(p) => ((p.x * scale) as i32, (p.y * scale) as i32),
    };
    let (cw, ch) = match click_size {
        tauri::Size::Physical(s) => (s.width as i32, s.height as i32),
        tauri::Size::Logical(s) => ((s.width * scale) as i32, (s.height * scale) as i32),
    };

    let mut x = cx + cw / 2 - panel_w / 2;
    let mut y = cy + ch + (8.0 * scale) as i32;

    if let Ok(Some(monitor)) = win.current_monitor() {
        let mon_pos = monitor.position();
        let mon_size = monitor.size();
        let max_x = mon_pos.x + mon_size.width as i32 - panel_w - (12.0 * scale) as i32;
        let min_x = mon_pos.x + (12.0 * scale) as i32;
        x = x.clamp(min_x, max_x.max(min_x));

        // On Windows taskbar at bottom, open panel above click position
        if y + panel_h > mon_pos.y + mon_size.height as i32 {
            y = (cy - panel_h - (8.0 * scale) as i32).max(mon_pos.y + (12.0 * scale) as i32);
        }
    }

    let _ = win.set_position(PhysicalPosition::new(x, y));
}

/// Renders a crisp 2x RGBA tray icon (44x44) with dual Gemini / Claude quota bars or rings.
pub fn render_tray_icon(snap: &AppSnapshot) -> (Vec<u8>, u32, u32) {
    let width = 44u32;
    let height = 44u32;
    let mut pixmap = Pixmap::new(width, height).expect("pixmap");

    let (g_frac, c_frac) = snap
        .primary_active_account()
        .and_then(|a| a.quota.as_ref())
        .map(|q| {
            let g = q
                .gemini_percentage_for(snap.config.quota_display_window)
                .unwrap_or(0.0)
                / 100.0;
            let c = q
                .claude_percentage_for(snap.config.quota_display_window)
                .unwrap_or(0.0)
                / 100.0;
            (g.clamp(0.0, 1.0) as f32, c.clamp(0.0, 1.0) as f32)
        })
        .unwrap_or((0.0, 0.0));

    let style = snap.config.menu_bar_icon_style;
    let color_gemini = if g_frac <= 0.10 {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(10, 132, 255, 255)
    };
    let color_claude = if c_frac <= 0.10 {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(245, 158, 11, 255)
    };

    match style {
        MenuBarIconStyle::MinimalIcon => {
            draw_brand_orb(&mut pixmap, 22.0, 22.0, 16.0);
        }
        MenuBarIconStyle::DualRings => {
            draw_ring(&mut pixmap, 13.0, 22.0, 8.5, g_frac, color_gemini);
            draw_ring(&mut pixmap, 31.0, 22.0, 8.5, c_frac, color_claude);
        }
        MenuBarIconStyle::VerticalColumns => {
            draw_vertical_bar(&mut pixmap, 8.0, 7.0, 11.0, 30.0, g_frac, color_gemini);
            draw_vertical_bar(&mut pixmap, 25.0, 7.0, 11.0, 30.0, c_frac, color_claude);
        }
        MenuBarIconStyle::ColorSpectrum | MenuBarIconStyle::ColorPills => {
            draw_rounded_pill_bar(&mut pixmap, 4.0, 9.0, 36.0, 10.0, g_frac, color_gemini);
            draw_rounded_pill_bar(&mut pixmap, 4.0, 25.0, 36.0, 10.0, c_frac, color_claude);
        }
        _ => {
            // Crisp high-contrast dual bars inside subtle rounded frame
            draw_rounded_pill_bar(
                &mut pixmap,
                4.0,
                10.0,
                36.0,
                9.0,
                g_frac,
                if g_frac <= 0.10 {
                    color_gemini
                } else {
                    Color::from_rgba8(56, 189, 248, 255)
                },
            );
            draw_rounded_pill_bar(
                &mut pixmap,
                4.0,
                25.0,
                36.0,
                9.0,
                c_frac,
                if c_frac <= 0.10 {
                    color_claude
                } else {
                    Color::from_rgba8(251, 146, 60, 255)
                },
            );
        }
    }

    (pixmap.take(), width, height)
}

fn draw_brand_orb(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32) {
    let mut paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    paint.set_color(Color::from_rgba8(10, 132, 255, 255));
    if let Some(path) = PathBuilder::from_circle(cx, cy, r) {
        pixmap.fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
    }
    paint.set_color(Color::from_rgba8(255, 255, 255, 235));
    let mut pb = PathBuilder::new();
    pb.move_to(cx, cy - r * 0.55);
    pb.line_to(cx + r * 0.48, cy + r * 0.45);
    pb.line_to(cx, cy + r * 0.18);
    pb.line_to(cx - r * 0.48, cy + r * 0.45);
    pb.close();
    if let Some(path) = pb.finish() {
        pixmap.fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
    }
}

fn draw_rounded_pill_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    frac: f32,
    fill_color: Color,
) {
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(148, 163, 184, 115));
    if let Some(rect) = Rect::from_xywh(x, y, w, h) {
        let path = PathBuilder::from_rect(rect);
        pixmap.fill_path(
            &path,
            &track_paint,
            FillRule::Winding,
            Transform::identity(),
            None,
        );
    }

    let fill_w = (w * frac).max(if frac > 0.0 { 3.0 } else { 0.0 });
    if fill_w > 0.0
        && let Some(rect) = Rect::from_xywh(x, y, fill_w, h)
    {
        let mut fill_paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        fill_paint.set_color(fill_color);
        let path = PathBuilder::from_rect(rect);
        pixmap.fill_path(
            &path,
            &fill_paint,
            FillRule::Winding,
            Transform::identity(),
            None,
        );
    }
}

fn draw_vertical_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    frac: f32,
    fill_color: Color,
) {
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(148, 163, 184, 115));
    if let Some(rect) = Rect::from_xywh(x, y, w, h) {
        let path = PathBuilder::from_rect(rect);
        pixmap.fill_path(
            &path,
            &track_paint,
            FillRule::Winding,
            Transform::identity(),
            None,
        );
    }
    let fill_h = (h * frac).max(if frac > 0.0 { 3.0 } else { 0.0 });
    if fill_h > 0.0
        && let Some(rect) = Rect::from_xywh(x, y + (h - fill_h), w, fill_h)
    {
        let mut fill_paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        fill_paint.set_color(fill_color);
        let path = PathBuilder::from_rect(rect);
        pixmap.fill_path(
            &path,
            &fill_paint,
            FillRule::Winding,
            Transform::identity(),
            None,
        );
    }
}

fn draw_ring(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32, frac: f32, color: Color) {
    let stroke = Stroke {
        width: 3.4,
        ..Stroke::default()
    };
    let mut track = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track.set_color(Color::from_rgba8(148, 163, 184, 120));
    if let Some(circle) = PathBuilder::from_circle(cx, cy, r) {
        pixmap.stroke_path(&circle, &track, &stroke, Transform::identity(), None);
    }

    let steps = ((frac * 36.0).round() as i32).clamp(0, 36);
    if steps <= 0 {
        return;
    }
    let mut pb = PathBuilder::new();
    for i in 0..=steps {
        let angle = -std::f32::consts::FRAC_PI_2 + (i as f32 / 36.0) * std::f32::consts::TAU;
        let px = cx + r * angle.cos();
        let py = cy + r * angle.sin();
        if i == 0 {
            pb.move_to(px, py);
        } else {
            pb.line_to(px, py);
        }
    }
    if let Some(arc) = pb.finish() {
        let mut paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        paint.set_color(color);
        pixmap.stroke_path(&arc, &paint, &stroke, Transform::identity(), None);
    }
}

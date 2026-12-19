use std::sync::Arc;

use agm_domain::{AccountPrivacyMask, MenuBarIconStyle, ModelPoolPreference, TargetHost};
use tauri::image::Image;
use tauri::menu::{CheckMenuItemBuilder, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{
    AppHandle, Manager, PhysicalPosition, WebviewUrl, WebviewWindowBuilder, WindowEvent,
};
use tiny_skia::{
    Color, FillRule, GradientStop, LineCap, LinearGradient, Paint, Path, PathBuilder, Pixmap,
    Point, SpreadMode, Stroke, Transform,
};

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
    let style = snap.config.menu_bar_icon_style;
    if style == MenuBarIconStyle::MinimalIcon || style == MenuBarIconStyle::RingOnly {
        return None;
    }
    let acc = snap.primary_active_account()?;
    let quota = acc.quota.as_ref()?;
    let g = quota.gemini_percentage_for(snap.config.quota_display_window);
    let c = quota.claude_percentage_for(snap.config.quota_display_window);
    if style == MenuBarIconStyle::DualPercent {
        return match (g, c) {
            (Some(gv), Some(cv)) => {
                Some(format!("G{} C{}", gv.round() as i64, cv.round() as i64))
            }
            (Some(gv), None) => Some(format!("G{}", gv.round() as i64)),
            (None, Some(cv)) => Some(format!("C{}", cv.round() as i64)),
            (None, None) => None,
        };
    }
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
    #[cfg(target_os = "macos")]
    {
        let _ = app.set_activation_policy(tauri::ActivationPolicy::Regular);
        let _ = app.show();
    }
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
    let g_low = g_frac <= 0.10;
    let c_low = c_frac <= 0.10;
    let color_gemini = if g_low {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(10, 132, 255, 255)
    };
    let color_claude = if c_low {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(245, 158, 11, 255)
    };
    let color_gemini_bar = if g_low {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(0, 122, 255, 255)
    };
    let color_claude_bar = if c_low {
        Color::from_rgba8(255, 59, 48, 255)
    } else {
        Color::from_rgba8(249, 115, 22, 255)
    };

    match style {
        MenuBarIconStyle::MinimalIcon => {
            draw_brand_squircle(&mut pixmap);
        }
        MenuBarIconStyle::RingOnly => {
            let bottleneck = g_frac.min(c_frac);
            let ring_color = if bottleneck <= 0.10 {
                Color::from_rgba8(255, 59, 48, 255)
            } else if bottleneck <= 0.25 {
                Color::from_rgba8(255, 149, 0, 255)
            } else if g_frac <= c_frac {
                color_gemini
            } else {
                color_claude
            };
            draw_ring_with_stroke(&mut pixmap, 22.0, 22.0, 14.5, 4.6, bottleneck, ring_color);
            // Tiny center dot tinted by bottleneck pool
            let mut dot_paint = Paint {
                anti_alias: true,
                ..Paint::default()
            };
            dot_paint.set_color(ring_color);
            if let Some(dot) = PathBuilder::from_circle(22.0, 22.0, 3.6) {
                pixmap.fill_path(&dot, &dot_paint, FillRule::Winding, Transform::identity(), None);
            }
        }
        MenuBarIconStyle::DualRings => {
            draw_ring(&mut pixmap, 12.5, 22.0, 8.2, g_frac, color_gemini);
            draw_ring(&mut pixmap, 31.5, 22.0, 8.2, c_frac, color_claude);
        }
        MenuBarIconStyle::VerticalColumns => {
            draw_vertical_bar(&mut pixmap, 9.5, 6.0, 10.0, 32.0, 4.0, g_frac, color_gemini);
            draw_vertical_bar(&mut pixmap, 24.5, 6.0, 10.0, 32.0, 4.0, c_frac, color_claude);
        }
        MenuBarIconStyle::BatteryCapsule => {
            let mut frame_paint = Paint {
                anti_alias: true,
                ..Paint::default()
            };
            frame_paint.set_color(Color::from_rgba8(142, 142, 147, 155));
            let frame_stroke = Stroke {
                width: 2.2,
                ..Stroke::default()
            };
            if let Some(body) = rounded_rect_path(3.5, 10.0, 33.0, 24.0, 5.5) {
                pixmap.stroke_path(&body, &frame_paint, &frame_stroke, Transform::identity(), None);
            }
            if let Some(nub) = rounded_rect_path(38.0, 17.0, 3.0, 10.0, 1.4) {
                pixmap.fill_path(&nub, &frame_paint, FillRule::Winding, Transform::identity(), None);
            }
            draw_rounded_bar(&mut pixmap, 7.2, 13.8, 25.6, 7.0, 2.2, g_frac, color_gemini_bar, 3.2);
            draw_rounded_bar(&mut pixmap, 7.2, 23.2, 25.6, 7.0, 2.2, c_frac, color_claude_bar, 3.2);
        }
        MenuBarIconStyle::SegmentedBlocks => {
            draw_segmented_bar(&mut pixmap, 3.5, 10.5, 37.0, 8.5, 5, 2.6, g_frac, color_gemini_bar);
            draw_segmented_bar(&mut pixmap, 3.5, 25.0, 37.0, 8.5, 5, 2.6, c_frac, color_claude_bar);
        }
        MenuBarIconStyle::DualWindowMatrix => {
            let (g5, g7, c5, c7) = snap
                .primary_active_account()
                .and_then(|a| a.quota.as_ref())
                .map(|q| {
                    let gs = q.dual_pool_snapshot(ModelPoolPreference::Gemini);
                    let cs = q.dual_pool_snapshot(ModelPoolPreference::Claude);
                    (
                        (gs.five_hour_percent.unwrap_or(0.0) / 100.0).clamp(0.0, 1.0) as f32,
                        (gs.weekly_percent.unwrap_or(0.0) / 100.0).clamp(0.0, 1.0) as f32,
                        (cs.five_hour_percent.unwrap_or(0.0) / 100.0).clamp(0.0, 1.0) as f32,
                        (cs.weekly_percent.unwrap_or(0.0) / 100.0).clamp(0.0, 1.0) as f32,
                    )
                })
                .unwrap_or((g_frac, g_frac, c_frac, c_frac));
            let cell_color = |frac: f32, base: Color| {
                if frac <= 0.10 {
                    Color::from_rgba8(255, 59, 48, 255)
                } else {
                    base
                }
            };
            draw_rounded_bar(&mut pixmap, 3.5, 10.5, 17.0, 9.0, 2.8, g5, cell_color(g5, color_gemini_bar), 3.0);
            draw_rounded_bar(&mut pixmap, 23.5, 10.5, 17.0, 9.0, 2.8, g7, cell_color(g7, Color::from_rgba8(56, 189, 248, 255)), 3.0);
            draw_rounded_bar(&mut pixmap, 3.5, 24.5, 17.0, 9.0, 2.8, c5, cell_color(c5, color_claude_bar), 3.0);
            draw_rounded_bar(&mut pixmap, 23.5, 24.5, 17.0, 9.0, 2.8, c7, cell_color(c7, Color::from_rgba8(251, 191, 36, 255)), 3.0);
        }
        MenuBarIconStyle::MultiAccountStrip => {
            let mut fracs: Vec<f32> = snap
                .accounts
                .iter()
                .filter(|a| !a.is_restricted())
                .filter_map(|a| {
                    let q = a.quota.as_ref()?;
                    let g = q.gemini_percentage_for(snap.config.quota_display_window).unwrap_or(100.0);
                    let c = q.claude_percentage_for(snap.config.quota_display_window).unwrap_or(100.0);
                    Some((g.min(c) / 100.0).clamp(0.0, 1.0) as f32)
                })
                .take(4)
                .collect();
            if fracs.is_empty() {
                fracs.push(g_frac.min(c_frac));
            }
            let count = fracs.len();
            let bar_h = 5.4;
            let gap = 3.6;
            let total_h = count as f32 * bar_h + (count.saturating_sub(1)) as f32 * gap;
            let start_y = (44.0 - total_h) * 0.5;
            for (i, f) in fracs.into_iter().enumerate() {
                let col = if f <= 0.15 {
                    Color::from_rgba8(255, 59, 48, 255)
                } else if f <= 0.35 {
                    Color::from_rgba8(255, 149, 0, 255)
                } else {
                    Color::from_rgba8(52, 199, 89, 255)
                };
                draw_rounded_bar(&mut pixmap, 4.0, start_y + i as f32 * (bar_h + gap), 36.0, bar_h, 2.7, f, col, 4.0);
            }
        }
        MenuBarIconStyle::FleetOverview => {
            let cols = 4usize;
            let dot_r = 3.6;
            let step_x = 10.2;
            let step_y = 12.0;
            let origin_x = 22.0 - (cols as f32 - 1.0) * 0.5 * step_x;
            let origin_y = 16.0;
            for idx in 0..8usize {
                let cx = origin_x + (idx % cols) as f32 * step_x;
                let cy = origin_y + (idx / cols) as f32 * step_y;
                let col = if let Some(acc) = snap.accounts.get(idx) {
                    if acc.is_restricted() {
                        Color::from_rgba8(255, 59, 48, 255)
                    } else if let Some(q) = acc.quota.as_ref() {
                        let g = q.gemini_percentage_for(snap.config.quota_display_window).unwrap_or(0.0);
                        let c = q.claude_percentage_for(snap.config.quota_display_window).unwrap_or(0.0);
                        let m = g.min(c);
                        if m <= 10.0 {
                            Color::from_rgba8(255, 59, 48, 255)
                        } else if m <= 35.0 {
                            Color::from_rgba8(255, 149, 0, 255)
                        } else {
                            Color::from_rgba8(52, 199, 89, 255)
                        }
                    } else {
                        Color::from_rgba8(142, 142, 147, 160)
                    }
                } else {
                    Color::from_rgba8(142, 142, 147, 72)
                };
                let mut paint = Paint {
                    anti_alias: true,
                    ..Paint::default()
                };
                paint.set_color(col);
                if let Some(circle) = PathBuilder::from_circle(cx, cy, dot_r) {
                    pixmap.fill_path(&circle, &paint, FillRule::Winding, Transform::identity(), None);
                }
            }
        }
        MenuBarIconStyle::DualPercent => {
            draw_vertical_bar(&mut pixmap, 11.0, 9.0, 8.0, 26.0, 3.2, g_frac, color_gemini_bar);
            draw_vertical_bar(&mut pixmap, 25.0, 9.0, 8.0, 26.0, 3.2, c_frac, color_claude_bar);
        }
        MenuBarIconStyle::ColorSpectrum => {
            let (g0, g1) = if g_low {
                (
                    Color::from_rgba8(255, 69, 58, 255),
                    Color::from_rgba8(215, 0, 21, 255),
                )
            } else {
                (
                    Color::from_rgba8(56, 189, 248, 255),
                    Color::from_rgba8(37, 99, 235, 255),
                )
            };
            let (c0, c1) = if c_low {
                (
                    Color::from_rgba8(255, 69, 58, 255),
                    Color::from_rgba8(215, 0, 21, 255),
                )
            } else {
                (
                    Color::from_rgba8(251, 191, 36, 255),
                    Color::from_rgba8(249, 115, 22, 255),
                )
            };
            draw_gradient_bar(&mut pixmap, 4.0, 10.0, 36.0, 8.5, 3.4, g_frac, g0, g1);
            draw_gradient_bar(&mut pixmap, 4.0, 25.5, 36.0, 8.5, 3.4, c_frac, c0, c1);
        }
        MenuBarIconStyle::ColorPills => {
            draw_rounded_bar(&mut pixmap, 4.0, 8.5, 36.0, 10.5, 5.25, g_frac, color_gemini, 10.5);
            draw_rounded_bar(&mut pixmap, 4.0, 25.0, 36.0, 10.5, 5.25, c_frac, color_claude, 10.5);
        }
        MenuBarIconStyle::DualBars => {
            draw_rounded_bar(&mut pixmap, 4.0, 11.5, 36.0, 7.0, 2.5, g_frac, color_gemini_bar, 4.0);
            draw_rounded_bar(&mut pixmap, 4.0, 25.5, 36.0, 7.0, 2.5, c_frac, color_claude_bar, 4.0);
        }
    }

    (pixmap.take(), width, height)
}

fn rounded_rect_path(x: f32, y: f32, w: f32, h: f32, radius: f32) -> Option<Path> {
    if w <= 0.0 || h <= 0.0 {
        return None;
    }
    let r = radius.clamp(0.0, w.min(h) * 0.5);
    let k = 0.552_284_8 * r;
    let x1 = x + w;
    let y1 = y + h;
    let mut pb = PathBuilder::new();
    pb.move_to(x + r, y);
    pb.line_to(x1 - r, y);
    pb.cubic_to(x1 - r + k, y, x1, y + r - k, x1, y + r);
    pb.line_to(x1, y1 - r);
    pb.cubic_to(x1, y1 - r + k, x1 - r + k, y1, x1 - r, y1);
    pb.line_to(x + r, y1);
    pb.cubic_to(x + r - k, y1, x, y1 - r + k, x, y1 - r);
    pb.line_to(x, y + r);
    pb.cubic_to(x, y + r - k, x + r - k, y, x + r, y);
    pb.close();
    pb.finish()
}

fn draw_brand_squircle(pixmap: &mut Pixmap) {
    if let Some(bg) = rounded_rect_path(6.0, 6.0, 32.0, 32.0, 9.0) {
        let mut paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        if let Some(shader) = LinearGradient::new(
            Point::from_xy(6.0, 6.0),
            Point::from_xy(38.0, 38.0),
            vec![
                GradientStop::new(0.0, Color::from_rgba8(56, 189, 248, 255)),
                GradientStop::new(0.52, Color::from_rgba8(10, 132, 255, 255)),
                GradientStop::new(1.0, Color::from_rgba8(88, 86, 214, 255)),
            ],
            SpreadMode::Pad,
            Transform::identity(),
        ) {
            paint.shader = shader;
        } else {
            paint.set_color(Color::from_rgba8(10, 132, 255, 255));
        }
        pixmap.fill_path(&bg, &paint, FillRule::Winding, Transform::identity(), None);
    }

    let mut glyph_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    glyph_paint.set_color(Color::from_rgba8(255, 255, 255, 245));
    let mut pb = PathBuilder::new();
    pb.move_to(22.0, 13.6);
    pb.line_to(29.6, 29.8);
    pb.line_to(25.8, 29.8);
    pb.line_to(22.0, 21.8);
    pb.line_to(18.2, 29.8);
    pb.line_to(14.4, 29.8);
    pb.close();
    if let Some(path) = pb.finish() {
        pixmap.fill_path(&path, &glyph_paint, FillRule::Winding, Transform::identity(), None);
    }
}

fn draw_rounded_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r: f32,
    frac: f32,
    fill_color: Color,
    min_fill_w: f32,
) {
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(142, 142, 147, 88));
    if let Some(path) = rounded_rect_path(x, y, w, h, r) {
        pixmap.fill_path(&path, &track_paint, FillRule::Winding, Transform::identity(), None);
    }

    if frac <= 0.0 {
        return;
    }
    let fill_w = (w * frac).max(min_fill_w).min(w);
    if let Some(path) = rounded_rect_path(x, y, fill_w, h, r) {
        let mut fill_paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        fill_paint.set_color(fill_color);
        pixmap.fill_path(&path, &fill_paint, FillRule::Winding, Transform::identity(), None);
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_gradient_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r: f32,
    frac: f32,
    start_color: Color,
    end_color: Color,
) {
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(142, 142, 147, 88));
    if let Some(path) = rounded_rect_path(x, y, w, h, r) {
        pixmap.fill_path(&path, &track_paint, FillRule::Winding, Transform::identity(), None);
    }

    if frac <= 0.0 {
        return;
    }
    let fill_w = (w * frac).max(4.0).min(w);
    if let Some(path) = rounded_rect_path(x, y, fill_w, h, r) {
        let mut fill_paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        if let Some(shader) = LinearGradient::new(
            Point::from_xy(x, y),
            Point::from_xy(x + fill_w, y),
            vec![
                GradientStop::new(0.0, start_color),
                GradientStop::new(1.0, end_color),
            ],
            SpreadMode::Pad,
            Transform::identity(),
        ) {
            fill_paint.shader = shader;
        } else {
            fill_paint.set_color(end_color);
        }
        pixmap.fill_path(&path, &fill_paint, FillRule::Winding, Transform::identity(), None);
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_vertical_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r: f32,
    frac: f32,
    fill_color: Color,
) {
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(142, 142, 147, 88));
    if let Some(path) = rounded_rect_path(x, y, w, h, r) {
        pixmap.fill_path(&path, &track_paint, FillRule::Winding, Transform::identity(), None);
    }

    if frac <= 0.0 {
        return;
    }
    let fill_h = (h * frac).max(w * 0.72).min(h);
    if let Some(path) = rounded_rect_path(x, y + (h - fill_h), w, fill_h, r) {
        let mut fill_paint = Paint {
            anti_alias: true,
            ..Paint::default()
        };
        fill_paint.set_color(fill_color);
        pixmap.fill_path(&path, &fill_paint, FillRule::Winding, Transform::identity(), None);
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_segmented_bar(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    segments: usize,
    gap: f32,
    frac: f32,
    fill_color: Color,
) {
    let seg_w = (w - gap * (segments.saturating_sub(1)) as f32) / segments as f32;
    let filled = (frac.clamp(0.0, 1.0) * segments as f32).ceil() as usize;
    let mut track_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track_paint.set_color(Color::from_rgba8(142, 142, 147, 88));
    let mut fill_paint = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    fill_paint.set_color(fill_color);

    for i in 0..segments {
        let sx = x + i as f32 * (seg_w + gap);
        let paint = if i < filled { &fill_paint } else { &track_paint };
        if let Some(path) = rounded_rect_path(sx, y, seg_w, h, 2.0) {
            pixmap.fill_path(&path, paint, FillRule::Winding, Transform::identity(), None);
        }
    }
}

fn draw_ring(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32, frac: f32, color: Color) {
    draw_ring_with_stroke(pixmap, cx, cy, r, 3.6, frac, color);
}

fn draw_ring_with_stroke(
    pixmap: &mut Pixmap,
    cx: f32,
    cy: f32,
    r: f32,
    stroke_width: f32,
    frac: f32,
    color: Color,
) {
    let stroke = Stroke {
        width: stroke_width,
        line_cap: LineCap::Round,
        ..Stroke::default()
    };
    let mut track = Paint {
        anti_alias: true,
        ..Paint::default()
    };
    track.set_color(Color::from_rgba8(142, 142, 147, 88));
    if let Some(circle) = PathBuilder::from_circle(cx, cy, r) {
        pixmap.stroke_path(&circle, &track, &stroke, Transform::identity(), None);
    }

    let clamped = frac.clamp(0.0, 1.0);
    if clamped <= 0.0 {
        return;
    }
    if clamped >= 0.999 {
        if let Some(circle) = PathBuilder::from_circle(cx, cy, r) {
            let mut paint = Paint {
                anti_alias: true,
                ..Paint::default()
            };
            paint.set_color(color);
            pixmap.stroke_path(&circle, &paint, &stroke, Transform::identity(), None);
        }
        return;
    }

    // Smooth circular arc using <=90deg cubic Bézier segments starting at 12 o'clock.
    let total_angle = clamped * std::f32::consts::TAU;
    let segments = ((total_angle / std::f32::consts::FRAC_PI_2).ceil() as usize).max(1);
    let step = total_angle / segments as f32;
    let mut angle = -std::f32::consts::FRAC_PI_2;
    let mut pb = PathBuilder::new();
    pb.move_to(cx + r * angle.cos(), cy + r * angle.sin());
    for _ in 0..segments {
        let next = angle + step;
        let alpha = (4.0 / 3.0) * (step * 0.25).tan();
        let x0 = cx + r * angle.cos();
        let y0 = cy + r * angle.sin();
        let x3 = cx + r * next.cos();
        let y3 = cy + r * next.sin();
        let x1 = x0 - alpha * r * angle.sin();
        let y1 = y0 + alpha * r * angle.cos();
        let x2 = x3 + alpha * r * next.sin();
        let y2 = y3 - alpha * r * next.cos();
        pb.cubic_to(x1, y1, x2, y2, x3, y3);
        angle = next;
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

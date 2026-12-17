import { useEffect, useMemo, useRef, useState } from "react";
import {
  Activity,
  ChevronDown,
  Eye,
  EyeOff,
  LayoutGrid,
  Moon,
  Plus,
  RefreshCw,
  Settings,
  Sun,
  Users,
  Zap,
} from "lucide-react";
import { api } from "./api";
import { AddAccountModal } from "./components/AddAccountModal";
import { BrandMark, HostAvatar } from "./components/QuotaWidgets";
import type { AppSnapshot, IndividualHost, ToastEvent } from "./types";
import {
  compactMenuBarEmail,
  formatCompactNumber,
  formatQuotaPercent,
  formatRelativeTimestamp,
  getPoolPercent,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  isAccountRestricted,
  maskEmail,
} from "./utils/format";
import { AccountsView } from "./views/AccountsView";
import { AlertHudView } from "./views/AlertHudView";
import { DashboardView } from "./views/DashboardView";
import { SettingsView } from "./views/SettingsView";
import { TelemetryView } from "./views/TelemetryView";
import { TrayPanelView } from "./views/TrayPanelView";

type Section = "dashboard" | "accounts" | "telemetry" | "settings";

function getWindowViewMode(): "main" | "tray" | "hud" {
  const params = new URLSearchParams(window.location.search);
  const view = params.get("view");
  if (view === "tray") return "tray";
  if (view === "hud") return "hud";
  return "main";
}

export function App() {
  const viewMode = useMemo(getWindowViewMode, []);
  const [snap, setSnap] = useState<AppSnapshot | null>(null);
  const [section, setSection] = useState<Section>("dashboard");
  const [selectedAccountId, setSelectedAccountId] = useState<string | null>(null);
  const [focusedHost, setFocusedHost] = useState<IndividualHost | null>(null);
  const [hostPopoverOpen, setHostPopoverOpen] = useState(false);
  const [addOpen, setAddOpen] = useState(false);
  const [toasts, setToasts] = useState<ToastEvent[]>([]);
  const popoverRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (viewMode !== "main") {
      document.documentElement.classList.add("transparent-window");
    }
    api
      .getAppSnapshot()
      .then(setSnap)
      .catch(() => {});

    let unState: (() => void) | undefined;
    let unToast: (() => void) | undefined;
    api.onStateUpdated(setSnap).then((u) => (unState = u));
    api
      .onToast((t) => {
        setToasts((prev) => [...prev.slice(-2), t]);
        setTimeout(() => {
          setToasts((prev) => prev.filter((item) => item.id !== t.id));
        }, 2600);
      })
      .then((u) => (unToast = u));

    return () => {
      unState?.();
      unToast?.();
    };
  }, [viewMode]);

  useEffect(() => {
    if (!hostPopoverOpen) return;
    const onDown = (e: MouseEvent) => {
      if (popoverRef.current && !popoverRef.current.contains(e.target as Node)) {
        setHostPopoverOpen(false);
      }
    };
    window.addEventListener("mousedown", onDown);
    return () => window.removeEventListener("mousedown", onDown);
  }, [hostPopoverOpen]);

  useEffect(() => {
    const mode = snap?.config.theme ?? "system";
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const apply = () => {
      const dark = mode === "dark" || (mode === "system" && mq.matches);
      document.documentElement.classList.toggle("dark", dark);
    };
    apply();
    mq.addEventListener("change", apply);
    return () => mq.removeEventListener("change", apply);
  }, [snap?.config.theme]);

  useEffect(() => {
    if (viewMode !== "main") return;
    const onKeyDown = (e: KeyboardEvent) => {
      const mod = e.metaKey || e.ctrlKey;
      if (!mod) {
        if (e.key === "Escape") {
          setAddOpen(false);
          setHostPopoverOpen(false);
          setSelectedAccountId(null);
        }
        return;
      }
      if (e.key === "1") {
        e.preventDefault();
        setSection("dashboard");
      } else if (e.key === "2") {
        e.preventDefault();
        setSection("accounts");
      } else if (e.key === "3") {
        e.preventDefault();
        setSection("telemetry");
      } else if (e.key === "4" || e.key === ",") {
        e.preventDefault();
        setSection("settings");
      } else if (e.key.toLowerCase() === "r" && !e.shiftKey) {
        e.preventDefault();
        api.refreshAllQuotas(false);
      } else if (e.key.toLowerCase() === "n" && !e.shiftKey) {
        e.preventDefault();
        setAddOpen(true);
      } else if (e.key.toLowerCase() === "p" && e.shiftKey) {
        e.preventDefault();
        api.togglePrivacyMask();
      } else if (e.key.toLowerCase() === "s" && e.shiftKey) {
        e.preventDefault();
        api.smartSwitch("all");
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [viewMode]);

  if (!snap) {
    return (
      <div className="flex h-screen items-center justify-center text-[13px] text-[var(--text-secondary)]">
        正在加载 Antigravity Manager…
      </div>
    );
  }

  if (viewMode === "tray") return <TrayPanelView snap={snap} toasts={toasts} />;
  if (viewMode === "hud") return <AlertHudView snap={snap} />;

  const masked = snap.config.mask_account_info;
  const winMode = snap.config.quota_display_window;
  const healthyCount = snap.accounts.filter((a) => !isAccountRestricted(a)).length;
  const runningHosts = snap.hostStatuses.filter((h) => h.running).length;

  const boundEntries = snap.hostStatuses
    .filter((h) => h.installed && (h.matched_account_id || h.active_email))
    .map((h) => ({
      host: h.host as IndividualHost,
      account:
        snap.accounts.find(
          (a) =>
            a.id === h.matched_account_id ||
            (h.active_email && a.email.toLowerCase() === h.active_email.toLowerCase()),
        ) ?? null,
    }))
    .filter((e) => e.account !== null);

  const distinctBoundIds = Array.from(new Set(boundEntries.map((e) => e.account!.id)));
  const isSplitBound = distinctBoundIds.length > 1;
  const primaryAccount = boundEntries[0]?.account ?? snap.accounts[0] ?? null;
  const primaryG = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "gemini", winMode)
    : undefined;
  const primaryC = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "claude", winMode)
    : undefined;

  const todayTokens =
    snap.todayTelemetry.total_input_tokens +
    snap.todayTelemetry.total_output_tokens +
    snap.todayTelemetry.total_cache_tokens;

  const toggleThemeQuick = () => {
    const isDark = document.documentElement.classList.contains("dark");
    api.updateConfig({ ...snap.config, theme: isDark ? "light" : "dark" }).catch(() => {});
  };

  return (
    <div className="flex h-screen w-screen flex-col overflow-hidden bg-[var(--bg-window)]">
      {/* Main Apple NavigationSplitView Layout */}
      <div className="flex min-h-0 flex-1 overflow-hidden">
        {/* Authentic macOS Sidebar (Finder / System Settings style — no left vertical stripe) */}
        <aside className="flex w-[184px] min-[1080px]:w-[210px] shrink-0 flex-col border-r border-[var(--border-hairline)] bg-[var(--bg-sidebar)]">
          {/* macOS traffic-light safe drag strip */}
          <div data-tauri-drag-region className="h-[34px] shrink-0" />

          {/* Clean left-aligned app identity */}
          <div
            data-tauri-drag-region
            className="flex items-center gap-2.5 px-4 pb-3 pt-0.5"
          >
            <BrandMark size={22} />
            <span className="text-[13.5px] font-semibold tracking-[-0.015em] text-[var(--text-primary)]">
              Antigravity
            </span>
          </div>

          {/* Primary Navigation — Authentic macOS System Blue Solid Selected Pill */}
          <nav className="space-y-0.5 px-2.5">
            {(
              [
                ["dashboard", "概览", LayoutGrid, null],
                ["accounts", "账号", Users, String(snap.accounts.length)],
                ["telemetry", "遥测", Activity, todayTokens > 0 ? formatCompactNumber(todayTokens) : null],
                ["settings", "设置", Settings, null],
              ] as const
            ).map(([id, label, Icon, meta]) => {
              const active = section === id;
              return (
                <button
                  key={id}
                  type="button"
                  onClick={() => setSection(id)}
                  className={`flex w-full items-center justify-between rounded-[9px] px-2.5 py-[7px] text-[13px] transition-colors ${
                    active
                      ? "bg-[#007aff] font-semibold text-white shadow-[0_1px_2px_rgba(0,122,255,0.28)] dark:bg-[#0a84ff]"
                      : "font-medium text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                  }`}
                >
                  <span className="inline-flex items-center gap-2.5">
                    <Icon
                      className="h-[15px] w-[15px]"
                      strokeWidth={active ? 2.1 : 1.75}
                    />
                    <span>{label}</span>
                  </span>
                  {meta && (
                    <span
                      className={`apple-numeric text-[11.5px] ${
                        active ? "text-white/90" : "text-[var(--text-muted)]"
                      }`}
                    >
                      {meta}
                    </span>
                  )}
                </button>
              );
            })}
          </nav>

          {/* Grouped Sidebar Section: Local Hosts */}
          <div className="mt-5 flex-1 overflow-y-auto px-2.5">
            <div className="px-2.5 pb-1.5 text-[11px] font-semibold tracking-wide text-[var(--text-muted)]">
              本地宿主
            </div>
            <div className="space-y-0.5">
              {INDIVIDUAL_HOSTS.map((host) => {
                const st = snap.hostStatuses.find((h) => h.host === host);
                const isFocused = section === "dashboard" && focusedHost === host;
                return (
                  <button
                    key={host}
                    type="button"
                    onClick={() => {
                      setFocusedHost(host);
                      setSection("dashboard");
                    }}
                    className={`flex w-full items-center justify-between rounded-[9px] px-2.5 py-[6px] text-left text-[12.5px] transition-colors ${
                      isFocused
                        ? "bg-[#007aff] font-semibold text-white shadow-[0_1px_2px_rgba(0,122,255,0.28)] dark:bg-[#0a84ff]"
                        : "font-medium text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                    }`}
                  >
                    <span className="inline-flex min-w-0 items-center gap-2">
                      <HostAvatar host={host} size={17} dimmed={!st?.installed} />
                      <span className="truncate">{HOST_LABELS[host].short}</span>
                    </span>
                    <span
                      className={`h-[7px] w-[7px] rounded-full ${
                        st?.running
                          ? isFocused
                            ? "bg-white"
                            : "bg-[#34c759]"
                          : st?.installed
                            ? isFocused
                              ? "bg-white/60"
                              : "bg-black/20 dark:bg-white/25"
                            : "bg-black/10 dark:bg-white/12"
                      }`}
                    />
                  </button>
                );
              })}
            </div>
          </div>
        </aside>

        {/* Right Detail Column: Apple Unified Translucent Toolbar + Scrollable Canvas */}
        <div className="flex min-w-0 flex-1 flex-col bg-[var(--bg-window)]">
          {/* 52px Unified Translucent macOS Titlebar / Toolbar */}
          <header
            data-tauri-drag-region
            className="relative z-30 flex h-[52px] shrink-0 items-center justify-between gap-3 border-b border-[var(--border-hairline)] bg-[var(--bg-toolbar)] px-5 backdrop-blur-2xl"
          >
            <h1 className="text-[15.5px] font-semibold tracking-[-0.02em] text-[var(--text-primary)]">
              {section === "dashboard"
                ? "概览"
                : section === "accounts"
                  ? "账号工作台"
                  : section === "telemetry"
                    ? "本地遥测"
                    : "设置与诊断"}
            </h1>

            {/* Centered Apple Glass Status Pill & Four-Host Quick Scheduler */}
            <div ref={popoverRef} className="relative hidden md:block">
              <button
                type="button"
                onClick={() => setHostPopoverOpen((o) => !o)}
                className="btn-secondary flex items-center gap-2 rounded-full px-3.5 py-1.5 text-[12px]"
              >
                <span
                  className={`h-[7px] w-[7px] rounded-full ${
                    runningHosts > 0 ? "bg-[#34c759]" : "bg-black/25 dark:bg-white/25"
                  }`}
                />
                {isSplitBound ? (
                  <span className="font-medium text-[var(--text-primary)]">
                    {distinctBoundIds.length} 宿主分绑中 · 调度
                  </span>
                ) : primaryAccount ? (
                  <>
                    <span className="max-w-[140px] truncate font-medium text-[var(--text-primary)]">
                      {compactMenuBarEmail(primaryAccount.email, masked)}
                    </span>
                    <span className="text-[var(--border-strong)]">·</span>
                    <span
                      className="apple-numeric font-semibold"
                      style={{ color: "var(--accent-gemini)" }}
                    >
                      G {formatQuotaPercent(primaryG)}
                    </span>
                    <span
                      className="apple-numeric font-semibold"
                      style={{ color: "var(--accent-claude)" }}
                    >
                      C {formatQuotaPercent(primaryC)}
                    </span>
                  </>
                ) : (
                  <span className="text-[var(--text-secondary)]">未绑定活跃账号</span>
                )}
                <ChevronDown className="h-3.5 w-3.5 text-[var(--text-muted)]" />
              </button>

              {/* Four-Host Quick Scheduler Popover */}
              {hostPopoverOpen && (
                <div className="glass-pill animate-pop-down absolute left-1/2 top-full z-50 mt-2 w-[340px] -translate-x-1/2 rounded-[16px] p-3.5">
                  <div className="flex items-center justify-between border-b border-[var(--border-hairline)] pb-2 text-[12px]">
                    <span className="font-semibold text-[var(--text-primary)]">
                      四宿主实时绑定与快捷调度
                    </span>
                    <span className="text-[11px] text-[var(--text-muted)]">
                      {isSplitBound ? "分绑模式" : "同步模式"}
                    </span>
                  </div>
                  <div className="mt-2 space-y-1.5">
                    {INDIVIDUAL_HOSTS.map((host) => {
                      const st = snap.hostStatuses.find((h) => h.host === host);
                      return (
                        <div
                          key={host}
                          className="flex items-center justify-between gap-2 rounded-[10px] bg-[var(--bg-surface-tinted)] px-2.5 py-2 text-[12px]"
                        >
                          <div className="flex min-w-0 items-center gap-2">
                            <HostAvatar host={host} size={18} dimmed={!st?.installed} />
                            <div className="min-w-0">
                              <div className="font-medium text-[var(--text-primary)]">
                                {HOST_LABELS[host].short}
                              </div>
                              <div className="truncate text-[11px] text-[var(--text-muted)]">
                                {st?.active_email
                                  ? maskEmail(st.active_email, masked)
                                  : st?.installed
                                    ? "未绑定"
                                    : "未检测到安装"}
                              </div>
                            </div>
                          </div>
                          {st?.installed && (
                            <button
                              type="button"
                              disabled={snap.switchingHost != null || !snap.recommendation}
                              onClick={() => {
                                setHostPopoverOpen(false);
                                api.smartSwitch(host).catch(() => {});
                              }}
                              className="btn-secondary rounded-full px-2.5 py-1 text-[11.5px] font-medium disabled:opacity-45"
                            >
                              智能切
                            </button>
                          )}
                        </div>
                      );
                    })}
                  </div>
                  <button
                    type="button"
                    disabled={snap.switchingHost != null || !snap.recommendation}
                    onClick={() => {
                      setHostPopoverOpen(false);
                      api.smartSwitch("all").catch(() => {});
                    }}
                    className="btn-primary mt-3 flex w-full items-center justify-center gap-1.5 rounded-full py-1.5 text-[12px] font-semibold disabled:opacity-45"
                  >
                    <Zap className="h-3.5 w-3.5" />
                    <span>同步热切全部已安装宿主</span>
                  </button>
                </div>
              )}
            </div>

            {/* Right macOS Toolbar Actions */}
            <div className="flex items-center gap-1">
              <button
                type="button"
                onClick={() => api.togglePrivacyMask()}
                aria-label="开关全局隐私打码"
                title="开关全局隐私打码 (⇧⌘P / Ctrl+Shift+P)"
                className={`flex h-8 w-8 items-center justify-center rounded-full border outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 transition ${
                  masked
                    ? "border-[var(--apple-accent)]/30 bg-[var(--bg-selected)] text-[var(--apple-accent-text)]"
                    : "border-transparent text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                }`}
              >
                {masked ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
              </button>
              <button
                type="button"
                onClick={toggleThemeQuick}
                aria-label="切换深浅色主题"
                title="切换深浅色主题"
                className="flex h-8 w-8 items-center justify-center rounded-full text-[var(--text-secondary)] outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
              >
                <Sun className="hidden h-4 w-4 dark:block" />
                <Moon className="block h-4 w-4 dark:hidden" />
              </button>
              <button
                type="button"
                disabled={snap.isRefreshingAll}
                onClick={() => api.refreshAllQuotas(false)}
                aria-label="刷新全部配额"
                title="刷新全部配额 (⌘R / Ctrl+R)"
                className="flex h-8 w-8 items-center justify-center rounded-full text-[var(--text-secondary)] outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)] disabled:opacity-45"
              >
                <RefreshCw className={`h-4 w-4 ${snap.isRefreshingAll ? "animate-spin" : ""}`} />
              </button>
              <button
                type="button"
                onClick={() => setAddOpen(true)}
                aria-label="添加 Google 账号"
                title="添加 Google 账号 (⌘N / Ctrl+N)"
                className="btn-secondary ml-1 inline-flex h-8 items-center gap-1 rounded-full px-3 text-[12px] font-medium"
              >
                <Plus className="h-3.5 w-3.5" style={{ color: "var(--apple-accent)" }} />
                <span>添加账号</span>
              </button>
            </div>
          </header>

          {/* Scrollable Workspace Content (accounts view manages dual internal scroll panes cleanly) */}
          <main
            className={
              section === "accounts"
                ? "flex min-h-0 flex-1 flex-col overflow-hidden px-4 py-4 min-[1080px]:px-6 min-[1080px]:py-5"
                : "thin-scrollbar min-h-0 flex-1 overflow-y-auto px-4 py-4 min-[1080px]:px-6 min-[1080px]:py-5"
            }
          >
            {section === "dashboard" && (
              <DashboardView
                snap={snap}
                focusedHost={focusedHost}
                onSelectFocusedHost={setFocusedHost}
                onNavigateAccounts={() => setSection("accounts")}
                onSelectAccount={(id) => {
                  setSelectedAccountId(id);
                  setSection("accounts");
                }}
                onOpenAddAccount={() => setAddOpen(true)}
              />
            )}
            {section === "accounts" && (
              <AccountsView
                snap={snap}
                selectedAccountId={selectedAccountId}
                onSelectAccount={setSelectedAccountId}
                onOpenAddAccount={() => setAddOpen(true)}
              />
            )}
            {section === "telemetry" && <TelemetryView initialToday={snap.todayTelemetry} />}
            {section === "settings" && <SettingsView snap={snap} />}
          </main>
        </div>
      </div>

      {/* Subtle Apple Finder-style Full-Width Bottom Status Strip (26px) */}
      <footer className="apple-numeric flex h-[26px] shrink-0 items-center justify-between border-t border-[var(--border-hairline)] bg-[var(--bg-toolbar)] px-4 text-[11.5px] text-[var(--text-muted)] backdrop-blur-xl">
        <div className="flex items-center gap-2">
          <span
            className={`h-[6px] w-[6px] rounded-full ${
              healthyCount > 0 ? "bg-[#34c759]" : "bg-[#ff9500]"
            }`}
          />
          <span>
            {healthyCount}/{snap.accounts.length} 健康 · {runningHosts} 个宿主运行中 · 上次同步{" "}
            {formatRelativeTimestamp(snap.lastRefreshTimestamp)}
          </span>
        </div>
        <div className="flex items-center gap-3">
          <span>今日 {formatCompactNumber(todayTokens)}</span>
          <span>{snap.todayTelemetry.avg_tps.toFixed(1)} tok/s</span>
          <span>v{snap.appVersion}</span>
        </div>
      </footer>

      <AddAccountModal open={addOpen} onClose={() => setAddOpen(false)} />

      {/* Apple Frosted Toast Stack */}
      <div className="pointer-events-none fixed bottom-9 right-5 z-50 flex flex-col gap-2">
        {toasts.map((t) => (
          <div
            key={t.id}
            className="glass-pill animate-fade-up pointer-events-auto flex items-center gap-2 rounded-full px-4 py-2 text-[12.5px] font-medium"
          >
            <span
              className={`h-2 w-2 rounded-full ${
                t.tone === "error"
                  ? "bg-[#ff3b30]"
                  : t.tone === "warning"
                    ? "bg-[#ff9500]"
                    : t.tone === "info"
                      ? "bg-[#007aff]"
                      : "bg-[#34c759]"
              }`}
            />
            <span>{t.message}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

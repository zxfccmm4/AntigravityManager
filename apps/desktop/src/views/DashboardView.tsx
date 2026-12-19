import { useEffect, useMemo, useRef, useState } from "react";
import {
  AlertTriangle,
  ArrowRight,
  ChevronDown,
  Plus,
  ShieldAlert,
  Zap,
} from "lucide-react";
import { api } from "../api";
import {
  BrandMark,
  DualPoolTrack,
  HostAvatar,
  MiniSparkline,
  PoolIcon,
  TierBadge,
} from "../components/QuotaWidgets";
import type {
  AppSnapshot,
  IndividualHost,
  ModelPoolPreference,
  SwitchStrategy,
} from "../types";
import {
  formatCompactNumber,
  formatQuotaPercent,
  formatRelativeTimestamp,
  getAccountTier,
  getPoolPercent,
  getPoolReading,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  isAccountRestricted,
  maskDisplayTitle,
  maskEmail,
  POOL_LABELS,
  STRATEGY_LABELS,
  WINDOW_LABELS,
} from "../utils/format";

export function DashboardView({
  snap,
  focusedHost,
  onSelectFocusedHost,
  onNavigateAccounts,
  onSelectAccount,
  onOpenAddAccount,
}: {
  snap: AppSnapshot;
  focusedHost: IndividualHost | null;
  onSelectFocusedHost: (host: IndividualHost | null) => void;
  onNavigateAccounts: () => void;
  onSelectAccount: (id: string) => void;
  onOpenAddAccount: () => void;
}) {
  const [switchMenuOpen, setSwitchMenuOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!switchMenuOpen) return;
    const onDown = (e: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) {
        setSwitchMenuOpen(false);
      }
    };
    window.addEventListener("mousedown", onDown);
    return () => window.removeEventListener("mousedown", onDown);
  }, [switchMenuOpen]);

  const masked = snap.config.mask_account_info;
  const winMode = snap.config.quota_display_window;
  const healthy = snap.accounts.filter((a) => !isAccountRestricted(a));
  const restricted = snap.accounts.filter(isAccountRestricted);

  const geminiVals = healthy
    .map((a) => getPoolPercent(a.quota, "gemini", winMode))
    .filter((v): v is number => v != null);
  const claudeVals = healthy
    .map((a) => getPoolPercent(a.quota, "claude", winMode))
    .filter((v): v is number => v != null);

  const avgGemini = geminiVals.length
    ? geminiVals.reduce((a, b) => a + b, 0) / geminiVals.length
    : null;
  const avgClaude = claudeVals.length
    ? claudeVals.reduce((a, b) => a + b, 0) / claudeVals.length
    : null;

  const todayTokens =
    snap.todayTelemetry.total_input_tokens +
    snap.todayTelemetry.total_output_tokens +
    snap.todayTelemetry.total_cache_tokens;
  const sparkValues = snap.todayTelemetry.hourly_buckets.map((b) => b.total_tokens);

  // Determine currently inspected host & focus account
  const activeHostStatus = useMemo(() => {
    if (focusedHost) {
      return snap.hostStatuses.find((h) => h.host === focusedHost) ?? null;
    }
    return (
      snap.hostStatuses.find((h) => h.installed && h.running && (h.matched_account_id || h.active_email)) ??
      snap.hostStatuses.find((h) => h.installed && (h.matched_account_id || h.active_email)) ??
      null
    );
  }, [snap.hostStatuses, focusedHost]);

  const focusAccount = useMemo(() => {
    if (activeHostStatus) {
      const matched = snap.accounts.find(
        (a) =>
          a.id === activeHostStatus.matched_account_id ||
          (activeHostStatus.active_email &&
            a.email.toLowerCase() === activeHostStatus.active_email.toLowerCase()),
      );
      if (matched) return matched;
    }
    return snap.accounts[0] ?? null;
  }, [snap.accounts, activeHostStatus]);

  const rec = snap.recommendation;

  // Quantified quota gain delta for Smart Pick
  const gainSummary = useMemo(() => {
    if (!rec || !focusAccount || rec.account.id === focusAccount.id) return null;
    const curG = getPoolReading(focusAccount.quota, "gemini").fiveHour ?? 0;
    const recG = getPoolReading(rec.account.quota, "gemini").fiveHour ?? 0;
    const curC = getPoolReading(focusAccount.quota, "claude").fiveHour ?? 0;
    const recC = getPoolReading(rec.account.quota, "claude").fiveHour ?? 0;
    const diffG = Math.round(recG - curG);
    const diffC = Math.round(recC - curC);
    if (diffG >= diffC && diffG > 0) return `预计增益 +${diffG}% Gemini 5h`;
    if (diffC > 0) return `预计增益 +${diffC}% Claude 5h`;
    return rec.reason;
  }, [rec, focusAccount]);

  const updateStrategy = (strategy: SwitchStrategy) => {
    api.updateConfig({ ...snap.config, default_strategy: strategy }).catch(() => {});
  };

  const updatePoolPref = (pref: ModelPoolPreference) => {
    api.updateConfig({ ...snap.config, default_pool_preference: pref }).catch(() => {});
  };

  // First-launch 0-account empty state
  if (snap.accounts.length === 0) {
    return (
      <div className="animate-fade-up flex h-full flex-col items-center justify-center py-12 text-center">
        <BrandMark size={48} />
        <h2 className="mt-4 text-[16px] font-semibold">尚未添加 Google 账号</h2>
        <p className="mt-1.5 max-w-[360px] text-[13px] text-[var(--text-secondary)]">
          授权登录或导入备份后，即可实时监测 Gemini / Claude 双池余量并对四宿主执行无感热切。
        </p>
        <div className="mt-5 flex items-center gap-2.5">
          <button
            type="button"
            onClick={onOpenAddAccount}
            className="btn-primary inline-flex items-center gap-1.5 rounded-[9px] px-4 py-2 text-[13px] font-semibold"
          >
            <Plus className="h-4 w-4" />
            <span>添加 Google 账号</span>
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="animate-fade-up space-y-4 min-[1080px]:space-y-5">
      {/* Low quota alert bar when active */}
      {snap.activeLowQuotaAlert && (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-[12px] border border-amber-500/35 bg-amber-500/10 px-4 py-3">
          <div className="flex items-center gap-2.5">
            <AlertTriangle className="h-4 w-4 shrink-0 text-amber-600 dark:text-amber-400" />
            <div className="text-[12.5px]">
              <span className="font-semibold text-[var(--text-primary)]">
                5h 低配额预警：{maskEmail(snap.activeLowQuotaAlert.account.email, masked)}
              </span>
              <span className="ml-2 text-[var(--text-secondary)]">
                {snap.activeLowQuotaAlert.breaches
                  .map(
                    (b) =>
                      `${b.pool === "gemini5h" ? "Gemini 5h" : "Claude 5h"} ${formatQuotaPercent(b.current_percent)}`,
                  )
                  .join(" · ")}
              </span>
              {snap.lowQuotaCountdownRemaining != null && (
                <span className="apple-numeric ml-2 font-semibold text-amber-700 dark:text-amber-300">
                  {snap.lowQuotaCountdownRemaining} 秒后自动切号
                </span>
              )}
            </div>
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => api.dismissLowQuotaAlert()}
              className="btn-secondary rounded-lg px-3 py-1 text-[12px] font-medium"
            >
              忽略
            </button>
            <button
              type="button"
              onClick={() => api.confirmLowQuotaSwitch()}
              className="btn-primary inline-flex items-center gap-1 rounded-lg px-3 py-1 text-[12px] font-semibold"
            >
              <Zap className="h-3.5 w-3.5" />
              <span>立即热切</span>
            </button>
          </div>
        </div>
      )}

      {/* Row 1: Elevated Apple Grouped 4-Column Summary Card */}
      <section className="surface-card grid grid-cols-2 gap-y-4 rounded-[14px] p-4 md:grid-cols-4 md:divide-x md:divide-[var(--border-hairline)]">
        <div className="pr-3 md:px-4 md:first:pl-1">
          <div className="text-[12px] font-medium text-[var(--text-muted)]">活跃可用账号</div>
          <div className="apple-numeric mt-1.5 flex items-baseline gap-1">
            <span className="text-[24px] min-[1080px]:text-[26px] font-semibold leading-none tracking-tight text-[var(--text-primary)]">
              {healthy.length}
            </span>
            <span className="text-[15px] text-[var(--text-muted)]">/ {snap.accounts.length}</span>
          </div>
          <div className="mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            {restricted.length > 0 ? `${restricted.length} 个受限已隔离` : "全部健康可用"}
          </div>
        </div>

        <div className="pl-3 md:px-4">
          <div className="flex items-center gap-1.5 text-[12px] font-medium text-[var(--text-muted)]">
            <PoolIcon pool="gemini" size={14} />
            <span>Gemini 均值（{WINDOW_LABELS[winMode].tag}）</span>
          </div>
          <div className="apple-numeric mt-1.5 text-[24px] min-[1080px]:text-[26px] font-semibold leading-none tracking-tight text-[var(--text-primary)]">
            {formatQuotaPercent(avgGemini)}
          </div>
          <div className="mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            有效样本 {geminiVals.length} 个账号
          </div>
        </div>

        <div className="pr-3 md:px-4">
          <div className="flex items-center gap-1.5 text-[12px] font-medium text-[var(--text-muted)]">
            <PoolIcon pool="claude" size={14} />
            <span>Claude 均值（{WINDOW_LABELS[winMode].tag}）</span>
          </div>
          <div className="apple-numeric mt-1.5 text-[24px] min-[1080px]:text-[26px] font-semibold leading-none tracking-tight text-[var(--text-primary)]">
            {formatQuotaPercent(avgClaude)}
          </div>
          <div className="mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            有效样本 {claudeVals.length} 个账号
          </div>
        </div>

        <div className="pl-3 md:px-4 md:last:pr-1">
          <div className="flex items-center justify-between">
            <span className="text-[12px] font-medium text-[var(--text-muted)]">今日 Token 吞吐</span>
            <MiniSparkline values={sparkValues} width={64} height={18} />
          </div>
          <div className="apple-numeric mt-1.5 text-[24px] min-[1080px]:text-[26px] font-semibold leading-none tracking-tight text-[var(--text-primary)]">
            {formatCompactNumber(todayTokens)}
          </div>
          <div className="apple-numeric mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            {snap.todayTelemetry.total_turns} 回合 · {snap.todayTelemetry.avg_tps.toFixed(1)} tok/s
          </div>
        </div>
      </section>

      {/* Row 2: 60% Focus Account Dual-Pool Telemetry | 40% Smart Pick Dispatch */}
      <section className="grid grid-cols-1 gap-3.5 min-[1080px]:gap-4 md:grid-cols-12">
        {/* Left 7 cols: Current Focus Account Dual-Pool Gauges */}
        <div className="surface-card flex flex-col rounded-[14px] p-4 min-[1080px]:p-5 md:col-span-7">
          {focusAccount ? (
            <>
              <div className="flex flex-wrap items-start justify-between gap-3 pb-3.5">
                <div className="flex min-w-0 items-center gap-3">
                  <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-[#007aff]/12 text-[15px] font-semibold text-[#0066cc] dark:bg-[#0a84ff]/20 dark:text-[#66b2ff]">
                    {masked ? "•" : maskDisplayTitle(focusAccount, false).slice(0, 1).toUpperCase()}
                  </div>
                  <div className="min-w-0">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-[14.5px] font-semibold tracking-[-0.015em] text-[var(--text-primary)]">
                        {maskDisplayTitle(focusAccount, masked)}
                      </span>
                      <TierBadge tier={getAccountTier(focusAccount)} />
                      <span className="apple-numeric rounded-full bg-[var(--bg-surface-subtle)] px-2 py-[1px] text-[11px] font-medium text-[var(--text-secondary)]">
                        P{focusAccount.priority}
                      </span>
                      {activeHostStatus && (
                        <span className="inline-flex items-center gap-1 rounded-full bg-[var(--bg-surface-subtle)] px-2 py-[1px] text-[11px] font-medium text-[var(--text-secondary)]">
                          <HostAvatar host={activeHostStatus.host as IndividualHost} size={12} />
                          <span>{HOST_LABELS[activeHostStatus.host].short} 绑定</span>
                        </span>
                      )}
                    </div>
                    <div className="mt-0.5 truncate text-[12.5px] text-[var(--text-secondary)]">
                      {maskEmail(focusAccount.email, masked)}
                    </div>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => onSelectAccount(focusAccount.id)}
                  className="inline-flex items-center gap-1 text-[12px] font-medium text-[var(--apple-accent-text)] hover:underline"
                >
                  <span>查看明细</span>
                  <ArrowRight className="h-3.5 w-3.5" />
                </button>
              </div>

              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <DualPoolTrack
                  pool="gemini"
                  quota={focusAccount.quota}
                  windowMode={winMode}
                  detailed
                />
                <DualPoolTrack
                  pool="claude"
                  quota={focusAccount.quota}
                  windowMode={winMode}
                  detailed
                />
              </div>

              {/* Compact operational footer */}
              <div className="mt-auto pt-3.5">
                <div className="flex flex-wrap items-center justify-between gap-2 border-t border-[var(--border-hairline)] pt-3 text-[11.5px] text-[var(--text-secondary)]">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="text-[var(--text-muted)]">已同步宿主</span>
                    {snap.hostStatuses
                      .filter(
                        (h) =>
                          h.installed &&
                          (h.matched_account_id === focusAccount.id ||
                            (h.active_email &&
                              h.active_email.toLowerCase() === focusAccount.email.toLowerCase())),
                      )
                      .map((h) => (
                        <span
                          key={h.host}
                          className="inline-flex items-center gap-1 rounded-full bg-[var(--bg-surface-subtle)] px-2 py-0.5 text-[11px] font-medium text-[var(--text-primary)]"
                        >
                          <HostAvatar host={h.host as IndividualHost} size={12} />
                          <span>{HOST_LABELS[h.host].short}</span>
                        </span>
                      ))}
                    {snap.hostStatuses.every(
                      (h) =>
                        !h.installed ||
                        (h.matched_account_id !== focusAccount.id &&
                          (!h.active_email ||
                            h.active_email.toLowerCase() !== focusAccount.email.toLowerCase())),
                    ) && <span className="text-[var(--text-muted)]">暂无绑定</span>}
                  </div>
                  <div className="apple-numeric text-[11.5px] text-[var(--text-muted)]">
                    上次使用 {formatRelativeTimestamp(focusAccount.last_used)}
                  </div>
                </div>
              </div>
            </>
          ) : (
            <div className="py-10 text-center text-[13px] text-[var(--text-muted)]">
              当前焦点宿主尚未绑定账号
            </div>
          )}
        </div>

        {/* Right 5 cols: Smart Pick Dispatch — Authentic macOS Blue Prominent Split Pill */}
        <div className="surface-card flex flex-col justify-between rounded-[14px] p-4 min-[1080px]:p-5 md:col-span-5">
          <div>
            <h2 className="text-[14.5px] font-semibold tracking-[-0.015em] text-[var(--text-primary)]">
              Smart Pick 智能调度
            </h2>

            <div className="mt-3 grid grid-cols-2 gap-2">
              <select
                aria-label="切号策略"
                value={snap.config.default_strategy}
                onChange={(e) => updateStrategy(e.target.value as SwitchStrategy)}
                className="btn-secondary select-precision cursor-pointer rounded-[9px] px-2.5 py-1.5 text-[12px] font-medium text-[var(--text-primary)] outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
              >
                {(Object.keys(STRATEGY_LABELS) as SwitchStrategy[]).map((k) => (
                  <option key={k} value={k}>
                    {STRATEGY_LABELS[k]}
                  </option>
                ))}
              </select>
              <select
                aria-label="模型偏好"
                value={snap.config.default_pool_preference}
                onChange={(e) => updatePoolPref(e.target.value as ModelPoolPreference)}
                className="btn-secondary select-precision cursor-pointer rounded-[9px] px-2.5 py-1.5 text-[12px] font-medium text-[var(--text-primary)] outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
              >
                {(Object.keys(POOL_LABELS) as ModelPoolPreference[]).map((k) => (
                  <option key={k} value={k}>
                    {POOL_LABELS[k]}
                  </option>
                ))}
              </select>
            </div>

            {rec ? (
              <div className="mt-3.5 rounded-[12px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] p-3">
                <div className="text-[11px] font-medium text-[var(--text-muted)]">最佳候选账号</div>
                <div className="mt-1 flex items-center justify-between gap-2">
                  <div className="flex min-w-0 items-center gap-1.5">
                    <span className="truncate text-[13.5px] font-semibold text-[var(--text-primary)]">
                      {maskDisplayTitle(rec.account, masked)}
                    </span>
                    <TierBadge tier={getAccountTier(rec.account)} />
                  </div>
                  <div className="apple-numeric flex shrink-0 items-center gap-2 text-[12px] font-semibold">
                    <span style={{ color: "var(--accent-gemini)" }}>
                      G {formatQuotaPercent(getPoolPercent(rec.account.quota, "gemini", winMode))}
                    </span>
                    <span style={{ color: "var(--accent-claude)" }}>
                      C {formatQuotaPercent(getPoolPercent(rec.account.quota, "claude", winMode))}
                    </span>
                  </div>
                </div>
                <div className="mt-0.5 truncate text-[12px] text-[var(--text-secondary)]">
                  {maskEmail(rec.account.email, masked)}
                </div>
                <div
                  className="mt-1.5 text-[12px] font-medium"
                  style={{ color: "var(--accent-healthy)" }}
                >
                  {gainSummary ?? rec.reason}
                </div>
              </div>
            ) : (
              <div className="mt-4 rounded-[12px] bg-[var(--bg-surface-tinted)] p-3 text-[12.5px] text-[var(--text-secondary)]">
                当前没有可切换的健康备用账号。
              </div>
            )}
          </div>

          <div className="mt-4">
            {/* Authentic macOS Prominent Blue Split Pill CTA with inset soft divider */}
            <div ref={menuRef} className="relative">
              <div className="btn-primary flex items-center overflow-hidden rounded-full">
                <button
                  type="button"
                  disabled={healthy.length === 0 || snap.switchingHost != null}
                  onClick={() => api.smartSwitch("all").catch(() => {})}
                  className="flex flex-1 items-center justify-center gap-1.5 px-4 py-2 text-[13px] font-semibold transition hover:bg-white/10 disabled:opacity-45"
                >
                  <Zap className="h-4 w-4" />
                  <span>{snap.switchingHost ? "正在热切宿主…" : "立即切换至最佳账号"}</span>
                </button>
                <span className="h-4 w-px shrink-0 bg-white/25" />
                <button
                  type="button"
                  aria-label="选择单个宿主热切"
                  disabled={healthy.length === 0 || snap.switchingHost != null}
                  onClick={() => setSwitchMenuOpen((v) => !v)}
                  className="flex items-center justify-center px-3 py-2 transition hover:bg-white/10 disabled:opacity-45"
                >
                  <ChevronDown className="h-4 w-4" />
                </button>
              </div>

              {switchMenuOpen && (
                <div className="glass-pill animate-pop-down absolute bottom-full right-0 z-40 mb-1.5 w-[216px] rounded-[14px] p-1.5">
                  <div className="px-2.5 py-1 text-[11px] font-medium text-[var(--text-muted)]">
                    仅热切指定单个宿主
                  </div>
                  {INDIVIDUAL_HOSTS.map((h) => {
                    const st = snap.hostStatuses.find((s) => s.host === h);
                    return (
                      <button
                        key={h}
                        type="button"
                        disabled={!st?.installed}
                        onClick={() => {
                          setSwitchMenuOpen(false);
                          api.smartSwitch(h).catch(() => {});
                        }}
                        className="flex w-full items-center justify-between rounded-[8px] px-2.5 py-1.5 text-[12px] hover:bg-[var(--bg-hover)] disabled:opacity-40"
                      >
                        <span className="inline-flex items-center gap-2">
                          <HostAvatar host={h} size={15} dimmed={!st?.installed} />
                          <span>{HOST_LABELS[h].full}</span>
                        </span>
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
          </div>
        </div>
      </section>

      {/* Row 3: 4-Host Live Slots */}
      <section className="space-y-1.5">
        <div className="flex items-center justify-between px-1">
          <h3 className="text-[12px] font-semibold tracking-[-0.01em] text-[var(--text-secondary)]">
            本地四宿主 · 实况槽位
          </h3>
          <button
            type="button"
            onClick={onNavigateAccounts}
            className="inline-flex cursor-pointer items-center gap-1 text-[12px] font-medium text-[var(--apple-accent-text)] hover:underline"
          >
            <span>管理全部 {snap.accounts.length} 个账号</span>
            <ArrowRight className="h-3.5 w-3.5" />
          </button>
        </div>

        <div className="grid grid-cols-2 gap-2.5 min-[1080px]:grid-cols-4 min-[1080px]:gap-3">
          {INDIVIDUAL_HOSTS.map((host) => {
            const st = snap.hostStatuses.find((h) => h.host === host);
            const installed = st?.installed ?? false;
            const running = st?.running ?? false;
            const isSelected = activeHostStatus?.host === host;

            return (
              <div
                key={host}
                role="button"
                tabIndex={0}
                onClick={() => onSelectFocusedHost(host)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" || e.key === " ") {
                    e.preventDefault();
                    onSelectFocusedHost(host);
                  }
                }}
                className={`surface-card cursor-pointer rounded-[14px] p-3.5 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 ${
                  !installed
                    ? "border-dashed bg-[var(--bg-surface-tinted)] shadow-none"
                    : isSelected
                      ? "border-[var(--apple-accent)]/50 ring-2 ring-[var(--apple-accent)]/20"
                      : "hover:border-[var(--border-strong)]"
                }`}
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <HostAvatar host={host} size={20} dimmed={!installed} />
                    <span className="text-[13px] font-semibold text-[var(--text-primary)]">
                      {HOST_LABELS[host].short}
                    </span>
                  </div>
                  <span className="inline-flex items-center gap-1.5 text-[11px] text-[var(--text-muted)]">
                    <span
                      className={`h-[6px] w-[6px] shrink-0 rounded-full ${
                        running
                          ? "bg-[#34c759]"
                          : installed
                            ? "bg-black/45 dark:bg-white/50"
                            : "border border-black/25 bg-transparent dark:border-white/30"
                      }`}
                    />
                    <span>{running ? "运行中" : installed ? "已安装" : "未检测"}</span>
                  </span>
                </div>

                <div className="mt-3 flex items-center justify-between gap-2">
                  <div className="min-w-0 truncate text-[12px] text-[var(--text-secondary)]">
                    {st?.active_email
                      ? maskEmail(st.active_email, masked)
                      : installed
                        ? "未绑定账号"
                        : "未检测到安装"}
                  </div>
                  {installed && (
                    <button
                      type="button"
                      disabled={snap.switchingHost != null || healthy.length === 0}
                      onClick={(e) => {
                        e.stopPropagation();
                        api.smartSwitch(host).catch(() => {});
                      }}
                      className="btn-secondary shrink-0 rounded-full px-2.5 py-0.5 text-[11.5px] font-medium disabled:opacity-40"
                    >
                      {snap.switchingHost === host || snap.switchingHost === "all"
                        ? "切换中…"
                        : "热切"}
                    </button>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* Subtle restricted warning line if any banned/restricted accounts exist */}
      {restricted.length > 0 && (
        <div className="flex items-center justify-between rounded-[12px] border border-red-500/25 bg-red-500/[0.06] px-4 py-2.5 text-[12px]">
          <div
            className="flex items-center gap-2"
            style={{ color: "var(--accent-danger)" }}
          >
            <ShieldAlert className="h-4 w-4 shrink-0" />
            <span>
              已自动隔离 {restricted.length} 个受限或封禁账号（
              {restricted
                .slice(0, 2)
                .map((a) => maskEmail(a.email, masked))
                .join("、")}
              {restricted.length > 2 ? " 等" : ""}）
            </span>
          </div>
          <button
            type="button"
            onClick={onNavigateAccounts}
            className="cursor-pointer font-medium hover:underline"
            style={{ color: "var(--accent-danger)" }}
          >
            查看详情
          </button>
        </div>
      )}
    </div>
  );
}

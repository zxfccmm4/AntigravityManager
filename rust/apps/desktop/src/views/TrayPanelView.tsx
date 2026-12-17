import { useMemo, useState } from "react";
import {
  AlertTriangle,
  Ban,
  Check,
  ExternalLink,
  Eye,
  EyeOff,
  RefreshCw,
  Search,
  X,
  Zap,
} from "lucide-react";
import { api } from "../api";
import {
  DualPoolTrack,
  HostAvatar,
  MiniSparkline,
  TierBadge,
} from "../components/QuotaWidgets";
import type {
  AppSnapshot,
  IndividualHost,
  QuotaDisplayWindow,
  SubscriptionTier,
  TargetHost,
  ToastEvent,
} from "../types";
import {
  compactMenuBarEmail,
  formatCompactNumber,
  formatQuotaPercent,
  getAccountTier,
  getPoolPercent,
  getRestrictionBadge,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  isAccountRestricted,
  sortAccounts,
  WINDOW_LABELS,
} from "../utils/format";

type TopPanelTab = "switch" | "telemetry";

function TrayTierTag({ tier }: { tier: SubscriptionTier }) {
  if (tier === "FREE") return null;
  const label = tier === "ENTERPRISE" ? "ENT" : tier;
  const style =
    tier === "ULTRA"
      ? "bg-[#ff2d55]/12 text-[#c81038] dark:bg-[#ff375f]/20 dark:text-[#ff6482]"
      : tier === "ENTERPRISE"
        ? "bg-[#30b0c7]/14 text-[#116f82] dark:bg-[#40cbe0]/20 dark:text-[#66d9eb]"
        : "bg-[#007aff]/12 text-[#0066cc] dark:bg-[#0a84ff]/20 dark:text-[#66b2ff]";

  return (
    <span
      className={`shrink-0 rounded-full px-1.5 py-[1px] text-[11px] font-semibold leading-[14px] ${style}`}
    >
      {label}
    </span>
  );
}

function TrayMiniMeter({
  pool,
  percent,
}: {
  pool: "gemini" | "claude";
  percent?: number;
}) {
  const isCritical = percent != null && percent < 15;
  const isWarning = percent != null && percent >= 15 && percent < 35;

  const poolTagColor =
    pool === "gemini" ? "var(--accent-gemini)" : "var(--accent-claude)";
  const valueColor = isCritical
    ? "var(--accent-danger)"
    : isWarning
      ? "var(--accent-warning)"
      : "var(--text-primary)";
  const barColor = isCritical
    ? "var(--accent-danger)"
    : isWarning
      ? "var(--accent-warning-bar)"
      : pool === "gemini"
        ? "var(--accent-gemini-bar)"
        : "var(--accent-claude-bar)";

  return (
    <div className="w-[54px] shrink-0">
      <div className="apple-numeric flex items-baseline justify-between text-[11px] leading-none">
        <span className="font-semibold" style={{ color: poolTagColor }}>
          {pool === "gemini" ? "G" : "C"}
        </span>
        <span className="font-semibold" style={{ color: valueColor }}>
          {formatQuotaPercent(percent)}
        </span>
      </div>
      <div className="mt-1 h-[3.5px] w-full overflow-hidden rounded-full bg-black/[0.07] dark:bg-white/[0.11]">
        <div
          className="h-full rounded-full transition-all duration-300"
          style={{
            width: `${Math.min(Math.max(percent ?? 0, 0), 100)}%`,
            backgroundColor: barColor,
          }}
        />
      </div>
    </div>
  );
}

export function TrayPanelView({
  snap,
  toasts = [],
}: {
  snap: AppSnapshot;
  toasts?: ToastEvent[];
}) {
  const [topTab, setTopTab] = useState<TopPanelTab>("switch");
  const [targetHost, setTargetHost] = useState<TargetHost>("all");
  const [searchOpen, setSearchOpen] = useState(false);
  const [query, setQuery] = useState("");
  const masked = snap.config.mask_account_info;
  const winMode = snap.config.quota_display_window;

  const installedMap = useMemo(() => {
    const map: Record<IndividualHost, boolean> = {
      app: false,
      ide: false,
      plugin: false,
      agy: false,
    };
    for (const h of snap.hostStatuses) {
      map[h.host as IndividualHost] = h.installed;
    }
    return map;
  }, [snap.hostStatuses]);

  const activeAccount = useMemo(() => {
    if (targetHost !== "all") {
      const h = snap.hostStatuses.find((s) => s.host === targetHost);
      if (h) {
        return (
          snap.accounts.find(
            (a) =>
              a.id === h.matched_account_id ||
              (h.active_email && a.email.toLowerCase() === h.active_email.toLowerCase()),
          ) ?? null
        );
      }
    }
    for (const h of snap.hostStatuses) {
      const matched = snap.accounts.find(
        (a) =>
          a.id === h.matched_account_id ||
          (h.active_email && a.email.toLowerCase() === h.active_email.toLowerCase()),
      );
      if (matched) return matched;
    }
    return snap.accounts[0] ?? null;
  }, [snap.accounts, snap.hostStatuses, targetHost]);

  const sortedHealthy = useMemo(
    () =>
      sortAccounts(
        snap.accounts.filter((a) => !isAccountRestricted(a)),
        "quota-desc",
        snap.config.default_pool_preference,
      ),
    [snap.accounts, snap.config.default_pool_preference],
  );

  const restrictedAccounts = useMemo(
    () => snap.accounts.filter((a) => isAccountRestricted(a)),
    [snap.accounts],
  );

  const filteredHealthy = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return sortedHealthy;
    return sortedHealthy.filter(
      (a) =>
        a.email.toLowerCase().includes(q) ||
        (a.name ?? "").toLowerCase().includes(q) ||
        a.tags.some((t) => t.toLowerCase().includes(q)),
    );
  }, [sortedHealthy, query]);

  const recommendedId = snap.recommendation?.account.id ?? null;

  const cycleQuotaWindow = () => {
    const order: QuotaDisplayWindow[] = ["5h", "7d", "bottleneck"];
    const next = order[(order.indexOf(winMode) + 1) % order.length];
    api.updateConfig({ ...snap.config, quota_display_window: next }).catch(() => {});
  };

  const todayTokens =
    snap.todayTelemetry.total_input_tokens +
    snap.todayTelemetry.total_output_tokens +
    snap.todayTelemetry.total_cache_tokens;

  return (
    <div className="flex h-screen w-screen flex-col p-2">
      <div className="glass-pill flex flex-1 flex-col overflow-hidden rounded-[18px]">
        {/* Level-1 Apple Segmented Navigation */}
        <div className="flex items-center justify-between gap-2 border-b border-[var(--border-hairline)] px-3 py-2.5">
          <div className="apple-segmented flex flex-1 items-center text-[12px] font-medium">
            <button
              type="button"
              onClick={() => setTopTab("switch")}
              className={`flex-1 rounded-[7px] py-1 transition ${
                topTab === "switch"
                  ? "apple-segmented-active font-semibold"
                  : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
              }`}
            >
              一键切号
            </button>
            <button
              type="button"
              onClick={() => setTopTab("telemetry")}
              className={`flex-1 rounded-[7px] py-1 transition ${
                topTab === "telemetry"
                  ? "apple-segmented-active font-semibold"
                  : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
              }`}
            >
              今日遥测
            </button>
          </div>
          <button
            type="button"
            aria-label="隐私打码"
            onClick={() => api.togglePrivacyMask()}
            className="rounded-full p-1.5 text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
          >
            {masked ? <EyeOff className="h-3.5 w-3.5" /> : <Eye className="h-3.5 w-3.5" />}
          </button>
        </div>

        {/* Low quota inline banner */}
        {snap.activeLowQuotaAlert && (
          <div className="flex items-center justify-between gap-2 border-b border-[#ff9500]/25 bg-[#ff9500]/10 px-3.5 py-2 text-[11.5px]">
            <div
              className="flex items-center gap-1.5 font-semibold"
              style={{ color: "var(--accent-warning)" }}
            >
              <AlertTriangle className="h-3.5 w-3.5" />
              <span>5h 低配额预警</span>
              {snap.lowQuotaCountdownRemaining != null && (
                <span className="apple-numeric">({snap.lowQuotaCountdownRemaining}s)</span>
              )}
            </div>
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                onClick={() => api.dismissLowQuotaAlert()}
                className="rounded-full px-2 py-0.5 hover:bg-[var(--bg-hover)]"
              >
                忽略
              </button>
              <button
                type="button"
                onClick={() => api.confirmLowQuotaSwitch()}
                className="btn-primary inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[11px] font-semibold"
              >
                <Zap className="h-3 w-3" />
                <span>热切</span>
              </button>
            </div>
          </div>
        )}

        {topTab === "telemetry" ? (
          <div className="flex flex-1 flex-col gap-4 p-4">
            <div className="rounded-[12px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] p-3.5">
              <div className="text-[11.5px] font-medium text-[var(--text-muted)]">今日 Token 吞吐</div>
              <div className="apple-numeric mt-1 flex items-baseline justify-between">
                <span className="text-[24px] font-semibold text-[var(--text-primary)]">
                  {formatCompactNumber(todayTokens)}
                </span>
                <span className="text-[12.5px] font-semibold text-[var(--text-secondary)]">
                  {snap.todayTelemetry.avg_tps.toFixed(1)} tok/s
                </span>
              </div>
              <div className="mt-3">
                <MiniSparkline
                  values={snap.todayTelemetry.hourly_buckets.map((b) => b.total_tokens)}
                  width={324}
                  height={62}
                />
              </div>
            </div>

            <div className="space-y-1">
              <div className="px-1 text-[11.5px] font-semibold text-[var(--text-secondary)]">
                今日主力模型
              </div>
              <div className="divide-y divide-[var(--border-hairline)] rounded-[12px] border border-[var(--border-hairline)] bg-[var(--bg-surface)] px-3">
                {snap.todayTelemetry.models.slice(0, 5).map((m) => (
                  <div
                    key={m.model}
                    className="apple-numeric flex items-center justify-between py-2 text-[12px]"
                  >
                    <span className="truncate font-medium">{m.model}</span>
                    <span className="font-medium text-[var(--text-secondary)]">
                      {formatCompactNumber(m.input_tokens + m.output_tokens + m.cache_tokens)}
                    </span>
                  </div>
                ))}
              </div>
            </div>
          </div>
        ) : (
          <div className="flex min-h-0 flex-1 flex-col">
            {/* Level-2 Compact Host Scope Pills */}
            <div className="flex items-center gap-1 border-b border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1.5 text-[11.5px]">
              <button
                type="button"
                onClick={() => setTargetHost("all")}
                className={`rounded-full px-2.5 py-1 font-medium transition ${
                  targetHost === "all"
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                全部宿主
              </button>
              {INDIVIDUAL_HOSTS.map((h) => {
                const installed = installedMap[h];
                const active = targetHost === h;
                return (
                  <button
                    key={h}
                    type="button"
                    disabled={!installed}
                    onClick={() => setTargetHost(h)}
                    title={installed ? `仅切换 ${HOST_LABELS[h].short}` : `${HOST_LABELS[h].short} 未安装`}
                    className={`inline-flex flex-1 items-center justify-center gap-1 rounded-full py-1 font-medium transition ${
                      active
                        ? "apple-segmented-active font-semibold"
                        : installed
                          ? "text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                          : "cursor-not-allowed text-[var(--text-muted)]"
                    }`}
                  >
                    <HostAvatar host={h} size={12} dimmed={!installed} />
                    <span>{HOST_LABELS[h].short}</span>
                  </button>
                );
              })}
            </div>

            {/* Active Account Hero + Compact Separated Apple Dual-Pool Modules */}
            <div className="border-b border-[var(--border-hairline)] px-3.5 py-2.5">
              <div className="flex items-center justify-between gap-2">
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <span className="truncate text-[13.5px] font-semibold tracking-[-0.015em] text-[var(--text-primary)]">
                      {activeAccount
                        ? compactMenuBarEmail(activeAccount.email, masked)
                        : "未绑定账号"}
                    </span>
                    {activeAccount && <TierBadge tier={getAccountTier(activeAccount)} />}
                  </div>
                  <div className="mt-0.5 text-[11px] text-[var(--text-muted)]">
                    目标：{targetHost === "all" ? "全部已安装宿主" : HOST_LABELS[targetHost].full}
                  </div>
                </div>
                <button
                  type="button"
                  disabled={snap.switchingHost != null || sortedHealthy.length === 0}
                  onClick={() => api.smartSwitch(targetHost).catch(() => {})}
                  className="btn-primary inline-flex shrink-0 items-center gap-1 rounded-full px-3 py-1.5 text-[11.5px] font-semibold disabled:opacity-45"
                >
                  <Zap className="h-3.5 w-3.5" />
                  <span>{snap.switchingHost != null ? "热切中…" : "智能热切"}</span>
                </button>
              </div>

              {activeAccount && (
                <div className="mt-2 grid grid-cols-2 gap-2">
                  <DualPoolTrack
                    pool="gemini"
                    quota={activeAccount.quota}
                    windowMode={winMode}
                    detailed
                    compact
                  />
                  <DualPoolTrack
                    pool="claude"
                    quota={activeAccount.quota}
                    windowMode={winMode}
                    detailed
                    compact
                  />
                </div>
              )}
            </div>

            {/* Account List Sub-Header */}
            <div className="flex items-center justify-between gap-2 px-3.5 pb-1 pt-2">
              {searchOpen ? (
                <div className="relative flex flex-1 items-center">
                  <Search className="pointer-events-none absolute left-2.5 h-3 w-3 text-[var(--text-muted)]" />
                  <input
                    type="text"
                    value={query}
                    onChange={(e) => setQuery(e.target.value)}
                    placeholder="搜索账号邮箱…"
                    autoFocus
                    className="w-full rounded-full border border-transparent bg-[var(--bg-surface-subtle)] py-1 pl-7 pr-6 text-[11.5px] outline-none focus:border-[var(--apple-accent)]/45 focus:bg-[var(--bg-surface)]"
                  />
                  <button
                    type="button"
                    aria-label="关闭筛选"
                    onClick={() => {
                      setQuery("");
                      setSearchOpen(false);
                    }}
                    className="absolute right-2 rounded-full p-0.5 text-[var(--text-muted)] hover:text-[var(--text-primary)]"
                  >
                    <X className="h-3 w-3" />
                  </button>
                </div>
              ) : (
                <>
                  <div className="flex items-center gap-1.5 text-[11.5px]">
                    <span className="font-semibold text-[var(--text-secondary)]">切换账号</span>
                    <span className="apple-numeric text-[11px] text-[var(--text-muted)]">
                      {sortedHealthy.length} 可用
                    </span>
                  </div>
                  <div className="flex items-center gap-1">
                    {sortedHealthy.length >= 6 && (
                      <button
                        type="button"
                        aria-label="筛选账号"
                        onClick={() => setSearchOpen(true)}
                        className="rounded-full p-1 text-[var(--text-muted)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                      >
                        <Search className="h-3 w-3" />
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={cycleQuotaWindow}
                      title="点击切换显示周期（5h / 7d / 最低）"
                      className="apple-numeric rounded-full bg-[var(--bg-surface-subtle)] px-2 py-[1px] text-[11px] font-medium text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                    >
                      {WINDOW_LABELS[winMode].tag}
                    </button>
                  </div>
                </>
              )}
            </div>

            {/* Authentic Apple Inset-Row Quick-Switch Account List with soft bottom scroll fade */}
            <div className="relative flex min-h-0 flex-1 flex-col">
            <div className="thin-scrollbar min-h-0 flex-1 space-y-0.5 overflow-y-auto px-2 pb-4 pt-0.5">
              {filteredHealthy.length === 0 ? (
                <div className="py-8 text-center text-[12px] text-[var(--text-muted)]">
                  未找到匹配的可用账号
                </div>
              ) : (
                filteredHealthy.map((acc) => {
                  const isCurrent = activeAccount?.id === acc.id;
                  const isRecommended = !isCurrent && acc.id === recommendedId;
                  const g = getPoolPercent(acc.quota, "gemini", winMode);
                  const c = getPoolPercent(acc.quota, "claude", winMode);
                  const compactTitle = compactMenuBarEmail(acc.email, masked);
                  const initial = masked
                    ? "•"
                    : (acc.email.trim()[0] || "A").toUpperCase();

                  return (
                    <button
                      key={acc.id}
                      type="button"
                      disabled={snap.switchingHost != null}
                      onClick={() => api.switchAccount(acc.id, targetHost).catch(() => {})}
                      className={`group flex w-full items-center justify-between gap-2.5 rounded-[10px] px-2.5 py-[6px] text-left transition ${
                        isCurrent
                          ? "bg-[var(--bg-selected)]"
                          : "hover:bg-[var(--bg-hover)] active:scale-[0.99]"
                      }`}
                    >
                      {/* Left: Apple Blue active check tile or neutral monogram + compact email + tier */}
                      <div className="flex min-w-0 flex-1 items-center gap-2">
                        <span
                          className={`flex h-6 w-6 shrink-0 items-center justify-center rounded-[7px] text-[11px] font-semibold ${
                            isCurrent
                              ? "bg-[#007aff] text-white shadow-2xs dark:bg-[#0a84ff]"
                              : "bg-[var(--bg-surface-subtle)] text-[var(--text-secondary)] group-hover:text-[var(--text-primary)]"
                          }`}
                        >
                          {isCurrent ? (
                            <Check className="h-3.5 w-3.5" strokeWidth={2.6} />
                          ) : (
                            initial
                          )}
                        </span>

                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-1.5">
                            <span
                              className={`truncate text-[12.5px] leading-tight ${
                                isCurrent
                                  ? "font-semibold text-[var(--apple-accent-text)]"
                                  : "font-medium text-[var(--text-primary)]"
                              }`}
                            >
                              {compactTitle}
                            </span>
                            <TrayTierTag tier={getAccountTier(acc)} />
                            {isRecommended && (
                              <span
                                className="shrink-0 rounded-full bg-[#34c759]/14 px-1.5 py-[1px] text-[11px] font-semibold leading-[14px]"
                                style={{ color: "var(--accent-healthy)" }}
                              >
                                推荐
                              </span>
                            )}
                          </div>
                        </div>
                      </div>

                      {/* Right: dual aligned 54px precision mini gauges */}
                      <div className="flex shrink-0 items-center gap-2.5">
                        <TrayMiniMeter pool="gemini" percent={g} />
                        <TrayMiniMeter pool="claude" percent={c} />
                      </div>
                    </button>
                  );
                })
              )}

              {!query.trim() && restrictedAccounts.length > 0 && (
                <div className="pt-1.5">
                  <div className="px-2.5 pb-1 text-[11px] font-semibold text-[var(--text-muted)]">
                    已隔离（{restrictedAccounts.length}）
                  </div>
                  {restrictedAccounts.map((acc) => {
                    const reason = getRestrictionBadge(acc) ?? "受限";
                    return (
                      <div
                        key={acc.id}
                        className="flex items-center justify-between gap-2 rounded-[10px] px-2.5 py-1.5 text-[12px] text-[var(--text-muted)]"
                      >
                        <div className="flex min-w-0 items-center gap-2">
                          <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-[7px] bg-[#ff3b30]/10 text-[#d70015] dark:text-[#ff6961]">
                            <Ban className="h-3 w-3" />
                          </span>
                          <span className="truncate">{compactMenuBarEmail(acc.email, masked)}</span>
                        </div>
                        <span
                          className="shrink-0 rounded-full bg-[#ff3b30]/12 px-2 py-[1px] text-[11px] font-medium"
                          style={{ color: "var(--accent-danger)" }}
                        >
                          {reason}
                        </span>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
            <div
              className="pointer-events-none absolute inset-x-0 bottom-0 h-4"
              style={{
                background:
                  "linear-gradient(to bottom, transparent, var(--bg-glass))",
              }}
            />
            </div>

            {/* Compact 4-Host Live Status Strip */}
            <div className="grid grid-cols-4 gap-1 border-t border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1.5 text-[11px]">
              {INDIVIDUAL_HOSTS.map((h) => {
                const st = snap.hostStatuses.find((s) => s.host === h);
                return (
                  <div
                    key={h}
                    className={`flex items-center justify-center gap-1 rounded-[6px] py-0.5 ${
                      st?.installed ? "text-[var(--text-secondary)]" : "text-[var(--text-muted)]"
                    }`}
                  >
                    <span
                      className={`h-[6px] w-[6px] rounded-full ${
                        st?.running
                          ? "bg-[#34c759]"
                          : st?.installed
                            ? "bg-black/25 dark:bg-white/25"
                            : "bg-black/12 dark:bg-white/14"
                      }`}
                    />
                    <span>{HOST_LABELS[h].short}</span>
                  </div>
                );
              })}
            </div>
          </div>
        )}

        {/* Compact inline toast feedback inside tray panel */}
        {toasts.length > 0 && (
          <div className="border-t border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3.5 py-1.5">
            {(() => {
              const latest = toasts[toasts.length - 1];
              return (
                <div className="flex items-center gap-2 text-[11.5px] font-medium text-[var(--text-primary)]">
                  <span
                    className={`h-2 w-2 shrink-0 rounded-full ${
                      latest.tone === "error"
                        ? "bg-[#ff3b30]"
                        : latest.tone === "warning"
                          ? "bg-[#ff9500]"
                          : latest.tone === "info"
                            ? "bg-[#007aff]"
                            : "bg-[#34c759]"
                    }`}
                  />
                  <span className="truncate">{latest.message}</span>
                </div>
              );
            })()}
          </div>
        )}

        {/* Footer */}
        <div className="flex items-center justify-between border-t border-[var(--border-hairline)] px-4 py-2 text-[12px]">
          <button
            type="button"
            disabled={snap.isRefreshingAll}
            onClick={() => api.refreshAllQuotas(false)}
            className="inline-flex items-center gap-1.5 text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${snap.isRefreshingAll ? "animate-spin" : ""}`} />
            <span>刷新配额</span>
          </button>
          <button
            type="button"
            onClick={() => api.openMainWindow()}
            className="inline-flex items-center gap-1 font-medium text-[var(--apple-accent-text)] hover:underline"
          >
            <span>打开主窗口</span>
            <ExternalLink className="h-3.5 w-3.5" />
          </button>
        </div>
      </div>
    </div>
  );
}

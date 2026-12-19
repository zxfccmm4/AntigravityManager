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
      ? "bg-[#ff2d55]/12 text-[#a80c2f] dark:bg-[#ff375f]/20 dark:text-[#ff809a]"
      : tier === "ENTERPRISE"
        ? "bg-[#30b0c7]/14 text-[#116f82] dark:bg-[#40cbe0]/20 dark:text-[#66d9eb]"
        : "bg-[#007aff]/12 text-[#0052a8] dark:bg-[#0a84ff]/20 dark:text-[#66b2ff]";

  return (
    <span
      className={`shrink-0 rounded-full px-1.5 py-[1px] text-[11px] font-medium leading-[14px] ${style}`}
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
        <span className="font-medium" style={{ color: poolTagColor }}>
          {pool === "gemini" ? "G" : "C"}
        </span>
        <span className="font-medium" style={{ color: valueColor }}>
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

function TrayTelemetryBars({
  buckets,
}: {
  buckets: AppSnapshot["todayTelemetry"]["hourly_buckets"];
}) {
  const [hoverIdx, setHoverIdx] = useState<number | null>(null);
  const maxVal = Math.max(1, ...buckets.map((b) => b.total_tokens));
  const peakIdx = buckets.reduce(
    (best, b, i) => (b.total_tokens > (buckets[best]?.total_tokens ?? -1) ? i : best),
    0,
  );
  const activeBucket = hoverIdx != null ? buckets[hoverIdx] : null;

  return (
    <div>
      <div className="mb-1 flex h-[15px] items-center justify-between text-[11px] text-[var(--text-muted)]">
        <span>24 小时活跃分布</span>
        {activeBucket ? (
          <span className="apple-numeric font-medium text-[var(--text-primary)]">
            {String(activeBucket.hour).padStart(2, "0")}:00 ·{" "}
            {formatCompactNumber(activeBucket.total_tokens)} · {activeBucket.turns} 回合
          </span>
        ) : buckets[peakIdx]?.total_tokens > 0 ? (
          <span className="apple-numeric">
            峰值 {String(buckets[peakIdx].hour).padStart(2, "0")}:00 ·{" "}
            {formatCompactNumber(buckets[peakIdx].total_tokens)}
          </span>
        ) : null}
      </div>
      <div
        className="flex h-[46px] items-end gap-[3px] border-b border-[var(--border-hairline)] pb-1"
        onMouseLeave={() => setHoverIdx(null)}
      >
        {buckets.map((b, i) => {
          const ratio = b.total_tokens / maxVal;
          const hasData = b.total_tokens > 0;
          const isPeak = hasData && i === peakIdx;
          const isHovered = hoverIdx === i;
          return (
            <button
              key={b.hour}
              type="button"
              tabIndex={-1}
              aria-label={`${b.hour} 点 ${formatCompactNumber(b.total_tokens)}`}
              onMouseEnter={() => setHoverIdx(i)}
              className="group flex h-full flex-1 cursor-default flex-col items-center justify-end outline-none"
            >
              <span
                className="w-full rounded-[2.5px] transition-all duration-150"
                style={{
                  height: hasData ? `${Math.max(ratio * 100, 9)}%` : "3px",
                  backgroundColor: !hasData
                    ? "rgba(142,142,147,0.22)"
                    : isHovered || isPeak
                      ? "var(--apple-accent)"
                      : "rgba(0,122,255,0.42)",
                }}
              />
            </button>
          );
        })}
      </div>
      <div className="apple-numeric mt-1 flex items-center justify-between text-[11px] leading-none text-[var(--text-muted)]">
        <span>00:00</span>
        <span>06:00</span>
        <span>12:00</span>
        <span>18:00</span>
        <span>23:00</span>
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
  const cacheDenom = snap.todayTelemetry.total_input_tokens + snap.todayTelemetry.total_cache_tokens;
  const todayCacheRate = cacheDenom > 0 ? (snap.todayTelemetry.total_cache_tokens / cacheDenom) * 100 : 0;
  const todayToolCalls = snap.todayTelemetry.tools.reduce((sum, t) => sum + t.calls, 0);
  const todayToolErrors = snap.todayTelemetry.tools.reduce((sum, t) => sum + t.errors, 0);
  const topModelTokens = Math.max(
    1,
    ...snap.todayTelemetry.models.map((m) => m.input_tokens + m.output_tokens + m.cache_tokens),
  );
  const breakdownTotal = Math.max(
    1,
    snap.todayTelemetry.total_cache_tokens +
      snap.todayTelemetry.total_input_tokens +
      snap.todayTelemetry.total_output_tokens +
      snap.todayTelemetry.total_thinking_tokens,
  );
  const ttftLabel =
    snap.todayTelemetry.avg_ttft_ms > 0
      ? snap.todayTelemetry.avg_ttft_ms >= 1000
        ? `${(snap.todayTelemetry.avg_ttft_ms / 1000).toFixed(1)}s`
        : `${Math.round(snap.todayTelemetry.avg_ttft_ms)}ms`
      : null;

  return (
    <div className="flex h-screen w-screen flex-col">
      <div className="tray-shell flex flex-1 flex-col overflow-hidden rounded-[10px]">
        {/* Level-1 Apple Segmented Navigation */}
        <div className="flex items-center justify-between gap-2 border-b border-[var(--border-hairline)] bg-[var(--bg-surface)]/80 px-3 py-2.5 dark:bg-white/[0.02]">
          <div
            role="tablist"
            aria-label="菜单栏面板视图"
            className="apple-segmented flex flex-1 items-center text-[12px] font-medium"
          >
            <button
              type="button"
              role="tab"
              aria-selected={topTab === "switch"}
              onClick={() => setTopTab("switch")}
              className={`flex-1 cursor-pointer rounded-[7px] py-1 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
                topTab === "switch"
                  ? "apple-segmented-active font-semibold"
                  : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
              }`}
            >
              一键切号
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={topTab === "telemetry"}
              onClick={() => setTopTab("telemetry")}
              className={`flex-1 cursor-pointer rounded-[7px] py-1 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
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
            title={masked ? "关闭全局隐私打码" : "开启全局隐私打码"}
            onClick={() => api.togglePrivacyMask()}
            className={`cursor-pointer rounded-full p-1.5 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
              masked
                ? "bg-[var(--bg-selected)] text-[var(--apple-accent-text)]"
                : "text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
            }`}
          >
            {masked ? <EyeOff className="h-3.5 w-3.5" /> : <Eye className="h-3.5 w-3.5" />}
          </button>
        </div>

        {/* Low quota inline banner */}
        {snap.activeLowQuotaAlert && (
          <div className="flex items-center justify-between gap-2 border-b border-[#ff9500]/25 bg-[#ff9500]/10 px-3.5 py-2 text-[11.5px]">
            <div
              className="flex min-w-0 items-center gap-1.5 font-semibold"
              style={{ color: "var(--accent-warning)" }}
            >
              <AlertTriangle className="h-3.5 w-3.5 shrink-0" />
              <span className="truncate">5h 低配额预警</span>
              {snap.lowQuotaCountdownRemaining != null && (
                <span className="apple-numeric shrink-0">
                  （{snap.lowQuotaCountdownRemaining} 秒）
                </span>
              )}
            </div>
            <div className="flex shrink-0 items-center gap-1.5">
              <button
                type="button"
                onClick={() => api.dismissLowQuotaAlert()}
                className="cursor-pointer rounded-full px-2 py-0.5 font-medium text-[var(--text-primary)] outline-none transition hover:bg-[var(--bg-hover)] focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
              >
                忽略
              </button>
              <button
                type="button"
                onClick={() => api.confirmLowQuotaSwitch()}
                className="btn-primary inline-flex cursor-pointer items-center gap-1 rounded-full px-2.5 py-0.5 text-[11px] font-semibold outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
              >
                <Zap className="h-3 w-3" />
                <span>热切</span>
              </button>
            </div>
          </div>
        )}

        {topTab === "telemetry" ? (
          <div className="thin-scrollbar flex min-h-0 flex-1 flex-col gap-2 overflow-y-auto p-2.5">
            {/* Hero Throughput + 24h Histogram + Token Composition Card */}
            <div className="surface-card rounded-[13px] px-3 py-2.5">
              <div className="flex items-center justify-between gap-2">
                <span className="text-[11.5px] font-medium text-[var(--text-secondary)]">
                  今日 Token 吞吐
                </span>
                {ttftLabel && (
                  <span className="apple-numeric rounded-full bg-[var(--bg-surface-tinted)] px-2 py-[1px] text-[11px] text-[var(--text-muted)]">
                    TTFT {ttftLabel}
                  </span>
                )}
              </div>
              <div className="apple-numeric mt-0.5 flex items-baseline justify-between gap-2">
                <span className="text-[26px] font-semibold leading-[1.1] tracking-[-0.025em] text-[var(--text-primary)]">
                  {formatCompactNumber(todayTokens)}
                </span>
                <span className="rounded-full bg-[#007aff]/10 px-2 py-[1px] text-[11px] font-semibold text-[var(--apple-accent-text)] dark:bg-[#0a84ff]/20 dark:text-[#7abaff]">
                  {snap.todayTelemetry.avg_tps.toFixed(1)} tok/s
                </span>
              </div>

              <div className="mt-2">
                <TrayTelemetryBars buckets={snap.todayTelemetry.hourly_buckets} />
              </div>

              <div className="apple-numeric mt-2 grid grid-cols-3 divide-x divide-[var(--border-hairline)] border-t border-[var(--border-hairline)] pt-2 text-center">
                <div>
                  <div className="text-[11px] leading-tight text-[var(--text-muted)]">回合</div>
                  <div className="mt-0.5 text-[13.5px] font-semibold leading-tight text-[var(--text-primary)]">
                    {snap.todayTelemetry.total_turns}
                  </div>
                </div>
                <div>
                  <div className="text-[11px] leading-tight text-[var(--text-muted)]">缓存命中</div>
                  <div className="mt-0.5 text-[13.5px] font-semibold leading-tight text-[var(--text-primary)]">
                    {todayCacheRate.toFixed(1)}%
                  </div>
                </div>
                <div>
                  <div className="text-[11px] leading-tight text-[var(--text-muted)]">工具调用</div>
                  <div className="mt-0.5 text-[13.5px] font-semibold leading-tight text-[var(--text-primary)]">
                    {todayToolCalls}
                  </div>
                </div>
              </div>

              {todayTokens > 0 && (
                <div className="mt-2 border-t border-[var(--border-hairline)] pt-2">
                  <div className="mb-1 flex items-center justify-between text-[11px]">
                    <span className="font-medium text-[var(--text-secondary)]">Token 构成</span>
                    {snap.todayTelemetry.total_thinking_tokens > 0 && (
                      <span className="apple-numeric text-[var(--text-muted)]">
                        含思考 · 共 {formatCompactNumber(breakdownTotal)}
                      </span>
                    )}
                  </div>
                  <div className="flex h-[5px] w-full overflow-hidden rounded-full bg-black/[0.06] dark:bg-white/[0.09]">
                    <div
                      className="h-full bg-[#007aff] dark:bg-[#0a84ff]"
                      style={{
                        width: `${(snap.todayTelemetry.total_cache_tokens / breakdownTotal) * 100}%`,
                      }}
                    />
                    <div
                      className="h-full bg-[#30b0c7] dark:bg-[#40cbe0]"
                      style={{
                        width: `${(snap.todayTelemetry.total_input_tokens / breakdownTotal) * 100}%`,
                      }}
                    />
                    <div
                      className="h-full bg-[#af52de] dark:bg-[#bf5af2]"
                      style={{
                        width: `${(snap.todayTelemetry.total_output_tokens / breakdownTotal) * 100}%`,
                      }}
                    />
                    {snap.todayTelemetry.total_thinking_tokens > 0 && (
                      <div
                        className="h-full bg-[#ff9500] dark:bg-[#ff9f0a]"
                        style={{
                          width: `${(snap.todayTelemetry.total_thinking_tokens / breakdownTotal) * 100}%`,
                        }}
                      />
                    )}
                  </div>
                  <div className="apple-numeric mt-1.5 flex flex-wrap items-center gap-x-2.5 gap-y-0.5 text-[11px] leading-tight text-[var(--text-muted)]">
                    <span className="inline-flex items-center gap-1">
                      <span className="h-[5.5px] w-[5.5px] rounded-full bg-[#007aff] dark:bg-[#0a84ff]" />
                      缓存 {formatCompactNumber(snap.todayTelemetry.total_cache_tokens)}
                    </span>
                    <span className="inline-flex items-center gap-1">
                      <span className="h-[5.5px] w-[5.5px] rounded-full bg-[#30b0c7] dark:bg-[#40cbe0]" />
                      输入 {formatCompactNumber(snap.todayTelemetry.total_input_tokens)}
                    </span>
                    <span className="inline-flex items-center gap-1">
                      <span className="h-[5.5px] w-[5.5px] rounded-full bg-[#af52de] dark:bg-[#bf5af2]" />
                      输出 {formatCompactNumber(snap.todayTelemetry.total_output_tokens)}
                    </span>
                    {snap.todayTelemetry.total_thinking_tokens > 0 && (
                      <span className="inline-flex items-center gap-1">
                        <span className="h-[5.5px] w-[5.5px] rounded-full bg-[#ff9500] dark:bg-[#ff9f0a]" />
                        思考 {formatCompactNumber(snap.todayTelemetry.total_thinking_tokens)}
                      </span>
                    )}
                  </div>
                </div>
              )}
            </div>

            {/* Top Models + Frequent Tools Card */}
            <div className="surface-card rounded-[13px] px-3 py-2.5">
              <div className="mb-1.5 flex items-center justify-between">
                <span className="text-[11.5px] font-medium text-[var(--text-secondary)]">
                  主力模型
                </span>
                {snap.todayTelemetry.models.length > 0 && (
                  <span className="apple-numeric text-[11px] text-[var(--text-muted)]">
                    {snap.todayTelemetry.models.length} 个模型
                  </span>
                )}
              </div>
              {snap.todayTelemetry.models.length > 0 ? (
                <div className="space-y-1.5">
                  {snap.todayTelemetry.models.slice(0, 3).map((m) => {
                    const total = m.input_tokens + m.output_tokens + m.cache_tokens;
                    const barPct = Math.max((total / topModelTokens) * 100, 3);
                    const sharePct = todayTokens > 0 ? (total / todayTokens) * 100 : 0;
                    return (
                      <div key={m.model} title={`${m.turns} 回合 · ${m.avg_tps.toFixed(1)} tok/s`}>
                        <div className="apple-numeric flex items-center justify-between gap-2 text-[11.5px] leading-tight">
                          <span className="truncate font-medium text-[var(--text-primary)]">
                            {m.model}
                          </span>
                          <span className="flex shrink-0 items-baseline gap-1.5">
                            <span className="text-[11px] text-[var(--text-muted)]">
                              {sharePct.toFixed(0)}%
                            </span>
                            <span className="font-semibold text-[var(--text-primary)]">
                              {formatCompactNumber(total)}
                            </span>
                          </span>
                        </div>
                        <div className="mt-0.5 h-[3.5px] w-full overflow-hidden rounded-full bg-black/[0.06] dark:bg-white/[0.09]">
                          <div
                            className="h-full rounded-full bg-[#007aff] dark:bg-[#0a84ff]"
                            style={{ width: `${barPct}%` }}
                          />
                        </div>
                      </div>
                    );
                  })}
                </div>
              ) : (
                <div className="py-3 text-center text-[12px] text-[var(--text-muted)]">
                  今日暂无模型调用记录
                </div>
              )}

              {snap.todayTelemetry.tools.length > 0 && (
                <div className="mt-2 border-t border-[var(--border-hairline)] pt-2">
                  <div className="mb-1.5 flex items-center justify-between">
                    <span className="text-[11.5px] font-medium text-[var(--text-secondary)]">
                      高频工具
                    </span>
                    {todayToolErrors > 0 && (
                      <span
                        className="apple-numeric rounded-full bg-[#ff3b30]/12 px-2 py-[1px] text-[11px] font-medium"
                        style={{ color: "var(--accent-danger)" }}
                      >
                        失败 {todayToolErrors}
                      </span>
                    )}
                  </div>
                  <div className="grid grid-cols-2 gap-1.5">
                    {snap.todayTelemetry.tools.slice(0, 4).map((tool) => (
                      <div
                        key={tool.name}
                        className="apple-numeric flex items-center justify-between gap-2 rounded-[7px] bg-[var(--bg-surface-tinted)] px-2 py-1 text-[11px] leading-tight"
                      >
                        <span className="truncate text-[var(--text-secondary)]">{tool.name}</span>
                        <span className="shrink-0 font-semibold text-[var(--text-primary)]">
                          {tool.calls}
                        </span>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          </div>
        ) : (
          <div className="flex min-h-0 flex-1 flex-col">
            {/* Level-2 Compact Host Scope Pills */}
            <div className="flex items-center gap-1 border-b border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1.5 text-[11.5px]">
              <button
                type="button"
                aria-pressed={targetHost === "all"}
                onClick={() => setTargetHost("all")}
                className={`cursor-pointer rounded-full px-2.5 py-1 font-medium outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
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
                    aria-pressed={active}
                    disabled={!installed}
                    onClick={() => setTargetHost(h)}
                    title={installed ? `仅切换 ${HOST_LABELS[h].short}` : `${HOST_LABELS[h].short} 未检测`}
                    className={`inline-flex flex-1 items-center justify-center gap-1 rounded-full py-1 font-medium outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
                      active
                        ? "apple-segmented-active cursor-pointer font-semibold"
                        : installed
                          ? "cursor-pointer text-[var(--text-secondary)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                          : "cursor-not-allowed text-[var(--text-muted)] opacity-60"
                    }`}
                  >
                    <HostAvatar host={h} size={12} dimmed={!installed} />
                    <span>{HOST_LABELS[h].short}</span>
                  </button>
                );
              })}
            </div>

            {/* Active Account Hero + Compact Separated Apple Dual-Pool Modules */}
            <div className="mx-3 mt-2.5">
              <div className="surface-card rounded-[12px] p-3">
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
                    className="btn-primary inline-flex shrink-0 cursor-pointer items-center gap-1 rounded-full px-3 py-1.5 text-[11.5px] font-semibold outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 disabled:cursor-not-allowed disabled:opacity-45"
                  >
                    <Zap className="h-3.5 w-3.5" />
                    <span>{snap.switchingHost != null ? "热切中…" : "智能热切"}</span>
                  </button>
                </div>

                {activeAccount && (
                  <div className="mt-2.5 grid grid-cols-2 gap-2">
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
            </div>

            {/* Account List Sub-Header */}
            <div className="flex items-center justify-between gap-2 px-3.5 pb-1 pt-2">
              {searchOpen ? (
                <div className="relative flex flex-1 items-center">
                  <Search className="pointer-events-none absolute left-2.5 h-3 w-3 text-[var(--text-muted)]" />
                  <input
                    type="text"
                    aria-label="搜索账号邮箱"
                    value={query}
                    onChange={(e) => setQuery(e.target.value)}
                    placeholder="搜索账号邮箱…"
                    autoFocus
                    className="w-full rounded-full border border-[var(--border-hairline)] bg-[var(--bg-surface)] py-1 pl-7 pr-6 text-[11.5px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none transition focus:border-[var(--apple-accent)] focus:ring-2 focus:ring-[var(--apple-accent)]/20"
                  />
                  <button
                    type="button"
                    aria-label="关闭筛选"
                    onClick={() => {
                      setQuery("");
                      setSearchOpen(false);
                    }}
                    className="absolute right-2 cursor-pointer rounded-full p-0.5 text-[var(--text-muted)] outline-none transition hover:text-[var(--text-primary)] focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
                  >
                    <X className="h-3 w-3" />
                  </button>
                </div>
              ) : (
                <>
                  <div className="flex items-center gap-1.5 text-[11.5px]">
                    <span className="font-medium text-[var(--text-secondary)]">切换账号</span>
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
                        className="cursor-pointer rounded-full p-1 text-[var(--text-muted)] outline-none transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)] focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
                      >
                        <Search className="h-3 w-3" />
                      </button>
                    )}
                    <button
                      type="button"
                      aria-label="切换配额显示窗口"
                      onClick={cycleQuotaWindow}
                      title="点击切换显示周期（5h / 7d / 最低）"
                      className="apple-numeric cursor-pointer rounded-full bg-[var(--bg-surface-subtle)] px-2 py-[1px] text-[11px] font-medium text-[var(--text-secondary)] outline-none transition hover:text-[var(--text-primary)] focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
                    >
                      {WINDOW_LABELS[winMode].tag}
                    </button>
                  </div>
                </>
              )}
            </div>

            {/* Authentic Apple Inset-Row Quick-Switch Account List with soft bottom scroll fade */}
            <div className="relative flex min-h-0 flex-1 flex-col">
            <div className="thin-scrollbar min-h-0 flex-1 space-y-0.5 overflow-y-auto px-2 pb-5 pt-0.5">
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
                      className={`group flex w-full cursor-pointer items-center justify-between gap-2.5 rounded-[10px] px-2.5 py-[5px] text-left outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 disabled:cursor-not-allowed ${
                        isCurrent
                          ? "bg-[var(--bg-selected)]"
                          : "hover:bg-[var(--bg-hover)] active:scale-[0.99]"
                      }`}
                    >
                      {/* Left: Apple Blue active check tile or neutral monogram + compact email + tier */}
                      <div className="flex min-w-0 flex-1 items-center gap-2">
                        <span
                          className={`flex h-6 w-6 shrink-0 items-center justify-center rounded-[7px] text-[11px] font-medium ${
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
                                  ? "font-semibold text-[#0052a8] dark:text-[#7abaff]"
                                  : "font-normal text-[var(--text-primary)]"
                              }`}
                            >
                              {compactTitle}
                            </span>
                            <TrayTierTag tier={getAccountTier(acc)} />
                            {isRecommended && (
                              <span className="shrink-0 rounded-full bg-[#34c759]/12 px-1.5 py-[1px] text-[11px] font-medium leading-[14px] text-[#16652c] dark:bg-[#30d158]/18 dark:text-[#30d158]">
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
                  <div className="px-2.5 pb-1 text-[11px] font-medium text-[var(--text-muted)]">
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
                  "linear-gradient(to bottom, transparent, var(--bg-tray))",
              }}
            />
            </div>

            {/* Compact 4-Host Live Status Strip */}
            <div className="grid grid-cols-4 gap-1 border-t border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1.5 text-[11px]">
              {INDIVIDUAL_HOSTS.map((h) => {
                const st = snap.hostStatuses.find((s) => s.host === h);
                const stateLabel = st?.running ? "运行中" : st?.installed ? "已安装" : "未检测";
                return (
                  <div
                    key={h}
                    title={`${HOST_LABELS[h].short}：${stateLabel}`}
                    className={`flex items-center justify-center gap-1.5 rounded-[6px] py-0.5 ${
                      st?.installed ? "text-[var(--text-secondary)]" : "text-[var(--text-muted)]"
                    }`}
                  >
                    <span
                      className={`h-[6px] w-[6px] shrink-0 rounded-full ${
                        st?.running
                          ? "bg-[#34c759]"
                          : st?.installed
                            ? "bg-black/45 dark:bg-white/50"
                            : "border border-black/25 bg-transparent dark:border-white/30"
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
        <div className="flex items-center justify-between border-t border-[var(--border-hairline)] bg-[var(--bg-surface)]/80 px-4 py-2 text-[12px] dark:bg-white/[0.02]">
          <button
            type="button"
            disabled={snap.isRefreshingAll}
            onClick={() => api.refreshAllQuotas(false)}
            className="inline-flex cursor-pointer items-center gap-1.5 rounded-[6px] px-1 py-0.5 text-[var(--text-secondary)] outline-none transition hover:text-[var(--text-primary)] focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 disabled:cursor-not-allowed disabled:opacity-50"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${snap.isRefreshingAll ? "animate-spin" : ""}`} />
            <span>刷新配额</span>
          </button>
          <button
            type="button"
            onClick={() => api.openMainWindow()}
            className="inline-flex cursor-pointer items-center gap-1 rounded-[6px] px-1 py-0.5 font-medium text-[var(--apple-accent-text)] outline-none transition hover:underline focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
          >
            <span>打开主窗口</span>
            <ExternalLink className="h-3.5 w-3.5" />
          </button>
        </div>
      </div>
    </div>
  );
}

import type { IndividualHost, QuotaDisplayWindow, QuotaSummary, SubscriptionTier } from "../types";
import {
  formatQuotaPercent,
  formatResetCountdown,
  getPoolReading,
  HOST_LABELS,
} from "../utils/format";

export const HOST_ASSET_MAP: Record<IndividualHost, string> = {
  app: "/assets/host-app.png",
  ide: "/assets/host-ide.png",
  plugin: "/assets/host-acp.png",
  agy: "/assets/host-cli.png",
};

export const POOL_ASSET_MAP = {
  gemini: "/assets/pool-gemini.png",
  claude: "/assets/pool-claude.png",
} as const;

export function BrandMark({ size = 22 }: { size?: number }) {
  return (
    <img
      src="/assets/brand-mark.png"
      alt="Antigravity"
      width={size}
      height={size}
      className="shrink-0 rounded-[6px] object-contain"
    />
  );
}

export function HostAvatar({
  host,
  size = 20,
  dimmed = false,
}: {
  host: IndividualHost;
  size?: number;
  dimmed?: boolean;
}) {
  return (
    <img
      src={HOST_ASSET_MAP[host]}
      alt={HOST_LABELS[host].short}
      width={size}
      height={size}
      className={`shrink-0 rounded-[5px] object-contain transition-all duration-150 ${
        dimmed ? "opacity-55 grayscale" : "opacity-100"
      }`}
    />
  );
}

export function PoolIcon({
  pool,
  size = 15,
}: {
  pool: "gemini" | "claude";
  size?: number;
}) {
  return (
    <img
      src={POOL_ASSET_MAP[pool]}
      alt={pool}
      width={size}
      height={size}
      className="shrink-0 rounded-[4px] object-contain"
    />
  );
}

/** Apple HIG Tier Badge — Pink ULTRA, System Blue PRO, Teal ENTERPRISE */
export function TierBadge({ tier }: { tier: SubscriptionTier }) {
  const styles: Record<SubscriptionTier, string> = {
    ULTRA:
      "bg-[#ff2d55]/12 text-[#c81038] dark:bg-[#ff375f]/20 dark:text-[#ff6482]",
    PRO: "bg-[#007aff]/12 text-[#0066cc] dark:bg-[#0a84ff]/20 dark:text-[#66b2ff]",
    ENTERPRISE:
      "bg-[#30b0c7]/14 text-[#116f82] dark:bg-[#40cbe0]/20 dark:text-[#66d9eb]",
    FREE: "bg-[var(--bg-surface-subtle)] text-[var(--text-secondary)]",
  };
  return (
    <span
      className={`inline-flex items-center rounded-full px-2 py-[1px] text-[11px] font-semibold tracking-tight leading-[15px] ${styles[tier]}`}
    >
      {tier}
    </span>
  );
}

/** Apple HIG Dual-Pool Gauge Track (5h + 7d) using SF Pro Rounded numerals */
export function DualPoolTrack({
  pool,
  quota,
  windowMode,
  detailed = false,
  compact = false,
}: {
  pool: "gemini" | "claude";
  quota?: QuotaSummary | null;
  windowMode: QuotaDisplayWindow;
  detailed?: boolean;
  compact?: boolean;
}) {
  const reading = getPoolReading(quota, pool);
  const primary =
    windowMode === "5h"
      ? (reading.fiveHour ?? reading.weekly)
      : windowMode === "7d"
        ? (reading.weekly ?? reading.fiveHour)
        : reading.fiveHour != null && reading.weekly != null
          ? Math.min(reading.fiveHour, reading.weekly)
          : (reading.fiveHour ?? reading.weekly);

  const isCritical = primary != null && primary < 15;
  const isWarning = primary != null && primary >= 15 && primary < 35;

  const barColor = isCritical
    ? "var(--accent-danger)"
    : isWarning
      ? "var(--accent-warning-bar)"
      : pool === "gemini"
        ? "var(--accent-gemini-bar)"
        : "var(--accent-claude-bar)";

  const textColor = isCritical
    ? "var(--accent-danger)"
    : isWarning
      ? "var(--accent-warning)"
      : "var(--text-primary)";

  if (detailed) {
    const r5 = reading.fiveHour;
    const r7 = reading.weekly;
    const c5 = formatResetCountdown(reading.fiveHourReset);
    const c7 = formatResetCountdown(reading.weeklyReset);

    return (
      <div
        className={`rounded-[12px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] ${
          compact ? "space-y-1.5 p-2.5" : "space-y-2.5 p-3.5"
        }`}
      >
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-1.5">
            <PoolIcon pool={pool} size={compact ? 14 : 16} />
            <span
              className={`${compact ? "text-[12.5px]" : "text-[13px]"} font-semibold text-[var(--text-primary)]`}
            >
              {pool === "gemini" ? "Gemini" : "Claude"}
            </span>
          </div>
          <span
            className={`apple-numeric font-semibold ${compact ? "text-[14.5px]" : "text-[16px]"}`}
            style={{ color: textColor }}
          >
            {formatQuotaPercent(primary)}
          </span>
        </div>

        {/* 5h Window Track */}
        <div className="space-y-1">
          <div className="flex items-center justify-between text-[11px] text-[var(--text-secondary)]">
            <span>5h 窗口</span>
            <div className="apple-numeric flex items-center gap-1.5">
              {c5 && <span className="text-[var(--text-muted)]">{c5}</span>}
              <span className="font-semibold text-[var(--text-primary)]">
                {formatQuotaPercent(r5)}
              </span>
            </div>
          </div>
          <div className="h-[5px] w-full overflow-hidden rounded-full bg-black/[0.07] dark:bg-white/[0.10]">
            <div
              className="h-full rounded-full transition-all duration-500 ease-out"
              style={{
                width: `${Math.min(Math.max(r5 ?? 0, 0), 100)}%`,
                backgroundColor: barColor,
              }}
            />
          </div>
        </div>

        {/* 7d Window Track */}
        <div className="space-y-1">
          <div className="flex items-center justify-between text-[11px] text-[var(--text-secondary)]">
            <span>7d 周期</span>
            <div className="apple-numeric flex items-center gap-1.5">
              {c7 && <span className="text-[var(--text-muted)]">{c7}</span>}
              <span className="font-semibold text-[var(--text-primary)]">
                {formatQuotaPercent(r7)}
              </span>
            </div>
          </div>
          <div className="h-[3.5px] w-full overflow-hidden rounded-full bg-black/[0.06] dark:bg-white/[0.08]">
            <div
              className="h-full rounded-full opacity-75 transition-all duration-500 ease-out"
              style={{
                width: `${Math.min(Math.max(r7 ?? 0, 0), 100)}%`,
                backgroundColor:
                  pool === "gemini"
                    ? "var(--accent-gemini-bar)"
                    : "var(--accent-claude-bar)",
              }}
            />
          </div>
        </div>
      </div>
    );
  }

  const secondary = windowMode === "7d" ? reading.fiveHour : reading.weekly;
  const secTag = windowMode === "7d" ? "5h" : "7d";
  const resetStr = formatResetCountdown(
    windowMode === "7d"
      ? (reading.weeklyReset ?? reading.fiveHourReset)
      : (reading.fiveHourReset ?? reading.weeklyReset),
  );

  return (
    <div className="w-full min-w-0">
      <div className="apple-numeric flex items-baseline justify-between gap-1.5 text-[12px]">
        <span className="font-semibold" style={{ color: textColor }}>
          {formatQuotaPercent(primary)}
        </span>
        <span className="truncate text-[11px] text-[var(--text-muted)]">
          {secondary != null ? `${secTag} ${formatQuotaPercent(secondary)}` : resetStr}
        </span>
      </div>
      <div className="mt-1.5 h-[4.5px] w-full overflow-hidden rounded-full bg-black/[0.07] dark:bg-white/[0.10]">
        <div
          className="h-full rounded-full transition-all duration-500 ease-out"
          style={{
            width: `${Math.min(Math.max(primary ?? 0, 0), 100)}%`,
            backgroundColor: barColor,
          }}
        />
      </div>
    </div>
  );
}

/** Inline real macOS host relay icon button */
export function HostRelayButton({
  host,
  active,
  installed,
  disabled,
  onClick,
}: {
  host: IndividualHost;
  active: boolean;
  installed: boolean;
  disabled?: boolean;
  onClick: () => void;
}) {
  const isBlocked = disabled || !installed;
  return (
    <button
      type="button"
      disabled={isBlocked}
      onClick={(e) => {
        e.stopPropagation();
        onClick();
      }}
      aria-label={
        !installed
          ? `${HOST_LABELS[host].full} 未安装`
          : active
            ? `${HOST_LABELS[host].full} 当前已绑定`
            : `直切 ${HOST_LABELS[host].full}`
      }
      title={
        !installed
          ? `${HOST_LABELS[host].full}（未检测到安装）`
          : active
            ? `${HOST_LABELS[host].full}（当前活跃绑定）`
            : `单击直切 ${HOST_LABELS[host].full}`
      }
      className={`group relative flex h-7 w-7 items-center justify-center rounded-[8px] border transition-all duration-150 ${
        active
          ? "border-[#007aff]/35 bg-[#007aff]/10 shadow-2xs dark:border-[#0a84ff]/45 dark:bg-[#0a84ff]/16"
          : !isBlocked
            ? "border-transparent bg-transparent hover:border-[var(--border-strong)] hover:bg-[var(--bg-hover)] active:scale-95"
            : "cursor-not-allowed border-dashed border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)]"
      }`}
    >
      <HostAvatar host={host} size={17} dimmed={!active} />
      {active && (
        <span className="absolute bottom-[1px] right-[1px] h-[7px] w-[7px] rounded-full border-[1.5px] border-[var(--bg-surface)] bg-[#34c759]" />
      )}
    </button>
  );
}

export function MiniSparkline({
  values,
  width = 88,
  height = 24,
  color = "var(--apple-accent)",
}: {
  values: number[];
  width?: number;
  height?: number;
  color?: string;
}) {
  const max = Math.max(...values, 1);
  const points = values.map((v, idx) => {
    const x = values.length > 1 ? (idx / (values.length - 1)) * width : 0;
    const y = height - 2 - (v / max) * (height - 4);
    return `${x.toFixed(1)},${y.toFixed(1)}`;
  });

  return (
    <svg width={width} height={height} className="shrink-0 overflow-visible">
      <polyline
        fill="none"
        stroke={color}
        strokeWidth="1.75"
        strokeLinecap="round"
        strokeLinejoin="round"
        points={points.join(" ")}
      />
    </svg>
  );
}

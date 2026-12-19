import { type CSSProperties, type ReactNode, useEffect, useState } from "react";
import {
  AlertCircle,
  Bell,
  Check,
  CheckCircle2,
  Copy,
  FolderOpen,
  Info,
  Laptop,
  RefreshCw,
  RotateCcw,
  ShieldCheck,
  Sliders,
  Stethoscope,
  TriangleAlert,
  X,
} from "lucide-react";
import { api } from "../api";
import { BrandMark, HostAvatar } from "../components/QuotaWidgets";
import type {
  AppConfig,
  AppSnapshot,
  AppThemeMode,
  IndividualHost,
  MenuBarIconStyle,
  ModelPoolPreference,
  QuotaDisplayWindow,
  SwitchStrategy,
} from "../types";
import {
  formatBytes,
  formatQuotaPercent,
  getPoolPercent,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  maskEmail,
  POOL_LABELS,
  STRATEGY_LABELS,
  WINDOW_LABELS,
} from "../utils/format";

type SettingsTab = "general" | "monitor" | "hosts" | "doctor" | "about";

const ICON_STYLE_ROW_1: [MenuBarIconStyle, string][] = [
  ["dual-bars", "双行进度"],
  ["color-spectrum", "渐变双行"],
  ["color-pills", "彩色胶囊"],
  ["dual-percent", "双池数字"],
  ["battery-capsule", "双层电池"],
  ["segmented-blocks", "分段格条"],
];

const ICON_STYLE_ROW_2: [MenuBarIconStyle, string][] = [
  ["dual-rings", "双环仪表"],
  ["vertical-columns", "双柱电平"],
  ["dual-window-matrix", "双池矩阵"],
  ["multi-account-strip", "多号条带"],
  ["fleet-overview", "全局点阵"],
  ["ring-only", "单环瓶颈"],
  ["minimal-icon", "纯品牌标"],
];

function SettingSection({
  title,
  hint,
  action,
  children,
}: {
  title?: string;
  hint?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
}) {
  return (
    <section className="space-y-1.5">
      {(title || hint || action) && (
        <div className="flex min-h-[26px] flex-wrap items-center justify-between gap-2 px-1">
          <div className="flex items-center gap-2">
            {title && (
              <h2 className="text-[12px] font-semibold tracking-[-0.01em] text-[var(--text-secondary)]">
                {title}
              </h2>
            )}
            {hint}
          </div>
          {action}
        </div>
      )}
      <div className="surface-card divide-y divide-[var(--border-hairline)] overflow-hidden rounded-[14px]">
        {children}
      </div>
    </section>
  );
}

function SettingRow({
  title,
  description,
  disabled = false,
  compact = false,
  align = "center",
  children,
}: {
  title: ReactNode;
  description?: ReactNode;
  disabled?: boolean;
  compact?: boolean;
  align?: "center" | "start";
  children: ReactNode;
}) {
  return (
    <div
      className={`flex flex-wrap justify-between gap-x-5 gap-y-2.5 px-4 transition-opacity ${
        compact ? "py-2.5" : "py-3.5"
      } ${align === "start" ? "items-start" : "items-center"} ${disabled ? "opacity-55" : ""}`}
    >
      <div className="min-w-[200px] flex-1">
        <div className="text-[13px] font-medium text-[var(--text-primary)]">{title}</div>
        {description && (
          <div className="mt-0.5 text-[12px] leading-[1.45] text-[var(--text-muted)]">
            {description}
          </div>
        )}
      </div>
      <div className="flex shrink-0 items-center gap-2.5">{children}</div>
    </div>
  );
}

function ToggleSwitch({
  checked,
  onChange,
  label,
  disabled = false,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  label: string;
  disabled?: boolean;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={`relative inline-flex h-[22px] w-[38px] shrink-0 items-center rounded-full outline-none transition-colors duration-200 focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 focus-visible:ring-offset-2 focus-visible:ring-offset-[var(--bg-surface)] ${
        disabled ? "cursor-not-allowed opacity-50" : "cursor-pointer"
      } ${
        checked
          ? "bg-[#34c759] dark:bg-[#30d158]"
          : "bg-black/[0.15] dark:bg-white/[0.19]"
      }`}
    >
      <span
        className={`pointer-events-none inline-block h-[18px] w-[18px] rounded-full bg-white shadow-[0_1px_3px_rgba(0,0,0,0.28)] transition-transform duration-200 ${
          checked ? "translate-x-[18px]" : "translate-x-[2px]"
        }`}
      />
    </button>
  );
}

function KeyCap({ children }: { children: ReactNode }) {
  return (
    <kbd className="inline-flex min-w-[20px] items-center justify-center rounded-[5px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-1.5 py-[1px] font-mono text-[11px] font-medium leading-[1.35] text-[var(--text-secondary)] shadow-[0_1px_0_var(--border-hairline)]">
      {children}
    </kbd>
  );
}

function HostStatusBadge({ running, installed }: { running?: boolean; installed?: boolean }) {
  return (
    <span
      className={`inline-flex items-center gap-1.5 rounded-full px-2 py-[1px] text-[11px] font-medium ${
        running
          ? "bg-[#34c759]/12 text-[#1f7a34] dark:bg-[#30d158]/18 dark:text-[#30d158]"
          : installed
            ? "bg-[var(--bg-surface-tinted)] text-[var(--text-secondary)]"
            : "bg-[var(--bg-surface-tinted)] text-[var(--text-muted)]"
      }`}
    >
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
  );
}

function NumberField({
  value,
  min,
  max,
  unit,
  label,
  disabled = false,
  onCommit,
}: {
  value: number;
  min: number;
  max: number;
  unit: string;
  label: string;
  disabled?: boolean;
  onCommit: (val: number) => void;
}) {
  const [draft, setDraft] = useState(String(value));

  useEffect(() => {
    setDraft(String(value));
  }, [value]);

  const commit = (raw: string) => {
    const parsed = Number.parseInt(raw, 10);
    if (Number.isNaN(parsed)) {
      setDraft(String(value));
      return;
    }
    const clamped = Math.min(Math.max(parsed, min), max);
    setDraft(String(clamped));
    if (clamped !== value) {
      onCommit(clamped);
    }
  };

  return (
    <div className="inline-flex items-center gap-1.5">
      <input
        type="number"
        aria-label={label}
        min={min}
        max={max}
        disabled={disabled}
        value={draft}
        onChange={(e) => {
          const next = e.target.value;
          setDraft(next);
          const parsed = Number.parseInt(next, 10);
          if (!Number.isNaN(parsed) && parsed >= min && parsed <= max) {
            onCommit(parsed);
          }
        }}
        onBlur={(e) => commit(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter") {
            commit(draft);
            e.currentTarget.blur();
          }
        }}
        className="apple-numeric w-[52px] [appearance:textfield] rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2 py-1 text-center text-[12.5px] font-semibold text-[var(--text-primary)] outline-none transition focus:border-[var(--apple-accent)] focus:ring-2 focus:ring-[var(--apple-accent)]/20 disabled:cursor-not-allowed [&::-webkit-inner-spin-button]:appearance-none [&::-webkit-outer-spin-button]:appearance-none"
      />
      <span className="min-w-[26px] text-[12px] text-[var(--text-muted)]">{unit}</span>
    </div>
  );
}

function ThemePreviewThumb({ mode }: { mode: AppThemeMode }) {
  const lightPane = (
    <div className="flex h-full w-full flex-col bg-[#f2f2f7]">
      <div className="flex h-[9px] items-center gap-[2.5px] border-b border-black/[0.08] bg-[#e8e8ed] px-[4px]">
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#ff5f57]" />
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#febc2e]" />
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#28c840]" />
      </div>
      <div className="flex flex-1 gap-[3.5px] p-[4px]">
        <div className="w-[26%] space-y-[2.5px] rounded-[2.5px] bg-black/[0.05] p-[2.5px]">
          <div className="h-[3.5px] rounded-full bg-[#007aff]" />
          <div className="h-[2.5px] w-4/5 rounded-full bg-black/18" />
          <div className="h-[2.5px] w-3/5 rounded-full bg-black/12" />
        </div>
        <div className="flex flex-1 flex-col gap-[3px]">
          <div className="flex-1 space-y-[2.5px] rounded-[2.5px] border border-black/[0.07] bg-white p-[3.5px]">
            <div className="h-[3px] w-3/5 rounded-full bg-black/22" />
            <div className="h-[2.5px] w-full rounded-full bg-black/[0.07]">
              <div className="h-full w-[72%] rounded-full bg-[#007aff]" />
            </div>
            <div className="h-[2.5px] w-full rounded-full bg-black/[0.07]">
              <div className="h-full w-[48%] rounded-full bg-[#af52de]" />
            </div>
          </div>
          <div className="h-[10px] rounded-[2.5px] border border-black/[0.07] bg-white px-[3.5px] py-[3px]">
            <div className="h-[2.5px] w-2/3 rounded-full bg-black/14" />
          </div>
        </div>
      </div>
    </div>
  );

  const darkPane = (
    <div className="flex h-full w-full flex-col bg-[#1c1c1e]">
      <div className="flex h-[9px] items-center gap-[2.5px] border-b border-white/[0.08] bg-[#141416] px-[4px]">
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#ff5f57]" />
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#febc2e]" />
        <span className="h-[3.5px] w-[3.5px] rounded-full bg-[#28c840]" />
      </div>
      <div className="flex flex-1 gap-[3.5px] p-[4px]">
        <div className="w-[26%] space-y-[2.5px] rounded-[2.5px] bg-white/[0.07] p-[2.5px]">
          <div className="h-[3.5px] rounded-full bg-[#0a84ff]" />
          <div className="h-[2.5px] w-4/5 rounded-full bg-white/25" />
          <div className="h-[2.5px] w-3/5 rounded-full bg-white/15" />
        </div>
        <div className="flex flex-1 flex-col gap-[3px]">
          <div className="flex-1 space-y-[2.5px] rounded-[2.5px] border border-white/[0.1] bg-[#2c2c2e] p-[3.5px]">
            <div className="h-[3px] w-3/5 rounded-full bg-white/30" />
            <div className="h-[2.5px] w-full rounded-full bg-white/[0.1]">
              <div className="h-full w-[72%] rounded-full bg-[#0a84ff]" />
            </div>
            <div className="h-[2.5px] w-full rounded-full bg-white/[0.1]">
              <div className="h-full w-[48%] rounded-full bg-[#bf5af2]" />
            </div>
          </div>
          <div className="h-[10px] rounded-[2.5px] border border-white/[0.1] bg-[#2c2c2e] px-[3.5px] py-[3px]">
            <div className="h-[2.5px] w-2/3 rounded-full bg-white/18" />
          </div>
        </div>
      </div>
    </div>
  );

  if (mode === "light") return lightPane;
  if (mode === "dark") return darkPane;
  return (
    <div className="relative h-full w-full overflow-hidden">
      {lightPane}
      <div
        className="pointer-events-none absolute inset-0"
        style={{ clipPath: "polygon(50% 0, 100% 0, 100% 100%, 50% 100%)" }}
      >
        {darkPane}
      </div>
    </div>
  );
}

/** Shared crisp icon glyph matching tiny-skia rendering in src-tauri/src/tray.rs */
function TrayIconGlyph({
  style,
  gFrac,
  cFrac,
  g5 = gFrac,
  g7 = gFrac,
  c5 = cFrac,
  c7 = cFrac,
  size = 22,
  uid,
}: {
  style: MenuBarIconStyle;
  gFrac: number;
  cFrac: number;
  g5?: number;
  g7?: number;
  c5?: number;
  c7?: number;
  size?: number;
  uid: string;
}) {
  const gLow = gFrac <= 0.1;
  const cLow = cFrac <= 0.1;
  const gSolid = gLow ? "#ff3b30" : "#0a84ff";
  const cSolid = cLow ? "#ff3b30" : "#f59e0b";
  const gBar = gLow ? "#ff3b30" : "#007aff";
  const cBar = cLow ? "#ff3b30" : "#f97316";
  const track = "rgba(142,142,147,0.34)";
  const gGradId = `tray-g-${uid}`;
  const cGradId = `tray-c-${uid}`;
  const orbGradId = `tray-orb-${uid}`;
  const ringR = 8.2;
  const ringC = 2 * Math.PI * ringR;
  const soloR = 14.5;
  const soloC = 2 * Math.PI * soloR;
  const bottleneck = Math.min(gFrac, cFrac);
  const soloColor =
    bottleneck <= 0.1
      ? "#ff3b30"
      : bottleneck <= 0.25
        ? "#ff9500"
        : gFrac <= cFrac
          ? gSolid
          : cSolid;

  const pillFillWidth = (w: number, h: number, frac: number) =>
    frac <= 0 ? 0 : Math.min(w, Math.max(w * frac, h));
  const barFillWidth = (w: number, frac: number) =>
    frac <= 0 ? 0 : Math.min(w, Math.max(w * frac, 4));
  const colFillHeight = (h: number, w: number, frac: number) =>
    frac <= 0 ? 0 : Math.min(h, Math.max(h * frac, w * 0.72));

  const renderSegments = (y: number, frac: number, color: string) => {
    const count = 5;
    const gap = 2.6;
    const totalW = 37;
    const segW = (totalW - gap * (count - 1)) / count;
    const filled = Math.ceil(Math.min(Math.max(frac, 0), 1) * count);
    return Array.from({ length: count }, (_, i) => (
      <rect
        key={i}
        x={3.5 + i * (segW + gap)}
        y={y}
        width={segW}
        height="8.5"
        rx="2"
        fill={i < filled ? color : track}
      />
    ));
  };

  return (
    <svg width={size} height={size} viewBox="0 0 44 44" aria-hidden="true" className="shrink-0">
      <defs>
        <linearGradient id={gGradId} x1="0" y1="0" x2="1" y2="0">
          <stop offset="0%" stopColor={gLow ? "#ff453a" : "#38bdf8"} />
          <stop offset="100%" stopColor={gLow ? "#d70015" : "#2563eb"} />
        </linearGradient>
        <linearGradient id={cGradId} x1="0" y1="0" x2="1" y2="0">
          <stop offset="0%" stopColor={cLow ? "#ff453a" : "#fbbf24"} />
          <stop offset="100%" stopColor={cLow ? "#d70015" : "#f97316"} />
        </linearGradient>
        <linearGradient id={orbGradId} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stopColor="#38bdf8" />
          <stop offset="52%" stopColor="#0a84ff" />
          <stop offset="100%" stopColor="#5856d6" />
        </linearGradient>
      </defs>
      {style === "minimal-icon" ? (
        <>
          <rect x="6" y="6" width="32" height="32" rx="9" fill={`url(#${orbGradId})`} />
          <path
            d="M22 13.6L29.6 29.8L25.8 29.8L22 21.8L18.2 29.8L14.4 29.8Z"
            fill="#ffffff"
            fillOpacity="0.96"
          />
        </>
      ) : style === "ring-only" ? (
        <>
          <circle cx="22" cy="22" r={soloR} fill="none" stroke={track} strokeWidth="4.6" />
          {bottleneck > 0 && (
            <circle
              cx="22"
              cy="22"
              r={soloR}
              fill="none"
              stroke={soloColor}
              strokeWidth="4.6"
              strokeLinecap="round"
              strokeDasharray={`${(bottleneck * soloC).toFixed(2)} ${soloC.toFixed(2)}`}
              transform="rotate(-90 22 22)"
            />
          )}
          <circle cx="22" cy="22" r="3.6" fill={soloColor} />
        </>
      ) : style === "dual-rings" ? (
        <>
          <circle cx="12.5" cy="22" r={ringR} fill="none" stroke={track} strokeWidth="3.6" />
          {gFrac > 0 && (
            <circle
              cx="12.5"
              cy="22"
              r={ringR}
              fill="none"
              stroke={gSolid}
              strokeWidth="3.6"
              strokeLinecap="round"
              strokeDasharray={`${(gFrac * ringC).toFixed(2)} ${ringC.toFixed(2)}`}
              transform="rotate(-90 12.5 22)"
            />
          )}
          <circle cx="31.5" cy="22" r={ringR} fill="none" stroke={track} strokeWidth="3.6" />
          {cFrac > 0 && (
            <circle
              cx="31.5"
              cy="22"
              r={ringR}
              fill="none"
              stroke={cSolid}
              strokeWidth="3.6"
              strokeLinecap="round"
              strokeDasharray={`${(cFrac * ringC).toFixed(2)} ${ringC.toFixed(2)}`}
              transform="rotate(-90 31.5 22)"
            />
          )}
        </>
      ) : style === "vertical-columns" ? (
        <>
          <rect x="9.5" y="6" width="10" height="32" rx="4" fill={track} />
          {gFrac > 0 && (
            <rect
              x="9.5"
              y={6 + (32 - colFillHeight(32, 10, gFrac))}
              width="10"
              height={colFillHeight(32, 10, gFrac)}
              rx="4"
              fill={gSolid}
            />
          )}
          <rect x="24.5" y="6" width="10" height="32" rx="4" fill={track} />
          {cFrac > 0 && (
            <rect
              x="24.5"
              y={6 + (32 - colFillHeight(32, 10, cFrac))}
              width="10"
              height={colFillHeight(32, 10, cFrac)}
              rx="4"
              fill={cSolid}
            />
          )}
        </>
      ) : style === "dual-percent" ? (
        <>
          <rect x="11" y="9" width="8" height="26" rx="3.2" fill={track} />
          {gFrac > 0 && (
            <rect
              x="11"
              y={9 + (26 - colFillHeight(26, 8, gFrac))}
              width="8"
              height={colFillHeight(26, 8, gFrac)}
              rx="3.2"
              fill={gBar}
            />
          )}
          <rect x="25" y="9" width="8" height="26" rx="3.2" fill={track} />
          {cFrac > 0 && (
            <rect
              x="25"
              y={9 + (26 - colFillHeight(26, 8, cFrac))}
              width="8"
              height={colFillHeight(26, 8, cFrac)}
              rx="3.2"
              fill={cBar}
            />
          )}
        </>
      ) : style === "battery-capsule" ? (
        <>
          <rect
            x="3.5"
            y="10"
            width="33"
            height="24"
            rx="5.5"
            fill="none"
            stroke="rgba(142,142,147,0.62)"
            strokeWidth="2.2"
          />
          <rect x="38" y="17" width="3" height="10" rx="1.4" fill="rgba(142,142,147,0.62)" />
          <rect x="7.2" y="13.8" width="25.6" height="7" rx="2.2" fill={track} />
          {gFrac > 0 && (
            <rect
              x="7.2"
              y="13.8"
              width={Math.min(25.6, Math.max(25.6 * gFrac, 3.2))}
              height="7"
              rx="2.2"
              fill={gBar}
            />
          )}
          <rect x="7.2" y="23.2" width="25.6" height="7" rx="2.2" fill={track} />
          {cFrac > 0 && (
            <rect
              x="7.2"
              y="23.2"
              width={Math.min(25.6, Math.max(25.6 * cFrac, 3.2))}
              height="7"
              rx="2.2"
              fill={cBar}
            />
          )}
        </>
      ) : style === "segmented-blocks" ? (
        <>
          {renderSegments(10.5, gFrac, gBar)}
          {renderSegments(25, cFrac, cBar)}
        </>
      ) : style === "dual-window-matrix" ? (
        <>
          <rect x="3.5" y="10.5" width="17" height="9" rx="2.8" fill={track} />
          {g5 > 0 && (
            <rect
              x="3.5"
              y="10.5"
              width={Math.min(17, Math.max(17 * g5, 3))}
              height="9"
              rx="2.8"
              fill={g5 <= 0.1 ? "#ff3b30" : "#007aff"}
            />
          )}
          <rect x="23.5" y="10.5" width="17" height="9" rx="2.8" fill={track} />
          {g7 > 0 && (
            <rect
              x="23.5"
              y="10.5"
              width={Math.min(17, Math.max(17 * g7, 3))}
              height="9"
              rx="2.8"
              fill={g7 <= 0.1 ? "#ff3b30" : "#38bdf8"}
            />
          )}
          <rect x="3.5" y="24.5" width="17" height="9" rx="2.8" fill={track} />
          {c5 > 0 && (
            <rect
              x="3.5"
              y="24.5"
              width={Math.min(17, Math.max(17 * c5, 3))}
              height="9"
              rx="2.8"
              fill={c5 <= 0.1 ? "#ff3b30" : "#f97316"}
            />
          )}
          <rect x="23.5" y="24.5" width="17" height="9" rx="2.8" fill={track} />
          {c7 > 0 && (
            <rect
              x="23.5"
              y="24.5"
              width={Math.min(17, Math.max(17 * c7, 3))}
              height="9"
              rx="2.8"
              fill={c7 <= 0.1 ? "#ff3b30" : "#fbbf24"}
            />
          )}
        </>
      ) : style === "multi-account-strip" ? (
        <>
          {[
            { f: 0.92, col: "#34c759" },
            { f: 0.72, col: "#34c759" },
            { f: 0.3, col: "#ff9500" },
            { f: 0.12, col: "#ff3b30" },
          ].map((row, idx) => (
            <g key={idx}>
              <rect x="4" y={5.8 + idx * 9} width="36" height="5.4" rx="2.7" fill={track} />
              <rect
                x="4"
                y={5.8 + idx * 9}
                width={Math.max(36 * row.f, 4)}
                height="5.4"
                rx="2.7"
                fill={row.col}
              />
            </g>
          ))}
        </>
      ) : style === "fleet-overview" ? (
        <>
          {[
            "#34c759",
            "#34c759",
            "#34c759",
            "#ff9500",
            "#34c759",
            "#ff3b30",
            "rgba(142,142,147,0.34)",
            "rgba(142,142,147,0.34)",
          ].map((col, idx) => (
            <circle
              key={idx}
              cx={6.7 + (idx % 4) * 10.2}
              cy={16 + Math.floor(idx / 4) * 12}
              r="3.6"
              fill={col}
            />
          ))}
        </>
      ) : style === "color-spectrum" ? (
        <>
          <rect x="4" y="10" width="36" height="8.5" rx="3.4" fill={track} />
          {gFrac > 0 && (
            <rect
              x="4"
              y="10"
              width={barFillWidth(36, gFrac)}
              height="8.5"
              rx="3.4"
              fill={`url(#${gGradId})`}
            />
          )}
          <rect x="4" y="25.5" width="36" height="8.5" rx="3.4" fill={track} />
          {cFrac > 0 && (
            <rect
              x="4"
              y="25.5"
              width={barFillWidth(36, cFrac)}
              height="8.5"
              rx="3.4"
              fill={`url(#${cGradId})`}
            />
          )}
        </>
      ) : style === "color-pills" ? (
        <>
          <rect x="4" y="8.5" width="36" height="10.5" rx="5.25" fill={track} />
          {gFrac > 0 && (
            <rect
              x="4"
              y="8.5"
              width={pillFillWidth(36, 10.5, gFrac)}
              height="10.5"
              rx="5.25"
              fill={gSolid}
            />
          )}
          <rect x="4" y="25" width="36" height="10.5" rx="5.25" fill={track} />
          {cFrac > 0 && (
            <rect
              x="4"
              y="25"
              width={pillFillWidth(36, 10.5, cFrac)}
              height="10.5"
              rx="5.25"
              fill={cSolid}
            />
          )}
        </>
      ) : (
        <>
          <rect x="4" y="11.5" width="36" height="7" rx="2.5" fill={track} />
          {gFrac > 0 && (
            <rect
              x="4"
              y="11.5"
              width={barFillWidth(36, gFrac)}
              height="7"
              rx="2.5"
              fill={gBar}
            />
          )}
          <rect x="4" y="25.5" width="36" height="7" rx="2.5" fill={track} />
          {cFrac > 0 && (
            <rect
              x="4"
              y="25.5"
              width={barFillWidth(36, cFrac)}
              height="7"
              rx="2.5"
              fill={cBar}
            />
          )}
        </>
      )}
    </svg>
  );
}

/** Mini live status-bar preview matching macOS menu bar appearance */
function TrayIconPreview({
  style,
  geminiPct,
  claudePct,
  g5,
  g7,
  c5,
  c7,
}: {
  style: MenuBarIconStyle;
  geminiPct?: number;
  claudePct?: number;
  g5?: number;
  g7?: number;
  c5?: number;
  c7?: number;
}) {
  const showPct = style !== "minimal-icon" && style !== "ring-only";
  const gFrac = geminiPct != null ? Math.min(Math.max(geminiPct / 100, 0), 1) : 0.72;
  const cFrac = claudePct != null ? Math.min(Math.max(claudePct / 100, 0), 1) : 0.45;
  const labelText = (() => {
    if (!showPct) return null;
    if (style === "dual-percent" && geminiPct != null && claudePct != null) {
      return `G${Math.round(geminiPct)} C${Math.round(claudePct)}`;
    }
    const labelPct =
      geminiPct != null && claudePct != null
        ? Math.min(geminiPct, claudePct)
        : (geminiPct ?? claudePct);
    if (labelPct == null) return null;
    const lowPrefix =
      geminiPct != null && claudePct != null && (geminiPct < 20 || claudePct < 20)
        ? geminiPct <= claudePct
          ? "G "
          : "C "
        : "";
    return `${lowPrefix}${formatQuotaPercent(labelPct)}`;
  })();

  return (
    <div
      className="inline-flex h-[28px] shrink-0 items-center gap-1.5 rounded-full border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2.5 text-[11px] font-medium text-[var(--text-primary)] shadow-[inset_0_1px_0_rgba(255,255,255,0.4)] dark:shadow-none"
      title="当前账号在菜单栏中的实际显示效果"
    >
      <span className="text-[11px] font-normal text-[var(--text-muted)]">实时</span>
      <span className="h-3 w-px bg-[var(--border-hairline)]" aria-hidden="true" />
      <TrayIconGlyph
        style={style}
        gFrac={gFrac}
        cFrac={cFrac}
        g5={g5 != null ? g5 / 100 : gFrac}
        g7={g7 != null ? g7 / 100 : gFrac}
        c5={c5 != null ? c5 / 100 : cFrac}
        c7={c7 != null ? c7 / 100 : cFrac}
        size={18}
        uid="live"
      />
      {labelText && (
        <span className="apple-numeric text-[11px] font-semibold leading-none tracking-[-0.01em]">
          {labelText}
        </span>
      )}
    </div>
  );
}

export function SettingsView({ snap }: { snap: AppSnapshot }) {
  const [tab, setTab] = useState<SettingsTab>("general");
  const [copiedReport, setCopiedReport] = useState(false);
  const [copiedDataDir, setCopiedDataDir] = useState(false);

  const [appPath, setAppPath] = useState(snap.config.custom_paths.app_storage_dir ?? "");
  const [idePath, setIdePath] = useState(snap.config.custom_paths.ide_storage_dir ?? "");
  const [acpPath, setAcpPath] = useState(snap.config.custom_paths.acp_dir ?? "");
  const [cliPath, setCliPath] = useState(snap.config.custom_paths.agy_cli_path ?? "");

  const isMac = snap.platform === "macos";

  useEffect(() => {
    setAppPath(snap.config.custom_paths.app_storage_dir ?? "");
    setIdePath(snap.config.custom_paths.ide_storage_dir ?? "");
    setAcpPath(snap.config.custom_paths.acp_dir ?? "");
    setCliPath(snap.config.custom_paths.agy_cli_path ?? "");
  }, [snap.config.custom_paths]);

  useEffect(() => {
    if (tab === "doctor" && snap.diagnostics.length === 0 && !snap.isRunningDiagnostics) {
      api.runDiagnostics().catch(() => {});
    }
  }, [tab, snap.diagnostics.length, snap.isRunningDiagnostics]);

  const patchConfig = (patch: Partial<AppConfig>) => {
    api.updateConfig({ ...snap.config, ...patch }).catch(() => {});
  };

  const resetPathDrafts = () => {
    setAppPath(snap.config.custom_paths.app_storage_dir ?? "");
    setIdePath(snap.config.custom_paths.ide_storage_dir ?? "");
    setAcpPath(snap.config.custom_paths.acp_dir ?? "");
    setCliPath(snap.config.custom_paths.agy_cli_path ?? "");
  };

  const pathsDirty =
    appPath.trim() !== (snap.config.custom_paths.app_storage_dir ?? "") ||
    idePath.trim() !== (snap.config.custom_paths.ide_storage_dir ?? "") ||
    acpPath.trim() !== (snap.config.custom_paths.acp_dir ?? "") ||
    cliPath.trim() !== (snap.config.custom_paths.agy_cli_path ?? "");

  const hasAnyCustomPath =
    Boolean(appPath.trim()) ||
    Boolean(idePath.trim()) ||
    Boolean(acpPath.trim()) ||
    Boolean(cliPath.trim());

  const saveCustomPaths = () => {
    patchConfig({
      custom_paths: {
        app_storage_dir: appPath.trim() || null,
        ide_storage_dir: idePath.trim() || null,
        acp_dir: acpPath.trim() || null,
        agy_cli_path: cliPath.trim() || null,
      },
    });
  };

  const copyDoctorReport = async () => {
    const lines = [
      `Antigravity Manager v${snap.appVersion} (Rust · ${snap.platform})`,
      `Data Dir: ${snap.dataDir}`,
      `Hub Fingerprint: v${snap.hubFingerprint.version} · CL ${snap.hubFingerprint.changelist} (${snap.hubFingerprint.source})`,
      "",
      ...snap.diagnostics.map((d) => `[${d.severity.toUpperCase()}] ${d.title}: ${d.detail}`),
    ];
    await navigator.clipboard.writeText(lines.join("\n"));
    setCopiedReport(true);
    setTimeout(() => setCopiedReport(false), 1800);
  };

  const copyDataDir = async () => {
    await navigator.clipboard.writeText(snap.dataDir);
    setCopiedDataDir(true);
    setTimeout(() => setCopiedDataDir(false), 1800);
  };

  const okCount = snap.diagnostics.filter((d) => d.severity === "ok").length;
  const warnCount = snap.diagnostics.filter((d) => d.severity === "warning").length;
  const errCount = snap.diagnostics.filter((d) => d.severity === "error").length;

  const primaryAccount =
    snap.accounts.find((a) =>
      snap.hostStatuses.some(
        (h) =>
          h.installed &&
          (h.matched_account_id === a.id ||
            (h.active_email && h.active_email.toLowerCase() === a.email.toLowerCase())),
      ),
    ) ??
    snap.accounts[0] ??
    null;
  const sampleEmail = primaryAccount?.email ?? "lin.chen@gmail.com";
  const winMode = snap.config.quota_display_window;
  const previewGemini = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "gemini", winMode)
    : undefined;
  const previewClaude = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "claude", winMode)
    : undefined;
  const previewG5 = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "gemini", "5h")
    : undefined;
  const previewG7 = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "gemini", "7d")
    : undefined;
  const previewC5 = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "claude", "5h")
    : undefined;
  const previewC7 = primaryAccount
    ? getPoolPercent(primaryAccount.quota, "claude", "7d")
    : undefined;

  const thresholdPct = ((snap.config.auto_switch_threshold_percent - 1) / (50 - 1)) * 100;
  const delayPct = ((snap.config.low_quota_auto_switch_delay_seconds - 3) / (60 - 3)) * 100;

  const hostFieldConfig: {
    host: IndividualHost;
    label: string;
    value: string;
    setter: (v: string) => void;
    placeholder: (detected: string | null) => string;
    sansPlaceholder?: boolean;
  }[] = [
    {
      host: "app",
      label: "Antigravity App globalStorage",
      value: appPath,
      setter: setAppPath,
      placeholder: (detected) => detected || "自动探测标准目录",
    },
    {
      host: "ide",
      label: "Antigravity IDE globalStorage",
      value: idePath,
      setter: setIdePath,
      placeholder: (detected) => detected || "自动探测标准目录",
    },
    {
      host: "plugin",
      label: "VS Code / Cursor ACP 目录",
      value: acpPath,
      setter: setAcpPath,
      placeholder: (detected) => detected || "~/.gemini/antigravity-acp",
    },
    {
      host: "agy",
      label: "agy CLI 可执行文件",
      value: cliPath,
      setter: setCliPath,
      placeholder: () => "自动探测 PATH 中的 agy",
      sansPlaceholder: true,
    },
  ];

  const privacyKeys = isMac ? ["⇧", "⌘", "P"] : ["Ctrl", "Shift", "P"];
  const shortcutItems: { label: string; keys: string[] }[] = isMac
    ? [
        { label: "切换工作区页面", keys: ["⌘", "1–4"] },
        { label: "全局隐私打码", keys: ["⇧", "⌘", "P"] },
        { label: "全局智能热切", keys: ["⇧", "⌘", "S"] },
        { label: "刷新全部配额", keys: ["⌘", "R"] },
        { label: "添加 Google 账号", keys: ["⌘", "N"] },
      ]
    : [
        { label: "切换工作区页面", keys: ["Ctrl", "1–4"] },
        { label: "全局隐私打码", keys: ["Ctrl", "Shift", "P"] },
        { label: "全局智能热切", keys: ["Ctrl", "Shift", "S"] },
        { label: "刷新全部配额", keys: ["Ctrl", "R"] },
        { label: "添加 Google 账号", keys: ["Ctrl", "N"] },
      ];

  const doctorVerdictTone =
    errCount > 0 ? "error" : warnCount > 0 ? "warning" : "ok";

  return (
    <div className="mx-auto w-full max-w-[760px] space-y-3.5 pb-4">
      {/* Centered macOS System Settings Segmented Sub-Navigation */}
      <div className="flex justify-center">
        <div
          role="tablist"
          aria-label="设置分类"
          className="apple-segmented inline-flex flex-wrap items-center justify-center gap-0.5 text-[12.5px] font-medium"
        >
          {(
            [
              ["general", "外观与隐私", Sliders],
              ["monitor", "轮询与预警", Bell],
              ["hosts", "四宿主路径", Laptop],
              ["doctor", "系统诊断", Stethoscope],
              ["about", "关于", Info],
            ] as const
          ).map(([k, label, Icon]) => {
            const active = tab === k;
            const showDot = k === "doctor" && (errCount > 0 || warnCount > 0);
            return (
              <button
                key={k}
                type="button"
                role="tab"
                aria-selected={active}
                onClick={() => setTab(k)}
                className={`relative inline-flex cursor-pointer items-center gap-1.5 rounded-[7px] px-3 py-1.5 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
                  active
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                <Icon className="h-3.5 w-3.5" strokeWidth={active ? 2 : 1.75} />
                <span>{label}</span>
                {showDot && (
                  <span
                    className={`h-[6px] w-[6px] rounded-full ${
                      errCount > 0 ? "bg-[#ff3b30]" : "bg-[#ff9500]"
                    }`}
                  />
                )}
              </button>
            );
          })}
        </div>
      </div>

      {/* Tab Content */}
      <div key={tab} className="animate-fade-up space-y-3.5">
        {tab === "general" && (
          <>
            <SettingSection title="外观">
              <SettingRow
                title="界面主题"
                description="跟随系统自动切换，或手动锁定浅色 / 深色模式"
              >
                <div className="flex items-start gap-2.5">
                  {(
                    [
                      ["system", "跟随系统"],
                      ["light", "浅色"],
                      ["dark", "深色"],
                    ] as [AppThemeMode, string][]
                  ).map(([mode, label]) => {
                    const selected = snap.config.theme === mode;
                    return (
                      <button
                        key={mode}
                        type="button"
                        aria-pressed={selected}
                        onClick={() => patchConfig({ theme: mode })}
                        className="group flex cursor-pointer flex-col items-center gap-1.5 rounded-[9px] outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45"
                      >
                        <div
                          className={`relative h-[56px] w-[88px] overflow-hidden rounded-[8px] border transition ${
                            selected
                              ? "border-[var(--apple-accent)] ring-2 ring-[var(--apple-accent)]/30"
                              : "border-[var(--border-strong)] group-hover:border-[var(--text-muted)]"
                          }`}
                        >
                          <ThemePreviewThumb mode={mode} />
                        </div>
                        <span
                          className={`text-[11.5px] leading-none ${
                            selected
                              ? "font-semibold text-[var(--apple-accent-text)]"
                              : "font-medium text-[var(--text-secondary)] group-hover:text-[var(--text-primary)]"
                          }`}
                        >
                          {label}
                        </span>
                      </button>
                    );
                  })}
                </div>
              </SettingRow>

              <SettingRow
                title="主配额显示窗口"
                description="决定总览指标、列表主进度条与菜单栏优先显示的统计周期"
              >
                <div className="apple-segmented flex text-[12px]">
                  {(["5h", "7d", "bottleneck"] as QuotaDisplayWindow[]).map((w) => (
                    <button
                      key={w}
                      type="button"
                      aria-pressed={snap.config.quota_display_window === w}
                      onClick={() => patchConfig({ quota_display_window: w })}
                      className={`cursor-pointer rounded-[7px] px-3 py-1 font-medium outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40 ${
                        snap.config.quota_display_window === w
                          ? "apple-segmented-active font-semibold"
                          : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                      }`}
                    >
                      {WINDOW_LABELS[w].name}
                    </button>
                  ))}
                </div>
              </SettingRow>
            </SettingSection>

            <SettingSection title="隐私">
              <SettingRow
                title={
                  <span className="inline-flex flex-wrap items-center gap-2">
                    <span>全局账号隐私打码</span>
                    <span className="inline-flex items-center gap-0.5">
                      {privacyKeys.map((k) => (
                        <KeyCap key={k}>{k}</KeyCap>
                      ))}
                    </span>
                  </span>
                }
                description={
                  isMac
                    ? "同步隐藏主窗口、菜单栏面板与顶部 HUD 中的邮箱和设备指纹"
                    : "同步隐藏主窗口、托盘面板与顶部 HUD 中的邮箱和设备指纹"
                }
              >
                <span
                  className={`inline-flex items-center gap-2 rounded-[8px] border px-2.5 py-1 text-[12px] transition-colors ${
                    snap.config.mask_account_info
                      ? "border-[var(--apple-accent)]/30 bg-[var(--bg-selected)] text-[var(--apple-accent-text)]"
                      : "border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] text-[var(--text-primary)]"
                  }`}
                >
                  <span
                    className={`shrink-0 text-[11px] font-medium ${
                      snap.config.mask_account_info
                        ? "text-[var(--apple-accent-text)]"
                        : "text-[var(--text-muted)]"
                    }`}
                  >
                    预览
                  </span>
                  <span className="min-w-[138px] font-mono text-[11.5px]">
                    {maskEmail(sampleEmail, snap.config.mask_account_info)}
                  </span>
                </span>
                <ToggleSwitch
                  checked={snap.config.mask_account_info}
                  onChange={(v) => patchConfig({ mask_account_info: v })}
                  label="全局账号隐私打码"
                />
              </SettingRow>
            </SettingSection>

            <SettingSection title="菜单栏与窗口">
              <SettingRow
                title={isMac ? "菜单栏常驻" : "系统托盘常驻"}
                description={
                  isMac
                    ? "关闭主窗口后隐藏至菜单栏并从 Dock 移除，点击菜单栏图标可重新打开"
                    : "关闭主窗口后保留系统托盘常驻，点击托盘图标可重新打开"
                }
              >
                <ToggleSwitch
                  checked={snap.config.menu_bar_enabled}
                  onChange={(v) => patchConfig({ menu_bar_enabled: v })}
                  label={isMac ? "启用菜单栏常驻" : "启用系统托盘常驻"}
                />
              </SettingRow>

              <div
                className={`px-5 py-3.5 transition-opacity ${
                  snap.config.menu_bar_enabled ? "" : "pointer-events-none opacity-45"
                }`}
              >
                <div className="flex items-center justify-between gap-4">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      {isMac ? "菜单栏图标样式" : "托盘图标样式"}
                    </div>
                    <div className="mt-0.5 text-[11.5px] leading-snug text-[var(--text-muted)]">
                      动态渲染 Gemini / Claude 双池余量状态图标（卡片内按 72% / 45% 示意）
                    </div>
                  </div>
                  <TrayIconPreview
                    style={snap.config.menu_bar_icon_style}
                    geminiPct={previewGemini}
                    claudePct={previewClaude}
                    g5={previewG5}
                    g7={previewG7}
                    c5={previewC5}
                    c7={previewC7}
                  />
                </div>
                <div
                  role="radiogroup"
                  aria-label={isMac ? "菜单栏图标样式" : "托盘图标样式"}
                  className="mt-3 space-y-2"
                >
                  <div className="grid grid-cols-3 gap-2 sm:grid-cols-6">
                    {ICON_STYLE_ROW_1.map(([k, lbl]) => {
                      const selected = snap.config.menu_bar_icon_style === k;
                      return (
                        <button
                          key={k}
                          type="button"
                          role="radio"
                          aria-checked={selected}
                          disabled={!snap.config.menu_bar_enabled}
                          onClick={() => patchConfig({ menu_bar_icon_style: k })}
                          className={`group flex cursor-pointer flex-col items-center gap-1.5 rounded-[10px] border px-1.5 py-2 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 disabled:cursor-not-allowed ${
                            selected
                              ? "border-[var(--apple-accent)] bg-[var(--bg-selected)]/55 ring-2 ring-[var(--apple-accent)]/25"
                              : "border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] hover:border-[var(--border-strong)]"
                          }`}
                        >
                          <span className="flex h-[24px] items-center justify-center">
                            <TrayIconGlyph
                              style={k}
                              gFrac={0.72}
                              cFrac={0.45}
                              size={22}
                              uid={k}
                            />
                          </span>
                          <span
                            className={`whitespace-nowrap text-[11px] leading-none ${
                              selected
                                ? "font-semibold text-[var(--apple-accent-text)] dark:text-[#7abaff]"
                                : "font-medium text-[var(--text-secondary)] group-hover:text-[var(--text-primary)]"
                            }`}
                          >
                            {lbl}
                          </span>
                        </button>
                      );
                    })}
                  </div>
                  <div className="grid grid-cols-3 gap-1.5 sm:grid-cols-7">
                    {ICON_STYLE_ROW_2.map(([k, lbl]) => {
                      const selected = snap.config.menu_bar_icon_style === k;
                      return (
                        <button
                          key={k}
                          type="button"
                          role="radio"
                          aria-checked={selected}
                          disabled={!snap.config.menu_bar_enabled}
                          onClick={() => patchConfig({ menu_bar_icon_style: k })}
                          className={`group flex cursor-pointer flex-col items-center gap-1.5 rounded-[10px] border px-1 py-2 outline-none transition focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/45 disabled:cursor-not-allowed ${
                            selected
                              ? "border-[var(--apple-accent)] bg-[var(--bg-selected)]/55 ring-2 ring-[var(--apple-accent)]/25"
                              : "border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] hover:border-[var(--border-strong)]"
                          }`}
                        >
                          <span className="flex h-[24px] items-center justify-center">
                            <TrayIconGlyph
                              style={k}
                              gFrac={0.72}
                              cFrac={0.45}
                              g5={0.82}
                              g7={0.46}
                              c5={0.58}
                              c7={0.28}
                              size={22}
                              uid={k}
                            />
                          </span>
                          <span
                            className={`whitespace-nowrap text-[11px] leading-none ${
                              selected
                                ? "font-semibold text-[var(--apple-accent-text)] dark:text-[#7abaff]"
                                : "font-medium text-[var(--text-secondary)] group-hover:text-[var(--text-primary)]"
                            }`}
                          >
                            {lbl}
                          </span>
                        </button>
                      );
                    })}
                  </div>
                </div>
              </div>
            </SettingSection>
          </>
        )}

        {tab === "monitor" && (
          <>
            <SettingSection title="后台自动同步">
              <SettingRow
                compact
                title="启动时自动刷新配额"
                description="应用启动后立即拉取全部已绑定账号的最新余量"
              >
                <ToggleSwitch
                  checked={snap.config.startup_refresh}
                  onChange={(v) => patchConfig({ startup_refresh: v })}
                  label="启动时自动刷新配额"
                />
              </SettingRow>

              <SettingRow
                compact
                title="定时后台轮询配额"
                description="定期全量同步，同时对活跃账号执行 20–45 秒自适应监测"
              >
                <ToggleSwitch
                  checked={snap.config.quota_polling_enabled}
                  onChange={(v) => patchConfig({ quota_polling_enabled: v })}
                  label="定时后台轮询配额"
                />
              </SettingRow>

              <div className="grid grid-cols-1 divide-y divide-[var(--border-hairline)] sm:grid-cols-2 sm:divide-x sm:divide-y-0">
                <div
                  className={`flex items-center justify-between gap-3 px-4 py-2.5 transition-opacity ${
                    !snap.config.quota_polling_enabled ? "opacity-55" : ""
                  }`}
                >
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      全量轮询间隔
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">范围 1–120</div>
                  </div>
                  <NumberField
                    label="全量轮询间隔"
                    value={snap.config.quota_polling_interval_minutes}
                    min={1}
                    max={120}
                    unit="分钟"
                    disabled={!snap.config.quota_polling_enabled}
                    onCommit={(v) => patchConfig({ quota_polling_interval_minutes: v })}
                  />
                </div>

                <div className="flex items-center justify-between gap-3 px-4 py-2.5">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      并发刷新路数
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">范围 1–20</div>
                  </div>
                  <NumberField
                    label="并发刷新路数"
                    value={snap.config.refresh_concurrency}
                    min={1}
                    max={20}
                    unit="路"
                    onCommit={(v) => patchConfig({ refresh_concurrency: v })}
                  />
                </div>
              </div>
            </SettingSection>

            <SettingSection title="Smart Pick 默认调度">
              <div className="grid grid-cols-1 divide-y divide-[var(--border-hairline)] sm:grid-cols-2 sm:divide-x sm:divide-y-0">
                <div className="flex items-center justify-between gap-3 px-4 py-2.5">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      默认选号策略
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      推荐与热切共用
                    </div>
                  </div>
                  <select
                    aria-label="默认选号策略"
                    value={snap.config.default_strategy}
                    onChange={(e) =>
                      patchConfig({ default_strategy: e.target.value as SwitchStrategy })
                    }
                    className="btn-secondary select-precision min-w-[146px] rounded-[9px] px-2.5 py-1.5 text-[12.5px] font-medium outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
                  >
                    {(Object.keys(STRATEGY_LABELS) as SwitchStrategy[]).map((k) => (
                      <option key={k} value={k}>
                        {STRATEGY_LABELS[k]}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="flex items-center justify-between gap-3 px-4 py-2.5">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      默认模型池偏好
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      双池权重倾向
                    </div>
                  </div>
                  <select
                    aria-label="默认模型池偏好"
                    value={snap.config.default_pool_preference}
                    onChange={(e) =>
                      patchConfig({ default_pool_preference: e.target.value as ModelPoolPreference })
                    }
                    className="btn-secondary select-precision min-w-[132px] rounded-[9px] px-2.5 py-1.5 text-[12.5px] font-medium outline-none focus-visible:ring-2 focus-visible:ring-[var(--apple-accent)]/40"
                  >
                    {(Object.keys(POOL_LABELS) as ModelPoolPreference[]).map((k) => (
                      <option key={k} value={k}>
                        {POOL_LABELS[k]}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
            </SettingSection>

            <SettingSection
              title="5h 低配额预警与自动热切"
              action={
                <button
                  type="button"
                  onClick={() => api.triggerLowQuotaPreview()}
                  className="btn-secondary inline-flex h-[26px] cursor-pointer items-center rounded-[7px] px-2.5 text-[11.5px] font-medium"
                >
                  模拟预警 HUD 预览
                </button>
              }
            >
              <div className="grid grid-cols-1 gap-2 px-4 py-2.5 sm:grid-cols-3 sm:gap-5">
                <div className="flex items-center justify-between gap-3">
                  <div>
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      5h 监测
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      低于阈值提醒
                    </div>
                  </div>
                  <ToggleSwitch
                    checked={snap.config.low_quota_alert_enabled}
                    onChange={(v) => patchConfig({ low_quota_alert_enabled: v })}
                    label="开启 5h 低配额监测"
                  />
                </div>

                <div
                  className={`flex items-center justify-between gap-3 transition-opacity ${
                    !snap.config.low_quota_alert_enabled ? "opacity-55" : ""
                  }`}
                >
                  <div>
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      顶部 HUD
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      无焦点置顶弹窗
                    </div>
                  </div>
                  <ToggleSwitch
                    checked={snap.config.notch_alert_enabled}
                    disabled={!snap.config.low_quota_alert_enabled}
                    onChange={(v) => patchConfig({ notch_alert_enabled: v })}
                    label="启用顶部浮窗 HUD"
                  />
                </div>

                <div
                  className={`flex items-center justify-between gap-3 transition-opacity ${
                    !snap.config.low_quota_alert_enabled ? "opacity-55" : ""
                  }`}
                >
                  <div>
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      自动热切
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      倒计时后切换
                    </div>
                  </div>
                  <ToggleSwitch
                    checked={snap.config.auto_switch_on_depleted}
                    disabled={!snap.config.low_quota_alert_enabled}
                    onChange={(v) => patchConfig({ auto_switch_on_depleted: v })}
                    label="倒计时自动热切"
                  />
                </div>
              </div>

              <div className="grid grid-cols-1 divide-y divide-[var(--border-hairline)] sm:grid-cols-2 sm:divide-x sm:divide-y-0">
                <div
                  className={`space-y-2 px-4 py-3 transition-opacity ${
                    !snap.config.low_quota_alert_enabled ? "opacity-55" : ""
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <div>
                      <div className="text-[13px] font-medium text-[var(--text-primary)]">
                        触发阈值
                      </div>
                      <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                        5h 窗口余量界限（1%–50%）
                      </div>
                    </div>
                    <span className="apple-numeric min-w-[48px] rounded-[7px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2 py-0.5 text-center text-[12.5px] font-semibold text-[var(--text-primary)]">
                      {snap.config.auto_switch_threshold_percent}%
                    </span>
                  </div>
                  <input
                    type="range"
                    aria-label="低配额触发阈值"
                    disabled={!snap.config.low_quota_alert_enabled}
                    min={1}
                    max={50}
                    value={snap.config.auto_switch_threshold_percent}
                    onChange={(e) =>
                      patchConfig({ auto_switch_threshold_percent: Number(e.target.value) })
                    }
                    style={{ "--slider-pct": `${thresholdPct}%` } as CSSProperties}
                    className="apple-slider w-full"
                  />
                </div>

                <div
                  className={`space-y-2 px-4 py-3 transition-opacity ${
                    !snap.config.low_quota_alert_enabled || !snap.config.auto_switch_on_depleted
                      ? "opacity-55"
                      : ""
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <div>
                      <div className="text-[13px] font-medium text-[var(--text-primary)]">
                        自动热切倒计时
                      </div>
                      <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                        确认或取消缓冲（3–60 秒）
                      </div>
                    </div>
                    <span className="apple-numeric min-w-[48px] rounded-[7px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2 py-0.5 text-center text-[12.5px] font-semibold text-[var(--text-primary)]">
                      {snap.config.low_quota_auto_switch_delay_seconds} 秒
                    </span>
                  </div>
                  <input
                    type="range"
                    aria-label="自动热切倒计时"
                    disabled={
                      !snap.config.low_quota_alert_enabled || !snap.config.auto_switch_on_depleted
                    }
                    min={3}
                    max={60}
                    value={snap.config.low_quota_auto_switch_delay_seconds}
                    onChange={(e) =>
                      patchConfig({ low_quota_auto_switch_delay_seconds: Number(e.target.value) })
                    }
                    style={{ "--slider-pct": `${delayPct}%` } as CSSProperties}
                    className="apple-slider w-full"
                  />
                </div>
              </div>
            </SettingSection>
          </>
        )}

        {tab === "hosts" && (
          <>
            <SettingSection title="切号行为">
              <div className="grid grid-cols-1 divide-y divide-[var(--border-hairline)] sm:grid-cols-2 sm:divide-x sm:divide-y-0">
                <div className="flex items-center justify-between gap-3 px-4 py-2.5">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      锁定 Keychain 活跃账号
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      防后台会话刷新覆写槽位
                    </div>
                  </div>
                  <ToggleSwitch
                    checked={snap.config.keep_keychain_pinned}
                    onChange={(v) => patchConfig({ keep_keychain_pinned: v })}
                    label="锁定 Keychain 活跃账号"
                  />
                </div>

                <div className="flex items-center justify-between gap-3 px-4 py-2.5">
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium text-[var(--text-primary)]">
                      切号时强制重启桌面宿主
                    </div>
                    <div className="mt-0.5 text-[11.5px] text-[var(--text-muted)]">
                      重启客户端确保立即生效
                    </div>
                  </div>
                  <ToggleSwitch
                    checked={snap.config.force_restart_on_switch}
                    onChange={(v) => patchConfig({ force_restart_on_switch: v })}
                    label="切号时强制干净重启桌面宿主"
                  />
                </div>
              </div>
            </SettingSection>

            <SettingSection
              title="自定义路径覆盖"
              hint={
                pathsDirty ? (
                  <span className="inline-flex items-center rounded-full bg-[#ff9500]/15 px-2 py-[1px] text-[11px] font-medium text-[#b85a00] dark:bg-[#ff9f0a]/20 dark:text-[#ffb340]">
                    有未保存修改
                  </span>
                ) : null
              }
              action={
                hasAnyCustomPath ? (
                  <button
                    type="button"
                    onClick={() => {
                      setAppPath("");
                      setIdePath("");
                      setAcpPath("");
                      setCliPath("");
                    }}
                    className="btn-secondary inline-flex h-[26px] cursor-pointer items-center rounded-[7px] px-2.5 text-[11.5px] font-medium"
                  >
                    清空全部覆盖
                  </button>
                ) : null
              }
            >
              {hostFieldConfig.map(({ host, label, value, setter, placeholder, sansPlaceholder }) => {
                const st = snap.hostStatuses.find((h) => h.host === host);
                const detectedPath = st?.storage_path ?? null;
                return (
                  <div key={host} className="space-y-1 px-4 py-2">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div className="flex min-w-0 items-center gap-2">
                        <HostAvatar host={host} size={17} dimmed={!st?.installed} />
                        <span className="text-[12.5px] font-medium text-[var(--text-primary)]">
                          {label}
                        </span>
                      </div>
                      <HostStatusBadge running={st?.running} installed={st?.installed} />
                    </div>

                    <div className="relative flex items-center">
                      <input
                        aria-label={label}
                        value={value}
                        onChange={(e) => setter(e.target.value)}
                        placeholder={placeholder(detectedPath)}
                        className={`w-full rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] py-1.5 pl-3 pr-8 font-mono text-[12px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none transition focus:border-[var(--apple-accent)] focus:ring-2 focus:ring-[var(--apple-accent)]/20 ${
                          sansPlaceholder ? "placeholder:font-sans" : ""
                        }`}
                      />
                      {value && (
                        <button
                          type="button"
                          aria-label={`清空 ${label}`}
                          onClick={() => setter("")}
                          className="absolute right-2 flex h-5 w-5 cursor-pointer items-center justify-center rounded-full text-[var(--text-muted)] transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                        >
                          <X className="h-3.5 w-3.5" />
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}

              <div className="flex flex-wrap items-center justify-between gap-2 bg-[var(--bg-surface-tinted)]/60 px-4 py-2">
                <span className="text-[12px] text-[var(--text-muted)]">
                  留空则按当前系统（{isMac ? "macOS" : snap.platform}）自动探测标准目录
                </span>
                <div className="flex items-center gap-2">
                  {pathsDirty && (
                    <button
                      type="button"
                      onClick={resetPathDrafts}
                      className="btn-secondary cursor-pointer rounded-[8px] px-3 py-1 text-[12px] font-medium"
                    >
                      放弃修改
                    </button>
                  )}
                  <button
                    type="button"
                    disabled={!pathsDirty}
                    onClick={saveCustomPaths}
                    className={`rounded-[8px] px-3.5 py-1 text-[12px] font-semibold transition ${
                      pathsDirty
                        ? "btn-primary cursor-pointer"
                        : "cursor-not-allowed border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] text-[var(--text-muted)]"
                    }`}
                  >
                    保存路径配置
                  </button>
                </div>
              </div>
            </SettingSection>

            <SettingSection title="设备指纹恢复">
              <SettingRow
                compact
                title="还原原始主机指纹"
                description="清除本工具写入的账号设备指纹，恢复宿主最初生成的标识"
              >
                <button
                  type="button"
                  onClick={() => api.restoreOriginalHostDevice("app")}
                  className="btn-secondary inline-flex cursor-pointer items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
                >
                  <RotateCcw className="h-3.5 w-3.5" />
                  <span>恢复 App</span>
                </button>
                <button
                  type="button"
                  onClick={() => api.restoreOriginalHostDevice("ide")}
                  className="btn-secondary inline-flex cursor-pointer items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
                >
                  <RotateCcw className="h-3.5 w-3.5" />
                  <span>恢复 IDE</span>
                </button>
              </SettingRow>
            </SettingSection>
          </>
        )}

        {tab === "doctor" && (
          <>
            <div className="surface-card flex flex-wrap items-center justify-between gap-4 rounded-[14px] px-4 py-4">
              <div className="flex items-center gap-3.5">
                <div
                  className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-[11px] ${
                    doctorVerdictTone === "error"
                      ? "bg-[#ff3b30]/12 text-[#d70015] dark:bg-[#ff453a]/18 dark:text-[#ff6961]"
                      : doctorVerdictTone === "warning"
                        ? "bg-[#ff9500]/12 text-[#c25e00] dark:bg-[#ff9f0a]/18 dark:text-[#ffb340]"
                        : "bg-[#34c759]/12 text-[#1f7a34] dark:bg-[#30d158]/18 dark:text-[#30d158]"
                  }`}
                >
                  {doctorVerdictTone === "error" ? (
                    <AlertCircle className="h-5 w-5" />
                  ) : doctorVerdictTone === "warning" ? (
                    <TriangleAlert className="h-5 w-5" />
                  ) : (
                    <ShieldCheck className="h-5 w-5" />
                  )}
                </div>
                <div>
                  <div className="text-[14px] font-semibold text-[var(--text-primary)]">
                    {snap.isRunningDiagnostics
                      ? "正在检测本地环境…"
                      : errCount > 0
                        ? `发现 ${errCount} 项异常需要处理`
                        : warnCount > 0
                          ? `环境可用，有 ${warnCount} 项提示`
                          : "全部检测项通过"}
                  </div>
                  <div className="apple-numeric mt-0.5 text-[12px] text-[var(--text-muted)]">
                    通过 {okCount} · 警告 {warnCount} · 异常 {errCount} · 本地存储{" "}
                    {formatBytes(snap.storageFootprintBytes)}
                  </div>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  onClick={() => api.revealDataDirectory()}
                  className="btn-secondary inline-flex cursor-pointer items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
                >
                  <FolderOpen className="h-3.5 w-3.5" />
                  <span>打开目录</span>
                </button>
                <button
                  type="button"
                  onClick={copyDoctorReport}
                  className="btn-secondary inline-flex cursor-pointer items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
                >
                  {copiedReport ? (
                    <Check className="h-3.5 w-3.5 text-[#34c759]" />
                  ) : (
                    <Copy className="h-3.5 w-3.5" />
                  )}
                  <span>{copiedReport ? "已复制" : "复制报告"}</span>
                </button>
                <button
                  type="button"
                  onClick={() => api.runDiagnostics()}
                  disabled={snap.isRunningDiagnostics}
                  className="btn-primary inline-flex cursor-pointer items-center gap-1.5 rounded-[8px] px-3.5 py-1.5 text-[12px] font-semibold disabled:cursor-not-allowed disabled:opacity-55"
                >
                  <RefreshCw
                    className={`h-3.5 w-3.5 ${snap.isRunningDiagnostics ? "animate-spin" : ""}`}
                  />
                  <span>重新检测</span>
                </button>
              </div>
            </div>

            <SettingSection title="检测明细">
              {snap.diagnostics.length === 0 ? (
                <div className="flex items-center justify-center gap-2 px-4 py-10 text-[12.5px] text-[var(--text-muted)]">
                  <RefreshCw
                    className={`h-4 w-4 ${snap.isRunningDiagnostics ? "animate-spin" : ""}`}
                  />
                  <span>{snap.isRunningDiagnostics ? "正在扫描宿主与凭据目录…" : "暂无检测结果"}</span>
                </div>
              ) : (
                snap.diagnostics.map((item) => {
                  const badge =
                    item.severity === "ok"
                      ? {
                          text: "正常",
                          cls: "bg-[#34c759]/12 text-[#1f7a34] dark:bg-[#30d158]/18 dark:text-[#30d158]",
                          iconCls:
                            "bg-[#34c759]/10 text-[#1f7a34] dark:bg-[#30d158]/15 dark:text-[#30d158]",
                        }
                      : item.severity === "warning"
                        ? {
                            text: "警告",
                            cls: "bg-[#ff9500]/12 text-[#b85a00] dark:bg-[#ff9f0a]/18 dark:text-[#ffb340]",
                            iconCls:
                              "bg-[#ff9500]/10 text-[#c25e00] dark:bg-[#ff9f0a]/15 dark:text-[#ffb340]",
                          }
                        : {
                            text: "异常",
                            cls: "bg-[#ff3b30]/12 text-[#d70015] dark:bg-[#ff453a]/18 dark:text-[#ff6961]",
                            iconCls:
                              "bg-[#ff3b30]/10 text-[#d70015] dark:bg-[#ff453a]/15 dark:text-[#ff6961]",
                          };

                  return (
                    <div key={item.id} className="flex items-start gap-3 px-4 py-3.5">
                      <div
                        className={`mt-0.5 flex h-7 w-7 shrink-0 items-center justify-center rounded-[8px] ${badge.iconCls}`}
                      >
                        {item.severity === "ok" ? (
                          <CheckCircle2 className="h-4 w-4" />
                        ) : item.severity === "warning" ? (
                          <TriangleAlert className="h-4 w-4" />
                        ) : (
                          <AlertCircle className="h-4 w-4" />
                        )}
                      </div>
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center justify-between gap-3">
                          <div className="text-[13px] font-medium text-[var(--text-primary)]">
                            {item.title}
                          </div>
                          <span
                            className={`shrink-0 rounded-full px-2 py-[1px] text-[11px] font-medium ${badge.cls}`}
                          >
                            {badge.text}
                          </span>
                        </div>
                        <div className="mt-1 select-text break-all font-mono text-[11.5px] leading-[1.45] text-[var(--text-secondary)]">
                          {item.detail}
                        </div>
                      </div>
                    </div>
                  );
                })
              )}
            </SettingSection>
          </>
        )}

        {tab === "about" && (
          <>
            <div className="surface-card flex flex-wrap items-center justify-between gap-4 rounded-[14px] px-5 py-4">
              <div className="flex items-center gap-4">
                <div className="flex h-[56px] w-[56px] shrink-0 items-center justify-center rounded-[14px] border border-[var(--border-hairline)] bg-gradient-to-b from-white to-[#eef4ff] shadow-[0_3px_10px_rgba(0,102,204,0.10)] dark:from-[#3a3a3e] dark:to-[#28282c]">
                  <BrandMark size={38} />
                </div>
                <div>
                  <h2 className="text-[17px] font-semibold tracking-[-0.02em] text-[var(--text-primary)]">
                    Antigravity Manager
                  </h2>
                  <p className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                    跨平台多账号配额控制台 · 零代理只读遥测 · 附带独立 agm CLI
                  </p>
                </div>
              </div>
              <div className="apple-numeric inline-flex flex-wrap items-center gap-1.5 rounded-full border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1 text-[11.5px] font-medium text-[var(--text-secondary)]">
                <span>v{snap.appVersion}</span>
                <span className="opacity-40">·</span>
                <span>{isMac ? "macOS" : snap.platform.toUpperCase()}</span>
                <span className="opacity-40">·</span>
                <span>Hub v{snap.hubFingerprint.version}</span>
              </div>
            </div>

            <section className="space-y-1.5">
              <h2 className="px-1 text-[12px] font-semibold tracking-[-0.01em] text-[var(--text-secondary)]">
                本地宿主状态
              </h2>
              <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
                {INDIVIDUAL_HOSTS.map((h) => {
                  const st = snap.hostStatuses.find((s) => s.host === h);
                  return (
                    <div
                      key={h}
                      className="surface-card flex items-center gap-2.5 rounded-[12px] px-3 py-2.5"
                    >
                      <HostAvatar host={h} size={20} dimmed={!st?.installed} />
                      <div className="min-w-0">
                        <div className="truncate text-[12.5px] font-medium text-[var(--text-primary)]">
                          {HOST_LABELS[h].short}
                        </div>
                        <div className="mt-0.5 flex items-center gap-1.5 text-[11px] text-[var(--text-muted)]">
                          <span
                            className={`h-[6px] w-[6px] shrink-0 rounded-full ${
                              st?.running
                                ? "bg-[#34c759]"
                                : st?.installed
                                  ? "bg-black/45 dark:bg-white/50"
                                  : "border border-black/25 bg-transparent dark:border-white/30"
                            }`}
                          />
                          <span>
                            {st?.running ? "运行中" : st?.installed ? "已安装" : "未检测"}
                          </span>
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            </section>

            <SettingSection title="快捷键">
              {shortcutItems.map((item) => (
                <div
                  key={item.label}
                  className="flex items-center justify-between gap-4 px-4 py-2 text-[12.5px]"
                >
                  <span className="text-[var(--text-primary)]">{item.label}</span>
                  <div className="flex items-center gap-1">
                    {item.keys.map((k) => (
                      <KeyCap key={k}>{k}</KeyCap>
                    ))}
                  </div>
                </div>
              ))}
            </SettingSection>

            <SettingSection title="数据安全与本地存储">
              <div className="space-y-2.5 px-4 py-3.5">
                <p className="text-[12px] leading-[1.5] text-[var(--text-secondary)]">
                  所有账号凭据均以原子文件存储在本地目录（目录权限 0700 / 文件权限 0600）。不开启本地 HTTP 代理，不上传任何对话日志。
                </p>
                <div className="flex flex-wrap items-center gap-2">
                  <code className="min-w-0 flex-1 select-text truncate rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-1.5 font-mono text-[11.5px] text-[var(--text-primary)]">
                    {snap.dataDir}
                  </code>
                  <button
                    type="button"
                    onClick={() => api.revealDataDirectory()}
                    className="btn-secondary inline-flex shrink-0 cursor-pointer items-center gap-1.5 rounded-[8px] px-2.5 py-1.5 text-[12px] font-medium"
                  >
                    <FolderOpen className="h-3.5 w-3.5" />
                    <span>打开目录</span>
                  </button>
                  <button
                    type="button"
                    onClick={copyDataDir}
                    className="btn-secondary inline-flex shrink-0 cursor-pointer items-center gap-1.5 rounded-[8px] px-2.5 py-1.5 text-[12px] font-medium"
                  >
                    {copiedDataDir ? (
                      <Check className="h-3.5 w-3.5 text-[#34c759]" />
                    ) : (
                      <Copy className="h-3.5 w-3.5" />
                    )}
                    <span>{copiedDataDir ? "已复制" : "复制路径"}</span>
                  </button>
                </div>
              </div>
            </SettingSection>
          </>
        )}
      </div>
    </div>
  );
}

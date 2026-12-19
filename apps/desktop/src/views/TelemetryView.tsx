import { useEffect, useMemo, useRef, useState } from "react";
import { save as saveDialog } from "@tauri-apps/plugin-dialog";
import {
  BarChart3,
  Check,
  Copy,
  Download,
  Image as ImageIcon,
  Layers,
  RefreshCw,
  TrendingUp,
  X,
} from "lucide-react";
import { api } from "../api";
import type { TelemetryRange, TelemetrySnapshot } from "../types";
import { formatCompactNumber } from "../utils/format";

type ChartMode = "bars" | "curve" | "cache";
type DetailTab = "models" | "tools" | "workspaces" | "turns";
type PosterThemeKey = "light" | "obsidian" | "graphite" | "slate";

const POSTER_THEMES: Record<
  PosterThemeKey,
  {
    name: string;
    bg: string;
    card: string;
    border: string;
    text: string;
    muted: string;
    accent: string;
    secondary: string;
  }
> = {
  light: {
    name: "浅色精密",
    bg: "#F6F7F9",
    card: "#FFFFFF",
    border: "rgba(15,23,42,0.10)",
    text: "#111827",
    muted: "#5B6472",
    accent: "#2563EB",
    secondary: "#D97757",
  },
  obsidian: {
    name: "深邃黑曜",
    bg: "#111214",
    card: "#18191D",
    border: "rgba(255,255,255,0.09)",
    text: "#F3F4F6",
    muted: "#8E95A3",
    accent: "#60A5FA",
    secondary: "#F09574",
  },
  graphite: {
    name: "石墨灰岩",
    bg: "#18181B",
    card: "#232329",
    border: "rgba(255,255,255,0.10)",
    text: "#FAFAFA",
    muted: "#A1A1AA",
    accent: "#34D399",
    secondary: "#FBBF24",
  },
  slate: {
    name: "午夜石板",
    bg: "#0F172A",
    card: "#1E293B",
    border: "rgba(148,163,184,0.18)",
    text: "#F1F5F9",
    muted: "#94A3B8",
    accent: "#60A5FA",
    secondary: "#F09574",
  },
};

const RANGE_OPTIONS: [TelemetryRange, string][] = [
  ["today", "今日"],
  ["sevenDays", "7 天"],
  ["thirtyDays", "30 天"],
  ["all", "全部"],
];

function buildSmoothPath(points: { x: number; y: number }[]): string {
  if (points.length === 0) return "";
  if (points.length === 1) return `M ${points[0].x} ${points[0].y}`;
  let d = `M ${points[0].x.toFixed(1)} ${points[0].y.toFixed(1)}`;
  for (let i = 0; i < points.length - 1; i++) {
    const p0 = points[Math.max(i - 1, 0)];
    const p1 = points[i];
    const p2 = points[i + 1];
    const p3 = points[Math.min(i + 2, points.length - 1)];
    const cp1x = p1.x + (p2.x - p0.x) / 6;
    const cp1y = p1.y + (p2.y - p0.y) / 6;
    const cp2x = p2.x - (p3.x - p1.x) / 6;
    const cp2y = p2.y - (p3.y - p1.y) / 6;
    d += ` C ${cp1x.toFixed(1)} ${cp1y.toFixed(1)}, ${cp2x.toFixed(1)} ${cp2y.toFixed(1)}, ${p2.x.toFixed(1)} ${p2.y.toFixed(1)}`;
  }
  return d;
}

function renderPosterToCanvas(
  canvas: HTMLCanvasElement,
  data: TelemetrySnapshot,
  themeKey: PosterThemeKey,
  rangeLabel: string,
) {
  const W = 2560;
  const H = 1440;
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  const th = POSTER_THEMES[themeKey];

  ctx.fillStyle = th.bg;
  ctx.fillRect(0, 0, W, H);

  const drawCard = (x: number, y: number, w: number, h: number, r = 24) => {
    ctx.beginPath();
    ctx.roundRect(x, y, w, h, r);
    ctx.fillStyle = th.card;
    ctx.fill();
    ctx.strokeStyle = th.border;
    ctx.lineWidth = 2;
    ctx.stroke();
  };

  ctx.fillStyle = th.text;
  ctx.font = "700 52px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.fillText("Antigravity Manager · 本地遥测报告", 100, 128);

  ctx.fillStyle = th.muted;
  ctx.font = "500 28px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.fillText(
    `零代理只读统计 · 区间：${rangeLabel} · 扫描 ${data.scanned_files} 份日志 · ${new Date().toLocaleDateString("zh-CN")}`,
    100,
    176,
  );

  const totalTokens =
    data.total_input_tokens + data.total_output_tokens + data.total_cache_tokens;
  const cacheDenom = data.total_input_tokens + data.total_cache_tokens;
  const cacheHit = cacheDenom > 0 ? (data.total_cache_tokens / cacheDenom) * 100 : 0;

  const kpis = [
    { label: "总 Token 吞吐", value: formatCompactNumber(totalTokens), sub: `${data.total_turns} 回合` },
    { label: "缓存命中率", value: `${cacheHit.toFixed(1)}%`, sub: `复用 ${formatCompactNumber(data.total_cache_tokens)}` },
    { label: "平均生成速率", value: `${data.avg_tps.toFixed(1)} tok/s`, sub: `思考 ${formatCompactNumber(data.total_thinking_tokens)}` },
    { label: "模型与工具活跃", value: `${data.models.length} 模型`, sub: `${data.tools.reduce((s, t) => s + t.calls, 0)} 次工具调用` },
  ];

  kpis.forEach((k, i) => {
    const x = 100 + i * 600;
    drawCard(x, 224, 560, 210);
    ctx.fillStyle = th.muted;
    ctx.font = "600 26px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText(k.label, x + 40, 286);

    ctx.fillStyle = i === 0 ? th.accent : i === 1 ? th.secondary : th.text;
    ctx.font = "700 60px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText(k.value, x + 40, 364);

    ctx.fillStyle = th.muted;
    ctx.font = "500 24px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText(k.sub, x + 40, 408);
  });

  drawCard(100, 474, 1520, 840);
  ctx.fillStyle = th.text;
  ctx.font = "700 34px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.fillText("24 小时 Token 分布（缓存复用 vs 新增消耗）", 148, 544);

  const chartX = 160;
  const chartY = 604;
  const chartW = 1400;
  const chartH = 610;
  const maxVal = Math.max(...data.hourly_buckets.map((b) => b.total_tokens), 1);

  for (let i = 0; i < 4; i++) {
    const gy = chartY + (chartH / 4) * i;
    ctx.strokeStyle = th.border;
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(chartX, gy);
    ctx.lineTo(chartX + chartW, gy);
    ctx.stroke();
  }

  const slot = chartW / 24;
  data.hourly_buckets.forEach((b, i) => {
    const totalH = (b.total_tokens / maxVal) * (chartH - 20);
    const cacheH = b.total_tokens > 0 ? (b.cache_tokens / b.total_tokens) * totalH : 0;
    const bx = chartX + i * slot + 8;
    const bw = slot - 16;

    if (totalH > 0) {
      ctx.fillStyle = th.accent;
      ctx.beginPath();
      ctx.roundRect(bx, chartY + chartH - totalH, bw, totalH, 8);
      ctx.fill();

      if (cacheH > 2) {
        ctx.fillStyle = th.secondary;
        ctx.beginPath();
        ctx.roundRect(bx, chartY + chartH - cacheH, bw, cacheH, 8);
        ctx.fill();
      }
    }

    if (i % 3 === 0) {
      ctx.fillStyle = th.muted;
      ctx.font = "500 22px -apple-system, BlinkMacSystemFont, sans-serif";
      ctx.fillText(`${String(i).padStart(2, "0")}:00`, bx - 4, chartY + chartH + 42);
    }
  });

  drawCard(1660, 474, 800, 840);
  ctx.fillStyle = th.text;
  ctx.font = "700 34px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.fillText("主力模型排行", 1708, 544);

  const topModels = data.models.slice(0, 7);
  const maxModelTokens = Math.max(
    ...topModels.map((m) => m.input_tokens + m.output_tokens + m.cache_tokens),
    1,
  );
  topModels.forEach((m, idx) => {
    const y = 616 + idx * 96;
    const mTotal = m.input_tokens + m.output_tokens + m.cache_tokens;
    ctx.fillStyle = th.text;
    ctx.font = "600 25px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText(m.model.slice(0, 28), 1708, y);

    ctx.fillStyle = th.muted;
    ctx.font = "500 22px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText(`${formatCompactNumber(mTotal)} · ${m.avg_tps.toFixed(1)} tok/s`, 2130, y);

    ctx.fillStyle = `${th.muted}25`;
    ctx.beginPath();
    ctx.roundRect(1708, y + 18, 704, 16, 8);
    ctx.fill();

    ctx.fillStyle = idx % 2 === 0 ? th.accent : th.secondary;
    ctx.beginPath();
    ctx.roundRect(1708, y + 18, Math.max((mTotal / maxModelTokens) * 704, 12), 16, 8);
    ctx.fill();
  });

  ctx.fillStyle = th.muted;
  ctx.font = "500 22px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.fillText("Antigravity Manager · Rust Cross-Platform", 100, 1388);
}

export function TelemetryView({
  initialToday,
}: {
  initialToday: TelemetrySnapshot;
}) {
  const [range, setRange] = useState<TelemetryRange>("today");
  const [data, setData] = useState<TelemetrySnapshot>(initialToday);
  const [loading, setLoading] = useState(false);
  const [chartMode, setChartMode] = useState<ChartMode>("bars");
  const [detailTab, setDetailTab] = useState<DetailTab>("models");
  const [hoveredHour, setHoveredHour] = useState<number | null>(null);
  const [hoveredDonut, setHoveredDonut] = useState<string | null>(null);

  const [posterOpen, setPosterOpen] = useState(false);
  const [posterTheme, setPosterTheme] = useState<PosterThemeKey>("obsidian");
  const [copiedPoster, setCopiedPoster] = useState(false);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  const loadRange = async (r: TelemetryRange) => {
    setRange(r);
    setLoading(true);
    try {
      const snap = await api.fetchTelemetry(r);
      setData(snap);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (range === "today") setData(initialToday);
  }, [initialToday, range]);

  useEffect(() => {
    if (posterOpen && canvasRef.current) {
      const label = RANGE_OPTIONS.find(([r]) => r === range)?.[1] ?? "今日";
      renderPosterToCanvas(canvasRef.current, data, posterTheme, label);
    }
  }, [posterOpen, posterTheme, data, range]);

  const totalTokens =
    data.total_input_tokens + data.total_output_tokens + data.total_cache_tokens;
  const cacheDenom = data.total_input_tokens + data.total_cache_tokens;
  const cacheHitRate = cacheDenom > 0 ? (data.total_cache_tokens / cacheDenom) * 100 : 0;

  const maxHourly = Math.max(...data.hourly_buckets.map((b) => b.total_tokens), 1);
  const peakBucket = useMemo(() => {
    return data.hourly_buckets.reduce(
      (best, cur) => (cur.total_tokens > best.total_tokens ? cur : best),
      data.hourly_buckets[0] ?? { hour: 0, total_tokens: 0, cache_tokens: 0, turns: 0 },
    );
  }, [data.hourly_buckets]);

  const curvePoints = useMemo(() => {
    const W = 720;
    const H = 190;
    return data.hourly_buckets.map((b, i) => ({
      x: 24 + (i / 23) * (W - 48),
      y: H - 24 - (b.total_tokens / maxHourly) * (H - 44),
      bucket: b,
    }));
  }, [data.hourly_buckets, maxHourly]);

  const donutSegments = useMemo(() => {
    const segs = [
      { key: "cache", label: "缓存复用", value: data.total_cache_tokens, color: "#ff9500" },
      { key: "input", label: "新增输入", value: data.total_input_tokens, color: "#007aff" },
      { key: "output", label: "模型输出", value: data.total_output_tokens, color: "#34c759" },
      { key: "thinking", label: "思考推理", value: data.total_thinking_tokens, color: "#af52de" },
    ];
    const sum = segs.reduce((acc, s) => acc + s.value, 0) || 1;
    let accum = 0;
    return segs.map((s) => {
      const frac = s.value / sum;
      const start = accum;
      accum += frac;
      return { ...s, frac, start };
    });
  }, [data]);

  const recentMeasured = useMemo(
    () => [...data.recent_turns].filter((t) => t.tps > 0).slice(0, 28).reverse(),
    [data.recent_turns],
  );

  const handleSavePoster = async () => {
    if (!canvasRef.current) return;
    const path = await saveDialog({
      defaultPath: `antigravity-telemetry-${range}-2x.png`,
      filters: [{ name: "PNG Image", extensions: ["png"] }],
    });
    if (!path) return;
    await api.savePngBase64ToFile(path, canvasRef.current.toDataURL("image/png"));
  };

  const handleCopyPoster = async () => {
    if (!canvasRef.current) return;
    canvasRef.current.toBlob(async (blob) => {
      if (!blob) return;
      try {
        await navigator.clipboard.write([new ClipboardItem({ "image/png": blob })]);
        setCopiedPoster(true);
        setTimeout(() => setCopiedPoster(false), 1800);
      } catch {
        // Ignore clipboard denial
      }
    }, "image/png");
  };

  const activeDonut = donutSegments.find((s) => s.key === hoveredDonut);

  return (
    <div className="animate-fade-up space-y-3.5">
      {/* Apple Top Segmented Bar */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="apple-segmented flex h-[32px] items-center text-[12px] font-medium">
            {RANGE_OPTIONS.map(([r, label]) => (
              <button
                key={r}
                type="button"
                onClick={() => loadRange(r)}
                className={`h-full cursor-pointer rounded-[7px] px-3 transition ${
                  range === r
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                {label}
              </button>
            ))}
          </div>
          <span className="apple-numeric text-[12px] text-[var(--text-muted)]">
            只读扫描 {data.scanned_files} 份本地会话日志
          </span>
        </div>

        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => loadRange(range)}
            disabled={loading}
            className="btn-secondary inline-flex h-[32px] cursor-pointer items-center gap-1.5 rounded-full px-3.5 text-[12px] font-medium"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? "animate-spin" : ""}`} />
            <span>重新扫描</span>
          </button>
          <button
            type="button"
            onClick={() => setPosterOpen(true)}
            className="btn-primary inline-flex h-[32px] cursor-pointer items-center gap-1.5 rounded-full px-4 text-[12px] font-semibold"
          >
            <ImageIcon className="h-3.5 w-3.5" />
            <span>导出 2x 海报</span>
          </button>
        </div>
      </div>

      {/* Elevated Apple Grouped 4-Column KPI Summary Card */}
      <section className="surface-card grid grid-cols-2 gap-y-3 rounded-[14px] px-4 py-3.5 md:grid-cols-4 md:divide-x md:divide-[var(--border-hairline)]">
        <div className="pr-3 md:px-4 md:first:pl-1">
          <div className="text-[12px] font-medium text-[var(--text-muted)]">总 Token 吞吐</div>
          <div className="apple-numeric mt-1.5 text-[25px] font-semibold leading-none text-[var(--text-primary)]">
            {formatCompactNumber(totalTokens)}
          </div>
          <div className="apple-numeric mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            {data.total_turns} 回合 · 思考 {formatCompactNumber(data.total_thinking_tokens)}
          </div>
        </div>

        <div className="pl-3 md:px-4">
          <div className="text-[12px] font-medium text-[var(--text-muted)]">缓存命中率</div>
          <div className="apple-numeric mt-1.5 text-[25px] font-semibold leading-none text-[var(--text-primary)]">
            {cacheHitRate.toFixed(1)}%
          </div>
          <div className="apple-numeric mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            复用 {formatCompactNumber(data.total_cache_tokens)} / 新增{" "}
            {formatCompactNumber(data.total_input_tokens)}
          </div>
        </div>

        <div className="pr-3 md:px-4">
          <div className="text-[12px] font-medium text-[var(--text-muted)]">平均生成速率</div>
          <div className="apple-numeric mt-1.5 text-[25px] font-semibold leading-none text-[var(--text-primary)]">
            {data.avg_tps.toFixed(1)}
            <span className="ml-1 text-[13px] font-normal text-[var(--text-muted)]">tok/s</span>
          </div>
          <div className="apple-numeric mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            累计输出 {formatCompactNumber(data.total_output_tokens)}
          </div>
        </div>

        <div className="pl-3 md:px-4 md:last:pr-1">
          <div className="text-[12px] font-medium text-[var(--text-muted)]">首字延迟 & 工具</div>
          <div className="apple-numeric mt-1.5 text-[25px] font-semibold leading-none text-[var(--text-primary)]">
            {data.avg_ttft_ms > 0 ? (
              <>
                {data.avg_ttft_ms}
                <span className="ml-1 text-[13px] font-normal text-[var(--text-muted)]">ms</span>
              </>
            ) : (
              "—"
            )}
          </div>
          <div className="apple-numeric mt-1.5 text-[11.5px] text-[var(--text-secondary)]">
            {data.tools.reduce((s, t) => s + t.calls, 0)} 次工具调用（{data.tools.length} 类）
          </div>
        </div>
      </section>

      {/* 24h 3-Mode Interactive Chart (Apple Screen Time / Battery Blue Style) */}
      <section className="surface-card rounded-[14px] px-4 py-3.5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="text-[14.5px] font-semibold tracking-[-0.015em]">24 小时 Token 分布</h2>
            <p className="apple-numeric mt-0.5 text-[12px] text-[var(--text-secondary)]">
              峰值时段：{String(peakBucket.hour).padStart(2, "0")}:00（
              {formatCompactNumber(peakBucket.total_tokens)} Tokens · {peakBucket.turns} 回合）
            </p>
          </div>
          <div className="apple-segmented flex text-[12px] font-medium">
            {(
              [
                ["bars", "柱状图", BarChart3],
                ["curve", "趋势曲线", TrendingUp],
                ["cache", "缓存堆叠", Layers],
              ] as const
            ).map(([m, label, Icon]) => (
              <button
                key={m}
                type="button"
                onClick={() => setChartMode(m)}
                className={`inline-flex items-center gap-1 rounded-[7px] px-2.5 py-1 transition ${
                  chartMode === m
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                <Icon className="h-3.5 w-3.5" />
                <span>{label}</span>
              </button>
            ))}
          </div>
        </div>

        <div className="relative mt-2.5">
          {hoveredHour != null && data.hourly_buckets[hoveredHour] && (
            <div className="glass-pill apple-numeric pointer-events-none absolute right-2 top-0 z-10 rounded-[9px] px-3 py-1.5 text-[12px]">
              <span className="font-semibold">
                {String(hoveredHour).padStart(2, "0")}:00
              </span>{" "}
              · 总计 {formatCompactNumber(data.hourly_buckets[hoveredHour].total_tokens)} · 缓存{" "}
              {formatCompactNumber(data.hourly_buckets[hoveredHour].cache_tokens)} ·{" "}
              {data.hourly_buckets[hoveredHour].turns} 回合
            </div>
          )}

          {chartMode === "curve" ? (
            <svg viewBox="0 0 720 190" className="h-[136px] w-full">
              <defs>
                <linearGradient id="curveAreaCalm" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="#007aff" stopOpacity="0.22" />
                  <stop offset="100%" stopColor="#007aff" stopOpacity="0.01" />
                </linearGradient>
              </defs>
              <path
                d={`${buildSmoothPath(curvePoints)} L 696 166 L 24 166 Z`}
                fill="url(#curveAreaCalm)"
              />
              <path
                d={buildSmoothPath(curvePoints)}
                fill="none"
                stroke="#007aff"
                strokeWidth="2.2"
                strokeLinecap="round"
              />
              {curvePoints.map((pt, idx) => (
                <g
                  key={idx}
                  onMouseEnter={() => setHoveredHour(idx)}
                  onMouseLeave={() => setHoveredHour(null)}
                >
                  <rect
                    x={pt.x - 14}
                    y={0}
                    width={28}
                    height={190}
                    fill="transparent"
                    className="cursor-crosshair"
                  />
                  {hoveredHour === idx && (
                    <line
                      x1={pt.x}
                      y1={14}
                      x2={pt.x}
                      y2={166}
                      stroke="#007aff"
                      strokeDasharray="3 3"
                      strokeOpacity={0.5}
                    />
                  )}
                  {(hoveredHour === idx ||
                    (peakBucket.total_tokens > 0 && idx === peakBucket.hour)) && (
                    <circle
                      cx={pt.x}
                      cy={pt.y}
                      r={hoveredHour === idx ? 4.5 : 3.5}
                      fill={idx === peakBucket.hour ? "#ff9500" : "#007aff"}
                    />
                  )}
                  {idx % 3 === 0 && (
                    <text
                      x={pt.x}
                      y={184}
                      textAnchor="middle"
                      fontSize="11"
                      fill="var(--text-muted)"
                    >
                      {String(idx).padStart(2, "0")}
                    </text>
                  )}
                </g>
              ))}
            </svg>
          ) : (
            <div className="flex h-[136px] items-end gap-1.5 pt-2">
              {data.hourly_buckets.map((b, idx) => {
                const pct = (b.total_tokens / maxHourly) * 100;
                const cachePct = b.total_tokens > 0 ? (b.cache_tokens / b.total_tokens) * 100 : 0;
                const isPeak = peakBucket.total_tokens > 0 && b.hour === peakBucket.hour;
                const isHover = hoveredHour === idx;
                return (
                  <div
                    key={b.hour}
                    onMouseEnter={() => setHoveredHour(idx)}
                    onMouseLeave={() => setHoveredHour(null)}
                    className="flex h-full flex-1 flex-col items-center justify-end gap-1.5"
                  >
                    <div className="relative flex w-full flex-1 items-end">
                      <div
                        className="relative w-full overflow-hidden rounded-t-[5px] transition-all duration-200"
                        style={{
                          height: b.total_tokens > 0 ? `${Math.max(pct, 4)}%` : "2px",
                          backgroundColor:
                            b.total_tokens === 0
                              ? "rgba(118,118,128,0.16)"
                              : chartMode === "cache"
                                ? "#007aff"
                                : isPeak || isHover
                                  ? "#007aff"
                                  : "rgba(0,122,255,0.28)",
                        }}
                      >
                        {chartMode === "cache" && b.cache_tokens > 0 && (
                          <div
                            className="absolute inset-x-0 bottom-0"
                            style={{
                              height: `${cachePct}%`,
                              backgroundColor: "#ff9500",
                            }}
                          />
                        )}
                      </div>
                    </div>
                    <span className="apple-numeric h-4 text-[11px] leading-4 text-[var(--text-muted)]">
                      {idx % 3 === 0 ? `${String(idx).padStart(2, "0")}` : ""}
                    </span>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </section>

      {/* Donut + TPS Trend (fits cleanly inside 1220x780 viewport with bottom breathing room) */}
      <section className="grid grid-cols-1 gap-3.5 lg:grid-cols-12">
        <div className="surface-card flex flex-col justify-between rounded-[14px] px-4 py-3.5 lg:col-span-5">
          <h3 className="text-[13.5px] font-semibold">Token 构成分布</h3>
          <div className="mt-2.5 flex items-center justify-around gap-4">
            <div className="relative h-[120px] w-[120px]">
              <svg viewBox="0 0 120 120" className="-rotate-90">
                {donutSegments.map((seg) => {
                  const r = 44;
                  const c = 2 * Math.PI * r;
                  const len = Math.max(seg.frac * c - 2, 0);
                  const offset = -seg.start * c;
                  const active = hoveredDonut === seg.key;
                  return (
                    <circle
                      key={seg.key}
                      cx="60"
                      cy="60"
                      r={r}
                      fill="none"
                      stroke={seg.color}
                      strokeWidth={active ? 14 : 10}
                      strokeDasharray={`${len} ${c}`}
                      strokeDashoffset={offset}
                      className="cursor-pointer transition-all duration-200"
                      onMouseEnter={() => setHoveredDonut(seg.key)}
                      onMouseLeave={() => setHoveredDonut(null)}
                    />
                  );
                })}
              </svg>
              <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center text-center">
                <span className="text-[11px] text-[var(--text-muted)]">
                  {activeDonut ? activeDonut.label : "总计"}
                </span>
                <span className="apple-numeric text-[14.5px] font-semibold">
                  {activeDonut
                    ? formatCompactNumber(activeDonut.value)
                    : formatCompactNumber(totalTokens)}
                </span>
              </div>
            </div>
            <div className="space-y-1.5 text-[12px]">
              {donutSegments.map((seg) => (
                <div
                  key={seg.key}
                  onMouseEnter={() => setHoveredDonut(seg.key)}
                  onMouseLeave={() => setHoveredDonut(null)}
                  className="flex cursor-pointer items-center justify-between gap-4 rounded-md px-2 py-1 hover:bg-[var(--bg-hover)]"
                >
                  <span className="inline-flex items-center gap-2 text-[var(--text-secondary)]">
                    <span className="h-2 w-2 rounded-full" style={{ background: seg.color }} />
                    <span>{seg.label}</span>
                  </span>
                  <span className="apple-numeric font-semibold">
                    {(seg.frac * 100).toFixed(1)}%
                  </span>
                </div>
              ))}
            </div>
          </div>
        </div>

        <div className="surface-card rounded-[14px] px-4 py-3.5 lg:col-span-7">
          <div className="flex items-center justify-between">
            <h3 className="text-[13.5px] font-semibold">近期会话速率与缓存命中趋势</h3>
            <span className="apple-numeric text-[12px] text-[var(--text-muted)]">
              均值 {data.avg_tps.toFixed(1)} tok/s
            </span>
          </div>

          {recentMeasured.length < 2 ? (
            <div className="flex h-[118px] items-center justify-center text-[12.5px] text-[var(--text-muted)]">
              当前区间尚无足够带耗时样本的回合
            </div>
          ) : (
            <svg viewBox="0 0 560 156" className="mt-1.5 h-[118px] w-full">
              {(() => {
                const maxTps = Math.ceil(Math.max(...recentMeasured.map((t) => t.tps), 10) / 20) * 20;
                const left = 36;
                const right = 520;
                const plotW = right - left;
                const top = 16;
                const bottom = 124;
                const plotH = bottom - top;
                const tpsPts = recentMeasured.map((t, i) => ({
                  x: left + (i / (recentMeasured.length - 1)) * plotW,
                  y: bottom - (t.tps / maxTps) * plotH,
                }));
                const cachePts = recentMeasured.map((t, i) => {
                  const denom = t.input_tokens + t.cache_tokens;
                  const hit = denom > 0 ? (t.cache_tokens / denom) * 100 : 0;
                  return {
                    x: left + (i / (recentMeasured.length - 1)) * plotW,
                    y: bottom - (hit / 100) * plotH,
                  };
                });
                const avgY = bottom - (data.avg_tps / maxTps) * plotH;
                const midY = top + plotH / 2;
                return (
                  <>
                    {/* Hairline reference gridlines */}
                    {[top, midY, bottom].map((gy, idx) => (
                      <line
                        key={idx}
                        x1={left}
                        y1={gy}
                        x2={right}
                        y2={gy}
                        stroke="currentColor"
                        strokeOpacity={0.09}
                      />
                    ))}
                    {/* Left axis: tok/s */}
                    <text x={left - 6} y={top + 4} textAnchor="end" fontSize="11" fill="var(--text-muted)">
                      {maxTps}
                    </text>
                    <text x={left - 6} y={midY + 4} textAnchor="end" fontSize="11" fill="var(--text-muted)">
                      {Math.round(maxTps / 2)}
                    </text>
                    <text x={left - 6} y={bottom + 4} textAnchor="end" fontSize="11" fill="var(--text-muted)">
                      0
                    </text>
                    {/* Right axis: cache % */}
                    <text x={right + 6} y={top + 4} textAnchor="start" fontSize="11" fill="var(--text-muted)">
                      100%
                    </text>
                    <text x={right + 6} y={midY + 4} textAnchor="start" fontSize="11" fill="var(--text-muted)">
                      50%
                    </text>
                    <text x={right + 6} y={bottom + 4} textAnchor="start" fontSize="11" fill="var(--text-muted)">
                      0%
                    </text>
                    {/* Mean reference line */}
                    <line
                      x1={left}
                      y1={avgY}
                      x2={right}
                      y2={avgY}
                      stroke="#007aff"
                      strokeDasharray="4 4"
                      strokeOpacity={0.45}
                    />
                    <path
                      d={buildSmoothPath(cachePts)}
                      fill="none"
                      stroke="#ff9500"
                      strokeWidth="1.8"
                      strokeOpacity={0.9}
                    />
                    <path
                      d={buildSmoothPath(tpsPts)}
                      fill="none"
                      stroke="#007aff"
                      strokeWidth="2.2"
                    />
                    {/* X-axis span labels */}
                    <text x={left} y={150} textAnchor="start" fontSize="11" fill="var(--text-muted)">
                      较早回合
                    </text>
                    <text x={right} y={150} textAnchor="end" fontSize="11" fill="var(--text-muted)">
                      最近回合
                    </text>
                  </>
                );
              })()}
            </svg>
          )}
          <div className="mt-1 flex items-center gap-4 text-[11.5px] text-[var(--text-muted)]">
            <span className="inline-flex items-center gap-1.5">
              <span className="h-2 w-2 rounded-full bg-[#007aff]" />
              生成速率（tok/s）
            </span>
            <span className="inline-flex items-center gap-1.5">
              <span className="h-2 w-2 rounded-full bg-[#ff9500]" />
              缓存命中（%）
            </span>
          </div>
        </div>
      </section>

      {/* Hairline Tabbed Detail Table */}
      <section className="surface-card overflow-hidden rounded-[14px]">
        <div className="flex items-center border-b border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-2">
          <div className="apple-segmented inline-flex items-center text-[12px] font-medium">
            {(
              [
                ["models", `模型排行（${data.models.length}）`],
                ["tools", `工具调用（${data.tools.length}）`],
                ["workspaces", `工作区（${data.workspaces.length}）`],
                ["turns", `近期流水（${data.recent_turns.length}）`],
              ] as const
            ).map(([k, lbl]) => (
              <button
                key={k}
                type="button"
                onClick={() => setDetailTab(k)}
                className={`cursor-pointer rounded-[7px] px-3 py-1 transition ${
                  detailTab === k
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                {lbl}
              </button>
            ))}
          </div>
        </div>

        <div className="overflow-x-auto px-4 py-3">
          {detailTab === "models" && (
            <table className="w-full text-left text-[12.5px]">
              <thead className="border-b border-[var(--border-hairline)] text-[11.5px] text-[var(--text-muted)]">
                <tr>
                  <th className="pb-2 font-medium">模型</th>
                  <th className="pb-2 text-right font-medium">回合</th>
                  <th className="pb-2 text-right font-medium">总 Token</th>
                  <th className="pb-2 text-right font-medium">缓存复用</th>
                  <th className="pb-2 text-right font-medium">平均速率</th>
                </tr>
              </thead>
              <tbody className="apple-numeric divide-y divide-[var(--border-hairline)]">
                {data.models.slice(0, 12).map((m) => (
                  <tr key={m.model} className="hover:bg-[var(--bg-hover)]/60">
                    <td className="py-2 font-medium">{m.model}</td>
                    <td className="py-2 text-right text-[var(--text-secondary)]">{m.turns}</td>
                    <td className="py-2 text-right font-semibold">
                      {formatCompactNumber(m.input_tokens + m.output_tokens + m.cache_tokens)}
                    </td>
                    <td className="py-2 text-right text-[var(--text-secondary)]">
                      {formatCompactNumber(m.cache_tokens)}
                    </td>
                    <td
                      className="py-2 text-right font-semibold"
                      style={{ color: "var(--accent-gemini)" }}
                    >
                      {m.avg_tps.toFixed(1)} tok/s
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}

          {detailTab === "tools" && (
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
              {data.tools.slice(0, 15).map((t) => (
                <div
                  key={t.name}
                  className="flex items-center justify-between rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-2 text-[12px]"
                >
                  <span className="truncate font-mono">{t.name}</span>
                  <div className="apple-numeric flex items-center gap-2">
                    <span className="font-semibold">{t.calls}</span>
                    {t.errors > 0 && (
                      <span
                        className="rounded-full bg-red-500/12 px-1.5 py-[1px] text-[11px] font-medium"
                        style={{ color: "var(--accent-danger)" }}
                      >
                        失败 {t.errors}
                      </span>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}

          {detailTab === "workspaces" && (
            <table className="w-full text-left text-[12.5px]">
              <thead className="border-b border-[var(--border-hairline)] text-[11.5px] text-[var(--text-muted)]">
                <tr>
                  <th className="pb-2 font-medium">工作区</th>
                  <th className="pb-2 text-right font-medium">会话数</th>
                  <th className="pb-2 text-right font-medium">回合</th>
                  <th className="pb-2 text-right font-medium">总 Token</th>
                  <th className="pb-2 text-right font-medium">主力模型</th>
                </tr>
              </thead>
              <tbody className="apple-numeric divide-y divide-[var(--border-hairline)]">
                {data.workspaces.slice(0, 12).map((w) => (
                  <tr key={w.workspace} className="hover:bg-[var(--bg-hover)]/60">
                    <td className="py-2 font-mono font-medium">{w.workspace}</td>
                    <td className="py-2 text-right">{w.sessions}</td>
                    <td className="py-2 text-right">{w.turns}</td>
                    <td className="py-2 text-right font-semibold">
                      {formatCompactNumber(w.total_tokens)}
                    </td>
                    <td className="py-2 text-right text-[var(--text-secondary)]">{w.top_model}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}

          {detailTab === "turns" && (
            <table className="w-full text-left text-[12px]">
              <thead className="border-b border-[var(--border-hairline)] text-[11.5px] text-[var(--text-muted)]">
                <tr>
                  <th className="pb-2 font-medium">时间</th>
                  <th className="pb-2 font-medium">模型</th>
                  <th className="pb-2 text-right font-medium">输入+缓存</th>
                  <th className="pb-2 text-right font-medium">输出</th>
                  <th className="pb-2 text-right font-medium">速率</th>
                </tr>
              </thead>
              <tbody className="apple-numeric divide-y divide-[var(--border-hairline)]">
                {data.recent_turns.slice(0, 20).map((t) => (
                  <tr key={t.id} className="hover:bg-[var(--bg-hover)]/60">
                    <td className="py-2 text-[var(--text-secondary)]">{t.time_label}</td>
                    <td className="py-2 font-medium">{t.model}</td>
                    <td className="py-2 text-right">
                      {formatCompactNumber(t.input_tokens + t.cache_tokens)}
                    </td>
                    <td className="py-2 text-right">{formatCompactNumber(t.output_tokens)}</td>
                    <td className="py-2 text-right font-semibold" style={{ color: "var(--accent-gemini)" }}>
                      {t.tps > 0 ? `${t.tps.toFixed(1)} tok/s` : "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      </section>

      {/* 2x Retina Poster Export Modal */}
      {posterOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/55 p-5 backdrop-blur-xs">
          <div className="surface-card animate-pop-down w-full max-w-[820px] rounded-[14px] p-5 shadow-2xl">
            <div className="flex items-center justify-between border-b border-[var(--border-hairline)] pb-3">
              <div>
                <h3 className="text-[14px] font-semibold">导出 2x Retina 遥测海报（2560 × 1440）</h3>
                <p className="text-[12px] text-[var(--text-muted)]">
                  选择 4 套主题排版，保存高清 PNG 或复制到剪贴板
                </p>
              </div>
              <button
                type="button"
                aria-label="关闭导出弹窗"
                onClick={() => setPosterOpen(false)}
                className="rounded-lg p-1.5 text-[var(--text-muted)] hover:bg-[var(--bg-hover)]"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            <div className="mt-3 flex flex-wrap items-center gap-2">
              {(Object.keys(POSTER_THEMES) as PosterThemeKey[]).map((k) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => setPosterTheme(k)}
                  className={`rounded-[8px] px-3 py-1.5 text-[12px] font-medium transition ${
                    posterTheme === k ? "btn-primary" : "btn-secondary"
                  }`}
                >
                  {POSTER_THEMES[k].name}
                </button>
              ))}
            </div>

            <div className="mt-3 overflow-hidden rounded-[10px] border border-[var(--border-hairline)]">
              <canvas ref={canvasRef} className="block aspect-video w-full" />
            </div>

            <div className="mt-4 flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={handleCopyPoster}
                className="btn-secondary inline-flex items-center gap-1.5 rounded-[8px] px-3.5 py-2 text-[12px] font-medium"
              >
                {copiedPoster ? (
                  <Check className="h-3.5 w-3.5 text-emerald-500" />
                ) : (
                  <Copy className="h-3.5 w-3.5" />
                )}
                <span>{copiedPoster ? "已复制 PNG" : "复制到剪贴板"}</span>
              </button>
              <button
                type="button"
                onClick={handleSavePoster}
                className="btn-primary inline-flex items-center gap-1.5 rounded-[8px] px-4 py-2 text-[12px] font-semibold"
              >
                <Download className="h-3.5 w-3.5" />
                <span>保存 2560×1440 PNG</span>
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

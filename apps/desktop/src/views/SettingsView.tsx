import { useEffect, useState } from "react";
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
  Sliders,
  Stethoscope,
  TriangleAlert,
} from "lucide-react";
import { api } from "../api";
import { BrandMark, HostAvatar } from "../components/QuotaWidgets";
import type {
  AppConfig,
  AppSnapshot,
  AppThemeMode,
  MenuBarIconStyle,
  ModelPoolPreference,
  QuotaDisplayWindow,
  SwitchStrategy,
} from "../types";
import {
  formatBytes,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  maskEmail,
  POOL_LABELS,
  STRATEGY_LABELS,
  WINDOW_LABELS,
} from "../utils/format";

type SettingsTab = "general" | "monitor" | "hosts" | "doctor" | "about";

const ICON_STYLE_OPTIONS: [MenuBarIconStyle, string][] = [
  ["dual-bars", "双行进度"],
  ["color-spectrum", "彩色双行"],
  ["color-pills", "彩色胶囊"],
  ["dual-rings", "双环仪表"],
  ["vertical-columns", "双柱电平"],
  ["minimal-icon", "纯品牌图标"],
];

function ToggleSwitch({
  checked,
  onChange,
  label,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  label: string;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      onClick={() => onChange(!checked)}
      className={`relative inline-flex h-[22px] w-[38px] shrink-0 cursor-pointer items-center rounded-full transition-colors duration-200 ${
        checked
          ? "bg-[#34c759] dark:bg-[#30d158]"
          : "bg-black/[0.14] dark:bg-white/[0.18]"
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

export function SettingsView({ snap }: { snap: AppSnapshot }) {
  const [tab, setTab] = useState<SettingsTab>("general");
  const [copiedReport, setCopiedReport] = useState(false);

  const [appPath, setAppPath] = useState(snap.config.custom_paths.app_storage_dir ?? "");
  const [idePath, setIdePath] = useState(snap.config.custom_paths.ide_storage_dir ?? "");
  const [acpPath, setAcpPath] = useState(snap.config.custom_paths.acp_dir ?? "");
  const [cliPath, setCliPath] = useState(snap.config.custom_paths.agy_cli_path ?? "");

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

  const okCount = snap.diagnostics.filter((d) => d.severity === "ok").length;
  const warnCount = snap.diagnostics.filter((d) => d.severity === "warning").length;
  const errCount = snap.diagnostics.filter((d) => d.severity === "error").length;
  const sampleEmail = snap.accounts[0]?.email ?? "lin.chen@gmail.com";

  return (
    <div className="animate-fade-up max-w-[780px] space-y-4">
      {/* Apple macOS System Settings Segmented Sub-Navigation */}
      <div className="pb-1">
        <div className="apple-segmented inline-flex flex-wrap items-center text-[12.5px] font-medium">
          {(
            [
              ["general", "外观与隐私", Sliders],
              ["monitor", "轮询与预警", Bell],
              ["hosts", "四宿主路径", Laptop],
              ["doctor", "系统诊断", Stethoscope],
              ["about", "关于", Info],
            ] as const
          ).map(([k, label, Icon]) => (
            <button
              key={k}
              type="button"
              onClick={() => setTab(k)}
              className={`inline-flex items-center gap-1.5 rounded-[7px] px-3 py-1.5 transition ${
                tab === k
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

      {tab === "general" && (
        <div className="space-y-4">
          <div className="surface-card divide-y divide-[var(--border-hairline)] rounded-[14px] text-[13px]">
            <div className="flex flex-wrap items-center justify-between gap-3 p-4">
              <div>
                <div className="font-semibold">全局账号隐私打码</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  同步隐藏主窗口、托盘面板与顶部 HUD 中的邮箱与设备指纹（⇧⌘P / Ctrl+Shift+P）
                </div>
              </div>
              <div className="flex items-center gap-3">
                <span className="inline-flex items-center gap-1.5 rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2.5 py-1 text-[12px]">
                  <span className="text-[11px] text-[var(--text-muted)]">预览</span>
                  <span className="font-mono text-[var(--text-primary)]">
                    {maskEmail(sampleEmail, snap.config.mask_account_info)}
                  </span>
                </span>
                <ToggleSwitch
                  checked={snap.config.mask_account_info}
                  onChange={(v) => patchConfig({ mask_account_info: v })}
                  label="全局账号隐私打码"
                />
              </div>
            </div>

            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">界面主题</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  跟随系统或手动锁定浅色 / 深色模式
                </div>
              </div>
              <div className="apple-segmented flex text-[12px]">
                {(
                  [
                    ["system", "跟随系统"],
                    ["light", "浅色"],
                    ["dark", "深色"],
                  ] as [AppThemeMode, string][]
                ).map(([m, lbl]) => (
                  <button
                    key={m}
                    type="button"
                    onClick={() => patchConfig({ theme: m })}
                    className={`rounded-[7px] px-3 py-1 font-medium transition ${
                      snap.config.theme === m
                        ? "apple-segmented-active font-semibold"
                        : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                    }`}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">主配额显示窗口</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  决定总览指标、列表主进度条与托盘图标优先显示的周期
                </div>
              </div>
              <div className="apple-segmented flex text-[12px]">
                {(["5h", "7d", "bottleneck"] as QuotaDisplayWindow[]).map((w) => (
                  <button
                    key={w}
                    type="button"
                    onClick={() => patchConfig({ quota_display_window: w })}
                    className={`rounded-[7px] px-3 py-1 font-medium transition ${
                      snap.config.quota_display_window === w
                        ? "apple-segmented-active font-semibold"
                        : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                    }`}
                  >
                    {WINDOW_LABELS[w].name}
                  </button>
                ))}
              </div>
            </div>

            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">系统托盘常驻与图标样式</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  动态渲染双池余量图标，关闭主窗口后保留托盘常驻
                </div>
              </div>
              <div className="flex items-center gap-3">
                <select
                  value={snap.config.menu_bar_icon_style}
                  onChange={(e) =>
                    patchConfig({ menu_bar_icon_style: e.target.value as MenuBarIconStyle })
                  }
                  className="btn-secondary select-precision rounded-[9px] px-2.5 py-1.5 text-[12px] font-medium outline-none"
                >
                  {ICON_STYLE_OPTIONS.map(([k, lbl]) => (
                    <option key={k} value={k}>
                      {lbl}
                    </option>
                  ))}
                </select>
                <ToggleSwitch
                  checked={snap.config.menu_bar_enabled}
                  onChange={(v) => patchConfig({ menu_bar_enabled: v })}
                  label="启用系统托盘常驻"
                />
              </div>
            </div>
          </div>
        </div>
      )}

      {tab === "monitor" && (
        <div className="space-y-4">
          <div className="surface-card divide-y divide-[var(--border-hairline)] rounded-[12px] text-[13px]">
            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">后台自动同步</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  定时全量刷新 + 活跃账号 20–45s 自适应监测
                </div>
              </div>
              <div className="flex items-center gap-4 text-[12.5px]">
                <div className="inline-flex items-center gap-2">
                  <span className="text-[var(--text-secondary)]">启动刷新</span>
                  <ToggleSwitch
                    checked={snap.config.startup_refresh}
                    onChange={(v) => patchConfig({ startup_refresh: v })}
                    label="启动时自动刷新配额"
                  />
                </div>
                <div className="inline-flex items-center gap-2">
                  <span className="text-[var(--text-secondary)]">定时轮询</span>
                  <ToggleSwitch
                    checked={snap.config.quota_polling_enabled}
                    onChange={(v) => patchConfig({ quota_polling_enabled: v })}
                    label="定时后台轮询配额"
                  />
                </div>
              </div>
            </div>

            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">轮询间隔与并发数</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  间隔 {snap.config.quota_polling_interval_minutes} 分钟 · 并发{" "}
                  {snap.config.refresh_concurrency} 路
                </div>
              </div>
              <div className="flex items-center gap-2.5 text-[12px]">
                <input
                  type="number"
                  min={1}
                  max={120}
                  value={snap.config.quota_polling_interval_minutes}
                  onChange={(e) =>
                    patchConfig({ quota_polling_interval_minutes: Number(e.target.value) || 10 })
                  }
                  className="w-16 rounded-[7px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-2 py-1 text-center font-mono tabular-nums"
                />
                <span className="text-[var(--text-muted)]">分钟</span>
                <input
                  type="number"
                  min={1}
                  max={20}
                  value={snap.config.refresh_concurrency}
                  onChange={(e) =>
                    patchConfig({ refresh_concurrency: Number(e.target.value) || 12 })
                  }
                  className="w-16 rounded-[7px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-2 py-1 text-center font-mono tabular-nums"
                />
                <span className="text-[var(--text-muted)]">并发</span>
              </div>
            </div>

            <div className="flex items-center justify-between p-4">
              <div>
                <div className="font-semibold">默认 Smart Pick 策略与偏好</div>
                <div className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  作用于总览推荐、一键热切与低配额自动切换
                </div>
              </div>
              <div className="flex items-center gap-2">
                <select
                  value={snap.config.default_strategy}
                  onChange={(e) =>
                    patchConfig({ default_strategy: e.target.value as SwitchStrategy })
                  }
                  className="select-precision rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-2.5 py-1.5 text-[12px]"
                >
                  {(Object.keys(STRATEGY_LABELS) as SwitchStrategy[]).map((k) => (
                    <option key={k} value={k}>
                      {STRATEGY_LABELS[k]}
                    </option>
                  ))}
                </select>
                <select
                  value={snap.config.default_pool_preference}
                  onChange={(e) =>
                    patchConfig({ default_pool_preference: e.target.value as ModelPoolPreference })
                  }
                  className="select-precision rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-2.5 py-1.5 text-[12px]"
                >
                  {(Object.keys(POOL_LABELS) as ModelPoolPreference[]).map((k) => (
                    <option key={k} value={k}>
                      {POOL_LABELS[k]}
                    </option>
                  ))}
                </select>
              </div>
            </div>
          </div>

          {/* 5h Low Quota Alert */}
          <div className="surface-card space-y-4 rounded-[12px] p-5 text-[13px]">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="font-semibold">5h 低配额预警 HUD 与自动热切守护</h3>
                <p className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                  当前绑定账号的 Gemini 5h 或 Claude 5h 低于阈值时，顶部弹出无焦点预警 HUD
                </p>
              </div>
              <button
                type="button"
                onClick={() => api.triggerLowQuotaPreview()}
                className="btn-secondary rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
              >
                模拟预警 HUD 预览
              </button>
            </div>

            <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-3 text-[12.5px]">
              <div className="flex items-center justify-between rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-2.5">
                <span>开启 5h 监测</span>
                <ToggleSwitch
                  checked={snap.config.low_quota_alert_enabled}
                  onChange={(v) => patchConfig({ low_quota_alert_enabled: v })}
                  label="开启 5h 低配额监测"
                />
              </div>
              <div className="flex items-center justify-between rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-2.5">
                <span>顶部浮窗 HUD</span>
                <ToggleSwitch
                  checked={snap.config.notch_alert_enabled}
                  onChange={(v) => patchConfig({ notch_alert_enabled: v })}
                  label="启用顶部浮窗 HUD"
                />
              </div>
              <div className="flex items-center justify-between rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-2.5">
                <span>倒计时自动热切</span>
                <ToggleSwitch
                  checked={snap.config.auto_switch_on_depleted}
                  onChange={(v) => patchConfig({ auto_switch_on_depleted: v })}
                  label="倒计时自动热切"
                />
              </div>
            </div>

            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 text-[12.5px]">
              <div>
                <div className="flex justify-between">
                  <span className="text-[var(--text-secondary)]">触发阈值（1%–50%）</span>
                  <span className="font-mono font-semibold tabular-nums">
                    {snap.config.auto_switch_threshold_percent}%
                  </span>
                </div>
                <input
                  type="range"
                  min={1}
                  max={50}
                  value={snap.config.auto_switch_threshold_percent}
                  onChange={(e) =>
                    patchConfig({ auto_switch_threshold_percent: Number(e.target.value) })
                  }
                  className="apple-slider mt-1.5 w-full"
                />
              </div>
              <div>
                <div className="flex justify-between">
                  <span className="text-[var(--text-secondary)]">倒计时时长（3–60 秒）</span>
                  <span className="font-mono font-semibold tabular-nums">
                    {snap.config.low_quota_auto_switch_delay_seconds}s
                  </span>
                </div>
                <input
                  type="range"
                  min={3}
                  max={60}
                  value={snap.config.low_quota_auto_switch_delay_seconds}
                  onChange={(e) =>
                    patchConfig({ low_quota_auto_switch_delay_seconds: Number(e.target.value) })
                  }
                  className="mt-1.5 w-full accent-[var(--text-primary)]"
                />
              </div>
            </div>
          </div>
        </div>
      )}

      {tab === "hosts" && (
        <div className="surface-card space-y-4 rounded-[12px] p-5 text-[13px]">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h3 className="font-semibold">四宿主自定义路径覆盖</h3>
              <p className="mt-0.5 text-[12px] text-[var(--text-secondary)]">
                留空则按当前系统（{snap.platform}）自动探测标准目录
              </p>
            </div>
            <div className="flex flex-wrap items-center gap-4 text-[12.5px]">
              <label className="inline-flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={snap.config.keep_keychain_pinned}
                  onChange={(e) => patchConfig({ keep_keychain_pinned: e.target.checked })}
                  className="accent-[var(--text-primary)]"
                />
                <span>锁定 Keychain 活跃账号（防后台会话回写覆盖）</span>
              </label>
              <label className="inline-flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={snap.config.force_restart_on_switch}
                  onChange={(e) => patchConfig({ force_restart_on_switch: e.target.checked })}
                  className="accent-[var(--text-primary)]"
                />
                <span>切号时强制干净重启桌面宿主</span>
              </label>
            </div>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            {(
              [
                ["Antigravity App globalStorage", appPath, setAppPath, "自动探测"],
                ["Antigravity IDE globalStorage", idePath, setIdePath, "自动探测"],
                ["VS Code / Cursor ACP 目录", acpPath, setAcpPath, "~/.gemini/antigravity-acp"],
                ["agy CLI 可执行文件", cliPath, setCliPath, "自动探测 PATH"],
              ] as const
            ).map(([label, val, setter, ph]) => (
              <div key={label}>
                <label className="mb-1 block text-[12px] text-[var(--text-secondary)]">{label}</label>
                <input
                  value={val}
                  onChange={(e) => setter(e.target.value)}
                  placeholder={ph}
                  className="w-full rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-2 font-mono text-[12px] outline-none focus:border-[var(--border-strong)]"
                />
              </div>
            ))}
          </div>

          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-[var(--border-hairline)] pt-3.5">
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => api.restoreOriginalHostDevice("app")}
                className="btn-secondary inline-flex items-center gap-1 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
              >
                <RotateCcw className="h-3.5 w-3.5" />
                <span>恢复 App 原始指纹</span>
              </button>
              <button
                type="button"
                onClick={() => api.restoreOriginalHostDevice("ide")}
                className="btn-secondary inline-flex items-center gap-1 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
              >
                <RotateCcw className="h-3.5 w-3.5" />
                <span>恢复 IDE 原始指纹</span>
              </button>
            </div>
            <button
              type="button"
              onClick={saveCustomPaths}
              className="btn-primary rounded-[8px] px-4 py-1.5 text-[12.5px] font-semibold"
            >
              保存路径配置
            </button>
          </div>
        </div>
      )}

      {tab === "doctor" && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <div className="text-[14px] font-semibold">系统健康与环境探针（Doctor）</div>
              <div className="mt-0.5 text-[12px] text-[var(--text-secondary)] tabular-nums">
                通过 {okCount} · 警告 {warnCount} · 异常 {errCount} · 本地存储{" "}
                {formatBytes(snap.storageFootprintBytes)}
              </div>
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => api.revealDataDirectory()}
                className="btn-secondary inline-flex items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
              >
                <FolderOpen className="h-3.5 w-3.5" />
                <span>打开数据目录</span>
              </button>
              <button
                type="button"
                onClick={copyDoctorReport}
                className="btn-secondary inline-flex items-center gap-1.5 rounded-[8px] px-3 py-1.5 text-[12px] font-medium"
              >
                {copiedReport ? (
                  <Check className="h-3.5 w-3.5 text-emerald-500" />
                ) : (
                  <Copy className="h-3.5 w-3.5" />
                )}
                <span>{copiedReport ? "已复制" : "复制报告"}</span>
              </button>
              <button
                type="button"
                onClick={() => api.runDiagnostics()}
                disabled={snap.isRunningDiagnostics}
                className="btn-primary inline-flex items-center gap-1.5 rounded-[8px] px-3.5 py-1.5 text-[12px] font-semibold disabled:opacity-50"
              >
                <RefreshCw
                  className={`h-3.5 w-3.5 ${snap.isRunningDiagnostics ? "animate-spin" : ""}`}
                />
                <span>重新检测</span>
              </button>
            </div>
          </div>

          <div className="surface-card divide-y divide-[var(--border-hairline)] rounded-[12px]">
            {snap.diagnostics.map((item) => (
              <div key={item.id} className="flex items-start gap-3 px-4 py-3 text-[12.5px]">
                {item.severity === "ok" ? (
                  <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
                ) : item.severity === "warning" ? (
                  <TriangleAlert className="mt-0.5 h-4 w-4 shrink-0 text-amber-600 dark:text-amber-400" />
                ) : (
                  <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-red-600 dark:text-red-400" />
                )}
                <div className="min-w-0">
                  <div className="font-semibold">{item.title}</div>
                  <div className="mt-0.5 break-all text-[12px] text-[var(--text-secondary)]">
                    {item.detail}
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {tab === "about" && (
        <div className="surface-card space-y-5 rounded-[12px] p-6">
          <div className="flex flex-col items-center text-center">
            <BrandMark size={52} />
            <h2 className="mt-3 text-[17px] font-semibold">Antigravity Manager</h2>
            <p className="mt-1 text-[12.5px] text-[var(--text-secondary)]">
              Rust + Tauri v2 跨平台多账号配额控制台 · 零代理只读遥测 · 附带独立 agm CLI
            </p>
            <div className="mt-2.5 inline-flex items-center gap-2 rounded-full border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-1 font-mono text-[11.5px]">
              <span>v{snap.appVersion}</span>
              <span>·</span>
              <span className="uppercase">{snap.platform}</span>
              <span>·</span>
              <span>Hub v{snap.hubFingerprint.version}</span>
            </div>
          </div>

          {/* 4-host readiness row */}
          <div className="grid grid-cols-2 gap-2.5 border-y border-[var(--border-hairline)] py-4 sm:grid-cols-4">
            {INDIVIDUAL_HOSTS.map((h) => {
              const st = snap.hostStatuses.find((s) => s.host === h);
              return (
                <div
                  key={h}
                  className="flex items-center gap-2 rounded-[8px] bg-[var(--bg-surface-subtle)] px-3 py-2 text-[12px]"
                >
                  <HostAvatar host={h} size={18} dimmed={!st?.installed} />
                  <div className="min-w-0">
                    <div className="font-medium">{HOST_LABELS[h].short}</div>
                    <div className="text-[11px] text-[var(--text-muted)]">
                      {st?.running ? "运行中" : st?.installed ? "已安装" : "未检测"}
                    </div>
                  </div>
                </div>
              );
            })}
          </div>

          <div className="grid grid-cols-1 gap-4 text-[12.5px] sm:grid-cols-2">
            <div>
              <div className="font-semibold">快捷键一览</div>
              <ul className="mt-2 space-y-1.5 text-[12px] text-[var(--text-secondary)]">
                <li className="flex justify-between">
                  <span>切换页面</span>
                  <kbd className="font-mono">⌘/Ctrl + 1–4</kbd>
                </li>
                <li className="flex justify-between">
                  <span>全局隐私打码</span>
                  <kbd className="font-mono">⇧⌘P / Ctrl+Shift+P</kbd>
                </li>
                <li className="flex justify-between">
                  <span>全局智能热切</span>
                  <kbd className="font-mono">⇧⌘S / Ctrl+Shift+S</kbd>
                </li>
                <li className="flex justify-between">
                  <span>刷新配额 / 添加账号</span>
                  <kbd className="font-mono">⌘/Ctrl + R / N</kbd>
                </li>
              </ul>
            </div>

            <div>
              <div className="font-semibold">数据安全与本地存储</div>
              <p className="mt-2 text-[12px] leading-relaxed text-[var(--text-secondary)]">
                所有凭据以原子文件存放在 <code className="font-mono">{snap.dataDir}</code>
                （目录 0700 / 文件 0600）。不开启本地 HTTP 代理，不上传任何对话日志。
              </p>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

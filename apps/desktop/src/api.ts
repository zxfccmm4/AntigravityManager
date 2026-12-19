import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import type {
  Account,
  AppConfig,
  AppSnapshot,
  DeviceProfile,
  DeviceProfileSnapshot,
  DiagnosticCheckItem,
  OAuthClientProfile,
  OAuthProgressEvent,
  OAuthStartResult,
  TargetHost,
  TelemetryRange,
  TelemetrySnapshot,
  ToastEvent,
} from "./types";

const IS_TAURI =
  typeof window !== "undefined" &&
  ("__TAURI_INTERNALS__" in window || "__TAURI__" in window);

// Browser-only realistic preview store (never used inside the real Tauri desktop runtime)
const previewListeners = {
  state: new Set<(s: AppSnapshot) => void>(),
  toast: new Set<(t: ToastEvent) => void>(),
};

function makePreviewSnapshot(): AppSnapshot {
  const now = Math.floor(Date.now() / 1000);
  const in3h = new Date(Date.now() + 3.4 * 3600 * 1000).toISOString();
  const in4h = new Date(Date.now() + 4.2 * 3600 * 1000).toISOString();
  const in5d = new Date(Date.now() + 5.1 * 86400 * 1000).toISOString();

  const makeAcc = (
    id: string,
    email: string,
    name: string,
    tier: string,
    g5: number,
    g7: number,
    c5: number,
    c7: number,
    priority: number,
    tags: string[],
    opts?: { banned?: boolean; bannedReason?: string },
  ): Account => ({
    id,
    email,
    name,
    priority,
    token: {
      access_token: "ya29.preview",
      refresh_token: "1//preview",
      expires_in: 3600,
      token_type: "Bearer",
      expiry_timestamp: now + 3200,
      project_id: "ag-prod-cluster",
      is_gcp_tos: tier === "ENTERPRISE",
    },
    device_profile: {
      machine_id: `auth0|user_9f2a81c4e7b3091a5d2e84f1c6b709${id.slice(-2)}`,
      mac_machine_id: "b4d9210c-8e14-441f-9a21-38c7f1920e11",
      dev_device_id: `f1928e34-61aa-48b2-9c31-10fa82c4${id.slice(-4)}`,
      sqm_id: "{7C2A9B1E-4D10-49A2-91F3-5E1B88C12A90}",
    },
    quota: {
      gemini_percentage: Math.min(g5, g7),
      claude_percentage: Math.min(c5, c7),
      subscription_tier: tier,
      raw_tier: tier,
      is_forbidden: false,
      quota_groups: [
        {
          display_name: "Gemini Pool",
          description:
            "Models within this group: Gemini Neon, Gemini Carbon, Gemini Helium, Gemini Hydrogen, Orchestrator (Neon), Orchestrator (Carbon)",
          buckets: [
            {
              bucket_id: "gemini-5h",
              window: "5h",
              remaining_fraction: g5 / 100,
              reset_time: in3h,
            },
            {
              bucket_id: "gemini-weekly",
              window: "weekly",
              remaining_fraction: g7 / 100,
              reset_time: in5d,
            },
          ],
        },
        {
          display_name: "Claude 3P",
          description: "Models within this group: Claude Opus 5.5, Claude Sonnet 5.5",
          buckets: [
            {
              bucket_id: "claude-5h",
              window: "5h",
              remaining_fraction: c5 / 100,
              reset_time: in4h,
            },
            {
              bucket_id: "claude-weekly",
              window: "weekly",
              remaining_fraction: c7 / 100,
              reset_time: in5d,
            },
          ],
        },
      ],
      models: [
        { name: "claude-opus-5-5-high", display_name: "Claude Opus 5.5 (High)", percentage: c7, reset_time: in5d },
        { name: "claude-sonnet-5-5-high", display_name: "Claude Sonnet 5.5 (High)", percentage: c5, reset_time: in4h },
        { name: "gemini-2.5-flash", display_name: "Gemini 3.5 Flash Lite", percentage: g5, reset_time: in3h },
        { name: "gemini-4-carbon-high", display_name: "Gemini Carbon (High)", percentage: g5, reset_time: in3h },
        { name: "gemini-4-hydrogen-high", display_name: "Gemini Hydrogen (High)", percentage: g7, reset_time: in5d },
        { name: "gemini-4-neon-xhigh", display_name: "Gemini Neon (XHigh)", percentage: g5, reset_time: in3h },
        { name: "gemini-helium-high", display_name: "Gemini Helium (High)", percentage: g5, reset_time: in3h },
        { name: "gemini-pro-orchestrator", display_name: "Orchestrator (Carbon)", percentage: g5, reset_time: in3h },
        { name: "gemini-pro-orchestrator-neon", display_name: "Orchestrator (Neon)", percentage: g5, reset_time: in3h },
      ],
      last_updated: now - 19,
    },
    tags,
    disabled: false,
    banned: opts?.banned ?? false,
    banned_reason: opts?.bannedReason ?? null,
    banned_code: opts?.banned ? "TOS_VIOLATION" : null,
    validation_blocked: false,
    created_at: now - 86400 * 14,
    last_used: now - 120,
  });

  const accounts: Account[] = [
    makeAcc("acc-01", "lin.chen@gmail.com", "Lin Chen", "ULTRA", 34, 61, 88, 92, 90, ["主力", "Ultra"]),
    makeAcc("acc-02", "zhou.studio@gmail.com", "Zhou Studio", "PRO", 100, 100, 100, 100, 85, ["热备", "主力"]),
    makeAcc("acc-06", "dainel7h@gmail.com", "Dainel 7H", "PRO", 100, 96, 100, 100, 80, ["热备"]),
    makeAcc("acc-07", "stevechou0618@gmail.com", "Steve Chou", "PRO", 100, 100, 92, 95, 78, ["备用"]),
    makeAcc("acc-03", "dev.kaito@company.io", "Kaito Dev", "ENTERPRISE", 72, 84, 68, 79, 70, ["企业"]),
    makeAcc("acc-04", "mira.ops@gmail.com", "Mira Ops", "PRO", 18, 45, 91, 85, 60, ["备用"]),
    makeAcc("acc-05", "sandbox.test@gmail.com", "Sandbox", "FREE", 0, 12, 0, 5, 20, ["测试"], {
      banned: true,
      bannedReason: "Service has been disabled in this account (TOS_VIOLATION)",
    }),
  ];

  const hourly = [
    180, 90, 40, 0, 0, 20, 310, 840, 1620, 2940, 4120, 3680, 2240, 3890, 5120, 4830, 3190,
    2740, 1980, 1410, 2360, 3150, 1890, 740,
  ].map((k, hour) => ({
    hour,
    total_tokens: k * 1000,
    cache_tokens: Math.round(k * 860),
    turns: Math.max(0, Math.round(k / 380)),
  }));

  return {
    accounts,
    hostStatuses: [
      {
        host: "app",
        installed: true,
        running: true,
        active_email: "lin.chen@gmail.com",
        matched_account_id: "acc-01",
        storage_path: "~/Library/Application Support/Antigravity/User/globalStorage",
      },
      {
        host: "ide",
        installed: true,
        running: true,
        active_email: "lin.chen@gmail.com",
        matched_account_id: "acc-01",
        storage_path: "~/Library/Application Support/Antigravity IDE/User/globalStorage",
      },
      {
        host: "plugin",
        installed: false,
        running: false,
        active_email: null,
        matched_account_id: null,
        storage_path: "~/.gemini/antigravity-acp",
      },
      {
        host: "agy",
        installed: true,
        running: false,
        active_email: "zhou.studio@gmail.com",
        matched_account_id: "acc-02",
        storage_path: "~/.gemini",
      },
    ],
    config: {
      theme: "light",
      quota_polling_enabled: true,
      quota_polling_interval_minutes: 10,
      startup_refresh: true,
      refresh_concurrency: 12,
      default_strategy: "max-quota",
      default_pool_preference: "balanced",
      low_quota_alert_enabled: true,
      notch_alert_enabled: true,
      auto_switch_on_depleted: true,
      auto_switch_threshold_percent: 5,
      low_quota_auto_switch_delay_seconds: 8,
      menu_bar_enabled: true,
      menu_bar_icon_style: "dual-bars",
      quota_display_window: "5h",
      force_restart_on_switch: false,
      keep_keychain_pinned: true,
      mask_account_info: false,
      custom_paths: {},
    },
    todayTelemetry: {
      range: "today",
      scanned_files: 227,
      total_turns: 137,
      total_input_tokens: 4_120_000,
      total_output_tokens: 1_190_000,
      total_cache_tokens: 26_753_000,
      total_thinking_tokens: 682_000,
      avg_tps: 125.4,
      avg_ttft_ms: 418,
      hourly_buckets: hourly,
      models: [
        {
          model: "gemini-4-neon-xhigh",
          turns: 112,
          input_tokens: 3_410_000,
          output_tokens: 940_000,
          cache_tokens: 23_180_000,
          thinking_tokens: 590_000,
          avg_tps: 128.6,
          peak_tps: 164.2,
          avg_ttft_ms: 392,
        },
        {
          model: "claude-sonnet-5-5-high",
          turns: 19,
          input_tokens: 580_000,
          output_tokens: 195_000,
          cache_tokens: 3_110_000,
          thinking_tokens: 74_000,
          avg_tps: 86.4,
          peak_tps: 108.0,
          avg_ttft_ms: 510,
        },
        {
          model: "gemini-4-hydrogen-medium",
          turns: 6,
          input_tokens: 130_000,
          output_tokens: 55_000,
          cache_tokens: 463_000,
          thinking_tokens: 18_000,
          avg_tps: 61.2,
          peak_tps: 78.9,
          avg_ttft_ms: 440,
        },
      ],
      workspaces: [
        {
          workspace: "AntigravityManager",
          sessions: 6,
          turns: 98,
          total_tokens: 24_600_000,
          cache_tokens: 21_400_000,
          top_model: "gemini-4-neon-xhigh",
        },
        {
          workspace: "agm-core-rs",
          sessions: 3,
          turns: 39,
          total_tokens: 7_463_000,
          cache_tokens: 5_353_000,
          top_model: "claude-sonnet-5-5-high",
        },
      ],
      tools: [
        { name: "read_file", calls: 84, errors: 0 },
        { name: "edit_file", calls: 52, errors: 1 },
        { name: "run_command", calls: 41, errors: 2 },
        { name: "write_file", calls: 29, errors: 0 },
      ],
      recent_turns: Array.from({ length: 18 }, (_, i) => ({
        id: `t-${i}`,
        conversation_id: "conv-01",
        workspace_name: i % 3 === 0 ? "agm-core-rs" : "AntigravityManager",
        step_index: i + 1,
        timestamp_ms: Date.now() - (18 - i) * 180_000,
        hour: 14 + (i % 6),
        time_label: `2026-12-15 ${14 + (i % 6)}:${String((i * 7) % 60).padStart(2, "0")}:12`,
        model: i % 4 === 0 ? "claude-sonnet-5-5-high" : "gemini-4-neon-xhigh",
        input_tokens: 42_000 + i * 3200,
        output_tokens: 1800 + i * 190,
        cache_tokens: 280_000 + i * 19_000,
        thinking_tokens: 900,
        ttft_ms: 360 + (i % 5) * 45,
        duration_ms: 14_000 + (i % 4) * 2800,
        tps: 94 + ((i * 13) % 58),
        context_used_tokens: 340_000,
        context_budget_tokens: 1_000_000,
      })),
    },
    isRefreshingAll: false,
    isProbingAllBans: false,
    refreshingAccountIds: [],
    switchingHost: null,
    lastRefreshTimestamp: now - 19,
    storageFootprintBytes: 284_920,
    diagnostics: [
      { id: "d1", title: "独立数据目录", detail: "~/.antigravity_manager_swift（原子落盘存储）", severity: "ok" },
      { id: "d2", title: "出站 Hub 指纹", detail: "v2.41.1 · CL 1044616450（来源：local）", severity: "ok" },
      { id: "d3", title: "Antigravity App", detail: "运行中 · 当前：lin.chen@gmail.com", severity: "ok" },
      { id: "d4", title: "VS Code / Cursor ACP", detail: "未检测到安装或配置目录（~/.gemini/antigravity-acp）", severity: "warning" },
    ],
    isRunningDiagnostics: false,
    activeLowQuotaAlert:
      typeof window !== "undefined" &&
      new URLSearchParams(window.location.search).get("view") === "hud"
        ? {
            id: "preview-hud",
            fingerprint: "preview",
            account: accounts[0],
            affected_hosts: ["app", "ide"],
            switch_target: "all",
            breaches: [{ pool: "claude5h", current_percent: 1.5, reset_time_iso: in4h }],
            threshold_percent: 2,
            recommended_candidate: {
              account: accounts[1],
              effective_score: 95,
              reason: "剩余配额最高（95%）",
            },
            auto_switch_enabled: true,
            auto_switch_delay_seconds: 8,
            is_preview: true,
          }
        : null,
    lowQuotaCountdownRemaining:
      typeof window !== "undefined" &&
      new URLSearchParams(window.location.search).get("view") === "hud"
        ? 6
        : null,
    recommendation: {
      account: accounts[1],
      effective_score: 95,
      reason: "剩余配额最高（95%）",
    },
    hubFingerprint: {
      version: "2.41.1",
      changelist: "1044616450",
      user_agent: "antigravity/hub/2.41.1",
      source: "local",
      detected_path: "/Applications/Antigravity.app",
    },
    dataDir: "~/.antigravity_manager_swift",
    platform: "macos",
    appVersion: "2.6.1",
  };
}

let previewState: AppSnapshot | null = null;
function getPreview(): AppSnapshot {
  if (!previewState) previewState = makePreviewSnapshot();
  return previewState;
}
function emitPreview(next: AppSnapshot, toast?: { message: string; tone: ToastEvent["tone"] }) {
  previewState = next;
  previewListeners.state.forEach((cb) => cb(next));
  if (toast) {
    const ev: ToastEvent = { id: String(Date.now()), ...toast };
    previewListeners.toast.forEach((cb) => cb(ev));
  }
}

export const api = {
  getAppSnapshot: async () =>
    IS_TAURI ? invoke<AppSnapshot>("get_app_snapshot") : getPreview(),
  reloadLocalState: async () =>
    IS_TAURI ? invoke<AppSnapshot>("reload_local_state") : getPreview(),
  updateConfig: async (config: AppConfig) => {
    if (IS_TAURI) return invoke<AppConfig>("update_config", { config });
    const cur = getPreview();
    emitPreview({ ...cur, config });
    return config;
  },
  togglePrivacyMask: async () => {
    if (IS_TAURI) return invoke<boolean>("toggle_privacy_mask");
    const cur = getPreview();
    const masked = !cur.config.mask_account_info;
    emitPreview(
      { ...cur, config: { ...cur.config, mask_account_info: masked } },
      { message: masked ? "已开启账号隐私打码" : "已关闭账号隐私打码", tone: "info" },
    );
    return masked;
  },

  buildManualOAuthUrl: (profile: OAuthClientProfile) =>
    IS_TAURI
      ? invoke<OAuthStartResult>("build_manual_oauth_url", { profile })
      : Promise.resolve({ authUrl: "https://accounts.google.com/o/oauth2/v2/auth", redirectUri: "http://localhost:1/oauth-callback" }),
  startAutoOAuth: (profile: OAuthClientProfile, tags: string[]) =>
    IS_TAURI
      ? invoke<OAuthStartResult>("start_auto_oauth", { profile, tags })
      : Promise.resolve({ authUrl: "https://accounts.google.com/o/oauth2/v2/auth", redirectUri: "http://127.0.0.1:43210/oauth-callback" }),
  cancelAutoOAuth: () => (IS_TAURI ? invoke<void>("cancel_auto_oauth") : Promise.resolve()),
  completeOAuthCode: (input: {
    rawCodeOrUrl: string;
    redirectUri?: string;
    profile: OAuthClientProfile;
    tags: string[];
  }) => invoke<Account>("complete_oauth_code", { input }),
  addAccountRefreshToken: (input: {
    refreshToken: string;
    profile: OAuthClientProfile;
    tags: string[];
  }) => invoke<Account>("add_account_refresh_token", { input }),

  updateAccount: async (account: Account, silent = false) => {
    if (IS_TAURI) return invoke<void>("update_account", { account, silent });
    const cur = getPreview();
    emitPreview(
      { ...cur, accounts: cur.accounts.map((a) => (a.id === account.id ? account : a)) },
      silent ? undefined : { message: "已保存账号更改", tone: "success" },
    );
  },
  deleteAccounts: async (ids: string[]) => {
    if (IS_TAURI) return invoke<void>("delete_accounts", { ids });
    const cur = getPreview();
    emitPreview(
      { ...cur, accounts: cur.accounts.filter((a) => !ids.includes(a.id)) },
      { message: `已删除 ${ids.length} 个账号`, tone: "info" },
    );
  },
  reorderAccounts: (ids: string[]) =>
    IS_TAURI ? invoke<void>("reorder_accounts", { ids }) : Promise.resolve(),
  unblockAccount: async (id: string) => {
    if (IS_TAURI) return invoke<Account>("unblock_account", { id });
    const cur = getPreview();
    const target = cur.accounts.find((a) => a.id === id)!;
    const updated = { ...target, banned: false, disabled: false, validation_blocked: false };
    emitPreview(
      { ...cur, accounts: cur.accounts.map((a) => (a.id === id ? updated : a)) },
      { message: "已解除账号锁定状态", tone: "success" },
    );
    return updated;
  },
  setAccountDisabled: async (id: string, disabled: boolean, reason?: string) => {
    if (IS_TAURI) return invoke<Account>("set_account_disabled", { id, disabled, reason });
    const cur = getPreview();
    const target = cur.accounts.find((a) => a.id === id)!;
    const updated = { ...target, disabled };
    emitPreview({ ...cur, accounts: cur.accounts.map((a) => (a.id === id ? updated : a)) });
    return updated;
  },

  refreshQuota: async (accountId: string) => {
    if (IS_TAURI) return invoke<Account>("refresh_quota", { accountId });
    const cur = getPreview();
    const target = cur.accounts.find((a) => a.id === accountId)!;
    emitPreview(cur, { message: `已刷新 ${target.email} 配额`, tone: "success" });
    return target;
  },
  refreshAllQuotas: async (silent = false) => {
    if (IS_TAURI) return invoke<void>("refresh_all_quotas", { silent });
    const cur = getPreview();
    emitPreview(
      { ...cur, lastRefreshTimestamp: Math.floor(Date.now() / 1000) },
      silent ? undefined : { message: `配额刷新完成（${cur.accounts.length}/${cur.accounts.length}）`, tone: "success" },
    );
  },
  probeBan: async (accountId: string) => {
    if (IS_TAURI) return invoke<Account>("probe_ban", { accountId });
    const cur = getPreview();
    return cur.accounts.find((a) => a.id === accountId)!;
  },
  probeAllBans: () => (IS_TAURI ? invoke<void>("probe_all_bans") : Promise.resolve()),

  switchAccount: async (id: string, target: TargetHost, forceRestart?: boolean) => {
    if (IS_TAURI) return invoke<Account>("switch_account", { id, target, forceRestart });
    const cur = getPreview();
    const acc = cur.accounts.find((a) => a.id === id)!;
    const nextHosts = cur.hostStatuses.map((h) =>
      target === "all" || h.host === target
        ? { ...h, active_email: acc.email, matched_account_id: acc.id }
        : h,
    );
    emitPreview(
      { ...cur, hostStatuses: nextHosts },
      { message: `已热切 ${target.toUpperCase()} → ${acc.email}`, tone: "success" },
    );
    return acc;
  },
  smartSwitch: async (target: TargetHost = "all") => {
    if (IS_TAURI) return invoke<Account>("smart_switch", { target });
    const cur = getPreview();
    const rec = cur.recommendation?.account ?? cur.accounts[0];
    return api.switchAccount(rec.id, target);
  },

  loadDeviceHistory: (accountId: string) =>
    IS_TAURI
      ? invoke<DeviceProfileSnapshot[]>("load_device_history", { accountId })
      : Promise.resolve([]),
  generateAndBindDeviceProfile: (accountId: string, label?: string) =>
    IS_TAURI
      ? invoke<DeviceProfileSnapshot[]>("generate_and_bind_device_profile", { accountId, label })
      : Promise.resolve([]),
  bindDeviceProfile: (accountId: string, profile: DeviceProfile, label?: string) =>
    IS_TAURI
      ? invoke<DeviceProfileSnapshot[]>("bind_device_profile", { accountId, profile, label })
      : Promise.resolve([]),
  restoreOriginalHostDevice: (host: TargetHost) =>
    IS_TAURI ? invoke<void>("restore_original_host_device", { host }) : Promise.resolve(),

  fetchTelemetry: async (range: TelemetryRange) =>
    IS_TAURI
      ? invoke<TelemetrySnapshot>("fetch_telemetry", { range })
      : { ...getPreview().todayTelemetry, range },
  runDiagnostics: async () =>
    IS_TAURI ? invoke<DiagnosticCheckItem[]>("run_diagnostics") : getPreview().diagnostics,

  confirmLowQuotaSwitch: () =>
    IS_TAURI ? invoke<void>("confirm_low_quota_switch") : Promise.resolve(),
  dismissLowQuotaAlert: async () => {
    if (IS_TAURI) return invoke<void>("dismiss_low_quota_alert");
    const cur = getPreview();
    emitPreview({ ...cur, activeLowQuotaAlert: null, lowQuotaCountdownRemaining: null });
  },
  triggerLowQuotaPreview: async () => {
    if (IS_TAURI) return invoke<void>("trigger_low_quota_preview");
    const cur = getPreview();
    emitPreview({
      ...cur,
      activeLowQuotaAlert: {
        id: "preview",
        fingerprint: "preview",
        account: cur.accounts[0],
        affected_hosts: ["app", "ide"],
        switch_target: "all",
        breaches: [{ pool: "claude5h", current_percent: 1.5 }],
        threshold_percent: 2,
        recommended_candidate: cur.recommendation,
        auto_switch_enabled: true,
        auto_switch_delay_seconds: 8,
        is_preview: true,
      },
      lowQuotaCountdownRemaining: 8,
    });
  },

  exportBackupToFile: (path: string) => invoke<number>("export_backup_to_file", { path }),
  importBackupFromFile: (path: string, overwriteExisting = true) =>
    invoke<number>("import_backup_from_file", { path, overwriteExisting }),
  savePngBase64ToFile: (path: string, pngBase64: string) =>
    invoke<number>("save_png_base64_to_file", { path, pngBase64 }),

  revealDataDirectory: () => (IS_TAURI ? invoke<void>("reveal_data_directory") : Promise.resolve()),
  openExternalUrl: (url: string) =>
    IS_TAURI ? invoke<void>("open_external_url", { url }) : Promise.resolve(),
  openMainWindow: () => (IS_TAURI ? invoke<void>("open_main_window") : Promise.resolve()),

  onStateUpdated: (cb: (snap: AppSnapshot) => void): Promise<UnlistenFn> => {
    if (IS_TAURI) return listen<AppSnapshot>("state://updated", (event) => cb(event.payload));
    previewListeners.state.add(cb);
    return Promise.resolve(() => previewListeners.state.delete(cb));
  },
  onToast: (cb: (toast: ToastEvent) => void): Promise<UnlistenFn> => {
    if (IS_TAURI) return listen<ToastEvent>("toast://show", (event) => cb(event.payload));
    previewListeners.toast.add(cb);
    return Promise.resolve(() => previewListeners.toast.delete(cb));
  },
  onOAuthProgress: (cb: (ev: OAuthProgressEvent) => void): Promise<UnlistenFn> => {
    if (IS_TAURI) return listen<OAuthProgressEvent>("oauth://progress", (event) => cb(event.payload));
    return Promise.resolve(() => {});
  },
};

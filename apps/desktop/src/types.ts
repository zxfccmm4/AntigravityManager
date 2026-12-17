export type TargetHost = "app" | "ide" | "plugin" | "agy" | "all";
export type IndividualHost = "app" | "ide" | "plugin" | "agy";
export type SwitchStrategy =
  | "max-quota"
  | "expiring-soon"
  | "tier-first"
  | "least-used"
  | "priority"
  | "random";
export type ModelPoolPreference = "balanced" | "claude" | "gemini";
export type AccountSortOrder =
  | "quota-desc"
  | "quota-asc"
  | "priority-desc"
  | "last-used-asc"
  | "last-used-desc"
  | "created-desc"
  | "email-asc";
export type AppThemeMode = "system" | "light" | "dark";
export type QuotaDisplayWindow = "5h" | "7d" | "bottleneck";
export type MenuBarIconStyle =
  | "dual-bars"
  | "color-spectrum"
  | "color-pills"
  | "dual-window-matrix"
  | "multi-account-strip"
  | "fleet-overview"
  | "dual-percent"
  | "dual-rings"
  | "battery-capsule"
  | "vertical-columns"
  | "segmented-blocks"
  | "ring-only"
  | "minimal-icon";
export type OAuthClientProfile = "antigravity" | "antigravity_gcp";
export type TelemetryRange = "today" | "sevenDays" | "thirtyDays" | "all";
export type SubscriptionTier = "ULTRA" | "PRO" | "ENTERPRISE" | "FREE";

export interface TokenInfo {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  token_type: string;
  expiry_timestamp: number;
  project_id?: string | null;
  id_token?: string | null;
  oauth_client_key?: string | null;
  is_gcp_tos: boolean;
}

export interface DeviceProfile {
  machine_id: string;
  mac_machine_id: string;
  dev_device_id: string;
  sqm_id: string;
}

export interface DeviceProfileSnapshot {
  id: string;
  label: string;
  created_at: number;
  profile: DeviceProfile;
}

export interface QuotaBucket {
  bucket_id: string;
  window: string;
  remaining_fraction: number;
  reset_time: string;
  observed_at?: number | null;
  display_name?: string | null;
  description?: string | null;
}

export interface QuotaGroup {
  display_name: string;
  description?: string | null;
  buckets: QuotaBucket[];
}

export interface ModelQuota {
  name: string;
  percentage: number;
  reset_time?: string | null;
  display_name?: string | null;
}

export interface QuotaSummary {
  gemini_percentage?: number | null;
  claude_percentage?: number | null;
  subscription_tier?: string | null;
  raw_tier?: string | null;
  is_forbidden: boolean;
  forbidden_reason?: string | null;
  quota_groups?: QuotaGroup[] | null;
  models: ModelQuota[];
  last_updated: number;
}

export interface Account {
  id: string;
  email: string;
  name?: string | null;
  priority: number;
  token: TokenInfo;
  device_profile?: DeviceProfile | null;
  quota?: QuotaSummary | null;
  tags: string[];
  disabled: boolean;
  disabled_reason?: string | null;
  disabled_at?: number | null;
  banned: boolean;
  banned_reason?: string | null;
  banned_at?: number | null;
  banned_code?: string | null;
  validation_blocked: boolean;
  validation_blocked_until?: number | null;
  validation_url?: string | null;
  ban_appeal_url?: string | null;
  ban_checked_at?: number | null;
  created_at: number;
  last_used: number;
}

export interface CustomHostPaths {
  app_storage_dir?: string | null;
  ide_storage_dir?: string | null;
  acp_dir?: string | null;
  agy_cli_path?: string | null;
}

export interface AppConfig {
  theme: AppThemeMode;
  quota_polling_enabled: boolean;
  quota_polling_interval_minutes: number;
  startup_refresh: boolean;
  refresh_concurrency: number;
  default_strategy: SwitchStrategy;
  default_pool_preference: ModelPoolPreference;
  low_quota_alert_enabled: boolean;
  notch_alert_enabled: boolean;
  auto_switch_on_depleted: boolean;
  auto_switch_threshold_percent: number;
  low_quota_auto_switch_delay_seconds: number;
  menu_bar_enabled: boolean;
  menu_bar_icon_style: MenuBarIconStyle;
  quota_display_window: QuotaDisplayWindow;
  force_restart_on_switch: boolean;
  keep_keychain_pinned: boolean;
  mask_account_info: boolean;
  custom_paths: CustomHostPaths;
}

export interface HostActiveStatus {
  host: TargetHost;
  installed: boolean;
  running: boolean;
  active_email?: string | null;
  matched_account_id?: string | null;
  storage_path?: string | null;
}

export interface DiagnosticCheckItem {
  id: string;
  title: string;
  detail: string;
  severity: "ok" | "warning" | "error";
}

export interface HourlyTelemetryBucket {
  hour: number;
  total_tokens: number;
  cache_tokens: number;
  turns: number;
}

export interface ModelTelemetrySummary {
  model: string;
  turns: number;
  input_tokens: number;
  output_tokens: number;
  cache_tokens: number;
  thinking_tokens: number;
  avg_tps: number;
  peak_tps: number;
  avg_ttft_ms: number;
}

export interface WorkspaceTelemetrySummary {
  workspace: string;
  sessions: number;
  turns: number;
  total_tokens: number;
  cache_tokens: number;
  top_model: string;
}

export interface ToolUsageStat {
  name: string;
  calls: number;
  errors: number;
}

export interface TelemetryTurn {
  id: string;
  conversation_id: string;
  workspace_name: string;
  step_index: number;
  timestamp_ms: number;
  hour: number;
  time_label: string;
  model: string;
  input_tokens: number;
  output_tokens: number;
  cache_tokens: number;
  thinking_tokens: number;
  ttft_ms: number;
  duration_ms: number;
  tps: number;
  context_used_tokens: number;
  context_budget_tokens: number;
}

export interface TelemetrySnapshot {
  range: TelemetryRange;
  scanned_files: number;
  total_turns: number;
  total_input_tokens: number;
  total_output_tokens: number;
  total_cache_tokens: number;
  total_thinking_tokens: number;
  avg_tps: number;
  avg_ttft_ms: number;
  hourly_buckets: HourlyTelemetryBucket[];
  models: ModelTelemetrySummary[];
  workspaces: WorkspaceTelemetrySummary[];
  tools: ToolUsageStat[];
  recent_turns: TelemetryTurn[];
}

export interface SmartPickRecommendation {
  account: Account;
  effective_score: number;
  reason: string;
}

export interface LowQuotaBreach {
  pool: "gemini5h" | "claude5h";
  current_percent: number;
  reset_time_iso?: string | null;
}

export interface LowQuotaAlertPayload {
  id: string;
  fingerprint: string;
  account: Account;
  affected_hosts: TargetHost[];
  switch_target: TargetHost;
  breaches: LowQuotaBreach[];
  threshold_percent: number;
  recommended_candidate?: SmartPickRecommendation | null;
  auto_switch_enabled: boolean;
  auto_switch_delay_seconds: number;
  is_preview: boolean;
}

export interface HubFingerprint {
  version: string;
  changelist: string;
  user_agent: string;
  source: string;
  detected_path?: string | null;
}

export interface AppSnapshot {
  accounts: Account[];
  hostStatuses: HostActiveStatus[];
  config: AppConfig;
  todayTelemetry: TelemetrySnapshot;
  isRefreshingAll: boolean;
  isProbingAllBans: boolean;
  refreshingAccountIds: string[];
  switchingHost?: TargetHost | null;
  lastRefreshTimestamp?: number | null;
  storageFootprintBytes: number;
  diagnostics: DiagnosticCheckItem[];
  isRunningDiagnostics: boolean;
  activeLowQuotaAlert?: LowQuotaAlertPayload | null;
  lowQuotaCountdownRemaining?: number | null;
  recommendation?: SmartPickRecommendation | null;
  hubFingerprint: HubFingerprint;
  dataDir: string;
  platform: string;
  appVersion: string;
}

export interface ToastEvent {
  id: string;
  message: string;
  tone: "success" | "info" | "warning" | "error";
}

export interface OAuthStartResult {
  authUrl: string;
  redirectUri: string;
}

export interface OAuthProgressEvent {
  status: "listening" | "exchanging" | "success" | "error" | "cancelled";
  message: string;
}

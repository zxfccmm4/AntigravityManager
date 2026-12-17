use serde::{Deserialize, Deserializer, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum SwitchStrategy {
    #[default]
    #[serde(rename = "max-quota")]
    MaxQuota,
    #[serde(rename = "expiring-soon")]
    ExpiringSoon,
    #[serde(rename = "tier-first")]
    TierFirst,
    #[serde(rename = "least-used")]
    LeastUsed,
    #[serde(rename = "priority")]
    Priority,
    #[serde(rename = "random")]
    Random,
}

impl SwitchStrategy {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::MaxQuota => "剩余配额最高",
            Self::ExpiringSoon => "临近重置优先",
            Self::TierFirst => "订阅等级优先",
            Self::LeastUsed => "均衡轮换 (LRU)",
            Self::Priority => "自定义优先级",
            Self::Random => "随机均衡",
        }
    }

    pub fn short_name(self) -> &'static str {
        match self {
            Self::MaxQuota => "Max Quota",
            Self::ExpiringSoon => "Expiring Soon",
            Self::TierFirst => "Tier First",
            Self::LeastUsed => "Balanced LRU",
            Self::Priority => "Priority",
            Self::Random => "Random",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum ModelPoolPreference {
    #[default]
    Balanced,
    Claude,
    Gemini,
}

impl ModelPoolPreference {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::Balanced => "综合均衡",
            Self::Claude => "Claude 优先",
            Self::Gemini => "Gemini 优先",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum AccountSortOrder {
    #[default]
    #[serde(rename = "quota-desc")]
    QuotaDesc,
    #[serde(rename = "quota-asc")]
    QuotaAsc,
    #[serde(rename = "priority-desc")]
    PriorityDesc,
    #[serde(rename = "last-used-asc")]
    LastUsedAsc,
    #[serde(rename = "last-used-desc")]
    LastUsedDesc,
    #[serde(rename = "created-desc")]
    CreatedAtDesc,
    #[serde(rename = "email-asc")]
    EmailAsc,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum AppThemeMode {
    #[default]
    System,
    Light,
    Dark,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum QuotaDisplayWindow {
    #[default]
    #[serde(rename = "5h")]
    FiveHour,
    #[serde(rename = "7d")]
    Weekly,
    #[serde(rename = "bottleneck")]
    Bottleneck,
}

impl QuotaDisplayWindow {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::FiveHour => "5h 窗口",
            Self::Weekly => "7d 窗口",
            Self::Bottleneck => "最低值",
        }
    }

    pub fn short_tag(self) -> &'static str {
        match self {
            Self::FiveHour => "5h",
            Self::Weekly => "7d",
            Self::Bottleneck => "最低",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum MenuBarIconStyle {
    #[default]
    DualBars,
    ColorSpectrum,
    ColorPills,
    DualWindowMatrix,
    MultiAccountStrip,
    FleetOverview,
    DualPercent,
    DualRings,
    BatteryCapsule,
    VerticalColumns,
    SegmentedBlocks,
    RingOnly,
    MinimalIcon,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub struct CustomHostPaths {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub app_storage_dir: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ide_storage_dir: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub acp_dir: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub agy_cli_path: Option<String>,
}

fn default_true() -> bool {
    true
}
fn default_polling_interval() -> i32 {
    10
}
fn default_refresh_concurrency() -> i32 {
    12
}
fn default_threshold() -> i32 {
    2
}
fn default_auto_switch_delay() -> i32 {
    8
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize)]
pub struct AppConfig {
    pub theme: AppThemeMode,
    pub quota_polling_enabled: bool,
    pub quota_polling_interval_minutes: i32,
    pub startup_refresh: bool,
    pub refresh_concurrency: i32,
    pub default_strategy: SwitchStrategy,
    pub default_pool_preference: ModelPoolPreference,
    pub low_quota_alert_enabled: bool,
    pub notch_alert_enabled: bool,
    pub auto_switch_on_depleted: bool,
    pub auto_switch_threshold_percent: i32,
    pub low_quota_auto_switch_delay_seconds: i32,
    pub menu_bar_enabled: bool,
    pub menu_bar_icon_style: MenuBarIconStyle,
    pub quota_display_window: QuotaDisplayWindow,
    pub force_restart_on_switch: bool,
    pub keep_keychain_pinned: bool,
    pub mask_account_info: bool,
    pub custom_paths: CustomHostPaths,
}

impl Default for AppConfig {
    fn default() -> Self {
        Self {
            theme: AppThemeMode::System,
            quota_polling_enabled: true,
            quota_polling_interval_minutes: 10,
            startup_refresh: true,
            refresh_concurrency: 12,
            default_strategy: SwitchStrategy::MaxQuota,
            default_pool_preference: ModelPoolPreference::Balanced,
            low_quota_alert_enabled: true,
            notch_alert_enabled: true,
            auto_switch_on_depleted: false,
            auto_switch_threshold_percent: 2,
            low_quota_auto_switch_delay_seconds: 8,
            menu_bar_enabled: true,
            menu_bar_icon_style: MenuBarIconStyle::DualBars,
            quota_display_window: QuotaDisplayWindow::FiveHour,
            force_restart_on_switch: false,
            keep_keychain_pinned: true,
            mask_account_info: false,
            custom_paths: CustomHostPaths::default(),
        }
    }
}

impl AppConfig {
    pub fn clamped(mut self) -> Self {
        self.quota_polling_interval_minutes = self.quota_polling_interval_minutes.clamp(1, 120);
        self.refresh_concurrency = self.refresh_concurrency.clamp(1, 20);
        self.auto_switch_threshold_percent = self.auto_switch_threshold_percent.clamp(1, 50);
        self.low_quota_auto_switch_delay_seconds =
            self.low_quota_auto_switch_delay_seconds.clamp(3, 60);
        self
    }
}

#[derive(Deserialize)]
struct RawAppConfig {
    #[serde(default)]
    theme: AppThemeMode,
    #[serde(default = "default_true")]
    quota_polling_enabled: bool,
    #[serde(default = "default_polling_interval")]
    quota_polling_interval_minutes: i32,
    #[serde(default = "default_true")]
    startup_refresh: bool,
    #[serde(default = "default_refresh_concurrency")]
    refresh_concurrency: i32,
    #[serde(default)]
    default_strategy: SwitchStrategy,
    #[serde(default)]
    default_pool_preference: ModelPoolPreference,
    #[serde(default = "default_true")]
    low_quota_alert_enabled: bool,
    #[serde(default = "default_true")]
    notch_alert_enabled: bool,
    #[serde(default)]
    auto_switch_on_depleted: bool,
    #[serde(default = "default_threshold")]
    auto_switch_threshold_percent: i32,
    #[serde(default = "default_auto_switch_delay")]
    low_quota_auto_switch_delay_seconds: i32,
    #[serde(default = "default_true")]
    menu_bar_enabled: bool,
    #[serde(default)]
    menu_bar_icon_style: MenuBarIconStyle,
    #[serde(default)]
    quota_display_window: QuotaDisplayWindow,
    #[serde(default)]
    force_restart_on_switch: bool,
    #[serde(default = "default_true")]
    keep_keychain_pinned: bool,
    #[serde(default)]
    mask_account_info: bool,
    #[serde(default)]
    custom_paths: CustomHostPaths,
}

impl<'de> Deserialize<'de> for AppConfig {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        let raw = RawAppConfig::deserialize(deserializer)?;
        Ok(Self {
            theme: raw.theme,
            quota_polling_enabled: raw.quota_polling_enabled,
            quota_polling_interval_minutes: raw.quota_polling_interval_minutes,
            startup_refresh: raw.startup_refresh,
            refresh_concurrency: raw.refresh_concurrency,
            default_strategy: raw.default_strategy,
            default_pool_preference: raw.default_pool_preference,
            low_quota_alert_enabled: raw.low_quota_alert_enabled,
            notch_alert_enabled: raw.notch_alert_enabled,
            auto_switch_on_depleted: raw.auto_switch_on_depleted,
            auto_switch_threshold_percent: raw.auto_switch_threshold_percent,
            low_quota_auto_switch_delay_seconds: raw.low_quota_auto_switch_delay_seconds,
            menu_bar_enabled: raw.menu_bar_enabled,
            menu_bar_icon_style: raw.menu_bar_icon_style,
            quota_display_window: raw.quota_display_window,
            force_restart_on_switch: raw.force_restart_on_switch,
            keep_keychain_pinned: raw.keep_keychain_pinned,
            mask_account_info: raw.mask_account_info,
            custom_paths: raw.custom_paths,
        }
        .clamped())
    }
}

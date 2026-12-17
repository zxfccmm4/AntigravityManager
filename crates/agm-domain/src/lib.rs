pub mod algorithms;
pub mod models;

pub use algorithms::device_fingerprint::DeviceFingerprintGenerator;
pub use algorithms::low_quota_monitor::{
    LowQuotaAlertPayload, LowQuotaBreach, LowQuotaMonitor, LowQuotaPoolKind,
};
pub use algorithms::privacy_mask::AccountPrivacyMask;
pub use algorithms::protobuf_wire::{ProtobufWire, ProtobufWireError};
pub use algorithms::quota_parser::{AccountBanInfo, BanProbeOutcome, QuotaFetchResult, QuotaParser};
pub use algorithms::smart_pick::{
    AccountSelectionFilter, SmartPickEngine, SmartPickRecommendation,
};
pub use algorithms::telemetry_parser::TelemetryParser;
pub use models::account::{
    Account, AccountBackupBundle, AccountIndexFile, AccountSummary, DeviceProfile,
    DeviceProfileSnapshot, DualPoolWindowSnapshot, ModelQuota, QuotaBucket, QuotaGroup,
    QuotaSummary, SubscriptionTier, TargetHost, TokenInfo,
};
pub use models::config::{
    AccountSortOrder, AppConfig, AppThemeMode, CustomHostPaths, MenuBarIconStyle,
    ModelPoolPreference, QuotaDisplayWindow, SwitchStrategy,
};
pub use models::telemetry::{
    DiagnosticCheckItem, DiagnosticSeverity, HostActiveStatus, HourlyTelemetryBucket,
    ModelTelemetrySummary, TelemetryRange, TelemetrySnapshot, TelemetryToolCallEvent,
    TelemetryTurn, ToolUsageStat, WorkspaceTelemetrySummary,
};

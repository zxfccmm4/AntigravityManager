use chrono::{Duration, Local, TimeZone, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::models::account::TargetHost;

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct HostActiveStatus {
    pub host: TargetHost,
    pub installed: bool,
    pub running: bool,
    pub active_email: Option<String>,
    pub matched_account_id: Option<String>,
    pub storage_path: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DiagnosticSeverity {
    Ok,
    Warning,
    Error,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct DiagnosticCheckItem {
    pub id: String,
    pub title: String,
    pub detail: String,
    pub severity: DiagnosticSeverity,
}

impl DiagnosticCheckItem {
    pub fn new(
        title: impl Into<String>,
        detail: impl Into<String>,
        severity: DiagnosticSeverity,
    ) -> Self {
        Self {
            id: Uuid::new_v4().to_string(),
            title: title.into(),
            detail: detail.into(),
            severity,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum TelemetryRange {
    #[default]
    #[serde(rename = "today")]
    Today,
    #[serde(rename = "sevenDays", alias = "7d", alias = "seven_days")]
    SevenDays,
    #[serde(rename = "thirtyDays", alias = "30d", alias = "thirty_days")]
    ThirtyDays,
    #[serde(rename = "all")]
    All,
}

impl TelemetryRange {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::Today => "今日",
            Self::SevenDays => "7 天",
            Self::ThirtyDays => "30 天",
            Self::All => "全部",
        }
    }

    pub fn cutoff_timestamp_ms(self) -> Option<i64> {
        let now_local = Local::now();
        match self {
            Self::Today => {
                let start = now_local
                    .date_naive()
                    .and_hms_opt(0, 0, 0)
                    .and_then(|naive| Local.from_local_datetime(&naive).earliest())
                    .map(|dt| dt.timestamp_millis())
                    .unwrap_or_else(|| (Utc::now() - Duration::hours(24)).timestamp_millis());
                Some(start)
            }
            Self::SevenDays => Some((Utc::now() - Duration::days(7)).timestamp_millis()),
            Self::ThirtyDays => Some((Utc::now() - Duration::days(30)).timestamp_millis()),
            Self::All => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct TelemetryToolCallEvent {
    pub timestamp_ms: i64,
    pub name: String,
    pub is_error: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TelemetryTurn {
    pub id: String,
    pub conversation_id: String,
    pub workspace_name: String,
    pub step_index: u64,
    pub timestamp_ms: i64,
    pub hour: i32,
    pub time_label: String,
    pub model: String,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub cache_tokens: u64,
    pub thinking_tokens: u64,
    pub ttft_ms: u64,
    pub duration_ms: u64,
    pub tps: f64,
    pub context_used_tokens: u64,
    pub context_budget_tokens: u64,
}

impl TelemetryTurn {
    pub fn total_tokens(&self) -> u64 {
        self.input_tokens + self.output_tokens + self.cache_tokens
    }

    pub fn cache_hit_rate(&self) -> f64 {
        let denom = self.input_tokens + self.cache_tokens;
        if denom == 0 {
            0.0
        } else {
            (self.cache_tokens as f64) / (denom as f64) * 100.0
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ModelTelemetrySummary {
    pub model: String,
    pub turns: u64,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub cache_tokens: u64,
    pub thinking_tokens: u64,
    pub avg_tps: f64,
    pub peak_tps: f64,
    pub avg_ttft_ms: u64,
}

impl ModelTelemetrySummary {
    pub fn total_tokens(&self) -> u64 {
        self.input_tokens + self.output_tokens + self.cache_tokens
    }

    pub fn cache_hit_rate(&self) -> f64 {
        let denom = self.input_tokens + self.cache_tokens;
        if denom == 0 {
            0.0
        } else {
            (self.cache_tokens as f64) / (denom as f64) * 100.0
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct WorkspaceTelemetrySummary {
    pub workspace: String,
    pub sessions: usize,
    pub turns: u64,
    pub total_tokens: u64,
    pub cache_tokens: u64,
    pub top_model: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ToolUsageStat {
    pub name: String,
    pub calls: u64,
    pub errors: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct HourlyTelemetryBucket {
    pub hour: i32,
    pub total_tokens: u64,
    pub cache_tokens: u64,
    pub turns: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TelemetrySnapshot {
    pub range: TelemetryRange,
    pub scanned_files: usize,
    pub total_turns: u64,
    pub total_input_tokens: u64,
    pub total_output_tokens: u64,
    pub total_cache_tokens: u64,
    pub total_thinking_tokens: u64,
    pub avg_tps: f64,
    pub avg_ttft_ms: u64,
    pub hourly_buckets: Vec<HourlyTelemetryBucket>,
    pub models: Vec<ModelTelemetrySummary>,
    pub workspaces: Vec<WorkspaceTelemetrySummary>,
    pub tools: Vec<ToolUsageStat>,
    pub recent_turns: Vec<TelemetryTurn>,
}

impl TelemetrySnapshot {
    pub fn total_tokens(&self) -> u64 {
        self.total_input_tokens + self.total_output_tokens + self.total_cache_tokens
    }

    pub fn cache_hit_rate(&self) -> f64 {
        let denom = self.total_input_tokens + self.total_cache_tokens;
        if denom == 0 {
            0.0
        } else {
            (self.total_cache_tokens as f64) / (denom as f64) * 100.0
        }
    }

    pub fn empty(range: TelemetryRange) -> Self {
        Self {
            range,
            scanned_files: 0,
            total_turns: 0,
            total_input_tokens: 0,
            total_output_tokens: 0,
            total_cache_tokens: 0,
            total_thinking_tokens: 0,
            avg_tps: 0.0,
            avg_ttft_ms: 0,
            hourly_buckets: (0..24)
                .map(|hour| HourlyTelemetryBucket {
                    hour,
                    total_tokens: 0,
                    cache_tokens: 0,
                    turns: 0,
                })
                .collect(),
            models: Vec::new(),
            workspaces: Vec::new(),
            tools: Vec::new(),
            recent_turns: Vec::new(),
        }
    }
}

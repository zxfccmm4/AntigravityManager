use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

use agm_domain::{
    TelemetryParser, TelemetryRange, TelemetrySnapshot, TelemetryToolCallEvent, TelemetryTurn,
};
use tokio::sync::Mutex;

use crate::system::UserEnvironment;

#[derive(Clone)]
struct CachedFileResult {
    mtime_ms: i64,
    size: u64,
    turns: Vec<TelemetryTurn>,
    tool_calls: Vec<TelemetryToolCallEvent>,
}

/// 零代理只读本地遥测仓库，解析 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`，
/// 按 `(mtime, size)` 做文件级内存缓存，未改动文件零重复解析。
pub struct TelemetryRepository {
    base_gemini_dir: PathBuf,
    file_cache: Mutex<HashMap<PathBuf, CachedFileResult>>,
}

impl Default for TelemetryRepository {
    fn default() -> Self {
        Self::new(None)
    }
}

impl TelemetryRepository {
    pub fn new(base_gemini_dir: Option<PathBuf>) -> Self {
        let base_gemini_dir = base_gemini_dir
            .unwrap_or_else(|| UserEnvironment::home_dir().join(".gemini/antigravity"));
        Self {
            base_gemini_dir,
            file_cache: Mutex::new(HashMap::new()),
        }
    }

    pub fn base_gemini_dir(&self) -> &Path {
        &self.base_gemini_dir
    }

    pub async fn load_snapshot(&self, range: TelemetryRange) -> TelemetrySnapshot {
        let brain_dir = self.base_gemini_dir.join("brain");
        let cutoff = range.cutoff_timestamp_ms();
        let mut cache = self.file_cache.lock().await;

        let mut all_turns: Vec<TelemetryTurn> = Vec::new();
        let mut all_tool_calls: Vec<TelemetryToolCallEvent> = Vec::new();
        let mut scanned_count = 0usize;

        if let Ok(entries) = fs::read_dir(&brain_dir) {
            for entry in entries.flatten() {
                let dir = entry.path();
                if !dir.is_dir() {
                    continue;
                }
                let Some(conv_id) = dir.file_name().and_then(|s| s.to_str()) else {
                    continue;
                };
                if conv_id.starts_with('.') {
                    continue;
                }
                let transcript_path = dir.join(".system_generated/logs/transcript.jsonl");
                if !transcript_path.is_file() {
                    continue;
                }
                scanned_count += 1;

                if let Some(parsed) =
                    Self::load_or_parse_transcript(&mut cache, &transcript_path, conv_id, cutoff)
                {
                    if let Some(cutoff_ms) = cutoff {
                        all_turns.extend(
                            parsed
                                .turns
                                .iter()
                                .filter(|t| t.timestamp_ms >= cutoff_ms)
                                .cloned(),
                        );
                        all_tool_calls.extend(
                            parsed
                                .tool_calls
                                .iter()
                                .filter(|t| t.timestamp_ms >= cutoff_ms)
                                .cloned(),
                        );
                    } else {
                        all_turns.extend(parsed.turns.iter().cloned());
                        all_tool_calls.extend(parsed.tool_calls.iter().cloned());
                    }
                }
            }
        }

        TelemetryParser::aggregate(&all_turns, &all_tool_calls, scanned_count, range)
    }

    fn load_or_parse_transcript(
        cache: &mut HashMap<PathBuf, CachedFileResult>,
        path: &Path,
        conversation_id: &str,
        cutoff_ms: Option<i64>,
    ) -> Option<CachedFileResult> {
        let meta = fs::metadata(path).ok()?;
        let file_size = meta.len();
        let mtime_ms = meta
            .modified()
            .ok()?
            .duration_since(UNIX_EPOCH)
            .ok()?
            .as_millis() as i64;

        if let Some(cutoff) = cutoff_ms
            && mtime_ms < cutoff - 60_000
        {
            return None;
        }

        if let Some(cached) = cache.get(path)
            && cached.mtime_ms == mtime_ms
            && cached.size == file_size
        {
            return Some(cached.clone());
        }

        if file_size > 64 * 1024 * 1024 {
            return None;
        }
        let content = fs::read_to_string(path).ok()?;
        let workspace: String = conversation_id.chars().take(8).collect();
        let (turns, tool_calls) =
            TelemetryParser::parse_transcript_jsonl(&content, conversation_id, &workspace);
        let result = CachedFileResult {
            mtime_ms,
            size: file_size,
            turns,
            tool_calls,
        };
        cache.insert(path.to_path_buf(), result.clone());
        Some(result)
    }
}

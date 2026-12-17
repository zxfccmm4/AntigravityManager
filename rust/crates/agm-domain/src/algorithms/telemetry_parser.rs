use std::collections::{HashMap, HashSet};

use chrono::{DateTime, Local, Timelike};
use serde_json::Value;

use crate::models::account::parse_rfc3339_utc;
use crate::models::telemetry::{
    HourlyTelemetryBucket, ModelTelemetrySummary, TelemetryRange, TelemetrySnapshot,
    TelemetryToolCallEvent, TelemetryTurn, ToolUsageStat, WorkspaceTelemetrySummary,
};

pub struct TelemetryParser;

impl TelemetryParser {
    pub fn parse_transcript_jsonl(
        content: &str,
        conversation_id: &str,
        workspace_name: &str,
    ) -> (Vec<TelemetryTurn>, Vec<TelemetryToolCallEvent>) {
        let mut current_model = "Gemini 3.8 Flash High".to_string();
        let mut prev_ts_ms: i64 = 0;
        let mut turns: Vec<TelemetryTurn> = Vec::new();
        let mut tool_calls: Vec<TelemetryToolCallEvent> = Vec::new();
        let mut pending_turn: Option<(usize, usize, usize)> = None;

        for raw_line in content.lines() {
            let trimmed = raw_line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let Ok(obj) = serde_json::from_str::<Value>(trimmed) else {
                continue;
            };
            let Some(map) = obj.as_object() else {
                continue;
            };

            let step_type = map.get("type").and_then(Value::as_str);
            let source = map.get("source").and_then(Value::as_str);
            let status = map.get("status").and_then(Value::as_str);
            let step_index = map
                .get("step_index")
                .and_then(Value::as_u64)
                .unwrap_or(turns.len() as u64);

            if step_type == Some("USER_INPUT")
                && let Some(text) = map.get("content").and_then(Value::as_str)
                    && let Some(extracted) = Self::extract_model_selection(text) {
                        current_model = extracted;
                    }

            let parsed_utc = map
                .get("created_at")
                .and_then(Value::as_str)
                .and_then(parse_rfc3339_utc);
            let explicit_ts_ms = parsed_utc.map(|d| d.timestamp_millis());
            let step_ts_ms = explicit_ts_ms.unwrap_or(prev_ts_ms);

            if let Some((turn_idx, expected_tools, matched_generics)) = pending_turn {
                let is_model_generic = step_type == Some("GENERIC") && source == Some("MODEL");
                if is_model_generic && matched_generics < expected_tools {
                    if let Some(gen_ts) = explicit_ts_ms {
                        let diff = gen_ts - turns[turn_idx].timestamp_ms;
                        if (1_000..=600_000).contains(&diff) {
                            let dur = diff as u64;
                            let out_tokens = turns[turn_idx].output_tokens;
                            turns[turn_idx].duration_ms = dur;
                            turns[turn_idx].tps = (out_tokens as f64) * 1000.0 / (dur as f64);
                        }
                    }
                    let next_matched = matched_generics + 1;
                    pending_turn = if next_matched < expected_tools {
                        Some((turn_idx, expected_tools, next_matched))
                    } else {
                        None
                    };
                } else {
                    pending_turn = None;
                }
            }

            let raw_tools = map
                .get("tool_calls")
                .and_then(Value::as_array)
                .map(Vec::as_slice)
                .unwrap_or(&[]);

            if step_ts_ms > 0 && !raw_tools.is_empty() {
                let is_err = status == Some("ERROR");
                for tc in raw_tools {
                    if let Some(name) = tc.get("name").and_then(Value::as_str)
                        && !name.is_empty() {
                            tool_calls.push(TelemetryToolCallEvent {
                                timestamp_ms: step_ts_ms,
                                name: name.to_string(),
                                is_error: is_err,
                            });
                        }
                }
            }

            let input_tokens = map
                .get("input_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0);
            let output_tokens = map
                .get("output_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0);
            let cache_tokens = map
                .get("cache_read_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0);
            let thinking_chars = map
                .get("thinking")
                .and_then(Value::as_str)
                .map(str::len)
                .unwrap_or(0);
            let thinking_tokens = (thinking_chars / 4) as u64;

            if source == Some("MODEL")
                && step_ts_ms > 0
                && (input_tokens > 0 || output_tokens > 0 || cache_tokens > 0)
            {
                let model = map
                    .get("model")
                    .and_then(Value::as_str)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .unwrap_or_else(|| current_model.clone());

                let dt_local = parsed_utc
                    .or_else(|| DateTime::from_timestamp_millis(step_ts_ms))
                    .map(|d| d.with_timezone(&Local));

                let (hour, time_label) = match dt_local {
                    Some(dt) => (
                        (dt.hour() as i32).clamp(0, 23),
                        dt.format("%Y-%m-%d %H:%M:%S").to_string(),
                    ),
                    None => (0, String::new()),
                };

                let duration_ms = map.get("duration_ms").and_then(Value::as_u64).unwrap_or(0);
                let ttft_ms = map.get("ttft_ms").and_then(Value::as_u64).unwrap_or(0);
                let tps = if duration_ms >= 100 {
                    (output_tokens as f64) * 1000.0 / (duration_ms as f64)
                } else {
                    0.0
                };

                let idx = turns.len();
                turns.push(TelemetryTurn {
                    id: format!("{conversation_id}-{step_index}-{idx}"),
                    conversation_id: conversation_id.to_string(),
                    workspace_name: workspace_name.to_string(),
                    step_index,
                    timestamp_ms: step_ts_ms,
                    hour,
                    time_label,
                    model,
                    input_tokens,
                    output_tokens,
                    cache_tokens,
                    thinking_tokens,
                    ttft_ms,
                    duration_ms,
                    tps,
                    context_used_tokens: input_tokens + cache_tokens,
                    context_budget_tokens: 1_000_000,
                });

                if explicit_ts_ms.is_some()
                    && !raw_tools.is_empty()
                    && output_tokens > 0
                    && duration_ms == 0
                {
                    pending_turn = Some((idx, raw_tools.len(), 0));
                }
            }

            if step_ts_ms > 0 {
                prev_ts_ms = step_ts_ms;
            }
        }

        (turns, tool_calls)
    }

    pub fn aggregate(
        turns: &[TelemetryTurn],
        tool_calls: &[TelemetryToolCallEvent],
        scanned_files: usize,
        range: TelemetryRange,
    ) -> TelemetrySnapshot {
        let mut total_input: u64 = 0;
        let mut total_output: u64 = 0;
        let mut total_cache: u64 = 0;
        let mut total_thinking: u64 = 0;
        let mut measured_out: u64 = 0;
        let mut measured_dur_ms: u64 = 0;
        let mut ttft_sum: u64 = 0;
        let mut ttft_cnt: u64 = 0;

        let mut hourly_total = [0u64; 24];
        let mut hourly_cache = [0u64; 24];
        let mut hourly_turns = [0u64; 24];

        #[derive(Default)]
        struct ModelAcc {
            turns: u64,
            input: u64,
            output: u64,
            cache: u64,
            thinking: u64,
            measured_out: u64,
            measured_dur_ms: u64,
            peak_tps: f64,
            ttft_sum: u64,
            ttft_cnt: u64,
        }

        #[derive(Default)]
        struct WsAcc {
            convs: HashSet<String>,
            turns: u64,
            total_tokens: u64,
            cache_tokens: u64,
            model_tokens: HashMap<String, u64>,
        }

        let mut model_map: HashMap<String, ModelAcc> = HashMap::new();
        let mut ws_map: HashMap<String, WsAcc> = HashMap::new();

        for turn in turns {
            total_input += turn.input_tokens;
            total_output += turn.output_tokens;
            total_cache += turn.cache_tokens;
            total_thinking += turn.thinking_tokens;
            if turn.duration_ms >= 100 && turn.output_tokens > 0 {
                measured_out += turn.output_tokens;
                measured_dur_ms += turn.duration_ms;
            }
            if turn.ttft_ms > 0 {
                ttft_sum += turn.ttft_ms;
                ttft_cnt += 1;
            }

            let h = turn.hour.clamp(0, 23) as usize;
            hourly_total[h] += turn.total_tokens();
            hourly_cache[h] += turn.cache_tokens;
            hourly_turns[h] += 1;

            let m = model_map.entry(turn.model.clone()).or_default();
            m.turns += 1;
            m.input += turn.input_tokens;
            m.output += turn.output_tokens;
            m.cache += turn.cache_tokens;
            m.thinking += turn.thinking_tokens;
            if turn.duration_ms >= 100 && turn.output_tokens > 0 {
                m.measured_out += turn.output_tokens;
                m.measured_dur_ms += turn.duration_ms;
            }
            if turn.tps > m.peak_tps {
                m.peak_tps = turn.tps;
            }
            if turn.ttft_ms > 0 {
                m.ttft_sum += turn.ttft_ms;
                m.ttft_cnt += 1;
            }

            let w = ws_map.entry(turn.workspace_name.clone()).or_default();
            w.convs.insert(turn.conversation_id.clone());
            w.turns += 1;
            w.total_tokens += turn.total_tokens();
            w.cache_tokens += turn.cache_tokens;
            *w.model_tokens.entry(turn.model.clone()).or_insert(0) += turn.total_tokens();
        }

        let mut tool_map: HashMap<String, (u64, u64)> = HashMap::new();
        for tc in tool_calls {
            let entry = tool_map.entry(tc.name.clone()).or_insert((0, 0));
            entry.0 += 1;
            if tc.is_error {
                entry.1 += 1;
            }
        }

        let avg_tps = if measured_dur_ms > 0 {
            (measured_out as f64) * 1000.0 / (measured_dur_ms as f64)
        } else {
            0.0
        };
        let avg_ttft_ms = ttft_sum.checked_div(ttft_cnt).unwrap_or(0);

        let hourly_buckets = (0..24)
            .map(|h| HourlyTelemetryBucket {
                hour: h as i32,
                total_tokens: hourly_total[h],
                cache_tokens: hourly_cache[h],
                turns: hourly_turns[h],
            })
            .collect();

        let mut models: Vec<ModelTelemetrySummary> = model_map
            .into_iter()
            .map(|(model, acc)| ModelTelemetrySummary {
                model,
                turns: acc.turns,
                input_tokens: acc.input,
                output_tokens: acc.output,
                cache_tokens: acc.cache,
                thinking_tokens: acc.thinking,
                avg_tps: if acc.measured_dur_ms > 0 {
                    (acc.measured_out as f64) * 1000.0 / (acc.measured_dur_ms as f64)
                } else {
                    0.0
                },
                peak_tps: acc.peak_tps,
                avg_ttft_ms: acc.ttft_sum.checked_div(acc.ttft_cnt).unwrap_or(0),
            })
            .collect();
        models.sort_by_key(|m| std::cmp::Reverse(m.total_tokens()));

        let mut workspaces: Vec<WorkspaceTelemetrySummary> = ws_map
            .into_iter()
            .map(|(workspace, acc)| {
                let top_model = acc
                    .model_tokens
                    .into_iter()
                    .max_by_key(|(_, tokens)| *tokens)
                    .map(|(m, _)| m)
                    .unwrap_or_else(|| "-".to_string());
                WorkspaceTelemetrySummary {
                    workspace,
                    sessions: acc.convs.len(),
                    turns: acc.turns,
                    total_tokens: acc.total_tokens,
                    cache_tokens: acc.cache_tokens,
                    top_model,
                }
            })
            .collect();
        workspaces.sort_by_key(|w| std::cmp::Reverse(w.total_tokens));

        let mut tools: Vec<ToolUsageStat> = tool_map
            .into_iter()
            .map(|(name, (calls, errors))| ToolUsageStat {
                name,
                calls,
                errors,
            })
            .collect();
        tools.sort_by_key(|t| std::cmp::Reverse(t.calls));

        let mut recent_turns = turns.to_vec();
        recent_turns.sort_by_key(|t| std::cmp::Reverse(t.timestamp_ms));
        recent_turns.truncate(200);

        TelemetrySnapshot {
            range,
            scanned_files,
            total_turns: turns.len() as u64,
            total_input_tokens: total_input,
            total_output_tokens: total_output,
            total_cache_tokens: total_cache,
            total_thinking_tokens: total_thinking,
            avg_tps,
            avg_ttft_ms,
            hourly_buckets,
            models,
            workspaces,
            tools,
            recent_turns,
        }
    }

    fn extract_model_selection(content: &str) -> Option<String> {
        let marker = "Model Selection` from";
        let idx = content.find(marker)?;
        let tail = &content[idx + marker.len()..];
        let to_idx = tail.find(" to ")?;
        let after = &tail[to_idx + 4..];
        let first_sentence = if let Some(end) = after.find(". ") {
            &after[..end]
        } else if let Some(nl) = after.find(['\n', '\r']) {
            &after[..nl]
        } else {
            after
        };
        let candidate = first_sentence.trim().trim_end_matches('.');
        if candidate.is_empty() {
            None
        } else {
            Some(candidate.to_string())
        }
    }
}

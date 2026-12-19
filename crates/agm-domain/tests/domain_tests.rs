#![allow(clippy::too_many_arguments, clippy::field_reassign_with_default)]

use std::collections::HashSet;

use agm_domain::{
    Account, AccountPrivacyMask, AccountSelectionFilter, AppConfig, BanProbeOutcome,
    DeviceFingerprintGenerator, HostActiveStatus, LowQuotaMonitor, LowQuotaPoolKind, ModelQuota,
    ModelPoolPreference, ProtobufWire, QuotaBucket, QuotaDisplayWindow, QuotaGroup, QuotaParser,
    QuotaSummary, SmartPickEngine, SwitchStrategy, TargetHost, TelemetryParser, TelemetryRange,
    TokenInfo,
};
use chrono::{Duration, Utc};
use serde_json::json;

fn sample_account(
    id: &str,
    email: &str,
    gemini: f64,
    claude: f64,
    tier: &str,
    priority: i32,
    last_used: i64,
    tags: Vec<&str>,
) -> Account {
    let mut token = TokenInfo::new(format!("ya29.test-{id}"), format!("1//refresh-{id}"));
    token.expiry_timestamp = 1_900_000_000;
    token.project_id = Some("proj-123".to_string());
    token.id_token = Some("eyJ.fake.jwt".to_string());

    let quota = QuotaSummary {
        gemini_percentage: Some(gemini),
        claude_percentage: Some(claude),
        subscription_tier: Some(tier.to_string()),
        raw_tier: Some(tier.to_string()),
        is_forbidden: false,
        forbidden_reason: None,
        quota_groups: Some(vec![
            QuotaGroup {
                display_name: "Gemini".to_string(),
                description: None,
                buckets: vec![
                    QuotaBucket {
                        bucket_id: "gemini-5h".to_string(),
                        window: "5h".to_string(),
                        remaining_fraction: gemini / 100.0,
                        reset_time: "2099-01-01T05:00:00Z".to_string(),
                        ..Default::default()
                    },
                    QuotaBucket {
                        bucket_id: "gemini-weekly".to_string(),
                        window: "weekly".to_string(),
                        remaining_fraction: 0.9,
                        reset_time: "2099-01-07T00:00:00Z".to_string(),
                        ..Default::default()
                    },
                ],
            },
            QuotaGroup {
                display_name: "Claude".to_string(),
                description: None,
                buckets: vec![
                    QuotaBucket {
                        bucket_id: "claude-5h".to_string(),
                        window: "5h".to_string(),
                        remaining_fraction: claude / 100.0,
                        reset_time: "2099-01-01T04:00:00Z".to_string(),
                        ..Default::default()
                    },
                    QuotaBucket {
                        bucket_id: "claude-weekly".to_string(),
                        window: "weekly".to_string(),
                        remaining_fraction: 0.85,
                        reset_time: "2099-01-07T00:00:00Z".to_string(),
                        ..Default::default()
                    },
                ],
            },
        ]),
        models: vec![
            ModelQuota {
                name: "gemini-3.8-flash".to_string(),
                percentage: gemini,
                reset_time: Some("2099-01-01T05:00:00Z".to_string()),
                display_name: None,
            },
            ModelQuota {
                name: "claude-sonnet-4-6".to_string(),
                percentage: claude,
                reset_time: Some("2099-01-01T04:00:00Z".to_string()),
                display_name: None,
            },
        ],
        last_updated: Utc::now().timestamp(),
    };

    let mut acc = Account::new(email, token);
    acc.id = id.to_string();
    acc.name = Some("Alice".to_string());
    acc.priority = priority;
    acc.device_profile = Some(DeviceFingerprintGenerator::generate_profile());
    acc.quota = Some(quota);
    acc.tags = tags.into_iter().map(str::to_string).collect();
    acc.last_used = last_used;
    acc
}

#[test]
fn test_protobuf_wire_roundtrip_and_personal_email_gcp_override() {
    let oauth_personal = ProtobufWire::create_oauth_info(
        "ya29.abc",
        "1//ref",
        1_900_000_000,
        true,
        Some("id.tok"),
        Some("user@gmail.com"),
    );
    assert_eq!(
        ProtobufWire::find_field(&oauth_personal, 3).unwrap().unwrap(),
        b"1//ref"
    );
    // Personal gmail forces gcp_tos off (no field 6 varint)
    let entry = ProtobufWire::create_unified_state_entry_base64(
        "oauthTokenInfoSentinelKey",
        &oauth_personal,
    );
    let (key, decoded) =
        ProtobufWire::decode_unified_state_entry(&entry, Some("oauthTokenInfoSentinelKey"))
            .unwrap();
    assert_eq!(key, "oauthTokenInfoSentinelKey");
    assert_eq!(decoded, oauth_personal);
}

#[test]
fn test_quota_merge_and_ban_classification() {
    let soon1 = (Utc::now() + Duration::hours(1)).to_rfc3339();
    let soon2 = (Utc::now() + Duration::hours(2)).to_rfc3339();
    let summary_json = json!({
        "groups": [
            {
                "displayName": "Gemini Pool",
                "buckets": [
                    { "bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.40, "resetTime": "" },
                    { "bucketId": "gemini-weekly", "window": "weekly", "remainingFraction": 0.85, "resetTime": "2099-01-10T00:00:00Z" }
                ]
            },
            {
                "displayName": "Claude 3P",
                "buckets": [
                    { "bucketId": "claude-5h", "window": "5h", "remainingFraction": 0.90, "resetTime": "2099-01-01T05:00:00Z" },
                    { "bucketId": "claude-weekly", "window": "weekly", "remainingFraction": 0.25, "resetTime": "2099-01-08T00:00:00Z" }
                ]
            }
        ]
    });
    let models_json = json!({
        "models": {
            "gemini-3.8-flash": {
                "displayName": "Gemini 3.8 Flash",
                "quotaInfo": { "remainingFraction": 0.40, "resetTime": soon1 }
            },
            "claude-sonnet-4-6": {
                "displayName": "Claude Sonnet 4.6",
                "quotaInfo": { "remainingFraction": 0.25, "resetTime": soon2 }
            },
            "gemini-exhausted": {
                "displayName": "Gemini Exhausted",
                "quotaInfo": { "resetTime": soon1 }
            },
            "claude-opus-5-5-disabled": {
                "displayName": "Claude Opus 5.5"
            },
            "gemini-4-neon-hidden": {
                "displayName": "Gemini Neon",
                "isDisabled": true
            }
        }
    });

    let merged = QuotaParser::merge_quota_responses(Some(&summary_json), Some(&models_json));
    assert!((merged.effective_gemini_percentage().unwrap() - 40.0).abs() < 0.1);
    assert!((merged.effective_claude_percentage().unwrap() - 25.0).abs() < 0.1);
    assert_eq!(merged.models.len(), 3);
    // Proto3 omitted remainingFraction with resetTime => 0.0%
    let exhausted = merged
        .models
        .iter()
        .find(|m| m.name == "gemini-exhausted")
        .unwrap();
    assert_eq!(exhausted.percentage, 0.0);
    // Backfilled 5h resetTime for consumed Gemini bucket
    assert_eq!(
        merged
            .dual_pool_snapshot(ModelPoolPreference::Gemini)
            .five_hour_reset_time
            .as_deref(),
        Some(soon1.as_str())
    );

    assert_eq!(
        QuotaParser::classify_ban_probe_response(200, r#"{"candidates":[]}"#),
        BanProbeOutcome::NotBanned
    );
    assert_eq!(
        QuotaParser::classify_ban_probe_response(429, r#"{"error":{"message":"quota exhausted"}}"#),
        BanProbeOutcome::NotBanned
    );
    assert_eq!(
        QuotaParser::classify_ban_probe_response(401, r#"{"error":{"message":"UNAUTHENTICATED"}}"#),
        BanProbeOutcome::Unauthorized
    );

    match QuotaParser::classify_ban_probe_response(
        403,
        r#"{"error":{"message":"Violation of Terms of Service","details":[{"reason":"TOS_VIOLATION","metadata":{"appeal_url":"https://support.google.com/appeal"}}]}}"#,
    ) {
        BanProbeOutcome::Banned { info } => {
            assert_eq!(info.code, "TOS_VIOLATION");
            assert_eq!(
                info.appeal_url.as_deref(),
                Some("https://support.google.com/appeal")
            );
        }
        other => panic!("expected banned, got {other:?}"),
    }

    match QuotaParser::classify_ban_probe_response(
        403,
        r#"{"error":{"message":"VALIDATION_REQUIRED: please verify your account at https://accounts.google.com/verify"}}"#,
    ) {
        BanProbeOutcome::ValidationRequired { url, .. } => {
            assert_eq!(url.as_deref(), Some("https://accounts.google.com/verify"));
        }
        other => panic!("expected validationRequired, got {other:?}"),
    }
}

#[test]
fn test_smart_pick_strategies() {
    let free_high = sample_account("free-high", "free@gmail.com", 95.0, 90.0, "FREE", 20, 300, vec![]);
    let ultra_mid = sample_account("ultra-mid", "ultra@gmail.com", 60.0, 70.0, "ULTRA", 80, 200, vec![]);
    let pro_idle = sample_account("pro-idle", "pro@gmail.com", 50.0, 55.0, "PRO", 60, 10, vec!["vip"]);
    let mut banned = sample_account("banned", "banned@gmail.com", 100.0, 100.0, "ULTRA", 100, 0, vec![]);
    banned.banned = true;

    let pool = vec![free_high, ultra_mid, pro_idle, banned];

    let max_pick = SmartPickEngine::pick_best(&pool, &AccountSelectionFilter::default()).unwrap();
    assert_eq!(max_pick.account.id, "free-high");

    let tier_pick = SmartPickEngine::pick_best(
        &pool,
        &AccountSelectionFilter {
            strategy: SwitchStrategy::TierFirst,
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(tier_pick.account.id, "ultra-mid");

    let lru_pick = SmartPickEngine::pick_best(
        &pool,
        &AccountSelectionFilter {
            strategy: SwitchStrategy::LeastUsed,
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(lru_pick.account.id, "pro-idle");

    let tag_pick = SmartPickEngine::pick_best(
        &pool,
        &AccountSelectionFilter {
            required_tag: Some("VIP".to_string()),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(tag_pick.account.id, "pro-idle");
}

#[test]
fn test_privacy_mask_and_legacy_config_decoding() {
    assert_eq!(
        AccountPrivacyMask::mask_email("alice.smith@gmail.com", true),
        "al•••h@g•••.com"
    );
    assert_eq!(
        AccountPrivacyMask::compact_menu_bar_email("alice.smith@gmail.com", false),
        "alice.smith"
    );
    assert_eq!(
        AccountPrivacyMask::compact_menu_bar_email("alice.smith@gmail.com", true),
        "al•••h"
    );
    assert_eq!(
        AccountPrivacyMask::compact_menu_bar_email("bob@corp.io", false),
        "bob@corp.io"
    );
    assert_eq!(
        AccountPrivacyMask::mask_identifier("auth0|user_1234567890", true),
        "auth••••7890"
    );

    let legacy_json = r#"{"theme":"dark","quota_polling_interval_minutes":999}"#;
    let cfg: AppConfig = serde_json::from_str(legacy_json).unwrap();
    assert_eq!(cfg.quota_polling_interval_minutes, 120);
    assert_eq!(cfg.quota_display_window, QuotaDisplayWindow::FiveHour);
    assert!(cfg.low_quota_alert_enabled);
    assert!(!cfg.mask_account_info);
}

#[test]
fn test_low_quota_monitor_and_deduplication() {
    let low = sample_account("low", "low@gmail.com", 80.0, 1.5, "PRO", 50, 100, vec![]);
    let healthy = sample_account("good", "good@gmail.com", 75.0, 92.0, "PRO", 50, 50, vec![]);
    let hosts = vec![HostActiveStatus {
        host: TargetHost::App,
        installed: true,
        running: true,
        active_email: Some("low@gmail.com".to_string()),
        matched_account_id: Some("low".to_string()),
        storage_path: None,
    }];
    let mut cfg = AppConfig::default();
    cfg.auto_switch_threshold_percent = 2;

    let alert = LowQuotaMonitor::evaluate(&[low.clone(), healthy.clone()], &hosts, &cfg, &HashSet::new())
        .expect("should alert");
    assert_eq!(alert.breaches.len(), 1);
    assert_eq!(alert.breaches[0].pool, LowQuotaPoolKind::Claude5h);
    assert_eq!(alert.recommended_candidate.as_ref().unwrap().account.id, "good");

    let mut dismissed = HashSet::new();
    dismissed.insert(alert.fingerprint);
    assert!(LowQuotaMonitor::evaluate(&[low, healthy], &hosts, &cfg, &dismissed).is_none());
}

#[test]
fn test_telemetry_jsonl_parsing_and_tps() {
    let sample = r#"
{"type":"USER_INPUT","source":"USER","created_at":"2026-11-28T10:00:00Z","content":"The user changed setting `Model Selection` from None to Claude Sonnet 4.6."}
{"type":"PLANNER_RESPONSE","source":"MODEL","step_index":1,"created_at":"2026-11-28T10:00:01Z","input_tokens":1200,"output_tokens":300,"cache_read_tokens":4800,"thinking":"abcdef12","tool_calls":[{"name":"read_file"}]}
{"type":"GENERIC","source":"MODEL","step_index":2,"created_at":"2026-11-28T10:00:04Z"}
"#;
    let (turns, tool_calls) = TelemetryParser::parse_transcript_jsonl(sample, "conv-abc", "DemoApp");
    assert_eq!(turns.len(), 1);
    assert_eq!(turns[0].model, "Claude Sonnet 4.6");
    assert_eq!(turns[0].duration_ms, 3000);
    assert!((turns[0].tps - 100.0).abs() < 0.1);
    assert!((turns[0].cache_hit_rate() - 80.0).abs() < 0.1);
    assert_eq!(turns[0].thinking_tokens, 2);
    assert_eq!(tool_calls.len(), 1);
    assert_eq!(tool_calls[0].name, "read_file");

    let snap = TelemetryParser::aggregate(&turns, &tool_calls, 1, TelemetryRange::All);
    assert_eq!(snap.total_turns, 1);
    assert_eq!(snap.models[0].model, "Claude Sonnet 4.6");
}

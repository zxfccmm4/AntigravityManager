#![allow(clippy::too_many_arguments, clippy::field_reassign_with_default)]

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

use agm_core::{
    BanCheckPolicy, HostSwitchService, QuotaService, SwitchError, SwitchTimingConfiguration,
};
use agm_domain::{
    Account, AccountPrivacyMask, AccountSelectionFilter, AppConfig, BanProbeOutcome,
    DeviceFingerprintGenerator, HostActiveStatus, LowQuotaMonitor, LowQuotaPoolKind, ModelQuota,
    ProtobufWire, QuotaBucket, QuotaDisplayWindow, QuotaGroup, QuotaParser, QuotaSummary,
    SmartPickEngine, SwitchStrategy, TargetHost, TelemetryParser, TelemetryRange, TokenInfo,
};
use agm_infra::network::quota_client::QuotaEndpoints;
use agm_infra::{
    AccountStore, HubFingerprint, LocalOAuthCallbackServer, OAuthClient, OAuthError,
    ProcessExecutionResult, QuotaClient, SqliteStateInjector, SystemEnvironment,
    TelemetryRepository,
};
use async_trait::async_trait;
use chrono::{Duration as ChronoDuration, Utc};
use serde_json::json;
use tempfile::TempDir;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::Mutex;

fn sample_account(
    id: &str,
    email: &str,
    gemini: f64,
    claude: f64,
    tier: &str,
    priority: i32,
    last_used: i64,
    project_id: Option<&str>,
    is_gcp_tos: bool,
    tags: Vec<&str>,
) -> Account {
    let mut token = TokenInfo::new(format!("ya29.test-access-{id}"), format!("1//test-refresh-{id}"));
    token.expiry_timestamp = 1_900_000_000;
    token.project_id = project_id.map(str::to_string);
    token.id_token = Some("eyJ.fake.jwt".to_string());
    token.is_gcp_tos = is_gcp_tos;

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

#[derive(Clone)]
struct MockState {
    terminated_pids: Vec<(Vec<i32>, bool)>,
    graceful_quits: Vec<String>,
    force_terminates: Vec<String>,
    launched_apps: Vec<String>,
    keychain_writes: Vec<(String, String)>,
    keychain_deletes: Vec<(String, String)>,
    keychain_store: HashMap<(String, String), String>,
    keychain_write_should_fail: bool,
    ls_pids: Vec<i32>,
    app_pids: Vec<i32>,
    workspace_running: bool,
    ls_polls_after_kill: usize,
    ls_respawn_after_polls: Option<usize>,
    graceful_quit_succeeds: bool,
    force_quit_clears_app: bool,
    launch_succeeds_on_attempt: usize,
    launch_observed_running_app_before_launch: bool,
}

impl Default for MockState {
    fn default() -> Self {
        Self {
            terminated_pids: Vec::new(),
            graceful_quits: Vec::new(),
            force_terminates: Vec::new(),
            launched_apps: Vec::new(),
            keychain_writes: Vec::new(),
            keychain_deletes: Vec::new(),
            keychain_store: HashMap::new(),
            keychain_write_should_fail: false,
            ls_pids: vec![1001],
            app_pids: vec![500],
            workspace_running: true,
            ls_polls_after_kill: 0,
            ls_respawn_after_polls: Some(2),
            graceful_quit_succeeds: true,
            force_quit_clears_app: true,
            launch_succeeds_on_attempt: 1,
            launch_observed_running_app_before_launch: false,
        }
    }
}

struct MockSystemEnvironment {
    state: Mutex<MockState>,
}

impl MockSystemEnvironment {
    fn new(configure: impl FnOnce(&mut MockState)) -> Self {
        let mut st = MockState::default();
        configure(&mut st);
        Self {
            state: Mutex::new(st),
        }
    }

    async fn snapshot(&self) -> MockState {
        self.state.lock().await.clone()
    }
}

#[async_trait]
impl SystemEnvironment for MockSystemEnvironment {
    async fn run_command(
        &self,
        _executable: &str,
        _arguments: &[String],
        _stdin: Option<&str>,
    ) -> ProcessExecutionResult {
        ProcessExecutionResult {
            exit_code: 0,
            stdout: String::new(),
            stderr: String::new(),
        }
    }

    async fn find_process_pids(&self, pattern: &str) -> Vec<i32> {
        let mut st = self.state.lock().await;
        if pattern.contains("language_server") {
            if st.ls_pids.is_empty()
                && let Some(target) = st.ls_respawn_after_polls
            {
                st.ls_polls_after_kill += 1;
                if st.ls_polls_after_kill >= target {
                    st.ls_pids = vec![2002];
                }
            }
            return st.ls_pids.clone();
        }
        if pattern.to_lowercase().contains("antigravity") {
            return st.app_pids.clone();
        }
        Vec::new()
    }

    async fn terminate_processes(&self, pids: &[i32], force: bool) {
        let mut st = self.state.lock().await;
        st.terminated_pids.push((pids.to_vec(), force));
        let set: HashSet<i32> = pids.iter().copied().collect();
        st.ls_pids.retain(|p| !set.contains(p));
        if force {
            st.app_pids.retain(|p| !set.contains(p));
            if st.app_pids.is_empty() {
                st.workspace_running = false;
            }
        }
    }

    async fn request_graceful_quit(&self, app_name: &str, _bundle_id: Option<&str>) -> bool {
        let mut st = self.state.lock().await;
        st.graceful_quits.push(app_name.to_string());
        if st.graceful_quit_succeeds {
            st.app_pids.clear();
            st.ls_pids.clear();
            st.workspace_running = false;
        }
        true
    }

    async fn force_terminate_application(&self, app_name: &str, _bundle_id: Option<&str>) {
        let mut st = self.state.lock().await;
        st.force_terminates.push(app_name.to_string());
        if st.force_quit_clears_app {
            st.workspace_running = false;
        }
    }

    async fn is_application_running(&self, _app_name: &str, _bundle_id: Option<&str>) -> bool {
        self.state.lock().await.workspace_running
    }

    async fn installed_application_path(
        &self,
        app_name: &str,
        _bundle_id: Option<&str>,
    ) -> Option<PathBuf> {
        Some(PathBuf::from(format!("/Applications/{app_name}.app")))
    }

    async fn launch_application(&self, app_name: &str) -> bool {
        let mut st = self.state.lock().await;
        if st.workspace_running || !st.app_pids.is_empty() {
            st.launch_observed_running_app_before_launch = true;
        }
        st.launched_apps.push(app_name.to_string());
        if st.launched_apps.len() >= st.launch_succeeds_on_attempt {
            st.app_pids = vec![9001];
            st.workspace_running = true;
        }
        true
    }

    async fn write_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
        secret: &str,
    ) -> bool {
        let mut st = self.state.lock().await;
        if st.keychain_write_should_fail {
            return false;
        }
        st.keychain_writes
            .push((service.to_string(), account_name.to_string()));
        st.keychain_store.insert(
            (service.to_string(), account_name.to_string()),
            secret.to_string(),
        );
        true
    }

    async fn read_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
    ) -> Option<String> {
        self.state
            .lock()
            .await
            .keychain_store
            .get(&(service.to_string(), account_name.to_string()))
            .cloned()
    }

    async fn delete_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
    ) -> bool {
        let mut st = self.state.lock().await;
        st.keychain_deletes
            .push((service.to_string(), account_name.to_string()));
        st.keychain_store
            .remove(&(service.to_string(), account_name.to_string()));
        true
    }

    async fn open_folder(&self, _path: &Path) {}
    async fn open_url(&self, _url: &str) {}
}

fn fast_timing() -> SwitchTimingConfiguration {
    SwitchTimingConfiguration {
        poll_interval_ms: 5,
        language_server_exit_timeout_ms: 40,
        language_server_force_kill_after_ms: 20,
        language_server_respawn_timeout_ms: 80,
        graceful_quit_timeout_ms: 40,
        force_kill_wait_timeout_ms: 60,
        post_exit_settle_ms: 5,
        launch_verify_timeout_ms: 60,
        launch_retry_delay_ms: 10,
    }
}

async fn spawn_mock_http_server<F>(handler: F) -> String
where
    F: Fn(&str, &str, &str) -> (u16, String) + Send + Sync + 'static,
{
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let handler = Arc::new(handler);

    tokio::spawn(async move {
        while let Ok((mut stream, _)) = listener.accept().await {
            let handler = handler.clone();
            tokio::spawn(async move {
                let mut buf = vec![0u8; 65536];
                let n = stream.read(&mut buf).await.unwrap_or(0);
                if n == 0 {
                    return;
                }
                let raw = String::from_utf8_lossy(&buf[..n]);
                let mut lines = raw.lines();
                let first = lines.next().unwrap_or("");
                let path = first.split_whitespace().nth(1).unwrap_or("/");
                let mut auth = String::new();
                for line in lines {
                    if line.is_empty() {
                        break;
                    }
                    if let Some((k, v)) = line.split_once(':')
                        && k.eq_ignore_ascii_case("authorization")
                    {
                        auth = v.trim().to_string();
                    }
                }
                let body = raw
                    .split_once("\r\n\r\n")
                    .map(|(_, b)| b)
                    .unwrap_or_default();
                let (status, resp_body) = handler(path, &auth, body);
                let resp = format!(
                    "HTTP/1.1 {status} OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                    resp_body.len()
                );
                let _ = stream.write_all(resp.as_bytes()).await;
                let _ = stream.shutdown().await;
            });
        }
    });

    format!("http://{addr}")
}

#[tokio::test]
async fn test_storage_crud_reorder_and_backup_import_export() {
    let dir = TempDir::new().unwrap();
    let store = AccountStore::new(Some(dir.path().to_path_buf())).unwrap();

    let a1 = sample_account("acc-1", "one@gmail.com", 80.0, 60.0, "PRO", 50, 1000, Some("p1"), false, vec!["work"]);
    let a2 = sample_account("acc-2", "two@gmail.com", 80.0, 60.0, "PRO", 50, 1000, Some("p2"), false, vec!["personal"]);
    store.save_account(&a1).await.unwrap();
    store.save_account(&a2).await.unwrap();

    let ids: Vec<String> = store.list_accounts().await.into_iter().map(|a| a.id).collect();
    assert_eq!(ids, vec!["acc-1", "acc-2"]);

    store
        .reorder_accounts(&["acc-2".to_string(), "acc-1".to_string()])
        .await
        .unwrap();
    let reordered: Vec<String> = store.list_accounts().await.into_iter().map(|a| a.id).collect();
    assert_eq!(reordered, vec!["acc-2", "acc-1"]);

    let backup = store.export_backup_data().await.unwrap();
    let dir2 = TempDir::new().unwrap();
    let store2 = AccountStore::new(Some(dir2.path().to_path_buf())).unwrap();
    let imported = store2.import_backup_data(&backup, true).await.unwrap();
    assert_eq!(imported, 2);
    assert_eq!(store2.list_accounts().await.len(), 2);

    assert!(!AccountStore::is_safe_account_id("../escape"));
    assert!(!AccountStore::is_safe_account_id("a/b"));
    assert!(AccountStore::is_safe_account_id("acc-safe_123"));
}

#[test]
fn test_protobuf_and_sqlite_state_injection_round_trip() {
    let dir = TempDir::new().unwrap();
    let db_path = dir.path().join("state.vscdb");

    let conn = rusqlite::Connection::open(&db_path).unwrap();
    conn.execute("CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT)", [])
        .unwrap();
    conn.execute(
        "INSERT INTO ItemTable (key, value) VALUES ('jetskiStateSync.agentManagerInitState', 'stale')",
        [],
    )
    .unwrap();

    let corp = sample_account(
        "corp-1",
        "corp@company.com",
        80.0,
        60.0,
        "ENTERPRISE",
        50,
        1000,
        Some("vertex-prod-1"),
        true,
        vec![],
    );
    SqliteStateInjector::inject_sqlite_state(&db_path, &corp).unwrap();

    assert_eq!(
        SqliteStateInjector::read_active_email(&db_path).as_deref(),
        Some("corp@company.com")
    );
    assert_eq!(
        SqliteStateInjector::extract_refresh_token(&db_path).as_deref(),
        Some("1//test-refresh-corp-1")
    );
    let q = |key: &str| -> Option<String> {
        conn.query_row("SELECT value FROM ItemTable WHERE key = ?1", [key], |r| r.get(0))
            .ok()
    };
    assert_eq!(q("agy.onboarding.lastLoginUsername").as_deref(), Some("corp@company.com"));
    assert_eq!(q("agy.onboarding.lastLoginIsGcpTos").as_deref(), Some("true"));
    assert!(q("jetskiStateSync.agentManagerInitState").is_none());
    assert!(q("antigravityUnifiedStateSync.enterprisePreferences").is_some());

    let oauth_b64 = q("antigravityUnifiedStateSync.oauthToken").unwrap();
    let (auth_key, auth_json) = ProtobufWire::decode_unified_state_entry(
        &oauth_b64,
        Some("authStateWithContextSentinelKey"),
    )
    .unwrap();
    assert_eq!(auth_key, "authStateWithContextSentinelKey");
    let auth_str = String::from_utf8(auth_json).unwrap();
    assert!(auth_str.contains("\"signedIn\""));
    assert!(auth_str.contains("vertex-prod-1"));

    let personal = sample_account(
        "pers-1",
        "me@gmail.com",
        80.0,
        60.0,
        "PRO",
        50,
        1000,
        None,
        false,
        vec![],
    );
    SqliteStateInjector::inject_sqlite_state(&db_path, &personal).unwrap();
    assert_eq!(
        SqliteStateInjector::read_active_email(&db_path).as_deref(),
        Some("me@gmail.com")
    );
    assert!(q("antigravityUnifiedStateSync.enterprisePreferences").is_none());
}

#[test]
fn test_device_fingerprint_and_oauth_code_extraction() {
    let profile = DeviceFingerprintGenerator::generate_profile();
    assert!(profile.machine_id.starts_with("auth0|user_"));
    assert_eq!(profile.machine_id.len(), "auth0|user_".len() + 32);
    assert!(profile.sqm_id.starts_with('{') && profile.sqm_id.ends_with('}'));

    assert_eq!(
        OAuthClient::extract_code(
            "http://127.0.0.1:54321/oauth-callback?state=abc&code=4%2F0AfJohTest&scope=email"
        ),
        "4/0AfJohTest"
    );
    assert_eq!(OAuthClient::extract_code("  4/rawCode123  "), "4/rawCode123");
}

#[tokio::test]
async fn test_async_hot_switch_waits_past_cooldown_and_restarts_only_language_server() {
    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());
    let app_storage = dir.path().join("app_storage");
    fs::create_dir_all(&app_storage).unwrap();

    let mut cfg = AppConfig::default();
    cfg.custom_paths.app_storage_dir = Some(app_storage.to_string_lossy().into_owned());
    store.save_config(&cfg).await.unwrap();

    let acc = sample_account("acc-hot", "hot@gmail.com", 80.0, 60.0, "PRO", 50, 1000, Some("p1"), false, vec![]);
    store.save_account(&acc).await.unwrap();

    let mock_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.ls_pids = vec![1001];
        st.app_pids = vec![500];
        st.workspace_running = true;
        st.ls_respawn_after_polls = Some(2);
    }));

    let switcher = HostSwitchService::new(
        store,
        mock_sys.clone(),
        OAuthClient::new(),
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );

    switcher
        .switch_account("acc-hot", TargetHost::App, Some(false), false)
        .await
        .unwrap();

    let snap = mock_sys.snapshot().await;
    assert_eq!(snap.terminated_pids.len(), 1);
    assert_eq!(snap.terminated_pids[0], (vec![1001], false));
    assert!(snap.graceful_quits.is_empty());
    assert!(snap.launched_apps.is_empty());
    assert!(!snap.keychain_writes.is_empty());
}

#[tokio::test]
async fn test_fallback_clean_restart_escalates_stubborn_app_and_launches_only_after_zero_processes() {
    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());
    let app_storage = dir.path().join("app_storage");
    fs::create_dir_all(&app_storage).unwrap();

    let mut cfg = AppConfig::default();
    cfg.custom_paths.app_storage_dir = Some(app_storage.to_string_lossy().into_owned());
    store.save_config(&cfg).await.unwrap();

    let acc = sample_account("acc-clean", "clean@gmail.com", 80.0, 60.0, "PRO", 50, 1000, Some("p1"), false, vec![]);
    store.save_account(&acc).await.unwrap();

    let mock_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.ls_pids = vec![1001];
        st.app_pids = vec![500];
        st.workspace_running = true;
        st.ls_respawn_after_polls = None;
        st.graceful_quit_succeeds = false;
        st.force_quit_clears_app = true;
    }));

    let switcher = HostSwitchService::new(
        store,
        mock_sys.clone(),
        OAuthClient::new(),
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );

    switcher
        .switch_account("acc-clean", TargetHost::App, Some(false), false)
        .await
        .unwrap();

    let snap = mock_sys.snapshot().await;
    assert_eq!(snap.graceful_quits, vec!["Antigravity"]);
    assert_eq!(snap.force_terminates, vec!["Antigravity"]);
    assert_eq!(snap.launched_apps, vec!["Antigravity"]);
    assert!(!snap.launch_observed_running_app_before_launch);
}

#[tokio::test]
async fn test_local_oauth_callback_server_cancellation() {
    let server = LocalOAuthCallbackServer::start("state-123".to_string())
        .await
        .unwrap();
    assert!(server.redirect_uri().starts_with("http://127.0.0.1:"));

    server.cancel().await;
    let err = server.wait_for_code().await.unwrap_err();
    assert_eq!(err, OAuthError::CallbackCancelled);
}

#[tokio::test]
async fn test_quota_client_short_circuits_on_403_and_probe_falls_back_on_404() {
    let summary_calls = Arc::new(AtomicUsize::new(0));
    let probe_calls = Arc::new(AtomicUsize::new(0));
    let sc = summary_calls.clone();
    let pc = probe_calls.clone();

    let base = spawn_mock_http_server(move |path, _auth, body| {
        if path.contains("retrieveUserQuotaSummary") {
            sc.fetch_add(1, Ordering::SeqCst);
            (
                403,
                r#"{"error":{"message":"Violation of Terms of Service","details":[{"reason":"TOS_VIOLATION"}]}}"#
                    .to_string(),
            )
        } else if path.contains("generateContent") {
            let n = pc.fetch_add(1, Ordering::SeqCst);
            if n == 0 || body.contains("gemini-2.5-flash-lite") {
                (404, r#"{"error":{"message":"model not found"}}"#.to_string())
            } else {
                (200, r#"{"candidates":[{"content":{}}]}"#.to_string())
            }
        } else {
            (403, r#"{"error":{"message":"TOS_VIOLATION"}}"#.to_string())
        }
    })
    .await;

    let endpoints = QuotaEndpoints {
        load_project: vec![format!("{base}/load1")],
        fetch_models: vec![format!("{base}/models1"), format!("{base}/models2")],
        quota_summary: vec![
            format!("{base}/retrieveUserQuotaSummary/1"),
            format!("{base}/retrieveUserQuotaSummary/2"),
        ],
        ban_probe: vec![format!("{base}/generateContent")],
    };
    let client = QuotaClient::with_endpoints(HubFingerprint::baseline(), endpoints);

    let res = client.fetch_quota_safe("tok", Some("proj"), false).await;
    assert!(matches!(res, agm_domain::QuotaFetchResult::Banned(_)));
    // Must short-circuit on first 403 without hitting second summary endpoint!
    assert_eq!(summary_calls.load(Ordering::SeqCst), 1);

    let probe = client
        .probe_account_ban("tok", Some("proj"), &[], Duration::from_secs(5))
        .await;
    assert_eq!(probe, BanProbeOutcome::NotBanned);
    assert_eq!(probe_calls.load(Ordering::SeqCst), 2);
}

#[tokio::test]
async fn test_quota_service_batch_refresh_detects_ban_and_revocation_and_batch_saves() {
    let base = spawn_mock_http_server(|path, auth, _body| {
        if path == "/token" {
            return (
                400,
                r#"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#
                    .to_string(),
            );
        }
        if auth.contains("banned-token") {
            if path.contains("generateContent") {
                return (
                    403,
                    r#"{"error":{"message":"Violation of Terms of Service","details":[{"reason":"TOS_VIOLATION"}]}}"#
                        .to_string(),
                );
            }
            return (
                200,
                json!({
                    "groups": [{
                        "displayName": "Gemini",
                        "buckets": [{"bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.7}]
                    }]
                })
                .to_string(),
            );
        }
        if path.contains("generateContent") {
            return (200, r#"{"candidates":[]}"#.to_string());
        }
        (
            200,
            json!({
                "groups": [{
                    "displayName": "Gemini",
                    "buckets": [{"bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.9}]
                }]
            })
            .to_string(),
        )
    })
    .await;

    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());

    let mut healthy = sample_account("ok-1", "ok@gmail.com", 50.0, 50.0, "PRO", 50, 0, Some("p1"), false, vec![]);
    healthy.token.access_token = "ok-token".to_string();
    let mut banned = sample_account("ban-1", "ban@gmail.com", 50.0, 50.0, "PRO", 50, 0, Some("p1"), false, vec![]);
    banned.token.access_token = "banned-token".to_string();
    let mut revoked = sample_account("rev-1", "rev@gmail.com", 50.0, 50.0, "PRO", 50, 0, Some("p1"), false, vec![]);
    revoked.token.access_token = String::new();
    revoked.token.expiry_timestamp = 1;

    store.save_accounts_batch(&[healthy, banned, revoked]).await.unwrap();

    let oauth = OAuthClient::with_endpoints(format!("{base}/token"), format!("{base}/userinfo"));
    let quota_client = QuotaClient::with_endpoints(
        HubFingerprint::baseline(),
        QuotaEndpoints {
            load_project: vec![format!("{base}/loadCodeAssist")],
            fetch_models: vec![format!("{base}/fetchAvailableModels")],
            quota_summary: vec![format!("{base}/retrieveUserQuotaSummary")],
            ban_probe: vec![format!("{base}/generateContent")],
        },
    );
    let svc = QuotaService::new(store.clone(), oauth, quota_client);
    let summary = svc
        .refresh_all_quotas(
            &["ok-1".into(), "ban-1".into(), "rev-1".into()],
            4,
            BanCheckPolicy::Always,
            None::<Arc<fn(Account)>>,
        )
        .await;

    assert_eq!(summary.succeeded, 3);
    assert_eq!(summary.newly_banned_accounts.len(), 1);
    assert_eq!(summary.newly_banned_accounts[0].id, "ban-1");

    let saved_ban = store.load_account("ban-1").await.unwrap();
    assert!(saved_ban.banned);
    let saved_rev = store.load_account("rev-1").await.unwrap();
    assert!(saved_rev.disabled);
}

#[tokio::test]
async fn test_host_switch_blocks_restricted_and_pre_switch_detects_new_ban() {
    let base = spawn_mock_http_server(|path, _auth, _body| {
        if path == "/token" {
            (
                200,
                json!({
                    "access_token": "ya29.test-access-b1",
                    "expires_in": 3600,
                    "token_type": "Bearer",
                    "scope": "openid email profile https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/aicode"
                })
                .to_string(),
            )
        } else if path.contains("generateContent") {
            (
                403,
                r#"{"error":{"message":"Account has been suspended","details":[{"reason":"ACCOUNT_SUSPENDED"}]}}"#
                    .to_string(),
            )
        } else {
            (200, "{}".to_string())
        }
    })
    .await;

    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());

    let mut already_banned = sample_account("b0", "b0@gmail.com", 90.0, 90.0, "PRO", 50, 0, Some("p"), false, vec![]);
    already_banned.banned = true;
    let newly_banned = sample_account("b1", "b1@gmail.com", 90.0, 90.0, "PRO", 50, 0, Some("p"), false, vec![]);
    store.save_accounts_batch(&[already_banned, newly_banned]).await.unwrap();

    let quota_client = QuotaClient::with_endpoints(
        HubFingerprint::baseline(),
        QuotaEndpoints {
            load_project: vec![format!("{base}/loadCodeAssist")],
            fetch_models: vec![format!("{base}/fetchAvailableModels")],
            quota_summary: vec![format!("{base}/retrieveUserQuotaSummary")],
            ban_probe: vec![format!("{base}/generateContent")],
        },
    );

    let oauth = OAuthClient::with_endpoints(format!("{base}/token"), format!("{base}/userinfo"));
    let switcher = HostSwitchService::new(
        store.clone(),
        Arc::new(MockSystemEnvironment::new(|_| {})),
        oauth,
        Some(quota_client),
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );

    let err0 = switcher
        .switch_account("b0", TargetHost::Agy, None, true)
        .await
        .unwrap_err();
    assert!(matches!(err0, SwitchError::AccountRestricted { .. }));

    let err1 = switcher
        .switch_account("b1", TargetHost::Agy, None, true)
        .await
        .unwrap_err();
    assert!(matches!(err1, SwitchError::AccountRestricted { .. }));
    assert!(store.load_account("b1").await.unwrap().banned);
}

#[tokio::test]
async fn test_telemetry_repository_scans_and_caches_jsonl() {
    let dir = TempDir::new().unwrap();
    let log_dir = dir
        .path()
        .join("brain/conv-12345678/.system_generated/logs");
    fs::create_dir_all(&log_dir).unwrap();
    let now_iso = Utc::now().to_rfc3339();
    let later_iso = (Utc::now() + ChronoDuration::seconds(2)).to_rfc3339();
    let jsonl = format!(
        "{{\"type\":\"USER_INPUT\",\"source\":\"USER\",\"created_at\":\"{now_iso}\",\"content\":\"The user changed setting `Model Selection` from None to Gemini 4 Neon.\"}}\n\
         {{\"type\":\"PLANNER_RESPONSE\",\"source\":\"MODEL\",\"step_index\":1,\"created_at\":\"{now_iso}\",\"input_tokens\":500,\"output_tokens\":200,\"cache_read_tokens\":1500,\"tool_calls\":[{{\"name\":\"run_command\"}}]}}\n\
         {{\"type\":\"GENERIC\",\"source\":\"MODEL\",\"step_index\":2,\"created_at\":\"{later_iso}\"}}\n"
    );
    fs::write(log_dir.join("transcript.jsonl"), jsonl).unwrap();

    let repo = TelemetryRepository::new(Some(dir.path().to_path_buf()));
    let snap1 = repo.load_snapshot(TelemetryRange::Today).await;
    assert_eq!(snap1.scanned_files, 1);
    assert_eq!(snap1.total_turns, 1);
    assert_eq!(snap1.models[0].model, "Gemini 4 Neon");
    assert_eq!(snap1.tools[0].name, "run_command");

    // Second call hits cache and matches
    let snap2 = repo.load_snapshot(TelemetryRange::Today).await;
    assert_eq!(snap1.total_tokens(), snap2.total_tokens());

    // Keep unused domain imports checked via quick smoke assertions
    let _ = (
        AccountPrivacyMask::mask_name("Alice", true),
        AccountSelectionFilter::default(),
        LowQuotaMonitor::five_hour_breaches(&sample_account("x", "x@g.com", 1.0, 99.0, "PRO", 50, 0, None, false, vec![]), 2),
        LowQuotaPoolKind::Gemini5h,
        QuotaDisplayWindow::FiveHour,
        QuotaParser::extract_first_url("https://example.com"),
        SmartPickEngine::sort(&[], agm_domain::AccountSortOrder::EmailAsc, agm_domain::ModelPoolPreference::Balanced),
        SwitchStrategy::MaxQuota,
        TelemetryParser::parse_transcript_jsonl("", "c", "w"),
        HostActiveStatus {
            host: TargetHost::Agy,
            installed: true,
            running: false,
            active_email: None,
            matched_account_id: None,
            storage_path: None,
        },
        QuotaClient::select_probe_models(&["gemini-3-flash".to_string()]),
    );
}

#[tokio::test]
async fn test_slotted_keychain_switch_transitions_unified_and_legacy_slots_with_writer_id() {
    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());
    let app_storage = dir.path().join("app_storage");
    let gemini_dir = dir.path().join(".gemini");
    fs::create_dir_all(&app_storage).unwrap();
    fs::create_dir_all(&gemini_dir).unwrap();

    // Simulate Antigravity 2.41.1 starting in unified session mode with stale slot & fallback file.
    let unified_flag = gemini_dir.join("antigravity-unified-session");
    let fallback_file = gemini_dir.join("jetski-standalone-oauth-token-unified");
    fs::write(&unified_flag, b"").unwrap();
    fs::write(&fallback_file, b"stale").unwrap();

    let mut cfg = AppConfig::default();
    cfg.custom_paths.app_storage_dir = Some(app_storage.to_string_lossy().into_owned());
    store.save_config(&cfg).await.unwrap();

    let personal = sample_account(
        "acc-personal",
        "personal@gmail.com",
        90.0,
        90.0,
        "PRO",
        50,
        1000,
        Some("p1"),
        false,
        vec![],
    );
    let mut corp = sample_account(
        "acc-corp",
        "corp@company.com",
        85.0,
        85.0,
        "ENTERPRISE",
        50,
        1000,
        Some("p2"),
        true,
        vec![],
    );
    corp.token.oauth_client_key = Some("antigravity_gcp".to_string());
    store
        .save_accounts_batch(&[personal.clone(), corp.clone()])
        .await
        .unwrap();

    let mock_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.keychain_store.insert(
            ("gemini".to_string(), "antigravity-unified".to_string()),
            r#"{"id_token_email":"old@gmail.com","unified":true}"#.to_string(),
        );
    }));

    let switcher = HostSwitchService::new(
        store.clone(),
        mock_sys.clone(),
        OAuthClient::new(),
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );

    // 1. Switch to Standard personal account -> writes gemini/antigravity, removes unified flag & unified slot.
    switcher
        .switch_account("acc-personal", TargetHost::App, Some(false), false)
        .await
        .unwrap();

    assert!(!unified_flag.exists(), "unified session flag must be removed for consumer slot");
    assert!(!fallback_file.exists(), "stale standalone fallback file must be removed");

    let snap = mock_sys.snapshot().await;
    assert!(!snap.keychain_store.contains_key(&("gemini".to_string(), "antigravity-unified".to_string())));
    let raw_legacy = snap
        .keychain_store
        .get(&("gemini".to_string(), "antigravity".to_string()))
        .expect("legacy slot must be written");
    assert!(raw_legacy.starts_with("go-keyring-base64:"));
    let decoded = HostSwitchService::decode_go_keyring_secret(raw_legacy).unwrap();
    let json: serde_json::Value = serde_json::from_str(&decoded).unwrap();
    assert_eq!(json["id_token_email"], "personal@gmail.com");
    assert_eq!(json["auth_method"], "consumer");
    assert!(json["writer_id"].as_str().is_some_and(|s| s.len() >= 32));
    assert!(json.get("unified").is_none());

    // detect_active_hosts must read the active Keychain slot for both App and Agy.
    let hosts = switcher
        .detect_active_hosts(&[personal.clone(), corp.clone()], &cfg)
        .await;
    let app_host = hosts.iter().find(|h| h.host == TargetHost::App).unwrap();
    let agy_host = hosts.iter().find(|h| h.host == TargetHost::Agy).unwrap();
    assert_eq!(app_host.active_email.as_deref(), Some("personal@gmail.com"));
    assert_eq!(app_host.matched_account_id.as_deref(), Some("acc-personal"));
    assert_eq!(agy_host.active_email.as_deref(), Some("personal@gmail.com"));

    // 2. Switch to EnterpriseGcp unified account -> writes gemini/antigravity-unified, creates flag, deletes legacy slot.
    switcher
        .switch_account("acc-corp", TargetHost::Agy, None, false)
        .await
        .unwrap();

    assert!(unified_flag.exists(), "unified session flag must be created for unified slot");
    let snap2 = mock_sys.snapshot().await;
    assert!(!snap2.keychain_store.contains_key(&("gemini".to_string(), "antigravity".to_string())));
    let raw_unified = snap2
        .keychain_store
        .get(&("gemini".to_string(), "antigravity-unified".to_string()))
        .expect("unified slot must be written");
    let decoded_u = HostSwitchService::decode_go_keyring_secret(raw_unified).unwrap();
    let json_u: serde_json::Value = serde_json::from_str(&decoded_u).unwrap();
    assert_eq!(json_u["id_token_email"], "corp@company.com");
    assert_eq!(json_u["auth_method"], "gcp");
    assert_eq!(json_u["unified"], true);
    assert!(json_u["writer_id"].as_str().is_some_and(|s| s.len() >= 32));

    let hosts2 = switcher
        .detect_active_hosts(&[personal, corp], &cfg)
        .await;
    let app_host2 = hosts2.iter().find(|h| h.host == TargetHost::App).unwrap();
    assert_eq!(app_host2.active_email.as_deref(), Some("corp@company.com"));
    assert_eq!(app_host2.matched_account_id.as_deref(), Some("acc-corp"));
}

#[tokio::test]
async fn test_keychain_write_failure_propagates_and_pin_restore_rewrites_without_killing_ls() {
    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());
    let acc = sample_account(
        "acc-pin",
        "pinned@gmail.com",
        95.0,
        95.0,
        "PRO",
        80,
        0,
        Some("p1"),
        false,
        vec![],
    );
    store.save_account(&acc).await.unwrap();

    // Verify write failures are NOT silently swallowed.
    let failing_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.keychain_write_should_fail = true;
    }));
    let failing_switcher = HostSwitchService::new(
        store.clone(),
        failing_sys,
        OAuthClient::new(),
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );
    let err = failing_switcher
        .switch_account("acc-pin", TargetHost::Agy, None, false)
        .await
        .unwrap_err();
    assert!(matches!(err, SwitchError::KeychainWriteFailed(_)));

    // Verify restore_keychain_slot_only repairs an overwritten slot without terminating language_server.
    let mock_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.ls_pids = vec![4242];
        st.keychain_store.insert(
            ("gemini".to_string(), "antigravity".to_string()),
            r#"{"id_token_email":"other@gmail.com","auth_method":"consumer"}"#.to_string(),
        );
    }));
    let switcher = HostSwitchService::new(
        store,
        mock_sys.clone(),
        OAuthClient::new(),
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );
    switcher.restore_keychain_slot_only("acc-pin").await.unwrap();

    let snap = mock_sys.snapshot().await;
    assert!(snap.terminated_pids.is_empty(), "pin restore must not kill running processes");
    let slot = switcher.read_active_keychain_slot().await.unwrap();
    assert_eq!(slot.email.as_deref(), Some("pinned@gmail.com"));
}

#[tokio::test]
async fn test_switch_rejects_consumer_missing_aicode_scope_and_detects_signed_out_tombstone() {
    let dir = TempDir::new().unwrap();
    let store = Arc::new(AccountStore::new(Some(dir.path().to_path_buf())).unwrap());
    let app_storage = dir.path().join("app_storage");
    fs::create_dir_all(&app_storage).unwrap();

    let mut cfg = AppConfig::default();
    cfg.custom_paths.app_storage_dir = Some(app_storage.to_string_lossy().into_owned());
    store.save_config(&cfg).await.unwrap();

    let mut legacy_acc = sample_account(
        "acc-legacy-scope",
        "legacy@gmail.com",
        90.0,
        90.0,
        "PRO",
        50,
        1000,
        Some("p1"),
        false,
        vec![],
    );
    legacy_acc.token.expiry_timestamp = Utc::now().timestamp() + 3000;
    legacy_acc.token.granted_scopes = None;
    store.save_account(&legacy_acc).await.unwrap();

    let token_calls = Arc::new(AtomicUsize::new(0));
    let tc = token_calls.clone();
    let base = spawn_mock_http_server(move |path, _auth, _body| {
        if path == "/token" {
            let n = tc.fetch_add(1, Ordering::SeqCst);
            let scope = if n == 0 {
                "https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/cloud-platform"
            } else {
                "openid email profile https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/aicode"
            };
            (
                200,
                json!({
                    "access_token": "ya29.refreshed",
                    "expires_in": 3600,
                    "token_type": "Bearer",
                    "scope": scope
                })
                .to_string(),
            )
        } else {
            (200, "{}".to_string())
        }
    })
    .await;

    let oauth = OAuthClient::with_endpoints(format!("{base}/token"), format!("{base}/userinfo"));
    let mock_sys = Arc::new(MockSystemEnvironment::new(|st| {
        st.keychain_store.insert(
            ("gemini".to_string(), "antigravity".to_string()),
            r#"{"aicode_scope_sign_out_attempted_at":"2026-12-19T06:29:07Z"}"#.to_string(),
        );
    }));
    let switcher = HostSwitchService::new(
        store.clone(),
        mock_sys.clone(),
        oauth,
        None,
        Some(dir.path().to_path_buf()),
        fast_timing(),
    );

    // 1. Keychain tombstone must be reported as signed-out (not masked by index/db fallback).
    let slot = switcher.read_active_keychain_slot().await.unwrap();
    assert!(!slot.has_token);
    assert!(slot.aicode_scope_sign_out_attempted);

    store
        .record_active_account("acc-legacy-scope", TargetHost::All)
        .await
        .unwrap();
    let hosts = switcher
        .detect_active_hosts(&[legacy_acc.clone()], &cfg)
        .await;
    assert!(hosts.iter().find(|h| h.host == TargetHost::App).unwrap().active_email.is_none());
    assert!(hosts.iter().find(|h| h.host == TargetHost::Agy).unwrap().active_email.is_none());

    let diags = switcher
        .run_diagnostics(&cfg, &HubFingerprint::baseline())
        .await;
    let kc_diag = diags
        .iter()
        .find(|d| d.title.contains("Keychain"))
        .expect("keychain diagnostic");
    assert_eq!(kc_diag.severity, agm_domain::DiagnosticSeverity::Warning);
    assert!(kc_diag.detail.contains("aicode"));

    // 2. Switching with verify_health=true learns missing scope on first refresh and refuses switch.
    let err = switcher
        .switch_account("acc-legacy-scope", TargetHost::App, Some(false), true)
        .await
        .unwrap_err();
    assert!(matches!(err, SwitchError::MissingRequiredScope { .. }));
    assert_eq!(token_calls.load(Ordering::SeqCst), 1);

    let saved = store.load_account("acc-legacy-scope").await.unwrap();
    assert_eq!(saved.token.has_aicode_scope(), Some(false));

    // 3. Pin restore must also refuse to re-inject a known missing-scope consumer token.
    let restore_err = switcher
        .restore_keychain_slot_only("acc-legacy-scope")
        .await
        .unwrap_err();
    assert!(matches!(restore_err, SwitchError::MissingRequiredScope { .. }));

    // 4. Once re-authorized with aicode scope, switch succeeds normally.
    let mut fixed = saved;
    fixed.token.granted_scopes = Some(vec![
        "https://www.googleapis.com/auth/userinfo.email".to_string(),
        "https://www.googleapis.com/auth/aicode".to_string(),
    ]);
    store.save_account(&fixed).await.unwrap();
    switcher
        .switch_account("acc-legacy-scope", TargetHost::App, Some(false), false)
        .await
        .unwrap();
    let slot_after = switcher.read_active_keychain_slot().await.unwrap();
    assert!(slot_after.has_token);
    assert_eq!(slot_after.email.as_deref(), Some("legacy@gmail.com"));
}

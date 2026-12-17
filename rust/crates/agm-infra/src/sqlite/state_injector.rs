use std::path::Path;
use std::time::Duration;

use agm_domain::{Account, ProtobufWire};
use base64::Engine;
use base64::engine::general_purpose::STANDARD as BASE64;
use chrono::Utc;
use rusqlite::{Connection, OpenFlags, OptionalExtension, params};
use serde_json::{Value, json};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum SqliteError {
    #[error("SQLite 打开失败: {0}")]
    OpenFailed(String),
    #[error("SQLite 执行失败: {0}")]
    ExecuteFailed(String),
}

pub struct SqliteStateInjector;

impl SqliteStateInjector {
    pub fn inject_sqlite_state(db_path: &Path, account: &Account) -> Result<(), SqliteError> {
        let mut conn = Connection::open_with_flags(
            db_path,
            OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_CREATE,
        )
        .map_err(|e| SqliteError::OpenFailed(e.to_string()))?;

        conn.busy_timeout(Duration::from_millis(3000))
            .map_err(|e| SqliteError::ExecuteFailed(e.to_string()))?;

        let tx = conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)
            .map_err(|e| SqliteError::ExecuteFailed(e.to_string()))?;

        Self::inject_statements(&tx, account)?;

        tx.commit()
            .map_err(|e| SqliteError::ExecuteFailed(e.to_string()))?;
        Ok(())
    }

    fn query_single_string(conn: &Connection, sql: &str) -> Option<String> {
        conn.query_row(sql, [], |row| row.get::<_, String>(0))
            .optional()
            .ok()
            .flatten()
    }

    fn inject_statements(conn: &Connection, account: &Account) -> Result<(), SqliteError> {
        let raw_expiry = if account.token.expiry_timestamp > 0 {
            account.token.expiry_timestamp
        } else {
            Utc::now().timestamp() + 3600
        };
        let expiry_secs = if raw_expiry > 10_000_000_000 {
            raw_expiry / 1000
        } else {
            raw_expiry
        };
        let expiry_ms = expiry_secs * 1000;

        let oauth_info = ProtobufWire::create_oauth_info(
            &account.token.access_token,
            &account.token.refresh_token,
            expiry_secs,
            account.token.is_gcp_tos,
            account.token.id_token.as_deref(),
            Some(&account.email),
        );

        let existing_topic = Self::query_single_string(
            conn,
            "SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'",
        )
        .and_then(|b64| BASE64.decode(b64.trim()).ok())
        .unwrap_or_default();

        let mut topic = ProtobufWire::remove_unified_topic_entry(
            &existing_topic,
            "oauthTokenInfoSentinelKey",
        )
        .unwrap_or_default();
        topic = ProtobufWire::remove_unified_topic_entry(&topic, "authStateWithContextSentinelKey")
            .unwrap_or(topic);

        // 1.1 Inject JSON authStateWithContextSentinelKey so frontend doesn't drop to /onboarding
        let auth_state_obj = json!({
            "state": "signedIn",
            "context": {
                "project": account.token.project_id.as_deref().unwrap_or("aicode-consumers"),
                "showProjectError": false,
                "errorMessage": "",
                "ineligibleMessage": ""
            },
            "token": {
                "accessToken": account.token.access_token,
                "refreshToken": account.token.refresh_token,
                "expiry": expiry_ms
            }
        });
        if let Ok(auth_state_bytes) = serde_json::to_vec(&auth_state_obj) {
            topic.extend_from_slice(&ProtobufWire::create_unified_raw_topic_entry(
                "authStateWithContextSentinelKey",
                &auth_state_bytes,
            ));
        }

        // 1.2 Inject Protobuf oauthTokenInfoSentinelKey
        topic.extend_from_slice(&ProtobufWire::create_unified_topic_entry(
            "oauthTokenInfoSentinelKey",
            &oauth_info,
        ));

        conn.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.oauthToken', ?1)",
            params![BASE64.encode(&topic)],
        )
        .map_err(|e| SqliteError::ExecuteFailed(e.to_string()))?;

        // 2. Inject antigravityUnifiedStateSync.userStatus
        let user_status_payload = ProtobufWire::create_minimal_user_status_payload(&account.email);
        let user_status_b64 = ProtobufWire::create_unified_state_entry_base64(
            "userStatusSentinelKey",
            &user_status_payload,
        );
        conn.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.userStatus', ?1)",
            params![user_status_b64],
        )
        .map_err(|e| SqliteError::ExecuteFailed(e.to_string()))?;

        // 3. Sync cloudcode.userState
        let cloudcode_state = json!({
            "state": "signedIn",
            "context": {
                "project": account.token.project_id.as_deref().unwrap_or(""),
                "showProjectError": false,
                "errorMessage": ""
            },
            "user": {
                "email": account.email,
                "name": account.name.as_deref().unwrap_or(&account.email)
            }
        });
        if let Ok(state_str) = serde_json::to_string(&cloudcode_state) {
            let _ = conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('cloudcode.userState', ?1)",
                params![state_str],
            );
        }

        // 4. Sync or clear enterprise project preference
        if let Some(pid) = account
            .token
            .project_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            let pref_payload = ProtobufWire::encode_string_field(1, pid);
            let pref_b64 = ProtobufWire::create_unified_state_entry_base64(
                "enterpriseGcpProjectId",
                &pref_payload,
            );
            let _ = conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.enterprisePreferences', ?1)",
                params![pref_b64],
            );
        } else {
            let _ = conn.execute(
                "DELETE FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.enterprisePreferences'",
                [],
            );
        }

        // 5. Device fingerprint isolation inside state.vscdb
        if let Some(profile) = &account.device_profile {
            let _ = conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('storage.serviceMachineId', ?1)",
                params![profile.dev_device_id],
            );
            let _ = conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('telemetry.serviceMachineId', ?1)",
                params![profile.dev_device_id],
            );
            let _ = conn.execute(
                "DELETE FROM ItemTable WHERE key = 'telemetry.currentSessionId'",
                [],
            );
        }

        // 6. Onboarding & disclaimer bypass + remove legacy stale UserID state
        let tos_str = if account.token.is_gcp_tos {
            "true"
        } else {
            "false"
        };
        let kv_pairs = [
            ("antigravityOnboarding", "true"),
            ("antigravity.notification.didAskUserForPermission", "true"),
            ("terminal.integrated.showTerminalConfigPrompt", "false"),
            ("antigravityChangelog/lastVersion", "9.9.9"),
            ("agy.onboarding.lastLoginUsername", account.email.as_str()),
            ("agy.onboarding.lastLoginIsGcpTos", tos_str),
            ("jetski.onboarding.lastLoginUsername", account.email.as_str()),
            ("jetski.onboarding.lastLoginIsGcpTos", tos_str),
        ];
        for (k, v) in kv_pairs {
            let _ = conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?1, ?2)",
                params![k, v],
            );
        }
        let _ = conn.execute(
            "DELETE FROM ItemTable WHERE key = 'jetskiStateSync.agentManagerInitState'",
            [],
        );

        Ok(())
    }

    pub fn read_active_email(db_path: &Path) -> Option<String> {
        if !db_path.exists() {
            return None;
        }
        let conn = Connection::open_with_flags(db_path, OpenFlags::SQLITE_OPEN_READ_ONLY).ok()?;
        let _ = conn.busy_timeout(Duration::from_millis(500));

        if let Some(us_b64) = Self::query_single_string(
            &conn,
            "SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.userStatus'",
        )
            && let Ok((_, payload)) =
                ProtobufWire::decode_unified_state_entry(&us_b64, Some("userStatusSentinelKey"))
            {
                for field in [3u32, 7u32] {
                    if let Ok(Some(bytes)) = ProtobufWire::find_field(&payload, field)
                        && let Ok(email) = String::from_utf8(bytes)
                            && email.contains('@') {
                                return Some(email);
                            }
                }
            }

        if let Some(cc_json) = Self::query_single_string(
            &conn,
            "SELECT value FROM ItemTable WHERE key = 'cloudcode.userState'",
        )
            && let Ok(val) = serde_json::from_str::<Value>(&cc_json)
                && let Some(email) = val
                    .get("user")
                    .and_then(|u| u.get("email"))
                    .and_then(Value::as_str)
                    && email.contains('@') {
                        return Some(email.to_string());
                    }

        if let Some(email) = Self::query_single_string(
            &conn,
            "SELECT value FROM ItemTable WHERE key = 'agy.onboarding.lastLoginUsername'",
        )
            && email.contains('@') {
                return Some(email);
            }

        None
    }

    pub fn extract_refresh_token(db_path: &Path) -> Option<String> {
        if !db_path.exists() {
            return None;
        }
        let conn = Connection::open_with_flags(db_path, OpenFlags::SQLITE_OPEN_READ_ONLY).ok()?;
        let _ = conn.busy_timeout(Duration::from_millis(500));

        let outer_b64 = Self::query_single_string(
            &conn,
            "SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'",
        )?;

        if let Ok((key, blob)) = ProtobufWire::decode_unified_state_entry(
            &outer_b64,
            Some("oauthTokenInfoSentinelKey"),
        )
            && key == "oauthTokenInfoSentinelKey"
                && let Ok(Some(rt_bytes)) = ProtobufWire::find_field(&blob, 3)
                    && let Ok(rt) = String::from_utf8(rt_bytes) {
                        let trimmed = rt.trim();
                        if !trimmed.is_empty() {
                            return Some(trimmed.to_string());
                        }
                    }

        if let Ok((key, json_bytes)) = ProtobufWire::decode_unified_state_entry(
            &outer_b64,
            Some("authStateWithContextSentinelKey"),
        )
            && key == "authStateWithContextSentinelKey"
                && let Ok(val) = serde_json::from_slice::<Value>(&json_bytes)
                    && let Some(rt) = val
                        .get("token")
                        .and_then(|t| t.get("refreshToken"))
                        .and_then(Value::as_str)
                    {
                        let trimmed = rt.trim();
                        if !trimmed.is_empty() {
                            return Some(trimmed.to_string());
                        }
                    }

        None
    }
}

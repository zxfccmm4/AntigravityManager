use std::collections::{HashMap, HashSet};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

use agm_domain::{
    Account, AccountBackupBundle, AccountIndexFile, AccountSummary, AppConfig, DeviceProfile,
    DeviceProfileSnapshot, TargetHost, TokenInfo,
};
use serde_json::Value;
use thiserror::Error;
use tokio::sync::Mutex;
use uuid::Uuid;

use crate::system::UserEnvironment;

#[derive(Debug, Error)]
pub enum StorageError {
    #[error("非法账号 ID: {0}")]
    InvalidAccountId(String),
    #[error("未找到账号: {0}")]
    AccountNotFound(String),
    #[error("序列化失败: {0}")]
    EncodingFailed(String),
    #[error("读写失败: {0}")]
    IoFailed(String),
}

/// 独立数据目录存储引擎，默认路径 `~/.antigravity_manager_swift/`，
/// 采用 0700 目录权限（Unix）与 0600 临时文件原子替换落盘，100% 兼容 Swift 版数据格式。
pub struct AccountStore {
    base_dir: PathBuf,
    write_lock: Mutex<()>,
}

impl AccountStore {
    pub const DEFAULT_DIRECTORY_NAME: &'static str = ".antigravity_manager_swift";

    pub fn new(base_dir: Option<PathBuf>) -> Result<Self, StorageError> {
        let base_dir = base_dir
            .unwrap_or_else(|| UserEnvironment::home_dir().join(Self::DEFAULT_DIRECTORY_NAME));
        let store = Self {
            base_dir,
            write_lock: Mutex::new(()),
        };
        Self::ensure_private_dir(&store.base_dir)?;
        Self::ensure_private_dir(&store.accounts_dir())?;
        Self::ensure_private_dir(&store.device_history_dir())?;
        Ok(store)
    }

    pub fn base_dir(&self) -> &Path {
        &self.base_dir
    }

    pub fn accounts_dir(&self) -> PathBuf {
        self.base_dir.join("accounts")
    }

    pub fn index_file_path(&self) -> PathBuf {
        self.base_dir.join("accounts.json")
    }

    pub fn config_file_path(&self) -> PathBuf {
        self.base_dir.join("config.json")
    }

    pub fn device_history_dir(&self) -> PathBuf {
        self.base_dir.join("device_history")
    }

    pub fn original_device_file_path(&self) -> PathBuf {
        self.base_dir.join("device_original.json")
    }

    pub fn is_safe_account_id(id: &str) -> bool {
        if id.is_empty() || id.len() > 128 || id == "." || id == ".." {
            return false;
        }
        if id.contains("..") || id.contains('/') || id.contains('\\') {
            return false;
        }
        !id.chars().any(char::is_control)
    }

    fn ensure_private_dir(path: &Path) -> Result<(), StorageError> {
        if !path.exists() {
            fs::create_dir_all(path)
                .map_err(|e| StorageError::IoFailed(format!("创建目录失败 {}: {e}", path.display())))?;
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o700));
        }
        Ok(())
    }

    pub fn atomic_write_secure(data: &[u8], destination: &Path) -> Result<(), StorageError> {
        let parent = destination.parent().ok_or_else(|| {
            StorageError::IoFailed(format!("目标路径缺少父目录: {}", destination.display()))
        })?;
        Self::ensure_private_dir(parent)?;

        let file_name = destination
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("file");
        let tmp_name = format!(".{file_name}.{}.tmp", Uuid::new_v4());
        let tmp_path = parent.join(tmp_name);

        let mut opts = OpenOptions::new();
        opts.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            opts.mode(0o600);
        }

        let mut file = opts.open(&tmp_path).map_err(|e| {
            StorageError::IoFailed(format!("无法创建临时文件 {}: {e}", tmp_path.display()))
        })?;

        if let Err(e) = file.write_all(data).and_then(|_| file.sync_all()) {
            drop(file);
            let _ = fs::remove_file(&tmp_path);
            return Err(StorageError::IoFailed(format!("写入临时文件失败: {e}")));
        }
        drop(file);

        // On Windows, fs::rename fails if destination exists; handle gracefully.
        #[cfg(windows)]
        {
            if destination.exists() {
                let _ = fs::remove_file(destination);
            }
        }

        if let Err(e) = fs::rename(&tmp_path, destination) {
            let _ = fs::remove_file(&tmp_path);
            return Err(StorageError::IoFailed(format!("原子替换失败: {e}")));
        }

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(destination, fs::Permissions::from_mode(0o600));
        }

        Ok(())
    }

    fn account_file_path(&self, id: &str) -> Result<PathBuf, StorageError> {
        if !Self::is_safe_account_id(id) {
            return Err(StorageError::InvalidAccountId(id.to_string()));
        }
        Ok(self.accounts_dir().join(format!("{id}.json")))
    }

    pub async fn load_config(&self) -> AppConfig {
        let path = self.config_file_path();
        fs::read(&path)
            .ok()
            .and_then(|bytes| serde_json::from_slice::<AppConfig>(&bytes).ok())
            .unwrap_or_default()
    }

    pub async fn save_config(&self, config: &AppConfig) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let data = serde_json::to_vec_pretty(&config.clone().clamped())
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &self.config_file_path())
    }

    fn load_index_sync(&self) -> AccountIndexFile {
        fs::read(self.index_file_path())
            .ok()
            .and_then(|bytes| serde_json::from_slice::<AccountIndexFile>(&bytes).ok())
            .unwrap_or_default()
    }

    fn save_index_sync(&self, index: &AccountIndexFile) -> Result<(), StorageError> {
        let data = serde_json::to_vec_pretty(index)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &self.index_file_path())
    }

    pub async fn load_index(&self) -> AccountIndexFile {
        let _guard = self.write_lock.lock().await;
        self.load_index_sync()
    }

    pub async fn list_accounts(&self) -> Vec<Account> {
        let _guard = self.write_lock.lock().await;
        self.list_accounts_sync()
    }

    fn list_accounts_sync(&self) -> Vec<Account> {
        let index = self.load_index_sync();
        let mut ordered = Vec::new();
        let mut seen = HashSet::new();

        for summary in &index.accounts {
            if let Ok(path) = self.account_file_path(&summary.id)
                && let Ok(bytes) = fs::read(&path)
                    && let Ok(acc) = serde_json::from_slice::<Account>(&bytes) {
                        seen.insert(acc.id.clone());
                        ordered.push(acc);
                    }
        }

        if let Ok(entries) = fs::read_dir(self.accounts_dir()) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|e| e.to_str()) == Some("json")
                    && let Ok(bytes) = fs::read(&path)
                        && let Ok(acc) = serde_json::from_slice::<Account>(&bytes)
                            && seen.insert(acc.id.clone()) {
                                ordered.push(acc);
                            }
            }
        }

        ordered
    }

    pub async fn load_account(&self, id: &str) -> Result<Account, StorageError> {
        let _guard = self.write_lock.lock().await;
        let path = self.account_file_path(id)?;
        let bytes = fs::read(&path).map_err(|_| StorageError::AccountNotFound(id.to_string()))?;
        serde_json::from_slice(&bytes).map_err(|e| StorageError::EncodingFailed(e.to_string()))
    }

    pub async fn save_account(&self, account: &Account) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let path = self.account_file_path(&account.id)?;
        let data = serde_json::to_vec_pretty(account)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &path)?;

        let mut index = self.load_index_sync();
        let summary = AccountSummary::from(account);
        if let Some(pos) = index.accounts.iter().position(|a| a.id == account.id) {
            index.accounts[pos] = summary;
        } else {
            index.accounts.push(summary);
        }
        self.save_index_sync(&index)
    }

    pub async fn save_accounts_batch(&self, accounts: &[Account]) -> Result<(), StorageError> {
        if accounts.is_empty() {
            return Ok(());
        }
        let _guard = self.write_lock.lock().await;
        let mut index = self.load_index_sync();
        let mut pos_by_id: HashMap<String, usize> = index
            .accounts
            .iter()
            .enumerate()
            .map(|(i, a)| (a.id.clone(), i))
            .collect();

        for account in accounts {
            let path = self.account_file_path(&account.id)?;
            let data = serde_json::to_vec_pretty(account)
                .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
            Self::atomic_write_secure(&data, &path)?;

            let summary = AccountSummary::from(account);
            if let Some(&pos) = pos_by_id.get(&account.id) {
                index.accounts[pos] = summary;
            } else {
                pos_by_id.insert(account.id.clone(), index.accounts.len());
                index.accounts.push(summary);
            }
        }
        self.save_index_sync(&index)
    }

    pub async fn upsert_account_by_email(&self, account: Account) -> Result<Account, StorageError> {
        let _guard = self.write_lock.lock().await;
        self.upsert_account_by_email_sync(account)
    }

    fn upsert_account_by_email_sync(&self, mut target: Account) -> Result<Account, StorageError> {
        let mut index = self.load_index_sync();
        let normalized_email = target.email.trim().to_lowercase();

        if let Some(existing) = index
            .accounts
            .iter()
            .find(|a| a.email.to_lowercase() == normalized_email)
        {
            target.id = existing.id.clone();
            if let Ok(old_path) = self.account_file_path(&existing.id)
                && let Ok(old_bytes) = fs::read(&old_path)
                    && let Ok(old_account) = serde_json::from_slice::<Account>(&old_bytes) {
                        if target.device_profile.is_none() {
                            target.device_profile = old_account.device_profile;
                        }
                        if target.tags.is_empty() {
                            target.tags = old_account.tags;
                        }
                        target.created_at = old_account.created_at;
                    }
        }

        let path = self.account_file_path(&target.id)?;
        let data = serde_json::to_vec_pretty(&target)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &path)?;

        let summary = AccountSummary::from(&target);
        if let Some(pos) = index.accounts.iter().position(|a| a.id == target.id) {
            index.accounts[pos] = summary;
        } else {
            index.accounts.push(summary);
        }
        self.save_index_sync(&index)?;
        Ok(target)
    }

    pub async fn delete_accounts(&self, ids: &[String]) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let id_set: HashSet<&str> = ids.iter().map(String::as_str).collect();
        for id in &id_set {
            if let Ok(path) = self.account_file_path(id)
                && path.exists() {
                    let _ = fs::remove_file(&path);
                }
            let hist_path = self.device_history_dir().join(format!("{id}.json"));
            if hist_path.exists() {
                let _ = fs::remove_file(&hist_path);
            }
        }

        let mut index = self.load_index_sync();
        index.accounts.retain(|a| !id_set.contains(a.id.as_str()));
        if index
            .current_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.current_account_id = None;
        }
        if index
            .current_classic_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.current_classic_account_id = None;
        }
        if index
            .current_ide_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.current_ide_account_id = None;
        }
        if index
            .current_agy_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.current_agy_account_id = None;
        }
        if index
            .current_acp_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.current_acp_account_id = None;
        }
        if index
            .pinned_keychain_account_id
            .as_deref()
            .is_some_and(|c| id_set.contains(c))
        {
            index.pinned_keychain_account_id = None;
        }
        self.save_index_sync(&index)
    }

    pub async fn reorder_accounts(&self, ordered_ids: &[String]) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let mut index = self.load_index_sync();
        let mut map: HashMap<String, AccountSummary> = index
            .accounts
            .into_iter()
            .map(|a| (a.id.clone(), a))
            .collect();
        let mut new_list = Vec::with_capacity(map.len());
        let mut used = HashSet::new();

        for id in ordered_ids {
            if let Some(item) = map.remove(id) {
                used.insert(id.clone());
                new_list.push(item);
            }
        }
        let mut remaining: Vec<AccountSummary> = map
            .into_values()
            .filter(|a| !used.contains(&a.id))
            .collect();
        remaining.sort_by_key(|a| a.created_at);
        new_list.extend(remaining);

        index.accounts = new_list;
        self.save_index_sync(&index)
    }

    pub async fn record_active_account(
        &self,
        id: &str,
        host: TargetHost,
    ) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let mut index = self.load_index_sync();
        index.current_account_id = Some(id.to_string());
        match host {
            TargetHost::App => {
                index.current_classic_account_id = Some(id.to_string());
                index.pinned_keychain_account_id = Some(id.to_string());
            }
            TargetHost::Ide => index.current_ide_account_id = Some(id.to_string()),
            TargetHost::Plugin => index.current_acp_account_id = Some(id.to_string()),
            TargetHost::Agy => {
                index.current_agy_account_id = Some(id.to_string());
                index.pinned_keychain_account_id = Some(id.to_string());
            }
            TargetHost::All => {
                index.current_classic_account_id = Some(id.to_string());
                index.current_ide_account_id = Some(id.to_string());
                index.current_acp_account_id = Some(id.to_string());
                index.current_agy_account_id = Some(id.to_string());
                index.pinned_keychain_account_id = Some(id.to_string());
            }
        }
        self.save_index_sync(&index)
    }

    pub async fn set_pinned_keychain_account(&self, id: Option<&str>) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let mut index = self.load_index_sync();
        index.pinned_keychain_account_id = id.map(str::to_string);
        self.save_index_sync(&index)
    }

    pub async fn load_device_history(&self, account_id: &str) -> Vec<DeviceProfileSnapshot> {
        let _guard = self.write_lock.lock().await;
        self.load_device_history_sync(account_id)
    }

    fn load_device_history_sync(&self, account_id: &str) -> Vec<DeviceProfileSnapshot> {
        if !Self::is_safe_account_id(account_id) {
            return Vec::new();
        }
        let path = self.device_history_dir().join(format!("{account_id}.json"));
        fs::read(&path)
            .ok()
            .and_then(|b| serde_json::from_slice::<Vec<DeviceProfileSnapshot>>(&b).ok())
            .unwrap_or_default()
    }

    fn save_device_history_sync(
        &self,
        history: &[DeviceProfileSnapshot],
        account_id: &str,
    ) -> Result<(), StorageError> {
        if !Self::is_safe_account_id(account_id) {
            return Err(StorageError::InvalidAccountId(account_id.to_string()));
        }
        let path = self.device_history_dir().join(format!("{account_id}.json"));
        let data = serde_json::to_vec_pretty(history)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &path)
    }

    pub async fn bind_device_profile(
        &self,
        profile: DeviceProfile,
        label: &str,
        account_id: &str,
    ) -> Result<Vec<DeviceProfileSnapshot>, StorageError> {
        let _guard = self.write_lock.lock().await;
        let path = self.account_file_path(account_id)?;
        let bytes =
            fs::read(&path).map_err(|_| StorageError::AccountNotFound(account_id.to_string()))?;
        let mut account: Account = serde_json::from_slice(&bytes)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;

        let mut history = self.load_device_history_sync(&account.id);
        if let Some(previous) = account.device_profile.clone()
            && previous != profile {
                history.insert(0, DeviceProfileSnapshot::new("Previous", previous));
            }
        history.insert(0, DeviceProfileSnapshot::new(label, profile.clone()));
        history.truncate(20);

        account.device_profile = Some(profile);
        let data = serde_json::to_vec_pretty(&account)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &path)?;
        self.save_device_history_sync(&history, &account.id)?;
        Ok(history)
    }

    pub async fn load_original_device_profile(&self) -> Option<DeviceProfile> {
        let _guard = self.write_lock.lock().await;
        fs::read(self.original_device_file_path())
            .ok()
            .and_then(|b| serde_json::from_slice::<DeviceProfile>(&b).ok())
    }

    pub async fn save_original_device_profile_if_needed(
        &self,
        profile: &DeviceProfile,
    ) -> Result<(), StorageError> {
        let _guard = self.write_lock.lock().await;
        let path = self.original_device_file_path();
        if path.exists() {
            return Ok(());
        }
        let data = serde_json::to_vec_pretty(profile)
            .map_err(|e| StorageError::EncodingFailed(e.to_string()))?;
        Self::atomic_write_secure(&data, &path)
    }

    pub async fn export_backup_data(&self) -> Result<Vec<u8>, StorageError> {
        let _guard = self.write_lock.lock().await;
        let accounts = self.list_accounts_sync();
        let bundle = AccountBackupBundle::new(accounts);
        serde_json::to_vec_pretty(&bundle).map_err(|e| StorageError::EncodingFailed(e.to_string()))
    }

    pub async fn import_backup_data(
        &self,
        data: &[u8],
        overwrite_existing: bool,
    ) -> Result<usize, StorageError> {
        let _guard = self.write_lock.lock().await;
        let imported_accounts: Vec<Account> =
            if let Ok(bundle) = serde_json::from_slice::<AccountBackupBundle>(data) {
                bundle.accounts
            } else if let Ok(direct_array) = serde_json::from_slice::<Vec<Account>>(data) {
                direct_array
            } else if let Ok(Value::Array(raw)) = serde_json::from_slice::<Value>(data) {
                let mut parsed = Vec::new();
                for item in raw {
                    let email = item.get("email").and_then(Value::as_str).unwrap_or("");
                    let rt = item
                        .get("refresh_token")
                        .and_then(Value::as_str)
                        .or_else(|| {
                            item.get("token")
                                .and_then(|t| t.get("refresh_token"))
                                .and_then(Value::as_str)
                        })
                        .unwrap_or("");
                    if !email.is_empty() && !rt.is_empty() {
                        let access_token = item
                            .get("access_token")
                            .and_then(Value::as_str)
                            .or_else(|| {
                                item.get("token")
                                    .and_then(|t| t.get("access_token"))
                                    .and_then(Value::as_str)
                            })
                            .unwrap_or("");
                        let name = item.get("name").and_then(Value::as_str).map(str::to_string);
                        let tags = item
                            .get("tags")
                            .and_then(Value::as_array)
                            .map(|arr| {
                                arr.iter()
                                    .filter_map(Value::as_str)
                                    .map(str::to_string)
                                    .collect()
                            })
                            .unwrap_or_default();
                        let mut acc = Account::new(email, TokenInfo::new(access_token, rt));
                        acc.name = name;
                        acc.tags = tags;
                        parsed.push(acc);
                    }
                }
                parsed
            } else {
                return Err(StorageError::EncodingFailed(
                    "无法识别的备份 JSON 格式".to_string(),
                ));
            };

        let existing_emails: HashSet<String> = self
            .list_accounts_sync()
            .into_iter()
            .map(|a| a.email.to_lowercase())
            .collect();

        let mut count = 0;
        for acc in imported_accounts {
            if !overwrite_existing && existing_emails.contains(&acc.email.to_lowercase()) {
                continue;
            }
            self.upsert_account_by_email_sync(acc)?;
            count += 1;
        }
        Ok(count)
    }

    pub async fn storage_footprint_bytes(&self) -> u64 {
        fn walk(dir: &Path) -> u64 {
            let mut sum = 0;
            if let Ok(entries) = fs::read_dir(dir) {
                for entry in entries.flatten() {
                    let path = entry.path();
                    if path.is_dir() {
                        sum += walk(&path);
                    } else if let Ok(meta) = entry.metadata() {
                        sum += meta.len();
                    }
                }
            }
            sum
        }
        walk(&self.base_dir)
    }
}

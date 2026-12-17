pub mod native;

use std::path::{Path, PathBuf};

use async_trait::async_trait;

pub use native::NativeSystemEnvironment;

pub struct UserEnvironment;

impl UserEnvironment {
    pub fn home_dir() -> PathBuf {
        if let Some(dir) = dirs::home_dir() {
            return dir;
        }
        if let Ok(home) = std::env::var("HOME")
            && !home.is_empty()
        {
            return PathBuf::from(home);
        }
        if let Ok(profile) = std::env::var("USERPROFILE")
            && !profile.is_empty()
        {
            return PathBuf::from(profile);
        }
        std::env::temp_dir()
    }

    pub fn app_config_base_dir(home_dir: &Path) -> PathBuf {
        #[cfg(target_os = "macos")]
        {
            home_dir.join("Library/Application Support")
        }
        #[cfg(target_os = "windows")]
        {
            if let Ok(appdata) = std::env::var("APPDATA")
                && !appdata.is_empty()
            {
                return PathBuf::from(appdata);
            }
            home_dir.join("AppData/Roaming")
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            if let Ok(xdg) = std::env::var("XDG_CONFIG_HOME")
                && !xdg.is_empty()
            {
                return PathBuf::from(xdg);
            }
            home_dir.join(".config")
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProcessExecutionResult {
    pub exit_code: i32,
    pub stdout: String,
    pub stderr: String,
}

/// Creation (`cdat`) and modification (`mdat`) timestamps of a Keychain item,
/// read without touching the stored secret (aligned with `missuo/agyx`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct KeychainStamps {
    pub created: Option<String>,
    pub modified: Option<String>,
}

#[async_trait]
pub trait SystemEnvironment: Send + Sync {
    async fn run_command(
        &self,
        executable: &str,
        arguments: &[String],
        stdin: Option<&str>,
    ) -> ProcessExecutionResult;

    async fn find_process_pids(&self, pattern: &str) -> Vec<i32>;

    async fn terminate_processes(&self, pids: &[i32], force: bool);

    async fn request_graceful_quit(&self, app_name: &str, bundle_id: Option<&str>) -> bool;

    async fn force_terminate_application(&self, app_name: &str, bundle_id: Option<&str>);

    async fn is_application_running(&self, app_name: &str, bundle_id: Option<&str>) -> bool;

    async fn installed_application_path(
        &self,
        app_name: &str,
        bundle_id: Option<&str>,
    ) -> Option<PathBuf>;

    async fn launch_application(&self, app_name: &str) -> bool;

    async fn write_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
        secret: &str,
    ) -> bool;

    async fn read_keychain_generic_password(
        &self,
        _service: &str,
        _account_name: &str,
    ) -> Option<String> {
        None
    }

    async fn delete_keychain_generic_password(
        &self,
        _service: &str,
        _account_name: &str,
    ) -> bool {
        true
    }

    async fn read_keychain_item_stamps(
        &self,
        _service: &str,
        _account_name: &str,
    ) -> Option<KeychainStamps> {
        None
    }

    async fn open_folder(&self, path: &Path);

    async fn open_url(&self, url: &str);
}

#[derive(Debug, Default, Clone, Copy)]
pub struct NoOpSystemEnvironment;

#[async_trait]
impl SystemEnvironment for NoOpSystemEnvironment {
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

    async fn find_process_pids(&self, _pattern: &str) -> Vec<i32> {
        Vec::new()
    }

    async fn terminate_processes(&self, _pids: &[i32], _force: bool) {}

    async fn request_graceful_quit(&self, _app_name: &str, _bundle_id: Option<&str>) -> bool {
        false
    }

    async fn force_terminate_application(&self, _app_name: &str, _bundle_id: Option<&str>) {}

    async fn is_application_running(&self, _app_name: &str, _bundle_id: Option<&str>) -> bool {
        false
    }

    async fn installed_application_path(
        &self,
        _app_name: &str,
        _bundle_id: Option<&str>,
    ) -> Option<PathBuf> {
        None
    }

    async fn launch_application(&self, _app_name: &str) -> bool {
        false
    }

    async fn write_keychain_generic_password(
        &self,
        _service: &str,
        _account_name: &str,
        _secret: &str,
    ) -> bool {
        true
    }

    async fn open_folder(&self, _path: &Path) {}

    async fn open_url(&self, _url: &str) {}
}

use std::path::{Path, PathBuf};
use std::process::Stdio;

use async_trait::async_trait;
use regex::Regex;
use sysinfo::{Pid, ProcessRefreshKind, ProcessesToUpdate, Signal, System, UpdateKind};
use tokio::io::AsyncWriteExt;
use tokio::process::Command;

use crate::system::{KeychainStamps, ProcessExecutionResult, SystemEnvironment, UserEnvironment};

#[derive(Debug, Default, Clone, Copy)]
pub struct NativeSystemEnvironment;

impl NativeSystemEnvironment {
    fn snapshot_processes() -> System {
        let mut sys = System::new();
        sys.refresh_processes_specifics(
            ProcessesToUpdate::All,
            true,
            ProcessRefreshKind::nothing()
                .with_cmd(UpdateKind::Always)
                .with_exe(UpdateKind::Always),
        );
        sys
    }

    fn process_command_line(proc_ref: &sysinfo::Process) -> String {
        let cmd: Vec<String> = proc_ref
            .cmd()
            .iter()
            .map(|s| s.to_string_lossy().into_owned())
            .collect();
        if !cmd.is_empty() {
            return cmd.join(" ");
        }
        if let Some(exe) = proc_ref.exe() {
            return exe.to_string_lossy().into_owned();
        }
        proc_ref.name().to_string_lossy().into_owned()
    }

    fn matches_app(proc_ref: &sysinfo::Process, app_name: &str) -> bool {
        let cmdline = Self::process_command_line(proc_ref).to_lowercase();
        let name_lower = app_name.to_lowercase();

        #[cfg(target_os = "macos")]
        {
            cmdline.contains(&format!("{name_lower}.app/"))
        }
        #[cfg(target_os = "windows")]
        {
            let compact = name_lower.replace(' ', "");
            let exe_name = proc_ref.name().to_string_lossy().to_lowercase();
            exe_name == format!("{name_lower}.exe")
                || exe_name == format!("{compact}.exe")
                || cmdline.contains(&format!("\\{name_lower}\\"))
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            let slug = name_lower.replace(' ', "-");
            let exe_name = proc_ref.name().to_string_lossy().to_lowercase();
            exe_name == name_lower
                || exe_name == slug
                || cmdline.contains(&format!("/{name_lower}/"))
                || cmdline.contains(&format!("/{slug}/"))
        }
    }
}

#[async_trait]
impl SystemEnvironment for NativeSystemEnvironment {
    async fn run_command(
        &self,
        executable: &str,
        arguments: &[String],
        stdin_text: Option<&str>,
    ) -> ProcessExecutionResult {
        let mut cmd = Command::new(executable);
        cmd.args(arguments)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        if stdin_text.is_some() {
            cmd.stdin(Stdio::piped());
        } else {
            cmd.stdin(Stdio::null());
        }

        let mut child = match cmd.spawn() {
            Ok(c) => c,
            Err(e) => {
                return ProcessExecutionResult {
                    exit_code: -1,
                    stdout: String::new(),
                    stderr: e.to_string(),
                };
            }
        };

        if let Some(input) = stdin_text
            && let Some(mut stdin) = child.stdin.take()
        {
            let _ = stdin.write_all(input.as_bytes()).await;
            let _ = stdin.shutdown().await;
        }

        match child.wait_with_output().await {
            Ok(out) => ProcessExecutionResult {
                exit_code: out.status.code().unwrap_or(-1),
                stdout: String::from_utf8_lossy(&out.stdout).into_owned(),
                stderr: String::from_utf8_lossy(&out.stderr).into_owned(),
            },
            Err(e) => ProcessExecutionResult {
                exit_code: -1,
                stdout: String::new(),
                stderr: e.to_string(),
            },
        }
    }

    async fn find_process_pids(&self, pattern: &str) -> Vec<i32> {
        let pattern = pattern.to_string();
        tokio::task::spawn_blocking(move || {
            let Ok(re) = Regex::new(&pattern) else {
                return Vec::new();
            };
            let self_pid = std::process::id();
            let sys = Self::snapshot_processes();
            let mut pids = Vec::new();
            for (pid, proc_ref) in sys.processes() {
                let raw = pid.as_u32();
                if raw == 0 || raw == self_pid {
                    continue;
                }
                let cmdline = Self::process_command_line(proc_ref);
                if re.is_match(&cmdline) {
                    pids.push(raw as i32);
                }
            }
            pids
        })
        .await
        .unwrap_or_default()
    }

    async fn terminate_processes(&self, pids: &[i32], force: bool) {
        let pids = pids.to_vec();
        tokio::task::spawn_blocking(move || {
            let self_pid = std::process::id() as i32;
            let sys = Self::snapshot_processes();
            let signal = if force { Signal::Kill } else { Signal::Term };
            for raw_pid in pids {
                if raw_pid <= 0 || raw_pid == self_pid {
                    continue;
                }
                if let Some(proc_ref) = sys.process(Pid::from_u32(raw_pid as u32)) {
                    let _ = proc_ref.kill_with(signal).or_else(|| Some(proc_ref.kill()));
                }
            }
        })
        .await
        .ok();
    }

    async fn request_graceful_quit(&self, app_name: &str, _bundle_id: Option<&str>) -> bool {
        #[cfg(target_os = "windows")]
        {
            let exe = format!("{}.exe", app_name.replace(' ', ""));
            let res = self
                .run_command("taskkill", &["/IM".to_string(), exe], None)
                .await;
            return res.exit_code == 0;
        }

        #[cfg(not(target_os = "windows"))]
        {
            let app_name = app_name.to_string();
            tokio::task::spawn_blocking(move || {
                let self_pid = std::process::id();
                let sys = Self::snapshot_processes();
                let mut signalled = false;
                for (pid, proc_ref) in sys.processes() {
                    if pid.as_u32() == self_pid {
                        continue;
                    }
                    if Self::matches_app(proc_ref, &app_name) {
                        let _ = proc_ref.kill_with(Signal::Term);
                        signalled = true;
                    }
                }
                signalled
            })
            .await
            .unwrap_or(false)
        }
    }

    async fn force_terminate_application(&self, app_name: &str, _bundle_id: Option<&str>) {
        #[cfg(target_os = "windows")]
        {
            let exe = format!("{}.exe", app_name.replace(' ', ""));
            let _ = self
                .run_command(
                    "taskkill",
                    &["/F".to_string(), "/T".to_string(), "/IM".to_string(), exe],
                    None,
                )
                .await;
            return;
        }

        #[cfg(not(target_os = "windows"))]
        {
            let app_name = app_name.to_string();
            let _ = tokio::task::spawn_blocking(move || {
                let self_pid = std::process::id();
                let sys = Self::snapshot_processes();
                for (pid, proc_ref) in sys.processes() {
                    if pid.as_u32() == self_pid {
                        continue;
                    }
                    if Self::matches_app(proc_ref, &app_name) {
                        let _ = proc_ref.kill();
                    }
                }
            })
            .await;
        }
    }

    async fn is_application_running(&self, app_name: &str, _bundle_id: Option<&str>) -> bool {
        let app_name = app_name.to_string();
        tokio::task::spawn_blocking(move || {
            let self_pid = std::process::id();
            let sys = Self::snapshot_processes();
            sys.processes()
                .iter()
                .any(|(pid, p)| pid.as_u32() != self_pid && Self::matches_app(p, &app_name))
        })
        .await
        .unwrap_or(false)
    }

    async fn installed_application_path(
        &self,
        app_name: &str,
        _bundle_id: Option<&str>,
    ) -> Option<PathBuf> {
        let home = UserEnvironment::home_dir();

        #[cfg(target_os = "macos")]
        {
            let candidates = [
                PathBuf::from(format!("/Applications/{app_name}.app")),
                home.join(format!("Applications/{app_name}.app")),
            ];
            candidates.into_iter().find(|p| p.exists())
        }

        #[cfg(target_os = "windows")]
        {
            let exe_name = format!("{}.exe", app_name.replace(' ', ""));
            let mut candidates = Vec::new();
            if let Ok(local) = std::env::var("LOCALAPPDATA") {
                candidates.push(PathBuf::from(&local).join("Programs").join(app_name).join(&exe_name));
                candidates.push(PathBuf::from(local).join(app_name).join(&exe_name));
            }
            if let Ok(pf) = std::env::var("ProgramFiles") {
                candidates.push(PathBuf::from(pf).join(app_name).join(&exe_name));
            }
            candidates.push(home.join("AppData/Local/Programs").join(app_name).join(&exe_name));
            candidates.into_iter().find(|p| p.exists())
        }

        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            let slug = app_name.to_lowercase().replace(' ', "-");
            let candidates = [
                PathBuf::from(format!("/opt/{app_name}/{slug}")),
                PathBuf::from(format!("/usr/bin/{slug}")),
                PathBuf::from(format!("/usr/local/bin/{slug}")),
                home.join(format!(".local/bin/{slug}")),
                home.join(format!(".local/share/{slug}/{slug}")),
            ];
            candidates.into_iter().find(|p| p.exists())
        }
    }

    async fn launch_application(&self, app_name: &str) -> bool {
        #[cfg(target_os = "macos")]
        {
            if let Some(app_path) = self.installed_application_path(app_name, None).await {
                let res = self
                    .run_command(
                        "/usr/bin/open",
                        &[app_path.to_string_lossy().into_owned()],
                        None,
                    )
                    .await;
                if res.exit_code == 0 {
                    return true;
                }
            }
            let res = self
                .run_command(
                    "/usr/bin/open",
                    &["-a".to_string(), app_name.to_string()],
                    None,
                )
                .await;
            res.exit_code == 0
        }

        #[cfg(target_os = "windows")]
        {
            if let Some(app_path) = self.installed_application_path(app_name, None).await {
                return Command::new(&app_path)
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn()
                    .is_ok();
            }
            false
        }

        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            if let Some(app_path) = self.installed_application_path(app_name, None).await {
                return Command::new(&app_path)
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn()
                    .is_ok();
            }
            false
        }
    }

    async fn write_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
        secret: &str,
    ) -> bool {
        #[cfg(target_os = "macos")]
        {
            if [service, account_name, secret]
                .iter()
                .any(|s| s.contains('\'') || s.contains('\n') || s.contains('\r'))
            {
                return false;
            }
            // Match `missuo/agyx` & `go-keyring`: update in place via `/usr/bin/security -i`
            // without `-A` or preemptive delete, preserving `cdat` and avoiding Keychain prompts.
            let cmd = format!(
                "add-generic-password -U -s '{service}' -a '{account_name}' -w '{secret}'\n"
            );
            let res = self
                .run_command("/usr/bin/security", &["-i".to_string()], Some(&cmd))
                .await;
            res.exit_code == 0 && res.stderr.trim().is_empty()
        }

        #[cfg(not(target_os = "macos"))]
        {
            let service = service.to_string();
            let account_name = account_name.to_string();
            let secret = secret.to_string();
            tokio::task::spawn_blocking(move || {
                keyring::Entry::new(&service, &account_name)
                    .and_then(|entry| entry.set_password(&secret))
                    .is_ok()
            })
            .await
            .unwrap_or(false)
        }
    }

    async fn read_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
    ) -> Option<String> {
        #[cfg(target_os = "macos")]
        {
            let res = self
                .run_command(
                    "/usr/bin/security",
                    &[
                        "find-generic-password".to_string(),
                        "-s".to_string(),
                        service.to_string(),
                        "-a".to_string(),
                        account_name.to_string(),
                        "-w".to_string(),
                    ],
                    None,
                )
                .await;
            if res.exit_code != 0 {
                return None;
            }
            let trimmed = res.stdout.trim();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed.to_string())
            }
        }

        #[cfg(not(target_os = "macos"))]
        {
            let service = service.to_string();
            let account_name = account_name.to_string();
            tokio::task::spawn_blocking(move || {
                keyring::Entry::new(&service, &account_name)
                    .and_then(|entry| entry.get_password())
                    .ok()
            })
            .await
            .ok()
            .flatten()
        }
    }

    async fn delete_keychain_generic_password(
        &self,
        service: &str,
        account_name: &str,
    ) -> bool {
        #[cfg(target_os = "macos")]
        {
            let res = self
                .run_command(
                    "/usr/bin/security",
                    &[
                        "delete-generic-password".to_string(),
                        "-s".to_string(),
                        service.to_string(),
                        "-a".to_string(),
                        account_name.to_string(),
                    ],
                    None,
                )
                .await;
            // Exit code 44 is errSecItemNotFound on macOS.
            res.exit_code == 0 || res.exit_code == 44
        }

        #[cfg(not(target_os = "macos"))]
        {
            let service = service.to_string();
            let account_name = account_name.to_string();
            tokio::task::spawn_blocking(move || {
                match keyring::Entry::new(&service, &account_name)
                    .and_then(|entry| entry.delete_credential())
                {
                    Ok(()) | Err(keyring::Error::NoEntry) => true,
                    Err(_) => false,
                }
            })
            .await
            .unwrap_or(false)
        }
    }

    async fn read_keychain_item_stamps(
        &self,
        service: &str,
        account_name: &str,
    ) -> Option<KeychainStamps> {
        #[cfg(target_os = "macos")]
        {
            let res = self
                .run_command(
                    "/usr/bin/security",
                    &[
                        "find-generic-password".to_string(),
                        "-s".to_string(),
                        service.to_string(),
                        "-a".to_string(),
                        account_name.to_string(),
                    ],
                    None,
                )
                .await;
            if res.exit_code != 0 {
                return None;
            }
            let mut stamps = KeychainStamps::default();
            for line in res.stdout.lines() {
                if line.contains("\"cdat\"") {
                    stamps.created = Some(line.to_string());
                } else if line.contains("\"mdat\"") {
                    stamps.modified = Some(line.to_string());
                }
            }
            Some(stamps)
        }

        #[cfg(not(target_os = "macos"))]
        {
            let _ = (service, account_name);
            None
        }
    }

    async fn open_folder(&self, path: &Path) {
        let p = path.to_string_lossy().into_owned();
        #[cfg(target_os = "macos")]
        {
            let _ = self.run_command("/usr/bin/open", &[p], None).await;
        }
        #[cfg(target_os = "windows")]
        {
            let _ = self.run_command("explorer", &[p], None).await;
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            let _ = self.run_command("xdg-open", &[p], None).await;
        }
    }

    async fn open_url(&self, url: &str) {
        let u = url.to_string();
        #[cfg(target_os = "macos")]
        {
            let _ = self.run_command("/usr/bin/open", &[u], None).await;
        }
        #[cfg(target_os = "windows")]
        {
            let _ = self
                .run_command(
                    "cmd",
                    &["/C".to_string(), "start".to_string(), String::new(), u],
                    None,
                )
                .await;
        }
        #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
        {
            let _ = self.run_command("xdg-open", &[u], None).await;
        }
    }
}

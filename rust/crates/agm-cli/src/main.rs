use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::Arc;

use agm_core::{AntigravityServices, BanCheckPolicy, SwitchError};
use agm_domain::{
    Account, AccountPrivacyMask, AccountSelectionFilter, DiagnosticSeverity, ModelPoolPreference,
    SmartPickEngine, SwitchStrategy, TargetHost, TelemetryRange,
};
use agm_infra::OAuthClientProfile;
use clap::{Parser, Subcommand, ValueEnum};
use serde_json::json;

#[derive(Parser)]
#[command(
    name = "agm",
    version,
    about = "Antigravity Manager cross-platform CLI (macOS / Windows / Linux)"
)]
struct Cli {
    /// Emit machine-readable JSON output
    #[arg(long, global = true)]
    json: bool,

    /// Mask account emails and identifiers in human-readable output
    #[arg(long, global = true)]
    masked: bool,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Clone, Copy, ValueEnum)]
enum HostArg {
    App,
    Ide,
    Acp,
    Cli,
    All,
}

impl From<HostArg> for TargetHost {
    fn from(value: HostArg) -> Self {
        match value {
            HostArg::App => TargetHost::App,
            HostArg::Ide => TargetHost::Ide,
            HostArg::Acp => TargetHost::Plugin,
            HostArg::Cli => TargetHost::Agy,
            HostArg::All => TargetHost::All,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum RangeArg {
    Today,
    #[value(name = "7d")]
    SevenDays,
    #[value(name = "30d")]
    ThirtyDays,
    All,
}

impl From<RangeArg> for TelemetryRange {
    fn from(value: RangeArg) -> Self {
        match value {
            RangeArg::Today => TelemetryRange::Today,
            RangeArg::SevenDays => TelemetryRange::SevenDays,
            RangeArg::ThirtyDays => TelemetryRange::ThirtyDays,
            RangeArg::All => TelemetryRange::All,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum StrategyArg {
    MaxQuota,
    ExpiringSoon,
    TierFirst,
    LeastUsed,
    Priority,
    Random,
}

impl From<StrategyArg> for SwitchStrategy {
    fn from(value: StrategyArg) -> Self {
        match value {
            StrategyArg::MaxQuota => SwitchStrategy::MaxQuota,
            StrategyArg::ExpiringSoon => SwitchStrategy::ExpiringSoon,
            StrategyArg::TierFirst => SwitchStrategy::TierFirst,
            StrategyArg::LeastUsed => SwitchStrategy::LeastUsed,
            StrategyArg::Priority => SwitchStrategy::Priority,
            StrategyArg::Random => SwitchStrategy::Random,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum PoolArg {
    Balanced,
    Claude,
    Gemini,
}

impl From<PoolArg> for ModelPoolPreference {
    fn from(value: PoolArg) -> Self {
        match value {
            PoolArg::Balanced => ModelPoolPreference::Balanced,
            PoolArg::Claude => ModelPoolPreference::Claude,
            PoolArg::Gemini => ModelPoolPreference::Gemini,
        }
    }
}

#[derive(Subcommand)]
enum Commands {
    /// Inspect detected local hosts and active bound accounts
    Status,
    /// Manage saved Google accounts
    Accounts {
        #[command(subcommand)]
        action: AccountCommands,
    },
    /// Refresh quota for one account or all accounts
    Refresh {
        /// Account ID or email (omit with --all to refresh every account)
        #[arg(long)]
        id: Option<String>,
        #[arg(long)]
        all: bool,
    },
    /// Run data-plane ban probe for one or all accounts
    ProbeBan {
        #[arg(long)]
        id: Option<String>,
        #[arg(long)]
        all: bool,
    },
    /// Switch one or all local hosts to a specific account (by ID or email)
    Switch {
        account: String,
        #[arg(long, value_enum, default_value_t = HostArg::All)]
        target: HostArg,
        #[arg(long)]
        force_restart: bool,
    },
    /// Pick the best healthy account via Smart Pick and switch immediately
    SmartSwitch {
        #[arg(long, value_enum, default_value_t = HostArg::All)]
        target: HostArg,
        #[arg(long, value_enum)]
        strategy: Option<StrategyArg>,
        #[arg(long, value_enum)]
        pool: Option<PoolArg>,
    },
    /// Read-only local transcript telemetry summary
    Telemetry {
        #[arg(long, value_enum, default_value_t = RangeArg::Today)]
        range: RangeArg,
    },
    /// Run environment, storage, Hub fingerprint, and host diagnostics
    Doctor,
    /// Export or import portable JSON account backups
    Backup {
        #[command(subcommand)]
        action: BackupCommands,
    },
}

#[derive(Subcommand)]
enum AccountCommands {
    List,
    AddToken {
        refresh_token: String,
        #[arg(long)]
        enterprise: bool,
        #[arg(long, value_delimiter = ',')]
        tags: Vec<String>,
    },
    Delete {
        account: String,
    },
    Unblock {
        account: String,
    },
}

#[derive(Subcommand)]
enum BackupCommands {
    Export { path: PathBuf },
    Import {
        path: PathBuf,
        #[arg(long)]
        no_overwrite: bool,
    },
}

fn resolve_account_id(accounts: &[Account], query: &str) -> Option<String> {
    let q = query.trim();
    accounts
        .iter()
        .find(|a| a.id == q || a.email.eq_ignore_ascii_case(q))
        .map(|a| a.id.clone())
}

fn fmt_pct(v: Option<f64>) -> String {
    match v {
        Some(p) if p >= 99.95 => "100%".to_string(),
        Some(p) if p < 10.0 && (p - p.round()).abs() >= 0.05 => format!("{p:.1}%"),
        Some(p) => format!("{}%", p.round() as i64),
        None => "-".to_string(),
    }
}

#[tokio::main]
async fn main() -> ExitCode {
    let cli = Cli::parse();
    let services = AntigravityServices::make_live();
    let config = services.account_service.load_config().await;
    let masked = cli.masked || config.mask_account_info;

    let result = run_command(&cli, &services, &config, masked).await;
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            if cli.json {
                println!("{}", json!({ "error": err }));
            } else {
                eprintln!("错误: {err}");
            }
            ExitCode::FAILURE
        }
    }
}

async fn run_command(
    cli: &Cli,
    services: &AntigravityServices,
    config: &agm_domain::AppConfig,
    masked: bool,
) -> Result<(), String> {
    match &cli.command {
        Commands::Status => {
            let accounts = services.account_service.list_accounts().await;
            let hosts = services
                .switch_service
                .detect_active_hosts(&accounts, config)
                .await;
            if cli.json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&hosts).map_err(|e| e.to_string())?
                );
            } else {
                for h in &hosts {
                    let state = if !h.installed {
                        "未安装"
                    } else if h.running {
                        "运行中"
                    } else {
                        "已安装"
                    };
                    let email = h
                        .active_email
                        .as_deref()
                        .map(|e| AccountPrivacyMask::mask_email(e, masked))
                        .unwrap_or_else(|| "未绑定".to_string());
                    println!(
                        "{:<22} {:<8} {:<30} {}",
                        h.host.full_title(),
                        state,
                        email,
                        h.storage_path.as_deref().unwrap_or("-")
                    );
                }
            }
        }
        Commands::Accounts { action } => match action {
            AccountCommands::List => {
                let accounts = services.account_service.list_accounts().await;
                if cli.json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&accounts).map_err(|e| e.to_string())?
                    );
                } else if accounts.is_empty() {
                    println!("当前暂无已保存账号。");
                } else {
                    for acc in &accounts {
                        let email = AccountPrivacyMask::mask_email(&acc.email, masked);
                        let g = acc
                            .quota
                            .as_ref()
                            .and_then(|q| q.gemini_percentage_for(config.quota_display_window));
                        let c = acc
                            .quota
                            .as_ref()
                            .and_then(|q| q.claude_percentage_for(config.quota_display_window));
                        let badge = acc.restriction_badge_text().unwrap_or("正常");
                        println!(
                            "{}  {:<30} {:<10} G:{:<6} C:{:<6} P{:<3} [{}]",
                            &acc.id[..acc.id.len().min(8)],
                            email,
                            acc.tier().as_str(),
                            fmt_pct(g),
                            fmt_pct(c),
                            acc.priority,
                            badge
                        );
                    }
                }
            }
            AccountCommands::AddToken {
                refresh_token,
                enterprise,
                tags,
            } => {
                let profile = if *enterprise {
                    OAuthClientProfile::EnterpriseGcp
                } else {
                    OAuthClientProfile::Standard
                };
                let saved = services
                    .account_service
                    .add_account_with_refresh_token(refresh_token, profile, tags.clone())
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&saved).map_err(|e| e.to_string())?
                    );
                } else {
                    println!(
                        "已添加账号: {} ({})",
                        AccountPrivacyMask::mask_email(&saved.email, masked),
                        saved.id
                    );
                }
            }
            AccountCommands::Delete { account } => {
                let accounts = services.account_service.list_accounts().await;
                let id = resolve_account_id(&accounts, account)
                    .ok_or_else(|| format!("未找到账号: {account}"))?;
                services
                    .account_service
                    .delete_accounts(std::slice::from_ref(&id))
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!("{}", json!({ "deleted": id }));
                } else {
                    println!("已删除账号: {id}");
                }
            }
            AccountCommands::Unblock { account } => {
                let accounts = services.account_service.list_accounts().await;
                let id = resolve_account_id(&accounts, account)
                    .ok_or_else(|| format!("未找到账号: {account}"))?;
                let acc = services
                    .account_service
                    .unblock_account(&id)
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&acc).map_err(|e| e.to_string())?
                    );
                } else {
                    println!(
                        "已解除受限状态: {}",
                        AccountPrivacyMask::mask_email(&acc.email, masked)
                    );
                }
            }
        },
        Commands::Refresh { id, all } => {
            let accounts = services.account_service.list_accounts().await;
            if *all || id.is_none() {
                let ids: Vec<String> = accounts.iter().map(|a| a.id.clone()).collect();
                let summary = services
                    .quota_service
                    .refresh_all_quotas(
                        &ids,
                        config.refresh_concurrency.max(12) as usize,
                        BanCheckPolicy::Always,
                        None::<Arc<fn(Account)>>,
                    )
                    .await;
                if cli.json {
                    println!(
                        "{}",
                        json!({
                            "succeeded": summary.succeeded,
                            "total": summary.total,
                            "newly_banned": summary.newly_banned_accounts.len(),
                            "accounts": summary.updated_accounts
                        })
                    );
                } else {
                    println!(
                        "配额刷新完成: {}/{}（新发现封禁: {}）",
                        summary.succeeded,
                        summary.total,
                        summary.newly_banned_accounts.len()
                    );
                }
            } else if let Some(query) = id {
                let target_id = resolve_account_id(&accounts, query)
                    .ok_or_else(|| format!("未找到账号: {query}"))?;
                let outcome = services
                    .quota_service
                    .refresh_quota(&target_id, BanCheckPolicy::Always, true, true)
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&outcome.account)
                            .map_err(|e| e.to_string())?
                    );
                } else {
                    println!(
                        "已刷新 {}（{}）",
                        AccountPrivacyMask::mask_email(&outcome.account.email, masked),
                        outcome.account.restriction_badge_text().unwrap_or("正常")
                    );
                }
            }
        }
        Commands::ProbeBan { id, all } => {
            let accounts = services.account_service.list_accounts().await;
            if *all || id.is_none() {
                let ids: Vec<String> = accounts.iter().map(|a| a.id.clone()).collect();
                let summary = services
                    .quota_service
                    .probe_all_bans(
                        &ids,
                        config.refresh_concurrency.max(12) as usize,
                        None::<Arc<fn(Account)>>,
                    )
                    .await;
                if cli.json {
                    println!(
                        "{}",
                        json!({
                            "succeeded": summary.succeeded,
                            "total": summary.total,
                            "newly_banned": summary.newly_banned_accounts.len()
                        })
                    );
                } else {
                    println!(
                        "封禁检测完成: {}/{}（新封禁: {}）",
                        summary.succeeded,
                        summary.total,
                        summary.newly_banned_accounts.len()
                    );
                }
            } else if let Some(query) = id {
                let target_id = resolve_account_id(&accounts, query)
                    .ok_or_else(|| format!("未找到账号: {query}"))?;
                let (acc, outcome) = services
                    .quota_service
                    .probe_ban(&target_id, true)
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!("{}", json!({ "account": acc, "outcome": outcome }));
                } else {
                    println!(
                        "{} 探针结果: {:?}",
                        AccountPrivacyMask::mask_email(&acc.email, masked),
                        outcome
                    );
                }
            }
        }
        Commands::Switch {
            account,
            target,
            force_restart,
        } => {
            let accounts = services.account_service.list_accounts().await;
            let id = resolve_account_id(&accounts, account)
                .ok_or_else(|| format!("未找到账号: {account}"))?;
            let host: TargetHost = (*target).into();
            let switched = services
                .switch_service
                .switch_account(
                    &id,
                    host,
                    if *force_restart { Some(true) } else { None },
                    true,
                )
                .await
                .map_err(|e| e.to_string())?;
            if cli.json {
                println!(
                    "{}",
                    json!({ "target": host, "account_id": switched.id, "email": switched.email })
                );
            } else {
                println!(
                    "已将 {} 切换至 {}",
                    host.full_title(),
                    AccountPrivacyMask::mask_email(&switched.email, masked)
                );
            }
        }
        Commands::SmartSwitch {
            target,
            strategy,
            pool,
        } => {
            let accounts = services.account_service.list_accounts().await;
            let hosts = services
                .switch_service
                .detect_active_hosts(&accounts, config)
                .await;
            let host: TargetHost = (*target).into();
            let active_ids: HashSet<String> = hosts
                .iter()
                .filter(|h| match host {
                    TargetHost::All => h.installed,
                    single => h.host == single,
                })
                .filter_map(|h| h.matched_account_id.clone())
                .collect();
            let primary_active_id: Option<String> = hosts
                .iter()
                .find(|h| match host {
                    TargetHost::All => h.installed && h.matched_account_id.is_some(),
                    single => h.host == single && h.matched_account_id.is_some(),
                })
                .and_then(|h| h.matched_account_id.clone());
            let mut excluded = if accounts.len() > 1 {
                active_ids.clone()
            } else {
                HashSet::new()
            };
            let strat = strategy.map(Into::into).unwrap_or(config.default_strategy);
            let pref = pool.map(Into::into).unwrap_or(config.default_pool_preference);

            for _ in 0..accounts.len().max(1) {
                let restricted_only: HashSet<String> =
                    excluded.difference(&active_ids).cloned().collect();
                let rec = SmartPickEngine::pick_best(
                    &accounts,
                    &AccountSelectionFilter {
                        strategy: strat,
                        prefer_pool: pref,
                        healthy_only: true,
                        exclude_account_ids: excluded.clone(),
                        ..Default::default()
                    },
                )
                .or_else(|| {
                    let mut fallback_excl = restricted_only.clone();
                    if let Some(pid) = &primary_active_id {
                        fallback_excl.insert(pid.clone());
                    }
                    SmartPickEngine::pick_best(
                        &accounts,
                        &AccountSelectionFilter {
                            strategy: strat,
                            prefer_pool: pref,
                            healthy_only: true,
                            exclude_account_ids: fallback_excl,
                            ..Default::default()
                        },
                    )
                })
                .or_else(|| {
                    SmartPickEngine::pick_best(
                        &accounts,
                        &AccountSelectionFilter {
                            strategy: strat,
                            prefer_pool: pref,
                            healthy_only: true,
                            exclude_account_ids: restricted_only,
                            ..Default::default()
                        },
                    )
                })
                .ok_or_else(|| SwitchError::NoHealthyAccountAvailable.to_string())?;

                match services
                    .switch_service
                    .switch_account(&rec.account.id, host, None, true)
                    .await
                {
                    Ok(switched) => {
                        if cli.json {
                            println!(
                                "{}",
                                json!({
                                    "target": host,
                                    "account_id": switched.id,
                                    "email": switched.email,
                                    "reason": rec.reason
                                })
                            );
                        } else {
                            println!(
                                "智能切换完成: {} -> {}（{}）",
                                host.full_title(),
                                AccountPrivacyMask::mask_email(&switched.email, masked),
                                rec.reason
                            );
                        }
                        return Ok(());
                    }
                    Err(SwitchError::AccountRestricted { .. }) => {
                        excluded.insert(rec.account.id);
                    }
                    Err(e) => return Err(e.to_string()),
                }
            }
            return Err(SwitchError::NoHealthyAccountAvailable.to_string());
        }
        Commands::Telemetry { range } => {
            let snap = services
                .telemetry_service
                .load_snapshot((*range).into())
                .await;
            if cli.json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&snap).map_err(|e| e.to_string())?
                );
            } else {
                println!(
                    "范围: {} | 扫描文件: {} | 回合数: {} | 总 Token: {} | 缓存命中: {:.1}% | 平均速率: {:.1} tok/s",
                    snap.range.display_name(),
                    snap.scanned_files,
                    snap.total_turns,
                    snap.total_tokens(),
                    snap.cache_hit_rate(),
                    snap.avg_tps
                );
                for m in snap.models.iter().take(5) {
                    println!(
                        "  - {:<28} turns={:<4} tokens={:<10} avg_tps={:.1}",
                        m.model,
                        m.turns,
                        m.total_tokens(),
                        m.avg_tps
                    );
                }
            }
        }
        Commands::Doctor => {
            let mut diag_config = config.clone();
            diag_config.mask_account_info = masked;
            let items = services
                .switch_service
                .run_diagnostics(&diag_config, &services.quota_client.fingerprint)
                .await;
            if cli.json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&items).map_err(|e| e.to_string())?
                );
            } else {
                for item in &items {
                    let icon = match item.severity {
                        DiagnosticSeverity::Ok => "[OK]  ",
                        DiagnosticSeverity::Warning => "[WARN]",
                        DiagnosticSeverity::Error => "[ERR] ",
                    };
                    println!("{icon} {}: {}", item.title, item.detail);
                }
            }
        }
        Commands::Backup { action } => match action {
            BackupCommands::Export { path } => {
                let data = services
                    .account_service
                    .export_backup()
                    .await
                    .map_err(|e| e.to_string())?;
                fs::write(path, &data).map_err(|e| e.to_string())?;
                if cli.json {
                    println!("{}", json!({ "exported": path, "bytes": data.len() }));
                } else {
                    println!("已导出备份到 {} ({} bytes)", path.display(), data.len());
                }
            }
            BackupCommands::Import { path, no_overwrite } => {
                let data = fs::read(path).map_err(|e| e.to_string())?;
                let count = services
                    .account_service
                    .import_backup(&data, !no_overwrite)
                    .await
                    .map_err(|e| e.to_string())?;
                if cli.json {
                    println!("{}", json!({ "imported": count }));
                } else {
                    println!("已从 {} 导入 {} 个账号", path.display(), count);
                }
            }
        },
    }
    Ok(())
}

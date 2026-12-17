use std::path::PathBuf;
use std::sync::Arc;

use agm_infra::{
    AccountStore, NativeSystemEnvironment, OAuthClient, QuotaClient, SystemEnvironment,
    TelemetryRepository, UserEnvironment,
};

use crate::account_service::AccountService;
use crate::host_switch_service::{HostSwitchService, SwitchTimingConfiguration};
use crate::quota_service::QuotaService;
use crate::telemetry_service::TelemetryService;

#[derive(Clone)]
pub struct AntigravityServices {
    pub store: Arc<AccountStore>,
    pub system: Arc<dyn SystemEnvironment>,
    pub oauth_client: OAuthClient,
    pub quota_client: QuotaClient,
    pub account_service: AccountService,
    pub quota_service: QuotaService,
    pub switch_service: Arc<HostSwitchService>,
    pub telemetry_service: TelemetryService,
}

impl AntigravityServices {
    pub fn new(
        store: Arc<AccountStore>,
        system: Arc<dyn SystemEnvironment>,
        oauth_client: OAuthClient,
        quota_client: QuotaClient,
        telemetry_repository: Arc<TelemetryRepository>,
        home_dir: Option<PathBuf>,
        timing: SwitchTimingConfiguration,
    ) -> Self {
        let account_service =
            AccountService::new(store.clone(), oauth_client.clone(), quota_client.clone());
        let quota_service =
            QuotaService::new(store.clone(), oauth_client.clone(), quota_client.clone());
        let switch_service = Arc::new(HostSwitchService::new(
            store.clone(),
            system.clone(),
            oauth_client.clone(),
            Some(quota_client.clone()),
            home_dir,
            timing,
        ));
        let telemetry_service = TelemetryService::new(telemetry_repository);
        Self {
            store,
            system,
            oauth_client,
            quota_client,
            account_service,
            quota_service,
            switch_service,
            telemetry_service,
        }
    }

    pub fn make_live() -> Self {
        let store = match AccountStore::new(None) {
            Ok(s) => Arc::new(s),
            Err(_) => {
                let fallback = std::env::temp_dir().join("antigravity_manager_swift");
                Arc::new(AccountStore::new(Some(fallback)).expect("fallback account store"))
            }
        };
        let system: Arc<dyn SystemEnvironment> = Arc::new(NativeSystemEnvironment);
        let oauth_client = OAuthClient::new();
        let quota_client = QuotaClient::default();
        let telemetry_repo = Arc::new(TelemetryRepository::default());
        Self::new(
            store,
            system,
            oauth_client,
            quota_client,
            telemetry_repo,
            Some(UserEnvironment::home_dir()),
            SwitchTimingConfiguration::default(),
        )
    }
}

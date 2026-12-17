use std::sync::Arc;

use agm_domain::{TelemetryRange, TelemetrySnapshot};
use agm_infra::TelemetryRepository;

#[derive(Clone)]
pub struct TelemetryService {
    pub repository: Arc<TelemetryRepository>,
}

impl TelemetryService {
    pub fn new(repository: Arc<TelemetryRepository>) -> Self {
        Self { repository }
    }

    pub async fn load_snapshot(&self, range: TelemetryRange) -> TelemetrySnapshot {
        self.repository.load_snapshot(range).await
    }
}

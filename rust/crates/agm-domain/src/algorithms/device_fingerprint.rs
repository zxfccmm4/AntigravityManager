use rand::Rng;
use serde_json::Value;
use uuid::Uuid;

use crate::models::account::DeviceProfile;

pub struct DeviceFingerprintGenerator;

impl DeviceFingerprintGenerator {
    const AUTH0_CHARSET: &'static [u8] = b"abcdefghijklmnopqrstuvwxyz0123456789";

    pub fn generate_profile() -> DeviceProfile {
        let mut rng = rand::thread_rng();
        let suffix: String = (0..32)
            .map(|_| {
                let idx = rng.gen_range(0..Self::AUTH0_CHARSET.len());
                Self::AUTH0_CHARSET[idx] as char
            })
            .collect();
        DeviceProfile {
            machine_id: format!("auth0|user_{suffix}"),
            mac_machine_id: Uuid::new_v4().to_string().to_lowercase(),
            dev_device_id: Uuid::new_v4().to_string().to_lowercase(),
            sqm_id: format!("{{{}}}", Uuid::new_v4().to_string().to_uppercase()),
        }
    }

    pub fn decode_profile_from_storage_json(data: &[u8]) -> Option<DeviceProfile> {
        let val: Value = serde_json::from_slice(data).ok()?;
        let obj = val.as_object()?;
        let machine_id = obj.get("telemetry.machineId")?.as_str()?.to_string();
        let dev_device_id = obj.get("telemetry.devDeviceId")?.as_str()?.to_string();
        let mac_machine_id = obj
            .get("telemetry.macMachineId")
            .and_then(Value::as_str)
            .map(str::to_string)
            .unwrap_or_else(|| Uuid::new_v4().to_string().to_lowercase());
        let sqm_id = obj
            .get("telemetry.sqmId")
            .and_then(Value::as_str)
            .map(str::to_string)
            .unwrap_or_else(|| format!("{{{}}}", Uuid::new_v4().to_string().to_uppercase()));
        Some(DeviceProfile {
            machine_id,
            mac_machine_id,
            dev_device_id,
            sqm_id,
        })
    }

    pub fn merge_profile_into_storage_json(
        profile: &DeviceProfile,
        existing: Option<&[u8]>,
    ) -> Result<Vec<u8>, serde_json::Error> {
        let mut map = existing
            .and_then(|bytes| serde_json::from_slice::<Value>(bytes).ok())
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default();

        map.insert(
            "telemetry.machineId".to_string(),
            Value::String(profile.machine_id.clone()),
        );
        map.insert(
            "telemetry.macMachineId".to_string(),
            Value::String(profile.mac_machine_id.clone()),
        );
        map.insert(
            "telemetry.devDeviceId".to_string(),
            Value::String(profile.dev_device_id.clone()),
        );
        map.insert(
            "telemetry.sqmId".to_string(),
            Value::String(profile.sqm_id.clone()),
        );

        serde_json::to_vec_pretty(&Value::Object(map))
    }
}

use base64::Engine;
use base64::engine::general_purpose::STANDARD as BASE64;
use thiserror::Error;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum ProtobufWireError {
    #[error("Protobuf 数据不完整")]
    IncompleteData,
    #[error("Protobuf varint 溢出")]
    VarintOverflow,
    #[error("未知 Protobuf wire type: {0}")]
    UnknownWireType(u8),
    #[error("未找到 unified-state topic entry")]
    TopicEntryNotFound,
    #[error("Base64 解码失败")]
    InvalidBase64,
}

/// 严格对齐 Antigravity `antigravityUnifiedStateSync` 结构的纯 Rust Protobuf Wire 编解码器。
pub struct ProtobufWire;

impl ProtobufWire {
    pub fn encode_varint(mut value: u64) -> Vec<u8> {
        let mut bytes = Vec::new();
        while value >= 0x80 {
            bytes.push(((value & 0x7F) as u8) | 0x80);
            value >>= 7;
        }
        bytes.push(value as u8);
        bytes
    }

    pub fn read_varint(data: &[u8], offset: usize) -> Result<(u64, usize), ProtobufWireError> {
        let mut result: u64 = 0;
        let mut shift: u32 = 0;
        let mut pos = offset;

        loop {
            if pos >= data.len() {
                return Err(ProtobufWireError::IncompleteData);
            }
            if shift >= 64 {
                return Err(ProtobufWireError::VarintOverflow);
            }
            let byte = data[pos];
            result |= u64::from(byte & 0x7F) << shift;
            pos += 1;
            if (byte & 0x80) == 0 {
                return Ok((result, pos));
            }
            shift += 7;
        }
    }

    pub fn skip_field(
        data: &[u8],
        offset: usize,
        wire_type: u8,
    ) -> Result<usize, ProtobufWireError> {
        let end = match wire_type {
            0 => Self::read_varint(data, offset)?.1,
            1 => offset
                .checked_add(8)
                .ok_or(ProtobufWireError::VarintOverflow)?,
            2 => {
                let (len, content_start) = Self::read_varint(data, offset)?;
                let len_usize =
                    usize::try_from(len).map_err(|_| ProtobufWireError::VarintOverflow)?;
                content_start
                    .checked_add(len_usize)
                    .ok_or(ProtobufWireError::VarintOverflow)?
            }
            5 => offset
                .checked_add(4)
                .ok_or(ProtobufWireError::VarintOverflow)?,
            other => return Err(ProtobufWireError::UnknownWireType(other)),
        };
        if end > data.len() {
            return Err(ProtobufWireError::IncompleteData);
        }
        Ok(end)
    }

    pub fn encode_len_delim_field(field_number: u32, payload: &[u8]) -> Vec<u8> {
        let tag = (u64::from(field_number) << 3) | 2;
        let mut out = Self::encode_varint(tag);
        out.extend_from_slice(&Self::encode_varint(payload.len() as u64));
        out.extend_from_slice(payload);
        out
    }

    pub fn encode_string_field(field_number: u32, value: &str) -> Vec<u8> {
        Self::encode_len_delim_field(field_number, value.as_bytes())
    }

    pub fn encode_varint_field(field_number: u32, value: u64) -> Vec<u8> {
        let tag = u64::from(field_number) << 3;
        let mut out = Self::encode_varint(tag);
        out.extend_from_slice(&Self::encode_varint(value));
        out
    }

    pub fn find_field(
        data: &[u8],
        target_field: u32,
    ) -> Result<Option<Vec<u8>>, ProtobufWireError> {
        let mut offset = 0;
        while offset < data.len() {
            let Ok((tag, next_offset)) = Self::read_varint(data, offset) else {
                break;
            };
            let wire_type = (tag & 0x07) as u8;
            let field_num = (tag >> 3) as u32;
            if field_num == target_field && wire_type == 2 {
                let (len, content_start) = Self::read_varint(data, next_offset)?;
                let len_usize =
                    usize::try_from(len).map_err(|_| ProtobufWireError::VarintOverflow)?;
                let end = content_start
                    .checked_add(len_usize)
                    .ok_or(ProtobufWireError::VarintOverflow)?;
                if end > data.len() {
                    return Err(ProtobufWireError::IncompleteData);
                }
                return Ok(Some(data[content_start..end].to_vec()));
            }
            offset = Self::skip_field(data, next_offset, wire_type)?;
        }
        Ok(None)
    }

    pub fn find_all_fields(
        data: &[u8],
        target_field: u32,
    ) -> Result<Vec<Vec<u8>>, ProtobufWireError> {
        let mut results = Vec::new();
        let mut offset = 0;
        while offset < data.len() {
            let Ok((tag, next_offset)) = Self::read_varint(data, offset) else {
                break;
            };
            let wire_type = (tag & 0x07) as u8;
            let field_num = (tag >> 3) as u32;
            if field_num == target_field && wire_type == 2 {
                let (len, content_start) = Self::read_varint(data, next_offset)?;
                let len_usize =
                    usize::try_from(len).map_err(|_| ProtobufWireError::VarintOverflow)?;
                let end = content_start
                    .checked_add(len_usize)
                    .ok_or(ProtobufWireError::VarintOverflow)?;
                if end > data.len() {
                    return Err(ProtobufWireError::IncompleteData);
                }
                results.push(data[content_start..end].to_vec());
                offset = end;
            } else {
                offset = Self::skip_field(data, next_offset, wire_type)?;
            }
        }
        Ok(results)
    }

    pub fn create_oauth_info(
        access_token: &str,
        refresh_token: &str,
        expiry_seconds: i64,
        is_gcp_tos: bool,
        id_token: Option<&str>,
        email: Option<&str>,
    ) -> Vec<u8> {
        let mut resolved_gcp_tos = is_gcp_tos;
        if let Some(email) = email {
            let lower = email.to_lowercase();
            let personal_domains = [
                "@gmail.com",
                "@outlook.com",
                "@hotmail.com",
                "@qq.com",
                "@163.com",
            ];
            if resolved_gcp_tos && personal_domains.iter().any(|d| lower.ends_with(d)) {
                resolved_gcp_tos = false;
            }
        }

        let mut out = Vec::new();
        out.extend_from_slice(&Self::encode_string_field(1, access_token));
        out.extend_from_slice(&Self::encode_string_field(2, "Bearer"));
        out.extend_from_slice(&Self::encode_string_field(3, refresh_token));

        let mut ts = Vec::new();
        ts.extend_from_slice(&Self::encode_varint_field(1, expiry_seconds.max(0) as u64));
        ts.extend_from_slice(&Self::encode_varint_field(2, 0));
        out.extend_from_slice(&Self::encode_len_delim_field(4, &ts));

        if let Some(id_token) = id_token
            && !id_token.is_empty() {
                out.extend_from_slice(&Self::encode_string_field(5, id_token));
            }
        if resolved_gcp_tos {
            out.extend_from_slice(&Self::encode_varint_field(6, 1));
        }
        out
    }

    pub fn create_minimal_user_status_payload(email: &str) -> Vec<u8> {
        let mut out = Vec::new();
        out.extend_from_slice(&Self::encode_string_field(3, email));
        out.extend_from_slice(&Self::encode_string_field(7, email));
        out
    }

    /// Standard Topic.data entry where row.field1 stores base64(payload)
    pub fn create_unified_topic_entry(sentinel_key: &str, payload: &[u8]) -> Vec<u8> {
        let row = Self::encode_string_field(1, &BASE64.encode(payload));
        let mut entry = Self::encode_string_field(1, sentinel_key);
        entry.extend_from_slice(&Self::encode_len_delim_field(2, &row));
        Self::encode_len_delim_field(1, &entry)
    }

    /// Raw Topic.data entry where row.field1 stores raw bytes (used by authStateWithContextSentinelKey)
    pub fn create_unified_raw_topic_entry(sentinel_key: &str, raw_payload: &[u8]) -> Vec<u8> {
        let row = Self::encode_len_delim_field(1, raw_payload);
        let mut entry = Self::encode_string_field(1, sentinel_key);
        entry.extend_from_slice(&Self::encode_len_delim_field(2, &row));
        Self::encode_len_delim_field(1, &entry)
    }

    pub fn create_unified_state_entry_base64(sentinel_key: &str, payload: &[u8]) -> String {
        BASE64.encode(Self::create_unified_topic_entry(sentinel_key, payload))
    }

    pub fn remove_unified_topic_entry(
        topic_data: &[u8],
        target_key: &str,
    ) -> Result<Vec<u8>, ProtobufWireError> {
        let mut result = Vec::new();
        let mut offset = 0;

        while offset < topic_data.len() {
            let start = offset;
            let (tag, next_offset) = Self::read_varint(topic_data, offset)?;
            let wire_type = (tag & 0x07) as u8;
            let field_num = (tag >> 3) as u32;
            let end_offset = Self::skip_field(topic_data, next_offset, wire_type)?;

            let mut should_remove = false;
            if field_num == 1 && wire_type == 2 {
                let (len, content_start) = Self::read_varint(topic_data, next_offset)?;
                let len_usize =
                    usize::try_from(len).map_err(|_| ProtobufWireError::VarintOverflow)?;
                let entry_end = content_start
                    .checked_add(len_usize)
                    .ok_or(ProtobufWireError::VarintOverflow)?;
                if entry_end > topic_data.len() {
                    return Err(ProtobufWireError::IncompleteData);
                }
                let entry_data = &topic_data[content_start..entry_end];
                if let Ok(Some(key_bytes)) = Self::find_field(entry_data, 1)
                    && let Ok(key_str) = std::str::from_utf8(&key_bytes)
                        && key_str == target_key {
                            should_remove = true;
                        }
            }

            if !should_remove {
                result.extend_from_slice(&topic_data[start..end_offset]);
            }
            offset = end_offset;
        }
        Ok(result)
    }

    pub fn decode_unified_state_entry(
        base64_string: &str,
        preferred_key: Option<&str>,
    ) -> Result<(String, Vec<u8>), ProtobufWireError> {
        let outer = BASE64
            .decode(base64_string.trim())
            .map_err(|_| ProtobufWireError::InvalidBase64)?;
        let entries = Self::find_all_fields(&outer, 1)?;
        let mut first_valid: Option<(String, Vec<u8>)> = None;

        for entry in entries {
            let Some(key_bytes) = Self::find_field(&entry, 1)? else {
                continue;
            };
            let Ok(key) = String::from_utf8(key_bytes) else {
                continue;
            };
            let Some(row_blob) = Self::find_field(&entry, 2)? else {
                continue;
            };
            let Some(raw_value) = Self::find_field(&row_blob, 1)? else {
                continue;
            };

            let decoded_payload = match std::str::from_utf8(&raw_value) {
                Ok(s) if !s.trim().starts_with('{') => BASE64.decode(s).unwrap_or(raw_value),
                _ => raw_value,
            };

            if preferred_key == Some(key.as_str()) {
                return Ok((key, decoded_payload));
            }
            if first_valid.is_none() {
                first_valid = Some((key, decoded_payload));
            }
        }

        first_valid.ok_or(ProtobufWireError::TopicEntryNotFound)
    }
}

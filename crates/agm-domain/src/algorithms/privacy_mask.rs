use crate::models::account::Account;

pub struct AccountPrivacyMask;

impl AccountPrivacyMask {
    pub fn mask_email(email: &str, masked: bool) -> String {
        if !masked {
            return email.to_string();
        }
        let trimmed = email.trim();
        if trimmed.is_empty() {
            return String::new();
        }
        match trimmed.split_once('@') {
            Some((local, domain)) => {
                format!(
                    "{}@{}",
                    Self::mask_local_segment(local),
                    Self::mask_domain_segment(domain)
                )
            }
            None => Self::mask_local_segment(trimmed),
        }
    }

    pub fn compact_menu_bar_email(email: &str, masked: bool) -> String {
        let trimmed = email.trim();
        if trimmed.is_empty() {
            return String::new();
        }
        let gmail_suffix = "@gmail.com";
        let compact = if trimmed.len() >= gmail_suffix.len()
            && trimmed[trimmed.len() - gmail_suffix.len()..].eq_ignore_ascii_case(gmail_suffix)
        {
            let local = &trimmed[..trimmed.len() - gmail_suffix.len()];
            if local.is_empty() { trimmed } else { local }
        } else {
            trimmed
        };
        Self::mask_email(compact, masked)
    }

    pub fn mask_display_title(account: &Account, masked: bool) -> String {
        if !masked {
            return account.display_title();
        }
        if let Some(name) = account.name.as_deref().map(str::trim)
            && !name.is_empty() {
                return Self::mask_name(name, true);
            }
        let local = account
            .email
            .split_once('@')
            .map(|(l, _)| l)
            .unwrap_or(&account.email);
        Self::mask_local_segment(local)
    }

    pub fn mask_name(name: &str, masked: bool) -> String {
        if !masked {
            return name.to_string();
        }
        let trimmed = name.trim();
        let chars: Vec<char> = trimmed.chars().collect();
        match chars.len() {
            0 => String::new(),
            1 => "•".to_string(),
            2 => format!("{}•", chars[0]),
            _ => format!("{}•••", chars[0]),
        }
    }

    pub fn mask_identifier(identifier: &str, masked: bool) -> String {
        if !masked {
            return identifier.to_string();
        }
        let trimmed = identifier.trim();
        let chars: Vec<char> = trimmed.chars().collect();
        if chars.len() <= 8 {
            return "••••••••".to_string();
        }
        let prefix: String = chars[..4].iter().collect();
        let suffix: String = chars[chars.len() - 4..].iter().collect();
        format!("{prefix}••••{suffix}")
    }

    fn mask_local_segment(local: &str) -> String {
        let chars: Vec<char> = local.chars().collect();
        match chars.len() {
            0 => "•••".to_string(),
            1 => "•".to_string(),
            2 => format!("{}••", chars[0]),
            3 | 4 => format!("{}•••{}", chars[0], chars[chars.len() - 1]),
            _ => format!("{}{}•••{}", chars[0], chars[1], chars[chars.len() - 1]),
        }
    }

    fn mask_domain_segment(domain: &str) -> String {
        let segments: Vec<&str> = domain.split('.').filter(|s| !s.is_empty()).collect();
        if segments.len() < 2 {
            return "•••".to_string();
        }
        let first = segments[0];
        let tld = segments[segments.len() - 1];
        let first_chars: Vec<char> = first.chars().collect();
        let masked_host = if first_chars.len() <= 1 {
            "•".to_string()
        } else {
            format!("{}•••", first_chars[0])
        };
        format!("{masked_host}.{tld}")
    }
}

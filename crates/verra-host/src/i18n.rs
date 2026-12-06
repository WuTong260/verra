//! Automatic Simplified Chinese / English localization for the macOS host UI.
//!
//! Follows the macOS system language (`NSLocale.preferredLanguages`), with an
//! optional `VERRA_LANG=zh|en` override for testing.

use std::sync::OnceLock;

pub fn is_zh() -> bool {
    static IS_ZH: OnceLock<bool> = OnceLock::new();
    *IS_ZH.get_or_init(detect_zh)
}

pub fn tr(zh: &'static str, en: &'static str) -> &'static str {
    if is_zh() { zh } else { en }
}

fn detect_zh() -> bool {
    if let Ok(override_lang) = std::env::var("VERRA_LANG") {
        let lower = override_lang.trim().to_ascii_lowercase();
        if lower.starts_with("zh") {
            return true;
        }
        if lower.starts_with("en") {
            return false;
        }
    }

    #[cfg(target_os = "macos")]
    {
        use objc2_foundation::NSLocale;
        let langs = NSLocale::preferredLanguages();
        if let Some(first) = langs.firstObject() {
            let code = first.to_string().to_ascii_lowercase();
            return code.starts_with("zh");
        }
    }

    for var in ["LC_ALL", "LC_MESSAGES", "LANG"] {
        if let Ok(val) = std::env::var(var) {
            let lower = val.trim().to_ascii_lowercase();
            if !lower.is_empty() && lower != "c" && lower != "posix" {
                return lower.starts_with("zh");
            }
        }
    }

    false
}

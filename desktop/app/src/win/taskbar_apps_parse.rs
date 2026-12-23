// SPDX-License-Identifier: GPL-3.0-or-later
//! Dependency-free helpers for the taskbar-apps page.
//!
//! Ported from QuickWheel (MIT, see `LICENSES/MIT-QuickWheel.txt`):
//! `src/QuickWheel.Core/TaskbarNameParser.cs` and the pure parts of
//! `src/QuickWheel/Services/WindowActivator.cs`.
//!
//! This file has no `windows` / Qt dependency on purpose. It is included by
//! `win/taskbar_apps.rs` and can also be tested on its own:
//!
//! ```text
//! rustc --edition 2024 --test desktop/app/src/win/taskbar_apps_parse.rs
//! ```

/// The name QuickWheel shows when a taskbar button has no accessible name.
pub const FALLBACK_DISPLAY_NAME: &str = "任务栏应用";

/// What a taskbar button's UI Automation name tells us, with the shell's
/// localized status suffixes removed. Windows 11 appends text such as
/// ` - 1 个运行窗口` and/or `已固定` to the button's name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedTaskbarName {
    /// The app's own name, without the shell's status text.
    pub display_name: String,
    pub is_pinned: bool,
    pub is_running: bool,
    /// The number in a localized "N running windows" suffix, or 0.
    pub window_count: u32,
    /// The accessible name exactly as UI Automation returned it (trimmed).
    pub raw_name: String,
}

/// Pinned markers seen in Windows 11 taskbar UI Automation names. QuickWheel
/// also accepts the Traditional Chinese variants; English is matched
/// case-insensitively.
const PINNED_SUFFIXES: &[&str] = &[
    "已固定到任务栏",
    "已固定到工作列",
    "固定到任务栏",
    "固定到工作列",
    "已固定",
    "已钉选",
    "已釘選",
    "Pinned",
];

/// Units of QuickWheel's "N running windows" suffix. English entries are
/// compared after lowercasing.
const RUNNING_UNITS: &[&str] = &[
    "个运行窗口",
    "個執行中視窗",
    "个运行中的窗口",
    "个正在运行的窗口",
    "running window",
    "running windows",
    "running window(s)",
    "windows running",
    "window running",
    "open window",
    "open windows",
];

/// Characters QuickWheel trims around the status suffixes.
fn trim_name_end(text: &str) -> &str {
    text.trim_end_matches([' ', '\t', '-', '–', '—', '·', ':', '：'])
}

/// Removes a trailing pinned marker, returning the text before it when one
/// matched. `text` is expected to be trimmed at the end.
fn strip_pinned_suffix(text: &str) -> Option<&str> {
    let text = text.trim_end();
    for suffix in PINNED_SUFFIXES {
        let Some(start) = text.len().checked_sub(suffix.len()) else { continue };
        if !text.is_char_boundary(start) {
            continue;
        }
        let tail = &text[start..];
        let matched = if suffix.is_ascii() { tail.eq_ignore_ascii_case(suffix) } else { tail == *suffix };
        if matched {
            return Some(trim_name_end(&text[..start]));
        }
    }
    None
}

/// Removes a trailing `<separator> <count> <running-unit>` suffix, returning
/// the count and the text before it. Separators are the ones QuickWheel
/// accepts (`-`, en/em dash, middle dot, colon and full-width colon).
fn strip_running_suffix(text: &str) -> Option<(u32, &str)> {
    let text = text.trim_end();
    // Try separators from the end so the suffix closest to the end wins.
    for (index, separator) in text.char_indices().rev() {
        if !matches!(separator, '-' | '–' | '—' | '·' | ':' | '：') {
            continue;
        }
        let rest = text[index + separator.len_utf8()..].trim_start();
        let digits = rest.bytes().take_while(u8::is_ascii_digit).count();
        if digits == 0 {
            continue;
        }
        let Ok(count) = rest[..digits].parse::<u32>() else { continue };
        let unit = rest[digits..].trim().to_lowercase();
        if RUNNING_UNITS.contains(&unit.as_str()) {
            return Some((count, trim_name_end(&text[..index])));
        }
    }
    None
}

/// Parses a taskbar button's accessible name as Windows 11 presents it.
///
/// This is a faithful port of `TaskbarNameParser.Parse`. The pinned marker is
/// tried first, then the running-window suffix, then the pinned marker once
/// more (some shell builds put the markers in the other order). If removing
/// the markers leaves nothing, the raw name is kept as the display name.
pub fn parse_taskbar_name(accessible_name: &str) -> ParsedTaskbarName {
    let raw = accessible_name.trim();
    if raw.is_empty() {
        return ParsedTaskbarName {
            display_name: FALLBACK_DISPLAY_NAME.to_owned(),
            is_pinned: false,
            is_running: false,
            window_count: 0,
            raw_name: String::new(),
        };
    }

    let mut work = raw;
    let mut is_pinned = false;
    let mut is_running = false;
    let mut window_count = 0;

    if let Some(rest) = strip_pinned_suffix(work) {
        is_pinned = true;
        work = rest;
    }
    if let Some((count, rest)) = strip_running_suffix(work) {
        is_running = true;
        window_count = count;
        work = rest;
    }
    if !is_pinned {
        if let Some(rest) = strip_pinned_suffix(work) {
            is_pinned = true;
            work = rest;
        }
    }

    let display_name = if work.is_empty() { raw } else { work };
    ParsedTaskbarName {
        display_name: display_name.to_owned(),
        is_pinned,
        is_running,
        window_count,
        raw_name: raw.to_owned(),
    }
}

/// Whether a taskbar `Appid:` value is a filesystem path (or a known-folder
/// path such as `{6D809377-...}\app.exe`) rather than an AppUserModelID.
/// Port of `AppResolver.IsPathStyle`.
pub fn is_path_style_app_id(app_id: &str) -> bool {
    let app_id = app_id.trim();
    if app_id.is_empty() {
        return false;
    }
    if app_id.starts_with(r"\\") {
        return true;
    }
    let bytes = app_id.as_bytes();
    if bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && matches!(bytes[2], b'\\' | b'/')
    {
        return true;
    }
    // QuickWheel: ^\{([0-9A-Fa-f-]+)\}\\(.+)$
    if let Some(rest) = app_id.strip_prefix('{') {
        if let Some((guid, tail)) = rest.split_once('}') {
            let guid_ok = !guid.is_empty() && guid.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-');
            if guid_ok && tail.starts_with('\\') && tail.len() > 1 && !tail[1..].is_empty() {
                return true;
            }
        }
    }
    false
}

/// Letters and digits only, lowercased: QuickWheel's token for comparing a
/// process's executable stem with an app's display name.
pub fn normalize_token(value: &str) -> String {
    value.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
}

/// QuickWheel's `TitleStrongMatch`: the title is the display name, or ends in
/// it after one of the shell's title separators.
pub fn title_strong_match(title: &str, display_name: &str) -> bool {
    let title = title.trim().to_lowercase();
    let display = display_name.trim().to_lowercase();
    if display.is_empty() {
        return false;
    }
    if title == display {
        return true;
    }
    [" - ", " — ", " – ", " | ", " · "].iter().any(|separator| {
        title.strip_suffix(&format!("{separator}{display}")).is_some_and(|before| !before.is_empty())
    })
}

/// Expands `%NAME%` placeholders like Windows' `ExpandEnvironmentStringsW`,
/// leaving unknown or unclosed placeholders untouched. `lookup` is injected so
/// this remains testable without touching the process environment.
pub fn expand_environment_with(text: &str, lookup: impl Fn(&str) -> Option<String>) -> String {
    let mut out = String::with_capacity(text.len());
    let mut index = 0;
    while index < text.len() {
        let rest = &text[index..];
        if let Some(after) = rest.strip_prefix('%') {
            if let Some(end) = after.find('%') {
                let name = &after[..end];
                if !name.is_empty() {
                    if let Some(value) = lookup(name) {
                        out.push_str(&value);
                        index += 1 + end + 1;
                        continue;
                    }
                    // Leave the whole placeholder as written.
                    out.push_str(&rest[..1 + end + 1]);
                    index += 1 + end + 1;
                    continue;
                }
            }
            out.push('%');
            index += 1;
            continue;
        }
        let Some(ch) = rest.chars().next() else { break };
        out.push(ch);
        index += ch.len_utf8();
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parsed(raw: &str) -> (String, bool, bool, u32) {
        let p = parse_taskbar_name(raw);
        (p.display_name, p.is_pinned, p.is_running, p.window_count)
    }

    #[test]
    fn chinese_and_english_status_suffixes_are_removed() {
        assert_eq!(parsed("微信 - 1 个运行窗口 已固定"), ("微信".into(), true, true, 1));
        assert_eq!(parsed("File Explorer 已固定"), ("File Explorer".into(), true, false, 0));
        assert_eq!(parsed("文件资源管理器 - 2 个运行窗口"), ("文件资源管理器".into(), false, true, 2));
        assert_eq!(parsed("Notepad - 3 running windows"), ("Notepad".into(), false, true, 3));
        assert_eq!(parsed("Calculator – 1 open window"), ("Calculator".into(), false, true, 1));
        assert_eq!(parsed("微信 - 1 个运行窗口 已钉选"), ("微信".into(), true, true, 1));
    }

    #[test]
    fn a_pinned_marker_after_the_running_marker_is_also_understood() {
        // Some shells put the markers in the other order; QuickWheel retries.
        assert_eq!(parsed("微信 已固定 - 1 个运行窗口"), ("微信".into(), true, true, 1));
    }

    #[test]
    fn an_empty_name_gets_the_fallback_and_unknown_text_is_kept() {
        assert_eq!(parse_taskbar_name("   ").display_name, FALLBACK_DISPLAY_NAME);
        assert_eq!(parsed("Microsoft Store"), ("Microsoft Store".into(), false, false, 0));
        assert_eq!(parsed("App - title"), ("App - title".into(), false, false, 0));
        assert_eq!(parse_taskbar_name(" 微信 ").raw_name, "微信");
        // Removing a marker must not leave an empty display name.
        assert_eq!(parsed("已固定").0, "已固定");
    }

    #[test]
    fn path_style_app_ids_are_recognised_like_quickwheel() {
        assert!(is_path_style_app_id(r"C:\Windows\notepad.exe"));
        assert!(is_path_style_app_id(r"\\server\share\app.exe"));
        assert!(is_path_style_app_id(r"{6D809377-6AF0-444B-8957-A3773F02200E}\notepad.exe"));
        assert!(!is_path_style_app_id("Microsoft.WindowsNotepad_8wekyb3d8bbwe!App"));
        assert!(!is_path_style_app_id("notepad.exe"));
        assert!(!is_path_style_app_id(""));
        assert!(!is_path_style_app_id(r"{not-a-guid}\x"));
    }

    #[test]
    fn title_and_token_matching_follow_quickwheel() {
        assert!(title_strong_match("微信", "微信"));
        assert!(title_strong_match("新标签页 - Google Chrome", "Google Chrome"));
        assert!(title_strong_match("文档 – 记事本", "记事本"));
        assert!(!title_strong_match("Chrome 扩展程序", "Google Chrome"));
        assert!(!title_strong_match("x", ""));
        assert_eq!(normalize_token("File Explorer (2)"), "fileexplorer2");
        assert_eq!(normalize_token("微信.exe"), "微信exe");
        assert_eq!(normalize_token("  "), "");
    }

    #[test]
    fn environment_placeholders_expand_known_names_only() {
        let lookup = |name: &str| match name {
            "SystemRoot" => Some(r"C:\Windows".to_owned()),
            "EMPTY" => Some(String::new()),
            _ => None,
        };
        assert_eq!(
            expand_environment_with(r"%SystemRoot%\System32\cmd.exe", lookup),
            r"C:\Windows\System32\cmd.exe"
        );
        assert_eq!(expand_environment_with("%MISSING%\\a", lookup), r"%MISSING%\a");
        assert_eq!(expand_environment_with("100%% ready", lookup), "100%% ready");
        assert_eq!(expand_environment_with("C:\\x\\%UNCLOSED", lookup), r"C:\x\%UNCLOSED");
        assert_eq!(expand_environment_with("a%EMPTY%b", lookup), "ab");
    }
}

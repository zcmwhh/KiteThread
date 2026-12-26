// SPDX-License-Identifier: GPL-3.0-or-later
//! Real Shell icons for the taskbar-apps page.
//!
//! The QML tile renders `modelData.icon` as an `Image`, so the Rust side turns
//! an executable path into a `data:image/png;base64,…` URL. The extraction
//! mirrors the icon path the clipboard already uses for excluded apps
//! (`win/clipboard.rs`): `SHGetFileInfoW(SHGFI_ICON | SHGFI_LARGEICON)` yields
//! an `HICON`, `image::encode_hicon_png` writes it as PNG with alpha,
//! and base64 makes it a URL QML can load without a `QQuickImageProvider`.
//!
//! Compatibility / cost:
//! * No cxx-qt type crosses this boundary — only a `String` (already how every
//!   taskbar field reaches QML), so `cxx-qt` stays untouched.
//! * A 32×32 icon encodes to roughly 1–4 KB of PNG. Results are cached per
//!   executable path (case-insensitive) and the cache is cleared when it grows
//!   past [`ICON_CACHE_LIMIT`], so repeated 1.5 s polls do not re-run Shell or
//!   WIC work and memory stays bounded (a few hundred KB at most).
//! * Every failure returns an empty string: the page keeps its fallback glyph
//!   (the first letter tile) exactly as before.
//!
//! Packaged/Store apps expose an AppUserModelID rather than a path, so they are
//! handled in `taskbar_apps::fill_icons`, which maps a running app's AUMID to
//! its process executable and calls [`icon_data_url_for_exe`] with that path.
//! A pinned Store app that is not running still falls back to the glyph.

#![allow(unsafe_code)]

use std::{
    collections::HashMap,
    sync::{Mutex, OnceLock},
};

use windows::{
    Win32::{
        Storage::FileSystem::FILE_FLAGS_AND_ATTRIBUTES,
        UI::{
            Shell::{SHFILEINFOW, SHGFI_ICON, SHGFI_LARGEICON, SHGetFileInfoW},
            WindowsAndMessaging::DestroyIcon,
        },
    },
    core::HSTRING,
};

/// How many executable icons stay cached before the cache is reset. A taskbar
/// has a few dozen buttons at most, so this is generous and still bounded.
const ICON_CACHE_LIMIT: usize = 128;

static ICON_CACHE: OnceLock<Mutex<HashMap<String, String>>> = OnceLock::new();

fn icon_cache() -> &'static Mutex<HashMap<String, String>> {
    ICON_CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn cache_get(key: &str) -> Option<String> {
    icon_cache().lock().unwrap_or_else(|e| e.into_inner()).get(key).cloned()
}

fn cache_put(key: String, value: String) {
    let mut cache = icon_cache().lock().unwrap_or_else(|e| e.into_inner());
    if cache.len() >= ICON_CACHE_LIMIT && !cache.contains_key(&key) {
        cache.clear();
    }
    cache.insert(key, value);
}

/// A `data:image/png;base64,…` URL for an executable's Shell icon, or an empty
/// string when Windows has none or the encoding fails. Results are cached per
/// lowercased path, so callers may invoke this on every refresh.
pub fn icon_data_url_for_exe(path: &str) -> String {
    let path = path.trim();
    if path.is_empty() {
        return String::new();
    }
    let key = path.to_lowercase();
    if let Some(hit) = cache_get(&key) {
        return hit;
    }

    let mut info = SHFILEINFOW::default();
    let wide = HSTRING::from(path);
    // SAFETY: SHGetFileInfoW fills `info`; any HICON it returns is ours and is
    // destroyed below after being encoded.
    let ok = unsafe {
        SHGetFileInfoW(
            &wide,
            FILE_FLAGS_AND_ATTRIBUTES(0),
            Some(&mut info),
            std::mem::size_of::<SHFILEINFOW>() as u32,
            SHGFI_ICON | SHGFI_LARGEICON,
        )
    };
    let icon = if ok == 0 || info.hIcon.is_invalid() {
        String::new()
    } else {
        let encoded = super::super::image::encode_hicon_png(info.hIcon).ok();
        // SAFETY: the HICON came from SHGetFileInfoW with SHGFI_ICON and this
        // call takes ownership of destroying it.
        unsafe {
            let _ = DestroyIcon(info.hIcon);
        }
        encoded
            .filter(|png| !png.is_empty())
            .map(|png| format!("data:image/png;base64,{}", data_encoding::BASE64.encode(&png)))
            .unwrap_or_default()
    };

    cache_put(key, icon.clone());
    icon
}

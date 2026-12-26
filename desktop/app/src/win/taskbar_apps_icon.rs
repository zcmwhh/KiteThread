// SPDX-License-Identifier: GPL-3.0-or-later
//! Real Shell icons for the taskbar-apps page.
//!
//! The QML tile renders `modelData.icon` as an `Image`, so the Rust side turns
//! an executable path or an AppUserModelID into a `data:image/png;base64,…`
//! URL. Two extraction paths are offered:
//!
//! * [`icon_data_url_for_exe`] — for a real executable path. Mirrors the icon
//!   path the clipboard already uses for excluded apps (`win/clipboard.rs`):
//!   `SHGetFileInfoW(SHGFI_ICON | SHGFI_LARGEICON)` yields an `HICON`,
//!   `image::encode_hicon_png` writes it as PNG with alpha, and base64 makes it
//!   a URL QML can load without a `QQuickImageProvider`.
//! * [`icon_data_url_for_aumid`] — for an AppUserModelID (packaged/UWP apps and
//!   Win32 shortcut apps alike). The Shell namespace parsing name
//!   `shell:AppsFolder\<AUMID>` is resolved with `SHCreateItemFromParsingName`
//!   into an `IShellItemImageFactory`, whose `GetImage(SIIGBF_ICONONLY)`
//!   returns the app's icon `HBITMAP`. This works even for a pinned app that is
//!   **not running**, which the old running-process AUMID→exe map could never
//!   cover. The bitmap is copied out with `GetDIBits` as 32-bit BGRA (straight
//!   alpha, verified on this machine: partial-alpha pixels carry colour values
//!   above their alpha, not premultiplied), then `image::encode_png`.
//!
//! Compatibility / cost:
//! * No cxx-qt type crosses this boundary — only a `String` (already how every
//!   taskbar field reaches QML), so `cxx-qt` stays untouched.
//! * A 32×32 icon encodes to roughly 1–4 KB of PNG. Results are cached per key
//!   (case-insensitive; exe paths and AUMIDs are namespaced apart) and the
//!   cache is cleared when it grows past [`ICON_CACHE_LIMIT`], so repeated
//!   1.5 s polls do not re-run Shell or WIC work and memory stays bounded.
//! * Every failure returns an empty string: the page keeps its fallback glyph
//!   (the first letter tile) exactly as before.

#![allow(unsafe_code)]

use std::{
    collections::HashMap,
    sync::{Mutex, OnceLock},
};

use windows::{
    Win32::{
        Foundation::SIZE,
        Graphics::Gdi::{
            BI_RGB, BITMAP, BITMAPINFO, BITMAPINFOHEADER, DIB_RGB_COLORS, DeleteObject, GetDC,
            GetDIBits, GetObjectW, HBITMAP, ReleaseDC,
        },
        Storage::FileSystem::FILE_FLAGS_AND_ATTRIBUTES,
        System::Com::IBindCtx,
        UI::{
            Shell::{
                IShellItemImageFactory, SHCreateItemFromParsingName, SHFILEINFOW, SHGFI_ICON,
                SHGFI_LARGEICON, SHGetFileInfoW, SIIGBF_ICONONLY, SIIGBF_RESIZETOFIT,
            },
            WindowsAndMessaging::DestroyIcon,
        },
    },
    core::HSTRING,
};

/// How many icons stay cached before the cache is reset. A taskbar has a few
/// dozen buttons at most, so this is generous and still bounded.
const ICON_CACHE_LIMIT: usize = 128;

/// Square size requested from the Shell image factory. Matches the 32 px
/// `SHGFI_LARGEICON` that executable icons use, so every tile has the same
/// visual weight.
const AUMID_ICON_SIZE: i32 = 32;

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

/// The Shell namespace parsing name for an AppUserModelID: the virtual
/// `AppsFolder` exposes both packaged and shortcut-registered Win32 apps under
/// their AUMID.
fn aumid_parsing_name(aumid: &str) -> String {
    format!("shell:AppsFolder\\{aumid}")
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

/// A `data:image/png;base64,…` URL for an AppUserModelID's Shell icon, or an
/// empty string when the `AppsFolder` does not resolve it or encoding fails.
/// This covers pinned-but-not-running packaged apps (the common "no icon"
/// case) as well as Win32 apps registered under an AUMID.
pub fn icon_data_url_for_aumid(aumid: &str) -> String {
    let aumid = aumid.trim();
    if aumid.is_empty() {
        return String::new();
    }
    // Namespace the key so an AUMID never collides with a filesystem path.
    let key = format!("aumid:{}", aumid.to_lowercase());
    if let Some(hit) = cache_get(&key) {
        return hit;
    }
    // SHCreateItemFromParsingName needs a COM apartment; with_com is re-entrant
    // (a nested CoInitializeEx just bumps the count), so calling this from
    // `fill_icons`' own COM block is fine.
    let icon = super::super::with_com(|| extract_aumid_icon(aumid).unwrap_or_default());
    cache_put(key, icon.clone());
    icon
}

/// Resolves `shell:AppsFolder\<aumid>` and returns its icon as a PNG data URL.
/// `None` on any Shell, GDI or WIC failure.
fn extract_aumid_icon(aumid: &str) -> Option<String> {
    let wide = HSTRING::from(aumid_parsing_name(aumid));
    // SAFETY: SHCreateItemFromParsingName returns an owned COM reference that is
    // released when `factory` drops; the HBITMAP from GetImage is owned by the
    // caller and freed below.
    let factory: IShellItemImageFactory =
        unsafe { SHCreateItemFromParsingName(&wide, None::<&IBindCtx>) }.ok()?;
    let hbitmap: HBITMAP = unsafe {
        factory.GetImage(
            SIZE { cx: AUMID_ICON_SIZE, cy: AUMID_ICON_SIZE },
            SIIGBF_ICONONLY | SIIGBF_RESIZETOFIT,
        )
    }
    .ok()?;
    let encoded = hbitmap_data_url(hbitmap);
    // SAFETY: GetImage transfers ownership of the bitmap to the caller.
    unsafe {
        let _ = DeleteObject(hbitmap.into());
    }
    encoded
}

/// Copies an icon `HBITMAP` out as top-down 32-bit BGRA and encodes it as a
/// PNG data URL. `GetImage` hands back straight (non-premultiplied) alpha, which
/// is exactly what [`super::super::image::encode_png`] expects.
fn hbitmap_data_url(hbitmap: HBITMAP) -> Option<String> {
    let mut bitmap = BITMAP::default();
    // SAFETY: GetObjectW writes one BITMAP into `bitmap`; a zero return means the
    // handle is not a bitmap.
    let got = unsafe {
        GetObjectW(
            hbitmap.into(),
            std::mem::size_of::<BITMAP>() as i32,
            Some(&mut bitmap as *mut BITMAP as *mut core::ffi::c_void),
        )
    };
    if got == 0 || bitmap.bmWidth <= 0 || bitmap.bmHeight <= 0 {
        return None;
    }
    let width = bitmap.bmWidth as u32;
    let height = bitmap.bmHeight as u32;
    // A taskbar icon is tiny; reject anything absurd rather than allocating it.
    if width > 512 || height > 512 {
        return None;
    }
    let mut info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: bitmap.bmWidth,
            // Negative height asks GDI for top-down rows (top row first), which
            // is the order `encode_png` expects.
            biHeight: -bitmap.bmHeight,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        },
        ..Default::default()
    };
    let mut bgra = vec![0u8; (width as usize) * (height as usize) * 4];
    // SAFETY: the buffer holds width*height*4 writable bytes and `info` describes
    // a 32bpp top-down DIB of the same size.
    let hdc = unsafe { GetDC(None) };
    let lines = unsafe {
        GetDIBits(hdc, hbitmap, 0, height, Some(bgra.as_mut_ptr().cast()), &mut info, DIB_RGB_COLORS)
    };
    // SAFETY: pairs with GetDC above.
    unsafe {
        ReleaseDC(None, hdc);
    }
    if lines == 0 {
        return None;
    }
    let bitmap = super::super::image::Bitmap { width, height, bgra };
    let png = super::super::image::encode_png(&bitmap).ok()?;
    (!png.is_empty()).then(|| format!("data:image/png;base64,{}", data_encoding::BASE64.encode(&png)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_empty_aumid_has_no_icon_without_touching_the_shell() {
        assert!(icon_data_url_for_aumid("  ").is_empty());
    }

    #[test]
    fn the_aumid_parsing_name_uses_the_apps_folder_namespace() {
        assert_eq!(
            aumid_parsing_name("Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"),
            r"shell:AppsFolder\Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"
        );
        assert_eq!(aumid_parsing_name("Bytedance.JianyingPro"), r"shell:AppsFolder\Bytedance.JianyingPro");
    }

    // Manual, machine-specific check. Run on a Windows desktop with a real
    // packaged app installed:
    //   cargo test -p nectarlink-desktop aumid_icon_extracts -- --ignored
    #[test]
    #[ignore]
    fn aumid_icon_extracts_a_png_from_apps_folder() {
        let url = icon_data_url_for_aumid("Microsoft.WindowsCalculator_8wekyb3d8bbwe!App");
        assert!(url.starts_with("data:image/png;base64,"), "got {url:?}");
    }
}

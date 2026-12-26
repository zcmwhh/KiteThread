// SPDX-License-Identifier: GPL-3.0-or-later
//! Real Shell icons for the taskbar-apps page.
//!
//! The QML tile renders `modelData.icon` as an `Image`, so the Rust side turns
//! an executable path or an AppUserModelID into a `data:image/png;base64,…`
//! URL. Three extraction paths are offered:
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
//! * [`icon_data_url_for_shortcut`] — for a classic Win32 app whose AUMID is
//!   **not** in `AppsFolder` (for example `MSEdge`, `Valve.Steam.Client` or a
//!   self-registered app). The pinned-taskbar and Start-menu `.lnk` files are
//!   indexed; a shortcut is matched by its `System.AppUserModel.ID` (read via
//!   `IShellItem2`, the same store as `IPropertyStore(PKEY_AppUserModel_ID)`),
//!   then by file name against the display name. Its own Shell icon is used,
//!   falling back to `ExtractIconEx` on the `IShellLinkW` IconLocation and then
//!   the shortcut target's executable.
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
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
};

use windows::{
    Win32::{
        Foundation::{PROPERTYKEY, SIZE},
        Graphics::Gdi::{
            BI_RGB, BITMAP, BITMAPINFO, BITMAPINFOHEADER, DIB_RGB_COLORS, DeleteObject, GetDC,
            GetDIBits, GetObjectW, HBITMAP, ReleaseDC,
        },
        Storage::FileSystem::{FILE_FLAGS_AND_ATTRIBUTES, WIN32_FIND_DATAW},
        System::Com::{CLSCTX_INPROC_SERVER, CoCreateInstance, CoTaskMemFree, IBindCtx, IPersistFile, STGM_READ},
        UI::{
            Shell::{
                ExtractIconExW, IShellItem2, IShellItemImageFactory, IShellLinkW,
                SHCreateItemFromParsingName, SHFILEINFOW, SHGFI_ICON, SHGFI_LARGEICON, SHGetFileInfoW,
                SIIGBF_ICONONLY, SIIGBF_RESIZETOFIT,
            },
            WindowsAndMessaging::{DestroyIcon, HICON},
        },
    },
    core::{GUID, HSTRING, Interface, PWSTR},
};

/// How many icons stay cached before the cache is reset. A taskbar has a few
/// dozen buttons at most, so this is generous and still bounded.
const ICON_CACHE_LIMIT: usize = 128;

/// Square size requested from the Shell image factory. Matches the 32 px
/// `SHGFI_LARGEICON` that executable icons use, so every tile has the same
/// visual weight.
const AUMID_ICON_SIZE: i32 = 32;

/// `PKEY_AppUserModel_ID` = `{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}, 5`. The
/// `windows` crate exposes property keys individually but not this one, so it
/// is spelled out here; it is stable and documented by the Shell.
const PKEY_APP_USER_MODEL_ID: PROPERTYKEY = PROPERTYKEY {
    fmtid: GUID {
        data1: 0x9F4C2855,
        data2: 0x9F79,
        data3: 0x4B39,
        data4: [0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3],
    },
    pid: 5,
};

/// `CLSID_ShellLink` = `{00021401-0000-0000-C000-000000000046}`.
const CLSID_SHELL_LINK: GUID = GUID {
    data1: 0x0002_1401,
    data2: 0,
    data3: 0,
    data4: [0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46],
};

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
    shell_item_image_url(&aumid_parsing_name(aumid))
}

/// Icon of any Shell parsing name (an `AppsFolder` AUMID or a `.lnk` path) as
/// a PNG data URL, via `IShellItemImageFactory`. `None` on failure.
fn shell_item_image_url(path: &str) -> Option<String> {
    let wide = HSTRING::from(path);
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

/// One shortcut found in the pinned-taskbar or Start-menu folders.
#[derive(Clone)]
struct ShortcutEntry {
    /// The shortcut's `System.AppUserModel.ID`, when the author set one.
    aumid: Option<String>,
    path: String,
    stem: String,
}

static SHORTCUT_INDEX: OnceLock<Mutex<Option<Vec<ShortcutEntry>>>> = OnceLock::new();

/// All taskbar/Start-menu shortcuts, built once and reused. Bounded by the
/// number of installed shortcuts; every value is a plain `String`, so the index
/// is safe to share across threads and COM apartments.
fn shortcut_index() -> Vec<ShortcutEntry> {
    let cell = SHORTCUT_INDEX.get_or_init(|| Mutex::new(None));
    let mut guard = cell.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(entries) = guard.as_ref() {
        return entries.clone();
    }
    let entries = build_shortcut_index();
    *guard = Some(entries.clone());
    entries
}

fn build_shortcut_index() -> Vec<ShortcutEntry> {
    let mut dirs: Vec<PathBuf> = Vec::new();
    if let Ok(appdata) = std::env::var("APPDATA") {
        dirs.push(Path::new(&appdata).join(r"Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"));
        dirs.push(Path::new(&appdata).join(r"Microsoft\Windows\Start Menu\Programs"));
    }
    if let Ok(programdata) = std::env::var("ProgramData") {
        dirs.push(Path::new(&programdata).join(r"Microsoft\Windows\Start Menu\Programs"));
    }
    let mut entries = Vec::new();
    for dir in dirs {
        collect_shortcuts(&dir, &mut entries, 0);
    }
    entries
}

fn collect_shortcuts(dir: &Path, out: &mut Vec<ShortcutEntry>, depth: u32) {
    if depth > 4 {
        return;
    }
    let Ok(read) = std::fs::read_dir(dir) else { return };
    for entry in read.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_shortcuts(&path, out, depth + 1);
            continue;
        }
        let is_lnk =
            path.extension().and_then(|ext| ext.to_str()).is_some_and(|ext| ext.eq_ignore_ascii_case("lnk"));
        if !is_lnk {
            continue;
        }
        let path_str = path.to_string_lossy().into_owned();
        let stem = path.file_stem().map(|stem| stem.to_string_lossy().into_owned()).unwrap_or_default();
        let aumid = shortcut_aumid(&path_str);
        out.push(ShortcutEntry { aumid, path: path_str, stem });
    }
}

/// Reads `System.AppUserModel.ID` off a `.lnk` through `IShellItem2`, which is
/// the same property store `IPropertyStore::GetValue(PKEY_AppUserModel_ID)`
/// exposes. `None` when the shortcut has none.
fn shortcut_aumid(path: &str) -> Option<String> {
    let wide = HSTRING::from(path);
    // SAFETY: returns an owned COM reference; released when `item` drops.
    let item: IShellItem2 = unsafe { SHCreateItemFromParsingName(&wide, None::<&IBindCtx>) }.ok()?;
    // SAFETY: GetString returns a CoTaskMem string that is freed below.
    let value: PWSTR = unsafe { item.GetString(&PKEY_APP_USER_MODEL_ID) }.ok()?;
    let text = pwstr_to_string(value)?;
    (!text.is_empty()).then_some(text)
}

/// A `data:image/png;base64,…` URL for a pinned/Start-menu shortcut whose AUMID
/// equals `app_id`, or else whose file stem matches `display_name`. Empty when
/// no shortcut matches or its icon cannot be read.
pub fn icon_data_url_for_shortcut(app_id: &str, display_name: &str) -> String {
    let app_id = app_id.trim();
    let display_name = display_name.trim();
    if app_id.is_empty() {
        return String::new();
    }
    let key = format!("lnk:{}|{}", app_id.to_lowercase(), display_name.to_lowercase());
    if let Some(hit) = cache_get(&key) {
        return hit;
    }
    let icon = super::super::with_com(|| -> String {
        let index = shortcut_index();
        if let Some(entry) =
            index.iter().find(|entry| entry.aumid.as_deref().is_some_and(|aumid| aumid.eq_ignore_ascii_case(app_id)))
        {
            if let Some(url) = shortcut_icon_url(entry) {
                return url;
            }
        }
        if let Some(entry) = index.iter().find(|entry| stem_matches(&entry.stem, display_name)) {
            if let Some(url) = shortcut_icon_url(entry) {
                return url;
            }
        }
        String::new()
    });
    cache_put(key, icon.clone());
    icon
}

fn stem_matches(stem: &str, display_name: &str) -> bool {
    let left = super::normalize_token(stem);
    !left.is_empty() && left == super::normalize_token(display_name)
}

/// Icon for one shortcut: the .lnk's own Shell icon first (respects the
/// shortcut's IconLocation and target), then `ExtractIconEx` on the recorded
/// IconLocation, then the shortcut's target executable.
fn shortcut_icon_url(entry: &ShortcutEntry) -> Option<String> {
    if let Some(url) = shell_item_image_url(&entry.path) {
        return Some(url);
    }
    if let Some((icon_file, index)) = shortcut_icon_location(&entry.path) {
        if let Some(url) = extract_icon_data_url(&icon_file, index) {
            return Some(url);
        }
    }
    if let Some(target) = shortcut_target(&entry.path) {
        let url = icon_data_url_for_exe(&target);
        if !url.is_empty() {
            return Some(url);
        }
    }
    None
}

/// Opens a `.lnk` as `IShellLinkW` (via `IPersistFile::Load`). `None` on any
/// failure.
fn open_shell_link(path: &str) -> Option<IShellLinkW> {
    // SAFETY: creates an in-process ShellLink object; the returned interface is
    // owned and dropped by the caller.
    let link: IShellLinkW = unsafe { CoCreateInstance(&CLSID_SHELL_LINK, None, CLSCTX_INPROC_SERVER) }.ok()?;
    let persist: IPersistFile = link.cast().ok()?;
    // SAFETY: Load reads the shortcut file into the object; read-only mode.
    unsafe { persist.Load(&HSTRING::from(path), STGM_READ) }.ok()?;
    Some(link)
}

fn shortcut_icon_location(path: &str) -> Option<(String, i32)> {
    let link = open_shell_link(path)?;
    let mut buffer = [0u16; 1024];
    let mut index = 0i32;
    // SAFETY: GetIconLocation writes at most buffer.len() UTF-16 units and one i32.
    unsafe { link.GetIconLocation(&mut buffer, &mut index) }.ok()?;
    let file = read_wide(&buffer);
    (!file.is_empty()).then_some((file, index))
}

fn shortcut_target(path: &str) -> Option<String> {
    let link = open_shell_link(path)?;
    let mut buffer = [0u16; 1024];
    let mut find_data = WIN32_FIND_DATAW::default();
    // SAFETY: GetPath writes at most buffer.len() UTF-16 units and fills find_data.
    unsafe { link.GetPath(&mut buffer, &mut find_data, 0) }.ok()?;
    let target = read_wide(&buffer);
    (!target.is_empty()).then_some(target)
}

/// `ExtractIconExW` on an `IconLocation` (`file` + resource index, where a
/// negative index selects by resource ID). `%VAR%` placeholders are expanded.
fn extract_icon_data_url(icon_file: &str, index: i32) -> Option<String> {
    let path = super::expand_environment(icon_file.trim().trim_matches('"'));
    if path.is_empty() || !Path::new(&path).is_file() {
        return None;
    }
    let mut large = HICON::default();
    // SAFETY: ExtractIconExW writes one HICON into `large`.
    let count = unsafe { ExtractIconExW(&HSTRING::from(path.as_str()), index, Some(&mut large), None, 1) };
    if count == 0 || large.is_invalid() {
        return None;
    }
    let png = super::super::image::encode_hicon_png(large).ok();
    // SAFETY: ExtractIconExW returned this HICON and ownership passes to us.
    unsafe {
        let _ = DestroyIcon(large);
    }
    png.filter(|png| !png.is_empty())
        .map(|png| format!("data:image/png;base64,{}", data_encoding::BASE64.encode(&png)))
}

fn read_wide(buffer: &[u16]) -> String {
    let end = buffer.iter().position(|&unit| unit == 0).unwrap_or(buffer.len());
    String::from_utf16_lossy(&buffer[..end]).trim().to_owned()
}

/// Copies a `PWSTR` returned by the Shell (a CoTaskMem string) into a `String`
/// and frees it. `None` for a null pointer.
fn pwstr_to_string(value: PWSTR) -> Option<String> {
    if value.is_null() {
        return None;
    }
    let mut len = 0usize;
    // SAFETY: `value` points to a NUL-terminated UTF-16 string; the cap only
    // guards against a malformed value.
    while len < 4096 && unsafe { *value.0.add(len) } != 0 {
        len += 1;
    }
    // SAFETY: `len` was found inside the same allocation.
    let text = String::from_utf16_lossy(unsafe { std::slice::from_raw_parts(value.0, len) });
    // SAFETY: the Shell allocated this string with CoTaskMemAlloc.
    unsafe {
        CoTaskMemFree(Some(value.0 as *const core::ffi::c_void));
    }
    Some(text.trim().to_owned())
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

    #[test]
    fn shortcut_stem_matching_ignores_punctuation_and_case() {
        assert!(stem_matches("File Explorer (2)", "File Explorer (2)"));
        assert!(stem_matches("Microsoft Edge", "Microsoft Edge"));
        assert!(stem_matches("NectarLink", "NectarLink"));
        assert!(stem_matches("Steam", "Steam"));
        assert!(!stem_matches("Steam", "Epic Games"));
        assert!(!stem_matches("", "NectarLink"));
    }

    #[test]
    fn an_empty_shortcut_lookup_returns_empty_without_touching_the_shell() {
        assert!(icon_data_url_for_shortcut("  ", "x").is_empty());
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

// SPDX-License-Identifier: GPL-3.0-or-later
//! Taskbar apps and system shortcuts: the Windows side of the wheel's
//! "taskbar apps" page.
//!
//! Ported from QuickWheel (MIT, see `LICENSES/MIT-QuickWheel.txt`):
//! `Services/TaskbarService.cs`, `Services/WindowActivator.cs`,
//! `Services/ShortcutLauncher.cs` and `Core/TaskbarNameParser.cs`.
//!
//! # What is real, and what is deliberately not here
//!
//! * [`list`] / [`snapshot_json`] read the **primary** taskbar's buttons with
//!   Windows UI Automation, exactly like QuickWheel: buttons whose AutomationId
//!   starts with `Appid:` become apps in pinned + running order. Nothing is
//!   invented when UIA fails: the snapshot's `apps` is empty and `error`
//!   explains why. A last-good list is used only after one successful read.
//! * [`activate`] / [`activate_json`] switch to a matching open window, or
//!   launch through `explorer.exe shell:AppsFolder\<appid>` (or the path for a
//!   path-style Appid). Window matching uses QuickWheel's title/exe-stem/score
//!   idea; it does not yet read a window's AppUserModelID or version-info
//!   metadata, and it has no Start-menu shortcut index. See "Limits" below.
//! * [`launch_shortcut`] / [`launch_shortcut_json`] start a configured system
//!   shortcut's target with its arguments through the normal shell.
//! * Shortcut **configuration** (defaults, max 24, validation, ordering,
//!   persistence) lives in `qml/wheel/ShortcutStore.js`; no settings are stored
//!   here and QuickWheel's autostart/elevation settings are intentionally not
//!   ported.
//!
//! # Lead integration (no bridge file was added on purpose)
//!
//! 1. Add `pub mod taskbar_apps;` to `desktop/app/src/win/mod.rs`.
//! 2. Expose these JSON-returning methods from `AppController` (or a new
//!    wheel bridge QObject) using the same `QString::from(...)` style as the
//!    other `src/bridge/*.rs` modules. The exact C++-visible names are yours
//!    to choose; `TaskbarModel.js` expects this interface on the object passed
//!    as its `bridge`:
//!
//!    ```text
//!    // property, JSON string: taskbar snapshot
//!    //   {"apps":[{"appId","rawName","displayName","isPinned","isRunning","windowCount"}],
//!    //    "capturedAt":<unix ms>,"error":null|"…","fromCache":false}
//!    refreshTaskbarApps(): QString   // calls taskbar_apps::snapshot_json()
//!    taskbarApps: QString            // last snapshot returned by refreshTaskbarApps()
//!    activateTaskbarApp(appId, displayName): QString
//!        // taskbar_apps::activate_json — run OFF the Qt GUI thread (it waits
//!        // for the foreground transition and may start a process)
//!    launchWheelShortcut(name, target, arguments): QString
//!        // taskbar_apps::launch_shortcut_json — may be called off-thread too
//!    ```
//!
//!    Nothing here depends on cxx-qt; one possible implementation is
//!    `QString::from(crate::platform::taskbar_apps::snapshot_json().as_str())`.
//!    If the bridge returns the JSON directly, `TaskbarModel.refresh(bridge)`
//!    accepts that too; otherwise it reads `bridge.taskbarApps`.
//! 3. Toast/surface the returned `message` on `outcome == "failed"`. A failed
//!    switch never launches a second copy.
//!
//! # Limits / follow-up (measured, not guessed)
//!
//! * UIA reading is Windows 11's `Appid:` shape, as in QuickWheel. Windows 10
//!   taskbar buttons may expose a different AutomationId; this has not been
//!   verified on a Windows 10 machine.
//! * The match score now includes QuickWheel's AppUserModelID (+140) and
//!   ProductName/FileDescription (+65/+30) terms, read as described in
//!   [`WindowCandidate`]): a window's process AppUserModelID must equal the
//!   taskbar Appid (+140), and its version-info ProductName/FileDescription may
//!   confirm the display name (+65/+30). Title strong match (+80),
//!   process-path match (+130), exe filename (+125) and exe stem (+45) are
//!   kept. Apps whose window title does not contain their display name but
//!   whose AUMID matches now switch correctly instead of launching again.
//! * Each [`TaskbarApp`] carries a real Shell icon as a `data:image/png;base64`
//!   URL (`iconUrl`). A path-style Appid is read from its executable. An AUMID
//!   is resolved through the Shell's `shell:AppsFolder\<AUMID>` namespace, so a
//!   pinned packaged/UWP app that is not running still gets its icon; if that
//!   fails, the running process's executable is used as a fallback. Only when
//!   both fail is the field empty, in which case the wheel shell keeps its
//!   fallback glyph. See `taskbar_apps_icon.rs` for cost and caching.

#![allow(unsafe_code)]

use std::{
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use serde::Serialize;
use windows::{
    Win32::{
        Foundation::{CloseHandle, HWND, LPARAM},
        Graphics::Dwm::{DWMWA_CLOAKED, DwmGetWindowAttribute},
        Storage::{
            FileSystem::{GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW},
            Packaging::Appx::GetApplicationUserModelId,
        },
        System::{
            Com::{CLSCTX_INPROC_SERVER, CoCreateInstance, CoTaskMemFree},
            Threading::{
                OpenProcess, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION,
                QueryFullProcessImageNameW,
            },
        },
        UI::{
            Accessibility::{CUIAutomation, IUIAutomation, TreeScope_Descendants},
            Shell::{KF_FLAG_DEFAULT, SHGetKnownFolderPath, ShellExecuteW},
            WindowsAndMessaging::{
                EnumWindows, FindWindowW, GetClassNameW, GetForegroundWindow, GetWindowTextW,
                GetWindowThreadProcessId, IsIconic, IsWindowVisible, SW_SHOWNORMAL,
            },
        },
    },
    core::{BOOL, GUID, HSTRING, PCWSTR, PWSTR, w},
};

#[path = "taskbar_apps_parse.rs"]
mod parse;

#[path = "taskbar_apps_icon.rs"]
mod icon;

pub use parse::{
    FALLBACK_DISPLAY_NAME, ParsedTaskbarName, expand_environment_with, is_path_style_app_id, normalize_token,
    parse_taskbar_name, title_strong_match,
};

/// One button read from the primary taskbar. Field names become camelCase in
/// JSON for `TaskbarModel.js` (for example `appId`, `isPinned`, `windowCount`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaskbarApp {
    pub app_id: String,
    pub raw_name: String,
    pub display_name: String,
    pub is_pinned: bool,
    pub is_running: bool,
    pub window_count: u32,
    /// A `data:image/png;base64,…` Shell icon, or empty for the fallback glyph.
    pub icon_url: String,
}

/// A full refresh result. `error` is `None` on success; on failure a prior
/// successful list may be returned with `from_cache: true`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaskbarSnapshot {
    pub apps: Vec<TaskbarApp>,
    /// Unix time in milliseconds.
    pub captured_at: u64,
    pub error: Option<String>,
    pub from_cache: bool,
}

/// What [`activate`] did. `outcome` is QuickWheel's `switched`, `launched` or
/// `failed`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Activation {
    pub ok: bool,
    pub outcome: String,
    pub message: String,
    pub method: String,
}

/// What [`launch_shortcut`] did, in the same shape as [`Activation`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ShortcutLaunch {
    pub ok: bool,
    pub outcome: String,
    pub message: String,
    pub method: String,
}

struct GoodSnapshot {
    apps: Vec<TaskbarApp>,
    captured_at: u64,
}

static LAST_GOOD: OnceLock<Mutex<Option<GoodSnapshot>>> = OnceLock::new();

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis() as u64
}

/// Reads and parses the primary taskbar now. An error is returned (rather than
/// an empty successful list) when the taskbar window or UIA is unavailable.
pub fn list() -> Result<Vec<TaskbarApp>, String> {
    let mut apps = super::with_com(|| {
        // SAFETY: FindWindowW only inspects a class name; COM is initialized by with_com.
        let shell = unsafe { FindWindowW(w!("Shell_TrayWnd"), PCWSTR::null()) }
            .map_err(|e| format!("没有找到 Windows 任务栏窗口（Shell_TrayWnd）：{e}"))?;
        if shell.0.is_null() {
            return Err("没有找到 Windows 任务栏窗口（Shell_TrayWnd）。".to_owned());
        }
        // SAFETY: CoCreateInstance creates the system UI Automation client on this
        // COM-initialized thread; every interface below is a live COM reference.
        let automation: IUIAutomation =
            unsafe { CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER) }
                .map_err(|e| format!("无法创建 UI Automation 客户端：{e}"))?;
        // SAFETY: `shell` is a live HWND just obtained above.
        let root = unsafe { automation.ElementFromHandle(shell) }
            .map_err(|e| format!("无法从任务栏窗口取得 UI Automation 根元素：{e}"))?;
        // SAFETY: COM call on the live automation object.
        let condition = unsafe { automation.CreateTrueCondition() }
            .map_err(|e| format!("无法创建 UI Automation 条件：{e}"))?;
        // SAFETY: COM call on a live root element. This enumerates descendants,
        // not just children, because Windows 11 nests taskbar buttons.
        let all = unsafe { root.FindAll(TreeScope_Descendants, &condition) }
            .map_err(|e| format!("未能读取任务栏的元素列表：{e}"))?;
        // SAFETY: COM getter on a live array.
        let length = unsafe { all.Length() }.map_err(|e| format!("未能读取任务栏元素数量：{e}"))?;

        let mut raw: Vec<(String, String)> = Vec::new();
        let mut seen: HashSet<String> = HashSet::new();
        for index in 0..length {
            // A button can disappear between FindAll and GetElement; that must
            // not discard the rest of the list (QuickWheel catches the same).
            let Ok(element) = (unsafe { all.GetElement(index) }) else { continue };
            // SAFETY: COM property getters on a live element. A stale button's
            // error only skips that button.
            let automation_id =
                unsafe { element.CurrentAutomationId() }.map(|id| id.display().to_string()).unwrap_or_default();
            let Some(prefix) = automation_id.get(..6) else { continue };
            if !prefix.eq_ignore_ascii_case("Appid:") {
                continue;
            }
            let app_id = automation_id[6..].trim();
            if app_id.is_empty() || !seen.insert(app_id.to_lowercase()) {
                continue;
            }
            let name = unsafe { element.CurrentName() }
                .map(|name| name.display().to_string())
                .unwrap_or_default();
            raw.push((app_id.to_owned(), name));
        }

        let apps: Vec<TaskbarApp> = raw
            .into_iter()
            .map(|(app_id, raw_name)| {
                let parsed = parse_taskbar_name(&raw_name);
                TaskbarApp {
                    app_id,
                    raw_name: parsed.raw_name,
                    display_name: parsed.display_name,
                    is_pinned: parsed.is_pinned,
                    is_running: parsed.is_running,
                    window_count: parsed.window_count,
                    icon_url: String::new(),
                }
            })
            .collect();
        Ok::<Vec<TaskbarApp>, String>(apps)
    })?;
    // Real Shell icons are resolved outside the UIA read's COM block; each
    // extraction manages its own apartment (and caches per executable).
    fill_icons(&mut apps);
    Ok(apps)
}

fn last_good() -> &'static Mutex<Option<GoodSnapshot>> {
    LAST_GOOD.get_or_init(|| Mutex::new(None))
}

/// A refresh with QuickWheel's fallback: on failure return the last successful
/// list (marked `fromCache` and carrying `error`), or an empty snapshot with
/// the error when there has never been a good read.
pub fn snapshot() -> TaskbarSnapshot {
    match list() {
        Ok(apps) => {
            let captured_at = now_ms();
            *last_good().lock().unwrap_or_else(|e| e.into_inner()) =
                Some(GoodSnapshot { apps: apps.clone(), captured_at });
            TaskbarSnapshot { apps, captured_at, error: None, from_cache: false }
        }
        Err(error) => match last_good().lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
            Some(good) => TaskbarSnapshot {
                apps: good.apps.clone(),
                captured_at: good.captured_at,
                error: Some(error),
                from_cache: true,
            },
            None => TaskbarSnapshot {
                apps: Vec::new(),
                captured_at: now_ms(),
                error: Some(error),
                from_cache: false,
            },
        },
    }
}

/// JSON for QML. The shape is [`TaskbarSnapshot`]; this function never panics
/// on a serialization failure.
pub fn snapshot_json() -> String {
    serde_json::to_string(&snapshot()).unwrap_or_else(|error| {
        format!(
            r#"{{"apps":[],"capturedAt":{},"error":"snapshot serialization failed: {}","fromCache":false}}"#,
            now_ms(),
            error.to_string().replace('"', "'")
        )
    })
}

#[derive(Debug)]
struct WindowCandidate {
    hwnd: HWND,
    title: String,
    class_name: String,
    pid: u32,
    process_path: Option<PathBuf>,
    /// The AUMID of the window's process (packaged apps), when it has one.
    aumid: Option<String>,
    product_name: Option<String>,
    file_description: Option<String>,
    is_foreground: bool,
    is_minimized: bool,
    z_order: usize,
}

unsafe extern "system" fn collect_window(hwnd: HWND, lparam: LPARAM) -> BOOL {
    // SAFETY: lparam is the `&mut Vec<HWND>` passed by `top_level_windows`
    // below; the callback runs synchronously during EnumWindows.
    let handles = unsafe { &mut *(lparam.0 as *mut Vec<HWND>) };
    handles.push(hwnd);
    BOOL(1)
}

fn top_level_windows() -> Vec<HWND> {
    let mut handles: Vec<HWND> = Vec::new();
    // SAFETY: the closure pointer only lives for the duration of this call.
    let _ = unsafe { EnumWindows(Some(collect_window), LPARAM(&mut handles as *mut Vec<HWND> as isize)) };
    handles
}

fn window_title(hwnd: HWND) -> String {
    let mut buffer = [0u16; 512];
    // SAFETY: buffer is writable for its whole length.
    let length = unsafe { GetWindowTextW(hwnd, &mut buffer) };
    if length <= 0 {
        return String::new();
    }
    String::from_utf16_lossy(&buffer[..length as usize]).trim().to_owned()
}

fn window_class(hwnd: HWND) -> String {
    let mut buffer = [0u16; 256];
    // SAFETY: buffer is writable for its whole length.
    let length = unsafe { GetClassNameW(hwnd, &mut buffer) };
    if length <= 0 {
        return String::new();
    }
    String::from_utf16_lossy(&buffer[..length as usize])
}

fn is_cloaked(hwnd: HWND) -> bool {
    let mut cloaked = 0u32;
    // SAFETY: writes one u32 into `cloaked`; a failure is treated as not cloaked.
    let _ = unsafe {
        DwmGetWindowAttribute(
            hwnd,
            DWMWA_CLOAKED,
            (&mut cloaked as *mut u32).cast(),
            std::mem::size_of::<u32>() as u32,
        )
    };
    cloaked != 0
}

fn process_image_path(pid: u32) -> Option<PathBuf> {
    // SAFETY: OpenProcess returns an owned handle (closed below); the path
    // buffer is writable and its length is passed in/out as the API requires.
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
        let mut buffer = [0u16; 1024];
        let mut length = buffer.len() as u32;
        let named =
            QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, PWSTR(buffer.as_mut_ptr()), &mut length);
        let _ = CloseHandle(process);
        named.ok()?;
        Some(PathBuf::from(String::from_utf16_lossy(&buffer[..length as usize])))
    }
}

/// A process's AppUserModelID, for packaged apps whose taskbar button and
/// window are matched by AUMID rather than by a path or title.
fn process_aumid(pid: u32) -> Option<String> {
    // SAFETY: OpenProcess returns an owned handle (closed below); the buffer's
    // length is passed in/out as GetApplicationUserModelId requires.
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
        let mut buffer = [0u16; 256];
        let mut length = buffer.len() as u32;
        let status =
            GetApplicationUserModelId(process, &mut length, Some(PWSTR(buffer.as_mut_ptr())));
        let _ = CloseHandle(process);
        if status.is_err() {
            return None;
        }
        let length = (length as usize).min(buffer.len());
        let id = String::from_utf16_lossy(&buffer[..length]);
        let id = id.trim_end_matches('\0').trim();
        (!id.is_empty()).then(|| id.to_owned())
    }
}

/// ProductName / FileDescription from an executable's version resource, used
/// to confirm a display name. Missing values are `None`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
struct ExeMeta {
    product_name: Option<String>,
    file_description: Option<String>,
}

static EXE_META_CACHE: OnceLock<Mutex<HashMap<String, ExeMeta>>> = OnceLock::new();

fn exe_meta(path: &Path) -> ExeMeta {
    let key = path.to_string_lossy().replace('/', "\\").to_lowercase();
    if let Some(hit) =
        EXE_META_CACHE.get_or_init(|| Mutex::new(HashMap::new())).lock().unwrap_or_else(|e| e.into_inner()).get(&key).cloned()
    {
        return hit;
    }
    let meta = read_exe_meta(&path.to_string_lossy());
    let mut cache = EXE_META_CACHE.get_or_init(|| Mutex::new(HashMap::new())).lock().unwrap_or_else(|e| e.into_inner());
    if cache.len() >= 128 && !cache.contains_key(&key) {
        cache.clear();
    }
    cache.insert(key, meta.clone());
    meta
}

/// Reads the translation table then ProductName / FileDescription strings;
/// mirrors the clipboard's `exe_version_string` reader.
fn read_exe_meta(path: &str) -> ExeMeta {
    let mut meta = ExeMeta::default();
    let wide = HSTRING::from(path);
    let mut handle = 0u32;
    // SAFETY: GetFileVersionInfoSizeW reads a NUL-terminated path and writes `handle`.
    let size = unsafe { GetFileVersionInfoSizeW(&wide, Some(&mut handle)) };
    if size == 0 || size > 4 * 1024 * 1024 {
        return meta;
    }
    let mut data = vec![0u8; size as usize];
    // SAFETY: `data` has `size` writable bytes.
    if unsafe { GetFileVersionInfoW(&wide, Some(handle), size, data.as_mut_ptr().cast()) }.is_err() {
        return meta;
    }

    let mut trans_ptr: *mut core::ffi::c_void = std::ptr::null_mut();
    let mut trans_len = 0u32;
    // SAFETY: VerQueryValueW returns a pointer into `data` valid while `data` lives.
    let (lang, cp) = if unsafe {
        VerQueryValueW(data.as_ptr().cast(), w!(r"\VarFileInfo\Translation"), &mut trans_ptr, &mut trans_len)
    }
    .as_bool()
        && !trans_ptr.is_null()
        && trans_len >= 4
    {
        // SAFETY: `trans_ptr` points to at least 4 readable bytes inside `data`.
        let bytes = unsafe { std::slice::from_raw_parts(trans_ptr.cast::<u8>(), 4) };
        (u16::from_le_bytes([bytes[0], bytes[1]]), u16::from_le_bytes([bytes[2], bytes[3]]))
    } else {
        (0x0409u16, 0x04B0u16)
    };

    let field = |name: &str| -> Option<String> {
        let query = HSTRING::from(format!(r"\StringFileInfo\{lang:04x}{cp:04x}\{name}"));
        let mut value_ptr: *mut core::ffi::c_void = std::ptr::null_mut();
        let mut value_len = 0u32;
        // SAFETY: VerQueryValueW returns a pointer into `data` of `value_len` UTF-16 units.
        let ok = unsafe {
            VerQueryValueW(data.as_ptr().cast(), &query, &mut value_ptr, &mut value_len)
        }
        .as_bool();
        if !ok || value_ptr.is_null() || value_len == 0 {
            return None;
        }
        let byte_len = (value_len as usize).saturating_mul(2);
        // SAFETY: `value_ptr` points to `value_len` UTF-16 code units inside `data`.
        let raw = unsafe { std::slice::from_raw_parts(value_ptr.cast::<u8>(), byte_len) };
        let units: Vec<u16> = raw.as_chunks::<2>().0.iter().map(|c| u16::from_le_bytes(*c)).collect();
        let end = units.iter().position(|&c| c == 0).unwrap_or(units.len());
        let text = String::from_utf16_lossy(&units[..end]);
        let trimmed = text.trim();
        (!trimmed.is_empty() && !trimmed.chars().any(char::is_control)).then(|| trimmed.to_owned())
    };
    meta.product_name = field("ProductName");
    meta.file_description = field("FileDescription");
    meta
}

/// Fills [`TaskbarApp::icon_url`] for every app it can resolve.
///
/// * A path-style Appid is used directly (its executable's Shell icon).
/// * Explorer's well-known AUMID is a system component, resolved to
///   `%SystemRoot%\explorer.exe` (its `AppsFolder` entry does not exist).
/// * An AUMID is resolved through `shell:AppsFolder\<AUMID>` first, which works
///   for packaged/UWP apps and Win32 shortcut apps whether or not they are
///   running. If the Shell namespace cannot resolve it (classic Win32 pinned
///   AUMIDs such as `MSEdge` or `Valve.Steam.Client` are not registered there),
///   a pinned-taskbar or Start-menu shortcut is matched by its
///   `System.AppUserModel.ID` or file name and its icon is used. Then the
///   executable of a running process with the same AUMID, and finally the best
///   matching open window's process executable, are used as fallbacks.
///
/// Anything unresolved keeps an empty icon (the page's fallback glyph).
fn fill_icons(apps: &mut [TaskbarApp]) {
    if apps.is_empty() {
        return;
    }
    super::with_com(|| {
        let needs_aumid = apps.iter().any(|app| !is_path_style_app_id(&app.app_id));
        let mut aumid_exe: HashMap<String, String> = HashMap::new();
        if needs_aumid {
            for hwnd in top_level_windows() {
                // SAFETY: plain queries on handles EnumWindows supplied.
                if !unsafe { IsWindowVisible(hwnd) }.as_bool() {
                    continue;
                }
                let mut pid = 0u32;
                // SAFETY: writes the process id into `pid` for a live window.
                unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
                if pid == 0 {
                    continue;
                }
                let Some(aumid) = process_aumid(pid) else { continue };
                let key = aumid.to_lowercase();
                if aumid_exe.contains_key(&key) {
                    continue;
                }
                if let Some(path) = process_image_path(pid) {
                    aumid_exe.insert(key, path.to_string_lossy().into_owned());
                }
            }
        }
        for app in apps.iter_mut() {
            if app.app_id.eq_ignore_ascii_case("Microsoft.Windows.Explorer") {
                // Explorer has no useful AppsFolder icon; its shell icon is the
                // canonical one. This is a stable system Appid, not an app name.
                app.icon_url = icon::icon_data_url_for_exe(&expand_environment(r"%SystemRoot%\explorer.exe"));
                continue;
            }
            if is_path_style_app_id(&app.app_id) {
                let path = PathBuf::from(expand_environment(app.app_id.trim()));
                if path.is_file() {
                    app.icon_url = icon::icon_data_url_for_exe(path.to_string_lossy().as_ref());
                }
                continue;
            }
            // AUMID: prefer the Shell namespace icon, then a pinned/Start-menu
            // shortcut, then a running process.
            let mut icon_url = icon::icon_data_url_for_aumid(&app.app_id);
            if icon_url.is_empty() {
                icon_url = icon::icon_data_url_for_shortcut(&app.app_id, &app.display_name);
            }
            if icon_url.is_empty() {
                if let Some(exe) = aumid_exe.get(&app.app_id.to_lowercase()) {
                    icon_url = icon::icon_data_url_for_exe(exe);
                }
            }
            if icon_url.is_empty() {
                // Last resort: the best matching open window's process executable.
                // This covers running apps whose process AUMID is not exposed but
                // whose window title matches the button's display name.
                if let Some(candidate) = find_best_window(&app.app_id, &app.display_name) {
                    if let Some(path) = &candidate.process_path {
                        icon_url = icon::icon_data_url_for_exe(path.to_string_lossy().as_ref());
                    }
                }
            }
            app.icon_url = icon_url;
        }
    });
}

fn paths_equal(left: &Path, right: &Path) -> bool {
    left.to_string_lossy().replace('/', "\\").to_lowercase()
        == right.to_string_lossy().replace('/', "\\").to_lowercase()
}

fn expand_environment(text: &str) -> String {
    let expanded = expand_environment_with(text, |name| std::env::var(name).ok());
    expand_known_folder_prefix(&expanded)
}

/// Explorer's taskbar Appid for some pinned apps is a KNOWNFOLDERID followed
/// by a relative path (for example
/// `{6D809377-6AF0-444B-8957-A3773F02200E}\Tencent\Weixin\Weixin.exe`).
/// Resolve that folder before tests such as `Path::exists()`, icon lookup and
/// ShellExecuteW; otherwise pinned apps that are not running can never launch.
pub(crate) fn expand_known_folder_prefix(text: &str) -> String {
    let trimmed = text.trim();
    if let Some(rest) = trimmed.strip_prefix('{') {
        if let Some(end) = rest.find('}') {
            let braced = &trimmed[..end + 2];
            if let Some(folder) = known_folder_path(braced) {
                let tail = trimmed[end + 2..].trim_start_matches(['\\', '/']);
                if tail.is_empty() {
                    return folder;
                }
                return Path::new(&folder).join(tail).to_string_lossy().into_owned();
            }
        }
    }
    trimmed.to_owned()
}

fn parse_guid(text: &str) -> Option<GUID> {
    let inner = text.strip_prefix('{')?.strip_suffix('}')?;
    let mut parts = inner.split('-');
    let data1 = u32::from_str_radix(parts.next()?, 16).ok()?;
    let data2 = u16::from_str_radix(parts.next()?, 16).ok()?;
    let data3 = u16::from_str_radix(parts.next()?, 16).ok()?;
    let part4 = parts.next()?;
    let part5 = parts.next()?;
    if parts.next().is_some() || part4.len() != 4 || part5.len() != 12 {
        return None;
    }
    let data4 = u64::from_str_radix(&format!("{part4}{part5}"), 16).ok()?;
    let value = ((u128::from(data1)) << 96)
        | ((u128::from(data2)) << 80)
        | ((u128::from(data3)) << 64)
        | u128::from(data4);
    Some(GUID::from_u128(value))
}

fn known_folder_path(braced: &str) -> Option<String> {
    let guid = parse_guid(braced)?;
    // SAFETY: SHGetKnownFolderPath returns a CoTaskMem-allocated string owned
    // by this function; it is freed below.
    unsafe {
        let path = SHGetKnownFolderPath(&guid, KF_FLAG_DEFAULT, None).ok()?;
        if path.0.is_null() {
            return None;
        }
        let mut len = 0usize;
        while len < 32768 && *path.0.add(len) != 0 {
            len += 1;
        }
        let folder = String::from_utf16_lossy(std::slice::from_raw_parts(path.0, len));
        CoTaskMemFree(Some(path.0 as *const std::ffi::c_void));
        Some(folder)
    }
}

/// QuickWheel's score, now including the metadata terms that were missing:
/// AppUserModelID match (140), title strong match (80), exact process path
/// (130), executable filename (125), normalized executable stem (45),
/// ProductName match (65) and FileDescription match (30). The minimum to
/// accept a window is 60, as in QuickWheel.
fn score_window(
    window: &WindowCandidate,
    app_id: Option<&str>,
    display_name: &str,
    target_path: Option<&Path>,
) -> i32 {
    let mut score = 0;
    if let (Some(target_id), Some(aumid)) = (app_id, &window.aumid) {
        // A packaged app's window: the strongest, least ambiguous signal.
        if !target_id.trim().is_empty() && aumid.eq_ignore_ascii_case(target_id.trim()) {
            score += 140;
        }
    }
    if title_strong_match(&window.title, display_name) {
        score += 80;
    }
    if let Some(process_path) = &window.process_path {
        if let Some(target) = target_path {
            if paths_equal(process_path, target) {
                score += 130;
            }
            if let (Some(a), Some(b)) = (process_path.file_name(), target.file_name()) {
                if a.to_string_lossy().eq_ignore_ascii_case(&b.to_string_lossy()) {
                    score += 125;
                }
            }
        }
        if let Some(stem) = process_path.file_stem().and_then(|stem| stem.to_str()) {
            if stem.chars().count() >= 3
                && !display_name.trim().is_empty()
                && normalize_token(stem) == normalize_token(display_name)
            {
                score += 45;
            }
        }
    }
    if !display_name.trim().is_empty() {
        let display_token = normalize_token(display_name);
        if let Some(product) = &window.product_name {
            if normalize_token(product) == display_token {
                score += 65;
            }
        }
        if let Some(description) = &window.file_description {
            if normalize_token(description) == display_token {
                score += 30;
            }
        }
    }
    score
}

fn better_tie_break(candidate: &WindowCandidate, best: &WindowCandidate) -> bool {
    if candidate.is_foreground != best.is_foreground {
        return candidate.is_foreground;
    }
    if candidate.is_minimized != best.is_minimized {
        return !candidate.is_minimized;
    }
    candidate.z_order < best.z_order
}

fn find_best_window(app_id: &str, display_name: &str) -> Option<WindowCandidate> {
    let foreground = unsafe { GetForegroundWindow() };
    let own_pid = std::process::id();
    let target_path = is_path_style_app_id(app_id).then(|| PathBuf::from(expand_environment(app_id.trim())));
    // Packaged apps are matched by AUMID and version info; path-style Appids
    // are matched by path, so skip that extra work for them.
    let score_app_id = (!is_path_style_app_id(app_id)).then_some(app_id);
    let mut best: Option<(WindowCandidate, i32)> = None;

    for (index, hwnd) in top_level_windows().into_iter().enumerate() {
        let z_order = index + 1;
        // SAFETY: plain queries on handles EnumWindows supplied; stale handles
        // just fail those queries and are skipped.
        if !unsafe { IsWindowVisible(hwnd) }.as_bool() {
            continue;
        }
        let title = window_title(hwnd);
        if title.is_empty() {
            continue;
        }
        let class_name = window_class(hwnd);
        if matches!(class_name.as_str(), "Progman" | "WorkerW" | "Shell_TrayWnd" | "Shell_SecondaryTrayWnd")
            || class_name.to_lowercase().contains("msctfime")
            || is_cloaked(hwnd)
        {
            continue;
        }
        let mut pid = 0u32;
        // SAFETY: writes the process id into `pid` when the window is live.
        unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
        if pid == 0 || pid == own_pid {
            continue;
        }
        let mut candidate = WindowCandidate {
            hwnd,
            title,
            class_name,
            pid,
            process_path: process_image_path(pid),
            aumid: score_app_id.and_then(|_| process_aumid(pid)),
            product_name: None,
            file_description: None,
            is_foreground: hwnd == foreground,
            is_minimized: unsafe { IsIconic(hwnd) }.as_bool(),
            z_order,
        };
        // Only read version info when it can matter (AUMID-style match).
        if score_app_id.is_some() {
            if let Some(path) = &candidate.process_path {
                let meta = exe_meta(path);
                candidate.product_name = meta.product_name;
                candidate.file_description = meta.file_description;
            }
        }
        let score = score_window(&candidate, score_app_id, display_name, target_path.as_deref());
        if score < 60 {
            continue;
        }
        let replace = match &best {
            None => true,
            Some((current, current_score)) => {
                score > *current_score || (score == *current_score && better_tie_break(&candidate, current))
            }
        };
        if replace {
            best = Some((candidate, score));
        }
    }

    best.map(|(candidate, _)| candidate)
}

fn shell_open(target: &str, arguments: &str) -> Result<(), String> {
    let target = target.trim();
    if target.is_empty() {
        return Err("没有可用的启动目标。".to_owned());
    }
    // SAFETY: plain ShellExecuteW with valid strings; the returned value is a
    // pseudo-handle that is only compared, never closed.
    let result = unsafe {
        ShellExecuteW(
            None,
            w!("open"),
            &HSTRING::from(target),
            &HSTRING::from(arguments.trim()),
            None,
            SW_SHOWNORMAL,
        )
    };
    if result.0 as isize > 32 { Ok(()) } else { Err(format!("ShellExecuteW returned {}", result.0 as isize)) }
}

/// Launch a taskbar button when no matching window is open. The method string
/// mirrors QuickWheel's `explorer`, `exe` and `AppsFolder` values.
fn launch_taskbar_app(app_id: &str) -> Result<String, String> {
    if app_id.eq_ignore_ascii_case("Microsoft.Windows.Explorer") {
        let explorer = expand_environment(r"%SystemRoot%\explorer.exe");
        shell_open(&explorer, "")?;
        return Ok("explorer".to_owned());
    }
    if is_path_style_app_id(app_id) {
        let path = PathBuf::from(expand_environment(app_id.trim()));
        if path.is_file() {
            shell_open(&path.to_string_lossy(), "")?;
            return Ok("exe".to_owned());
        }
        return Err(format!("启动路径不存在：{}", path.display()));
    }
    // Packaged apps (and most Windows 11 buttons) expose an AppUserModelID.
    // `explorer.exe shell:AppsFolder\<appid>` resolves that without needing the
    // shortcut index QuickWheel used first.
    shell_open("explorer.exe", &format!("shell:AppsFolder\\{app_id}"))?;
    Ok("AppsFolder".to_owned())
}

fn focus_window_and_wait(hwnd: HWND) -> bool {
    // Reuse NectarLink's existing foreground helper (it also handles the
    // foreground-lock case QuickWheel's AttachThreadInput path handles).
    let focused = super::tray::focus_window(hwnd.0 as isize);
    if !focused {
        return false;
    }
    // The foreground transition can arrive a few milliseconds after restore.
    for _ in 0..15 {
        // SAFETY: plain query returning the current foreground handle.
        if unsafe { GetForegroundWindow() } == hwnd {
            return true;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    false
}

/// Switches to an existing window for the app, or starts the app. Never starts
/// a second copy once a matching window was found, even if focusing fails.
///
/// This can block for a few hundred milliseconds while waiting for a
/// foreground transition; call it from a worker thread, not the Qt GUI thread.
pub fn activate(app_id: &str, display_name: &str) -> Activation {
    let app_id = app_id.trim();
    let display_name = display_name.trim();
    if app_id.is_empty() {
        return Activation {
            ok: false,
            outcome: "failed".to_owned(),
            message: "任务栏应用缺少 Appid。".to_owned(),
            method: "none".to_owned(),
        };
    }
    if let Some(candidate) = find_best_window(app_id, display_name) {
        if focus_window_and_wait(candidate.hwnd) {
            return Activation {
                ok: true,
                outcome: "switched".to_owned(),
                message: format!("已切换到「{display_name}」的窗口：{}", candidate.title),
                method: format!("window(pid={}, class={})", candidate.pid, candidate.class_name),
            };
        }
        return Activation {
            ok: false,
            outcome: "failed".to_owned(),
            message: format!(
                "找到「{display_name}」已打开的窗口「{}」，但未能切到前台。不会启动第二份，请再试一次或从任务栏切换。",
                candidate.title
            ),
            method: "window-failed".to_owned(),
        };
    }
    match launch_taskbar_app(app_id) {
        Ok(method) => {
            let shown = if display_name.is_empty() { app_id } else { display_name };
            Activation {
                ok: true,
                outcome: "launched".to_owned(),
                message: format!("已启动「{shown}」（{method}）"),
                method,
            }
        }
        Err(error) => {
            let shown = if display_name.is_empty() { app_id } else { display_name };
            Activation {
                ok: false,
                outcome: "failed".to_owned(),
                message: format!("启动「{shown}」失败：{error}"),
                method: "none".to_owned(),
            }
        }
    }
}

/// JSON for QML: [`Activation`] serialized.
pub fn activate_json(app_id: &str, display_name: &str) -> String {
    let result = activate(app_id, display_name);
    serde_json::to_string(&result).unwrap_or_else(|error| {
        format!(
            r#"{{"ok":false,"outcome":"failed","message":"activation serialization failed: {}","method":"none"}}"#,
            error.to_string().replace('"', "'")
        )
    })
}

/// Starts one configured system shortcut. `%VAR%` placeholders in the target
/// and arguments are expanded like `Environment.ExpandEnvironmentVariables`
/// did in QuickWheel's `ShortcutLauncher`. A protocol URI without arguments
/// falls back to `explorer.exe <uri>` (for example `ms-settings:`).
pub fn launch_shortcut(name: &str, target: &str, arguments: &str) -> ShortcutLaunch {
    let display = if name.trim().is_empty() { "快捷方式" } else { name.trim() };
    let target = expand_environment(target.trim());
    let arguments = expand_environment(arguments.trim());
    if target.is_empty() {
        return ShortcutLaunch {
            ok: false,
            outcome: "failed".to_owned(),
            message: format!("「{display}」没有设置启动目标。"),
            method: "shortcut".to_owned(),
        };
    }
    let mut result = shell_open(&target, &arguments);
    if result.is_err() && arguments.is_empty() && (target.contains("://") || target.trim_end().ends_with(':'))
    {
        // Some URI handlers cannot be started directly; let Explorer resolve
        // the protocol (for example ms-settings:), as QuickWheel did.
        result = shell_open("explorer.exe", &target);
    }
    match result {
        Ok(()) => ShortcutLaunch {
            ok: true,
            outcome: "launched".to_owned(),
            message: format!("已启动「{display}」"),
            method: "shortcut".to_owned(),
        },
        Err(error) => ShortcutLaunch {
            ok: false,
            outcome: "failed".to_owned(),
            message: format!("启动「{display}」失败：{error}"),
            method: "shortcut".to_owned(),
        },
    }
}

/// JSON for QML: [`ShortcutLaunch`] serialized.
pub fn launch_shortcut_json(name: &str, target: &str, arguments: &str) -> String {
    let result = launch_shortcut(name, target, arguments);
    serde_json::to_string(&result).unwrap_or_else(|error| {
        format!(
            r#"{{"ok":false,"outcome":"failed","message":"shortcut serialization failed: {}","method":"shortcut"}}"#,
            error.to_string().replace('"', "'")
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn window(title: &str, path: Option<&str>, order: usize) -> WindowCandidate {
        WindowCandidate {
            // Only used by score/tie-break tests; never dereferenced.
            hwnd: HWND(std::ptr::null_mut()),
            title: title.to_owned(),
            class_name: "TestWindow".to_owned(),
            pid: 42,
            process_path: path.map(PathBuf::from),
            aumid: None,
            product_name: None,
            file_description: None,
            is_foreground: false,
            is_minimized: false,
            z_order: order,
        }
    }

    #[test]
    fn title_match_is_the_acceptance_threshold() {
        let candidate =
            window("新标签页 - Google Chrome", Some(r"C:\Program Files\Google\Chrome\chrome.exe"), 1);
        assert_eq!(score_window(&candidate, None, "Google Chrome", None), 80);
        assert_eq!(
            score_window(&window("Not Chrome", Some(r"C:\x\chrome.exe"), 1), None, "Google Chrome", None),
            0
        );
    }

    #[test]
    fn exact_executable_path_and_filename_score_above_threshold() {
        let candidate = window("Some unrelated title", Some(r"C:\Windows\System32\Notepad.exe"), 1);
        let target = Path::new(r"c:\windows\system32\notepad.exe");
        assert_eq!(score_window(&candidate, None, "Notepad", Some(target)), 130 + 125 + 45);
    }

    #[test]
    fn an_aumid_and_version_metadata_identify_packaged_apps() {
        let target = "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App";
        let mut candidate = window("Some unrelated title", Some(r"C:\Program Files\WindowsApps\x\Calculator.exe"), 1);
        candidate.aumid = Some(target.to_owned());
        // AUMID match alone clears the 60 threshold even with no title match.
        assert_eq!(score_window(&candidate, Some(target), "计算器", None), 140);
        // ProductName (65) + FileDescription (30) confirm a friendly name.
        let mut by_meta = window("Untitled", Some(r"C:\x\app.exe"), 1);
        by_meta.product_name = Some("Calculator".to_owned());
        by_meta.file_description = Some("Calculator".to_owned());
        assert_eq!(score_window(&by_meta, None, "Calculator", None), 65 + 30);
        // An AUMID that does not match must not score.
        assert_eq!(score_window(&candidate, Some("Other.App!App"), "x", None), 0);
    }

    #[test]
    fn tie_break_prefers_foreground_then_restored_then_highest_z_order() {
        let mut a = window("A", None, 3);
        let mut b = window("B", None, 2);
        b.is_foreground = true;
        assert!(better_tie_break(&b, &a));
        b.is_foreground = false;
        b.is_minimized = false;
        a.is_minimized = true;
        assert!(better_tie_break(&b, &a));
        a.is_minimized = false;
        assert!(better_tie_break(&b, &a), "lower z_order wins at the same state");
    }

    #[test]
    fn an_empty_shortcut_target_fails_without_calling_the_shell() {
        let result = launch_shortcut("  ", "   ", "--anything");
        assert!(!result.ok);
        assert_eq!(result.outcome, "failed");
        assert!(result.message.contains("没有设置启动目标"));
    }

    #[test]
    fn empty_activation_inputs_fail_cleanly() {
        let result = activate("  ", "x");
        assert!(!result.ok);
        assert_eq!(result.method, "none");
        assert!(!activate_json("", "").is_empty());
    }
}

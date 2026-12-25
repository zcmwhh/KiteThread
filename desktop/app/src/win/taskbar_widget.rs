// SPDX-License-Identifier: GPL-3.0-or-later
//! Keeps the phone taskbar status glyph above the Windows taskbar.
//!
//! Windows' taskbar is itself topmost and raises itself when it slides in
//! (for example while auto-hide reveals it), which leaves a separate topmost
//! tool window behind it. A non-activating, low-rate topmost reassert on our
//! own small Qt tool windows keeps the glyph visible above the taskbar
//! without taking focus, moving the pointer, or touching input.

#![allow(unsafe_code)]

use std::{
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::Duration,
};

use windows::{
    Win32::{
        Foundation::{HWND, LPARAM, RECT},
        System::Threading::GetCurrentProcessId,
        UI::WindowsAndMessaging::{
            EnumWindows, GetClassNameW, GetWindowRect, GetWindowThreadProcessId, HWND_TOPMOST,
            IsWindowVisible, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOOWNERZORDER, SWP_NOSIZE, SetWindowPos,
        },
    },
    core::BOOL,
};

static STARTED: AtomicBool = AtomicBool::new(false);

/// Starts the reassert loop once, on a dedicated low-rate thread.
pub fn start() {
    if STARTED.swap(true, Ordering::AcqRel) {
        return;
    }
    let _ = thread::Builder::new().name("taskbar-glyph-topmost".into()).spawn(|| {
        loop {
            raise_own_tool_windows();
            thread::sleep(Duration::from_millis(200));
        }
    });
}

fn raise_own_tool_windows() {
    let pid = unsafe { GetCurrentProcessId() };
    // SAFETY: the callback only reads its pid parameter and Win32 window
    // properties for the duration of this call.
    let _ = unsafe { EnumWindows(Some(each), LPARAM(pid as isize)) };
}

unsafe extern "system" fn each(hwnd: HWND, lparam: LPARAM) -> BOOL {
    let pid = lparam.0 as u32;
    let mut window_pid = 0u32;
    // SAFETY: `hwnd` was passed by EnumWindows; `window_pid` is a live u32.
    unsafe {
        GetWindowThreadProcessId(hwnd, Some(&mut window_pid));
    }
    // SAFETY: IsWindowVisible only inspects the window.
    if window_pid != pid || !unsafe { IsWindowVisible(hwnd).as_bool() } {
        return BOOL(1);
    }

    let mut class = [0u16; 128];
    // SAFETY: buffer and length agree.
    let len = unsafe { GetClassNameW(hwnd, &mut class) };
    if len <= 0 {
        return BOOL(1);
    }
    let is_tool = String::from_utf16_lossy(&class[..len as usize]).contains("QWindowTool");
    if !is_tool {
        return BOOL(1);
    }

    let mut rect = RECT::default();
    // SAFETY: RECT is valid for the call.
    if unsafe { GetWindowRect(hwnd, &mut rect) }.is_err() {
        return BOOL(1);
    }
    let width = rect.right - rect.left;
    let height = rect.bottom - rect.top;
    // The phone glyph is 40 logical px square; tooltips are a few hundred px.
    // Skip the full-screen QuickWheel overlay and any other large tool window.
    if width > 0 && height > 0 && width < 800 && height < 500 {
        // SAFETY: our own live top-level window. NOACTIVATE + NOMOVE + NOSIZE
        // means the user's focus, pointer and window state are not changed.
        let _ = unsafe {
            SetWindowPos(
                hwnd,
                Some(HWND_TOPMOST),
                0,
                0,
                0,
                0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
            )
        };
    }
    BOOL(1)
}

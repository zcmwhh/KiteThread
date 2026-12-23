// SPDX-License-Identifier: GPL-3.0-or-later
//! Hold-to-open input for the integrated QuickWheel.
//!
//! The interaction rules are ported from QuickWheel (MIT, v1.6.0): a short
//! CapsLock tap keeps its normal behaviour; holding it for ~280 ms shows the
//! wheel and captures the pointer as a virtual joystick; releasing triggers
//! the selection, while left click cycles pages and right click / Esc cancel.
//!
//! This module owns only the Windows input plumbing. Wheel rendering and
//! selection live in QML; events are delivered to the UI thread through the
//! callback passed to [`start`]. All state that the low-level hook callbacks
//! read is atomic so the callbacks stay short (Windows silently removes slow
//! low-level hooks).

#![allow(unsafe_code)]

use std::{
    sync::{
        OnceLock,
        atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering},
        mpsc,
    },
    time::Duration,
};

use windows::Win32::{
    Foundation::{LPARAM, LRESULT, POINT, WPARAM},
    UI::{
        Input::KeyboardAndMouse::{
            INPUT, INPUT_0, INPUT_KEYBOARD, KEYBD_EVENT_FLAGS, KEYBDINPUT, KEYEVENTF_KEYUP, SendInput,
            VK_CAPITAL, VK_ESCAPE,
        },
        WindowsAndMessaging::{
            CallNextHookEx, DispatchMessageW, GetCursorPos, GetMessageW, KBDLLHOOKSTRUCT, MSG,
            MSLLHOOKSTRUCT, PM_NOREMOVE, PeekMessageW, SetCursorPos, SetWindowsHookExW, ShowCursor,
            UnhookWindowsHookEx, WH_KEYBOARD_LL, WH_MOUSE_LL, WM_KEYDOWN, WM_KEYUP, WM_LBUTTONDOWN,
            WM_LBUTTONUP, WM_MOUSEMOVE, WM_RBUTTONDOWN, WM_RBUTTONUP, WM_SYSKEYDOWN, WM_SYSKEYUP,
        },
    },
};

/// What the UI needs to know. `dx`/`dy` are physical-pixel pointer deltas.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WheelEvent {
    /// The hold threshold passed; show the wheel and start selecting.
    Triggered,
    /// Relative pointer motion while the wheel is showing (cursor is kept put).
    PointerMoved(i32, i32),
    /// Trigger released: activate the current selection (or cancel if none).
    Released,
    /// Left click: move to the next wheel page.
    NextPage,
    /// Right click or Esc: cancel and restore the pointer.
    Cancelled,
}

/// Extra info marker on the synthetic CapsLock tap replayed after a short tap.
/// The hook ignores events carrying it, so its own replay cannot re-enter.
const SYNTHETIC_MARKER: usize = 0x5157_4E4C;
/// How long the trigger key must be held before the wheel opens. Defaults to
/// QuickWheel's 280 ms; changed live from the wheel settings.
static HOLD_MS: AtomicU64 = AtomicU64::new(280);

static EVENTS: OnceLock<mpsc::Sender<WheelEvent>> = OnceLock::new();
static HELD: AtomicBool = AtomicBool::new(false);
static ACTIVE: AtomicBool = AtomicBool::new(false);
static CANCELLED: AtomicBool = AtomicBool::new(false);
static CURSOR_HIDDEN: AtomicBool = AtomicBool::new(false);
static SUPPRESS_ESC_UP: AtomicBool = AtomicBool::new(false);
static SUPPRESS_RIGHT_UP: AtomicBool = AtomicBool::new(false);
static GENERATION: AtomicU64 = AtomicU64::new(0);
static ORIGIN_X: AtomicI32 = AtomicI32::new(0);
static ORIGIN_Y: AtomicI32 = AtomicI32::new(0);

fn send(event: WheelEvent) {
    if let Some(tx) = EVENTS.get() {
        let _ = tx.send(event);
    }
}

/// Starts the wheel input watcher once. `emit` is called on a dedicated
/// dispatcher thread; the closure is expected to hand the event to Qt's UI
/// thread (for example through `CxxQtThread::queue`).
pub fn start<F>(emit: F)
where
    F: Fn(WheelEvent) + Send + 'static,
{
    let (tx, rx) = mpsc::channel::<WheelEvent>();
    if EVENTS.set(tx).is_err() {
        return;
    }
    let _ = std::thread::Builder::new().name("wheel-events".into()).spawn(move || {
        while let Ok(event) = rx.recv() {
            emit(event);
        }
    });
    let _ = std::thread::Builder::new().name("wheel-hooks".into()).spawn(|| {
        // Low-level hooks need a message queue on the installing thread.
        let mut msg = MSG::default();
        let _ = unsafe { PeekMessageW(&mut msg, None, 0, 0, PM_NOREMOVE) };
        let keyboard = unsafe { SetWindowsHookExW(WH_KEYBOARD_LL, Some(keyboard_proc), None, 0) };
        let mouse = unsafe { SetWindowsHookExW(WH_MOUSE_LL, Some(mouse_proc), None, 0) };
        if keyboard.is_err() || mouse.is_err() {
            tracing::warn!(
                keyboard = keyboard.is_ok(),
                mouse = mouse.is_ok(),
                "can't install wheel input hooks"
            );
            return;
        }
        while unsafe { GetMessageW(&mut msg, None, 0, 0) }.0 > 0 {
            let _ = unsafe { DispatchMessageW(&msg) };
        }
        if let Ok(h) = keyboard {
            let _ = unsafe { UnhookWindowsHookEx(h) };
        }
        if let Ok(h) = mouse {
            let _ = unsafe { UnhookWindowsHookEx(h) };
        }
    });
}

fn start_capture() -> bool {
    let mut point = POINT::default();
    if unsafe { GetCursorPos(&mut point) }.is_err() {
        return false;
    }
    ORIGIN_X.store(point.x, Ordering::Release);
    ORIGIN_Y.store(point.y, Ordering::Release);
    if !CURSOR_HIDDEN.swap(true, Ordering::AcqRel) {
        unsafe {
            ShowCursor(false);
        }
    }
    true
}

fn restore_cursor() {
    let x = ORIGIN_X.load(Ordering::Acquire);
    let y = ORIGIN_Y.load(Ordering::Acquire);
    let _ = unsafe { SetCursorPos(x, y) };
    if CURSOR_HIDDEN.swap(false, Ordering::AcqRel) {
        unsafe {
            ShowCursor(true);
        }
    }
}

fn end_capture() {
    ACTIVE.store(false, Ordering::Release);
    restore_cursor();
}

fn caps_lock_input(up: bool) -> INPUT {
    let mut flags = KEYBD_EVENT_FLAGS(0);
    if up {
        flags |= KEYEVENTF_KEYUP;
    }
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: VK_CAPITAL,
                wScan: 0,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: SYNTHETIC_MARKER as _,
            },
        },
    }
}

fn replay_caps_lock_tap() {
    let inputs = [caps_lock_input(false), caps_lock_input(true)];
    let _ = unsafe { SendInput(&inputs, std::mem::size_of::<INPUT>() as i32) };
}

fn schedule_trigger(generation: u64) {
    let hold_ms = HOLD_MS.load(Ordering::Acquire);
    let _ = std::thread::Builder::new().name("wheel-hold".into()).spawn(move || {
        std::thread::sleep(Duration::from_millis(hold_ms));
        if GENERATION.load(Ordering::Acquire) != generation
            || !HELD.load(Ordering::Acquire)
            || CANCELLED.load(Ordering::Acquire)
            || ACTIVE.load(Ordering::Acquire)
        {
            return;
        }
        if start_capture() {
            ACTIVE.store(true, Ordering::Release);
            send(WheelEvent::Triggered);
        }
    });
}

/// Sets the hold threshold in milliseconds (clamped to the settings range).
pub fn set_hold_ms(ms: u64) {
    HOLD_MS.store(ms.clamp(80, 2000), Ordering::Release);
}

fn cancel_capture() {
    CANCELLED.store(true, Ordering::Release);
    end_capture();
    send(WheelEvent::Cancelled);
}

fn call_next(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    unsafe { CallNextHookEx(None, code, wparam, lparam) }
}

#[allow(unsafe_code)]
unsafe extern "system" fn keyboard_proc(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code < 0 {
        return call_next(code, wparam, lparam);
    }
    let data = unsafe { &*(lparam.0 as *const KBDLLHOOKSTRUCT) };
    if data.dwExtraInfo == SYNTHETIC_MARKER as _ {
        return call_next(code, wparam, lparam);
    }
    let msg = wparam.0 as u32;
    let down = msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN;
    let up = msg == WM_KEYUP || msg == WM_SYSKEYUP;
    if !down && !up {
        return call_next(code, wparam, lparam);
    }
    let vk = data.vkCode;
    if vk == u32::from(VK_CAPITAL.0) {
        if down {
            if HELD.swap(true, Ordering::AcqRel) {
                return LRESULT(1);
            }
            CANCELLED.store(false, Ordering::Release);
            let generation = GENERATION.fetch_add(1, Ordering::AcqRel) + 1;
            schedule_trigger(generation);
            return LRESULT(1);
        }
        HELD.store(false, Ordering::Release);
        GENERATION.fetch_add(1, Ordering::AcqRel);
        if ACTIVE.load(Ordering::Acquire) {
            end_capture();
            if CANCELLED.swap(false, Ordering::AcqRel) {
                // cancelled by Esc/right click before the trigger was released
            } else {
                send(WheelEvent::Released);
            }
        } else if !CANCELLED.swap(false, Ordering::AcqRel) {
            replay_caps_lock_tap();
        }
        return LRESULT(1);
    }
    if vk == VK_ESCAPE.0 as u32 {
        if down && ACTIVE.load(Ordering::Acquire) {
            SUPPRESS_ESC_UP.store(true, Ordering::Release);
            cancel_capture();
            return LRESULT(1);
        }
        if up && SUPPRESS_ESC_UP.swap(false, Ordering::AcqRel) {
            return LRESULT(1);
        }
    }
    if ACTIVE.load(Ordering::Acquire) && down {
        // Swallow typing so the held gesture cannot edit the window underneath.
        return LRESULT(1);
    }
    if ACTIVE.load(Ordering::Acquire) && up {
        return LRESULT(1);
    }
    call_next(code, wparam, lparam)
}

#[allow(unsafe_code)]
unsafe extern "system" fn mouse_proc(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code < 0 {
        return call_next(code, wparam, lparam);
    }
    let msg = wparam.0 as u32;
    let active = ACTIVE.load(Ordering::Acquire);
    if msg == WM_RBUTTONUP && SUPPRESS_RIGHT_UP.swap(false, Ordering::AcqRel) {
        return LRESULT(1);
    }
    if !active {
        return call_next(code, wparam, lparam);
    }
    let data = unsafe { &*(lparam.0 as *const MSLLHOOKSTRUCT) };
    match msg {
        WM_MOUSEMOVE => {
            let origin_x = ORIGIN_X.load(Ordering::Acquire);
            let origin_y = ORIGIN_Y.load(Ordering::Acquire);
            let dx = data.pt.x - origin_x;
            let dy = data.pt.y - origin_y;
            // Keep the physical cursor parked so Windows never clips moves at
            // the screen edge. QML re-integrates the deltas into the wheel's
            // virtual joystick.
            let _ = SetCursorPos(origin_x, origin_y);
            if dx != 0 || dy != 0 {
                send(WheelEvent::PointerMoved(dx, dy));
            }
            LRESULT(1)
        }
        WM_LBUTTONDOWN => {
            send(WheelEvent::NextPage);
            LRESULT(1)
        }
        WM_LBUTTONUP => LRESULT(1),
        WM_RBUTTONDOWN => {
            SUPPRESS_RIGHT_UP.store(true, Ordering::Release);
            cancel_capture();
            LRESULT(1)
        }
        WM_RBUTTONUP => LRESULT(1),
        _ => LRESULT(1),
    }
}

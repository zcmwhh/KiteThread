// SPDX-License-Identifier: GPL-3.0-or-later
//! Hold-to-open input for the integrated QuickWheel.
//!
//! The interaction rules are ported from QuickWheel (MIT, v1.6.0): a short
//! tap of the trigger keeps its normal behaviour; holding it for ~280 ms shows
//! the wheel and captures the pointer as a virtual joystick; releasing triggers
//! the selection, while left click cycles pages and right click / Esc cancel.
//!
//! This module owns only the Windows input plumbing. Wheel rendering and
//! selection live in QML; events are delivered to the UI thread through the
//! callback passed to [`start`]. All state that the low-level hook callbacks
//! read is atomic so the callbacks stay short (Windows silently removes slow
//! low-level hooks).
//!
//! The trigger is configurable ([`set_trigger_key`]) among the keys this module
//! genuinely implements: CapsLock, Right Alt, F8, F9, F10 and the middle mouse
//! button. Every short tap is replayed so the key/button keeps its normal
//! meaning; only a hold past the threshold opens the wheel. `follow_cursor`
//! ([`set_follow_cursor`]) selects whether the pointer is hidden and parked at
//! the trigger point (screen-centre mode) or left visible and free to move
//! (cursor-follow mode); the `Triggered` event always carries the physical
//! screen point where the gesture began so QML can place the overlay.

#![allow(unsafe_code)]

use std::{
    sync::{
        OnceLock,
        atomic::{AtomicBool, AtomicI32, AtomicU32, AtomicU64, Ordering},
        mpsc,
    },
    time::Duration,
};

use windows::Win32::{
    Foundation::{LPARAM, LRESULT, POINT, WPARAM},
    UI::{
        Input::KeyboardAndMouse::{
            INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBD_EVENT_FLAGS, KEYBDINPUT,
            KEYEVENTF_EXTENDEDKEY, KEYEVENTF_KEYUP, MOUSE_EVENT_FLAGS, MOUSEEVENTF_MIDDLEDOWN,
            MOUSEEVENTF_MIDDLEUP, MOUSEINPUT, SendInput, VIRTUAL_KEY, VK_CAPITAL, VK_ESCAPE, VK_F10,
            VK_F8, VK_F9, VK_RMENU,
        },
        WindowsAndMessaging::{
            CallNextHookEx, DispatchMessageW, GetCursorPos, GetMessageW, KBDLLHOOKSTRUCT, MSG,
            MSLLHOOKSTRUCT, PM_NOREMOVE, PeekMessageW, SetCursorPos, SetWindowsHookExW, ShowCursor,
            UnhookWindowsHookEx, WH_KEYBOARD_LL, WH_MOUSE_LL, WM_KEYDOWN, WM_KEYUP, WM_LBUTTONDOWN,
            WM_LBUTTONUP, WM_MBUTTONDOWN, WM_MBUTTONUP, WM_MOUSEMOVE, WM_RBUTTONDOWN, WM_RBUTTONUP,
            WM_SYSKEYDOWN, WM_SYSKEYUP,
        },
    },
};

/// What the UI needs to know. `dx`/`dy` are physical-pixel pointer deltas.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WheelEvent {
    /// The hold threshold passed; show the wheel. Carries the physical screen
    /// point (x, y) of the pointer when the gesture began, so cursor-follow
    /// mode can centre the overlay there.
    Triggered(i32, i32),
    /// Relative pointer motion while the wheel is showing. In screen mode the
    /// cursor is parked and this is its displacement from the origin; in
    /// cursor-follow mode it is the delta since the previous move.
    PointerMoved(i32, i32),
    /// Trigger released: activate the current selection (or cancel if none).
    Released,
    /// Left click: move to the next wheel page.
    NextPage,
    /// Right click or Esc: cancel and restore the pointer.
    Cancelled,
}

/// Extra info marker on the synthetic tap replayed after a short tap.
/// The hook ignores events carrying it, so its own replay cannot re-enter.
const SYNTHETIC_MARKER: usize = 0x5157_4E4C;

// Trigger kinds the hook implements.
const TRIG_KEY: u32 = 1;
const TRIG_MIDDLE: u32 = 2;

/// How long the trigger key must be held before the wheel opens. Defaults to
/// QuickWheel's 280 ms; changed live from the wheel settings.
static HOLD_MS: AtomicU64 = AtomicU64::new(280);
/// Which input opens the wheel (`TRIG_KEY` / `TRIG_MIDDLE`) and, for a keyboard
/// trigger, the virtual-key code to watch.
static TRIGGER_KIND: AtomicU32 = AtomicU32::new(TRIG_KEY);
static TRIGGER_VK: AtomicU32 = AtomicU32::new(VK_CAPITAL.0 as u32);
/// Keep the pointer visible and free to move (cursor-follow mode) instead of
/// hiding and parking it (screen-centre mode).
static FOLLOW_CURSOR: AtomicBool = AtomicBool::new(false);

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
// Last pointer position, for the incremental deltas cursor-follow mode sends.
static LAST_X: AtomicI32 = AtomicI32::new(0);
static LAST_Y: AtomicI32 = AtomicI32::new(0);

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
    LAST_X.store(point.x, Ordering::Release);
    LAST_Y.store(point.y, Ordering::Release);
    // Screen-centre mode hides and parks the pointer; cursor-follow mode leaves
    // it visible over the overlay.
    if !FOLLOW_CURSOR.load(Ordering::Acquire) && !CURSOR_HIDDEN.swap(true, Ordering::AcqRel) {
        unsafe {
            ShowCursor(false);
        }
    }
    true
}

fn restore_cursor() {
    // Only undo what start_capture() actually did; in cursor-follow mode the
    // pointer was never hidden or parked, so leave it where the user left it.
    if CURSOR_HIDDEN.swap(false, Ordering::AcqRel) {
        let x = ORIGIN_X.load(Ordering::Acquire);
        let y = ORIGIN_Y.load(Ordering::Acquire);
        let _ = unsafe { SetCursorPos(x, y) };
        unsafe {
            ShowCursor(true);
        }
    }
}

fn end_capture() {
    ACTIVE.store(false, Ordering::Release);
    restore_cursor();
}

fn trigger_is_extended(vk: u16) -> bool {
    // Right Alt and the arrow/insert block are "extended" keys for SendInput.
    vk == VK_RMENU.0
}

fn key_input(vk: u16, up: bool) -> INPUT {
    let mut flags = KEYBD_EVENT_FLAGS(0);
    if up {
        flags |= KEYEVENTF_KEYUP;
    }
    if trigger_is_extended(vk) {
        flags |= KEYEVENTF_EXTENDEDKEY;
    }
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: VIRTUAL_KEY(vk),
                wScan: 0,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: SYNTHETIC_MARKER as _,
            },
        },
    }
}

fn replay_keyboard_tap() {
    let vk = TRIGGER_VK.load(Ordering::Acquire) as u16;
    let inputs = [key_input(vk, false), key_input(vk, true)];
    let _ = unsafe { SendInput(&inputs, std::mem::size_of::<INPUT>() as i32) };
}

fn replay_middle_tap() {
    fn mouse_input(flags: MOUSE_EVENT_FLAGS) -> INPUT {
        INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx: 0,
                    dy: 0,
                    mouseData: 0,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: SYNTHETIC_MARKER as _,
                },
            },
        }
    }
    let inputs = [mouse_input(MOUSEEVENTF_MIDDLEDOWN), mouse_input(MOUSEEVENTF_MIDDLEUP)];
    let _ = unsafe { SendInput(&inputs, std::mem::size_of::<INPUT>() as i32) };
}

fn replay_trigger_tap() {
    if TRIGGER_KIND.load(Ordering::Acquire) == TRIG_MIDDLE {
        replay_middle_tap();
    } else {
        replay_keyboard_tap();
    }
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
            send(WheelEvent::Triggered(
                ORIGIN_X.load(Ordering::Acquire),
                ORIGIN_Y.load(Ordering::Acquire),
            ));
        }
    });
}

/// Records a fresh press of the trigger and schedules the hold timer.
/// Returns false when the key/button was already held (auto-repeat), so the
/// caller can swallow that repeat without restarting the timer.
fn begin_hold() -> bool {
    if HELD.swap(true, Ordering::AcqRel) {
        return false;
    }
    CANCELLED.store(false, Ordering::Release);
    let generation = GENERATION.fetch_add(1, Ordering::AcqRel) + 1;
    schedule_trigger(generation);
    true
}

/// The trigger was released: activate the selection when the wheel opened, or
/// replay a normal tap when it did not.
fn finish_hold() {
    HELD.store(false, Ordering::Release);
    GENERATION.fetch_add(1, Ordering::AcqRel);
    if ACTIVE.load(Ordering::Acquire) {
        end_capture();
        if !CANCELLED.swap(false, Ordering::AcqRel) {
            send(WheelEvent::Released);
        }
    } else if !CANCELLED.swap(false, Ordering::AcqRel) {
        replay_trigger_tap();
    }
}

/// Sets the hold threshold in milliseconds (clamped to the settings range).
pub fn set_hold_ms(ms: u64) {
    HOLD_MS.store(ms.clamp(80, 2000), Ordering::Release);
}

/// Selects which input opens the wheel. Accepts the ids the settings panel
/// offers; anything unrecognised falls back to CapsLock. Only the keys this
/// module actually implements are accepted (CapsLock, RightAlt, F8, F9, F10,
/// MiddleMouse), so the UI can advertise exactly these.
pub fn set_trigger_key(id: &str) {
    let lower = id.trim().to_ascii_lowercase();
    let (kind, vk) = match lower.as_str() {
        "rightalt" => (TRIG_KEY, VK_RMENU.0 as u32),
        "f8" => (TRIG_KEY, VK_F8.0 as u32),
        "f9" => (TRIG_KEY, VK_F9.0 as u32),
        "f10" => (TRIG_KEY, VK_F10.0 as u32),
        "middlemouse" | "middle" => (TRIG_MIDDLE, 0),
        _ => (TRIG_KEY, VK_CAPITAL.0 as u32),
    };
    TRIGGER_VK.store(vk, Ordering::Release);
    TRIGGER_KIND.store(kind, Ordering::Release);
}

/// Cursor-follow mode: keep the pointer visible and free instead of hiding and
/// parking it. Called live when the wheel mode setting changes.
pub fn set_follow_cursor(enabled: bool) {
    FOLLOW_CURSOR.store(enabled, Ordering::Release);
}

/// The physical screen point of the current/last capture origin. A thin bridge
/// can read this instead of widening the `Triggered` signal's signature.
pub fn origin() -> (i32, i32) {
    (
        ORIGIN_X.load(Ordering::Acquire),
        ORIGIN_Y.load(Ordering::Acquire),
    )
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
    if data.dwExtraInfo == SYNTHETIC_MARKER {
        return call_next(code, wparam, lparam);
    }
    let msg = wparam.0 as u32;
    let down = msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN;
    let up = msg == WM_KEYUP || msg == WM_SYSKEYUP;
    if !down && !up {
        return call_next(code, wparam, lparam);
    }
    let vk = data.vkCode;
    if TRIGGER_KIND.load(Ordering::Acquire) == TRIG_KEY
        && vk == TRIGGER_VK.load(Ordering::Acquire)
    {
        if down {
            begin_hold();
            return LRESULT(1);
        }
        finish_hold();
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
    if msg == WM_RBUTTONUP && SUPPRESS_RIGHT_UP.swap(false, Ordering::AcqRel) {
        return LRESULT(1);
    }
    // The configured middle-button trigger: hold opens, tap keeps its meaning.
    if TRIGGER_KIND.load(Ordering::Acquire) == TRIG_MIDDLE {
        if msg == WM_MBUTTONDOWN {
            begin_hold();
            return LRESULT(1);
        }
        if msg == WM_MBUTTONUP {
            finish_hold();
            return LRESULT(1);
        }
    }
    let active = ACTIVE.load(Ordering::Acquire);
    if !active {
        return call_next(code, wparam, lparam);
    }
    let data = unsafe { &*(lparam.0 as *const MSLLHOOKSTRUCT) };
    match msg {
        WM_MOUSEMOVE => {
            let origin_x = ORIGIN_X.load(Ordering::Acquire);
            let origin_y = ORIGIN_Y.load(Ordering::Acquire);
            if FOLLOW_CURSOR.load(Ordering::Acquire) {
                // Cursor stays visible and moves; hand QML the step since the
                // last move so it can integrate it into the joystick.
                let last_x = LAST_X.load(Ordering::Acquire);
                let last_y = LAST_Y.load(Ordering::Acquire);
                LAST_X.store(data.pt.x, Ordering::Release);
                LAST_Y.store(data.pt.y, Ordering::Release);
                let dx = data.pt.x - last_x;
                let dy = data.pt.y - last_y;
                if dx != 0 || dy != 0 {
                    send(WheelEvent::PointerMoved(dx, dy));
                }
                return LRESULT(1);
            }
            let dx = data.pt.x - origin_x;
            let dy = data.pt.y - origin_y;
            // Keep the physical cursor parked so Windows never clips moves at
            // the screen edge. QML re-integrates the deltas into the wheel's
            // virtual joystick.
            let _ = unsafe { SetCursorPos(origin_x, origin_y) };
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

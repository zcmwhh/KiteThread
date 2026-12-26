// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink
import "WheelCore.js" as WheelCore
import "TaskbarModel.js" as TaskbarModel
import "ShortcutStore.js" as ShortcutStore
import "WheelSettingsStore.js" as WheelSettingsStore

/*
 * The session between the native hold gesture (AppController.wheel*) and the
 * QML wheel/popups. It owns:
 *   - loading the user's wheel settings and shortcut list from the bridge;
 *   - assembling the enabled built-in pages (phone, taskbar, shortcuts);
 *   - accumulating captured pointer deltas in QuickWheel's JoystickVector;
 *   - opening the selected phone module in the one rootless popup, or asking
 *     the bridge to switch/launch a taskbar app / system shortcut.
 *
 * App.qml creates one instance and forwards the AppController.wheel* signals
 * to trigger()/pointerMoved()/nextPage()/release()/cancel().
 */
QtObject {
    id: session

    // ---- State ----
    property var settings: WheelSettingsStore.defaults()
    property var shortcutItems: []
    property var wheelWindow: null
    property var popupController: null
    property bool wheelOpen: false
    property var joystick: null
    signal popupOpened(string moduleId)
    signal popupClosed(string moduleId, string reason)

    readonly property Component wheelComponent: Component {
        QuickWheelWindow {}
    }
    readonly property Component popupComponent: Component {
        WheelPopupController {}
    }

    // ---- Current phone (same row logic as App.qml/MainWindow) ----
    readonly property int deviceRow: {
        DeviceList.revision
        DeviceList.count
        if (DeviceList.count <= 0 || DeviceList.revision < 0)
            return -1
        return Math.min(Math.max(0, AppController.currentDevice), DeviceList.count - 1)
    }
    readonly property string deviceId: {
        const row = deviceRow
        if (row < 0) return ""
        return String(DeviceList.roleAt(row, "deviceId") || "")
    }
    readonly property string deviceName: {
        const row = deviceRow
        if (row < 0) return ""
        return String(DeviceList.roleAt(row, "name") || "")
    }

    Component.onCompleted: {
        session.reloadSettings()
        session.reloadShortcuts()
    }

    // ---- Persistence (Rust AppController -> %LOCALAPPDATA%\Nectarlink) ----
    function reloadSettings() {
        const parsed = WheelSettingsStore.parse(AppController.wheelSettings())
        settings = parsed.settings
        if (parsed.errors.length > 0)
            console.warn("WheelSession:", parsed.errors.join("; "))
        session.applyNativeSettings()
    }

    // Push the settings the native hook needs into the wheel hook live. The
    // trigger key and cursor-follow mode methods are new bridge members; guard
    // on their presence so this file still runs against a build that has not
    // merged the matching app.rs changes yet.
    function applyNativeSettings() {
        const s = session.settings || {}
        if (typeof AppController.setWheelHoldMs === "function")
            AppController.setWheelHoldMs(Number(s.holdThresholdMs) || 280)
        if (typeof AppController.setWheelTriggerKey === "function")
            AppController.setWheelTriggerKey(String(s.triggerKey || "CapsLock"))
        if (typeof AppController.setWheelFollowCursor === "function")
            AppController.setWheelFollowCursor(String(s.mode).toLowerCase() === "cursor")
    }

    function shortcutStorage() {
        return {
            read: function () { return AppController.wheelShortcuts() },
            write: function (text) { AppController.setWheelShortcuts(text) }
        }
    }

    function reloadShortcuts() {
        const state = ShortcutStore.loadFrom(session.shortcutStorage())
        shortcutItems = state.items
        if (state.errors.length > 0)
            console.warn("WheelSession:", state.errors.join("; "))
    }

    function badgeText(value) {
        const n = Number(value) || 0
        return n > 0 ? String(n) : ""
    }

    function phonePage() {
        return {
            id: "phone",
            title: qsTr("手机功能"),
            items: [
                { id: "notifications", label: qsTr("通知"), icon: "bell", kind: "phone-module",
                  badge: badgeText(AppController.notificationsBadge) },
                { id: "messages", label: qsTr("消息"), icon: "messages", kind: "phone-module",
                  badge: badgeText(AppController.unreadMessagesBadge) },
                { id: "calls", label: qsTr("通话"), icon: "call", kind: "phone-module",
                  badge: badgeText(AppController.missedCallsBadge) },
                { id: "apps", label: qsTr("应用"), icon: "apps", kind: "phone-module",
                  badge: "" }
            ]
        }
    }

    function taskbarPage() {
        try {
            const snapshot = TaskbarModel.refresh(AppController)
            return TaskbarModel.buildPage(snapshot)
        } catch (e) {
            return {
                id: "taskbar", title: qsTr("任务栏应用"), items: [], empty: true,
                error: String(e),
                emptyTitle: qsTr("无法读取任务栏应用"),
                emptyHint: String(e)
            }
        }
    }

    function shortcutsPage() {
        try {
            return ShortcutStore.buildPage(shortcutItems, {})
        } catch (e) {
            return {
                id: "shortcuts", title: qsTr("系统快捷方式"), items: [], empty: true,
                error: String(e),
                emptyTitle: qsTr("无法读取系统快捷方式"),
                emptyHint: String(e)
            }
        }
    }

    function buildPages() {
        session.reloadSettings()
        session.reloadShortcuts()
        const pages = []
        const ids = WheelSettingsStore.enabledPageIds(settings)
        for (let i = 0; i < ids.length; i++) {
            if (ids[i] === "phone")
                pages.push(phonePage())
            else if (ids[i] === "taskbar")
                pages.push(taskbarPage())
            else if (ids[i] === "shortcuts")
                pages.push(shortcutsPage())
        }
        return pages
    }

    // The native hook reports physical pixels while setPointerOffset and the
    // dead zone/radius are logical. Convert each delta to logical pixels so
    // the feel is the same at 100%, 125% and 150%.
    function pointerDpr() {
        if (session.wheelWindow) {
            const dpr = Number(session.wheelWindow.devicePixelRatio || session.wheelWindow.windowDpr)
            if (isFinite(dpr) && dpr > 0)
                return dpr
        }
        return 1
    }
    function joystickRadius() {
        return Math.max(1, Number(session.settings.radius) || 252)
    }

    // ---- Window lifecycle ----
    function ensureWheelWindow() {
        if (session.wheelWindow)
            return session.wheelWindow
        const w = session.wheelComponent.createObject(session)
        if (!w) {
            console.warn("WheelSession: could not create QuickWheelWindow:", session.wheelComponent.errorString())
            return null
        }
        w.itemActivated.connect(session.onItemActivated)
        w.wheelHidden.connect(function () { session.wheelOpen = false })
        session.wheelWindow = w
        return w
    }

    function ensurePopupController() {
        if (session.popupController)
            return session.popupController
        const c = session.popupComponent.createObject(session)
        if (!c) {
            console.warn("WheelSession: could not create WheelPopupController:", session.popupComponent.errorString())
            return null
        }
        c.popupOpened.connect(function (moduleId) { session.popupOpened(moduleId) })
        c.popupClosed.connect(function (moduleId, reason) { session.popupClosed(moduleId, reason) })
        session.popupController = c
        return c
    }

    // ---- Native gesture entry points ----
    // cursorX/cursorY are the physical-pixel screen point the native hook
    // reports with Triggered. They are optional: an older bridge (or a
    // keyboard/phone trigger) may call trigger() with none, and the wheel then
    // falls back to screen-centre behaviour.
    function trigger(cursorX, cursorY) {
        if (session.wheelOpen)
            return
        const w = session.ensureWheelWindow()
        if (!w)
            return
        const pages = session.buildPages()
        if (pages.length === 0)
            return
        session.joystick = new WheelCore.JoystickVector(session.joystickRadius())
        const followCursor = String(session.settings.mode).toLowerCase() === "cursor"
        w.wheelMode = followCursor ? "cursor" : "screen"
        w.wheelRadius = Number(session.settings.radius) || 252
        w.deadZone = Number(session.settings.deadZone) || 64
        // The settings pane's "default phone module" pre-highlights that item
        // on the first (phone) page; it never opens a window by itself.
        w.defaultPhoneModule = String(session.settings.defaultPhoneModule || "")
        // The native hook reports physical pixels; QuickWheelWindow places the
        // overlay in logical pixels, so divide by the window's device pixel
        // ratio (the same conversion pointerMoved() uses). In screen mode the
        // anchor only picks the monitor; in cursor mode it centres the overlay.
        let ax = NaN
        let ay = NaN
        let px = Number(cursorX)
        let py = Number(cursorY)
        // Fall back to the bridge's trigger-origin getters so this still works
        // if the host keeps the signal argument-less (App.qml unchanged).
        if ((!isFinite(px) || !isFinite(py))
                && typeof AppController.wheelTriggerOriginX === "function"
                && typeof AppController.wheelTriggerOriginY === "function") {
            px = Number(AppController.wheelTriggerOriginX())
            py = Number(AppController.wheelTriggerOriginY())
        }
        if (isFinite(px) && isFinite(py)) {
            const dpr = session.pointerDpr()
            ax = px / dpr
            ay = py / dpr
        }
        w.showWheel(pages, 0, ax, ay)
        // Do not gate the gesture on QWindow.visible synchronously: some Qt
        // platform plugins only flip it when the window is exposed. The
        // wheelHidden signal is what ends the session.
        session.wheelOpen = true
    }

    function pointerMoved(dx, dy) {
        if (!session.wheelOpen || !session.wheelWindow)
            return
        if (!session.joystick)
            session.joystick = new WheelCore.JoystickVector(session.joystickRadius())
        const dpr = session.pointerDpr()
        session.joystick.add(dx / dpr, dy / dpr)
        session.wheelWindow.setPointerOffset(session.joystick.x, session.joystick.y)
    }

    function nextPage() {
        if (!session.wheelOpen || !session.wheelWindow)
            return
        session.wheelWindow.nextPage()
        if (session.joystick)
            session.joystick.reset()
        session.wheelWindow.setPointerOffset(0, 0)
    }

    function release() {
        if (!session.wheelWindow)
            return
        const activated = session.wheelOpen ? session.wheelWindow.activateCurrent() : false
        if (!activated && session.wheelWindow.visible)
            session.wheelWindow.cancel()
        if (session.joystick)
            session.joystick.reset()
    }

    function cancel() {
        if (session.wheelWindow)
            session.wheelWindow.cancel()
        if (session.joystick)
            session.joystick.reset()
        session.wheelOpen = false
    }

    // ---- Activation ----
    function currentItem(itemId) {
        if (!session.wheelWindow)
            return null
        const items = session.wheelWindow.currentItems
        if (!items)
            return null
        for (let i = 0; i < items.length; i++) {
            if (items[i] && String(items[i].id) === String(itemId))
                return items[i]
        }
        return null
    }

    function wheelAnchor() {
        if (!session.wheelWindow)
            return { x: NaN, y: NaN }
        return {
            x: session.wheelWindow.x + session.wheelWindow.width / 2,
            y: session.wheelWindow.y + session.wheelWindow.height / 2
        }
    }

    function onItemActivated(pageId, itemId) {
        if (pageId === "phone") {
            const c = session.ensurePopupController()
            if (!c)
                return
            const anchor = session.wheelAnchor()
            const moduleId = String(itemId)
            const deviceId = session.deviceId
            const deviceName = session.deviceName
            // activateCurrent() hides the wheel right after this signal;
            // give it that turn before the popup asks for keyboard focus.
            Qt.callLater(function () {
                c.open(moduleId, deviceId, deviceName, anchor.x, anchor.y)
            })
            return
        }
        if (pageId === "taskbar") {
            const item = session.currentItem(itemId)
            const result = TaskbarModel.activate(item || String(itemId), AppController)
            if (!result.ok)
                console.warn("WheelSession: taskbar app activation failed:", result.message)
            return
        }
        if (pageId === "shortcuts") {
            const result = ShortcutStore.launch(String(itemId), session.shortcutItems, AppController)
            if (!result.ok)
                console.warn("WheelSession: shortcut launch failed:", result.message)
            return
        }
    }

    // Called by the phone taskbar glyph (optional). Opens the same rootless
    // popup as the wheel without touching the main window.
    function openPhoneModule(moduleId) {
        const c = session.ensurePopupController()
        if (c)
            c.open(String(moduleId), session.deviceId, session.deviceName, NaN, NaN)
    }
}

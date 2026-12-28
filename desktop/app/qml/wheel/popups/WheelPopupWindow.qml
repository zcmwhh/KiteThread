// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import QtQuick.Effects
import app.nectarlink

// Rootless flyout shell for the phone modules of the wheel.
// ---------------------------------------------------------------------------
// INTEGRATION (lead)
//
// Use WheelPopupController.qml from App.qml; do not scatter createObject():
//
//     WheelPopupController { id: phonePopups }
//     phonePopups.open(moduleId, deviceId, deviceName, anchorX, anchorY)
//     phonePopups.close()
//
// moduleId is one of "notifications" | "messages" | "calls" | "apps" | "photos".
// `deviceId` / `deviceName` are the wheel's current phone (deviceId may be "":
// the popup still opens and shows its "pair your phone" state). anchorX /
// anchorY are logical screen coordinates (wheel centre or pointer); the popup
// sits next to them and is clamped to that screen's bounds.
//
// The controller creates ONE WheelPopupWindow, connects `closeRequested`, and
// calls destroy() when it fires. This file can also be used directly:
//
//   const p = Component.createObject(root, { moduleId: "calls", deviceId: id,
//       deviceName: name, popupWidth: 420, popupHeight: 620 })
//   p.closeRequested.connect(reason => p.destroy())
//   p.present(anchorX, anchorY)
//
// Every close path ends in `closeRequested(reason)`:
//   "escape" | "focusLoss" | "close" (header button) | "windowClose" |
//   "notActivated" | "programmatic" | anything the owner passes to dismiss().
// Esc and focus loss only work while the window is a top-level Qt.Tool with
// keyboard focus — we never set Qt.WindowDoesNotAcceptFocus. The window is
// frameless, has no taskbar button, stays on top, never shows or activates
// MainWindow and does not depend on it.
//
// Sizes: popupWidth / popupHeight are the visible panel; shadowMargin is
// extra transparent room around it for the drop shadow.
//
// Dragging: long-press (~350 ms) the header then drag moves the window; it is
// clamped to the screen's available work area and the position is remembered
// per module in wheel-settings.json (under "popupPositions"), so reopening a
// module restores where it was left.
// ---------------------------------------------------------------------------
Window {
    id: win
    // Right-to-left languages (Arabic) mirror the whole window.
    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    property string moduleId: ""
    property string deviceId: ""
    property string deviceName: ""

    // Visible panel size; the controller picks per-module defaults.
    property real popupWidth: 420
    property real popupHeight: 600
    // Transparent room around the panel for the shadow (also the window's
    // transparent hit area; keep it small).
    readonly property real shadowMargin: 22

    // Anchor point for present()/place(), in logical screen pixels.
    property real anchorX: 0
    property real anchorY: 0
    property bool hasAnchor: false
    property real anchorGap: 18
    property bool closeOnFocusLoss: true

    // Internal lifecycle state.
    property bool _closing: false
    property bool _opening: true
    property bool _everActive: false
    property int _activationTries: 0
    // True while the header long-press drag is moving the window; focus-loss
    // close is suppressed during that time so it can't dismiss mid-drag.
    property bool _dragging: false

    // The owner must release this window (destroy it) when this fires.
    signal closeRequested(string reason)

    readonly property string moduleTitle: moduleId === "notifications" ? qsTr("Notifications")
        : moduleId === "messages" ? qsTr("Messages")
        : moduleId === "calls" ? qsTr("Calls")
        : moduleId === "apps" ? qsTr("Apps")
        : moduleId === "photos" ? qsTr("Photos")
        : qsTr("Phone")
    readonly property string moduleIcon: moduleId === "notifications" ? Icons.bell
        : moduleId === "messages" ? Icons.messages
        : moduleId === "calls" ? Icons.call
        : moduleId === "apps" ? Icons.apps
        : moduleId === "photos" ? Icons.photo
        : Icons.phone
    readonly property string contentUrl: moduleId === "notifications" ? Qt.resolvedUrl("WheelNotificationsPopup.qml")
        : moduleId === "messages" ? Qt.resolvedUrl("WheelMessagesPopup.qml")
        : moduleId === "calls" ? Qt.resolvedUrl("WheelCallsPopup.qml")
        : moduleId === "apps" ? Qt.resolvedUrl("WheelAppsPopup.qml")
        : moduleId === "photos" ? Qt.resolvedUrl("WheelPhotosPopup.qml")
        : ""

    width: Math.round(popupWidth + shadowMargin * 2)
    height: Math.round(popupHeight + shadowMargin * 2)
    visible: false
    color: "transparent"
    title: moduleTitle + (deviceName.length > 0 ? " · " + deviceName : "") + " · KiteThread"
    // Qt.Tool: no taskbar button and no Alt-Tab entry. FramelessWindowHint: no
    // system title bar. StaysOnTop: above the app the wheel was used over.
    // NOT WindowDoesNotAcceptFocus: keyboard input (Esc, search, replies) must work.
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

    // Places the window beside the anchor and shows + activates it. Call this
    // once after the properties above are set (the controller does).
    function present(ax, ay) {
        if (typeof ax === "number" && !isNaN(ax) && typeof ay === "number" && !isNaN(ay)) {
            anchorX = ax
            anchorY = ay
            hasAnchor = true
        }
        _closing = false
        _everActive = false
        _activationTries = 0
        _opening = true
        place()
        show()
        raise()
        requestActivate()
        keyRoot.forceActiveFocus()
        activationRetry.restart()
        Qt.callLater(() => { if (win) win._opening = false })
    }

    // ---- Screen clamping + per-module remembered position ----------------
    //
    // The window (which includes shadowMargin of transparent room around the
    // visible panel) is kept inside the current screen's available work area,
    // so it can never be dragged off-screen or under the task bar. Each
    // module's last position is remembered in the existing wheel-settings.json
    // store (AppController.wheelSettings/setWheelSettings).
    function workArea(s) {
        const scr = s || win.screen || Screen
        // desktopAvailableWidth/Height exclude reserved areas (the task bar).
        // Their origin is taken as the screen's virtual origin, which is exact
        // for the default bottom/right task bar.
        const aw = scr.desktopAvailableWidth
        const ah = scr.desktopAvailableHeight
        return {
            x: scr.virtualX,
            y: scr.virtualY,
            w: (typeof aw === "number" && aw > 0) ? aw : scr.width,
            h: (typeof ah === "number" && ah > 0) ? ah : scr.height
        }
    }

    function screenForPoint(px, py) {
        const screens = Qt.application.screens
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i]
            if (px >= s.virtualX && px < s.virtualX + s.width
                    && py >= s.virtualY && py < s.virtualY + s.height)
                return s
        }
        return null
    }

    // Clamp a window top-left (px, py) into the work area of screen `s`.
    function clampToScreen(px, py, s) {
        const a = workArea(s)
        const maxX = a.x + a.w - win.width
        const maxY = a.y + a.h - win.height
        return {
            x: Math.round(Math.max(a.x, Math.min(maxX, px))),
            y: Math.round(Math.max(a.y, Math.min(maxY, py)))
        }
    }

    // Raw wheel-settings object (or null when unreadable); never throws.
    function _wheelRoot() {
        const raw = AppController.wheelSettings()
        const text = String(raw == null ? "" : raw).replace(/^\uFEFF/, "").trim()
        if (!text)
            return null
        try {
            const parsed = JSON.parse(text)
            if (parsed && typeof parsed === "object" && !Array.isArray(parsed))
                return parsed
        } catch (e) {}
        return null
    }

    function rememberedPosition(id) {
        if (!id)
            return null
        const root = _wheelRoot()
        const map = root ? root.popupPositions : null
        const p = map && typeof map === "object" ? map[id] : null
        if (p && typeof p.x === "number" && typeof p.y === "number"
                && isFinite(p.x) && isFinite(p.y))
            return { x: p.x, y: p.y }
        return null
    }

    // Merge this window's current position into the shared settings object so
    // the other keys (trigger key, pages, …) survive.
    function savePosition() {
        if (!win.moduleId)
            return
        const raw = AppController.wheelSettings()
        const text = String(raw == null ? "" : raw).replace(/^\uFEFF/, "").trim()
        let root = null
        if (text) {
            try {
                const parsed = JSON.parse(text)
                if (parsed && typeof parsed === "object" && !Array.isArray(parsed))
                    root = parsed
            } catch (e) {}
            // A non-empty but unreadable file: don't clobber the user's wheel
            // settings just to store a position.
            if (!root)
                return
        } else {
            // First run with no settings file yet: safe to create one.
            root = {}
        }
        if (!root.popupPositions || typeof root.popupPositions !== "object"
                || Array.isArray(root.popupPositions))
            root.popupPositions = {}
        root.popupPositions[win.moduleId] = { x: Math.round(win.x), y: Math.round(win.y) }
        AppController.setWheelSettings(JSON.stringify(root))
    }

    function place() {
        // A remembered position wins, clamped back onto a live screen (the
        // monitor may have been removed or resized since it was saved).
        const remembered = rememberedPosition(win.moduleId)
        if (remembered) {
            const target = screenForPoint(remembered.x + win.width / 2, remembered.y + win.height / 2)
                || screenForPoint(anchorX, anchorY) || win.screen || Screen
            const c = clampToScreen(remembered.x, remembered.y, target)
            win.x = c.x
            win.y = c.y
            return
        }

        let s = null
        if (hasAnchor)
            s = screenForPoint(anchorX, anchorY)
        if (!s)
            s = win.screen || Screen
        const a = workArea(s)
        const margin = 10
        let px
        let py
        if (hasAnchor) {
            // Prefer the right of the wheel / pointer, flip to the left when
            // there is no room; centre vertically on the anchor.
            px = anchorX + anchorGap
            if (px + win.width > a.x + a.w - margin)
                px = anchorX - anchorGap - win.width
            py = anchorY - win.height / 2
        } else {
            px = a.x + Math.round((a.w - win.width) / 2)
            py = a.y + Math.round((a.h - win.height) / 2)
        }
        // Always keep the whole window in that screen's work area (negative
        // coordinates included, for monitors left of / above the primary one).
        px = Math.max(a.x + margin, Math.min(a.x + a.w - margin - win.width, px))
        py = Math.max(a.y + margin, Math.min(a.y + a.h - margin - win.height, py))
        win.x = Math.round(px)
        win.y = Math.round(py)
    }

    // The one close path. Hides first, then tells the owner to destroy us.
    function dismiss(reason) {
        if (_closing)
            return
        _closing = true
        activationRetry.stop()
        blurTimer.stop()
        hide()
        closeRequested(String(reason || "close"))
    }

    onActiveChanged: {
        if (active) {
            const firstActivation = !_everActive
            _everActive = true
            blurTimer.stop()
            activationRetry.stop()
            if (firstActivation && contentLoader.item
                    && typeof contentLoader.item.takeInitialFocus === "function")
                contentLoader.item.takeInitialFocus()
        } else if (_everActive && !_closing && closeOnFocusLoss) {
            // A short grace lets the wheel window hand focus over during the
            // same selection (avoids closing before the popup ever settles).
            blurTimer.restart()
        }
    }

    // Alt+F4, the task-switcher, the OS: let the close through and hand the
    // release to the owner (destroy() is deferred, so the close event finishes).
    onClosing: (close) => {
        if (!_closing) {
            _closing = true
            activationRetry.stop()
            blurTimer.stop()
            closeRequested("windowClose")
        }
        close.accepted = true
    }

    // Some Windows setups do not hand over foreground focus on the first
    // requestActivate() (the wheel window may still be closing). Retry briefly,
    // then give up with "notActivated" rather than leave a zombie popup.
    Timer {
        id: activationRetry
        interval: 140
        repeat: true
        onTriggered: {
            if (win._closing || win.active) {
                stop()
                return
            }
            win._activationTries++
            if (win._activationTries > 12) {
                stop()
                win.dismiss("notActivated")
                return
            }
            win.requestActivate()
            keyRoot.forceActiveFocus()
        }
    }

    // Focus loss closes. 140 ms grace: focus can bounce while the popup is
    // being shown / the wheel window is being hidden.
    Timer {
        id: blurTimer
        interval: 140
        onTriggered: {
            if (!win.active && win._everActive && !win._closing && win.closeOnFocusLoss
                    && !win._dragging)
                win.dismiss("focusLoss")
        }
    }

    // ---- Drop shadow + themed rounded panel ----
    // A hidden rounded rect is the shadow source; the visible panel is drawn
    // on top of it. (Plain Window, like the pages, so all theme tokens apply.)
    Rectangle {
        id: shadowShape
        x: win.shadowMargin
        y: win.shadowMargin + 3
        width: win.popupWidth
        height: win.popupHeight
        radius: Theme.graphite ? Theme.radiusLg : Theme.radiusXl
        color: panel.color
        visible: false
        layer.enabled: true
    }

    MultiEffect {
        anchors.fill: shadowShape
        source: shadowShape
        z: 1
        shadowEnabled: true
        shadowColor: Theme.dark ? "#99000000" : "#59000000"
        shadowBlur: 0.8
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 3
        shadowOpacity: 1.0
    }

    FocusScope {
        id: keyRoot
        anchors.fill: parent
        z: 2
        focus: true
        Accessible.role: Accessible.Dialog
        Accessible.name: win.moduleTitle

        // Esc closes. Not a Shortcut: the notification sheets have their own
        // "Esc" Shortcut while open and would make a window-level Shortcut
        // ambiguous. Key events propagate here from any focused child that
        // did not consume them.
        Keys.onEscapePressed: (event) => {
            event.accepted = true
            win.dismiss("escape")
        }

        Rectangle {
            id: panel
            x: win.shadowMargin
            y: win.shadowMargin
            z: 2
            width: win.popupWidth
            height: win.popupHeight
            radius: Theme.graphite ? Theme.radiusLg : Theme.radiusXl
            color: Theme.surface
            border.width: 1
            border.color: Theme.outlineVariant
            clip: true

            // Intro, matching Sheet: fade + a small spring-free rise. No
            // animation with reduced motion.
            opacity: win._opening ? 0 : 1
            scale: win._opening && !Theme.reduceMotion ? 0.975 : 1
            transformOrigin: Item.Center
            Behavior on opacity {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Theme.fadeNormal; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Theme.fadeNormal; easing.type: Easing.OutCubic }
            }

            // ---- Header: module badge + title + phone name + close ----
            Item {
                id: header
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 58

                // Long-press (~350 ms) on the empty header, then drag, moves the
                // whole window, clamped to the screen's work area. Declared
                // first and at z:-1 so the badge, title and (crucially) the
                // close button stay on top and win normal clicks. Short presses
                // never start a drag. Only win.x / win.y change here — focus,
                // closeOnFocusLoss and the close lifecycle are untouched, and a
                // position change does not blur the window.
                MouseArea {
                    id: headerDragArea
                    anchors.fill: parent
                    z: -1
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true
                    hoverEnabled: true
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                    property bool dragging: false
                    property point pressGlobal
                    property real startWinX: 0
                    property real startWinY: 0

                    onPressed: (mouse) => {
                        headerDragArea.dragging = false
                        win._dragging = false
                        headerDragArea.pressGlobal = headerDragArea.mapToGlobal(mouse.x, mouse.y)
                        headerDragArea.startWinX = win.x
                        headerDragArea.startWinY = win.y
                        headerLongPress.restart()
                    }
                    onPositionChanged: (mouse) => {
                        if (!headerDragArea.dragging || !headerDragArea.pressed)
                            return
                        // mapToGlobal gives the absolute cursor position, so the
                        // move stays stable even though the window moves under
                        // the pointer (local mouse.x would feed back). Clamp the
                        // target into the work area of the screen under the
                        // cursor, so dragging across monitors works and the
                        // window never leaves the screen or covers the task bar.
                        const at = headerDragArea.mapToGlobal(mouse.x, mouse.y)
                        const target = win.screenForPoint(at.x, at.y) || win.screen
                        const c = win.clampToScreen(
                            headerDragArea.startWinX + (at.x - headerDragArea.pressGlobal.x),
                            headerDragArea.startWinY + (at.y - headerDragArea.pressGlobal.y),
                            target)
                        win.x = c.x
                        win.y = c.y
                    }
                    onReleased: {
                        const wasDragging = headerDragArea.dragging
                        headerLongPress.stop()
                        headerDragArea.dragging = false
                        win._dragging = false
                        if (wasDragging)
                            win.savePosition()
                    }
                    onCanceled: {
                        const wasDragging = headerDragArea.dragging
                        headerLongPress.stop()
                        headerDragArea.dragging = false
                        win._dragging = false
                        if (wasDragging)
                            win.savePosition()
                    }

                    Timer {
                        id: headerLongPress
                        interval: 350
                        repeat: false
                        onTriggered: {
                            if (!headerDragArea.pressed)
                                return
                            // Re-anchor when the drag actually starts so any
                            // movement during the hold does not make it jump.
                            headerDragArea.startWinX = win.x
                            headerDragArea.startWinY = win.y
                            headerDragArea.pressGlobal = headerDragArea.mapToGlobal(headerDragArea.mouseX, headerDragArea.mouseY)
                            headerDragArea.dragging = true
                            win._dragging = true
                        }
                    }
                }

                Rectangle {
                    id: moduleBadge
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    height: 34
                    radius: Theme.radiusMd
                    color: Theme.secondaryContainer

                    Icon {
                        anchors.centerIn: parent
                        size: 18
                        name: win.moduleIcon
                        color: Theme.secondaryContainerContent
                    }
                }

                Column {
                    anchors.left: moduleBadge.right
                    anchors.leftMargin: 10
                    anchors.right: closeButton.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Txt {
                        width: parent.width
                        role: "title"
                        elide: Text.ElideRight
                        text: win.moduleTitle
                    }

                    Txt {
                        width: parent.width
                        role: "caption"
                        muted: true
                        elide: Text.ElideRight
                        text: win.deviceName.length > 0 ? win.deviceName : qsTr("No phone selected")
                    }
                }

                IconButton {
                    id: closeButton
                    objectName: "wheelPopupCloseButton"
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36
                    height: 36
                    iconPath: Icons.close
                    label: qsTr("Close")
                    onClicked: win.dismiss("close")
                }
            }

            Rectangle {
                id: headerRule
                anchors.top: header.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                height: 1
                color: Theme.outlineVariant
                opacity: 0.7
            }

            // ---- Module content: the four Wheel*Popup.qml files ----
            Loader {
                id: contentLoader
                anchors.top: headerRule.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                anchors.topMargin: 10
                anchors.bottomMargin: 14
                source: win.contentUrl
                onStatusChanged: if (status === Loader.Error)
                    console.warn("WheelPopupWindow: could not load", win.contentUrl)
                onLoaded: {
                    if (item) {
                        // Bind (not just assign): createObject() may set moduleId
                        // before deviceId, which would load us one value too early.
                        item.deviceId = Qt.binding(() => win.deviceId)
                        item.deviceName = Qt.binding(() => win.deviceName)
                    }
                }
            }
        }
    }
}

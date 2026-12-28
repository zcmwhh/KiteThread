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
    title: moduleTitle + (deviceName.length > 0 ? " · " + deviceName : "") + " · NectarLink"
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

    function place() {
        const screens = Qt.application.screens
        let s = Screen
        if (hasAnchor) {
            for (let i = 0; i < screens.length; i++) {
                const cand = screens[i]
                if (anchorX >= cand.virtualX && anchorX < cand.virtualX + cand.width
                        && anchorY >= cand.virtualY && anchorY < cand.virtualY + cand.height) {
                    s = cand
                    break
                }
            }
        }
        const w = win.width
        const h = win.height
        const margin = 10
        const left = s.virtualX
        const top = s.virtualY
        let px
        let py
        if (hasAnchor) {
            // Prefer the right of the wheel / pointer, flip to the left when
            // there is no room; centre vertically on the anchor.
            px = anchorX + anchorGap
            if (px + w > left + s.width - margin)
                px = anchorX - anchorGap - w
            py = anchorY - h / 2
        } else {
            px = left + Math.round((s.width - w) / 2)
            py = top + Math.round((s.height - h) / 2)
        }
        // Always keep the whole window on that screen (negative coordinates
        // included, for monitors left of / above the primary one).
        px = Math.max(left + margin, Math.min(left + s.width - margin - w, px))
        py = Math.max(top + margin, Math.min(top + s.height - margin - h, py))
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
            if (!win.active && win._everActive && !win._closing && win.closeOnFocusLoss)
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
                // whole window. Declared first and at z:-1 so the badge, title
                // and (crucially) the close button stay on top and win normal
                // clicks. Short presses never start a drag. Only win.x / win.y
                // change here — focus, closeOnFocusLoss and the close lifecycle
                // are untouched, and a position change does not blur the window.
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
                        // the pointer (local mouse.x would feed back).
                        const at = headerDragArea.mapToGlobal(mouse.x, mouse.y)
                        win.x = Math.round(headerDragArea.startWinX + (at.x - headerDragArea.pressGlobal.x))
                        win.y = Math.round(headerDragArea.startWinY + (at.y - headerDragArea.pressGlobal.y))
                    }
                    onReleased: {
                        headerLongPress.stop()
                        headerDragArea.dragging = false
                    }
                    onCanceled: {
                        headerLongPress.stop()
                        headerDragArea.dragging = false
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

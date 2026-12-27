// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Owns the ONE rootless phone popup of the wheel.
// ---------------------------------------------------------------------------
// LEAD INTEGRATION (App.qml)
//
//   import QtQml           // QtObject / Component are already imported there
//   ...
//   WheelPopupController {
//       id: phonePopups
//   }
//
//   // When the wheel selects a phone module (moduleId is fixed):
//   //   "notifications" | "messages" | "calls" | "apps" | "photos"
//   phonePopups.open("notifications", deviceId, deviceName, anchorX, anchorY)
//
//   // Optional explicit close (normal closing is automatic):
//   phonePopups.close()
//
// - `deviceId` is the wheel's current phone; pass "" when none is paired —
//   the popup still opens and shows its no-device state. `deviceName` is only
//   display text. `anchorX`/`anchorY` are logical screen coordinates of the
//   wheel centre (or the pointer); omit them (or pass NaN) to centre on the
//   primary screen.
// - Only one popup exists at a time. open() for another module (or the same
//   one) replaces the previous popup.
// - Esc, focus loss, the header close button and an OS window close all end
//   in popupClosed(moduleId, reason); the WheelPopupWindow is destroyed right
//   there. `popupClosed` is for logging/state only, no action is required.
// - preferredWidth / preferredHeight (optional, > 0) override the per-module
//   panel size for every popup opened afterwards.
//
// Nothing here touches AppController.currentPage, the main window, the
// notification filters, or the already-mirrored phone app windows.
// ---------------------------------------------------------------------------
QtObject {
    id: controller

    // The live WheelPopupWindow (null when closed). Do not hold on to it.
    property var popup: null
    readonly property bool opened: popup !== null
    readonly property string moduleId: popup ? popup.moduleId : ""
    readonly property string deviceId: popup ? popup.deviceId : ""
    readonly property string deviceName: popup ? popup.deviceName : ""

    // 0 = use the module default below.
    property real preferredWidth: 0
    property real preferredHeight: 0

    signal popupOpened(string moduleId)
    signal popupClosed(string moduleId, string reason)

    function isModule(id) {
        return id === "notifications" || id === "messages" || id === "calls"
            || id === "apps" || id === "photos"
    }

    // Panel size (shadow excluded), sized for a compact flyout.
    function moduleSize(id) {
        if (id === "messages")
            return ({ width: 440, height: 620 })
        if (id === "calls")
            return ({ width: 420, height: 620 })
        if (id === "apps")
            return ({ width: 440, height: 600 })
        if (id === "photos")
            return ({ width: 440, height: 620 })
        return ({ width: 420, height: 600 })
    }

    function open(moduleId, deviceId, deviceName, anchorX, anchorY) {
        if (!isModule(moduleId)) {
            console.warn("WheelPopupController: unknown moduleId:", moduleId)
            return
        }
        if (popup) {
            // Replace: take the old one down before creating the new one.
            // A stale closeRequested from it is ignored (see _onCloseRequested).
            const old = popup
            popup = null
            old.hide()
            old.destroy()
        }
        const size = moduleSize(moduleId)
        const w = preferredWidth > 0 ? preferredWidth : size.width
        const h = preferredHeight > 0 ? preferredHeight : size.height
        const p = popupComponent.createObject(controller, {
            "moduleId": moduleId,
            "deviceId": deviceId || "",
            "deviceName": deviceName || "",
            "popupWidth": w,
            "popupHeight": h
        })
        if (!p) {
            console.warn("WheelPopupController: could not create the popup")
            return
        }
        // Capture p in a closure: a close signal from an already replaced
        // popup must never release the current one.
        p.closeRequested.connect(function (reason) { controller._onCloseRequested(p, reason) })
        popup = p
        p.present(anchorX, anchorY)
        controller.popupOpened(moduleId)
    }

    function close() {
        if (popup)
            popup.dismiss("programmatic")
    }

    // The popup has already hidden itself; release it and forget it.
    function _onCloseRequested(p, reason) {
        if (!p || p !== popup)
            return
        popup = null
        const id = p.moduleId
        p.destroy()
        controller.popupClosed(id, reason)
    }

    readonly property Component popupComponent: Component {
        WheelPopupWindow {}
    }
}

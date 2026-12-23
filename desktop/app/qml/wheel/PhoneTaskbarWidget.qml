// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import app.nectarlink

// ── PhoneTaskbarWidget ─────────────────────────────────────────────────────
//
// A 28 px phone + battery glyph with a compact hover tooltip, placed at the
// bottom-right of the desktop's available area (next to the system status
// icons) on the primary or a chosen screen. It is an ordinary topmost
// frameless tool window, NOT a Windows notification-area icon: it never
// registers a notification-area/tray icon or calls any Win32 tray API, adds
// no taskbar button, and NectarLink still has exactly one application tray
// icon.
//
// Why an overlay: Qt exposes no API for a foreign process to read the tray
// icons' rectangles or insert itself into that row. The spot is therefore
// approximated from the screen's work area (AppController.shelfWorkArea,
// which wraps QScreen::availableGeometry per screen in logical pixels) plus
// the tunable edgeOffset/taskbarGap. It does not take part in taskbar
// overflow or auto-hide. A full-screen app can sit under it: the lead can
// hide it through `suppressed`. Auto-hide, top/side taskbars, and taskbar
// layout changes are not tracked live; availableGeometry is re-read when the
// screens change, when the window is shown, or when placementRevision is
// bumped. Qt's Screen attached type has no availableGeometry property, and
// desktopAvailableWidth/Height spans the virtual desktop, hence the
// existing per-screen helper above.
//
// ── Lead integration (App.qml; do not change MainWindow/tray for this) ────
//
// 1. QML registration: add "qml/wheel/PhoneTaskbarWidget.qml" to the `QML`
//    list in desktop/app/build.rs. No image, font, qrc or C++ entry is
//    needed. Until that line exists the type is not in the QML module.
//
// 2. Load it from App.qml's root QtObject with a Component, e.g.:
//
//      readonly property Component phoneTaskbarComponent: Component {
//          PhoneTaskbarWidget {}
//      }
//      property var phoneTaskbarWidget: null
//      function syncPhoneTaskbarWidget() {
//          if (app.phoneTaskbarWidget)
//              return
//          const w = app.phoneTaskbarComponent.createObject(app)
//          if (!w) {
//              console.warn("PhoneTaskbarWidget createObject failed")
//              return
//          }
//          w.deviceName = Qt.binding(() => app.taskbarPhoneName)
//          w.batteryPercent = Qt.binding(() => app.taskbarPhoneBattery)
//          w.charging = Qt.binding(() => app.taskbarPhoneCharging)
//          w.transport = Qt.binding(() => app.taskbarPhonePath)
//          w.lightMode = Qt.binding(() => !AppController.systemDark)
//          w.showWhenDisconnected = Qt.binding(() => app.taskbarPhoneAlwaysShow)
//          w.edgeOffset = Qt.binding(() => app.taskbarPhoneEdgeOffset)
//          w.taskbarGap = Qt.binding(() => app.taskbarPhoneGap)
//          w.suppressed = Qt.binding(() => app.taskbarPhoneSuppressed)
//          // Keep this assignment last, so the window only appears once the
//          // other bindings above are in place.
//          w.connected = Qt.binding(() => app.taskbarPhoneOnline)
//          w.onClicked.connect(() => { /* lead wires this */ })
//          w.onMenuRequested.connect((screenX, screenY) => { /* lead wires this */ })
//          app.phoneTaskbarWidget = w
//      }
//
//    Call syncPhoneTaskbarWidget() at startup (or when the user enables the
//    option). Using Component.createObject, as App.qml already does for its
//    other helper windows, avoids a Window hidden under a Loader (see
//    ShelfEdgeIndicator's note). Destroy it or set `suppressed` to hide it.
//
// 3. Exact data: AppController has no direct battery/connection property.
//    Bind from the `DeviceList` singleton, which is a list model, not an
//    object with `.battery`: App.qml must read roles by row. The row is
//    AppController.currentDevice; clamp it. Role names and their meanings in
//    desktop/app/src/bridge/devices.rs:
//      name     string, nickname or device name (NOT "deviceName", which is the id)
//      online   bool   -> connected
//      path     string -> transport: "lan" | "usb" | "usbnet" | "bluetooth"
//                                  | "relay" | "connecting" | "offline"
//      battery  int    -> batteryPercent: 0..100, -1 when unknown
//      charging bool   -> charging
//    Re-evaluate after every row change: read DeviceList.revision inside each
//    binding (roleAt() is an invokable and doesn't itself notify). Example:
//
//      readonly property int taskbarPhoneRow: {
//          DeviceList.revision
//          DeviceList.count
//          return DeviceList.count > 0
//              ? Math.min(Math.max(0, AppController.currentDevice),
//                         DeviceList.count - 1) : -1
//      }
//      function taskbarRole(role, fallback) {
//          DeviceList.revision
//          const row = taskbarPhoneRow
//          if (row < 0 || DeviceList.revision < 0)
//              return fallback
//          const value = DeviceList.roleAt(row, role)
//          return value === undefined || value === null ? fallback : value
//      }
//      readonly property string taskbarPhoneName: String(taskbarRole("name", "") || "")
//      readonly property bool taskbarPhoneOnline: Boolean(taskbarRole("online", false))
//      readonly property int taskbarPhoneBattery: Number(taskbarRole("battery", -1))
//      readonly property bool taskbarPhoneCharging: Boolean(taskbarRole("charging", false))
//      readonly property string taskbarPhonePath: String(taskbarRole("path", "") || "")
//
//    `taskbarPhoneAlwaysShow`, `taskbarPhoneEdgeOffset`, `taskbarPhoneGap`,
//    `taskbarPhoneSuppressed` are lead/Preferences values (not existing yet).
//    `lightMode: !AppController.systemDark` follows Windows' taskbar theme;
//    true means dark ink on a light taskbar.
//
// ── Public interface ──────────────────────────────────────────────────────
// Inputs (bind them; the widget never polls):
//   deviceName             string  tooltip name
//   batteryPercent         int     0..100, -1 = unknown -> empty outline
//   charging               bool    draws the bolt while connected
//   connected              bool    false draws the gray state
//   transport              string  source role "path"; mapped in connectionText()
//   lightMode              bool    true = light taskbar (dark ink)
//   showWhenDisconnected   bool    default false; true shows the gray icon
//                                  while disconnected
//   suppressed             bool    default false; external hide (e.g. fullscreen)
//   screenIndex            int     -1 = primary (screens[0]); else screen list index
//   edgeOffset             real    logical px from the available area's right
//                                  edge to the window's right edge (default 236)
//   taskbarGap             real    logical px from the available area's bottom
//                                  edge to the window's bottom edge (default 4).
//                                  Positive lifts it; negative moves down into a
//                                  bottom taskbar (clamped to the full screen).
//   iconSize               int     phone glyph size in logical px (default 28)
//   hitPadding             int     transparent margin on each side (default 6)
//   lowBatteryThreshold    int     percent at or below which it highlights (20)
//   tooltipDelayMs         int     hover delay in ms (default 400)
//   tooltipWidth           int     tooltip width in logical px (default 232)
//   placementRevision      int     bump to re-read the work area (also bumped
//                                  on screensChanged and when the window shows)
// Read-only:
//   lowBattery             bool    connected && 0 <= batteryPercent <= threshold
//   visible                bound to !suppressed && (connected ||
//                                  showWhenDisconnected); do not assign it.
// Signals:
//   clicked()                              left click; no window is opened here
//   menuRequested(screenX, screenY)        right click, logical screen coords
//                                          (widgetWindow.x + mouse.x, ...)
//
// Positioning: targetScreen comes from Qt.application.screens using
// screenIndex; its work area is the existing AppController.shelfWorkArea(
// sx, sy, sw, sh) helper (QScreen::availableGeometry() of the screen the
// rect overlaps most, in Qt's logical pixels). Qt 6 QScreen geometry and
// QWindow x/y/width/height are logical/DIP quantities, including per-monitor
// DPI setups; no manual devicePixelRatio multiplication is done. The x/y
// bindings depend on screen geometry, placementRevision, and their own size.
// A one-shot hover Timer is the only timer; there is no state polling.

Window {
    id: widgetWindow
    objectName: "phoneTaskbarWidget"
    title: qsTr("NectarLink phone status")

    // ---- public model (bind these from App.qml) ----
    property string deviceName: ""
    property int batteryPercent: -1
    property bool charging: false
    property bool connected: false
    property string transport: ""
    property bool lightMode: false

    // ---- public appearance / placement ----
    property bool showWhenDisconnected: false
    property bool suppressed: false
    property int screenIndex: -1
    property real edgeOffset: 236
    property real taskbarGap: 4
    property int iconSize: 28
    property int hitPadding: 6
    property int lowBatteryThreshold: 20
    property int tooltipDelayMs: 400
    property int tooltipWidth: 232
    property int placementRevision: 0

    signal clicked()
    signal menuRequested(real screenX, real screenY)

    // A tool window has no taskbar button. WindowDoesNotAcceptFocus keeps
    // clicks/hover from activating NectarLink (or the window under the tray).
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    width: widgetWindow.iconSize + widgetWindow.hitPadding * 2
    height: widgetWindow.iconSize + widgetWindow.hitPadding * 2
    visible: !widgetWindow.suppressed
        && (widgetWindow.connected || widgetWindow.showWhenDisconnected)

    // ---- derived state ----
    readonly property bool lowBattery: widgetWindow.connected
        && widgetWindow.batteryPercent >= 0
        && widgetWindow.batteryPercent <= widgetWindow.lowBatteryThreshold
    readonly property bool _hasBattery: widgetWindow.batteryPercent >= 0
    readonly property real _batteryFraction: _hasBattery
        ? Math.max(0, Math.min(1, widgetWindow.batteryPercent / 100)) : 0
    readonly property int _shownPercent: _hasBattery
        ? Math.min(100, Math.round(widgetWindow.batteryPercent)) : -1
    readonly property string _displayName: widgetWindow.deviceName.length > 0
        ? widgetWindow.deviceName : qsTr("Phone")
    readonly property string _batteryText: _hasBattery
        ? qsTr("%1%").arg(_shownPercent) : qsTr("Battery —")
    readonly property string _statusLine: connectionText() + " · " + _batteryText
        + ((widgetWindow.connected && widgetWindow.charging)
           ? " · " + qsTr("Charging") : "")
    property bool _tooltipShown: false

    readonly property color _baseInk: widgetWindow.lightMode ? "#1B1B1B" : "#F4F4F4"
    readonly property color _mutedInk: widgetWindow.lightMode ? "#8A8A8A" : "#A0A0A0"
    readonly property color _accent: widgetWindow.lightMode ? "#0067C0" : "#60CDFF"
    readonly property color _lowInk: widgetWindow.lightMode ? "#C42B1C" : "#FF8A8A"
    readonly property color _inkColor: !widgetWindow.connected ? _mutedInk
        : (widgetWindow.lowBattery ? _lowInk : _baseInk)
    readonly property color _fillColor: !widgetWindow.connected ? _mutedInk
        : (widgetWindow.lowBattery ? _lowInk
           : (widgetWindow.charging ? _accent : _baseInk))
    readonly property color _boltColor: widgetWindow.lowBattery ? _lowInk : _accent

    function connectionText() {
        if (!widgetWindow.connected)
            return widgetWindow.transport === "connecting"
                ? qsTr("Connecting…") : qsTr("Offline")
        switch (widgetWindow.transport) {
        case "lan":
        case "wifi":
            return qsTr("Wi‑Fi")
        case "usb":
            return qsTr("USB")
        case "usbnet":
            return qsTr("USB network")
        case "bluetooth":
            return qsTr("Bluetooth")
        case "relay":
            return qsTr("Away")
        default:
            return qsTr("Connected")
        }
    }

    // ---- target screen and its work area (logical pixels) ----
    readonly property var targetScreen: {
        widgetWindow.placementRevision
        const screens = Qt.application.screens
        if (!screens || screens.length === 0)
            return null
        const index = Math.round(widgetWindow.screenIndex)
        return screens[index >= 0 && index < screens.length ? index : 0]
    }

    // Per-screen QScreen::availableGeometry() through the existing helper;
    // the full screen rect is the fallback if the helper isn't available.
    readonly property rect _workAreaRect: {
        widgetWindow.placementRevision
        const s = widgetWindow.targetScreen
        if (!s)
            return Qt.rect(0, 0, 0, 0)
        try {
            const raw = AppController.shelfWorkArea(Math.round(s.virtualX),
                                                    Math.round(s.virtualY),
                                                    Math.round(s.width),
                                                    Math.round(s.height))
            const area = JSON.parse(raw)
            if (area && area.length === 4 && area[2] > 0 && area[3] > 0)
                return Qt.rect(area[0], area[1], area[2], area[3])
        } catch (e) {
            // Empty/malformed helper result: use the whole screen below.
        }
        return Qt.rect(s.virtualX, s.virtualY, s.width, s.height)
    }

    // Anchor to the work area's bottom-right corner. Clamping uses the full
    // screen so a negative taskbarGap (overlaying a bottom taskbar) still works.
    x: {
        widgetWindow.placementRevision
        const s = widgetWindow.targetScreen
        const area = widgetWindow._workAreaRect
        if (!s || s.width <= 0)
            return 0
        const wanted = area.x + area.width - widgetWindow.width - widgetWindow.edgeOffset
        const left = s.virtualX
        const right = s.virtualX + s.width - widgetWindow.width
        return Math.round(Math.min(Math.max(left, wanted), Math.max(left, right)))
    }
    y: {
        widgetWindow.placementRevision
        const s = widgetWindow.targetScreen
        const area = widgetWindow._workAreaRect
        if (!s || s.height <= 0)
            return 0
        const wanted = area.y + area.height - widgetWindow.height - widgetWindow.taskbarGap
        const top = s.virtualY
        const bottom = s.virtualY + s.height - widgetWindow.height
        return Math.round(Math.min(Math.max(top, wanted), Math.max(top, bottom)))
    }

    onVisibleChanged: {
        if (!visible) {
            hoverTimer.stop()
            widgetWindow._tooltipShown = false
        }
        // Re-read the work area on show (a taskbar may have changed while hidden).
        widgetWindow.placementRevision += 1
    }

    Connections {
        target: Qt.application
        function onScreensChanged() { widgetWindow.placementRevision += 1 }
    }

    // ---- glyph: a 28-unit phone outline with battery fill ----
    Item {
        id: glyph
        width: 28
        height: 28
        anchors.centerIn: parent
        scale: widgetWindow.iconSize / 28.0

        // Static low-battery halo: a highlight, not a blinking animation.
        Rectangle {
            visible: widgetWindow.lowBattery
            x: 1.4
            y: -0.6
            width: 18.2
            height: 29.2
            radius: 6
            color: "transparent"
            border.width: 1.2
            border.color: widgetWindow._lowInk
            opacity: 0.4
            antialiasing: true
        }

        Rectangle {
            id: phoneBody
            x: 4
            y: 2
            width: 13
            height: 24
            radius: 4
            color: "transparent"
            border.width: 1.5
            border.color: widgetWindow._inkColor
            antialiasing: true
        }

        Rectangle {
            id: batteryFill
            x: 6.5
            width: 8
            height: widgetWindow._batteryFraction * 17.0
            y: 23.5 - height
            radius: Math.min(1.4, height / 2)
            color: widgetWindow._fillColor
            visible: height > 0.01
            antialiasing: true
        }

        // The tiny top speaker keeps the outline reading as a phone.
        Rectangle {
            x: 8.5
            y: 4.0
            width: 4
            height: 1.2
            radius: 0.6
            color: widgetWindow._inkColor
            antialiasing: true
        }

        Shape {
            id: chargingBolt
            visible: widgetWindow.connected && widgetWindow.charging
            x: 16.6
            y: 5.0
            width: 10
            height: 16
            antialiasing: true

            ShapePath {
                fillColor: widgetWindow._boltColor
                strokeColor: "transparent"
                strokeWidth: 0
                startX: 6.2
                startY: 0
                PathLine { x: 0.8; y: 8.8 }
                PathLine { x: 4.6; y: 8.8 }
                PathLine { x: 3.2; y: 15.5 }
                PathLine { x: 9.4; y: 6.3 }
                PathLine { x: 5.6; y: 6.3 }
                PathLine { x: 6.2; y: 0 }
            }
        }
    }

    // One-shot hover delay only; state never polls.
    Timer {
        id: hoverTimer
        interval: widgetWindow.tooltipDelayMs
        repeat: false
        onTriggered: {
            if (pointer.containsMouse && widgetWindow.visible)
                widgetWindow._tooltipShown = true
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        z: 1
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: widgetWindow._displayName
        Accessible.description: widgetWindow._statusLine
        Accessible.onPressAction: widgetWindow.clicked()

        onEntered: {
            if (widgetWindow.tooltipDelayMs <= 0)
                widgetWindow._tooltipShown = true
            else
                hoverTimer.restart()
        }
        onExited: {
            hoverTimer.stop()
            widgetWindow._tooltipShown = false
        }
        onCanceled: {
            hoverTimer.stop()
            widgetWindow._tooltipShown = false
        }
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                hoverTimer.stop()
                widgetWindow._tooltipShown = false
                widgetWindow.menuRequested(widgetWindow.x + mouse.x,
                                            widgetWindow.y + mouse.y)
            } else if (mouse.button === Qt.LeftButton) {
                widgetWindow.clicked()
            }
        }
    }

    // ---- compact hover tooltip: its own non-activating, input-transparent window ----
    Window {
        id: tooltipWindow
        objectName: "phoneTaskbarWidgetTooltip"
        title: qsTr("NectarLink phone status")
        flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
            | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        color: "transparent"
        visible: widgetWindow.visible && widgetWindow._tooltipShown
        width: widgetWindow.tooltipWidth
        height: Math.ceil(tooltipColumn.implicitHeight) + 20

        x: {
            const s = widgetWindow.targetScreen
            if (!s)
                return Math.round(widgetWindow.x)
            const centered = Math.round(widgetWindow.x
                                        + (widgetWindow.width - tooltipWindow.width) / 2)
            const left = s.virtualX + 8
            const right = s.virtualX + s.width - tooltipWindow.width - 8
            return Math.round(Math.min(Math.max(left, centered), Math.max(left, right)))
        }
        y: {
            const s = widgetWindow.targetScreen
            const above = Math.round(widgetWindow.y - tooltipWindow.height - 8)
            if (!s)
                return above
            const below = Math.round(widgetWindow.y + widgetWindow.height + 8)
            const top = s.virtualY + 8
            const bottom = s.virtualY + s.height - tooltipWindow.height - 8
            const wanted = above >= top ? above : below
            return Math.round(Math.min(Math.max(top, wanted), Math.max(top, bottom)))
        }

        Rectangle {
            id: tooltipPanel
            anchors.fill: parent
            radius: 8
            color: widgetWindow.lightMode ? "#F5F5F5" : "#2B2B2B"
            border.width: 1
            border.color: widgetWindow.lightMode ? "#CDCDCD" : "#4A4A4A"
            antialiasing: true

            Column {
                id: tooltipColumn
                x: 12
                y: 10
                width: tooltipWindow.width - 24
                spacing: 2

                Text {
                    width: parent.width
                    text: widgetWindow._displayName
                    color: widgetWindow.lightMode ? "#111111" : "#FFFFFF"
                    font.family: Theme.fontUi
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    renderType: Text.NativeRendering
                }

                Text {
                    width: parent.width
                    text: widgetWindow._statusLine
                    color: widgetWindow.lightMode ? "#444444" : "#D4D4D4"
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    renderType: Text.NativeRendering
                }
            }
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import QtQml
import QtQml.Models
import app.nectarlink

// Application root. The main window exists only while it's open: closing it
// destroys it (freeing its GPU resources) and NectarLink keeps running in
// the tray. A tray click, a second launch or a ringing request reopens it.
QtObject {
    id: app

    readonly property var mainWindow: mainLoader.item
    readonly property Loader mainLoader: Loader {
        active: false
        source: "qrc:/qt/qml/app/nectarlink/qml/MainWindow.qml"
        onLoaded: {
            item.closeRequested.connect(app.onMainClosed)
            item.restoreAndBringToFront()
        }
    }
    // Plain Wayland lets no app place a window at a screen position, so without
    // wlr-layer-shell the dot would open wherever the compositor puts it
    // (tiled, on Hyprland) and never follow the phone. Enable it when
    // layer-shell is active; otherwise it stays off on Wayland, while the X11
    // backend (QT_QPA_PLATFORM=xcb) shows it (docs/guide/known-limitations.md).
    readonly property Loader laserLoader: Loader {
        active: AppController.laserActive
            && (!Qt.platform.pluginName.startsWith("wayland") || AppController.layerShellSupported)
        source: active ? "qrc:/qt/qml/app/nectarlink/qml/LaserOverlay.qml" : ""
    }
    property var islandWindow: null
    readonly property Component islandWindowComponent: Component {
        // The main window's frames move the Island's clock while it's open.
        IslandWindow { mainWindow: app.mainWindow }
    }

    // The floating pill, or on a Mac the Island in the menu bar, whose card
    // opens from this window too (IslandWindow.qml).
    function syncIslandWindow() {
        if (Preferences.nectarIsland || (Qt.platform.os === "osx" && Preferences.menuBarStatus)) {
            if (!app.islandWindow) {
                const w = islandWindowComponent.createObject(app)
                if (w) {
                    app.islandWindow = w
                } else {
                    console.warn("IslandWindow createObject failed:", islandWindowComponent.errorString())
                }
            }
        } else {
            if (app.islandWindow) {
                app.islandWindow.destroy()
                app.islandWindow = null
            }
        }
    }

    property var shelfWindow: null
    readonly property Component shelfWindowComponent: Component {
        ShelfWindow {}
    }

    readonly property var shelfControls: JSON.parse(Preferences.shelfControls || "{}")
    property rect shelfEdgeZone: Qt.rect(0, 0, 0, 0)
    property bool shelfEdgeInside: true
    property bool openingShelfFromEdge: false

    function updateShelfEdge() {
        const sample = JSON.parse(AppController.shelfEdgeSample() || "[]")
        let inZone = false
        let inShelf = false
        if (sample.length === 6 && sample[2] > 0 && sample[3] > 0) {
            const [x, y, width, height, pointerX, pointerY] = sample
            const thickness = Math.min(width, shelfControls.edgeThickness)
            const span = Math.max(1, Math.round(height * shelfControls.edgeHeight / 100))
            shelfEdgeZone = Qt.rect(shelfControls.edgeLeft ? x : x + width - thickness,
                y + Math.round((height - span) * shelfControls.edgeOffset / 100), thickness, span)
            function contains(rect) {
                return pointerX >= rect.x && pointerX < rect.x + rect.width
                    && pointerY >= rect.y && pointerY < rect.y + rect.height
            }
            inZone = contains(shelfEdgeZone)
            inShelf = Boolean(shelfWindow && contains(shelfWindow))
            if (inZone && !shelfEdgeInside && !AppController.shelfOpen) {
                openingShelfFromEdge = true
                AppController.openShelfFromEdge()
                openingShelfFromEdge = false
            }
            shelfEdgeInside = inZone
        } else {
            shelfEdgeZone = Qt.rect(0, 0, 0, 0)
            // Require a fresh entry after a fullscreen app or game.
            shelfEdgeInside = true
        }
        if (!inZone && !inShelf && shelfWindow && shelfWindow.edgeCanDismiss)
            shelfWindow.dismiss()
    }

    readonly property Timer shelfEdgeTimer: Timer {
        interval: 120
        repeat: true
        running: Qt.platform.os === "windows" && Boolean(app.shelfControls.edgeEnabled)
        onTriggered: app.updateShelfEdge()
        onRunningChanged: {
            if (!running) {
                app.shelfEdgeZone = Qt.rect(0, 0, 0, 0)
                app.shelfEdgeInside = true
                if (app.shelfWindow && app.shelfWindow.edgeCanDismiss)
                    app.shelfWindow.dismiss()
            }
        }
    }

    readonly property ShelfEdgeIndicator shelfEdgeIndicator: ShelfEdgeIndicator {
        zone: app.shelfEdgeZone
        style: app.shelfControls.edgeIndicator || "off"
        shelfOpen: AppController.shelfOpen
    }

    function syncShelfWindow() {
        if (AppController.shelfOpen) {
            trayTrimTimer.stop()
            if (!app.shelfWindow) {
                const w = shelfWindowComponent.createObject(app, {
                    edgeZone: app.openingShelfFromEdge ? app.shelfEdgeZone : Qt.rect(0, 0, 0, 0),
                    edgeOnLeft: Boolean(app.shelfControls.edgeLeft)
                })
                if (w) {
                    app.shelfWindow = w
                } else {
                    console.warn("ShelfWindow createObject failed:", shelfWindowComponent.errorString())
                }
            }
        } else {
            if (app.shelfWindow) {
                app.shelfWindow.destroy()
                app.shelfWindow = null
            }
            if (!app.mainWindow && Object.keys(app.openMirrors).length === 0 && !AppController.mediaFlyoutOpen && !AppController.edgeDropOpen
                    && !Webcam.windowOpen)
                trayTrimTimer.restart()
        }
    }

    property var mediaFlyoutWindow: null
    readonly property Component mediaFlyoutWindowComponent: Component {
        MediaFlyoutWindow {}
    }

    function syncMediaFlyoutWindow() {
        if (AppController.mediaFlyoutOpen) {
            trayTrimTimer.stop()
            if (!app.mediaFlyoutWindow) {
                const w = mediaFlyoutWindowComponent.createObject(app, {
                    initialNoActivate: AppController.mediaFlyoutNoActivate
                })
                if (w) {
                    w.openAppRequested.connect(app.showMain)
                    app.mediaFlyoutWindow = w
                } else {
                    console.warn("MediaFlyoutWindow createObject failed:", mediaFlyoutWindowComponent.errorString())
                }
            }
        } else {
            if (app.mediaFlyoutWindow) {
                app.mediaFlyoutWindow.destroy()
                app.mediaFlyoutWindow = null
            }
            if (!app.mainWindow && Object.keys(app.openMirrors).length === 0 && !AppController.shelfOpen && !AppController.edgeDropOpen
                    && !Webcam.windowOpen)
                trayTrimTimer.restart()
        }
    }

    // The phone's camera in a window of its own (Discussion 941), while
    // Webcam.windowOpen says so.
    property var cameraWindow: null
    readonly property Component cameraWindowComponent: Component {
        CameraWindow {}
    }

    function syncCameraWindow() {
        if (Webcam.windowOpen) {
            trayTrimTimer.stop()
            if (!app.cameraWindow) {
                const w = cameraWindowComponent.createObject(app)
                if (w) {
                    app.cameraWindow = w
                } else {
                    console.warn("CameraWindow createObject failed:", cameraWindowComponent.errorString())
                }
            }
        } else {
            if (app.cameraWindow) {
                app.cameraWindow.destroy()
                app.cameraWindow = null
            }
            if (!app.mainWindow && Object.keys(app.openMirrors).length === 0 && !AppController.shelfOpen && !AppController.mediaFlyoutOpen
                    && !AppController.edgeDropOpen)
                trayTrimTimer.restart()
        }
    }

    property var edgeDropWindow: null
    readonly property Component edgeDropWindowComponent: Component {
        EdgeDropWindow {}
    }

    function syncEdgeDropWindow() {
        if (AppController.edgeDropOpen) {
            trayTrimTimer.stop()
            if (!app.edgeDropWindow) {
                const w = edgeDropWindowComponent.createObject(app)
                if (w) {
                    app.edgeDropWindow = w
                } else {
                    console.warn("EdgeDropWindow createObject failed:", edgeDropWindowComponent.errorString())
                }
            }
        } else {
            if (app.edgeDropWindow) {
                app.edgeDropWindow.destroy()
                app.edgeDropWindow = null
            }
            if (!app.mainWindow && Object.keys(app.openMirrors).length === 0 && !AppController.shelfOpen && !AppController.mediaFlyoutOpen
                    && !Webcam.windowOpen)
                trayTrimTimer.restart()
        }
    }

    // A window for each phone screen or app being mirrored. Keyed by
    // `mirrorKey`, so a window lives as long as its mirroring.
    property var openMirrors: ({})
    readonly property Component mirrorWindowComponent: Component {
        MirrorWindow {}
    }

    function syncMirrorWindows() {
        let keys = []
        try {
            keys = JSON.parse(Mirror.windows).map(w => w.key)
        } catch (e) {}
        const current = app.openMirrors
        for (const k of Object.keys(current)) {
            if (keys.indexOf(k) < 0) {
                if (current[k])
                    current[k].destroy()
                delete current[k]
            }
        }
        for (const key of keys) {
            if (!current[key]) {
                const w = mirrorWindowComponent.createObject(app, { mirrorKey: key })
                if (w) {
                    current[key] = w
                } else {
                    console.warn("MirrorWindow createObject failed:", mirrorWindowComponent.errorString())
                }
            }
        }
        if (!app.mainWindow && Object.keys(current).length === 0 && !AppController.shelfOpen && !AppController.mediaFlyoutOpen && !AppController.edgeDropOpen
                && !Webcam.windowOpen)
            trayTrimTimer.restart()
    }
    readonly property bool startMinimized: Qt.application.arguments.indexOf("--minimized") >= 0
        || Qt.application.arguments.indexOf("--send-to") >= 0

    // The phone status glyph lives on the taskbar beside the Windows system
    // icons. It is a topmost tool window, not a notification-area icon:
    // NectarLink keeps its single tray icon for the app itself.
    readonly property int taskbarPhoneRow: {
        DeviceList.revision
        DeviceList.count
        return DeviceList.count > 0
            ? Math.min(Math.max(0, AppController.currentDevice), DeviceList.count - 1) : -1
    }
    // DeviceList.revision only changes for row inserts/removes/identity
    // changes. Link and battery updates only emit dataChanged (revision stays
    // the same), so the taskbar glyph needs this local revision to follow a
    // phone that connects, disconnects, or changes battery after startup.
    property int taskbarPhoneRevision: 0
    readonly property Connections taskbarPhoneDataWatch: Connections {
        target: DeviceList
        function onDataChanged() { app.taskbarPhoneRevision += 1 }
    }
    // Read DeviceList.revision directly in each binding. The model exposes its
    // rows only through roleAt(), which is not a notifying property; reading
    // revision inside a helper function did not reliably register a QML
    // dependency, so the widget kept its startup values (offline, no battery).
    readonly property string taskbarPhoneName: {
        DeviceList.revision
        app.taskbarPhoneRevision
        const row = taskbarPhoneRow
        if (row < 0 || DeviceList.revision < 0) return ""
        const value = DeviceList.roleAt(row, "name")
        return value === undefined || value === null ? "" : String(value)
    }
    readonly property bool taskbarPhoneOnline: {
        DeviceList.revision
        app.taskbarPhoneRevision
        const row = taskbarPhoneRow
        return row >= 0 && DeviceList.revision >= 0
            && Boolean(DeviceList.roleAt(row, "online"))
    }
    readonly property int taskbarPhoneBattery: {
        DeviceList.revision
        app.taskbarPhoneRevision
        const row = taskbarPhoneRow
        if (row < 0 || DeviceList.revision < 0) return -1
        const value = DeviceList.roleAt(row, "battery")
        return value === undefined || value === null ? -1 : Number(value)
    }
    readonly property bool taskbarPhoneCharging: {
        DeviceList.revision
        app.taskbarPhoneRevision
        const row = taskbarPhoneRow
        return row >= 0 && DeviceList.revision >= 0
            && Boolean(DeviceList.roleAt(row, "charging"))
    }
    readonly property string taskbarPhonePath: {
        DeviceList.revision
        app.taskbarPhoneRevision
        const row = taskbarPhoneRow
        if (row < 0 || DeviceList.revision < 0) return ""
        const value = DeviceList.roleAt(row, "path")
        return value === undefined || value === null ? "" : String(value)
    }
    readonly property Component phoneTaskbarComponent: Component {
        PhoneTaskbarWidget {}
    }
    property var phoneTaskbarWidget: null
    function syncPhoneTaskbarWidget() {
        if (app.phoneTaskbarWidget)
            return
        const w = app.phoneTaskbarComponent.createObject(app)
        if (!w) {
            console.warn("PhoneTaskbarWidget createObject failed:", app.phoneTaskbarComponent.errorString())
            return
        }
        w.deviceName = Qt.binding(() => app.taskbarPhoneName)
        w.batteryPercent = Qt.binding(() => app.taskbarPhoneBattery)
        w.charging = Qt.binding(() => app.taskbarPhoneCharging)
        w.transport = Qt.binding(() => app.taskbarPhonePath)
        w.lightMode = Qt.binding(() => !AppController.systemDark)
        // The overlay sits in the taskbar band, just left of the system status
        // cluster. Both values are tunable; Windows does not let a foreign
        // window read the cluster's live bounds without native UI Automation.
        w.edgeOffset = 236
        w.taskbarGap = -44
        w.suppressed = false
        // Bind visibility last so the glyph appears only when the rest of the
        // state is already in place.
        w.connected = Qt.binding(() => app.taskbarPhoneOnline)
        // Keep the icon in the taskbar even while the phone is offline (drawn
        // grey), matching the requested taskbar status glyph. Previously this
        // was false, so no HWND existed at all whenever no phone was online.
        w.showWhenDisconnected = true
        app.phoneTaskbarWidget = w
    }

    // The integrated QuickWheel: native hold gesture -> WheelSession ->
    // QuickWheelWindow and one rootless phone popup. It does not require the
    // main window, so it also works in the automatic lightweight tray state.
    readonly property Component wheelSessionComponent: Component {
        WheelSession {}
    }
    property var wheelSession: null
    // The single native tray icon opens this panel (fork). It is a separate
    // frameless tool window anchored to that tray icon; the old fixed-position
    // taskbar overlay is no longer created.
    readonly property PhonePanelWindow phonePanel: PhonePanelWindow {
        onMainRequested: { app.phonePanel.dismiss(); app.showMain() }
        onPageRequested: (page) => {
            app.phonePanel.dismiss()
            AppController.currentPage = page
            app.showMain()
        }
    }

    readonly property Timer trayTrimTimer: Timer {
        interval: 350
        onTriggered: {
            if (!app.mainWindow && Object.keys(app.openMirrors).length === 0 && !AppController.shelfOpen && !AppController.mediaFlyoutOpen && !AppController.edgeDropOpen
                    && !Webcam.windowOpen
                    && !(app.wheelSession && app.wheelSession.popupController
                         && app.wheelSession.popupController.opened)) {
                gc()
                AppController.trimWorkingSet()
            }
        }
    }

    // A rootless phone popup can be open while the main window is closed: do
    // not trim shared caches under it, and resume the idle trim once it closes.
    readonly property Connections wheelPopupConnections: Connections {
        target: app.wheelSession
        function onPopupClosed(moduleId, reason) {
            app.trayTrimTimer.restart()
        }
    }

    function showMain() {
        if (AppController.mediaFlyoutOpen)
            AppController.closeMediaFlyout(false)
        AppController.setDockVisible(true)
        trayTrimTimer.stop()
        if (!mainLoader.active || !mainLoader.item) {
            mainLoader.active = false
            mainLoader.active = true
        } else {
            mainLoader.item.bringToFront()
        }
    }

    // A tray click set to Show or hide window (#914, #992): hides the main
    // window when it's showing, the way closing it does, else shows it. Where
    // closing would quit, it's minimized instead.
    function toggleMain() {
        const win = mainLoader.active ? mainLoader.item : null
        if (win && win.visible && win.visibility !== Window.Minimized) {
            // Fork change (Wheel/Light): the X / tray toggle enters the light
            // tray state whenever a tray exists; it is no longer conditional
            // on the old first-close answer.
            if (AppController.hasTray())
                win.closeAfterAll()
            else
                win.showMinimized()
        } else {
            showMain()
        }
    }

    // Every Quit (#814): at once when nothing live would stop, otherwise the
    // main window opens to ask. Without a window to ask in, it quits.
    readonly property QuitFlow quitFlow: QuitFlow {}
    function askToQuit() {
        app.quitFlow.ask((lines) => {
            app.showMain()
            return app.mainWindow ? app.mainWindow.showQuitSheet(lines) : false
        })
    }

    // The main window closed for good: MainWindow.handleClose() already chose
    // to keep running, or NectarLink is on its way out.
    function onMainClosed() {
        if (mainLoader.active && mainLoader.item)
            mainLoader.item.saveWindowState()
        // Asked to quit, the Dock's Quit, logout: the app ends on its own.
        if (AppController.isQuitting())
            return
        // Nowhere to keep running (no tray on this Linux desktop).
        if (!AppController.hasTray()) {
            AppController.quitNow()
            return
        }
        // On macOS the Dock icon goes too: the menu bar icon is all that's left.
        AppController.setDockVisible(false)
        // Unload after the close event has finished.
        Qt.callLater(() => {
            if (mainLoader.item)
                mainLoader.item.releaseAndTeardown()
            mainLoader.active = false
            // Release main-window caches even while phone app windows are
            // still open. Those windows keep their state; only UI caches and
            // idle page resources are released here. The stronger whole-
            // process trim stays in trayTrimTimer and runs when no mirror is
            // open, so active decoding is not disturbed.
            if (!(app.wheelSession && app.wheelSession.popupController
                  && app.wheelSession.popupController.opened))
                AppController.releaseLightUi()
            trayTrimTimer.restart()
        })
    }

    Component.onCompleted: {
        if (!app.wheelSession)
            app.wheelSession = app.wheelSessionComponent.createObject(app)
        Mirror.windowsChanged.connect(app.syncMirrorWindows)
        Mirror.focusRequested.connect(key => {
            const window = app.openMirrors[key]
            if (window)
                window.bringToFront()
        })
        AppController.shelfOpenChanged.connect(app.syncShelfWindow)
        Preferences.nectarIslandChanged.connect(app.syncIslandWindow)
        Preferences.menuBarStatusChanged.connect(app.syncIslandWindow)
        app.syncMirrorWindows()
        app.syncShelfWindow()
        app.syncMediaFlyoutWindow()
        app.syncCameraWindow()
        app.syncEdgeDropWindow()
        app.syncIslandWindow()
        if (!startMinimized) {
            showMain()
        } else {
            AppController.setDockVisible(false)
            trayTrimTimer.restart()
        }
    }

    // Qt follows the system color scheme unless told otherwise; the window
    // frame and Mica tint must follow the app's theme instead.
    readonly property Binding colorScheme: Binding {
        target: Qt.styleHints
        property: "colorScheme"
        value: Theme.dark ? Qt.ColorScheme.Dark : Qt.ColorScheme.Light
    }

    readonly property Connections controller: Connections {
        target: AppController
        function onActivateRequested() { app.showMain() }
        function onPhonePanelRequested() { app.phonePanel.toggle() }
        function onToggleMainRequested() { app.toggleMain() }
        function onQuitAsked() { app.askToQuit() }
        function onQuitRequested() {
            if (mainLoader.active && mainLoader.item)
                mainLoader.item.saveWindowState()
            Qt.quit()
        }
        function onRingingFromChanged() {
            if (AppController.ringingFrom.length > 0) {
                app.showMain()
                if (app.mainWindow)
                    app.mainWindow.flash()
            }
        }
        function onRemotePromptDeviceIdChanged() {
            if (AppController.remotePromptDeviceId.length > 0) {
                app.showMain()
                if (app.mainWindow)
                    app.mainWindow.flash()
            }
        }
        function onShelfOpenChanged() {
            app.syncShelfWindow()
        }
        function onMediaFlyoutOpenChanged() {
            app.syncMediaFlyoutWindow()
        }
        function onEdgeDropOpenChanged() {
            app.syncEdgeDropWindow()
        }
        function onWheelTriggered(x, y) {
            if (app.wheelSession)
                app.wheelSession.trigger(x, y)
        }
        function onWheelPointerMoved(dx, dy) {
            if (app.wheelSession)
                app.wheelSession.pointerMoved(dx, dy)
        }
        function onWheelReleased() {
            if (app.wheelSession)
                app.wheelSession.release()
        }
        function onWheelNextPage() {
            if (app.wheelSession)
                app.wheelSession.nextPage()
        }
        function onWheelCancelled() {
            if (app.wheelSession)
                app.wheelSession.cancel()
        }
    }

    readonly property Connections cameraWindowRequests: Connections {
        target: Webcam
        function onWindowOpenChanged() { app.syncCameraWindow() }
        function onWindowRaiseRequested() {
            if (app.cameraWindow)
                app.cameraWindow.bringToFront()
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Wheel → Apps: the compact twin of pages/AppsPage.qml.
//
// - Lists the wheel phone's launchable apps from the Mirror bridge exactly as
//   the page does (Mirror.apps / appsState, Mirror.loadApps, Mirror.startApp),
//   with the same search matching (AppController.textMatches), open-window
//   marker (Mirror.windows) and "why apps don't open in windows" note.
// - Leaving the page's heavier features to the main window: no pinning, no
//   install (.apk), no manage/uninstall/System apps, no drag & drop. Tapping an
//   app that can't open stays here and shows a hint (never opens MainWindow).
Item {
    id: root
    property string deviceId: ""
    property string deviceName: ""
    property string hint: ""
    // The phone whose app list Mirror had open before us (shared singleton).
    property string _restoreAppsDevice: ""

    function takeInitialFocus() {
        if (root.mainShown)
            search.focusInput()
    }

    readonly property var feature: AppController.capsRevision >= 0 && root.deviceId.length > 0
        ? AppController.featureState(root.deviceId, "mirroring.app_windows") : ({})
    // Same decision as AppsPage: opening apps in windows.
    readonly property bool canOpen: feature.state === "available" || feature.state === "partial"
    readonly property var manageFeature: AppController.capsRevision >= 0 && root.deviceId.length > 0
        ? AppController.featureState(root.deviceId, "mirroring.app_manage") : ({})
    readonly property bool canManage: manageFeature.state === "available"
    readonly property bool available: canOpen || canManage

    readonly property bool noDevice: root.deviceId.length === 0
    readonly property bool mainShown: !root.noDevice && root.available

    readonly property var apps: {
        if (Mirror.appsDevice !== root.deviceId)
            return []
        try { return JSON.parse(Mirror.apps) } catch (e) { return [] }
    }
    readonly property var openPkgs: {
        try {
            const open = {}
            JSON.parse(Mirror.windows).forEach(w => {
                const k = w.appKey || w.pkg
                if (w.device === root.deviceId && w.app && k && w.phase !== "ended")
                    open[k] = true
            })
            return open
        } catch (e) {
            return ({})
        }
    }

    function appKey(app) { return app ? (app.key || app.pkg || "") : "" }

    // Pinned (#477) and recent apps, the same data AppsPage shows above the
    // full list: pins from Preferences, recents from the Mirror bridge.
    readonly property var pinnedPkgs: {
        Preferences.pinsRevision
        try { return JSON.parse(Preferences.pinnedApps(root.deviceId)) } catch (e) { return [] }
    }
    readonly property var pinned: root.pinnedPkgs
        .map(k => root.apps.find(a => root.appKey(a) === k))
        .filter(a => a !== undefined)
    readonly property var recent: {
        if (Mirror.appsDevice !== root.deviceId)
            return []
        try { return JSON.parse(Mirror.recentApps) } catch (e) { return [] }
    }
    readonly property bool showSections: root.query.length === 0 && root.loadState === "ready"
        && (root.pinned.length > 0 || root.recent.length > 0)
    readonly property int gridCellWidth: Math.floor(width / Math.max(1, Math.floor(width / 116)))

    readonly property string query: search.text.trim()
    readonly property var shown: query.length === 0 ? apps
        : apps.filter(a => AppController.textMatches(query, a.pkg, a.label))
    readonly property string loadState: Mirror.appsDevice === root.deviceId ? Mirror.appsState : ""

    // Same wording / reasons as AppsPage.qml.
    readonly property string whyNoWindows: {
        const f = feature || {}
        if (f.reason === "notOnThisDevice")
            return qsTr("Opening apps in windows isn't supported on this phone.")
        if (String(f.reason || "").startsWith("android:"))
            return qsTr("Opening apps in windows needs Android %1 or newer on the phone.").arg(f.reason.slice(8))
        if (f.action === "raisePower" && f.target === "elevated")
            return qsTr("Opening apps in windows needs Elevated running on the phone. Set it up in NectarLink on the phone, or plug the phone into this PC with USB debugging on. A cable also needs adb on this PC: Settings › Install on a phone gets it.")
        return f.reason || qsTr("Set up Wireless debugging in NectarLink on the phone to open its apps here.")
    }

    function loadIfNeeded() {
        if (!root.available || root.deviceId.length === 0)
            return
        if (Mirror.appsDevice !== root.deviceId || Mirror.appsState === "" || Mirror.appsState === "failed")
            Mirror.loadApps(root.deviceId)
    }
    function reload() {
        root.hint = ""
        if (root.deviceId.length > 0 && root.available)
            Mirror.loadApps(root.deviceId)
    }

    // Whether `app` opens in a window: not where the phone can't, not while
    // it's turned off or removed, and not without an icon on the phone.
    function opens(app) {
        return root.canOpen && !!app && app.off !== true && app.removed !== true && app.noLauncher !== true
    }
    function activate(app) {
        if (!app)
            return
        root.hint = ""
        if (root.opens(app)) {
            Mirror.startApp(root.deviceId, root.appKey(app), app.label)
        } else if (root.canOpen) {
            root.hint = qsTr("%1 can't be opened right now because it is turned off on the phone.").arg(app.label || "")
        }
        // !canOpen: the note above the grid already says why.
    }

    onDeviceIdChanged: {
        search.clear()
        root.hint = ""
        loadIfNeeded()
    }
    onAvailableChanged: loadIfNeeded()
    onHintChanged: if (hint.length > 0) hintTimer.restart()
    Component.onCompleted: {
        // Mirror.loadApps() switches a shared singleton; remember what it was
        // so closing the popup leaves the main window's Apps page as we found it.
        root._restoreAppsDevice = Mirror.appsDevice
        loadIfNeeded()
    }
    Component.onDestruction: {
        if (root._restoreAppsDevice.length > 0 && root._restoreAppsDevice !== root.deviceId)
            Mirror.loadApps(root._restoreAppsDevice)
    }

    Timer {
        id: hintTimer
        interval: 5000
        onTriggered: root.hint = ""
    }

    // ---- Empty / unavailable whole view ----
    WheelPopupEmpty {
        anchors.centerIn: parent
        visible: !root.mainShown
        iconName: Icons.apps
        title: root.noDevice ? qsTr("Phone apps") : qsTr("Open %1's apps here").arg(root.deviceName)
        body: root.noDevice ? qsTr("Pair your phone to open its apps in windows on this PC.") : root.whyNoWindows
        feature: root.noDevice ? ({}) : root.feature
    }

    Item {
        id: content
        anchors.fill: parent
        visible: root.mainShown

        Column {
            id: topArea
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8

            Row {
                id: toolbar
                width: parent.width
                height: 36
                spacing: 6

                WheelPopupSearch {
                    id: search
                    height: 36
                    width: parent.width - refreshButton.width - parent.spacing
                    placeholder: qsTr("Search %1's apps").arg(root.deviceName)
                    accessibleName: qsTr("Search apps")
                    // Enter opens the first match, like the page.
                    onAccepted: if (root.shown.length > 0) root.activate(root.shown[0])
                }

                IconButton {
                    id: refreshButton
                    width: 36
                    height: 36
                    iconPath: Icons.refresh
                    label: qsTr("Refresh")
                    enabled: root.loadState !== "loading"
                    opacity: enabled ? 1 : 0.4
                    onClicked: root.reload()
                }
            }

            // Apps can be listed (managed) but not opened in windows now.
            Rectangle {
                id: noteBar
                width: parent.width
                height: noteRow.implicitHeight + 18
                visible: !root.canOpen
                radius: Theme.radiusMd
                color: Theme.surfaceContainerHigh
                border.width: Theme.graphite ? 1 : 0
                border.color: Theme.outlineVariant

                Row {
                    id: noteRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Icon {
                        id: noteIcon
                        anchors.verticalCenter: parent.verticalCenter
                        size: 18
                        name: Icons.info
                        color: Theme.surfaceContentVariant
                    }

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        width: noteRow.width - noteIcon.width - noteRow.spacing
                        role: "bodySmall"
                        wrapMode: Text.WordWrap
                        text: root.whyNoWindows
                    }
                }
            }

            // A tap on a turned-off app explains itself here instead of
            // opening anything.
            Rectangle {
                id: hintBar
                width: parent.width
                height: 34
                visible: root.hint.length > 0
                radius: Theme.radiusMd
                color: Theme.surfaceContainerHigh

                Txt {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    role: "bodySmall"
                    elide: Text.ElideRight
                    text: root.hint
                }
            }
        }

        Item {
            id: gridArea
            anchors.top: topArea.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            Spinner {
                anchors.centerIn: parent
                visible: root.loadState === "" || root.loadState === "loading"
            }

            WheelPopupEmpty {
                anchors.centerIn: parent
                visible: root.loadState !== "" && root.loadState !== "loading"
                    && root.shown.length === 0
                iconName: Icons.apps
                title: root.loadState === "failed"
                    ? qsTr("Couldn't load apps")
                    : root.query.length > 0 ? qsTr("No apps match.") : qsTr("No apps to open.")
                body: root.loadState === "failed"
                    ? (Mirror.appsError.length > 0 ? Mirror.appsError : qsTr("Unable to load apps."))
                    : ""
                actionText: root.loadState === "failed" ? qsTr("Try again") : ""
                onActionRequested: root.reload()
            }

            // Pinned / Recent, above the full grid (same data and wording as
            // AppsPage). Only while the search is empty.
            Column {
                id: sections
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 6
                visible: root.showSections
                // Collapse fully when hidden so the grid starts at the top.
                height: visible ? implicitHeight : 0

                Txt {
                    width: parent.width
                    visible: root.pinned.length > 0
                    role: "label"
                    muted: true
                    text: qsTr("Pinned")
                }

                Flow {
                    width: parent.width
                    visible: root.pinned.length > 0
                    Repeater {
                        model: root.pinned
                        delegate: AppCell {
                            required property var modelData
                            app: modelData
                            width: root.gridCellWidth
                        }
                    }
                }

                Txt {
                    width: parent.width
                    visible: root.recent.length > 0
                    role: "label"
                    muted: true
                    text: qsTr("Recent")
                }

                Row {
                    width: parent.width
                    visible: root.recent.length > 0
                    clip: true
                    Repeater {
                        model: root.recent
                        delegate: AppCell {
                            required property var modelData
                            app: modelData
                            width: root.gridCellWidth
                        }
                    }
                }

                Txt {
                    width: parent.width
                    visible: root.showSections
                    role: "label"
                    muted: true
                    text: qsTr("All apps")
                }
            }

            ScrollRail { flick: grid; visible: grid.visible }

            GridView {
                id: grid
                anchors.top: sections.bottom
                anchors.topMargin: root.showSections ? 8 : 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: root.loadState === "ready" && root.shown.length > 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                cacheBuffer: 400
                cellWidth: root.gridCellWidth
                cellHeight: 104
                model: root.shown

                delegate: AppCell {
                    required property var modelData
                    app: modelData
                    width: grid.cellWidth
                }
            }
        }
    }

    // One app, same look as the full page's AppCell (icon or Avatar fallback,
    // open marker, Off tag). Used both in the grid and in Pinned/Recent.
    component AppCell: Item {
        id: cell
        property var app: ({})
        readonly property bool isOpen: root.openPkgs[root.appKey(app)] === true
        readonly property bool isOff: app.off === true
        readonly property string profileLabel: app.profileKind === "work"
            ? qsTr("%1 (Work)").arg(app.label || "")
            : (app.profileKind === "clone" || app.cloned === true
                ? qsTr("%1 (Clone)").arg(app.label || "") : (app.label || ""))

        height: grid.cellHeight
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: isOff ? qsTr("%1, turned off").arg(app.label || "")
            : isOpen ? qsTr("%1, open").arg(app.label || "") : profileLabel
        Accessible.onPressAction: root.activate(cell.app)
        Keys.onReturnPressed: root.activate(cell.app)
        Keys.onEnterPressed: root.activate(cell.app)
        Keys.onSpacePressed: root.activate(cell.app)

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: Theme.radiusMd
            color: Theme.surfaceContent
            opacity: tap.pressed ? 0.12 : (hover.hovered ? 0.06 : 0)
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: Theme.radiusMd
            color: "transparent"
            border.width: Theme.focusVisible(cell) ? 2 : 0
            border.color: Theme.primary
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 12
            spacing: cell.isOff ? 6 : 8

            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 44
                height: 44
                opacity: cell.isOff ? 0.45 : 1

                Image {
                    id: icon
                    anchors.fill: parent
                    source: cell.app.icon || ""
                    sourceSize: Qt.size(88, 88)
                    asynchronous: true
                    smooth: true
                    mipmap: true
                    visible: status === Image.Ready
                }

                Avatar {
                    anchors.fill: parent
                    visible: icon.status !== Image.Ready
                    name: cell.app.label || ""
                }

                Rectangle {
                    visible: cell.isOpen
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.bottom
                    anchors.topMargin: 3
                    width: 6
                    height: 6
                    radius: 3
                    color: Theme.primary
                }
            }

            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "bodySmall"
                text: cell.app.label || ""
                elide: Text.ElideRight
                maximumLineCount: cell.isOff ? 1 : 2
                wrapMode: Text.WordWrap
                muted: cell.isOff
            }

            Txt {
                width: parent.width
                visible: cell.isOff
                horizontalAlignment: Text.AlignHCenter
                role: "caption"
                muted: true
                text: qsTr("Off")
            }
        }

        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: root.activate(cell.app) }
    }
}

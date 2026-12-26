// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import app.nectarlink

// Wheel → Notifications: the compact twin of pages/NotificationsPage.qml.
//
// - Lists the wheel phone's notifications with NotificationItem, so the row
//   look, grouping, inline reply, actions, OTP, live updates and dismiss
//   behaviour are the real ones. NotificationAppSheet / NotificationImageSheet
//   are reused for the per-app options and image preview.
// - It uses a PRIVATE NotificationModel instance for the list, the search and
//   the phone filter. NotificationList (the global singleton the main page
//   binds to) is only used inside NotificationItem for its actions — so this
//   popup never changes the main page's search/deviceFilter.
// - Pause pop-ups, Clear all (+ confirmation / undo), the feature/permission
//   empty states and the "desktop notifications are off" hint follow the page.
//   It does NOT call AppController.currentPage, open the guide or open the
//   main window: unavailable states are explained inline instead.
Item {
    id: root
    property string deviceId: ""
    property string deviceName: ""

    function takeInitialFocus() {
        if (!root.noDevice)
            search.focusInput()
    }

    // Same capability decision as pages/NotificationsPage.qml.
    readonly property var feature: {
        if (AppController.capsRevision < 0 || root.deviceId.length === 0)
            return ({})
        return AppController.featureState(root.deviceId, "notifications.mirror") || ({})
    }
    readonly property bool available: feature.state === "available"
    readonly property bool needsAccess: feature.state === "locked"
        && feature.action === "grantPermission" && feature.target === "notification_access"
    readonly property bool toggleOff: feature.state === "locked" && feature.action === "enableToggle"
    readonly property bool noDevice: root.deviceId.length === 0 || DeviceList.count === 0

    readonly property string query: search.text.trim().toLowerCase()
    readonly property bool filtering: query.length > 0
    readonly property bool showList: feed.visibleCount > 0

    // Window.window is only valid on Items, so it cannot be read from inside a
    // Timer (QML logs "Window.window only supports types derived from Item").
    // Read it here on the root Item; the Timer binds to this property instead.
    readonly property bool windowShown: {
        const w = Window.window
        return w !== null && w.visible
            && w.visibility !== Window.Hidden && w.visibility !== Window.Minimized
    }

    // Parsing an empty device id as "all phones" is the bridge's convention;
    // the popup is for ONE phone, so a no-device state gets an invalid filter
    // that yields no rows (and so never mixes other phones into the empty state).
    readonly property string feedDevice: root.deviceId.length > 0 ? root.deviceId : "__wheel_no_device__"

    property bool confirmClearAll: false

    function canOpenAppFor(devId, app) {
        if (!app || app.length === 0 || !devId || devId.length === 0 || AppController.capsRevision < 0)
            return false
        const st = AppController.featureState(devId, "mirroring.app_windows")
        return Boolean(st && st.state === "available")
    }

    readonly property string emptyTitle: feed.count > 0 && root.filtering
        ? qsTr("No matching notifications")
        : root.needsAccess
            ? qsTr("Notification access is off")
            : root.toggleOff
                ? qsTr("Notifications are turned off")
                : qsTr("No notifications yet")

    readonly property string emptyBody: feed.count > 0 && root.filtering
        ? qsTr("Clear the search to see your notifications.")
        : root.noDevice
            ? qsTr("Pair your phone to view and dismiss notifications here.")
            : root.needsAccess
                ? qsTr("Turn on Notification access in NectarLink on your phone to see alerts here.")
                : root.toggleOff
                    ? qsTr("Turn on Notifications for this phone in Settings.")
                    : root.available
                        ? qsTr("New alerts from your phone appear here as they arrive.")
                        : qsTr("Connect your phone to view notifications here.")

    readonly property string emptyAction: feed.count > 0 && root.filtering ? qsTr("Clear search") : ""

    function runEmptyAction() {
        if (root.filtering)
            search.clear()
    }

    // A private feed: its deviceFilter and search are local to this popup.
    NotificationModel {
        id: feed
        deviceFilter: root.feedDevice
        search: root.query
    }

    Connections {
        target: feed
        function onHasDismissibleChanged() {
            if (!feed.hasDismissible)
                root.confirmClearAll = false
        }
        function onUndoLabelChanged() {
            if (feed.undoLabel.length > 0)
                undoTimeout.restart()
        }
    }
    onQueryChanged: confirmClearAll = false
    onDeviceIdChanged: confirmClearAll = false

    Timer {
        id: feedClock
        interval: 60000
        repeat: true
        property int minutes: 0
        running: root.visible && root.showList && root.windowShown
        onRunningChanged: if (running) minutes++
        onTriggered: minutes++
    }

    Timer {
        id: undoTimeout
        interval: 6000
        running: feed.undoLabel.length > 0
        onTriggered: feed.clearUndo()
    }

    Column {
        id: topArea
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // ---- search · pause pop-ups · clear all ----
        Row {
            id: toolbar
            width: parent.width
            height: 36
            spacing: 6
            visible: !root.noDevice

            WheelPopupSearch {
                id: search
                height: 36
                width: parent.width
                    - (pauseButton.visible ? pauseButton.width + parent.spacing : 0)
                    - (clearButton.visible ? clearButton.width + parent.spacing : 0)
                placeholder: qsTr("Search notifications")
                accessibleName: qsTr("Search notifications")
            }

            IconButton {
                id: pauseButton
                width: 36
                height: 36
                iconPath: Icons.bell
                tonal: AppController.notificationsPaused
                iconFilled: AppController.notificationsPaused
                label: AppController.notificationsPaused ? qsTr("Resume pop-ups") : qsTr("Pause pop-ups")
                onClicked: AppController.toggleNotificationsPaused()
            }

            IconButton {
                id: clearButton
                width: 36
                height: 36
                iconPath: Icons.trash
                label: qsTr("Clear all notifications")
                visible: root.showList
                enabled: feed.hasDismissible && !root.filtering
                opacity: enabled ? 1 : 0.4
                onClicked: root.confirmClearAll = true
            }
        }

        // ---- Clear all confirmation (same wording as the page) ----
        Rectangle {
            id: confirmBar
            width: parent.width
            height: confirmRow.height + 18
            visible: root.confirmClearAll && feed.hasDismissible && !root.filtering
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHigh)
            border.width: Theme.graphite || Theme.glass ? 1 : 0
            border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant

            Item {
                id: confirmRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                height: Math.max(confirmText.implicitHeight, confirmButtons.height)

                Txt {
                    id: confirmText
                    anchors.left: parent.left
                    anchors.right: confirmButtons.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    role: "bodySmall"
                    wrapMode: Text.WordWrap
                    text: root.deviceName.length > 0
                        ? qsTr("Clear all notifications from %1? They will also be cleared on the phone.").arg(root.deviceName)
                        : qsTr("Clear all notifications? They will also be cleared on your phone.")
                }

                Row {
                    id: confirmButtons
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Button {
                        variant: "text"
                        size: "sm"
                        text: qsTr("Cancel")
                        Accessible.name: qsTr("Cancel clearing notifications")
                        onClicked: root.confirmClearAll = false
                    }

                    Button {
                        variant: "tonal"
                        size: "sm"
                        iconPath: Icons.close
                        text: qsTr("Clear all")
                        Accessible.name: qsTr("Confirm clear all notifications")
                        onClicked: {
                            root.confirmClearAll = false
                            feed.dismissAll(root.deviceId)
                        }
                    }
                }
            }
        }

        // ---- Undo after a dismiss (the private feed has its own undoLabel) ----
        Rectangle {
            id: undoBar
            width: parent.width
            height: 38
            visible: feed.undoLabel.length > 0
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHigh)
            border.width: Theme.graphite || Theme.glass ? 1 : 0
            border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant

            Row {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 6
                spacing: 6

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(60, parent.width - undoButton.width - undoClose.width - parent.spacing * 2)
                    role: "bodySmall"
                    elide: Text.ElideRight
                    text: feed.undoLabel
                }

                Button {
                    id: undoButton
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "tonal"
                    size: "sm"
                    text: qsTr("Undo")
                    onClicked: feed.undoDismiss()
                }

                IconButton {
                    id: undoClose
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    iconPath: Icons.close
                    label: qsTr("Dismiss")
                    onClicked: feed.clearUndo()
                }
            }
        }

        // ---- Desktop notifications off notice ----
        Rectangle {
            width: parent.width
            height: toastsOffRow.implicitHeight + 18
            visible: !AppController.toastsEnabled && root.available && !root.noDevice
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHigh)
            border.width: Theme.graphite || Theme.glass ? 1 : 0
            border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant

            Row {
                id: toastsOffRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 18
                    name: Icons.bell
                    color: Theme.surfaceContentVariant
                }

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28 - (turnOnButton.visible ? turnOnButton.width + parent.spacing : 0)
                    role: "bodySmall"
                    wrapMode: Text.WordWrap
                    text: Qt.platform.os === "windows"
                        ? qsTr("Windows notifications are off.")
                        : qsTr("Desktop notifications are off. Turn them on in your system's notification settings.")
                }

                Button {
                    id: turnOnButton
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "tonal"
                    size: "sm"
                    text: qsTr("Turn on")
                    visible: Qt.platform.os === "windows" || Qt.platform.os === "osx"
                    onClicked: Qt.openUrlExternally(Qt.platform.os === "osx"
                        ? "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                        : "ms-settings:notifications")
                }
            }
        }
    }

    Item {
        id: listArea
        anchors.top: topArea.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        ScrollRail { flick: listFlick; visible: root.showList }

        Flickable {
            id: listFlick
            anchors.fill: parent
            visible: root.showList
            contentWidth: width
            contentHeight: listColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: listColumn
                width: listFlick.width
                spacing: 4

                Repeater {
                    model: feed

                    delegate: NotificationItem {
                        width: listColumn.width
                        clock: feedClock.minutes
                        showDeviceName: false
                        listNavigation: false
                        canOpenApp: root.canOpenAppFor(deviceId, app)
                        onOpenAppRequested: Mirror.startAppFromNotification(deviceId, app,
                            appName.length > 0 ? appName : app, key)
                        onOptionsRequested: appSheet.openFor(app, appName, title, text)
                        onImageClicked: (url) => imageSheet.openFor(url, title.length > 0 ? title : appName)
                    }
                }
            }
        }

        WheelPopupEmpty {
            anchors.centerIn: parent
            visible: !root.showList
            iconName: Icons.bell
            title: root.emptyTitle
            body: root.emptyBody
            feature: root.noDevice ? ({}) : root.feature
            actionText: root.emptyAction
            onActionRequested: root.runEmptyAction()
        }
    }

    // Same sheets the page uses (full notification text, app rules, image preview).
    NotificationAppSheet { id: appSheet }
    NotificationImageSheet { id: imageSheet }
}

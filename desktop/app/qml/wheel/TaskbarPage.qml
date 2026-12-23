// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink
import "TaskbarModel.js" as TaskbarModel

// A standalone view of the wheel's taskbar-apps page: a grid for the settings
// preview or a later page host. The real radial wheel (QuickWheelWindow.qml)
// is data-driven and does NOT load this file; it receives
// TaskbarModel.buildPage() from its owner instead.
//
// Data comes from the bridge, never from example rows here:
//   bridge.refreshTaskbarApps() -> JSON snapshot from win/taskbar_apps.rs
//   bridge.taskbarApps         -> the same JSON as a property (optional)
//   bridge.activateTaskbarApp(appId, displayName) -> Activation JSON
// Without a bridge the page shows an empty state with the reason. Assign
// `bridge` from your host, e.g. AppController or a dedicated wheel object.
// To compile this optional preview into the module, add it to the QML list in
// build.rs; TaskbarModel.js must also be in wheel_js_qrc()'s files list.
Item {
    id: root
    objectName: "taskbarPage"

    // Only polls while active (the wheel/overlay is shown).
    property bool active: false
    // An object exposing refreshTaskbarApps()/taskbarApps and
    // activateTaskbarApp(appId, displayName); null until the lead wires it.
    property var bridge: null
    property bool autoRefresh: true
    property int refreshInterval: 1500
    // Empty means the model's title.
    property string title: ""

    // Last TaskbarModel.decode() result. Never fake rows: at most UIA data.
    property var snapshot: TaskbarModel.decode(null)
    // Last activation result, shown briefly under the header.
    property var action: null
    property string actionMessage: ""
    property bool actionFailed: false
    property string busyAppId: ""

    readonly property var page: TaskbarModel.buildPage(root.snapshot, {
        title: root.title.length > 0 ? root.title : undefined
    })
    readonly property var apps: page.items
    readonly property string issueText: root.snapshot.fromCache && root.snapshot.error.length > 0
        ? qsTr("Couldn't refresh taskbar apps; showing the last successful list: %1").arg(root.snapshot.error)
        : ""

    // Reads the real snapshot through the bridge and updates the page.
    function refresh() {
        root.snapshot = TaskbarModel.refresh(root.bridge)
    }

    // A tile click: switch to the app's open window, or launch it. The Rust
    // side guarantees a failed focus never starts a second copy.
    function activateApp(item) {
        if (!item || root.busyAppId.length > 0)
            return
        root.busyAppId = item.id
        root.action = TaskbarModel.activate(item, root.bridge)
        root.busyAppId = ""
        root.actionFailed = !root.action.ok
        root.actionMessage = root.action.message.length > 0
            ? root.action.message
            : (root.action.ok ? qsTr("Done.") : qsTr("Couldn't open that app."))
        actionTimer.restart()
    }

    onActiveChanged: {
        if (active)
            refresh()
    }
    onBridgeChanged: {
        if (active)
            refresh()
    }
    Component.onCompleted: {
        if (active)
            refresh()
    }

    Timer {
        id: pollTimer
        interval: Math.max(300, root.refreshInterval)
        repeat: true
        running: root.active && root.autoRefresh && root.busyAppId.length === 0
        onTriggered: root.refresh()
    }
    Timer {
        id: actionTimer
        interval: 4000
        onTriggered: {
            root.actionMessage = ""
            root.actionFailed = false
            root.action = null
        }
    }

    // ---- Header: title and refresh ------------------------------------------------
    Row {
        id: header
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            leftMargin: 16
            rightMargin: 16
            topMargin: 16
        }
        height: 40
        spacing: 8

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - refreshButton.width - parent.spacing
            role: "title"
            text: root.page.title
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        IconButton {
            id: refreshButton
            objectName: "taskbarRefresh"
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            iconPath: Icons.refresh
            label: qsTr("Refresh taskbar apps")
            enabled: root.busyAppId.length === 0
            onClicked: root.refresh()
        }
    }

    // ---- Stale notice and the result of the last click ---------------------------
    Column {
        id: statusColumn
        anchors {
            top: header.bottom
            left: parent.left
            right: parent.right
            topMargin: 6
            leftMargin: 16
            rightMargin: 16
        }
        spacing: 4

        Txt {
            width: parent.width
            visible: text.length > 0
            text: root.issueText
            role: "caption"
            muted: true
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Txt {
            width: parent.width
            visible: root.actionMessage.length > 0
            text: root.actionMessage
            role: "caption"
            color: root.actionFailed ? Theme.error : Theme.surfaceContentVariant
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    // ---- The apps: real UIA rows, or a clear empty/error state --------------------
    GridView {
        id: grid
        objectName: "taskbarGrid"
        anchors {
            top: statusColumn.bottom
            topMargin: 8
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            leftMargin: 12
            rightMargin: 12
            bottomMargin: 12
        }
        visible: !root.page.empty
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        cacheBuffer: Math.max(0, height)
        readonly property int columns: Math.max(2, Math.min(5, Math.floor(Math.max(0, width - 8) / 132)))
        cellWidth: Math.floor(Math.max(0, width - 8) / columns)
        cellHeight: 108
        model: root.apps

        // The delegate root only fills the GridView cell. The visible tile is
        // inset 4 px inside it: a GridView delegate must not position itself
        // with x/y/anchors, or the view's layout fights those values.
        delegate: Item {
            id: tileRoot
            required property var modelData
            objectName: "taskbarApp-" + modelData.id
            width: grid.cellWidth
            height: grid.cellHeight

            Rectangle {
              id: tile
              anchors.fill: parent
              anchors.margins: 4
              radius: Theme.radiusMd
              color: tileMouse.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer
              border.width: 1
              border.color: Theme.outlineVariant
              opacity: root.busyAppId === tileRoot.modelData.id ? 0.55 : 1
              scale: tileMouse.pressed ? 0.97 : 1
              Behavior on scale {
                  enabled: !Theme.reduceMotion
                  NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
              }

              Accessible.role: Accessible.Button
              Accessible.name: tileRoot.modelData.label
              Accessible.description: tileRoot.modelData.subtitle
              Accessible.focusable: true
              Accessible.onPressAction: root.activateApp(tileRoot.modelData)
              activeFocusOnTab: true
              Keys.onReturnPressed: root.activateApp(tileRoot.modelData)
              Keys.onEnterPressed: root.activateApp(tileRoot.modelData)
              Keys.onSpacePressed: root.activateApp(tileRoot.modelData)

              MouseArea {
                  id: tileMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  enabled: root.busyAppId.length === 0
                  acceptedButtons: Qt.LeftButton
                  onClicked: root.activateApp(tileRoot.modelData)
              }

              Column {
                  anchors {
                      left: parent.left
                      right: parent.right
                      top: parent.top
                      leftMargin: 8
                      rightMargin: 8
                      topMargin: 10
                  }
                  spacing: 5

                  Item {
                      anchors.horizontalCenter: parent.horizontalCenter
                      width: 42
                      height: 42

                      Rectangle {
                          anchors.fill: parent
                          radius: width / 2
                          color: Theme.primaryContainer
                          visible: appIcon.status !== Image.Ready
                          Txt {
                              anchors.centerIn: parent
                              role: "label"
                              size: 16
                              color: Theme.primaryContainerContent
                              text: {
                                  var label = String(tileRoot.modelData.label || "").trim()
                                  return label.length > 0 ? label.charAt(0).toUpperCase() : "?"
                              }
                          }
                      }
                      Image {
                          id: appIcon
                          anchors.fill: parent
                          source: tileRoot.modelData.icon || ""
                          visible: status === Image.Ready
                          sourceSize.width: 42
                          sourceSize.height: 42
                          asynchronous: true
                          smooth: true
                          fillMode: Image.PreserveAspectFit
                      }
                  }
                  Txt {
                      width: parent.width
                      role: "label"
                      size: 12
                      text: tileRoot.modelData.label
                      horizontalAlignment: Text.AlignHCenter
                      elide: Text.ElideRight
                      maximumLineCount: 1
                  }
                  Txt {
                      width: parent.width
                      visible: text.length > 0
                      role: "caption"
                      size: 10
                      muted: true
                      text: tileRoot.modelData.subtitle
                      horizontalAlignment: Text.AlignHCenter
                      elide: Text.ElideRight
                      maximumLineCount: 1
                  }
              }

              // A running app with several windows: small count badge.
              Rectangle {
                  anchors {
                      top: parent.top
                      right: parent.right
                      topMargin: 6
                      rightMargin: 6
                  }
                  visible: String(tileRoot.modelData.badge || "").length > 0
                  width: 20
                  height: 20
                  radius: 10
                  color: Theme.primary
                  Txt {
                      anchors.centerIn: parent
                      role: "caption"
                      size: 10
                      color: Theme.primaryContent
                      text: tileRoot.modelData.badge
                  }
              }
            }
        }
    }

    // No UIA data (or UIA failed): say so plainly instead of showing sample apps.
    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 420)
        spacing: 8
        visible: root.page.empty

        Txt {
            width: parent.width
            role: "title"
            text: root.snapshot.error.length > 0 ? qsTr("Taskbar apps aren't available right now") : qsTr("No taskbar apps")
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        Txt {
            width: parent.width
            role: "body"
            muted: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.snapshot.error.length > 0
                ? root.snapshot.error
                : (root.bridge === null
                    ? qsTr("Open this page from the connected wheel to read the taskbar.")
                    : qsTr("Pin or open apps on the taskbar, then refresh."))
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            variant: "tonal"
            size: "sm"
            text: qsTr("Refresh")
            onClicked: root.refresh()
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import app.nectarlink

// Fork: the phone panel opened from NectarLink's single native notification-
// area icon. It is a frameless tool window with a modular body; the default
// modules are the phone status card and the notification feed. The module list
// is saved locally and can be edited, reordered, hidden or added to in place.
Window {
    id: win
    objectName: "phonePanelWindow"
    title: qsTr("NectarLink 手机面板")
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    visible: false
    width: 460
    height: Math.min(880, Math.max(420, contentColumn.implicitHeight + 44))

    property int phoneRevision: 0
    property bool editMode: false
    property var moduleOrder: ["phone", "notifications"]
    property bool _wasActive: false
    // Open/close animation state (see the state machine below). `_closing` is
    // true from the moment a close starts until the window is actually hidden,
    // so the still-visible retract animation is treated as "open and closing".
    // `_shown` drives the surface pop animation (true = fully popped in).
    property bool _closing: false
    property bool _shown: false
    readonly property int _appearMs: 220
    readonly property int _disappearMs: 170
    readonly property var allModuleIds: ["phone", "notifications", "quick"]
    readonly property var hiddenModules: {
        const out = []
        for (let i = 0; i < win.allModuleIds.length; i++) {
            if (win.moduleOrder.indexOf(win.allModuleIds[i]) < 0)
                out.push(win.allModuleIds[i])
        }
        return out
    }

    signal mainRequested()
    signal pageRequested(string page)

    function moduleTitle(id) {
        if (id === "phone") return "手机状态"
        if (id === "notifications") return "通知"
        if (id === "quick") return "快捷入口"
        return id
    }

    function saveModules() {
        AppController.setPhonePanelSettings(JSON.stringify({ version: 1, modules: win.moduleOrder }))
    }

    function loadModules() {
        let loaded = null
        try {
            const parsed = JSON.parse(AppController.phonePanelSettings())
            if (parsed && Array.isArray(parsed.modules))
                loaded = parsed.modules
        } catch (e) {}
        if (!Array.isArray(loaded))
            loaded = ["phone", "notifications"]
        const clean = []
        for (let i = 0; i < loaded.length; i++) {
            const id = loaded[i]
            if (win.allModuleIds.indexOf(id) >= 0 && clean.indexOf(id) < 0)
                clean.push(id)
        }
        if (clean.length === 0)
            clean.push("phone", "notifications")
        win.moduleOrder = clean
    }

    function addModule(id) {
        if (win.moduleOrder.indexOf(id) >= 0)
            return
        win.moduleOrder = win.moduleOrder.concat([id])
        win.saveModules()
    }

    function hideModule(id) {
        win.moduleOrder = win.moduleOrder.filter(x => x !== id)
        win.saveModules()
    }

    function moveModule(index, delta) {
        const to = index + delta
        if (to < 0 || to >= win.moduleOrder.length)
            return
        const next = win.moduleOrder.slice()
        const hold = next[index]
        next[index] = next[to]
        next[to] = hold
        win.moduleOrder = next
        win.saveModules()
    }

    function reposition() {
        const pos = AppController.mediaFlyoutPosition(Math.round(win.width), Math.round(win.height))
        if (pos && pos.x !== undefined) {
            win.x = pos.x
            win.y = pos.y
        } else {
            win.x = Screen.virtualX + Screen.desktopAvailableWidth - win.width - 12
            win.y = Screen.virtualY + Screen.desktopAvailableHeight - win.height - 12
        }
    }

    function present() {
        // Cancels any in-flight close or pending focus-loss hide before we
        // re-show, so a quick reopen never fights the retract animation.
        autoHideTimer.stop()
        closeFinishTimer.stop()
        win._closing = false
        win.loadModules()
        win.editMode = false
        win._wasActive = false
        win.reposition()
        win.show()
        win.raise()
        win.requestActivate()
        if (Theme.reduceMotion)
            win._shown = true
        Qt.callLater(() => {
            win.reposition()
            win.requestActivate()
            if (rootPad) rootPad.forceActiveFocus()
            win._shown = true
        })
    }

    // Animated close. Safe to call repeatedly; a no-op once a close is already
    // running. The window stays visible while the surface retracts and is only
    // hidden once the animation has finished.
    function beginClose() {
        if (win._closing)
            return
        win._closing = true
        autoHideTimer.stop()
        win._wasActive = false
        win.editMode = false
        win._shown = false
        if (Theme.reduceMotion)
            win._finishHide()
        else
            closeFinishTimer.restart()
    }

    // Runs once the retract animation is done (or immediately on reduced motion).
    function _finishHide() {
        closeFinishTimer.stop()
        win._shown = false
        win.visible = false
        win._closing = false
        win._wasActive = false
    }

    function dismiss() {
        win.beginClose()
    }

    function toggle() {
        // While the retract animation is running the window is still visible;
        // treat it as "open and closing" so a second click can never re-open it.
        if (win._closing)
            return
        if (win.visible)
            win.beginClose()
        else
            win.present()
    }

    function requestMain() {
        win.beginClose()
        win.mainRequested()
    }

    function requestPage(page) {
        win.beginClose()
        win.pageRequested(page)
    }

    Connections {
        target: DeviceList
        function onDataChanged() { win.phoneRevision += 1 }
        function onRevisionChanged() { win.phoneRevision += 1 }
    }

    readonly property int phoneRow: {
        win.phoneRevision
        DeviceList.revision
        DeviceList.count
        return DeviceList.count > 0
            ? Math.min(Math.max(0, AppController.currentDevice), DeviceList.count - 1) : -1
    }
    readonly property string phoneName: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        if (row < 0) return "未选择手机"
        const value = DeviceList.roleAt(row, "name")
        return value === undefined || value === null || String(value).length === 0
            ? "手机" : String(value)
    }
    readonly property string phoneOsVersion: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        if (row < 0) return ""
        const value = DeviceList.roleAt(row, "osVersion")
        return value === undefined || value === null || String(value).length === 0
            ? "" : "Android " + String(value)
    }
    readonly property bool phoneOnline: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        return row >= 0 && Boolean(DeviceList.roleAt(row, "online"))
    }
    readonly property string phonePath: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        if (row < 0) return ""
        const value = DeviceList.roleAt(row, "path")
        return value === undefined || value === null ? "" : String(value)
    }
    readonly property int phoneBattery: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        if (row < 0) return -1
        const value = DeviceList.roleAt(row, "battery")
        return value === undefined || value === null ? -1 : Number(value)
    }
    readonly property bool phoneCharging: {
        win.phoneRevision
        DeviceList.revision
        const row = win.phoneRow
        return row >= 0 && Boolean(DeviceList.roleAt(row, "charging"))
    }
    readonly property string deviceId: {
        win.phoneRevision
        DeviceList.revision
        return win.phoneRow >= 0 ? DeviceList.deviceIdAt(win.phoneRow) : ""
    }
    function pathLabel(path) {
        switch (path) {
        case "lan":
        case "wifi": return "Wi‑Fi"
        case "usb": return "USB"
        case "usbnet": return "USB 网络"
        case "bluetooth": return "蓝牙"
        case "relay": return "中继"
        default: return "已连接"
        }
    }
    readonly property string statusText: {
        if (!win.phoneOnline)
            return "离线"
        let text = win.pathLabel(win.phonePath)
        if (win.phoneBattery >= 0)
            text += " · " + Math.round(win.phoneBattery) + "%"
        if (win.phoneCharging)
            text += " · 充电中"
        return text
    }

    onActiveChanged: {
        if (active) {
            autoHideTimer.stop()
            if (!win._closing)
                win._wasActive = true
        } else if (win._wasActive && win.visible && !win._closing) {
            // A taskbar/tray click blurs the panel for an instant; wait a short
            // grace so toggle() can retract it deliberately instead of the
            // panel hiding and then re-presenting ("never closes" feel).
            autoHideTimer.restart()
        }
    }
    onVisibleChanged: {
        if (visible)
            win.reposition()
    }
    onEditModeChanged: if (visible) Qt.callLater(() => win.reposition())

    // Focus-loss grace: after the panel blurs, give ~200 ms before auto-hiding.
    // If the tray click lands in that window, toggle() begins the close itself
    // (cancelling this timer); otherwise the panel still hides on its own.
    Timer {
        id: autoHideTimer
        interval: 210
        onTriggered: {
            if (win.visible && !win._closing)
                win.beginClose()
        }
    }

    // Hides the window once the retract animation has played out.
    Timer {
        id: closeFinishTimer
        interval: win._disappearMs
        onTriggered: win._finishHide()
    }

    Component.onCompleted: win.loadModules()

    Shortcut {
        sequences: [StandardKey.Cancel]
        enabled: win.visible
        onActivated: win.dismiss()
    }

    Rectangle {
        id: surface
        x: 0
        y: win._shown ? 0 : 12
        width: parent.width
        height: parent.height
        radius: 16
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant

        // Pop-in / retract: fade + a small scale + a rise from the taskbar side.
        // Reduced motion shows/hides instantly.
        opacity: win._shown ? 1 : 0
        scale: win._shown ? 1 : 0.95
        transformOrigin: Item.Center
        Behavior on opacity {
            enabled: !Theme.reduceMotion
            NumberAnimation {
                duration: win._shown ? win._appearMs : win._disappearMs
                easing.type: win._shown ? Easing.OutCubic : Easing.InCubic
            }
        }
        Behavior on scale {
            enabled: !Theme.reduceMotion
            NumberAnimation {
                duration: win._shown ? win._appearMs : win._disappearMs
                easing.type: win._shown ? Easing.OutCubic : Easing.InCubic
            }
        }
        Behavior on y {
            enabled: !Theme.reduceMotion
            NumberAnimation {
                duration: win._shown ? win._appearMs : win._disappearMs
                easing.type: win._shown ? Easing.OutCubic : Easing.InCubic
            }
        }

        Flickable {
            id: scroll
            anchors.fill: parent
            anchors.margins: 14
            contentWidth: width
            contentHeight: contentColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentColumn
                width: scroll.width
                spacing: 10

                Item {
                    id: headerRow
                    width: parent.width
                    height: 38

                    Column {
                        anchors.left: parent.left
                        anchors.right: headerButtons.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Text {
                            text: "手机面板"
                            color: Theme.surfaceContent
                            font.family: Theme.fontUi
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            text: win.phoneName + (win.phoneOnline ? " · 已连接" : " · 离线")
                            color: Theme.surfaceContentVariant
                            font.family: Theme.fontUi
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    Row {
                        id: headerButtons
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Button {
                            variant: "tonal"
                            size: "sm"
                            text: win.editMode ? "完成" : "编辑"
                            onClicked: win.editMode = !win.editMode
                        }
                        IconButton {
                            label: "关闭手机面板"
                            iconPath: Icons.close
                            onClicked: win.dismiss()
                        }
                    }
                }

                Repeater {
                    model: win.moduleOrder
                    delegate: Rectangle {
                        id: moduleCard
                        required property string modelData
                        required property int index
                        width: contentColumn.width
                        height: moduleColumn.implicitHeight + 24
                        radius: 12
                        color: Theme.cardColor
                        border.width: 1
                        border.color: Theme.outlineVariant

                        Column {
                            id: moduleColumn
                            x: 12
                            y: 10
                            width: parent.width - 24
                            spacing: 8

                            Item {
                                id: moduleHeader
                                width: parent.width
                                height: 28
                                Text {
                                    anchors.left: parent.left
                                    anchors.right: moduleButtons.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.moduleTitle(moduleCard.modelData)
                                    color: Theme.surfaceContent
                                    font.family: Theme.fontUi
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Row {
                                    id: moduleButtons
                                    visible: win.editMode
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Button {
                                        variant: "text"
                                        size: "sm"
                                        text: "上移"
                                        enabled: moduleCard.index > 0
                                        onClicked: win.moveModule(moduleCard.index, -1)
                                    }
                                    Button {
                                        variant: "text"
                                        size: "sm"
                                        text: "下移"
                                        enabled: moduleCard.index < win.moduleOrder.length - 1
                                        onClicked: win.moveModule(moduleCard.index, 1)
                                    }
                                    Button {
                                        variant: "text"
                                        size: "sm"
                                        text: "隐藏"
                                        onClicked: win.hideModule(moduleCard.modelData)
                                    }
                                }
                            }

                            Loader {
                                width: parent.width
                                active: true
                                sourceComponent: moduleCard.modelData === "phone" ? phoneComponent
                                    : moduleCard.modelData === "notifications" ? notificationsComponent
                                    : quickComponent
                            }
                        }
                    }
                }

                Flow {
                    width: parent.width
                    spacing: 6
                    visible: win.editMode && win.hiddenModules.length > 0

                    Text {
                        text: "添加模块："
                        color: Theme.surfaceContentVariant
                        font.family: Theme.fontUi
                        font.pixelSize: 12
                        height: 28
                        verticalAlignment: Text.AlignVCenter
                    }
                    Repeater {
                        model: win.hiddenModules
                        Button {
                            required property string modelData
                            variant: "tonal"
                            size: "sm"
                            text: "+ " + win.moduleTitle(modelData)
                            onClicked: win.addModule(modelData)
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.outlineVariant
                }

                Row {
                    width: parent.width
                    spacing: 8
                    Button {
                        variant: "tonal"
                        size: "sm"
                        iconPath: Icons.window
                        text: "进入主界面"
                        onClicked: win.requestMain()
                    }
                    Text {
                        height: 32
                        verticalAlignment: Text.AlignVCenter
                        text: win.editMode ? "编辑模式：可上移、下移、隐藏或添加模块" : "再次点击托盘图标可关闭"
                        color: Theme.surfaceContentVariant
                        font.family: Theme.fontUi
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        width: parent.width - 132
                    }
                }
            }
        }

        Item {
            id: rootPad
            anchors.fill: parent
            z: -1
            focus: true
        }
    }

    Component {
        id: phoneComponent
        Item {
            implicitHeight: body.implicitHeight
            height: implicitHeight
            width: parent ? parent.width : 0

            Column {
                id: body
                width: parent.width
                spacing: 12

                Row {
                    width: parent.width
                    spacing: 14

                    Rectangle {
                        width: 82
                        height: 132
                        radius: 17
                        color: Theme.surfaceContainer
                        border.width: 2
                        border.color: win.phoneOnline ? Theme.primary : Theme.outlineVariant

                        Rectangle {
                            width: 26
                            height: 3
                            radius: 1.5
                            color: Theme.outlineVariant
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 8
                        }

                        Rectangle {
                            visible: win.phoneOnline
                            anchors.centerIn: parent
                            width: 52
                            height: 52
                            radius: 26
                            color: "transparent"
                            border.width: 3
                            border.color: win.phoneCharging ? Theme.primary : Theme.surfaceContent
                            Text {
                                anchors.centerIn: parent
                                text: win.phoneBattery >= 0 ? Math.round(win.phoneBattery) + "%" : "—"
                                color: Theme.surfaceContent
                                font.family: Theme.fontUi
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }

                        Text {
                            visible: !win.phoneOnline
                            anchors.centerIn: parent
                            text: "离线"
                            color: Theme.surfaceContentVariant
                            font.family: Theme.fontUi
                            font.pixelSize: 13
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 96
                        spacing: 6

                        Text {
                            width: parent.width
                            text: win.phoneName
                            color: Theme.surfaceContent
                            font.family: Theme.fontUi
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: win.phoneOsVersion
                            color: Theme.surfaceContentVariant
                            font.family: Theme.fontUi
                            font.pixelSize: 12
                            visible: text.length > 0
                        }
                        Rectangle {
                            width: Math.min(parent.width, statusLabel.implicitWidth + 22)
                            height: 28
                            radius: 14
                            color: Theme.surfaceContainer
                            Text {
                                id: statusLabel
                                anchors.centerIn: parent
                                text: win.statusText
                                color: win.phoneOnline ? Theme.surfaceContent : Theme.surfaceContentVariant
                                font.family: Theme.fontUi
                                font.pixelSize: 12
                            }
                        }
                        Text {
                            visible: win.phoneOnline && win.phoneCharging
                            text: win.phoneBattery >= 0 ? "充电中 · " + Math.round(win.phoneBattery) + "%" : "充电中"
                            color: Theme.primary
                            font.family: Theme.fontUi
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    Component {
        id: notificationsComponent
        Item {
            implicitHeight: 420
            height: implicitHeight
            width: parent ? parent.width : 0
            WheelNotificationsPopup {
                anchors.fill: parent
                deviceId: win.deviceId
                deviceName: win.phoneName
            }
        }
    }

    Component {
        id: quickComponent
        Item {
            implicitHeight: quickRow.implicitHeight
            height: implicitHeight
            width: parent ? parent.width : 0
            Row {
                id: quickRow
                spacing: 8
                Button {
                    variant: "tonal"
                    size: "sm"
                    iconPath: Icons.bell
                    text: "通知页"
                    onClicked: win.requestPage("notifications")
                }
                Button {
                    variant: "tonal"
                    size: "sm"
                    iconPath: Icons.messages
                    text: "消息"
                    onClicked: win.requestPage("messages")
                }
                Button {
                    variant: "tonal"
                    size: "sm"
                    iconPath: Icons.call
                    text: "通话"
                    onClicked: win.requestPage("calls")
                }
            }
        }
    }
}

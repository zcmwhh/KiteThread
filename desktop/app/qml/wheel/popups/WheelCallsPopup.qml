// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Wheel → Calls: the compact twin of pages/CallsPage.qml.
//
// - The active call uses the real CallCard (all phone call controls, keypad,
//   PC audio, end call). Recent calls get a compact list with same-day/time,
//   direction and duration; Contacts is the second tab. Tapping a row fills
//   the dialer; the call button (or Enter in the number box) dials through
//   PhoneCall.dial. Refresh, Load older, search and the permission/offline
//   states follow the page's wording and bridge calls.
// - PhoneCall.open(deviceId) is called on open (the page does the same when
//   the device changes) and the previously shown device is restored on close
//   when there was one, so the shared bridge cursor is left as we found it.
// - Not included from the full page: contact details pane, the 3x4 keypad in
//   the dialer (a phone's in-call keypad is in CallCard), selection actions
//   (copy / text from row) and the Bluetooth HFP setup buttons (CallCard still
//   shows its HFP status row).
Item {
    id: root
    property string deviceId: ""
    property string deviceName: ""
    // "recent" (call log) or "contacts".
    property string tab: "recent"
    // The 3x4 dial pad under the number box is folded away until asked for.
    property bool keypadOpen: false
    property bool _started: false
    property string _restoreDevice: ""

    function takeInitialFocus() {
        if (!root.phoneOffline)
            dialInput.forceActiveFocus()
    }

    readonly property var callLog: { try { return JSON.parse(PhoneCall.callLog) } catch (e) { return [] } }
    readonly property var contacts: { try { return JSON.parse(PhoneCall.contacts) } catch (e) { return [] } }
    readonly property string query: search.text.trim()
    readonly property var shownCalls: root.query.length === 0 ? root.callLog
        : root.callLog.filter(c => AppController.textMatches(root.query, (c.name || "") + " " + c.number, c.name || ""))
    readonly property var shownContacts: root.query.length === 0 ? root.contacts
        : root.contacts.filter(c => {
            const nums = (c.numbers || []).map(n => n.number + " " + (n.label || "")).join(" ")
            return AppController.textMatches(root.query, c.name + " " + nums, c.name)
        })

    // Same condition as CallsPage.phoneOffline.
    readonly property bool phoneOffline: root.deviceId.length === 0
        || (PhoneCall.logStatus === "offline" && PhoneCall.contactsStatus === "offline"
            && root.callLog.length === 0 && root.contacts.length === 0)

    readonly property bool recentLoading: PhoneCall.logStatus === "loading" && root.callLog.length === 0
    readonly property bool recentEmpty: root.callLog.length === 0 && !root.recentLoading
        && PhoneCall.logStatus !== "ready"
    readonly property bool recentReady: root.callLog.length > 0 || PhoneCall.logStatus === "ready"

    readonly property bool contactsLoading: PhoneCall.contactsStatus === "loading" && root.contacts.length === 0
    readonly property bool contactsEmpty: root.contacts.length === 0 && !root.contactsLoading
        && PhoneCall.contactsStatus !== "ready"
    readonly property bool contactsReady: root.contacts.length > 0 || PhoneCall.contactsStatus === "ready"

    readonly property string logTitle: PhoneCall.logStatus === "off"
        ? qsTr("Calls are off for %1").arg(root.deviceName)
        : PhoneCall.logStatus === "unsupported" ? qsTr("Allow call log on %1").arg(root.deviceName)
        : PhoneCall.logStatus === "offline" ? qsTr("%1 isn't connected").arg(root.deviceName)
        : qsTr("Couldn't load recent calls")
    readonly property string logBody: PhoneCall.logStatus === "off"
        ? qsTr("Enable Calls in Settings.")
        : PhoneCall.logStatus === "unsupported" ? qsTr("Grant call log permission on %1.").arg(root.deviceName)
        : PhoneCall.logStatus === "offline" ? qsTr("Connect %1 to view recent calls.").arg(root.deviceName)
        : qsTr("Unable to load call log.")

    readonly property string contactsTitle: PhoneCall.contactsStatus === "off"
        ? qsTr("Contacts are off for %1").arg(root.deviceName)
        : PhoneCall.contactsStatus === "unsupported" ? qsTr("Allow contacts on %1").arg(root.deviceName)
        : PhoneCall.contactsStatus === "offline" ? qsTr("%1 isn't connected").arg(root.deviceName)
        : qsTr("Couldn't load contacts")
    readonly property string contactsBody: PhoneCall.contactsStatus === "off"
        ? qsTr("Enable Contacts in Settings.")
        : PhoneCall.contactsStatus === "unsupported" ? qsTr("Grant contacts permission on %1.").arg(root.deviceName)
        : PhoneCall.contactsStatus === "offline" ? qsTr("Connect %1 to view contacts.").arg(root.deviceName)
        : qsTr("Unable to load contacts.")

    // ---- helpers (same as CallsPage) ----
    function digits(s) {
        const d = (s || "").replace(/\D/g, "")
        return d.length > 9 ? d.slice(d.length - 9) : d
    }
    function hueOf(name) {
        let h = 0
        for (let i = 0; i < name.length; i++)
            h = (h * 31 + name.charCodeAt(i)) % 360
        return h / 360
    }
    // "14:05", "Yesterday", "Tue" or a date.
    function shortTime(ms) {
        const date = new Date(ms)
        const now = new Date()
        if (date.toDateString() === now.toDateString())
            return date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1)
        if (date.toDateString() === yesterday.toDateString())
            return qsTr("Yesterday")
        if (now - date < 6 * 24 * 3600 * 1000)
            return date.toLocaleDateString(Qt.locale(), "ddd")
        return date.toLocaleDateString(Qt.locale(), Locale.ShortFormat)
    }
    function formatDuration(seconds) {
        if (!seconds || seconds <= 0)
            return ""
        const h = Math.floor(seconds / 3600)
        const m = Math.floor((seconds % 3600) / 60)
        const s = seconds % 60
        if (h > 0)
            return h + ":" + String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0")
        if (m > 0)
            return m + ":" + String(s).padStart(2, "0")
        return qsTr("%1s").arg(s)
    }

    function placeCall(number) {
        const n = (number || "").trim()
        if (n.length === 0 || !PhoneCall.canDial || PhoneCall.dialing)
            return
        PhoneCall.dial(n)
    }
    // A row tap only fills the number box (as in CallsPage); the dial button calls.
    function pickNumber(number) {
        dialInput.text = number || ""
    }

    // Dial pad: keys append to the number box, backspace removes the last one.
    function pressDialKey(ch) {
        dialInput.text = dialInput.text + ch
    }
    function backspaceDial() {
        dialInput.text = dialInput.text.slice(0, -1)
    }

    function load() {
        if (root.deviceId.length > 0)
            PhoneCall.open(root.deviceId)
    }

    onDeviceIdChanged: {
        search.clear()
        root.tab = "recent"
        root.keypadOpen = false
        if (root._started)
            load()
    }

    Component.onCompleted: {
        root._started = true
        _restoreDevice = PhoneCall.device
        load()
    }
    // Leave the shared "shown phone" as we found it when we switched it.
    Component.onDestruction: {
        if (_restoreDevice.length > 0 && _restoreDevice !== root.deviceId)
            PhoneCall.open(_restoreDevice)
    }

    // ---- No phone / offline: same wording as the page's centre state ----
    WheelPopupEmpty {
        anchors.centerIn: parent
        visible: root.phoneOffline
        iconName: Icons.call
        title: root.deviceId.length === 0 ? qsTr("Call from your PC")
            : qsTr("%1 isn't connected").arg(root.deviceName)
        body: root.deviceId.length === 0 ? qsTr("Pair your phone to view calls and contacts.")
            : qsTr("Connect %1 to view calls and contacts.").arg(root.deviceName)
    }

    Item {
        anchors.fill: parent
        visible: !root.phoneOffline

        ScrollRail { flick: flick }

        Flickable {
            id: flick
            anchors.fill: parent
            contentWidth: width
            contentHeight: column.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: column
                width: flick.width
                spacing: 10

                // ---- Recent · Contacts, then Refresh ----
                Item {
                    width: parent.width
                    height: 36

                    Segmented {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        options: [
                            { value: "recent", label: qsTr("Recent") },
                            { value: "contacts", label: qsTr("Contacts") }
                        ]
                        value: root.tab
                        onPicked: (v) => {
                            root.tab = v
                            flick.contentY = 0
                        }
                    }

                    IconButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36
                        iconPath: Icons.refresh
                        label: qsTr("Refresh")
                        enabled: PhoneCall.logStatus !== "loading" && PhoneCall.contactsStatus !== "loading"
                        opacity: enabled ? 1 : 0.4
                        onClicked: PhoneCall.refresh()
                    }
                }

                WheelPopupSearch {
                    id: search
                    width: parent.width
                    height: 36
                    placeholder: root.tab === "recent" ? qsTr("Search calls") : qsTr("Search contacts")
                    accessibleName: root.tab === "recent" ? qsTr("Search calls") : qsTr("Search contacts")
                }

                // ---- The call in progress on the phone (real CallCard) ----
                CallCard {
                    width: parent.width
                    visible: PhoneCall.active && PhoneCall.device === root.deviceId
                }

                // ---- Dialer: number box + dial pad + call ----
                Card {
                    id: dialerCard
                    width: parent.width
                    padding: 12

                    Column {
                        id: dialColumn
                        width: parent.width
                        spacing: 8

                        Row {
                            width: parent.width
                            spacing: 8

                            Rectangle {
                                id: dialBox
                                width: parent.width - callButton.width - dialpadButton.width
                                    - parent.spacing * 2
                                height: 40
                                radius: Theme.graphite ? Theme.radiusSm : Theme.radiusLg
                                color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHighest)
                                border.width: dialInput.activeFocus ? 2 : (Theme.graphite || Theme.glass ? 1 : 0)
                                border.color: dialInput.activeFocus ? Theme.primary : (Theme.glass ? Theme.cardBorder : Theme.outlineVariant)

                                TextInput {
                                    id: dialInput
                                    objectName: "wheelDialInput"
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: TextInput.AlignHCenter
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.textPx(18)
                                    font.weight: 600
                                    renderType: Theme.textRenderType
                                    color: Theme.surfaceContent
                                    selectionColor: Theme.primaryContainer
                                    selectedTextColor: Theme.primaryContainerContent
                                    inputMethodHints: Qt.ImhDialableCharactersOnly
                                    clip: true
                                    Accessible.name: qsTr("Phone number to call")
                                    Keys.onReturnPressed: root.placeCall(dialInput.text)
                                    Keys.onEnterPressed: root.placeCall(dialInput.text)

                                    Txt {
                                        anchors.centerIn: parent
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        visible: Theme.hintShown(dialInput)
                                        role: "body"
                                        muted: true
                                        text: qsTr("Enter a number")
                                    }
                                }
                            }

                            IconButton {
                                id: dialpadButton
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 40
                                iconPath: Icons.dialpad
                                tonal: root.keypadOpen
                                iconFilled: root.keypadOpen
                                label: root.keypadOpen ? qsTr("Hide dial pad") : qsTr("Show dial pad")
                                Accessible.name: label
                                onClicked: root.keypadOpen = !root.keypadOpen
                            }

                            Button {
                                id: callButton
                                anchors.verticalCenter: parent.verticalCenter
                                iconPath: Icons.call
                                text: qsTr("Call")
                                enabled: dialInput.text.trim().length > 0 && PhoneCall.canDial && !PhoneCall.dialing
                                onClicked: root.placeCall(dialInput.text)
                            }
                        }

                        // ---- 3x4 dial pad: 1-9, *0# ; typing goes into the number box ----
                        Grid {
                            id: keypad
                            width: parent.width
                            visible: root.keypadOpen
                            columns: 3
                            rowSpacing: 6
                            columnSpacing: 6
                            readonly property real keyWidth: (width - columnSpacing * 2) / 3

                            Repeater {
                                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]

                                delegate: Rectangle {
                                    id: key
                                    required property string modelData
                                    width: keypad.keyWidth
                                    height: 42
                                    radius: Theme.radiusMd
                                    color: Theme.graphite ? "transparent" : (Theme.glass
                                        ? Theme.tileColor
                                        : (keyHover.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh))
                                    border.width: Theme.graphite || Theme.glass ? 1 : 0
                                    border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: key.modelData
                                    Accessible.onPressAction: root.pressDialKey(key.modelData)
                                    Keys.onReturnPressed: root.pressDialKey(key.modelData)
                                    Keys.onEnterPressed: root.pressDialKey(key.modelData)
                                    Keys.onSpacePressed: root.pressDialKey(key.modelData)

                                    Txt {
                                        anchors.centerIn: parent
                                        role: "title"
                                        text: key.modelData
                                    }

                                    HoverHandler { id: keyHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: root.pressDialKey(key.modelData) }
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: backspaceButton.height
                            visible: root.keypadOpen

                            IconButton {
                                id: backspaceButton
                                anchors.right: parent.right
                                width: 36
                                height: 36
                                iconPath: Icons.backspace
                                label: qsTr("Delete last digit")
                                enabled: dialInput.text.length > 0
                                opacity: enabled ? 1 : 0.4
                                onClicked: root.backspaceDial()
                            }
                        }
                    }
                }

                // ---- Recent calls tab ----
                Column {
                    width: parent.width
                    spacing: 2
                    visible: root.tab === "recent"

                    Item {
                        width: parent.width
                        height: 80
                        visible: root.recentLoading

                        Spinner { anchors.centerIn: parent }
                    }

                    Item {
                        width: parent.width
                        height: recentEmpty.height + 40
                        visible: root.recentEmpty

                        WheelPopupEmpty {
                            id: recentEmpty
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 20
                            width: Math.min(parent.width - 24, 340)
                            iconName: Icons.call
                            title: root.logTitle
                            body: root.logBody
                            actionText: PhoneCall.logStatus === "failed" ? qsTr("Try again") : ""
                            onActionRequested: PhoneCall.refresh()
                        }
                    }

                    Item {
                        width: parent.width
                        height: noCalls.implicitHeight + 36
                        visible: root.recentReady && root.shownCalls.length === 0

                        Txt {
                            id: noCalls
                            anchors.centerIn: parent
                            role: "body"
                            muted: true
                            text: root.query.length > 0 ? qsTr("No calls match.") : qsTr("No recent calls.")
                        }
                    }

                    Repeater {
                        model: root.shownCalls

                        delegate: Item {
                            id: crow
                            required property var modelData
                            readonly property var entry: modelData
                            readonly property bool missed: entry.direction === "missed"
                            // A withheld number comes with no number at all.
                            readonly property string displayName: (entry.name && entry.name.length > 0) ? entry.name
                                : (entry.number && entry.number.length > 0) ? entry.number : qsTr("Unknown caller")
                            readonly property bool named: !!(entry.name && entry.name.length > 0 && !/^[\d+(#*]/.test(entry.name))
                            readonly property string durText: root.formatDuration(entry.duration)
                            readonly property string dirLabel: entry.direction === "missed" ? qsTr("Missed")
                                : entry.direction === "outgoing" ? qsTr("Outgoing")
                                : entry.direction === "rejected" ? qsTr("Declined")
                                : qsTr("Incoming")

                            width: column.width
                            height: 56
                            activeFocusOnTab: true
                            Accessible.role: Accessible.ListItem
                            Accessible.name: displayName + ", " + dirLabel + ", " + root.shortTime(entry.date)
                            Accessible.onPressAction: root.pickNumber(entry.number)
                            Keys.onPressed: (event) => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                    root.pickNumber(entry.number)
                                    event.accepted = true
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: Theme.radiusLg
                                color: hover.hovered
                                    ? Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b, 0.06)
                                    : "transparent"
                                border.width: Theme.focusVisible(crow) ? 2 : 0
                                border.color: Theme.primary
                            }

                            Item {
                                id: callFace
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 36

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: width / 2
                                    visible: (crow.entry.photo || "").length > 0 && status === Image.Ready
                                    source: crow.entry.photo || ""
                                    sourceSize: Qt.size(72, 72)
                                    fillMode: Image.PreserveAspectCrop
                                }

                                Avatar {
                                    anchors.fill: parent
                                    visible: (crow.entry.photo || "").length === 0
                                    name: crow.named ? crow.displayName : ""
                                    iconPath: crow.named ? "" : Icons.person
                                    hue: crow.named ? root.hueOf(crow.displayName) : -1
                                    emphasized: crow.missed
                                }
                            }

                            Column {
                                anchors.left: callFace.right
                                anchors.leftMargin: 10
                                anchors.right: callRowButton.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Txt {
                                    width: parent.width
                                    text: crow.displayName
                                    role: "body"
                                    weight: crow.missed ? 650 : 500
                                    color: crow.missed ? Theme.error : Theme.surfaceContent
                                    elide: Text.ElideRight
                                }

                                Txt {
                                    width: parent.width
                                    role: "bodySmall"
                                    color: crow.missed ? Theme.error : Theme.surfaceContentVariant
                                    elide: Text.ElideRight
                                    text: {
                                        const parts = [crow.dirLabel]
                                        if (crow.durText.length > 0)
                                            parts.push(crow.durText)
                                        parts.push(root.shortTime(crow.entry.date))
                                        return parts.join(" · ")
                                    }
                                }
                            }

                            IconButton {
                                id: callRowButton
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34
                                height: 34
                                iconPath: Icons.call
                                label: qsTr("Call %1").arg(crow.displayName)
                                enabled: PhoneCall.canDial && !PhoneCall.dialing
                                    && (crow.entry.number || "").length > 0
                                opacity: enabled ? 1 : 0.4
                                onClicked: {
                                    root.pickNumber(crow.entry.number)
                                    root.placeCall(crow.entry.number)
                                }
                            }

                            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.pickNumber(crow.entry.number) }
                        }
                    }

                    Item {
                        width: parent.width
                        height: loadOlderButton.visible ? loadOlderButton.height + 8 : 0

                        Button {
                            id: loadOlderButton
                            anchors.centerIn: parent
                            visible: PhoneCall.moreLog && !PhoneCall.loadingOlder && root.tab === "recent"
                            variant: "text"
                            size: "sm"
                            text: qsTr("Load older")
                            onClicked: PhoneCall.loadOlder()
                        }
                    }
                }

                // ---- Contacts tab ----
                Column {
                    width: parent.width
                    spacing: 2
                    visible: root.tab === "contacts"

                    Item {
                        width: parent.width
                        height: 80
                        visible: root.contactsLoading

                        Spinner { anchors.centerIn: parent }
                    }

                    Item {
                        width: parent.width
                        height: contactsEmptyState.height + 40
                        visible: root.contactsEmpty

                        WheelPopupEmpty {
                            id: contactsEmptyState
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 20
                            width: Math.min(parent.width - 24, 340)
                            iconName: Icons.person
                            title: root.contactsTitle
                            body: root.contactsBody
                            actionText: PhoneCall.contactsStatus === "failed" ? qsTr("Try again") : ""
                            onActionRequested: PhoneCall.refresh()
                        }
                    }

                    Item {
                        width: parent.width
                        height: noContacts.implicitHeight + 36
                        visible: root.contactsReady && root.shownContacts.length === 0

                        Txt {
                            id: noContacts
                            anchors.centerIn: parent
                            role: "body"
                            muted: true
                            text: root.query.length > 0 ? qsTr("No contacts match.") : qsTr("No contacts on this phone.")
                        }
                    }

                    Repeater {
                        model: root.shownContacts

                        delegate: Item {
                            id: krow
                            required property var modelData
                            readonly property var contact: modelData
                            readonly property var primaryEntry: (contact.numbers && contact.numbers.length > 0) ? contact.numbers[0] : null
                            readonly property string primaryNumber: primaryEntry ? (primaryEntry.number || "") : ""
                            readonly property string primaryLabel: primaryEntry && primaryEntry.label ? primaryEntry.label : ""
                            readonly property bool named: !!contact.name && !/^[\d+(#*]/.test(contact.name)
                            readonly property string displayName: (contact.name && contact.name.length > 0)
                                ? contact.name : (primaryNumber.length > 0 ? primaryNumber : qsTr("Unknown caller"))

                            width: column.width
                            height: 56
                            activeFocusOnTab: true
                            Accessible.role: Accessible.ListItem
                            Accessible.name: displayName + (primaryNumber.length > 0 ? ", " + primaryNumber : "")
                            Accessible.onPressAction: root.pickNumber(primaryNumber)
                            Keys.onPressed: (event) => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                    root.pickNumber(primaryNumber)
                                    event.accepted = true
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: Theme.radiusLg
                                color: kHover.hovered
                                    ? Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b, 0.06)
                                    : "transparent"
                                border.width: Theme.focusVisible(krow) ? 2 : 0
                                border.color: Theme.primary
                            }

                            Item {
                                id: contactFace
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 36

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: width / 2
                                    visible: (krow.contact.photo || "").length > 0 && status === Image.Ready
                                    source: krow.contact.photo || ""
                                    sourceSize: Qt.size(72, 72)
                                    fillMode: Image.PreserveAspectCrop
                                }

                                Avatar {
                                    anchors.fill: parent
                                    visible: (krow.contact.photo || "").length === 0
                                    name: krow.named ? krow.displayName : ""
                                    iconPath: krow.named ? "" : Icons.person
                                    hue: krow.named ? root.hueOf(krow.displayName) : -1
                                }
                            }

                            Column {
                                anchors.left: contactFace.right
                                anchors.leftMargin: 10
                                anchors.right: contactRowButton.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Txt {
                                    width: parent.width
                                    role: "body"
                                    weight: 500
                                    text: krow.displayName
                                    elide: Text.ElideRight
                                }

                                Txt {
                                    width: parent.width
                                    role: "bodySmall"
                                    muted: true
                                    elide: Text.ElideRight
                                    text: krow.primaryLabel.length > 0
                                        ? krow.primaryLabel + " · " + krow.primaryNumber
                                        : krow.primaryNumber
                                }
                            }

                            IconButton {
                                id: contactRowButton
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34
                                height: 34
                                iconPath: Icons.call
                                label: qsTr("Call %1").arg(krow.displayName)
                                enabled: PhoneCall.canDial && !PhoneCall.dialing && krow.primaryNumber.length > 0
                                opacity: enabled ? 1 : 0.4
                                onClicked: {
                                    root.pickNumber(krow.primaryNumber)
                                    root.placeCall(krow.primaryNumber)
                                }
                            }

                            HoverHandler { id: kHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.pickNumber(krow.primaryNumber) }
                        }
                    }
                }
            }
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Wheel → Messages: the compact twin of pages/MessagesPage.qml.
//
// - The conversation list (search + unread badges + app tags), the open
//   conversation (text bubbles with newest pinned to the bottom, Load older)
//   and the reply box all use the real Messages bridge (Messages.open,
//   openThread, send, loadOlder, drafts...). A simple "New message" composer
//   uses Messages.sendTo. Long-press / selection / attachments / delete /
//   archive are left to the main window; this popup is for reading and replying.
// - Bridge note: `Messages` has ONE app-wide open thread and shown phone. We
//   snapshot Messages.device / Messages.thread before opening and restore
//   them on close when they existed, so the main window's Messages page
//   usually carries on where it was. The popup deliberately does NOT call
//   Messages.setOnScreen (that global flag belongs to the main page) — reading
//   a thread here therefore does not mark it read on the phone by itself.
Item {
    id: root
    property string deviceId: ""
    property string deviceName: ""

    // True while the "New message" composer is shown (no conversation).
    property bool composing: false
    // "<deviceId>|<threadId>" of the draft in the reply box (Messages.drafts).
    property string draftKey: ""
    property bool _started: false
    property bool _releasing: false
    property string _restoreDevice: ""
    property string _restoreThread: ""

    function takeInitialFocus() {
        if (root.composing) {
            toInput.forceActiveFocus()
        } else if (root.chatOpen) {
            if (!root.replyBlocked)
                replyInput.forceActiveFocus()
        } else if (root.deviceId.length > 0 && root.showListToolbar) {
            search.focusInput()
        }
    }

    readonly property var threads: { try { return JSON.parse(Messages.threads) } catch (e) { return [] } }
    readonly property var messages: { try { return JSON.parse(Messages.messages) } catch (e) { return [] } }
    // Newest first, for a ListView with BottomToTop (same order as the page's
    // messageRows) so a short conversation sits at the bottom by the box.
    readonly property var rows: {
        const out = []
        for (let i = root.messages.length - 1; i >= 0; i--)
            out.push(root.messages[i])
        return out
    }
    readonly property var openThread: {
        const t = root.threads.find(t => t.id === Messages.thread)
        return t === undefined ? null : t
    }
    readonly property bool ready: Messages.status === "ready"
    readonly property bool listHasContent: root.threads.length > 0 || Messages.hasChatThreads
    readonly property bool loadingList: Messages.status === "loading" && !root.listHasContent

    readonly property bool chatOpen: root.deviceId.length > 0 && Messages.thread.length > 0
        && root.openThread !== null
    readonly property bool listMode: !root.chatOpen && !root.composing
    readonly property bool showListToolbar: root.deviceId.length > 0 && (root.ready || root.listHasContent)

    readonly property string query: search.text.trim()
    readonly property var shownThreads: root.query.length === 0 ? root.threads
        : root.threads.filter(t => AppController.textMatches(root.query,
            t.title + " " + t.addresses + " " + (t.appName || "") + " " + (t.lastSender || "") + " " + t.snippet,
            t.title + " " + (t.lastSender || "")))

    // ---- The list's unavailable / empty wording (from MessagesPage.qml) ----
    readonly property string listEmptyTitle: root.deviceId.length === 0 ? qsTr("Text from your PC")
        : Messages.status === "offline" ? qsTr("%1 isn't connected").arg(root.deviceName)
        : Messages.status === "off" ? qsTr("Messages are off for %1").arg(root.deviceName)
        : Messages.status === "unsupported" ? qsTr("Allow texting on %1").arg(root.deviceName)
        : qsTr("Couldn't load messages")
    readonly property string listEmptyBody: root.deviceId.length === 0 ? qsTr("Pair your phone to read and send texts.")
        : Messages.status === "offline" ? qsTr("Connect %1 to view messages.").arg(root.deviceName)
        : Messages.status === "off" ? qsTr("Enable Messages in Settings.")
        : Messages.status === "unsupported" ? qsTr("Grant SMS permission on %1.").arg(root.deviceName)
        : qsTr("Unable to load messages.")
    readonly property bool listEmptyShown: root.listMode && (root.deviceId.length === 0
        || (Messages.status !== "loading" && Messages.status !== "ready" && !root.listHasContent))
    readonly property bool listSpinnerShown: root.listMode && root.deviceId.length > 0 && root.loadingList

    // ---- Reply box state ----
    readonly property bool groupSms: root.chatOpen && root.openThread !== null
        && root.openThread.group === true && root.openThread.isChat !== true
    readonly property bool chatRepliesOff: Messages.currentIsChat && !Messages.currentCanReply
    readonly property bool groupBlocked: root.groupSms && !Messages.canGroup
    readonly property bool replyBlocked: root.chatRepliesOff || root.groupBlocked
    readonly property bool canSendReply: root.chatOpen && !root.replyBlocked && !Messages.sending
        && (Messages.currentIsChat || root.ready)
        && replyInput.text.trim().length > 0
    readonly property string replyPlaceholder: root.chatRepliesOff
        ? qsTr("Replies are available while the notification is active on your phone")
        : root.groupBlocked
            ? qsTr("Update NectarLink on the phone to reply to a group")
            : Messages.currentIsChat
                ? qsTr("Reply in %1…").arg(Messages.currentAppName)
                : qsTr("Text message")

    readonly property bool canSendNew: root.composing && root.ready && !Messages.sending
        && toInput.text.trim().length > 0 && composeInput.text.trim().length > 0
    readonly property bool replyInputDisabled: root.replyBlocked || !(Messages.currentIsChat || root.ready)

    // ---- helpers (time formatting from MessagesPage.qml) ----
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
    function hueOf(name) {
        let h = 0
        for (let i = 0; i < name.length; i++)
            h = (h * 31 + name.charCodeAt(i)) % 360
        return h / 360
    }

    // ---- bridge lifecycle ----
    function load() {
        if (root.deviceId.length > 0)
            Messages.open(root.deviceId)
    }
    onDeviceIdChanged: {
        root.composing = false
        switchDraft()
        // The initial value arrives before Component.onCompleted, which does
        // the first load (so the bridge is not opened twice).
        if (root._started)
            load()
    }

    function openConversation(t) {
        if (!t)
            return
        root.composing = false
        Messages.openThread(t.id)
    }
    function closeChat() {
        Messages.closeThread()
        root.composing = false
    }
    function startNew() {
        Messages.closeThread()
        root.composing = true
        toInput.text = ""
        composeInput.text = ""
        Qt.callLater(() => toInput.forceActiveFocus())
    }
    function cancelCompose() {
        toInput.text = ""
        composeInput.text = ""
        root.composing = false
        Qt.callLater(() => search.focusInput())
    }
    function sendNew() {
        if (!root.canSendNew)
            return
        Messages.sendTo(toInput.text.trim(), composeInput.text)
        toInput.text = ""
        composeInput.text = ""
        root.composing = false
    }

    function sendReply() {
        if (!root.canSendReply)
            return
        Messages.send(replyInput.text)
        replyInput.text = ""
        if (root.draftKey.length > 0)
            Messages.saveDraft(root.draftKey, "")
        messageList.positionViewAtBeginning()
    }

    // What was typed in each conversation stays with it, as on the page.
    function switchDraft() {
        const key = root.deviceId + "|" + Messages.thread
        if (key === root.draftKey)
            return
        if (root.draftKey.length > 0)
            Messages.saveDraft(root.draftKey, replyInput.text)
        root.draftKey = key
        replyInput.text = Messages.thread.length > 0 ? Messages.draft(key) : ""
    }

    Connections {
        target: Messages
        function onThreadChanged() {
            if (root._releasing)
                return
            root.switchDraft()
            if (Messages.thread.length > 0) {
                root.composing = false
                Qt.callLater(() => {
                    if (root.chatOpen && !root.replyBlocked)
                        replyInput.forceActiveFocus()
                })
            }
            messageList.positionViewAtBeginning()
        }
    }

    Component.onCompleted: {
        root._started = true
        root._restoreDevice = Messages.device
        root._restoreThread = Messages.thread
        load()
        switchDraft()
    }
    // Clean up the page-owned draft and put the shared bridge cursor back.
    Component.onDestruction: {
        root._releasing = true
        if (root.draftKey.length > 0)
            Messages.saveDraft(root.draftKey, replyInput.text)
        if (root._restoreDevice.length > 0 && root._restoreDevice !== root.deviceId)
            Messages.open(root._restoreDevice)
        if (root._restoreThread.length > 0)
            Messages.openThread(root._restoreThread)
        else
            Messages.closeThread()
    }

    // =====================================================================
    // Conversation list
    // =====================================================================
    Item {
        id: listView
        anchors.fill: parent
        visible: root.listMode

        Column {
            id: listTopArea
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8

            Row {
                width: parent.width
                height: 36
                spacing: 6
                visible: root.showListToolbar

                WheelPopupSearch {
                    id: search
                    height: 36
                    width: parent.width - newButton.width - parent.spacing
                    placeholder: qsTr("Search conversations")
                    accessibleName: qsTr("Search conversations")
                    onAccepted: if (root.shownThreads.length > 0) root.openConversation(root.shownThreads[0])
                }

                IconButton {
                    id: newButton
                    width: 36
                    height: 36
                    iconPath: Icons.edit
                    label: qsTr("New message")
                    onClicked: root.startNew()
                }
            }
        }

        Item {
            id: listBody
            anchors.top: listTopArea.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            Spinner {
                anchors.centerIn: parent
                visible: root.listSpinnerShown
            }

            WheelPopupEmpty {
                anchors.centerIn: parent
                visible: root.listEmptyShown
                iconName: Icons.messages
                title: root.listEmptyTitle
                body: root.listEmptyBody
                actionText: root.deviceId.length > 0 && Messages.status === "failed" ? qsTr("Try again") : ""
                onActionRequested: root.load()
            }

            ScrollRail { flick: threadFlick; visible: threadFlick.visible }

            Flickable {
                id: threadFlick
                anchors.fill: parent
                visible: root.listMode && root.showListToolbar && root.deviceId.length > 0
                contentWidth: width
                contentHeight: threadColumn.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: threadColumn
                    width: threadFlick.width
                    spacing: 2

                    Txt {
                        width: parent.width
                        visible: root.shownThreads.length === 0
                        topPadding: 24
                        horizontalAlignment: Text.AlignHCenter
                        role: "body"
                        muted: true
                        text: root.query.length > 0 ? qsTr("No conversations match.") : qsTr("No conversations yet.")
                    }

                    Repeater {
                        model: root.shownThreads

                        delegate: Item {
                            id: trow
                            required property var modelData
                            readonly property var thread: modelData
                            readonly property bool isChat: thread.isChat === true
                            readonly property bool group: thread.group === true
                            readonly property string titleText: thread.title || ""
                            readonly property bool named: !/^[\d+(#*]/.test(trow.titleText)
                            readonly property int unread: thread.id === Messages.thread ? 0 : (thread.unread || 0)
                            readonly property int fresh: thread.id === Messages.thread ? 0
                                : (thread.fresh === undefined ? (thread.unread || 0) : thread.fresh)

                            width: threadColumn.width
                            height: 64
                            activeFocusOnTab: true
                            Accessible.role: Accessible.ListItem
                            Accessible.name: trow.titleText + (trow.isChat && thread.appName ? " (" + thread.appName + ")" : "")
                                + ". " + (thread.snippet || "")
                            Accessible.onPressAction: root.openConversation(trow.thread)
                            Keys.onPressed: (event) => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                    root.openConversation(trow.thread)
                                    event.accepted = true
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: Theme.radiusLg
                                color: tHover.hovered
                                    ? Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b, 0.06)
                                    : "transparent"
                                border.width: Theme.focusVisible(trow) ? 2 : 0
                                border.color: Theme.primary
                            }

                            Item {
                                id: tface
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 38

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: width / 2
                                    visible: (trow.thread.photo || "").length > 0 && status === Image.Ready
                                    source: trow.thread.photo || ""
                                    sourceSize: Qt.size(76, 76)
                                    fillMode: Image.PreserveAspectCrop
                                }

                                Avatar {
                                    anchors.fill: parent
                                    visible: (trow.thread.photo || "").length === 0
                                    name: trow.named && !trow.group ? trow.titleText : ""
                                    iconPath: trow.group ? Icons.messages : (trow.named ? "" : Icons.person)
                                    hue: trow.named && !trow.group ? root.hueOf(trow.titleText) : -1
                                    emphasized: trow.unread > 0
                                }
                            }

                            Column {
                                anchors.left: tface.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                Item {
                                    width: parent.width
                                    height: nameText.height

                                    Txt {
                                        id: nameText
                                        anchors.left: parent.left
                                        width: Math.min(implicitWidth, parent.width - whenText.width
                                            - (appTag.visible ? appTag.width + 8 : 8))
                                        role: "body"
                                        weight: trow.unread > 0 ? 700 : 500
                                        elide: Text.ElideRight
                                        text: trow.titleText
                                    }

                                    Rectangle {
                                        id: appTag
                                        anchors.left: nameText.right
                                        anchors.leftMargin: 6
                                        anchors.verticalCenter: nameText.verticalCenter
                                        visible: trow.isChat && !!trow.thread.appName && trow.thread.appName.length > 0
                                        height: 18
                                        width: appTagText.implicitWidth + 12
                                        radius: 9
                                        color: Theme.surfaceContainerHighest

                                        Txt {
                                            id: appTagText
                                            anchors.centerIn: parent
                                            role: "label"
                                            size: 10
                                            muted: true
                                            text: trow.thread.appName || ""
                                        }
                                    }

                                    Txt {
                                        id: whenText
                                        anchors.right: parent.right
                                        anchors.baseline: nameText.baseline
                                        role: "bodySmall"
                                        color: trow.unread > 0 ? Theme.primary : Theme.surfaceContentVariant
                                        text: root.shortTime(trow.thread.date)
                                    }
                                }

                                Item {
                                    width: parent.width
                                    height: snippetText.height

                                    Txt {
                                        id: snippetText
                                        anchors.left: parent.left
                                        anchors.right: countBadge.visible ? countBadge.left : parent.right
                                        anchors.rightMargin: 8
                                        role: "bodySmall"
                                        muted: trow.unread === 0
                                        weight: trow.unread > 0 ? 650 : 400
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                        text: {
                                            const s = trow.thread.snippet || ""
                                            const sender = trow.thread.lastSender || ""
                                            if (trow.isChat && trow.group && sender.length > 0 && s.indexOf(sender + ":") !== 0)
                                                return sender + ": " + s
                                            return s
                                        }
                                    }

                                    Rectangle {
                                        id: countBadge
                                        anchors.right: parent.right
                                        anchors.verticalCenter: snippetText.verticalCenter
                                        visible: trow.fresh > 0
                                        width: Math.max(20, badgeCount.implicitWidth + 10)
                                        height: 20
                                        radius: 10
                                        color: Theme.primary

                                        Txt {
                                            id: badgeCount
                                            anchors.centerIn: parent
                                            role: "label"
                                            size: 11
                                            color: Theme.primaryContent
                                            text: trow.fresh
                                        }
                                    }
                                }
                            }

                            HoverHandler { id: tHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.openConversation(trow.thread) }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================
    // Open conversation
    // =====================================================================
    Item {
        id: chatView
        anchors.fill: parent
        visible: root.chatOpen

        Item {
            id: chatHeader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 40

            IconButton {
                id: backButton
                anchors.left: parent.left
                anchors.leftMargin: -6
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                iconPath: Icons.back
                label: qsTr("Back to conversations")
                onClicked: root.closeChat()
            }

            Column {
                anchors.left: backButton.right
                anchors.leftMargin: 4
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Txt {
                    width: parent.width
                    role: "body"
                    weight: 650
                    elide: Text.ElideRight
                    text: root.openThread ? (root.openThread.title || "") : ""
                }

                Txt {
                    width: parent.width
                    visible: text.length > 0
                    role: "caption"
                    muted: true
                    elide: Text.ElideRight
                    text: !root.openThread ? ""
                        : root.openThread.isChat ? (root.openThread.appName || Messages.currentAppName)
                        : (root.openThread.addresses && root.openThread.addresses !== root.openThread.title
                            ? root.openThread.addresses : "")
                }
            }
        }

        ListView {
            id: messageList
            anchors.top: chatHeader.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: replyBox.top
            anchors.bottomMargin: 8
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            // Newest at the bottom, listed first (see rows).
            verticalLayoutDirection: ListView.BottomToTop
            model: root.rows

            delegate: Bubble {
                required property var modelData
                width: messageList.width
                message: modelData
            }

            footer: Item {
                width: messageList.width
                height: Messages.loadingOlder ? 48 : (Messages.more ? 34 : 8)

                Spinner {
                    anchors.centerIn: parent
                    visible: Messages.loadingOlder
                }

                Button {
                    anchors.centerIn: parent
                    visible: Messages.more && !Messages.loadingOlder
                    variant: "text"
                    size: "sm"
                    text: qsTr("Load older")
                    onClicked: Messages.loadOlder()
                }
            }

            Txt {
                anchors.centerIn: parent
                width: Math.min(parent.width - 32, 320)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: root.messages.length === 0 && (root.ready || Messages.currentIsChat)
                role: "body"
                muted: true
                text: Messages.currentIsChat ? qsTr("No mirrored messages yet") : qsTr("No messages")
            }
        }

        // Compact bubble: the text (and images) with the outgoing/incoming tint.
        component Bubble: Item {
            id: bubble
            property var message: ({})
            readonly property bool mine: bubble.message.outgoing === true
            readonly property var imageList: bubble.message.images || []
            readonly property var audioList: bubble.message.audios || []
            readonly property string bodyText: bubble.message.body || ""
            readonly property string statusText: bubble.message.status === "failed" ? qsTr("Not sent")
                : bubble.message.status === "pending" ? qsTr("Sending…") : ""

            width: 200
            height: bubbleColumn.height + 8

            Column {
                id: bubbleColumn
                width: Math.min(bubble.width - 12, 420)
                x: bubble.mine ? bubble.width - width - 2 : 2
                spacing: 2

                Txt {
                    width: parent.width
                    visible: !bubble.mine && root.openThread !== null && root.openThread.group === true
                        && (bubble.message.sender || "").length > 0
                    role: "caption"
                    muted: true
                    elide: Text.ElideRight
                    text: bubble.message.sender || ""
                }

                Repeater {
                    model: bubble.imageList

                    delegate: RoundedImage {
                        width: Math.min(bubble.width * 0.62, 240)
                        height: Math.round(width * 0.7)
                        radius: Theme.radiusMd
                        source: modelData || ""
                        sourceSize: Qt.size(480, 480)
                        fillMode: Image.PreserveAspectCrop
                    }
                }

                Rectangle {
                    id: bubbleBody
                    visible: bubble.bodyText.length > 0
                    width: Math.min(bubbleColumn.width, Math.max(48, bubbleText.implicitWidth + 24))
                    height: bubbleText.implicitHeight + 18
                    radius: Theme.radiusLg
                    color: bubble.mine ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    border.width: Theme.graphite ? 1 : 0
                    border.color: Theme.outlineVariant

                    Txt {
                        id: bubbleText
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        role: "body"
                        color: bubble.mine ? Theme.primaryContainerContent : Theme.surfaceContent
                        text: bubble.bodyText
                    }
                }

                Txt {
                    width: parent.width
                    visible: bubble.audioList.length > 0
                    role: "bodySmall"
                    muted: true
                    text: qsTr("Voice message")
                }

                Txt {
                    width: parent.width
                    horizontalAlignment: bubble.mine ? Text.AlignRight : Text.AlignLeft
                    visible: bubble.statusText.length > 0
                    role: "caption"
                    color: bubble.message.status === "failed" ? Theme.error : Theme.surfaceContentVariant
                    text: bubble.statusText
                }
            }
        }

        // ---- Reply box ----
        Rectangle {
            id: replyBox
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 46
            radius: Theme.graphite ? Theme.radiusSm : 23
            color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHighest)
            border.width: replyInput.activeFocus ? 2 : (Theme.graphite || Theme.glass ? 1 : 0)
            border.color: replyInput.activeFocus ? Theme.primary : (Theme.glass ? Theme.cardBorder : Theme.outlineVariant)

            TextInput {
                id: replyInput
                objectName: "wheelReplyInput"
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.right: sendButton.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.fontUi
                font.variableAxes: Theme.fieldAxes
                font.pixelSize: Theme.textPx(14)
                renderType: Theme.textRenderType
                color: Theme.surfaceContent
                selectionColor: Theme.primaryContainer
                selectedTextColor: Theme.primaryContainerContent
                clip: true
                readOnly: root.replyInputDisabled
                Accessible.name: Messages.currentIsChat ? qsTr("Reply in %1").arg(Messages.currentAppName) : qsTr("Text message")
                Keys.onReturnPressed: root.sendReply()
                Keys.onEnterPressed: root.sendReply()

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    visible: Theme.hintShown(replyInput)
                    role: "body"
                    muted: true
                    elide: Text.ElideRight
                    text: root.replyPlaceholder
                }
            }

            IconButton {
                id: sendButton
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                iconPath: Icons.send
                label: qsTr("Send")
                tonal: root.canSendReply
                enabled: root.canSendReply
                onClicked: root.sendReply()
            }

            // Same in-place "sending" spinner the main page shows.
            Spinner {
                anchors.centerIn: sendButton
                visible: Messages.sending
            }
        }
    }

    // =====================================================================
    // New message (one recipient + text; Messages.sendTo)
    // =====================================================================
    Item {
        id: composeView
        anchors.fill: parent
        visible: root.composing

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 10

            Item {
                width: parent.width
                height: 40

                IconButton {
                    id: composeBack
                    anchors.left: parent.left
                    anchors.leftMargin: -6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34
                    height: 34
                    iconPath: Icons.back
                    label: qsTr("Back to conversations")
                    onClicked: root.cancelCompose()
                }

                Txt {
                    anchors.left: composeBack.right
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    role: "title"
                    text: qsTr("New message")
                }
            }

            Rectangle {
                width: parent.width
                height: 40
                radius: Theme.graphite ? Theme.radiusSm : Theme.radiusLg
                color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHighest)
                border.width: toInput.activeFocus ? 2 : (Theme.graphite || Theme.glass ? 1 : 0)
                border.color: toInput.activeFocus ? Theme.primary : (Theme.glass ? Theme.cardBorder : Theme.outlineVariant)

                TextInput {
                    id: toInput
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Theme.fontUi
                    font.variableAxes: Theme.fieldAxes
                    font.pixelSize: Theme.textPx(14)
                    renderType: Theme.textRenderType
                    color: Theme.surfaceContent
                    selectionColor: Theme.primaryContainer
                    selectedTextColor: Theme.primaryContainerContent
                    clip: true
                    inputMethodHints: Qt.ImhDialableCharactersOnly
                    Accessible.name: qsTr("To")
                    Keys.onReturnPressed: composeInput.forceActiveFocus()
                    Keys.onEnterPressed: composeInput.forceActiveFocus()

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        visible: Theme.hintShown(toInput)
                        role: "body"
                        muted: true
                        text: qsTr("To: phone number")
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 40
                radius: Theme.graphite ? Theme.radiusSm : Theme.radiusLg
                color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHighest)
                border.width: composeInput.activeFocus ? 2 : (Theme.graphite || Theme.glass ? 1 : 0)
                border.color: composeInput.activeFocus ? Theme.primary : (Theme.glass ? Theme.cardBorder : Theme.outlineVariant)

                TextInput {
                    id: composeInput
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Theme.fontUi
                    font.variableAxes: Theme.fieldAxes
                    font.pixelSize: Theme.textPx(14)
                    renderType: Theme.textRenderType
                    color: Theme.surfaceContent
                    selectionColor: Theme.primaryContainer
                    selectedTextColor: Theme.primaryContainerContent
                    clip: true
                    Accessible.name: qsTr("Text message")
                    Keys.onReturnPressed: root.sendNew()
                    Keys.onEnterPressed: root.sendNew()

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        visible: Theme.hintShown(composeInput)
                        role: "body"
                        muted: true
                        text: qsTr("Text message")
                    }
                }
            }

            Item {
                width: parent.width
                height: sendNewButton.height

                Button {
                    id: sendNewButton
                    anchors.right: parent.right
                    variant: "tonal"
                    iconPath: Icons.send
                    text: qsTr("Send")
                    enabled: root.canSendNew
                    onClicked: root.sendNew()
                }

                Spinner {
                    anchors.centerIn: sendNewButton
                    visible: Messages.sending
                }
            }

            Txt {
                width: parent.width
                role: "caption"
                muted: true
                wrapMode: Text.WordWrap
                text: qsTr("Sent through your phone's SMS.")
            }
        }
    }
}

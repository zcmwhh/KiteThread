// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Centred empty / unavailable state for the wheel's compact phone popups.
// Mirrors the wording and look of the full pages (icon in a soft circle,
// title, body, optional LockChip and one tonal action) and never offers a
// button that would open or activate the main window.
//
// Anchor it in the caller: `anchors.centerIn: parent`.
Column {
    id: empty
    property string iconName: Icons.info
    property string title: ""
    property string body: ""
    // Optional AppController.featureState() object for LockChip.
    property var feature: ({})
    // Optional single action (e.g. "Try again"); empty hides the button.
    property string actionText: ""
    signal actionRequested()

    spacing: 10
    width: Math.min(parent ? parent.width - 24 : 320, 340)

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 48
        height: 48
        radius: 24
        color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHigh)
        border.width: Theme.graphite || Theme.glass ? 1 : 0
        border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant

        Icon {
            anchors.centerIn: parent
            size: 24
            name: empty.iconName
            color: Theme.surfaceContentVariant
        }
    }

    Txt {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        role: "title"
        wrapMode: Text.WordWrap
        visible: text.length > 0
        text: empty.title
    }

    Txt {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        role: "bodySmall"
        muted: true
        wrapMode: Text.WordWrap
        visible: text.length > 0
        text: empty.body
    }

    // Informational only in a popup: LockChip's own click calls
    // AppController.triggerHighlight(...), which would navigate the main
    // window's page if it is open. Its wording is all a popup needs.
    LockChip {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: empty.feature !== null && empty.feature !== undefined && label.length > 0
        enabled: false
        feature: empty.feature || ({})
        maxWidth: empty.width
    }

    Button {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: empty.actionText.length > 0
        variant: "tonal"
        size: "sm"
        text: empty.actionText
        Accessible.name: text
        onClicked: empty.actionRequested()
    }
}

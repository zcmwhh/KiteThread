// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink

// Search field shared by the wheel's phone popups. A trimmed-down copy of the
// page search boxes (same surface, radius, focus ring and hint handling) so
// the popups look and behave like the main window's pages.
//
// It does not consume Esc: the enclosing WheelPopupWindow closes on it.
Rectangle {
    id: box
    property alias text: input.text
    property string placeholder: ""
    property string accessibleName: placeholder
    signal accepted()
    signal cleared()

    function focusInput() { input.forceActiveFocus() }
    function clear() { input.text = "" }

    height: 36
    radius: Theme.graphite ? Theme.radiusSm : height / 2
    color: Theme.graphite ? "transparent" : (Theme.glass ? Theme.tileColor : Theme.surfaceContainerHigh)
    border.width: input.activeFocus ? 2 : (Theme.graphite || Theme.glass ? 1 : 0)
    border.color: input.activeFocus ? Theme.primary : (Theme.glass ? Theme.cardBorder : Theme.outlineVariant)

    Icon {
        id: searchIcon
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        size: 18
        name: Icons.search
        color: Theme.surfaceContentVariant
    }

    TextInput {
        id: input
        objectName: "popupSearchInput"
        anchors.left: searchIcon.right
        anchors.leftMargin: 8
        anchors.right: clearButton.visible ? clearButton.left : parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        font.family: Theme.fontUi
        font.variableAxes: Theme.fieldAxes
        font.pixelSize: Theme.textPx(14)
        renderType: Theme.textRenderType
        color: Theme.surfaceContent
        selectionColor: Theme.primaryContainer
        selectedTextColor: Theme.primaryContainerContent
        clip: true
        Accessible.role: Accessible.EditableText
        Accessible.name: box.accessibleName
        Keys.onReturnPressed: box.accepted()
        Keys.onEnterPressed: box.accepted()

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: Theme.hintShown(input)
            role: "body"
            muted: true
            elide: Text.ElideRight
            text: box.placeholder
        }
    }

    IconButton {
        id: clearButton
        anchors.right: parent.right
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        width: 30
        height: 30
        visible: input.text.length > 0
        iconPath: Icons.close
        label: qsTr("Clear search")
        onClicked: {
            input.text = ""
            box.cleared()
            input.forceActiveFocus()
        }
    }
}

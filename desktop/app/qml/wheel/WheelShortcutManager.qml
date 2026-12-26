// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Dialogs
import app.nectarlink
import "ShortcutStore.js" as ShortcutStore

/*
 * WheelShortcutManager — the wheel settings' inline editor for the
 * "系统快捷方式" page.
 *
 * It is embedded inside WheelSettingsPanel and owns the whole list lifecycle:
 * load the persisted JSON through ShortcutStore, add / edit / delete / reorder
 * entries, enforce the 24-item cap and reject duplicate target+arguments
 * pairs, then write the canonical JSON back. The wheel's shortcuts page is
 * rebuilt from the same file on every trigger (WheelSession.reloadShortcuts),
 * so a save here is visible the next time the wheel opens.
 *
 * Persistence goes straight through AppController.wheelShortcuts() /
 * setWheelShortcuts(); both are guarded so the panel still renders against a
 * bridge that lacks them (the edits then have nowhere to go but are not lost
 * in a crash).
 *
 * Fields edited: name / target / arguments (ShortcutStore's data model). A
 * working directory is not part of that model (nor of the Rust launch bridge),
 * so the editor does not pretend to save one.
 */
Column {
    id: manager
    width: parent ? parent.width : 560
    spacing: 10

    property var items: []
    property int editingIndex: -1
    property var draft: ({ name: "", target: "", arguments: "", iconPath: "" })
    property string errorText: ""
    property string noticeText: ""
    readonly property int maxCount: ShortcutStore.MAX_COUNT

    Component.onCompleted: manager.reload()

    // ---- Persistence ----
    function readPersisted() {
        try {
            if (typeof AppController !== "undefined" && typeof AppController.wheelShortcuts === "function")
                return AppController.wheelShortcuts()
        } catch (error) {
            // fall through to empty -> defaults
        }
        return ""
    }

    function writePersisted(text) {
        // Let the throw reach ShortcutStore.saveTo(), whose try/catch turns it
        // into a user-visible error instead of a silent failed save.
        if (typeof AppController !== "undefined" && typeof AppController.setWheelShortcuts === "function")
            AppController.setWheelShortcuts(text)
    }

    function storage() {
        return {
            read: function () { return manager.readPersisted() },
            write: function (text) { manager.writePersisted(text) }
        }
    }

    function reload() {
        const state = ShortcutStore.loadFrom(manager.storage())
        manager.items = state.items || []
        manager.editingIndex = -1
        if (state.errors && state.errors.length > 0)
            manager.errorText = state.errors.join("；")
    }

    function persist() {
        const state = ShortcutStore.saveTo(manager.storage(), manager.items)
        if (!state.ok) {
            manager.errorText = state.errors.join("；")
            return false
        }
        manager.items = state.items
        manager.errorText = ""
        manager.noticeText = qsTr("已保存")
        noticeTimer.restart()
        return true
    }

    // ---- Editing ----
    function beginAdd() {
        if (manager.items.length >= manager.maxCount) {
            manager.errorText = qsTr("最多只能添加 %1 个系统快捷方式。").arg(manager.maxCount)
            return
        }
        manager.editingIndex = manager.items.length
        manager.draft = { name: qsTr("新快捷方式"), target: "", arguments: "", iconPath: "" }
        manager.errorText = ""
    }

    function beginEdit(index) {
        if (index < 0 || index >= manager.items.length)
            return
        const entry = ShortcutStore.cloneEntry(manager.items[index])
        manager.draft = {
            name: entry.name || "",
            target: entry.target || "",
            arguments: entry.arguments || "",
            iconPath: entry.iconPath || ""
        }
        manager.editingIndex = index
        manager.errorText = ""
    }

    function cancelEdit() {
        manager.editingIndex = -1
        manager.draft = { name: "", target: "", arguments: "", iconPath: "" }
        manager.errorText = ""
    }

    // First index (other than `self`) with the same trimmed target+arguments.
    function duplicateIndex(list, self) {
        const index = Number(self)
        const target = index >= 0 && index < list.length ? String(list[index].target || "").trim().toLowerCase() : ""
        if (target.length === 0)
            return -1
        const args = index >= 0 && index < list.length ? String(list[index].arguments || "").trim().toLowerCase() : ""
        for (let i = 0; i < list.length; i++) {
            if (i === index)
                continue
            if (String(list[i].target || "").trim().toLowerCase() === target
                    && String(list[i].arguments || "").trim().toLowerCase() === args)
                return i
        }
        return -1
    }

    function applyEdit() {
        const d = manager.draft || {}
        const candidate = ShortcutStore.clone(manager.items)
        const entry = {
            name: String(d.name || ""),
            target: String(d.target || ""),
            arguments: String(d.arguments || ""),
            iconPath: String(d.iconPath || "")
        }
        const at = manager.editingIndex
        if (at >= 0 && at < candidate.length)
            candidate[at] = entry
        else
            candidate.push(entry)
        const focus = at >= 0 && at < candidate.length ? at : candidate.length - 1
        if (manager.duplicateIndex(candidate, focus) >= 0) {
            manager.errorText = qsTr("已有一个目标与参数相同的系统快捷方式。")
            return
        }
        const committed = ShortcutStore.commit(candidate)
        if (!committed.ok) {
            manager.errorText = committed.errors.join("；")
            return
        }
        manager.items = committed.items
        manager.editingIndex = -1
        manager.draft = { name: "", target: "", arguments: "", iconPath: "" }
        manager.persist()
    }

    function removeAt(index) {
        const result = ShortcutStore.remove(manager.items, index)
        if (!result.ok) {
            manager.errorText = result.error
            return
        }
        manager.items = result.items
        if (manager.editingIndex === index)
            manager.cancelEdit()
        manager.persist()
    }

    function moveEntry(index, delta) {
        const result = delta < 0 ? ShortcutStore.moveUp(manager.items, index)
                                 : ShortcutStore.moveDown(manager.items, index)
        if (!result.ok) {
            manager.errorText = result.error
            return
        }
        manager.items = result.items
        manager.persist()
    }

    // ---- File picking ----
    function fileUrlToPath(url) {
        let text = String(url)
        if (text.indexOf("file:///") === 0)
            text = text.substring(8)
        else if (text.indexOf("file://") === 0)
            text = text.substring(7)
        else if (text.indexOf("file:") === 0)
            text = text.substring(5)
        try {
            text = decodeURIComponent(text)
        } catch (error) {
            // leave the encoded form
        }
        return text.replace(/\//g, "\\")
    }

    function baseName(path) {
        const text = String(path)
        const cut = Math.max(text.lastIndexOf("\\"), text.lastIndexOf("/"))
        return cut >= 0 ? text.substring(cut + 1) : text
    }

    function pickFile(url) {
        const path = manager.fileUrlToPath(url)
        if (path.length === 0)
            return
        const d = Object.assign({}, manager.draft)
        d.target = path
        // Fill a placeholder/empty name from the file name, never overwrite a
        // name the user has typed.
        const current = String(d.name || "").trim()
        if (current.length === 0 || current === qsTr("新快捷方式")) {
            const name = ShortcutStore.deriveName(path)
            if (name && name.length > 0)
                d.name = name.length > 0 ? name : manager.baseName(path).replace(/\.[^.]+$/, "")
        }
        manager.draft = d
    }

    Timer {
        id: noticeTimer
        interval: 2200
        onTriggered: manager.noticeText = ""
    }

    FileDialog {
        id: shortcutFileDialog
        title: qsTr("选择程序或快捷方式")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("程序 (*.exe *.lnk *.bat *.cmd)"), qsTr("所有文件 (*)")]
        onAccepted: manager.pickFile(selectedFile)
    }

    // ---- Header ----
    Row {
        width: parent.width
        spacing: 8

        Txt {
            id: headerTitle
            anchors.verticalCenter: parent.verticalCenter
            role: "title"
            size: 15
            text: qsTr("系统快捷方式")
        }
        Txt {
            id: headerCount
            anchors.verticalCenter: parent.verticalCenter
            role: "caption"
            muted: true
            text: qsTr("%1 / %2").arg(manager.items.length).arg(manager.maxCount)
        }
        Item {
            width: Math.max(0, parent.width - headerTitle.width - headerCount.width
                - addButton.width - parent.spacing * 3)
            height: 1
        }
        Button {
            id: addButton
            variant: "tonal"
            size: "sm"
            iconPath: Icons.plus
            text: qsTr("添加")
            enabled: manager.items.length < manager.maxCount && manager.editingIndex < 0
            onClicked: manager.beginAdd()
        }
    }

    Txt {
        width: parent.width
        visible: manager.errorText.length > 0
        role: "bodySmall"
        color: Theme.error
        wrapMode: Text.WordWrap
        text: manager.errorText
    }

    Txt {
        width: parent.width
        visible: manager.noticeText.length > 0
        role: "bodySmall"
        color: Theme.primary
        text: manager.noticeText
    }

    // ---- The list ----
    Txt {
        width: parent.width
        visible: manager.items.length === 0
        role: "bodySmall"
        muted: true
        text: qsTr("还没有系统快捷方式，点“添加”新建一个。")
    }

    Repeater {
        model: manager.items

        Column {
            required property var modelData
            required property int index
            width: manager.width
            spacing: 0

            ListRow {
                width: parent.width
                iconPath: Icons.file
                title: String(modelData.name || qsTr("快捷方式"))
                description: {
                    const t = String(modelData.target || "")
                    const a = String(modelData.arguments || "")
                    return a.length > 0 ? (t + "  " + a) : t
                }

                Row {
                    spacing: 2

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        iconPath: Icons.chevronUp
                        label: qsTr("上移 %1").arg(String(modelData.name || ""))
                        enabled: index > 0
                        onClicked: manager.moveEntry(index, -1)
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        iconPath: Icons.chevronDown
                        label: qsTr("下移 %1").arg(String(modelData.name || ""))
                        enabled: index < manager.items.length - 1
                        onClicked: manager.moveEntry(index, 1)
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        iconPath: Icons.edit
                        label: qsTr("编辑 %1").arg(String(modelData.name || ""))
                        onClicked: manager.beginEdit(index)
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        iconPath: Icons.trash
                        label: qsTr("删除 %1").arg(String(modelData.name || ""))
                        onClicked: manager.removeAt(index)
                    }
                }
            }

            Divider {
                width: parent.width
                visible: index < manager.items.length - 1
            }
        }
    }

    // ---- Editor ----
    Rectangle {
        width: parent.width
        height: visible ? editorColumn.implicitHeight + 24 : 0
        visible: manager.editingIndex >= 0
        radius: Theme.radiusSm
        color: Theme.glass
            ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.24) : Qt.rgba(1, 1, 1, 0.44))
            : Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant

        Column {
            id: editorColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10

            Txt {
                width: parent.width
                role: "label"
                text: manager.editingIndex < manager.items.length ? qsTr("编辑快捷方式") : qsTr("新建快捷方式")
            }

            // Name
            Column {
                width: parent.width
                spacing: 4
                Txt { width: parent.width; role: "caption"; muted: true; text: qsTr("名称") }
                Rectangle {
                    width: parent.width
                    height: 38
                    radius: Theme.radiusSm
                    color: Theme.glass ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.5)) : Theme.surfaceContainerHighest
                    border.width: nameInput.activeFocus ? 2 : 1
                    border.color: nameInput.activeFocus ? Theme.primary : Theme.outlineVariant
                    TextInput {
                        id: nameInput
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        font.family: Theme.fontUi
                        font.pixelSize: Theme.textPx(14)
                        color: Theme.surfaceContent
                        selectionColor: Theme.primaryContainer
                        selectedTextColor: Theme.primaryContainerContent
                        clip: true
                        text: String(manager.draft.name || "")
                        onTextChanged: {
                            const d = Object.assign({}, manager.draft)
                            d.name = text
                            manager.draft = d
                        }
                        Accessible.name: qsTr("名称")
                    }
                }
            }

            // Target
            Column {
                width: parent.width
                spacing: 4
                Txt { width: parent.width; role: "caption"; muted: true; text: qsTr("目标（程序、快捷方式或协议）") }
                Row {
                    width: parent.width
                    spacing: 8
                    Rectangle {
                        width: Math.max(0, parent.width - pickButton.width - parent.spacing)
                        height: 38
                        radius: Theme.radiusSm
                        color: Theme.glass ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.5)) : Theme.surfaceContainerHighest
                        border.width: targetInput.activeFocus ? 2 : 1
                        border.color: targetInput.activeFocus ? Theme.primary : Theme.outlineVariant
                        TextInput {
                            id: targetInput
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            font.family: Theme.fontUi
                            font.pixelSize: Theme.textPx(14)
                            color: Theme.surfaceContent
                            selectionColor: Theme.primaryContainer
                            selectedTextColor: Theme.primaryContainerContent
                            clip: true
                            text: String(manager.draft.target || "")
                            onTextChanged: {
                                const d = Object.assign({}, manager.draft)
                                d.target = text
                                manager.draft = d
                            }
                            Accessible.name: qsTr("目标")
                        }
                    }
                    Button {
                        id: pickButton
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "outline"
                        size: "sm"
                        iconPath: Icons.folder
                        text: qsTr("选择…")
                        onClicked: shortcutFileDialog.open()
                    }
                }
            }

            // Arguments
            Column {
                width: parent.width
                spacing: 4
                Txt { width: parent.width; role: "caption"; muted: true; text: qsTr("参数（可选）") }
                Rectangle {
                    width: parent.width
                    height: 38
                    radius: Theme.radiusSm
                    color: Theme.glass ? (Theme.dark ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.5)) : Theme.surfaceContainerHighest
                    border.width: argsInput.activeFocus ? 2 : 1
                    border.color: argsInput.activeFocus ? Theme.primary : Theme.outlineVariant
                    TextInput {
                        id: argsInput
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        font.family: Theme.fontUi
                        font.pixelSize: Theme.textPx(14)
                        color: Theme.surfaceContent
                        selectionColor: Theme.primaryContainer
                        selectedTextColor: Theme.primaryContainerContent
                        clip: true
                        text: String(manager.draft.arguments || "")
                        onTextChanged: {
                            const d = Object.assign({}, manager.draft)
                            d.arguments = text
                            manager.draft = d
                        }
                        Accessible.name: qsTr("参数")
                    }
                }
            }

            Row {
                width: parent.width
                spacing: 8
                layoutDirection: Qt.RightToLeft
                Button {
                    variant: "fill"
                    size: "sm"
                    text: qsTr("确定")
                    onClicked: manager.applyEdit()
                }
                Button {
                    variant: "text"
                    size: "sm"
                    text: qsTr("取消")
                    onClicked: manager.cancelEdit()
                }
            }
        }
    }
}

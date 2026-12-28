// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Dialogs
import app.nectarlink

// Wheel → Photos: the compact twin of pages/PhotosPage.qml.
//
// What this flyout offers:
//   - album filter chips (All photos + every album);
//   - local search over the already-loaded rows (file name + album name); there
//     is no server-side search in the Photos bridge, so this filters the loaded
//     rows and still pages older photos in with `loadOlder`;
//   - a virtualized GridView with lazy `needThumb`/`dropThumb`;
//   - multi-select (Photos.selectionLimit cap): Copy, Save, Save to…, Delete
//     (with a second confirmation, since deleting reaches the phone's trash);
//   - a full-size viewer (arrow keys / buttons) with Copy, Save, Save to…;
//   - a save-progress card and a chosen save folder (Photos.saveFolder).
//   - drag a thumbnail (or the open photo) out to any app that accepts file
//     drops: a press-drag past the start-drag distance calls `Photos.startDrag`
//     (the same real OLE file drag the main Photos page uses).
//
// It reuses the global `Photos` singleton exactly like the page. To avoid
// leaving the main Photos page changed, on open it captures `Photos.device`
// and `Photos.album` and puts them back on close. Selection, search and the
// viewer are private to this popup; none of that is written back to the page.
// The grid deliberately does NOT call `Photos.setColumns()` (a shared value
// with no getter), so the page's day layout is untouched.
//
// Out of scope here: the phone Files browser and moving photos. Those stay in
// the main window.
Item {
    id: root
    property string deviceId: ""
    property string deviceName: ""

    // The main page's gallery state, captured on open and restored on close.
    property string _restoreDevice: ""
    property string _restoreAlbum: ""

    // Transient status line (copy/save/delete feedback).
    property string hint: ""

    // Multi-select, private to the popup.
    property var selectedMap: ({})
    property var selectedIds: []
    property bool selectMode: false
    property bool confirmDelete: false
    readonly property int selectedCount: selectedIds.length
    readonly property int selectionLimit: Photos.selectionLimit()
    readonly property bool fileClipboard: Qt.platform.os === "windows"
    readonly property bool singleSelectedIsVideo: selectedCount === 1
        && String(selectedIds[0]).indexOf("video:") === 0
    readonly property bool canCopySelection: !Photos.saving && selectedCount > 0
        && (fileClipboard || (selectedCount === 1 && !singleSelectedIsVideo))

    // Search (local, over loaded rows).
    property string query: ""
    readonly property bool searching: root.query.length > 0

    readonly property var albums: {
        try { return JSON.parse(Photos.albums) } catch (e) { return [] }
    }
    readonly property var feature: AppController.capsRevision >= 0 && root.deviceId.length > 0
        ? AppController.featureState(root.deviceId, "files.recent_photos") : ({})
    readonly property bool hasDevice: root.deviceId.length > 0
    // Only trust the singleton's state when it is showing this phone: open()
    // is async, so for a moment after creation it may still hold another phone.
    readonly property bool deviceLoaded: String(Photos.device || "") === root.deviceId

    readonly property string photoStatus: root.deviceLoaded ? String(Photos.status || "") : ""
    readonly property bool showSpinner: root.hasDevice && root.deviceLoaded
        && Photos.count === 0
        && (root.photoStatus === "" || root.photoStatus === "idle" || root.photoStatus === "loading")
    readonly property bool showError: root.hasDevice && root.deviceLoaded
        && Photos.count === 0
        && ["off", "unsupported", "offline", "failed"].includes(root.photoStatus)
    readonly property bool showEmpty: root.hasDevice && root.deviceLoaded
        && root.photoStatus === "ready" && Photos.count === 0
    readonly property bool showNoMatches: root.hasDevice && root.deviceLoaded
        && root.searching && root.searchResults.length === 0 && Photos.count > 0
    readonly property bool showGrid: root.hasDevice && root.deviceLoaded
        && (root.searching ? root.searchResults.length > 0 : Photos.count > 0)

    readonly property bool canTransfer: root.deviceLoaded && !Photos.saving
        && (Photos.status === "ready" || (Photos.status === "loading" && Photos.count > 0))

    readonly property var download: {
        try {
            const job = JSON.parse(String(Photos.downloadProgress || "null"))
            return job && String(job.device || "") === root.deviceId ? job : null
        } catch (e) { return null }
    }
    readonly property bool jobDone: root.download !== null && root.download.done === true

    // Local search results: rows of the loaded Photos model whose file name or
    // album name matches. Rebuilt with the model (revision) so thumbnails and
    // freshly loaded older photos show up.
    readonly property var searchResults: {
        Photos.revision
        Photos.count
        root.albums
        const q = root.query.toLowerCase()
        if (q.length === 0)
            return []
        const albumNames = ({})
        const al = root.albums
        for (let i = 0; i < al.length; i++)
            albumNames[String(al[i].id || "")] = String(al[i].name || "")
        const out = []
        for (let r = 0; r < Photos.count; r++) {
            const id = Photos.idAt(r)
            if (!id)
                continue
            let item = null
            try { item = JSON.parse(Photos.itemAt(r)) } catch (e) { item = null }
            if (!item)
                continue
            const name = String(item.name || "")
            const albumName = albumNames[String(item.album || "")] || ""
            const hay = (name + " " + albumName).toLowerCase()
            if (hay.indexOf(q) < 0)
                continue
            out.push({
                kind: "photo",
                itemId: String(item.id || id),
                thumb: String(item.thumb || ""),
                fullUrl: String(item.fullUrl || ""),
                isVideo: !!item.isVideo,
                duration: Number(item.duration || 0)
            })
        }
        return out
    }

    // In-app viewer (-1 when closed). The row moves as photos load, so the id
    // is the anchor and viewerIndex is derived from it.
    property int viewerIndex: -1
    property string viewerId: ""
    readonly property var viewedItem: {
        // Depend on revision: the full URL arrives (and rows move) with it.
        if (Photos.revision < 0 || viewerIndex < 0 || viewerIndex >= Photos.count)
            return null
        try { return JSON.parse(Photos.itemAt(viewerIndex)) } catch (e) { return null }
    }
    readonly property bool showingViewer: viewerIndex >= 0 && viewedItem !== null

    // ---- Focus / viewer ----
    function takeInitialFocus() {
        if (root.viewerIndex >= 0)
            viewer.forceActiveFocus()
        else if (root.hasDevice)
            search.focusInput()
        else if (root.showGrid)
            grid.forceActiveFocus()
    }

    function closeViewer() {
        root.viewerIndex = -1
        root.viewerId = ""
        if (root.showGrid)
            Qt.callLater(function () { grid.forceActiveFocus() })
    }

    function openViewer(id) {
        const key = String(id || "")
        if (key.length === 0)
            return
        const row = Photos.rowOf(key)
        if (row < 0)
            return
        root.viewerId = key
        root.viewerIndex = row
        try {
            const item = JSON.parse(Photos.itemAt(row))
            if (item && !item.isVideo)
                Photos.ensureShown(item.id)
        } catch (e) {}
        if (Photos.step(row, 6) < 0 && Photos.more)
            Photos.loadOlder()
        viewer.forceActiveFocus()
    }

    function activatePhoto(id) {
        if (root.selectMode)
            root.toggleSelect(id)
        else
            root.openViewer(id)
    }

    function stepViewer(delta) {
        if (Photos.revision < 0 || root.viewerIndex < 0)
            return
        const next = Photos.step(root.viewerIndex, delta)
        if (next >= 0) {
            const id = Photos.idAt(next)
            if (id.length > 0)
                root.openViewer(id)
        } else if (delta > 0 && Photos.more) {
            Photos.loadOlder()
        }
    }

    // ---- Selection ----
    function isSelected(id) { return !!root.selectedMap[id] }

    function toggleSelect(id) {
        const key = String(id || "")
        if (key.length === 0)
            return
        const next = Object.assign({}, root.selectedMap)
        if (next[key]) {
            delete next[key]
        } else {
            if (root.selectedIds.length >= root.selectionLimit) {
                root.hint = qsTr("最多只能选择 %1 项").arg(root.selectionLimit)
                return
            }
            next[key] = true
        }
        root.selectedMap = next
        root.selectedIds = Object.keys(next)
        root.selectMode = true
    }

    function clearSelection() {
        root.selectedMap = ({})
        root.selectedIds = []
        root.selectMode = false
        root.confirmDelete = false
    }

    function selectAllVisible() {
        const next = {}
        let taken = 0
        if (root.searching) {
            const list = root.searchResults
            for (let i = 0; i < list.length && taken < root.selectionLimit; i++) {
                const id = list[i].itemId
                if (id && !next[id]) { next[id] = true; taken++ }
            }
        } else {
            for (let r = 0; r < Photos.count && taken < root.selectionLimit; r++) {
                const id = Photos.idAt(r)
                if (id && !next[id]) { next[id] = true; taken++ }
            }
        }
        root.selectedMap = next
        root.selectedIds = Object.keys(next)
        root.selectMode = true
    }

    // ---- Copy / save / delete ----
    function canCopyIds(ids) {
        if (!ids || ids.length === 0 || Photos.saving)
            return false
        if (root.fileClipboard)
            return root.canTransfer
        return ids.length === 1 && String(ids[0]).indexOf("video:") !== 0
    }

    function copySelection() {
        if (!root.canCopySelection)
            return
        Photos.copyItems(root.selectedIds.slice())
        root.hint = qsTr("已复制到剪贴板")
    }

    function copyViewed() {
        if (!root.viewedItem)
            return
        const id = root.viewedItem.id
        if (!root.canCopyIds([id]))
            return
        Photos.copyItems([id])
        root.hint = qsTr("已复制到剪贴板")
    }

    function saveSelection() {
        if (root.selectedCount === 0 || !root.canTransfer)
            return
        Photos.saveItems(root.selectedIds.slice(), "")
    }

    function saveViewed() {
        if (root.viewedItem && root.canTransfer)
            Photos.saveItems([root.viewedItem.id], "")
    }

    function openSaveTo(ids) {
        const list = (ids || []).slice()
        if (list.length === 0)
            return
        saveFolderDialog.pendingIds = list
        saveFolderDialog.open()
    }

    function requestDelete() {
        if (root.selectedCount === 0)
            return
        root.confirmDelete = true
    }

    function performDelete() {
        const ids = root.selectedIds.slice()
        if (ids.length === 0)
            return
        root.confirmDelete = false
        Photos.deleteItems(ids)
        root.clearSelection()
        root.hint = qsTr("已请求删除 %1 项").arg(ids.length)
    }

    function chooseAlbum(id) {
        root.closeViewer()
        root.clearSelection()
        if (search.text.length > 0)
            search.clear()
        Photos.selectAlbum(String(id))
    }

    // Keep the viewer on the same photo while rows shift under it.
    Connections {
        target: Photos
        function onRevisionChanged() {
            if (root.viewerId.length === 0)
                return
            const row = Photos.rowOf(root.viewerId)
            if (row < 0) {
                root.viewerIndex = -1
                root.viewerId = ""
            } else if (row !== root.viewerIndex) {
                root.viewerIndex = row
            }
        }
        function onMoreChanged() {
            if (root.showGrid)
                grid.maybeLoadOlder()
        }
    }

    onViewerIndexChanged: if (viewerIndex < 0 && viewerId.length > 0) viewerId = ""
    onSelectedIdsChanged: confirmDelete = false
    onQueryChanged: confirmDelete = false
    onHintChanged: if (hint.length > 0) hintTimer.restart()
    onDeviceIdChanged: {
        root.viewerIndex = -1
        root.viewerId = ""
        root.clearSelection()
        if (search.text.length > 0)
            search.clear()
        // The popup window binds deviceId from its Loader's onLoaded, which
        // runs after this item's Component.onCompleted. In lightweight mode
        // there is no main window whose Photos page could have opened the
        // gallery first, so the initial open above can see an empty id and
        // do nothing. Open again whenever the real device arrives (or
        // changes): Photos.open is a no-op when this phone is already
        // loading/loaded, and otherwise starts the gallery itself.
        if (root.deviceId.length > 0)
            Photos.open(root.deviceId)
    }

    Timer {
        id: hintTimer
        interval: 4000
        onTriggered: root.hint = ""
    }

    Component.onCompleted: {
        root._restoreDevice = String(Photos.device || "")
        root._restoreAlbum = String(Photos.album || "")
        // open() is a no-op reload when this phone is already loaded, so this
        // also covers "same phone, but the page never finished loading".
        if (root.deviceId.length > 0)
            Photos.open(root.deviceId)
    }

    Component.onDestruction: {
        const current = String(Photos.device || "")
        if (root._restoreDevice.length > 0 && current !== root._restoreDevice) {
            Photos.open(root._restoreDevice)
            if (root._restoreAlbum.length > 0)
                Photos.selectAlbum(root._restoreAlbum)
        } else if (current === root._restoreDevice
                   && String(Photos.album || "") !== root._restoreAlbum) {
            Photos.selectAlbum(root._restoreAlbum)
        }
    }

    // ---- No phone paired / nothing to show for this phone ----
    WheelPopupEmpty {
        anchors.centerIn: parent
        visible: !root.hasDevice
        iconName: Icons.photo
        title: qsTr("相册")
        body: qsTr("配对并连接手机后，即可在这里浏览照片。")
    }

    // ---- Search · select · refresh, album chips, save folder ----
    Column {
        id: topArea
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        visible: root.hasDevice
        spacing: 6

        Row {
            id: toolbar
            width: parent.width
            height: 34
            spacing: 6

            WheelPopupSearch {
                id: search
                height: 34
                width: parent.width - selectButton.width - refreshButton.width - parent.spacing * 2
                placeholder: qsTr("搜索照片")
                accessibleName: qsTr("按文件名或相册名搜索照片")
                onTextChanged: root.query = search.text
            }

            IconButton {
                id: selectButton
                width: 34
                height: 34
                iconPath: Icons.checkSquare
                tonal: root.selectMode
                label: root.selectMode ? qsTr("退出多选") : qsTr("多选")
                onClicked: {
                    if (root.selectMode)
                        root.clearSelection()
                    else
                        root.selectMode = true
                }
            }

            IconButton {
                id: refreshButton
                width: 34
                height: 34
                iconPath: Icons.refresh
                label: qsTr("刷新")
                enabled: Photos.status !== "loading"
                opacity: enabled ? 1 : 0.4
                onClicked: Photos.refresh()
            }
        }

        Flickable {
            id: albumFlick
            width: parent.width
            height: 32
            contentWidth: chipRow.width
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            Row {
                id: chipRow
                height: parent.height
                spacing: 6

                Repeater {
                    model: root.albumOptions
                    delegate: Chip {
                        required property var modelData
                        text: modelData.name
                        interactive: true
                        selected: String(Photos.album) === String(modelData.id)
                        onClicked: root.chooseAlbum(modelData.id)
                    }
                }
            }
        }

        // The folder the Save / Save to… actions write into.
        Row {
            width: parent.width
            height: 16
            spacing: 6
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 12
                name: Icons.folder
                color: Theme.surfaceContentVariant
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 18
                role: "caption"
                muted: true
                elide: Text.ElideMiddle
                text: qsTr("保存到 %1").arg(String(Photos.saveFolder || "").length > 0
                    ? Photos.saveFolder : qsTr("默认文件夹"))
            }
        }

        // Selection actions.
        Rectangle {
            id: selectionBar
            width: parent.width
            height: visible ? 34 : 0
            visible: root.selectMode || root.selectedCount > 0
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : Theme.surfaceContainerHigh
            border.width: Theme.graphite ? 1 : 0
            border.color: Theme.outlineVariant

            Row {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 4
                spacing: 2

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - actionRow.width - 6
                    role: "bodySmall"
                    elide: Text.ElideRight
                    text: root.selectedCount > 0
                        ? qsTr("已选 %1 项").arg(root.selectedCount)
                        : qsTr("点按照片选择")
                }

                Row {
                    id: actionRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.checkSquare
                        label: qsTr("全选")
                        enabled: Photos.count > 0
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.selectAllVisible()
                    }
                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.copy
                        label: qsTr("复制到剪贴板")
                        enabled: root.canCopySelection
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.copySelection()
                    }
                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.download
                        label: qsTr("保存到电脑")
                        enabled: root.selectedCount > 0 && root.canTransfer
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.saveSelection()
                    }
                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.folder
                        label: qsTr("保存到…")
                        enabled: root.selectedCount > 0 && root.canTransfer
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.openSaveTo(root.selectedIds)
                    }
                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.trash
                        label: qsTr("删除（移到手机回收站）")
                        enabled: root.selectedCount > 0
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.requestDelete()
                    }
                    IconButton {
                        width: 30; height: 30; iconSize: 16
                        iconPath: Icons.close
                        label: qsTr("退出多选")
                        onClicked: root.clearSelection()
                    }
                }
            }
        }

        // Second confirmation before deleting (reaches the phone's trash).
        Rectangle {
            id: confirmBar
            width: parent.width
            height: visible ? 34 : 0
            visible: root.confirmDelete && root.selectedCount > 0
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : Theme.surfaceContainerHigh
            border.width: Theme.graphite ? 1 : 0
            border.color: Theme.outlineVariant

            Row {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 4
                spacing: 6

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - confirmButtons.width - 6
                    role: "bodySmall"
                    elide: Text.ElideRight
                    text: qsTr("删除 %1 项？将移到手机的回收站。").arg(root.selectedCount)
                }

                Row {
                    id: confirmButtons
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Button {
                        variant: "text"; size: "sm"; text: qsTr("取消")
                        onClicked: root.confirmDelete = false
                    }
                    Button {
                        variant: "fill"; size: "sm"
                        iconPath: Icons.trash
                        text: qsTr("删除")
                        onClicked: root.performDelete()
                    }
                }
            }
        }

        // Transient feedback (copied / deleted / limit).
        Rectangle {
            width: parent.width
            height: visible ? 26 : 0
            visible: root.hint.length > 0
            radius: Theme.radiusMd
            color: Theme.graphite ? "transparent" : Theme.surfaceContainerHigh

            Txt {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: Text.AlignVCenter
                role: "bodySmall"
                elide: Text.ElideRight
                text: root.hint
            }
        }
    }

    // ---- Grid / spinner / empty / error ----
    Item {
        id: contentArea
        anchors.top: topArea.bottom
        anchors.topMargin: root.hasDevice ? 8 : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: root.hasDevice

        Spinner {
            anchors.centerIn: parent
            visible: root.showSpinner
        }

        WheelPopupEmpty {
            anchors.centerIn: parent
            visible: root.showError
            iconName: Icons.photo
            title: root.photoStatus === "off" ? qsTr("照片已关闭")
                : root.photoStatus === "unsupported" ? qsTr("未授予照片权限")
                : root.photoStatus === "offline" ? qsTr("%1 未连接").arg(root.deviceName)
                : qsTr("无法加载照片")
            body: root.photoStatus === "off" ? qsTr("请在手机的 KiteThread 设置中开启照片。")
                : root.photoStatus === "unsupported" ? qsTr("请在手机上授予照片权限。")
                : root.photoStatus === "offline" ? qsTr("连接 %1 后即可查看照片。").arg(root.deviceName)
                : qsTr("请稍后重试。")
            feature: root.feature
            actionText: root.photoStatus === "failed" ? qsTr("重试") : ""
            onActionRequested: Photos.refresh()
        }

        WheelPopupEmpty {
            anchors.centerIn: parent
            visible: root.showEmpty
            iconName: Icons.photo
            title: qsTr("没有照片或视频")
            body: qsTr("这个相册是空的。")
        }

        WheelPopupEmpty {
            anchors.centerIn: parent
            visible: root.showNoMatches
            iconName: Icons.search
            title: qsTr("没有匹配的照片")
            body: qsTr("换个关键词试试；滚动可加载更旧的照片。")
        }

        ScrollRail { flick: grid; visible: grid.visible }

        WheelScroll {
            flick: grid
            notch: Math.max(120, grid.cellHeight * 0.9)
            maxAdvance: Math.max(grid.cellHeight * 2, grid.height * 0.75)
        }

        GridView {
            id: grid
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            visible: root.showGrid
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            cacheBuffer: Math.max(0, height)
            readonly property int columns: Math.max(2, Math.floor((width - 4) / 150))
            cellWidth: Math.floor((width - 4) / columns)
            cellHeight: cellWidth
            model: root.searching ? root.searchResults : Photos

            function maybeLoadOlder() {
                if (!Photos.more || Photos.loadingOlder || count <= 0
                        || Photos.status !== "ready" || height <= 0)
                    return
                const nearBottom = atYEnd || contentHeight <= height
                    || contentY + height >= originY + contentHeight + bottomMargin - cellHeight * 2
                if (nearBottom)
                    Photos.loadOlder()
            }
            onAtYEndChanged: maybeLoadOlder()
            onContentYChanged: maybeLoadOlder()
            onContentHeightChanged: maybeLoadOlder()
            onHeightChanged: maybeLoadOlder()

            delegate: PhotoCell {
                width: grid.cellWidth
                height: grid.cellHeight
            }

            footer: Item {
                width: grid.width
                height: Photos.loadingOlder ? 48 : 0
                Spinner {
                    anchors.centerIn: parent
                    visible: Photos.loadingOlder
                }
            }
        }
    }

    // ---- Save progress (compact) ----
    Rectangle {
        id: progressCard
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        // Above the viewer too, so a Save started there still reports progress.
        z: 60
        visible: root.hasDevice && (Photos.saving || root.jobDone)
        height: progressRow.implicitHeight + 18
        radius: Theme.radiusMd
        color: Theme.surfaceContainerHigh
        border.width: Theme.graphite ? 1 : 0
        border.color: Theme.outlineVariant

        Row {
            id: progressRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 12
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 16
                name: root.jobDone ? Icons.check : Icons.download
                color: Theme.surfaceContentVariant
            }

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 16 - closeProgress.width - parent.spacing * 2
                role: "bodySmall"
                elide: Text.ElideRight
                text: {
                    if (root.jobDone) {
                        const n = Number(root.download.completed || 0)
                        return n === 1 ? qsTr("已保存 1 项到电脑") : qsTr("已保存 %1 项到电脑").arg(n)
                    }
                    return qsTr("正在保存到电脑…")
                }
            }

            IconButton {
                id: closeProgress
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28
                iconSize: 16
                iconPath: Icons.close
                label: qsTr("关闭")
                visible: root.jobDone
                onClicked: Photos.dismissDownload()
            }
        }
    }

    // ---- Full-size viewer ----
    FocusScope {
        id: viewer
        anchors.fill: parent
        z: 40
        visible: root.showingViewer
        focus: visible
        Keys.onEscapePressed: (event) => {
            event.accepted = true
            root.closeViewer()
        }
        Keys.onLeftPressed: (event) => {
            event.accepted = true
            root.stepViewer(-1)
        }
        Keys.onRightPressed: (event) => {
            event.accepted = true
            root.stepViewer(1)
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.surface
        }

        // Absorb background clicks / wheel so the grid under it stays put.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: (wheel) => wheel.accepted = true
        }

        Item {
            id: viewerBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 44

            IconButton {
                id: backButton
                anchors.left: parent.left
                anchors.leftMargin: -4
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                iconPath: Icons.back
                label: qsTr("返回相册")
                onClicked: root.closeViewer()
            }

            Column {
                anchors.left: backButton.right
                anchors.leftMargin: 6
                anchors.right: viewerActions.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Txt {
                    width: parent.width
                    role: "bodySmall"
                    elide: Text.ElideMiddle
                    text: root.viewedItem ? String(root.viewedItem.name || "") : ""
                }
                Txt {
                    width: parent.width
                    role: "caption"
                    muted: true
                    elide: Text.ElideRight
                    text: root.viewerIndex >= 0
                        ? qsTr("%1 / %2").arg(Photos.ordinal(root.viewerIndex)).arg(Photos.photoCount)
                        : ""
                }
            }

            Row {
                id: viewerActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                IconButton {
                    id: openButton
                    width: 34
                    height: 34
                    visible: root.viewedItem !== null
                    iconPath: root.viewedItem && root.viewedItem.isVideo ? Icons.play : Icons.openExternal
                    label: root.viewedItem && root.viewedItem.isVideo ? qsTr("播放") : qsTr("用系统应用打开")
                    enabled: !Photos.saving
                    onClicked: if (root.viewedItem) Photos.openItem(root.viewedItem.id)
                }

                IconButton {
                    id: copyButton
                    width: 34
                    height: 34
                    visible: root.viewedItem !== null
                    iconPath: Icons.copy
                    label: qsTr("复制到剪贴板")
                    enabled: root.viewedItem !== null && root.canCopyIds([root.viewedItem.id])
                    opacity: enabled ? 1 : 0.4
                    onClicked: root.copyViewed()
                }

                IconButton {
                    id: saveToButton
                    width: 34
                    height: 34
                    visible: root.viewedItem !== null
                    iconPath: Icons.folder
                    label: qsTr("保存到…")
                    enabled: root.viewedItem !== null && root.canTransfer
                    opacity: enabled ? 1 : 0.4
                    onClicked: if (root.viewedItem) root.openSaveTo([root.viewedItem.id])
                }

                Button {
                    id: saveButton
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "fill"
                    size: "sm"
                    iconPath: Icons.download
                    text: qsTr("保存")
                    busy: Photos.saving
                    enabled: root.canTransfer
                    Accessible.description: qsTr("保存到 %1").arg(Photos.saveFolder)
                    onClicked: root.saveViewed()
                }
            }
        }

        Item {
            id: stage
            anchors.top: viewerBar.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true

            readonly property bool zoomable: root.viewedItem !== null && !root.viewedItem.isVideo
            property bool fullFailed: false
            readonly property string fullUrl: root.viewedItem && !root.viewedItem.isVideo
                ? String(root.viewedItem.fullUrl || "") : ""
            onFullUrlChanged: fullFailed = false

            ZoomImage {
                id: stageImage
                anchors.fill: parent
                zoomable: stage.zoomable
                resetKey: root.viewerId
                source: {
                    if (!root.viewedItem)
                        return ""
                    if (stage.fullUrl.length > 0 && !stage.fullFailed)
                        return stage.fullUrl
                    return String(root.viewedItem.thumb || "")
                }
                onStatusChanged: if (status === Image.Error && stage.fullUrl.length > 0
                                      && source === stage.fullUrl)
                    stage.fullFailed = true
            }

            // Video: the thumbnail stays, a play button opens the phone's file.
            Rectangle {
                anchors.centerIn: parent
                visible: root.viewedItem !== null && !!root.viewedItem.isVideo
                width: 64
                height: 64
                radius: 32
                color: Qt.rgba(0, 0, 0, 0.62)
                border.width: 1.5
                border.color: "#ffffff"
                Icon {
                    anchors.centerIn: parent
                    size: 26
                    name: Icons.play
                    filled: true
                    opticalX: 1
                    color: "#ffffff"
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.viewedItem) Photos.openItem(root.viewedItem.id)
                }
            }

            // "Loading full resolution" while the full file downloads.
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.viewedItem !== null && !root.viewedItem.isVideo
                    && stage.fullUrl.length === 0
                    && root.viewedItem.id === Photos.busyItem
                height: 28
                width: loadingRow.implicitWidth + 20
                radius: Theme.pill(height)
                color: Theme.surfaceContainerHigh
                border.width: Theme.graphite ? 1 : 0
                border.color: Theme.outlineVariant
                Row {
                    id: loadingRow
                    anchors.centerIn: parent
                    spacing: 6
                    Spinner { width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "caption"
                        text: qsTr("正在加载原图…")
                    }
                }
            }

            // Previous / next over the sides.
            IconButton {
                anchors.left: parent.left
                anchors.leftMargin: -2
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                iconPath: Icons.back
                label: qsTr("上一张")
                enabled: Photos.revision >= 0 && root.viewerIndex >= 0
                    && Photos.step(root.viewerIndex, -1) >= 0
                opacity: enabled ? 1 : 0.3
                onClicked: root.stepViewer(-1)
            }
            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: -2
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                iconPath: Icons.chevronRight
                label: qsTr("下一张")
                enabled: Photos.revision >= 0 && root.viewerIndex >= 0
                    && (Photos.step(root.viewerIndex, 1) >= 0 || Photos.more)
                opacity: enabled ? 1 : 0.3
                onClicked: root.stepViewer(1)
            }

            // Drag the full-size photo out too. Only while it is NOT zoomed:
            // at zoom > 1 ZoomImage's own DragHandler pans the picture, and a
            // double click / wheel still zooms it (those are not drags).
            DragHandler {
                id: viewerDrag
                target: null
                acceptedButtons: Qt.LeftButton
                enabled: root.showingViewer && root.viewedItem !== null
                    && !root.viewedItem.isVideo && stageImage.zoom <= 1
                onActiveChanged: {
                    if (!active || !root.viewedItem)
                        return
                    const id = String(root.viewedItem.id || "")
                    if (id.length === 0)
                        return
                    if (String(root.viewedItem.fullUrl || "").length === 0)
                        Photos.ensureFull(id)
                    Qt.callLater(() => Photos.startDrag(id))
                }
            }
        }
    }

    // Native folder picker for "Save to…". Choosing a folder also remembers it
    // as the default (Photos.chooseSaveFolder) and saves the pending items
    // there. Closing it without choosing keeps the previous folder.
    FolderDialog {
        id: saveFolderDialog
        property var pendingIds: []
        title: qsTr("选择保存照片的文件夹")
        onAccepted: {
            const url = selectedFolder.toString()
            Photos.chooseSaveFolder(url)
            if (saveFolderDialog.pendingIds.length > 0) {
                Photos.saveItems(saveFolderDialog.pendingIds, url)
                root.hint = qsTr("保存到 %1").arg(url)
            }
            saveFolderDialog.pendingIds = []
            if (root.selectMode)
                root.clearSelection()
        }
        onRejected: saveFolderDialog.pendingIds = []
    }

    // ---- "All photos" + every album, for the chip row ----
    readonly property var albumOptions: {
        const out = [{ id: "", name: qsTr("全部照片") }]
        const list = root.albums
        for (let i = 0; i < list.length; i++) {
            const a = list[i] || {}
            out.push({ id: String(a.id || ""), name: String(a.name || "") })
        }
        return out
    }

    // ---- Virtualized thumbnail cell ----
    component PhotoCell: Item {
        id: cell
        required property int index
        required property string kind
        required property string itemId
        required property string thumb
        required property string fullUrl
        required property bool isVideo
        required property int duration

        property string requestedThumbId: ""
        readonly property bool isPhoto: kind === "photo"
        readonly property bool selected: cell.isPhoto && root.isSelected(cell.itemId)

        visible: isPhoto
        Accessible.ignored: !isPhoto
        Accessible.role: Accessible.Button
        Accessible.name: cell.selected ? qsTr("照片，已选择") : qsTr("照片")
        Accessible.onPressAction: if (cell.isPhoto) root.activatePhoto(cell.itemId)
        activeFocusOnTab: isPhoto
        Keys.onReturnPressed: if (cell.isPhoto) root.activatePhoto(cell.itemId)
        Keys.onEnterPressed: if (cell.isPhoto) root.activatePhoto(cell.itemId)
        Keys.onSpacePressed: if (cell.isPhoto) root.activatePhoto(cell.itemId)

        function checkThumb() {
            if (cell.thumb.length === 0 && cell.itemId.length > 0) {
                if (cell.requestedThumbId !== cell.itemId) {
                    if (cell.requestedThumbId.length > 0)
                        Photos.dropThumb(cell.requestedThumbId)
                    cell.requestedThumbId = cell.itemId
                    Photos.needThumb(cell.itemId)
                }
            } else if (cell.thumb.length > 0) {
                cell.requestedThumbId = ""
            }
        }

        Component.onCompleted: checkThumb()
        onItemIdChanged: checkThumb()
        onThumbChanged: if (thumb.length > 0) requestedThumbId = ""
        GridView.onPooled: {
            if (cell.requestedThumbId.length > 0 && cell.thumb.length === 0) {
                Photos.dropThumb(cell.requestedThumbId)
                cell.requestedThumbId = ""
            }
        }
        GridView.onReused: checkThumb()
        Component.onDestruction: {
            if (cell.requestedThumbId.length > 0 && cell.thumb.length === 0)
                Photos.dropThumb(cell.requestedThumbId)
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: Theme.radiusSm
            color: Theme.surfaceContainerHigh
            border.width: cell.selected ? 3 : (Theme.focusVisible(cell) ? 2 : (Theme.graphite ? 1 : 0))
            border.color: (cell.selected || Theme.focusVisible(cell))
                ? Theme.primary : Theme.outlineVariant
            clip: true

            Icon {
                anchors.centerIn: parent
                size: 22
                name: cell.isVideo ? Icons.video : Icons.photo
                color: Theme.surfaceContentVariant
                visible: thumbImage.status !== Image.Ready
            }

            Image {
                id: thumbImage
                anchors.fill: parent
                autoTransform: true
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(256, 256)
                source: cell.thumb
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fadeFast } }
            }

            Rectangle {
                anchors.fill: parent
                color: cell.selected ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)
                    : (dragArea.containsMouse ? Qt.rgba(0, 0, 0, 0.12) : "transparent")
            }

            Rectangle {
                anchors.centerIn: parent
                visible: cell.isVideo
                width: 32
                height: 32
                radius: 16
                color: Qt.rgba(0, 0, 0, 0.6)
                border.width: 1.5
                border.color: "#ffffff"
                Icon {
                    anchors.centerIn: parent
                    size: 16
                    name: Icons.play
                    filled: true
                    opticalX: 1
                    color: "#ffffff"
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 5
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 5
                visible: cell.isVideo
                height: 18
                width: durText.implicitWidth + 10
                radius: 9
                color: Qt.rgba(0, 0, 0, 0.72)
                Txt {
                    id: durText
                    anchors.centerIn: parent
                    role: "caption"
                    size: 10
                    color: "#ffffff"
                    text: root.formatVideoDuration(cell.duration)
                }
            }

            // Selection tick (visual only; input goes through dragArea below).
            Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 5
                anchors.rightMargin: 5
                width: 22
                height: 22
                radius: 11
                visible: cell.selected || root.selectMode
                color: cell.selected ? Theme.primary : Qt.rgba(0, 0, 0, 0.42)
                border.width: cell.selected ? 0 : 1.5
                border.color: "#ffffff"
                Icon {
                    anchors.centerIn: parent
                    visible: cell.selected
                    size: 14
                    name: Icons.check
                    color: Theme.primaryContent
                }
            }
        }

        // ---- Click to open/select, drag out to another app ----
        // Same real drag-out as the main Photos page: once the pointer moves
        // past the system's start-drag distance, hand the photo to
        // `Photos.startDrag` (the Rust OLE file-drag helper). A mouse drags the
        // photo out; a finger still scrolls the grid. In multi-select mode a
        // click toggles selection and dragging a tile does not start a drag.
        MouseArea {
            id: dragArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            property point pressPos: Qt.point(0, 0)
            property bool dragStarted: false

            onPressed: (ev) => {
                pressPos = Qt.point(ev.x, ev.y)
                dragStarted = false
                // A mouse drags; a finger still scrolls the grid.
                preventStealing = ev.source === Qt.MouseEventNotSynthesized
                // Get the full file before the nested OLE drag loop asks for it.
                if (!root.selectMode && cell.isPhoto && !cell.isVideo && cell.fullUrl.length === 0)
                    Photos.ensureFull(cell.itemId)
            }
            onPositionChanged: (ev) => {
                if (root.selectMode || !pressed || dragStarted || !cell.isPhoto || ev.buttons === 0)
                    return
                if (Math.hypot(ev.x - pressPos.x, ev.y - pressPos.y)
                        > Qt.styleHints.startDragDistance) {
                    dragStarted = true
                    const dragId = cell.itemId
                    // Unwind this MouseArea's event delivery before starting the
                    // nested OS drag loop so a refresh cannot recycle the tile.
                    Qt.callLater(() => Photos.startDrag(dragId))
                }
            }
            onClicked: (ev) => {
                if (dragStarted)
                    return
                if (cell.isPhoto)
                    root.activatePhoto(cell.itemId)
            }
        }
    }

    // mm:ss (or h:mm:ss) for a video's duration in milliseconds.
    function formatVideoDuration(ms) {
        if (!ms || ms <= 0)
            return "0:00"
        const total = Math.max(1, Math.round(ms / 1000))
        const h = Math.floor(total / 3600)
        const m = Math.floor((total % 3600) / 60)
        const s = total % 60
        if (h > 0)
            return h + ":" + String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0")
        return m + ":" + String(s).padStart(2, "0")
    }
}

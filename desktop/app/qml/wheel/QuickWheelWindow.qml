// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Window
import app.nectarlink
import "WheelCore.js" as WheelCore

/*
 * QuickWheel's overlay, drawn with NectarLink's theme and type.
 *
 * A transparent, frameless, always-on-top tool window: it never takes focus
 * and is transparent for mouse input. The lead's low-level hook (or any other
 * driver) owns the trigger, the pointer capture and activation; this window
 * only shows what it is told to show:
 *
 *   showWheel(pages, pageIndex [, centerX, centerY])
 *       pages: [{ id, title, items: [{ id, label, icon, kind, subtitle?, badge? }] }]
 *       pageIndex is 0-based. The optional (centerX, centerY) is a logical-px
 *       screen point used to pick the monitor (screen mode) or to place the
 *       square window around the pointer (cursor mode).
 *   selectIndex(i)            highlight item i of the current page (-1: none)
 *   setPointerOffset(dx, dy)  turn pointer displacement from the wheel centre
 *                             into a selection (same maths as QuickWheel);
 *                             the caller passes logical pixels
 *   nextPage()                wrap to the next page, clearing the selection
 *   activateCurrent()         emit itemActivated(pageId, itemId); hides by default
 *   cancel()                  hide without activating
 *   hideWheel()               hide only
 *
 * Signals: itemActivated(pageId, itemId), pageChanged(pageIndex),
 *          wheelShown(), wheelHidden(), cancelled().
 *
 * The window reads no Bridge / Preferences / global hook. `wheelMode` is read
 * when showWheel() is called ("screen" or "cursor"; QuickWheel's ScreenCenter /
 * CursorFollow spellings are accepted).
 */
Window {
    id: wheelWin
    objectName: "nectarWheel"
    title: qsTr("NectarLink 快捷轮盘")

    // Tool + no taskbar, topmost, frameless, transparent, never focused and
    // click-through: the hook reads the pointer, not this window.
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "transparent"
    visible: false
    // Keep the hub and tile type sizes the ones computed for this radius,
    // whatever the app-wide Text size is.
    readonly property bool fixedText: true

    // ---- Public data (the lead owns the content and selection) ----
    property var pages: []
    property int currentPageIndex: 0
    property int selectedIndex: -1
    // "screen" or "cursor". QuickWheel spellings are accepted too.
    property string wheelMode: "screen"
    // Logical px; the defaults are QuickWheel's AppConfig defaults.
    property real wheelRadius: 252
    property real deadZone: 64
    // The item id highlighted when the wheel opens (the phone's default
    // module). It only picks a highlight; this window never opens a popup.
    property string defaultPhoneModule: "notifications"
    // Room around the wheel for the halo, caption pill and shadow.
    property real padding: 54
    // Hide after itemActivated(); turn off if the driver wants to hide itself.
    property bool hideOnActivate: true
    // Qt 6.11+ (NectarLink builds against 6.12) already exposes QQuickWindow's
    // read-only `devicePixelRatio` to QML: the wheel window's `devicePixelRatio`
    // is therefore the ratio of the screen the window is on, without this file
    // redeclaring (and colliding with) that built-in property. `windowDpr` is
    // the same value via the attached Screen, with a 1 fallback, for callers
    // that would rather not depend on the native property.
    readonly property real windowDpr: screen && screen.devicePixelRatio > 0
        ? screen.devicePixelRatio
        : (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1)
    // Optional empty-state copy, overridden per page by page.emptyTitle /
    // page.emptyHint when those are supplied.
    property string emptyTitle: ""
    property string emptyHint: ""

    readonly property int pageCount: pages && pages.length ? pages.length : 0
    readonly property var currentPage: pageCount > 0 && currentPageIndex >= 0 && currentPageIndex < pageCount
        ? pages[currentPageIndex] : null
    readonly property var currentItems: currentPage && currentPage.items ? currentPage.items : []
    readonly property int currentItemCount: currentItems ? currentItems.length : 0
    readonly property string currentPageId: currentPage && currentPage.id !== undefined && currentPage.id !== null
        ? String(currentPage.id) : ""
    readonly property string currentPageTitle: currentPage && currentPage.title !== undefined && currentPage.title !== null
        ? String(currentPage.title) : ""

    readonly property bool followsCursor: {
        const m = String(wheelMode).toLowerCase()
        return m === "cursor" || m === "cursorfollow" || m === "cursor-follow" || m === "follow"
    }
    readonly property bool screenCentered: !followsCursor

    // Empty-state copy: page override, then window override, then a default
    // for the three known page ids, then the generic one.
    readonly property string pageEmptyTitle: {
        if (currentPage && currentPage.emptyTitle !== undefined && currentPage.emptyTitle !== null
                && String(currentPage.emptyTitle).length > 0)
            return String(currentPage.emptyTitle)
        if (emptyTitle.length > 0)
            return emptyTitle
        if (currentPageId === "shortcuts")
            return qsTr("还没有系统快捷方式")
        if (currentPageId === "taskbar")
            return qsTr("未找到任务栏应用")
        if (currentPageId === "phone")
            return qsTr("还没有可用的手机功能")
        return qsTr("这个轮盘还没有项目")
    }
    readonly property string pageEmptyHint: {
        if (currentPage && currentPage.emptyHint !== undefined && currentPage.emptyHint !== null
                && String(currentPage.emptyHint).length > 0)
            return String(currentPage.emptyHint)
        if (emptyHint.length > 0)
            return emptyHint
        if (currentPageId === "shortcuts")
            return qsTr("在轮盘设置里添加系统快捷方式")
        if (currentPageId === "taskbar")
            return qsTr("请固定或打开应用后再试")
        if (currentPageId === "phone")
            return qsTr("配对手机后，通知、消息、通话和应用会出现在这里")
        return qsTr("在轮盘设置里添加项目后再试")
    }

    signal itemActivated(string pageId, string itemId)
    signal pageChanged(int pageIndex)
    signal wheelShown()
    signal wheelHidden()
    signal cancelled()

    onVisibleChanged: {
        if (visible)
            wheelShown()
        else
            wheelHidden()
    }

    // The page list was replaced: keep the index inside it and lose a
    // selection that no longer exists. A new array must be assigned (mutating
    // the old array in place does not notify QML).
    onPagesChanged: {
        if (currentPageIndex >= pageCount)
            currentPageIndex = Math.max(0, pageCount - 1)
        if (selectedIndex >= currentItemCount)
            selectedIndex = -1
    }

    // Choosing another page starts clean, like QuickWheel's ApplyPage
    // (SelectedIndex = -1). showWheel() sets the default highlight afterwards.
    onCurrentPageIndexChanged: {
        if (selectedIndex !== -1)
            selectedIndex = -1
        if (visible)
            playSwap()
        pageChanged(currentPageIndex)
    }

    onCurrentItemsChanged: {
        if (selectedIndex >= currentItemCount)
            selectedIndex = -1
    }

    // A click-through overlay can still be resized by the window manager when
    // a monitor changes; it is put back in place on the next showWheel().

    width: Math.round(2 * (wheelRadius + padding))
    height: width

    // ---- Public functions ----

    /*
     * Show the wheel (or replace its data while it is already open).
     * pageIndex defaults to the current page; pages defaults to the current
     * array. The default-phone-module item is highlighted when it exists on
     * that page; callers that want another start call selectIndex() after.
     */
    function showWheel(nextPages, pageIndex, centerX, centerY) {
        if (nextPages !== undefined && nextPages !== null)
            pages = nextPages

        if (pageIndex !== undefined && pageIndex !== null) {
            const count = pageCount
            const wanted = count > 0
                ? Math.max(0, Math.min(count - 1, Math.floor(Number(pageIndex)) || 0))
                : 0
            if (currentPageIndex !== wanted)
                currentPageIndex = wanted
        } else if (pageCount > 0 && currentPageIndex >= pageCount) {
            currentPageIndex = 0
        }

        selectIndex(defaultHighlightIndex())
        placeWindow(centerX, centerY)

        // Before the first visible frame, as QuickWheel's OpenProgress 0 was.
        wheelLayer.opacity = 0
        wheelLayer.scale = 0.92
        if (!visible)
            visible = true
        raise()
        playOpen()
    }

    /* Highlight item `index` of the current page. Invalid -> -1. */
    function selectIndex(index) {
        let next = -1
        if (index !== undefined && index !== null) {
            const i = Math.floor(Number(index))
            if (i >= 0 && i < currentItemCount)
                next = i
        }
        if (selectedIndex !== next)
            selectedIndex = next
        return selectedIndex
    }

    /*
     * Feed a pointer displacement from the wheel centre, in logical pixels.
     * The first sector is at the top, then clockwise; inside `deadZone` the
     * selection is cleared. Returns the new selectedIndex. In screen-centre
     * mode `dx,dy` is the joystick's accumulated logical vector; in cursor
     * mode it is the pointer's offset from the wheel centre (logical px).
     */
    function setPointerOffset(dx, dy) {
        if (typeof dx !== "number" || typeof dy !== "number" || !isFinite(dx) || !isFinite(dy))
            return selectedIndex
        return selectIndex(disc.indexAt(dx, dy))
    }

    /* Cycle to the next page (wrapping), clearing the selection. */
    function nextPage() {
        if (pageCount <= 0)
            return -1
        currentPageIndex = WheelCore.WheelPageCycle.next(currentPageIndex, pageCount)
        // Also when there is only one page (the index does not change), a page
        // click starts a fresh selection, like QuickWheel's UpdatePage.
        selectedIndex = -1
        return currentPageIndex
    }

    /*
     * Activate the highlighted item: emits itemActivated(pageId, itemId) and,
     * unless hideOnActivate is false, hides the wheel. Returns true when an
     * item was activated.
     */
    function activateCurrent() {
        const it = currentItemCount > 0 && selectedIndex >= 0 && selectedIndex < currentItemCount
            ? currentItems[selectedIndex] : null
        if (!it)
            return false
        const itemId = it.id !== undefined && it.id !== null ? String(it.id) : ""
        itemActivated(currentPageId, itemId)
        if (hideOnActivate)
            hideWheel()
        return true
    }

    /* Hide without activating; says `cancelled` when the wheel was showing. */
    function cancel() {
        const showing = visible
        hideWheel()
        if (showing)
            cancelled()
    }

    /* Hide the wheel immediately. */
    function hideWheel() {
        openAnim.stop()
        swapAnim.stop()
        if (visible)
            visible = false
        if (wheelLayer)
            wheelLayer.opacity = 0
    }

    /* The index whose item.id equals defaultPhoneModule on this page, or -1. */
    function defaultHighlightIndex() {
        if (!currentItems || currentItems.length === 0)
            return -1
        const wanted = String(defaultPhoneModule)
        for (let i = 0; i < currentItems.length; i++) {
            const it = currentItems[i]
            if (it && it.id !== undefined && it.id !== null && String(it.id) === wanted)
                return i
        }
        return -1
    }

    // ---- Placement ----

    function screenAt(px, py) {
        const screens = Qt.application.screens || []
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i]
            if (px >= s.virtualX && px < s.virtualX + s.width
                    && py >= s.virtualY && py < s.virtualY + s.height)
                return s
        }
        return null
    }

    function firstScreen() {
        const screens = Qt.application.screens || []
        if (screens.length > 0)
            return screens[0]
        return null
    }

    /*
     * screen mode: fill the monitor (the one containing the anchor, or the
     * primary/first one) so the wheel sits at its centre.
     * cursor mode: a square of 2*(wheelRadius+padding) around the anchor. With
     * no anchor, the current window centre is kept and the window is resized
     * around it (for a caller that pre-positioned the window).
     */
    function placeWindow(centerX, centerY) {
        const hasAnchor = centerX !== undefined && centerX !== null && centerY !== undefined && centerY !== null
            && isFinite(centerX) && isFinite(centerY)

        if (screenCentered) {
            let s = hasAnchor ? screenAt(centerX, centerY) : null
            if (!s)
                s = firstScreen()
            if (s) {
                x = s.virtualX
                y = s.virtualY
                width = s.width
                height = s.height
            } else if (Screen.width > 0) {
                x = Screen.virtualX
                y = Screen.virtualY
                width = Screen.width
                height = Screen.height
            }
            return
        }

        const side = Math.round(2 * (wheelRadius + padding))
        if (hasAnchor) {
            width = side
            height = side
            // Keep the square on the monitor that holds the pointer, clamped so
            // it never hangs off an edge (the halo/tiles stay reachable).
            let s = screenAt(centerX, centerY)
            if (!s)
                s = firstScreen()
            let nx = Math.round(centerX - side / 2)
            let ny = Math.round(centerY - side / 2)
            if (s) {
                nx = Math.max(s.virtualX, Math.min(s.virtualX + s.width - side, nx))
                ny = Math.max(s.virtualY, Math.min(s.virtualY + s.height - side, ny))
            }
            x = nx
            y = ny
        } else if (width !== side || height !== side) {
            const cx = x + width / 2
            const cy = y + height / 2
            width = side
            height = side
            x = Math.round(cx - side / 2)
            y = Math.round(cy - side / 2)
        }
    }

    // ---- Opening / page-switch motion (NectarLink token springs) ----

    function playOpen() {
        openAnim.stop()
        swapAnim.stop()
        if (Theme.reduceMotion) {
            wheelLayer.opacity = 1
            wheelLayer.scale = 1
            return
        }
        wheelLayer.opacity = 0
        wheelLayer.scale = 0.92
        openAnim.restart()
    }

    function playSwap() {
        if (!visible)
            return
        openAnim.stop()
        swapAnim.stop()
        if (Theme.reduceMotion) {
            wheelLayer.opacity = 1
            wheelLayer.scale = 1
            return
        }
        wheelLayer.opacity = 0.76
        wheelLayer.scale = 0.955
        swapAnim.restart()
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation {
            target: wheelLayer
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.fadeNormal
            easing.type: Easing.OutCubic
        }
        SpringAnimation {
            target: wheelLayer
            property: "scale"
            from: 0.92
            to: 1
            spring: Theme.springStandard
            damping: Theme.dampingStandard
        }
    }

    ParallelAnimation {
        id: swapAnim
        NumberAnimation {
            target: wheelLayer
            property: "opacity"
            from: 0.76
            to: 1
            duration: Theme.fadeFast
            easing.type: Easing.OutCubic
        }
        SpringAnimation {
            target: wheelLayer
            property: "scale"
            from: 0.955
            to: 1
            spring: Theme.springSnappy
            damping: Theme.dampingSnappy
        }
    }

    Item {
        id: wheelLayer
        anchors.fill: parent
        opacity: 0
        scale: 1

        WheelDisc {
            id: disc
            anchors.fill: parent
            pageId: wheelWin.currentPageId
            pageTitle: wheelWin.currentPageTitle
            items: wheelWin.currentItems
            pageIndex: wheelWin.currentPageIndex
            pageCount: wheelWin.pageCount
            selectedIndex: wheelWin.selectedIndex
            wheelRadius: wheelWin.wheelRadius
            deadZone: wheelWin.deadZone
            preview: false
            emptyTitle: wheelWin.pageEmptyTitle
            emptyHint: wheelWin.pageEmptyHint
        }
    }
}

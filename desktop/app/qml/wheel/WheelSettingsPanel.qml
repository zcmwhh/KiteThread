// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import app.nectarlink
import "WheelCore.js" as WheelCore
import "ShortcutStore.js" as ShortcutStore

/*
 * The QuickWheel settings content, for embedding in NectarLink's Settings
 * page. It is the body only: the host puts it in a SettingsSection/body; it
 * draws its own Cards and follows the app's theme, type, shapes and motion.
 *
 * There is no persistence and no bridge here. The host owns every value:
 * bind it in, handle the signal, write the preference, and the binding flows
 * back in. Every edit also raises the generic `settingEdited(name, value)`
 * (name is the property name) for a single handler.
 *
 *   triggerKey          "CapsLock" (the ids the native hook implements:
 *                       CapsLock / RightAlt / F8 / F9 / F10 / MiddleMouse)
 *   holdThresholdMs     280        (80 … 2000, step 10)
 *   deadZone            64         (40 … 120 logical px)
 *   radius              252        (210 … 320 logical px)
 *   mode                "screen" | "cursor"
 *   pages               [{ id, title, enabled, subtitle?, icon?, locked? }]
 *   defaultPhoneModule  "notifications" | "messages" | "calls" | "apps" | "photos"
 *   phoneModules        [{ id, label }]   label list for the picker
 *   triggerOptions      [{ id, label }]   the chips the host's hook supports
 *   showPreview         true            (hidden on narrow settings panes)
 *
 * Signals:
 *   triggerKeyPicked(id)   holdThresholdEdited(ms)   deadZoneEdited(px)
 *   radiusEdited(px)       modePicked(mode)          pagesEdited(newPages)
 *   defaultPhoneModulePicked(id)
 *   settingEdited(name, value)
 *
 * pagesEdited is the single persistence signal for both page switches and
 * page order: it carries a fresh array; assign it back to `pages` so the list
 * updates. Note that QML hands the receiving `var` signal handler a
 * QVariantList (array-like), not a JS Array; WheelSettingsStore.normalizePages
 * accepts both. Page entries with locked: true cannot be toggled or reordered.
 */
Column {
    id: panel

    width: parent ? parent.width : 640
    spacing: Theme.gutter

    // ---- State in (the host owns it) ----
    property string triggerKey: "CapsLock"
    property int holdThresholdMs: WheelCore.AppDefaults.HOLD_THRESHOLD_MS
    property real deadZone: WheelCore.AppDefaults.DEAD_ZONE_DIP
    property real radius: WheelCore.AppDefaults.WHEEL_RADIUS_DIP
    property string mode: "screen"
    // Page descriptors, not the wheel's item data.
    property var pages: []
    property string defaultPhoneModule: "notifications"
    property var phoneModules: [
        { id: "notifications", label: qsTr("通知") },
        { id: "messages", label: qsTr("消息") },
        { id: "calls", label: qsTr("通话") },
        { id: "apps", label: qsTr("应用") },
        { id: "photos", label: qsTr("照片") }
    ]
    property var triggerOptions: [
        { id: "CapsLock", label: "CapsLock" },
        { id: "RightAlt", label: qsTr("右 Alt") },
        { id: "F8", label: "F8" },
        { id: "F9", label: "F9" },
        { id: "F10", label: "F10" },
        { id: "MiddleMouse", label: qsTr("鼠标中键") }
    ]
    // The preview is a nice-to-have sample; a narrow settings pane hides it.
    property bool showPreview: true
    // Whether the "系统快捷方式" manager is expanded. Managed entirely here:
    // the manager reads and writes the shortcut list through AppController.
    property bool shortcutsExpanded: false
    // Windows: whether this process already has administrator rights. The
    // admin-mode switch below requests a UAC restart (see restartAsAdmin).
    readonly property bool runningAsAdmin: {
        try {
            return Boolean(AppController.isRunningAsAdmin())
        } catch (e) {
            return false
        }
    }

    // ---- Signals out ----
    signal triggerKeyPicked(string id)
    signal holdThresholdEdited(int ms)
    signal deadZoneEdited(real px)
    signal radiusEdited(real px)
    signal modePicked(string mode)
    signal pagesEdited(var pages)
    signal defaultPhoneModulePicked(string id)
    signal settingEdited(string name, var value)

    readonly property var limits: WheelCore.ConfigLimits
    readonly property int pageListCount: pages && pages.length ? pages.length : 0
    // "cursor" for CursorFollow and its lowercase spellings, else "screen".
    readonly property string normalizedMode: {
        const m = String(mode).toLowerCase()
        return m === "cursor" || m === "cursorfollow" || m === "cursor-follow" || m === "follow"
            ? "cursor" : "screen"
    }
    // The preview wheel is scaled to sit in its 400 px stage (halo included).
    // The dead zone is scaled with it, rather than clamped by the smaller radius.
    readonly property real previewRadius: Math.min(152, Math.max(100, radius * 0.60))
    readonly property real previewDeadZone: Math.max(16,
        Math.min(previewRadius - 20, deadZone * previewRadius / 320))

    // ---- Static sample for the preview (never used as real page data) ----
    readonly property var previewItems: [
        { id: "notifications", label: qsTr("通知"), icon: Icons.bell, kind: "phone-module" },
        { id: "messages", label: qsTr("消息"), icon: Icons.messages, kind: "phone-module" },
        { id: "calls", label: qsTr("通话"), icon: Icons.call, kind: "phone-module" },
        { id: "apps", label: qsTr("应用"), icon: Icons.apps, kind: "phone-module" },
        { id: "photos", label: qsTr("照片"), icon: Icons.photo, kind: "phone-module" },
        { id: "music", label: qsTr("音乐"), icon: Icons.music, kind: "phone-module", subtitle: qsTr("示例") },
        { id: "camera", label: qsTr("相机"), icon: Icons.camera, kind: "phone-module", subtitle: qsTr("示例") },
        { id: "clipboard", label: qsTr("剪贴板"), icon: Icons.clipboard, kind: "phone-module", subtitle: qsTr("示例") },
        { id: "settings", label: qsTr("设置"), icon: Icons.settings, kind: "phone-module", subtitle: qsTr("示例") }
    ]
    readonly property int previewIndex: {
        const wanted = String(defaultPhoneModule)
        const list = previewItems
        for (let i = 0; i < list.length; i++) {
            if (String(list[i].id) === wanted)
                return i
        }
        return 0
    }

    // ---- Shared helpers ----

    function modeChoices() {
        return [
            { value: "screen", label: qsTr("屏幕居中") },
            { value: "cursor", label: qsTr("跟随鼠标") }
        ]
    }

    function phoneChoices() {
        const out = []
        const list = phoneModules || []
        for (let i = 0; i < list.length; i++) {
            const m = list[i]
            if (!m)
                continue
            out.push({
                value: String(m.id),
                label: m.label !== undefined && m.label !== null ? String(m.label) : String(m.id)
            })
        }
        return out
    }

    function pageTitleFor(p) {
        if (p && p.title !== undefined && p.title !== null && String(p.title).length > 0)
            return String(p.title)
        const id = p && p.id !== undefined && p.id !== null ? String(p.id) : ""
        if (id === "phone")
            return qsTr("手机功能")
        if (id === "taskbar")
            return qsTr("任务栏应用")
        if (id === "shortcuts")
            return qsTr("系统快捷方式")
        if (id === "toggles")
            return qsTr("手机快捷开关")
        if (id === "actions")
            return qsTr("常用操作")
        return id.length > 0 ? id : qsTr("页面")
    }

    function pageIconFor(p) {
        if (p && typeof p.icon === "string" && p.icon.length > 0) {
            // A glyph from Icons.qml, or an Icons property name.
            if (p.icon.length <= 2)
                return p.icon
            try {
                const named = Icons[p.icon]
                if (typeof named === "string" && named.length > 0)
                    return named
            } catch (e) {
                // fall through to the id's default
            }
        }
        const id = p ? String(p.id) : ""
        if (id === "phone")
            return Icons.phone
        if (id === "taskbar")
            return Icons.apps
        if (id === "shortcuts")
            return Icons.terminal
        if (id === "toggles")
            return Icons.flashlight
        if (id === "actions")
            return Icons.copy
        return Icons.apps
    }

    function pageHintFor(p) {
        if (p && p.subtitle !== undefined && p.subtitle !== null && String(p.subtitle).length > 0)
            return String(p.subtitle)
        const id = p ? String(p.id) : ""
        if (id === "phone")
            return qsTr("通知、消息、通话与应用")
        if (id === "taskbar")
            return qsTr("固定或正在运行的任务栏应用")
        if (id === "shortcuts")
            return qsTr("你自己添加的系统快捷方式")
        if (id === "toggles")
            return qsTr("勿扰、手电筒、Wi‑Fi、蓝牙与定位")
        if (id === "actions")
            return qsTr("发送剪贴板、暂停通知、立即同步")
        return ""
    }

    function pageLocked(p) {
        return !!p && p.locked === true
    }

    function chooseTriggerKey(id) {
        const key = String(id)
        if (String(triggerKey).toLowerCase() === key.toLowerCase())
            return
        panel.triggerKeyPicked(key)
        panel.settingEdited("triggerKey", key)
    }

    function chooseHold(ms) {
        if (typeof ms !== "number" || !isFinite(ms))
            return
        const v = Math.max(limits.HOLD_THRESHOLD_MIN_MS, Math.min(limits.HOLD_THRESHOLD_MAX_MS, Math.round(ms)))
        if (v === holdThresholdMs)
            return
        panel.holdThresholdEdited(v)
        panel.settingEdited("holdThresholdMs", v)
    }

    function chooseDeadZone(px) {
        if (typeof px !== "number" || !isFinite(px))
            return
        const v = Math.max(limits.DEAD_ZONE_MIN_DIP, Math.min(limits.DEAD_ZONE_MAX_DIP, Math.round(px)))
        if (v === deadZone)
            return
        panel.deadZoneEdited(v)
        panel.settingEdited("deadZone", v)
    }

    function chooseRadius(px) {
        if (typeof px !== "number" || !isFinite(px))
            return
        const v = Math.max(limits.WHEEL_RADIUS_MIN_DIP, Math.min(limits.WHEEL_RADIUS_MAX_DIP, Math.round(px)))
        if (v === radius)
            return
        panel.radiusEdited(v)
        panel.settingEdited("radius", v)
    }

    function chooseMode(next) {
        const v = String(next) === "cursor" ? "cursor" : "screen"
        if (v === normalizedMode)
            return
        panel.modePicked(v)
        panel.settingEdited("mode", v)
    }

    function chooseDefaultPhone(id) {
        const v = String(id)
        if (v === String(defaultPhoneModule))
            return
        panel.defaultPhoneModulePicked(v)
        panel.settingEdited("defaultPhoneModule", v)
    }

    // Copies the page array and entries, so the host can replace its own.
    function togglePage(id, on) {
        const list = pages || []
        const next = []
        let changed = false
        for (let i = 0; i < list.length; i++) {
            const p = list[i]
            const copy = Object.assign({}, p)
            if (p && String(p.id) === String(id) && p.locked !== true) {
                copy.enabled = on
                changed = true
            }
            next.push(copy)
        }
        if (!changed)
            return
        panel.pagesEdited(next)
    }

    function movePage(index, delta) {
        const list = pages || []
        const from = index
        const to = index + delta
        if (from < 0 || from >= list.length || to < 0 || to >= list.length)
            return
        if (pageLocked(list[from]) || pageLocked(list[to]))
            return
        const next = list.slice()
        const moved = next.splice(from, 1)[0]
        next.splice(to, 0, moved)
        panel.pagesEdited(next)
    }

    // ======================================================================
    // Trigger, mode and feel
    // ======================================================================
    Card {
        width: parent.width

        Column {
            width: parent.width
            spacing: 0

            Txt {
                width: parent.width
                bottomPadding: 8
                leftPadding: 4
                role: "label"
                font.family: Theme.fontLabel
                font.capitalization: Theme.graphite ? Font.AllUppercase : Font.MixedCase
                font.letterSpacing: Theme.graphite && !Theme.arabic ? 0.8 : 0
                muted: true
                text: qsTr("手感与位置")
            }

            ListRow {
                id: triggerRow
                width: parent.width
                iconPath: Icons.keyboard
                title: qsTr("触发键")
                description: qsTr("长按这个键呼出轮盘；短按仍保留它原本的作用。")
                stackBelow: true

                Flow {
                    width: triggerRow.trailingRoom
                    spacing: 8
                    Repeater {
                        model: panel.triggerOptions
                        Chip {
                            required property var modelData
                            readonly property string keyId: modelData && modelData.id !== undefined ? String(modelData.id) : ""
                            text: modelData && modelData.label !== undefined ? String(modelData.label) : keyId
                            interactive: true
                            selected: String(panel.triggerKey).toLowerCase() === keyId.toLowerCase()
                            description: qsTr("长按 %1 呼出轮盘").arg(text)
                            onClicked: panel.chooseTriggerKey(keyId)
                        }
                    }
                }
            }

            Divider { width: parent.width }

            ListRow {
                width: parent.width
                iconPath: Icons.desktop
                title: qsTr("轮盘模式")
                description: panel.normalizedMode === "screen"
                    ? qsTr("圆盘固定在屏幕中央；隐藏光标，用鼠标移动的方向来选向。")
                    : qsTr("圆盘在鼠标位置弹出；光标保持可见，用离圆心的方向来选向。")
                Segmented {
                    options: panel.modeChoices()
                    value: panel.normalizedMode
                    onPicked: (value) => panel.chooseMode(value)
                }
            }

            Divider { width: parent.width }

            ListRow {
                id: holdRow
                width: parent.width
                iconPath: Icons.history
                title: qsTr("长按阈值")
                description: qsTr("按住超过这个时间才会弹出轮盘；越短越灵敏，越长越不易误触。")
                stackBelow: true

                Column {
                    width: holdRow.trailingRoom
                    spacing: 4

                    Txt {
                        width: parent.width
                        horizontalAlignment: Text.AlignRight
                        role: "label"
                        color: Theme.primary
                        text: qsTr("%1 ms").arg(panel.holdThresholdMs)
                    }
                    ValueSlider {
                        width: parent.width
                        from: panel.limits.HOLD_THRESHOLD_MIN_MS
                        to: panel.limits.HOLD_THRESHOLD_MAX_MS
                        step: 10
                        value: panel.holdThresholdMs
                        label: qsTr("长按阈值")
                        valueText: qsTr("%1 ms").arg(panel.holdThresholdMs)
                        onMoved: (v) => panel.chooseHold(v)
                    }
                }
            }

            Divider { width: parent.width }

            ListRow {
                id: deadRow
                width: parent.width
                iconPath: Icons.compass
                title: qsTr("中心死区")
                description: qsTr("鼠标滑动矢量长度需超过这个值才会选中；越大越不易误触。")
                stackBelow: true

                Column {
                    width: deadRow.trailingRoom
                    spacing: 4

                    Txt {
                        width: parent.width
                        horizontalAlignment: Text.AlignRight
                        role: "label"
                        color: Theme.primary
                        text: qsTr("%1 px").arg(panel.deadZone)
                    }
                    ValueSlider {
                        width: parent.width
                        from: panel.limits.DEAD_ZONE_MIN_DIP
                        to: panel.limits.DEAD_ZONE_MAX_DIP
                        step: 1
                        value: panel.deadZone
                        label: qsTr("中心死区")
                        valueText: qsTr("%1 px").arg(panel.deadZone)
                        onMoved: (v) => panel.chooseDeadZone(v)
                    }
                }
            }

            Divider { width: parent.width }

            ListRow {
                id: radiusRow
                width: parent.width
                iconPath: Icons.resize
                title: qsTr("轮盘大小")
                description: qsTr("轮盘半径；项目数量变化时会自动等分圆环。居中模式下圆盘固定在屏幕正中间。")
                stackBelow: true

                Column {
                    width: radiusRow.trailingRoom
                    spacing: 4

                    Txt {
                        width: parent.width
                        horizontalAlignment: Text.AlignRight
                        role: "label"
                        color: Theme.primary
                        text: qsTr("%1 px").arg(panel.radius)
                    }
                    ValueSlider {
                        width: parent.width
                        from: panel.limits.WHEEL_RADIUS_MIN_DIP
                        to: panel.limits.WHEEL_RADIUS_MAX_DIP
                        step: 1
                        value: panel.radius
                        label: qsTr("轮盘大小")
                        valueText: qsTr("%1 px").arg(panel.radius)
                        onMoved: (v) => panel.chooseRadius(v)
                    }
                }
            }
        }
    }

    // ======================================================================
    // Pages: switch on/off and order; the default phone highlight
    // ======================================================================
    Card {
        id: pagesCard
        width: parent.width

        Column {
            id: pagesColumn
            width: parent.width
            spacing: 0

            Txt {
                width: parent.width
                bottomPadding: 8
                leftPadding: 4
                role: "label"
                font.family: Theme.fontLabel
                font.capitalization: Theme.graphite ? Font.AllUppercase : Font.MixedCase
                font.letterSpacing: Theme.graphite && !Theme.arabic ? 0.8 : 0
                muted: true
                text: qsTr("页面")
            }

            // No pages handed in yet.
            ListRow {
                visible: panel.pageListCount === 0
                width: parent.width
                iconPath: Icons.apps
                title: qsTr("还没有页面")
                description: qsTr("可用的页面会出现在这里，可以开关并调整顺序。")
            }

            Repeater {
                model: panel.pages

                Column {
                    id: pageDelegate
                    required property var modelData
                    required property int index
                    // The Card's inner width (the inner Column is its parent).
                    width: pagesColumn.width
                    spacing: 0

                    ListRow {
                        id: pageRow
                        width: parent.width
                        iconPath: panel.pageIconFor(pageDelegate.modelData)
                        title: panel.pageTitleFor(pageDelegate.modelData)
                        description: panel.pageHintFor(pageDelegate.modelData)
                        dimmed: pageDelegate.modelData.enabled === false

                        Row {
                            spacing: 2

                            Toggle {
                                anchors.verticalCenter: parent.verticalCenter
                                checked: pageDelegate.modelData.enabled !== false
                                enabled: !panel.pageLocked(pageDelegate.modelData)
                                label: qsTr("显示 %1 页").arg(panel.pageTitleFor(pageDelegate.modelData))
                                onToggled: (on) => panel.togglePage(String(pageDelegate.modelData.id), on)
                            }
                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                compact: true
                                iconPath: Icons.chevronUp
                                label: qsTr("上移 %1").arg(panel.pageTitleFor(pageDelegate.modelData))
                                enabled: pageDelegate.index > 0
                                    && !panel.pageLocked(pageDelegate.modelData)
                                    && !panel.pageLocked(panel.pages[pageDelegate.index - 1])
                                onClicked: panel.movePage(pageDelegate.index, -1)
                            }
                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                compact: true
                                iconPath: Icons.chevronDown
                                label: qsTr("下移 %1").arg(panel.pageTitleFor(pageDelegate.modelData))
                                enabled: pageDelegate.index < panel.pageListCount - 1
                                    && !panel.pageLocked(pageDelegate.modelData)
                                    && !panel.pageLocked(panel.pages[pageDelegate.index + 1])
                                onClicked: panel.movePage(pageDelegate.index, 1)
                            }
                        }
                    }

                    Divider {
                        width: parent.width
                        visible: pageDelegate.index < panel.pageListCount - 1
                    }
                }
            }

            Divider {
                width: parent.width
                visible: panel.pageListCount > 0
            }

            ListRow {
                width: parent.width
                iconPath: Icons.phone
                title: qsTr("默认手机模块")
                description: qsTr("呼出轮盘时默认高亮这一项；它不会自己打开任何窗口。")
                Segmented {
                    options: panel.phoneChoices()
                    value: String(panel.defaultPhoneModule)
                    onPicked: (value) => panel.chooseDefaultPhone(value)
                }
            }
        }
    }

    // ======================================================================
    // System shortcuts manager (add / edit / reorder the shortcuts page)
    // ======================================================================
    Card {
        width: parent.width

        ListRow {
            width: parent.width
            iconPath: Icons.shield
            title: qsTr("管理员模式")
            description: panel.runningAsAdmin
                ? qsTr("当前以管理员身份运行：任务管理器等管理员窗口前也能呼出快捷轮盘。")
                : qsTr("打开后会重启并弹出 UAC 确认，让快捷轮盘在任务管理器等管理员窗口前也可用；取消 UAC 则保持普通权限。")
            Toggle {
                id: adminToggle
                anchors.verticalCenter: parent.verticalCenter
                compact: true
                checked: panel.runningAsAdmin
                enabled: !panel.runningAsAdmin
                confirmTimeout: 60000
                label: qsTr("管理员模式")
                onToggled: (on) => {
                    if (!on || panel.runningAsAdmin)
                        return
                    let ok = false
                    try {
                        ok = Boolean(AppController.restartAsAdmin())
                    } catch (e) {
                        ok = false
                    }
                    if (!ok)
                        adminToggle.reject(qsTr("未获得管理员权限，已保持普通权限运行。"))
                }
            }
        }
    }

    Card {
        id: shortcutsCard
        width: parent.width

        Column {
            width: parent.width
            spacing: 0

            Txt {
                width: parent.width
                bottomPadding: 8
                leftPadding: 4
                role: "label"
                font.family: Theme.fontLabel
                font.capitalization: Theme.graphite ? Font.AllUppercase : Font.MixedCase
                font.letterSpacing: Theme.graphite && !Theme.arabic ? 0.8 : 0
                muted: true
                text: qsTr("系统快捷方式")
            }

            ListRow {
                width: parent.width
                iconPath: Icons.bolt
                title: qsTr("管理系统快捷方式")
                description: qsTr("添加、编辑、删除与排序轮盘“系统快捷方式”页里的项目，最多 %1 项。").arg(ShortcutStore.MAX_COUNT)
                Button {
                    variant: "tonal"
                    size: "sm"
                    iconPath: panel.shortcutsExpanded ? Icons.chevronUp : Icons.chevronDown
                    text: panel.shortcutsExpanded ? qsTr("收起") : qsTr("管理")
                    onClicked: panel.shortcutsExpanded = !panel.shortcutsExpanded
                }
            }

            WheelShortcutManager {
                width: parent.width
                visible: panel.shortcutsExpanded
            }
        }
    }

    // ======================================================================
    // Live preview (a built-in sample; hidden when the pane is too narrow)
    // ======================================================================
    Card {
        id: previewCard
        visible: panel.showPreview && panel.width >= 380
        width: parent.width

        Column {
            width: parent.width
            spacing: 10

            Row {
                width: parent.width
                spacing: 8

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, parent.width - previewTag.width - parent.spacing))
                    role: "title"
                    size: 16
                    text: qsTr("轮盘预览")
                    elide: Text.ElideRight
                }
                Txt {
                    id: previewTag
                    anchors.verticalCenter: parent.verticalCenter
                    role: "caption"
                    muted: true
                    text: qsTr("示例")
                }
            }

            Rectangle {
                id: previewStage
                width: parent.width
                height: 400
                radius: Theme.radiusLg
                antialiasing: true
                clip: true
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.surfaceContainerHigh }
                    GradientStop { position: 1.0; color: Theme.surfaceContainer }
                }
                border.width: 1
                border.color: Theme.glass ? Theme.cardBorder : Theme.outlineVariant

                WheelDisc {
                    anchors.fill: parent
                    preview: true
                    pageId: "phone"
                    pageTitle: qsTr("手机功能")
                    pageIndex: 0
                    pageCount: 2
                    items: panel.previewItems
                    selectedIndex: panel.previewIndex
                    wheelRadius: panel.previewRadius
                    deadZone: panel.previewDeadZone
                    showPageCaption: false
                    showHints: true
                }
            }

            Txt {
                width: parent.width
                role: "bodySmall"
                muted: true
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
                text: qsTr("预览使用内置的示例页面；轮盘大小、中心死区和默认手机模块会随设置变化。")
            }
        }
    }

}

// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes
import app.nectarlink
import "WheelCore.js" as WheelCore

/*
 * The radial wheel face, shared by QuickWheelWindow and the settings preview.
 *
 * QuickWheel's information structure is kept: sectors start at the top and run
 * clockwise, the selected sector is tinted, the icon tile of the selected item
 * lifts and springs up with a glow and a one-shot ripple, and the hub shows the
 * page title, the selected item and the mouse hints. Every colour, shape and
 * motion value comes from NectarLink's Theme / Tokens (geometry and one-shot
 * motion constants come from the shared pure WheelCore.js port).
 *
 * This item never reads Preferences, a bridge or a global hook: its caller
 * sets `items`, `selectedIndex` and the page fields. `indexAt()` is the same
 * hit-test the lead's hook uses to turn pointer displacement into an index.
 */
Item {
    id: disc

    // ---- Data (owned by the caller) ----
    property string pageId: ""
    property string pageTitle: ""
    // [{ id, label, icon, kind, subtitle?, badge? }]
    property var items: []
    property int pageIndex: 0
    property int pageCount: 0
    // -1 selects nothing. Set it directly or call selectIndex().
    property int selectedIndex: -1

    // ---- Geometry (logical px) ----
    property real wheelRadius: 252
    property real deadZone: 64
    property bool preview: false
    property bool showPageCaption: true
    property bool showHints: true
    property string emptyTitle: qsTr("这个轮盘还没有项目")
    property string emptyHint: qsTr("在设置里添加项目后再试")
    property string hintCycleText: qsTr("切换")
    property string hintCancelText: qsTr("取消")

    // ---- Derived geometry (WheelCore.WheelLayout mirrors WheelControl.cs) ----
    readonly property int itemCount: items && items.length ? items.length : 0
    readonly property var layout: WheelCore.WheelLayout.compute(wheelRadius, deadZone, itemCount)
    readonly property real outer: layout.outerRadius
    readonly property real inner: layout.innerRadius
    readonly property real thickness: layout.thickness
    readonly property real iconRadius: layout.iconRadius
    readonly property real tileSize: layout.tileSize
    readonly property real tileRadius: layout.tileRadius
    // The hub stays readable at the smallest dead zone, as in QuickWheel.
    readonly property real hubRadius: Math.max(58, inner - 5)
    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    readonly property bool hasSelection: selectedIndex >= 0 && selectedIndex < itemCount
    readonly property var selectedItem: hasSelection ? items[selectedIndex] : null

    // One-shot sector blend, 0.62 -> 1 over 340 ms (WheelLayout.selectionBlend).
    property real highlightMix: 1.0

    // ---- Type sizes, following QuickWheel's proportional sizing ----
    readonly property real captionSize: Math.max(11, Math.min(15, Math.round(outer * 0.054)))
    readonly property real hubPageSize: Math.max(9.5, Math.min(13, Math.round(hubRadius * 0.17)))
    readonly property real hubTitleSize: Math.max(12, Math.min(19, Math.round(hubRadius * 0.26)))
    readonly property real hubSubSize: Math.max(9, Math.min(11.5, Math.round(hubRadius * 0.135)))
    readonly property real hintFontSize: Math.max(9, Math.min(11.5, Math.round(hubRadius * 0.17)))

    // ---- Theme colours ----
    readonly property color discFillTop: Theme.glass
        ? Qt.tint(Qt.rgba(Theme.surfaceContainerHigh.r, Theme.surfaceContainerHigh.g, Theme.surfaceContainerHigh.b, 0.84),
                  Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.dark ? 0.10 : 0.07))
        : (Theme.cardColor.a >= 0.82
            ? Theme.cardColor
            : Qt.tint(Theme.surfaceContainerHigh,
                      Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.dark ? 0.06 : 0.04)))
    readonly property color discFillBottom: Theme.glass
        ? Qt.rgba(Theme.surfaceContainer.r, Theme.surfaceContainer.g, Theme.surfaceContainer.b, 0.88)
        : Theme.surfaceContainer
    readonly property color hubTop: Qt.tint(Theme.surfaceContainerHigh,
        Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.dark ? 0.10 : 0.05))
    readonly property color hubBottom: Theme.surfaceContainer
    // A tile has to be distinguishable from the disc in Graphite and Fluent,
    // where tileColor is transparent or only a whisper of a fill.
    readonly property color tileFill: Theme.tileColor.a >= 0.25
        ? Theme.tileColor
        : Qt.tint(Theme.surfaceContainerHigh,
                  Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b, Theme.dark ? 0.06 : 0.035))
    readonly property color selectedTileFill: Qt.tint(tileFill,
        Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.dark ? 0.34 : 0.20))
    readonly property color tileStroke: Theme.cardBorder.a > 0.02 ? Theme.cardBorder : Theme.outlineVariant
    readonly property color sectorEvenFill: Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b,
                                                    Theme.dark ? 0.05 : 0.034)
    readonly property color sectorOddFill: Qt.rgba(Theme.surfaceContent.r, Theme.surfaceContent.g, Theme.surfaceContent.b,
                                                   Theme.dark ? 0.018 : 0.012)
    readonly property color separatorColor: Qt.rgba(Theme.outlineVariant.r, Theme.outlineVariant.g, Theme.outlineVariant.b, 0.78)
    readonly property color rimColor: Theme.glass
        ? Qt.rgba(1, 1, 1, Theme.dark ? 0.42 : 0.82)
        : (Theme.hive ? withAlpha(Theme.primary, 0.42) : withAlpha(Theme.outline, 0.42))
    readonly property color mouseInk: Theme.outline

    function withAlpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    // ---- Text shown in the hub / page caption ----
    readonly property string selectedLabel: {
        if (!hasSelection)
            return ""
        const it = items[selectedIndex]
        const label = it && it.label !== undefined && it.label !== null ? String(it.label) : ""
        return label.length > 0 ? label : qsTr("未命名")
    }
    readonly property string hubTitle: hasSelection ? selectedLabel
        : (itemCount === 0 ? emptyTitle : qsTr("滑动选择"))
    readonly property string hubSubtitle: {
        if (!hasSelection)
            return itemCount === 0 ? emptyHint : ""
        const it = items[selectedIndex]
        const sub = it && it.subtitle !== undefined && it.subtitle !== null ? String(it.subtitle) : ""
        return sub
    }
    readonly property string pageCaption: {
        const title = pageTitle ? String(pageTitle) : ""
        if (pageCount > 1) {
            const pos = (Math.max(0, pageIndex) + 1) + " / " + pageCount
            return title.length > 0 ? title + "  ·  " + pos : pos
        }
        return title
    }

    // ---- Geometry helpers (SVG paths for ShapePath) ----
    function pointAt(radius, degrees) {
        const radians = degrees * Math.PI / 180
        return {
            x: centerX + radius * Math.cos(radians),
            y: centerY + radius * Math.sin(radians)
        }
    }

    function circleSvg(cx, cy, r) {
        return "M " + (cx - r) + " " + cy
            + " A " + r + " " + r + " 0 1 1 " + (cx + r) + " " + cy
            + " A " + r + " " + r + " 0 1 1 " + (cx - r) + " " + cy + " Z"
    }

    function sectorSvg(index) {
        const count = itemCount
        if (count <= 0 || index < 0 || index >= count)
            return ""
        // One item fills the whole disc; the hub is painted over its middle.
        if (count === 1)
            return circleSvg(centerX, centerY, outer - 0.5)
        const sweep = 360 / count
        const centerAngle = -90 + index * sweep
        const a0 = centerAngle - sweep / 2
        const a1 = centerAngle + sweep / 2
        const s0 = pointAt(inner, a0)
        const o0 = pointAt(outer, a0)
        const o1 = pointAt(outer, a1)
        const s1 = pointAt(inner, a1)
        const large = sweep > 180.001 ? 1 : 0
        return "M " + s0.x + " " + s0.y
            + " L " + o0.x + " " + o0.y
            + " A " + outer + " " + outer + " 0 " + large + " 1 " + o1.x + " " + o1.y
            + " L " + s1.x + " " + s1.y
            + " A " + inner + " " + inner + " 0 " + large + " 0 " + s0.x + " " + s0.y + " Z"
    }

    // All even (or odd) sectors in one path: two fills instead of one ShapePath
    // per sector, and a Repeater is not needed inside the Shape.
    function sectorGroupSvg(parity) {
        const count = itemCount
        if (count <= 0)
            return ""
        let path = ""
        for (let i = parity; i < count; i += 2)
            path += sectorSvg(i) + " "
        return path
    }

    function selectedSectorSvg() {
        return hasSelection ? sectorSvg(selectedIndex) : ""
    }

    function separatorsSvg() {
        const count = itemCount
        if (count <= 1)
            return ""
        const angles = WheelCore.WheelMath.getSeparatorAngles(count)
        let path = ""
        for (let i = 0; i < angles.length; i++) {
            const p0 = pointAt(inner + 1, angles[i])
            const p1 = pointAt(outer - 1.2, angles[i])
            path += "M " + p0.x + " " + p0.y + " L " + p1.x + " " + p1.y + " "
        }
        return path
    }

    function ringSvg(radius) {
        return circleSvg(centerX, centerY, radius)
    }

    // Same answer as QuickWheel's WheelMath.GetSelectionIndex: the first item
    // is centred at the top, boundaries belong to the next clockwise sector,
    // and -1 means the pointer is still inside the centre dead zone.
    function indexAt(dx, dy) {
        return WheelCore.WheelMath.getSelectionIndex(dx, dy, itemCount, deadZone)
    }

    // ---- Item icons ----
    // `icon` may be an NectarLink Icons glyph / property name, or an image URL
    // or path. Anything else falls back to a glyph chosen by module id/kind.
    function isImageIcon(icon) {
        if (icon === undefined || icon === null)
            return false
        const s = String(icon)
        if (s.length === 0)
            return false
        if (s.indexOf("://") >= 0 || s.indexOf("data:") === 0 || s.indexOf(":/") === 0)
            return true
        if (s.indexOf("\\") >= 0 || /^[A-Za-z]:[\\/]/.test(s) || s.charAt(0) === "/")
            return true
        if (/\.(png|jpe?g|webp|svg|ico|bmp|gif)([?#].*)?$/i.test(s))
            return true
        return false
    }

    function imageSourceFor(item) {
        if (!item || !isImageIcon(item.icon))
            return ""
        return String(item.icon)
    }

    function glyphFor(item) {
        if (item && item.icon !== undefined && item.icon !== null) {
            const s = String(item.icon)
            if (s.length > 0 && !isImageIcon(s)) {
                // A Material glyph character from Icons.qml.
                if (s.length <= 2 && s.charCodeAt(0) >= 0xE000)
                    return s
                // An Icons.qml property name, e.g. "messages".
                try {
                    const named = Icons[s]
                    if (typeof named === "string" && named.length > 0)
                        return named
                } catch (e) {
                    // An unknown name is handled by the fallbacks below.
                }
            }
        }
        return fallbackGlyph(item)
    }

    function fallbackGlyph(item) {
        const id = item && item.id !== undefined && item.id !== null ? String(item.id) : ""
        if (id === "notifications")
            return Icons.bell
        if (id === "messages")
            return Icons.messages
        if (id === "calls")
            return Icons.call
        if (id === "apps")
            return Icons.apps
        const kind = item && item.kind !== undefined && item.kind !== null ? String(item.kind) : ""
        if (kind === "phone-module")
            return Icons.phone
        if (kind === "taskbar-app")
            return Icons.apps
        if (kind === "shortcut")
            return Icons.bolt
        return Icons.sparkle
    }

    function badgeTextFor(item) {
        if (!item)
            return ""
        const b = item.badge
        if (b === undefined || b === null)
            return ""
        if (typeof b === "boolean")
            return ""
        if (typeof b === "number") {
            if (b <= 0)
                return ""
            return b > 99 ? "99+" : String(Math.round(b))
        }
        const s = String(b)
        return s.length > 8 ? s.substring(0, 7) + "…" : s
    }

    onSelectedIndexChanged: {
        if (hasSelection && !preview && !Theme.reduceMotion) {
            highlightMix = WheelCore.WheelLayout.SELECTION_BLEND_BASE
            highlightAnim.restart()
        } else {
            highlightAnim.stop()
            highlightMix = 1.0
        }
    }

    NumberAnimation {
        id: highlightAnim
        target: disc
        property: "highlightMix"
        to: 1.0
        duration: Math.round(WheelCore.WheelMotion.SELECTION_DURATION_SECONDS * 1000)
        easing.type: Easing.OutCubic
    }

    // 1. Soft halo / shadow outside the rim.
    Shape {
        id: halo
        anchors.centerIn: parent
        width: (disc.outer + 46) * 2
        height: width
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: halo.width / 2
                centerY: halo.height / 2
                centerRadius: halo.width / 2
                focalX: halo.width / 2
                focalY: halo.height / 2
                focalRadius: 0
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop {
                    position: Math.max(0.1, (disc.outer - 6) / (disc.outer + 46))
                    color: "transparent"
                }
                GradientStop {
                    position: (disc.outer + 5) / (disc.outer + 46)
                    color: Qt.rgba(0, 0, 0, Theme.dark ? 0.42 : 0.20)
                }
                GradientStop {
                    position: (disc.outer + 19) / (disc.outer + 46)
                    color: disc.withAlpha(Theme.primary, Theme.dark ? 0.16 : 0.11)
                }
                GradientStop { position: 1.0; color: "transparent" }
            }
            PathSvg { path: disc.circleSvg(halo.width / 2, halo.height / 2, halo.width / 2 - 0.5) }
        }
    }

    // 2. The disc (surface, not a white iOS glass).
    Rectangle {
        id: discBody
        anchors.centerIn: parent
        width: disc.outer * 2
        height: width
        radius: width / 2
        antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: disc.discFillTop }
            GradientStop { position: 1.0; color: disc.discFillBottom }
        }
        // Glass keeps NectarLink's optical rim, the other themes stay flat.
        GlassRim {
            objectName: "wheelGlassRim"
            radius: discBody.radius
            strength: 1.1
            sheen: 0.85
            elevated: true
        }
    }

    // 3. Alternating sector washes.
    Shape {
        id: sectorWash
        anchors.fill: parent
        visible: disc.itemCount > 0
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeWidth: -1
            fillColor: disc.sectorEvenFill
            fillRule: ShapePath.WindingFill
            PathSvg { path: disc.sectorGroupSvg(0) }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: disc.sectorOddFill
            fillRule: ShapePath.WindingFill
            PathSvg { path: disc.sectorGroupSvg(1) }
        }
    }

    // 4. Selected sector: a warm primary wash from the hub outwards, with a
    //    soft halo stroke and a crisp 1.4 px accent edge.
    Shape {
        id: selectionFill
        anchors.fill: parent
        visible: disc.hasSelection
        opacity: disc.hasSelection ? disc.highlightMix : 0
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeWidth: 5
            strokeColor: disc.withAlpha(Theme.primary, Theme.dark ? 0.20 : 0.15)
            fillColor: "transparent"
            PathSvg { path: disc.selectedSectorSvg() }
        }
        ShapePath {
            strokeWidth: 1.4
            strokeColor: disc.withAlpha(Theme.primary, Theme.dark ? 0.95 : 0.88)
            fillGradient: RadialGradient {
                centerX: disc.centerX
                centerY: disc.centerY
                centerRadius: disc.outer
                focalX: disc.centerX
                focalY: disc.centerY
                focalRadius: 0
                GradientStop {
                    position: Math.max(0.0, disc.inner / disc.outer - 0.05)
                    color: disc.withAlpha(Theme.primary, Theme.dark ? 0.50 : 0.38)
                }
                GradientStop {
                    position: Math.min(0.94, (disc.inner / disc.outer + 1.0) * 0.5)
                    color: disc.withAlpha(Theme.primary, Theme.dark ? 0.80 : 0.64)
                }
                GradientStop {
                    position: 1.0
                    color: disc.withAlpha(Theme.primary, Theme.dark ? 0.94 : 0.84)
                }
            }
            PathSvg { path: disc.selectedSectorSvg() }
        }
    }

    // 5. Hairline dividers between the sectors.
    Shape {
        anchors.fill: parent
        visible: disc.itemCount > 1
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeWidth: 1
            strokeColor: disc.separatorColor
            fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            PathSvg { path: disc.separatorsSvg() }
        }
    }

    // 6. Empty wheel: a dashed ghost ring instead of sectors.
    Shape {
        anchors.fill: parent
        visible: disc.itemCount === 0
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeWidth: 1.4
            strokeColor: disc.withAlpha(Theme.primary, 0.55)
            fillColor: "transparent"
            strokeStyle: ShapePath.DashLine
            dashPattern: [3.2, 4.2]
            capStyle: ShapePath.RoundCap
            PathSvg { path: disc.ringSvg((disc.inner + disc.outer) / 2) }
        }
    }

    // 7. Outer rim.
    Rectangle {
        anchors.centerIn: parent
        width: disc.outer * 2 - 2
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1.4
        border.color: disc.rimColor
        antialiasing: true
    }

    // 8. Item tiles.
    Repeater {
        model: disc.itemCount
        Item {
            id: tile
            required property int index

            readonly property var item: disc.items && disc.items[index] !== undefined && disc.items[index] !== null
                ? disc.items[index] : ({})
            readonly property real angle: -90 + index * (360 / Math.max(1, disc.itemCount))
            readonly property real baseX: disc.centerX + Math.cos(angle * Math.PI / 180) * disc.iconRadius
            readonly property real baseY: disc.centerY + Math.sin(angle * Math.PI / 180) * disc.iconRadius
            readonly property bool selected: disc.selectedIndex === index
            readonly property string label: item.label !== undefined && item.label !== null ? String(item.label) : ""
            readonly property string badgeText: disc.badgeTextFor(item)
            readonly property string imageSource: disc.imageSourceFor(item)
            readonly property string glyph: disc.glyphFor(item)
            readonly property bool imageReady: image.status === Image.Ready && imageSource.length > 0

            width: Math.max(0, disc.tileSize)
            height: width
            x: Math.round(baseX - width / 2)
            y: Math.round(baseY - height / 2)
            z: selected ? 10 : 1

            Accessible.role: Accessible.ListItem
            Accessible.name: label
            Accessible.selected: selected

            onSelectedChanged: {
                if (selected) {
                    ripple.rippleProgress = 0
                    if (!disc.preview && !Theme.reduceMotion)
                        rippleAnim.restart()
                } else {
                    rippleAnim.stop()
                    ripple.rippleProgress = 0
                }
            }

            // The whole tile lifts 3 px (QuickWheel's icon lift) while selected.
            Item {
                id: lifted
                width: tile.width
                height: tile.height
                y: tile.selected ? -WheelCore.WheelMotion.ICON_LIFT_DIP : 0
                Behavior on y {
                    enabled: !Theme.reduceMotion && !disc.preview
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }

                // Soft glow: radial, primary at 0.55 (WheelCore's GlowOpacity).
                Shape {
                    id: glow
                    anchors.centerIn: parent
                    width: disc.tileSize * 2.2
                    height: width
                    visible: opacity > 0.002
                    opacity: tile.selected ? 1 : 0
                    preferredRendererType: Shape.CurveRenderer
                    antialiasing: true
                    Behavior on opacity {
                        enabled: !Theme.reduceMotion && !disc.preview
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: RadialGradient {
                            centerX: glow.width / 2
                            centerY: glow.height / 2
                            centerRadius: glow.width / 2
                            focalX: glow.width / 2
                            focalY: glow.height / 2
                            focalRadius: 0
                            GradientStop {
                                position: 0.0
                                color: disc.withAlpha(Theme.primary,
                                    WheelCore.WheelMotion.GLOW_OPACITY * 0.70)
                            }
                            GradientStop {
                                position: 0.58
                                color: disc.withAlpha(Theme.primary,
                                    WheelCore.WheelMotion.GLOW_OPACITY * 0.30)
                            }
                            GradientStop { position: 1.0; color: disc.withAlpha(Theme.primary, 0.0) }
                        }
                        PathSvg { path: disc.circleSvg(glow.width / 2, glow.height / 2, glow.width / 2 - 0.5) }
                    }
                }

                // One-shot ripple ring, 340 ms: radius +18 (ease-out cubic),
                // opacity 0.38 * (1 - progress).
                Rectangle {
                    id: ripple
                    anchors.centerIn: parent
                    property real rippleProgress: 0
                    visible: tile.selected && rippleProgress > 0 && rippleProgress < 1 && !disc.preview
                    width: disc.tileSize * 1.16
                        + WheelCore.WheelMotion.RIPPLE_EXTRA_DIP * 2
                          * WheelCore.WheelMotion.easeOutCubic(rippleProgress)
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 1.4
                    border.color: disc.withAlpha(Theme.primary, WheelCore.WheelMotion.rippleAlpha(rippleProgress))
                    antialiasing: true
                }

                NumberAnimation {
                    id: rippleAnim
                    target: ripple
                    property: "rippleProgress"
                    from: 0
                    to: 1
                    duration: Math.round(WheelCore.WheelMotion.SELECTION_DURATION_SECONDS * 1000)
                    easing.type: Easing.Linear
                }

                // The rounded tile plate. Its spring is the snappy token.
                Rectangle {
                    id: plate
                    anchors.fill: parent
                    radius: disc.tileRadius
                    color: tile.selected ? disc.selectedTileFill : disc.tileFill
                    border.width: tile.selected ? 1.5 : 0.8
                    border.color: tile.selected ? Theme.primary : disc.tileStroke
                    antialiasing: true
                    scale: tile.selected ? 1.0 + WheelCore.WheelMotion.ICON_SCALE_GAIN : 1.0
                    Behavior on color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: Theme.fadeFast }
                    }
                    Behavior on border.color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: Theme.fadeFast }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion && !disc.preview
                        SpringAnimation { spring: Theme.springSnappy; damping: Theme.dampingSnappy }
                    }

                    // An image icon (a taskbar app, a shortcut, …), inset 14%.
                    Image {
                        id: image
                        anchors.centerIn: parent
                        width: Math.max(0, tile.width - disc.layout.imageInset * 2)
                        height: width
                        source: tile.imageSource
                        sourceSize: Qt.size(Math.max(1, Math.round(width * 2)), Math.max(1, Math.round(width * 2)))
                        asynchronous: true
                        cache: true
                        smooth: true
                        mipmap: true
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready && tile.imageSource.length > 0
                    }

                    // A glyph icon (phone functions and most other items).
                    Icon {
                        anchors.centerIn: parent
                        visible: tile.glyph.length > 0 && !tile.imageReady
                        size: Math.max(Theme.iconXs, Math.min(Theme.iconXl, disc.tileSize * 0.5))
                        name: tile.glyph
                        filled: tile.selected
                        color: tile.selected ? Theme.primary : Theme.surfaceContent
                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.fadeFast }
                        }
                    }

                    // Optional badge (an unread count, "New", …) at the top right.
                    Rectangle {
                        id: badge
                        visible: tile.badgeText.length > 0
                        height: 16
                        width: Math.min(Math.max(disc.tileSize, 22), Math.max(height, badgeLabel.implicitWidth + 10))
                        radius: height / 2
                        color: Theme.primary
                        border.width: 1.5
                        border.color: disc.discFillTop
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: -height * 0.28
                        anchors.topMargin: -height * 0.28
                        z: 2
                        Txt {
                            id: badgeLabel
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, Math.max(0, badge.width - 8))
                            text: tile.badgeText
                            role: "label"
                            size: 10
                            weight: 700
                            color: Theme.primaryContent
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // 9. The hub: page title, the current item (or an empty / prompt state)
    //    and the mouse hints.
    Rectangle {
        id: hubGlow
        anchors.centerIn: parent
        visible: disc.hasSelection
        width: disc.hubRadius * 2 + 14
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 3
        border.color: disc.withAlpha(Theme.primary, 0.22)
        antialiasing: true
    }

    Rectangle {
        id: hub
        anchors.centerIn: parent
        width: disc.hubRadius * 2
        height: width
        radius: width / 2
        antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: disc.hubTop }
            GradientStop { position: 1.0; color: disc.hubBottom }
        }
        border.width: disc.hasSelection ? 1.8 : 1.2
        border.color: disc.hasSelection ? Theme.primary : disc.withAlpha(Theme.outlineVariant, 0.9)
        Behavior on border.color {
            enabled: !Theme.reduceMotion
            ColorAnimation { duration: Theme.fadeFast }
        }

        // Soft internal rim highlight, as in QuickWheel's hub disc.
        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, Theme.dark ? 0.06 : 0.26)
            antialiasing: true
        }

        Column {
            anchors.centerIn: parent
            width: Math.round(hub.width * 0.80)
            spacing: 2

            Txt {
                visible: text.length > 0
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "label"
                size: disc.hubPageSize
                weight: 600
                color: disc.hasSelection ? Theme.primary : Theme.surfaceContentVariant
                text: disc.pageTitle
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "title"
                size: disc.hubTitleSize
                weight: Theme.graphite ? 500 : 650
                color: disc.hasSelection ? Theme.surfaceContent
                    : (disc.itemCount === 0 ? Theme.surfaceContent : Theme.surfaceContentVariant)
                text: disc.hubTitle
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Txt {
                visible: text.length > 0
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "caption"
                size: disc.hubSubSize
                muted: true
                text: disc.hubSubtitle
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Row {
                id: hintRow
                visible: disc.showHints && disc.itemCount > 0
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Math.max(8, Math.round(disc.hubRadius * 0.14))

                Repeater {
                    model: [
                        { left: true, text: disc.hintCycleText },
                        { left: false, text: disc.hintCancelText }
                    ]
                    Row {
                        required property var modelData
                        spacing: Math.max(2, Math.round(disc.hintFontSize * 0.28))
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.round(disc.hintFontSize * 1.04)
                            height: Math.round(disc.hintFontSize * 1.44)
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "transparent"
                                border.width: Math.max(1, width * 0.085)
                                border.color: disc.mouseInk
                                antialiasing: true
                            }
                            // The pressed half of the mouse (left for cycle,
                            // right for cancel).
                            Rectangle {
                                visible: disc.showHints
                                x: modelData.left ? parent.width * 0.17 : parent.width * 0.55
                                y: parent.height * 0.13
                                width: parent.width * 0.28
                                height: parent.height * 0.27
                                radius: width * 0.45
                                color: Theme.primary
                            }
                            Rectangle {
                                x: parent.width / 2 - 0.5
                                y: parent.height * 0.10
                                width: 1
                                height: parent.height * 0.32
                                color: disc.mouseInk
                            }
                            Rectangle {
                                x: parent.width * 0.17
                                y: parent.height * 0.45
                                width: parent.width * 0.66
                                height: 1
                                color: disc.mouseInk
                            }
                        }
                        Txt {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "label"
                            size: disc.hintFontSize
                            weight: Theme.fluent ? 400 : 600
                            muted: true
                            text: modelData.text
                            maximumLineCount: 1
                        }
                    }
                }
            }
        }
    }

    // 10. The page caption pill floating above the wheel, as QuickWheel's.
    Rectangle {
        id: captionPill
        anchors.horizontalCenter: parent.horizontalCenter
        visible: disc.showPageCaption && disc.pageCount > 0 && disc.pageCaption.length > 0
        y: Math.max(4, disc.centerY - disc.outer - 16 - height)
        width: Math.min(Math.max(0, disc.width - 16), captionLabel.implicitWidth + 28)
        height: captionLabel.implicitHeight + 10
        radius: Theme.pill(height)
        color: Theme.glass
            ? Qt.rgba(Theme.surfaceContainerHigh.r, Theme.surfaceContainerHigh.g, Theme.surfaceContainerHigh.b, 0.88)
            : Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.glass ? Qt.rgba(1, 1, 1, Theme.dark ? 0.20 : 0.58) : Theme.outlineVariant

        Txt {
            id: captionLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, captionPill.width - 24))
            horizontalAlignment: Text.AlignHCenter
            role: "label"
            size: disc.captionSize
            weight: Theme.fluent ? 600 : 650
            text: disc.pageCaption
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }
}

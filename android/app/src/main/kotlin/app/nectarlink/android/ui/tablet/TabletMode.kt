// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import android.content.Context
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit

/** The five shapes the tablet-mode screen can take. */
enum class TabletMode {
    Touchpad,
    Drawer,
    Full,
    Split,
    Surround,
    ;

    companion object {
        fun fromId(id: String?): TabletMode =
            entries.firstOrNull { it.name.equals(id, ignoreCase = true) } ?: Touchpad

        /** Modes the keyboard button can cycle to and from (everything but the bare touchpad). */
        val keyboards = listOf(Drawer, Full, Split, Surround)
    }
}

/** What a virtual key does when pressed; resolved by [resolveKeyAction]. */
enum class TabletKeyKind {
    /** A letter: base is the lowercase character, [TabletKey.shifted] the uppercase one. */
    Letter,

    /** A digit or symbol: [TabletKey.base] is unshifted, [TabletKey.shifted] the shifted glyph. */
    Printable,

    /** A key sent by name through `core.remoteKey` (see nectarlink `remote_keys`). */
    Named,

    /** Shift / Ctrl / Alt / Win: toggled on and off by the caller, never sent on its own. */
    Modifier,

    /** Caps: a local letter-case lock with an LED; toggled by the caller. */
    Caps,

    /** Fn: no PC equivalent on a touch screen; the caller flashes a hint. */
    Fn,

    /** A blank filler key. */
    Ghost,
}

/** The icons drawn (instead of a text label) on Backspace / Enter / Space / the mini touchpad. */
enum class TabletKeyIcon { None, Backspace, Enter, Space, Trackpad }

/**
 * One key on the tablet keyboard. [weight] is its share of a row (1 = one letter wide);
 * [home] draws the F/J locating bar; [icon] replaces the text label.
 */
data class TabletKey(
    val label: String,
    val kind: TabletKeyKind,
    val base: String = "",
    val shifted: String = "",
    val name: String = "",
    val weight: Float = 1f,
    val home: Boolean = false,
    val icon: TabletKeyIcon = TabletKeyIcon.None,
)

/** What [resolveKeyAction] decided to send for one press. */
sealed interface TabletKeyAction {
    /** Type this text through `core.remoteText` (letters, digits, symbols, shifted glyphs). */
    data class Text(val text: String) : TabletKeyAction

    /** Press a named key or shortcut through `core.remoteKey`. */
    data class Key(val key: String, val mods: List<String> = emptyList()) : TabletKeyAction

    /** Fn has no PC equivalent; the caller should say so. */
    data object FnHint : TabletKeyAction
}

/** Shift / Ctrl / Alt / Win, in the order a Windows keyboard reaches for them. */
val TABLET_MODIFIERS = listOf("shift", "ctrl", "alt", "win")

/**
 * Resolves one key press to what should go to the PC, given the sticky [mods] currently lit,
 * whether Shift is double-tapped locked, and whether Caps is on locally.
 *
 * Letters and printables go out as text (so the phone never has to guess the PC's layout), except
 * when Ctrl/Alt/Win is held: then a single letter or digit becomes a real shortcut through
 * `core.remoteKey`. Named keys pass their sticky mods through. Modifier/Caps/Fn keys are the
 * caller's to toggle and return null here.
 */
fun resolveKeyAction(
    key: TabletKey,
    mods: List<String>,
    shiftLock: Boolean,
    capsLock: Boolean,
): TabletKeyAction? {
    val shift = shiftLock || mods.contains("shift")
    val others = mods.filter { it != "shift" }
    return when (key.kind) {
        TabletKeyKind.Ghost, TabletKeyKind.Modifier, TabletKeyKind.Caps -> null
        TabletKeyKind.Fn -> TabletKeyAction.FnHint
        TabletKeyKind.Named -> TabletKeyAction.Key(key.name, mods)
        TabletKeyKind.Letter -> {
            // Shift and Caps both flip letter case; together they cancel.
            val upper = shift != capsLock
            sendPrintable(if (upper) key.shifted else key.base, mods, others)
        }
        TabletKeyKind.Printable -> {
            val glyph = if (shift && key.shifted.isNotEmpty()) key.shifted else key.base
            sendPrintable(glyph, mods, others)
        }
    }
}

private fun sendPrintable(glyph: String, mods: List<String>, others: List<String>): TabletKeyAction {
    // Ctrl/Alt/Win shortcuts only reach the PC for a single ASCII letter or digit.
    if (others.isNotEmpty() && glyph.length == 1 && glyph[0].isLetterOrDigit() && glyph[0].code < 128) {
        return TabletKeyAction.Key(glyph.lowercase(), mods)
    }
    return TabletKeyAction.Text(glyph)
}

/**
 * What a numeric-keypad key sends. Digits and the / * - + . symbols go out as text through
 * `remoteText` (so a PC's own number/IME handling still applies), Enter/Esc/Tab/Backspace go out
 * by name; "Num" (NumLock) has no `remote_keys` equivalent so it is a local no-op the caller hints.
 */
fun numpadAction(label: String): TabletKeyAction? = when (label) {
    "Esc" -> TabletKeyAction.Key("escape")
    "Tab" -> TabletKeyAction.Key("tab")
    "← Back" -> TabletKeyAction.Key("backspace")
    "Enter" -> TabletKeyAction.Key("enter")
    "Num" -> null
    "0 / Ins" -> TabletKeyAction.Text("0")
    ". / Del" -> TabletKeyAction.Text(".")
    "/", "*", "-", "+", "." -> TabletKeyAction.Text(label)
    else -> label.singleOrNull()?.takeIf { it.isDigit() }?.let { TabletKeyAction.Text(it.toString()) }
}

private fun letter(ch: Char): TabletKey =
    TabletKey(
        label = ch.uppercaseChar().toString(),
        kind = TabletKeyKind.Letter,
        base = ch.lowercaseChar().toString(),
        shifted = ch.uppercaseChar().toString(),
    )

private fun printable(label: String, base: String, shifted: String, weight: Float = 1f): TabletKey =
    TabletKey(label = label, kind = TabletKeyKind.Printable, base = base, shifted = shifted, weight = weight)

private fun named(
    label: String,
    name: String,
    weight: Float = 1f,
    icon: TabletKeyIcon = TabletKeyIcon.None,
    home: Boolean = false,
): TabletKey = TabletKey(label = label, kind = TabletKeyKind.Named, name = name, weight = weight, icon = icon, home = home)

private fun modifier(label: String, name: String, weight: Float = 1f): TabletKey =
    TabletKey(label = label, kind = TabletKeyKind.Modifier, name = name, weight = weight)

private fun ghost(weight: Float): TabletKey = TabletKey(label = "", kind = TabletKeyKind.Ghost, weight = weight)

/**
 * The complete 104-key layout, as a list of rows. Letters/digits/symbols follow a US layout
 * (they go out as text, so the PC's own layout still decides what an IME does with them); the
 * special keys use nectarlink's `remote_keys` names. F and J carry their locating bars.
 */
fun tabletKeyboardRows(): List<List<TabletKey>> = listOf(
    // Function row.
    listOf(
        named("Esc", "escape", weight = 1.2f),
        named("F1", "f1"), named("F2", "f2"), named("F3", "f3"), named("F4", "f4"),
        named("F5", "f5"), named("F6", "f6"), named("F7", "f7"), named("F8", "f8"),
        named("F9", "f9"), named("F10", "f10"), named("F11", "f11"), named("F12", "f12"),
        ghost(1.6f),
    ),
    // Number / symbol row.
    listOf(
        printable("`~", "`", "~", 0.7f),
        printable("1!", "1", "!"), printable("2@", "2", "@"), printable("3#", "3", "#"),
        printable("4$", "4", "$"), printable("5%", "5", "%"), printable("6^", "6", "^"),
        printable("7&", "7", "&"), printable("8*", "8", "*"), printable("9(", "9", "("),
        printable("0)", "0", ")"), printable("-_", "-", "_"), printable("=+", "=", "+"),
        named("", "backspace", weight = 2.2f, icon = TabletKeyIcon.Backspace),
    ),
    // QWERTY row.
    listOf(
        named("Tab", "tab", weight = 1.4f),
        letter('q'), letter('w'), letter('e'), letter('r'), letter('t'),
        letter('y'), letter('u'), letter('i'), letter('o'), letter('p'),
        printable("[{", "[", "{", 0.9f), printable("]}", "]", "}", 0.9f), printable("\\|", "\\", "|", 0.9f),
    ),
    // Home row.
    listOf(
        TabletKey("Caps", TabletKeyKind.Caps, weight = 1.6f),
        letter('a'), letter('s'), letter('d'),
        TabletKey("F", TabletKeyKind.Letter, base = "f", shifted = "F", home = true),
        letter('g'), letter('h'),
        TabletKey("J", TabletKeyKind.Letter, base = "j", shifted = "J", home = true),
        letter('k'), letter('l'),
        printable(";:", ";", ":", 0.9f), printable("'\"", "'", "\"", 0.9f),
        named("", "enter", weight = 2.0f, icon = TabletKeyIcon.Enter),
    ),
    // Bottom letter row.
    listOf(
        modifier("Shift", "shift", weight = 2.2f),
        letter('z'), letter('x'), letter('c'), letter('v'), letter('b'), letter('n'), letter('m'),
        printable(",<", ",", "<"), printable(".>", ".", ">"), printable("/?", "/", "?", 0.9f),
        modifier("Shift", "shift", weight = 2.2f),
        named("↑", "up", weight = 0.9f),
    ),
    // Control row.
    listOf(
        modifier("Ctrl", "ctrl", weight = 1.4f),
        modifier("Win", "win", weight = 1.1f),
        modifier("Alt", "alt", weight = 1.1f),
        named("", "space", weight = 6.0f, icon = TabletKeyIcon.Space),
        modifier("Alt", "alt", weight = 1.1f),
        TabletKey("Fn", TabletKeyKind.Fn, weight = 1.0f),
        named("←", "left", weight = 0.9f),
        named("↓", "down", weight = 0.9f),
        named("→", "right", weight = 0.9f),
    ),
)

/** The side function columns around the Surround layout's typing area. */
fun tabletSurroundLeft(): List<TabletKey> = listOf(
    named("Esc", "escape"),
    named("Del", "delete"),
    named("Home", "home"),
    named("End", "end"),
)

fun tabletSurroundRight(): List<TabletKey> = listOf(
    named("PgUp", "page_up"),
    named("PgDn", "page_down"),
    named("↑", "up"),
    named("←", "left"),
    named("↓", "down"),
    named("→", "right"),
)

/**
 * Tablet-mode settings that aren't in the shared [app.nectarlink.android.ui.Preferences]
 * (which still owns touchpad sensitivity). Kept in their own SharedPreferences file so the
 * core version doesn't disturb the rest of the app's prefs.
 */
@Stable
class TabletPrefs(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("tablet_mode", Context.MODE_PRIVATE)

    /** Scroll speed multiplier (like PadTrack's "滚轮速度"). */
    var speed by mutableStateOf(prefs.getFloat(SPEED, 1.0f).coerceIn(0.4f, 3.0f))
        private set

    /** Whether two-finger scroll follows the fingers ("自然滚动"). */
    var naturalScroll by mutableStateOf(prefs.getBoolean(NATURAL, true))
        private set

    /** Whether pointer motion accelerates with speed (like PadTrack's "指针加速"). */
    var pointerAccel by mutableStateOf(prefs.getBoolean(ACCEL, false))
        private set

    /** Whether holding still then moving drags (备选拖动方式). */
    var holdDrag by mutableStateOf(prefs.getBoolean(HOLD_DRAG, true))
        private set

    /** Whether the scrolling lyrics show. */
    var lyricsOn by mutableStateOf(prefs.getBoolean(LYRICS, true))
        private set

    /** Whether the blurred cover fills the background. */
    var coverBackground by mutableStateOf(prefs.getBoolean(COVER_BG, false))
        private set

    /** Whether the glass is dark (default) or light. */
    var glassDark by mutableStateOf(prefs.getBoolean(GLASS_DARK, true))
        private set

    /** Whether the lyrics list is centred instead of left aligned. */
    var lyricsCentered by mutableStateOf(prefs.getBoolean(LYRICS_CENTERED, true))
        private set

    /** Manual lyric sync offset in seconds. */
    var lyricOffsetSeconds by mutableStateOf(prefs.getFloat(LYRIC_OFFSET, 0f).coerceIn(-10f, 10f))
        private set

    /** The keyboard shape to reopen with. */
    var lastKeyboardMode by mutableStateOf(TabletMode.fromId(prefs.getString(LAST_MODE, null)))
        private set

    fun updateSpeed(value: Float) {
        speed = value.coerceIn(0.4f, 3.0f)
        prefs.edit { putFloat(SPEED, speed) }
    }

    fun updateNaturalScroll(on: Boolean) {
        naturalScroll = on
        prefs.edit { putBoolean(NATURAL, on) }
    }

    fun updatePointerAccel(on: Boolean) {
        pointerAccel = on
        prefs.edit { putBoolean(ACCEL, on) }
    }

    fun updateHoldDrag(on: Boolean) {
        holdDrag = on
        prefs.edit { putBoolean(HOLD_DRAG, on) }
    }

    fun updateLyricsOn(on: Boolean) {
        lyricsOn = on
        prefs.edit { putBoolean(LYRICS, on) }
    }

    fun updateCoverBackground(on: Boolean) {
        coverBackground = on
        prefs.edit { putBoolean(COVER_BG, on) }
    }

    fun updateGlassDark(on: Boolean) {
        glassDark = on
        prefs.edit { putBoolean(GLASS_DARK, on) }
    }

    fun updateLyricsCentered(on: Boolean) {
        lyricsCentered = on
        prefs.edit { putBoolean(LYRICS_CENTERED, on) }
    }

    fun updateLyricOffsetSeconds(value: Float) {
        lyricOffsetSeconds = value.coerceIn(-10f, 10f)
        prefs.edit { putFloat(LYRIC_OFFSET, lyricOffsetSeconds) }
    }

    fun updateLastKeyboardMode(mode: TabletMode) {
        if (mode !in TabletMode.keyboards) return
        lastKeyboardMode = mode
        prefs.edit { putString(LAST_MODE, mode.name) }
    }

    private companion object {
        const val SPEED = "speed"
        const val NATURAL = "natural_scroll"
        const val ACCEL = "pointer_accel"
        const val HOLD_DRAG = "hold_drag"
        const val LYRICS = "lyrics_on"
        const val COVER_BG = "cover_background"
        const val GLASS_DARK = "glass_dark"
        const val LYRICS_CENTERED = "lyrics_centered"
        const val LYRIC_OFFSET = "lyric_offset"
        const val LAST_MODE = "last_keyboard_mode"
    }
}

/** Formats a millisecond position as `m:ss`. */
fun tabletFormatTime(ms: Long): String {
    val total = (ms.coerceAtLeast(0L) / 1000L)
    val minutes = total / 60L
    val seconds = total % 60L
    return "$minutes:${seconds.toString().padStart(2, '0')}"
}

/** What a three-finger gesture should do, decided by [classifyThreeFinger]. */
enum class ThreeFingerGesture { StartMenu, TaskView, ShowDesktop, NextWindow, PreviousWindow, None }

/**
 * Classifies a three-finger gesture from its net travel in reference pixels and how long it took,
 * following PadTrack: a still, quick touch opens Start; a mostly-vertical swipe goes up to Task
 * View or down to show the desktop; a sideways swipe goes to the next/previous window (Alt-Tab).
 */
fun classifyThreeFinger(dxRef: Float, dyRef: Float, durationMs: Long): ThreeFingerGesture {
    val moved = kotlin.math.hypot(dxRef, dyRef)
    return when {
        moved < 26f && durationMs <= 760L -> ThreeFingerGesture.StartMenu
        kotlin.math.abs(dyRef) >= kotlin.math.abs(dxRef) && kotlin.math.abs(dyRef) >= 70f ->
            if (dyRef < 0f) ThreeFingerGesture.TaskView else ThreeFingerGesture.ShowDesktop
        kotlin.math.abs(dxRef) >= 70f ->
            if (dxRef < 0f) ThreeFingerGesture.NextWindow else ThreeFingerGesture.PreviousWindow
        else -> ThreeFingerGesture.None
    }
}

/**
 * The per-frame scroll deltas of a flick that dies away, like a touchpad's inertial scroll:
 * the release velocity times [releaseFactor], decaying by [decay] each frame until it is tiny
 * or [maxFrames] frames have passed. Returned signed as the release velocity was.
 */
fun inertiaSteps(
    releaseVelocity: Float,
    releaseFactor: Float = 0.55f,
    decay: Float = 0.90f,
    minSpeed: Float = 0.02f,
    maxFrames: Int = 14,
): List<Float> {
    if (!releaseVelocity.isFinite() || releaseVelocity == 0f) return emptyList()
    var inertia = releaseVelocity * releaseFactor
    if (kotlin.math.abs(inertia) < minSpeed) return emptyList()
    val steps = ArrayList<Float>(maxFrames)
    var frames = 0
    while (kotlin.math.abs(inertia) >= minSpeed && frames < maxFrames) {
        steps.add(inertia)
        inertia *= decay
        frames++
    }
    return steps
}

/** How the top controls (HUD, media capsule, round buttons) are arranged for a given size. */
enum class TabletTopLayout {
    /** Narrow / portrait: HUD + buttons on one row, the media capsule on a second row. */
    Stacked,

    /** Wide / landscape: HUD left, capsule centred, buttons right, all on one row. */
    SingleRow,
}

/**
 * Picks the top-controls layout from the available size in dp. Anything narrower than 900dp, or
 * taller than it is wide (portrait), stacks — so the HUD, capsule and buttons never overlap on a
 * phone held either way. [TabletTopLayout.SingleRow] only when there is genuinely room.
 */
fun decideTopLayout(widthDp: Float, heightDp: Float): TabletTopLayout =
    if (widthDp < 900f || heightDp > widthDp) TabletTopLayout.Stacked else TabletTopLayout.SingleRow

/** The media capsule's resting and expanded widths for a layout and available width. */
data class TabletCapsuleWidths(val collapsedDp: Float, val expandedDp: Float)

fun tabletCapsuleWidths(maxWidthDp: Float, layout: TabletTopLayout): TabletCapsuleWidths =
    if (layout == TabletTopLayout.SingleRow) {
        TabletCapsuleWidths(
            collapsedDp = minOf(maxWidthDp * 0.34f, 344f),
            expandedDp = minOf(maxWidthDp * 0.40f, 400f),
        )
    } else {
        TabletCapsuleWidths(
            collapsedDp = minOf(maxWidthDp * 0.86f, 344f),
            expandedDp = minOf(maxWidthDp * 0.92f, 400f),
        )
    }

/** Whether the HUD has room for the peak figure (hidden on narrow phones to avoid overflow). */
fun hudShowsPeak(maxWidthDp: Float, layout: TabletTopLayout): Boolean =
    layout == TabletTopLayout.SingleRow && maxWidthDp >= 1000f

/**
 * PadTrack's motion values, kept in one place so the UI and the tests agree. All of them collapse
 * to near-instant when the system asks for reduced motion.
 */
object TabletMotion {
    /** Capsule expand/collapse width/radius/content, ms. */
    const val CAPSULE_MS = 300

    /** Drawer keyboard springing in from the bottom, ms (PadTrack: 0.56s). */
    const val DRAWER_IN_MS = 560

    /** Numeric keypad sliding in from the right, ms. */
    const val NUMPAD_IN_MS = 280

    /** Touchpad ↔ keyboard shape change fade+scale, ms. */
    const val MODE_SWITCH_MS = 260

    /** A key cap pressing in, as a scale. */
    const val KEY_PRESS_SCALE = 0.955f

    /** How long the lyrics take to glide to the next line, ms (PadTrack: 0.8s). */
    const val LYRIC_SCROLL_MS = 800
}

/** Default thresholds for the "phone proportion" rule; tweak here if a device needs it. */
const val TABLET_PHONE_MAX_ASPECT = 1.8f
const val TABLET_PHONE_MIN_SIDE_DP = 600f

/**
 * Whether a screen should behave like a phone (touchpad-only, no keyboard shapes). True when the
 * screen is much taller than wide (any orientation, 1.8+), or its shorter side is under 600dp.
 * Uses dp measured in the current orientation, so portrait and landscape agree.
 */
fun isPhoneRatio(
    widthDp: Float,
    heightDp: Float,
    maxAspect: Float = TABLET_PHONE_MAX_ASPECT,
    minSideDp: Float = TABLET_PHONE_MIN_SIDE_DP,
): Boolean {
    val short = minOf(widthDp, heightDp)
    val long = maxOf(widthDp, heightDp)
    if (short <= 0f) return false
    return long / short > maxAspect || short < minSideDp
}

/**
 * Size knobs for the media capsule, adapted to the screen width so a phone's capsule stays compact
 * and a tablet's stays generous. [compact] shrinks cover/fonts/paddings/radius/buttons.
 */
data class TabletCapsuleMetrics(
    val compact: Boolean,
    val coverDp: Float,
    val expandedCoverDp: Float,
    val titleSp: Float,
    val padH: Float,
    val padV: Float,
    val expandedPadDp: Float,
    val radiusDp: Float,
    val expandedRadiusDp: Float,
    val buttonDp: Float,
    val stackGapDp: Float,
)

fun tabletCapsuleMetrics(widthDp: Float, phone: Boolean): TabletCapsuleMetrics {
    val compact = phone || widthDp < 600f
    return if (compact) {
        TabletCapsuleMetrics(
            compact = true,
            coverDp = 26f,
            expandedCoverDp = 44f,
            titleSp = 12.5f,
            padH = 8f,
            padV = 5f,
            expandedPadDp = 10f,
            radiusDp = 20f,
            expandedRadiusDp = 26f,
            buttonDp = 26f,
            stackGapDp = 4f,
        )
    } else {
        TabletCapsuleMetrics(
            compact = false,
            coverDp = 30f,
            expandedCoverDp = 52f,
            titleSp = 13f,
            padH = 10f,
            padV = 7f,
            expandedPadDp = 14f,
            radiusDp = 23f,
            expandedRadiusDp = 30f,
            buttonDp = 28f,
            stackGapDp = 8f,
        )
    }
}



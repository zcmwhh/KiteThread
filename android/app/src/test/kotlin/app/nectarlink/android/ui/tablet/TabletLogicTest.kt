// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Pure-logic tests for the tablet keyboard mapping, gesture classification and inertia. */
class TabletLogicTest {

    private fun letterKey(ch: Char): TabletKey =
        tabletKeyboardRows().flatten().first { it.kind == TabletKeyKind.Letter && it.base == ch.toString() }

    private fun keyNamed(name: String): TabletKey =
        tabletKeyboardRows().flatten().first { it.kind == TabletKeyKind.Named && it.name == name }

    @Test
    fun lettersTypeAsTextWithoutModifiers() {
        val action = resolveKeyAction(letterKey('a'), emptyList(), shiftLock = false, capsLock = false)
        assertEquals(TabletKeyAction.Text("a"), action)
    }

    @Test
    fun shiftLockUppercasesLetters() {
        val action = resolveKeyAction(letterKey('a'), emptyList(), shiftLock = true, capsLock = false)
        assertEquals(TabletKeyAction.Text("A"), action)
    }

    @Test
    fun capsUppercasesLetters() {
        val action = resolveKeyAction(letterKey('a'), emptyList(), shiftLock = false, capsLock = true)
        assertEquals(TabletKeyAction.Text("A"), action)
    }

    @Test
    fun shiftAndCapsCancelForLetters() {
        val action = resolveKeyAction(letterKey('a'), emptyList(), shiftLock = true, capsLock = true)
        assertEquals(TabletKeyAction.Text("a"), action)
    }

    @Test
    fun ctrlTurnsALetterIntoAShortcut() {
        val action = resolveKeyAction(letterKey('c'), listOf("ctrl"), shiftLock = false, capsLock = false)
        assertEquals(TabletKeyAction.Key("c", listOf("ctrl")), action)
    }

    @Test
    fun shiftedDigitTypesTheSymbol() {
        val one = tabletKeyboardRows().flatten().first { it.kind == TabletKeyKind.Printable && it.base == "1" }
        assertEquals(TabletKeyAction.Text("1"), resolveKeyAction(one, emptyList(), false, false))
        assertEquals(TabletKeyAction.Text("!"), resolveKeyAction(one, listOf("shift"), false, false))
    }

    @Test
    fun namedKeysKeepModifiers() {
        val escape = keyNamed("escape")
        assertEquals(TabletKeyAction.Key("escape", emptyList()), resolveKeyAction(escape, emptyList(), false, false))
        assertEquals(TabletKeyAction.Key("tab", listOf("alt")), resolveKeyAction(keyNamed("tab"), listOf("alt"), false, false))
    }

    @Test
    fun modifierCapsAndFnAreTheCallersToToggle() {
        assertNull(resolveKeyAction(TabletKey("Shift", TabletKeyKind.Modifier, name = "shift"), emptyList(), false, false))
        assertNull(resolveKeyAction(TabletKey("Caps", TabletKeyKind.Caps), emptyList(), false, true))
        assertEquals(TabletKeyAction.FnHint, resolveKeyAction(TabletKey("Fn", TabletKeyKind.Fn), emptyList(), false, false))
    }

    @Test
    fun keyboardHasTheFullRowsAndLocatingBars() {
        val rows = tabletKeyboardRows()
        assertEquals(6, rows.size)
        val flat = rows.flatten()
        assertTrue(flat.any { it.kind == TabletKeyKind.Named && it.name == "f1" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Named && it.name == "f12" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Named && it.name == "backspace" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Named && it.name == "enter" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Named && it.name == "space" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Caps })
        assertTrue(flat.count { it.home } == 2)
        assertTrue(flat.any { it.kind == TabletKeyKind.Modifier && it.name == "ctrl" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Modifier && it.name == "alt" })
        assertTrue(flat.any { it.kind == TabletKeyKind.Modifier && it.name == "win" })
        assertTrue(flat.count { it.kind == TabletKeyKind.Letter } == 26)
    }

    @Test
    fun threeFingerTapOpensStart() {
        assertEquals(ThreeFingerGesture.StartMenu, classifyThreeFinger(5f, 5f, 200L))
    }

    @Test
    fun threeFingerSwipeDirections() {
        assertEquals(ThreeFingerGesture.TaskView, classifyThreeFinger(4f, -90f, 400L))
        assertEquals(ThreeFingerGesture.ShowDesktop, classifyThreeFinger(4f, 90f, 400L))
        assertEquals(ThreeFingerGesture.NextWindow, classifyThreeFinger(-90f, 6f, 400L))
        assertEquals(ThreeFingerGesture.PreviousWindow, classifyThreeFinger(90f, 6f, 400L))
    }

    @Test
    fun threeFingerSmallDiagonalIsNothing() {
        assertEquals(ThreeFingerGesture.None, classifyThreeFinger(20f, 20f, 600L))
    }

    @Test
    fun inertiaDecaysToAStop() {
        val steps = inertiaSteps(1.0f)
        assertTrue(steps.isNotEmpty())
        assertTrue(steps.size <= 14)
        // Each step is smaller than the one before.
        steps.zipWithNext().forEach { (a, b) -> assertTrue(kotlin.math.abs(b) < kotlin.math.abs(a)) }
        assertEquals(emptyList<Float>(), inertiaSteps(0f))
    }

    @Test
    fun numpadMapsDigitsAndSpecialKeys() {
        assertEquals(TabletKeyAction.Text("7"), numpadAction("7"))
        assertEquals(TabletKeyAction.Text("0"), numpadAction("0 / Ins"))
        assertEquals(TabletKeyAction.Text("+"), numpadAction("+"))
        assertEquals(TabletKeyAction.Text("."), numpadAction(". / Del"))
        assertEquals(TabletKeyAction.Key("enter"), numpadAction("Enter"))
        assertEquals(TabletKeyAction.Key("escape"), numpadAction("Esc"))
        assertEquals(TabletKeyAction.Key("tab"), numpadAction("Tab"))
        assertEquals(TabletKeyAction.Key("backspace"), numpadAction("← Back"))
        // NumLock has no remote key; the caller shows a hint.
        assertNull(numpadAction("Num"))
    }

    @Test
    fun timeFormatting() {
        assertEquals("0:00", tabletFormatTime(0L))
        assertEquals("1:05", tabletFormatTime(65_000L))
        assertEquals("0:59", tabletFormatTime(59_400L))
    }

    @Test
    fun modeParsesFromSavedNames() {
        assertEquals(TabletMode.Full, TabletMode.fromId("full"))
        assertEquals(TabletMode.Touchpad, TabletMode.fromId("bogus"))
        assertEquals(TabletMode.Touchpad, TabletMode.fromId(null))
    }
}

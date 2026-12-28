// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LandscapeDeskAutoTest {
    @Test
    fun mainInLandscapeWithoutDismissalEntersTheDeskClock() {
        assertTrue(shouldAutoEnterLandscapeDesk(true, true, false, true))
    }

    @Test
    fun onlyTheMainRouteWithALandscapeScreenAndATargetCanEnter() {
        assertFalse(shouldAutoEnterLandscapeDesk(false, true, false, true))
        assertFalse(shouldAutoEnterLandscapeDesk(true, false, false, true))
        assertFalse(shouldAutoEnterLandscapeDesk(true, true, false, false))
    }

    @Test
    fun theSwitchOffNeverEntersEvenWhenEverythingElseLinesUp() {
        assertFalse(shouldAutoEnterLandscapeDesk(true, true, false, true, enabled = false))
        assertTrue(shouldAutoEnterLandscapeDesk(true, true, false, true, enabled = true))
    }

    @Test
    fun anActiveExitSuppressesAutoEntryForTheRestOfThisLandscape() {
        var dismissed = landscapeDeskDismissedAfter(false, isLandscape = true, userExit = true)
        assertTrue(dismissed)
        assertFalse(shouldAutoEnterLandscapeDesk(true, true, dismissed, true))
        // A later recomposition/rotation event while still landscape must not clear it.
        dismissed = landscapeDeskDismissedAfter(dismissed, isLandscape = true, userExit = false)
        assertTrue(dismissed)
        assertFalse(shouldAutoEnterLandscapeDesk(true, true, dismissed, true))
    }

    @Test
    fun portraitClearsTheSuppressionSoTheNextLandscapeEntersAgain() {
        var dismissed = landscapeDeskDismissedAfter(false, isLandscape = true, userExit = true)
        assertTrue(dismissed)
        dismissed = landscapeDeskDismissedAfter(dismissed, isLandscape = false, userExit = false)
        assertFalse(dismissed)
        assertTrue(shouldAutoEnterLandscapeDesk(true, true, dismissed, true))
    }

    @Test
    fun leavingTheDeskInPortraitDoesNotSuppressAFutureLandscape() {
        val dismissed = landscapeDeskDismissedAfter(false, isLandscape = false, userExit = true)
        assertFalse(dismissed)
        assertTrue(shouldAutoEnterLandscapeDesk(true, true, dismissed, true))
    }

    @Test
    fun theSelectedHomePcWinsOverTheFirstOnlinePc() {
        val devices = listOf(
            LandscapeDeskCandidate("online-pc", isAndroid = false, online = true),
            LandscapeDeskCandidate("selected-pc", isAndroid = false, online = false),
            LandscapeDeskCandidate("phone", isAndroid = true, online = true),
        )
        assertEquals("selected-pc", landscapeDeskTargetPcId("selected-pc", devices))
    }

    @Test
    fun withoutASelectionItFallsBackToTheFirstOnlinePcThenAnyPc() {
        val online = listOf(
            LandscapeDeskCandidate("offline-pc", isAndroid = false, online = false),
            LandscapeDeskCandidate("online-pc", isAndroid = false, online = true),
        )
        assertEquals("online-pc", landscapeDeskTargetPcId(null, online))
        val allOffline = listOf(
            LandscapeDeskCandidate("offline-pc", isAndroid = false, online = false),
        )
        assertEquals("offline-pc", landscapeDeskTargetPcId(null, allOffline))
    }

    @Test
    fun aPeerSelectionIsNotATargetSoThePcFallbackApplies() {
        val devices = listOf(
            LandscapeDeskCandidate("phone", isAndroid = true, online = true),
            LandscapeDeskCandidate("pc", isAndroid = false, online = true),
        )
        assertEquals("pc", landscapeDeskTargetPcId("phone", devices))
    }

    @Test
    fun aStaleSelectedIdFallsBackInsteadOfBlocking() {
        val devices = listOf(LandscapeDeskCandidate("pc", isAndroid = false, online = true))
        assertEquals("pc", landscapeDeskTargetPcId("gone-pc", devices))
    }

    @Test
    fun noPcAtAllMeansNoTarget() {
        val devices = listOf(LandscapeDeskCandidate("phone", isAndroid = true, online = true))
        assertNull(landscapeDeskTargetPcId("phone", devices))
        assertNull(landscapeDeskTargetPcId(null, emptyList()))
    }
}

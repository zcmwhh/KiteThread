// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui

import org.junit.Assert.assertFalse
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
}

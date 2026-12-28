// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui

/**
 * Whether the app should automatically open the Desk clock because it is on
 * the main screen in landscape. [dismissedInLandscape] remembers that the
 * user actively left the Desk clock during this landscape episode; it is
 * cleared when the device returns to portrait, so the next landscape
 * rotation may open it again.
 */
internal fun shouldAutoEnterLandscapeDesk(
    routeIsMain: Boolean,
    isLandscape: Boolean,
    dismissedInLandscape: Boolean,
    targetPcExists: Boolean,
): Boolean = routeIsMain && isLandscape && !dismissedInLandscape && targetPcExists

/**
 * The suppression flag after an event. Leaving landscape always clears it;
 * while landscape, only an explicit user exit sets it, and nothing else
 * clears it until portrait.
 */
internal fun landscapeDeskDismissedAfter(
    current: Boolean,
    isLandscape: Boolean,
    userExit: Boolean,
): Boolean = when {
    !isLandscape -> false
    userExit -> true
    else -> current
}

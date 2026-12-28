// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui

/**
 * Whether the app should automatically open the Desk clock because it is on
 * the main screen in landscape. [dismissedInLandscape] remembers that the
 * user actively left the Desk clock during this landscape episode; it is
 * cleared when the device returns to portrait, so the next landscape
 * rotation may open it again. [enabled] is the user's "landscape auto Desk
 * clock" switch: while off nothing opens on its own.
 */
internal fun shouldAutoEnterLandscapeDesk(
    routeIsMain: Boolean,
    isLandscape: Boolean,
    dismissedInLandscape: Boolean,
    targetPcExists: Boolean,
    enabled: Boolean = true,
): Boolean = enabled && routeIsMain && isLandscape && !dismissedInLandscape && targetPcExists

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

/** A paired device as the landscape auto-Desk target policy sees it. */
internal data class LandscapeDeskCandidate(
    val id: String,
    val isAndroid: Boolean,
    val online: Boolean,
)

/**
 * Which PC the landscape Desk clock should open: the PC Home currently has
 * selected when it is a real (non-Android) PC, otherwise the first online PC,
 * otherwise the first PC of any state. Android peers are never a target.
 */
internal fun landscapeDeskTargetPcId(
    selectedPcId: String?,
    devices: List<LandscapeDeskCandidate>,
): String? {
    val selected = selectedPcId?.let { id -> devices.firstOrNull { it.id == id && !it.isAndroid } }
    if (selected != null) return selected.id
    return devices.firstOrNull { !it.isAndroid && it.online }?.id
        ?: devices.firstOrNull { !it.isAndroid }?.id
}

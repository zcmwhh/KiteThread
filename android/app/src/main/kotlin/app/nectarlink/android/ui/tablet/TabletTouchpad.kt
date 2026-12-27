// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.nectarlink.android.core.Core
import app.nectarlink.android.ui.remote.TOUCHPAD_REFERENCE_DENSITY
import app.nectarlink.android.ui.remote.TouchpadBallistics
import kotlin.math.abs
import kotlin.math.hypot
import kotlinx.coroutines.CancellationException

// Thresholds in reference-density pixels, mirrored from PadTrack's web/app.js where a Windows
// precision touchpad feels the same (a phone's raw pixels differ wildly between devices).
private const val TAP_MS = 260L
private const val DBL_MS = 320L
private const val DBL_SLOP_REF = 14f
private const val DBL_MOVE_REF = 12f
private const val HOLD_MS = 300L
private const val MOVE_START_REF = 11f
private const val PX_PER_NOTCH_REF = 60f
private const val ZOOM_STEP_REF = 40f

/**
 * A laptop touchpad filling this area: one finger moves the PC's pointer, a tap left-clicks, a
 * second tap held then moved (or a hold then move) drags, two fingers scroll with a decaying
 * tail (honouring [speed] and [naturalScroll]) and pinch to zoom, a two-finger tap right-clicks,
 * and three fingers tap to open Start or swipe for Task View / Show desktop / Alt-Tab, all sent
 * through [core]. Pointer motion uses the same speed curve as the phone's own touchpad
 * ([TouchpadBallistics]) when [pointerAccel] is on.
 */
@Composable
fun TabletTouchpad(
    pcId: String,
    core: Core,
    sensitivity: Float,
    speed: Float,
    naturalScroll: Boolean,
    pointerAccel: Boolean,
    holdDrag: Boolean,
    onStatus: (Core.RemoteAccess) -> Unit,
    onActivity: () -> Unit = {},
    modifier: Modifier = Modifier,
    hint: String? = null,
) {
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(Color.Transparent)
            .pointerInput(pcId, sensitivity, speed, naturalScroll, pointerAccel, holdDrag) {
                tabletTouchpadGestures(
                    pcId = pcId,
                    core = core,
                    sensitivity = sensitivity,
                    speed = speed,
                    naturalScroll = naturalScroll,
                    pointerAccel = pointerAccel,
                    holdDrag = holdDrag,
                    onStatus = onStatus,
                    onActivity = onActivity,
                )
            },
        contentAlignment = Alignment.Center,
    ) {
        if (hint != null) {
            Text(
                text = hint,
                style = MaterialTheme.typography.bodyMedium,
                color = Color.White.copy(alpha = 0.35f),
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(24.dp),
            )
        }
    }
}

private suspend fun PointerInputScope.tabletTouchpadGestures(
    pcId: String,
    core: Core,
    sensitivity: Float,
    speed: Float,
    naturalScroll: Boolean,
    pointerAccel: Boolean,
    holdDrag: Boolean,
    onStatus: (Core.RemoteAccess) -> Unit,
    onActivity: () -> Unit,
) {
    val tapSlop = viewConfiguration.touchSlop
    val toRef = TOUCHPAD_REFERENCE_DENSITY / density
    var lastTapMs = 0L
    var lastTapPos = Offset.Zero

    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        onActivity()
        val downTime = System.currentTimeMillis()
        val isDoubleTap = (downTime - lastTapMs) in 1..DBL_MS &&
            (down.position - lastTapPos).getDistance() <= DBL_SLOP_REF * toRef
        var maxPointers = 1
        var totalMoved = 0f
        var dragStarted = false
        var moving = false
        val ballistics = TouchpadBallistics()

        // Two fingers: 0 = not decided, 1 = scrolling, 2 = pinching.
        var twoMode = 0
        var spreadStart = -1f
        var lastSpread = -1f
        var zoomAccum = 0f
        var twoMoved = 0f
        var accX = 0f
        var accY = 0f
        var lastSentDy = 0f

        // Three fingers.
        var threeStart: Offset? = null
        var threeMaxDx = 0f
        var threeMaxDy = 0f

        try {
            while (true) {
                val event = awaitPointerEvent()
                val changes = event.changes
                var pressedCount = 0
                var firstPressed: PointerInputChange? = null
                var cx = 0f
                var cy = 0f
                for (c in changes) {
                    if (c.pressed) {
                        if (firstPressed == null) firstPressed = c
                        pressedCount++
                        cx += c.position.x
                        cy += c.position.y
                    }
                }
                if (pressedCount == 0 || firstPressed == null) break
                if (pressedCount > maxPointers) {
                    maxPointers = pressedCount
                    if (dragStarted) {
                        core.remoteButton(pcId, "left", "up", onStatus)
                        dragStarted = false
                    }
                }
                val centroid = Offset(cx / pressedCount, cy / pressedCount)

                if (pressedCount == 1 && maxPointers == 1) {
                    val change = firstPressed
                    val delta = change.positionChange()
                    val dist = delta.getDistance()
                    totalMoved += dist
                    if (!moving && !dragStarted && totalMoved > MOVE_START_REF * toRef) {
                        val heldLong = System.currentTimeMillis() - downTime >= HOLD_MS
                        if (isDoubleTap || (holdDrag && heldLong)) {
                            dragStarted = true
                            core.remoteButton(pcId, "left", "down", onStatus)
                        }
                        moving = true
                        if (dist > 0.01f) {
                            // Drop the threshold-crossing delta so the pointer doesn't jump.
                            change.consume()
                            continue
                        }
                    }
                    if ((moving || dragStarted) && delta != Offset.Zero) {
                        onActivity()
                        val gain = if (pointerAccel) {
                            ballistics.gain(dist * toRef, change.uptimeMillis - change.previousUptimeMillis)
                        } else {
                            1f
                        }
                        core.remoteMove(
                            pcId,
                            delta.x * toRef * gain * sensitivity,
                            delta.y * toRef * gain * sensitivity,
                        )
                        change.consume()
                    }
                } else if (pressedCount >= 2) {
                    var avgDx = 0f
                    var avgDy = 0f
                    for (c in changes) {
                        if (c.pressed) {
                            val d = c.positionChange()
                            avgDx += d.x
                            avgDy += d.y
                            c.consume()
                        }
                    }
                    avgDx /= pressedCount
                    avgDy /= pressedCount
                    totalMoved += hypot(avgDx, avgDy)

                    if (maxPointers >= 3) {
                        // Three (or four) fingers: track the net swipe, never scroll.
                        val start = threeStart ?: centroid.also { threeStart = it }
                        val netDx = centroid.x - start.x
                        val netDy = centroid.y - start.y
                        if (abs(netDx) > abs(threeMaxDx)) threeMaxDx = netDx
                        if (abs(netDy) > abs(threeMaxDy)) threeMaxDy = netDy
                        continue
                    }

                    // Two fingers.
                    val pressed = changes.filter { it.pressed }
                    if (pressed.size == 2) {
                        val spread = (pressed[0].position - pressed[1].position).getDistance() * toRef
                        if (spreadStart < 0f) {
                            spreadStart = spread
                            lastSpread = spread
                        }
                        twoMoved += hypot(avgDx, avgDy) * toRef
                        if (twoMode == 0) {
                            if (abs(spread - spreadStart) > tapSlop * toRef * 1.5f) {
                                twoMode = 2
                            } else if (twoMoved > tapSlop * toRef) {
                                twoMode = 1
                            }
                        }
                        if (twoMode == 2) {
                            zoomAccum += spread - lastSpread
                            lastSpread = spread
                            while (zoomAccum >= ZOOM_STEP_REF * toRef) {
                                core.remoteGesture(pcId, "zoom_in", onStatus)
                                zoomAccum -= ZOOM_STEP_REF * toRef
                            }
                            while (zoomAccum <= -ZOOM_STEP_REF * toRef) {
                                core.remoteGesture(pcId, "zoom_out", onStatus)
                                zoomAccum += ZOOM_STEP_REF * toRef
                            }
                            continue
                        }
                        lastSpread = spread
                        if (twoMode == 0) continue
                    }

                    // Scrolling.
                    onActivity()
                    accX += (avgDx * toRef / PX_PER_NOTCH_REF) * speed
                    accY += (avgDy * toRef / PX_PER_NOTCH_REF) * speed
                    if (abs(accX) >= 0.15f || abs(accY) >= 0.15f) {
                        val dxSend = if (naturalScroll) -accX else accX
                        val dySend = if (naturalScroll) accY else -accY
                        core.remoteScroll(pcId, dxSend, dySend, fast = true)
                        if (abs(dySend) > 0.001f) lastSentDy = dySend
                        accX = 0f
                        accY = 0f
                    }
                }
            }
        } catch (e: CancellationException) {
            if (dragStarted) core.remoteButton(pcId, "left", "up", onStatus)
            throw e
        }

        val elapsed = System.currentTimeMillis() - downTime
        val wasTap = maxPointers == 1 && !dragStarted && elapsed <= TAP_MS &&
            totalMoved <= tapSlop * 1.5f
        if (dragStarted) {
            core.remoteButton(pcId, "left", "up", onStatus)
            lastTapMs = 0L
        } else if (wasTap) {
            core.remoteButton(pcId, "left", "click", onStatus)
            lastTapMs = System.currentTimeMillis()
            lastTapPos = down.position
        } else if (maxPointers == 2 && elapsed <= TAP_MS && totalMoved <= tapSlop * 1.5f && twoMode != 2) {
            core.remoteButton(pcId, "right", "click", onStatus)
            lastTapMs = 0L
        } else if (maxPointers >= 3) {
            when (classifyThreeFinger(threeMaxDx * toRef, threeMaxDy * toRef, elapsed)) {
                ThreeFingerGesture.StartMenu -> core.remoteKey(pcId, "win", onStatus = onStatus)
                ThreeFingerGesture.TaskView -> core.remoteKey(pcId, "tab", listOf("win"), onStatus)
                ThreeFingerGesture.ShowDesktop -> core.remoteKey(pcId, "d", listOf("win"), onStatus)
                ThreeFingerGesture.NextWindow -> core.remoteKey(pcId, "tab", listOf("alt"), onStatus)
                ThreeFingerGesture.PreviousWindow -> core.remoteKey(pcId, "tab", listOf("alt", "shift"), onStatus)
                ThreeFingerGesture.None -> Unit
            }
            lastTapMs = 0L
        } else {
            // A scroll flicks on a little as the fingers lift, like a real touchpad.
            if (twoMode == 1) {
                // A short burst standing in for the decaying tail (the pointer scope forbids
                // suspending delays, so the frames go out back-to-back).
                for (step in inertiaSteps(lastSentDy)) {
                    core.remoteScroll(pcId, 0f, step, fast = true)
                }
            }
            lastTapMs = 0L
        }
    }
}

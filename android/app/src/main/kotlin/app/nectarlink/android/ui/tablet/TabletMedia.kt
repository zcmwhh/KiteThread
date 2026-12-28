// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.nectarlink.android.core.Core
import app.nectarlink.android.core.CoreState
import app.nectarlink.android.ui.theme.LocalReducedMotion
import app.nectarlink.core.MediaAction
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Everything the tablet-mode media capsule shows about one PC's current player. */
data class TabletNowPlaying(
    val playerId: String,
    val title: String,
    val artist: String,
    val artwork: android.graphics.Bitmap?,
    val playing: Boolean,
    val positionMs: Long,
    val durationMs: Long,
    val canPrevious: Boolean,
    val canNext: Boolean,
    val canSeek: Boolean,
)

/** The PC's current player (playing one first), with a position that ticks on once a second. */
@Composable
fun rememberTabletNowPlaying(core: Core, pcId: String): TabletNowPlaying? {
    val all by core.pcMedia.all.collectAsStateWithLifecycle()
    val timelines by core.pcMedia.timelines.collectAsStateWithLifecycle()
    var tick by remember { mutableLongStateOf(0L) }
    LaunchedEffect(pcId) {
        while (true) {
            delay(1000L)
            tick++
        }
    }
    return remember(all, timelines, tick, pcId) {
        val players = all.filter { it.pc == pcId }
        val p = players.firstOrNull { it.player.playing } ?: players.firstOrNull()
        if (p == null) {
            null
        } else {
            val timeline = timelines["${p.pc}/${p.player.id}"]
            val now = android.os.SystemClock.elapsedRealtime()
            val position = timeline?.positionAt(now) ?: (p.player.position?.toLong() ?: 0L)
            val duration = timeline?.durationMs ?: (p.player.duration?.toLong() ?: 0L)
            val actions = p.player.actions
            TabletNowPlaying(
                playerId = p.player.id,
                title = p.player.title?.takeIf { it.isNotBlank() } ?: p.player.app,
                artist = p.player.artist.orEmpty(),
                artwork = p.artwork,
                playing = p.player.playing,
                positionMs = position,
                durationMs = duration,
                canPrevious = actions.isEmpty() || MediaAction.PREVIOUS in actions,
                canNext = actions.isEmpty() || MediaAction.NEXT in actions,
                canSeek = MediaAction.SEEK in actions,
            )
        }
    }
}

/**
 * PadTrack's "灵动岛" media capsule. Its width and corner radius animate between the compact and
 * expanded states (spring/tween, ~300 ms) and the two contents cross-fade, so the size change is a
 * real animation, not a hard swap. The caller owns [expanded], the target widths and visibility.
 */
@Composable
fun TabletMediaCapsule(
    now: TabletNowPlaying,
    pcId: String,
    core: Core,
    state: CoreState,
    expanded: Boolean,
    collapsedWidth: Dp,
    expandedWidth: Dp,
    onToggleExpanded: () -> Unit,
    onHint: (String) -> Unit,
    onActivity: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val reducedMotion = LocalReducedMotion.current
    val deck = state.device(pcId)?.deckState
    val volume = deck?.volume?.toInt() ?: 0
    val muted = deck?.muted ?: false

    val targetWidth = if (expanded) expandedWidth else collapsedWidth
    val width by animateDpAsState(
        targetValue = targetWidth,
        animationSpec = tween(if (reducedMotion) 0 else TabletMotion.CAPSULE_MS),
        label = "capsule_width",
    )
    val radius by animateDpAsState(
        targetValue = if (expanded) 30.dp else 23.dp,
        animationSpec = tween(if (reducedMotion) 0 else TabletMotion.CAPSULE_MS),
        label = "capsule_radius",
    )

    Surface(
        modifier = modifier
            .width(width)
            .animateContentSize(animationSpec = tween(if (reducedMotion) 0 else TabletMotion.CAPSULE_MS)),
        shape = RoundedCornerShape(radius),
        color = Color(0xFF14161B).copy(alpha = 0.9f),
        tonalElevation = 0.dp,
    ) {
        AnimatedContent(
            targetState = expanded,
            transitionSpec = {
                if (reducedMotion) {
                    EnterTransition.None togetherWith ExitTransition.None
                } else {
                    (fadeIn(tween(300)) + scaleIn(initialScale = 0.94f, animationSpec = tween(300))) togetherWith
                        (fadeOut(tween(160)) + scaleOut(targetScale = 0.96f, animationSpec = tween(160)))
                }
            },
            label = "capsule_content",
        ) { exp ->
            if (exp) {
                ExpandedBody(now, pcId, core, volume, muted, onHint, onActivity)
            } else {
                CollapsedBody(now, pcId, core, onActivity, onToggleExpanded)
            }
        }
    }
}

@Composable
private fun CollapsedBody(
    now: TabletNowPlaying,
    pcId: String,
    core: Core,
    onActivity: () -> Unit,
    onToggleExpanded: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onActivity(); onToggleExpanded() }
            .padding(horizontal = 10.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Cover(now.artwork, 30.dp)
        Text(
            text = now.title,
            style = MaterialTheme.typography.labelLarge,
            color = Color.White,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        MusicWave(now.playing)
        PlayPauseButton(
            playing = now.playing,
            onClick = {
                onActivity()
                core.pcMedia.command(pcId, now.playerId, if (now.playing) MediaAction.PAUSE else MediaAction.PLAY)
            },
        )
    }
}

@Composable
private fun ExpandedBody(
    now: TabletNowPlaying,
    pcId: String,
    core: Core,
    volume: Int,
    muted: Boolean,
    onHint: (String) -> Unit,
    onActivity: () -> Unit,
) {
    Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Cover(now.artwork, 52.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = now.title,
                    style = MaterialTheme.typography.titleMedium,
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (now.artist.isNotBlank()) {
                    Text(
                        text = now.artist,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = 0.65f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                ProgressBar(now, canSeek = now.canSeek, onHint = onHint) { ms ->
                    core.pcMedia.seek(pcId, now.playerId, ms)
                    onActivity()
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            TransportButton("⏮", enabled = now.canPrevious) {
                onActivity(); core.pcMedia.command(pcId, now.playerId, MediaAction.PREVIOUS)
            }
            Spacer(Modifier.width(16.dp))
            PlayPauseButton(now.playing, large = true) {
                onActivity()
                core.pcMedia.command(pcId, now.playerId, if (now.playing) MediaAction.PAUSE else MediaAction.PLAY)
            }
            Spacer(Modifier.width(16.dp))
            TransportButton("⏭", enabled = now.canNext) {
                onActivity(); core.pcMedia.command(pcId, now.playerId, MediaAction.NEXT)
            }
            Spacer(Modifier.width(8.dp))
            TransportButton("☰", enabled = true) { onHint("歌单浏览将在后续阶段加入") }
        }
        Spacer(Modifier.height(4.dp))
        VolumeRow(
            volume = volume,
            muted = muted,
            onVolume = { v -> onActivity(); core.setPcAudio(pcId, v, null) },
            onToggleMute = { onActivity(); core.setPcAudio(pcId, null, !muted) },
        )
        Spacer(Modifier.height(2.dp))
        Text(
            text = "点空白处收起",
            style = MaterialTheme.typography.labelSmall,
            color = Color.White.copy(alpha = 0.35f),
            fontSize = 9.sp,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
    }
}

@Composable
private fun Cover(bitmap: android.graphics.Bitmap?, size: Dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(8.dp))
            .background(Color.White.copy(alpha = 0.12f)),
        contentAlignment = Alignment.Center,
    ) {
        if (bitmap != null) {
            Image(
                bitmap = bitmap.asImageBitmap(),
                contentDescription = null,
                modifier = Modifier.size(size).clip(RoundedCornerShape(8.dp)),
            )
        } else {
            Text("♪", color = Color.White.copy(alpha = 0.6f), fontSize = (size.value * 0.4f).sp)
        }
    }
}

@Composable
private fun MusicWave(playing: Boolean) {
    val transition = rememberInfiniteTransition(label = "tablet_wave")
    val heights = listOf(0.45f, 0.9f, 0.6f).mapIndexed { index, base ->
        transition.animateFloat(
            initialValue = base,
            targetValue = (base * 0.35f).coerceAtLeast(0.2f),
            animationSpec = infiniteRepeatable(
                animation = tween(420 + index * 130),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar$index",
        )
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        heights.forEach { h ->
            val fraction = if (playing) h.value else 0.3f
            Box(
                modifier = Modifier
                    .width(2.5.dp)
                    .height((4f + fraction * 12f).dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(Color(0xFF6FE3A0).copy(alpha = if (playing) 0.9f else 0.4f)),
            )
        }
    }
}

@Composable
private fun PlayPauseButton(playing: Boolean, large: Boolean = false, onClick: () -> Unit) {
    val size = if (large) 44.dp else 28.dp
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(50))
            .background(Color.White.copy(alpha = 0.12f))
            .clickable { onClick() },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = if (playing) "⏸" else "▶",
            color = Color.White,
            fontSize = (if (large) 20 else 13).sp,
        )
    }
}

@Composable
private fun TransportButton(label: String, enabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = { if (enabled) onClick() }, enabled = enabled) {
        Text(
            text = label,
            color = if (enabled) Color.White.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.25f),
            fontSize = 16.sp,
        )
    }
}

@Composable
private fun ProgressBar(
    now: TabletNowPlaying,
    canSeek: Boolean,
    onHint: (String) -> Unit,
    onSeek: (Long) -> Unit,
) {
    var dragging by remember { mutableStateOf<Float?>(null) }
    val duration = now.durationMs.coerceAtLeast(0L)
    val position = dragging?.toLong() ?: now.positionMs
    Column(Modifier.fillMaxWidth()) {
        Slider(
            value = if (duration > 0L) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f,
            onValueChange = { if (canSeek && duration > 0L) dragging = it * duration },
            onValueChangeFinished = {
                val target = dragging
                dragging = null
                if (canSeek && target != null && target > 0f) onSeek(target.toLong())
                if (!canSeek) onHint("这个播放器不支持拖动进度")
            },
            enabled = canSeek && duration > 0L,
            modifier = Modifier.fillMaxWidth().height(24.dp),
        )
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(tabletFormatTime(position), color = Color.White.copy(alpha = 0.55f), fontSize = 10.sp)
            Text(tabletFormatTime(duration), color = Color.White.copy(alpha = 0.55f), fontSize = 10.sp)
        }
    }
}

@Composable
private fun VolumeRow(
    volume: Int,
    muted: Boolean,
    onVolume: (Int) -> Unit,
    onToggleMute: () -> Unit,
) {
    var dragging by remember { mutableFloatStateOf(Float.NaN) }
    val shown = if (!dragging.isNaN()) dragging else volume.toFloat()
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier
                .size(26.dp)
                .clip(RoundedCornerShape(50))
                .clickable { onToggleMute() },
            contentAlignment = Alignment.Center,
        ) {
            Text(text = if (muted) "🔇" else "🔊", fontSize = 13.sp)
        }
        Slider(
            value = shown.coerceIn(0f, 100f),
            onValueChange = { dragging = it },
            onValueChangeFinished = {
                val v = dragging
                dragging = Float.NaN
                if (!v.isNaN()) onVolume(v.roundToInt().coerceIn(0, 100))
            },
            valueRange = 0f..100f,
            modifier = Modifier.weight(1f).height(24.dp),
        )
        Text(
            text = if (muted) "静音" else "${shown.roundToInt()}%",
            color = Color.White.copy(alpha = 0.6f),
            fontSize = 10.sp,
            modifier = Modifier.width(38.dp),
        )
    }
}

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
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.nectarlink.android.R
import app.nectarlink.android.core.Core
import app.nectarlink.android.core.CoreState
import app.nectarlink.android.ui.icons.NectarIcons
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
 * PadTrack's "灵动岛" media capsule. Its width, corner radius and inner metrics animate between the
 * compact and expanded states (~300 ms) and the two contents cross-fade. All icons are NectarLink
 * vectors (never colour emoji). Tapping the capsule body toggles; the caller owns [expanded] and
 * the target widths. [metrics] adapts the capsule's size to the screen.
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
    metrics: TabletCapsuleMetrics,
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
        targetValue = if (expanded) metrics.expandedRadiusDp.dp else metrics.radiusDp.dp,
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
                ExpandedBody(now, pcId, core, volume, muted, metrics, onHint, onActivity, onToggleExpanded)
            } else {
                CollapsedBody(now, pcId, core, metrics, onActivity, onToggleExpanded)
            }
        }
    }
}

@Composable
private fun CollapsedBody(
    now: TabletNowPlaying,
    pcId: String,
    core: Core,
    metrics: TabletCapsuleMetrics,
    onActivity: () -> Unit,
    onToggleExpanded: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onActivity(); onToggleExpanded() }
            .padding(horizontal = metrics.padH.dp, vertical = metrics.padV.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (metrics.compact) 8.dp else 10.dp),
    ) {
        Cover(now.artwork, metrics.coverDp.dp)
        Text(
            text = now.title,
            style = MaterialTheme.typography.labelLarge,
            fontSize = metrics.titleSp.sp,
            color = Color.White,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        MusicWave(now.playing)
        PlayPauseButton(
            playing = now.playing,
            buttonDp = metrics.buttonDp.dp,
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
    metrics: TabletCapsuleMetrics,
    onHint: (String) -> Unit,
    onActivity: () -> Unit,
    onToggleExpanded: () -> Unit,
) {
    val playlistHint = stringResource(R.string.tablet_media_playlist_soon)
    val seekUnsupported = stringResource(R.string.tablet_media_seek_unsupported)
    Column(
        modifier = Modifier
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
            ) { onActivity(); onToggleExpanded() }
            .padding(horizontal = metrics.expandedPadDp.dp, vertical = metrics.expandedPadDp.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Cover(now.artwork, metrics.expandedCoverDp.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = now.title,
                    style = MaterialTheme.typography.titleMedium,
                    fontSize = (metrics.titleSp + 2f).sp,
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
                ProgressBar(
                    now = now,
                    canSeek = now.canSeek,
                    unsupportedMessage = seekUnsupported,
                    onHint = onHint,
                ) { ms ->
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
            TransportButton(
                icon = NectarIcons.SkipPrevious,
                label = stringResource(R.string.tablet_media_previous),
                enabled = now.canPrevious,
            ) { onActivity(); core.pcMedia.command(pcId, now.playerId, MediaAction.PREVIOUS) }
            Spacer(Modifier.width(if (metrics.compact) 12.dp else 16.dp))
            PlayPauseButton(now.playing, large = true, buttonDp = metrics.buttonDp.dp + 16.dp) {
                onActivity()
                core.pcMedia.command(pcId, now.playerId, if (now.playing) MediaAction.PAUSE else MediaAction.PLAY)
            }
            Spacer(Modifier.width(if (metrics.compact) 12.dp else 16.dp))
            TransportButton(
                icon = NectarIcons.SkipNext,
                label = stringResource(R.string.tablet_media_next),
                enabled = now.canNext,
            ) { onActivity(); core.pcMedia.command(pcId, now.playerId, MediaAction.NEXT) }
            Spacer(Modifier.width(8.dp))
            TransportButton(
                icon = NectarIcons.Music,
                label = stringResource(R.string.tablet_media_playlist),
                enabled = true,
            ) { onHint(playlistHint) }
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
            text = stringResource(R.string.tablet_media_collapse_hint),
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
            Icon(
                painter = painterResource(NectarIcons.Music),
                contentDescription = null,
                tint = Color.White.copy(alpha = 0.6f),
                modifier = Modifier.size(size * 0.5f),
            )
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
private fun PlayPauseButton(
    playing: Boolean,
    large: Boolean = false,
    buttonDp: Dp,
    onClick: () -> Unit,
) {
    val label = stringResource(if (playing) R.string.tablet_media_pause else R.string.tablet_media_play)
    Box(
        modifier = Modifier
            .size(buttonDp)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = 0.12f))
            .clickable { onClick() },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            painter = painterResource(if (playing) NectarIcons.Pause else NectarIcons.Play),
            contentDescription = label,
            tint = Color.White,
            modifier = Modifier.size(if (large) 22.dp else 15.dp),
        )
    }
}

@Composable
private fun TransportButton(
    icon: Int,
    label: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    IconButton(onClick = { if (enabled) onClick() }, enabled = enabled) {
        Icon(
            painter = painterResource(icon),
            contentDescription = label,
            tint = if (enabled) Color.White.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.25f),
            modifier = Modifier.size(20.dp),
        )
    }
}

@Composable
private fun ProgressBar(
    now: TabletNowPlaying,
    canSeek: Boolean,
    unsupportedMessage: String,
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
                if (!canSeek) onHint(unsupportedMessage)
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
    val muteLabel = stringResource(if (muted) R.string.tablet_media_unmute else R.string.tablet_media_mute)
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier
                .size(26.dp)
                .clip(CircleShape)
                .clickable { onToggleMute() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                painter = painterResource(if (muted) NectarIcons.SoundOff else NectarIcons.Speaker),
                contentDescription = muteLabel,
                tint = if (muted) Color(0xFFFFB044) else Color.White.copy(alpha = 0.8f),
                modifier = Modifier.size(18.dp),
            )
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
            text = if (muted) "—" else "${shown.roundToInt()}%",
            color = Color.White.copy(alpha = 0.6f),
            fontSize = 10.sp,
            modifier = Modifier.width(38.dp),
        )
    }
}

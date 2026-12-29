// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.desk

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.nectarlink.android.R
import app.nectarlink.android.media.PcMedia
import app.nectarlink.android.media.lyrics.LyricLine
import app.nectarlink.android.media.lyrics.LyricsDocument
import app.nectarlink.android.media.lyrics.LyricsRepository
import app.nectarlink.android.media.lyrics.lyricLineIndex
import app.nectarlink.android.media.lyrics.lyricPositionMs
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive

/**
 * The full-screen, blurred current-song cover behind the Desk clock's lyric
 * mode. PadTrack's cover scrim is mirrored here: the cover is saturated and
 * heavily blurred, then darkened so the lyrics stay readable.
 */
@Composable
internal fun DeskLyricBackdrop(
    visible: Boolean,
    artwork: Bitmap?,
    primary: Color,
    modifier: Modifier = Modifier,
) {
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(tween(700)),
        exit = fadeOut(tween(450)),
        modifier = modifier.fillMaxSize(),
    ) {
        Crossfade(targetState = artwork, animationSpec = tween(900), label = "deskLyricCover") { cover ->
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(
                                primary.copy(alpha = 0.20f).compositeOver(Color(0xFF111823)),
                                Color(0xFF05070A),
                            ),
                        ),
                    ),
            ) {
                if (cover != null) {
                    val matrix = remember { ColorMatrix().apply { setToSaturation(1.5f) } }
                    Image(
                        bitmap = cover.asImageBitmap(),
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        colorFilter = ColorFilter.colorMatrix(matrix),
                        modifier = Modifier
                            .fillMaxSize()
                            .graphicsLayer {
                                scaleX = 1.18f
                                scaleY = 1.18f
                            }
                            .blur(64.dp, androidx.compose.ui.draw.BlurredEdgeTreatment.Unbounded),
                    )
                }
                // The reference scrim: a soft top light and a dark bottom, enough
                // contrast for white lyrics without losing the cover's colour.
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(
                            Brush.verticalGradient(
                                0f to Color(0x7A0A0E16),
                                0.45f to Color(0xB80A0E16),
                                1f to Color(0xF0080B10),
                            ),
                        ),
                )
            }
        }
    }
}

/**
 * The lyric layer above the backdrop. It never consumes touches: the Desk
 * clock's page click still raises the tray and a horizontal swipe still turns
 * the pager.
 *
 * [visible] is set only while a PC is playing, the user's toggle is on, and
 * the clock is at rest. While hidden the text is absent; fetching is paused
 * and an in-flight result is kept by [LyricsRepository].
 */
@Composable
@OptIn(ExperimentalFoundationApi::class)
internal fun DeskLyricsOverlay(
    visible: Boolean,
    player: PcMedia.Player?,
    subtitle: String?,
    timeMinute: Long,
    timeSize: Dp,
    timeFace: DeskStyle.Face,
    h12: Boolean,
    showTranslation: Boolean,
    reduced: Boolean,
    modifier: Modifier = Modifier,
) {
    val look = LocalDeskLook.current
    val title = player?.player?.title?.trim().orEmpty()
    val artist = player?.player?.artist?.trim().orEmpty()
    val fallbackInfo = subtitle?.trim().orEmpty()
    val info = artist.ifBlank { fallbackInfo }

    var document by remember { mutableStateOf<LyricsDocument?>(null) }
    var loading by remember { mutableStateOf(false) }
    LaunchedEffect(visible, title, artist) {
        if (!visible || title.isBlank()) {
            loading = false
            return@LaunchedEffect
        }
        document = null
        loading = true
        while (isActive) {
            val loaded = LyricsRepository.load(title, artist)
            if (loaded != null) {
                document = loaded
                loading = false
                break
            }
            loading = false
            // The cache keeps this negative for two minutes; a silent retry
            // after it makes a temporary network failure heal by itself.
            delay(120_000L)
        }
    }

    val trackKey = listOf(player?.pc.orEmpty(), player?.player?.id.orEmpty(), title, artist).joinToString("|")
    // Start from the current playback position, not 0: lyrics can be entered
    // halfway through a song, and the first frame must already be at that line.
    val positionMs = remember(trackKey, visible) {
        mutableLongStateOf(currentLyricPosition(player, SystemClock.elapsedRealtime()))
    }
    val latestPlayer by rememberUpdatedState(player)
    LaunchedEffect(trackKey, visible) {
        if (!visible) return@LaunchedEffect
        while (isActive) {
            val current = latestPlayer ?: break
            positionMs.longValue = currentLyricPosition(current, SystemClock.elapsedRealtime())
            delay(80L)
        }
    }
    val activeIndex by remember(document, positionMs) {
        derivedStateOf { document?.let { lyricLineIndex(it.lines, positionMs.longValue) } ?: -1 }
    }

    var revealed by remember { mutableStateOf(false) }
    LaunchedEffect(visible, reduced) {
        if (!visible) {
            revealed = false
            return@LaunchedEffect
        }
        if (reduced) {
            revealed = true
        } else {
            // The clock shrinks first; the lyrics then rise in over it.
            delay(180L)
            revealed = true
        }
    }

    AnimatedVisibility(
        visible = visible && revealed,
        enter = if (reduced) {
            fadeIn(tween(120))
        } else {
            fadeIn(tween(650)) +
                slideInVertically(tween(700, easing = FastOutSlowInEasing)) { it / 14 } +
                scaleIn(tween(650, easing = FastOutSlowInEasing), initialScale = 0.97f)
        },
        exit = fadeOut(tween(if (reduced) 100 else 280)),
        modifier = modifier.fillMaxSize(),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .padding(start = 22.dp, end = 22.dp, top = 14.dp, bottom = 10.dp),
        ) {
            // PadTrack's header: song information on the left, only the time on
            // the right, both centred as one row. Each left line marquees inside
            // its own weight(1f) column so long text can never run under the time.
            Row(
                Modifier.fillMaxWidth(),
                // The user asked for the clock's top edge to sit flush with
                // the song title's top edge (not vertically centred).
                verticalAlignment = Alignment.Top,
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Column(
                    Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    HeaderMarquee(
                        text = title,
                        color = Color(0xFFF2F8FF),
                        style = TextStyle(
                            fontFamily = look.fonts.sans,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.SemiBold,
                        ),
                        reduced = reduced,
                    )
                    if (info.isNotBlank()) {
                        HeaderMarquee(
                            text = info,
                            color = Color(0xFFB9C7D8),
                            style = TextStyle(fontFamily = look.fonts.sans, fontSize = 13.sp),
                            reduced = reduced,
                        )
                    }
                    document?.credits?.take(2)?.takeIf { it.isNotEmpty() }?.let { credits ->
                        HeaderMarquee(
                            text = credits.joinToString("  ·  "),
                            color = Color(0xFF8FA2B4),
                            style = TextStyle(fontFamily = look.fonts.sans, fontSize = 12.sp),
                            reduced = reduced,
                        )
                    }
                }
                DeskTime(
                    minute = timeMinute,
                    size = timeSize,
                    face = timeFace,
                    h12 = h12,
                    seconds = false,
                    stacked = false,
                    night = false,
                )
            }
            Box(
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .padding(top = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                val lines = document?.lines
                if (lines.isNullOrEmpty()) {
                    Text(
                        text = stringResource(if (loading) R.string.desk_lyrics_loading else R.string.desk_lyrics_empty),
                        color = Color(0xFFC7D3E2).copy(alpha = 0.74f),
                        style = TextStyle(
                            fontFamily = look.fonts.sans,
                            fontSize = 15.sp,
                            textAlign = TextAlign.Center,
                        ),
                    )
                } else {
                    DeskLyricLines(
                        lines = lines,
                        activeIndex = activeIndex,
                        intro = lyricIntroProgress(
                            lines = lines,
                            positionMs = positionMs.longValue,
                            durationMs = player?.player?.duration?.toLong(),
                        ),
                        showTranslation = showTranslation,
                        reduced = reduced,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
        }
    }
}

/** How far the song is through its intro, up to the first lyric timestamp. */
internal data class LyricIntroProgress(
    val endMs: Long,
    val positionMs: Long,
) {
    val remainingMs: Long get() = (endMs - positionMs).coerceAtLeast(0L)
    val fraction: Float
        get() = if (endMs <= 0L) 0f else (positionMs.toDouble() / endMs.toDouble()).toFloat().coerceIn(0f, 1f)
}

/**
 * The intro progress while the current position is before the first lyric.
 * No lyrics, a first line at/after the current position, or missing/zero
 * duration and an invalid position mean there is nothing to show.
 */
internal fun lyricIntroProgress(
    lines: List<LyricLine>,
    positionMs: Long,
    durationMs: Long? = null,
): LyricIntroProgress? {
    val first = lines.firstOrNull() ?: return null
    if (positionMs < 0L) return null
    if (durationMs != null && (durationMs <= 0L || positionMs > durationMs || first.timeMs > durationMs)) return null
    if (first.timeMs <= 0L || positionMs >= first.timeMs) return null
    return LyricIntroProgress(endMs = first.timeMs, positionMs = positionMs)
}

/** How many small dots stand for the intro; each one disappears over its share of the intro. */
internal const val INTRO_DOT_COUNT = 6
/** Shared by the lyric lines and the intro dots so a dot is exactly one character tall. */
internal val LYRIC_FONT_SIZE = 19.sp
/**
 * Mean-area compromise between the first 9dp dots and the 19sp "same as
 * lyrics" dots: sqrt((19² + 9²) / 2) ≈ 14.87 (evaluated at fontScale 1).
 */
internal val LYRIC_INTRO_DOT_SIZE = 14.87.sp
/** The intro row keeps this height after the dots leave, so centering never jumps. */
private val INTRO_ROW_HEIGHT = 56.dp
internal const val INTRO_ENTRANCE_MS = 260
internal const val INTRO_FADE_OUT_MS = 520
internal const val INTRO_EXIT_SCALE = 0.78f

/**
 * Visibility of dot [index] at [fraction] through the intro (0..1). The dots
 * start full and disappear one by one from right to left as the intro
 * advances (rightmost first), each fading/shrinking smoothly across its turn.
 */
internal fun introDotVisibility(fraction: Float, index: Int, count: Int = INTRO_DOT_COUNT): Float {
    if (count <= 0 || index !in 0 until count) return 0f
    val scaled = fraction.coerceIn(0f, 1f) * count
    val slot = count - 1 - index
    return when {
        scaled <= slot -> 1f
        scaled >= slot + 1 -> 0f
        else -> (slot + 1 - scaled).coerceIn(0f, 1f)
    }
}

/** The current position for [player], using its last snapshot plus elapsed play time. */
internal fun currentLyricPosition(player: PcMedia.Player?, nowElapsedMs: Long): Long {
    if (player == null) return 0L
    return lyricPositionMs(
        basePositionMs = (player.player.position ?: 0UL).toLong(),
        durationMs = player.player.duration?.toLong(),
        playing = player.player.playing,
        atElapsedMs = player.atElapsedMs,
        nowElapsedMs = nowElapsedMs,
    )
}

/** A single-line header label that scrolls horizontally only while it overflows. */
@Composable
@OptIn(ExperimentalFoundationApi::class)
private fun HeaderMarquee(
    text: String,
    color: Color,
    style: TextStyle,
    reduced: Boolean,
) {
    val marquee = if (reduced) {
        Modifier
    } else {
        Modifier.basicMarquee(
            iterations = Int.MAX_VALUE,
            initialDelayMillis = 1600,
            velocity = 28.dp,
        )
    }
    Text(
        text = text,
        color = color,
        style = style,
        maxLines = 1,
        softWrap = false,
        overflow = if (reduced) TextOverflow.Ellipsis else TextOverflow.Clip,
        modifier = Modifier
            .fillMaxWidth()
            .clipToBounds()
            .then(marquee),
    )
}

@Composable
private fun DeskLyricLines(
    lines: List<LyricLine>,
    activeIndex: Int,
    intro: LyricIntroProgress?,
    showTranslation: Boolean,
    reduced: Boolean,
    modifier: Modifier = Modifier,
) {
    val listState = rememberLazyListState()
    val heights = remember(lines) { mutableStateMapOf<Int, Int>() }
    // Item 0 and lines.last + 2 are spacers so the first and last lines can
    // still be centered, exactly like PadTrack's real-height offsetTop trick.
    // Item 1 is the intro progress, kept at zero height after the first line.
    val lyricBase = 2

    LaunchedEffect(lines, listState) {
        snapshotFlow {
            listState.layoutInfo.visibleItemsInfo.map { it.index to it.size }.toMap()
        }.collect { seen ->
            for ((index, height) in seen) heights[index] = height
        }
    }

    BoxWithConstraints(modifier) {
        val halfViewport: Dp = maxHeight / 2
        val viewportKey = maxHeight
        val introShown = intro != null
        val targetItem = if (introShown) 1 else activeIndex.coerceAtLeast(0).coerceAtMost(lines.lastIndex) + lyricBase
        LaunchedEffect(lines, activeIndex, introShown, showTranslation, reduced, viewportKey, listState) {
            val viewport = snapshotFlow {
                val info = listState.layoutInfo
                info.viewportEndOffset - info.viewportStartOffset
            }.first { it > 0 }
            val center = run {
                val info = listState.layoutInfo
                (info.viewportStartOffset + info.viewportEndOffset) / 2f
            }
            var current = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.index == targetItem }
            if (current == null) {
                // A seek can jump far outside the composed window. Put the
                // target in view first; the measured pass below centers it.
                val estimate = heights[targetItem] ?: (viewport / 5).coerceAtLeast(1)
                listState.scrollToItem(targetItem, scrollOffset = -((viewport - estimate) / 2))
                withFrameNanos { }
                current = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.index == targetItem }
            }
            val target = current ?: return@LaunchedEffect
            val delta = target.offset - (center - target.size / 2f)
            if (abs(delta) >= 0.5f) {
                if (reduced) {
                    listState.scrollBy(delta)
                } else {
                    listState.animateScrollBy(
                        value = delta,
                        animationSpec = tween(800, easing = FastOutSlowInEasing),
                    )
                }
            }
        }

        LazyColumn(
            state = listState,
            userScrollEnabled = false,
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    // 16% fade at both ends, like PadTrack's mask-image.
                    drawRect(
                        brush = Brush.verticalGradient(
                            0f to Color.Transparent,
                            0.16f to Color.Black,
                            0.84f to Color.Black,
                            1f to Color.Transparent,
                        ),
                        blendMode = BlendMode.DstIn,
                    )
                },
        ) {
            item(key = "desk-lyrics-top") { Spacer(Modifier.height(halfViewport)) }
            item(key = "desk-lyrics-intro") {
                // Keep the last dots on screen through their fade-out after the
                // intro ends, and always reserve the same row height. Removing
                // the item on the first lyric used to collapse the list and made
                // the handoff jump; now the dots shrink/fade while the first
                // lyric scrolls up and lights up over its usual 550ms emphasis.
                var lastIntro by remember(lines) { mutableStateOf(intro) }
                LaunchedEffect(intro) { if (intro != null) lastIntro = intro }
                val fadeMs = if (reduced) 0 else INTRO_FADE_OUT_MS
                val enterMs = if (reduced) 0 else INTRO_ENTRANCE_MS
                val introAlpha by animateFloatAsState(
                    targetValue = if (intro != null) 1f else 0f,
                    animationSpec = tween(if (intro != null) enterMs else fadeMs, easing = FastOutSlowInEasing),
                    label = "deskIntroHandoffAlpha",
                )
                val introScale by animateFloatAsState(
                    targetValue = if (intro != null) 1f else INTRO_EXIT_SCALE,
                    animationSpec = tween(if (intro != null) enterMs else fadeMs, easing = FastOutSlowInEasing),
                    label = "deskIntroHandoffScale",
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(INTRO_ROW_HEIGHT)
                        .onSizeChanged { height -> heights[1] = height.height },
                    contentAlignment = Alignment.Center,
                ) {
                    lastIntro?.let { shown ->
                        key(lines) {
                            LyricIntroIndicator(
                                intro = shown,
                                reduced = reduced,
                                modifier = Modifier.graphicsLayer {
                                    alpha = introAlpha
                                    scaleX = introScale
                                    scaleY = introScale
                                },
                            )
                        }
                    }
                }
            }
            itemsIndexed(lines, key = { index, _ -> "desk-lyric-$index" }) { index, line ->
                LyricLineText(
                    text = line.text,
                    translation = line.translation,
                    showTranslation = showTranslation,
                    active = index == activeIndex,
                    reduced = reduced,
                    modifier = Modifier.onSizeChanged { height -> heights[index + lyricBase] = height.height },
                )
            }
            item(key = "desk-lyrics-bottom") { Spacer(Modifier.height(halfViewport)) }
        }
    }
}

@Composable
private fun LyricIntroIndicator(
    intro: LyricIntroProgress,
    reduced: Boolean,
    modifier: Modifier = Modifier,
) {
    val dotSize = with(LocalDensity.current) { LYRIC_INTRO_DOT_SIZE.toDp() }
    val fraction by animateFloatAsState(
        targetValue = intro.fraction,
        animationSpec = tween(if (reduced) 0 else 160, easing = LinearEasing),
        label = "deskIntroProgress",
    )
    Row(
        modifier = modifier.fillMaxWidth().padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(9.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        for (index in 0 until INTRO_DOT_COUNT) {
            val visibility = introDotVisibility(fraction, index)
            Box(
                modifier = Modifier
                    .size(dotSize)
                    .graphicsLayer {
                        alpha = 0.92f * visibility
                        scaleX = 0.55f + 0.45f * visibility
                        scaleY = 0.55f + 0.45f * visibility
                    }
                    .background(Color(0xFFEAF3FF), CircleShape),
            )
        }
    }
}

@Composable
private fun LyricLineText(
    text: String,
    translation: String?,
    showTranslation: Boolean,
    active: Boolean,
    reduced: Boolean,
    modifier: Modifier = Modifier,
) {
    val look = LocalDeskLook.current
    val duration = if (reduced) 120 else 550
    val emphasis by animateFloatAsState(
        targetValue = if (active) 1f else 0f,
        animationSpec = tween(duration),
        label = "deskLyricLineEmphasis",
    )
    val blur by animateDpAsState(
        targetValue = if (active) 0.dp else 0.8.dp,
        animationSpec = tween(duration),
        label = "deskLyricLineBlur",
    )
    val color = lerp(Color(0xFF8FA3B8), Color(0xFFF2F8FF), emphasis)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 8.dp, vertical = 9.dp)
            .graphicsLayer {
                scaleX = 0.96f + 0.06f * emphasis
                scaleY = 0.96f + 0.06f * emphasis
                transformOrigin = TransformOrigin(0.5f, 0.5f)
            }
            .alpha(0.55f + 0.45f * emphasis)
            .blur(blur, androidx.compose.ui.draw.BlurredEdgeTreatment.Unbounded),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = text,
            textAlign = TextAlign.Center,
            style = TextStyle(
                fontFamily = look.fonts.sans,
                fontSize = LYRIC_FONT_SIZE,
                lineHeight = 31.sp,
                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                color = color,
                shadow = if (active) {
                    Shadow(color = Color(0x8096C8FF), offset = androidx.compose.ui.geometry.Offset.Zero, blurRadius = 22f)
                } else {
                    null
                },
            ),
            modifier = Modifier.fillMaxWidth(),
        )
        if (showTranslation && !translation.isNullOrBlank()) {
            Text(
                text = translation,
                textAlign = TextAlign.Center,
                style = TextStyle(
                    fontFamily = look.fonts.sans,
                    fontSize = 13.sp,
                    lineHeight = 21.sp,
                    fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                    color = lerp(Color(0xFF8FA3B8), Color(0xFFD6E8FA), emphasis),
                ),
                modifier = Modifier.fillMaxWidth().padding(top = 2.dp),
            )
        }
    }
}

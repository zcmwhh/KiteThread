// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.nectarlink.android.media.lyrics.LyricsDocument
import app.nectarlink.android.media.lyrics.LyricsRepository
import app.nectarlink.android.media.lyrics.lyricLineIndex
import app.nectarlink.android.ui.theme.LocalReducedMotion

/**
 * Loads the song's lyric through the shared repository (cached; no network when it already has
 * it) and reports loading so the UI can stay quiet until the first line is ready. Reuses
 * `Lyrics.kt` read-only; only the stable API (`lyricLineIndex`, `LyricsDocument.lines`,
 * `LyricLine.text`, `credits`) is touched.
 */
@Composable
fun rememberTabletLyricsDocument(title: String, artist: String): LyricsDocument? {
    var document by remember(title, artist) { mutableStateOf<LyricsDocument?>(null) }
    LaunchedEffect(title, artist) {
        document = if (title.isBlank()) {
            null
        } else {
            runCatching { LyricsRepository.load(title, artist) }.getOrNull()
        }
    }
    return document
}

/**
 * PadTrack's blurred full-screen cover behind everything. [enabled] is the setting; without
 * artwork it draws nothing.
 */
@Composable
fun TabletCoverBackground(artwork: android.graphics.Bitmap?, enabled: Boolean, modifier: Modifier = Modifier) {
    if (!enabled || artwork == null) return
    Box(modifier.fillMaxSize()) {
        Image(
            bitmap = artwork.asImageBitmap(),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize().blur(32.dp),
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(
                            Color.Black.copy(alpha = 0.3f),
                            Color.Black.copy(alpha = 0.55f),
                            Color.Black.copy(alpha = 0.78f),
                        ),
                    ),
                ),
        )
    }
}

/** The grey "作词：… · 作曲：…" line above the scrolling lyrics; hidden when there is none. */
@Composable
fun TabletLyricCredits(credits: List<String>, modifier: Modifier = Modifier) {
    if (credits.isEmpty()) return
    Text(
        text = credits.joinToString("  ·  "),
        color = Color(0xFF8FA2B4).copy(alpha = 0.78f),
        fontSize = 12.5.sp,
        lineHeight = 20.sp,
        maxLines = 1,
        textAlign = TextAlign.Center,
        modifier = modifier,
    )
}

/**
 * PadTrack's scrolling lyrics list: the active line is bright and slightly larger, the others
 * blur and fade toward the edges. It fades top/bottom with a mask and slides with the song.
 */
@Composable
fun TabletLyricsCanvas(
    document: LyricsDocument?,
    positionMs: Long,
    offsetSeconds: Float,
    centered: Boolean,
    modifier: Modifier = Modifier,
) {
    val lines = document?.lines.orEmpty()
    if (lines.isEmpty()) return
    val effective = positionMs + (offsetSeconds * 1000f).toLong()
    val current = lyricLineIndex(lines, effective)
    val listState = rememberLazyListState()
    LaunchedEffect(current, lines.size) {
        val target = if (current >= 0) current else 0
        if (listState.firstVisibleItemIndex != target) {
            runCatching { listState.animateScrollToItem(target) }
        }
    }
    BoxWithConstraints(
        modifier = modifier.fillMaxSize(),
    ) {
        val edge = maxHeight * 0.4f
        LazyColumn(
            state = listState,
            contentPadding = PaddingValues(top = edge, bottom = edge),
            horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start,
            modifier = Modifier.fillMaxSize(),
        ) {
            itemsIndexed(lines) { index, line ->
                val currentIndex = if (current >= 0) current else 0
                val distance = kotlin.math.abs(index - currentIndex)
                AnimatedLyricLine(
                    text = line.text,
                    isCurrent = index == current,
                    distance = distance,
                    centered = centered,
                )
            }
        }
    }
}

/**
 * One lyric line with PadTrack's transitions: the active line grows, brightens and glows while
 * the others blur and dim, all animated over ~550 ms so a line change slides rather than snaps.
 */
@Composable
private fun AnimatedLyricLine(
    text: String,
    isCurrent: Boolean,
    distance: Int,
    centered: Boolean,
) {
    val reducedMotion = LocalReducedMotion.current
    val targetAlpha = when {
        isCurrent -> 1f
        distance == 1 -> 0.55f
        distance == 2 -> 0.32f
        else -> 0.16f
    }
    val alpha by animateFloatAsState(
        targetValue = targetAlpha,
        animationSpec = tween(if (reducedMotion) 0 else 550),
        label = "lyric_alpha",
    )
    val scale by animateFloatAsState(
        targetValue = if (isCurrent) 1.02f else 0.97f,
        animationSpec = if (reducedMotion) snap() else spring(dampingRatio = 0.7f, stiffness = 400f),
        label = "lyric_scale",
    )
    val blur by animateDpAsState(
        targetValue = if (isCurrent) 0.dp else 1.2.dp,
        animationSpec = tween(if (reducedMotion) 0 else 550),
        label = "lyric_blur",
    )
    Text(
        text = text,
        color = Color(0xFFF2F8FF).copy(alpha = alpha),
        fontSize = if (isCurrent) 17.sp else 16.sp,
        fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
        lineHeight = if (isCurrent) 26.sp else 24.sp,
        textAlign = if (centered) TextAlign.Center else TextAlign.Start,
        style = TextStyle(
            shadow = if (isCurrent) Shadow(color = Color(0x66A0C8FF), blurRadius = 22f) else null,
        ),
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = if (isCurrent) 4.dp else 2.dp)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .blur(blur),
    )
}

// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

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
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.nectarlink.android.media.lyrics.LyricsDocument
import app.nectarlink.android.media.lyrics.LyricsRepository
import app.nectarlink.android.media.lyrics.lyricLineIndex

/**
 * The blurred cover art behind the whole tablet-mode screen, PadTrack's full-screen "模糊封面".
 * [enabled] is the setting; without artwork it draws nothing.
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
                            Color.Black.copy(alpha = 0.55f),
                            Color.Black.copy(alpha = 0.72f),
                            Color.Black.copy(alpha = 0.9f),
                        ),
                    ),
                ),
        )
    }
}

/**
 * PadTrack's scrolling lyrics: the current line glows in the middle, the others dim toward the
 * edges, and it slides along with the music. Falls back quietly (draws nothing) while there is no
 * lyric, so a song without words never looks broken. Reuses the shared [LyricsRepository]; not
 * modified here. [offsetSeconds] is the manual sync nudge from settings.
 */
@Composable
fun TabletLyrics(
    title: String,
    artist: String,
    positionMs: Long,
    playing: Boolean,
    offsetSeconds: Float,
    centered: Boolean,
    modifier: Modifier = Modifier,
) {
    var document by remember(title, artist) { mutableStateOf<LyricsDocument?>(null) }
    var loading by remember(title, artist) { mutableStateOf(true) }
    LaunchedEffect(title, artist) {
        loading = true
        document = if (title.isBlank()) {
            null
        } else {
            runCatching { LyricsRepository.load(title, artist) }.getOrNull()
        }
        loading = false
    }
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
    BoxWithConstraints(modifier.fillMaxSize()) {
        val edge = maxHeight * 0.42f
        LazyColumn(
            state = listState,
            contentPadding = PaddingValues(top = edge, bottom = edge),
            horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start,
            modifier = Modifier.fillMaxSize().padding(horizontal = 24.dp),
        ) {
            itemsIndexed(lines) { index, line ->
                val distance = kotlin.math.abs(index - (if (current >= 0) current else 0))
                val isCurrent = index == current
                Text(
                    text = line.text,
                    color = Color.White.copy(alpha = when {
                        isCurrent -> 0.98f
                        distance == 1 -> 0.45f
                        distance == 2 -> 0.28f
                        else -> 0.14f
                    }),
                    fontSize = if (isCurrent) 22.sp else 16.sp,
                    fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                    textAlign = if (centered) TextAlign.Center else TextAlign.Start,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = if (isCurrent) 10.dp else 6.dp),
                )
            }
        }
        if (loading) {
            // Nothing yet; the previous song's lyrics are already gone.
        }
    }
}

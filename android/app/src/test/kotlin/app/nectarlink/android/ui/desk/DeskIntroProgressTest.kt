// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.desk

import app.nectarlink.android.media.lyrics.LyricLine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class DeskIntroProgressTest {
    private val lines = listOf(
        LyricLine(timeMs = 12_000, text = "First line"),
        LyricLine(timeMs = 20_000, text = "Second line"),
    )

    @Test
    fun introRunsFromZeroToTheFirstLyric() {
        val start = lyricIntroProgress(lines, positionMs = 0, durationMs = 180_000)
        assertNotNull(start)
        assertEquals(12_000, start!!.endMs)
        assertEquals(0f, start.fraction, 0.0001f)
        assertEquals(12_000, start.remainingMs)

        val middle = lyricIntroProgress(lines, positionMs = 6_000, durationMs = 180_000)!!
        assertEquals(0.5f, middle.fraction, 0.0001f)
        assertEquals(6_000, middle.remainingMs)

        val end = lyricIntroProgress(lines, positionMs = 11_999, durationMs = 180_000)!!
        assertEquals(1, end.remainingMs)
    }

    @Test
    fun introDisappearsAtTheFirstLineOrLater() {
        assertNull(lyricIntroProgress(lines, positionMs = 12_000, durationMs = 180_000))
        assertNull(lyricIntroProgress(lines, positionMs = 30_000, durationMs = 180_000))
    }

    @Test
    fun noLyricsOrAZeroFirstStampHasNoIntro() {
        assertNull(lyricIntroProgress(emptyList(), positionMs = 0, durationMs = 180_000))
        val startsAtZero = listOf(LyricLine(timeMs = 0, text = "Already singing"))
        assertNull(lyricIntroProgress(startsAtZero, positionMs = 0, durationMs = 180_000))
        assertNull(lyricIntroProgress(startsAtZero, positionMs = 1_000, durationMs = 180_000))
    }

    @Test
    fun invalidPositionOrDurationIsNotTreatedAsAnIntro() {
        assertNull(lyricIntroProgress(lines, positionMs = -1, durationMs = 180_000))
        assertNull(lyricIntroProgress(lines, positionMs = 181_000, durationMs = 180_000))
        assertNull(lyricIntroProgress(lines, positionMs = 0, durationMs = 0))
        assertNull(lyricIntroProgress(lines, positionMs = 0, durationMs = -1))
        val beyondSong = listOf(LyricLine(timeMs = 200_000, text = "Not this song"))
        assertNull(lyricIntroProgress(beyondSong, positionMs = 0, durationMs = 180_000))
    }

    @Test
    fun aPlayerWithoutADurationStillShowsTheKnownIntro() {
        val p = lyricIntroProgress(lines, positionMs = 3_000)
        assertNotNull(p)
        assertEquals(0.25f, p!!.fraction, 0.0001f)
        // Paused positions are just another absolute position.
        assertEquals(p, lyricIntroProgress(lines, positionMs = 3_000, durationMs = null))
    }

    @Test
    fun countdownRoundsUpAndIsStableForLongDurations() {
        assertEquals("0:01", introCountdown(1))
        assertEquals("0:01", introCountdown(1_000))
        assertEquals("0:02", introCountdown(1_001))
        assertEquals("0:12", introCountdown(11_001))
        assertEquals("1:05", introCountdown(65_000))
        assertEquals("0:00", introCountdown(0))
        assertEquals("0:00", introCountdown(-100))
    }
}

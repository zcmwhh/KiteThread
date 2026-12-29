// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.desk

import app.nectarlink.android.media.lyrics.LyricLine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
    fun introDotsStartFullAndDisappearFromRightToLeft() {
        val atStart = (0 until INTRO_DOT_COUNT).map { introDotVisibility(0f, it) }
        assertEquals(List(INTRO_DOT_COUNT) { 1f }, atStart)

        // 0.25 of the intro: rightmost dot is gone, its left neighbour is half way.
        val quarter = (0 until INTRO_DOT_COUNT).map { introDotVisibility(0.25f, it) }
        assertEquals(listOf(1f, 1f, 1f, 1f, 0.5f, 0f), quarter)

        // Halfway: only the three left dots remain.
        val half = (0 until INTRO_DOT_COUNT).map { introDotVisibility(0.5f, it) }
        assertEquals(listOf(1f, 1f, 1f, 0f, 0f, 0f), half)

        assertTrue((0 until INTRO_DOT_COUNT).all { introDotVisibility(1f, it) == 0f })
        // Fraction is clamped; an earlier/later position cannot un-hide a dot.
        assertTrue((0 until INTRO_DOT_COUNT).all { introDotVisibility(-0.5f, it) == 1f })
        assertTrue((0 until INTRO_DOT_COUNT).all { introDotVisibility(2f, it) == 0f })
        assertEquals(0f, introDotVisibility(0.1f, -1), 0f)
        assertEquals(0f, introDotVisibility(0.1f, INTRO_DOT_COUNT), 0f)
        assertEquals(0f, introDotVisibility(0.1f, 0, count = 0), 0f)
    }

    @Test
    fun introHandoffUsesAGentleFadeAndScroll() {
        assertTrue(INTRO_ENTRANCE_MS in 180..320)
        assertTrue(INTRO_FADE_OUT_MS in 400..600)
        assertTrue(INTRO_EXIT_SCALE in 0.7f..0.9f)
    }

    @Test
    fun introDotSizeIsTheMeanAreaOfTheFirstAndPreviousSizes() {
        // Diameter of equal area between the first 9dp and previous 19sp dots.
        val expected = kotlin.math.sqrt((19f * 19f + 9f * 9f) / 2f)
        assertEquals(expected, LYRIC_INTRO_DOT_SIZE.value, 0.02f)
        assertEquals(19f, LYRIC_FONT_SIZE.value, 0f)
    }
}

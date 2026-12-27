// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.media.lyrics

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The pure lyric rules behind the Desk clock's scrolling lyrics. */
class LrcTest {
    @Test
    fun parsesTimestampsFractionsCreditsAndRepeatedTimestamps() {
        val lrc = """
            [ti:Song]
            [ar:Artist]
            [00:01.50]First line
            [00:03]Second
            [00:04.123][00:05.20]Repeated
            [00:06.00]作词: 某人
            [00:07.00]作曲：某人
            [00:08.00]
            [00:09.5]Last
        """.trimIndent()
        val doc = Lrc.parse(lrc)
        assertEquals(listOf(1500L, 3000L, 4123L, 5200L, 9500L), doc.lines.map { it.timeMs })
        assertEquals("Repeated", doc.lines[2].text)
        assertEquals("Last", doc.lines.last().text)
        assertEquals(listOf("作词: 某人", "作曲：某人"), doc.credits)
    }

    @Test
    fun sortsTimestampedLinesAndCapsKaraokeFiles() {
        val text = buildString {
            for (i in 1..450) {
                val seconds = 450 - i
                append(String.format(Locale.US, "[%02d:%02d.00]line %d\n", seconds / 60, seconds % 60, i))
            }
        }
        val doc = Lrc.parse(text)
        assertEquals(400, doc.lines.size)
        assertEquals(doc.lines.map { it.timeMs }.sorted(), doc.lines.map { it.timeMs })
        assertEquals("line 450", doc.lines.first().text)
        assertEquals("line 51", doc.lines.last().text)
    }

    @Test
    fun emptyOrInvalidLyricsAreEmptyDocuments() {
        val doc = Lrc.parse("[ti:No timestamp]\n[00:xx]bad\njust words\n[00:01.00]   ")
        assertEquals(0, doc.lines.size)
        assertEquals(0, doc.credits.size)
    }

    @Test
    fun picksTheLastLineAtOrBeforeThePosition() {
        val lines = listOf(
            LyricLine(1_000L, "one"),
            LyricLine(2_500L, "two"),
            LyricLine(3_000L, "three"),
        )
        assertEquals(-1, lyricLineIndex(lines, 0L))
        assertEquals(-1, lyricLineIndex(lines, 999L))
        assertEquals(0, lyricLineIndex(lines, 1_000L))
        assertEquals(0, lyricLineIndex(lines, 2_499L))
        assertEquals(1, lyricLineIndex(lines, 2_500L))
        assertEquals(2, lyricLineIndex(lines, 99_000L))
        assertEquals(-1, lyricLineIndex(emptyList(), 1_000L))
    }

    @Test
    fun playbackPositionMovesOnlyWhilePlayingAndStaysInsideTheSong() {
        assertEquals(12_500L, lyricPositionMs(10_000L, 60_000L, true, 1_000L, 3_500L))
        assertEquals(10_000L, lyricPositionMs(10_000L, 60_000L, false, 1_000L, 9_500L))
        assertEquals(10_000L, lyricPositionMs(10_000L, 60_000L, true, 2_000L, 1_000L))
        assertEquals(60_000L, lyricPositionMs(59_000L, 60_000L, true, 0L, 5_000L))
        assertEquals(0L, lyricPositionMs(-10_000L, 60_000L, false, 0L, 0L))
        assertEquals(5_000L, lyricPositionMs(5_000L, null, true, 100L, 100L))
        assertNull(lyricPositionMs(0L, 60_000L, true, 0L, 0L).takeIf { it < 0L })
    }

    @Test
    fun translationLinesMergeByTimeAndMissingTranslationsStayBlank() {
        val original = LyricsDocument(
            listOf(
                LyricLine(1_000L, "one"),
                LyricLine(2_000L, "two"),
                LyricLine(3_000L, "three"),
            ),
            credits = listOf("作词: someone"),
        )
        val translations = "[00:01.20]一\n[00:02.00]二\n[00:03.05]三"
        val merged = withTranslations(original, translations)
        assertEquals("一", merged.lines[0].translation)
        assertEquals("二", merged.lines[1].translation)
        assertEquals("三", merged.lines[2].translation)
        assertEquals(original.credits, merged.credits)

        val partial = withTranslations(original, "[00:02.00]二")
        assertNull(partial.lines[0].translation)
        assertEquals("二", partial.lines[1].translation)
        assertNull(partial.lines[2].translation)
        assertEquals(original, withTranslations(original, ""))
    }
}

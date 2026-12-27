// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.media.lyrics

import java.io.IOException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** Caching and no-lyrics fallback, without touching the network. */
class LyricsCacheTest {
    private val document = LyricsDocument(listOf(LyricLine(1_000L, "hello")))

    @Test
    fun aFoundSongIsCachedByNormalizedTitleAndArtist() = runBlocking {
        var calls = 0
        val cache = LyricsCache(
            fetch = { _, _ ->
                calls++
                document
            },
            clockMs = { 1_000L },
        )
        assertSame(document, cache.load("Song", "Artist"))
        assertSame(document, cache.load("  song ", " ARTIST "))
        assertEquals(1, calls)
        assertNotEquals(LyricsCache.key("Song", "Artist"), LyricsCache.key("Song", "Other"))
        assertSame(document, cache.load("Song", "Other"))
        assertEquals(2, calls)
    }

    @Test
    fun positiveEntriesExpireAfterSixHours() = runBlocking {
        var now = 0L
        var calls = 0
        val cache = LyricsCache(
            fetch = { _, _ ->
                calls++
                document
            },
            clockMs = { now },
        )
        cache.load("Song", "Artist")
        now = 6 * 60 * 60 * 1000L - 1L
        cache.load("Song", "Artist")
        assertEquals(1, calls)
        now += 1L
        cache.load("Song", "Artist")
        assertEquals(2, calls)
    }

    @Test
    fun noLyricIsCachedBrieflyThenRetried() = runBlocking {
        var now = 0L
        var calls = 0
        val cache = LyricsCache(
            fetch = { _, _ ->
                calls++
                null
            },
            clockMs = { now },
        )
        assertNull(cache.load("Song", "Artist"))
        assertNull(cache.load("Song", "Artist"))
        assertEquals(1, calls)
        now = 119_999L
        assertNull(cache.load("Song", "Artist"))
        assertEquals(1, calls)
        now = 120_000L
        assertNull(cache.load("Song", "Artist"))
        assertEquals(2, calls)
    }

    @Test
    fun aFetchFailureBecomesNoLyricsInsteadOfCrashing() = runBlocking {
        val cache = LyricsCache(
            fetch = { _, _ -> throw IOException("offline") },
            clockMs = { 0L },
        )
        assertNull(cache.load("Song", "Artist"))
        assertEquals("", LyricsCache.key("   ", "Artist"))
        assertNull(cache.load("   ", "Artist"))
    }

    @Test
    fun songMatchingPrefersTheRightArtistOverACoverOnTop() {
        val json = """
            {"result":{"songs":[
              {"id":1,"name":"晴天 (原唱 周杰伦)","artists":[{"name":"RyaVocal"}]},
              {"id":2,"name":"晴天","artists":[{"name":"周杰伦"}]}
            ]}}
        """.trimIndent()
        assertEquals(2L, bestSongId(json, "晴天", "周杰伦"))
        assertEquals(1L, bestSongId(json, "晴天", "RyaVocal"))
        assertEquals(0L, bestSongId("{}", "晴天", "周杰伦"))
    }
}

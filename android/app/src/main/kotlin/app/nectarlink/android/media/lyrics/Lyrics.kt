// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.media.lyrics

import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** One timed lyric line; [timeMs] is from the start of the song, [translation] is optional. */
data class LyricLine(val timeMs: Long, val text: String, val translation: String? = null)

/** A parsed LRC lyric and the credit lines that shouldn't scroll. */
data class LyricsDocument(val lines: List<LyricLine>, val credits: List<String> = emptyList())

/**
 * LRC parsing for the Desk clock's scrolling lyrics. The style and the
 * credit handling follow PadTrack's parse_lrc: credit lines (作词/作曲/…)
 * stay out of the scrolling list, timestamps are sorted, and long files are
 * capped so a noisy karaoke LRC can't create thousands of rows.
 */
object Lrc {
    private val stamp = Regex("""\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]""")
    private val meta = Regex(
        """^\s*(制作人|作词|作曲|编曲|混音|母带|录音|监制|监製|和声|配唱|制作|出品|发行|策划|统筹|吉他|贝斯|鼓|键盘|弦乐|人声|调声|调校|原唱|翻唱|作詞|編曲|ミックス|マスタリング|レコーディング|プロデュース|アレンジ|lyrics?|composed?|composer|arranged?|arranger|produced?|producer|mixed?|mastered?|written|music)\s*(by)?\s*[:：]""",
        RegexOption.IGNORE_CASE,
    )

    fun parse(text: String): LyricsDocument {
        val lines = ArrayList<LyricLine>()
        val credits = LinkedHashSet<String>()
        for (raw in text.lineSequence()) {
            val line = raw.trim()
            if (line.isEmpty()) continue
            val marks = stamp.findAll(line).toList()
            if (marks.isEmpty() || marks.first().range.first != 0) continue
            val words = line.substring(marks.last().range.last + 1).trim()
            if (words.isEmpty()) continue
            if (meta.containsMatchIn(words)) {
                if (credits.size < 6) credits += words
                continue
            }
            for (mark in marks) {
                val minute = mark.groupValues[1].toIntOrNull() ?: continue
                val second = mark.groupValues[2].toIntOrNull() ?: continue
                val fraction = mark.groupValues[3]
                val fractionMs = when (fraction.length) {
                    0 -> 0L
                    1 -> (fraction.toLongOrNull() ?: 0L) * 100L
                    2 -> (fraction.toLongOrNull() ?: 0L) * 10L
                    else -> fraction.take(3).toLongOrNull() ?: 0L
                }
                lines += LyricLine(minute * 60_000L + second * 1_000L + fractionMs, words)
            }
        }
        lines.sortBy { it.timeMs }
        return LyricsDocument(lines.take(400), credits.toList())
    }
}

/** The last line whose timestamp is at or before [positionMs]; -1 before the first. */
fun lyricLineIndex(lines: List<LyricLine>, positionMs: Long): Int {
    var low = 0
    var high = lines.size - 1
    var found = -1
    while (low <= high) {
        val mid = (low + high) ushr 1
        if (lines[mid].timeMs <= positionMs) {
            found = mid
            low = mid + 1
        } else {
            high = mid - 1
        }
    }
    return found
}

/**
 * Merges NetEase's `tlyric` into the original lines. Both are ordinary LRCs;
 * timestamps usually match exactly, but a small tolerance keeps a translated
 * line with the right source line when they differ by a few milliseconds.
 * Lines without a translation stay as-is (no blank placeholder row).
 */
fun withTranslations(document: LyricsDocument, translatedText: String): LyricsDocument {
    if (translatedText.isBlank()) return document
    val translated = Lrc.parse(translatedText).lines
    if (translated.isEmpty()) return document
    val merged = document.lines.map { line ->
        val closest = translated.minByOrNull { kotlin.math.abs(it.timeMs - line.timeMs) }
        val translation = closest?.takeIf { kotlin.math.abs(it.timeMs - line.timeMs) <= 500L }?.text
        line.copy(translation = translation)
    }
    return document.copy(lines = merged)
}

/**
 * Where the PC player is now. The PC sends a position snapshot and the phone's
 * monotonic time when it arrived; while playing, the position moves on by the
 * elapsed monotonic time, and is clamped to the duration when it is known.
 * Paused snapshots don't move.
 */
fun lyricPositionMs(
    basePositionMs: Long,
    durationMs: Long?,
    playing: Boolean,
    atElapsedMs: Long,
    nowElapsedMs: Long,
): Long {
    val base = basePositionMs.coerceAtLeast(0L)
    val moved = if (playing) base + (nowElapsedMs - atElapsedMs).coerceAtLeast(0L) else base
    val ceiling = durationMs?.takeIf { it > 0L }
    return if (ceiling != null) moved.coerceIn(0L, ceiling) else moved.coerceAtLeast(0L)
}

private data class LyricCacheEntry(val document: LyricsDocument?, val expiresAtMs: Long)

/**
 * In-memory cache with a short-lived negative entry: a song with no lyric is
 * not looked up again on every recomposition, but will be tried again later.
 * The fetch lambda is injectable so caching and failure handling are unit
 * tested without the network.
 */
internal class LyricsCache(
    private val fetch: suspend (title: String, artist: String) -> LyricsDocument? = ::fetchNeteaseLyrics,
    private val clockMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val positiveTtlMs: Long = 6 * 60 * 60 * 1000L,
    private val negativeTtlMs: Long = 120_000L,
) {
    private val cache = object : LinkedHashMap<String, LyricCacheEntry>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, LyricCacheEntry>?) = size > 32
    }
    private val lock = Any()

    suspend fun load(title: String, artist: String): LyricsDocument? {
        val key = key(title, artist)
        if (key.isEmpty()) return null
        synchronized(lock) {
            val hit = cache[key]
            if (hit != null && hit.expiresAtMs > clockMs()) return hit.document
        }
        val document = try {
            fetch(title.trim(), artist.trim())
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
        val ttl = if (document == null) negativeTtlMs else positiveTtlMs
        synchronized(lock) { cache[key] = LyricCacheEntry(document, clockMs() + ttl) }
        return document
    }

    fun clear() = synchronized(lock) { cache.clear() }

    companion object {
        fun key(title: String, artist: String): String {
            val t = title.trim().lowercase(Locale.ROOT)
            if (t.isEmpty()) return ""
            return t + "|" + artist.trim().lowercase(Locale.ROOT)
        }
    }
}

internal val LyricsRepository = LyricsCache()

/** The endpoint is the same public NetEase lookup PadTrack uses. */
private suspend fun fetchNeteaseLyrics(title: String, artist: String): LyricsDocument? =
    withContext(Dispatchers.IO) {
        try {
            val id = searchSongId(title, artist) ?: return@withContext null
            val url = "https://music.163.com/api/song/lyric?id=$id&lv=-1&tv=-1"
            val json = httpGet(url) ?: return@withContext null
            val text = runCatching {
                JSONObject(json).optJSONObject("lrc")?.optString("lyric").orEmpty()
            }.getOrNull().orEmpty()
            if (text.isBlank()) return@withContext null
            val translated = runCatching {
                JSONObject(json).optJSONObject("tlyric")?.optString("lyric").orEmpty()
            }.getOrNull().orEmpty()
            val document = withTranslations(Lrc.parse(text), translated)
            document.takeIf { it.lines.isNotEmpty() }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
    }

private fun searchSongId(title: String, artist: String): Long? {
    val queries = buildList {
        val together = listOf(title, artist).filter { it.isNotBlank() }.joinToString(" ").trim()
        if (together.isNotEmpty()) add(together)
        if (title.isNotBlank() && title.trim() != together) add(title.trim())
    }
    for (query in queries) {
        val encoded = URLEncoder.encode(query, "UTF-8")
        val url = "https://music.163.com/api/search/get/web?s=$encoded&type=1&limit=8&offset=0"
        val json = httpGet(url) ?: continue
        val id = runCatching { bestSongId(json, title, artist) }.getOrDefault(0L)
        if (id > 0L) return id
    }
    return null
}

/**
 * The first search hit is often a cover (e.g. "晴天 (原唱 周杰伦)" by a
 * karaoke uploader instead of 周杰伦). Look at the first few hits and prefer
 * matching title AND artist; if no artist matches, keep the best title match
 * (the first hit on a tie, as before).
 */
internal fun bestSongId(json: String, title: String, artist: String): Long {
    val songs = JSONObject(json).optJSONObject("result")?.optJSONArray("songs") ?: return 0L
    val wantedTitle = matchKey(title)
    val wantedArtist = matchKey(artist)
    var bestId = 0L
    var bestScore = -1
    for (index in 0 until minOf(songs.length(), 8)) {
        val song = songs.optJSONObject(index) ?: continue
        val id = song.optLong("id")
        if (id <= 0L) continue
        val name = matchKey(song.optString("name"))
        val artists = buildString {
            val list = song.optJSONArray("artists")
            if (list != null) {
                for (i in 0 until list.length()) {
                    val a = list.optJSONObject(i) ?: continue
                    if (isNotEmpty()) append(' ')
                    append(a.optString("name"))
                }
            }
        }.let(::matchKey)
        var score = 0
        if (wantedTitle.isNotEmpty()) {
            if (name == wantedTitle) score += 4
            else if (name.contains(wantedTitle) || wantedTitle.contains(name)) score += 2
        }
        if (wantedArtist.isNotEmpty()) {
            if (artists == wantedArtist) score += 5
            else if (artists.contains(wantedArtist) || wantedArtist.contains(artists)) score += 3
        }
        if (score > bestScore) {
            bestScore = score
            bestId = id
        }
    }
    return bestId
}

private fun matchKey(text: String): String =
    text.lowercase(Locale.ROOT).replace(Regex("""[\s\p{Punct}（）()【】\[\]·《》「」]+"""), "")

private fun httpGet(url: String): String? {
    var connection: HttpURLConnection? = null
    return try {
        connection = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 5_000
            readTimeout = 6_500
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "Mozilla/5.0")
            setRequestProperty("Referer", "https://music.163.com/")
        }
        if (connection.responseCode !in 200..299) return null
        connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
    } catch (_: Exception) {
        null
    } finally {
        connection?.disconnect()
    }
}

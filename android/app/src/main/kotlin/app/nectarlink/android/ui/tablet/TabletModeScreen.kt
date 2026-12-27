// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import android.app.Activity
import android.widget.Toast
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.nectarlink.android.core.Core
import app.nectarlink.android.core.CoreState
import app.nectarlink.android.ui.Preferences
import app.nectarlink.android.ui.icons.NectarIcons
import app.nectarlink.core.Link
import kotlinx.coroutines.delay

/**
 * The full-screen Tablet mode, laid out like PadTrack's tablet view: a transparent touchpad over
 * the blurred cover and scrolling lyrics, with the latency HUD top-left, the media capsule top
 * centre, four round buttons top-right (fullscreen / numeric keypad / keyboard / settings), and a
 * collapsible numeric keypad on the right. The four keyboard shapes open from the keyboard
 * button and carry PadTrack's own shape-switch bar.
 */
@Composable
fun TabletModeScreen(
    deviceId: String,
    deviceName: String,
    core: Core,
    state: CoreState,
    preferences: Preferences,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val view = LocalView.current
    val activity = context as? Activity
    val prefs = remember(context) { TabletPrefs(context) }
    val sensitivity by preferences.touchpadSensitivity.collectAsStateWithLifecycle()

    var modeName by rememberSaveable { mutableStateOf(prefs.lastKeyboardMode.name) }
    val mode = TabletMode.fromId(modeName)
    val activeMods = remember { mutableStateListOf<String>() }
    var shiftLock by remember { mutableStateOf(false) }
    var capsOn by remember { mutableStateOf(false) }
    var lastShiftTap by remember { mutableLongStateOf(0L) }
    var showSettings by remember { mutableStateOf(false) }
    var mediaExpanded by remember { mutableStateOf(false) }
    var mediaTick by remember { mutableLongStateOf(0L) }
    var numpadOpen by rememberSaveable { mutableStateOf(false) }
    var immersive by remember { mutableStateOf(false) }

    fun toast(message: String) {
        Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
    }

    fun setImmersive(on: Boolean) {
        val window = activity?.window ?: return
        runCatching {
            val controller = WindowCompat.getInsetsController(window, view)
            if (on) {
                WindowCompat.setDecorFitsSystemWindows(window, false)
                controller.hide(WindowInsetsCompat.Type.systemBars())
                controller.systemBarsBehavior =
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            } else {
                WindowCompat.setDecorFitsSystemWindows(window, true)
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
            immersive = on
        }
    }

    DisposableEffect(Unit) {
        onDispose { runCatching { setImmersive(false) } }
    }

    val onStatus: (Core.RemoteAccess) -> Unit = { access ->
        when (access) {
            Core.RemoteAccess.Allowed -> Unit
            Core.RemoteAccess.Denied -> toast("电脑未允许控制")
            Core.RemoteAccess.Offline -> toast("电脑离线")
            Core.RemoteAccess.Unsupported -> toast("电脑不支持该功能")
        }
    }

    val collapseMedia: () -> Unit = { if (mediaExpanded) mediaExpanded = false }
    val pokeMedia: () -> Unit = { mediaTick++ }

    val switchMode: (TabletMode) -> Unit = { target ->
        modeName = target.name
        if (target in TabletMode.keyboards) prefs.updateLastKeyboardMode(target) else numpadOpen = false
        mediaExpanded = false
    }

    val onKey: (TabletKey) -> Unit = key@{ key ->
        collapseMedia()
        when (key.kind) {
            TabletKeyKind.Modifier -> {
                if (key.name == "shift") {
                    val now = System.currentTimeMillis()
                    if ((now - lastShiftTap) in 1L..320L) {
                        shiftLock = !shiftLock
                        lastShiftTap = 0L
                        activeMods.remove("shift")
                    } else {
                        lastShiftTap = now
                        if (key.name in activeMods) activeMods.remove(key.name) else activeMods.add(key.name)
                    }
                } else {
                    if (key.name in activeMods) activeMods.remove(key.name) else activeMods.add(key.name)
                }
            }
            TabletKeyKind.Caps -> capsOn = !capsOn
            else -> {
                val action = resolveKeyAction(key, activeMods.toList(), shiftLock, capsOn)
                when (action) {
                    is TabletKeyAction.Text -> core.remoteText(deviceId, action.text, onStatus)
                    is TabletKeyAction.Key -> core.remoteKey(deviceId, action.key, action.mods, onStatus)
                    TabletKeyAction.FnHint -> toast("Fn 键无对应功能")
                    null -> Unit
                }
                if (action != null) activeMods.clear()
            }
        }
    }

    val onNumpad: (String) -> Unit = { label ->
        collapseMedia()
        when (val action = numpadAction(label)) {
            is TabletKeyAction.Text -> core.remoteText(deviceId, action.text, onStatus)
            is TabletKeyAction.Key -> core.remoteKey(deviceId, action.key, action.mods, onStatus)
            TabletKeyAction.FnHint -> Unit
            null -> toast("NumLock 暂不支持")
        }
    }

    LaunchedEffect(mediaExpanded, mediaTick) {
        if (mediaExpanded) {
            delay(6000L)
            mediaExpanded = false
        }
    }

    val now = rememberTabletNowPlaying(core, deviceId)
    val lyricDocument = rememberTabletLyricsDocument(now?.title.orEmpty(), now?.artist.orEmpty())

    val device = state.device(deviceId)
    val online = device?.online == true
    val rtt = (device?.link as? Link.Online)?.rttMs?.toInt()?.takeIf { it >= 1 }
    var peakRtt by remember { mutableIntStateOf(0) }
    LaunchedEffect(rtt) {
        val value = rtt ?: return@LaunchedEffect
        if (value > peakRtt) peakRtt = value
    }

    Box(modifier.fillMaxSize().background(Color(0xFF0B0F14))) {
        TabletCoverBackground(now?.artwork, prefs.coverBackground)

        // Left-side scrolling lyrics + credits, only in touchpad mode (keyboards cover them).
        if (mode == TabletMode.Touchpad && prefs.lyricsOn && now != null && lyricDocument != null &&
            lyricDocument.lines.isNotEmpty()
        ) {
            Column(
                modifier = Modifier
                    .fillMaxHeight()
                    .fillMaxWidth(0.52f)
                    .padding(start = 26.dp, top = 60.dp, bottom = 92.dp),
            ) {
                TabletLyricCredits(lyricDocument.credits, Modifier.fillMaxWidth())
                Spacer(Modifier.height(8.dp))
                TabletLyricsCanvas(
                    document = lyricDocument,
                    positionMs = now.positionMs,
                    offsetSeconds = prefs.lyricOffsetSeconds,
                    centered = prefs.lyricsCentered,
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                )
            }
        }

        // Main content.
        if (mode == TabletMode.Touchpad) {
            TabletTouchpad(
                pcId = deviceId,
                core = core,
                sensitivity = sensitivity,
                speed = prefs.speed,
                naturalScroll = prefs.naturalScroll,
                pointerAccel = prefs.pointerAccel,
                holdDrag = prefs.holdDrag,
                onStatus = onStatus,
                onActivity = collapseMedia,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Column(Modifier.fillMaxSize().padding(top = 64.dp)) {
                KeyboardModeBar(
                    mode = mode,
                    onMode = switchMode,
                    onExit = { switchMode(TabletMode.Touchpad) },
                )
                Box(Modifier.fillMaxWidth().weight(1f)) {
                    KeyboardArea(
                        mode = mode,
                        deviceId = deviceId,
                        core = core,
                        sensitivity = sensitivity,
                        prefs = prefs,
                        activeMods = activeMods,
                        capsOn = capsOn,
                        onKey = onKey,
                        onStatus = onStatus,
                        onActivity = collapseMedia,
                    )
                }
            }
        }

        // Right-hand numeric keypad.
        if (numpadOpen && mode == TabletMode.Touchpad) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .fillMaxHeight()
                    .padding(top = 96.dp, bottom = 40.dp, end = 16.dp)
                    .fillMaxWidth(0.30f)
                    .widthIn(max = 330.dp),
            ) {
                TabletNumpad(onPress = onNumpad, modifier = Modifier.fillMaxSize())
            }
        }

        // Latency HUD, top-left.
        TabletHud(
            online = online,
            rttMs = rtt,
            peakMs = peakRtt,
            offsetSeconds = prefs.lyricOffsetSeconds,
            modifier = Modifier
                .align(Alignment.TopStart)
                .statusBarsPadding()
                .padding(start = 16.dp, top = 8.dp),
        )

        // Media capsule, top-centre.
        if (now != null) {
            TabletMediaCapsule(
                pcId = deviceId,
                core = core,
                state = state,
                expanded = mediaExpanded,
                onToggleExpanded = { mediaExpanded = !mediaExpanded; pokeMedia() },
                onHint = { toast(it) },
                onActivity = pokeMedia,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(top = 8.dp)
                    .width(if (mediaExpanded) 392.dp else 284.dp),
            )
        }

        // Four round buttons, top-right.
        Row(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .statusBarsPadding()
                .padding(end = 16.dp, top = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            RoundButton(
                icon = if (immersive) NectarIcons.FullscreenExit else NectarIcons.Fullscreen,
                label = "全屏",
                active = immersive,
            ) { setImmersive(!immersive) }
            RoundButton(
                icon = NectarIcons.Apps,
                label = "数字键盘",
                active = numpadOpen,
            ) {
                if (mode != TabletMode.Touchpad) switchMode(TabletMode.Touchpad)
                numpadOpen = !numpadOpen
            }
            RoundButton(
                icon = NectarIcons.Keyboard,
                label = "键盘",
                active = mode != TabletMode.Touchpad,
            ) {
                if (mode == TabletMode.Touchpad) {
                    switchMode(prefs.lastKeyboardMode)
                } else {
                    switchMode(TabletMode.Touchpad)
                }
            }
            RoundButton(
                icon = NectarIcons.Tune,
                label = "设置",
                active = showSettings,
            ) { showSettings = true }
        }

        if (showSettings) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.45f))
                    .clickable { showSettings = false },
                contentAlignment = Alignment.Center,
            ) {
                TabletSettingsSheet(
                    prefs = prefs,
                    sensitivity = sensitivity,
                    onSensitivity = preferences::updateTouchpadSensitivity,
                    onDismiss = { showSettings = false },
                    modifier = Modifier
                        .widthIn(max = 440.dp)
                        .fillMaxWidth(0.7f)
                        .fillMaxHeight(0.72f)
                        .clickable { },
                )
            }
        }
    }
}

/** The shape-switch bar PadTrack shows at the top of its keyboard panels. */
@Composable
private fun KeyboardModeBar(
    mode: TabletMode,
    onMode: (TabletMode) -> Unit,
    onExit: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(Color(0xFF0D1319).copy(alpha = 0.92f))
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        ModeChip("触控板", mode == TabletMode.Touchpad) { onMode(TabletMode.Touchpad) }
        ModeChip("抽屉", mode == TabletMode.Drawer) { onMode(TabletMode.Drawer) }
        ModeChip("全屏", mode == TabletMode.Full) { onMode(TabletMode.Full) }
        ModeChip("分屏", mode == TabletMode.Split) { onMode(TabletMode.Split) }
        ModeChip("环绕", mode == TabletMode.Surround) { onMode(TabletMode.Surround) }
        Spacer(Modifier.weight(1f))
        Text(
            text = "退出",
            color = Color(0xFF6FE3A0),
            fontSize = 12.sp,
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .clickable { onExit() }
                .padding(horizontal = 10.dp, vertical = 5.dp),
        )
    }
}

@Composable
private fun ModeChip(label: String, selected: Boolean, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .background(if (selected) Color.White.copy(alpha = 0.22f) else Color.Transparent)
            .clickable { onClick() }
            .padding(horizontal = 8.dp, vertical = 5.dp),
    ) {
        Text(
            text = label,
            color = if (selected) Color.White else Color.White.copy(alpha = 0.6f),
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        )
    }
}

/** Everything under the shape bar for each keyboard shape. */
@Composable
private fun KeyboardArea(
    mode: TabletMode,
    deviceId: String,
    core: Core,
    sensitivity: Float,
    prefs: TabletPrefs,
    activeMods: List<String>,
    capsOn: Boolean,
    onKey: (TabletKey) -> Unit,
    onStatus: (Core.RemoteAccess) -> Unit,
    onActivity: () -> Unit,
) {
    when (mode) {
        TabletMode.Drawer -> Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().weight(0.42f)) {
                TabletTouchpad(
                    pcId = deviceId, core = core, sensitivity = sensitivity,
                    speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                    pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                    onStatus = onStatus, onActivity = onActivity,
                    hint = "上方触控板", modifier = Modifier.fillMaxSize(),
                )
            }
            KeyboardSurface(
                rows = tabletKeyboardRows(),
                activeMods = activeMods,
                capsOn = capsOn,
                onPress = onKey,
                modifier = Modifier.fillMaxWidth().weight(0.58f),
            )
        }
        TabletMode.Full -> Column(Modifier.fillMaxSize()) {
            TabletTouchpad(
                pcId = deviceId, core = core, sensitivity = sensitivity,
                speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                onStatus = onStatus, onActivity = onActivity,
                modifier = Modifier.fillMaxWidth().height(56.dp),
            )
            Box(Modifier.fillMaxWidth().weight(1f)) {
                KeyboardSurface(
                    rows = tabletKeyboardRows(),
                    activeMods = activeMods,
                    capsOn = capsOn,
                    onPress = onKey,
                    modifier = Modifier.fillMaxSize(),
                )
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(20.dp)
                        .size(52.dp)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.16f))
                        .clickable { core.remoteButton(deviceId, "left", "click", onStatus) },
                    contentAlignment = Alignment.Center,
                ) { Text("●", color = Color.White.copy(alpha = 0.8f), fontSize = 18.sp) }
            }
        }
        TabletMode.Split -> Row(Modifier.fillMaxSize()) {
            KeyboardSurface(
                rows = tabletKeyboardRows(),
                activeMods = activeMods,
                capsOn = capsOn,
                onPress = onKey,
                modifier = Modifier.weight(0.74f).fillMaxSize(),
            )
            TabletTouchpad(
                pcId = deviceId, core = core, sensitivity = sensitivity,
                speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                onStatus = onStatus, onActivity = onActivity,
                hint = "触控板", modifier = Modifier.weight(0.26f).fillMaxSize(),
            )
        }
        TabletMode.Surround -> Column(Modifier.fillMaxSize()) {
            KeyboardSurface(
                rows = tabletKeyboardRows().drop(1),
                activeMods = activeMods,
                capsOn = capsOn,
                onPress = onKey,
                modifier = Modifier.fillMaxWidth().weight(0.6f),
            )
            Row(Modifier.fillMaxWidth().weight(0.4f)) {
                TabletKeyColumn(
                    keys = tabletSurroundLeft(),
                    activeMods = activeMods,
                    capsOn = capsOn,
                    onPress = onKey,
                    modifier = Modifier.width(58.dp).fillMaxHeight().padding(2.dp),
                )
                TabletTouchpad(
                    pcId = deviceId, core = core, sensitivity = sensitivity,
                    speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                    pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                    onStatus = onStatus, onActivity = onActivity,
                    modifier = Modifier.weight(1f).fillMaxSize(),
                )
                TabletKeyColumn(
                    keys = tabletSurroundRight(),
                    activeMods = activeMods,
                    capsOn = capsOn,
                    onPress = onKey,
                    modifier = Modifier.width(58.dp).fillMaxHeight().padding(2.dp),
                )
            }
        }
        else -> Unit
    }
}

@Composable
private fun KeyboardSurface(
    rows: List<List<TabletKey>>,
    activeMods: List<String>,
    capsOn: Boolean,
    onPress: (TabletKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    TabletKeyGrid(
        rows = rows,
        activeMods = activeMods.toSet(),
        capsOn = capsOn,
        onPress = onPress,
        keyPadding = 4.dp,
        modifier = modifier.background(Color.White.copy(alpha = 0.03f)),
    )
}

/** The latency HUD top-left: green/red dot, latency · peak, and the lyric-offset badge. */
@Composable
private fun TabletHud(
    online: Boolean,
    rttMs: Int?,
    peakMs: Int,
    offsetSeconds: Float,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(999.dp)
    Row(
        modifier = modifier
            .clip(shape)
            .background(Color(0xFF161E28).copy(alpha = 0.72f))
            .border(1.dp, Color(0xFF7896B4).copy(alpha = 0.18f), shape)
            .padding(horizontal = 14.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier
                .size(8.dp)
                .clip(CircleShape)
                .background(if (online) Color(0xFF3ECF8E) else Color(0xFFD9534F)),
        )
        val latency = when {
            !online -> "离线"
            rttMs != null -> "$rttMs ms · 峰值 ${if (peakMs >= 1) peakMs else "—"}"
            else -> "— ms · 峰值 —"
        }
        Text(text = latency, color = Color(0xFF9FB0C2), fontSize = 13.sp, maxLines = 1)
        if (offsetSeconds != 0f) {
            val n = (offsetSeconds * 10f).toInt() / 10f
            val text = when {
                n == 0f -> "歌词偏移 0 秒"
                n > 0f -> "歌词偏移 +$n 秒"
                else -> "歌词偏移 $n 秒"
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0x29FFB044))
                    .border(1.dp, Color(0x61FFB044), RoundedCornerShape(999.dp))
                    .padding(horizontal = 8.dp, vertical = 1.dp),
            ) {
                Text(text = text, color = Color(0xFFFFB044), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

/** A PadTrack-style round glass button. */
@Composable
private fun RoundButton(
    icon: Int,
    label: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    Surface(
        shape = CircleShape,
        color = Color(0x1AFFFFFF),
        border = BorderStroke(1.dp, if (active) Color(0xA63ECF8E) else Color(0x1FFFFFFF)),
        modifier = Modifier.size(46.dp).clip(CircleShape).clickable { onClick() },
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(
                painter = painterResource(icon),
                contentDescription = label,
                tint = if (active) Color(0xFF3ECF8E) else Color(0xFFE2ECF6),
                modifier = Modifier.size(22.dp),
            )
        }
    }
}

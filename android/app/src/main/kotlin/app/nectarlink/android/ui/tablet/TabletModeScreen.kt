// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.nectarlink.android.core.Core
import app.nectarlink.android.core.CoreState
import app.nectarlink.android.ui.Preferences
import kotlinx.coroutines.delay

/**
 * The full-screen Tablet mode: PadTrack rebuilt in Compose on top of NectarLink's own remote
 * input and PC media bridges. The top bar switches between the touchpad and the four keyboard
 * shapes; a media capsule floats at the top; scrolling lyrics and the blurred cover sit behind.
 * Everything is real: pointers, keys, media and volume all go to the paired PC through [core].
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
    val prefs = remember(context) { TabletPrefs(context) }
    val sensitivity by preferences.touchpadSensitivity.collectAsStateWithLifecycle()
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    // Room for the top bar plus the floating media capsule, so keyboard rows
    // in Split/Surround never start underneath them.
    val contentTop = statusTop + 100.dp

    var modeName by rememberSaveable { mutableStateOf(prefs.lastKeyboardMode.name) }
    val mode = TabletMode.fromId(modeName)
    val activeMods = remember { mutableStateListOf<String>() }
    var shiftLock by remember { mutableStateOf(false) }
    var capsOn by remember { mutableStateOf(false) }
    var lastShiftTap by remember { mutableLongStateOf(0L) }
    var showSettings by remember { mutableStateOf(false) }
    var mediaExpanded by remember { mutableStateOf(false) }
    var mediaTick by remember { mutableLongStateOf(0L) }

    fun toast(message: String) {
        Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
    }

    val onStatus: (Core.RemoteAccess) -> Unit = { access ->
        when (access) {
            Core.RemoteAccess.Allowed -> Unit
            Core.RemoteAccess.Denied -> toast("电脑未允许控制")
            Core.RemoteAccess.Offline -> toast("电脑离线")
            Core.RemoteAccess.Unsupported -> toast("电脑不支持该功能")
        }
    }

    // Any use of the touchpad or keys collapses the expanded capsule, like PadTrack.
    val collapseMedia: () -> Unit = {
        if (mediaExpanded) mediaExpanded = false
    }
    val pokeMedia: () -> Unit = { mediaTick++ }

    val switchMode: (TabletMode) -> Unit = { target ->
        modeName = target.name
        if (target in TabletMode.keyboards) prefs.updateLastKeyboardMode(target)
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

    LaunchedEffect(mediaExpanded, mediaTick) {
        if (mediaExpanded) {
            delay(6000L)
            mediaExpanded = false
        }
    }

    val now = rememberTabletNowPlaying(core, deviceId)

    Box(modifier.fillMaxSize().background(Color(0xFF0B0C0F))) {
        TabletCoverBackground(now?.artwork, prefs.coverBackground)
        LyricsLayer(
            now = now,
            visible = prefs.lyricsOn,
            offsetSeconds = prefs.lyricOffsetSeconds,
            centered = prefs.lyricsCentered,
        )

        when (mode) {
            TabletMode.Touchpad -> {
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
                    hint = "触控板 · 单指移光标 · 轻点左键 · 双指滚动 · 三指手势",
                    modifier = Modifier.fillMaxSize(),
                )
            }
            TabletMode.Drawer -> Column(Modifier.fillMaxSize()) {
                Box(Modifier.fillMaxWidth().weight(0.42f)) {
                    TabletTouchpad(
                        pcId = deviceId, core = core, sensitivity = sensitivity,
                        speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                        pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                        onStatus = onStatus, onActivity = collapseMedia,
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
                Spacer(Modifier.height(2.dp))
            }
            TabletMode.Full -> Column(Modifier.fillMaxSize()) {
                TabletTouchpad(
                    pcId = deviceId, core = core, sensitivity = sensitivity,
                    speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                    pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                    onStatus = onStatus, onActivity = collapseMedia,
                    modifier = Modifier.fillMaxWidth().height(62.dp),
                )
                Box(Modifier.fillMaxWidth().weight(1f)) {
                    KeyboardSurface(
                        rows = tabletKeyboardRows(),
                        activeMods = activeMods,
                        capsOn = capsOn,
                        onPress = onKey,
                        modifier = Modifier.fillMaxSize(),
                    )
                    // A simplified floating nub: tap for a left click.
                    Box(
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(20.dp)
                            .size(52.dp)
                            .clip(RoundedCornerShape(50))
                            .background(Color.White.copy(alpha = 0.16f))
                            .clickable { core.remoteButton(deviceId, "left", "click", onStatus) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("●", color = Color.White.copy(alpha = 0.8f), fontSize = 18.sp)
                    }
                }
            }
            TabletMode.Split -> Column(Modifier.fillMaxSize()) {
                Spacer(Modifier.height(contentTop))
                Row(Modifier.fillMaxWidth().weight(1f)) {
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
                        onStatus = onStatus, onActivity = collapseMedia,
                        hint = "触控板", modifier = Modifier.weight(0.26f).fillMaxSize(),
                    )
                }
            }
            TabletMode.Surround -> Column(Modifier.fillMaxSize()) {
                Spacer(Modifier.height(contentTop))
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
                        modifier = Modifier.width(58.dp).padding(2.dp),
                    )
                    TabletTouchpad(
                        pcId = deviceId, core = core, sensitivity = sensitivity,
                        speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                        pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                        onStatus = onStatus, onActivity = collapseMedia,
                        modifier = Modifier.weight(1f).fillMaxSize(),
                    )
                    TabletKeyColumn(
                        keys = tabletSurroundRight(),
                        activeMods = activeMods,
                        capsOn = capsOn,
                        onPress = onKey,
                        modifier = Modifier.width(58.dp).padding(2.dp),
                    )
                }
            }
        }

        // The top bar: back, device name, shape switcher, settings.
        TopBar(
            deviceName = deviceName,
            mode = mode,
            onBack = onBack,
            onMode = switchMode,
            onSettings = { showSettings = true },
            modifier = Modifier.align(Alignment.TopCenter),
        )

        // The media capsule floats under the bar while something plays.
        if (now != null) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    // Below the TopBar: its height is the status bar plus 44dp,
                    // so the capsule must never cover the shape chips.
                    .padding(top = statusTop + 50.dp),
            ) {
                TabletMediaCapsule(
                    pcId = deviceId,
                    core = core,
                    state = state,
                    expanded = mediaExpanded,
                    onToggleExpanded = { mediaExpanded = !mediaExpanded; pokeMedia() },
                    onHint = { toast(it) },
                    onActivity = pokeMedia,
                    modifier = if (mediaExpanded) Modifier.width(340.dp) else Modifier.width(250.dp),
                )
            }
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
                        .width(440.dp)
                        .height(520.dp)
                        .clickable { },
                )
            }
        }
    }
}

@Composable
private fun LyricsLayer(
    now: TabletNowPlaying?,
    visible: Boolean,
    offsetSeconds: Float,
    centered: Boolean,
) {
    if (!visible || now == null) return
    TabletLyrics(
        title = now.title,
        artist = now.artist,
        positionMs = now.positionMs,
        playing = now.playing,
        offsetSeconds = offsetSeconds,
        centered = centered,
        modifier = Modifier.fillMaxSize().padding(top = 96.dp, bottom = 40.dp),
    )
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

@Composable
private fun TopBar(
    deviceName: String,
    mode: TabletMode,
    onBack: () -> Unit,
    onMode: (TabletMode) -> Unit,
    onSettings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(Color(0xFF0E1014).copy(alpha = 0.9f))
            .statusBarsPadding()
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(50))
                .clickable { onBack() },
            contentAlignment = Alignment.Center,
        ) { Text("←", color = Color.White, fontSize = 20.sp) }

        Text(
            text = deviceName,
            color = Color.White.copy(alpha = 0.7f),
            fontSize = 12.sp,
            maxLines = 1,
            modifier = Modifier.width(88.dp),
        )

        Row(
            modifier = Modifier.weight(1f).horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ModeChip("触控板", mode == TabletMode.Touchpad) { onMode(TabletMode.Touchpad) }
            ModeChip("抽屉", mode == TabletMode.Drawer) { onMode(TabletMode.Drawer) }
            ModeChip("全屏", mode == TabletMode.Full) { onMode(TabletMode.Full) }
            ModeChip("分屏", mode == TabletMode.Split) { onMode(TabletMode.Split) }
            ModeChip("环绕", mode == TabletMode.Surround) { onMode(TabletMode.Surround) }
        }

        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(50))
                .clickable { onSettings() },
            contentAlignment = Alignment.Center,
        ) { Text("⚙", color = Color.White, fontSize = 17.sp) }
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

// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import android.app.Activity
import android.widget.Toast
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.nectarlink.android.R
import app.nectarlink.android.core.Core
import app.nectarlink.android.core.CoreState
import app.nectarlink.android.media.lyrics.LyricsDocument
import app.nectarlink.android.ui.Preferences
import app.nectarlink.android.ui.icons.NectarIcons
import app.nectarlink.android.ui.theme.LocalReducedMotion
import app.nectarlink.core.Link
import kotlinx.coroutines.delay

/**
 * The full-screen Tablet mode, laid out like PadTrack's tablet view and adaptive down to a phone:
 * a transparent touchpad (or a keyboard shape on tablets) over the blurred cover and lyrics, with
 * the latency HUD, the media capsule and the round buttons in a real top slot so nothing overlaps.
 * On a phone proportion the keyboard shapes are unavailable and it stays a touchpad.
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
    val reducedMotion = LocalReducedMotion.current

    // Always start as a touchpad, whatever keyboard shape was used last time.
    var modeName by rememberSaveable { mutableStateOf(TabletMode.Touchpad.name) }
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
    var topBarsHeightPx by remember { mutableIntStateOf(0) }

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

    val msgDenied = stringResource(R.string.tablet_status_denied)
    val msgOffline = stringResource(R.string.tablet_status_offline)
    val msgUnsupported = stringResource(R.string.tablet_status_unsupported)
    val fnHint = stringResource(R.string.tablet_fn_hint)
    val numlockHint = stringResource(R.string.tablet_numlock_hint)

    val onStatus: (Core.RemoteAccess) -> Unit = { access ->
        when (access) {
            Core.RemoteAccess.Allowed -> Unit
            Core.RemoteAccess.Denied -> toast(msgDenied)
            Core.RemoteAccess.Offline -> toast(msgOffline)
            Core.RemoteAccess.Unsupported -> toast(msgUnsupported)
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
                    TabletKeyAction.FnHint -> toast(fnHint)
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
            null -> toast(numlockHint)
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

    var entered by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { entered = true }

    BoxWithConstraints(modifier.fillMaxSize().background(Color(0xFF0B0F14))) {
        val widthDp = maxWidth
        val heightDp = maxHeight
        val topLayout = decideTopLayout(widthDp.value, heightDp.value)
        val capsWidths = tabletCapsuleWidths(widthDp.value, topLayout)
        val phone = isPhoneRatio(widthDp.value, heightDp.value)
        val capsuleMetrics = tabletCapsuleMetrics(widthDp.value, phone)
        val topInset = with(LocalDensity.current) { topBarsHeightPx.toDp() }

        // On a phone proportion we never enter a keyboard shape.
        LaunchedEffect(phone) {
            if (phone && TabletMode.fromId(modeName) != TabletMode.Touchpad) {
                modeName = TabletMode.Touchpad.name
                numpadOpen = false
            }
        }
        val guardedSwitch: (TabletMode) -> Unit = { target ->
            if (!(phone && target != TabletMode.Touchpad)) switchMode(target)
        }

        TabletCoverBackground(now?.artwork, prefs.coverBackground)

        // Content sits below the measured top slot so the lyrics/keys never hide under it.
        Box(Modifier.fillMaxSize().padding(top = topInset)) {
            LyricsOverlay(
                visible = mode == TabletMode.Touchpad && prefs.lyricsOn && lyricDocument != null &&
                    lyricDocument.lines.isNotEmpty() && now != null,
                reducedMotion = reducedMotion,
                document = lyricDocument,
                positionMs = now?.positionMs ?: 0L,
                offsetSeconds = prefs.lyricOffsetSeconds,
                centered = prefs.lyricsCentered,
            )

            AnimatedContent(
                targetState = mode,
                transitionSpec = {
                    if (reducedMotion) {
                        EnterTransition.None togetherWith ExitTransition.None
                    } else {
                        val drawerSpring = spring<IntOffset>(dampingRatio = 0.72f, stiffness = 300f)
                        when {
                            targetState == TabletMode.Drawer -> (
                                slideInVertically(drawerSpring) { it } + fadeIn(tween(300))
                                ) togetherWith fadeOut(tween(180))
                            initialState == TabletMode.Drawer -> fadeIn(tween(200)) togetherWith (
                                slideOutVertically(drawerSpring) { it } + fadeOut(tween(220))
                                )
                            else -> (
                                fadeIn(tween(TabletMotion.MODE_SWITCH_MS)) +
                                    scaleIn(initialScale = 1.03f, animationSpec = tween(TabletMotion.MODE_SWITCH_MS))
                                ) togetherWith (
                                fadeOut(tween(160)) +
                                    scaleOut(targetScale = 0.99f, animationSpec = tween(160))
                                )
                        }
                    }
                },
                label = "tablet_mode",
            ) { shown ->
                if (shown == TabletMode.Touchpad) {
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
                    Column(Modifier.fillMaxSize()) {
                        KeyboardModeBar(
                            mode = shown,
                            onMode = guardedSwitch,
                            onExit = { guardedSwitch(TabletMode.Touchpad) },
                        )
                        Box(Modifier.fillMaxWidth().weight(1f)) {
                            KeyboardArea(
                                mode = shown,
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
            }

            NumpadOverlay(
                visible = numpadOpen && mode == TabletMode.Touchpad,
                reducedMotion = reducedMotion,
                onPress = onNumpad,
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .fillMaxHeight()
                    .padding(top = 8.dp, bottom = 12.dp, end = 12.dp)
                    .fillMaxWidth(0.42f)
                    .widthIn(min = 220.dp, max = 330.dp),
            )
        }

        // Full-screen transparent scrim so tapping blank space collapses the expanded capsule,
        // without reaching the touchpad or the capsule/buttons (both drawn above it).
        if (mediaExpanded && now != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {
                        mediaExpanded = false
                        mediaTick++
                    },
            )
        }

        TabletTopBars(
            layout = topLayout,
            maxWidth = widthDp,
            online = online,
            rttMs = rtt,
            peakMs = peakRtt,
            offsetSeconds = prefs.lyricOffsetSeconds,
            now = now,
            mediaExpanded = mediaExpanded,
            numpadOpen = numpadOpen,
            immersive = immersive,
            showSettings = showSettings,
            keyboardActive = mode != TabletMode.Touchpad,
            allowKeyboard = !phone,
            capsuleCollapsedWidth = capsWidths.collapsedDp.dp,
            capsuleExpandedWidth = capsWidths.expandedDp.dp,
            capsuleMetrics = capsuleMetrics,
            core = core,
            state = state,
            deviceId = deviceId,
            onHint = { toast(it) },
            onMediaActivity = pokeMedia,
            onToggleExpanded = { mediaExpanded = !mediaExpanded; pokeMedia() },
            onFullscreen = { setImmersive(!immersive) },
            onToggleNumpad = {
                if (mode != TabletMode.Touchpad) guardedSwitch(TabletMode.Touchpad)
                numpadOpen = !numpadOpen
            },
            onToggleKeyboard = {
                if (mode == TabletMode.Touchpad) guardedSwitch(prefs.lastKeyboardMode) else guardedSwitch(TabletMode.Touchpad)
            },
            onSettings = { showSettings = true },
            entered = entered,
            reducedMotion = reducedMotion,
            modifier = Modifier.align(Alignment.TopCenter),
            onHeight = { topBarsHeightPx = it },
        )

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

/** The top controls, laid out for the available width so nothing overlaps on a phone. */
@Composable
private fun TabletTopBars(
    layout: TabletTopLayout,
    maxWidth: Dp,
    online: Boolean,
    rttMs: Int?,
    peakMs: Int,
    offsetSeconds: Float,
    now: TabletNowPlaying?,
    mediaExpanded: Boolean,
    numpadOpen: Boolean,
    immersive: Boolean,
    showSettings: Boolean,
    keyboardActive: Boolean,
    allowKeyboard: Boolean,
    capsuleCollapsedWidth: Dp,
    capsuleExpandedWidth: Dp,
    capsuleMetrics: TabletCapsuleMetrics,
    core: Core,
    state: CoreState,
    deviceId: String,
    onHint: (String) -> Unit,
    onMediaActivity: () -> Unit,
    onToggleExpanded: () -> Unit,
    onFullscreen: () -> Unit,
    onToggleNumpad: () -> Unit,
    onToggleKeyboard: () -> Unit,
    onSettings: () -> Unit,
    entered: Boolean,
    reducedMotion: Boolean,
    modifier: Modifier = Modifier,
    onHeight: (Int) -> Unit = {},
) {
    var lastNow by remember { mutableStateOf(now) }
    LaunchedEffect(now) { if (now != null) lastNow = now }
    val displayNow = now ?: lastNow

    val enter = if (reducedMotion) {
        EnterTransition.None
    } else {
        fadeIn(tween(300)) + scaleIn(initialScale = 0.98f, animationSpec = tween(300))
    }
    AnimatedVisibility(visible = entered, enter = enter, exit = ExitTransition.None, modifier = modifier) {
        val vPad = if (layout == TabletTopLayout.Stacked) capsuleMetrics.stackGapDp.dp else 8.dp
        Column(
            Modifier
                .fillMaxWidth()
                .onSizeChanged { onHeight(it.height) }
                .statusBarsPadding()
                .padding(horizontal = 16.dp, vertical = vPad),
        ) {
            val showPeak = hudShowsPeak(maxWidth.value, layout)
            if (layout == TabletTopLayout.SingleRow) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    TabletHud(
                        online = online,
                        rttMs = rttMs,
                        peakMs = peakMs,
                        offsetSeconds = offsetSeconds,
                        showPeak = showPeak,
                        modifier = Modifier.widthIn(max = maxWidth * 0.30f),
                    )
                    Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                        MediaSlot(
                            now = now,
                            displayNow = displayNow,
                            mediaExpanded = mediaExpanded,
                            collapsedWidth = capsuleCollapsedWidth,
                            expandedWidth = capsuleExpandedWidth,
                            metrics = capsuleMetrics,
                            pcId = deviceId,
                            core = core,
                            state = state,
                            onToggleExpanded = onToggleExpanded,
                            onHint = onHint,
                            onActivity = onMediaActivity,
                            reducedMotion = reducedMotion,
                        )
                    }
                    RoundButtons(
                        immersive = immersive,
                        numpadOpen = numpadOpen,
                        keyboardActive = keyboardActive,
                        settingsActive = showSettings,
                        allowKeyboard = allowKeyboard,
                        onFullscreen = onFullscreen,
                        onToggleNumpad = onToggleNumpad,
                        onToggleKeyboard = onToggleKeyboard,
                        onSettings = onSettings,
                    )
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    TabletHud(
                        online = online,
                        rttMs = rttMs,
                        peakMs = peakMs,
                        offsetSeconds = offsetSeconds,
                        showPeak = showPeak,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    RoundButtons(
                        immersive = immersive,
                        numpadOpen = numpadOpen,
                        keyboardActive = keyboardActive,
                        settingsActive = showSettings,
                        allowKeyboard = allowKeyboard,
                        onFullscreen = onFullscreen,
                        onToggleNumpad = onToggleNumpad,
                        onToggleKeyboard = onToggleKeyboard,
                        onSettings = onSettings,
                    )
                }
                if (now != null || displayNow != null) {
                    Box(
                        Modifier.fillMaxWidth().padding(top = capsuleMetrics.stackGapDp.dp / 2f),
                        contentAlignment = Alignment.Center,
                    ) {
                        MediaSlot(
                            now = now,
                            displayNow = displayNow,
                            mediaExpanded = mediaExpanded,
                            collapsedWidth = capsuleCollapsedWidth,
                            expandedWidth = capsuleExpandedWidth,
                            metrics = capsuleMetrics,
                            pcId = deviceId,
                            core = core,
                            state = state,
                            onToggleExpanded = onToggleExpanded,
                            onHint = onHint,
                            onActivity = onMediaActivity,
                            reducedMotion = reducedMotion,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MediaSlot(
    now: TabletNowPlaying?,
    displayNow: TabletNowPlaying?,
    mediaExpanded: Boolean,
    collapsedWidth: Dp,
    expandedWidth: Dp,
    metrics: TabletCapsuleMetrics,
    pcId: String,
    core: Core,
    state: CoreState,
    onToggleExpanded: () -> Unit,
    onHint: (String) -> Unit,
    onActivity: () -> Unit,
    reducedMotion: Boolean,
) {
    val visible = now != null && displayNow != null
    AnimatedVisibility(
        visible = visible,
        enter = if (reducedMotion) EnterTransition.None else fadeIn(tween(240)) + scaleIn(initialScale = 0.9f, animationSpec = tween(260)),
        exit = if (reducedMotion) ExitTransition.None else fadeOut(tween(200)) + scaleOut(targetScale = 0.9f, animationSpec = tween(200)),
    ) {
        displayNow?.let { data ->
            TabletMediaCapsule(
                now = data,
                pcId = pcId,
                core = core,
                state = state,
                expanded = mediaExpanded,
                collapsedWidth = collapsedWidth,
                expandedWidth = expandedWidth,
                metrics = metrics,
                onToggleExpanded = onToggleExpanded,
                onHint = onHint,
                onActivity = onActivity,
            )
        }
    }
}

@Composable
private fun LyricsOverlay(
    visible: Boolean,
    reducedMotion: Boolean,
    document: LyricsDocument?,
    positionMs: Long,
    offsetSeconds: Float,
    centered: Boolean,
) {
    AnimatedVisibility(
        visible = visible,
        enter = if (reducedMotion) EnterTransition.None else fadeIn(tween(400)),
        exit = if (reducedMotion) ExitTransition.None else fadeOut(tween(220)),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .fillMaxWidth(0.52f)
                .padding(start = 22.dp, top = 8.dp, bottom = 40.dp),
        ) {
            TabletLyricCredits(document?.credits.orEmpty(), Modifier.fillMaxWidth())
            Spacer(Modifier.height(6.dp))
            TabletLyricsCanvas(
                document = document,
                positionMs = positionMs,
                offsetSeconds = offsetSeconds,
                centered = centered,
                modifier = Modifier.weight(1f).fillMaxWidth(),
            )
        }
    }
}

@Composable
private fun NumpadOverlay(
    visible: Boolean,
    reducedMotion: Boolean,
    onPress: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimatedVisibility(
        visible = visible,
        enter = if (reducedMotion) {
            EnterTransition.None
        } else {
            slideInHorizontally(animationSpec = tween(TabletMotion.NUMPAD_IN_MS)) { it } +
                fadeIn(tween(TabletMotion.NUMPAD_IN_MS))
        },
        exit = if (reducedMotion) {
            ExitTransition.None
        } else {
            slideOutHorizontally(animationSpec = tween(200)) { it } + fadeOut(tween(200))
        },
        modifier = modifier,
    ) {
        TabletNumpad(onPress = onPress, modifier = Modifier.fillMaxSize())
    }
}

@Composable
private fun RoundButtons(
    immersive: Boolean,
    numpadOpen: Boolean,
    keyboardActive: Boolean,
    settingsActive: Boolean,
    allowKeyboard: Boolean,
    onFullscreen: () -> Unit,
    onToggleNumpad: () -> Unit,
    onToggleKeyboard: () -> Unit,
    onSettings: () -> Unit,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        RoundButton(
            if (immersive) NectarIcons.FullscreenExit else NectarIcons.Fullscreen,
            stringResource(R.string.tablet_btn_fullscreen),
            immersive,
            onFullscreen,
        )
        RoundButton(
            NectarIcons.Apps,
            stringResource(R.string.tablet_btn_numpad),
            numpadOpen,
            onToggleNumpad,
        )
        if (allowKeyboard) {
            RoundButton(
                NectarIcons.Keyboard,
                stringResource(R.string.tablet_btn_keyboard),
                keyboardActive,
                onToggleKeyboard,
            )
        }
        RoundButton(
            NectarIcons.Tune,
            stringResource(R.string.tablet_btn_settings),
            settingsActive,
            onSettings,
        )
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
        ModeChip(stringResource(R.string.tablet_mode_touchpad), mode == TabletMode.Touchpad) { onMode(TabletMode.Touchpad) }
        ModeChip(stringResource(R.string.tablet_mode_drawer), mode == TabletMode.Drawer) { onMode(TabletMode.Drawer) }
        ModeChip(stringResource(R.string.tablet_mode_full), mode == TabletMode.Full) { onMode(TabletMode.Full) }
        ModeChip(stringResource(R.string.tablet_mode_split), mode == TabletMode.Split) { onMode(TabletMode.Split) }
        ModeChip(stringResource(R.string.tablet_mode_surround), mode == TabletMode.Surround) { onMode(TabletMode.Surround) }
        Spacer(Modifier.weight(1f))
        Text(
            text = stringResource(R.string.tablet_mode_exit),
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
    val reducedMotion = LocalReducedMotion.current
    val bg by androidx.compose.animation.animateColorAsState(
        targetValue = if (selected) Color.White.copy(alpha = 0.22f) else Color.Transparent,
        animationSpec = tween(if (reducedMotion) 0 else 180),
        label = "chip_bg",
    )
    val contentColor by androidx.compose.animation.animateColorAsState(
        targetValue = if (selected) Color.White else Color.White.copy(alpha = 0.6f),
        animationSpec = tween(if (reducedMotion) 0 else 180),
        label = "chip_fg",
    )
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .background(bg)
            .clickable { onClick() }
            .padding(horizontal = 8.dp, vertical = 5.dp),
    ) {
        Text(
            text = label,
            color = contentColor,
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
    val touchpadAbove = stringResource(R.string.tablet_touchpad_above)
    val touchpad = stringResource(R.string.tablet_touchpad)
    when (mode) {
        TabletMode.Drawer -> Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().weight(0.42f)) {
                TabletTouchpad(
                    pcId = deviceId, core = core, sensitivity = sensitivity,
                    speed = prefs.speed, naturalScroll = prefs.naturalScroll,
                    pointerAccel = prefs.pointerAccel, holdDrag = prefs.holdDrag,
                    onStatus = onStatus, onActivity = onActivity,
                    hint = touchpadAbove, modifier = Modifier.fillMaxSize(),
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
                ) {
                    Icon(
                        painter = painterResource(NectarIcons.LeftClick),
                        contentDescription = stringResource(R.string.tablet_media_play),
                        tint = Color.White.copy(alpha = 0.85f),
                        modifier = Modifier.size(22.dp),
                    )
                }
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
                hint = touchpad, modifier = Modifier.weight(0.26f).fillMaxSize(),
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

/** The latency HUD: green/red dot, latency (and peak when there is room), and the offset badge. */
@Composable
private fun TabletHud(
    online: Boolean,
    rttMs: Int?,
    peakMs: Int,
    offsetSeconds: Float,
    showPeak: Boolean,
    modifier: Modifier = Modifier,
) {
    val offline = stringResource(R.string.tablet_hud_offline)
    val unknown = stringResource(R.string.tablet_hud_latency_unknown)
    val latency = when {
        !online -> offline
        rttMs == null -> unknown
        showPeak -> stringResource(R.string.tablet_hud_peak, rttMs.toString(), if (peakMs >= 1) peakMs.toString() else "—")
        else -> stringResource(R.string.tablet_hud_latency, rttMs.toString())
    }
    val shape = RoundedCornerShape(999.dp)
    Row(
        modifier = modifier
            .clip(shape)
            .background(Color(0xFF161E28).copy(alpha = 0.72f))
            .border(1.dp, Color(0xFF7896B4).copy(alpha = 0.18f), shape)
            .padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        Box(
            modifier = Modifier
                .size(8.dp)
                .clip(CircleShape)
                .background(if (online) Color(0xFF3ECF8E) else Color(0xFFD9534F)),
        )
        Text(
            text = latency,
            color = Color(0xFF9FB0C2),
            fontSize = 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        if (offsetSeconds != 0f) {
            val n = (offsetSeconds * 10f).toInt() / 10f
            val value = when {
                n == 0f -> "0"
                n > 0f -> "+$n"
                else -> "$n"
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0x29FFB044))
                    .border(1.dp, Color(0x61FFB044), RoundedCornerShape(999.dp))
                    .padding(horizontal = 8.dp, vertical = 1.dp),
            ) {
                Text(
                    text = stringResource(R.string.tablet_hud_offset, value),
                    color = Color(0xFFFFB044),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
            }
        }
    }
}

/** A PadTrack-style round glass button with a press-in animation. */
@Composable
private fun RoundButton(
    icon: Int,
    label: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    val reducedMotion = LocalReducedMotion.current
    var pressed by remember { mutableStateOf(false) }
    val scale by androidx.compose.animation.core.animateFloatAsState(
        targetValue = if (pressed) 0.9f else 1f,
        animationSpec = if (reducedMotion) androidx.compose.animation.core.snap() else spring(dampingRatio = 0.5f, stiffness = 900f),
        label = "round_press",
    )
    val borderColor by androidx.compose.animation.animateColorAsState(
        targetValue = if (active) Color(0xA63ECF8E) else Color(0x1FFFFFFF),
        animationSpec = tween(if (reducedMotion) 0 else 180),
        label = "round_border",
    )
    val tint by androidx.compose.animation.animateColorAsState(
        targetValue = if (active) Color(0xFF3ECF8E) else Color(0xFFE2ECF6),
        animationSpec = tween(if (reducedMotion) 0 else 180),
        label = "round_tint",
    )
    Surface(
        shape = CircleShape,
        color = Color(0x1AFFFFFF),
        border = BorderStroke(1.dp, borderColor),
        modifier = Modifier
            .size(44.dp)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(CircleShape)
            .pointerInput(Unit) {
                detectTapGestures(
                    onPress = { pressed = true; tryAwaitRelease(); pressed = false },
                    onTap = { onClick() },
                )
            },
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(
                painter = painterResource(icon),
                contentDescription = label,
                tint = tint,
                modifier = Modifier.size(22.dp),
            )
        }
    }
}

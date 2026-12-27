// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** A single key cap. [widthWeight] is its share of a row; it fills the row's height. */
private val KEY_SHAPE = RoundedCornerShape(7.dp)
private val KEY_GAP = 3.dp

/**
 * The complete keyboard grid: [rows] of [TabletKey]s, each row stretching to fill the height.
 * Keys keep their [TabletKey.weight]; F/J drawing a locating bar, Caps a small LED, and a lit
 * modifier glows so the user can see what is held.
 */
@Composable
fun TabletKeyGrid(
    rows: List<List<TabletKey>>,
    activeMods: Collection<String>,
    capsOn: Boolean,
    modifier: Modifier = Modifier,
    keyPadding: androidx.compose.ui.unit.Dp = 0.dp,
    onPress: (TabletKey) -> Unit,
) {
    Column(
        modifier = modifier.fillMaxSize().padding(keyPadding),
        verticalArrangement = Arrangement.spacedBy(KEY_GAP),
    ) {
        rows.forEach { row ->
            Row(
                modifier = Modifier.fillMaxWidth().weight(1f),
                horizontalArrangement = Arrangement.spacedBy(KEY_GAP),
            ) {
                row.forEach { key ->
                    TabletKeyButton(
                        key = key,
                        activeMods = activeMods,
                        capsOn = capsOn,
                        modifier = Modifier.weight(key.weight).fillMaxHeight(),
                        onPress = onPress,
                    )
                }
            }
        }
    }
}

/** A vertical column of keys (the Surround layout's function strips). */
@Composable
fun TabletKeyColumn(
    keys: List<TabletKey>,
    activeMods: Collection<String>,
    capsOn: Boolean,
    modifier: Modifier = Modifier,
    onPress: (TabletKey) -> Unit,
) {
    Column(
        modifier = modifier.fillMaxHeight(),
        verticalArrangement = Arrangement.spacedBy(KEY_GAP),
    ) {
        keys.forEach { key ->
            TabletKeyButton(
                key = key,
                activeMods = activeMods,
                capsOn = capsOn,
                modifier = Modifier.fillMaxWidth().weight(1f),
                onPress = onPress,
            )
        }
    }
}

@Composable
private fun TabletKeyButton(
    key: TabletKey,
    activeMods: Collection<String>,
    capsOn: Boolean,
    modifier: Modifier,
    onPress: (TabletKey) -> Unit,
) {
    val latestOnPress by rememberUpdatedState(onPress)
    val active = when (key.kind) {
        TabletKeyKind.Modifier -> key.name in activeMods
        TabletKeyKind.Caps -> capsOn
        else -> false
    }
    val accent = MaterialTheme.colorScheme.primary
    val background = when {
        key.kind == TabletKeyKind.Ghost -> Color.Transparent
        active -> accent.copy(alpha = 0.30f)
        key.kind == TabletKeyKind.Modifier || key.kind == TabletKeyKind.Caps || key.kind == TabletKeyKind.Fn ->
            Color.White.copy(alpha = 0.10f)
        else -> Color.White.copy(alpha = 0.16f)
    }
    val label = when (key.icon) {
        TabletKeyIcon.Backspace -> "⌫"
        TabletKeyIcon.Enter -> "⏎"
        TabletKeyIcon.Space -> "空格"
        TabletKeyIcon.Trackpad -> "触控板"
        TabletKeyIcon.None -> key.label
    }
    Box(
        modifier = modifier
            .clip(KEY_SHAPE)
            .background(background)
            .then(
                if (active) Modifier.border(1.dp, accent, KEY_SHAPE) else Modifier,
            )
            .then(
                if (key.kind == TabletKeyKind.Ghost) {
                    Modifier
                } else {
                    Modifier.pointerInput(key) {
                        detectTapGestures(onTap = { latestOnPress(key) })
                    }
                },
            ),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelLarge,
            fontSize = if (key.kind == TabletKeyKind.Named && key.label.length > 3) 10.sp else 13.sp,
            fontWeight = if (key.kind == TabletKeyKind.Letter) FontWeight.Medium else FontWeight.Normal,
            color = if (key.kind == TabletKeyKind.Ghost) Color.Transparent else Color.White.copy(alpha = 0.92f),
            maxLines = 1,
            textAlign = TextAlign.Center,
        )
        if (key.home) {
            // The F/J locating bar, like a real keyboard's raised nub.
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 4.dp)
                    .width(16.dp)
                    .height(2.dp)
                    .background(Color.White.copy(alpha = 0.55f), RoundedCornerShape(1.dp)),
            )
        }
        if (key.kind == TabletKeyKind.Caps) {
            // The Caps LED.
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(4.dp)
                    .size(5.dp)
                    .background(
                        if (capsOn) Color(0xFF6FE3A0) else Color.White.copy(alpha = 0.25f),
                        RoundedCornerShape(3.dp),
                    ),
            )
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.nectarlink.android.R
import kotlin.math.roundToInt

/**
 * The tablet-mode settings panel: the touchpad feel (sensitivity, speed, natural scroll, pointer
 * acceleration, hold-to-drag), the lyrics/cover look, glass theme and the lyric sync nudge. All
 * of it writes straight to shared storage so it survives leaving the screen.
 */
@Composable
fun TabletSettingsSheet(
    prefs: TabletPrefs,
    sensitivity: Float,
    onSensitivity: (Float) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(20.dp),
        color = Color(0xFF14161B).copy(alpha = 0.97f),
    ) {
        Column(
            modifier = Modifier
                .padding(horizontal = 18.dp, vertical = 14.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(stringResource(R.string.tablet_settings_title), color = Color.White, style = MaterialTheme.typography.titleMedium)
                TextButton(onClick = onDismiss) { Text(stringResource(R.string.tablet_settings_done), color = Color(0xFF6FE3A0)) }
            }

            SectionTitle(stringResource(R.string.tablet_settings_section_touchpad))
            SliderRow(
                label = stringResource(R.string.tablet_settings_sensitivity),
                value = sensitivity,
                range = 0.4f..3.0f,
                format = { String.format("%.1f", it) },
                onChange = onSensitivity,
            )
            SliderRow(
                label = stringResource(R.string.tablet_settings_speed),
                value = prefs.speed,
                range = 0.4f..3.0f,
                format = { String.format("%.1f", it) },
                onChange = prefs::updateSpeed,
            )
            SwitchRow(stringResource(R.string.tablet_settings_natural), prefs.naturalScroll, prefs::updateNaturalScroll)
            SwitchRow(stringResource(R.string.tablet_settings_accel), prefs.pointerAccel, prefs::updatePointerAccel)
            SwitchRow(stringResource(R.string.tablet_settings_hold_drag), prefs.holdDrag, prefs::updateHoldDrag)

            SectionTitle(stringResource(R.string.tablet_settings_section_look))
            SwitchRow(stringResource(R.string.tablet_settings_lyrics), prefs.lyricsOn, prefs::updateLyricsOn)
            SwitchRow(stringResource(R.string.tablet_settings_lyrics_centered), prefs.lyricsCentered, prefs::updateLyricsCentered)
            SwitchRow(stringResource(R.string.tablet_settings_cover_bg), prefs.coverBackground, prefs::updateCoverBackground)
            SwitchRow(stringResource(R.string.tablet_settings_glass_dark), prefs.glassDark, prefs::updateGlassDark)

            SectionTitle(stringResource(R.string.tablet_settings_section_sync))
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedButton(onClick = { prefs.updateLyricOffsetSeconds(prefs.lyricOffsetSeconds - 1f) }) {
                    Text(stringResource(R.string.tablet_settings_offset_minus), color = Color.White)
                }
                Text(
                    text = stringResource(R.string.tablet_settings_offset_value, formatOffsetValue(prefs.lyricOffsetSeconds)),
                    color = Color.White.copy(alpha = 0.8f),
                    modifier = Modifier.weight(1f),
                    textAlign = TextAlign.Center,
                )
                OutlinedButton(onClick = { prefs.updateLyricOffsetSeconds(prefs.lyricOffsetSeconds + 1f) }) {
                    Text(stringResource(R.string.tablet_settings_offset_plus), color = Color.White)
                }
                TextButton(onClick = { prefs.updateLyricOffsetSeconds(0f) }) {
                    Text(stringResource(R.string.tablet_settings_offset_reset), color = Color.White)
                }
            }

            Text(
                stringResource(R.string.tablet_settings_gestures),
                color = Color.White.copy(alpha = 0.45f),
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(top = 6.dp),
            )
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text = text,
        color = Color(0xFF6FE3A0),
        style = MaterialTheme.typography.labelLarge,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(top = 8.dp),
    )
}

@Composable
private fun SliderRow(
    label: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    format: (Float) -> String,
    onChange: (Float) -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(label, color = Color.White.copy(alpha = 0.85f), modifier = Modifier.weight(0.9f))
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = onChange,
            valueRange = range,
            modifier = Modifier.weight(2f),
        )
        Text(
            format(value),
            color = Color.White.copy(alpha = 0.7f),
            modifier = Modifier.weight(0.5f),
            textAlign = TextAlign.End,
        )
    }
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onChange(!checked) }
            .padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, color = Color.White.copy(alpha = 0.85f))
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

/** The signed lyric-offset number, without the unit (the resource supplies "s"/"秒"). */
private fun formatOffsetValue(seconds: Float): String {
    val rounded = (seconds * 10f).roundToInt() / 10f
    return when {
        rounded == 0f -> "0"
        rounded > 0f -> "+$rounded"
        else -> "$rounded"
    }
}

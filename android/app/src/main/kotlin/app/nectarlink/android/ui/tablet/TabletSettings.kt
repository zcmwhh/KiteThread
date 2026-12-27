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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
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
                Text("平板模式设置", color = Color.White, style = MaterialTheme.typography.titleMedium)
                TextButton(onClick = onDismiss) { Text("完成", color = Color(0xFF6FE3A0)) }
            }

            SectionTitle("触控板")
            SliderRow(
                label = "灵敏度",
                value = sensitivity,
                range = 0.4f..3.0f,
                format = { String.format("%.1f", it) },
                onChange = onSensitivity,
            )
            SliderRow(
                label = "滚轮速度",
                value = prefs.speed,
                range = 0.4f..3.0f,
                format = { String.format("%.1f", it) },
                onChange = prefs::updateSpeed,
            )
            SwitchRow("自然滚动（手指推内容）", prefs.naturalScroll, prefs::updateNaturalScroll)
            SwitchRow("指针加速", prefs.pointerAccel, prefs::updatePointerAccel)
            SwitchRow("按住拖动（按住 0.3 秒再移动）", prefs.holdDrag, prefs::updateHoldDrag)

            SectionTitle("歌词与外观")
            SwitchRow("滚动歌词", prefs.lyricsOn, prefs::updateLyricsOn)
            SwitchRow("歌词居中", prefs.lyricsCentered, prefs::updateLyricsCentered)
            SwitchRow("封面背景（模糊）", prefs.coverBackground, prefs::updateCoverBackground)
            SwitchRow("黑色毛玻璃", prefs.glassDark, prefs::updateGlassDark)

            SectionTitle("歌词同步")
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedButton(onClick = { prefs.updateLyricOffsetSeconds(prefs.lyricOffsetSeconds - 1f) }) {
                    Text("−1 秒", color = Color.White)
                }
                Text(
                    text = formatOffset(prefs.lyricOffsetSeconds),
                    color = Color.White.copy(alpha = 0.8f),
                    modifier = Modifier.weight(1f),
                    textAlign = TextAlign.Center,
                )
                OutlinedButton(onClick = { prefs.updateLyricOffsetSeconds(prefs.lyricOffsetSeconds + 1f) }) {
                    Text("+1 秒", color = Color.White)
                }
                TextButton(onClick = { prefs.updateLyricOffsetSeconds(0f) }) { Text("清零", color = Color.White) }
            }

            Text(
                "触控板手势：单指移光标 · 轻点左键 · 双击后拖/按住拖 · " +
                    "双指滚动与捏合缩放 · 双指轻点右键 · 三指轻点开始菜单 · 三指上下任务视图/显示桌面 · 三指左右切窗口",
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

private fun formatOffset(seconds: Float): String {
    val rounded = (seconds * 10f).roundToInt() / 10f
    return when {
        rounded == 0f -> "0 秒"
        rounded > 0f -> "+$rounded 秒"
        else -> "$rounded 秒"
    }
}

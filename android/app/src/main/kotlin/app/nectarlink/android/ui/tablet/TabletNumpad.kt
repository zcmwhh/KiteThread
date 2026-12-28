// SPDX-License-Identifier: GPL-3.0-or-later
package app.nectarlink.android.ui.tablet

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * PadTrack's right-hand numeric keypad, exactly its 4×6 grid with the same spans:
 * Esc / Tab / ← Back; Num / * -; 7 8 9 +; 4 5 6; 1 2 3; Enter; 0/Ins · ./Del.
 * The panel is translucent dark glass with faint key caps. [onPress] gets the key's label and
 * the caller resolves it with [numpadAction].
 */
@Composable
fun TabletNumpad(onPress: (String) -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier = modifier
            .fillMaxHeight()
            .clip(shape)
            .background(Color(0xFF0C1218).copy(alpha = 0.86f))
            .border(1.dp, Color(0xFF7896B4).copy(alpha = 0.22f), shape)
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        // Esc | Tab | ← Back
        Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            NumpadKey("Esc", Modifier.weight(1f), onPress)
            NumpadKey("Tab", Modifier.weight(1f), onPress)
            NumpadKey("← Back", Modifier.weight(2f), onPress)
        }
        // Num | / | * | -
        Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            NumpadKey("Num", Modifier.weight(1f), onPress)
            NumpadKey("/", Modifier.weight(1f), onPress)
            NumpadKey("*", Modifier.weight(1f), onPress)
            NumpadKey("-", Modifier.weight(1f), onPress)
        }
        // 7 8 9 | +
        Row(Modifier.fillMaxWidth().weight(2f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Column(Modifier.weight(3f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumpadKey("7", Modifier.weight(1f), onPress)
                    NumpadKey("8", Modifier.weight(1f), onPress)
                    NumpadKey("9", Modifier.weight(1f), onPress)
                }
                Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumpadKey("4", Modifier.weight(1f), onPress)
                    NumpadKey("5", Modifier.weight(1f), onPress)
                    NumpadKey("6", Modifier.weight(1f), onPress)
                }
            }
            NumpadKey("+", Modifier.weight(1f).fillMaxHeight(), onPress)
        }
        // 1 2 3 | Enter (spans the two bottom rows on the right)
        Row(Modifier.fillMaxWidth().weight(2f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Column(Modifier.weight(3f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumpadKey("1", Modifier.weight(1f), onPress)
                    NumpadKey("2", Modifier.weight(1f), onPress)
                    NumpadKey("3", Modifier.weight(1f), onPress)
                }
                Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumpadKey("0 / Ins", Modifier.weight(2f), onPress)
                    NumpadKey(". / Del", Modifier.weight(1f), onPress)
                }
            }
            NumpadKey("Enter", Modifier.weight(1f).fillMaxHeight(), onPress)
        }
    }
}

@Composable
private fun NumpadKey(label: String, modifier: Modifier, onPress: (String) -> Unit) {
    val shape = RoundedCornerShape(9.dp)
    val isFn = label in NumPadFnKeys
    Box(
        modifier = modifier
            .clip(shape)
            .background(Color(0xFF141A22).copy(alpha = 0.55f))
            .border(1.dp, Color.White.copy(alpha = 0.10f), shape)
            .semantics {
                role = Role.Button
                contentDescription = label
            }
            .clickable { onPress(label) },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = if (isFn) Color(0xFF8FA3B8) else Color(0xFFE2ECF6),
            fontSize = if (isFn) 12.sp else 15.sp,
            maxLines = 1,
        )
    }
}

private val NumPadFnKeys = setOf("Esc", "Tab", "← Back", "Num")

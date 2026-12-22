#!/usr/bin/env bash
# Liquid glass look. Run after mods.sh
set -e
P="$HOME/ascend"
UI="$P/app/src/main/java/com/ascend/launcher/ui"

sed -i 's/NavigationBar(windowInsets.*/GlassBar {/' "$UI/App.kt"
sed -i 's/Card(Modifier.fillMaxWidth())/Card(Modifier.fillMaxWidth().glassEdge())/' "$UI/Screens.kt"
sed -i 's/OutlinedCard(Modifier.fillMaxWidth())/OutlinedCard(Modifier.fillMaxWidth().glassEdge())/' "$UI/Discover.kt"
sed -i 's/modifier = Modifier.fillMaxWidth()) {/modifier = Modifier.fillMaxWidth().glassEdge()) {/' "$UI/Screens.kt"

cat > "$UI/Theme.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

private val ink = Color(0xFFF4F7FF)

private val colors = darkColorScheme(
    primary = Color(0xFF9BE7FF),
    onPrimary = Color(0xFF052433),
    secondary = Color(0xFFFFD27A),
    secondaryContainer = Color(0x40FFFFFF),
    onSecondaryContainer = ink,
    background = Color.Transparent,
    onBackground = ink,
    surface = Color.Transparent,
    onSurface = ink,
    onSurfaceVariant = Color(0xFFC9D2EA),
    surfaceContainer = Color(0x14FFFFFF),
    surfaceContainerHigh = Color(0xF2222A48),
    surfaceContainerHighest = Color(0x1FFFFFFF),
    outline = Color(0x66FFFFFF),
    outlineVariant = Color(0x33FFFFFF),
)

private val shapes = Shapes(
    small = RoundedCornerShape(20.dp),
    medium = RoundedCornerShape(28.dp),
    extraLarge = RoundedCornerShape(36.dp),
)

@Composable
fun AscendTheme(content: @Composable () -> Unit) =
    MaterialTheme(colorScheme = colors, shapes = shapes) {
        Box(Modifier.fillMaxSize().background(Color(0xFF0A0E22)).drawBehind {
            fun glow(color: Color, x: Float, y: Float, r: Float) {
                val center = Offset(size.width * x, size.height * y)
                val radius = size.width * r
                drawCircle(Brush.radialGradient(listOf(color, Color.Transparent),
                    center, radius), radius, center)
            }
            glow(Color(0xCC3D5AFE), 0.05f, 0.12f, 0.9f)
            glow(Color(0x99B14CFF), 1.0f, 0.45f, 0.85f)
            glow(Color(0x9900C9B7), 0.15f, 0.92f, 0.95f)
        }) {
            CompositionLocalProvider(LocalContentColor provides ink, content = content)
        }
    }
EOF

cat > "$UI/Glass.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.NavigationBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

private val edge = Brush.linearGradient(
    listOf(Color(0x99FFFFFF), Color(0x14FFFFFF), Color(0x55FFFFFF)))
private val sheen = Brush.verticalGradient(listOf(Color(0x33FFFFFF), Color(0x12FFFFFF)))

fun Modifier.glassEdge(radius: Dp = 28.dp) = border(1.dp, edge, RoundedCornerShape(radius))

@Composable
fun GlassBar(content: @Composable RowScope.() -> Unit) {
    val shape = RoundedCornerShape(40.dp)
    Box(Modifier.navigationBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp)
        .clip(shape).background(sheen).glassEdge(40.dp)) {
        NavigationBar(containerColor = Color.Transparent,
            windowInsets = WindowInsets(left = 8.dp, right = 8.dp), content = content)
    }
}
EOF

cd "$P"
./gradlew assembleDebug --no-daemon

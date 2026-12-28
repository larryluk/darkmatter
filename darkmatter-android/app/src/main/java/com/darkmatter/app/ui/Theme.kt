package com.darkmatter.app.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

data class DmColors(
    val bg: Color,
    val surface: Color,
    val surface2: Color,
    val surface3: Color,
    val line: Color,
    val line2: Color,
    val text: Color,
    val text2: Color,
    val text3: Color,
    val accent: Color,
    val accentSolid: Color,
    val accentSoft: Color,
    val ok: Color,
    val okDot: Color,
    val okSoft: Color,
    val warn: Color,
    val warnDot: Color,
    val warnSoft: Color,
    val danger: Color,
    val dangerSoft: Color,
    val segOn: Color,
    val scrim: Color,
    val toastBg: Color,
    val toastFg: Color
)

val LightDmColors = DmColors(
    bg = Color(0xFFF3F4F6),
    surface = Color(0xFFFFFFFF),
    surface2 = Color(0xFFF3F4F6),
    surface3 = Color(0xFFE7EAEE),
    line = Color(0xFFE4E7EB),
    line2 = Color(0xFFD3D8DE),
    text = Color(0xFF15181C),
    text2 = Color(0xFF56606B),
    text3 = Color(0xFF66707C),
    accent = Color(0xFF0A59F7),
    accentSolid = Color(0xFF0A59F7),
    accentSoft = Color(0xFFE8EFFE),
    ok = Color(0xFF07733D),
    okDot = Color(0xFF10A35C),
    okSoft = Color(0xFFE3F5EB),
    warn = Color(0xFF8F5300),
    warnDot = Color(0xFFD98A00),
    warnSoft = Color(0xFFFDF1DC),
    danger = Color(0xFFBF3030),
    dangerSoft = Color(0xFFFCE9E9),
    segOn = Color(0xFFFFFFFF),
    scrim = Color(0x610F1216),
    toastBg = Color(0xFF1B1F24),
    toastFg = Color(0xFFFFFFFF)
)

val DarkDmColors = DmColors(
    bg = Color(0xFF0D0F12),
    surface = Color(0xFF16191D),
    surface2 = Color(0xFF1E2227),
    surface3 = Color(0xFF2A2F36),
    line = Color(0xFF262B31),
    line2 = Color(0xFF363C45),
    text = Color(0xFFE9ECEF),
    text2 = Color(0xFF9BA5B1),
    text3 = Color(0xFF7C8693),
    accent = Color(0xFF5B93FF),
    accentSolid = Color(0xFF2F6FF0),
    accentSoft = Color(0xFF172744),
    ok = Color(0xFF34C77B),
    okDot = Color(0xFF34C77B),
    okSoft = Color(0xFF12291E),
    warn = Color(0xFFF0A43A),
    warnDot = Color(0xFFF0A43A),
    warnSoft = Color(0xFF2C2212),
    danger = Color(0xFFF26D6D),
    dangerSoft = Color(0xFF2E1A1A),
    segOn = Color(0xFF2C323A),
    scrim = Color(0x94000000),
    toastBg = Color(0xFFE9ECEF),
    toastFg = Color(0xFF111418)
)

val LocalDmColors = staticCompositionLocalOf { LightDmColors }
val LocalDmDark = staticCompositionLocalOf { false }

@Composable
fun DmTheme(themeMode: String, content: @Composable () -> Unit) {
    val systemDark = isSystemInDarkTheme()
    val dark = when (themeMode) {
        "light" -> false
        "dark" -> true
        else -> systemDark
    }
    CompositionLocalProvider(
        LocalDmColors provides if (dark) DarkDmColors else LightDmColors,
        LocalDmDark provides dark
    ) { content() }
}

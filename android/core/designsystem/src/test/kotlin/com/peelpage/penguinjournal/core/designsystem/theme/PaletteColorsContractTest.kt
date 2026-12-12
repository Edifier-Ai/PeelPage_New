package com.peelpage.penguinjournal.core.designsystem.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Locale

class PaletteColorsContractTest {
    private fun locateSharedColorsJson(): File {
        var dir: File? = File(System.getProperty("user.dir") ?: ".").canonicalFile
        while (dir != null) {
            val candidate = File(dir, "shared/colors.json")
            if (candidate.isFile) return candidate
            dir = dir.parentFile
        }
        error("Could not locate shared/colors.json from ${System.getProperty("user.dir")}")
    }

    private fun Color.toHexArgb(): String =
        String.format(Locale.US, "0x%08X", toArgb())

    @Test
    fun paletteMatchesSharedColorsJsonExactly() {
        val raw = locateSharedColorsJson().readText(Charsets.UTF_8)
        val spec = PeelColors.parseSharedColorsJson(raw)
        assertTrue("shared/colors.json must not be empty", spec.isNotEmpty())

        val lightMap = LightPeelColors.sharedTokenColors()
        val darkMap = DarkPeelColors.sharedTokenColors()
        assertEquals("LightPeelColors token set mismatch", spec.keys, lightMap.keys)
        assertEquals("DarkPeelColors token set mismatch", spec.keys, darkMap.keys)

        for ((token, pair) in spec) {
            assertEquals(
                "Light token '$token' hex mismatch",
                pair.light.uppercase().replace("0X", "0x"),
                lightMap.getValue(token).toHexArgb()
            )
            assertEquals(
                "Dark token '$token' hex mismatch",
                pair.dark.uppercase().replace("0X", "0x"),
                darkMap.getValue(token).toHexArgb()
            )
            assertEquals(
                "Light byTokenName('$token') mismatch",
                lightMap.getValue(token),
                LightPeelColors.byTokenName(token)
            )
            assertEquals(
                "Dark byTokenName('$token') mismatch",
                darkMap.getValue(token),
                DarkPeelColors.byTokenName(token)
            )
        }

        assertEquals(LightPeelColors, PeelColors.fromSharedColorsJson(raw, isDark = false))
        assertEquals(DarkPeelColors, PeelColors.fromSharedColorsJson(raw, isDark = true))
    }
}

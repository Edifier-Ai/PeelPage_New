package com.peelpage.penguinjournal.core.designsystem.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class SharedColorPair(
    val light: String,
    val dark: String
)

@Immutable
data class PeelColors(
    val isDark: Boolean,
    val coral: Color,
    val fish: Color,
    val lavender: Color,
    val polar: Color,
    val sage: Color,
    val canvas: Color,
    val elevated: Color,
    val surface: Color,
    val line: Color,
    val butterSoft: Color,
    val cottageGlow: Color,
    val glacierSoft: Color,
    val ink: Color,
    val inkSecondary: Color,
    val inkTertiary: Color,
    val lavenderSoft: Color,
    val paperCream: Color,
    val kraft: Color,
    val penguinEyeInk: Color,
    val sageSoft: Color,
    val shadow: Color,
    val staticPaperInk: Color,
    val stickerWhite: Color,
    val stitchLine: Color,
    val waxSage: Color,
    val woodDark: Color,
    val woodWarm: Color,
    val woodWalnut: Color,
    val buttonPrimary: Color,
    val buttonSage: Color,
    val buttonDanger: Color
) {
    /** Canonical mapping matching every semantic token key in `shared/colors.json`. */
    fun sharedTokenColors(): Map<String, Color> = linkedMapOf(
        "accentCoralSoft" to coral,
        "accentFishGold" to fish,
        "accentLavender" to lavender,
        "accentPolarBlue" to polar,
        "accentSage" to sage,
        "bgCanvas" to canvas,
        "bgElevated" to elevated,
        "bgSurface" to surface,
        "borderSubtle" to line,
        "butterSoft" to butterSoft,
        "cottageGlow" to cottageGlow,
        "glacierSoft" to glacierSoft,
        "inkPrimary" to ink,
        "inkSecondary" to inkSecondary,
        "inkTertiary" to inkTertiary,
        "lavenderSoft" to lavenderSoft,
        "paperCream" to paperCream,
        "paperKraft" to kraft,
        "penguinEyeInk" to penguinEyeInk,
        "sageSoft" to sageSoft,
        "shadowWarm" to shadow,
        "staticPaperInk" to staticPaperInk,
        "stickerBorderWhite" to stickerWhite,
        "stitchLine" to stitchLine,
        "waxSage" to waxSage,
        "woodDark" to woodDark,
        "woodWarm" to woodWarm
    )

    fun byTokenName(name: String): Color = when (name) {
        "accentCoralSoft", "coral" -> coral
        "accentFishGold", "fish" -> fish
        "accentLavender", "lavender" -> lavender
        "accentPolarBlue", "polar" -> polar
        "accentSage", "sage" -> sage
        "bgCanvas", "canvas" -> canvas
        "bgElevated", "elevated" -> elevated
        "bgSurface", "surface" -> surface
        "borderSubtle", "line" -> line
        "butterSoft", "butter" -> butterSoft
        "cottageGlow" -> cottageGlow
        "glacierSoft", "glacier" -> glacierSoft
        "inkPrimary", "ink" -> ink
        "inkSecondary" -> inkSecondary
        "inkTertiary" -> inkTertiary
        "lavenderSoft" -> lavenderSoft
        "paperCream" -> paperCream
        "paperKraft", "kraft" -> kraft
        "penguinEyeInk" -> penguinEyeInk
        "sageSoft" -> sageSoft
        "shadowWarm", "shadow" -> shadow
        "staticPaperInk" -> staticPaperInk
        "stickerBorderWhite", "stickerWhite" -> stickerWhite
        "stitchLine" -> stitchLine
        "waxSage" -> waxSage
        "woodDark" -> woodDark
        "woodWarm", "wood" -> woodWarm
        else -> glacierSoft
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun parseSharedColorsJson(rawJson: String): Map<String, SharedColorPair> =
            json.decodeFromString<Map<String, SharedColorPair>>(rawJson)

        fun fromSharedColorsJson(rawJson: String, isDark: Boolean): PeelColors {
            val tokens = parseSharedColorsJson(rawJson)
            fun colorFor(token: String): Color {
                val pair = requireNotNull(tokens[token]) {
                    "Missing color token '$token' in shared/colors.json"
                }
                val hex = (if (isDark) pair.dark else pair.light)
                    .removePrefix("0x")
                    .removePrefix("0X")
                return Color(hex.toLong(16))
            }
            val defaults = if (isDark) DarkPeelColors else LightPeelColors
            return PeelColors(
                isDark = isDark,
                coral = colorFor("accentCoralSoft"),
                fish = colorFor("accentFishGold"),
                lavender = colorFor("accentLavender"),
                polar = colorFor("accentPolarBlue"),
                sage = colorFor("accentSage"),
                canvas = colorFor("bgCanvas"),
                elevated = colorFor("bgElevated"),
                surface = colorFor("bgSurface"),
                line = colorFor("borderSubtle"),
                butterSoft = colorFor("butterSoft"),
                cottageGlow = colorFor("cottageGlow"),
                glacierSoft = colorFor("glacierSoft"),
                ink = colorFor("inkPrimary"),
                inkSecondary = colorFor("inkSecondary"),
                inkTertiary = colorFor("inkTertiary"),
                lavenderSoft = colorFor("lavenderSoft"),
                paperCream = colorFor("paperCream"),
                kraft = colorFor("paperKraft"),
                penguinEyeInk = colorFor("penguinEyeInk"),
                sageSoft = colorFor("sageSoft"),
                shadow = colorFor("shadowWarm"),
                staticPaperInk = colorFor("staticPaperInk"),
                stickerWhite = colorFor("stickerBorderWhite"),
                stitchLine = colorFor("stitchLine"),
                waxSage = colorFor("waxSage"),
                woodDark = colorFor("woodDark"),
                woodWarm = colorFor("woodWarm"),
                woodWalnut = defaults.woodWalnut,
                buttonPrimary = defaults.buttonPrimary,
                buttonSage = defaults.buttonSage,
                buttonDanger = defaults.buttonDanger
            )
        }
    }
}

val LightPeelColors = PeelColors(
    isDark = false,
    coral = Color(0xFFE08E7E),
    fish = Color(0xFFE6B86A),
    lavender = Color(0xFF9B8CC4),
    polar = Color(0xFF1F4F75),
    sage = Color(0xFF8FB399),
    canvas = Color(0xFFFAF7F2),
    elevated = Color(0xFFF3EDE3),
    surface = Color(0xFFFFFFFF),
    line = Color(0xFFE8DFD3),
    butterSoft = Color(0xFFF8EFD4),
    cottageGlow = Color(0xFFFFE6A8),
    glacierSoft = Color(0xFFE4F0F6),
    ink = Color(0xFF3B332F),
    inkSecondary = Color(0xFF7E726B),
    inkTertiary = Color(0xFFB2A79F),
    lavenderSoft = Color(0xFFE6E0F2),
    paperCream = Color(0xFFFAF5EA),
    kraft = Color(0xFFDBC29E),
    penguinEyeInk = Color(0xFF26201B),
    sageSoft = Color(0xFFE3EFE6),
    shadow = Color(0xFF3D322C),
    staticPaperInk = Color(0xFF2B241E),
    stickerWhite = Color(0xFFFFFDF9),
    stitchLine = Color(0xFFC7B8A5),
    waxSage = Color(0xFF8AA889),
    woodDark = Color(0xFF9E7550),
    woodWarm = Color(0xFFD9B48B),
    woodWalnut = Color(0xFF3D2E21),
    buttonPrimary = Color(0xFF7A68AA),
    buttonSage = Color(0xFF58775A),
    buttonDanger = Color(0xFFB95A4E)
)

val DarkPeelColors = PeelColors(
    isDark = true,
    coral = Color(0xFFE69B8C),
    fish = Color(0xFFEBC27A),
    lavender = Color(0xFFB2A5D8),
    polar = Color(0xFFB5DAF1),
    sage = Color(0xFF9FC0A8),
    canvas = Color(0xFF1C1A19),
    elevated = Color(0xFF302C29),
    surface = Color(0xFF262321),
    line = Color(0xFF383330),
    butterSoft = Color(0xFF3A3428),
    cottageGlow = Color(0xFF7A6332),
    glacierSoft = Color(0xFF2A343C),
    ink = Color(0xFFF2ECE4),
    inkSecondary = Color(0xFFABA098),
    inkTertiary = Color(0xFF6F6660),
    lavenderSoft = Color(0xFF3A3448),
    paperCream = Color(0xFF22201C),
    kraft = Color(0xFF6B5744),
    penguinEyeInk = Color(0xFF26201B),
    sageSoft = Color(0xFF2C3832),
    shadow = Color(0xFF3D322C),
    staticPaperInk = Color(0xFF2B241E),
    stickerWhite = Color(0xFFF4EFE6),
    stitchLine = Color(0xFF4A433B),
    waxSage = Color(0xFFBEE2C0),
    woodDark = Color(0xFFC8B094),
    woodWarm = Color(0xFF4A3A2B),
    woodWalnut = Color(0xFF3D2E21),
    buttonPrimary = Color(0xFF6E5C99),
    buttonSage = Color(0xFF4F6A51),
    buttonDanger = Color(0xFFB95A4E)
)

val LocalPeelColors = staticCompositionLocalOf { LightPeelColors }

object Palette {
    val current: PeelColors
        @Composable
        @ReadOnlyComposable
        get() = LocalPeelColors.current
}

object PenguinMochiPalette {
    val outlineInk = Color(0xFF5E4F4B)
    val beakInk = Color(0xF56A5850)
    val innerDividerInk = Color(0xC77A6B66)
    val eyeEspresso = Color(0xFF483833)
    val catchlightCream = Color(0xF5FFFDF6)
    val coatTop = Color(0xFFBEB8D1)
    val coatMid = Color(0xFFB3ADC6)
    val coatHip = Color(0xFFA099B6)
    val crownHighlight = Color(0xD6E0DBF0)
    val bellyCream = Color(0xFFFBF8F0)
    val bellyWarmShade = Color(0xEBECDFCD)
    val footGoldTop = Color(0xFFF7CD93)
    val footGoldBottom = Color(0xFFEEBB7A)
    val beakGold = Color(0xFFF6CA8F)
    val beakHighlight = Color(0xA6FEEBCC)
    val mouthCoral = Color(0xFFD28076)
    val tonguePink = Color(0xFFF6B0A8)
    val blushRose = Color(0xFFF4A09C)
}

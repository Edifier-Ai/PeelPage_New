package com.peelpage.penguinjournal.core.designsystem.theme

import android.content.Context
import android.graphics.Typeface
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

val LocalLanguageCode = staticCompositionLocalOf { "en" }
val LocalQuietMode = staticCompositionLocalOf { false }

class BundledFonts(
    val patrickHand: FontFamily,
    val gaegu: FontFamily
) {
    companion object {
        @Volatile
        private var cached: BundledFonts? = null

        fun load(context: Context): BundledFonts {
            cached?.let { return it }
            val assets = context.applicationContext.assets
            val patrick = runCatching {
                FontFamily(Typeface.createFromAsset(assets, "fonts/PatrickHand-Regular.ttf"))
            }.getOrDefault(FontFamily.SansSerif)
            val gaegu = runCatching {
                FontFamily(Typeface.createFromAsset(assets, "fonts/Gaegu-Bold.ttf"))
            }.getOrDefault(FontFamily.SansSerif)
            return BundledFonts(patrick, gaegu).also { cached = it }
        }
    }
}

val LocalBundledFonts = staticCompositionLocalOf {
    BundledFonts(FontFamily.SansSerif, FontFamily.SansSerif)
}

object PeelTypography {
    val isActiveLanguageCJK: Boolean
        @Composable
        @ReadOnlyComposable
        get() {
            val lang = LocalLanguageCode.current.lowercase()
            return lang.startsWith("zh") || lang.startsWith("ja") || lang.startsWith("ko")
        }

    @Composable
    @ReadOnlyComposable
    fun handwritten(sizeSp: Float, fallbackWeight: FontWeight = FontWeight.SemiBold): TextStyle {
        val cjk = isActiveLanguageCJK
        val fonts = LocalBundledFonts.current
        return TextStyle(
            fontFamily = if (cjk) FontFamily.SansSerif else fonts.patrickHand,
            fontWeight = if (cjk) fallbackWeight else FontWeight.Normal,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * 1.28f).sp
        )
    }

    @Composable
    @ReadOnlyComposable
    fun playfulNote(sizeSp: Float, fallbackWeight: FontWeight = FontWeight.Medium): TextStyle {
        val cjk = isActiveLanguageCJK
        val fonts = LocalBundledFonts.current
        return TextStyle(
            fontFamily = if (cjk) FontFamily.SansSerif else fonts.gaegu,
            fontWeight = if (cjk) fallbackWeight else FontWeight.Bold,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * 1.32f).sp
        )
    }

    val displayTitle: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(32f, FontWeight.Bold)

    val pageTitle: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(28f, FontWeight.Bold)

    val sectionTitle: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(23f, FontWeight.SemiBold)

    val cardTitle: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(20f, FontWeight.SemiBold)

    val handwrittenDate: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(22f, FontWeight.SemiBold)

    val handwrittenStat: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(27f, FontWeight.Bold).copy(
            fontFeatureSettings = if (isActiveLanguageCJK) "tnum" else null
        )

    val handwrittenNote: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = playfulNote(18f, FontWeight.Medium)

    val bubbleText: TextStyle
        @Composable
        @ReadOnlyComposable
        get() = handwritten(17f, FontWeight.Medium)

    fun body(sizeSp: Float = 16.5f, weight: FontWeight = FontWeight.Normal): TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = weight,
        fontSize = sizeSp.sp,
        lineHeight = (sizeSp * 1.38f).sp
    )

    fun caption(sizeSp: Float = 12.5f, weight: FontWeight = FontWeight.Normal): TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = weight,
        fontSize = sizeSp.sp,
        lineHeight = (sizeSp * 1.32f).sp
    )

    val fishDigits: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 15.sp,
        fontFeatureSettings = "tnum"
    )

    @Composable
    @ReadOnlyComposable
    fun journalFont(
        fontId: String?,
        sizeSp: Float = 16f,
        lineSpacingSp: Float = 8f,
        isBold: Boolean = false,
        isItalic: Boolean = false
    ): TextStyle {
        val cjk = isActiveLanguageCJK
        val fonts = LocalBundledFonts.current
        val family = when (fontId) {
            "noteworthy" -> if (cjk) FontFamily.SansSerif else fonts.gaegu
            "script" -> if (cjk) FontFamily.Serif else fonts.patrickHand
            "avenir" -> FontFamily.Serif
            "system", "rounded", null -> FontFamily.SansSerif
            else -> FontFamily.SansSerif
        }
        return TextStyle(
            fontFamily = family,
            fontWeight = if (isBold) FontWeight.Bold else FontWeight.Normal,
            fontStyle = if (isItalic) FontStyle.Italic else FontStyle.Normal,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp + lineSpacingSp).sp
        )
    }
}

@Composable
fun PeelTheme(
    languageCode: String = "en",
    quietMode: Boolean = false,
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit
) {
    val context = LocalContext.current
    val fonts = remember(context) { BundledFonts.load(context) }
    val colors = if (darkTheme) DarkPeelColors else LightPeelColors
    val materialScheme = if (darkTheme) {
        darkColorScheme(
            primary = colors.lavender,
            secondary = colors.waxSage,
            tertiary = colors.coral,
            background = colors.canvas,
            surface = colors.surface,
            surfaceVariant = colors.elevated,
            onPrimary = colors.stickerWhite,
            onBackground = colors.ink,
            onSurface = colors.ink,
            outline = colors.line
        )
    } else {
        lightColorScheme(
            primary = colors.lavender,
            secondary = colors.waxSage,
            tertiary = colors.coral,
            background = colors.canvas,
            surface = colors.surface,
            surfaceVariant = colors.elevated,
            onPrimary = colors.stickerWhite,
            onBackground = colors.ink,
            onSurface = colors.ink,
            outline = colors.line
        )
    }

    CompositionLocalProvider(
        LocalPeelColors provides colors,
        LocalLanguageCode provides languageCode,
        LocalQuietMode provides quietMode,
        LocalBundledFonts provides fonts
    ) {
        MaterialTheme(
            colorScheme = materialScheme,
            content = content
        )
    }
}

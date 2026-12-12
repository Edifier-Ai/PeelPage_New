package com.peelpage.penguinjournal.core.designsystem.motion

import android.content.Context
import android.provider.Settings
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import kotlin.math.PI

object PeelMotion {
    enum class Preset {
        SNAPPY,
        BOUNCY,
        GENTLE,
        PEEL
    }

    // Why: SwiftUI spring(response, dampingFraction) maps to Hooke stiffness = (2 * pi / response)^2
    private fun stiffnessFromResponse(response: Float): Float {
        val omega = (2.0 * PI / response.toDouble()).toFloat()
        return omega * omega
    }

    val SnappyStiffness: Float = stiffnessFromResponse(0.28f)
    val BouncyStiffness: Float = stiffnessFromResponse(0.42f)
    val GentleStiffness: Float = stiffnessFromResponse(0.65f)
    val PeelEasing = CubicBezierEasing(0.22f, 1.0f, 0.36f, 1.0f)
    val FlightEasing = CubicBezierEasing(0.22f, 0.85f, 0.35f, 1.0f)

    fun <T> snappy(): AnimationSpec<T> = spring(dampingRatio = 0.78f, stiffness = SnappyStiffness)
    fun <T> bouncy(): AnimationSpec<T> = spring(dampingRatio = 0.58f, stiffness = BouncyStiffness)
    fun <T> gentle(): AnimationSpec<T> = spring(dampingRatio = 0.88f, stiffness = GentleStiffness)
    fun <T> peel(): AnimationSpec<T> = tween(durationMillis = 480, easing = PeelEasing)
    fun <T> quietFade(): AnimationSpec<T> = tween(durationMillis = 150, easing = FastOutSlowInEasing)

    fun <T> spec(
        preset: Preset,
        reduceMotion: Boolean = false,
        quietMode: Boolean = false,
        subtleFadeInQuietMode: Boolean = false
    ): AnimationSpec<T> {
        if (reduceMotion) return snap()
        if (quietMode) return if (subtleFadeInQuietMode) quietFade() else snap()
        return when (preset) {
            Preset.SNAPPY -> snappy()
            Preset.BOUNCY -> bouncy()
            Preset.GENTLE -> gentle()
            Preset.PEEL -> peel()
        }
    }

    fun isSystemReduceMotionEnabled(context: Context): Boolean {
        val scale = runCatching {
            Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
        }.getOrDefault(1f)
        return scale <= 0.01f
    }

    fun allowsAmbientMotion(reduceMotion: Boolean, quietMode: Boolean): Boolean =
        !reduceMotion && !quietMode
}

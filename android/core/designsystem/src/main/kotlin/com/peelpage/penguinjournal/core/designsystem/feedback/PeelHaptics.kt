package com.peelpage.penguinjournal.core.designsystem.feedback

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

object PeelHaptics {
    @Volatile
    var isQuietMode: Boolean = false

    private val scope = CoroutineScope(Dispatchers.Main)

    private fun vibrator(context: Context): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    private fun supportsPrimitive(vib: Vibrator, primitiveId: Int): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            runCatching { vib.areAllPrimitivesSupported(primitiveId) }.getOrDefault(false)

    fun selection(context: Context) {
        if (isQuietMode) return
        val vib = vibrator(context) ?: return
        if (!vib.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            supportsPrimitive(vib, VibrationEffect.Composition.PRIMITIVE_TICK)
        ) {
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.5f)
                .compose()
            vib.vibrate(effect)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            vib.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
        }
    }

    fun soft(context: Context, intensity: Float = 0.7f) {
        if (isQuietMode) return
        val vib = vibrator(context) ?: return
        if (!vib.hasVibrator()) return
        val clamped = intensity.coerceIn(0.1f, 1.0f)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            supportsPrimitive(vib, VibrationEffect.Composition.PRIMITIVE_LOW_TICK)
        ) {
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, clamped)
                .compose()
            vib.vibrate(effect)
        } else {
            val amp = (clamped * 90f).toInt().coerceIn(1, 255)
            vib.vibrate(VibrationEffect.createOneShot(14L, amp))
        }
    }

    fun solid(context: Context, intensity: Float = 0.9f) {
        if (isQuietMode) return
        val vib = vibrator(context) ?: return
        if (!vib.hasVibrator()) return
        val clamped = intensity.coerceIn(0.1f, 1.0f)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            supportsPrimitive(vib, VibrationEffect.Composition.PRIMITIVE_CLICK)
        ) {
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, clamped)
                .compose()
            vib.vibrate(effect)
        } else {
            val amp = (clamped * 200f).toInt().coerceIn(1, 255)
            vib.vibrate(VibrationEffect.createOneShot(24L, amp))
        }
    }

    fun ratchetTick(context: Context) {
        if (isQuietMode) return
        val vib = vibrator(context) ?: return
        if (!vib.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            supportsPrimitive(vib, VibrationEffect.Composition.PRIMITIVE_TICK)
        ) {
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.45f)
                .compose()
            vib.vibrate(effect)
        } else {
            vib.vibrate(VibrationEffect.createOneShot(10L, 80))
        }
    }

    fun petPurr(context: Context) {
        if (isQuietMode) return
        soft(context, 0.35f)
    }

    fun celebrate(context: Context) {
        if (isQuietMode) return
        solid(context, 0.85f)
        val appCtx = context.applicationContext
        scope.launch {
            delay(120L)
            soft(appCtx, 0.65f)
        }
    }
}

package com.peelpage.penguinjournal.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.util.LruCache
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

internal enum class WidgetMiniIcon {
    HEART,
    FLAME,
    FISH,
    CHECK,
    PENCIL,
    QUOTE
}

internal object WidgetArtworkRenderer {
    private val cache = object : LruCache<String, Bitmap>(64) {}

    private const val OUTLINE_INK = 0xFF5E4F4B.toInt()
    private const val INNER_DIVIDER = 0xB87A6B66.toInt()
    private const val EYE_ESPRESSO = 0xFF483833.toInt()
    private const val CATCHLIGHT = 0xF5FFFDF6.toInt()
    private const val COAT_TOP = 0xFFBEB8D1.toInt()
    private const val COAT_MID = 0xFFB3ADC6.toInt()
    private const val COAT_HIP = 0xFFA099B6.toInt()
    private const val CROWN_HIGHLIGHT = 0xE0E0DBF0.toInt()
    private const val BELLY_CREAM = 0xFFFBF8F0.toInt()
    private const val BEAK_GOLD = 0xFFF6CA8F.toInt()
    private const val MOUTH_CORAL = 0xFFD28076.toInt()
    private const val BLUSH_ROSE = 0xA8F4A09C.toInt()
    private const val SCARF_SAGE = 0xFF8EAC90.toInt()
    private const val SCARF_CORAL = 0xFFE28A7C.toInt()
    private const val SCARF_RIB = 0xA6F8F2E4.toInt()
    private const val STICKER_BACKING = 0xFFFDFBF6.toInt()
    private const val STICKER_RIM = 0xFFD6C9B5.toInt()

    fun penguinBadge(mood: String, sizePx: Int = 128): Bitmap {
        val lower = mood.lowercase(Locale.US)
        val key = "penguin:$lower:$sizePx"
        cache.get(key)?.let { return it }

        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val w = sizePx.toFloat()
        val h = sizePx.toFloat()
        val cx = w * 0.5f
        val strokeW = max(1.6f, w * 0.036f)
        val thinW = max(1.2f, w * 0.022f)

        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        val bgRect = RectF(w * 0.03f, h * 0.03f, w * 0.97f, h * 0.97f)
        fillPaint.color = STICKER_BACKING
        canvas.drawOval(bgRect, fillPaint)

        for (sgn in floatArrayOf(-1f, 1f)) {
            val wing = Path().apply {
                moveTo(cx + sgn * w * 0.25f, h * 0.47f)
                quadTo(cx + sgn * w * 0.42f, h * 0.50f, cx + sgn * w * 0.41f, h * 0.63f)
                quadTo(cx + sgn * w * 0.36f, h * 0.71f, cx + sgn * w * 0.26f, h * 0.67f)
                close()
            }
            fillPaint.color = COAT_MID
            canvas.drawPath(wing, fillPaint)
            strokePaint.color = OUTLINE_INK
            strokePaint.strokeWidth = strokeW
            canvas.drawPath(wing, strokePaint)
        }

        val coat = Path().apply {
            moveTo(cx, h * 0.13f)
            cubicTo(cx + w * 0.21f, h * 0.13f, cx + w * 0.30f, h * 0.26f, cx + w * 0.31f, h * 0.42f)
            cubicTo(cx + w * 0.34f, h * 0.67f, cx + w * 0.24f, h * 0.86f, cx, h * 0.86f)
            cubicTo(cx - w * 0.24f, h * 0.86f, cx - w * 0.34f, h * 0.67f, cx - w * 0.31f, h * 0.42f)
            cubicTo(cx - w * 0.30f, h * 0.26f, cx - w * 0.21f, h * 0.13f, cx, h * 0.13f)
            close()
        }
        val coatPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                cx,
                h * 0.13f,
                cx,
                h * 0.86f,
                intArrayOf(COAT_TOP, COAT_MID, COAT_HIP),
                floatArrayOf(0f, 0.58f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawPath(coat, coatPaint)

        val shine = Path().apply {
            moveTo(cx - w * 0.20f, h * 0.27f)
            quadTo(cx - w * 0.15f, h * 0.19f, cx - w * 0.05f, h * 0.17f)
        }
        strokePaint.color = CROWN_HIGHLIGHT
        strokePaint.strokeWidth = max(1.8f, w * 0.038f)
        canvas.drawPath(shine, strokePaint)

        val belly = Path().apply {
            moveTo(cx, h * 0.36f)
            cubicTo(cx + w * 0.05f, h * 0.24f, cx + w * 0.25f, h * 0.25f, cx + w * 0.23f, h * 0.44f)
            cubicTo(cx + w * 0.25f, h * 0.66f, cx + w * 0.18f, h * 0.84f, cx, h * 0.84f)
            cubicTo(cx - w * 0.18f, h * 0.84f, cx - w * 0.25f, h * 0.66f, cx - w * 0.23f, h * 0.44f)
            cubicTo(cx - w * 0.25f, h * 0.25f, cx - w * 0.05f, h * 0.24f, cx, h * 0.36f)
            close()
        }
        fillPaint.color = BELLY_CREAM
        canvas.drawPath(belly, fillPaint)
        strokePaint.color = INNER_DIVIDER
        strokePaint.strokeWidth = thinW
        canvas.drawPath(belly, strokePaint)

        strokePaint.color = OUTLINE_INK
        strokePaint.strokeWidth = strokeW
        canvas.drawPath(coat, strokePaint)

        fillPaint.color = BLUSH_ROSE
        canvas.drawOval(RectF(cx - w * 0.22f, h * 0.44f, cx - w * 0.11f, h * 0.505f), fillPaint)
        canvas.drawOval(RectF(cx + w * 0.11f, h * 0.44f, cx + w * 0.22f, h * 0.505f), fillPaint)

        drawPenguinEyes(canvas, cx, w, h, lower, fillPaint, strokePaint)
        drawPenguinBeakAndScarf(canvas, cx, w, h, lower, thinW, fillPaint, strokePaint)

        strokePaint.color = STICKER_RIM
        strokePaint.strokeWidth = max(1.2f, w * 0.018f)
        canvas.drawOval(bgRect, strokePaint)

        cache.put(key, bmp)
        return bmp
    }

    private fun drawPenguinEyes(
        canvas: Canvas,
        cx: Float,
        w: Float,
        h: Float,
        lower: String,
        fillPaint: Paint,
        strokePaint: Paint
    ) {
        val eyeY = h * 0.385f
        val eyeXs = floatArrayOf(cx - w * 0.125f, cx + w * 0.125f)

        if (lower.contains("happy") || lower.contains("cozy")) {
            strokePaint.color = OUTLINE_INK
            strokePaint.strokeWidth = max(1.8f, w * 0.040f)
            for (ex in eyeXs) {
                val arc = Path().apply {
                    moveTo(ex - w * 0.048f, eyeY + h * 0.014f)
                    quadTo(ex, eyeY - h * 0.048f, ex + w * 0.048f, eyeY + h * 0.014f)
                }
                canvas.drawPath(arc, strokePaint)
            }
        } else if (lower.contains("sleep")) {
            strokePaint.color = OUTLINE_INK
            strokePaint.strokeWidth = max(1.7f, w * 0.038f)
            for (ex in eyeXs) {
                val lid = Path().apply {
                    moveTo(ex - w * 0.046f, eyeY)
                    quadTo(ex, eyeY + h * 0.038f, ex + w * 0.046f, eyeY)
                }
                canvas.drawPath(lid, strokePaint)
            }
        } else {
            val rx = max(2.2f, w * 0.038f)
            val ry = max(2.6f, h * 0.046f)
            for (ex in eyeXs) {
                fillPaint.color = EYE_ESPRESSO
                canvas.drawOval(RectF(ex - rx, eyeY - ry, ex + rx, eyeY + ry), fillPaint)
                fillPaint.color = CATCHLIGHT
                val gr = rx * 0.36f
                val gx = ex - rx * 0.25f
                val gy = eyeY - ry * 0.32f
                canvas.drawOval(RectF(gx - gr, gy - gr, gx + gr, gy + gr), fillPaint)
            }
        }
    }

    private fun drawPenguinBeakAndScarf(
        canvas: Canvas,
        cx: Float,
        w: Float,
        h: Float,
        lower: String,
        thinW: Float,
        fillPaint: Paint,
        strokePaint: Paint
    ) {
        val beak = Path().apply {
            moveTo(cx, h * 0.405f)
            quadTo(cx + w * 0.068f, h * 0.41f, cx + w * 0.072f, h * 0.455f)
            quadTo(cx + w * 0.052f, h * 0.50f, cx, h * 0.505f)
            quadTo(cx - w * 0.052f, h * 0.50f, cx - w * 0.072f, h * 0.455f)
            quadTo(cx - w * 0.068f, h * 0.41f, cx, h * 0.405f)
            close()
        }
        fillPaint.color = BEAK_GOLD
        canvas.drawPath(beak, fillPaint)
        if (lower.contains("happy") || lower.contains("excit")) {
            fillPaint.color = MOUTH_CORAL
            canvas.drawOval(RectF(cx - w * 0.036f, h * 0.455f, cx + w * 0.036f, h * 0.491f), fillPaint)
        }
        strokePaint.color = OUTLINE_INK
        strokePaint.strokeWidth = thinW
        canvas.drawPath(beak, strokePaint)

        val scarfColor = if (lower.contains("excit") || lower.contains("curious")) SCARF_CORAL else SCARF_SAGE
        val tailRect = RectF(cx + w * 0.04f, h * 0.57f, cx + w * 0.185f, h * 0.79f)
        fillPaint.color = scarfColor
        canvas.drawRoundRect(tailRect, w * 0.05f, w * 0.05f, fillPaint)
        canvas.drawRoundRect(tailRect, w * 0.05f, w * 0.05f, strokePaint)

        val collarRect = RectF(cx - w * 0.28f, h * 0.515f, cx + w * 0.28f, h * 0.65f)
        canvas.drawRoundRect(collarRect, h * 0.068f, h * 0.068f, fillPaint)
        strokePaint.color = SCARF_RIB
        for (frac in floatArrayOf(-0.14f, 0f, 0.14f)) {
            canvas.drawLine(
                cx + w * frac,
                collarRect.top + h * 0.02f,
                cx + w * frac,
                collarRect.bottom - h * 0.02f,
                strokePaint
            )
        }
        strokePaint.color = OUTLINE_INK
        strokePaint.strokeWidth = thinW * 1.15f
        canvas.drawRoundRect(collarRect, h * 0.068f, h * 0.068f, strokePaint)
    }

    fun moodStamp(token: String, hasEntry: Boolean, sizePx: Int = 96): Bitmap {
        val lower = token.lowercase(Locale.US)
        val key = "mood:$lower:$hasEntry:$sizePx"
        cache.get(key)?.let { return it }

        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val pad = s * 0.06f
        val boxRect = RectF(pad, pad, s - pad, s - pad)
        val corner = s * 0.26f

        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        if (!hasEntry || lower == "none" || lower == "·") {
            fillPaint.color = 0x22D5C9B6
            canvas.drawRoundRect(boxRect, corner, corner, fillPaint)
            strokePaint.color = 0xAA9E9183.toInt()
            strokePaint.strokeWidth = max(1.8f, s * 0.026f)
            strokePaint.pathEffect = DashPathEffect(floatArrayOf(s * 0.08f, s * 0.06f), 0f)
            canvas.drawRoundRect(boxRect, corner, corner, strokePaint)
            strokePaint.pathEffect = null
            fillPaint.color = 0x888E8173.toInt()
            canvas.drawCircle(s * 0.5f, s * 0.5f, s * 0.055f, fillPaint)
            cache.put(key, bmp)
            return bmp
        }

        val (faceColor, accentBg, accentBorder) = resolveMoodColors(lower)
        fillPaint.color = accentBg
        canvas.drawRoundRect(boxRect, corner, corner, fillPaint)
        strokePaint.color = accentBorder
        strokePaint.strokeWidth = max(1.8f, s * 0.026f)
        canvas.drawRoundRect(boxRect, corner, corner, strokePaint)

        val cx = s * 0.5f
        val cy = s * 0.53f
        val r = s * 0.31f
        fillPaint.color = faceColor
        canvas.drawCircle(cx, cy, r, fillPaint)
        strokePaint.color = OUTLINE_INK
        strokePaint.strokeWidth = max(2.0f, s * 0.032f)
        canvas.drawCircle(cx, cy, r, strokePaint)

        fillPaint.color = BLUSH_ROSE
        val cheekW = s * 0.12f
        val cheekH = s * 0.075f
        for (sgn in floatArrayOf(-1f, 1f)) {
            val chx = cx + sgn * r * 0.52f
            val chy = cy + r * 0.08f
            canvas.drawOval(RectF(chx - cheekW * 0.5f, chy - cheekH * 0.5f, chx + cheekW * 0.5f, chy + cheekH * 0.5f), fillPaint)
        }

        drawMoodStampFace(canvas, cx, cy, r, s, lower, fillPaint, strokePaint)
        drawMoodStampCharm(canvas, cx, cy, r, s, lower, fillPaint)

        cache.put(key, bmp)
        return bmp
    }

    private fun resolveMoodColors(lower: String): Triple<Int, Int, Int> = when {
        lower.contains("happy") || lower.contains("fish") ->
            Triple(0xFFFCE8B8.toInt(), 0x30ECB551, 0x78D29331)
        lower.contains("coffee") ->
            Triple(0xFFF2DBC2.toInt(), 0x30ECB551, 0x78D29331)
        lower.contains("cozy") || lower.contains("shy") ->
            Triple(0xFFFAD7D4.toInt(), 0x2EE28A7C, 0x78E28A7C)
        lower.contains("rain") ->
            Triple(0xFFD6E3F5.toInt(), 0x2E907DC6, 0x78907DC6)
        lower.contains("star") || lower.contains("sleep") ->
            Triple(0xFFE3DCF7.toInt(), 0x2E907DC6, 0x78907DC6)
        else ->
            Triple(0xFFDCF0DF.toInt(), 0x2E689A7C, 0x78689A7C)
    }

    private fun drawMoodStampFace(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        r: Float,
        s: Float,
        lower: String,
        fillPaint: Paint,
        strokePaint: Paint
    ) {
        val eyeY = cy - r * 0.14f
        val happyEyes = lower.contains("happy") || lower.contains("cozy") ||
            lower.contains("star") || lower.contains("cheer") || lower.contains("fish")
        val sleepyEyes = lower.contains("sleep") || lower.contains("rain") || lower.contains("shy")

        strokePaint.color = OUTLINE_INK
        strokePaint.strokeWidth = max(2.0f, s * 0.034f)

        for (sgn in floatArrayOf(-1f, 1f)) {
            val ex = cx + sgn * r * 0.38f
            if (happyEyes) {
                val arc = Path().apply {
                    moveTo(ex - s * 0.055f, eyeY + s * 0.02f)
                    quadTo(ex, eyeY - s * 0.06f, ex + s * 0.055f, eyeY + s * 0.02f)
                }
                canvas.drawPath(arc, strokePaint)
            } else if (sleepyEyes) {
                val lid = Path().apply {
                    moveTo(ex - s * 0.052f, eyeY)
                    quadTo(ex, eyeY + s * 0.048f, ex + s * 0.052f, eyeY)
                }
                canvas.drawPath(lid, strokePaint)
            } else {
                fillPaint.color = EYE_ESPRESSO
                canvas.drawCircle(ex, eyeY, s * 0.040f, fillPaint)
            }
        }

        val mouth = Path()
        if (lower.contains("rain")) {
            mouth.moveTo(cx - s * 0.052f, cy + r * 0.30f)
            mouth.quadTo(cx, cy + r * 0.16f, cx + s * 0.052f, cy + r * 0.30f)
        } else {
            mouth.moveTo(cx - s * 0.062f, cy + r * 0.18f)
            mouth.quadTo(cx, cy + r * 0.42f, cx + s * 0.062f, cy + r * 0.18f)
        }
        canvas.drawPath(mouth, strokePaint)
    }

    private fun drawMoodStampCharm(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        r: Float,
        s: Float,
        lower: String,
        fillPaint: Paint
    ) {
        if (lower.contains("cozy") || lower.contains("shy")) {
            val hx = s * 0.76f
            val hy = s * 0.24f
            val hr = s * 0.075f
            val heart = Path().apply {
                moveTo(hx, hy + hr * 0.85f)
                cubicTo(hx - hr * 1.2f, hy + hr * 0.1f, hx - hr * 0.6f, hy - hr * 0.9f, hx, hy - hr * 0.35f)
                cubicTo(hx + hr * 0.6f, hy - hr * 0.9f, hx + hr * 1.2f, hy + hr * 0.1f, hx, hy + hr * 0.85f)
                close()
            }
            fillPaint.color = SCARF_CORAL
            canvas.drawPath(heart, fillPaint)
        } else if (lower.contains("star") || lower.contains("happy") || lower.contains("cheer")) {
            val sx = s * 0.76f
            val sy = s * 0.23f
            val sr = s * 0.085f
            val sp = Path().apply {
                moveTo(sx, sy - sr)
                quadTo(sx + sr * 0.25f, sy - sr * 0.25f, sx + sr, sy)
                quadTo(sx + sr * 0.25f, sy + sr * 0.25f, sx, sy + sr)
                quadTo(sx - sr * 0.25f, sy + sr * 0.25f, sx - sr, sy)
                quadTo(sx - sr * 0.25f, sy - sr * 0.25f, sx, sy - sr)
                close()
            }
            fillPaint.color = if (lower.contains("cheer")) SCARF_SAGE else BEAK_GOLD
            canvas.drawPath(sp, fillPaint)
        } else if (lower.contains("calm") || lower.contains("writ")) {
            val leaf = Path().apply {
                moveTo(cx, cy - r)
                quadTo(cx + s * 0.09f, cy - r - s * 0.01f, cx + s * 0.10f, cy - r - s * 0.09f)
                quadTo(cx + s * 0.01f, cy - r - s * 0.09f, cx, cy - r)
                close()
            }
            fillPaint.color = SCARF_SAGE
            canvas.drawPath(leaf, fillPaint)
        }
    }

    fun miniIcon(kind: WidgetMiniIcon, sizePx: Int = 48): Bitmap {
        val key = "icon:${kind.name}:$sizePx"
        cache.get(key)?.let { return it }

        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            strokeWidth = max(2.2f, s * 0.095f)
        }

        when (kind) {
            WidgetMiniIcon.HEART -> {
                val cx = s * 0.5f
                val cy = s * 0.52f
                val r = s * 0.36f
                val p = Path().apply {
                    moveTo(cx, cy + r * 0.85f)
                    cubicTo(cx - r * 1.3f, cy + r * 0.1f, cx - r * 0.7f, cy - r * 0.95f, cx, cy - r * 0.32f)
                    cubicTo(cx + r * 0.7f, cy - r * 0.95f, cx + r * 1.3f, cy + r * 0.1f, cx, cy + r * 0.85f)
                    close()
                }
                fill.color = SCARF_CORAL
                canvas.drawPath(p, fill)
            }
            WidgetMiniIcon.FLAME -> {
                val cx = s * 0.5f
                val p = Path().apply {
                    moveTo(cx, s * 0.12f)
                    cubicTo(s * 0.82f, s * 0.36f, s * 0.84f, s * 0.78f, cx, s * 0.88f)
                    cubicTo(s * 0.16f, s * 0.78f, s * 0.18f, s * 0.42f, cx, s * 0.12f)
                    close()
                }
                fill.color = 0xFFE6A13C.toInt()
                canvas.drawPath(p, fill)
                fill.color = 0xFFFCE29C.toInt()
                canvas.drawCircle(cx, s * 0.66f, s * 0.14f, fill)
            }
            WidgetMiniIcon.FISH -> {
                fill.color = 0xFF9B8CC4.toInt()
                canvas.drawOval(RectF(s * 0.12f, s * 0.28f, s * 0.70f, s * 0.72f), fill)
                val tail = Path().apply {
                    moveTo(s * 0.65f, s * 0.50f)
                    lineTo(s * 0.88f, s * 0.28f)
                    lineTo(s * 0.88f, s * 0.72f)
                    close()
                }
                canvas.drawPath(tail, fill)
                fill.color = BELLY_CREAM
                canvas.drawCircle(s * 0.28f, s * 0.45f, min(3f, s * 0.055f), fill)
            }
            WidgetMiniIcon.CHECK -> {
                fill.color = SCARF_SAGE
                canvas.drawCircle(s * 0.5f, s * 0.5f, s * 0.40f, fill)
                stroke.color = BELLY_CREAM
                val p = Path().apply {
                    moveTo(s * 0.31f, s * 0.52f)
                    lineTo(s * 0.45f, s * 0.66f)
                    lineTo(s * 0.70f, s * 0.37f)
                }
                canvas.drawPath(p, stroke)
            }
            WidgetMiniIcon.PENCIL -> {
                stroke.color = 0xFF907DC6.toInt()
                canvas.drawLine(s * 0.26f, s * 0.74f, s * 0.72f, s * 0.28f, stroke)
                fill.color = SCARF_CORAL
                canvas.drawCircle(s * 0.74f, s * 0.26f, s * 0.08f, fill)
            }
            WidgetMiniIcon.QUOTE -> {
                fill.color = 0xFF9B8CC4.toInt()
                canvas.drawCircle(s * 0.32f, s * 0.46f, s * 0.13f, fill)
                canvas.drawCircle(s * 0.66f, s * 0.46f, s * 0.13f, fill)
                stroke.color = 0xFF9B8CC4.toInt()
                stroke.strokeWidth = max(2f, s * 0.08f)
                canvas.drawLine(s * 0.38f, s * 0.48f, s * 0.28f, s * 0.72f, stroke)
                canvas.drawLine(s * 0.72f, s * 0.48f, s * 0.62f, s * 0.72f, stroke)
            }
        }

        cache.put(key, bmp)
        return bmp
    }
}

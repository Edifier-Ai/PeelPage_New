package com.peelpage.penguinjournal.feature.calendar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Color as AndroidColor
import android.graphics.Rect
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect as ComposeRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

internal data class NormalizedPoint(val x: Float, val y: Float)

internal object JarCavityGeometry {
    const val JAR_ASPECT_RATIO: Float = 333f / 512f
    const val MIN_U: Float = 0.098f
    const val MAX_U: Float = 0.886f
    const val CENTER_U: Float = 0.492f
    const val TOP_V: Float = 0.282f
    const val BOTTOM_V: Float = 0.920f

    val visualClipUVTop: List<NormalizedPoint> = listOf(
        NormalizedPoint(0.150f, 0.270f),
        NormalizedPoint(0.320f, 0.266f),
        NormalizedPoint(0.492f, 0.266f),
        NormalizedPoint(0.664f, 0.266f),
        NormalizedPoint(0.834f, 0.270f),
        NormalizedPoint(0.874f, 0.290f),
        NormalizedPoint(0.900f, 0.326f),
        NormalizedPoint(0.914f, 0.372f),
        NormalizedPoint(0.918f, 0.420f),
        NormalizedPoint(0.918f, 0.808f),
        NormalizedPoint(0.912f, 0.840f),
        NormalizedPoint(0.896f, 0.872f),
        NormalizedPoint(0.870f, 0.900f),
        NormalizedPoint(0.826f, 0.922f),
        NormalizedPoint(0.754f, 0.935f),
        NormalizedPoint(0.630f, 0.940f),
        NormalizedPoint(0.492f, 0.942f),
        NormalizedPoint(0.354f, 0.940f),
        NormalizedPoint(0.230f, 0.935f),
        NormalizedPoint(0.158f, 0.922f),
        NormalizedPoint(0.114f, 0.900f),
        NormalizedPoint(0.088f, 0.872f),
        NormalizedPoint(0.072f, 0.840f),
        NormalizedPoint(0.066f, 0.808f),
        NormalizedPoint(0.066f, 0.420f),
        NormalizedPoint(0.070f, 0.372f),
        NormalizedPoint(0.084f, 0.326f),
        NormalizedPoint(0.110f, 0.290f)
    )

    val physicsWallUVTop: List<NormalizedPoint> = listOf(
        NormalizedPoint(0.176f, 0.285f),
        NormalizedPoint(0.325f, 0.282f),
        NormalizedPoint(0.492f, 0.282f),
        NormalizedPoint(0.659f, 0.282f),
        NormalizedPoint(0.808f, 0.285f),
        NormalizedPoint(0.844f, 0.302f),
        NormalizedPoint(0.869f, 0.335f),
        NormalizedPoint(0.882f, 0.378f),
        NormalizedPoint(0.886f, 0.424f),
        NormalizedPoint(0.886f, 0.800f),
        NormalizedPoint(0.880f, 0.831f),
        NormalizedPoint(0.865f, 0.860f),
        NormalizedPoint(0.840f, 0.886f),
        NormalizedPoint(0.798f, 0.905f),
        NormalizedPoint(0.732f, 0.916f),
        NormalizedPoint(0.620f, 0.919f),
        NormalizedPoint(0.492f, 0.920f),
        NormalizedPoint(0.364f, 0.919f),
        NormalizedPoint(0.252f, 0.916f),
        NormalizedPoint(0.186f, 0.905f),
        NormalizedPoint(0.144f, 0.886f),
        NormalizedPoint(0.119f, 0.860f),
        NormalizedPoint(0.104f, 0.831f),
        NormalizedPoint(0.098f, 0.800f),
        NormalizedPoint(0.098f, 0.424f),
        NormalizedPoint(0.102f, 0.378f),
        NormalizedPoint(0.115f, 0.335f),
        NormalizedPoint(0.140f, 0.302f)
    )

    private data class HorizontalSpan(val v: Float, val leftU: Float, val rightU: Float)

    private val horizontalProfile: List<HorizontalSpan> = listOf(
        HorizontalSpan(0.282f, 0.176f, 0.808f),
        HorizontalSpan(0.302f, 0.140f, 0.844f),
        HorizontalSpan(0.335f, 0.115f, 0.869f),
        HorizontalSpan(0.378f, 0.102f, 0.882f),
        HorizontalSpan(0.424f, 0.098f, 0.886f),
        HorizontalSpan(0.800f, 0.098f, 0.886f),
        HorizontalSpan(0.831f, 0.104f, 0.880f),
        HorizontalSpan(0.860f, 0.119f, 0.865f),
        HorizontalSpan(0.886f, 0.144f, 0.840f),
        HorizontalSpan(0.905f, 0.186f, 0.798f),
        HorizontalSpan(0.916f, 0.252f, 0.732f),
        HorizontalSpan(0.920f, 0.364f, 0.620f)
    )

    fun buildVisualPath(size: Size): Path {
        val path = Path()
        val first = visualClipUVTop.firstOrNull() ?: return path
        path.moveTo(first.x * size.width, first.y * size.height)
        for (i in 1 until visualClipUVTop.size) {
            val pt = visualClipUVTop[i]
            path.lineTo(pt.x * size.width, pt.y * size.height)
        }
        path.close()
        return path
    }

    fun cavityBoundsInScene(widthUnits: Float, heightUnits: Float): ComposeRect {
        val left = MIN_U * widthUnits
        val right = MAX_U * widthUnits
        val bottom = (1f - BOTTOM_V) * heightUnits
        val top = (1f - TOP_V) * heightUnits
        return ComposeRect(
            left = left,
            top = bottom,
            right = max(left + 1f, right),
            bottom = max(bottom + 1f, top)
        )
    }

    fun horizontalSpanU(rawVTop: Float): Pair<Float, Float> {
        val v = rawVTop.coerceIn(TOP_V, BOTTOM_V)
        val first = horizontalProfile.first()
        val last = horizontalProfile.last()
        if (v <= first.v) return first.leftU to first.rightU
        if (v >= last.v) return last.leftU to last.rightU
        for (i in 0 until horizontalProfile.size - 1) {
            val a = horizontalProfile[i]
            val b = horizontalProfile[i + 1]
            if (v in a.v..b.v) {
                val denom = b.v - a.v
                val t = if (denom > 0.0001f) (v - a.v) / denom else 0f
                val left = a.leftU + (b.leftU - a.leftU) * t
                val right = a.rightU + (b.rightU - a.rightU) * t
                return left to right
            }
        }
        return MIN_U to MAX_U
    }

    fun clampScenePoint(
        point: Offset,
        widthUnits: Float,
        heightUnits: Float,
        margin: Float
    ): Offset {
        if (widthUnits <= 10f || heightUnits <= 10f) return point
        val minY = (1f - BOTTOM_V) * heightUnits + margin
        val maxY = max(minY, (1f - TOP_V) * heightUnits - margin)
        val clampedY = point.y.coerceIn(minY, maxY)
        val vTop = 1f - (clampedY / heightUnits)
        val (leftU, rightU) = horizontalSpanU(vTop)
        val minX = leftU * widthUnits + margin
        val maxX = rightU * widthUnits - margin
        val clampedX = if (minX <= maxX) {
            point.x.coerceIn(minX, maxX)
        } else {
            CENTER_U * widthUnits
        }
        return Offset(clampedX, clampedY)
    }

    fun scenePointFromNormalized(
        nx: Double,
        ny: Double,
        widthUnits: Float,
        heightUnits: Float,
        margin: Float
    ): Offset {
        val box = cavityBoundsInScene(widthUnits, heightUnits)
        val boxW = box.right - box.left
        val boxH = box.bottom - box.top
        val raw = Offset(
            x = box.left + nx.toFloat() * boxW,
            y = box.top + ny.toFloat() * boxH
        )
        return clampScenePoint(raw, widthUnits, heightUnits, margin)
    }

    fun normalizedFromScenePoint(
        point: Offset,
        widthUnits: Float,
        heightUnits: Float
    ): Pair<Double, Double> {
        val box = cavityBoundsInScene(widthUnits, heightUnits)
        val boxW = max(1f, box.right - box.left)
        val boxH = max(1f, box.bottom - box.top)
        val nx = ((point.x - box.left) / boxW).toDouble().coerceIn(0.03, 0.97)
        val ny = ((point.y - box.top) / boxH).toDouble().coerceIn(0.03, 0.97)
        return nx to ny
    }
}

internal object JarCavityShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline =
        Outline.Generic(JarCavityGeometry.buildVisualPath(size))
}

internal object MoodJarArtworkCache {
    private val lock = Any()
    private var cachedDarkBitmap: ImageBitmap? = null

    fun imageBitmap(context: Context, isDark: Boolean): ImageBitmap? {
        if (!isDark) return AssetBitmapCache.load(context, "obj_mood_jar")
        synchronized(lock) {
            cachedDarkBitmap?.let { return it }
        }
        val raw = AssetBitmapCache.loadAndroidBitmap(context, "obj_mood_jar") ?: return null
        val processed = buildCleanDarkJar(raw)?.asImageBitmap()
            ?: AssetBitmapCache.load(context, "obj_mood_jar")
        synchronized(lock) {
            cachedDarkBitmap = processed
        }
        return processed
    }

    private fun buildCleanDarkJar(source: Bitmap): Bitmap? {
        val w = source.width
        val h = source.height
        if (w <= 16 || h <= 16) return null
        val mutable = source.copy(Bitmap.Config.ARGB_8888, true) ?: return null
        val pixels = IntArray(w * h)
        mutable.getPixels(pixels, 0, w, 0, 0, w, h)
        val fw = w.toFloat()
        val fh = h.toFloat()

        for (y in 0 until h) {
            val v = y.toFloat() / fh
            for (x in 0 until w) {
                val idx = y * w + x
                val argb = pixels[idx]
                val aInt = (argb ushr 24) and 0xFF
                if (aInt > 0) {
                    pixels[idx] = transformDarkJarPixel(argb, aInt, x.toFloat() / fw, v)
                }
            }
        }
        mutable.setPixels(pixels, 0, w, 0, 0, w, h)
        return mutable
    }

    private fun transformDarkJarPixel(argb: Int, aInt: Int, u: Float, v: Float): Int {
        val a = aInt / 255f
        var r = ((argb ushr 16) and 0xFF).toFloat()
        var g = ((argb ushr 8) and 0xFF).toFloat()
        var b = (argb and 0xFF).toFloat()

        val maxC = max(r, max(g, b))
        val minC = min(r, min(g, b))
        val sat = maxC - minC
        val lum = 0.299f * r + 0.587f * g + 0.114f * b
        var nextA = a

        val inRightBowLoop = u > 0.765f && v in 0.175f..0.345f
        val inLidZone = v < 0.275f
        if (sat < 40f && lum > 155f) {
            val whiteness = ((lum - 155f) / 88f).coerceIn(0f, 1f)
            nextA = when {
                inRightBowLoop -> a * (1f - whiteness * 0.96f)
                inLidZone -> a * (0.20f + (1f - whiteness) * 0.28f)
                else -> min(a, 0.22f + (1f - whiteness) * 0.16f)
            }
            r = 216f
            g = 224f
            b = 234f
        } else if (sat < 46f && lum < 120f) {
            val lift = (120f - lum) / 120f
            r = min(255f, r + lift * 138f)
            g = min(255f, g + lift * 128f)
            b = min(255f, b + lift * 116f)
            nextA = min(1f, a * 1.12f)
        } else if (sat >= 38f) {
            r = min(255f, r * 1.07f + 8f)
            g = min(255f, g * 1.06f + 6f)
            b = min(255f, b * 1.05f + 5f)
        }

        val outA = (nextA.coerceIn(0f, 1f) * 255f).toInt().coerceIn(0, 255)
        val outR = r.toInt().coerceIn(0, 255)
        val outG = g.toInt().coerceIn(0, 255)
        val outB = b.toInt().coerceIn(0, 255)
        return AndroidColor.argb(outA, outR, outG, outB)
    }
}

internal data class StickerHullEntry(
    val aspect: Float,
    val normalizedVertices: List<NormalizedPoint>
)

internal object StickerHullCache {
    private const val GRID_SIZE = 32
    private const val ALPHA_THRESHOLD = 52
    private const val INSET_SCALE = 0.98f
    private const val MAX_HULL_VERTICES = 8

    private val lock = Any()
    private val cache = HashMap<String, StickerHullEntry>()

    fun entry(context: Context, stickerId: String): StickerHullEntry {
        synchronized(lock) {
            cache[stickerId]?.let { return it }
        }
        val bitmap = AssetBitmapCache.loadAndroidBitmap(context, stickerId)
        val computed = computeEntry(bitmap)
        synchronized(lock) {
            cache[stickerId] = computed
        }
        return computed
    }

    private fun computeEntry(bitmap: Bitmap?): StickerHullEntry {
        if (bitmap == null || bitmap.width <= 4 || bitmap.height <= 4) {
            return StickerHullEntry(aspect = 1f, normalizedVertices = emptyList())
        }
        val clampedAspect = (bitmap.width.toFloat() / bitmap.height.toFloat()).coerceIn(0.62f, 1.60f)
        val gridBmp = Bitmap.createBitmap(GRID_SIZE, GRID_SIZE, Bitmap.Config.ARGB_8888)
        val canvas = AndroidCanvas(gridBmp)
        canvas.drawBitmap(
            bitmap,
            Rect(0, 0, bitmap.width, bitmap.height),
            Rect(0, 0, GRID_SIZE, GRID_SIZE),
            null
        )
        val pixels = IntArray(GRID_SIZE * GRID_SIZE)
        gridBmp.getPixels(pixels, 0, GRID_SIZE, 0, 0, GRID_SIZE, GRID_SIZE)
        gridBmp.recycle()

        val points = collectOpaqueGridPoints(pixels)
        if (points.size < 6) {
            return StickerHullEntry(aspect = clampedAspect, normalizedVertices = emptyList())
        }

        val hull = buildMonotoneChainHull(points)
        simplifyHullInPlace(hull)
        return StickerHullEntry(
            aspect = clampedAspect,
            normalizedVertices = if (hull.size >= 4) hull else emptyList()
        )
    }

    private fun collectOpaqueGridPoints(pixels: IntArray): MutableList<NormalizedPoint> {
        val points = ArrayList<NormalizedPoint>(256)
        val fGrid = GRID_SIZE.toFloat()
        for (row in 0 until GRID_SIZE) {
            for (col in 0 until GRID_SIZE) {
                val alpha = (pixels[row * GRID_SIZE + col] ushr 24) and 0xFF
                if (alpha > ALPHA_THRESHOLD) {
                    val nx = ((col + 0.5f) / fGrid - 0.5f) * INSET_SCALE
                    val ny = (0.5f - (row + 0.5f) / fGrid) * INSET_SCALE
                    points += NormalizedPoint(nx, ny)
                }
            }
        }
        return points
    }

    private fun buildMonotoneChainHull(points: MutableList<NormalizedPoint>): MutableList<NormalizedPoint> {
        points.sortWith { a, b ->
            if (a.x == b.x) a.y.compareTo(b.y) else a.x.compareTo(b.x)
        }
        val lower = ArrayList<NormalizedPoint>()
        for (p in points) {
            while (lower.size >= 2 && cross(lower[lower.size - 2], lower[lower.size - 1], p) <= 0f) {
                lower.removeAt(lower.lastIndex)
            }
            lower += p
        }
        val upper = ArrayList<NormalizedPoint>()
        for (i in points.lastIndex downTo 0) {
            val p = points[i]
            while (upper.size >= 2 && cross(upper[upper.size - 2], upper[upper.size - 1], p) <= 0f) {
                upper.removeAt(upper.lastIndex)
            }
            upper += p
        }
        if (lower.isNotEmpty()) lower.removeAt(lower.lastIndex)
        if (upper.isNotEmpty()) upper.removeAt(upper.lastIndex)
        val hull = ArrayList<NormalizedPoint>(lower.size + upper.size)
        hull.addAll(lower)
        hull.addAll(upper)
        return hull
    }

    private fun simplifyHullInPlace(hull: MutableList<NormalizedPoint>) {
        while (hull.size > MAX_HULL_VERTICES) {
            var smallestIndex = 0
            var smallestArea = Float.MAX_VALUE
            val count = hull.size
            for (i in 0 until count) {
                val prev = hull[(i - 1 + count) % count]
                val curr = hull[i]
                val next = hull[(i + 1) % count]
                val area = abs(cross(prev, curr, next))
                if (area < smallestArea) {
                    smallestArea = area
                    smallestIndex = i
                }
            }
            hull.removeAt(smallestIndex)
        }
    }

    private fun cross(o: NormalizedPoint, a: NormalizedPoint, b: NormalizedPoint): Float =
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
}

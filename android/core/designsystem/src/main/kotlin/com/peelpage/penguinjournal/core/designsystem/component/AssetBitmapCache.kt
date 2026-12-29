package com.peelpage.penguinjournal.core.designsystem.component

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import java.io.File
import java.util.ArrayDeque

object AssetBitmapCache {
    private val bitmapCache = object : LruCache<String, ImageBitmap>(180) {}
    private val strippedDecorCache = object : LruCache<String, ImageBitmap>(64) {}

    fun clearCustomKey(uriOrKey: String) {
        bitmapCache.remove(uriOrKey)
    }

    fun load(context: Context, keyOrUri: String): ImageBitmap? {
        if (keyOrUri.isBlank()) return null
        bitmapCache.get(keyOrUri)?.let { return it }

        val decoded = decodeRawBitmap(context, keyOrUri) ?: return null
        val imageBitmap = decoded.asImageBitmap()
        bitmapCache.put(keyOrUri, imageBitmap)
        return imageBitmap
    }

    fun loadAndroidBitmap(context: Context, keyOrUri: String): Bitmap? =
        decodeRawBitmap(context, keyOrUri)

    // Why: Furniture sticker assets carry a die-cut white outline; flood-filling border white pixels lets them blend into cottage walls
    fun loadStrippedDecor(context: Context, key: String): ImageBitmap? {
        if (key.isBlank()) return null
        strippedDecorCache.get(key)?.let { return it }

        val src = decodeRawBitmap(context, key) ?: return null
        val mutable = src.copy(Bitmap.Config.ARGB_8888, true)
        stripOuterWhiteBorder(mutable)
        val img = mutable.asImageBitmap()
        strippedDecorCache.put(key, img)
        return img
    }

    private val customStickerFilenameRegex = Regex("^[0-9a-fA-F-]+\\.png$")

    private fun decodeRawBitmap(context: Context, keyOrUri: String): Bitmap? {
        if (keyOrUri.startsWith("local-custom://")) {
            val fileName = keyOrUri.removePrefix("local-custom://")
            if (!customStickerFilenameRegex.matches(fileName)) return null
            val customDir = File(context.filesDir, "CustomStickers")
            val customFile = File(customDir, fileName)
            val isInsideCustomDir = runCatching {
                customFile.canonicalPath.startsWith(customDir.canonicalPath + File.separator)
            }.getOrDefault(false)
            if (isInsideCustomDir && customFile.isFile) {
                return BitmapFactory.decodeFile(customFile.absolutePath)
            }
            return null
        }
        if (keyOrUri.startsWith("/")) {
            val photoDir = File(context.filesDir, "JournalPhotos")
            val target = File(keyOrUri)
            val isInsidePhotos = runCatching {
                target.canonicalPath.startsWith(photoDir.canonicalPath + File.separator)
            }.getOrDefault(false)
            if (isInsidePhotos && target.isFile) {
                return BitmapFactory.decodeFile(target.absolutePath)
            }
            return null
        }
        val cleanName = keyOrUri.removeSuffix(".png")
        if (cleanName.contains("..") || cleanName.contains("/") || cleanName.contains("\\")) {
            return null
        }
        return runCatching {
            context.assets.open("artwork/$cleanName.png").use { stream ->
                BitmapFactory.decodeStream(stream)
            }
        }.getOrNull()
    }

    private fun stripOuterWhiteBorder(bitmap: Bitmap) {
        val w = bitmap.width
        val h = bitmap.height
        if (w <= 2 || h <= 2) return
        val pixels = IntArray(w * h)
        bitmap.getPixels(pixels, 0, w, 0, 0, w, h)
        val visited = BooleanArray(w * h)
        val queue = ArrayDeque<Int>()

        fun isBorderPaperWhite(argb: Int): Boolean {
            val a = (argb ushr 24) and 0xFF
            if (a < 16) return true
            val r = (argb ushr 16) and 0xFF
            val g = (argb ushr 8) and 0xFF
            val b = argb and 0xFF
            return r >= 238 && g >= 235 && b >= 228
        }

        fun tryEnqueue(x: Int, y: Int) {
            if (x !in 0 until w || y !in 0 until h) return
            val idx = y * w + x
            if (visited[idx]) return
            if (isBorderPaperWhite(pixels[idx])) {
                visited[idx] = true
                queue.add(idx)
            }
        }

        for (x in 0 until w) {
            tryEnqueue(x, 0)
            tryEnqueue(x, h - 1)
        }
        for (y in 0 until h) {
            tryEnqueue(0, y)
            tryEnqueue(w - 1, y)
        }

        while (queue.isNotEmpty()) {
            val idx = queue.removeFirst()
            pixels[idx] = 0x00000000
            val x = idx % w
            val y = idx / w
            tryEnqueue(x - 1, y)
            tryEnqueue(x + 1, y)
            tryEnqueue(x, y - 1)
            tryEnqueue(x, y + 1)
        }
        bitmap.setPixels(pixels, 0, w, 0, 0, w, h)
    }
}

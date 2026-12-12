package com.peelpage.penguinjournal.core.domain.canvas

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class CanvasDocument(
    val version: Int = 1,
    val canvasReferenceWidth: Double = 390.0,
    val items: List<CanvasItem> = emptyList()
) {
    val lockedItemIDs: List<String>
        get() = items.filter { it.isPreviewLocked == true }.map { it.id }

    fun clearingLocks(stickerIDs: Set<String>): CanvasDocument = copy(
        items = items.map { item ->
            if (item.stickerId != null && stickerIDs.contains(item.stickerId)) {
                item.copy(isPreviewLocked = false)
            } else {
                item
            }
        }
    )

    fun removingLockedItems(): CanvasDocument = copy(
        items = items.filter { it.isPreviewLocked != true }
    )

    fun normalized(maxNormalizedY: Double = 1.0): CanvasDocument = CanvasDocument(
        version = if (version == 0) 1 else version,
        canvasReferenceWidth = if (canvasReferenceWidth <= 0.0) 390.0 else canvasReferenceWidth,
        items = items.map { it.normalized(maxNormalizedY) }
    )

    fun normalizedForLongStrip(): CanvasDocument = normalized(MAX_LONG_STRIP_NORMALIZED_Y)

    companion object {
        const val MAX_LONG_STRIP_NORMALIZED_Y: Double = 40.0
        val empty = CanvasDocument()

        private val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
            explicitNulls = false
        }

        fun decodeJSON(raw: String): CanvasDocument =
            runCatching { json.decodeFromString<CanvasDocument>(raw).normalized(1.0) }
                .getOrDefault(empty)

        fun encodeJSON(document: CanvasDocument): String =
            runCatching { json.encodeToString(document.normalized(1.0)) }
                .getOrDefault("""{"version":1,"canvasReferenceWidth":390.0,"items":[]}""")

        fun decodeLongStrip(raw: String): CanvasDocument =
            runCatching { json.decodeFromString<CanvasDocument>(raw).normalizedForLongStrip() }
                .getOrDefault(empty)

        fun encodeLongStrip(document: CanvasDocument): String =
            runCatching { json.encodeToString(document.normalizedForLongStrip()) }
                .getOrDefault("""{"version":1,"canvasReferenceWidth":390.0,"items":[]}""")
    }
}

@Serializable
data class CanvasItem(
    val id: String,
    val type: String,
    val stickerId: String? = null,
    val stickerImageURL: String? = null,
    val attachmentId: String? = null,
    val frameStyleId: String? = null,
    val caption: String? = null,
    val x: Double,
    val y: Double,
    val widthRatio: Double,
    val rotationDeg: Double = 0.0,
    val zIndex: Int = 0,
    val isPreviewLocked: Boolean? = null,
    @SerialName("fontID") val fontID: String? = null,
    val fontSize: Double? = null,
    val textColorToken: String? = null,
    val textAlignment: String? = null,
    val isBold: Boolean? = null,
    val isItalic: Boolean? = null
) {
    fun normalized(maxNormalizedY: Double): CanvasItem = copy(
        x = x.coerceIn(0.0, 1.0),
        y = y.coerceIn(0.0, maxNormalizedY),
        widthRatio = widthRatio.coerceIn(0.08, 1.0),
        fontSize = fontSize?.coerceIn(10.0, 48.0)
    )

    companion object {
        fun decodeJSON(raw: String): CanvasDocument = CanvasDocument.decodeJSON(raw)
        fun encodeJSON(document: CanvasDocument): String = CanvasDocument.encodeJSON(document)
    }
}

package com.peelpage.penguinjournal.feature.journal

import androidx.compose.runtime.mutableStateListOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem

internal enum class FreeTextBackdropStyle(
    val rawValue: String,
    val titleKey: String
) {
    PLAIN("plain", "editor.textBox.style.plain"),
    PAPER_CARD("paper_card", "editor.textBox.style.card"),
    TAPE_LABEL("tape_label", "editor.textBox.style.tape"),
    STICKY_BUTTER("sticky_butter", "editor.textBox.style.sticky");

    companion object {
        fun resolved(item: CanvasItem): FreeTextBackdropStyle {
            val match = entries.firstOrNull { it.rawValue == item.frameStyleId }
            if (match != null) return match
            return if (item.type == "sticky_note") STICKY_BUTTER else PLAIN
        }
    }
}

internal enum class FreeTextInkToken(val rawValue: String) {
    INK("ink"),
    LAVENDER("lavender"),
    SAGE("sage"),
    CORAL("coral"),
    POLAR("polar"),
    WOOD("wood");

    fun resolveColor(colors: PeelColors): Color = when (this) {
        INK -> colors.ink
        LAVENDER -> colors.lavender
        SAGE -> if (colors.isDark) colors.waxSage else Color(0xFF36653E)
        CORAL -> colors.coral
        POLAR -> colors.polar
        WOOD -> colors.woodDark
    }

    companion object {
        fun resolved(item: CanvasItem): FreeTextInkToken =
            entries.firstOrNull { it.rawValue == item.textColorToken } ?: INK
    }
}

internal enum class FreeTextAlignment(val rawValue: String) {
    LEADING("leading"),
    CENTER("center"),
    TRAILING("trailing");

    val textAlign: TextAlign
        get() = when (this) {
            LEADING -> TextAlign.Start
            CENTER -> TextAlign.Center
            TRAILING -> TextAlign.End
        }

    val boxAlignment: Alignment
        get() = when (this) {
            LEADING -> Alignment.TopStart
            CENTER -> Alignment.TopCenter
            TRAILING -> Alignment.TopEnd
        }

    val next: FreeTextAlignment
        get() = when (this) {
            LEADING -> CENTER
            CENTER -> TRAILING
            TRAILING -> LEADING
        }

    companion object {
        fun resolved(item: CanvasItem): FreeTextAlignment =
            entries.firstOrNull { it.rawValue == item.textAlignment } ?: LEADING
    }
}

internal fun CanvasItem.isFreeTextPiece(): Boolean =
    type == "text_box" || type == "sticky_note"

internal data class EditorUndoSnapshot(
    val canvas: CanvasDocument,
    val paperThemeId: String,
    val moodStickerId: String
)

internal class CanvasUndoStack(private val maxDepth: Int = 40) {
    private val undoEntries = mutableStateListOf<EditorUndoSnapshot>()
    private val redoEntries = mutableStateListOf<EditorUndoSnapshot>()

    val canUndo: Boolean
        get() = undoEntries.isNotEmpty()

    val canRedo: Boolean
        get() = redoEntries.isNotEmpty()

    fun record(previous: EditorUndoSnapshot) {
        if (undoEntries.lastOrNull() == previous) return
        undoEntries.add(previous)
        if (undoEntries.size > maxDepth) {
            undoEntries.removeAt(0)
        }
        redoEntries.clear()
    }

    fun undo(current: EditorUndoSnapshot): EditorUndoSnapshot? {
        if (undoEntries.isEmpty()) return null
        val restored = undoEntries.removeAt(undoEntries.lastIndex)
        redoEntries.add(current)
        return restored
    }

    fun redo(current: EditorUndoSnapshot): EditorUndoSnapshot? {
        if (redoEntries.isEmpty()) return null
        val next = redoEntries.removeAt(redoEntries.lastIndex)
        undoEntries.add(current)
        return next
    }

    fun reset() {
        undoEntries.clear()
        redoEntries.clear()
    }
}

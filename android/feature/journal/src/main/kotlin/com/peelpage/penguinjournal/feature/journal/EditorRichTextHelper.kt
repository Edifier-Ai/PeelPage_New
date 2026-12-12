package com.peelpage.penguinjournal.feature.journal

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextDecoration
import com.peelpage.penguinjournal.core.data.db.RichTextSpanMark
import com.peelpage.penguinjournal.core.designsystem.theme.PeelColors
import kotlin.math.max
import kotlin.math.min

internal object EditorRichTextHelper {
    const val UNCHECKED_PREFIX = "☐ "
    const val CHECKED_PREFIX = "☑ "
    private const val LEGACY_UNCHECKED = "- [ ] "
    private const val LEGACY_CHECKED_LOWER = "- [x] "
    private const val LEGACY_CHECKED_UPPER = "- [X] "

    fun upgradeLegacyChecklists(
        rawText: String,
        rawSpans: List<RichTextSpanMark>
    ): Pair<String, List<RichTextSpanMark>> {
        if (!rawText.contains("- [")) {
            return rawText to normalizeSpans(rawSpans, rawText.length)
        }
        var currentText = rawText
        var currentSpans = rawSpans
        var idx = 0
        while (idx < currentText.length) {
            val isLineStart = idx == 0 || currentText[idx - 1] == '\n'
            if (isLineStart) {
                val replacement = when {
                    currentText.startsWith(LEGACY_UNCHECKED, idx) -> UNCHECKED_PREFIX
                    currentText.startsWith(LEGACY_CHECKED_LOWER, idx) -> CHECKED_PREFIX
                    currentText.startsWith(LEGACY_CHECKED_UPPER, idx) -> CHECKED_PREFIX
                    else -> null
                }
                if (replacement != null) {
                    val nextText = currentText.substring(0, idx) +
                        replacement +
                        currentText.substring(idx + LEGACY_UNCHECKED.length)
                    currentSpans = adjustSpansOnTextEdit(
                        oldText = currentText,
                        newText = nextText,
                        oldSpans = currentSpans,
                        typingBold = false,
                        typingItalic = false
                    )
                    currentText = nextText
                }
            }
            val nextNl = currentText.indexOf('\n', idx)
            if (nextNl == -1) break
            idx = nextNl + 1
        }
        return currentText to normalizeSpans(currentSpans, currentText.length)
    }

    fun adjustSpansOnTextEdit(
        oldText: String,
        newText: String,
        oldSpans: List<RichTextSpanMark>,
        typingBold: Boolean,
        typingItalic: Boolean
    ): List<RichTextSpanMark> {
        if (newText.isEmpty()) return emptyList()
        if (oldText == newText) return normalizeSpans(oldSpans, newText.length)

        val maxPrefix = min(oldText.length, newText.length)
        var prefixLen = 0
        while (prefixLen < maxPrefix && oldText[prefixLen] == newText[prefixLen]) {
            prefixLen += 1
        }

        var oldEnd = oldText.length
        var newEnd = newText.length
        while (oldEnd > prefixLen && newEnd > prefixLen && oldText[oldEnd - 1] == newText[newEnd - 1]) {
            oldEnd -= 1
            newEnd -= 1
        }

        val delta = newEnd - oldEnd
        val shifted = ArrayList<RichTextSpanMark>(oldSpans.size + 1)

        for (span in oldSpans) {
            if (!span.bold && !span.italic) continue
            val nextStart = mapEditOffset(span.start, prefixLen, oldEnd, newEnd, delta)
            val nextEnd = mapEditOffset(span.end, prefixLen, oldEnd, newEnd, delta)
            if (nextEnd > nextStart) {
                shifted += span.copy(start = nextStart, end = nextEnd)
            }
        }

        if (newEnd > prefixLen && (typingBold || typingItalic)) {
            shifted += RichTextSpanMark(
                start = prefixLen,
                end = newEnd,
                bold = typingBold,
                italic = typingItalic
            )
        }

        return normalizeSpans(shifted, newText.length)
    }

    private fun mapEditOffset(
        offset: Int,
        editStart: Int,
        oldEditEnd: Int,
        newEditEnd: Int,
        delta: Int
    ): Int = when {
        offset <= editStart -> offset
        offset >= oldEditEnd -> offset + delta
        else -> min(offset, newEditEnd)
    }

    fun applyChecklistEnterContinuation(
        oldValue: TextFieldValue,
        newValue: TextFieldValue,
        currentSpans: List<RichTextSpanMark>
    ): Pair<TextFieldValue, List<RichTextSpanMark>> {
        val insertedSingleChar = newValue.text.length == oldValue.text.length + 1 &&
            newValue.selection.collapsed
        if (!insertedSingleChar) return newValue to currentSpans

        val cursor = newValue.selection.start
        if (cursor <= 0 || newValue.text[cursor - 1] != '\n') return newValue to currentSpans

        val newlineIndex = cursor - 1
        val prevLineStart = newValue.text.lastIndexOf('\n', max(0, newlineIndex - 1)).let {
            if (it == -1) 0 else it + 1
        }
        val prevLine = newValue.text.substring(prevLineStart, newlineIndex)

        if (prevLine == UNCHECKED_PREFIX || prevLine == CHECKED_PREFIX) {
            val cleanedText = newValue.text.substring(0, prevLineStart) +
                newValue.text.substring(cursor)
            val updatedSpans = adjustSpansOnTextEdit(
                oldText = newValue.text,
                newText = cleanedText,
                oldSpans = currentSpans,
                typingBold = false,
                typingItalic = false
            )
            return TextFieldValue(
                text = cleanedText,
                selection = TextRange(prevLineStart)
            ) to updatedSpans
        }

        val hasChecklistPrefix = prevLine.startsWith(UNCHECKED_PREFIX) ||
            prevLine.startsWith(CHECKED_PREFIX)
        if (!hasChecklistPrefix) return newValue to currentSpans

        val continuedText = newValue.text.substring(0, cursor) +
            UNCHECKED_PREFIX +
            newValue.text.substring(cursor)
        val updatedSpans = adjustSpansOnTextEdit(
            oldText = newValue.text,
            newText = continuedText,
            oldSpans = currentSpans,
            typingBold = false,
            typingItalic = false
        )
        return TextFieldValue(
            text = continuedText,
            selection = TextRange(cursor + UNCHECKED_PREFIX.length)
        ) to updatedSpans
    }

    fun toggleChecklistAtSelection(
        value: TextFieldValue,
        currentSpans: List<RichTextSpanMark>
    ): Pair<TextFieldValue, List<RichTextSpanMark>> {
        val text = value.text
        if (text.isEmpty()) {
            return TextFieldValue(
                text = UNCHECKED_PREFIX,
                selection = TextRange(UNCHECKED_PREFIX.length)
            ) to emptyList()
        }

        val selMin = value.selection.min.coerceIn(0, text.length)
        val selMax = value.selection.max.coerceIn(0, text.length)
        val firstLineStart = text.lastIndexOf('\n', max(0, selMin - 1)).let {
            if (it == -1) 0 else it + 1
        }
        val lastLineEnd = text.indexOf('\n', selMax).let {
            if (it == -1) text.length else it
        }

        val block = text.substring(firstLineStart, lastLineEnd)
        val lines = block.split("\n")
        val allCheckedOrUnchecked = lines.all {
            it.startsWith(UNCHECKED_PREFIX) || it.startsWith(CHECKED_PREFIX)
        }

        val transformedLines = if (allCheckedOrUnchecked) {
            lines.map { line ->
                when {
                    line.startsWith(UNCHECKED_PREFIX) -> line.removePrefix(UNCHECKED_PREFIX)
                    line.startsWith(CHECKED_PREFIX) -> line.removePrefix(CHECKED_PREFIX)
                    else -> line
                }
            }
        } else {
            lines.map { line ->
                if (line.startsWith(UNCHECKED_PREFIX) || line.startsWith(CHECKED_PREFIX)) {
                    line
                } else {
                    UNCHECKED_PREFIX + line
                }
            }
        }

        val replacedBlock = transformedLines.joinToString("\n")
        val nextText = text.substring(0, firstLineStart) + replacedBlock + text.substring(lastLineEnd)
        val delta = nextText.length - text.length
        val nextCursor = (selMax + delta).coerceIn(0, nextText.length)
        val updatedSpans = adjustSpansOnTextEdit(
            oldText = text,
            newText = nextText,
            oldSpans = currentSpans,
            typingBold = false,
            typingItalic = false
        )
        return TextFieldValue(
            text = nextText,
            selection = TextRange(nextCursor)
        ) to updatedSpans
    }

    fun toggleCheckboxAtLineStart(value: TextFieldValue, lineStartOffset: Int): TextFieldValue? {
        val text = value.text
        if (lineStartOffset < 0 || lineStartOffset >= text.length) return null
        val replacement = when {
            text.startsWith(UNCHECKED_PREFIX, lineStartOffset) -> CHECKED_PREFIX
            text.startsWith(CHECKED_PREFIX, lineStartOffset) -> UNCHECKED_PREFIX
            else -> return null
        }
        val nextText = text.substring(0, lineStartOffset) +
            replacement +
            text.substring(lineStartOffset + replacement.length)
        return value.copy(text = nextText)
    }

    fun toggleSelectionTrait(
        spans: List<RichTextSpanMark>,
        textLength: Int,
        start: Int,
        end: Int,
        toggleBold: Boolean
    ): List<RichTextSpanMark> {
        val s = start.coerceIn(0, textLength)
        val e = end.coerceIn(0, textLength)
        if (e <= s || textLength <= 0) return spans

        val boldFlags = BooleanArray(textLength)
        val italicFlags = BooleanArray(textLength)
        for (mark in spans) {
            val ms = mark.start.coerceIn(0, textLength)
            val me = mark.end.coerceIn(0, textLength)
            for (i in ms until me) {
                if (mark.bold) boldFlags[i] = true
                if (mark.italic) italicFlags[i] = true
            }
        }

        val allAlreadySet = (s until e).all { idx ->
            if (toggleBold) boldFlags[idx] else italicFlags[idx]
        }
        val nextValue = !allAlreadySet
        for (i in s until e) {
            if (toggleBold) {
                boldFlags[i] = nextValue
            } else {
                italicFlags[i] = nextValue
            }
        }

        return compressCharFlags(boldFlags, italicFlags)
    }

    fun selectionTraits(
        spans: List<RichTextSpanMark>,
        selection: TextRange,
        textLength: Int
    ): Pair<Boolean, Boolean> {
        if (textLength <= 0 || spans.isEmpty()) return false to false
        val probeStart: Int
        val probeEnd: Int
        if (selection.collapsed) {
            val idx = (selection.start - 1).coerceIn(0, textLength - 1)
            probeStart = idx
            probeEnd = idx + 1
        } else {
            probeStart = selection.min.coerceIn(0, textLength - 1)
            probeEnd = selection.max.coerceIn(probeStart + 1, textLength)
        }

        var allBold = true
        var allItalic = true
        for (pos in probeStart until probeEnd) {
            val hasBold = spans.any { pos in it.start until it.end && it.bold }
            val hasItalic = spans.any { pos in it.start until it.end && it.italic }
            if (!hasBold) allBold = false
            if (!hasItalic) allItalic = false
        }
        return allBold to allItalic
    }

    fun normalizeSpans(spans: List<RichTextSpanMark>, textLength: Int): List<RichTextSpanMark> {
        if (textLength <= 0 || spans.isEmpty()) return emptyList()
        val boldFlags = BooleanArray(textLength)
        val italicFlags = BooleanArray(textLength)
        for (mark in spans) {
            val s = mark.start.coerceIn(0, textLength)
            val e = mark.end.coerceIn(0, textLength)
            for (i in s until e) {
                if (mark.bold) boldFlags[i] = true
                if (mark.italic) italicFlags[i] = true
            }
        }
        return compressCharFlags(boldFlags, italicFlags)
    }

    private fun compressCharFlags(
        boldFlags: BooleanArray,
        italicFlags: BooleanArray
    ): List<RichTextSpanMark> {
        val result = ArrayList<RichTextSpanMark>()
        val len = boldFlags.size
        var idx = 0
        while (idx < len) {
            val b = boldFlags[idx]
            val it = italicFlags[idx]
            if (!b && !it) {
                idx += 1
                continue
            }
            var end = idx + 1
            while (end < len && boldFlags[end] == b && italicFlags[end] == it) {
                end += 1
            }
            result += RichTextSpanMark(start = idx, end = end, bold = b, italic = it)
            idx = end
        }
        return result
    }

    fun buildStyledAnnotatedString(
        text: String,
        spans: List<RichTextSpanMark>,
        colors: PeelColors
    ): AnnotatedString = buildAnnotatedString {
        append(text)
        for (mark in spans) {
            val s = mark.start.coerceIn(0, text.length)
            val e = mark.end.coerceIn(0, text.length)
            if (e > s && (mark.bold || mark.italic)) {
                addStyle(
                    SpanStyle(
                        fontWeight = if (mark.bold) FontWeight.Bold else null,
                        fontStyle = if (mark.italic) FontStyle.Italic else null
                    ),
                    start = s,
                    end = e
                )
            }
        }

        var lineStart = 0
        while (lineStart < text.length) {
            val nl = text.indexOf('\n', lineStart)
            val lineEnd = if (nl == -1) text.length else nl
            if (text.startsWith(UNCHECKED_PREFIX, lineStart)) {
                addStyle(
                    SpanStyle(color = colors.inkSecondary),
                    start = lineStart,
                    end = min(lineEnd, lineStart + 1)
                )
            } else if (text.startsWith(CHECKED_PREFIX, lineStart)) {
                addStyle(
                    SpanStyle(color = colors.waxSage, fontWeight = FontWeight.Bold),
                    start = lineStart,
                    end = min(lineEnd, lineStart + 1)
                )
                val bodyStart = min(lineEnd, lineStart + CHECKED_PREFIX.length)
                if (lineEnd > bodyStart) {
                    addStyle(
                        SpanStyle(
                            color = colors.inkSecondary.copy(alpha = 0.75f),
                            textDecoration = TextDecoration.LineThrough
                        ),
                        start = bodyStart,
                        end = lineEnd
                    )
                }
            }
            if (nl == -1) break
            lineStart = nl + 1
        }
    }
}

internal class RichBodyVisualTransformation(
    private val spans: List<RichTextSpanMark>,
    private val colors: PeelColors
) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText = TransformedText(
        text = EditorRichTextHelper.buildStyledAnnotatedString(text.text, spans, colors),
        offsetMapping = OffsetMapping.Identity
    )
}

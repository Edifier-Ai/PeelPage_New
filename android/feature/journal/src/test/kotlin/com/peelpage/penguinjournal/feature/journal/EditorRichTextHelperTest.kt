package com.peelpage.penguinjournal.feature.journal

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextDecoration
import com.peelpage.penguinjournal.core.data.db.RichTextSpanMark
import com.peelpage.penguinjournal.core.designsystem.theme.LightPeelColors
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EditorRichTextHelperTest {
    @Test
    fun upgradeLegacyChecklistsConvertsLineStartsAndShiftsRichSpans() {
        val raw = "- [ ] First\n- [x] Second\n- [X] Third\nKeep - [ ] inline"
        // "Second" is at indices 18..24 in raw ("- [ ] First\n- [x] " is 18 chars)
        val rawSpans = listOf(RichTextSpanMark(start = 18, end = 24, bold = true, italic = false))

        val (upgraded, spans) = EditorRichTextHelper.upgradeLegacyChecklists(raw, rawSpans)
        assertEquals("☐ First\n☑ Second\n☑ Third\nKeep - [ ] inline", upgraded)
        val secondStart = upgraded.indexOf("Second")
        assertEquals(
            listOf(RichTextSpanMark(start = secondStart, end = secondStart + "Second".length, bold = true, italic = false)),
            spans
        )

        // Text without legacy marker still normalizes out-of-range and overlapping spans
        val (unchanged, normalized) = EditorRichTextHelper.upgradeLegacyChecklists(
            "Hello",
            listOf(
                RichTextSpanMark(-2, 3, bold = true),
                RichTextSpanMark(2, 10, bold = true),
                RichTextSpanMark(0, 5, bold = false, italic = false)
            )
        )
        assertEquals("Hello", unchanged)
        assertEquals(listOf(RichTextSpanMark(0, 5, bold = true, italic = false)), normalized)
    }

    @Test
    fun adjustSpansOnTextEditHandlesInsertDeleteTypingAndEmptyText() {
        // Insert prefix before a bold span shifts it right
        val initialSpans = listOf(RichTextSpanMark(6, 11, bold = true))
        val shifted = EditorRichTextHelper.adjustSpansOnTextEdit(
            oldText = "Hello world",
            newText = "Say Hello world",
            oldSpans = initialSpans,
            typingBold = false,
            typingItalic = false
        )
        assertEquals(listOf(RichTextSpanMark(10, 15, bold = true)), shifted)

        // Typing bold adjacent to an existing bold span merges them cleanly
        val mergedTyping = EditorRichTextHelper.adjustSpansOnTextEdit(
            oldText = "Hello",
            newText = "Hello!",
            oldSpans = listOf(RichTextSpanMark(0, 5, bold = true)),
            typingBold = true,
            typingItalic = false
        )
        assertEquals(listOf(RichTextSpanMark(0, 6, bold = true, italic = false)), mergedTyping)

        // Deleting part of a spanned word shrinks it; deleting all drops it
        val shrunk = EditorRichTextHelper.adjustSpansOnTextEdit(
            oldText = "Hello world",
            newText = "Hello wd",
            oldSpans = listOf(RichTextSpanMark(6, 11, italic = true)),
            typingBold = false,
            typingItalic = false
        )
        assertEquals(listOf(RichTextSpanMark(6, 8, italic = true)), shrunk)

        val cleared = EditorRichTextHelper.adjustSpansOnTextEdit(
            oldText = "Hello",
            newText = "",
            oldSpans = listOf(RichTextSpanMark(0, 5, bold = true)),
            typingBold = true,
            typingItalic = true
        )
        assertTrue(cleared.isEmpty())
    }

    @Test
    fun applyChecklistEnterContinuationContinuesOrExitsChecklist() {
        // Pressing Enter after a non-empty checklist item inserts a new unchecked item
        val oldVal = TextFieldValue("☐ Buy tea", TextRange(9))
        val afterEnter = TextFieldValue("☐ Buy tea\n", TextRange(10))
        val (continued, spans1) = EditorRichTextHelper.applyChecklistEnterContinuation(
            oldValue = oldVal,
            newValue = afterEnter,
            currentSpans = listOf(RichTextSpanMark(2, 9, bold = true))
        )
        assertEquals("☐ Buy tea\n☐ ", continued.text)
        assertEquals(TextRange(12), continued.selection)
        assertEquals(listOf(RichTextSpanMark(2, 9, bold = true)), spans1)

        // Pressing Enter after a checked item continues with an unchecked checkbox
        val oldChecked = TextFieldValue("☑ Done", TextRange(6))
        val afterCheckedEnter = TextFieldValue("☑ Done\n", TextRange(7))
        val (continuedFromChecked, _) = EditorRichTextHelper.applyChecklistEnterContinuation(
            oldValue = oldChecked,
            newValue = afterCheckedEnter,
            currentSpans = emptyList()
        )
        assertEquals("☑ Done\n☐ ", continuedFromChecked.text)
        assertEquals(TextRange(9), continuedFromChecked.selection)

        // Pressing Enter on an empty checklist line removes the empty checkbox prefix
        val oldEmpty = TextFieldValue("☐ First\n☐ ", TextRange(10))
        val afterEmptyEnter = TextFieldValue("☐ First\n☐ \n", TextRange(11))
        val (exited, _) = EditorRichTextHelper.applyChecklistEnterContinuation(
            oldValue = oldEmpty,
            newValue = afterEmptyEnter,
            currentSpans = emptyList()
        )
        assertEquals("☐ First\n", exited.text)
        assertEquals(TextRange(8), exited.selection)

        // Plain text Enter is untouched
        val plainOld = TextFieldValue("Plain line", TextRange(10))
        val plainNew = TextFieldValue("Plain line\n", TextRange(11))
        val (plainOut, _) = EditorRichTextHelper.applyChecklistEnterContinuation(plainOld, plainNew, emptyList())
        assertEquals(plainNew, plainOut)
    }

    @Test
    fun toggleChecklistAtSelectionAndToggleCheckboxAtLineStartWorkAcrossEdgeCases() {
        // Empty text creates initial checkbox
        val (fromEmpty, emptySpans) = EditorRichTextHelper.toggleChecklistAtSelection(
            TextFieldValue("", TextRange(0)),
            emptyList()
        )
        assertEquals("☐ ", fromEmpty.text)
        assertEquals(TextRange(2), fromEmpty.selection)
        assertTrue(emptySpans.isEmpty())

        // Multi-line mixed selection adds checkboxes only to lines missing them
        val mixed = TextFieldValue("☐ One\nTwo\n☑ Three", TextRange(0, 17))
        val (allCheckedStyle, _) = EditorRichTextHelper.toggleChecklistAtSelection(mixed, emptyList())
        assertEquals("☐ One\n☐ Two\n☑ Three", allCheckedStyle.text)

        // Toggling again when all lines are checklist items removes prefixes from every selected line
        val (stripped, _) = EditorRichTextHelper.toggleChecklistAtSelection(
            TextFieldValue(allCheckedStyle.text, TextRange(0, allCheckedStyle.text.length)),
            emptyList()
        )
        assertEquals("One\nTwo\nThree", stripped.text)

        // Individual checkbox toggle at line start
        val checklist = TextFieldValue("☐ Alpha\n☑ Beta", TextRange(0))
        val toggledFirst = EditorRichTextHelper.toggleCheckboxAtLineStart(checklist, 0)
        assertNotNull(toggledFirst)
        assertEquals("☑ Alpha\n☑ Beta", toggledFirst?.text)

        val toggledSecond = EditorRichTextHelper.toggleCheckboxAtLineStart(toggledFirst!!, 8)
        assertNotNull(toggledSecond)
        assertEquals("☑ Alpha\n☐ Beta", toggledSecond?.text)

        assertNull(EditorRichTextHelper.toggleCheckboxAtLineStart(checklist, -1))
        assertNull(EditorRichTextHelper.toggleCheckboxAtLineStart(checklist, 3))
        assertNull(EditorRichTextHelper.toggleCheckboxAtLineStart(checklist, checklist.text.length))
    }

    @Test
    fun toggleSelectionTraitAndSelectionTraitsHandleOverlapsAndCollapsedCursor() {
        val len = 10
        // Apply bold on 0..6
        val boldOnly = EditorRichTextHelper.toggleSelectionTrait(emptyList(), len, 0, 6, toggleBold = true)
        assertEquals(listOf(RichTextSpanMark(0, 6, bold = true, italic = false)), boldOnly)

        // Partial overlap 4..10 -> turns entire 4..10 bold and merges into 0..10
        val expandedBold = EditorRichTextHelper.toggleSelectionTrait(boldOnly, len, 4, 10, toggleBold = true)
        assertEquals(listOf(RichTextSpanMark(0, 10, bold = true, italic = false)), expandedBold)

        // Apply italic on 3..7 -> splits into [0..3 bold], [3..7 bold+italic], [7..10 bold]
        val combined = EditorRichTextHelper.toggleSelectionTrait(expandedBold, len, 3, 7, toggleBold = false)
        assertEquals(
            listOf(
                RichTextSpanMark(0, 3, bold = true, italic = false),
                RichTextSpanMark(3, 7, bold = true, italic = true),
                RichTextSpanMark(7, 10, bold = true, italic = false)
            ),
            combined
        )

        // Query traits on exact overlapping vs wider range vs collapsed cursor
        assertEquals(true to true, EditorRichTextHelper.selectionTraits(combined, TextRange(3, 7), len))
        assertEquals(true to false, EditorRichTextHelper.selectionTraits(combined, TextRange(0, 7), len))
        assertEquals(true to true, EditorRichTextHelper.selectionTraits(combined, TextRange(5), len))
        assertEquals(true to false, EditorRichTextHelper.selectionTraits(combined, TextRange(0), len))

        // Toggling bold off on 3..7 preserves italic on 3..7
        val unboldMid = EditorRichTextHelper.toggleSelectionTrait(combined, len, 3, 7, toggleBold = true)
        assertEquals(
            listOf(
                RichTextSpanMark(0, 3, bold = true, italic = false),
                RichTextSpanMark(3, 7, bold = false, italic = true),
                RichTextSpanMark(7, 10, bold = true, italic = false)
            ),
            unboldMid
        )

        // Collapsed or inverted range is a no-op
        assertEquals(unboldMid, EditorRichTextHelper.toggleSelectionTrait(unboldMid, len, 4, 4, toggleBold = true))
        assertEquals(unboldMid, EditorRichTextHelper.toggleSelectionTrait(unboldMid, len, 6, 2, toggleBold = false))
        assertEquals(false to false, EditorRichTextHelper.selectionTraits(emptyList(), TextRange(0, 5), len))
    }

    @Test
    fun buildStyledAnnotatedStringAndVisualTransformationRenderBoldItalicAndChecklists() {
        val text = "☐ Open\n☑ Done\nBoldItalic"
        val boldItalicStart = text.indexOf("BoldItalic")
        val spans = listOf(
            RichTextSpanMark(boldItalicStart, text.length, bold = true, italic = true)
        )

        val annotated = EditorRichTextHelper.buildStyledAnnotatedString(text, spans, LightPeelColors)
        assertEquals(text, annotated.text)

        val richRange = annotated.spanStyles.firstOrNull {
            it.start == boldItalicStart && it.end == text.length
        }
        assertNotNull(richRange)
        assertEquals(FontWeight.Bold, richRange?.item?.fontWeight)
        assertEquals(FontStyle.Italic, richRange?.item?.fontStyle)

        // Checked line body has LineThrough decoration
        val doneStart = text.indexOf("Done")
        val strikeRange = annotated.spanStyles.firstOrNull {
            it.start == doneStart && it.end == doneStart + "Done".length
        }
        assertNotNull(strikeRange)
        assertEquals(TextDecoration.LineThrough, strikeRange?.item?.textDecoration)

        // Visual transformation preserves identity OffsetMapping
        val transformation = RichBodyVisualTransformation(spans, LightPeelColors)
        val transformed = transformation.filter(AnnotatedString(text))
        assertEquals(OffsetMapping.Identity, transformed.offsetMapping)
        assertEquals(annotated.text, transformed.text.text)
        assertEquals(annotated.spanStyles.size, transformed.text.spanStyles.size)
    }

    @Test
    fun exportRendererDetectsCjkLanguagesAndCharactersAccurately() {
        // English & Latin accented text with non-CJK languages -> false
        assertFalse(ExportRenderer.containsCjkCharacters("Hello PeelPage 2026!"))
        assertFalse(ExportRenderer.containsCjkCharacters("Café résumé naïve Über España"))
        assertFalse(ExportRenderer.containsCjkCharacters(""))
        assertFalse(ExportRenderer.containsCjkCharacters("🐧✨❄️"))
        assertFalse(ExportRenderer.shouldUseCjkTypeface("en", "A cozy morning journal."))
        assertFalse(ExportRenderer.shouldUseCjkTypeface("de", "Tagebuch mit Umlauten äöüß"))
        assertFalse(ExportRenderer.shouldUseCjkTypeface("fr", "Journal d'hiver à Paris"))
        assertFalse(ExportRenderer.shouldUseCjkTypeface("es", "¡Hola pingüino!"))

        // CJK text detected even when app language is English
        assertTrue(ExportRenderer.containsCjkCharacters("Today I wrote 一篇日记"))
        assertTrue(ExportRenderer.containsCjkCharacters("Hiragana こんにちは"))
        assertTrue(ExportRenderer.containsCjkCharacters("Katakana ペンギン"))
        assertTrue(ExportRenderer.containsCjkCharacters("Hangul 안녕하세요"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("en", "Today I wrote 一篇日记"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("en", "ペンギン"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("en", "펭귄"))

        // CJK locale always uses CJK typeface even for English-only text
        assertTrue(ExportRenderer.shouldUseCjkTypeface("ja", "English title"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("ko", "English title"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("zh", "English title"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface("zh-Hans", "English title"))
        assertTrue(ExportRenderer.shouldUseCjkTypeface(" JA ", "English title"))
    }
}

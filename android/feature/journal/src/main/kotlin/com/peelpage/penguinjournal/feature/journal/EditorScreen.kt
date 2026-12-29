package com.peelpage.penguinjournal.feature.journal

import android.Manifest
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.RichTextSpanMark
import com.peelpage.penguinjournal.core.data.store.CollageComboEntry
import com.peelpage.penguinjournal.core.data.store.CustomStickerEntry
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.PaperBackground
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinCompanionActivity
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinCompanionView
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.policy.PaperPolicy
import com.peelpage.penguinjournal.core.domain.policy.PhotoPolicy
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsEventName
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsParamKey
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.analytics.OnDevicePenguinNoteGenerator
import com.peelpage.penguinjournal.core.platform.speech.DictationController
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.random.Random

private data class EditorTextUndoEntry(
    val title: String,
    val bodyText: String,
    val bodySelection: TextRange,
    val bodySpans: List<RichTextSpanMark>
)

private enum class ActiveEditorSheet {
    MOOD,
    PAPER,
    TYPE_BODY,
    TYPE_FREE_TEXT,
    PROMPTS,
    STICKERS,
    CHECKOUT,
    COMBOS,
    TEMPLATES,
    LAYERS,
    SOUNDS,
    SHARE_CARD,
    EXPORT
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EditorScreen(
    entryId: String,
    initialStickerKey: String?,
    initialPromptTitle: String?,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onClose: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val density = LocalDensity.current
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode
    val quietMode = appState.penguinState.quietMode

    val scrollState = rememberScrollState()
    val titleFocusRequester = remember { FocusRequester() }
    val bodyFocusRequester = remember { FocusRequester() }
    val undoStack = remember { CanvasUndoStack(maxDepth = 40) }
    val textUndoHistory = remember { mutableStateListOf<EditorTextUndoEntry>() }
    val dictationController = remember(context) { DictationController(context) }
    val isListening by dictationController.isListening.collectAsState()
    val partialTranscript by dictationController.partialTranscript.collectAsState()
    val isOnDeviceDictation by dictationController.isOnDeviceRecognition.collectAsState()
    val activeAmbient by SoundPlayer.activeAmbient.collectAsState()
    val isAiSupported = remember(context) {
        appState.isAiSupportedOnDevice || OnDevicePenguinNoteGenerator.isDeviceAiAvailable(context)
    }

    var baseEntry by remember(entryId) { mutableStateOf<JournalEntryEntity?>(null) }
    var initialized by remember(entryId) { mutableStateOf(false) }
    var titleText by remember(entryId) { mutableStateOf("") }
    var bodyValue by remember(entryId) { mutableStateOf(TextFieldValue("")) }
    var bodySpans by remember(entryId) { mutableStateOf<List<RichTextSpanMark>>(emptyList()) }
    var fontId by remember(entryId) { mutableStateOf("rounded") }
    var fontSize by remember(entryId) { mutableDoubleStateOf(16.0) }
    var lineSpacing by remember(entryId) { mutableDoubleStateOf(8.0) }
    var paperThemeId by remember(entryId) { mutableStateOf(PaperPolicy.FREE_THEME_ID) }
    var moodStickerId by remember(entryId) { mutableStateOf("stk_mood_calm") }
    var canvas by remember(entryId) { mutableStateOf(CanvasDocument.empty) }

    val sessionAttachments = remember(entryId) { mutableStateMapOf<String, JournalAttachmentEntity>() }
    var dirtyRevision by remember(entryId) { mutableIntStateOf(0) }
    var isClosing by remember(entryId) { mutableStateOf(false) }
    var isSavingOrImporting by remember(entryId) { mutableStateOf(false) }

    var isTitleFocused by remember { mutableStateOf(false) }
    var isBodyFocused by remember { mutableStateOf(false) }
    var typingBold by remember { mutableStateOf(false) }
    var typingItalic by remember { mutableStateOf(false) }
    var showQuickStickerTray by remember(entryId) { mutableStateOf(true) }
    var isPlacingText by remember { mutableStateOf(false) }
    var selectedPieceId by remember { mutableStateOf<String?>(null) }
    var editingTextBoxId by remember { mutableStateOf<String?>(null) }
    var didRecordUndoForCurrentFreeEdit by remember { mutableStateOf(false) }
    var tapJitterCounter by remember { mutableIntStateOf(0) }
    var activePeelDrag by remember { mutableStateOf<ActiveStickerPeelDrag?>(null) }
    var rootOriginInRoot by remember { mutableStateOf(Offset.Zero) }
    var stageGeometry by remember { mutableStateOf(EditorStageGeometry()) }
    var bouncingPieceIds by remember { mutableStateOf<Set<String>>(emptySet()) }

    var companionActivity by remember { mutableStateOf(PenguinCompanionActivity.IDLE) }
    var companionRevertJob by remember { mutableStateOf<Job?>(null) }

    var activeSheet by remember { mutableStateOf<ActiveEditorSheet?>(null) }
    var showAddNoteDialog by remember { mutableStateOf(false) }
    var stickyNoteDraft by remember { mutableStateOf("") }
    var showPhotoLimitDialog by remember { mutableStateOf(false) }
    var showDeleteConfirmDialog by remember { mutableStateOf(false) }

    var ceremonyFishEarned by remember { mutableStateOf<Int?>(null) }
    var ceremonyTopUpHint by remember { mutableIntStateOf(0) }
    var ceremonyClaimableCount by remember { mutableIntStateOf(0) }
    var ceremonyPenguinNote by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(appState.attachmentsByEntry[entryId]) {
        val incoming = appState.attachmentsByEntry[entryId].orEmpty()
        for (att in incoming) {
            sessionAttachments[att.id] = att
        }
    }

    LaunchedEffect(entryId) {
        val loaded = appState.entries.firstOrNull { it.id == entryId }
            ?: appStore.journalDatabase.journalDao().getEntryById(entryId)
            ?: JournalEntryEntity(
                id = entryId,
                entryDateKey = DateKeys.day(System.currentTimeMillis()),
                isDraft = true
            )
        val dbAttachments = appStore.journalDatabase.journalDao().getAttachmentsForEntry(entryId)
        for (att in dbAttachments) {
            sessionAttachments[att.id] = att
        }

        val ownedKeys = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val (upgradedBody, upgradedSpans) = EditorRichTextHelper.upgradeLegacyChecklists(
            rawText = loaded.bodyText,
            rawSpans = loaded.bodySpans
        )
        var initialCanvas = CanvasDocument.decodeLongStrip(loaded.canvasLayoutJSON)
            .clearingLocks(ownedKeys)

        if (!initialStickerKey.isNullOrBlank() && initialCanvas.items.none { it.stickerId == initialStickerKey }) {
            val isTape = initialStickerKey.startsWith("tape_")
            val maxZ = initialCanvas.items.maxOfOrNull { it.zIndex } ?: 0
            val seededPiece = CanvasItem(
                id = UUID.randomUUID().toString(),
                type = if (isTape) "washi_tape" else "sticker",
                stickerId = initialStickerKey,
                x = 0.62,
                y = 0.28,
                widthRatio = if (isTape) 0.34 else 0.26,
                rotationDeg = -6.0,
                zIndex = maxZ + 1,
                isPreviewLocked = !ownedKeys.contains(initialStickerKey)
            )
            initialCanvas = initialCanvas.copy(items = initialCanvas.items + seededPiece)
        }

        val hasExistingContent = loaded.hasContent(sessionAttachments.size)
        val resolvedTitle = if (
            !initialPromptTitle.isNullOrBlank() &&
            !hasExistingContent &&
            loaded.title.isBlank()
        ) {
            initialPromptTitle.trim()
        } else {
            loaded.title
        }

        val isExistingRecorded = loaded.isRecorded(sessionAttachments.size) ||
            (hasExistingContent && initialStickerKey == null && initialPromptTitle == null)

        baseEntry = loaded
        titleText = resolvedTitle
        bodyValue = TextFieldValue(text = upgradedBody, selection = TextRange(upgradedBody.length))
        bodySpans = upgradedSpans
        fontId = loaded.fontID
        fontSize = loaded.fontSize
        lineSpacing = loaded.lineSpacing
        paperThemeId = loaded.paperThemeId
        moodStickerId = loaded.moodStickerId
        canvas = initialCanvas
        showQuickStickerTray = !isExistingRecorded
        undoStack.reset()
        textUndoHistory.clear()
        initialized = true
        SoundPlayer.play(EditorSFX.PAGE_PEEL)
    }

    LaunchedEffect(
        appState.ownedStickerKeys,
        appState.ownedPackIds,
        appState.gachaOwnedIds,
        appState.penguinState.postcards,
        appState.isPro
    ) {
        if (initialized) {
            val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
            val unlocked = canvas.clearingLocks(owned)
            if (unlocked != canvas) {
                canvas = unlocked
                dirtyRevision += 1
            }
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            companionRevertJob?.cancel()
            dictationController.stopDictation()
            SoundPlayer.stopAmbient()
        }
    }

    fun buildCurrentEntrySnapshot(overrideCanvas: CanvasDocument = canvas): JournalEntryEntity {
        val base = baseEntry ?: JournalEntryEntity(
            id = entryId,
            entryDateKey = DateKeys.day(System.currentTimeMillis()),
            isDraft = true
        )
        return base.copy(
            title = titleText,
            bodyText = bodyValue.text,
            bodySpansJson = JournalEntryEntity.encodeSpans(bodySpans),
            plainTextPreview = bodyValue.text.trim().take(180),
            moodStickerId = moodStickerId,
            paperThemeId = paperThemeId,
            canvasLayoutJSON = CanvasDocument.encodeLongStrip(overrideCanvas),
            fontID = fontId,
            fontSize = fontSize,
            lineSpacing = lineSpacing
        )
    }

    fun activePhotoAttachmentCount(targetCanvas: CanvasDocument = canvas): Int {
        val refIds = targetCanvas.items.mapNotNull { it.attachmentId }.toSet()
        return sessionAttachments.values.count { refIds.contains(it.id) }
    }

    fun hasSubstantiveDraftContent(targetCanvas: CanvasDocument = canvas): Boolean {
        val cleaned = targetCanvas.removingLockedItems()
        val snap = buildCurrentEntrySnapshot(overrideCanvas = cleaned)
        return snap.hasContent(activePhotoAttachmentCount(cleaned))
    }

    LaunchedEffect(dirtyRevision) {
        if (!initialized || dirtyRevision <= 0 || isClosing) return@LaunchedEffect
        delay(300L)
        if (isClosing) return@LaunchedEffect
        val base = baseEntry ?: return@LaunchedEffect
        if (base.isDraft && !hasSubstantiveDraftContent()) return@LaunchedEffect
        val snap = buildCurrentEntrySnapshot()
        appStore.saveEntryDraft(snap)
        baseEntry = snap
    }

    fun markCompanion(
        activity: PenguinCompanionActivity,
        revertTo: PenguinCompanionActivity,
        delayMillis: Long
    ) {
        companionActivity = activity
        companionRevertJob?.cancel()
        companionRevertJob = scope.launch {
            delay(delayMillis)
            companionActivity = revertTo
        }
    }

    fun triggerPieceBounce(pieceId: String) {
        if (quietMode) return
        bouncingPieceIds = bouncingPieceIds + pieceId
        scope.launch {
            delay(360L)
            bouncingPieceIds = bouncingPieceIds - pieceId
        }
    }

    fun recordCanvasUndo() {
        undoStack.record(
            EditorUndoSnapshot(
                canvas = canvas,
                paperThemeId = paperThemeId,
                moodStickerId = moodStickerId
            )
        )
    }

    fun recordTextUndoSnapshot() {
        val snap = EditorTextUndoEntry(
            title = titleText,
            bodyText = bodyValue.text,
            bodySelection = bodyValue.selection,
            bodySpans = bodySpans
        )
        val last = textUndoHistory.lastOrNull()
        if (last != null && last.title == snap.title && last.bodyText == snap.bodyText && last.bodySpans == snap.bodySpans) {
            return
        }
        textUndoHistory.add(snap)
        if (textUndoHistory.size > 30) {
            textUndoHistory.removeAt(0)
        }
    }

    fun endEditingFreeTextBox(removeIfEmpty: Boolean, clearSelection: Boolean) {
        val editingId = editingTextBoxId ?: return
        editingTextBoxId = null
        didRecordUndoForCurrentFreeEdit = false
        val idx = canvas.items.indexOfFirst { it.id == editingId }
        if (idx >= 0) {
            val target = canvas.items[idx]
            val trimmed = target.caption?.trim().orEmpty()
            if (removeIfEmpty && target.type == "text_box" && trimmed.isEmpty()) {
                val updated = canvas.items.filterNot { it.id == editingId }
                canvas = canvas.copy(items = updated)
                if (selectedPieceId == editingId) {
                    selectedPieceId = null
                }
            } else if (clearSelection && selectedPieceId == editingId) {
                selectedPieceId = null
            }
        }
        dirtyRevision += 1
    }

    fun dismissKeyboard() {
        if (editingTextBoxId != null) {
            endEditingFreeTextBox(removeIfEmpty = true, clearSelection = true)
        }
        isTitleFocused = false
        isBodyFocused = false
        focusManager.clearFocus(force = true)
        keyboardController?.hide()
    }

    fun performCanvasUndo() {
        if (editingTextBoxId != null) {
            endEditingFreeTextBox(removeIfEmpty = false, clearSelection = false)
        }
        val current = EditorUndoSnapshot(canvas, paperThemeId, moodStickerId)
        val restored = undoStack.undo(current) ?: return
        canvas = restored.canvas
        paperThemeId = restored.paperThemeId
        moodStickerId = restored.moodStickerId
        dirtyRevision += 1
    }

    fun performCanvasRedo() {
        if (editingTextBoxId != null) {
            endEditingFreeTextBox(removeIfEmpty = false, clearSelection = false)
        }
        val current = EditorUndoSnapshot(canvas, paperThemeId, moodStickerId)
        val restored = undoStack.redo(current) ?: return
        canvas = restored.canvas
        paperThemeId = restored.paperThemeId
        moodStickerId = restored.moodStickerId
        dirtyRevision += 1
    }

    fun performCompactKeyboardUndo() {
        if ((isTitleFocused || isBodyFocused) && textUndoHistory.isNotEmpty()) {
            val prev = textUndoHistory.removeAt(textUndoHistory.lastIndex)
            titleText = prev.title
            bodyValue = TextFieldValue(text = prev.bodyText, selection = prev.bodySelection)
            bodySpans = prev.bodySpans
            dirtyRevision += 1
            return
        }
        performCanvasUndo()
    }

    val isImeVisible = WindowInsets.isImeVisible
    val isFormatBarVisible = isImeVisible || isTitleFocused || isBodyFocused || editingTextBoxId != null
    val activeTextBoxItem = remember(canvas.items, editingTextBoxId, selectedPieceId) {
        val id = editingTextBoxId ?: selectedPieceId
        id?.let { targetId -> canvas.items.firstOrNull { it.id == targetId && it.isFreeTextPiece() } }
    }

    val bottomCanvasOverlayInsetDp = when {
        isFormatBarVisible -> 56.dp
        isPlacingText -> 156.dp
        activeTextBoxItem != null -> 214.dp
        showQuickStickerTray -> 252.dp
        else -> 156.dp
    }
    val composerBottomInsetDp = when {
        isFormatBarVisible -> 56.dp
        isPlacingText -> 204.dp
        activeTextBoxItem != null -> 258.dp
        showQuickStickerTray -> 296.dp
        else -> 204.dp
    }
    val bottomOverlayInsetPx = with(density) { bottomCanvasOverlayInsetDp.toPx() }

    fun nextJitteredPlacement(baseX: Double, baseY: Double, baseRot: Double): Triple<Double, Double, Double> {
        val idx = tapJitterCounter
        tapJitterCounter += 1
        if (idx == 0 && canvas.items.isEmpty()) {
            return Triple(baseX, baseY, baseRot)
        }
        val offsetsX = doubleArrayOf(0.0, -0.14, 0.11, -0.22, 0.06, -0.09, 0.15)
        val offsetsY = doubleArrayOf(0.0, 0.06, 0.11, -0.05, 0.14, -0.07, 0.04)
        val rotDeltas = doubleArrayOf(0.0, 7.0, -5.0, 9.0, -8.0, 4.0, -6.0)
        val slot = idx % offsetsX.size
        val cx = (baseX + offsetsX[slot]).coerceIn(0.16, 0.84)
        val cy = (baseY + offsetsY[slot]).coerceIn(0.10, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
        return Triple(cx, cy, baseRot + rotDeltas[slot])
    }

    fun placeCatalogSticker(item: StickerItem, isLocked: Boolean, dropNorm: Pair<Double, Double>? = null) {
        recordCanvasUndo()
        val kind = if (item.itemKey.startsWith("tape_")) "washi_tape" else "sticker"
        val viewportY = stageGeometry.suggestedViewportY(bottomOverlayInsetPx)
        val spot = nextJitteredPlacement(0.62, viewportY, -6.0)
        val targetX = dropNorm?.first ?: spot.first
        val targetY = dropNorm?.second ?: spot.second
        val targetRot = if (dropNorm != null) Random.nextDouble(-7.0, 7.0) else spot.third
        val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0
        val catalogUrl = appState.catalogPacks
            .asSequence()
            .flatMap { it.items.asSequence() }
            .firstOrNull { it.itemKey == item.itemKey }
            ?.resolvedRemoteUrl
            ?: item.resolvedRemoteUrl

        val piece = CanvasItem(
            id = UUID.randomUUID().toString(),
            type = kind,
            stickerId = item.itemKey,
            stickerImageURL = catalogUrl,
            x = targetX,
            y = targetY,
            widthRatio = if (kind == "washi_tape") 0.34 else 0.26,
            rotationDeg = targetRot,
            zIndex = maxZ + 1,
            isPreviewLocked = isLocked
        ).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)

        canvas = canvas.copy(items = canvas.items + piece)
        selectedPieceId = piece.id
        triggerPieceBounce(piece.id)
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        markCompanion(PenguinCompanionActivity.STICKER_ADDED, PenguinCompanionActivity.IDLE, 2000L)
        dirtyRevision += 1
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(
                AnalyticsParamKey.TOOL_TYPE to kind,
                AnalyticsParamKey.LOCKED_PREVIEW to isLocked.toString()
            ),
            optedOut = appState.analyticsOptOut
        )
    }

    fun placeCustomSticker(custom: CustomStickerEntry, dropNorm: Pair<Double, Double>? = null) {
        recordCanvasUndo()
        val viewportY = stageGeometry.suggestedViewportY(bottomOverlayInsetPx)
        val spot = nextJitteredPlacement(0.56, viewportY, -4.0)
        val targetX = dropNorm?.first ?: spot.first
        val targetY = dropNorm?.second ?: spot.second
        val targetRot = if (dropNorm != null) Random.nextDouble(-6.0, 6.0) else spot.third
        val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0

        val piece = CanvasItem(
            id = UUID.randomUUID().toString(),
            type = "sticker",
            stickerId = "custom_${custom.id}",
            stickerImageURL = custom.uri,
            x = targetX,
            y = targetY,
            widthRatio = 0.26,
            rotationDeg = targetRot,
            zIndex = maxZ + 1,
            isPreviewLocked = false
        ).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)

        canvas = canvas.copy(items = canvas.items + piece)
        selectedPieceId = piece.id
        triggerPieceBounce(piece.id)
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        markCompanion(PenguinCompanionActivity.STICKER_ADDED, PenguinCompanionActivity.IDLE, 2000L)
        dirtyRevision += 1
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(AnalyticsParamKey.TOOL_TYPE to "custom_sticker"),
            optedOut = appState.analyticsOptOut
        )
    }

    fun placeQuickPayload(payload: QuickPeelPayload, dropNorm: Pair<Double, Double>? = null) {
        when (payload) {
            is QuickPeelPayload.Catalog -> placeCatalogSticker(payload.item, payload.isLocked, dropNorm)
            is QuickPeelPayload.Custom -> placeCustomSticker(payload.entry, dropNorm)
        }
    }

    fun insertTextIntoActiveTarget(extraText: String) {
        if (extraText.isEmpty()) return
        val editingId = editingTextBoxId
        if (editingId != null) {
            if (!didRecordUndoForCurrentFreeEdit) {
                recordCanvasUndo()
                didRecordUndoForCurrentFreeEdit = true
            }
            val updated = canvas.items.map { item ->
                if (item.id == editingId) {
                    item.copy(caption = item.caption.orEmpty() + extraText)
                } else {
                    item
                }
            }
            canvas = canvas.copy(items = updated)
            dirtyRevision += 1
            return
        }
        if (isTitleFocused) {
            recordTextUndoSnapshot()
            titleText += extraText.replace("\n", " ").trim()
            dirtyRevision += 1
            return
        }
        recordTextUndoSnapshot()
        val oldText = bodyValue.text
        val selMin = bodyValue.selection.min.coerceIn(0, oldText.length)
        val selMax = bodyValue.selection.max.coerceIn(selMin, oldText.length)
        val nextText = oldText.substring(0, selMin) + extraText + oldText.substring(selMax)
        val nextCursor = selMin + extraText.length
        bodySpans = EditorRichTextHelper.adjustSpansOnTextEdit(
            oldText = oldText,
            newText = nextText,
            oldSpans = bodySpans,
            typingBold = typingBold,
            typingItalic = typingItalic
        )
        bodyValue = TextFieldValue(text = nextText, selection = TextRange(nextCursor))
        dirtyRevision += 1
    }

    fun startDictationNow() {
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(AnalyticsParamKey.TOOL_TYPE to "dictation"),
            optedOut = appState.analyticsOptOut
        )
        val tag = L10n.localeFor(lang).toLanguageTag()
        dictationController.startDictation(
            languageTag = tag,
            onFinalResult = { transcript ->
                val spacer = if (
                    !isTitleFocused &&
                    editingTextBoxId == null &&
                    bodyValue.text.isNotEmpty() &&
                    !bodyValue.text.endsWith(" ") &&
                    !bodyValue.text.endsWith("\n")
                ) {
                    " "
                } else {
                    ""
                }
                insertTextIntoActiveTarget(spacer + transcript)
                markCompanion(PenguinCompanionActivity.TYPING, PenguinCompanionActivity.PAUSED, 3000L)
            },
            onErrorKey = { errKey ->
                callbacks.onShowToast(L10n.text(errKey, lang), null, null, null)
            }
        )
    }

    val micPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            startDictationNow()
        } else {
            callbacks.onShowToast(L10n.text("editor.dictation.denied", lang), null, null, null)
        }
    }

    fun toggleDictation() {
        PeelHaptics.soft(context, 0.65f)
        if (isListening) {
            dictationController.stopDictation()
            return
        }
        if (!dictationController.hasRecordAudioPermission()) {
            micPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
            return
        }
        startDictationNow()
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri == null || isSavingOrImporting) return@rememberLauncherForActivityResult
        scope.launch {
            isSavingOrImporting = true
            val existingCount = activePhotoAttachmentCount()
            if (!PhotoPolicy.canAddPhoto(existingCount, appState.isPro)) {
                isSavingOrImporting = false
                showPhotoLimitDialog = true
                return@launch
            }
            val currentSnap = buildCurrentEntrySnapshot()
            appStore.saveEntryDraft(currentSnap)
            baseEntry = currentSnap
            val imported = appStore.importPhotoAttachment(entryId, uri)
            isSavingOrImporting = false
            if (imported != null) {
                sessionAttachments[imported.id] = imported
                recordCanvasUndo()
                val viewportY = stageGeometry.suggestedViewportY(bottomOverlayInsetPx)
                val spot = nextJitteredPlacement(0.44, viewportY, 3.0)
                val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0
                val polaroid = CanvasItem(
                    id = UUID.randomUUID().toString(),
                    type = "polaroid_photo",
                    attachmentId = imported.id,
                    frameStyleId = "frame_cream_tape",
                    caption = "",
                    x = spot.first,
                    y = spot.second,
                    widthRatio = 0.46,
                    rotationDeg = spot.third,
                    zIndex = maxZ + 1
                ).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
                canvas = canvas.copy(items = canvas.items + polaroid)
                selectedPieceId = polaroid.id
                triggerPieceBounce(polaroid.id)
                PeelHaptics.soft(context)
                SoundPlayer.play(EditorSFX.STICKER_DROP)
                markCompanion(PenguinCompanionActivity.STICKER_ADDED, PenguinCompanionActivity.IDLE, 2000L)
                dirtyRevision += 1
                AnalyticsService(context).track(
                    eventName = AnalyticsEventName.EDITOR_TOOL_USE,
                    props = mapOf(AnalyticsParamKey.TOOL_TYPE to "image"),
                    optedOut = appState.analyticsOptOut
                )
            }
        }
    }

    fun requestPickPhoto() {
        if (isSavingOrImporting) return
        val existingCount = activePhotoAttachmentCount()
        if (!PhotoPolicy.canAddPhoto(existingCount, appState.isPro)) {
            showPhotoLimitDialog = true
            return
        }
        photoPickerLauncher.launch(
            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
        )
    }

    suspend fun pruneOrphanedAttachments(targetCanvas: CanvasDocument) {
        val referenced = targetCanvas.items.mapNotNull { it.attachmentId }.toSet()
        val orphanIds = sessionAttachments.keys.filter { !referenced.contains(it) }
        for (orphanId in orphanIds) {
            sessionAttachments.remove(orphanId)
            appStore.journalDatabase.journalDao().deleteAttachment(orphanId)
        }
    }

    fun finishClose() {
        isClosing = true
        companionRevertJob?.cancel()
        dictationController.stopDictation()
        SoundPlayer.stopAmbient()
        onClose()
    }

    fun closeWithoutReward() {
        if (isSavingOrImporting) return
        if (ceremonyFishEarned != null) {
            ceremonyFishEarned = null
            finishClose()
            return
        }
        dismissKeyboard()
        selectedPieceId = null
        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val cleanedCanvas = canvas.clearingLocks(owned).removingLockedItems()
        canvas = cleanedCanvas
        val cleanedSnapshot = buildCurrentEntrySnapshot(overrideCanvas = cleanedCanvas)
        isSavingOrImporting = true
        scope.launch {
            pruneOrphanedAttachments(cleanedCanvas)
            appStore.saveEntryDraft(cleanedSnapshot)
            appStore.discardIfEmptyDraft(entryId, initialPromptTitle)
            isSavingOrImporting = false
            finishClose()
        }
    }

    fun finalizeSaveAndShowCeremony() {
        if (isSavingOrImporting) return
        dismissKeyboard()
        selectedPieceId = null
        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val unlockedCanvas = canvas.clearingLocks(owned)
        canvas = unlockedCanvas
        val snapshot = buildCurrentEntrySnapshot(overrideCanvas = unlockedCanvas)
        val attachCount = activePhotoAttachmentCount(unlockedCanvas)

        isSavingOrImporting = true
        scope.launch {
            pruneOrphanedAttachments(unlockedCanvas)
            if (!snapshot.hasContent(attachCount)) {
                appStore.saveEntryDraft(snapshot)
                appStore.discardIfEmptyDraft(entryId, initialPromptTitle)
                isSavingOrImporting = false
                finishClose()
                return@launch
            }

            val saveResult = appStore.finalizeAndRewardEntry(snapshot)
            baseEntry = snapshot.copy(isDraft = false, rewardClaimed = true)
            companionActivity = PenguinCompanionActivity.SAVED
            val combinedText = "${snapshot.bodyText.trim()}\n${snapshot.canvasTextSummary().trim()}".trim()
            ceremonyPenguinNote = if (
                isAiSupported &&
                appState.penguinNoteAiEnabled &&
                combinedText.isNotEmpty()
            ) {
                OnDevicePenguinNoteGenerator.generateLocalWarmNote(moodStickerId, lang)
            } else {
                null
            }
            ceremonyTopUpHint = saveResult.shortEntryTopUpHint
            ceremonyClaimableCount = saveResult.claimableRewardCount
            ceremonyFishEarned = saveResult.totalFishEarned
            isSavingOrImporting = false
        }
    }

    fun attemptSave() {
        if (isSavingOrImporting || !initialized) return
        dismissKeyboard()
        selectedPieceId = null
        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val refreshed = canvas.clearingLocks(owned)
        canvas = refreshed
        if (refreshed.lockedItemIDs.isEmpty()) {
            finalizeSaveAndShowCeremony()
        } else {
            scope.launch {
                val snap = buildCurrentEntrySnapshot(overrideCanvas = refreshed)
                appStore.saveEntryDraft(snap)
                baseEntry = snap
                activeSheet = ActiveEditorSheet.CHECKOUT
            }
        }
    }

    BackHandler(enabled = true) {
        when {
            ceremonyFishEarned != null -> {
                ceremonyFishEarned = null
                finishClose()
            }
            isPlacingText -> isPlacingText = false
            editingTextBoxId != null -> endEditingFreeTextBox(removeIfEmpty = true, clearSelection = true)
            selectedPieceId != null -> selectedPieceId = null
            else -> closeWithoutReward()
        }
    }

    fun toggleStartPlacingText() {
        PeelHaptics.selection(context)
        if (isPlacingText) {
            isPlacingText = false
            return
        }
        dismissKeyboard()
        selectedPieceId = null
        isPlacingText = true
    }

    fun placeFreeTextBoxAt(normX: Double, normY: Double) {
        isPlacingText = false
        recordCanvasUndo()
        val edgeRoom = min(normX, 1.0 - normX)
        val widthRatio = (edgeRoom * 1.9).coerceIn(0.32, 0.52)
        val halfW = widthRatio * 0.5
        val clampedX = normX.coerceIn(halfW + 0.03, 1.0 - halfW - 0.03)
        val clampedY = normY.coerceIn(0.06, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
        val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0

        val piece = CanvasItem(
            id = UUID.randomUUID().toString(),
            type = "text_box",
            frameStyleId = FreeTextBackdropStyle.PLAIN.rawValue,
            caption = "",
            x = clampedX,
            y = clampedY,
            widthRatio = widthRatio,
            rotationDeg = 0.0,
            zIndex = maxZ + 1,
            fontID = fontId,
            fontSize = fontSize,
            textColorToken = FreeTextInkToken.INK.rawValue,
            textAlignment = FreeTextAlignment.LEADING.rawValue
        ).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)

        canvas = canvas.copy(items = canvas.items + piece)
        selectedPieceId = piece.id
        editingTextBoxId = piece.id
        didRecordUndoForCurrentFreeEdit = true
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        dirtyRevision += 1
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(AnalyticsParamKey.TOOL_TYPE to "text_box"),
            optedOut = appState.analyticsOptOut
        )
    }

    fun mutateFreeTextPiece(targetId: String, recordUndo: Boolean = true, transform: (CanvasItem) -> CanvasItem) {
        if (recordUndo) {
            if (editingTextBoxId == targetId) {
                if (!didRecordUndoForCurrentFreeEdit) {
                    recordCanvasUndo()
                    didRecordUndoForCurrentFreeEdit = true
                }
            } else {
                recordCanvasUndo()
            }
        }
        canvas = canvas.copy(
            items = canvas.items.map { item ->
                if (item.id == targetId) {
                    transform(item).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
                } else {
                    item
                }
            }
        )
        dirtyRevision += 1
    }

    fun toggleBodyTrait(toggleBold: Boolean) {
        val sel = bodyValue.selection
        if (!sel.collapsed && bodyValue.text.isNotEmpty()) {
            recordTextUndoSnapshot()
            bodySpans = EditorRichTextHelper.toggleSelectionTrait(
                spans = bodySpans,
                textLength = bodyValue.text.length,
                start = sel.min,
                end = sel.max,
                toggleBold = toggleBold
            )
            val (b, i) = EditorRichTextHelper.selectionTraits(bodySpans, sel, bodyValue.text.length)
            typingBold = b
            typingItalic = i
            dirtyRevision += 1
        } else if (toggleBold) {
            typingBold = !typingBold
        } else {
            typingItalic = !typingItalic
        }
    }

    fun toggleBodyChecklist() {
        recordTextUndoSnapshot()
        val (nextVal, nextSpans) = EditorRichTextHelper.toggleChecklistAtSelection(bodyValue, bodySpans)
        bodyValue = nextVal
        bodySpans = nextSpans
        dirtyRevision += 1
    }

    fun applyTemplateToEditor(template: JournalTemplate) {
        recordCanvasUndo()
        if (!PaperPolicy.isLocked(template.paperThemeId, appState.isPro)) {
            paperThemeId = template.paperThemeId
        }
        moodStickerId = template.moodStickerId
        val outline = template.bodyOutline(lang).trim()
        if (outline.isNotEmpty()) {
            val prefix = if (bodyValue.text.isBlank()) "" else "\n\n"
            val oldText = bodyValue.text
            val nextText = oldText + prefix + outline
            val (cleanText, cleanSpans) = EditorRichTextHelper.upgradeLegacyChecklists(
                rawText = nextText,
                rawSpans = EditorRichTextHelper.adjustSpansOnTextEdit(
                    oldText = oldText,
                    newText = nextText,
                    oldSpans = bodySpans,
                    typingBold = false,
                    typingItalic = false
                )
            )
            bodyValue = TextFieldValue(text = cleanText, selection = TextRange(cleanText.length))
            bodySpans = cleanSpans
        }

        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val baseZ = (canvas.items.maxOfOrNull { it.zIndex } ?: 0) + 1
        val pageOffsetY = floor(max(0.0, stageGeometry.suggestedViewportY(bottomOverlayInsetPx) - 0.55))
        val cloned = template.items.mapIndexed { offset, item ->
            val locked = item.stickerId?.let { !owned.contains(it) }
            item.copy(
                id = UUID.randomUUID().toString(),
                y = (item.y + pageOffsetY).coerceIn(0.08, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y),
                zIndex = baseZ + offset,
                isPreviewLocked = locked
            )
        }
        canvas = canvas.copy(items = canvas.items + cloned)
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        dirtyRevision += 1
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(
                AnalyticsParamKey.TOOL_TYPE to "template",
                AnalyticsParamKey.TEMPLATE_ID to template.id
            ),
            optedOut = appState.analyticsOptOut
        )
    }

    fun applyComboToEditor(combo: CollageComboEntry) {
        recordCanvasUndo()
        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val baseZ = (canvas.items.maxOfOrNull { it.zIndex } ?: 0) + 1
        val pageOffsetY = floor(max(0.0, stageGeometry.suggestedViewportY(bottomOverlayInsetPx) - 0.55))
        val addedIds = ArrayList<String>(combo.items.size)
        val cloned = combo.items.mapIndexed { offset, item ->
            val newId = UUID.randomUUID().toString()
            addedIds += newId
            val locked = item.stickerId
                ?.takeIf { !it.startsWith("custom_") }
                ?.let { !owned.contains(it) }
                ?: false
            item.copy(
                id = newId,
                y = (item.y + pageOffsetY).coerceIn(0.08, CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y),
                zIndex = baseZ + offset,
                isPreviewLocked = locked
            )
        }
        canvas = canvas.copy(items = canvas.items + cloned)
        for (id in addedIds) {
            triggerPieceBounce(id)
        }
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        markCompanion(PenguinCompanionActivity.STICKER_ADDED, PenguinCompanionActivity.IDLE, 2000L)
        dirtyRevision += 1
    }

    fun addStickyNoteFromDialog() {
        val clean = stickyNoteDraft.trim()
        stickyNoteDraft = ""
        if (clean.isEmpty()) return
        recordCanvasUndo()
        val viewportY = stageGeometry.suggestedViewportY(bottomOverlayInsetPx)
        val spot = nextJitteredPlacement(0.58, viewportY, -4.0)
        val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0
        val note = CanvasItem(
            id = UUID.randomUUID().toString(),
            type = "sticky_note",
            frameStyleId = FreeTextBackdropStyle.STICKY_BUTTER.rawValue,
            caption = clean,
            x = spot.first,
            y = spot.second,
            widthRatio = 0.38,
            rotationDeg = spot.third,
            zIndex = maxZ + 1
        ).normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)

        canvas = canvas.copy(items = canvas.items + note)
        selectedPieceId = note.id
        triggerPieceBounce(note.id)
        PeelHaptics.soft(context)
        SoundPlayer.play(EditorSFX.STICKER_DROP)
        dirtyRevision += 1
        AnalyticsService(context).track(
            eventName = AnalyticsEventName.EDITOR_TOOL_USE,
            props = mapOf(AnalyticsParamKey.TOOL_TYPE to "sticky_card"),
            optedOut = appState.analyticsOptOut
        )
    }

    val quickPeelEntries = remember(
        appState.catalogPacks,
        appState.ownedStickerKeys,
        appState.ownedPackIds,
        appState.shopItems,
        appState.ownedItemQuantities,
        appState.gachaOwnedIds,
        appState.penguinState.postcards,
        appState.customStickers
    ) {
        buildQuickPeelEntries(appState)
    }

    val dateKeyForHeader = baseEntry?.entryDateKey
        ?: DateKeys.day(System.currentTimeMillis())
    val canCompactUndo = if (isTitleFocused || isBodyFocused) {
        textUndoHistory.isNotEmpty() || undoStack.canUndo
    } else {
        undoStack.canUndo
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .onGloballyPositioned { coords ->
                rootOriginInRoot = coords.positionInRoot()
            }
    ) {
        PaperBackground(
            themeId = paperThemeId,
            modifier = Modifier.fillMaxSize()
        ) {
            Column(modifier = Modifier.fillMaxSize()) {
                EditorTopBar(
                    entryDateKey = dateKeyForHeader,
                    moodStickerId = moodStickerId,
                    isBusy = isSavingOrImporting || ceremonyFishEarned != null,
                    lang = lang,
                    onClose = { closeWithoutReward() },
                    onOpenMoodSheet = {
                        dismissKeyboard()
                        activeSheet = ActiveEditorSheet.MOOD
                    },
                    onSave = { attemptSave() }
                )

                if (initialized) {
                    PagePeelOpenContainer(
                        quietMode = quietMode,
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f)
                    ) {
                        Box(modifier = Modifier.fillMaxSize()) {
                            Column(modifier = Modifier.fillMaxSize()) {
                                if (isListening) {
                                    DictationLiveBanner(
                                        partialTranscript = partialTranscript,
                                        isOnDevice = isOnDeviceDictation,
                                        lang = lang,
                                        onStop = { dictationController.stopDictation() }
                                    )
                                }
                                if (isPlacingText) {
                                    TextPlacementBanner(
                                        lang = lang,
                                        onCancel = { isPlacingText = false }
                                    )
                                }

                                EditorCanvasSection(
                                    title = titleText,
                                    onTitleChange = { next ->
                                        recordTextUndoSnapshot()
                                        titleText = next
                                        markCompanion(
                                            PenguinCompanionActivity.TYPING,
                                            PenguinCompanionActivity.PAUSED,
                                            3000L
                                        )
                                        dirtyRevision += 1
                                    },
                                    onTitleFocusChanged = { focused ->
                                        isTitleFocused = focused
                                        if (focused) {
                                            if (editingTextBoxId != null) {
                                                endEditingFreeTextBox(removeIfEmpty = true, clearSelection = true)
                                            }
                                            selectedPieceId = null
                                        }
                                    },
                                    titleFocusRequester = titleFocusRequester,
                                    bodyValue = bodyValue,
                                    bodySpans = bodySpans,
                                    onBodyValueChange = { nextVal ->
                                        if (nextVal.text != bodyValue.text) {
                                            recordTextUndoSnapshot()
                                            val shiftedSpans = EditorRichTextHelper.adjustSpansOnTextEdit(
                                                oldText = bodyValue.text,
                                                newText = nextVal.text,
                                                oldSpans = bodySpans,
                                                typingBold = typingBold,
                                                typingItalic = typingItalic
                                            )
                                            val (continuedVal, continuedSpans) =
                                                EditorRichTextHelper.applyChecklistEnterContinuation(
                                                    oldValue = bodyValue,
                                                    newValue = nextVal,
                                                    currentSpans = shiftedSpans
                                                )
                                            bodyValue = continuedVal
                                            bodySpans = continuedSpans
                                            markCompanion(
                                                PenguinCompanionActivity.TYPING,
                                                PenguinCompanionActivity.PAUSED,
                                                3000L
                                            )
                                            dirtyRevision += 1
                                        } else {
                                            bodyValue = nextVal
                                            val (b, i) = EditorRichTextHelper.selectionTraits(
                                                spans = bodySpans,
                                                selection = nextVal.selection,
                                                textLength = nextVal.text.length
                                            )
                                            typingBold = b
                                            typingItalic = i
                                        }
                                    },
                                    onBodyFocusChanged = { focused ->
                                        isBodyFocused = focused
                                        if (focused) {
                                            if (editingTextBoxId != null) {
                                                endEditingFreeTextBox(removeIfEmpty = true, clearSelection = true)
                                            }
                                            selectedPieceId = null
                                        }
                                    },
                                    onToggleCheckboxLine = { lineStart ->
                                        val toggled = EditorRichTextHelper.toggleCheckboxAtLineStart(
                                            value = bodyValue,
                                            lineStartOffset = lineStart
                                        )
                                        if (toggled != null) {
                                            recordTextUndoSnapshot()
                                            bodyValue = toggled
                                            dirtyRevision += 1
                                        }
                                    },
                                    bodyFocusRequester = bodyFocusRequester,
                                    fontId = fontId,
                                    fontSize = fontSize,
                                    lineSpacing = lineSpacing,
                                    canvas = canvas,
                                    attachmentsById = sessionAttachments,
                                    selectedPieceId = selectedPieceId,
                                    editingTextBoxId = editingTextBoxId,
                                    bouncingPieceIds = bouncingPieceIds,
                                    isPlacingText = isPlacingText,
                                    isFormatBarVisible = isFormatBarVisible,
                                    bottomOverlayInsetDp = composerBottomInsetDp,
                                    scrollState = scrollState,
                                    quietMode = quietMode,
                                    lang = lang,
                                    onSelectPiece = { nextId ->
                                        if (editingTextBoxId != null && editingTextBoxId != nextId) {
                                            endEditingFreeTextBox(removeIfEmpty = true, clearSelection = false)
                                        }
                                        if (nextId != null) {
                                            isTitleFocused = false
                                            isBodyFocused = false
                                            focusManager.clearFocus(force = true)
                                            keyboardController?.hide()
                                        }
                                        selectedPieceId = nextId
                                    },
                                    onBeginEditTextBox = { pieceId ->
                                        if (editingTextBoxId != null && editingTextBoxId != pieceId) {
                                            endEditingFreeTextBox(removeIfEmpty = true, clearSelection = false)
                                        }
                                        isTitleFocused = false
                                        isBodyFocused = false
                                        selectedPieceId = pieceId
                                        editingTextBoxId = pieceId
                                        didRecordUndoForCurrentFreeEdit = false
                                    },
                                    onEndEditTextBox = { removeIfEmpty, clearSelection ->
                                        endEditingFreeTextBox(removeIfEmpty, clearSelection)
                                    },
                                    onFreeTextCaptionChange = { pieceId, nextCaption ->
                                        mutateFreeTextPiece(targetId = pieceId, recordUndo = true) {
                                            it.copy(caption = nextCaption)
                                        }
                                        markCompanion(
                                            PenguinCompanionActivity.TYPING,
                                            PenguinCompanionActivity.PAUSED,
                                            3000L
                                        )
                                    },
                                    onBeforeCanvasMutation = { recordCanvasUndo() },
                                    onUpdatePieceLive = { updated ->
                                        canvas = canvas.copy(
                                            items = canvas.items.map { if (it.id == updated.id) updated else it }
                                        )
                                    },
                                    onCommitPieceTransform = { finalPiece ->
                                        canvas = canvas.copy(
                                            items = canvas.items.map {
                                                if (it.id == finalPiece.id) {
                                                    finalPiece.normalized(CanvasDocument.MAX_LONG_STRIP_NORMALIZED_Y)
                                                } else {
                                                    it
                                                }
                                            }
                                        )
                                        SoundPlayer.play(EditorSFX.STICKER_DROP)
                                        markCompanion(
                                            PenguinCompanionActivity.STICKER_ADDED,
                                            PenguinCompanionActivity.IDLE,
                                            1800L
                                        )
                                        dirtyRevision += 1
                                    },
                                    onDeletePiece = { target ->
                                        if (editingTextBoxId == target.id) {
                                            endEditingFreeTextBox(removeIfEmpty = false, clearSelection = false)
                                        }
                                        recordCanvasUndo()
                                        canvas = canvas.copy(items = canvas.items.filterNot { it.id == target.id })
                                        if (selectedPieceId == target.id) {
                                            selectedPieceId = null
                                        }
                                        dirtyRevision += 1
                                    },
                                    onBringPieceToFront = { pieceId ->
                                        val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0
                                        val target = canvas.items.firstOrNull { it.id == pieceId }
                                        val alreadySoleTop = target != null &&
                                            target.zIndex == maxZ &&
                                            canvas.items.count { it.zIndex == maxZ } == 1
                                        if (!alreadySoleTop) {
                                            recordCanvasUndo()
                                            canvas = canvas.copy(
                                                items = canvas.items.map {
                                                    if (it.id == pieceId) it.copy(zIndex = maxZ + 1) else it
                                                }
                                            )
                                            dirtyRevision += 1
                                        }
                                    },
                                    onPlaceTextBoxAt = { normX, normY ->
                                        placeFreeTextBoxAt(normX, normY)
                                    },
                                    onStageGeometryChanged = { stageGeometry = it },
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .weight(1f)
                                )
                            }

                            if (isFormatBarVisible) {
                                val editingItem = editingTextBoxId?.let { id ->
                                    canvas.items.firstOrNull { it.id == id && it.isFreeTextPiece() }
                                }
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .fillMaxWidth()
                                        .imePadding()
                                        .zIndex(4f)
                                ) {
                                    if (editingItem != null) {
                                        FreeTextKeyboardToolbar(
                                            item = editingItem,
                                            defaultFontSize = fontSize,
                                            isListening = isListening,
                                            lang = lang,
                                            onMutateItem = { mutator ->
                                                mutateFreeTextPiece(editingItem.id, recordUndo = true, mutator)
                                            },
                                            onOpenFontSheet = {
                                                endEditingFreeTextBox(removeIfEmpty = false, clearSelection = false)
                                                activeSheet = ActiveEditorSheet.TYPE_FREE_TEXT
                                            },
                                            onToggleDictation = { toggleDictation() },
                                            onDone = { dismissKeyboard() }
                                        )
                                    } else {
                                        CompactBodyKeyboardToolbar(
                                            isTitleFocused = isTitleFocused,
                                            isBoldActive = typingBold,
                                            isItalicActive = typingItalic,
                                            isListening = isListening,
                                            canUndo = canCompactUndo,
                                            lang = lang,
                                            onOpenTypeSheet = {
                                                dismissKeyboard()
                                                activeSheet = ActiveEditorSheet.TYPE_BODY
                                            },
                                            onToggleBold = { toggleBodyTrait(toggleBold = true) },
                                            onToggleItalic = { toggleBodyTrait(toggleBold = false) },
                                            onToggleChecklist = { toggleBodyChecklist() },
                                            onStartPlaceText = { toggleStartPlacingText() },
                                            onPickPhoto = { requestPickPhoto() },
                                            onOpenStickers = {
                                                dismissKeyboard()
                                                activeSheet = ActiveEditorSheet.STICKERS
                                            },
                                            onToggleDictation = { toggleDictation() },
                                            onUndo = { performCompactKeyboardUndo() },
                                            onDismissKeyboard = { dismissKeyboard() }
                                        )
                                    }
                                }
                            } else {
                                val showTray = showQuickStickerTray && !isPlacingText && activeTextBoxItem == null
                                val penguinSize = if (showTray) 78.dp else 92.dp
                                val penguinYOffset = if ((showQuickStickerTray || activeTextBoxItem != null) && !isPlacingText) {
                                    12.dp
                                } else {
                                    24.dp
                                }

                                Column(
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .fillMaxWidth()
                                        .zIndex(3f)
                                ) {
                                    Row(
                                        horizontalArrangement = Arrangement.End,
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(end = 14.dp)
                                            .offset(y = penguinYOffset)
                                            .zIndex(2f)
                                    ) {
                                        PenguinCompanionView(
                                            penguinState = appState.penguinState,
                                            activity = companionActivity,
                                            size = penguinSize,
                                            showBubbleInitially = !showQuickStickerTray && !isPlacingText && activeTextBoxItem == null
                                        )
                                    }

                                    if (!isPlacingText) {
                                        if (activeTextBoxItem != null) {
                                            SelectedTextBoxStyleBar(
                                                item = activeTextBoxItem,
                                                defaultFontSize = fontSize,
                                                lang = lang,
                                                onEditClicked = {
                                                    editingTextBoxId = activeTextBoxItem.id
                                                    didRecordUndoForCurrentFreeEdit = false
                                                },
                                                onMutateItem = { mutator ->
                                                    mutateFreeTextPiece(activeTextBoxItem.id, recordUndo = true, mutator)
                                                },
                                                onOpenFontSheet = {
                                                    activeSheet = ActiveEditorSheet.TYPE_FREE_TEXT
                                                },
                                                modifier = Modifier
                                                    .padding(horizontal = 10.dp)
                                                    .padding(bottom = 6.dp)
                                                    .zIndex(1.5f)
                                            )
                                        } else if (showQuickStickerTray) {
                                            QuickPeelStickerTray(
                                                entries = quickPeelEntries,
                                                activePeelDrag = activePeelDrag,
                                                lang = lang,
                                                onTapPlace = { payload -> placeQuickPayload(payload, dropNorm = null) },
                                                onPeelStart = { drag ->
                                                    dismissKeyboard()
                                                    activePeelDrag = drag
                                                },
                                                onPeelMove = { drag ->
                                                    activePeelDrag = drag
                                                },
                                                onPeelEnd = { payload, releaseRootPos ->
                                                    activePeelDrag = null
                                                    val liftPx = density.density * 20f
                                                    val dropCenter = Offset(releaseRootPos.x, releaseRootPos.y - liftPx)
                                                    val normalized = stageGeometry.normalizedCanvasPoint(
                                                        rootDropPoint = dropCenter,
                                                        bottomOverlayInsetPx = bottomOverlayInsetPx
                                                    )
                                                    if (normalized != null) {
                                                        placeQuickPayload(payload, dropNorm = normalized)
                                                    } else {
                                                        PeelHaptics.selection(context)
                                                    }
                                                },
                                                onOpenAllStickers = { activeSheet = ActiveEditorSheet.STICKERS },
                                                onCollapse = { showQuickStickerTray = false },
                                                modifier = Modifier
                                                    .padding(horizontal = 10.dp)
                                                    .padding(bottom = 4.dp)
                                                    .zIndex(1.5f)
                                            )
                                        }
                                    }

                                    PencilPouchToolbar(
                                        isTrayExpanded = showQuickStickerTray,
                                        isPlacingText = isPlacingText,
                                        hasActiveTextBox = activeTextBoxItem != null,
                                        isListening = isListening,
                                        isAmbientPlaying = activeAmbient != null,
                                        canUndo = undoStack.canUndo,
                                        canRedo = undoStack.canRedo,
                                        isAiAvailableOnDevice = isAiSupported,
                                        isAiNoteEnabled = appState.penguinNoteAiEnabled,
                                        lang = lang,
                                        onFontClicked = {
                                            if (activeTextBoxItem != null) {
                                                activeSheet = ActiveEditorSheet.TYPE_FREE_TEXT
                                            } else {
                                                activeSheet = ActiveEditorSheet.TYPE_BODY
                                            }
                                        },
                                        onStickerTrayToggle = {
                                            dismissKeyboard()
                                            if (isPlacingText) {
                                                isPlacingText = false
                                                showQuickStickerTray = true
                                            } else if (activeTextBoxItem != null) {
                                                selectedPieceId = null
                                                showQuickStickerTray = true
                                            } else {
                                                showQuickStickerTray = !showQuickStickerTray
                                            }
                                            PeelHaptics.selection(context)
                                            SoundPlayer.play(EditorSFX.STICKER_PEEL)
                                        },
                                        onPhotoClicked = { requestPickPhoto() },
                                        onPaperClicked = { activeSheet = ActiveEditorSheet.PAPER },
                                        onPromptClicked = { activeSheet = ActiveEditorSheet.PROMPTS },
                                        onDictationClicked = { toggleDictation() },
                                        onAddTextClicked = { toggleStartPlacingText() },
                                        onUndoClicked = { performCanvasUndo() },
                                        onRedoClicked = { performCanvasRedo() },
                                        onOpenShareCard = {
                                            scope.launch {
                                                val snap = buildCurrentEntrySnapshot()
                                                appStore.saveEntryDraft(snap)
                                                baseEntry = snap
                                                activeSheet = ActiveEditorSheet.SHARE_CARD
                                            }
                                        },
                                        onOpenExport = {
                                            scope.launch {
                                                val snap = buildCurrentEntrySnapshot()
                                                appStore.saveEntryDraft(snap)
                                                baseEntry = snap
                                                activeSheet = ActiveEditorSheet.EXPORT
                                            }
                                        },
                                        onOpenTemplates = { activeSheet = ActiveEditorSheet.TEMPLATES },
                                        onOpenCombos = { activeSheet = ActiveEditorSheet.COMBOS },
                                        onToggleChecklist = { toggleBodyChecklist() },
                                        onOpenAddNoteDialog = {
                                            stickyNoteDraft = ""
                                            showAddNoteDialog = true
                                        },
                                        onOpenLayers = { activeSheet = ActiveEditorSheet.LAYERS },
                                        onOpenSounds = { activeSheet = ActiveEditorSheet.SOUNDS },
                                        onToggleAiNote = { enabled ->
                                            appStore.setPenguinNoteAiEnabled(enabled)
                                        },
                                        onConfirmDelete = { showDeleteConfirmDialog = true }
                                    )
                                }
                            }
                        }
                    }
                } else {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }

        val currentPeelDrag = activePeelDrag
        if (currentPeelDrag != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .zIndex(50f)
            ) {
                LiftedStickerPeelOverlay(
                    drag = currentPeelDrag,
                    containerOriginInRoot = rootOriginInRoot,
                    quietMode = quietMode
                )
            }
        }

        val fishEarnedForCeremony = ceremonyFishEarned
        if (fishEarnedForCeremony != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .zIndex(60f)
            ) {
                EditorSaveCeremonyDialog(
                    moodStickerId = moodStickerId,
                    fishEarned = fishEarnedForCeremony,
                    shortEntryTopUpHint = ceremonyTopUpHint,
                    claimableRewardCount = ceremonyClaimableCount,
                    isRemotePending = false,
                    penguinNote = ceremonyPenguinNote,
                    penguinState = appState.penguinState,
                    quietMode = quietMode,
                    lang = lang,
                    onOpenQuests = {
                        ceremonyFishEarned = null
                        finishClose()
                        callbacks.onOpenQuests()
                    },
                    onDismiss = {
                        ceremonyFishEarned = null
                        finishClose()
                    }
                )
            }
        }
    }

    when (activeSheet) {
        ActiveEditorSheet.MOOD -> {
            EditorMoodSheet(
                currentMoodId = moodStickerId,
                appState = appState,
                onSelectOwnedMood = { nextMood ->
                    recordCanvasUndo()
                    moodStickerId = nextMood
                    SoundPlayer.play(EditorSFX.STICKER_DROP)
                    dirtyRevision += 1
                },
                onSelectLockedMood = { lockedItem ->
                    placeCatalogSticker(lockedItem, isLocked = true)
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.PAPER -> {
            EditorPaperSheet(
                currentThemeId = paperThemeId,
                isPro = appState.isPro,
                lang = lang,
                onSelectTheme = { nextTheme ->
                    recordCanvasUndo()
                    paperThemeId = nextTheme
                    dirtyRevision += 1
                },
                onLockedPaperTapped = {
                    activeSheet = null
                    callbacks.onShowToast(L10n.text("editor.paperLocked", lang), null, null, null)
                    callbacks.onOpenPaywall()
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.TYPE_BODY -> {
            EditorTypeSheet(
                initialFontId = fontId,
                initialFontSize = fontSize,
                initialLineSpacing = lineSpacing,
                showLineSpacing = true,
                isPro = appState.isPro,
                lang = lang,
                onApplyTypography = { nextFont, nextSize, nextSpacing ->
                    fontId = nextFont
                    fontSize = nextSize
                    lineSpacing = nextSpacing
                    dirtyRevision += 1
                },
                onOpenPaywall = { callbacks.onOpenPaywall() },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.TYPE_FREE_TEXT -> {
            val targetItem = activeTextBoxItem
            if (targetItem != null) {
                EditorTypeSheet(
                    initialFontId = targetItem.fontID ?: fontId,
                    initialFontSize = targetItem.fontSize ?: fontSize,
                    initialLineSpacing = lineSpacing,
                    showLineSpacing = false,
                    isPro = appState.isPro,
                    lang = lang,
                    onApplyTypography = { nextFont, nextSize, _ ->
                        mutateFreeTextPiece(targetItem.id, recordUndo = true) {
                            it.copy(fontID = nextFont, fontSize = nextSize)
                        }
                    },
                    onOpenPaywall = { callbacks.onOpenPaywall() },
                    onDismiss = { activeSheet = null }
                )
            } else {
                activeSheet = null
            }
        }

        ActiveEditorSheet.PROMPTS -> {
            EditorPromptSheet(
                isPro = appState.isPro,
                lang = lang,
                onInsertPrompt = { promptBlock ->
                    insertTextIntoActiveTarget(promptBlock)
                },
                onLockedPromptTapped = {
                    activeSheet = null
                    callbacks.onShowToast(L10n.text("editor.promptLocked", lang), null, null, null)
                    callbacks.onOpenPaywall()
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.STICKERS -> {
            EditorStickersSheet(
                appState = appState,
                onSelectCatalogItem = { item, locked ->
                    placeCatalogSticker(item, isLocked = locked)
                },
                onSelectCustomSticker = { custom ->
                    placeCustomSticker(custom)
                },
                onImportCustomUri = { uri ->
                    if (!appState.isPro) {
                        callbacks.onOpenPaywall()
                    } else {
                        scope.launch {
                            val created = appStore.importCustomSticker(uri)
                            if (created != null) {
                                placeCustomSticker(created)
                            }
                        }
                    }
                },
                onDeleteCustomSticker = { custom ->
                    scope.launch {
                        AssetBitmapCache.clearCustomKey(custom.uri)
                        appStore.deleteCustomSticker(custom)
                    }
                },
                onOpenPaywall = { callbacks.onOpenPaywall() },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.CHECKOUT -> {
            val lockedKeys = remember(canvas) {
                canvas.items.filter { it.isPreviewLocked == true }.mapNotNull { it.stickerId }.toSet()
            }
            val neededPacks = remember(appState.catalogPacks, appState.ownedPackIds, lockedKeys) {
                appState.catalogPacks.filter { pack ->
                    !appState.ownedPackIds.contains(pack.id) &&
                        pack.items.any { lockedKeys.contains(it.itemKey) }
                }
            }
            EditorCheckoutSheet(
                neededPacks = neededPacks,
                appStore = appStore,
                appState = appState,
                onPackUnlocked = { pack ->
                    recordCanvasUndo()
                    val packKeys = pack.items.map { it.itemKey }.toSet()
                    val unlocked = canvas.clearingLocks(packKeys)
                    canvas = unlocked
                    dirtyRevision += 1
                    if (unlocked.lockedItemIDs.isEmpty()) {
                        activeSheet = null
                        finalizeSaveAndShowCeremony()
                    }
                },
                onRemoveLockedAndSave = {
                    recordCanvasUndo()
                    canvas = canvas.removingLockedItems()
                    activeSheet = null
                    finalizeSaveAndShowCeremony()
                },
                onOpenPaywall = { callbacks.onOpenPaywall() },
                onShowInsufficientToast = {
                    callbacks.onShowToast(L10n.text("editor.saveFailed", lang), null, null, null)
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.COMBOS -> {
            EditorCombosSheet(
                currentCanvas = canvas,
                combos = appState.collageCombos,
                lang = lang,
                onSaveCombo = { name ->
                    scope.launch {
                        appStore.saveCollageCombo(name, canvas.items)
                    }
                },
                onApplyCombo = { combo ->
                    applyComboToEditor(combo)
                },
                onDeleteCombo = { comboId ->
                    scope.launch {
                        appStore.deleteCollageCombo(comboId)
                    }
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.TEMPLATES -> {
            TemplatePickerSheet(
                templates = appState.templates,
                isPro = appState.isPro,
                lang = lang,
                onApplyTemplate = { template ->
                    applyTemplateToEditor(template)
                },
                onOpenPaywall = { callbacks.onOpenPaywall() },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.LAYERS -> {
            EditorLayersSheet(
                items = canvas.items,
                appState = appState,
                onMoveLayer = { id, toFront ->
                    recordCanvasUndo()
                    val maxZ = canvas.items.maxOfOrNull { it.zIndex } ?: 0
                    val minZ = canvas.items.minOfOrNull { it.zIndex } ?: 0
                    val nextZ = if (toFront) maxZ + 1 else minZ - 1
                    canvas = canvas.copy(
                        items = canvas.items.map { if (it.id == id) it.copy(zIndex = nextZ) else it }
                    )
                    dirtyRevision += 1
                },
                onRemoveLayer = { item ->
                    recordCanvasUndo()
                    canvas = canvas.copy(items = canvas.items.filterNot { it.id == item.id })
                    if (selectedPieceId == item.id) {
                        selectedPieceId = null
                    }
                    dirtyRevision += 1
                },
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.SOUNDS -> {
            EditorSoundSheet(
                quietMode = quietMode,
                lang = lang,
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.SHARE_CARD -> {
            val liveSnap = buildCurrentEntrySnapshot()
            val liveState = remember(appState, liveSnap, sessionAttachments.size) {
                val updatedEntries = listOf(liveSnap) + appState.entries.filterNot { it.id == entryId }
                val updatedAttach = appState.attachmentsByEntry + (entryId to sessionAttachments.values.toList())
                appState.copy(
                    entries = updatedEntries,
                    attachmentsByEntry = updatedAttach
                )
            }
            ShareCardSheet(
                initialKind = ShareCardKind.JOURNAL_PAGE,
                entryId = entryId,
                monthKey = DateKeys.month(liveSnap.entryDateKey),
                appState = liveState,
                onDismiss = { activeSheet = null }
            )
        }

        ActiveEditorSheet.EXPORT -> {
            val liveSnap = buildCurrentEntrySnapshot()
            val liveState = remember(appState, liveSnap, sessionAttachments.size) {
                val updatedEntries = listOf(liveSnap) + appState.entries.filterNot { it.id == entryId }
                val updatedAttach = appState.attachmentsByEntry + (entryId to sessionAttachments.values.toList())
                appState.copy(
                    entries = updatedEntries,
                    attachmentsByEntry = updatedAttach
                )
            }
            ExportSheet(
                singleEntryId = entryId,
                appState = liveState,
                callbacks = callbacks,
                onDismiss = { activeSheet = null }
            )
        }

        null -> Unit
    }

    if (showAddNoteDialog) {
        AlertDialog(
            onDismissRequest = {
                showAddNoteDialog = false
                stickyNoteDraft = ""
            },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("editor.addNote", lang), color = colors.ink) },
            text = {
                val fieldShape = RoundedCornerShape(12.dp)
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 48.dp)
                        .clip(fieldShape)
                        .background(colors.canvas)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.70f), fieldShape)
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                ) {
                    if (stickyNoteDraft.isEmpty()) {
                        Text(
                            text = L10n.text("editor.note", lang),
                            style = PeelTypography.body(sizeSp = 15f),
                            color = colors.inkTertiary
                        )
                    }
                    BasicTextField(
                        value = stickyNoteDraft,
                        onValueChange = { stickyNoteDraft = it },
                        textStyle = PeelTypography.body(sizeSp = 15f).copy(color = colors.ink),
                        cursorBrush = SolidColor(colors.lavender),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showAddNoteDialog = false
                        addStickyNoteFromDialog()
                    }
                ) {
                    Text(L10n.text("common.save", lang), color = colors.lavender, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(
                    onClick = {
                        showAddNoteDialog = false
                        stickyNoteDraft = ""
                    }
                ) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }

    if (showPhotoLimitDialog) {
        AlertDialog(
            onDismissRequest = { showPhotoLimitDialog = false },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("editor.photoLimit", lang), color = colors.ink) },
            confirmButton = {
                TextButton(
                    onClick = {
                        showPhotoLimitDialog = false
                        callbacks.onOpenPaywall()
                    }
                ) {
                    Text(L10n.text("cloud.upgrade", lang), color = colors.lavender, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showPhotoLimitDialog = false }) {
                    Text(L10n.text("common.notNow", lang), color = colors.inkSecondary)
                }
            }
        )
    }

    if (showDeleteConfirmDialog) {
        AlertDialog(
            onDismissRequest = { showDeleteConfirmDialog = false },
            containerColor = colors.paperCream,
            title = { Text(L10n.text("editor.delete", lang), color = colors.ink) },
            text = {
                Text(
                    text = L10n.deviceAdaptedText("editor.deleteBody", lang),
                    color = colors.inkSecondary
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDeleteConfirmDialog = false
                        scope.launch {
                            appStore.softDeleteEntry(entryId)
                            finishClose()
                        }
                    }
                ) {
                    Text(L10n.text("editor.delete", lang), color = colors.coral, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirmDialog = false }) {
                    Text(L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            }
        )
    }
}

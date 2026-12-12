package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinAvatar
import com.peelpage.penguinjournal.core.designsystem.theme.LightPeelColors
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTheme
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import com.peelpage.penguinjournal.core.domain.penguin.PenguinAnimState
import com.peelpage.penguinjournal.core.domain.penguin.PenguinState
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.min

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShareCardSheet(
    initialKind: ShareCardKind,
    entryId: String?,
    monthKey: String?,
    appState: PeelAppState,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lang = appState.languageCode

    val targetEntry = remember(entryId, appState.entries) {
        entryId?.let { id -> appState.entries.firstOrNull { it.id == id } }
    }
    val resolvedMonthKey = remember(monthKey, targetEntry) {
        monthKey
            ?: targetEntry?.let { DateKeys.month(it.entryDateKey) }
            ?: DateKeys.month(DateKeys.day(System.currentTimeMillis()))
    }
    val monthJarRecords = remember(appState.jarRecords, resolvedMonthKey) {
        appState.jarRecords.filter { it.monthKey == resolvedMonthKey }
    }
    val availableKinds = remember(targetEntry) {
        if (targetEntry != null) {
            listOf(ShareCardKind.WEEK_OUTFIT, ShareCardKind.MOOD_JAR, ShareCardKind.JOURNAL_PAGE)
        } else {
            listOf(ShareCardKind.WEEK_OUTFIT, ShareCardKind.MOOD_JAR)
        }
    }

    var selectedKind by remember(initialKind, targetEntry) {
        val safeInitial = if (initialKind in availableKinds) initialKind else ShareCardKind.WEEK_OUTFIT
        mutableStateOf(safeInitial)
    }
    var blurText by remember { mutableStateOf(true) }
    var isSharing by remember { mutableStateOf(false) }
    val captureLayer = rememberGraphicsLayer()

    val segmentItems = remember(availableKinds, lang) {
        availableKinds.map { kind ->
            val (key, tape) = when (kind) {
                ShareCardKind.WEEK_OUTFIT -> "social.share.cardOutfit" to WashiTapeStyle.LAVENDER
                ShareCardKind.MOOD_JAR -> "social.share.cardMoodJar" to WashiTapeStyle.BUTTER
                ShareCardKind.JOURNAL_PAGE -> "social.share.cardPage" to WashiTapeStyle.SAGE_GRID
            }
            WashiSegmentItem(value = kind, title = L10n.text(key, lang), tapeStyle = tape)
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("common.close", lang),
                    style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    modifier = Modifier
                        .clickable {
                            PeelHaptics.soft(context)
                            onDismiss()
                        }
                        .padding(vertical = 8.dp, horizontal = 4.dp)
                )
                Text(
                    text = L10n.text("social.share.title", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.weight(1f)
                )
                Spacer(modifier = Modifier.width(48.dp))
            }

            if (segmentItems.size > 1) {
                WashiSegmentBar(
                    selection = selectedKind,
                    items = segmentItems,
                    onSelect = { selectedKind = it }
                )
            }

            if (selectedKind == ShareCardKind.JOURNAL_PAGE && targetEntry != null) {
                val toggleShape = RoundedCornerShape(16.dp)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(toggleShape)
                        .background(colors.paperCream)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), toggleShape)
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                ) {
                    Text(
                        text = L10n.text("social.share.blurText", lang),
                        style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Medium),
                        color = colors.ink,
                        modifier = Modifier.weight(1f)
                    )
                    Switch(
                        checked = blurText,
                        onCheckedChange = {
                            PeelHaptics.selection(context)
                            blurText = it
                        },
                        colors = SwitchDefaults.colors(
                            checkedThumbColor = colors.stickerWhite,
                            checkedTrackColor = colors.lavender
                        )
                    )
                }
            }

            // Why: Share cards always render on light stationery paper so exported PNGs retain true ink & paper colors.
            PeelTheme(
                languageCode = lang,
                quietMode = appState.penguinState.quietMode,
                darkTheme = false
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .width(360.dp)
                        .drawWithContent {
                            captureLayer.record {
                                this@drawWithContent.drawContent()
                            }
                            drawLayer(captureLayer)
                        }
                        .background(LightPeelColors.canvas)
                        .padding(12.dp)
                ) {
                    val watermark = L10n.text("social.share.watermark", lang)
                    when (selectedKind) {
                        ShareCardKind.WEEK_OUTFIT -> {
                            WeekOutfitShareCardView(
                                penguinState = appState.penguinState,
                                displayName = appState.penguinDisplayName,
                                caption = L10n.format("social.share.outfitCaption", lang, appState.penguinDisplayName),
                                watermark = watermark
                            )
                        }
                        ShareCardKind.MOOD_JAR -> {
                            val jarTitle = JournalDateFormatter.monthYearTitle(resolvedMonthKey, lang)
                                .ifBlank { L10n.text("social.share.moodJarCaption", lang) }
                            MoodJarShareCardView(
                                records = monthJarRecords,
                                title = jarTitle,
                                watermark = watermark
                            )
                        }
                        ShareCardKind.JOURNAL_PAGE -> {
                            if (targetEntry != null) {
                                JournalPageShareCardView(
                                    entry = targetEntry,
                                    attachments = appState.attachmentsByEntry[targetEntry.id].orEmpty(),
                                    blurText = blurText,
                                    watermark = watermark,
                                    lang = lang
                                )
                            }
                        }
                    }
                }
            }

            StitchedPillButton(
                text = L10n.text("social.share.shareButton", lang),
                enabled = !isSharing,
                role = StitchedPillRole.PRIMARY,
                fullWidth = true,
                onClick = {
                    if (isSharing) return@StitchedPillButton
                    isSharing = true
                    PeelHaptics.soft(context)
                    scope.launch {
                        val captured = runCatching { captureLayer.toImageBitmap().asAndroidBitmap() }.getOrNull()
                        val file = captured?.let {
                            JournalShareHelper.writeBitmapPng(
                                context = context,
                                bitmap = it,
                                prefix = "PeelPage-Card-${selectedKind.name.lowercase()}"
                            )
                        }
                        isSharing = false
                        if (file != null) {
                            JournalShareHelper.shareFile(
                                context = context,
                                file = file,
                                mimeType = "image/png",
                                chooserTitle = L10n.text("social.share.title", lang)
                            )
                        }
                    }
                }
            )
        }
    }
}

@Composable
private fun WeekOutfitShareCardView(
    penguinState: PenguinState,
    displayName: String,
    caption: String,
    watermark: String
) {
    val colors = Palette.current
    Box(modifier = Modifier.padding(top = 10.dp)) {
        DeckledPaperCard(
            seed = 41,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 24.dp, start = 20.dp, end = 20.dp, bottom = 18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                val stageShape = RoundedCornerShape(22.dp)
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(224.dp)
                        .clip(stageShape)
                        .background(
                            Brush.verticalGradient(
                                colors = listOf(
                                    colors.glacierSoft.copy(alpha = 0.85f),
                                    colors.butterSoft.copy(alpha = 0.65f)
                                )
                            )
                        )
                ) {
                    Canvas(modifier = Modifier.matchParentSize()) {
                        val inset = 4.dp.toPx()
                        val r = 18.dp.toPx()
                        drawRoundRect(
                            color = colors.stitchLine.copy(alpha = 0.55f),
                            topLeft = Offset(inset, inset),
                            size = Size(size.width - inset * 2f, size.height - inset * 2f),
                            cornerRadius = CornerRadius(r, r),
                            style = Stroke(
                                width = 1.1.dp.toPx(),
                                pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.5.dp.toPx()))
                            )
                        )
                    }
                    PenguinAvatar(
                        penguinState = penguinState,
                        state = PenguinAnimState.WAVING,
                        size = 148.dp,
                        animated = false
                    )
                }

                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Text(
                        text = displayName,
                        style = PeelTypography.pageTitle,
                        color = colors.ink
                    )
                    Text(
                        text = caption,
                        style = PeelTypography.handwrittenNote,
                        color = colors.inkSecondary,
                        textAlign = TextAlign.Center
                    )
                }

                val fedCount = min(7, penguinState.fedLog.size)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    repeat(7) { idx ->
                        val filled = idx < fedCount
                        Box(
                            modifier = Modifier
                                .size(10.dp)
                                .clip(CircleShape)
                                .background(if (filled) colors.fish else colors.stitchLine.copy(alpha = 0.35f))
                                .border(0.6.dp, colors.ink.copy(alpha = 0.12f), CircleShape)
                        )
                    }
                }

                StitchedWatermarkFooter(watermark = watermark)
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 102.dp,
            height = 21.dp,
            rotationDegrees = -2.0f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-10).dp)
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MoodJarShareCardView(
    records: List<StickerJarRecordEntity>,
    title: String,
    watermark: String
) {
    val colors = Palette.current
    Box(modifier = Modifier.padding(top = 10.dp)) {
        DeckledPaperCard(
            seed = 57,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 24.dp, start = 20.dp, end = 20.dp, bottom = 18.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Text(
                    text = title,
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center
                )

                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    val lidShape = RoundedCornerShape(6.dp)
                    Box(
                        modifier = Modifier
                            .zIndex(1f)
                            .size(width = 112.dp, height = 16.dp)
                            .clip(lidShape)
                            .background(colors.woodWarm)
                            .border(1.dp, colors.woodDark.copy(alpha = 0.45f), lidShape)
                    )

                    val jarShape = RoundedCornerShape(34.dp)
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .offset(y = (-2).dp)
                            .fillMaxWidth()
                            .height(236.dp)
                            .clip(jarShape)
                            .background(
                                Brush.linearGradient(
                                    colors = listOf(
                                        colors.glacierSoft.copy(alpha = 0.58f),
                                        colors.stickerWhite.copy(alpha = 0.78f)
                                    )
                                )
                            )
                            .border(1.6.dp, colors.stitchLine.copy(alpha = 0.72f), jarShape)
                            .padding(18.dp)
                    ) {
                        if (records.isEmpty()) {
                            StickerImageView(asset = UIStickerAsset.PENGUIN_IDLE, size = 86.dp)
                        } else {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                for (record in records.take(20)) {
                                    val deg = (record.rotationRadians * 0.4 * 180.0 / PI).toFloat()
                                    StickerArtwork(
                                        assetKey = record.stickerId,
                                        size = 40.dp,
                                        modifier = Modifier.graphicsLayer { rotationZ = deg }
                                    )
                                }
                            }
                        }
                    }
                }

                StitchedWatermarkFooter(watermark = watermark)
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.BUTTER,
            width = 102.dp,
            height = 21.dp,
            rotationDegrees = 1.6f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-10).dp)
        )
    }
}

@Composable
private fun JournalPageShareCardView(
    entry: JournalEntryEntity,
    attachments: List<JournalAttachmentEntity>,
    blurText: Boolean,
    watermark: String,
    lang: String
) {
    val colors = Palette.current
    val innerShape = RoundedCornerShape(16.dp)
    Box(modifier = Modifier.padding(top = 10.dp)) {
        DeckledPaperCard(
            seed = 83,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 22.dp, start = 16.dp, end = 16.dp, bottom = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                JournalPageRenderView(
                    entry = entry,
                    attachments = attachments,
                    lang = lang,
                    pageWidthDp = 304.dp,
                    blurText = blurText,
                    forceLight = true,
                    modifier = Modifier
                        .clip(innerShape)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.62f), innerShape)
                )
                StitchedWatermarkFooter(watermark = watermark)
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 102.dp,
            height = 21.dp,
            rotationDegrees = -1.8f,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = (-10).dp)
        )
    }
}

@Composable
private fun StitchedWatermarkFooter(watermark: String) {
    val colors = Palette.current
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
        ) {
            drawLine(
                color = colors.stitchLine.copy(alpha = 0.65f),
                start = Offset(0f, 0.5f),
                end = Offset(size.width, 0.5f),
                strokeWidth = 1.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
            )
        }
        Text(
            text = watermark,
            style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold),
            color = colors.inkTertiary
        )
    }
}

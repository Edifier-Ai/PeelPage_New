package com.peelpage.penguinjournal.feature.journal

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
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.JournalFolderEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FolderCustomizationSheet(
    editingFolder: JournalFolderEntity?,
    lang: String,
    onSave: (folderId: String?, name: String, colorToken: String, stickerKey: String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var folderName by remember(editingFolder) { mutableStateOf(editingFolder?.name.orEmpty()) }
    var colorToken by remember(editingFolder) { mutableStateOf(editingFolder?.colorToken ?: "sage") }
    var stickerKey by remember(editingFolder) {
        mutableStateOf(NotebookCoverPalette.resolvedBadgeKey(editingFolder?.stickerAssetKey.orEmpty()))
    }
    val coverColor = colors.byTokenName(NotebookCoverPalette.colorTokenName(colorToken))
    val previewTitle = folderName.trim().ifEmpty { L10n.text("home.folderName", lang) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text(if (editingFolder == null) "home.newFolder" else "journal.folder.edit", lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(coverColor)
                        .border(1.dp, colors.woodDark.copy(alpha = 0.38f), CircleShape)
                        .padding(horizontal = 12.dp, vertical = 7.dp)
                ) {
                    StickerArtwork(assetKey = stickerKey, size = 22.dp)
                    Text(
                        text = previewTitle,
                        style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.widthIn(max = 110.dp)
                    )
                }
            }

            Box(modifier = Modifier.padding(top = 6.dp)) {
                DeckledPaperCard(
                    seed = 41,
                    containerColor = colors.paperCream,
                    contentPadding = PaddingValues(top = 20.dp, start = 16.dp, end = 16.dp, bottom = 16.dp)
                ) {
                    FolderCustomizationCardBody(
                        folderName = folderName,
                        onFolderNameChange = { folderName = it },
                        colorToken = colorToken,
                        onColorTokenChange = {
                            PeelHaptics.selection(context)
                            colorToken = it
                        },
                        stickerKey = stickerKey,
                        onStickerKeyChange = {
                            PeelHaptics.selection(context)
                            stickerKey = it
                        },
                        lang = lang
                    )
                }
                WashiTapeStrip(
                    style = WashiTapeStyle.SAGE_GRID,
                    width = 76.dp,
                    height = 18.dp,
                    rotationDegrees = -2f,
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .offset(y = (-8).dp)
                )
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StitchedPillButton(
                    text = L10n.text("common.cancel", lang),
                    onClick = onDismiss,
                    role = StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
                StitchedPillButton(
                    text = L10n.text("common.save", lang),
                    onClick = {
                        val clean = folderName.trim()
                        if (clean.isNotEmpty()) {
                            onSave(editingFolder?.id, clean, colorToken, stickerKey)
                        }
                    },
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    fullWidth = true,
                    enabled = folderName.trim().isNotEmpty(),
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
private fun FolderCustomizationCardBody(
    folderName: String,
    onFolderNameChange: (String) -> Unit,
    colorToken: String,
    onColorTokenChange: (String) -> Unit,
    stickerKey: String,
    onStickerKeyChange: (String) -> Unit,
    lang: String
) {
    val colors = Palette.current
    val coverColor = colors.byTokenName(NotebookCoverPalette.colorTokenName(colorToken))
    val fieldShape = RoundedCornerShape(14.dp)

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(
            contentAlignment = Alignment.CenterStart,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 46.dp)
                .clip(fieldShape)
                .background(colors.canvas.copy(alpha = 0.85f))
                .border(1.dp, colors.stitchLine.copy(alpha = 0.7f), fieldShape)
                .padding(horizontal = 14.dp, vertical = 10.dp)
        ) {
            if (folderName.isEmpty()) {
                Text(
                    text = L10n.text("home.folderName", lang),
                    style = PeelTypography.body(sizeSp = 15.5f),
                    color = colors.inkTertiary
                )
            }
            BasicTextField(
                value = folderName,
                onValueChange = onFolderNameChange,
                singleLine = true,
                textStyle = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.Medium).copy(color = colors.ink),
                cursorBrush = SolidColor(colors.lavender),
                modifier = Modifier.fillMaxWidth()
            )
        }

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = L10n.text("journal.folder.cover", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary
            )
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (opt in NotebookCoverPalette.colors) {
                    val selected = opt.id == colorToken
                    val swatch = colors.byTokenName(opt.tokenName)
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(44.dp)
                            .clickable { onColorTokenChange(opt.id) }
                    ) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(38.dp)
                                .clip(CircleShape)
                                .background(swatch)
                                .border(
                                    width = if (selected) 2.2.dp else 1.dp,
                                    color = if (selected) colors.woodDark else colors.stitchLine.copy(alpha = 0.75f),
                                    shape = CircleShape
                                )
                        ) {
                            if (selected) {
                                Icon(
                                    imageVector = Icons.Default.Check,
                                    contentDescription = null,
                                    tint = colors.ink,
                                    modifier = Modifier.size(15.dp)
                                )
                            }
                        }
                    }
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = L10n.text("journal.folder.badge", lang),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary
            )
            val rows = NotebookCoverPalette.stickers.chunked(4)
            for (rowStickers in rows) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    for (key in rowStickers) {
                        val selected = stickerKey == key
                        val cellShape = RoundedCornerShape(14.dp)
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .weight(1f)
                                .height(54.dp)
                                .clip(cellShape)
                                .background(if (selected) coverColor else colors.canvas.copy(alpha = 0.65f))
                                .border(
                                    width = if (selected) 2.dp else 1.dp,
                                    color = if (selected) colors.lavender else colors.stitchLine.copy(alpha = 0.55f),
                                    shape = cellShape
                                )
                                .clickable { onStickerKeyChange(key) }
                        ) {
                            StickerArtwork(assetKey = key, size = 38.dp)
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun TagEditorSheet(
    entry: JournalEntryEntity,
    allTags: List<String>,
    lang: String,
    onUpdateTags: (List<String>) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    var newTagText by remember(entry.id) { mutableStateOf("") }
    val currentTags = entry.tags
    val suggestions = remember(allTags, currentTags) {
        allTags.filter { !currentTags.contains(it) }.take(8)
    }

    fun submitNewTag() {
        val cleaned = newTagText.trim().removePrefix("#").trim()
        newTagText = ""
        if (cleaned.isNotEmpty() && !currentTags.contains(cleaned)) {
            PeelHaptics.soft(context)
            onUpdateTags(currentTags + cleaned)
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = L10n.text("journal.tags.title", lang),
                        style = PeelTypography.sectionTitle,
                        color = colors.ink
                    )
                    Text(
                        text = entry.title.ifBlank { L10n.text("editor.untitled", lang) },
                        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Medium),
                        color = colors.inkSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                StitchedPillButton(
                    text = L10n.text("common.close", lang),
                    onClick = onDismiss,
                    role = StitchedPillRole.CREAM,
                    compact = true
                )
            }

            Box(modifier = Modifier.padding(top = 6.dp)) {
                DeckledPaperCard(
                    seed = 47,
                    containerColor = colors.paperCream,
                    contentPadding = PaddingValues(top = 20.dp, start = 16.dp, end = 16.dp, bottom = 16.dp)
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        val fieldShape = RoundedCornerShape(14.dp)
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                contentAlignment = Alignment.CenterStart,
                                modifier = Modifier
                                    .weight(1f)
                                    .defaultMinSize(minHeight = 44.dp)
                                    .clip(fieldShape)
                                    .background(colors.canvas.copy(alpha = 0.85f))
                                    .border(1.dp, colors.stitchLine.copy(alpha = 0.7f), fieldShape)
                                    .padding(horizontal = 14.dp, vertical = 10.dp)
                            ) {
                                if (newTagText.isEmpty()) {
                                    Text(
                                        text = L10n.text("journal.tags.add", lang),
                                        style = PeelTypography.body(sizeSp = 15f),
                                        color = colors.inkTertiary
                                    )
                                }
                                BasicTextField(
                                    value = newTagText,
                                    onValueChange = { newTagText = it },
                                    singleLine = true,
                                    textStyle = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Medium)
                                        .copy(color = colors.ink),
                                    cursorBrush = SolidColor(colors.lavender),
                                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                                    keyboardActions = KeyboardActions(onDone = { submitNewTag() }),
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                            StitchedPillButton(
                                text = L10n.text("common.save", lang),
                                onClick = { submitNewTag() },
                                role = StitchedPillRole.PRIMARY,
                                compact = true
                            )
                        }

                        if (currentTags.isNotEmpty()) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                for (tag in currentTags) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .background(colors.lavenderSoft)
                                            .border(0.9.dp, colors.lavender.copy(alpha = 0.55f), CircleShape)
                                            .clickable {
                                                PeelHaptics.selection(context)
                                                onUpdateTags(currentTags.filter { it != tag })
                                            }
                                            .padding(horizontal = 12.dp, vertical = 8.dp)
                                    ) {
                                        Text(
                                            text = "#$tag",
                                            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                                            color = colors.ink
                                        )
                                        Icon(
                                            imageVector = Icons.Default.Cancel,
                                            contentDescription = null,
                                            tint = colors.inkSecondary,
                                            modifier = Modifier.size(15.dp)
                                        )
                                    }
                                }
                            }
                        }

                        if (suggestions.isNotEmpty()) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                for (suggestion in suggestions) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .background(colors.canvas.copy(alpha = 0.78f))
                                            .border(0.9.dp, colors.stitchLine.copy(alpha = 0.7f), CircleShape)
                                            .clickable {
                                                PeelHaptics.selection(context)
                                                onUpdateTags(currentTags + suggestion)
                                            }
                                            .padding(horizontal = 11.dp, vertical = 7.dp)
                                    ) {
                                        Icon(
                                            imageVector = Icons.Default.Add,
                                            contentDescription = null,
                                            tint = colors.inkSecondary,
                                            modifier = Modifier.size(12.dp)
                                        )
                                        Text(
                                            text = "#$suggestion",
                                            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                                            color = colors.inkSecondary
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                WashiTapeStrip(
                    style = WashiTapeStyle.LAVENDER,
                    width = 76.dp,
                    height = 18.dp,
                    rotationDegrees = 1.8f,
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .offset(y = (-8).dp)
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun CloudInfoSheet(
    cloudSyncEnabled: Boolean,
    isPro: Boolean,
    lang: String,
    onUpgrade: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding()
        ) {
            DeckledPaperCard(
                seed = 53,
                containerColor = colors.paperCream,
                contentPadding = PaddingValues(18.dp)
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        StickerImageView(
                            asset = if (cloudSyncEnabled) {
                                UIStickerAsset.BADGE_CLOUD_SYNCED
                            } else {
                                UIStickerAsset.BADGE_CLOUD_LOCKED
                            },
                            size = 44.dp
                        )
                        Text(
                            text = L10n.text("cloud.title", lang),
                            style = PeelTypography.sectionTitle,
                            color = colors.ink
                        )
                    }
                    Text(
                        text = L10n.text("android.cloud.body", lang),
                        style = PeelTypography.body(sizeSp = 15f),
                        color = colors.inkSecondary
                    )
                }
            }

            if (!isPro) {
                StitchedPillButton(
                    text = L10n.text("cloud.upgrade", lang),
                    onClick = {
                        onDismiss()
                        onUpgrade()
                    },
                    role = StitchedPillRole.PRIMARY,
                    fullWidth = true,
                    trailingSticker = UIStickerAsset.BADGE_PRO_CROWN.key
                )
            }
            StitchedPillButton(
                text = L10n.text("common.close", lang),
                onClick = onDismiss,
                role = StitchedPillRole.CREAM,
                fullWidth = true
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun StampDaySheet(
    dateKey: String,
    todayKey: String,
    dayEntries: List<JournalEntryEntity>,
    dayDrops: List<StickerJarRecordEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    folders: List<JournalFolderEntity>,
    lang: String,
    actions: EntryContextActions,
    onComposeToday: () -> Unit,
    onViewJar: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val isToday = dateKey == todayKey

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.canvas
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp)
                .navigationBarsPadding()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = JournalDateFormatter.shortEntryDate(dateKey, lang),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink
                )
                if (dayEntries.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(colors.paperCream)
                            .border(1.dp, colors.stitchLine.copy(alpha = 0.65f), CircleShape)
                            .padding(horizontal = 9.dp, vertical = 3.dp)
                    ) {
                        Text(
                            text = L10n.format("home.dayEntriesCount", lang, dayEntries.size),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
                            color = colors.inkSecondary
                        )
                    }
                }
                Spacer(modifier = Modifier.weight(1f))
                if (isToday) {
                    val btnKey = if (dayEntries.isEmpty()) "home.promptWrite" else "home.promptWriteAnother"
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(colors.lavenderSoft)
                            .border(1.dp, colors.lavender.copy(alpha = 0.6f), CircleShape)
                            .clickable {
                                onDismiss()
                                onComposeToday()
                            }
                            .padding(horizontal = 12.dp, vertical = 7.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.Add,
                            contentDescription = null,
                            tint = colors.ink,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = L10n.text(btnKey, lang),
                            style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Bold),
                            color = colors.ink
                        )
                    }
                }
            }

            if (dayDrops.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(
                            text = L10n.text("cal.daySheet.moodDrops", lang),
                            style = PeelTypography.cardTitle,
                            color = colors.inkSecondary
                        )
                        Spacer(modifier = Modifier.weight(1f))
                        Text(
                            text = L10n.text("journal.checkin.viewJar", lang),
                            style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                            color = colors.lavender,
                            modifier = Modifier
                                .clickable {
                                    onDismiss()
                                    onViewJar()
                                }
                                .padding(vertical = 4.dp)
                        )
                    }
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        for (drop in dayDrops) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                modifier = Modifier
                                    .clip(CircleShape)
                                    .background(colors.paperCream)
                                    .border(1.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                                    .padding(start = 9.dp, end = 12.dp, top = 6.dp, bottom = 6.dp)
                            ) {
                                StickerArtwork(assetKey = drop.stickerId, size = 28.dp)
                                Text(
                                    text = L10n.text(MoodCatalog.titleKey(drop.stickerId), lang),
                                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                                    color = colors.ink
                                )
                            }
                        }
                    }
                }
            }

            val wrappedActions = remember(actions, onDismiss) {
                actions.copy(
                    onOpen = { target ->
                        onDismiss()
                        actions.onOpen(target)
                    }
                )
            }
            for (entry in dayEntries) {
                PolaroidEntryCard(
                    entry = entry,
                    attachments = attachmentsByEntry[entry.id].orEmpty(),
                    folders = folders,
                    todayKey = todayKey,
                    sameDayCount = dayEntries.size,
                    lang = lang,
                    actions = wrappedActions
                )
            }
        }
    }
}

package com.peelpage.penguinjournal.feature.journal

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.automirrored.filled.DriveFileMove
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.Sell
import androidx.compose.material.icons.filled.Style
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.JournalFolderEntity
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperShape
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max

internal data class OnThisDayMemory(
    val entry: JournalEntryEntity,
    val badgeText: String
)

internal object OnThisDayFinder {
    fun find(
        recordedEntries: List<JournalEntryEntity>,
        todayKey: String,
        lang: String
    ): OnThisDayMemory? {
        val todayDate = DateKeys.parse(todayKey) ?: return null
        val monthDaySuffix = String.format(
            Locale.US,
            "-%02d-%02d",
            todayDate.monthValue,
            todayDate.dayOfMonth
        )
        val yearMatch = recordedEntries
            .filter { it.entryDateKey.endsWith(monthDaySuffix) && it.entryDateKey < todayKey }
            .maxByOrNull { it.entryDateKey }

        if (yearMatch != null) {
            val matchYear = DateKeys.parse(yearMatch.entryDateKey)?.year
            if (matchYear != null) {
                val diff = max(1, todayDate.year - matchYear)
                val badge = if (diff == 1) {
                    L10n.text("journal.memory.lastYear", lang)
                } else {
                    L10n.format("journal.memory.yearsAgo", lang, diff)
                }
                return OnThisDayMemory(entry = yearMatch, badgeText = badge)
            }
        }

        val lastMonthDate = todayDate.minusMonths(1)
        val lastMonthKey = DateKeys.format(
            lastMonthDate.year,
            lastMonthDate.monthValue,
            lastMonthDate.dayOfMonth
        )
        val monthMatch = recordedEntries.firstOrNull { it.entryDateKey == lastMonthKey } ?: return null
        return OnThisDayMemory(
            entry = monthMatch,
            badgeText = L10n.text("journal.memory.lastMonth", lang)
        )
    }
}

@Composable
internal fun OnThisDayCard(
    memory: OnThisDayMemory,
    lang: String,
    onOpen: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current
    val shape = RoundedCornerShape(20.dp)
    val titleText = memory.entry.title.ifBlank { L10n.text("editor.untitled", lang) }
    val preview = memory.entry.displayPreviewText

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.lavenderSoft.copy(alpha = 0.45f))
            .border(1.dp, colors.line, shape)
            .clickable {
                PeelHaptics.soft(context, 0.55f)
                onOpen(memory.entry.id)
            }
            .padding(14.dp)
    ) {
        StickerArtwork(assetKey = memory.entry.moodStickerId, size = 52.dp)

        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.weight(1f)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = L10n.text("journal.memory.title", lang),
                    style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.Bold),
                    color = colors.lavender
                )
                Text(
                    text = "·",
                    style = PeelTypography.caption(sizeSp = 12f),
                    color = colors.inkTertiary
                )
                Text(
                    text = memory.badgeText,
                    style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary
                )
            }
            Text(
                text = titleText,
                style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (preview.isNotBlank()) {
                Text(
                    text = preview,
                    style = PeelTypography.caption(sizeSp = 13f),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        Icon(
            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = colors.inkTertiary,
            modifier = Modifier.size(18.dp)
        )
    }
}

internal data class EntryContextActions(
    val onOpen: (JournalEntryEntity) -> Unit,
    val onShareCard: (JournalEntryEntity) -> Unit,
    val onExportPage: (JournalEntryEntity) -> Unit,
    val onEditTags: (JournalEntryEntity) -> Unit,
    val onMoveFolder: (JournalEntryEntity, String?) -> Unit,
    val onDelete: (JournalEntryEntity) -> Unit
)

@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
internal fun PolaroidEntryCard(
    entry: JournalEntryEntity,
    attachments: List<JournalAttachmentEntity>,
    folders: List<JournalFolderEntity>,
    todayKey: String,
    sameDayCount: Int,
    lang: String,
    actions: EntryContextActions,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    var showMenu by remember { mutableStateOf(false) }

    val seedHash = remember(entry.id) { entry.id.hashCode() }
    val deckledSeed = remember(seedHash) { abs(seedHash) % 97 + 3 }
    val cardShape = remember(deckledSeed) {
        DeckledPaperShape(seed = deckledSeed, amplitudeDp = 1.5f, segmentDp = 14f)
    }
    val stickerTilt = remember(seedHash) {
        val presets = listOf(-3.0f, 2.5f, -2.0f, 3.0f, -1.5f, 2.0f)
        presets[abs(seedHash) % presets.size]
    }
    val thumbPath = attachments.firstOrNull()?.let { it.thumbnailPath.ifBlank { it.filePath } }
    val timestamp = JournalDateFormatter.entryCardTimestamp(
        entryDateKey = entry.entryDateKey,
        createdAtMillis = entry.createdAtEpochMillis,
        todayKey = todayKey,
        sameDayCount = sameDayCount,
        lang = lang
    )

    Box(
        modifier = modifier
            .fillMaxWidth()
            .shadow(
                elevation = 4.dp,
                shape = cardShape,
                ambientColor = colors.shadow.copy(alpha = 0.22f),
                spotColor = colors.shadow.copy(alpha = 0.22f)
            )
            .clip(cardShape)
            .background(colors.paperCream)
            .border(BorderStroke(0.9.dp, colors.stitchLine.copy(alpha = 0.5f)), cardShape)
            .combinedClickable(
                onClick = {
                    PeelHaptics.soft(context, 0.55f)
                    actions.onOpen(entry)
                },
                onLongClick = {
                    PeelHaptics.selection(context)
                    showMenu = true
                }
            )
    ) {
        PaperGrainOverlay(
            opacity = 0.045f,
            seed = (deckledSeed + 13).toLong(),
            modifier = Modifier.matchParentSize()
        )
        Column(
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp)
        ) {
            PolaroidCardMainRow(
                entry = entry,
                thumbPath = thumbPath,
                timestamp = timestamp,
                stickerTilt = stickerTilt,
                lang = lang
            )
            EntryActivitiesAndTagsFlow(
                activities = entry.activities,
                tags = entry.tags,
                lang = lang
            )
        }

        EntryActionsDropdownMenu(
            expanded = showMenu,
            onDismiss = { showMenu = false },
            entry = entry,
            folders = folders,
            lang = lang,
            actions = actions
        )
    }
}

@Composable
private fun PolaroidCardMainRow(
    entry: JournalEntryEntity,
    thumbPath: String?,
    timestamp: String,
    stickerTilt: Float,
    lang: String
) {
    val colors = Palette.current
    val preview = entry.displayPreviewText

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        if (!thumbPath.isNullOrBlank()) {
            PolaroidPhotoThumb(filePath = thumbPath)
        }

        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.weight(1f)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = timestamp,
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (entry.isDraft) {
                    DraftBadgePill(lang = lang)
                }
            }
            Text(
                text = entry.title.ifBlank { L10n.text("editor.untitled", lang) },
                style = PeelTypography.handwritten(sizeSp = 20.5f, fallbackWeight = FontWeight.Bold),
                color = colors.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            if (preview.isNotBlank()) {
                Text(
                    text = preview,
                    style = PeelTypography.body(sizeSp = 13.5f),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        StickerArtwork(
            assetKey = entry.moodStickerId,
            size = 56.dp,
            modifier = Modifier.graphicsLayer { rotationZ = stickerTilt }
        )
    }
}

@Composable
private fun PolaroidPhotoThumb(filePath: String) {
    val context = LocalContext.current
    val colors = Palette.current
    val bmp = remember(context, filePath) { AssetBitmapCache.load(context, filePath) }
    val frameShape = RoundedCornerShape(4.dp)

    Box(modifier = Modifier.size(width = 82.dp, height = 80.dp)) {
        Box(
            modifier = Modifier
                .padding(top = 4.dp, start = 4.dp)
                .graphicsLayer { rotationZ = -3.5f }
                .shadow(4.dp, frameShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(frameShape)
                .background(colors.stickerWhite)
                .border(0.7.dp, colors.stitchLine.copy(alpha = 0.45f), frameShape)
                .padding(top = 5.dp, start = 5.dp, end = 5.dp, bottom = 13.dp)
        ) {
            if (bmp != null) {
                Image(
                    bitmap = bmp,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .size(width = 66.dp, height = 54.dp)
                        .clip(RoundedCornerShape(2.dp))
                )
            } else {
                Box(
                    modifier = Modifier
                        .size(width = 66.dp, height = 54.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(colors.elevated)
                )
            }
        }
        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 38.dp,
            height = 10.dp,
            rotationDegrees = -42f,
            modifier = Modifier.offset(x = (-4).dp, y = 4.dp)
        )
    }
}

@Composable
internal fun DraftBadgePill(lang: String) {
    val colors = Palette.current
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(colors.butterSoft)
            .border(1.dp, colors.coral.copy(alpha = 0.75f), CircleShape)
            .padding(horizontal = 7.dp, vertical = 2.dp)
    ) {
        Text(
            text = L10n.text("home.draft", lang),
            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EntryActivitiesAndTagsFlow(
    activities: List<String>,
    tags: List<String>,
    lang: String
) {
    if (activities.isEmpty() && tags.isEmpty()) return
    val colors = Palette.current

    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        for (act in activities.take(3)) {
            Box(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.sageSoft.copy(alpha = 0.85f))
                    .padding(horizontal = 8.dp, vertical = 3.dp)
            ) {
                Text(
                    text = L10n.text("journal.act.$act", lang),
                    style = PeelTypography.body(sizeSp = 11f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    maxLines = 1
                )
            }
        }
        for (tag in tags.take(4)) {
            Text(
                text = "#$tag",
                style = PeelTypography.body(sizeSp = 11.5f, weight = FontWeight.SemiBold),
                color = colors.lavender,
                maxLines = 1,
                modifier = Modifier.padding(vertical = 3.dp)
            )
        }
    }
}

@Composable
internal fun EntryActionsDropdownMenu(
    expanded: Boolean,
    onDismiss: () -> Unit,
    entry: JournalEntryEntity,
    folders: List<JournalFolderEntity>,
    lang: String,
    actions: EntryContextActions
) {
    val colors = Palette.current
    var showMoveOptions by remember(expanded) { mutableStateOf(false) }

    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        containerColor = colors.paperCream
    ) {
        if (!showMoveOptions) {
            DropdownMenuItem(
                text = { Text(L10n.text("home.action.shareCard", lang), color = colors.ink) },
                leadingIcon = { Icon(Icons.Default.Style, contentDescription = null, tint = colors.ink) },
                onClick = {
                    onDismiss()
                    actions.onShareCard(entry)
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("home.action.exportPage", lang), color = colors.ink) },
                leadingIcon = { Icon(Icons.Default.IosShare, contentDescription = null, tint = colors.ink) },
                onClick = {
                    onDismiss()
                    actions.onExportPage(entry)
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("journal.tags.edit", lang), color = colors.ink) },
                leadingIcon = { Icon(Icons.Default.Sell, contentDescription = null, tint = colors.ink) },
                onClick = {
                    onDismiss()
                    actions.onEditTags(entry)
                }
            )
            DropdownMenuItem(
                text = { Text(L10n.text("home.move", lang), color = colors.ink) },
                leadingIcon = { Icon(Icons.AutoMirrored.Filled.DriveFileMove, contentDescription = null, tint = colors.ink) },
                onClick = { showMoveOptions = true }
            )
            HorizontalDivider(color = colors.line)
            DropdownMenuItem(
                text = { Text(L10n.text("editor.delete", lang), color = colors.coral) },
                leadingIcon = { Icon(Icons.Default.DeleteOutline, contentDescription = null, tint = colors.coral) },
                onClick = {
                    onDismiss()
                    actions.onDelete(entry)
                }
            )
        } else {
            DropdownMenuItem(
                text = { Text(L10n.text("home.unfiled", lang), color = colors.ink) },
                onClick = {
                    onDismiss()
                    actions.onMoveFolder(entry, null)
                }
            )
            for (folder in folders) {
                DropdownMenuItem(
                    text = { Text(folder.name, color = colors.ink) },
                    onClick = {
                        onDismiss()
                        actions.onMoveFolder(entry, folder.id)
                    }
                )
            }
        }
    }
}

@Composable
internal fun JournalTimelineList(
    entries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    folders: List<JournalFolderEntity>,
    lang: String,
    actions: EntryContextActions,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val context = LocalContext.current
    var collapsedMonths by remember { mutableStateOf(emptySet<String>()) }

    val grouped = remember(entries) {
        entries
            .groupBy { DateKeys.month(it.entryDateKey) }
            .entries
            .sortedByDescending { it.key }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(14.dp),
        modifier = modifier.fillMaxWidth()
    ) {
        for ((monthKey, monthItems) in grouped) {
            val isCollapsed = collapsedMonths.contains(monthKey)
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 36.dp)
                        .clickable {
                            PeelHaptics.selection(context)
                            collapsedMonths = if (isCollapsed) {
                                collapsedMonths - monthKey
                            } else {
                                collapsedMonths + monthKey
                            }
                        }
                        .padding(horizontal = 4.dp)
                ) {
                    Text(
                        text = JournalDateFormatter.monthYearTitle(monthKey, lang),
                        style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Bold),
                        color = colors.ink
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = "(${monthItems.size})",
                        style = PeelTypography.caption(sizeSp = 13f, weight = FontWeight.SemiBold),
                        color = colors.inkSecondary
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    Icon(
                        imageVector = if (isCollapsed) Icons.Default.ExpandMore else Icons.Default.ExpandLess,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }

                if (!isCollapsed) {
                    for (entry in monthItems) {
                        TimelineEntryRow(
                            entry = entry,
                            attachments = attachmentsByEntry[entry.id].orEmpty(),
                            folders = folders,
                            lang = lang,
                            actions = actions
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TimelineEntryRow(
    entry: JournalEntryEntity,
    attachments: List<JournalAttachmentEntity>,
    folders: List<JournalFolderEntity>,
    lang: String,
    actions: EntryContextActions
) {
    val context = LocalContext.current
    val colors = Palette.current
    var showMenu by remember { mutableStateOf(false) }
    val thumbPath = attachments.firstOrNull()?.let { it.thumbnailPath.ifBlank { it.filePath } }
    val bmp = remember(context, thumbPath) {
        thumbPath?.let { AssetBitmapCache.load(context, it) }
    }
    val cardShape = RoundedCornerShape(16.dp)
    val preview = entry.displayPreviewText

    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier
                .width(30.dp)
                .fillMaxHeight()
        ) {
            Text(
                text = entry.entryDateKey.takeLast(2),
                style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.Bold),
                color = colors.ink
            )
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(colors.lavender)
            )
            Box(
                modifier = Modifier
                    .width(1.5.dp)
                    .weight(1f)
                    .background(colors.line)
            )
        }

        Box(
            modifier = Modifier
                .weight(1f)
                .clip(cardShape)
                .background(colors.surface)
                .border(1.dp, colors.line, cardShape)
                .combinedClickable(
                    onClick = {
                        PeelHaptics.soft(context, 0.55f)
                        actions.onOpen(entry)
                    },
                    onLongClick = {
                        PeelHaptics.selection(context)
                        showMenu = true
                    }
                )
                .padding(12.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    StickerArtwork(assetKey = entry.moodStickerId, size = 32.dp)
                    Column(
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text(
                                text = JournalDateFormatter.timeHm(entry.createdAtEpochMillis, lang),
                                style = PeelTypography.caption(sizeSp = 11.5f, weight = FontWeight.Medium),
                                color = colors.inkSecondary
                            )
                            if (entry.isDraft) {
                                DraftBadgePill(lang = lang)
                            }
                        }
                        Text(
                            text = entry.title.ifBlank { L10n.text("editor.untitled", lang) },
                            style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.SemiBold),
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (bmp != null) {
                        Image(
                            bitmap = bmp,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier
                                .size(44.dp)
                                .clip(RoundedCornerShape(8.dp))
                        )
                    }
                }

                if (preview.isNotBlank()) {
                    Text(
                        text = preview,
                        style = PeelTypography.body(sizeSp = 14f),
                        color = colors.inkSecondary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                EntryActivitiesAndTagsFlow(
                    activities = entry.activities,
                    tags = entry.tags,
                    lang = lang
                )
            }

            EntryActionsDropdownMenu(
                expanded = showMenu,
                onDismiss = { showMenu = false },
                entry = entry,
                folders = folders,
                lang = lang,
                actions = actions
            )
        }
    }
}

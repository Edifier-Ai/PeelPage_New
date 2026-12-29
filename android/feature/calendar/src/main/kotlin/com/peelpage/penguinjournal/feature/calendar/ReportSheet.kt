package com.peelpage.penguinjournal.feature.calendar

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.EmptyStage
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBarStyle
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import java.time.YearMonth
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

private data class PixelDaySummary(
    val dateKey: String,
    val moodStickerId: String,
    val entry: JournalEntryEntity?,
    val standaloneDrops: List<StickerJarRecordEntity>
)

private data class TopStickerCount(
    val stickerId: String,
    val remoteUrl: String?,
    val count: Int
)

@Composable
fun ReportSheet(
    initialMonthKey: String,
    appState: PeelAppState,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = appState.languageCode
    remember(context) {
        L10n.ensureLoaded(context)
        true
    }

    var selectedMonth by remember(initialMonthKey) {
        mutableStateOf(CalendarDateFormatters.parseYearMonth(initialMonthKey))
    }
    var activeTab by remember { mutableIntStateOf(0) }
    var selectedPixelDayKey by remember { mutableStateOf<String?>(null) }
    var selectedPixelMonth by remember { mutableStateOf<YearMonth?>(null) }

    LaunchedEffect(appState.isLocked) {
        if (appState.isLocked) {
            selectedPixelMonth = null
            onDismiss()
        }
    }

    val recordedEntries = appState.recordedEntries
    val standaloneDrops = appState.standaloneJarDrops

    val reportTabs = remember(lang) {
        listOf(
            WashiSegmentItem(0, L10n.text("journal.report.monthly", lang), WashiTapeStyle.LAVENDER),
            WashiSegmentItem(1, L10n.text("journal.report.yearPixels", lang), WashiTapeStyle.SAGE_GRID)
        )
    }

    PeelLargeSheetDialog(
        onDismiss = onDismiss,
        grainSeed = 0x52505254L
    ) {
        ReportSheetContent(
            lang = lang,
            activeTab = activeTab,
            reportTabs = reportTabs,
            selectedMonth = selectedMonth,
            recordedEntries = recordedEntries,
            standaloneDrops = standaloneDrops,
            selectedPixelDayKey = selectedPixelDayKey,
            onClose = onDismiss,
            onSelectTab = { activeTab = it },
            onShiftMonth = { delta -> selectedMonth = selectedMonth.plusMonths(delta.toLong()) },
            onShiftYear = { delta -> selectedMonth = selectedMonth.plusYears(delta.toLong()) },
            onSelectPixelMonth = { monthNum ->
                selectedPixelMonth = YearMonth.of(selectedMonth.year, monthNum)
            }
        )
    }

    val activePickerMonth = selectedPixelMonth
    if (activePickerMonth != null) {
        MonthPixelDayPickerSheet(
            yearMonth = activePickerMonth,
            language = lang,
            recordedEntries = recordedEntries,
            standaloneDrops = standaloneDrops,
            selectedPixelDayKey = selectedPixelDayKey,
            onSelectDayKey = { selectedPixelDayKey = it },
            onDismiss = { selectedPixelMonth = null }
        )
    }
}

@Composable
private fun ReportSheetContent(
    lang: String,
    activeTab: Int,
    reportTabs: List<WashiSegmentItem<Int>>,
    selectedMonth: YearMonth,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    selectedPixelDayKey: String?,
    onClose: () -> Unit,
    onSelectTab: (Int) -> Unit,
    onShiftMonth: (Int) -> Unit,
    onShiftYear: (Int) -> Unit,
    onSelectPixelMonth: (Int) -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .navigationBarsPadding()
    ) {
        ReportHeaderBar(
            title = L10n.text("journal.report.title", lang),
            closeLabel = L10n.text("common.close", lang),
            onClose = onClose
        )

        Column(
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 10.dp)
                .padding(bottom = 20.dp)
        ) {
            WashiSegmentBar(
                selection = activeTab,
                items = reportTabs,
                onSelect = onSelectTab,
                style = WashiSegmentBarStyle.WASHI_TAPE
            )

            if (activeTab == 0) {
                MonthlyReportSection(
                    selectedMonth = selectedMonth,
                    language = lang,
                    recordedEntries = recordedEntries,
                    standaloneDrops = standaloneDrops,
                    onPrevMonth = { onShiftMonth(-1) },
                    onNextMonth = { onShiftMonth(1) }
                )
            } else {
                YearInPixelsSection(
                    year = selectedMonth.year,
                    language = lang,
                    recordedEntries = recordedEntries,
                    standaloneDrops = standaloneDrops,
                    selectedPixelDayKey = selectedPixelDayKey,
                    onPrevYear = { onShiftYear(-1) },
                    onNextYear = { onShiftYear(1) },
                    onSelectMonth = onSelectPixelMonth
                )
            }
        }
    }
}

@Composable
private fun ReportHeaderBar(
    title: String,
    closeLabel: String,
    onClose: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 10.dp)
    ) {
        Text(
            text = closeLabel,
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            modifier = Modifier
                .defaultMinSize(minHeight = 44.dp)
                .clip(CircleShape)
                .clickable {
                    PeelHaptics.soft(context, 0.5f)
                    onClose()
                }
                .padding(horizontal = 10.dp, vertical = 10.dp)
        )

        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        Spacer(modifier = Modifier.size(56.dp))
    }
}

@Composable
private fun MonthlyReportSection(
    selectedMonth: YearMonth,
    language: String,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    onPrevMonth: () -> Unit,
    onNextMonth: () -> Unit
) {
    val colors = Palette.current
    val monthKey = remember(selectedMonth) { CalendarDateFormatters.formatMonthKey(selectedMonth) }
    val monthEntries = remember(recordedEntries, monthKey) {
        recordedEntries.filter { it.entryDateKey.startsWith(monthKey) }
    }
    val standaloneMonthDrops = remember(standaloneDrops, monthKey) {
        standaloneDrops.filter { it.monthKey == monthKey || it.dayKey.startsWith(monthKey) }
    }

    ReportPeriodNavigator(
        title = CalendarDateFormatters.formatMonthYearTitle(selectedMonth, language),
        prevLabel = L10n.text("cal.prevMonth", language),
        nextLabel = L10n.text("cal.nextMonth", language),
        onPrevious = onPrevMonth,
        onNext = onNextMonth
    )

    if (monthEntries.isEmpty() && standaloneMonthDrops.isEmpty()) {
        DeckledPaperCard(
            seed = 17,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            EmptyStage(
                stickerKey = UIStickerAsset.EMPTY_JOURNAL.key,
                title = L10n.text("journal.report.title", language),
                body = L10n.text("journal.report.empty", language)
            )
        }
        return
    }

    val monthRecordedCount = remember(monthEntries, standaloneMonthDrops, monthKey) {
        val entryDays = monthEntries.map { it.entryDateKey }.toHashSet()
        val standaloneOnlyDays = standaloneMonthDrops
            .map { it.dayKey }
            .filter { it.startsWith(monthKey) && !entryDays.contains(it) }
            .toHashSet()
        monthEntries.size + standaloneOnlyDays.size
    }
    val bestStreak = remember(monthEntries, standaloneMonthDrops, monthKey) {
        computeLongestMonthStreak(monthKey, monthEntries, standaloneMonthDrops)
    }
    val totalWords = remember(monthEntries) {
        monthEntries.sumOf { it.totalWordCount() }
    }

    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        ReportStatCard(
            value = monthRecordedCount.toString(),
            label = L10n.text("journal.report.entries", language),
            tint = colors.butterSoft,
            tapeStyle = WashiTapeStyle.BUTTER,
            seed = 19,
            modifier = Modifier.weight(1f)
        )
        ReportStatCard(
            value = bestStreak.toString(),
            label = L10n.text("journal.report.longestStreak", language),
            tint = colors.sageSoft,
            tapeStyle = WashiTapeStyle.SAGE_GRID,
            seed = 23,
            modifier = Modifier.weight(1f)
        )
        ReportStatCard(
            value = totalWords.toString(),
            label = L10n.text("journal.report.words", language),
            tint = colors.lavenderSoft,
            tapeStyle = WashiTapeStyle.LAVENDER,
            seed = 31,
            modifier = Modifier.weight(1f)
        )
    }

    val monthMoodIds = remember(monthEntries, standaloneMonthDrops) {
        monthEntries.map { it.moodStickerId } + standaloneMonthDrops.map { it.stickerId }
    }
    ReportMoodBreakdownCard(
        monthMoodIds = monthMoodIds,
        language = language
    )

    val topStickers = remember(monthEntries) { computeTopStickers(monthEntries) }
    if (topStickers.isNotEmpty()) {
        ReportTopStickersCard(
            topStickers = topStickers,
            language = language
        )
    }
}

@Composable
private fun ReportPeriodNavigator(
    title: String,
    prevLabel: String,
    nextLabel: String,
    onPrevious: () -> Unit,
    onNext: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    DeckledPaperCard(
        seed = 11,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth()
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(colors.canvas)
                    .border(0.9.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onPrevious()
                    }
                    .semantics {
                        role = Role.Button
                        contentDescription = prevLabel
                    }
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(20.dp)
                )
            }

            Text(
                text = title,
                style = PeelTypography.sectionTitle,
                color = colors.ink,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 8.dp)
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(colors.canvas)
                    .border(0.9.dp, colors.stitchLine.copy(alpha = 0.6f), CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onNext()
                    }
                    .semantics {
                        role = Role.Button
                        contentDescription = nextLabel
                    }
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}

@Composable
private fun ReportStatCard(
    value: String,
    label: String,
    tint: Color,
    tapeStyle: WashiTapeStyle,
    seed: Int,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = modifier
    ) {
        DeckledPaperCard(
            seed = seed,
            containerColor = tint,
            contentPadding = PaddingValues(top = 16.dp, bottom = 14.dp, start = 8.dp, end = 8.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = value,
                    style = PeelTypography.handwrittenStat,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = label,
                    style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        WashiTapeStrip(
            style = tapeStyle,
            width = 46.dp,
            height = 14.dp,
            rotationDegrees = if (seed % 2 == 0) 1.5f else -1.5f,
            modifier = Modifier.offset(y = (-5).dp)
        )
    }
}

@Composable
private fun ReportMoodBreakdownCard(
    monthMoodIds: List<String>,
    language: String
) {
    val colors = Palette.current
    val sortedCounts = remember(monthMoodIds) {
        monthMoodIds
            .groupingBy { it }
            .eachCount()
            .entries
            .sortedByDescending { it.value }
    }
    val total = max(1, monthMoodIds.size)

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 43,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 20.dp, bottom = 18.dp, start = 16.dp, end = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("journal.report.moodMix", language),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )

                for ((moodId, count) in sortedCounts) {
                    ReportMoodBreakdownRow(
                        moodId = moodId,
                        count = count,
                        total = total,
                        language = language
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.CORAL,
            width = 84.dp,
            height = 18.dp,
            rotationDegrees = -1.4f,
            modifier = Modifier.offset(y = (-7).dp)
        )
    }
}

@Composable
private fun ReportMoodBreakdownRow(
    moodId: String,
    count: Int,
    total: Int,
    language: String
) {
    val colors = Palette.current
    val barColor = colors.byTokenName(MoodCatalog.colorName(moodId))
    val ratio = count.toFloat() / total.toFloat()

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        StickerArtwork(assetKey = moodId, size = 34.dp)

        Column(
            verticalArrangement = Arrangement.spacedBy(5.dp),
            modifier = Modifier.weight(1f)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text(MoodCatalog.titleKey(moodId), language),
                    style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    text = count.toString(),
                    style = PeelTypography.fishDigits.copy(fontWeight = FontWeight.Bold),
                    color = colors.inkSecondary
                )
            }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(11.dp)
            ) {
                val fillW = (maxWidth * ratio).coerceAtLeast(14.dp)
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape)
                        .background(colors.elevated)
                        .border(0.7.dp, colors.stitchLine.copy(alpha = 0.4f), CircleShape)
                )
                Box(
                    modifier = Modifier
                        .width(fillW)
                        .height(11.dp)
                        .clip(CircleShape)
                        .background(barColor)
                        .border(0.6.dp, colors.ink.copy(alpha = 0.12f), CircleShape)
                )
            }
        }
    }
}

@Composable
private fun ReportTopStickersCard(
    topStickers: List<TopStickerCount>,
    language: String
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        DeckledPaperCard(
            seed = 59,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 20.dp, bottom = 16.dp, start = 16.dp, end = 16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("journal.report.topStickers", language),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )

                Row(
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    for (item in topStickers) {
                        TopStickerTile(item = item, modifier = Modifier.weight(1f))
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 82.dp,
            height = 18.dp,
            rotationDegrees = 1.2f,
            modifier = Modifier.offset(y = (-7).dp)
        )
    }
}

@Composable
private fun TopStickerTile(
    item: TopStickerCount,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val tileShape = RoundedCornerShape(12.dp)

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp),
        modifier = modifier
            .clip(tileShape)
            .background(colors.canvas)
            .border(0.8.dp, colors.stitchLine.copy(alpha = 0.55f), tileShape)
            .padding(vertical = 6.dp)
    ) {
        StickerArtwork(
            assetKey = item.stickerId,
            remoteUrl = item.remoteUrl,
            size = 42.dp
        )
        Text(
            text = "×${item.count}",
            style = PeelTypography.fishDigits.copy(fontWeight = FontWeight.Bold),
            color = colors.inkSecondary,
            maxLines = 1
        )
    }
}

@Composable
private fun YearInPixelsSection(
    year: Int,
    language: String,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    selectedPixelDayKey: String?,
    onPrevYear: () -> Unit,
    onNextYear: () -> Unit,
    onSelectMonth: (Int) -> Unit
) {
    val colors = Palette.current
    val yearMap = remember(year, recordedEntries, standaloneDrops) {
        buildYearPixelDayMap(year, recordedEntries, standaloneDrops)
    }

    ReportPeriodNavigator(
        title = year.toString(),
        prevLabel = L10n.text("cal.prevMonth", language),
        nextLabel = L10n.text("cal.nextMonth", language),
        onPrevious = onPrevYear,
        onNext = onNextYear
    )

    Text(
        text = L10n.text("report.pixels.tapMonthHint", language),
        style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
        color = colors.inkSecondary,
        modifier = Modifier.padding(horizontal = 4.dp)
    )

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        DeckledPaperCard(
            seed = 67,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 16.dp, bottom = 12.dp, start = 12.dp, end = 12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                for (month in 1..12) {
                    TappableMonthPixelRow(
                        year = year,
                        month = month,
                        language = language,
                        yearMap = yearMap,
                        selectedPixelDayKey = selectedPixelDayKey,
                        onClick = { onSelectMonth(month) }
                    )
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.LAVENDER,
            width = 88.dp,
            height = 18.dp,
            rotationDegrees = -1.1f,
            modifier = Modifier.offset(y = (-7).dp)
        )
    }

    val previewSummary = selectedPixelDayKey?.let { yearMap[it] }
    if (previewSummary != null) {
        PixelDayPreviewCard(summary = previewSummary, language = language)
    }
}

@Composable
private fun TappableMonthPixelRow(
    year: Int,
    month: Int,
    language: String,
    yearMap: Map<String, PixelDaySummary>,
    selectedPixelDayKey: String?,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val ym = remember(year, month) { YearMonth.of(year, month) }
    val totalDays = ym.lengthOfMonth()
    val monthPrefix = remember(year, month) {
        String.format(Locale.US, "%04d-%02d-", year, month)
    }
    val recordedCount = remember(yearMap, monthPrefix) {
        yearMap.keys.count { it.startsWith(monthPrefix) }
    }
    val shortLabel = remember(month, language) {
        CalendarDateFormatters.formatShortMonthName(month, language)
    }
    val fullLabel = remember(ym, language) {
        CalendarDateFormatters.formatMonthYearTitle(ym, language)
    }
    val rowShape = RoundedCornerShape(12.dp)

    Surface(
        shape = rowShape,
        color = colors.canvas.copy(alpha = if (recordedCount > 0) 0.92f else 0.55f),
        border = BorderStroke(
            width = 0.85.dp,
            color = colors.stitchLine.copy(alpha = if (recordedCount > 0) 0.65f else 0.35f)
        ),
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 48.dp)
            .clip(rowShape)
            .clickable {
                PeelHaptics.selection(context)
                onClick()
            }
            .semantics {
                role = Role.Button
                contentDescription = "$fullLabel · $recordedCount"
            }
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp)
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(1.dp),
                modifier = Modifier.width(44.dp)
            ) {
                Text(
                    text = shortLabel,
                    style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.Bold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (recordedCount > 0) {
                    Text(
                        text = "×$recordedCount",
                        style = PeelTypography.caption(sizeSp = 10.5f, weight = FontWeight.SemiBold)
                            .copy(fontFeatureSettings = "tnum"),
                        color = colors.lavender,
                        maxLines = 1
                    )
                }
            }

            Column(
                verticalArrangement = Arrangement.spacedBy(3.dp),
                modifier = Modifier.weight(1f)
            ) {
                PixelSwatchHalfRow(
                    year = year,
                    month = month,
                    startDay = 1,
                    endDayInclusive = min(16, totalDays),
                    yearMap = yearMap,
                    selectedPixelDayKey = selectedPixelDayKey
                )
                PixelSwatchHalfRow(
                    year = year,
                    month = month,
                    startDay = 17,
                    endDayInclusive = totalDays,
                    yearMap = yearMap,
                    selectedPixelDayKey = selectedPixelDayKey
                )
            }

            Icon(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.inkTertiary,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun PixelSwatchHalfRow(
    year: Int,
    month: Int,
    startDay: Int,
    endDayInclusive: Int,
    yearMap: Map<String, PixelDaySummary>,
    selectedPixelDayKey: String?
) {
    val colors = Palette.current
    val swatchShape = RoundedCornerShape(2.8.dp)

    Row(
        horizontalArrangement = Arrangement.spacedBy(3.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        var rendered = 0
        if (startDay <= endDayInclusive) {
            for (day in startDay..endDayInclusive) {
                val key = DateKeys.format(year, month, day)
                val summary = yearMap[key]
                val isSelected = selectedPixelDayKey == key && summary != null
                val fill = if (summary != null) {
                    colors.byTokenName(MoodCatalog.colorName(summary.moodStickerId))
                } else {
                    colors.elevated
                }
                val borderColor = when {
                    isSelected -> colors.ink
                    summary != null -> colors.stitchLine.copy(alpha = 0.58f)
                    else -> colors.stitchLine.copy(alpha = 0.24f)
                }
                val borderWidth = if (isSelected) 1.3.dp else 0.5.dp

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(9.dp)
                        .clip(swatchShape)
                        .background(fill)
                        .border(borderWidth, borderColor, swatchShape)
                )
                rendered += 1
            }
        }
        val blanks = 16 - rendered
        for (i in 0 until blanks) {
            Spacer(
                modifier = Modifier
                    .weight(1f)
                    .height(9.dp)
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MonthPixelDayPickerSheet(
    yearMonth: YearMonth,
    language: String,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>,
    selectedPixelDayKey: String?,
    onSelectDayKey: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = Palette.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false)

    val yearMap = remember(yearMonth.year, recordedEntries, standaloneDrops) {
        buildYearPixelDayMap(yearMonth.year, recordedEntries, standaloneDrops)
    }
    val monthKey = remember(yearMonth) { CalendarDateFormatters.formatMonthKey(yearMonth) }
    val totalDays = yearMonth.lengthOfMonth()
    val leadingBlanks = remember(yearMonth, language) {
        CalendarDateFormatters.leadingBlankDaysInMonth(yearMonth, language)
    }
    val weekdaySymbols = remember(language) {
        CalendarDateFormatters.orderedWeekdaySymbols(language)
    }

    val activePreview = remember(selectedPixelDayKey, monthKey, totalDays, yearMap) {
        val currentMatch = selectedPixelDayKey
            ?.takeIf { it.startsWith(monthKey) }
            ?.let { yearMap[it] }
        if (currentMatch != null) {
            currentMatch
        } else {
            (1..totalDays).firstNotNullOfOrNull { d ->
                yearMap[DateKeys.format(yearMonth.year, yearMonth.monthValue, d)]
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas,
        contentColor = colors.ink
    ) {
        MonthPixelPickerSheetBody(
            yearMonth = yearMonth,
            language = language,
            leadingBlanks = leadingBlanks,
            totalDays = totalDays,
            weekdaySymbols = weekdaySymbols,
            yearMap = yearMap,
            activePreview = activePreview,
            onSelectDayKey = onSelectDayKey,
            onDismiss = onDismiss
        )
    }
}

@Composable
private fun MonthPixelPickerSheetBody(
    yearMonth: YearMonth,
    language: String,
    leadingBlanks: Int,
    totalDays: Int,
    weekdaySymbols: List<String>,
    yearMap: Map<String, PixelDaySummary>,
    activePreview: PixelDaySummary?,
    onSelectDayKey: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 8.dp)
            .padding(bottom = 20.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(
                text = L10n.text("common.close", language),
                style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary,
                modifier = Modifier
                    .clip(CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onDismiss()
                    }
                    .padding(horizontal = 8.dp, vertical = 8.dp)
            )
            Text(
                text = CalendarDateFormatters.formatMonthYearTitle(yearMonth, language),
                style = PeelTypography.sectionTitle,
                color = colors.ink,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f)
            )
            Spacer(modifier = Modifier.size(48.dp))
        }

        Text(
            text = L10n.text("report.pixels.monthSheetHint", language),
            style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.Medium),
            color = colors.inkSecondary
        )

        DeckledPaperCard(
            seed = 71,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(top = 16.dp, bottom = 14.dp, start = 12.dp, end = 12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                WeekdayRowSimple(weekdaySymbols = weekdaySymbols)

                MonthPixelCalendarGrid(
                    yearMonth = yearMonth,
                    leadingBlanks = leadingBlanks,
                    totalDays = totalDays,
                    language = language,
                    yearMap = yearMap,
                    selectedDayKey = activePreview?.dateKey,
                    onSelectDayKey = onSelectDayKey
                )
            }
        }

        if (activePreview != null) {
            PixelDayPreviewCard(summary = activePreview, language = language)
        } else {
            Text(
                text = L10n.text("cal.empty", language),
                style = PeelTypography.body(sizeSp = 14f),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 8.dp)
            )
        }
    }
}

@Composable
private fun WeekdayRowSimple(weekdaySymbols: List<String>) {
    val colors = Palette.current
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        for (symbol in weekdaySymbols) {
            Text(
                text = symbol,
                style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun MonthPixelCalendarGrid(
    yearMonth: YearMonth,
    leadingBlanks: Int,
    totalDays: Int,
    language: String,
    yearMap: Map<String, PixelDaySummary>,
    selectedDayKey: String?,
    onSelectDayKey: (String) -> Unit
) {
    val totalCells = leadingBlanks + totalDays
    val rowCount = (totalCells + 6) / 7

    Column(
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        for (row in 0 until rowCount) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                for (col in 0 until 7) {
                    val day = row * 7 + col - leadingBlanks + 1
                    MonthPixelDayCell(
                        yearMonth = yearMonth,
                        day = day,
                        totalDays = totalDays,
                        language = language,
                        yearMap = yearMap,
                        selectedDayKey = selectedDayKey,
                        onSelectDayKey = onSelectDayKey,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
        }
    }
}

@Composable
private fun MonthPixelDayCell(
    yearMonth: YearMonth,
    day: Int,
    totalDays: Int,
    language: String,
    yearMap: Map<String, PixelDaySummary>,
    selectedDayKey: String?,
    onSelectDayKey: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    if (day !in 1..totalDays) {
        Spacer(modifier = modifier.defaultMinSize(minHeight = 48.dp))
        return
    }
    val context = LocalContext.current
    val colors = Palette.current
    val tileShape = RoundedCornerShape(10.dp)
    val key = DateKeys.format(yearMonth.year, yearMonth.monthValue, day)
    val summary = yearMap[key]

    if (summary == null) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = modifier
                .defaultMinSize(minHeight = 48.dp)
                .clip(tileShape)
                .background(colors.elevated.copy(alpha = 0.65f))
                .border(0.6.dp, colors.stitchLine.copy(alpha = 0.3f), tileShape)
        ) {
            Text(
                text = day.toString(),
                style = PeelTypography.caption(sizeSp = 11f, weight = FontWeight.Medium)
                    .copy(fontFeatureSettings = "tnum"),
                color = colors.inkTertiary
            )
        }
        return
    }

    val isSelected = selectedDayKey == key
    val fill = colors.byTokenName(MoodCatalog.colorName(summary.moodStickerId))
    val moodName = L10n.text(MoodCatalog.titleKey(summary.moodStickerId), language)

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
        modifier = modifier
            .defaultMinSize(minHeight = 48.dp)
            .clip(tileShape)
            .background(fill)
            .border(
                width = if (isSelected) 1.8.dp else 0.8.dp,
                color = if (isSelected) colors.ink else colors.stitchLine.copy(alpha = 0.65f),
                shape = tileShape
            )
            .clickable {
                PeelHaptics.selection(context)
                onSelectDayKey(key)
            }
            .semantics {
                role = Role.Button
                contentDescription = "$key · $moodName"
            }
            .padding(vertical = 4.dp)
    ) {
        Text(
            text = day.toString(),
            style = PeelTypography.caption(sizeSp = 10.5f, weight = FontWeight.Bold)
                .copy(fontFeatureSettings = "tnum"),
            color = colors.ink
        )
        StickerArtwork(assetKey = summary.moodStickerId, size = 24.dp)
    }
}

@Composable
private fun PixelDayPreviewCard(
    summary: PixelDaySummary,
    language: String
) {
    val colors = Palette.current
    val entry = summary.entry

    DeckledPaperCard(
        seed = 73,
        containerColor = colors.butterSoft.copy(alpha = 0.68f),
        contentPadding = PaddingValues(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        if (entry != null) {
            val preview = entry.displayPreviewText
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StickerArtwork(assetKey = entry.moodStickerId, size = 44.dp)

                Column(
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = entry.entryDateKey,
                            style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.SemiBold)
                                .copy(fontFeatureSettings = "tnum"),
                            color = colors.inkSecondary
                        )
                        Text(text = "·", color = colors.inkTertiary)
                        Text(
                            text = L10n.text(MoodCatalog.titleKey(entry.moodStickerId), language),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary
                        )
                    }
                    Text(
                        text = entry.title.ifBlank { L10n.text("editor.untitled", language) },
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (preview.isNotBlank()) {
                        Text(
                            text = preview,
                            style = PeelTypography.body(sizeSp = 13f),
                            color = colors.inkSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        } else {
            val uniqueMoodNames = remember(summary.standaloneDrops, language) {
                summary.standaloneDrops
                    .map { it.stickerId }
                    .distinct()
                    .joinToString(" · ") { L10n.text(MoodCatalog.titleKey(it), language) }
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StickerArtwork(assetKey = summary.moodStickerId, size = 44.dp)

                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = summary.dateKey,
                            style = PeelTypography.caption(sizeSp = 12f, weight = FontWeight.SemiBold)
                                .copy(fontFeatureSettings = "tnum"),
                            color = colors.inkSecondary
                        )
                        Text(text = "·", color = colors.inkTertiary)
                        Text(
                            text = L10n.text("cal.daySheet.moodDrops", language),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.inkSecondary
                        )
                    }
                    Text(
                        text = uniqueMoodNames,
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}

private fun computeLongestMonthStreak(
    monthKey: String,
    monthEntries: List<JournalEntryEntity>,
    standaloneMonthDrops: List<StickerJarRecordEntity>
): Int {
    val daySet = monthEntries.map { it.entryDateKey }.toMutableSet()
    for (drop in standaloneMonthDrops) {
        if (drop.dayKey.startsWith(monthKey)) {
            daySet += drop.dayKey
        }
    }
    val sortedDays = daySet.sorted()
    if (sortedDays.isEmpty()) return 0
    var best = 1
    var current = 1
    for (i in 1 until sortedDays.size) {
        if (DateKeys.addingDays(sortedDays[i - 1], 1) == sortedDays[i]) {
            current += 1
            best = max(best, current)
        } else {
            current = 1
        }
    }
    return best
}

private fun computeTopStickers(monthEntries: List<JournalEntryEntity>): List<TopStickerCount> {
    val counts = HashMap<String, Int>()
    val urls = HashMap<String, String>()
    for (entry in monthEntries) {
        for (item in entry.canvasDocument().items) {
            val sid = item.stickerId
            if (item.type == "sticker" && item.isPreviewLocked != true && !sid.isNullOrBlank()) {
                counts[sid] = (counts[sid] ?: 0) + 1
                if (!item.stickerImageURL.isNullOrBlank() && !urls.containsKey(sid)) {
                    urls[sid] = item.stickerImageURL.orEmpty()
                }
            }
        }
    }
    return counts.entries
        .sortedByDescending { it.value }
        .take(6)
        .map { (id, tally) ->
            TopStickerCount(
                stickerId = id,
                remoteUrl = urls[id],
                count = tally
            )
        }
}

private fun buildYearPixelDayMap(
    year: Int,
    recordedEntries: List<JournalEntryEntity>,
    standaloneDrops: List<StickerJarRecordEntity>
): Map<String, PixelDaySummary> {
    val yearPrefix = String.format(Locale.US, "%04d-", year)
    val latestEntryByDay = HashMap<String, JournalEntryEntity>()
    for (entry in recordedEntries) {
        if (entry.entryDateKey.startsWith(yearPrefix)) {
            val prev = latestEntryByDay[entry.entryDateKey]
            if (prev == null || entry.updatedAtEpochMillis >= prev.updatedAtEpochMillis) {
                latestEntryByDay[entry.entryDateKey] = entry
            }
        }
    }

    val dropsByDay = standaloneDrops
        .filter { it.dayKey.startsWith(yearPrefix) }
        .groupBy { it.dayKey }
        .mapValues { (_, list) -> list.sortedByDescending { it.createdAtEpochMillis } }

    val allDayKeys = latestEntryByDay.keys + dropsByDay.keys
    val result = HashMap<String, PixelDaySummary>(allDayKeys.size)

    for (dayKey in allDayKeys) {
        val entry = latestEntryByDay[dayKey]
        val drops = dropsByDay[dayKey].orEmpty()
        val latestDrop = drops.firstOrNull()
        val resolvedMood = when {
            entry != null && latestDrop != null -> {
                if (latestDrop.createdAtEpochMillis > entry.updatedAtEpochMillis) {
                    latestDrop.stickerId
                } else {
                    entry.moodStickerId
                }
            }
            entry != null -> entry.moodStickerId
            latestDrop != null -> latestDrop.stickerId
            else -> null
        }
        if (resolvedMood != null) {
            result[dayKey] = PixelDaySummary(
                dateKey = dayKey,
                moodStickerId = resolvedMood,
                entry = entry,
                standaloneDrops = drops
            )
        }
    }
    return result
}

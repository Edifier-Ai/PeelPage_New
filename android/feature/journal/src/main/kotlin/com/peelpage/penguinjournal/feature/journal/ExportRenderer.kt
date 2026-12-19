package com.peelpage.penguinjournal.feature.journal

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.ForegroundColorSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import androidx.compose.ui.graphics.toArgb
import coil3.SingletonImageLoader
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.request.allowHardware
import coil3.toBitmap
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.theme.LightPeelColors
import com.peelpage.penguinjournal.core.domain.canvas.CanvasItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal object ExportRenderer {
    private const val EXPORT_PAGE_WIDTH_PT = 390f
    private const val MAX_TILE_HEIGHT_PT = 1200f
    private const val MAX_COMPOSITE_PIXEL_HEIGHT = 32768f
    private const val A4_WIDTH_PT = 595
    private const val A4_HEIGHT_PT = 842
    private const val A4_MARGIN_PT = 36f

    fun entryContainsLockedPreviewStickers(
        entry: JournalEntryEntity,
        appState: PeelAppState
    ): Boolean {
        val owned = JournalOwnershipResolver.allOwnedStickerKeys(appState)
        val doc = entry.canvasDocument().clearingLocks(owned)
        return doc.lockedItemIDs.isNotEmpty()
    }

    suspend fun exportPagePng(
        context: Context,
        entry: JournalEntryEntity,
        attachments: List<JournalAttachmentEntity>,
        lang: String
    ): File? = withContext(Dispatchers.Default) {
        val prepared = preparePageSpec(context, entry, attachments, lang)
        val totalHeightPt = prepared.totalHeightPt
        if (totalHeightPt <= 0f) return@withContext null

        val rawScale = floor((MAX_COMPOSITE_PIXEL_HEIGHT / totalHeightPt) * 2f) / 2f
        val effectiveScale = min(3.0f, max(1.5f, rawScale))

        val fullBitmap = if (totalHeightPt <= MAX_TILE_HEIGHT_PT) {
            renderSliceBitmap(
                context = context,
                spec = prepared,
                yOffsetPt = 0f,
                sliceHeightPt = totalHeightPt,
                scale = effectiveScale
            )
        } else {
            val outW = (EXPORT_PAGE_WIDTH_PT * effectiveScale).roundToInt().coerceAtLeast(1)
            val outH = (totalHeightPt * effectiveScale).roundToInt().coerceAtLeast(1)
            val stitched = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
            val stitchCanvas = Canvas(stitched)
            stitchCanvas.drawColor(paperBaseArgb(entry.paperThemeId))

            var yOffsetPt = 0f
            while (yOffsetPt < totalHeightPt) {
                val sliceH = min(MAX_TILE_HEIGHT_PT, totalHeightPt - yOffsetPt)
                val tile = renderSliceBitmap(
                    context = context,
                    spec = prepared,
                    yOffsetPt = yOffsetPt,
                    sliceHeightPt = sliceH,
                    scale = effectiveScale
                )
                val dstTop = (yOffsetPt * effectiveScale).roundToInt()
                stitchCanvas.drawBitmap(tile, 0f, dstTop.toFloat(), null)
                tile.recycle()
                yOffsetPt += sliceH
            }
            stitched
        }

        val safeDate = entry.entryDateKey.ifBlank { "page" }
        val file = JournalShareHelper.writeBitmapPng(context, fullBitmap, "PeelPage-$safeDate")
        fullBitmap.recycle()
        file
    }

    suspend fun exportNotebookPdf(
        context: Context,
        entries: List<JournalEntryEntity>,
        attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
        title: String,
        lang: String
    ): File? = withContext(Dispatchers.Default) {
        val sorted = entries.sortedWith(
            compareBy<JournalEntryEntity> { it.entryDateKey }.thenBy { it.createdAtEpochMillis }
        )
        if (sorted.isEmpty()) return@withContext null

        val contentW = A4_WIDTH_PT - A4_MARGIN_PT * 2f
        val contentH = A4_HEIGHT_PT - A4_MARGIN_PT * 2f
        val scaleToPdf = contentW / EXPORT_PAGE_WIDTH_PT
        val a4SourceSliceHeightPt = floor(contentH / scaleToPdf)

        val pdfDocument = PdfDocument()
        var pageNumber = 1
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val bitmapPaint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)

        val exportSucceeded = runCatching {
            for (entry in sorted) {
                val spec = preparePageSpec(
                    context = context,
                    entry = entry,
                    attachments = attachmentsByEntry[entry.id].orEmpty(),
                    lang = lang
                )
                if (spec.totalHeightPt <= 0f) continue
                val baseColor = paperBaseArgb(entry.paperThemeId)

                var yOffsetPt = 0f
                while (yOffsetPt < spec.totalHeightPt) {
                    val sliceH = min(a4SourceSliceHeightPt, spec.totalHeightPt - yOffsetPt)
                    val sliceBmp = renderSliceBitmap(
                        context = context,
                        spec = spec,
                        yOffsetPt = yOffsetPt,
                        sliceHeightPt = sliceH,
                        scale = 2.0f
                    )

                    val pageInfo = PdfDocument.PageInfo.Builder(A4_WIDTH_PT, A4_HEIGHT_PT, pageNumber).create()
                    pageNumber += 1
                    val page = pdfDocument.startPage(pageInfo)
                    fillPaint.color = baseColor
                    page.canvas.drawRect(0f, 0f, A4_WIDTH_PT.toFloat(), A4_HEIGHT_PT.toFloat(), fillPaint)

                    val drawH = min(contentH, ceil(sliceH * scaleToPdf))
                    val dstRect = RectF(
                        A4_MARGIN_PT,
                        A4_MARGIN_PT,
                        A4_MARGIN_PT + contentW,
                        A4_MARGIN_PT + drawH
                    )
                    page.canvas.drawBitmap(sliceBmp, null, dstRect, bitmapPaint)
                    pdfDocument.finishPage(page)
                    sliceBmp.recycle()

                    yOffsetPt += sliceH
                }
            }

            val cleanTitle = title.replace(Regex("[^A-Za-z0-9_-]"), "-").ifBlank { "Notebook" }
            val suffix = UUID.randomUUID().toString().take(6)
            val pdfFile = File(JournalShareHelper.exportDirectory(context), "PeelPage-$cleanTitle-$suffix.pdf")
            FileOutputStream(pdfFile).use { out -> pdfDocument.writeTo(out) }
            pdfFile
        }.getOrNull()

        pdfDocument.close()
        exportSucceeded
    }

    private data class PreparedPageSpec(
        val entry: JournalEntryEntity,
        val lang: String,
        val dateText: String,
        val titleLayout: StaticLayout?,
        val bodyLayout: StaticLayout?,
        val headerHeightPt: Float,
        val totalHeightPt: Float,
        val items: List<CanvasItem>,
        val attachmentsMap: Map<String, JournalAttachmentEntity>,
        val remoteStickerBitmaps: Map<String, Bitmap>
    )

    private suspend fun preparePageSpec(
        context: Context,
        entry: JournalEntryEntity,
        attachments: List<JournalAttachmentEntity>,
        lang: String
    ): PreparedPageSpec {
        val patrick = loadBundledTypeface(context, "fonts/PatrickHand-Regular.ttf")
        val gaegu = loadBundledTypeface(context, "fonts/Gaegu-Bold.ttf")

        val dateText = JournalDateFormatter.editorHeaderDate(entry.entryDateKey, lang)
        val titleTrimmed = entry.title.trim()
        val titleLayout = if (titleTrimmed.isNotEmpty()) {
            val titleIsCjk = shouldUseCjkTypeface(lang, titleTrimmed)
            val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = LightPeelColors.ink.toArgb()
                textSize = 20f
                typeface = if (titleIsCjk) Typeface.DEFAULT_BOLD else patrick
            }
            StaticLayout.Builder
                .obtain(titleTrimmed, 0, titleTrimmed.length, titlePaint, 286)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setIncludePad(false)
                .build()
        } else {
            null
        }

        val headerTextH = 18f + (if (titleLayout != null) titleLayout.height + 4f else 0f)
        val headerHeightPt = 18f + max(44f, headerTextH) + 12f

        val rawBody = entry.bodyText.ifBlank { entry.plainTextPreview }
        val (cleanBody, cleanSpans) = EditorRichTextHelper.upgradeLegacyChecklists(rawBody, entry.bodySpans)
        val bodyLayout = if (cleanBody.isNotBlank()) {
            val bodyIsCjk = shouldUseCjkTypeface(lang, cleanBody)
            val bodyTypeface = resolveJournalTypeface(entry.fontID, bodyIsCjk, patrick, gaegu)
            val bodyPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = LightPeelColors.ink.toArgb()
                textSize = entry.fontSize.toFloat().coerceIn(12f, 28f)
                typeface = bodyTypeface
            }
            val spannable = buildExportBodySpannable(cleanBody, cleanSpans)
            StaticLayout.Builder
                .obtain(spannable, 0, spannable.length, bodyPaint, (EXPORT_PAGE_WIDTH_PT - 58f).toInt())
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setLineSpacing(entry.lineSpacing.toFloat().coerceAtLeast(4f), 1f)
                .setIncludePad(false)
                .build()
        } else {
            null
        }

        val composerW = EXPORT_PAGE_WIDTH_PT - 20f
        val refPageH = composerW * 1.38f
        val items = entry.canvasDocument().removingLockedItems().items.sortedBy { it.zIndex }
        val remoteStickerBitmaps = prefetchRemoteStickerBitmaps(context, items)
        val lowestCollage = estimateLowestCollageBottomDp(
            items = items,
            composerWidthVal = composerW,
            refPageHeightVal = refPageH,
            defaultFontSize = entry.fontSize,
            scaleRatio = 1f
        )
        val textBottom = if (bodyLayout != null) 10f + bodyLayout.height + 34f else 24f
        val stageHeightPt = max(refPageH * 0.88f, max(textBottom, lowestCollage))
        val totalHeightPt = ceil(max(EXPORT_PAGE_WIDTH_PT * 1.28f, headerHeightPt + stageHeightPt))

        return PreparedPageSpec(
            entry = entry,
            lang = lang,
            dateText = dateText,
            titleLayout = titleLayout,
            bodyLayout = bodyLayout,
            headerHeightPt = headerHeightPt,
            totalHeightPt = totalHeightPt,
            items = items,
            attachmentsMap = attachments.associateBy { it.id },
            remoteStickerBitmaps = remoteStickerBitmaps
        )
    }

    private suspend fun prefetchRemoteStickerBitmaps(
        context: Context,
        items: List<CanvasItem>
    ): Map<String, Bitmap> {
        val urls = items.mapNotNull { item ->
            item.stickerImageURL?.trim()?.takeIf {
                it.startsWith("http://", ignoreCase = true) ||
                    it.startsWith("https://", ignoreCase = true)
            }
        }.distinct()
        if (urls.isEmpty()) return emptyMap()

        val loaded = LinkedHashMap<String, Bitmap>(urls.size)
        for (url in urls) {
            fetchRemoteStickerBitmap(context, url)?.let { bmp ->
                loaded[url] = bmp
            }
        }
        return loaded
    }

    private suspend fun fetchRemoteStickerBitmap(context: Context, url: String): Bitmap? =
        withContext(Dispatchers.IO) {
            runCatching {
                val request = ImageRequest.Builder(context)
                    .data(url)
                    .allowHardware(false)
                    .build()
                val result = SingletonImageLoader.get(context).execute(request)
                val image = (result as? SuccessResult)?.image ?: return@runCatching null
                val raw = image.toBitmap()
                if (raw.config == Bitmap.Config.HARDWARE) {
                    raw.copy(Bitmap.Config.ARGB_8888, false)
                } else {
                    raw
                }
            }.getOrNull()
        }

    internal fun shouldUseCjkTypeface(lang: String, text: String): Boolean {
        val lower = lang.trim().lowercase()
        if (lower.startsWith("zh") || lower.startsWith("ja") || lower.startsWith("ko")) {
            return true
        }
        return containsCjkCharacters(text)
    }

    internal fun containsCjkCharacters(text: String): Boolean {
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            val script = Character.UnicodeScript.of(cp)
            if (script == Character.UnicodeScript.HAN ||
                script == Character.UnicodeScript.HIRAGANA ||
                script == Character.UnicodeScript.KATAKANA ||
                script == Character.UnicodeScript.HANGUL
            ) {
                return true
            }
            i += Character.charCount(cp)
        }
        return false
    }

    private fun buildExportBodySpannable(
        text: String,
        spans: List<com.peelpage.penguinjournal.core.data.db.RichTextSpanMark>
    ): SpannableStringBuilder {
        val sb = SpannableStringBuilder(text)
        for (mark in spans) {
            val s = mark.start.coerceIn(0, sb.length)
            val e = mark.end.coerceIn(0, sb.length)
            if (e <= s) continue
            val styleInt = when {
                mark.bold && mark.italic -> Typeface.BOLD_ITALIC
                mark.bold -> Typeface.BOLD
                mark.italic -> Typeface.ITALIC
                else -> Typeface.NORMAL
            }
            if (styleInt != Typeface.NORMAL) {
                sb.setSpan(StyleSpan(styleInt), s, e, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
        var lineStart = 0
        while (lineStart < text.length) {
            val nl = text.indexOf('\n', lineStart)
            val lineEnd = if (nl == -1) text.length else nl
            if (text.startsWith(EditorRichTextHelper.CHECKED_PREFIX, lineStart)) {
                sb.setSpan(
                    ForegroundColorSpan(LightPeelColors.waxSage.toArgb()),
                    lineStart,
                    min(lineEnd, lineStart + 1),
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                )
                val contentStart = min(lineEnd, lineStart + 2)
                if (lineEnd > contentStart) {
                    sb.setSpan(StrikethroughSpan(), contentStart, lineEnd, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    sb.setSpan(
                        ForegroundColorSpan(LightPeelColors.inkSecondary.toArgb()),
                        contentStart,
                        lineEnd,
                        Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    )
                }
            }
            if (nl == -1) break
            lineStart = nl + 1
        }
        return sb
    }

    private fun renderSliceBitmap(
        context: Context,
        spec: PreparedPageSpec,
        yOffsetPt: Float,
        sliceHeightPt: Float,
        scale: Float
    ): Bitmap {
        val wPx = (EXPORT_PAGE_WIDTH_PT * scale).roundToInt().coerceAtLeast(1)
        val hPx = (sliceHeightPt * scale).roundToInt().coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(wPx, hPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.save()
        canvas.scale(scale, scale)
        canvas.translate(0f, -yOffsetPt)

        drawPaperTheme(context, canvas, spec.entry.paperThemeId, EXPORT_PAGE_WIDTH_PT, spec.totalHeightPt)
        drawPageHeader(context, canvas, spec)
        drawPageStage(context, canvas, spec)

        canvas.restore()
        return bmp
    }

    private fun drawPaperTheme(
        context: Context,
        canvas: Canvas,
        themeId: String,
        w: Float,
        h: Float
    ) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        paint.color = paperBaseArgb(themeId)
        canvas.drawRect(0f, 0f, w, h, paint)

        val artKey = paperArtKey(themeId)
        val artBmp = artKey?.let { AssetBitmapCache.loadAndroidBitmap(context, it) }
        if (artBmp != null && !artBmp.isRecycled) {
            paint.alpha = 245
            val fullPageH = w * (4f / 3f)
            if (h <= fullPageH * 1.08f) {
                canvas.drawBitmap(artBmp, null, RectF(0f, 0f, w, h), paint)
            } else {
                val topSrcH = (artBmp.height * 0.28f).roundToInt()
                val midSrcH = (artBmp.height * 0.44f).roundToInt()
                val topDstH = fullPageH * 0.28f
                val botDstH = fullPageH * 0.28f
                val midTileH = max(32f, fullPageH * 0.44f)

                canvas.drawBitmap(
                    artBmp,
                    Rect(0, 0, artBmp.width, topSrcH),
                    RectF(0f, 0f, w, topDstH),
                    paint
                )
                var curY = topDstH
                val midEnd = h - botDstH
                while (curY < midEnd) {
                    val slice = min(midTileH, midEnd - curY)
                    val ratio = slice / midTileH
                    val srcSlice = max(1, (midSrcH * ratio).roundToInt())
                    canvas.drawBitmap(
                        artBmp,
                        Rect(0, topSrcH, artBmp.width, topSrcH + srcSlice),
                        RectF(0f, curY, w, curY + slice),
                        paint
                    )
                    curY += slice
                }
                canvas.drawBitmap(
                    artBmp,
                    Rect(0, topSrcH + midSrcH, artBmp.width, artBmp.height),
                    RectF(0f, max(0f, h - botDstH), w, h),
                    paint
                )
            }
            paint.alpha = 255
        }

        drawPaperLines(canvas, themeId, w, h)
    }

    private fun drawPaperLines(canvas: Canvas, themeId: String, w: Float, h: Float) {
        val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = when (themeId) {
                "paper_sage_grid", "paper_botanical_herb", "paper_matcha_washi" ->
                    LightPeelColors.waxSage.copy(alpha = 0.26f).toArgb()
                "paper_polar_dots", "paper_glacier_lined" ->
                    LightPeelColors.polar.copy(alpha = 0.18f).toArgb()
                "paper_blush_floral" ->
                    LightPeelColors.coral.copy(alpha = 0.22f).toArgb()
                "paper_lavender_dream" ->
                    LightPeelColors.lavender.copy(alpha = 0.22f).toArgb()
                "paper_kraft" ->
                    LightPeelColors.woodWalnut.copy(alpha = 0.18f).toArgb()
                else ->
                    LightPeelColors.stitchLine.copy(alpha = 0.38f).toArgb()
            }
            strokeWidth = 0.65f
        }

        when (themeId) {
            "paper_sage_grid", "paper_botanical_herb", "paper_matcha_washi" -> {
                val step = if (themeId == "paper_sage_grid") 28f else 26f
                var x = step
                while (x < w) {
                    canvas.drawLine(x, 0f, x, h, linePaint)
                    x += step
                }
                var y = step
                while (y < h) {
                    canvas.drawLine(0f, y, w, y, linePaint)
                    y += step
                }
            }
            "paper_kraft", "paper_oat_ruled", "paper_glacier_lined", "paper_lavender_dream", "paper_airmail_vintage" -> {
                val step = 28f
                val inset = if (themeId == "paper_airmail_vintage") 22f else 0f
                var y = step * 1.5f
                while (y < h) {
                    canvas.drawLine(inset, y, w - inset, y, linePaint)
                    y += step
                }
            }
            "paper_music_manuscript" -> {
                var groupY = 36f
                while (groupY + 22f < h) {
                    for (line in 0..4) {
                        val ly = groupY + line * 5.5f
                        canvas.drawLine(14f, ly, w - 14f, ly, linePaint)
                    }
                    groupY += 52f
                }
            }
            else -> {
                val step = if (themeId == "paper_honey_gingham") 24f else 22f
                linePaint.style = Paint.Style.FILL
                var y = step
                while (y < h) {
                    var x = step
                    while (x < w) {
                        canvas.drawCircle(x, y, 1.2f, linePaint)
                        x += step
                    }
                    y += step
                }
            }
        }
    }

    private fun drawPageHeader(context: Context, canvas: Canvas, spec: PreparedPageSpec) {
        val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val moodBmp = AssetBitmapCache.loadAndroidBitmap(context, spec.entry.moodStickerId)
        if (moodBmp != null && !moodBmp.isRecycled) {
            canvas.drawBitmap(moodBmp, null, RectF(20f, 18f, 64f, 62f), bmpPaint)
        }

        val datePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = LightPeelColors.inkSecondary.toArgb()
            textSize = 12.5f
            typeface = Typeface.DEFAULT_BOLD
        }
        canvas.drawText(spec.dateText, 74f, 33f, datePaint)

        if (spec.titleLayout != null) {
            canvas.save()
            canvas.translate(74f, 39f)
            spec.titleLayout.draw(canvas)
            canvas.restore()
        }

        val divPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = LightPeelColors.stitchLine.copy(alpha = 0.42f).toArgb()
            strokeWidth = 0.8f
        }
        canvas.drawLine(20f, spec.headerHeightPt - 1f, EXPORT_PAGE_WIDTH_PT - 20f, spec.headerHeightPt - 1f, divPaint)
    }

    private fun drawPageStage(context: Context, canvas: Canvas, spec: PreparedPageSpec) {
        canvas.save()
        canvas.translate(0f, spec.headerHeightPt)

        if (spec.bodyLayout != null) {
            canvas.save()
            canvas.translate(29f, 10f)
            spec.bodyLayout.draw(canvas)
            canvas.restore()
        }

        val composerW = EXPORT_PAGE_WIDTH_PT - 20f
        val refPageH = composerW * 1.38f
        val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

        for (item in spec.items) {
            val itemW = max(36f, composerW * item.widthRatio.toFloat())
            val itemH = estimateRenderedItemHeightVal(item, itemW, spec.entry.fontSize, 1f)
            val cx = 10f + composerW * item.x.toFloat()
            val cy = refPageH * item.y.toFloat()

            canvas.save()
            canvas.translate(cx, cy)
            canvas.rotate(item.rotationDeg.toFloat())

            val attachment = item.attachmentId?.let { spec.attachmentsMap[it] }
            when {
                attachment != null || item.type == "polaroid_photo" ->
                    drawPolaroidOnCanvas(context, canvas, item, attachment, itemW, bmpPaint)
                item.isFreeTextPiece() ->
                    drawFreeTextOnCanvas(
                        context = context,
                        canvas = canvas,
                        item = item,
                        defaultFontId = spec.entry.fontID,
                        defaultFontSize = spec.entry.fontSize,
                        lang = spec.lang,
                        widthPt = itemW,
                        heightPt = itemH
                    )
                item.type == "washi_tape" || item.stickerId?.startsWith("tape_") == true ->
                    drawTapeOnCanvas(canvas, item, itemW, max(16f, itemW * 0.28f))
                else -> {
                    val customUri = item.stickerImageURL?.takeIf { it.startsWith("local-custom://") }
                    val key = customUri ?: item.stickerId.orEmpty()
                    val remoteUrl = item.stickerImageURL?.trim()?.takeIf {
                        it.startsWith("http://", ignoreCase = true) ||
                            it.startsWith("https://", ignoreCase = true)
                    }
                    val stickerBmp = AssetBitmapCache.loadAndroidBitmap(context, key)
                        ?: remoteUrl?.let { spec.remoteStickerBitmaps[it] }
                    if (stickerBmp != null && !stickerBmp.isRecycled) {
                        val half = itemW * 0.5f
                        canvas.drawBitmap(stickerBmp, null, RectF(-half, -half, half, half), bmpPaint)
                    }
                }
            }
            canvas.restore()
        }

        canvas.restore()
    }

    private fun drawPolaroidOnCanvas(
        context: Context,
        canvas: Canvas,
        item: CanvasItem,
        attachment: JournalAttachmentEntity?,
        widthPt: Float,
        bmpPaint: Paint
    ) {
        val heightPt = widthPt * 1.18f
        val halfW = widthPt * 0.5f
        val halfH = heightPt * 0.5f
        val rect = RectF(-halfW, -halfH, halfW, halfH)
        val styleId = item.frameStyleId?.trim().orEmpty()

        val (bgArgb, borderArgb, captionArgb) = when (styleId) {
            "frame_kraft_stamp" -> Triple(0xFFE4CFAF.toInt(), 0x8A7A5C3E.toInt(), 0xFF3E2F23.toInt())
            "frame_sage_botanical" -> Triple(0xFFF4F7EF.toInt(), 0x8A70886B.toInt(), 0xFF2F3D2E.toInt())
            "frame_starry_polaroid" -> Triple(0xFF283044.toInt(), 0x99C7B7E8.toInt(), 0xFFF5F1E8.toInt())
            "frame_lace_doily" -> Triple(0xFFFFFCF8.toInt(), 0x80C8B5A6.toInt(), 0xFF473A34.toInt())
            else -> Triple(0xFFFDFAF6.toInt(), 0x7AB8A38A, 0xFF3D332E.toInt())
        }

        val frameFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bgArgb }
        val frameStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = borderArgb
            style = Paint.Style.STROKE
            strokeWidth = 0.8f
        }
        canvas.drawRoundRect(rect, 5f, 5f, frameFill)
        canvas.drawRoundRect(rect, 5f, 5f, frameStroke)

        val chin = max(22f, heightPt * 0.16f)
        val photoRect = RectF(-halfW + 9f, -halfH + 9f, halfW - 9f, halfH - chin)
        val path = attachment?.let { it.filePath.ifBlank { it.thumbnailPath } }
        val photoBmp = path?.let { AssetBitmapCache.loadAndroidBitmap(context, it) }
        if (photoBmp != null && !photoBmp.isRecycled) {
            drawCenterCropBitmap(canvas, photoBmp, photoRect, bmpPaint)
        }

        val cap = item.caption?.trim().orEmpty()
        if (cap.isNotEmpty()) {
            val capPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = captionArgb
                textSize = 9.5f
                textAlign = Paint.Align.CENTER
            }
            canvas.drawText(cap, 0f, halfH - chin * 0.35f, capPaint)
        }

        val bundledOverlay = styleId.takeIf { it.startsWith("frame_") }
            ?.let { AssetBitmapCache.loadAndroidBitmap(context, it) }
            ?.takeIf { !it.isRecycled }
        if (bundledOverlay != null) {
            canvas.drawBitmap(bundledOverlay, null, rect, bmpPaint)
        }

        if (bundledOverlay == null || styleId.isEmpty() || styleId == "frame_cream_tape") {
            val tapeW = max(52f, widthPt * 0.46f)
            val tapePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = LightPeelColors.waxSage.copy(alpha = 0.68f).toArgb()
            }
            canvas.save()
            canvas.translate(0f, -halfH)
            canvas.rotate(-2.75f)
            canvas.drawRect(-tapeW * 0.5f, -9.5f, tapeW * 0.5f, 9.5f, tapePaint)
            canvas.restore()
        }
    }

    private fun drawCenterCropBitmap(canvas: Canvas, bmp: Bitmap, dst: RectF, paint: Paint) {
        if (bmp.isRecycled || bmp.width <= 0 || bmp.height <= 0) return
        val srcAspect = bmp.width.toFloat() / bmp.height.toFloat()
        val dstAspect = dst.width() / max(1f, dst.height())
        val srcRect = if (srcAspect > dstAspect) {
            val cropW = (bmp.height * dstAspect).roundToInt()
            val left = (bmp.width - cropW) / 2
            Rect(left, 0, left + cropW, bmp.height)
        } else {
            val cropH = (bmp.width / dstAspect).roundToInt()
            val top = (bmp.height - cropH) / 2
            Rect(0, top, bmp.width, top + cropH)
        }
        canvas.drawBitmap(bmp, srcRect, dst, paint)
    }

    private fun drawFreeTextOnCanvas(
        context: Context,
        canvas: Canvas,
        item: CanvasItem,
        defaultFontId: String,
        defaultFontSize: Double,
        lang: String,
        widthPt: Float,
        heightPt: Float
    ) {
        val backdrop = FreeTextBackdropStyle.resolved(item)
        val halfW = widthPt * 0.5f
        val halfH = heightPt * 0.5f
        val rect = RectF(-halfW, -halfH, halfW, halfH)
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 0.9f
        }

        when (backdrop) {
            FreeTextBackdropStyle.PLAIN -> Unit
            FreeTextBackdropStyle.PAPER_CARD -> {
                fillPaint.color = LightPeelColors.paperCream.toArgb()
                strokePaint.color = LightPeelColors.stitchLine.copy(alpha = 0.65f).toArgb()
                strokePaint.pathEffect = DashPathEffect(floatArrayOf(4f, 3f), 0f)
                canvas.drawRoundRect(rect, 10f, 10f, fillPaint)
                canvas.drawRoundRect(rect, 10f, 10f, strokePaint)
            }
            FreeTextBackdropStyle.TAPE_LABEL -> {
                fillPaint.color = LightPeelColors.sageSoft.copy(alpha = 0.88f).toArgb()
                strokePaint.color = LightPeelColors.waxSage.copy(alpha = 0.4f).toArgb()
                canvas.drawRoundRect(rect, 6f, 6f, fillPaint)
                canvas.drawRoundRect(rect, 6f, 6f, strokePaint)
            }
            FreeTextBackdropStyle.STICKY_BUTTER -> {
                fillPaint.color = LightPeelColors.butterSoft.toArgb()
                strokePaint.color = LightPeelColors.stitchLine.copy(alpha = 0.6f).toArgb()
                canvas.drawRoundRect(rect, 8f, 8f, fillPaint)
                canvas.drawRoundRect(rect, 8f, 8f, strokePaint)

                val miniTapePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = LightPeelColors.lavender.copy(alpha = 0.62f).toArgb()
                }
                val tw = min(44f, widthPt * 0.36f)
                canvas.drawRect(-tw * 0.5f, -halfH - 6f, tw * 0.5f, -halfH + 6f, miniTapePaint)
            }
        }

        val text = item.caption?.trim().orEmpty()
        if (text.isEmpty()) return

        val patrick = loadBundledTypeface(context, "fonts/PatrickHand-Regular.ttf")
        val gaegu = loadBundledTypeface(context, "fonts/Gaegu-Bold.ttf")
        val isCjk = shouldUseCjkTypeface(lang, text)
        val baseTf = resolveJournalTypeface(item.fontID ?: defaultFontId, isCjk, patrick, gaegu)
        val styleInt = when {
            item.isBold == true && item.isItalic == true -> Typeface.BOLD_ITALIC
            item.isBold == true -> Typeface.BOLD
            item.isItalic == true -> Typeface.ITALIC
            else -> Typeface.NORMAL
        }
        val inkColor = FreeTextInkToken.resolved(item).resolveColor(LightPeelColors).toArgb()
        val align = when (FreeTextAlignment.resolved(item)) {
            FreeTextAlignment.CENTER -> Layout.Alignment.ALIGN_CENTER
            FreeTextAlignment.TRAILING -> Layout.Alignment.ALIGN_OPPOSITE
            FreeTextAlignment.LEADING -> Layout.Alignment.ALIGN_NORMAL
        }
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = inkColor
            textSize = (item.fontSize ?: defaultFontSize).toFloat().coerceIn(10f, 48f)
            typeface = Typeface.create(baseTf, styleInt)
        }
        val padH = if (backdrop == FreeTextBackdropStyle.PLAIN) 8f else 12f
        val padV = if (backdrop == FreeTextBackdropStyle.STICKY_BUTTER) 12f else 8f
        val textW = max(24, (widthPt - padH * 2f).toInt())
        val layout = StaticLayout.Builder
            .obtain(text, 0, text.length, paint, textW)
            .setAlignment(align)
            .setLineSpacing(4f, 1f)
            .setIncludePad(false)
            .build()
        canvas.save()
        canvas.translate(-halfW + padH, -halfH + padV)
        layout.draw(canvas)
        canvas.restore()
    }

    private fun drawTapeOnCanvas(canvas: Canvas, item: CanvasItem, widthPt: Float, heightPt: Float) {
        val isLav = item.stickerId?.contains("lavender") == true
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isLav) {
                LightPeelColors.lavender.copy(alpha = 0.62f).toArgb()
            } else {
                LightPeelColors.waxSage.copy(alpha = 0.68f).toArgb()
            }
        }
        canvas.drawRoundRect(
            RectF(-widthPt * 0.5f, -heightPt * 0.5f, widthPt * 0.5f, heightPt * 0.5f),
            3f,
            3f,
            paint
        )
    }

    private fun loadBundledTypeface(context: Context, assetPath: String): Typeface =
        runCatching { Typeface.createFromAsset(context.assets, assetPath) }
            .getOrDefault(Typeface.SANS_SERIF)

    private fun resolveJournalTypeface(
        fontId: String?,
        isCjk: Boolean,
        patrick: Typeface,
        gaegu: Typeface
    ): Typeface = when (fontId) {
        "noteworthy" -> if (isCjk) Typeface.SANS_SERIF else gaegu
        "script" -> if (isCjk) Typeface.SERIF else patrick
        "avenir" -> Typeface.SERIF
        else -> Typeface.SANS_SERIF
    }

    fun paperBaseArgb(themeId: String): Int = when (themeId) {
        "paper_kraft" -> 0xFFDBC29E.toInt()
        "paper_oat_ruled" -> 0xFFF8F2E6.toInt()
        "paper_blush_floral" -> 0xFFFDF4F4.toInt()
        "paper_glacier_lined" -> 0xFFF1F7FB.toInt()
        "paper_botanical_herb" -> 0xFFF7F5EC.toInt()
        "paper_lavender_dream" -> 0xFFF7F3FB.toInt()
        "paper_starry_parchment" -> 0xFFFAF3E4.toInt()
        "paper_honey_gingham" -> 0xFFFEFBF1.toInt()
        "paper_airmail_vintage" -> 0xFFFAF5EA.toInt()
        "paper_music_manuscript" -> 0xFFFAF7F0.toInt()
        "paper_matcha_washi" -> 0xFFF2F6EE.toInt()
        else -> 0xFFFAF5EA.toInt()
    }

    private fun paperArtKey(themeId: String): String? = when (themeId) {
        "paper_oat_ruled" -> "paper_art_oat_ruled"
        "paper_blush_floral" -> "paper_art_blush_floral"
        "paper_glacier_lined" -> "paper_art_glacier_lined"
        "paper_botanical_herb" -> "paper_art_botanical_herb"
        "paper_lavender_dream" -> "paper_art_lavender_dream"
        "paper_starry_parchment" -> "paper_art_starry_parchment"
        "paper_honey_gingham" -> "paper_art_honey_gingham"
        "paper_airmail_vintage" -> "paper_art_airmail_vintage"
        "paper_music_manuscript" -> "paper_art_music_manuscript"
        "paper_matcha_washi" -> "paper_art_matcha_washi"
        else -> null
    }
}

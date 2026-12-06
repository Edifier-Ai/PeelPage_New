import PenguinCore
import SwiftData
import SwiftUI
import UIKit

enum MoodCatalog {
    struct MoodOption: Identifiable {
        let id: String
        let labelKey: String
        let colorName: String
    }

    static let all: [MoodOption] = [
        MoodOption(id: "stk_mood_happy", labelKey: "mood.happy", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_cozy", labelKey: "mood.cozy", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_calm", labelKey: "mood.calm", colorName: "glacierSoft"),
        MoodOption(id: "stk_mood_coffee", labelKey: "mood.coffee", colorName: "paperKraft"),
        MoodOption(id: "stk_mood_cocoa", labelKey: "mood.cocoa", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_rainy", labelKey: "mood.rainy", colorName: "glacierSoft"),
        MoodOption(id: "stk_mood_star", labelKey: "mood.star", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_cheer", labelKey: "mood.cheer", colorName: "sageSoft"),
        MoodOption(id: "stk_mood_sleepy", labelKey: "mood.sleepy", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_shy", labelKey: "mood.shy", colorName: "accentCoralSoft"),
        MoodOption(id: "stk_mood_fish", labelKey: "mood.fish", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_writing", labelKey: "mood.writing", colorName: "sageSoft")
    ]

    static func colorName(for moodID: String) -> String {
        all.first { $0.id == moodID }?.colorName ?? "glacierSoft"
    }

    static func labelKey(for moodID: String) -> String {
        all.first { $0.id == moodID }?.labelKey ?? "mood.calm"
    }
}

enum ActivityCatalog {
    struct ActivityOption: Identifiable {
        let id: String
        let icon: String
        let tintName: String

        var stickerName: String { "stk_act_\(id)" }
        var labelKey: String { "journal.act.\(id)" }
    }

    static let all: [ActivityOption] = [
        ActivityOption(id: "coffee", icon: "cup.and.saucer.fill", tintName: "butterSoft"),
        ActivityOption(id: "walk", icon: "figure.walk", tintName: "sageSoft"),
        ActivityOption(id: "reading", icon: "book.fill", tintName: "sageSoft"),
        ActivityOption(id: "work", icon: "laptopcomputer", tintName: "glacierSoft"),
        ActivityOption(id: "exercise", icon: "figure.run", tintName: "accentCoralSoft"),
        ActivityOption(id: "friends", icon: "person.2.fill", tintName: "lavenderSoft"),
        ActivityOption(id: "cooking", icon: "fork.knife", tintName: "butterSoft"),
        ActivityOption(id: "music", icon: "music.note", tintName: "lavenderSoft"),
        ActivityOption(id: "rest", icon: "moon.zzz.fill", tintName: "butterSoft"),
        ActivityOption(id: "movie", icon: "film.fill", tintName: "lavenderSoft")
    ]
}

struct QuickCheckInSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var existingEntry: JournalEntry?
    @State private var selectedMood: String = "stk_mood_happy"
    @State private var selectedActivities: [String] = []
    @State private var quickNote: String = ""

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    moodSectionCard
                    activitySectionCard
                    noteSectionCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Palette.stitchLine.opacity(0.45))
                        .frame(height: 0.8)

                    StitchedPillButton(
                        app.text("journal.checkin.save"),
                        role: .primary,
                        fullWidth: true,
                        trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                    ) {
                        saveCheckIn()
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
                .background {
                    Palette.paperCream.opacity(0.96)
                        .overlay(PaperGrainOverlay(opacity: 0.04, seed: 0x4348_4B50))
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x4348_4B4E))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("journal.checkin.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.cancel")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
        .presentationDetents([.height(540), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if let existingEntry {
                selectedMood = existingEntry.moodStickerId
                selectedActivities = existingEntry.activities
            }
        }
    }

    private var moodSectionCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 22, leading: 16, bottom: 18, trailing: 16),
            seed: 13
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("journal.checkin.moodPrompt"))
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(MoodCatalog.all) { mood in
                        let isSelected = selectedMood == mood.id
                        Button {
                            PeelHaptics.selection(quietMode: quietMode)
                            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                selectedMood = mood.id
                            }
                        } label: {
                            VStack(spacing: 5) {
                                StickerArtwork(
                                    name: mood.id,
                                    label: app.text(mood.labelKey),
                                    tint: Color(mood.colorName)
                                )
                                .frame(width: 48, height: 48)
                                .scaleEffect(isSelected ? 1.07 : 1.0)

                                Text(app.text(mood.labelKey))
                                    .font(PeelTypography.body(size: 12, weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 4)
                            .background(
                                isSelected ? Color(mood.colorName) : Palette.canvas,
                                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.6),
                                        style: isSelected
                                            ? StrokeStyle(lineWidth: 1.8)
                                            : StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [4, 3])
                                    )
                            }
                            .shadow(
                                color: Palette.shadow.opacity(isSelected ? 0.14 : 0.04),
                                radius: isSelected ? 5 : 2,
                                x: 0,
                                y: isSelected ? 2.5 : 1
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .butter, width: 92, height: 20, rotationDegrees: -1.6)
                .offset(y: -8)
        }
        .padding(.top, 6)
    }

    private var activitySectionCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 22, leading: 16, bottom: 18, trailing: 16),
            seed: 29
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("journal.checkin.activityPrompt"))
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)

                FlowLayout(spacing: 9) {
                    ForEach(ActivityCatalog.all) { activity in
                        let isSelected = selectedActivities.contains(activity.id)
                        Button {
                            toggleActivity(activity.id)
                        } label: {
                            HStack(spacing: 7) {
                                StickerArtwork(
                                    name: activity.stickerName,
                                    label: app.text(activity.labelKey),
                                    tint: Color(activity.tintName)
                                )
                                .frame(width: 26, height: 26)
                                .scaleEffect(isSelected ? 1.08 : 1.0)

                                Text(app.text(activity.labelKey))
                                    .font(PeelTypography.body(size: 14, weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                            }
                            .padding(.leading, 9)
                            .padding(.trailing, 13)
                            .frame(minHeight: 44)
                            .background {
                                Capsule()
                                    .fill(isSelected ? Palette.sageSoft : Palette.canvas)
                                    .overlay {
                                        Capsule()
                                            .inset(by: 2.5)
                                            .strokeBorder(
                                                isSelected ? Palette.waxSage.opacity(0.85) : Palette.stitchLine.opacity(0.55),
                                                style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [4, 2.8])
                                            )
                                    }
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                isSelected ? Palette.waxSage : Palette.stitchLine.opacity(0.65),
                                                lineWidth: isSelected ? 1.2 : 0.8
                                            )
                                    }
                                    .shadow(
                                        color: Palette.shadow.opacity(isSelected ? 0.14 : 0.05),
                                        radius: isSelected ? 4 : 2,
                                        x: 0,
                                        y: isSelected ? 2 : 1
                                    )
                            }
                            .scaleEffect(isSelected ? 1.02 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .sageGrid, width: 88, height: 20, rotationDegrees: 1.4)
                .offset(y: -8)
        }
        .padding(.top, 4)
    }

    private var noteSectionCard: some View {
        DeckledPaperCard(
            fill: Palette.surface,
            padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14),
            seed: 41
        ) {
            HStack(alignment: .top, spacing: 10) {
                StickerImageView(asset: .toolFont, size: CGSize(width: 24, height: 24), tiltDegrees: -4)
                    .padding(.top, 4)
                TextField(app.text("editor.placeholder"), text: $quickNote, axis: .vertical)
                    .lineLimit(2...3)
                    .font(PeelTypography.handwrittenNote)
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: 40)
            }
        }
    }

    private func toggleActivity(_ id: String) {
        PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            if let idx = selectedActivities.firstIndex(of: id) {
                selectedActivities.remove(at: idx)
            } else if selectedActivities.count < 3 {
                selectedActivities.append(id)
            } else {
                selectedActivities.removeFirst()
                selectedActivities.append(id)
            }
        }
    }

    private func makeDefaultNoteAttributes(for entry: JournalEntry, fallbackFont: UIFont? = nil) -> [NSAttributedString.Key: Any] {
        let face = JournalTypeface(rawValue: entry.fontID) ?? .rounded
        let resolvedFont: UIFont = {
            if face != .rounded {
                return ComposerView.font(face: face, size: max(12, entry.fontSize))
            }
            if let fallbackFont {
                let cleanDesc = fallbackFont.fontDescriptor.withSymbolicTraits([]) ?? fallbackFont.fontDescriptor
                return UIFont(descriptor: cleanDesc, size: fallbackFont.pointSize)
            }
            return ComposerView.font(face: .rounded, size: max(12, entry.fontSize))
        }()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = CGFloat(max(4, entry.lineSpacing))
        paragraph.paragraphSpacing = 12
        return [
            .font: resolvedFont,
            .paragraphStyle: paragraph
        ]
    }

    private func archiveCleanRTF(_ attributed: NSAttributedString) -> Data? {
        guard attributed.length > 0 else { return nil }
        let clean = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: clean.length)
        clean.removeAttribute(.foregroundColor, range: fullRange)
        clean.removeAttribute(.strikethroughColor, range: fullRange)
        return try? clean.data(
            from: fullRange,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    private func decodedMutableBody(for entry: JournalEntry) -> NSMutableAttributedString {
        if let data = entry.bodyRichData {
            if let rtfAttr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ), rtfAttr.length > 0 {
                let mutable = NSMutableAttributedString(attributedString: rtfAttr)
                ComposerView.upgradeLegacyChecklists(in: mutable)
                return mutable
            }
            if let rtfdAttr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtfd],
                documentAttributes: nil
            ), rtfdAttr.length > 0 {
                let mutable = NSMutableAttributedString(attributedString: rtfdAttr)
                ComposerView.upgradeLegacyChecklists(in: mutable)
                return mutable
            }
        }
        let preview = entry.plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preview.isEmpty else { return NSMutableAttributedString() }
        return NSMutableAttributedString(string: preview, attributes: makeDefaultNoteAttributes(for: entry))
    }

    private func appendNotePreservingRichText(_ note: String, to entry: JournalEntry, isBrandNew: Bool) {
        if isBrandNew {
            let fresh = NSAttributedString(string: note, attributes: makeDefaultNoteAttributes(for: entry))
            entry.plainTextPreview = String(note.prefix(180))
            entry.bodyRichData = archiveCleanRTF(fresh)
            return
        }

        let mutable = decodedMutableBody(for: entry)
        let existingTrimmed = mutable.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if existingTrimmed.isEmpty {
            let fresh = NSAttributedString(string: note, attributes: makeDefaultNoteAttributes(for: entry))
            entry.plainTextPreview = String(note.prefix(180))
            entry.bodyRichData = archiveCleanRTF(fresh)
            return
        }

        let trailingFont = mutable.attribute(.font, at: max(0, mutable.length - 1), effectiveRange: nil) as? UIFont
        let appendAttrs = makeDefaultNoteAttributes(for: entry, fallbackFont: trailingFont)
        let separator = mutable.string.hasSuffix("\n") ? "" : "\n"
        mutable.append(NSAttributedString(string: separator + note, attributes: appendAttrs))

        let combinedPlain = mutable.string.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.plainTextPreview = String(combinedPlain.prefix(180))
        entry.bodyRichData = archiveCleanRTF(mutable)
    }

    private func saveCheckIn() {
        let today = DateKeys.day(Date(), timeZone: .current)
        let isBrandNew = (existingEntry == nil)
        let entry: JournalEntry
        if let existingEntry {
            entry = existingEntry
        } else {
            entry = JournalEntry(entryDateKey: today)
            entry.title = ""
            context.insert(entry)
        }

        entry.moodStickerId = selectedMood
        entry.activities = selectedActivities
        let trimmedNote = quickNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            if isBrandNew {
                entry.title = ""
            }
            appendNotePreservingRichText(trimmedNote, to: entry, isBrandNew: isBrandNew)
        }
        entry.isDraft = false
        entry.updatedAt = Date()

        let monthKey = DateKeys.month(fromDayKey: today)
        let existingJar = (try? context.fetch(FetchDescriptor<StickerJarRecord>()))?
            .first { $0.entryId == entry.id && $0.monthKey == monthKey }
        if let existingJar {
            existingJar.stickerId = selectedMood
        } else {
            let jar = StickerJarRecord(monthKey: monthKey, entryId: entry.id, stickerId: selectedMood)
            context.insert(jar)
        }

        var grantedFish = 0
        if !entry.rewardClaimed {
            let allEntries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
            let decision = app.commerce.reward(
                entryID: entry.id.uuidString,
                dateKey: today,
                streakDays: JournalStore.streak(entries: allEntries),
                alreadyClaimed: false
            )
            entry.rewardClaimed = true
            grantedFish = decision.totalFish
        }

        do {
            try context.save()
            PeelHaptics.celebrate(quietMode: quietMode)
            if grantedFish > 0 {
                app.showToast(app.format("journal.checkin.saved", grantedFish))
                Task { await app.commerce.flushRewards() }
            } else {
                app.showToast(app.text("journal.checkin.savedNoFish"))
            }
            dismiss()
        } catch {
            context.rollback()
            app.showToast(app.text("editor.saveFailed"))
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = max(1, proposal.width ?? 320)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let itemWidth = min(size.width, maxWidth)
            if x + itemWidth > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += itemWidth + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = max(1, bounds.width)
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let itemWidth = min(size.width, maxWidth)
            if x + itemWidth > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: itemWidth, height: size.height)
            )
            x += itemWidth + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

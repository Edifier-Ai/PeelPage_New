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
        MoodOption(id: "stk_mood_writing", labelKey: "mood.writing", colorName: "sageSoft"),
        MoodOption(id: "stk_mood_pancake", labelKey: "mood.pancake", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_campfire", labelKey: "mood.campfire", colorName: "accentCoralSoft"),
        MoodOption(id: "stk_mood_umbrella", labelKey: "mood.umbrella", colorName: "sageSoft"),
        MoodOption(id: "stk_mood_airmail", labelKey: "mood.airmail", colorName: "glacierSoft")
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

    var existingEntry: JournalEntry? = nil
    var pureJarDropOnly: Bool = false
    var onSaved: ((_ moodStickerIDs: [String], _ grantedFish: Int) -> Void)? = nil
    @State private var selectedMoods: [String] = []
    @State private var selectedActivities: [String] = []
    @State private var quickNote: String = ""
    @State private var unlockingPack: StickerPack? = nil

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var saveButtonTitle: String {
        if selectedMoods.count > 1 {
            return app.format("journal.checkin.saveCount", selectedMoods.count)
        }
        return app.text("journal.checkin.save")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    moodSectionCard
                    if !pureJarDropOnly {
                        activitySectionCard
                        noteSectionCard
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, pureJarDropOnly ? 6 : 10)
                .padding(.bottom, pureJarDropOnly ? 6 : 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Palette.stitchLine.opacity(0.45))
                        .frame(height: 0.8)

                    StitchedPillButton(
                        saveButtonTitle,
                        role: .primary,
                        fullWidth: true,
                        trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                    ) {
                        saveCheckIn()
                    }
                    .disabled(selectedMoods.isEmpty)
                    .opacity(selectedMoods.isEmpty ? 0.5 : 1.0)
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
        .presentationDetents(pureJarDropOnly ? [.fraction(0.78), .large] : [.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $unlockingPack) { pack in
            PackDetail(pack: pack)
        }
        .onAppear {
            if let existingEntry {
                selectedMoods = [existingEntry.moodStickerId]
                selectedActivities = existingEntry.activities
            }
        }
    }

    private func isMoodOwned(_ moodID: String) -> Bool {
        MoodStickerPolicy.isFreeMood(moodID) || app.commerce.ownedStickerIDs().contains(moodID)
    }

    private func owningPack(for moodID: String) -> StickerPack? {
        app.commerce.catalog.first { pack in
            pack.items.contains { $0.itemKey == moodID }
        }
    }

    private var moodSectionCard: some View {
        let _ = app.commerce.snapshot
        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: pureJarDropOnly ? 18 : 22, leading: 16, bottom: pureJarDropOnly ? 14 : 18, trailing: 16),
            seed: 13
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("journal.checkin.moodPrompt"))
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(MoodCatalog.all) { mood in
                        let isSelected = selectedMoods.contains(mood.id)
                        let owned = isMoodOwned(mood.id)
                        Button {
                            if owned {
                                toggleMood(mood.id)
                            } else if let pack = owningPack(for: mood.id) {
                                PeelHaptics.soft(quietMode: quietMode)
                                unlockingPack = pack
                            } else {
                                app.showToast(app.text("mood.lockedHint"))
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
                                .opacity(owned ? 1.0 : 0.62)

                                Text(app.text(mood.labelKey))
                                    .font(PeelTypography.body(size: 12, weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: pureJarDropOnly ? 72 : 78)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 4)
                            .background(
                                moodCardBackground(for: mood, isSelected: isSelected),
                                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(
                                        moodCardBorderColor(for: mood, isSelected: isSelected),
                                        style: isSelected
                                            ? StrokeStyle(lineWidth: 1.8)
                                            : StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [4, 3])
                                    )
                            }
                            .overlay(alignment: .topLeading) {
                                moodDisambiguationCharm(for: mood.id)
                            }
                            .overlay(alignment: .topTrailing) {
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 15, weight: .bold))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Palette.stickerWhite, Palette.lavender)
                                        .shadow(color: Palette.shadow.opacity(0.18), radius: 2, y: 1)
                                        .padding(5)
                                } else if !owned {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .padding(4)
                                        .background(Palette.paperCream.opacity(0.92), in: Circle())
                                        .padding(4)
                                }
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

    private func moodCardBackground(for mood: MoodCatalog.MoodOption, isSelected: Bool) -> Color {
        if isSelected {
            if mood.id == "stk_mood_shy" {
                return Palette.coral.opacity(0.24)
            }
            if mood.id == "stk_mood_sleepy" {
                return Palette.glacierSoft
            }
            return Color(mood.colorName)
        }
        if mood.id == "stk_mood_shy" {
            return Palette.coral.opacity(0.09)
        }
        if mood.id == "stk_mood_sleepy" {
            return Palette.glacierSoft.opacity(0.45)
        }
        return Palette.canvas
    }

    private func moodCardBorderColor(for mood: MoodCatalog.MoodOption, isSelected: Bool) -> Color {
        if isSelected {
            return mood.id == "stk_mood_shy" ? Palette.coral : Palette.lavender
        }
        if mood.id == "stk_mood_shy" {
            return Palette.coral.opacity(0.45)
        }
        if mood.id == "stk_mood_sleepy" {
            return Palette.polar.opacity(0.50)
        }
        return Palette.stitchLine.opacity(0.6)
    }

    @ViewBuilder
    private func moodDisambiguationCharm(for moodID: String) -> some View {
        if moodID == "stk_mood_sleepy" {
            HStack(spacing: 1.5) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(Palette.lavender)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Palette.paperCream.opacity(0.95), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.45), lineWidth: 0.8))
            .padding(5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else if moodID == "stk_mood_shy" {
            HStack(spacing: 1.5) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .foregroundStyle(Palette.coral)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Palette.paperCream.opacity(0.95), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.coral.opacity(0.48), lineWidth: 0.8))
            .padding(5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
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

    private func toggleMood(_ id: String) {
        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            if let idx = selectedMoods.firstIndex(of: id) {
                selectedMoods.remove(at: idx)
            } else {
                selectedMoods.append(id)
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

    private static func topDropPlacement(for index: Int) -> (x: Double, y: Double, rotation: Double) {
        let spread = Double((index % 5) - 2) * 0.08
        let jitter = Double.random(in: -0.025...0.025)
        let x = min(max(0.5 + spread + jitter, 0.24), 0.76)
        let y = min(0.84, 0.74 + Double(index % 3) * 0.04)
        let rot = Double((index % 5) - 2) * 0.09
        return (x, y, rot)
    }

    private func saveCheckIn() {
        guard let primaryMood = selectedMoods.first else { return }
        let now = Date()
        let today = DateKeys.day(now, timeZone: .current)
        let monthKey = DateKeys.month(fromDayKey: today)
        let trimmedNote = quickNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldAttachJournalEntry = !pureJarDropOnly && (existingEntry != nil || !selectedActivities.isEmpty || !trimmedNote.isEmpty)

        var grantedFish = 0

        if shouldAttachJournalEntry {
            let isBrandNew = (existingEntry == nil)
            let entry: JournalEntry
            if let existingEntry {
                entry = existingEntry
            } else {
                entry = JournalEntry(entryDateKey: today)
                entry.title = ""
                context.insert(entry)
            }

            entry.moodStickerId = primaryMood
            entry.activities = selectedActivities
            if !trimmedNote.isEmpty {
                if isBrandNew {
                    entry.title = ""
                }
                appendNotePreservingRichText(trimmedNote, to: entry, isBrandNew: isBrandNew)
            }
            entry.isDraft = false
            entry.updatedAt = now

            let existingJar = (try? context.fetch(FetchDescriptor<StickerJarRecord>()))?
                .first { $0.entryId == entry.id && $0.monthKey == monthKey }
            if let existingJar {
                existingJar.stickerId = primaryMood
            } else {
                let placement = Self.topDropPlacement(for: 0)
                let jar = StickerJarRecord(monthKey: monthKey, entryId: entry.id, stickerId: primaryMood)
                jar.normalizedX = placement.x
                jar.normalizedY = placement.y
                jar.rotationRadians = placement.rotation
                jar.createdAt = now
                context.insert(jar)
            }

            for (offset, extraMood) in selectedMoods.dropFirst().enumerated() {
                let placement = Self.topDropPlacement(for: offset + 1)
                let extraJar = StickerJarRecord(monthKey: monthKey, entryId: nil, stickerId: extraMood)
                extraJar.normalizedX = placement.x
                extraJar.normalizedY = placement.y
                extraJar.rotationRadians = placement.rotation
                extraJar.createdAt = now.addingTimeInterval(Double(offset + 1) * 0.01)
                context.insert(extraJar)
            }

            if !entry.rewardClaimed {
                let allEntries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
                let allJars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
                let entryKind: JournalEntryKind = JournalContentPolicy.isFullJournalEligible(
                    title: entry.title,
                    body: trimmedNote,
                    photoCount: 0,
                    freeTextBoxCount: 0
                ) ? .fullJournal : .quickCheckIn
                let decision = app.commerce.reward(
                    entryID: entry.id.uuidString,
                    dateKey: today,
                    streakDays: JournalStore.streak(
                        entries: allEntries,
                        jarRecords: allJars,
                        userID: app.commerce.currentUserId
                    ),
                    alreadyClaimed: false,
                    entryKind: entryKind
                )
                if entryKind == .fullJournal {
                    entry.rewardClaimed = true
                }
                let energizedBonus = decision.totalFish > 0
                    ? app.penguin.grantEnergizedJournalBonusIfEligible(dateKey: today)
                    : 0
                grantedFish = decision.totalFish + energizedBonus
            }
        } else {
            var firstDropID: UUID?
            for (idx, moodID) in selectedMoods.enumerated() {
                let placement = Self.topDropPlacement(for: idx)
                let jar = StickerJarRecord(monthKey: monthKey, entryId: nil, stickerId: moodID)
                jar.normalizedX = placement.x
                jar.normalizedY = placement.y
                jar.rotationRadians = placement.rotation
                jar.createdAt = now.addingTimeInterval(Double(idx) * 0.01)
                context.insert(jar)
                if firstDropID == nil {
                    firstDropID = jar.id
                }
            }

            if let firstDropID {
                let allEntries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
                let allJars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
                let decision = app.commerce.reward(
                    entryID: firstDropID.uuidString,
                    dateKey: today,
                    streakDays: JournalStore.streak(
                        entries: allEntries,
                        jarRecords: allJars,
                        userID: app.commerce.currentUserId
                    ),
                    alreadyClaimed: false,
                    entryKind: .quickCheckIn
                )
                let energizedBonus = decision.totalFish > 0
                    ? app.penguin.grantEnergizedJournalBonusIfEligible(dateKey: today)
                    : 0
                grantedFish = decision.totalFish + energizedBonus
            }
        }

        do {
            try context.save()
            PeelHaptics.celebrate(quietMode: quietMode)
            SoundPlayer.shared.playSFX(.stickerDrop, quietMode: quietMode)
            AnalyticsService.shared.track(
                AnalyticsEventName.moodCheckinSave,
                properties: [
                    AnalyticsParamKey.moodCount: "\(selectedMoods.count)",
                    AnalyticsParamKey.activityCount: "\(selectedActivities.count)",
                    AnalyticsParamKey.pureJarDrop: (!shouldAttachJournalEntry) ? "true" : "false",
                    AnalyticsParamKey.fishEarned: "\(grantedFish)"
                ]
            )
            if grantedFish > 0 {
                Task { await app.commerce.flushRewards() }
            }
            if let onSaved {
                onSaved(selectedMoods, grantedFish)
            } else if grantedFish > 0 {
                app.showToast(app.format("journal.checkin.saved", grantedFish))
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

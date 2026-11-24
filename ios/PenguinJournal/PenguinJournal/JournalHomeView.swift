import PenguinCore
import SwiftData
import SwiftUI

private enum NotebookCoverPalette {
    struct CoverColor: Identifiable {
        let id: String
        let assetName: String
    }

    static let colors: [CoverColor] = [
        CoverColor(id: "sage", assetName: "sageSoft"),
        CoverColor(id: "lavender", assetName: "lavenderSoft"),
        CoverColor(id: "butter", assetName: "butterSoft"),
        CoverColor(id: "glacier", assetName: "glacierSoft"),
        CoverColor(id: "kraft", assetName: "paperKraft")
    ]

    static let stickers: [String] = [
        "stk_nav_journal",
        "stk_mood_happy",
        "stk_mood_cozy",
        "stk_mood_coffee",
        "stk_mood_star",
        "stk_mood_cocoa",
        "stk_penguin_idle",
        "stk_penguin_reading"
    ]

    static func colorAsset(for token: String) -> String {
        colors.first { $0.id == token }?.assetName ?? "sageSoft"
    }
}

struct JournalHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\JournalEntry.entryDateKey, order: .reverse),
                  SortDescriptor(\JournalEntry.createdAt, order: .reverse)])
    private var entries: [JournalEntry]
    @Query(sort: \JournalFolder.sortOrder) private var folders: [JournalFolder]

    var open: (UUID) -> Void
    var compose: (JournalFolder?) -> Void
    var showCalendar: () -> Void
    var showPenguin: () -> Void

    @State private var query = ""
    @State private var folderID: UUID?
    @State private var newFolder = false
    @State private var editingFolder: JournalFolder?
    @State private var folderName = ""
    @State private var folderColorToken = "sage"
    @State private var folderStickerKey = "stk_nav_journal"
    @State private var cloudNote = false
    @State private var pendingDelete: JournalEntry?
    @State private var pendingFolderDelete: JournalFolder?

    // A1: Quick Check-in
    @State private var showQuickCheckIn = false

    // A3: Multi-dimensional filters & tag editing
    @State private var filterPhotoOnly = false
    @State private var filterStickerOnly = false
    @State private var filterMoodID: String?
    @State private var filterTag: String?
    @State private var tagEditEntry: JournalEntry?
    @State private var newTagText = ""

    // A4: List vs Timeline
    @State private var isTimelineMode = false

    private var today: String { DateKeys.day(Date(), timeZone: .current) }
    private var selectedFolder: JournalFolder? { folders.first { $0.id == folderID } }
    private var journal: [JournalEntry] { entries.filter { !$0.isDeletedSoft && $0.hasContent } }
    private var recorded: [JournalEntry] { journal.filter { !$0.isDraft } }
    private var todayEntry: JournalEntry? {
        journal.filter { $0.entryDateKey == today }.max { $0.updatedAt < $1.updatedAt }
    }

    private var onThisDayMemory: OnThisDayMemory? {
        OnThisDayFinder.find(in: recorded, today: today, app: app)
    }

    private var allTags: [String] {
        Array(Set(journal.flatMap(\.tags))).sorted()
    }

    private var hasActiveFilters: Bool {
        filterPhotoOnly || filterStickerOnly || filterMoodID != nil || filterTag != nil
    }

    private var visible: [JournalEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return journal.filter { entry in
            guard folderID == nil || entry.folder?.id == folderID else { return false }
            if filterPhotoOnly && (entry.attachments ?? []).isEmpty { return false }
            if filterStickerOnly {
                let hasCanvasSticker = CanvasItem.decodeJSON(entry.canvasLayoutJSON).items
                    .contains { $0.type == "sticker" && $0.isPreviewLocked != true }
                if !hasCanvasSticker { return false }
            }
            if let mood = filterMoodID, entry.moodStickerId != mood { return false }
            if let tag = filterTag, !entry.tags.contains(tag) { return false }
            if keyword.isEmpty { return true }
            if keyword.hasPrefix("#") {
                let tagQuery = String(keyword.dropFirst())
                return tagQuery.isEmpty ? !entry.tags.isEmpty : entry.tags.contains { $0.localizedCaseInsensitiveContains(tagQuery) }
            }
            let tagMatch = entry.tags.contains { $0.localizedCaseInsensitiveContains(keyword) }
            return (entry.title + " " + entry.plainTextPreview).localizedCaseInsensitiveContains(keyword) || tagMatch
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                todayCard
                if app.showsCottage { penguinLink }
                if let memory = onThisDayMemory {
                    OnThisDayCard(memory: memory, onOpen: open)
                }
                collection
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showQuickCheckIn) {
            QuickCheckInSheet(existingEntry: todayEntry)
        }
        .sheet(isPresented: $newFolder) { folderSheet }
        .sheet(item: $editingFolder) { _ in folderSheet }
        .sheet(item: $tagEditEntry) { entry in tagEditorSheet(entry) }
        .sheet(isPresented: $cloudNote) { cloudSheet }
        .confirmationDialog(app.text("editor.delete"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button(app.text("editor.delete"), role: .destructive) {
                if let entry = pendingDelete {
                    entry.isDeletedSoft = true
                    entry.updatedAt = Date()
                    saveChange()
                }
                pendingDelete = nil
            }
            Button(app.text("common.cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(app.text("editor.deleteBody"))
        }
        .confirmationDialog(app.text("folder.delete"), isPresented: Binding(
            get: { pendingFolderDelete != nil },
            set: { if !$0 { pendingFolderDelete = nil } }
        ), titleVisibility: .visible) {
            Button(app.text("folder.delete"), role: .destructive) {
                if let folder = pendingFolderDelete {
                    let id = folder.id
                    context.delete(folder)
                    if saveChange(), folderID == id { folderID = nil }
                }
                pendingFolderDelete = nil
            }
            Button(app.text("common.cancel"), role: .cancel) { pendingFolderDelete = nil }
        } message: {
            Text(app.text("folder.deleteBody"))
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(app.text("home.title"))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { cloudNote = true } label: {
                Image(systemName: app.cloudSyncOn ? "checkmark.icloud" : "icloud.slash")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text(app.cloudSyncOn ? "cloud.synced" : "cloud.local"))
            FishChip(amount: app.commerce.balance) { app.showLedger = true }
        }
        .foregroundStyle(Palette.ink)
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(Date().formatted(.dateTime.month(.wide).day().weekday(.wide).locale(Locale(identifier: app.languageCode))))
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Text(app.text(todayEntry == nil ? "home.todayNew" : todayEntry?.isDraft == true ? "home.todayDraft" : "home.todayWritten"))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    if let entry = todayEntry {
                        let summary = entry.title.isEmpty ? entry.plainTextPreview : entry.title
                        if !summary.isEmpty {
                            Text(summary)
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(2)
                        }
                        if !entry.activities.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(entry.activities, id: \.self) { act in
                                    Text(app.text("journal.act.\(act)"))
                                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Palette.surface.opacity(0.85), in: Capsule())
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 4)
                if let entry = todayEntry {
                    StickerArtwork(
                        name: entry.moodStickerId,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                    )
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                } else {
                    StickerImageView(asset: .navJournal, size: CGSize(width: 68, height: 68), tiltDegrees: 7)
                        .accessibilityHidden(true)
                }
            }
            HStack(spacing: 10) {
                Button(app.text(todayEntry == nil ? "home.write" : todayEntry?.isDraft == true ? "home.resume" : "home.readToday")) {
                    if let entry = todayEntry { open(entry.id) } else { compose(nil) }
                }
                .buttonStyle(PaperButtonStyle())

                Button {
                    showQuickCheckIn = true
                } label: {
                    Label(app.text("journal.checkin.cta"), systemImage: "face.smiling")
                }
                .buttonStyle(PaperButtonStyle(role: .quiet))
            }
            recentDays
            HStack {
                Text(app.format("home.streakDays", JournalStore.streak(entries: recorded)))
                    .font(.system(.footnote, design: .rounded, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: 4)
                Button(action: showCalendar) {
                    Label(app.text("tab.calendar"), systemImage: "calendar")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.ink)
            }
        }
        .padding(16)
        .background(Color("butterSoft"), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var recentDays: some View {
        let calendar = Calendar.current
        let locale = Locale(identifier: app.languageCode)
        let days = Set(recorded.map(\.entryDateKey))
        let dates = (0...6).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: Date()) }
        return HStack(spacing: 4) {
            ForEach(dates, id: \.self) { date in
                let key = DateKeys.day(date, timeZone: .current)
                let marked = days.contains(key)
                VStack(spacing: 4) {
                    Text(date.formatted(.dateTime.weekday(.narrow).locale(locale)))
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                    Text(date.formatted(.dateTime.day().locale(locale)))
                        .font(.system(.caption, design: .rounded, weight: .semibold).monospacedDigit())
                        .frame(width: 28, height: 28)
                        .background(marked ? Color("sageSoft") : Palette.surface.opacity(0.65), in: Circle())
                        .overlay(Circle().strokeBorder(key == today ? Palette.inkSecondary : Color.clear))
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date.formatted(.dateTime.month().day().locale(locale)))
                .accessibilityValue(app.text(marked ? "home.dayRecorded" : "home.dayEmpty"))
            }
        }
    }

    private var penguinLink: some View {
        Button(action: showPenguin) {
            HStack(spacing: 12) {
                PenguinAvatar(outfit: app.penguinOutfit, side: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.text("penguin.title"))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text(app.text(recorded.contains { $0.entryDateKey == today } && !app.penguinFedDays.contains(today)
                                  ? "penguin.feedReady" : "penguin.wardrobe"))
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.inkSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color("glacierSoft"), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.text("home.collection"))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(app.format("home.count", recorded.count))
                        .font(.system(.footnote, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Picker("", selection: $isTimelineMode) {
                    Text(app.text("journal.view.list")).tag(false)
                    Text(app.text("journal.view.timeline")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Button {
                    folderName = ""
                    folderColorToken = "sage"
                    folderStickerKey = "stk_nav_journal"
                    editingFolder = nil
                    newFolder = true
                } label: {
                    Image(systemName: "folder.badge.plus").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("home.newFolder"))
            }
            if !journal.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField(app.text("home.search"), text: $query)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(app.text("common.clear"))
                    }
                }
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Palette.elevated, in: Capsule())

                filterBar
            }
            if !folders.isEmpty {
                folderRow
                if let folder = selectedFolder {
                    folderStatsBanner(folder)
                }
            }
            if visible.isEmpty {
                if !query.isEmpty || hasActiveFilters {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(app.text("home.noResults")).foregroundStyle(Palette.inkSecondary)
                        if hasActiveFilters {
                            Button(app.text("journal.filter.clear")) {
                                clearFilters()
                            }
                            .buttonStyle(PaperButtonStyle(role: .quiet))
                        }
                    }
                } else {
                    Text(app.text(folderID == nil ? "home.collectionEmpty" : "home.folderEmpty"))
                        .foregroundStyle(Palette.inkSecondary)
                    if let folder = selectedFolder {
                        Button(app.text("home.newEntry")) { compose(folder) }.buttonStyle(PaperButtonStyle(role: .quiet))
                    }
                }
            } else if isTimelineMode {
                JournalTimelineList(entries: visible, onOpen: open)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visible) { entry in card(entry) }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    filterPhotoOnly.toggle()
                } label: {
                    Label(app.text("journal.filter.photo"), systemImage: "photo")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(filterPhotoOnly ? Color("sageSoft") : Palette.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line))
                }
                .buttonStyle(.plain)

                Button {
                    filterStickerOnly.toggle()
                } label: {
                    Label(app.text("journal.filter.sticker"), systemImage: "face.smiling")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(filterStickerOnly ? Color("butterSoft") : Palette.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line))
                }
                .buttonStyle(.plain)

                Menu {
                    Button(app.text("journal.filter.all")) { filterMoodID = nil }
                    ForEach(MoodCatalog.all) { mood in
                        Button(app.text(mood.labelKey)) { filterMoodID = mood.id }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "heart")
                        Text(filterMoodID.map { app.text(MoodCatalog.labelKey(for: $0)) } ?? app.text("journal.filter.mood"))
                    }
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(filterMoodID != nil ? Color("glacierSoft") : Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.line))
                }
                .buttonStyle(.plain)

                if !allTags.isEmpty {
                    Menu {
                        Button(app.text("journal.filter.all")) { filterTag = nil }
                        ForEach(allTags, id: \.self) { tag in
                            Button("#\(tag)") { filterTag = tag }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "number")
                            Text(filterTag.map { "#\($0)" } ?? app.text("journal.filter.tag"))
                        }
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(filterTag != nil ? Color("lavenderSoft") : Palette.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line))
                    }
                    .buttonStyle(.plain)
                }

                if hasActiveFilters {
                    Button {
                        clearFilters()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("journal.filter.clear"))
                }
            }
        }
    }

    private func clearFilters() {
        filterPhotoOnly = false
        filterStickerOnly = false
        filterMoodID = nil
        filterTag = nil
    }

    private var folderRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(app.text("home.all"), folder: nil)
                ForEach(folders) { folder in
                    chip(folder.name, folder: folder)
                        .contextMenu {
                            Button(app.text("journal.folder.edit")) {
                                editingFolder = folder
                                folderName = folder.name
                                folderColorToken = folder.colorToken
                                folderStickerKey = folder.stickerAssetKey
                            }
                            Button(app.text("folder.delete"), role: .destructive) {
                                pendingFolderDelete = folder
                            }
                        }
                }
            }
        }
    }

    private func chip(_ title: String, folder: JournalFolder?) -> some View {
        let selected = folderID == folder?.id
        let bgColor: Color = {
            if !selected { return Palette.elevated }
            if let folder { return Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)) }
            return Color("lavenderSoft")
        }()
        return Button { folderID = folder?.id } label: {
            HStack(spacing: 6) {
                if let folder {
                    StickerArtwork(
                        name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                        label: "",
                        tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
                    )
                    .frame(width: 22, height: 22)
                }
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(bgColor, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Palette.inkSecondary.opacity(0.4) : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func folderStatsBanner(_ folder: JournalFolder) -> some View {
        let folderEntries = recorded.filter { $0.folder?.id == folder.id }
        let photoCount = folderEntries.reduce(0) { $0 + ($1.attachments?.count ?? 0) }
        return HStack(spacing: 12) {
            StickerArtwork(
                name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                label: "",
                tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
            )
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Text(String(format: app.text("journal.folder.stats"), locale: Locale(identifier: app.languageCode), folderEntries.count, photoCount))
                    .font(.system(.caption, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            Button {
                editingFolder = folder
                folderName = folder.name
                folderColorToken = folder.colorToken
                folderStickerKey = folder.stickerAssetKey
            } label: {
                Image(systemName: "paintbrush")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("journal.folder.edit"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)).opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func card(_ entry: JournalEntry) -> some View {
        Button { open(entry.id) } label: {
            HStack(spacing: 12) {
                thumbnail(entry)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.entryDateKey + (entry.isDraft ? " · " + app.text("home.draft") : ""))
                        .font(.system(.caption, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                    Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                        .font(.system(.headline, design: .rounded))
                        .lineLimit(1)
                    if !entry.plainTextPreview.isEmpty {
                        Text(entry.plainTextPreview)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    if !entry.tags.isEmpty || !entry.activities.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(entry.activities.prefix(2), id: \.self) { act in
                                Text(app.text("journal.act.\(act)"))
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color("sageSoft"), in: Capsule())
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            ForEach(entry.tags.prefix(3), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .foregroundStyle(Palette.lavender)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(10)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.line))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(app.text("journal.tags.edit")) {
                newTagText = ""
                tagEditEntry = entry
            }
            Menu(app.text("home.move")) {
                Button(app.text("home.unfiled")) { entry.folder = nil; saveChange() }
                ForEach(folders) { folder in
                    Button(folder.name) { entry.folder = folder; saveChange() }
                }
            }
            Button(app.text("editor.delete"), role: .destructive) { pendingDelete = entry }
        }
    }

    private func thumbnail(_ entry: JournalEntry) -> some View {
        Group {
            if let data = entry.attachments?.first?.thumbnailData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                StickerArtwork(name: entry.moodStickerId, label: "", tint: Color(MoodCatalog.colorName(for: entry.moodStickerId)))
                    .padding(6)
            }
        }
        .frame(width: 56, height: 56)
        .background(Color("glacierSoft"))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private var folderSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField(app.text("home.folderName"), text: $folderName)
                    .textFieldStyle(.roundedBorder)

                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("journal.folder.cover"))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    HStack(spacing: 12) {
                        ForEach(NotebookCoverPalette.colors) { color in
                            Button {
                                folderColorToken = color.id
                            } label: {
                                Circle()
                                    .fill(Color(color.assetName))
                                    .frame(width: 36, height: 36)
                                    .overlay(Circle().strokeBorder(folderColorToken == color.id ? Palette.ink : Palette.line, lineWidth: folderColorToken == color.id ? 2.5 : 1))
                            }
                            .buttonStyle(.plain)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("journal.folder.badge"))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(NotebookCoverPalette.stickers, id: \.self) { key in
                            let selected = folderStickerKey == key
                            Button {
                                folderStickerKey = key
                            } label: {
                                StickerArtwork(name: key, label: "", tint: Color(NotebookCoverPalette.colorAsset(for: folderColorToken)))
                                    .frame(width: 44, height: 44)
                                    .padding(6)
                                    .background(selected ? Color(NotebookCoverPalette.colorAsset(for: folderColorToken)) : Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Palette.lavender : Palette.line, lineWidth: selected ? 2 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Button(app.text("common.cancel")) {
                        newFolder = false
                        editingFolder = nil
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))

                    Button(app.text("common.save")) {
                        let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        if let editing = editingFolder {
                            editing.name = name
                            editing.colorToken = folderColorToken
                            editing.stickerAssetKey = folderStickerKey
                            if saveChange() {
                                editingFolder = nil
                            }
                        } else {
                            let folder = JournalFolder(name: name, sortOrder: (folders.last?.sortOrder ?? -1) + 1)
                            folder.colorToken = folderColorToken
                            folder.stickerAssetKey = folderStickerKey
                            context.insert(folder)
                            if saveChange() {
                                folderID = folder.id
                                folderName = ""
                                newFolder = false
                            }
                        }
                    }
                    .buttonStyle(PaperButtonStyle())
                }
            }
            .padding(24)
            .navigationTitle(app.text(editingFolder == nil ? "home.newFolder" : "journal.folder.edit"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private func tagEditorSheet(_ entry: JournalEntry) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    TextField(app.text("journal.tags.add"), text: $newTagText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addTag(to: entry) }
                    Button(app.text("common.save")) {
                        addTag(to: entry)
                    }
                    .buttonStyle(PaperButtonStyle())
                }

                FlowLayout(spacing: 8) {
                    ForEach(entry.tags, id: \.self) { tag in
                        Button {
                            entry.tags.removeAll { $0 == tag }
                            saveChange()
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                            }
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Color("lavenderSoft"), in: Capsule())
                            .foregroundStyle(Palette.ink)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
            }
            .padding(20)
            .navigationTitle(app.text("journal.tags.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { tagEditEntry = nil }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addTag(to entry: JournalEntry) {
        let cleaned = newTagText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty, !entry.tags.contains(cleaned) else {
            newTagText = ""
            return
        }
        entry.tags.append(cleaned)
        entry.updatedAt = Date()
        saveChange()
        newTagText = ""
    }

    private var cloudSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(app.text("cloud.title")).font(.system(.title3, design: .rounded, weight: .semibold))
            Text(app.text("cloud.body")).foregroundStyle(Palette.inkSecondary)
            if !app.commerce.isPro {
                Button(app.text("cloud.upgrade")) { cloudNote = false; app.showPaywall = true }
                    .buttonStyle(PaperButtonStyle())
            }
            Button(app.text("common.close")) { cloudNote = false }.buttonStyle(PaperButtonStyle(role: .quiet))
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    @discardableResult
    private func saveChange() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            app.showToast(app.text("editor.saveFailed"))
            return false
        }
    }
}

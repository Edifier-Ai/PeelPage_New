import PenguinCore
import SwiftData
import SwiftUI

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
    @State private var folderName = ""
    @State private var cloudNote = false
    @State private var pendingDelete: JournalEntry?
    @State private var pendingFolderDelete: JournalFolder?

    private var today: String { DateKeys.day(Date(), timeZone: .current) }
    private var selectedFolder: JournalFolder? { folders.first { $0.id == folderID } }
    private var journal: [JournalEntry] { entries.filter { !$0.isDeletedSoft && $0.hasContent } }
    private var recorded: [JournalEntry] { journal.filter { !$0.isDraft } }
    private var todayEntry: JournalEntry? {
        journal.filter { $0.entryDateKey == today }.max { $0.updatedAt < $1.updatedAt }
    }

    private var visible: [JournalEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return journal.filter { entry in
            guard folderID == nil || entry.folder?.id == folderID else { return false }
            return keyword.isEmpty || (entry.title + " " + entry.plainTextPreview).localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                todayCard
                if app.showsCottage { penguinLink }
                collection
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $newFolder) { folderSheet }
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
                        Text(entry.title.isEmpty ? entry.plainTextPreview : entry.title)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                StickerImageView(asset: .navJournal, size: CGSize(width: 68, height: 68), tiltDegrees: 7)
                    .accessibilityHidden(true)
            }
            Button(app.text(todayEntry == nil ? "home.write" : todayEntry?.isDraft == true ? "home.resume" : "home.readToday")) {
                if let entry = todayEntry { open(entry.id) } else { compose(nil) }
            }
            .buttonStyle(PaperButtonStyle())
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
                Button { newFolder = true } label: {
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
            }
            if !folders.isEmpty { folderRow }
            if visible.isEmpty {
                if !query.isEmpty {
                    Text(app.text("home.noResults")).foregroundStyle(Palette.inkSecondary)
                } else {
                    Text(app.text(folderID == nil ? "home.collectionEmpty" : "home.folderEmpty"))
                        .foregroundStyle(Palette.inkSecondary)
                    if let folder = selectedFolder {
                        Button(app.text("home.newEntry")) { compose(folder) }.buttonStyle(PaperButtonStyle(role: .quiet))
                    }
                }
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visible) { entry in card(entry) }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private var folderRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(app.text("home.all"), folder: nil)
                ForEach(folders) { folder in
                    chip(folder.name, folder: folder)
                        .contextMenu {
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
        return Button { folderID = folder?.id } label: {
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .background(selected ? Color("lavenderSoft") : Palette.elevated, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                StickerArtwork(name: entry.moodStickerId, label: "", tint: Color("glacierSoft"))
                    .padding(6)
            }
        }
        .frame(width: 56, height: 56)
        .background(Color("glacierSoft"))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private var folderSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(app.text("home.newFolder")).font(.system(.title3, design: .rounded, weight: .semibold))
            TextField(app.text("home.folderName"), text: $folderName).textFieldStyle(.roundedBorder)
            HStack {
                Button(app.text("common.cancel")) { newFolder = false }.buttonStyle(PaperButtonStyle(role: .quiet))
                Button(app.text("common.save")) {
                    let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    let folder = JournalFolder(name: name, sortOrder: (folders.last?.sortOrder ?? -1) + 1)
                    context.insert(folder)
                    if saveChange() {
                        folderID = folder.id
                        folderName = ""
                        newFolder = false
                    }
                }
                .buttonStyle(PaperButtonStyle())
            }
        }
        .padding(24)
        .presentationDetents([.height(220)])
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

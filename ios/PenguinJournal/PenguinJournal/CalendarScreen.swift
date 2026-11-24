import CoreMotion
import UIKit
import PenguinCore
import SpriteKit
import SwiftData
import SwiftUI

struct CalendarScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.entryDateKey) private var entries: [JournalEntry]
    var open: (UUID) -> Void

    @State private var month = Date()
    @State private var lens = 0
    @State private var showJar = false
    @State private var showReport = false
    @State private var selectedDay: String?
    @State private var nextEntry: UUID?

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.locale = Locale(identifier: app.languageCode)
        value.timeZone = .current
        return value
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(app.text("cal.title"))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button { showReport = true } label: {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 44, height: 44)
                            .background(Palette.surface, in: Circle())
                            .overlay(Circle().strokeBorder(Palette.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("journal.report.title"))
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
                .padding(.horizontal, 16)
                HStack {
                    Button(action: { shift(-1) }) {
                        Image(systemName: "chevron.left").foregroundStyle(Palette.inkSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(app.text("common.back"))
                    Spacer()
                    Text(monthTitle)
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button(action: { shift(1) }) {
                        Image(systemName: "chevron.right").foregroundStyle(Palette.inkSecondary)
                            .frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal, 8)
                Picker("", selection: $lens) {
                    Text(app.text("cal.sticker")).tag(0)
                    Text(app.text("cal.photo")).tag(1)
                    Text(app.text("cal.mood")).tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        dayCell(day)
                    }
                }
                .padding(.horizontal, 16)
                HStack(spacing: 10) {
                    Button(app.text("cal.jar")) { showJar = true }
                        .buttonStyle(PaperButtonStyle())
                    Button(app.text("journal.report.title")) { showReport = true }
                        .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                .padding(.horizontal, 16)
                if monthEntries.isEmpty {
                    EmptyStage(
                        asset: .emptyJournal,
                        title: app.text("journal.cal.emptyTitle"),
                        bodyText: app.text("cal.empty"),
                        actionTitle: app.text("journal.cal.writeToday")
                    ) {
                        open(JournalStore.createToday(in: context))
                    }
                    .padding(.horizontal, 16)
                }
                Spacer()
            }
            .padding(.vertical, 12)
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                nextEntry = nil
                selectedDay = nil
                showJar = false
                showReport = false
            }
        }
        .sheet(isPresented: Binding(get: { selectedDay != nil }, set: { if !$0 { selectedDay = nil } }), onDismiss: {
            if let id = nextEntry {
                nextEntry = nil
                open(id)
            }
        }) {
            if let key = selectedDay {
                NavigationStack {
                    List {
                        ForEach(records(on: key)) { entry in
                            Button {
                                nextEntry = entry.id
                                selectedDay = nil
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                                    Text(entry.plainTextPreview)
                                        .font(.footnote)
                                        .foregroundStyle(Palette.inkSecondary)
                                        .lineLimit(2)
                                }
                                .frame(minHeight: 44)
                            }
                        }
                        Button(app.text("cal.writeDay")) {
                            nextEntry = JournalStore.create(on: key, in: context)
                            selectedDay = nil
                        }
                    }
                    .navigationTitle(key)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(app.text("common.close")) { selectedDay = nil }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $showJar) {
            StickerJarView(monthKey: monthKey, entries: monthEntries) { entryID in
                showJar = false
                open(entryID)
            }
        }
        .sheet(isPresented: $showReport) {
            ReportView(entries: entries, selectedMonth: month)
        }
    }

    private var monthKey: String {
        let parts = calendar.dateComponents([.year, .month], from: month)
        return String(format: "%04d-%02d", parts.year ?? 2026, parts.month ?? 1)
    }

    private var monthTitle: String {
        month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode)))
    }

    private var monthEntries: [JournalEntry] {
        entries.filter { $0.isRecorded && $0.entryDateKey.hasPrefix(monthKey) }
    }

    private var days: [String] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var keys = Array(repeating: "", count: leading)
        for day in range {
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = day
            if let date = calendar.date(from: parts) {
                keys.append(DateKeys.day(date, timeZone: .current))
            }
        }
        return keys
    }

    @ViewBuilder
    private func dayCell(_ key: String) -> some View {
        if key.isEmpty {
            Color.clear.frame(height: 52)
        } else {
            let dayEntries = records(on: key)
            Button {
                selectedDay = key
            } label: {
                VStack(spacing: 2) {
                    Text(String(key.suffix(2)))
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                    if let entry = dayEntries.first {
                        dayArtwork(entry, dayEntries: dayEntries)
                    } else {
                        Circle().fill(Palette.elevated).frame(width: 8, height: 8)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(key)
        }
    }

    private func records(on key: String) -> [JournalEntry] {
        entries.filter { $0.entryDateKey == key && $0.isRecorded }.sorted { $0.createdAt > $1.createdAt }
    }

    @ViewBuilder
    private func dayArtwork(_ entry: JournalEntry, dayEntries: [JournalEntry]) -> some View {
        if lens == 1 {
            if let data = dayEntries.lazy.compactMap({ $0.attachments?.first?.thumbnailData }).first,
               let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "photo").font(.footnote).foregroundStyle(Palette.inkTertiary)
                    .frame(width: 28, height: 28)
            }
        } else if lens == 0 {
            let sticker = dayEntries.lazy.compactMap { page in
                CanvasItem.decodeJSON(page.canvasLayoutJSON).items
                    .first { $0.type == "sticker" && $0.isPreviewLocked != true }?.stickerId
            }.first
            if let sticker {
                StickerArtwork(name: sticker, label: "", tint: Color("sageSoft")).frame(width: 28, height: 28)
            } else {
                StickerImageView(asset: .navJournal, size: CGSize(width: 24, height: 24))
            }
        } else {
            StickerArtwork(name: entry.moodStickerId, label: "", tint: Color("glacierSoft")).frame(width: 28, height: 28)
        }
    }

    private func shift(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: month) {
            month = next
        }
    }
}

struct StickerJarView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let monthKey: String
    let entries: [JournalEntry]
    var onOpenEntry: ((UUID) -> Void)? = nil

    @Query private var records: [StickerJarRecord]
    @State private var motion = CMMotionManager()
    @State private var tappedEntry: JournalEntry?
    @State private var showMonthCard = false
    @State private var claiming = false

    private static let claimedMonthsKey = "peel.jar.claimedMonths"

    private var isMonthClaimed: Bool {
        let claimed = UserDefaults.standard.stringArray(forKey: Self.claimedMonthsKey) ?? []
        return claimed.contains(monthKey)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if jarItems.isEmpty {
                    EmptyStage(asset: .emptyJournal, title: app.text("cal.jar"), bodyText: app.text("cal.jarEmpty"))
                } else {
                    Text(app.text("journal.jar.tapHint"))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.top, 4)

                    JarRepresentable(
                        items: jarItems,
                        motion: motion,
                        paused: app.editorOpen || reduceMotion,
                        onTapEntry: { id in
                            if let match = entries.first(where: { $0.id == id }) {
                                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                                tappedEntry = match
                            }
                        },
                        onSettle: { settled in
                            save(settled)
                        }
                    )

                    if let preview = tappedEntry {
                        snippetPreviewCard(preview)
                            .padding(.horizontal, 16)
                    }

                    HStack(spacing: 10) {
                        Button(app.text("journal.jar.monthCard")) {
                            showMonthCard = true
                        }
                        .buttonStyle(PaperButtonStyle(role: .quiet))

                        if entries.count >= 5 {
                            Button(app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward")) {
                                Task { await claimMonthlyReward() }
                            }
                            .buttonStyle(PaperButtonStyle())
                            .disabled(isMonthClaimed || claiming)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("cal.jar"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showMonthCard) {
                monthlyJarCardSheet
            }
        }
        .onDisappear { motion.stopDeviceMotionUpdates() }
    }

    private func snippetPreviewCard(_ entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                StickerArtwork(
                    name: entry.moodStickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                )
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.entryDateKey)
                        .font(.system(.caption, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                    Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    tappedEntry = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }

            if !entry.plainTextPreview.isEmpty {
                Text(entry.plainTextPreview)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(3)
            }

            if let onOpenEntry {
                Button(app.text("journal.jar.openEntry")) {
                    onOpenEntry(entry.id)
                }
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(Palette.lavender)
            }
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }

    private var monthlyJarCardSheet: some View {
        let topMood = Dictionary(grouping: entries, by: \.moodStickerId)
            .max { $0.value.count < $1.value.count }?.key ?? "stk_mood_happy"
        let uniqueMoods = Array(Set(entries.map(\.moodStickerId)))

        return NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 12) {
                    Text(monthKey)
                        .font(.system(.caption, design: .rounded, weight: .bold).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                    StickerArtwork(
                        name: topMood,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: topMood))
                    )
                    .frame(width: 76, height: 76)
                    Text(String(format: app.text("journal.jar.count"), locale: Locale(identifier: app.languageCode), entries.count))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    HStack(spacing: 8) {
                        ForEach(uniqueMoods.prefix(6), id: \.self) { moodID in
                            StickerArtwork(
                                name: moodID,
                                label: "",
                                tint: Color(MoodCatalog.colorName(for: moodID))
                            )
                            .frame(width: 34, height: 34)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color("butterSoft"), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.line))

                Button(app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward")) {
                    Task { await claimMonthlyReward() }
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(isMonthClaimed || claiming)

                Spacer()
            }
            .padding(20)
            .background(Palette.canvas)
            .navigationTitle(app.text("journal.jar.monthCard"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { showMonthCard = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func claimMonthlyReward() async {
        guard !isMonthClaimed, !claiming else { return }
        claiming = true
        defer { claiming = false }
        if let grant = await app.commerce.claimReward(reason: "mood_jar", ref: monthKey) {
            var claimed = UserDefaults.standard.stringArray(forKey: Self.claimedMonthsKey) ?? []
            if !claimed.contains(monthKey) {
                claimed.append(monthKey)
                UserDefaults.standard.set(claimed, forKey: Self.claimedMonthsKey)
            }
            app.showToast(app.format("fish.gained", grant.delta))
        }
    }

    private var jarItems: [JarPiece] {
        entries.map { entry in
            let existing = records.first { $0.entryId == entry.id && $0.monthKey == monthKey }
            return JarPiece(
                id: entry.id.uuidString,
                stickerID: entry.moodStickerId,
                x: existing?.normalizedX,
                y: existing?.normalizedY,
                rotation: existing?.rotationRadians
            )
        }
    }

    private func save(_ pieces: [JarPiece]) {
        for piece in pieces {
            guard let uuid = UUID(uuidString: piece.id) else { continue }
            if let record = records.first(where: { $0.entryId == uuid && $0.monthKey == monthKey }) {
                record.normalizedX = piece.x ?? 0.5
                record.normalizedY = piece.y ?? 0.5
                record.rotationRadians = piece.rotation ?? 0
            } else {
                let record = StickerJarRecord(monthKey: monthKey, entryId: uuid, stickerId: piece.stickerID)
                record.normalizedX = piece.x ?? 0.5
                record.normalizedY = piece.y ?? 0.5
                record.rotationRadians = piece.rotation ?? 0
                context.insert(record)
            }
        }
        try? context.save()
    }
}

struct JarPiece: Identifiable {
    var id: String
    var stickerID: String
    var x: Double?
    var y: Double?
    var rotation: Double?
}

struct JarRepresentable: UIViewRepresentable {
    var items: [JarPiece]
    var motion: CMMotionManager
    var paused: Bool
    var onTapEntry: (UUID) -> Void
    var onSettle: ([JarPiece]) -> Void

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        let scene = JarScene(size: CGSize(width: 390, height: 640))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        scene.onTapEntry = onTapEntry
        view.presentScene(scene)
        scene.drop(items)
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        guard let scene = uiView.scene as? JarScene else { return }
        scene.isPaused = paused
        scene.onTapEntry = onTapEntry
        if paused {
            motion.stopDeviceMotionUpdates()
        } else if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates(to: .main) { data, _ in
                guard let gravity = data?.gravity else { return }
                scene.physicsWorld.gravity = CGVector(dx: gravity.x * 9.8, dy: gravity.y * 9.8)
            }
        }
        context.coordinator.scene = scene
        context.coordinator.onSettle = onSettle
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ uiView: SKView, coordinator: Coordinator) {
        coordinator.onSettle?(coordinator.scene?.settled() ?? [])
    }

    final class Coordinator {
        var scene: JarScene?
        var onSettle: (([JarPiece]) -> Void)?
    }
}

final class JarScene: SKScene {
    var onTapEntry: ((UUID) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        for node in nodes(at: location) {
            if let name = node.name,
               let idString = name.split(separator: "|", maxSplits: 1).first,
               let uuid = UUID(uuidString: String(idString)) {
                onTapEntry?(uuid)
                return
            }
        }
    }

    func drop(_ items: [JarPiece]) {
        removeAllChildren()
        physicsBody = SKPhysicsBody(edgeLoopFrom: CGRect(x: 24, y: 40, width: size.width - 48, height: size.height - 120))
        physicsWorld.gravity = CGVector(dx: 0, dy: -6)
        for (index, item) in items.enumerated() {
            let node = SKSpriteNode(imageNamed: item.stickerID)
            if node.texture == nil {
                node.color = UIColor(named: "accentPolarBlue") ?? .systemTeal
                node.size = CGSize(width: 64, height: 64)
            } else {
                node.size = CGSize(width: 72, height: 72)
            }
            node.name = item.id + "|" + item.stickerID
            if let x = item.x, let y = item.y {
                node.position = CGPoint(x: x * size.width, y: y * size.height)
                node.zRotation = CGFloat(item.rotation ?? 0)
            } else {
                node.position = CGPoint(x: size.width * 0.5, y: size.height - CGFloat(80 + index * 10))
            }
            node.physicsBody = SKPhysicsBody(circleOfRadius: 28)
            node.physicsBody?.restitution = 0.35
            node.physicsBody?.friction = 0.4
            node.physicsBody?.allowsRotation = true
            addChild(node)
        }
    }

    func settled() -> [JarPiece] {
        children.compactMap { node in
            guard let name = node.name, size.width > 0, size.height > 0 else { return nil }
            let parts = name.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return JarPiece(
                id: parts[0],
                stickerID: parts[1],
                x: Double(node.position.x / size.width),
                y: Double(node.position.y / size.height),
                rotation: Double(node.zRotation)
            )
        }
    }
}

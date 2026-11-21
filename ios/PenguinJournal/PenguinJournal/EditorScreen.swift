import PenguinCore
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct EditorScreen: View {
    let entryID: UUID
    var initialStickerKey: String? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var entry: JournalEntry?
    @State private var canvas = CanvasDocument.empty
    @State private var bridge = ComposerBridge()
    @State private var saveTask: Task<Void, Never>?
    @State private var showStickers = false
    @State private var showType = false
    @State private var showPaper = false
    @State private var showPrompts = false
    @State private var showMood = false
    @State private var showCheckout = false
    @State private var confirmDelete = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoNote = false
    @State private var showLayers = false
    @State private var showNote = false
    @State private var noteText = ""
    @State private var saveError = false
    @State private var closing = false
    @State private var importingPhoto = false
    @State private var purchasing = false
    @State private var attachmentImages: [String: UIImage] = [:]
    @State private var stickerImages: [String: UIImage] = [:]
    @State private var showEditorPaywall = false

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ZStack {
                PaperBackground(themeID: entry?.paperThemeId ?? PaperPolicy.freeThemeID)
                    .ignoresSafeArea()
                if let entry {
                    VStack(spacing: 0) {
                        TextField(app.text("editor.titleField"), text: Binding(
                            get: { entry.title },
                            set: { entry.title = $0; scheduleSave() }
                        ))
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        ComposerRepresentable(bridge: bridge, canvas: canvas, entry: entry,
                                              images: attachmentImages.merging(stickerImages) { photo, _ in photo },
                                              placeholder: app.text("editor.placeholder"))
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
            }
            .navigationTitle(entry.map { displayDate($0.entryDateKey) } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { close(reward: false) }.disabled(importingPhoto || purchasing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("editor.done")) { attemptSave() }.disabled(importingPhoto || purchasing || entry == nil)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showMood = true
                    } label: {
                        StickerArtwork(
                            name: entry?.moodStickerId ?? "stk_mood_calm",
                            label: app.text("editor.mood"),
                            tint: Color("glacierSoft")
                        )
                        .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel(app.text("editor.mood"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                toolbar
            }
        }
        .overlay {
            if app.isLocked { LockScreen() }
            if app.shield { Palette.canvas.ignoresSafeArea() }
        }
        .onAppear {
            app.editorOpen = true
            if entry == nil { load() }
        }
        .onDisappear {
            app.editorOpen = false
            saveTask?.cancel()
            persistNow()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { persistNow() }
            if phase == .background && UserDefaults.standard.bool(forKey: "peel.lock.on") {
                showLayers = false
                showStickers = false
                showType = false
                showPaper = false
                showPrompts = false
                showMood = false
                showCheckout = false
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked { bridge.view?.endEditing(true) }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .task(id: stickerSources) { await loadStickerImages() }
        .sheet(isPresented: Binding(
            get: { showEditorPaywall && !showType && !showPaper && !showPrompts && !showCheckout },
            set: { showEditorPaywall = $0 }
        )) { PaywallView() }
        .sheet(isPresented: $showLayers) { layersSheet }
        .alert(app.text("editor.addNote"), isPresented: $showNote) {
            TextField(app.text("editor.note"), text: $noteText)
            Button(app.text("common.cancel"), role: .cancel) { noteText = "" }
            Button(app.text("common.save")) { addNote() }
        }
        .alert(app.text("editor.saveFailed"), isPresented: $saveError) {
            Button(app.text("common.close"), role: .cancel) {}
        }
        .sheet(isPresented: $showStickers) { stickerSheet }
        .sheet(isPresented: $showType) {
            typeSheet.sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showPaper) {
            paperSheet.sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showPrompts) {
            promptSheet.sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showMood) { moodSheet }
        .sheet(isPresented: $showCheckout) {
            checkoutSheet.sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .alert(app.text("editor.photoLimit"), isPresented: $photoNote) {
            Button(app.text("common.notNow"), role: .cancel) {}
            Button(app.text("cloud.upgrade")) { showEditorPaywall = true }
        }
        .confirmationDialog(app.text("editor.delete"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(app.text("editor.delete"), role: .destructive) {
                guard let entry else { return }
                entry.isDeletedSoft = true
                if saveContext() {
                    closing = true
                    dismiss()
                } else {
                    entry.isDeletedSoft = false
                }
            }
            Button(app.text("common.cancel"), role: .cancel) {}
        } message: {
            Text(app.text("editor.deleteBody"))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            tool(.toolFont, "editor.font") { showType = true }
            tool(.toolSticker, "editor.stickers") { showStickers = true }
            PhotosPicker(selection: $photoItem, matching: .images) {
                StickerImageView(asset: .toolPhoto, size: CGSize(width: 32, height: 32))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(app.text("editor.photo"))
            .disabled(importingPhoto)
            tool(.toolPaper, "editor.paper") { showPaper = true }
            tool(.toolPrompt, "editor.prompt") { showPrompts = true }
            Button {
                bridge.toggleChecklist()
                scheduleSave()
            } label: {
                Text(app.text("editor.checklist"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minWidth: 44, minHeight: 44)
            }
            Menu {
                Button(app.text("editor.addNote"), systemImage: "note.text") { showNote = true }
                Button(app.text("editor.layers"), systemImage: "square.3.layers.3d") { showLayers = true }
                Button(app.text("editor.delete"), systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Palette.ink)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(app.text("editor.more"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Palette.surface)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(Palette.line), alignment: .top)
    }

    private func tool(_ asset: UIStickerAsset, _ key: String, action: @escaping () -> Void) -> some View {
        StickerButton(asset: asset, side: 32, label: app.text(key), action: action)
    }

    private var stickerSheet: some View {
        NavigationStack {
            ScrollView {
                let owned = app.commerce.ownedStickerIDs()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 12)], spacing: 12) {
                    ForEach(app.commerce.catalog) { pack in
                        ForEach(pack.items) { item in
                            Button {
                                addSticker(item, locked: !owned.contains(item.itemKey))
                                showStickers = false
                            } label: {
                                VStack(spacing: 4) {
                                    StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Color("sageSoft"))
                                        .frame(width: 72, height: 72)
                                    Text(owned.contains(item.itemKey) ? app.text("editor.owned") : app.text("editor.preview"))
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                            }
                            .buttonStyle(.plain)
                            .frame(minHeight: 44)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(app.text("editor.stickers"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.text("common.close")) { showStickers = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var typeSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(app.text("editor.font")).font(.system(.title3, design: .rounded).weight(.semibold))
            ForEach(JournalTypeface.allCases) { face in
                let locked = FontPolicy.isLocked(fontID: face.rawValue, isPro: app.commerce.isPro)
                Button {
                    guard !locked else { showEditorPaywall = true; return }
                    entry?.fontID = face.rawValue
                    bridge.applyTypography(face: face, size: entry?.fontSize ?? 16, spacing: entry?.lineSpacing ?? 8)
                    scheduleSave()
                } label: {
                    HStack {
                        Text(app.text(face.nameKey)).foregroundStyle(Palette.ink)
                        Spacer()
                        if locked { Text("Pro").foregroundStyle(Palette.lavender) }
                        if entry?.fontID == face.rawValue { Text("·").foregroundStyle(Palette.sage) }
                    }
                    .frame(minHeight: 44)
                }
            }
            Text(app.text("editor.size"))
            Slider(value: Binding(get: { entry?.fontSize ?? 16 }, set: { entry?.fontSize = $0; refreshType() }), in: 14...24, step: 1)
            Text(app.text("editor.spacing"))
            Slider(value: Binding(get: { entry?.lineSpacing ?? 8 }, set: { entry?.lineSpacing = $0; refreshType() }), in: 4...16, step: 1)
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    private var paperSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("editor.paper")).font(.system(.title3, design: .rounded).weight(.semibold))
            ForEach(PaperTheme.allCases) { paper in
                let locked = PaperPolicy.isLocked(themeID: paper.rawValue, isPro: app.commerce.isPro)
                Button {
                    guard !locked else {
                        app.showToast(app.text("editor.paperLocked"))
                        showEditorPaywall = true
                        return
                    }
                    entry?.paperThemeId = paper.rawValue
                    scheduleSave()
                } label: {
                    HStack {
                        PaperBackground(themeID: paper.rawValue).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(app.text(paper.nameKey)).foregroundStyle(Palette.ink)
                        Spacer()
                        if locked { Text("Pro").foregroundStyle(Palette.lavender) }
                    }
                    .frame(minHeight: 44)
                }
            }
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    private var promptSheet: some View {
        List {
            ForEach(Array(PromptCard.keys.enumerated()), id: \.offset) { index, key in
                let locked = PromptPolicy.isLocked(index: index, isPro: app.commerce.isPro)
                Button {
                    guard !locked else {
                        app.showToast(app.text("editor.promptLocked"))
                        showEditorPaywall = true
                        return
                    }
                    bridge.insert("\n\(app.text(key))\n")
                    showPrompts = false
                    scheduleSave()
                } label: {
                    HStack {
                        Text(app.text(key)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                        if locked { Text("Pro").foregroundStyle(Palette.lavender) }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var moodSheet: some View {
        let moods = app.commerce.catalog.flatMap(\.items).filter(\.isMoodEligible)
        let owned = app.commerce.ownedStickerIDs()
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 12) {
                ForEach(moods) { item in
                    Button {
                        guard owned.contains(item.itemKey) else {
                            addSticker(item, locked: true)
                            showMood = false
                            return
                        }
                        entry?.moodStickerId = item.itemKey
                        showMood = false
                        scheduleSave()
                    } label: {
                        VStack {
                            StickerArtwork(name: item.itemKey, label: app.text(MoodLibrary.nameKey(for: item.itemKey)), tint: Color("glacierSoft"))
                                .frame(width: 72, height: 72)
                            Text(app.text(MoodLibrary.nameKey(for: item.itemKey)))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .presentationDetents([.medium])
    }

    private var checkoutSheet: some View {
        let needed = packsNeedingPurchase()
        return VStack(alignment: .leading, spacing: 12) {
            Text(app.text("checkout.title"))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(needed) { pack in
                let quote = app.commerce.quote(for: pack)
                VStack(alignment: .leading, spacing: 8) {
                    Text(pack.title(language: app.languageCode)).foregroundStyle(Palette.ink)
                    if quote.block == .insufficientFish {
                        Text(app.format("checkout.short", quote.finalPrice - app.commerce.balance))
                            .foregroundStyle(Palette.coral)
                            .font(.system(.subheadline, design: .rounded))
                    }
                    Button(app.format("checkout.fish", quote.finalPrice)) {
                        guard !purchasing else { return }
                        purchasing = true
                        Task {
                            defer { purchasing = false }
                            let result = await app.commerce.purchase(pack)
                            if result.canPurchase || result.status == "already_owned" {
                                unlock(pack)
                            } else if result.block == .proRequired {
                                showEditorPaywall = true
                            } else {
                                app.showToast(app.text("shop.insufficient"))
                            }
                        }
                    }
                    .buttonStyle(PaperButtonStyle())
                    .disabled(purchasing || quote.block == .insufficientFish || quote.block == .unavailable)
                    if !app.commerce.isPro {
                        Button(app.text("checkout.pro")) { showEditorPaywall = true }
                            .buttonStyle(PaperButtonStyle(role: .quiet))
                    }
                }
                .padding(.vertical, 4)
            }
            Button(app.text("checkout.remove")) {
                canvas = canvas.removingLockedItems()
                bridge.replace(canvas: canvas)
                showCheckout = false
                close(reward: true)
            }
            .buttonStyle(PaperButtonStyle(role: .quiet))
            .disabled(purchasing)
            Button(app.text("common.cancel")) { showCheckout = false }
                .buttonStyle(PaperButtonStyle(role: .quiet))
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(purchasing)
    }

    private func packsNeedingPurchase() -> [StickerPack] {
        let lockedKeys = Set(canvas.items.filter { $0.isPreviewLocked == true }.compactMap(\.stickerId))
        return app.commerce.catalog.filter { pack in
            !app.commerce.ownedPackIDs().contains(pack.id) && pack.items.contains { lockedKeys.contains($0.itemKey) }
        }
    }

    private func unlock(_ pack: StickerPack) {
        let keys = Set(pack.items.map(\.itemKey))
        canvas = canvas.clearingLocks(for: keys)
        bridge.replace(canvas: canvas)
        if canvas.lockedItemIDs.isEmpty {
            showCheckout = false
            close(reward: true)
        }
    }

    private func load() {
        let id = entryID
        let descriptor = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id })
        entry = try? context.fetch(descriptor).first
        guard let entry else { return }
        attachmentImages = photoImages(entry)
        canvas = CanvasItem.decodeJSON(entry.canvasLayoutJSON)
            .clearingLocks(for: app.commerce.ownedStickerIDs())
        bridge.onChange = {
            canvas = bridge.currentCanvas()
            scheduleSave()
        }
        if let key = initialStickerKey {
            addSticker(StickerItem(itemKey: key, isMoodEligible: false, sortOrder: 0, imageURL: nil),
                       locked: !app.commerce.ownedStickerIDs().contains(key))
        }
    }

    private var layersSheet: some View {
        NavigationStack {
            List {
                if canvas.items.isEmpty {
                    Text(app.text("editor.layersEmpty")).foregroundStyle(Palette.inkSecondary)
                }
                ForEach(canvas.items.sorted { $0.zIndex > $1.zIndex }) { item in
                    Menu {
                        Button(app.text("editor.front")) { moveLayer(item.id, front: true) }
                        Button(app.text("editor.back")) { moveLayer(item.id, front: false) }
                        Button(app.text("common.delete"), role: .destructive) { removeLayer(item) }
                    } label: {
                        Label(layerTitle(item), systemImage: "ellipsis.circle")
                    }
                }
            }
            .navigationTitle(app.text("editor.layers"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { showLayers = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func layerTitle(_ item: CanvasItem) -> String {
        switch item.type {
        case "polaroid_photo": app.text("editor.photo")
        case "sticky_note": item.caption ?? app.text("editor.note")
        case "washi_tape": app.text("shop.category.washi_tape")
        default: app.text("editor.stickers")
        }
    }

    private func addNote() {
        let caption = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        noteText = ""
        guard !caption.isEmpty else { return }
        canvas.items.append(CanvasItem(id: UUID().uuidString, type: "sticky_note", caption: caption,
                                       x: 0.58, y: 0.5, widthRatio: 0.38,
                                       rotationDeg: -4, zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1))
        updateCanvas()
    }

    private func moveLayer(_ id: String, front: Bool) {
        guard let index = canvas.items.firstIndex(where: { $0.id == id }) else { return }
        let depths = canvas.items.map(\.zIndex)
        canvas.items[index].zIndex = front ? (depths.max() ?? 0) + 1 : (depths.min() ?? 0) - 1
        updateCanvas()
    }

    private func removeLayer(_ item: CanvasItem) {
        canvas.items.removeAll { $0.id == item.id }
        if let attachment = entry?.attachments?.first(where: { $0.id.uuidString == item.attachmentId }),
           !canvas.items.contains(where: { $0.attachmentId == item.attachmentId }) {
            attachmentImages[attachment.id.uuidString] = nil
            context.delete(attachment)
        }
        updateCanvas()
    }

    private func updateCanvas() {
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func addSticker(_ item: StickerItem, locked: Bool) {
        let kind = item.itemKey.hasPrefix("tape_") ? "washi_tape" : "sticker"
        let piece = CanvasItem(
            id: UUID().uuidString,
            type: kind,
            stickerId: item.itemKey,
            stickerImageURL: app.commerce.stickerItem(item.itemKey)?.imageURL ?? item.imageURL,
            x: 0.62,
            y: 0.28,
            widthRatio: kind == "washi_tape" ? 0.34 : 0.26,
            rotationDeg: -6,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1,
            isPreviewLocked: locked
        )
        canvas.items.append(piece)
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        guard let entry, !importingPhoto else { return }
        importingPhoto = true
        defer { importingPhoto = false; photoItem = nil }
        let photos = (entry.attachments ?? []).filter { $0.mediaType == "photo" }.count
        guard PhotoPolicy.canAddPhoto(existingPhotoCount: photos, isPro: app.commerce.isPro) else {
            photoNote = true
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let thumb = ImageSizing.thumbnail(image) else {
            return
        }
        let attachment = JournalMediaAttachment()
        attachment.originalData = image.jpegData(compressionQuality: 0.86)
        attachment.thumbnailData = thumb
        attachment.aspectRatio = Double(image.size.width / max(image.size.height, 1))
        attachment.entry = entry
        context.insert(attachment)
        let piece = CanvasItem(
            id: UUID().uuidString,
            type: "polaroid_photo",
            attachmentId: attachment.id.uuidString,
            frameStyleId: "frame_cream_tape",
            caption: "",
            x: 0.42,
            y: 0.46,
            widthRatio: 0.46,
            rotationDeg: 3,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1
        )
        canvas.items.append(piece)
        attachmentImages[attachment.id.uuidString] = UIImage(data: thumb)
        bridge.view?.images = attachmentImages.merging(stickerImages) { photo, _ in photo }
        updateCanvas()
    }

    private func photoImages(_ entry: JournalEntry) -> [String: UIImage] {
        var map: [String: UIImage] = [:]
        for attachment in entry.attachments ?? [] {
            if let data = attachment.thumbnailData ?? attachment.originalData, let image = UIImage(data: data) {
                map[attachment.id.uuidString] = image
            }
        }
        return map
    }

    private var stickerSources: [String: String] {
        var sources: [String: String] = [:]
        for item in canvas.items {
            if let key = item.stickerId,
               let source = item.stickerImageURL ?? app.commerce.stickerItem(key)?.imageURL,
               !source.isEmpty {
                sources[item.id] = source
            }
        }
        return sources
    }

    private func loadStickerImages() async {
        var images: [String: UIImage] = [:]
        for (id, source) in stickerSources {
            if let data = await StickerImageCache.shared.data(for: source), let image = UIImage(data: data) {
                images[id] = image
            }
            if Task.isCancelled { return }
        }
        stickerImages = images
    }

    private func refreshType() {
        let face = JournalTypeface(rawValue: entry?.fontID ?? "rounded") ?? .rounded
        bridge.applyTypography(face: face, size: entry?.fontSize ?? 16, spacing: entry?.lineSpacing ?? 8)
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            persistNow()
        }
    }

    @discardableResult
    private func persistNow() -> Bool {
        guard !closing, let entry, bridge.view != nil else { return false }
        let encodedCanvas = CanvasItem.encodeJSON(canvas)
        let preview = String(bridge.plain().prefix(180))
        if context.hasChanges || entry.canvasLayoutJSON != encodedCanvas || entry.plainTextPreview != preview || bridge.isDirty {
            entry.canvasLayoutJSON = encodedCanvas
            entry.bodyRichData = bridge.rtf()
            entry.plainTextPreview = preview
            entry.updatedAt = Date()
        }
        guard !entry.isDraft || entry.hasContent else { return true }
        guard saveContext() else { return false }
        bridge.isDirty = false
        return true
    }

    private func saveContext() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            saveError = true
            return false
        }
    }

    private func attemptSave() {
        canvas = canvas.clearingLocks(for: app.commerce.ownedStickerIDs())
        bridge.replace(canvas: canvas)
        if canvas.lockedItemIDs.isEmpty {
            close(reward: true)
        } else if persistNow() {
            showCheckout = true
        }
    }

    private func close(reward: Bool) {
        guard let entry else { return }
        if !reward && !entry.isDraft {
            canvas = canvas.removingLockedItems()
            bridge.replace(canvas: canvas)
        }
        guard persistNow() else { return }
        if entry.isDraft && !entry.hasContent {
            context.delete(entry)
            guard saveContext() else { return }
        } else if reward && entry.hasContent {
            if entry.isDraft {
                entry.isDraft = false
                guard saveContext() else { entry.isDraft = true; return }
            }
            let today = DateKeys.day(Date(), timeZone: .current)
            if !entry.rewardClaimed, entry.entryDateKey == today {
                let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
                let decision = app.commerce.reward(
                    entryID: entry.id.uuidString,
                    dateKey: entry.entryDateKey,
                    streakDays: JournalStore.streak(entries: entries),
                    alreadyClaimed: false
                )
                entry.rewardClaimed = true
                if !saveContext() { entry.rewardClaimed = false }
                if decision.totalFish > 0 {
                    app.showToast(app.commerce.remote == nil
                                  ? app.format("fish.gained", decision.totalFish) : app.text("fish.pending"))
                }
                Task { await app.commerce.flushRewards() }
            }
        }
        closing = true
        saveTask?.cancel()
        dismiss()
    }

    private func displayDate(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(parts[1])/\(parts[2])"
    }
}

enum ImageSizing {
    static func thumbnail(_ image: UIImage, maxEdge: CGFloat = 480) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, maxEdge / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.jpegData(withCompressionQuality: 0.72) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

final class ComposerBridge: ObservableObject {
    weak var view: ComposerView?
    var onChange: (() -> Void)?
    var isDirty = false

    func replace(canvas: CanvasDocument) { view?.setCanvas(canvas) }
    func rtf() -> Data? { view?.rtfData() }
    func plain() -> String { view?.textView.text ?? "" }
    func currentCanvas() -> CanvasDocument { view?.canvas ?? .empty }
    func toggleChecklist() { view?.toggleChecklist() }
    func insert(_ text: String) { view?.insert(text) }
    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        view?.applyTypography(face: face, size: size, spacing: spacing)
    }
}

struct ComposerRepresentable: UIViewRepresentable {
    let bridge: ComposerBridge
    let canvas: CanvasDocument
    let entry: JournalEntry
    let images: [String: UIImage]
    let placeholder: String

    func makeUIView(context: Context) -> ComposerView {
        let view = ComposerView()
        view.images = images
        view.placeholder.text = placeholder
        view.load(rtf: entry.bodyRichData, fallback: entry.plainTextPreview, canvas: canvas,
                  face: JournalTypeface(rawValue: entry.fontID) ?? .rounded, size: entry.fontSize, spacing: entry.lineSpacing)
        view.onChange = {
            bridge.isDirty = true
            bridge.onChange?()
        }
        bridge.view = view
        return view
    }

    func updateUIView(_ uiView: ComposerView, context: Context) {
        let changedImages = uiView.images != images
        uiView.images = images
        if !uiView.gestureActive, uiView.canvas != canvas || changedImages {
            uiView.setCanvas(canvas)
        }
    }
}

final class ComposerView: UIView, UITextViewDelegate, UIGestureRecognizerDelegate {
    let textView = UITextView(usingTextLayoutManager: true)
    let host = PassThroughView()
    let placeholder = UILabel()
    var canvas = CanvasDocument.empty
    var onChange: (() -> Void)?
    var gestureActive = false
    var images: [String: UIImage] = [:]
    private var pieces: [String: UIView] = [:]
    private var snapHaptic = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        textView.backgroundColor = .clear
        textView.delegate = self
        textView.font = UIFont.systemFont(ofSize: 16)
        textView.textColor = UIColor(named: "inkPrimary")
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 120, right: 12)
        textView.adjustsFontForContentSizeCategory = true
        host.backgroundColor = .clear
        addSubview(textView)
        placeholder.textColor = UIColor(named: "inkTertiary")
        placeholder.font = .preferredFont(forTextStyle: .body)
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.numberOfLines = 0
        placeholder.isAccessibilityElement = false
        placeholder.isUserInteractionEnabled = false
        addSubview(placeholder)
        addSubview(host)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        host.frame = bounds
        let availableWidth = max(0, bounds.width - 34)
        let fitting = placeholder.sizeThatFits(CGSize(width: availableWidth, height: .greatestFiniteMagnitude))
        placeholder.frame = CGRect(x: 17, y: 16, width: availableWidth, height: fitting.height)
        if !gestureActive { placePieces() }
    }

    func load(rtf: Data?, fallback: String, canvas: CanvasDocument, face: JournalTypeface, size: Double, spacing: Double) {
        if let rtf, let text = try? NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil), text.length > 0 {
            textView.attributedText = text
        } else {
            textView.text = fallback
        }
        placeholder.isHidden = !textView.text.isEmpty
        textView.accessibilityLabel = placeholder.text
        applyTypography(face: face, size: size, spacing: spacing)
        setCanvas(canvas)
    }

    func setCanvas(_ document: CanvasDocument) {
        canvas = document
        let ids = Set(document.items.map(\.id))
        for (id, view) in pieces where !ids.contains(id) {
            view.removeFromSuperview()
            pieces[id] = nil
        }
        for item in document.items {
            let view = pieces[item.id] ?? makePiece(item)
            pieces[item.id] = view
            if view.superview == nil { host.addSubview(view) }
        }
        placePieces()
        rasterizeIfNeeded()
    }

    func rtfData() -> Data? {
        try? textView.attributedText.data(from: NSRange(location: 0, length: textView.attributedText.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        let font = Self.font(face: face, size: size)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.paragraphSpacing = 12
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: UIColor(named: "inkPrimary") ?? .darkText,
            .paragraphStyle: style
        ]
        if textView.attributedText.length > 0 {
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            mutable.addAttributes([.font: font, .paragraphStyle: style], range: NSRange(location: 0, length: mutable.length))
            textView.attributedText = mutable
        }
    }

    func toggleChecklist() {
        let text = textView.text ?? ""
        let ns = text as NSString
        let range = textView.selectedRange
        let line = ns.lineRange(for: range)
        var lineText = ns.substring(with: line)
        if lineText.hasPrefix("- [ ] ") {
            lineText = "- [x] " + lineText.dropFirst(6)
        } else if lineText.hasPrefix("- [x] ") {
            lineText = "- [ ] " + lineText.dropFirst(6)
        } else {
            lineText = "- [ ] " + lineText
        }
        textView.textStorage.replaceCharacters(in: line, with: lineText)
        onChange?()
    }

    func insert(_ extra: String) {
        textView.insertText(extra)
        placeholder.isHidden = !textView.text.isEmpty
        onChange?()
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        rasterizeIfNeeded()
        onChange?()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { rasterizeIfNeeded() }
    func textViewDidEndEditing(_ textView: UITextView) { rasterizeIfNeeded() }

    private func rasterizeIfNeeded() {
        let typing = textView.isFirstResponder
        host.layer.shouldRasterize = typing
        host.layer.rasterizationScale = UIScreen.main.scale
    }

    private func makePiece(_ item: CanvasItem) -> UIView {
        let view = UIView()
        view.accessibilityIdentifier = item.id
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotate(_:)))
        pan.delegate = self
        pinch.delegate = self
        rotate.delegate = self
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(rotate)
        return view
    }

    private func decorate(_ view: UIView, item: CanvasItem) {
        view.subviews.forEach { $0.removeFromSuperview() }
        view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        let image = images[item.id] ?? UIImage(named: item.stickerId ?? "")
        if item.type == "polaroid_photo" {
            let card = UIView(frame: view.bounds)
            card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            card.backgroundColor = UIColor(named: "stickerBorderWhite")
            card.layer.cornerRadius = 8
            view.addSubview(card)
            if let id = item.attachmentId, let image = images[id] {
                let photo = UIImageView(image: image)
                photo.contentMode = .scaleAspectFill
                photo.clipsToBounds = true
                photo.frame = card.bounds.insetBy(dx: 8, dy: 8)
                photo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                card.addSubview(photo)
            }
        } else if item.type == "sticky_note" {
            let label = UILabel(frame: view.bounds.insetBy(dx: 8, dy: 8))
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.text = item.caption
            label.numberOfLines = 0
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = UIColor(named: "inkPrimary")
            view.backgroundColor = UIColor(named: "butterSoft")
            view.layer.cornerRadius = 8
            view.addSubview(label)
        } else if item.type == "washi_tape", image == nil {
            let tape = UIView(frame: view.bounds)
            tape.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            tape.backgroundColor = (UIColor(named: "accentSage") ?? .systemGreen).withAlphaComponent(0.72)
            tape.layer.cornerRadius = 4
            view.addSubview(tape)
        } else if let image {
            let imageView = UIImageView(image: image)
            imageView.frame = view.bounds
            imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            imageView.contentMode = .scaleAspectFit
            view.addSubview(imageView)
        } else {
            let label = UILabel(frame: view.bounds)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.text = item.stickerId
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = UIColor(named: "inkPrimary")
            label.backgroundColor = UIColor(named: "sageSoft")
            label.layer.cornerRadius = 12
            label.clipsToBounds = true
            view.addSubview(label)
        }
        if item.isPreviewLocked == true {
            view.alpha = 0.72
        } else {
            view.alpha = 1
        }
    }

    private func placePieces() {
        guard bounds.width > 0 else { return }
        for item in canvas.items.sorted(by: { $0.zIndex < $1.zIndex }) {
            guard let view = pieces[item.id] else { continue }
            host.bringSubviewToFront(view)
            let width = item.widthRatio * bounds.width
            let height = item.type == "polaroid_photo" ? width * 1.2 : (item.type == "washi_tape" ? width * 0.28 : width)
            view.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            view.center = CGPoint(x: item.x * bounds.width, y: item.y * bounds.height)
            view.transform = CGAffineTransform(rotationAngle: item.rotationDeg * .pi / 180)
            decorate(view, item: item)
        }
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard let view = gesture.view, bounds.width > 0, var item = item(for: view) else { return }
        gestureActive = gesture.state != .ended && gesture.state != .cancelled
        let translation = gesture.translation(in: self)
        view.center = CGPoint(x: view.center.x + translation.x, y: view.center.y + translation.y)
        gesture.setTranslation(.zero, in: self)
        if gesture.state == .ended || gesture.state == .cancelled {
            item.x = min(1, max(0, view.center.x / bounds.width))
            item.y = min(1, max(0, view.center.y / bounds.height))
            replace(item)
            gestureActive = false
            onChange?()
        }
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard let view = gesture.view, bounds.width > 0, var item = item(for: view) else { return }
        gestureActive = true
        let next = view.bounds.width * gesture.scale
        let ratio = min(0.8, max(0.12, next / bounds.width))
        item.widthRatio = ratio
        gesture.scale = 1
        if gesture.state == .ended || gesture.state == .cancelled {
            replace(item)
            gestureActive = false
            onChange?()
        } else {
            let scale = ratio * bounds.width / max(view.bounds.width, 1)
            view.bounds.size = CGSize(width: ratio * bounds.width, height: view.bounds.height * scale)
            update(item)
        }
    }

    @objc private func rotate(_ gesture: UIRotationGestureRecognizer) {
        guard let view = gesture.view, var item = item(for: view) else { return }
        gestureActive = true
        var degrees = item.rotationDeg + gesture.rotation * 180 / .pi
        if abs(degrees) < 2.5 {
            if abs(item.rotationDeg) >= 2.5 { snapHaptic.selectionChanged() }
            degrees = 0
        }
        gesture.rotation = 0
        item.rotationDeg = degrees
        view.transform = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        if gesture.state == .ended || gesture.state == .cancelled {
            replace(item)
            gestureActive = false
            onChange?()
        } else {
            update(item)
        }
    }

    private func item(for view: UIView) -> CanvasItem? {
        canvas.items.first { $0.id == view.accessibilityIdentifier }
    }

    private func replace(_ item: CanvasItem) {
        update(item)
        setCanvas(canvas)
    }

    private func update(_ item: CanvasItem) {
        if let index = canvas.items.firstIndex(where: { $0.id == item.id }) {
            canvas.items[index] = item
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func keyboard(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let local = convert(frame, from: nil)
        let overlap = max(0, bounds.maxY - local.minY)
        textView.contentInset.bottom = overlap + 12
        textView.verticalScrollIndicatorInsets.bottom = overlap
    }

    static func font(face: JournalTypeface, size: Double) -> UIFont {
        if face == .rounded {
            return UIFont.systemFont(ofSize: size, weight: .regular).rounded()
        }
        if let name = face.uiFontName, let font = UIFont(name: name, size: size) {
            return font
        }
        return UIFont.systemFont(ofSize: size)
    }
}

private extension UIFont {
    func rounded() -> UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

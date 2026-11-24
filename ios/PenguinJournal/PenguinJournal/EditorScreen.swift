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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entry: JournalEntry?
    @State private var canvas = CanvasDocument.empty
    @State private var bridge = ComposerBridge()
    @State private var undoStack = CanvasUndoStack()
    @State private var dictation = DictationService()
    @State private var penguinNoteService = EditorPenguinNoteService()
    @State private var soundPlayer = SoundPlayer.shared
    @State private var saveTask: Task<Void, Never>?
    @State private var showStickers = false
    @State private var showType = false
    @State private var showPaper = false
    @State private var showPrompts = false
    @State private var showMood = false
    @State private var showCheckout = false
    @State private var showTemplates = false
    @State private var showCombos = false
    @State private var showSounds = false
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
    @State private var customStickers: [CustomStickerEntry] = []
    @State private var showEditorPaywall = false
    @State private var ceremonyFishEarned: Int?
    @State private var ceremonyIsPending = false
    @State private var companionActivity: PenguinCompanionActivity = .idle
    @State private var companionResetTask: Task<Void, Never>?

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ZStack {
                PaperBackground(themeID: entry?.paperThemeId ?? PaperPolicy.freeThemeID)
                    .ignoresSafeArea()
                if let entry {
                    VStack(spacing: 0) {
                        if dictation.isListening {
                            dictationBanner
                        }
                        TextField(app.text("editor.titleField"), text: Binding(
                            get: { entry.title },
                            set: { entry.title = $0; scheduleSave() }
                        ))
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        ComposerRepresentable(
                            bridge: bridge,
                            canvas: canvas,
                            entry: entry,
                            images: attachmentImages.merging(stickerImages) { photo, _ in photo },
                            placeholder: app.text("editor.placeholder")
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                    .modifier(PagePeelOpenModifier(
                        reduceMotion: reduceMotion,
                        quietMode: app.penguin.state.quietMode
                    ))
                }
            }
            .navigationTitle(entry.map { displayDate($0.entryDateKey) } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { close(reward: false) }
                        .disabled(importingPhoto || purchasing || ceremonyFishEarned != nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("editor.done")) { attemptSave() }
                        .disabled(importingPhoto || purchasing || entry == nil || ceremonyFishEarned != nil)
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
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        HStack(spacing: 2) {
                            Button {
                                performUndo()
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .disabled(!undoStack.canUndo)
                            .accessibilityLabel(app.text("editor.undo"))

                            Button {
                                performRedo()
                            } label: {
                                Image(systemName: "arrow.uturn.forward")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .disabled(!undoStack.canRedo)
                            .accessibilityLabel(app.text("editor.redo"))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Palette.surface.opacity(0.94), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
                        .padding(.leading, 14)

                        Spacer()

                        PenguinCompanionView(activity: companionActivity)
                            .padding(.trailing, 14)
                    }
                    toolbar
                }
            }
        }
        .overlay {
            if let fish = ceremonyFishEarned, let entry {
                EditorSaveCeremonyView(
                    moodStickerId: entry.moodStickerId,
                    fishEarned: fish,
                    isRemotePending: ceremonyIsPending,
                    penguinNote: penguinNoteService.noteText
                ) {
                    finishDismiss()
                }
            }
            if app.isLocked { LockScreen() }
            if app.shield { Palette.canvas.ignoresSafeArea() }
        }
        .onAppear {
            app.editorOpen = true
            customStickers = EditorCustomStickerStore.shared.list()
            if entry == nil {
                load()
                soundPlayer.playSFX(.pagePeel, quietMode: app.penguin.state.quietMode)
            }
        }
        .onDisappear {
            app.editorOpen = false
            dictation.stop()
            soundPlayer.stopAmbient()
            saveTask?.cancel()
            persistNow()
        }
        .onChange(of: app.penguin.state.quietMode) { _, quiet in
            soundPlayer.syncQuietMode(quiet)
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
                showTemplates = false
                showCombos = false
                showSounds = false
                dictation.stop()
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                bridge.view?.endEditing(true)
                dictation.stop()
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .task(id: stickerSources) { await loadStickerImages() }
        .sheet(isPresented: Binding(
            get: {
                showEditorPaywall && !showType && !showPaper && !showPrompts
                    && !showCheckout && !showStickers && !showTemplates
            },
            set: { showEditorPaywall = $0 }
        )) { PaywallView() }
        .sheet(isPresented: $showLayers) {
            EditorLayersSheet(
                isPresented: $showLayers,
                items: canvas.items,
                onMoveLayer: moveLayer,
                onRemoveLayer: removeLayer
            )
        }
        .alert(app.text("editor.addNote"), isPresented: $showNote) {
            TextField(app.text("editor.note"), text: $noteText)
            Button(app.text("common.cancel"), role: .cancel) { noteText = "" }
            Button(app.text("common.save")) { addNote() }
        }
        .alert(app.text("editor.saveFailed"), isPresented: $saveError) {
            Button(app.text("common.close"), role: .cancel) {}
        }
        .sheet(isPresented: $showStickers) {
            EditorStickersSheet(
                isPresented: $showStickers,
                showPaywall: $showEditorPaywall,
                customStickers: customStickers,
                onSelectCatalogItem: { item, locked in addSticker(item, locked: locked) },
                onSelectCustomSticker: { custom in addCustomSticker(custom) },
                onImportCustomPNG: { item in await importCustomPNG(item) },
                onDeleteCustomSticker: { custom in
                    EditorCustomStickerStore.shared.delete(custom)
                    customStickers = EditorCustomStickerStore.shared.list()
                }
            )
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showTemplates) {
            TemplatePickerSheet(isPresented: $showTemplates, showPaywall: $showEditorPaywall) { template in
                applyTemplate(template)
            }
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showCombos) {
            EditorCombosSheet(
                isPresented: $showCombos,
                currentCanvas: canvas,
                onApplyCombo: { combo in applyCombo(combo) }
            )
        }
        .sheet(isPresented: $showSounds) {
            EditorSoundSheet(isPresented: $showSounds)
        }
        .sheet(isPresented: $showType) {
            EditorTypeSheet(entry: entry, showPaywall: $showEditorPaywall) { face, size, spacing in
                bridge.applyTypography(face: face, size: size, spacing: spacing)
                scheduleSave()
            }
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showPaper) {
            EditorPaperSheet(entry: entry, showPaywall: $showEditorPaywall) {
                scheduleSave()
            }
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showPrompts) {
            EditorPromptSheet(isPresented: $showPrompts, showPaywall: $showEditorPaywall) { text in
                bridge.insert(text)
                scheduleSave()
            }
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
        }
        .sheet(isPresented: $showMood) {
            EditorMoodSheet(
                isPresented: $showMood,
                entry: entry,
                onSelectOwnedMood: { scheduleSave() },
                onSelectLockedMood: { item in addSticker(item, locked: true) }
            )
        }
        .sheet(isPresented: $showCheckout) {
            EditorCheckoutSheet(
                isPresented: $showCheckout,
                showPaywall: $showEditorPaywall,
                purchasing: $purchasing,
                needed: packsNeedingPurchase(),
                onUnlocked: unlock,
                onRemoveLockedAndClose: {
                    undoStack.record(previous: canvas)
                    canvas = canvas.removingLockedItems()
                    bridge.replace(canvas: canvas)
                    showCheckout = false
                    close(reward: true)
                }
            )
            .sheet(isPresented: $showEditorPaywall) { PaywallView() }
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

    private var dictationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .foregroundStyle(Palette.coral)
            Text(dictation.liveTranscript.isEmpty ? app.text("editor.dictation.listening") : dictation.liveTranscript)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer()
            Button(app.text("editor.dictation.stop")) {
                dictation.stop()
            }
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.coral)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color("coralSoft").opacity(0.35))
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
                dictation.toggle(languageCode: app.languageCode) { delta in
                    bridge.insert(delta)
                    scheduleSave()
                }
                if case .unavailable(let key) = dictation.state {
                    app.showToast(app.text(key))
                }
            } label: {
                Image(systemName: dictation.isListening ? "mic.fill" : "mic")
                    .font(.body)
                    .foregroundStyle(dictation.isListening ? Palette.coral : Palette.ink)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(app.text("editor.dictation"))
            Menu {
                Button(app.text("editor.templates"), systemImage: "doc.richtext") { showTemplates = true }
                Button(app.text("editor.combos.title"), systemImage: "square.stack.3d.up") { showCombos = true }
                Button(app.text("editor.checklist"), systemImage: "checklist") {
                    bridge.toggleChecklist()
                    scheduleSave()
                }
                Button(app.text("editor.addNote"), systemImage: "note.text") { showNote = true }
                Button(app.text("editor.layers"), systemImage: "square.3.layers.3d") { showLayers = true }
                Button(app.text("editor.sound.title"), systemImage: soundPlayer.activeAmbient == nil ? "speaker.wave.2" : "speaker.wave.2.fill") {
                    showSounds = true
                }
                if EditorPenguinNoteService.isAvailable {
                    Toggle(app.text("editor.ai.toggle"), isOn: Binding(
                        get: { penguinNoteService.isOptedIn },
                        set: { penguinNoteService.isOptedIn = $0 }
                    ))
                }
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

    private func packsNeedingPurchase() -> [StickerPack] {
        let lockedKeys = Set(canvas.items.filter { $0.isPreviewLocked == true }.compactMap(\.stickerId))
        return app.commerce.catalog.filter { pack in
            !app.commerce.ownedPackIDs().contains(pack.id) && pack.items.contains { lockedKeys.contains($0.itemKey) }
        }
    }

    private func unlock(_ pack: StickerPack) {
        undoStack.record(previous: canvas)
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
        undoStack.reset()
        bridge.onBeforeCanvasMutation = {
            undoStack.record(previous: bridge.currentCanvas())
        }
        bridge.onTextActivity = {
            setCompanion(.typing, revertTo: .paused, after: .seconds(3))
        }
        bridge.onChange = {
            canvas = bridge.currentCanvas()
            scheduleSave()
        }
        if let key = initialStickerKey {
            addSticker(StickerItem(itemKey: key, isMoodEligible: false, sortOrder: 0, imageURL: nil),
                       locked: !app.commerce.ownedStickerIDs().contains(key))
        }
    }

    private func performUndo() {
        guard let restored = undoStack.undo(current: canvas) else { return }
        canvas = restored
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func performRedo() {
        guard let restored = undoStack.redo(current: canvas) else { return }
        canvas = restored
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func applyTemplate(_ template: JournalTemplate) {
        guard let entry else { return }
        undoStack.record(previous: canvas)
        if !PaperPolicy.isLocked(themeID: template.paperThemeId, isPro: app.commerce.isPro) {
            entry.paperThemeId = template.paperThemeId
        }
        entry.moodStickerId = template.moodStickerId
        let prompt = template.promptText(language: app.languageCode)
        if !prompt.isEmpty {
            let prefix = bridge.plain().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
            bridge.insert(prefix + prompt)
        }
        let owned = app.commerce.ownedStickerIDs()
        let baseZ = (canvas.items.map(\.zIndex).max() ?? 0) + 1
        for (offset, item) in template.canvas.items.enumerated() {
            var copy = item
            copy.id = UUID().uuidString
            copy.zIndex = baseZ + offset
            if let stickerId = copy.stickerId {
                copy.isPreviewLocked = !owned.contains(stickerId)
            }
            canvas.items.append(copy)
        }
        updateCanvas()
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
    }

    private func applyCombo(_ combo: SavedCollageCombo) {
        undoStack.record(previous: canvas)
        let owned = app.commerce.ownedStickerIDs()
        let baseZ = (canvas.items.map(\.zIndex).max() ?? 0) + 1
        var addedIDs: [String] = []
        for (offset, item) in combo.items.enumerated() {
            var copy = item
            copy.id = UUID().uuidString
            copy.zIndex = baseZ + offset
            if let stickerId = copy.stickerId, !stickerId.hasPrefix("custom_") {
                copy.isPreviewLocked = !owned.contains(stickerId)
            }
            canvas.items.append(copy)
            addedIDs.append(copy.id)
        }
        updateCanvas()
        for id in addedIDs {
            bridge.bouncePiece(id: id)
        }
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
    }

    private func addNote() {
        let caption = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        noteText = ""
        guard !caption.isEmpty else { return }
        undoStack.record(previous: canvas)
        let piece = CanvasItem(
            id: UUID().uuidString,
            type: "sticky_note",
            caption: caption,
            x: 0.58,
            y: 0.5,
            widthRatio: 0.38,
            rotationDeg: -4,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1
        )
        canvas.items.append(piece)
        updateCanvas()
        bridge.bouncePiece(id: piece.id)
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
    }

    private func moveLayer(_ id: String, front: Bool) {
        guard let index = canvas.items.firstIndex(where: { $0.id == id }) else { return }
        undoStack.record(previous: canvas)
        let depths = canvas.items.map(\.zIndex)
        canvas.items[index].zIndex = front ? (depths.max() ?? 0) + 1 : (depths.min() ?? 0) - 1
        updateCanvas()
    }

    private func removeLayer(_ item: CanvasItem) {
        undoStack.record(previous: canvas)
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
        undoStack.record(previous: canvas)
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
        bridge.bouncePiece(id: piece.id)
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
        scheduleSave()
    }

    private func addCustomSticker(_ custom: CustomStickerEntry) {
        undoStack.record(previous: canvas)
        let piece = CanvasItem(
            id: UUID().uuidString,
            type: "sticker",
            stickerId: "custom_\(custom.id)",
            stickerImageURL: custom.localSourceURI,
            x: 0.56,
            y: 0.34,
            widthRatio: 0.26,
            rotationDeg: -4,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1,
            isPreviewLocked: false
        )
        canvas.items.append(piece)
        bridge.replace(canvas: canvas)
        bridge.bouncePiece(id: piece.id)
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
        scheduleSave()
    }

    private func importCustomPNG(_ item: PhotosPickerItem) async {
        guard app.commerce.isPro else { showEditorPaywall = true; return }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        if let entry = EditorCustomStickerStore.shared.importImageData(data) {
            customStickers = EditorCustomStickerStore.shared.list()
            addCustomSticker(entry)
            showStickers = false
        }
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
        undoStack.record(previous: canvas)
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
        bridge.bouncePiece(id: piece.id)
        soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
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
            if source.hasPrefix("local-custom://") {
                if let image = EditorCustomStickerStore.shared.image(forURI: source) {
                    images[id] = image
                }
            } else if let data = await StickerImageCache.shared.data(for: source), let image = UIImage(data: data) {
                images[id] = image
            }
            if Task.isCancelled { return }
        }
        stickerImages = images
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
            finishDismiss()
            return
        }
        if reward && entry.hasContent {
            if entry.isDraft {
                entry.isDraft = false
                guard saveContext() else { entry.isDraft = true; return }
            }
            var fishEarned = 0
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
                fishEarned = decision.totalFish
                Task { await app.commerce.flushRewards() }
            }
            if fishEarned > 0 {
                soundPlayer.playSFX(.fishChime, quietMode: app.penguin.state.quietMode)
            }
            ceremonyIsPending = app.commerce.remote != nil
            companionActivity = .saved
            ceremonyFishEarned = fishEarned
            let bodyText = bridge.plain()
            let moodId = entry.moodStickerId
            Task {
                await penguinNoteService.generateNoteIfEnabled(
                    entryText: bodyText,
                    moodKey: moodId,
                    languageCode: app.languageCode
                )
            }
            return
        }
        finishDismiss()
    }

    private func setCompanion(
        _ activity: PenguinCompanionActivity,
        revertTo fallback: PenguinCompanionActivity,
        after delay: Duration
    ) {
        companionActivity = activity
        companionResetTask?.cancel()
        companionResetTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            companionActivity = fallback
        }
    }

    private func finishDismiss() {
        closing = true
        companionResetTask?.cancel()
        saveTask?.cancel()
        dictation.stop()
        soundPlayer.stopAmbient()
        dismiss()
    }

    private func displayDate(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(parts[1])/\(parts[2])"
    }
}

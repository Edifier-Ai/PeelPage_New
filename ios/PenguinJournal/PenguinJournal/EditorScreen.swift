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

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ZStack {
            PaperBackground(themeID: entry?.paperThemeId ?? PaperPolicy.freeThemeID)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                editorTopBar

                if let entry {
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            if dictation.isListening {
                                dictationBanner
                            }

                            TextField(app.text("editor.titleField"), text: Binding(
                                get: { entry.title },
                                set: { entry.title = $0; scheduleSave() }
                            ))
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.top, 12)
                            .padding(.bottom, 6)

                            ComposerRepresentable(
                                bridge: bridge,
                                canvas: canvas,
                                entry: entry,
                                images: attachmentImages.merging(stickerImages) { photo, _ in photo },
                                placeholder: app.text("editor.placeholder"),
                                reduceMotion: reduceMotion,
                                quietMode: quietMode
                            )
                            .padding(.horizontal, 10)
                        }

                        // Living writing penguin perched directly on the stitched canvas pencil pouch rim
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)

                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                PenguinCompanionView(
                                    activity: companionActivity,
                                    size: 98,
                                    showBubbleByDefault: true
                                )
                                .padding(.trailing, 14)
                                .offset(y: 26)
                                .zIndex(2)
                            }

                            pencilPouchToolbar
                                .zIndex(1)
                        }
                    }
                    .modifier(PagePeelOpenModifier(
                        reduceMotion: reduceMotion,
                        quietMode: quietMode
                    ))
                } else {
                    Spacer()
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
                soundPlayer.playSFX(.pagePeel, quietMode: quietMode)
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
                onSelectOwnedMood: {
                    PeelHaptics.selection(quietMode: quietMode)
                    soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
                    scheduleSave()
                },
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

    // MARK: - Clean Stationery Top Bar (Zero Truncation)

    private var editorTopBar: some View {
        let isBusy = importingPhoto || purchasing || ceremonyFishEarned != nil
        return HStack(spacing: 6) {
            // Left: translucent cream Close pill + overlapping die-cut mood penguin sticker stamp
            HStack(spacing: -8) {
                Button {
                    PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                    close(reward: false)
                } label: {
                    Text(app.text("common.close"))
                        .font(PeelTypography.body(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .padding(.leading, 14)
                        .padding(.trailing, 18)
                        .frame(minHeight: 38)
                        .background(Palette.paperCream.opacity(0.95), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1))
                        .shadow(color: Palette.shadow.opacity(0.10), radius: 4, x: 0, y: 2)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    showMood = true
                } label: {
                    StickerArtwork(
                        name: entry?.moodStickerId ?? "stk_mood_calm",
                        label: app.text("editor.mood"),
                        tint: Color(MoodCatalog.colorName(for: entry?.moodStickerId ?? "stk_mood_calm"))
                    )
                    .frame(width: 46, height: 46)
                    .rotationEffect(.degrees(-4))
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 3, x: 0, y: 2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .disabled(isBusy)
                .accessibilityLabel(app.text("editor.mood"))
            }

            Spacer(minLength: 4)

            // Center: handwritten date ("Nov 25, 2026")
            Text(entry.map { displayDate($0.entryDateKey) } ?? "")
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .layoutPriority(1)

            Spacer(minLength: 4)

            // Right: dusty-lavender StitchedPillButton ("Save" + golden fish coin)
            StitchedPillButton(
                app.text("editor.done"),
                role: .primary,
                compact: true,
                trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
            ) {
                attemptSave()
            }
            .disabled(isBusy || entry == nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background {
            Palette.paperCream.opacity(0.88)
                .overlay(PaperGrainOverlay(opacity: 0.035))
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.stitchLine.opacity(0.45))
                .frame(height: 0.8)
        }
    }

    // MARK: - Dictation Banner

    private var dictationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .foregroundStyle(Palette.coral)
            Text(dictation.liveTranscript.isEmpty ? app.text("editor.dictation.listening") : dictation.liveTranscript)
                .font(PeelTypography.body(size: 13.5))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer()
            Button(app.text("editor.dictation.stop")) {
                PeelHaptics.soft(quietMode: quietMode)
                dictation.stop()
            }
            .font(PeelTypography.body(size: 13.5, weight: .semibold))
            .foregroundStyle(Palette.coral)
            .frame(minHeight: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Palette.paperCream.opacity(0.95))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.coral.opacity(0.35))
                .frame(height: 1)
        }
    }

    // MARK: - Stitched Canvas Pencil Pouch Bottom Toolbar

    private var pencilPouchToolbar: some View {
        ZStack(alignment: .top) {
            // Illustrated stitched canvas zipper pouch background (full zipper & pocket rim uncropped)
            Group {
                if let pouchImage = UIImage(named: "obj_pencil_pouch") {
                    Image(uiImage: pouchImage)
                        .resizable()
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Palette.paperCream)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .inset(by: 4)
                                .strokeBorder(Palette.stitchLine, style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 152)
            .shadow(color: Palette.shadow.opacity(0.18), radius: 10, x: 0, y: -3)
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                // Upper pouch row: 6 die-cut colored-pencil sticker tools peeking out of the pocket seam
                HStack(spacing: 4) {
                    pouchToolSticker(.toolFont, tilt: -7, labelKey: "editor.font") {
                        showType = true
                    }

                    pouchToolSticker(.toolSticker, tilt: 5, labelKey: "editor.stickers") {
                        showStickers = true
                    }

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        StickerImageView(asset: .toolPhoto, size: CGSize(width: 46, height: 46), tiltDegrees: -4)
                            .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle())
                    .accessibilityLabel(app.text("editor.photo"))
                    .disabled(importingPhoto)

                    pouchToolSticker(.toolPaper, tilt: 7, labelKey: "editor.paper") {
                        showPaper = true
                    }

                    pouchToolSticker(.toolPrompt, tilt: -5, labelKey: "editor.prompt") {
                        showPrompts = true
                    }

                    // Retro die-cut microphone sticker for on-device dictation (NO black SF symbol)
                    Button {
                        PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
                        dictation.toggle(languageCode: app.languageCode) { delta in
                            bridge.insert(delta)
                            scheduleSave()
                        }
                        if case .unavailable(let key) = dictation.state {
                            app.showToast(app.text(key))
                        }
                    } label: {
                        ZStack {
                            if dictation.isListening {
                                Circle()
                                    .fill(Palette.coral.opacity(0.32))
                                    .frame(width: 48, height: 48)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Palette.coral.opacity(0.75), lineWidth: 1.5)
                                    )
                            }
                            StickerArtwork(
                                name: "stk_ui_mic_retro",
                                label: app.text("editor.dictation"),
                                tint: Palette.butterSoft
                            )
                            .frame(width: 44, height: 48)
                            .rotationEffect(.degrees(5))
                            .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle(selected: dictation.isListening))
                    .accessibilityLabel(app.text("editor.dictation"))
                }
                .padding(.horizontal, 18)
                .padding(.top, 26)

                // Lower stitched pouch pocket: stitched More drawer pill on left + wooden Undo/Redo on right
                HStack(spacing: 8) {
                    pouchMoreMenu

                    Spacer(minLength: 8)

                    HStack(spacing: 8) {
                        woodenPouchButton(
                            assetName: "stk_ui_undo_wood",
                            label: app.text("editor.undo"),
                            enabled: undoStack.canUndo
                        ) {
                            performUndo()
                        }

                        woodenPouchButton(
                            assetName: "stk_ui_redo_wood",
                            label: app.text("editor.redo"),
                            enabled: undoStack.canRedo
                        ) {
                            performRedo()
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.text("editor.pouch.label"))
    }

    private func pouchToolSticker(
        _ asset: UIStickerAsset,
        tilt: Double,
        labelKey: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            StickerImageView(asset: asset, size: CGSize(width: 46, height: 46), tiltDegrees: tilt)
                .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text(labelKey))
    }

    private func woodenPouchButton(
        assetName: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            action()
        } label: {
            StickerArtwork(name: assetName, label: label, tint: Palette.woodWarm)
                .frame(width: 38, height: 38)
                .shadow(color: Palette.shadow.opacity(enabled ? 0.20 : 0.06), radius: 2.5, x: 0, y: 1.5)
                .opacity(enabled ? 1.0 : 0.42)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var pouchMoreMenu: some View {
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
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(Palette.woodDark)
                        .frame(width: 4.5, height: 4.5)
                }
                if soundPlayer.activeAmbient != nil {
                    Circle()
                        .fill(Palette.waxSage)
                        .frame(width: 7, height: 7)
                        .padding(.leading, 2)
                }
            }
            .padding(.horizontal, 14)
            .frame(minWidth: 48, minHeight: 36)
            .background(Palette.paperCream.opacity(0.92), in: Capsule())
            .overlay(
                Capsule()
                    .inset(by: 2.5)
                    .strokeBorder(Palette.stitchLine.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3.5, 2.5]))
            )
            .overlay(Capsule().strokeBorder(Palette.woodDark.opacity(0.28), lineWidth: 0.8))
            .shadow(color: Palette.shadow.opacity(0.14), radius: 2.5, x: 0, y: 1.5)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(app.text("editor.more"))
    }

    // MARK: - Canvas & Persistence Logic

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
        bridge.onPieceDropped = {
            soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
            setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(1.8))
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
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
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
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
        bridge.view?.endEditing(true)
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
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return key }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        guard let date = cal.date(from: comps) else { return key }
        return date.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier: app.languageCode)))
    }
}

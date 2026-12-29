import PenguinCore
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct EditorScreen: View {
    let entryID: UUID
    var initialStickerKey: String? = nil
    var initialPromptText: String? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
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
    @State private var showShareCard = false
    @State private var showExportSheet = false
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
    @State private var ceremonyTopUpHint = 0
    @State private var ceremonyClaimableCount = 0
    @State private var companionActivity: PenguinCompanionActivity = .idle
    @State private var companionResetTask: Task<Void, Never>?
    @State private var showQuickStickerTray = false
    @State private var isKeyboardVisible = false
    @State private var isBodyFocused = false
    @FocusState private var isTitleFocused: Bool
    @State private var textUndoRevision = 0
    @State private var isBoldActive = false
    @State private var isItalicActive = false
    @State private var activePeelDrag: ActiveStickerPeelDrag?
    @State private var peelGestureLockedAsScroll = false
    @State private var tapJitterCounter = 0
    @State private var isPlacingText = false
    @State private var selectedPieceID: String?
    @State private var editingTextBoxID: String?
    @State private var showTextBoxFontSheet = false

    // Non-inverting stationery tokens for elements sitting directly on `obj_pencil_pouch`
    private static let pouchDarkInk = Color(red: 0.17, green: 0.14, blue: 0.12)
    private static let pouchLightPaper = Color(red: 0.985, green: 0.968, blue: 0.928)
    private static let pouchStitchTan = Color(red: 0.66, green: 0.56, blue: 0.45)
    private static let pouchWalnutDarkFill = Color(red: 0.245, green: 0.192, blue: 0.153)
    private static let pouchWalnutDarkInk = Color(red: 0.957, green: 0.922, blue: 0.855)
    private static let pouchWalnutDarkStitch = Color(red: 0.725, green: 0.608, blue: 0.482)

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var activeTextBoxItem: CanvasItem? {
        let targetID = editingTextBoxID ?? selectedPieceID
        guard let targetID,
              let item = canvas.items.first(where: { $0.id == targetID }),
              FreeTextMetrics.isTextItem(item) else {
            return nil
        }
        return item
    }

    private var isFormatBarVisible: Bool {
        isKeyboardVisible || isBodyFocused || isTitleFocused || editingTextBoxID != nil
    }

    private var bottomCanvasOverlayInset: CGFloat {
        if isFormatBarVisible {
            return 56
        }
        if isPlacingText {
            return 156
        }
        if activeTextBoxItem != nil {
            return 214
        }
        return showQuickStickerTray ? 252 : 156
    }

    private var composerBottomInset: CGFloat {
        if isFormatBarVisible {
            return 56
        }
        if isPlacingText {
            return 204
        }
        if activeTextBoxItem != nil {
            return 258
        }
        return showQuickStickerTray ? 296 : 204
    }

    private var selectionAccessibilityLabels: SelectionAccessibilityLabels {
        SelectionAccessibilityLabels(
            delete: app.text("editor.selection.delete"),
            bringToFront: app.text("editor.selection.bringFront"),
            resizeRotate: app.text("editor.selection.resizeRotate"),
            edit: app.text("editor.textBox.edit")
        )
    }

    var body: some View {
        let _ = app.commerce.snapshot
        applyPresentationModifiers(to: applyLifecycleModifiers(to: AnyView(editorRootContent)))
    }

    // Break SwiftUI's nested generic type depth so runtime metadata decoding stays bounded on device.
    private var editorRootContent: some View {
        ZStack {
            PaperBackground(themeID: entry?.paperThemeId ?? PaperPolicy.freeThemeID)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                AnyView(editorTopBar)

                if let entry {
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            if dictation.isListening {
                                AnyView(dictationBanner)
                            }

                            if isPlacingText {
                                AnyView(textPlacementBanner)
                            }

                            TextField(app.text("editor.titleField"), text: Binding(
                                get: { entry.title },
                                set: {
                                    entry.title = $0
                                    textUndoRevision &+= 1
                                    scheduleSave()
                                }
                            ))
                            .focused($isTitleFocused)
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.top, isFormatBarVisible ? 8 : 12)
                            .padding(.bottom, isFormatBarVisible ? 4 : 6)

                            ComposerRepresentable(
                                bridge: bridge,
                                canvas: canvas,
                                entry: entry,
                                images: attachmentImages.merging(stickerImages) { photo, _ in photo },
                                placeholder: app.text("editor.placeholder"),
                                freeTextPlaceholder: app.text("editor.textBox.placeholder"),
                                isPlacingText: isPlacingText,
                                bottomOverlayInset: composerBottomInset,
                                reduceMotion: reduceMotion,
                                quietMode: quietMode,
                                selectionLabels: selectionAccessibilityLabels
                            )
                            .padding(.horizontal, 10)
                        }

                        if isFormatBarVisible {
                            if let editingID = editingTextBoxID,
                               let editingItem = canvas.items.first(where: { $0.id == editingID && FreeTextMetrics.isTextItem($0) }) {
                                AnyView(freeTextKeyboardToolbar(for: editingItem))
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                                    .zIndex(3)
                            } else {
                                AnyView(compactKeyboardToolbar)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                                    .zIndex(3)
                            }
                        } else {
                            // Living writing penguin perched directly on the Quick Peel Tray / stitched canvas pencil pouch rim
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)

                                HStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    PenguinCompanionView(
                                        activity: companionActivity,
                                        size: (showQuickStickerTray && !isPlacingText && activeTextBoxItem == nil) ? 78 : 92,
                                        showBubbleByDefault: !showQuickStickerTray && !isPlacingText && activeTextBoxItem == nil
                                    )
                                    .padding(.trailing, 14)
                                    .offset(y: (showQuickStickerTray || activeTextBoxItem != nil) && !isPlacingText ? 12 : 24)
                                    .zIndex(2)
                                }

                                if !isPlacingText {
                                    if let selectedText = activeTextBoxItem {
                                        AnyView(selectedTextBoxStyleBar(for: selectedText))
                                            .padding(.horizontal, 10)
                                            .padding(.bottom, 6)
                                            .transition(.move(edge: .bottom).combined(with: .opacity))
                                            .zIndex(1.5)
                                    } else if showQuickStickerTray {
                                        AnyView(quickPeelStickerTray)
                                            .padding(.horizontal, 10)
                                            .padding(.bottom, 4)
                                            .transition(.move(edge: .bottom).combined(with: .opacity))
                                            .zIndex(1.5)
                                    }
                                }

                                AnyView(pencilPouchToolbar)
                                    .zIndex(1)
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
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

            if let drag = activePeelDrag {
                GeometryReader { geo in
                    let origin = geo.frame(in: .global).origin
                    AnyView(liftedStickerDragPreview(drag))
                        .position(
                            x: drag.globalLocation.x - origin.x,
                            y: (drag.globalLocation.y - 20) - origin.y
                        )
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(50)
            }
        }
        .overlay {
            if let fish = ceremonyFishEarned, let entry {
                EditorSaveCeremonyView(
                    moodStickerId: entry.moodStickerId,
                    fishEarned: fish,
                    isRemotePending: ceremonyIsPending,
                    penguinNote: penguinNoteService.noteText,
                    shortEntryTopUpHint: ceremonyTopUpHint,
                    claimableRewardCount: ceremonyClaimableCount,
                    onClaimRewards: ceremonyClaimableCount > 0 ? {
                        app.deepLinkSheet = "homequests"
                        finishDismiss()
                    } : nil
                ) {
                    finishDismiss()
                }
            }
            if app.isLocked { LockScreen() }
            if app.shield { Palette.canvas.ignoresSafeArea() }
        }
    }

    private func applyLifecycleModifiers(to content: AnyView) -> AnyView {
        AnyView(
            content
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
            soundPlayer.stopAmbient()
            dictation.stop()
            saveTask?.cancel()
            _ = persistNow()
            pruneOrphanedAttachments()
            if context.hasChanges {
                try? context.save()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            let endFrame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            guard endFrame.height > 72 else { return }
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                isKeyboardVisible = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                isKeyboardVisible = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidCloseUndoGroup)) { _ in
            textUndoRevision &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in
            textUndoRevision &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in
            textUndoRevision &+= 1
        }
        .onChange(of: isTitleFocused) { _, focused in
            if focused {
                bridge.selectPiece(id: nil)
            }
            textUndoRevision &+= 1
        }
        .onChange(of: dictation.errorNoticeCount) { _, _ in
            if let key = dictation.lastErrorKey {
                app.showToast(localizedDictationError(for: key))
            }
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
                showTextBoxFontSheet = false
                showPaper = false
                showPrompts = false
                showMood = false
                showCheckout = false
                showTemplates = false
                showCombos = false
                showSounds = false
                showShareCard = false
                showExportSheet = false
                setPlacingText(false)
                dismissKeyboard()
                dictation.stop()
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                dismissKeyboard()
                dictation.stop()
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .task(id: stickerSources) { await loadStickerImages() }
        )
    }

    private func applyPresentationModifiers(to content: AnyView) -> AnyView {
        let primarySheets = AnyView(
            content
        .sheet(isPresented: Binding(
            get: {
                showEditorPaywall && !showType && !showTextBoxFontSheet && !showPaper && !showPrompts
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
        .sheet(isPresented: $showShareCard) {
            if let entry {
                ShareCardSheet(initialKind: .journalPage, entry: entry)
            }
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(entry: entry)
        }
        .alert(app.text("editor.addNote"), isPresented: $showNote) {
            TextField(app.text("editor.note"), text: $noteText)
            Button(app.text("common.cancel"), role: .cancel) { noteText = "" }
            Button(app.text("common.save")) { addNote() }
        }
        .alert(app.text("editor.saveFailed"), isPresented: $saveError) {
            Button(app.text("common.close"), role: .cancel) {}
        }
        )
        return AnyView(
            primarySheets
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
        .sheet(isPresented: $showTextBoxFontSheet) {
            if let textItem = activeTextBoxItem {
                EditorTypeSheet(
                    entry: entry,
                    showPaywall: $showEditorPaywall,
                    initialFontID: textItem.fontID ?? entry?.fontID ?? "rounded",
                    initialFontSize: textItem.fontSize ?? entry?.fontSize ?? 16,
                    showLineSpacing: false
                ) { face, size, _ in
                    mutateTextBox(id: textItem.id) { item in
                        item.fontID = face.rawValue
                        item.fontSize = size
                    }
                }
                .sheet(isPresented: $showEditorPaywall) { PaywallView() }
            }
        }
        .sheet(isPresented: $showPaper) {
            EditorPaperSheet(
                entry: entry,
                showPaywall: $showEditorPaywall,
                onBeforeSelectPaper: { recordUndoSnapshot() },
                onSelectPaper: { scheduleSave() }
            )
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
                onBeforeSelectOwnedMood: { recordUndoSnapshot() },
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
                    recordUndoSnapshot()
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
        )
    }

    // MARK: - Clean Stationery Top Bar (Zero Truncation)

    private var editorTopBar: some View {
        let isBusy = importingPhoto || purchasing || ceremonyFishEarned != nil
        return HStack(spacing: 4) {
            // Left: translucent cream Close pill + overlapping die-cut mood penguin sticker stamp
            HStack(spacing: -8) {
                Button {
                    PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                    close(reward: false)
                } label: {
                    Text(app.text("common.close"))
                        .font(PeelTypography.body(size: 14.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, 12)
                        .padding(.trailing, 16)
                        .frame(minHeight: 38)
                        .background(Palette.paperCream.opacity(0.95), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1))
                        .shadow(color: Palette.shadow.opacity(0.10), radius: 4, x: 0, y: 2)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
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
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(-4))
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 3, x: 0, y: 2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .disabled(isBusy)
                .accessibilityLabel(app.text("editor.mood"))
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)

            Spacer(minLength: 4)

            // Center: handwritten date ("Nov 25, 2026") — compresses smoothly so Close & Save never truncate
            Text(entry.map { displayDate($0.entryDateKey) } ?? "")
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.62)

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
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .disabled(isBusy || entry == nil)
        }
        .padding(.horizontal, 12)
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

    // MARK: - Compact 44pt Paper Accessory Toolbar (Software OR Hardware Keyboard Active)

    private var boldLabel: String {
        let val = app.text("editor.format.bold")
        return val == "editor.format.bold" ? "Bold" : val
    }

    private var italicLabel: String {
        let val = app.text("editor.format.italic")
        return val == "editor.format.italic" ? "Italic" : val
    }

    private var canPerformCompactToolbarUndo: Bool {
        _ = textUndoRevision
        if isTitleFocused {
            return activeFirstResponderUndoManager()?.canUndo == true
        }
        if isBodyFocused || (bridge.view?.textView.isFirstResponder == true) {
            return bridge.canUndoBodyText
        }
        return undoStack.canUndo
    }

    private func performCompactToolbarUndo() {
        if isTitleFocused {
            activeFirstResponderUndoManager()?.undo()
            textUndoRevision &+= 1
            scheduleSave()
            return
        }
        if isBodyFocused || (bridge.view?.textView.isFirstResponder == true) {
            _ = bridge.undoBodyText()
            textUndoRevision &+= 1
            scheduleSave()
            return
        }
        performUndo()
    }

    private func activeFirstResponderUndoManager() -> UndoManager? {
        if let root = bridge.view?.window, let responder = Self.findFirstResponder(in: root) {
            return responder.undoManager
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                if let responder = Self.findFirstResponder(in: window) {
                    return responder.undoManager
                }
            }
        }
        return nil
    }

    private static func findFirstResponder(in view: UIView) -> UIResponder? {
        if view.isFirstResponder { return view }
        for subview in view.subviews {
            if let found = findFirstResponder(in: subview) {
                return found
            }
        }
        return nil
    }

    private var compactKeyboardToolbar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    compactBarButton(systemImage: "textformat.size", label: app.text("editor.font")) {
                        dismissKeyboard()
                        showType = true
                    }

                    if !isTitleFocused {
                        compactBarButton(systemImage: "bold", label: boldLabel, isActive: isBoldActive) {
                            bridge.toggleBold()
                            textUndoRevision &+= 1
                        }

                        compactBarButton(systemImage: "italic", label: italicLabel, isActive: isItalicActive) {
                            bridge.toggleItalic()
                            textUndoRevision &+= 1
                        }

                        compactBarButton(systemImage: "checklist", label: app.text("editor.checklist")) {
                            bridge.toggleChecklist()
                            textUndoRevision &+= 1
                            scheduleSave()
                        }
                    }

                    compactBarButton(systemImage: "character.textbox", label: app.text("editor.textBox.add")) {
                        startPlacingText()
                    }

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 34, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(importingPhoto)
                    .accessibilityLabel(app.text("editor.photo"))

                    compactBarButton(systemImage: "face.smiling", label: app.text("editor.stickers")) {
                        dismissKeyboard()
                        showStickers = true
                    }

                    Button {
                        toggleDictation()
                    } label: {
                        Image(systemName: dictation.isListening ? "waveform.circle.fill" : "mic.fill")
                            .font(.system(size: dictation.isListening ? 18 : 15.5, weight: .semibold))
                            .foregroundStyle(dictation.isListening ? Palette.coral : Palette.ink)
                            .frame(width: 34, height: 44)
                            .background {
                                if dictation.isListening {
                                    Circle()
                                        .fill(Palette.coral.opacity(0.18))
                                        .frame(width: 32, height: 32)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("editor.dictation"))
                }
            }

            if canPerformCompactToolbarUndo {
                compactBarButton(systemImage: "arrow.uturn.backward", label: app.text("editor.undo")) {
                    performCompactToolbarUndo()
                }
            }

            // Prominent Dismiss Keyboard pill button
            Button {
                PeelHaptics.soft(intensity: 0.45, quietMode: quietMode)
                dismissKeyboard()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .frame(minWidth: 42, minHeight: 34)
                .background(Palette.lavenderSoft.opacity(0.75), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Palette.lavender.opacity(0.55), lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("editor.keyboard.dismiss"))
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Palette.paperCream.opacity(0.97)
                PaperGrainOverlay(opacity: 0.04, seed: 41)
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Palette.stitchLine.opacity(0.55))
                .frame(height: 0.8)
        }
        .shadow(color: Palette.shadow.opacity(0.10), radius: 4, x: 0, y: -2)
    }

    // MARK: - Free Text Box Keyboard & Selection Style Bars

    private func freeTextKeyboardToolbar(for item: CanvasItem) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                freeTextStyleControls(for: item, includeEditButton: false)
                    .padding(.vertical, 2)
            }

            Button {
                toggleDictation()
            } label: {
                Image(systemName: dictation.isListening ? "waveform.circle.fill" : "mic.fill")
                    .font(.system(size: dictation.isListening ? 18 : 15.5, weight: .semibold))
                    .foregroundStyle(dictation.isListening ? Palette.coral : Palette.ink)
                    .frame(width: 34, height: 44)
                    .background {
                        if dictation.isListening {
                            Circle()
                                .fill(Palette.coral.opacity(0.18))
                                .frame(width: 32, height: 32)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("editor.dictation"))

            Button {
                PeelHaptics.soft(intensity: 0.45, quietMode: quietMode)
                dismissKeyboard()
            } label: {
                Text(app.text("common.done"))
                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(Palette.lavenderSoft.opacity(0.85), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Palette.lavender.opacity(0.6), lineWidth: 1)
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("common.done"))
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Palette.paperCream.opacity(0.97)
                PaperGrainOverlay(opacity: 0.04, seed: 47)
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Palette.stitchLine.opacity(0.55))
                .frame(height: 0.8)
        }
        .shadow(color: Palette.shadow.opacity(0.10), radius: 4, x: 0, y: -2)
    }

    private func selectedTextBoxStyleBar(for item: CanvasItem) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            freeTextStyleControls(for: item, includeEditButton: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .frame(height: 50)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Palette.paperCream.opacity(0.97))
                PaperGrainOverlay(opacity: 0.045, seed: 61)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.68), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
        )
        .shadow(color: Palette.shadow.opacity(0.14), radius: 7, x: 0, y: -2)
    }

    @ViewBuilder
    private func freeTextStyleControls(for item: CanvasItem, includeEditButton: Bool) -> some View {
        let backdrop = FreeTextBackdropStyle.resolved(for: item)
        let ink = FreeTextInkToken.resolved(for: item)
        let alignment = FreeTextAlignment.resolved(for: item)
        let currentSize = item.fontSize ?? entry?.fontSize ?? 16

        HStack(spacing: 6) {
            if includeEditButton {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    bridge.beginEditingTextBox(id: item.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12.5, weight: .bold))
                        Text(app.text("editor.textBox.edit"))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Palette.lavenderSoft.opacity(0.85), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // Backdrop style switcher chips
            HStack(spacing: 3) {
                ForEach(FreeTextBackdropStyle.allCases) { style in
                    let isSelected = backdrop == style
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        mutateTextBox(id: item.id) { target in
                            target.frameStyleId = style.rawValue
                        }
                    } label: {
                        Text(app.text(style.titleKey))
                            .font(PeelTypography.body(size: 11.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Palette.lavender : Palette.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(
                                isSelected ? Palette.lavenderSoft.opacity(0.8) : Palette.canvas.opacity(0.55),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isSelected ? Palette.lavender.opacity(0.65) : Palette.stitchLine.opacity(0.4),
                                    lineWidth: 0.9
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 20)

            // Ink color swatches
            HStack(spacing: 5) {
                ForEach(FreeTextInkToken.allCases) { token in
                    let isSelected = ink == token
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        mutateTextBox(id: item.id) { target in
                            target.textColorToken = token.rawValue
                        }
                    } label: {
                        Circle()
                            .fill(token.swiftUIColor)
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .strokeBorder(Palette.paperCream, lineWidth: isSelected ? 2 : 0.8)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.5), lineWidth: isSelected ? 2 : 0.8)
                                    .padding(-2)
                            )
                            .frame(width: 28, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 20)

            // Font size steppers + font picker
            compactBarButton(systemImage: "textformat.size.smaller", label: app.text("editor.size")) {
                mutateTextBox(id: item.id) { target in
                    target.fontSize = max(12, currentSize - 2)
                }
            }

            compactBarButton(systemImage: "textformat.size.larger", label: app.text("editor.size")) {
                mutateTextBox(id: item.id) { target in
                    target.fontSize = min(32, currentSize + 2)
                }
            }

            compactBarButton(systemImage: "textformat", label: app.text("editor.font")) {
                if editingTextBoxID != nil {
                    bridge.endEditingTextBox(removeIfEmpty: false, clearSelection: false)
                }
                showTextBoxFontSheet = true
            }

            compactBarButton(systemImage: "bold", label: boldLabel, isActive: item.isBold == true) {
                mutateTextBox(id: item.id) { target in
                    target.isBold = !(target.isBold ?? false)
                }
            }

            compactBarButton(systemImage: "italic", label: italicLabel, isActive: item.isItalic == true) {
                mutateTextBox(id: item.id) { target in
                    target.isItalic = !(target.isItalic ?? false)
                }
            }

            compactBarButton(systemImage: alignment.iconName, label: alignment.rawValue) {
                mutateTextBox(id: item.id) { target in
                    target.textAlignment = alignment.next.rawValue
                }
            }
        }
    }

    private var textPlacementBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.textbox")
                .foregroundStyle(Palette.lavender)
            Text(app.text("editor.textBox.placeHint"))
                .font(PeelTypography.body(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button(app.text("common.cancel")) {
                PeelHaptics.soft(quietMode: quietMode)
                setPlacingText(false)
            }
            .font(PeelTypography.body(size: 13.5, weight: .semibold))
            .foregroundStyle(Palette.lavender)
            .frame(minHeight: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Palette.lavenderSoft.opacity(0.65))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.lavender.opacity(0.4))
                .frame(height: 1)
        }
    }

    private func compactBarButton(
        systemImage: String,
        label: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15.5, weight: isActive ? .bold : .semibold))
                .foregroundStyle(isActive ? Palette.lavender : Palette.ink)
                .frame(width: 34, height: 34)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.lavenderSoft.opacity(0.78))
                    }
                }
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func dismissKeyboard() {
        bridge.endEditingTextBox()
        isTitleFocused = false
        isBodyFocused = false
        isKeyboardVisible = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        bridge.view?.endEditing(true)
    }

    private func setPlacingText(_ active: Bool) {
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
            isPlacingText = active
        }
        bridge.setPlacingTextMode(active)
    }

    private func startPlacingText() {
        PeelHaptics.selection(quietMode: quietMode)
        if isPlacingText {
            setPlacingText(false)
            return
        }
        dismissKeyboard()
        bridge.selectPiece(id: nil)
        setPlacingText(true)
    }

    private func placeFreeTextBox(at normalizedPoint: CGPoint) {
        setPlacingText(false)
        recordUndoSnapshot()
        let tapX = Double(normalizedPoint.x)
        let tapY = Double(normalizedPoint.y)
        let edgeRoom = min(tapX, 1.0 - tapX)
        let widthRatio = min(0.52, max(0.32, edgeRoom * 1.9))
        let halfW = widthRatio * 0.5
        let clampedX = min(1.0 - halfW - 0.03, max(halfW + 0.03, tapX))
        let clampedY = min(CanvasDocument.maxLongStripNormalizedY, max(0.06, tapY))
        let piece = CanvasItem.longStrip(
            id: UUID().uuidString,
            type: "text_box",
            frameStyleId: FreeTextBackdropStyle.plain.rawValue,
            caption: "",
            x: clampedX,
            y: clampedY,
            widthRatio: widthRatio,
            rotationDeg: 0,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1,
            fontID: entry?.fontID ?? "rounded",
            fontSize: entry?.fontSize ?? 16,
            textColorToken: FreeTextInkToken.ink.rawValue,
            textAlignment: FreeTextAlignment.leading.rawValue
        )
        canvas.items.append(piece)
        updateCanvas()
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        bridge.beginEditingTextBox(id: piece.id)
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [AnalyticsParamKey.toolType: "text_box"]
        )
    }

    private func mutateTextBox(id: String, _ mutate: (inout CanvasItem) -> Void) {
        bridge.updateTextBox(id: id, recordUndo: true, mutate: mutate)
        canvas = bridge.currentCanvas()
        scheduleSave()
    }

    private func toggleDictation() {
        let starting = (dictation.state == .idle)
        PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
        dictation.toggle(languageCode: app.languageCode) { delta in
            if isTitleFocused, let entry {
                entry.title += delta
                textUndoRevision &+= 1
            } else {
                bridge.insert(delta)
                textUndoRevision &+= 1
            }
            scheduleSave()
        }
        if starting {
            AnalyticsService.shared.track(
                AnalyticsEventName.editorToolUse,
                properties: [AnalyticsParamKey.toolType: "dictation"]
            )
        }
    }

    private func localizedDictationError(for key: String) -> String {
        let localized = app.text(key)
        if localized != key { return localized }
        if key == "editor.dictation.interrupted" {
            switch app.languageCode {
            case "zh": return "语音识别已中断，请重试"
            case "ja": return "音声認識が中断されました"
            case "ko": return "음성 인식이 중단되었습니다"
            case "de": return "Spracherkennung unterbrochen"
            case "fr": return "Reconnaissance vocale interrompue"
            case "es": return "Reconocimiento de voz interrumpido"
            default: return "Voice recognition interrupted"
            }
        }
        return localized
    }

    // MARK: - Dictation Banner

    private var dictationBanner: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "waveform")
                .foregroundStyle(Palette.coral)
            Text(dictation.liveTranscript.isEmpty ? app.text("editor.dictation.listening") : dictation.liveTranscript)
                .font(PeelTypography.body(size: 13.5))
                .foregroundStyle(Palette.ink)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button(app.text("editor.dictation.stop")) {
                PeelHaptics.soft(quietMode: quietMode)
                dictation.stop()
            }
            .font(PeelTypography.body(size: 13.5, weight: .semibold))
            .foregroundStyle(Palette.coral)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
            // Illustrated stitched canvas zipper pouch background (warm-dimmed in Dark Mode so it never glares)
            Group {
                if let pouchImage = UIImage(named: "obj_pencil_pouch") {
                    Image(uiImage: pouchImage)
                        .resizable()
                        .brightness(colorScheme == .dark ? -0.22 : 0)
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.76, green: 0.69, blue: 0.61) : .white)
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(colorScheme == .dark ? Color(red: 0.25, green: 0.21, blue: 0.18) : Self.pouchLightPaper)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .inset(by: 4)
                                .strokeBorder(Self.pouchStitchTan, style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 162)
            .shadow(color: Palette.shadow.opacity(0.18), radius: 10, x: 0, y: -3)
            .allowsHitTesting(false)

            VStack(spacing: 8) {
                // Upper pouch row: 6 die-cut colored-pencil sticker tools peeking out of the pocket seam
                HStack(spacing: 3) {
                    pouchToolSticker(.toolFont, tilt: -7, labelKey: "editor.font") {
                        if activeTextBoxItem != nil {
                            showTextBoxFontSheet = true
                        } else {
                            showType = true
                        }
                    }

                    pouchToolSticker(.toolSticker, tilt: showQuickStickerTray ? 0 : 5, selected: showQuickStickerTray && !isPlacingText && activeTextBoxItem == nil, labelKey: "editor.stickers") {
                        dismissKeyboard()
                        if isPlacingText {
                            setPlacingText(false)
                            showQuickStickerTray = true
                        } else if activeTextBoxItem != nil {
                            bridge.selectPiece(id: nil)
                            showQuickStickerTray = true
                        } else {
                            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                                showQuickStickerTray.toggle()
                            }
                        }
                        PeelHaptics.selection(quietMode: quietMode)
                        soundPlayer.playSFX(.stickerPeel, quietMode: quietMode)
                    }

                    let photoLabel = app.text("editor.photo")
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        VStack(spacing: 2) {
                            StickerImageView(asset: .toolPhoto, size: CGSize(width: 38, height: 38), tiltDegrees: -4)
                                .environment(\.colorScheme, .light)
                                .foregroundStyle(Self.pouchDarkInk)
                                .brightness(colorScheme == .dark ? -0.06 : 0)
                                .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
                            pouchToolCaption(photoLabel)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle())
                    .accessibilityLabel(photoLabel)
                    .disabled(importingPhoto)

                    pouchToolSticker(.toolPaper, tilt: 7, labelKey: "editor.paper") {
                        showPaper = true
                    }

                    pouchToolSticker(.toolPrompt, tilt: -5, labelKey: "editor.prompt") {
                        showPrompts = true
                    }

                    // Retro die-cut microphone sticker for on-device dictation
                    Button {
                        toggleDictation()
                    } label: {
                        VStack(spacing: 2) {
                            ZStack {
                                if dictation.isListening {
                                    Circle()
                                        .fill(Palette.coral.opacity(0.32))
                                        .frame(width: 40, height: 40)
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
                                .environment(\.colorScheme, .light)
                                .foregroundStyle(Self.pouchDarkInk)
                                .frame(width: 36, height: 38)
                                .rotationEffect(.degrees(5))
                                .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
                            }
                            pouchToolCaption(app.text("editor.dictationShort"), highlighted: dictation.isListening)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle(selected: dictation.isListening))
                    .accessibilityLabel(app.text("editor.dictation"))
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // Lower stitched pouch pocket: warm light paper More drawer + Add Free Text pill on left, wooden Undo/Redo on right
                HStack(spacing: 8) {
                    pouchMoreMenu

                    pouchAddTextPill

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
        selected: Bool = false,
        labelKey: String,
        badgeSymbol: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            VStack(spacing: 2) {
                ZStack(alignment: .bottomTrailing) {
                    StickerImageView(asset: asset, size: CGSize(width: 38, height: 38), tiltDegrees: tilt)
                        .environment(\.colorScheme, .light)
                        .foregroundStyle(Self.pouchDarkInk)
                        .brightness(colorScheme == .dark ? -0.06 : 0)
                        .shadow(color: Palette.shadow.opacity(selected ? 0.24 : 0.16), radius: selected ? 4 : 2.5, x: 0, y: 1.5)

                    if let badgeSymbol {
                        Image(systemName: badgeSymbol)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Self.pouchDarkInk)
                            .frame(width: 16, height: 16)
                            .background(
                                Circle()
                                    .fill(colorScheme == .dark ? Color(red: 0.88, green: 0.83, blue: 0.76) : Self.pouchLightPaper)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(Self.pouchStitchTan.opacity(0.95), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.16), radius: 1.5, x: 0, y: 1)
                            .offset(x: 3, y: 2)
                    }
                }

                pouchToolCaption(app.text(labelKey), highlighted: selected)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle(selected: selected))
        .accessibilityLabel(app.text(labelKey))
    }

    private func pouchToolCaption(_ title: String, highlighted: Bool = false) -> some View {
        let isDark = colorScheme == .dark
        let fill: Color = highlighted
            ? Palette.lavender
            : (isDark ? Self.pouchWalnutDarkFill.opacity(0.88) : Self.pouchLightPaper.opacity(0.88))
        let ink: Color = highlighted
            ? Palette.stickerWhite
            : (isDark ? Self.pouchWalnutDarkInk : Self.pouchDarkInk)
        return Text(title)
            .font(PeelTypography.body(size: 10, weight: .bold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(fill, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        highlighted ? Palette.lavender : (isDark ? Self.pouchWalnutDarkStitch.opacity(0.45) : Self.pouchStitchTan.opacity(0.45)),
                        lineWidth: 0.7
                    )
            )
    }

    // MARK: - Quick Peel Sticker Tray & Drag-to-Peel Placement

    private var quickPeelEntries: [QuickPeelPayload] {
        let owned = app.commerce.ownedStickerIDs()
        let quantities = app.commerce.ownedItemQuantities()
        let localGachaOwned = GachaLocalStore.ownedIDs(userID: app.commerce.currentUserId)
        var entries: [QuickPeelPayload] = customStickers.map { .custom($0) }
        let gachaStickers: [StickerItem] = app.commerce.items.compactMap { item in
            guard item.id.hasPrefix("gacha_"),
                  item.id != "gacha_antarctic_box",
                  (quantities[item.id] ?? 0) > 0 || localGachaOwned.contains(item.id) else {
                return nil
            }
            let assetKey = EditorStickersSheet.resolvedGachaAssetKey(for: item)
            return StickerItem(itemKey: assetKey, isMoodEligible: false, sortOrder: item.sortOrder, imageURL: nil)
        }
        entries.append(contentsOf: gachaStickers.map { .catalog($0, isLocked: false) })
        let allCatalogItems = app.commerce.catalog.flatMap(\.items)
        let ownedCatalog = allCatalogItems.filter { owned.contains($0.itemKey) }
        entries.append(contentsOf: ownedCatalog.map { .catalog($0, isLocked: false) })
        return entries
    }

    private var quickPeelStickerTray: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                WashiTapeStrip(style: .sageGrid, width: 22, height: 12, rotationDegrees: -6)
                    .allowsHitTesting(false)

                Text(app.text("editor.peelTray.hint"))
                    .font(PeelTypography.body(size: 12, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 4)

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    showStickers = true
                } label: {
                    let expandInk = colorScheme == .dark
                        ? Palette.waxSage
                        : Color(red: 0.19, green: 0.37, blue: 0.22)
                    HStack(spacing: 4) {
                        Text(app.text("editor.peelTray.all"))
                            .font(PeelTypography.body(size: 12, weight: .semibold))
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(expandInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Palette.sageSoft.opacity(colorScheme == .dark ? 0.94 : 0.78),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                expandInk.opacity(colorScheme == .dark ? 0.58 : 0.42),
                                lineWidth: 0.9
                            )
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("editor.peelTray.all"))

                Button {
                    PeelHaptics.soft(intensity: 0.45, quietMode: quietMode)
                    PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                        showQuickStickerTray = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Palette.canvas.opacity(0.65), in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("common.close"))
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(quickPeelEntries) { entry in
                        quickPeelCell(entry)
                    }
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        showStickers = true
                    } label: {
                        HStack(spacing: 5) {
                            StationerySparkleIcon(style: .lavender, size: 13)
                            Text(app.text("editor.tray.tryMarket"))
                                .font(PeelTypography.body(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Palette.lavender)
                        .padding(.horizontal, 12)
                        .frame(height: 52)
                        .background(Palette.lavenderSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Palette.lavender.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                    }
                    .buttonStyle(StickerPressStyle())
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .scrollDisabled(activePeelDrag != nil)
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Palette.paperCream.opacity(0.96))
                PaperGrainOverlay(opacity: 0.045, seed: 73)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.68), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
        )
        .shadow(color: Palette.shadow.opacity(0.14), radius: 7, x: 0, y: -2)
    }

    private func quickPeelCell(_ item: QuickPeelPayload) -> some View {
        let isBeingPeeled = activePeelDrag?.payload.id == item.id
        return Button {
            guard activePeelDrag == nil else { return }
            placeQuickPeelPayload(item, at: nil)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                quickPeelArtwork(item, size: 42)
                    .opacity(isBeingPeeled ? 0.22 : 1.0)
                    .scaleEffect(isBeingPeeled ? 0.88 : 1.0)

                if case .catalog(_, let isLocked) = item, isLocked {
                    Circle()
                        .fill(Palette.lavender)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(Palette.stickerWhite, lineWidth: 1))
                        .offset(x: 2, y: 2)
                }
            }
            .frame(width: 52, height: 52)
            .background(
                Palette.canvas.opacity(isBeingPeeled ? 0.35 : 0.72),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        Palette.stitchLine.opacity(isBeingPeeled ? 0.85 : 0.48),
                        style: StrokeStyle(lineWidth: 0.9, dash: isBeingPeeled ? [3, 2.5] : [])
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .simultaneousGesture(peelDragGesture(for: item))
        .accessibilityLabel(item.accessibilityName(app: app))
    }

    @ViewBuilder
    private func quickPeelArtwork(_ item: QuickPeelPayload, size: CGFloat) -> some View {
        switch item {
        case .catalog(let sticker, _):
            let isTape = sticker.itemKey.hasPrefix("tape_")
            if sticker.itemKey == "tape_sage_grid" {
                WashiTapeStrip(style: .sageGrid, width: size * 1.08, height: size * 0.44, rotationDegrees: -4)
            } else {
                StickerArtwork(
                    name: sticker.itemKey,
                    label: sticker.itemKey,
                    tint: Palette.sageSoft,
                    source: sticker.thumbnailURL ?? sticker.imageURL
                )
                .frame(width: isTape ? size * 1.15 : size, height: isTape ? size * 0.48 : size)
                .shadow(color: Palette.shadow.opacity(0.14), radius: 2, x: 0, y: 1.5)
            }
        case .custom(let custom):
            if let uiImage = EditorCustomStickerStore.shared.image(for: custom) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 2, x: 0, y: 1.5)
            } else {
                StickerImageView(asset: .toolSticker, size: CGSize(width: size, height: size))
            }
        }
    }

    private func liftedStickerDragPreview(_ drag: ActiveStickerPeelDrag) -> some View {
        let previewSide: CGFloat = drag.payload.isWashiTape ? 104 : 84
        return quickPeelArtwork(drag.payload, size: previewSide)
            .scaleEffect(reduceMotion || quietMode ? 1.04 : 1.14)
            .rotationEffect(.degrees(drag.dragTiltDegrees))
            .shadow(color: Palette.shadow.opacity(0.30), radius: 12, x: 3, y: 10)
    }

    private func peelDragGesture(for payload: QuickPeelPayload) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if activePeelDrag == nil {
                    guard !peelGestureLockedAsScroll else { return }
                    if abs(dx) > 14 && abs(dx) > abs(dy) * 1.15 {
                        peelGestureLockedAsScroll = true
                        return
                    }
                    // Start peeling once finger lifts upward off the wax backing rail
                    guard dy < -10 && abs(dy) >= abs(dx) * 0.72 else { return }
                    dismissKeyboard()
                    PeelHaptics.soft(intensity: 0.58, quietMode: quietMode)
                    soundPlayer.playSFX(.stickerPeel, quietMode: quietMode)
                    let baseTilt = payload.isWashiTape ? -3.0 : -6.0
                    activePeelDrag = ActiveStickerPeelDrag(
                        payload: payload,
                        globalLocation: value.location,
                        dragTiltDegrees: baseTilt
                    )
                } else if activePeelDrag?.payload.id == payload.id {
                    let dynamicTilt = min(14.0, max(-16.0, Double(dx * 0.08) - 5.0))
                    activePeelDrag?.globalLocation = value.location
                    activePeelDrag?.dragTiltDegrees = dynamicTilt
                }
            }
            .onEnded { value in
                peelGestureLockedAsScroll = false
                guard let active = activePeelDrag, active.payload.id == payload.id else { return }
                let dropVisualCenter = CGPoint(x: value.location.x, y: value.location.y - 20)
                activePeelDrag = nil

                if let normalized = bridge.normalizedCanvasPoint(
                    fromGlobal: dropVisualCenter,
                    visibleBottomInset: bottomCanvasOverlayInset
                ) {
                    placeQuickPeelPayload(payload, at: normalized)
                } else {
                    PeelHaptics.selection(quietMode: quietMode)
                }
            }
    }

    private func placeQuickPeelPayload(_ payload: QuickPeelPayload, at point: CGPoint?) {
        switch payload {
        case .catalog(let item, let isLocked):
            addSticker(item, locked: isLocked, at: point)
        case .custom(let entry):
            addCustomSticker(entry, at: point)
        }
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
                .environment(\.colorScheme, .light)
                .foregroundStyle(Self.pouchDarkInk)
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

    private var moreMenuSoundTitle: String {
        let raw = app.text("editor.sound.title")
        if raw.count > 18 {
            return app.text("editor.sound.ambient")
        }
        return raw
    }

    private var pouchAddTextPill: some View {
        let isDark = colorScheme == .dark
        let pillFill: Color = if isPlacingText {
            Palette.lavender
        } else {
            isDark ? Self.pouchWalnutDarkFill : Self.pouchLightPaper
        }
        let inkColor: Color = if isPlacingText {
            Palette.stickerWhite
        } else {
            isDark ? Self.pouchWalnutDarkInk : Self.pouchDarkInk
        }
        let stitchStroke: Color = if isPlacingText {
            Palette.stickerWhite.opacity(0.72)
        } else {
            isDark ? Self.pouchWalnutDarkStitch.opacity(0.78) : Self.pouchStitchTan.opacity(0.88)
        }
        let outerStroke: Color = isDark
            ? Color.black.opacity(0.45)
            : Self.pouchDarkInk.opacity(0.24)

        return Button {
            startPlacingText()
        } label: {
            HStack(spacing: 5) {
                StickerImageView(
                    asset: .toolFont,
                    size: CGSize(width: 21, height: 21),
                    tiltDegrees: -10
                )
                .environment(\.colorScheme, .light)
                .shadow(color: Color.black.opacity(isDark ? 0.28 : 0.12), radius: 1.5, x: 0, y: 1)

                Text(app.text("editor.textBox.add"))
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(inkColor)
            .padding(.leading, 9)
            .padding(.trailing, 13)
            .frame(minHeight: 36)
            .background(pillFill, in: Capsule())
            .overlay(
                Capsule()
                    .inset(by: 2.5)
                    .strokeBorder(stitchStroke, style: StrokeStyle(lineWidth: 1, dash: [3.5, 2.5]))
            )
            .overlay(Capsule().strokeBorder(outerStroke, lineWidth: 0.9))
            .shadow(color: Color.black.opacity(isDark ? 0.28 : 0.14), radius: 2.5, x: 0, y: 1.5)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle(selected: isPlacingText))
        .accessibilityLabel(app.text("editor.textBox.add"))
    }

    @ViewBuilder
    private var handDrawnPouchDrawerButtonArt: some View {
        let isDark = colorScheme == .dark
        let woodTop = isDark
            ? Color(red: 0.45, green: 0.34, blue: 0.25)
            : Color(red: 0.87, green: 0.71, blue: 0.51)
        let woodBottom = isDark
            ? Color(red: 0.30, green: 0.22, blue: 0.16)
            : Color(red: 0.75, green: 0.56, blue: 0.37)
        let rimInk = isDark
            ? Color(red: 0.16, green: 0.11, blue: 0.08)
            : Color(red: 0.37, green: 0.25, blue: 0.16)
        let threadColor = isDark
            ? Self.pouchWalnutDarkInk
            : Color(red: 0.99, green: 0.97, blue: 0.92)
        let dieCutBorder = isDark
            ? Color(red: 0.86, green: 0.80, blue: 0.71)
            : Color(red: 0.99, green: 0.98, blue: 0.95)

        ZStack(alignment: .topTrailing) {
            ZStack {
                Circle()
                    .fill(dieCutBorder)
                    .frame(width: 38, height: 38)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [woodTop, woodBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay(
                        Circle()
                            .strokeBorder(rimInk, lineWidth: 1.3)
                    )
                    .overlay(
                        Circle()
                            .inset(by: 3.6)
                            .strokeBorder(rimInk.opacity(0.55), lineWidth: 0.9)
                    )

                // Hand-stitched four-hole wooden stationery button threads
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let d: CGFloat = 4.2
                    let holes = [
                        CGPoint(x: c.x - d, y: c.y - d),
                        CGPoint(x: c.x + d, y: c.y - d),
                        CGPoint(x: c.x - d, y: c.y + d),
                        CGPoint(x: c.x + d, y: c.y + d)
                    ]
                    for pt in holes {
                        let holeRect = CGRect(x: pt.x - 1.9, y: pt.y - 1.9, width: 3.8, height: 3.8)
                        ctx.fill(Path(ellipseIn: holeRect), with: .color(rimInk.opacity(0.85)))
                    }
                    var stitchA = Path()
                    stitchA.move(to: holes[0])
                    stitchA.addLine(to: holes[3])
                    var stitchB = Path()
                    stitchB.move(to: holes[1])
                    stitchB.addLine(to: holes[2])
                    let stroke = StrokeStyle(lineWidth: 1.85, lineCap: .round)
                    ctx.stroke(stitchA, with: .color(threadColor), style: stroke)
                    ctx.stroke(stitchB, with: .color(threadColor), style: stroke)
                }
                .frame(width: 24, height: 24)
            }
            .shadow(color: Color.black.opacity(isDark ? 0.30 : 0.18), radius: 2.5, x: 0, y: 1.5)

            if soundPlayer.activeAmbient != nil {
                Circle()
                    .fill(Palette.waxSage)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(dieCutBorder, lineWidth: 1.2))
                    .offset(x: 1, y: -1)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }

    private var pouchMoreMenu: some View {
        Menu {
            Button(app.text("editor.more.shareCard"), systemImage: "sparkles.rectangle.stack") {
                persistNow()
                showShareCard = true
            }
            Button(app.text("editor.more.export"), systemImage: "square.and.arrow.up") {
                persistNow()
                showExportSheet = true
            }

            Divider()

            Button(app.text("editor.templates"), systemImage: "doc.richtext") { showTemplates = true }
            Button(app.text("editor.combos.title"), systemImage: "square.stack.3d.up") { showCombos = true }
            Button(app.text("editor.checklist"), systemImage: "checklist") {
                bridge.toggleChecklist()
                scheduleSave()
            }
            Button(app.text("editor.textBox.add"), systemImage: "character.textbox") { startPlacingText() }
            Button(app.text("editor.addNote"), systemImage: "note.text") { showNote = true }
            Button(app.text("editor.layers"), systemImage: "square.3.layers.3d") { showLayers = true }
            Button(moreMenuSoundTitle, systemImage: soundPlayer.activeAmbient == nil ? "speaker.wave.2" : "speaker.wave.2.fill") {
                showSounds = true
            }
            if EditorPenguinNoteService.isAvailable {
                Toggle(app.text("editor.ai.toggle"), isOn: Binding(
                    get: { penguinNoteService.isOptedIn },
                    set: { penguinNoteService.isOptedIn = $0 }
                ))
            }

            Divider()

            Button(app.text("editor.delete"), systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: {
            handDrawnPouchDrawerButtonArt
        }
        .menuOrder(.fixed)
        .accessibilityLabel(app.text("editor.more"))
    }

    // MARK: - Canvas & Persistence Logic

    private func allOwnedStickerKeys() -> Set<String> {
        var owned = app.commerce.ownedStickerIDs()
        let quantities = app.commerce.ownedItemQuantities()
        let gachaOwned = GachaLocalStore.ownedIDs(userID: app.commerce.currentUserId)
        for item in app.commerce.items where item.id.hasPrefix("gacha_") && item.id != "gacha_antarctic_box" {
            if (quantities[item.id] ?? 0) > 0 || gachaOwned.contains(item.id) {
                owned.insert(EditorStickersSheet.resolvedGachaAssetKey(for: item))
            }
        }
        for postcard in app.penguin.state.postcards {
            let landmarkID = String(postcard.split(separator: ":", maxSplits: 1).first ?? "")
            if let assetKey = AdventureCatalog.landmark(id: landmarkID)?.postcardAssetKey {
                owned.insert(assetKey)
            }
        }
        for custom in customStickers {
            owned.insert("custom_\(custom.id)")
        }
        return owned
    }

    private func currentUndoSnapshot(using overrideCanvas: CanvasDocument? = nil) -> EditorUndoSnapshot {
        EditorUndoSnapshot(
            canvas: overrideCanvas ?? canvas,
            paperThemeId: entry?.paperThemeId ?? PaperPolicy.freeThemeID,
            moodStickerId: entry?.moodStickerId ?? "stk_mood_calm"
        )
    }

    private func recordUndoSnapshot(using overrideCanvas: CanvasDocument? = nil) {
        undoStack.record(previous: currentUndoSnapshot(using: overrideCanvas))
    }

    private func applyUndoSnapshot(_ snapshot: EditorUndoSnapshot) {
        canvas = snapshot.canvas
        if let entry {
            entry.paperThemeId = snapshot.paperThemeId
            entry.moodStickerId = snapshot.moodStickerId
        }
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func packsNeedingPurchase() -> [StickerPack] {
        let lockedKeys = Set(canvas.items.filter { $0.isPreviewLocked == true }.compactMap(\.stickerId))
        return app.commerce.catalog.filter { pack in
            !app.commerce.ownedPackIDs().contains(pack.id) && pack.items.contains { lockedKeys.contains($0.itemKey) }
        }
    }

    private func unlock(_ pack: StickerPack) {
        recordUndoSnapshot()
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
        let isExistingEntry = entry.isRecorded || (entry.hasContent && initialStickerKey == nil)
        showQuickStickerTray = !isExistingEntry
        attachmentImages = photoImages(entry)
        canvas = CanvasDocument.decodeLongStrip(entry.canvasLayoutJSON)
            .clearingLocks(for: allOwnedStickerKeys())
        undoStack.reset()
        bridge.onBeforeCanvasMutation = {
            recordUndoSnapshot(using: bridge.currentCanvas())
        }
        bridge.onDeletePiece = { _ in
            // Keep attachment bytes alive during the session so Undo restores Polaroid photos intact;
            // truly orphaned attachments are pruned only on final editor close/disappear.
        }
        bridge.onTextActivity = {
            textUndoRevision &+= 1
            setCompanion(.typing, revertTo: .paused, after: .seconds(3))
        }
        bridge.onPieceDropped = {
            soundPlayer.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
            setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(1.8))
        }
        bridge.onEditingChanged = { focused in
            if focused {
                isTitleFocused = false
            }
            textUndoRevision &+= 1
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                isBodyFocused = focused
            }
        }
        bridge.onFormattingChanged = { bold, italic in
            isBoldActive = bold
            isItalicActive = italic
        }
        bridge.onSelectionChanged = { selectedID in
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                selectedPieceID = selectedID
            }
        }
        bridge.onFreeTextEditingChanged = { editingID in
            if editingID != nil {
                isTitleFocused = false
            }
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                editingTextBoxID = editingID
            }
        }
        bridge.onPlaceTextAtPoint = { point in
            placeFreeTextBox(at: point)
        }
        bridge.onChange = {
            canvas = bridge.currentCanvas()
            textUndoRevision &+= 1
            scheduleSave()
        }
        if let promptText = initialPromptText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !promptText.isEmpty,
           !entry.hasContent,
           entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry.title = promptText
        }
        if let key = initialStickerKey {
            addSticker(StickerItem(itemKey: key, isMoodEligible: false, sortOrder: 0, imageURL: nil),
                       locked: !allOwnedStickerKeys().contains(key))
        }
    }

    private func pruneOrphanedAttachments() {
        guard let entry else { return }
        let activeCanvas = bridge.view != nil ? bridge.currentCanvas() : canvas
        let referencedIDs = Set(activeCanvas.items.compactMap(\.attachmentId))
        for attachment in entry.attachments ?? [] where !referencedIDs.contains(attachment.id.uuidString) {
            attachmentImages[attachment.id.uuidString] = nil
            context.delete(attachment)
        }
    }

    private func performUndo() {
        bridge.endEditingTextBox(removeIfEmpty: false)
        guard let restored = undoStack.undo(current: currentUndoSnapshot()) else { return }
        applyUndoSnapshot(restored)
    }

    private func performRedo() {
        bridge.endEditingTextBox(removeIfEmpty: false)
        guard let restored = undoStack.redo(current: currentUndoSnapshot()) else { return }
        applyUndoSnapshot(restored)
    }

    private func applyTemplate(_ template: JournalTemplate) {
        guard let entry else { return }
        recordUndoSnapshot()
        if !PaperPolicy.isLocked(themeID: template.paperThemeId, isPro: app.commerce.isPro) {
            entry.paperThemeId = template.paperThemeId
        }
        entry.moodStickerId = template.moodStickerId
        let prompt = template.promptText(language: app.languageCode)
        if !prompt.isEmpty {
            let prefix = bridge.plain().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
            bridge.insert(prefix + prompt)
        }
        let owned = allOwnedStickerKeys()
        let baseZ = (canvas.items.map(\.zIndex).max() ?? 0) + 1
        let pageOffsetY = floor(max(0, bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset) - 0.55))
        for (offset, item) in template.canvas.items.enumerated() {
            var copy = item
            copy.id = UUID().uuidString
            copy.y = min(CanvasDocument.maxLongStripNormalizedY, max(0.08, item.y + pageOffsetY))
            copy.zIndex = baseZ + offset
            if let stickerId = copy.stickerId {
                copy.isPreviewLocked = !owned.contains(stickerId)
            }
            canvas.items.append(copy)
        }
        updateCanvas()
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [
                AnalyticsParamKey.toolType: "template",
                AnalyticsParamKey.templateID: template.id
            ]
        )
    }

    private func applyCombo(_ combo: SavedCollageCombo) {
        recordUndoSnapshot()
        let owned = allOwnedStickerKeys()
        let baseZ = (canvas.items.map(\.zIndex).max() ?? 0) + 1
        let pageOffsetY = floor(max(0, bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset) - 0.55))
        var addedIDs: [String] = []
        for (offset, item) in combo.items.enumerated() {
            var copy = item
            copy.id = UUID().uuidString
            copy.y = min(CanvasDocument.maxLongStripNormalizedY, max(0.08, item.y + pageOffsetY))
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
        recordUndoSnapshot()
        let viewportY = bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset)
        let spot = nextJitteredPlacement(baseX: 0.58, baseY: viewportY, baseRotation: -4)
        let piece = CanvasItem.longStrip(
            id: UUID().uuidString,
            type: "sticky_note",
            caption: caption,
            x: spot.x,
            y: spot.y,
            widthRatio: 0.38,
            rotationDeg: spot.rotation,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1
        )
        canvas.items.append(piece)
        updateCanvas()
        bridge.selectPiece(id: piece.id)
        bridge.bouncePiece(id: piece.id)
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [AnalyticsParamKey.toolType: "sticky_card"]
        )
    }

    private func moveLayer(_ id: String, front: Bool) {
        guard let index = canvas.items.firstIndex(where: { $0.id == id }) else { return }
        recordUndoSnapshot()
        let depths = canvas.items.map(\.zIndex)
        canvas.items[index].zIndex = front ? (depths.max() ?? 0) + 1 : (depths.min() ?? 0) - 1
        updateCanvas()
    }

    private func removeLayer(_ item: CanvasItem) {
        recordUndoSnapshot()
        canvas.items.removeAll { $0.id == item.id }
        if selectedPieceID == item.id {
            bridge.selectPiece(id: nil)
        }
        updateCanvas()
    }

    private func updateCanvas() {
        bridge.replace(canvas: canvas)
        scheduleSave()
    }

    private func nextJitteredPlacement(baseX: Double, baseY: Double, baseRotation: Double) -> (x: Double, y: Double, rotation: Double) {
        let index = tapJitterCounter
        tapJitterCounter += 1
        if index == 0 && canvas.items.isEmpty {
            return (baseX, baseY, baseRotation)
        }
        let offsetsX: [Double] = [0.0, -0.14, 0.11, -0.22, 0.06, -0.09, 0.15]
        let offsetsY: [Double] = [0.0, 0.06, 0.11, -0.05, 0.14, -0.07, 0.04]
        let rotDeltas: [Double] = [0.0, 7.0, -5.0, 9.0, -8.0, 4.0, -6.0]
        let slot = index % offsetsX.count
        let clampedX = min(0.84, max(0.16, baseX + offsetsX[slot]))
        let clampedY = min(CanvasDocument.maxLongStripNormalizedY, max(0.10, baseY + offsetsY[slot]))
        return (clampedX, clampedY, baseRotation + rotDeltas[slot])
    }

    private func addSticker(_ item: StickerItem, locked: Bool, at dropPoint: CGPoint? = nil) {
        recordUndoSnapshot()
        let kind = item.itemKey.hasPrefix("tape_") ? "washi_tape" : "sticker"
        let viewportY = bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset)
        let defaultSpot = nextJitteredPlacement(baseX: 0.62, baseY: viewportY, baseRotation: -6)
        let targetX = dropPoint.map { Double($0.x) } ?? defaultSpot.x
        let targetY = dropPoint.map { Double($0.y) } ?? defaultSpot.y
        let targetRot = dropPoint != nil ? Double.random(in: -7...7) : defaultSpot.rotation
        let piece = CanvasItem.longStrip(
            id: UUID().uuidString,
            type: kind,
            stickerId: item.itemKey,
            stickerImageURL: app.commerce.stickerItem(item.itemKey)?.imageURL ?? item.imageURL,
            x: targetX,
            y: targetY,
            widthRatio: kind == "washi_tape" ? 0.34 : 0.26,
            rotationDeg: targetRot,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1,
            isPreviewLocked: locked
        )
        canvas.items.append(piece)
        bridge.replace(canvas: canvas)
        bridge.selectPiece(id: piece.id)
        bridge.bouncePiece(id: piece.id)
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
        scheduleSave()
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [
                AnalyticsParamKey.toolType: kind,
                AnalyticsParamKey.lockedPreview: locked ? "true" : "false"
            ]
        )
    }

    private func addCustomSticker(_ custom: CustomStickerEntry, at dropPoint: CGPoint? = nil) {
        recordUndoSnapshot()
        let viewportY = bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset)
        let defaultSpot = nextJitteredPlacement(baseX: 0.56, baseY: viewportY, baseRotation: -4)
        let targetX = dropPoint.map { Double($0.x) } ?? defaultSpot.x
        let targetY = dropPoint.map { Double($0.y) } ?? defaultSpot.y
        let targetRot = dropPoint != nil ? Double.random(in: -6...6) : defaultSpot.rotation
        let pieceID = UUID().uuidString
        if let customImage = EditorCustomStickerStore.shared.image(for: custom) {
            stickerImages[pieceID] = customImage
            bridge.view?.images = attachmentImages.merging(stickerImages) { photo, _ in photo }
        }
        let piece = CanvasItem.longStrip(
            id: pieceID,
            type: "sticker",
            stickerId: "custom_\(custom.id)",
            stickerImageURL: custom.localSourceURI,
            x: targetX,
            y: targetY,
            widthRatio: 0.26,
            rotationDeg: targetRot,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1,
            isPreviewLocked: false
        )
        canvas.items.append(piece)
        bridge.replace(canvas: canvas)
        bridge.selectPiece(id: piece.id)
        bridge.bouncePiece(id: piece.id)
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
        scheduleSave()
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [AnalyticsParamKey.toolType: "custom_sticker"]
        )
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
        let activeAttachmentIDs = Set(canvas.items.compactMap(\.attachmentId))
        let photos = (entry.attachments ?? []).filter {
            $0.mediaType == "photo" && activeAttachmentIDs.contains($0.id.uuidString)
        }.count
        guard PhotoPolicy.canAddPhoto(existingPhotoCount: photos, isPro: app.commerce.isPro) else {
            photoNote = true
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let thumb = ImageSizing.thumbnail(image) else {
            return
        }
        recordUndoSnapshot()
        let attachment = JournalMediaAttachment()
        attachment.originalData = image.jpegData(compressionQuality: 0.86)
        attachment.thumbnailData = thumb
        attachment.aspectRatio = Double(image.size.width / max(image.size.height, 1))
        attachment.entry = entry
        context.insert(attachment)
        let viewportY = bridge.suggestedViewportY(visibleBottomInset: bottomCanvasOverlayInset)
        let spot = nextJitteredPlacement(baseX: 0.44, baseY: viewportY, baseRotation: 3)
        let piece = CanvasItem.longStrip(
            id: UUID().uuidString,
            type: "polaroid_photo",
            attachmentId: attachment.id.uuidString,
            frameStyleId: "frame_cream_tape",
            caption: "",
            x: spot.x,
            y: spot.y,
            widthRatio: 0.46,
            rotationDeg: spot.rotation,
            zIndex: (canvas.items.map(\.zIndex).max() ?? 0) + 1
        )
        canvas.items.append(piece)
        attachmentImages[attachment.id.uuidString] = UIImage(data: thumb)
        bridge.view?.images = attachmentImages.merging(stickerImages) { photo, _ in photo }
        updateCanvas()
        bridge.selectPiece(id: piece.id)
        bridge.bouncePiece(id: piece.id)
        PeelHaptics.soft(quietMode: quietMode)
        soundPlayer.playSFX(.stickerDrop, quietMode: quietMode)
        setCompanion(.stickerAdded, revertTo: .idle, after: .seconds(2))
        AnalyticsService.shared.track(
            AnalyticsEventName.editorToolUse,
            properties: [AnalyticsParamKey.toolType: "image"]
        )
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

    private func hasSubstantiveDraftContent(_ entry: JournalEntry, activeCanvas: CanvasDocument) -> Bool {
        let referencedAttachmentIDs = Set(activeCanvas.items.compactMap(\.attachmentId))
        let hasActiveAttachment = (entry.attachments ?? []).contains {
            referencedAttachmentIDs.contains($0.id.uuidString)
        }
        return !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bridge.plain().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || entry.moodStickerId != "stk_mood_calm"
            || !entry.activities.isEmpty
            || !entry.tags.isEmpty
            || hasActiveAttachment
            || !activeCanvas.removingLockedItems().items.isEmpty
            || entry.rewardClaimed
    }

    @discardableResult
    private func persistNow() -> Bool {
        guard !closing, let entry, bridge.view != nil else { return false }
        bridge.syncActiveFreeTextIfNeeded()
        canvas = bridge.currentCanvas()
        if entry.isDraft && !hasSubstantiveDraftContent(entry, activeCanvas: canvas) {
            return true
        }
        let encodedCanvas = CanvasDocument.encodeLongStrip(canvas)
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
        dismissKeyboard()
        bridge.selectPiece(id: nil)
        canvas = canvas.clearingLocks(for: allOwnedStickerKeys())
        bridge.replace(canvas: canvas)
        if canvas.lockedItemIDs.isEmpty {
            close(reward: true)
        } else if persistNow() {
            showCheckout = true
        }
    }

    private func close(reward: Bool) {
        guard let entry else { return }
        if !reward {
            // Strip unpurchased preview stickers on Close for both drafts and recorded entries so blank pages
            // where the user merely tried a locked sticker never persist as leftover locked drafts.
            canvas = canvas.clearingLocks(for: allOwnedStickerKeys()).removingLockedItems()
            bridge.replace(canvas: canvas)
            entry.canvasLayoutJSON = CanvasDocument.encodeLongStrip(canvas)
        }
        pruneOrphanedAttachments()
        guard persistNow() else { return }
        let seededPrompt = initialPromptText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isUnmodifiedSeededDraft = !seededPrompt.isEmpty
            && entry.isDraft
            && entry.title.trimmingCharacters(in: .whitespacesAndNewlines) == seededPrompt
            && entry.plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && entry.moodStickerId == "stk_mood_calm"
            && entry.activities.isEmpty
            && entry.tags.isEmpty
            && (entry.attachments ?? []).isEmpty
            && canvas.items.isEmpty
            && !entry.rewardClaimed
        if entry.isDraft && (!hasSubstantiveDraftContent(entry, activeCanvas: canvas) || (!reward && isUnmodifiedSeededDraft)) {
            context.delete(entry)
            guard saveContext() else { return }
            finishDismiss()
            return
        }
        if context.hasChanges {
            guard saveContext() else { return }
        }
        if reward && entry.hasContent {
            if entry.isDraft {
                entry.isDraft = false
                guard saveContext() else { entry.isDraft = true; return }
            }
            var fishEarned = 0
            var topUpHint = 0
            let today = DateKeys.day(Date(), timeZone: .current)
            let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
            let jarRecords = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
            if !entry.rewardClaimed, entry.entryDateKey == today {
                let activePhotoCount = canvas.items.filter { $0.attachmentId != nil && $0.isPreviewLocked != true }.count
                let activeFreeTextCount = canvas.items.filter {
                    ($0.type == "text_box" || $0.type == "sticky_note")
                        && !($0.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }.count
                let isFullEligible = JournalContentPolicy.isFullJournalEligible(
                    title: entry.title,
                    body: bridge.plain(),
                    photoCount: activePhotoCount,
                    freeTextBoxCount: activeFreeTextCount
                )
                let entryKind: JournalEntryKind = isFullEligible ? .fullJournal : .quickCheckIn
                let decision = app.commerce.reward(
                    entryID: entry.id.uuidString,
                    dateKey: entry.entryDateKey,
                    streakDays: JournalStore.streak(
                        entries: entries,
                        jarRecords: jarRecords,
                        userID: app.commerce.currentUserId
                    ),
                    alreadyClaimed: false,
                    entryKind: entryKind
                )
                if isFullEligible {
                    entry.rewardClaimed = true
                    if !saveContext() { entry.rewardClaimed = false }
                } else {
                    let topUpBase = max(0, app.commerce.rules.dailyFirstJournalFish - app.commerce.rules.quickCheckInFish)
                    let mult = app.commerce.isPro ? app.commerce.rules.proFishMultiplier : 1.0
                    topUpHint = min(app.commerce.remainingJournalFishToday(), Int((Double(topUpBase) * mult).rounded()))
                }
                let energizedBonus = decision.totalFish > 0
                    ? app.penguin.grantEnergizedJournalBonusIfEligible(dateKey: entry.entryDateKey)
                    : 0
                fishEarned = decision.totalFish + energizedBonus
            }
            ceremonyTopUpHint = topUpHint
            ceremonyClaimableCount = ProgressLocalStore.unclaimedRewardCount(
                entries: entries,
                jarRecords: jarRecords,
                commerce: app.commerce,
                penguinState: app.penguin.state
            )
            penguinNoteService.clear()
            ceremonyIsPending = false
            companionActivity = .saved
            ceremonyFishEarned = fishEarned
            AnalyticsService.shared.track(
                AnalyticsEventName.journalSave,
                properties: [
                    AnalyticsParamKey.elementCount: "\(canvas.items.count)",
                    AnalyticsParamKey.fishEarned: "\(fishEarned)",
                    AnalyticsParamKey.isPro: app.commerce.isPro ? "true" : "false",
                    AnalyticsParamKey.paperID: entry.paperThemeId
                ]
            )
            let firstJournalKey = "peel.ios.adjust.firstJournalTracked"
            if !UserDefaults.standard.bool(forKey: firstJournalKey) {
                UserDefaults.standard.set(true, forKey: firstJournalKey)
                AdjustAttributionManager.shared.trackEvent(key: AdjustAttributionManager.eventFirstJournalSave)
            }
            if fishEarned > 0 {
                Task { @MainActor in
                    await app.commerce.flushRewards()
                    ceremonyIsPending = app.commerce.hasPendingUnsyncedJournalReward()
                }
            }
            let linearBody = bridge.plain().trimmingCharacters(in: .whitespacesAndNewlines)
            let canvasText = entry.canvasTextSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyText = [linearBody, canvasText].filter { !$0.isEmpty }.joined(separator: "\n")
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
        soundPlayer.stopAmbient()
        dictation.stop()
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

private enum QuickPeelPayload: Equatable, Identifiable {
    case catalog(StickerItem, isLocked: Bool)
    case custom(CustomStickerEntry)

    var id: String {
        switch self {
        case .catalog(let item, _): return "cat_\(item.itemKey)"
        case .custom(let entry): return "cus_\(entry.id)"
        }
    }

    var isWashiTape: Bool {
        if case .catalog(let item, _) = self {
            return item.itemKey.hasPrefix("tape_")
        }
        return false
    }

    @MainActor
    func accessibilityName(app: AppModel) -> String {
        switch self {
        case .catalog(let item, _):
            if item.isMoodEligible {
                return app.text(MoodLibrary.nameKey(for: item.itemKey))
            }
            return item.itemKey.replacingOccurrences(of: "stk_", with: "").replacingOccurrences(of: "_", with: " ")
        case .custom:
            return app.text("editor.customStickers.title")
        }
    }
}

private struct ActiveStickerPeelDrag: Equatable {
    let payload: QuickPeelPayload
    var globalLocation: CGPoint
    var dragTiltDegrees: Double
}

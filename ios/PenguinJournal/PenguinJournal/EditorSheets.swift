import PenguinCore
import PhotosUI
import SwiftUI
import UIKit

struct EditorStickersSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @Binding var showPaywall: Bool
    let customStickers: [CustomStickerEntry]
    let onSelectCatalogItem: (StickerItem, Bool) -> Void
    let onSelectCustomSticker: (CustomStickerEntry) -> Void
    let onImportCustomPNG: (PhotosPickerItem) async -> Void
    let onDeleteCustomSticker: (CustomStickerEntry) -> Void
    @State private var pngItem: PhotosPickerItem?

    var body: some View {
        let owned = app.commerce.ownedStickerIDs()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    customStickerSection
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 12)], spacing: 12) {
                        ForEach(app.commerce.catalog) { pack in
                            ForEach(pack.items) { item in
                                Button {
                                    onSelectCatalogItem(item, !owned.contains(item.itemKey))
                                    isPresented = false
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
                }
                .padding(16)
            }
            .navigationTitle(app.text("editor.stickers"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
        }
        .onChange(of: pngItem) { _, item in
            guard let item else { return }
            Task {
                await onImportCustomPNG(item)
                pngItem = nil
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var customStickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(app.text("editor.customStickers.title"))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if app.commerce.isPro {
                    PhotosPicker(selection: $pngItem, matching: .images) {
                        Label(app.text("editor.customStickers.import"), systemImage: "plus.circle.fill")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Palette.sage)
                    }
                    .frame(minHeight: 44)
                } else {
                    Button {
                        showPaywall = true
                    } label: {
                        Label(app.text("editor.customStickers.pro"), systemImage: "crown.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Palette.lavender)
                    }
                    .frame(minHeight: 44)
                }
            }
            if !customStickers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(customStickers) { entry in
                            Button {
                                onSelectCustomSticker(entry)
                                isPresented = false
                            } label: {
                                if let uiImage = EditorCustomStickerStore.shared.image(for: entry) {
                                    Image(uiImage: uiImage)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 64, height: 64)
                                        .padding(4)
                                        .background(Palette.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(app.text("common.delete"), role: .destructive) {
                                    onDeleteCustomSticker(entry)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct EditorTypeSheet: View {
    @Environment(AppModel.self) private var app
    let entry: JournalEntry?
    @Binding var showPaywall: Bool
    let onApplyTypography: (JournalTypeface, Double, Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(app.text("editor.font")).font(.system(.title3, design: .rounded).weight(.semibold))
            ForEach(JournalTypeface.allCases) { face in
                let locked = FontPolicy.isLocked(fontID: face.rawValue, isPro: app.commerce.isPro)
                Button {
                    guard !locked else { showPaywall = true; return }
                    entry?.fontID = face.rawValue
                    onApplyTypography(face, entry?.fontSize ?? 16, entry?.lineSpacing ?? 8)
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
            Slider(
                value: Binding(
                    get: { entry?.fontSize ?? 16 },
                    set: {
                        entry?.fontSize = $0
                        let face = JournalTypeface(rawValue: entry?.fontID ?? "rounded") ?? .rounded
                        onApplyTypography(face, $0, entry?.lineSpacing ?? 8)
                    }
                ),
                in: 14...24,
                step: 1
            )
            Text(app.text("editor.spacing"))
            Slider(
                value: Binding(
                    get: { entry?.lineSpacing ?? 8 },
                    set: {
                        entry?.lineSpacing = $0
                        let face = JournalTypeface(rawValue: entry?.fontID ?? "rounded") ?? .rounded
                        onApplyTypography(face, entry?.fontSize ?? 16, $0)
                    }
                ),
                in: 4...16,
                step: 1
            )
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}

struct EditorPaperSheet: View {
    @Environment(AppModel.self) private var app
    let entry: JournalEntry?
    @Binding var showPaywall: Bool
    let onSelectPaper: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("editor.paper")).font(.system(.title3, design: .rounded).weight(.semibold))
            ForEach(PaperTheme.allCases) { paper in
                let locked = PaperPolicy.isLocked(themeID: paper.rawValue, isPro: app.commerce.isPro)
                Button {
                    guard !locked else {
                        app.showToast(app.text("editor.paperLocked"))
                        showPaywall = true
                        return
                    }
                    entry?.paperThemeId = paper.rawValue
                    onSelectPaper()
                } label: {
                    HStack {
                        PaperBackground(themeID: paper.rawValue)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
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
}

struct EditorPromptSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @Binding var showPaywall: Bool
    let onInsertPrompt: (String) -> Void

    var body: some View {
        List {
            ForEach(Array(PromptCard.keys.enumerated()), id: \.offset) { index, key in
                let locked = PromptPolicy.isLocked(index: index, isPro: app.commerce.isPro)
                Button {
                    guard !locked else {
                        app.showToast(app.text("editor.promptLocked"))
                        showPaywall = true
                        return
                    }
                    onInsertPrompt("\n\(app.text(key))\n")
                    isPresented = false
                } label: {
                    HStack {
                        Text(app.text(key))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if locked { Text("Pro").foregroundStyle(Palette.lavender) }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct EditorMoodSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    let entry: JournalEntry?
    let onSelectOwnedMood: () -> Void
    let onSelectLockedMood: (StickerItem) -> Void

    var body: some View {
        let moods = app.commerce.catalog.flatMap(\.items).filter(\.isMoodEligible)
        let owned = app.commerce.ownedStickerIDs()
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 12) {
                ForEach(moods) { item in
                    Button {
                        guard owned.contains(item.itemKey) else {
                            onSelectLockedMood(item)
                            isPresented = false
                            return
                        }
                        entry?.moodStickerId = item.itemKey
                        isPresented = false
                        onSelectOwnedMood()
                    } label: {
                        VStack {
                            StickerArtwork(
                                name: item.itemKey,
                                label: app.text(MoodLibrary.nameKey(for: item.itemKey)),
                                tint: Color("glacierSoft")
                            )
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
}

struct EditorCheckoutSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @Binding var showPaywall: Bool
    @Binding var purchasing: Bool
    let needed: [StickerPack]
    let onUnlocked: (StickerPack) -> Void
    let onRemoveLockedAndClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                                onUnlocked(pack)
                            } else if result.block == .proRequired {
                                showPaywall = true
                            } else {
                                app.showToast(app.text("shop.insufficient"))
                            }
                        }
                    }
                    .buttonStyle(PaperButtonStyle())
                    .disabled(purchasing || quote.block == .insufficientFish || quote.block == .unavailable)
                    if !app.commerce.isPro {
                        Button(app.text("checkout.pro")) { showPaywall = true }
                            .buttonStyle(PaperButtonStyle(role: .quiet))
                    }
                }
                .padding(.vertical, 4)
            }
            Button(app.text("checkout.remove")) {
                onRemoveLockedAndClose()
            }
            .buttonStyle(PaperButtonStyle(role: .quiet))
            .disabled(purchasing)
            Button(app.text("common.cancel")) { isPresented = false }
                .buttonStyle(PaperButtonStyle(role: .quiet))
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(purchasing)
    }
}

struct EditorLayersSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    let items: [CanvasItem]
    let onMoveLayer: (String, Bool) -> Void
    let onRemoveLayer: (CanvasItem) -> Void

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty {
                    Text(app.text("editor.layersEmpty")).foregroundStyle(Palette.inkSecondary)
                }
                ForEach(items.sorted { $0.zIndex > $1.zIndex }) { item in
                    Menu {
                        Button(app.text("editor.front")) { onMoveLayer(item.id, true) }
                        Button(app.text("editor.back")) { onMoveLayer(item.id, false) }
                        Button(app.text("common.delete"), role: .destructive) { onRemoveLayer(item) }
                    } label: {
                        Label(layerTitle(item), systemImage: "ellipsis.circle")
                    }
                }
            }
            .navigationTitle(app.text("editor.layers"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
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
}

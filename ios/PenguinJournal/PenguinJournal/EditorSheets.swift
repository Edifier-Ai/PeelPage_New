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

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var ownedGachaShopItems: [ShopItem] {
        let quantities = app.commerce.ownedItemQuantities()
        let localOwned = GachaLocalStore.ownedIDs(userID: app.commerce.currentUserId)
        return app.commerce.items.filter { item in
            item.id.hasPrefix("gacha_")
                && item.id != "gacha_antarctic_box"
                && ((quantities[item.id] ?? 0) > 0 || localOwned.contains(item.id))
        }
    }

    static func resolvedGachaAssetKey(for item: ShopItem) -> String {
        if !item.assetKey.isEmpty, UIImage(named: item.assetKey) != nil {
            return item.assetKey
        }
        switch item.id {
        case "gacha_aurora_seal": return "stk_item_gacha_seal"
        case "gacha_snow_globe": return "stk_item_gacha_globe"
        case "gacha_polaroid_aurora": return "stk_item_gacha_frame"
        case "gacha_crown_penguin": return "stk_item_gacha_crown"
        case "gacha_ice_tea", "gacha_aurora_tea": return "stk_item_gacha_tea"
        case "gacha_star_lantern": return "stk_decor_slot_lantern"
        case "gacha_knit_hat": return "stk_outfit_head_knit"
        case "gacha_crystal_igloo": return "stk_decor_slot_aurora_charm"
        case "gacha_igloo_teapot": return "stk_item_gacha_teapot"
        case "gacha_aurora_muffin": return "stk_item_gacha_muffin"
        case "gacha_wooden_sled": return "stk_item_gacha_sled"
        case "gacha_message_bottle": return "stk_item_gacha_bottle"
        case "gacha_sailor_collar": return "stk_outfit_neck_sailor"
        case "gacha_music_carousel": return "stk_item_gacha_carousel"
        case "gacha_celestial_orrery": return "stk_item_gacha_orrery"
        case "gacha_aurora_wings": return "stk_outfit_aura_aurora"
        default: return item.assetKey.isEmpty ? item.id : item.assetKey
        }
    }

    private var gachaSectionTitle: String {
        let key = "editor.gachaStickers.title"
        let localized = app.text(key)
        if localized != key { return localized }
        switch app.languageCode {
        case "zh": return "扭蛋珍藏贴纸"
        case "ja": return "ガチャコレクション"
        case "ko": return "가챠 컬렉션"
        case "de": return "Gacha-Schätze"
        case "fr": return "Trésors Gacha"
        case "es": return "Tesoros Gacha"
        default: return "Gacha Keepsakes"
        }
    }

    var body: some View {
        let owned = app.commerce.ownedStickerIDs()
        let ownedPacks = app.commerce.ownedPackIDs()
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        customStickerSection

                        if !ownedGachaShopItems.isEmpty {
                            gachaKeepsakesSection
                        }

                        ForEach(app.commerce.catalog) { pack in
                            let isPackOwned = ownedPacks.contains(pack.id)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Text(pack.title(language: app.languageCode))
                                        .font(PeelTypography.cardTitle)
                                        .foregroundStyle(Palette.ink)
                                    Spacer()
                                    if isPackOwned {
                                        Text(app.text("editor.owned"))
                                            .font(PeelTypography.body(size: 11.5, weight: .semibold))
                                            .foregroundStyle(Palette.waxSage)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3)
                                            .background(Palette.sageSoft, in: Capsule())
                                    }
                                }

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 12)], spacing: 12) {
                                    ForEach(pack.items) { item in
                                        let isOwned = isPackOwned || owned.contains(item.itemKey)
                                        Button {
                                            PeelHaptics.soft(quietMode: quietMode)
                                            onSelectCatalogItem(item, !isOwned)
                                            isPresented = false
                                        } label: {
                                            VStack(spacing: 6) {
                                                StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Palette.sageSoft)
                                                    .frame(width: 68, height: 68)
                                                    .shadow(color: Palette.shadow.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
                                                if !isOwned {
                                                    Text(app.text("editor.preview"))
                                                        .font(PeelTypography.body(size: 11, weight: .semibold))
                                                        .foregroundStyle(Palette.inkSecondary)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.7)
                                                }
                                            }
                                            .padding(8)
                                            .frame(maxWidth: .infinity, minHeight: isOwned ? 86 : 96)
                                            .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                                            )
                                        }
                                        .buttonStyle(StickerPressStyle())
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(app.text("editor.stickers"))
            .navigationBarTitleDisplayMode(.inline)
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
    private var gachaKeepsakesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(gachaSectionTitle)
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(app.text("editor.owned"))
                    .font(PeelTypography.body(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.waxSage)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Palette.sageSoft, in: Capsule())
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 12)], spacing: 12) {
                ForEach(ownedGachaShopItems) { shopItem in
                    let assetKey = Self.resolvedGachaAssetKey(for: shopItem)
                    let title = shopItem.title(language: app.languageCode)
                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        let sticker = StickerItem(
                            itemKey: assetKey,
                            isMoodEligible: false,
                            sortOrder: shopItem.sortOrder,
                            imageURL: nil
                        )
                        onSelectCatalogItem(sticker, false)
                        isPresented = false
                    } label: {
                        VStack(spacing: 5) {
                            StickerArtwork(name: assetKey, label: title, tint: Palette.lavenderSoft)
                                .frame(width: 64, height: 64)
                                .shadow(color: Palette.shadow.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
                            Text(title)
                                .font(PeelTypography.body(size: 11, weight: .medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                        )
                    }
                    .buttonStyle(StickerPressStyle())
                    .accessibilityLabel(title)
                }
            }
        }
    }

    @ViewBuilder
    private var customStickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(app.text("editor.customStickers.title"))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if app.commerce.isPro {
                    let importTitle = app.text("editor.customStickers.import")
                    PhotosPicker(selection: $pngItem, matching: .images) {
                        Label(importTitle, systemImage: "plus.circle.fill")
                            .font(PeelTypography.body(size: 13.5, weight: .semibold))
                            .foregroundStyle(Palette.waxSage)
                    }
                    .frame(minHeight: 44)
                } else {
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        showPaywall = true
                    } label: {
                        HStack(spacing: 5) {
                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 18, height: 18))
                            Text(app.text("editor.customStickers.pro"))
                                .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                .foregroundStyle(Palette.lavender)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }
            }
            if !customStickers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(customStickers) { entry in
                            Button {
                                PeelHaptics.soft(quietMode: quietMode)
                                onSelectCustomSticker(entry)
                                isPresented = false
                            } label: {
                                if let uiImage = EditorCustomStickerStore.shared.image(for: entry) {
                                    Image(uiImage: uiImage)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 64, height: 64)
                                        .padding(6)
                                        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                                        )
                                }
                            }
                            .buttonStyle(StickerPressStyle())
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
    var initialFontID: String? = nil
    var initialFontSize: Double? = nil
    var showLineSpacing: Bool = true
    let onApplyTypography: (JournalTypeface, Double, Double) -> Void

    @State private var activeFontID: String = "rounded"
    @State private var activeFontSize: Double = 16
    @State private var activeLineSpacing: Double = 8

    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.05))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.text("editor.font"))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(Palette.ink)

                    VStack(spacing: 8) {
                        ForEach(JournalTypeface.allCases) { face in
                            let locked = FontPolicy.isLocked(fontID: face.rawValue, isPro: app.commerce.isPro)
                            let selected = activeFontID == face.rawValue
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                guard !locked else { showPaywall = true; return }
                                activeFontID = face.rawValue
                                if showLineSpacing {
                                    entry?.fontID = face.rawValue
                                }
                                onApplyTypography(face, activeFontSize, activeLineSpacing)
                            } label: {
                                HStack {
                                    Text(app.text(face.nameKey))
                                        .font(PeelTypography.body(size: 16, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(Palette.ink)
                                    Spacer()
                                    if locked {
                                        Text("Pro")
                                            .font(PeelTypography.body(size: 12, weight: .bold))
                                            .foregroundStyle(Palette.lavender)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Palette.lavenderSoft, in: Capsule())
                                    } else if selected {
                                        Circle()
                                            .fill(Palette.waxSage)
                                            .frame(width: 9, height: 9)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .frame(minHeight: 46)
                                .background(
                                    selected ? Palette.sageSoft.opacity(0.45) : Palette.paperCream,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(
                                            selected ? Palette.waxSage.opacity(0.7) : Palette.stitchLine.opacity(0.55),
                                            lineWidth: selected ? 1.4 : 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(app.text("editor.size"))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                        Slider(
                            value: Binding(
                                get: { activeFontSize },
                                set: {
                                    activeFontSize = $0
                                    if showLineSpacing {
                                        entry?.fontSize = $0
                                    }
                                    let face = JournalTypeface(rawValue: activeFontID) ?? .rounded
                                    onApplyTypography(face, $0, activeLineSpacing)
                                }
                            ),
                            in: showLineSpacing ? 14...24 : 12...32,
                            step: 1
                        )
                        .tint(Palette.lavender)

                        if showLineSpacing {
                            Text(app.text("editor.spacing"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .padding(.top, 4)
                            Slider(
                                value: Binding(
                                    get: { activeLineSpacing },
                                    set: {
                                        activeLineSpacing = $0
                                        entry?.lineSpacing = $0
                                        let face = JournalTypeface(rawValue: activeFontID) ?? .rounded
                                        onApplyTypography(face, activeFontSize, $0)
                                    }
                                ),
                                in: 4...16,
                                step: 1
                            )
                            .tint(Palette.lavender)
                        }
                    }
                    .padding(14)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                    )
                }
                .padding(20)
            }
        }
        .onAppear {
            activeFontID = initialFontID ?? entry?.fontID ?? "rounded"
            activeFontSize = initialFontSize ?? entry?.fontSize ?? 16
            activeLineSpacing = entry?.lineSpacing ?? 8
        }
        .presentationDetents([.medium, .large])
    }
}

struct EditorPaperSheet: View {
    @Environment(AppModel.self) private var app
    let entry: JournalEntry?
    @Binding var showPaywall: Bool
    let onBeforeSelectPaper: () -> Void
    let onSelectPaper: () -> Void

    private var quietMode: Bool { app.penguin.state.quietMode }

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.05))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.text("editor.paper"))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(Palette.ink)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(PaperTheme.allCases) { paper in
                            let isFree = PaperPolicy.freeThemeIDs.contains(paper.rawValue)
                            let locked = PaperPolicy.isLocked(themeID: paper.rawValue, isPro: app.commerce.isPro)
                            let selected = (entry?.paperThemeId ?? PaperPolicy.freeThemeID) == paper.rawValue
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                guard !locked else {
                                    app.showToast(app.text("editor.paperLocked"))
                                    showPaywall = true
                                    return
                                }
                                if entry?.paperThemeId != paper.rawValue {
                                    onBeforeSelectPaper()
                                }
                                entry?.paperThemeId = paper.rawValue
                                SoundPlayer.shared.playSFX(.pagePeel, quietMode: quietMode)
                                onSelectPaper()
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack(alignment: .topTrailing) {
                                        PaperBackground(themeID: paper.rawValue)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 88)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(Palette.stitchLine.opacity(0.72), lineWidth: 1)
                                            )

                                        if locked {
                                            Text("Pro")
                                                .font(PeelTypography.body(size: 11, weight: .bold))
                                                .foregroundStyle(Palette.lavender)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2.5)
                                                .background(Palette.lavenderSoft.opacity(0.95), in: Capsule())
                                                .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.55), lineWidth: 0.8))
                                                .padding(6)
                                        } else if isFree && !app.commerce.isPro {
                                            Text(app.text("shop.free"))
                                                .font(PeelTypography.body(size: 10.5, weight: .bold))
                                                .foregroundStyle(Palette.waxSage)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2.5)
                                                .background(Palette.sageSoft.opacity(0.94), in: Capsule())
                                                .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.45), lineWidth: 0.8))
                                                .padding(6)
                                        }
                                    }

                                    HStack(spacing: 6) {
                                        Text(app.text(paper.nameKey))
                                            .font(PeelTypography.body(size: 14, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(Palette.ink)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 2)
                                        if selected {
                                            StationeryCheckBadgeIcon(checked: true, style: .sage, size: 15.5)
                                        }
                                    }
                                }
                                .padding(10)
                                .background(
                                    selected ? Palette.sageSoft.opacity(0.42) : Palette.paperCream,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            selected ? Palette.waxSage.opacity(0.85) : Palette.stitchLine.opacity(0.55),
                                            lineWidth: selected ? 1.5 : 1
                                        )
                                )
                            }
                            .buttonStyle(StickerPressStyle(selected: selected))
                        }
                    }
                }
                .padding(18)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct EditorPromptSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @Binding var showPaywall: Bool
    let onInsertPrompt: (String) -> Void

    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Array(PromptCard.keys.enumerated()), id: \.offset) { index, key in
                            let locked = PromptPolicy.isLocked(index: index, isPro: app.commerce.isPro)
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                guard !locked else {
                                    app.showToast(app.text("editor.promptLocked"))
                                    showPaywall = true
                                    return
                                }
                                onInsertPrompt("\n\(app.text(key))\n")
                                isPresented = false
                            } label: {
                                HStack(spacing: 12) {
                                    Text(app.text(key))
                                        .font(PeelTypography.handwrittenNote)
                                        .foregroundStyle(Palette.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    if locked {
                                        Text("Pro")
                                            .font(PeelTypography.body(size: 12, weight: .bold))
                                            .foregroundStyle(Palette.lavender)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Palette.lavenderSoft, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .frame(minHeight: 52)
                                .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(app.text("editor.prompt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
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
    let onBeforeSelectOwnedMood: () -> Void
    let onSelectOwnedMood: () -> Void
    let onSelectLockedMood: (StickerItem) -> Void

    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        let moods = app.commerce.catalog.flatMap(\.items).filter(\.isMoodEligible)
        let owned = app.commerce.ownedStickerIDs()
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 12)], spacing: 12) {
                        ForEach(moods) { item in
                            let selected = entry?.moodStickerId == item.itemKey
                            let isOwned = owned.contains(item.itemKey)
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                guard isOwned else {
                                    onSelectLockedMood(item)
                                    isPresented = false
                                    return
                                }
                                if entry?.moodStickerId != item.itemKey {
                                    onBeforeSelectOwnedMood()
                                }
                                entry?.moodStickerId = item.itemKey
                                isPresented = false
                                onSelectOwnedMood()
                            } label: {
                                VStack(spacing: 6) {
                                    StickerArtwork(
                                        name: item.itemKey,
                                        label: app.text(MoodLibrary.nameKey(for: item.itemKey)),
                                        tint: Color(MoodCatalog.colorName(for: item.itemKey))
                                    )
                                    .frame(width: 66, height: 66)
                                    .opacity(isOwned ? 1.0 : 0.78)
                                    .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)

                                    Text(app.text(MoodLibrary.nameKey(for: item.itemKey)))
                                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                        .foregroundStyle(isOwned ? Palette.ink : Palette.inkSecondary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.78)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 6)
                                .frame(maxWidth: .infinity)
                                .background(
                                    selected ? Palette.lavenderSoft.opacity(0.55) : Palette.paperCream,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            selected ? Palette.lavender : Palette.stitchLine.opacity(0.55),
                                            lineWidth: selected ? 1.6 : 1
                                        )
                                )
                                .overlay(alignment: .topTrailing) {
                                    if !isOwned {
                                        HStack(spacing: 3) {
                                            StationeryLockCharmIcon(size: 10.5)
                                            Text(app.text("editor.preview"))
                                                .font(PeelTypography.body(size: 10, weight: .semibold))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(Palette.lavender)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(Palette.lavenderSoft.opacity(0.92), in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Palette.lavender.opacity(0.45), lineWidth: 0.8)
                                        )
                                        .padding(6)
                                    }
                                }
                            }
                            .buttonStyle(StickerPressStyle(selected: selected))
                            .accessibilityLabel(
                                isOwned
                                    ? app.text(MoodLibrary.nameKey(for: item.itemKey))
                                    : "\(app.text(MoodLibrary.nameKey(for: item.itemKey))), \(app.text("editor.preview"))"
                            )
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(app.text("editor.mood"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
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
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.05))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.text("checkout.title"))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(needed) { pack in
                        let quote = app.commerce.quote(for: pack)
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
                            grainOpacity: 0.04,
                            seed: abs(pack.id.hashValue % 97) + 3
                        ) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(pack.title(language: app.languageCode))
                                    .font(PeelTypography.cardTitle)
                                    .foregroundStyle(Palette.ink)

                                if quote.block == .insufficientFish {
                                    Text(app.format("checkout.short", quote.finalPrice - app.commerce.balance))
                                        .foregroundStyle(Palette.coral)
                                        .font(PeelTypography.body(size: 14, weight: .semibold))
                                }

                                StitchedPillButton(
                                    app.format("checkout.fish", quote.finalPrice),
                                    role: .primary,
                                    fullWidth: true,
                                    trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                                ) {
                                    guard !purchasing else { return }
                                    purchasing = true
                                    Task {
                                        defer { purchasing = false }
                                        let result = await app.commerce.purchase(pack)
                                        if result.canPurchase || result.status == "already_owned" {
                                            SoundPlayer.shared.playSFX(.chime, quietMode: app.penguin.state.quietMode)
                                            onUnlocked(pack)
                                        } else if result.block == .proRequired {
                                            showPaywall = true
                                        } else {
                                            app.showToast(app.text("shop.insufficient"))
                                        }
                                    }
                                }
                                .disabled(purchasing || quote.block == .insufficientFish || quote.block == .unavailable)
                                .opacity((quote.block == .insufficientFish || quote.block == .unavailable) ? 0.55 : 1)

                                if !app.commerce.isPro {
                                    StitchedPillButton(app.text("checkout.pro"), role: .cream, fullWidth: true) {
                                        showPaywall = true
                                    }
                                }
                            }
                        }
                    }

                    StitchedPillButton(app.text("checkout.remove"), role: .cream, fullWidth: true) {
                        onRemoveLockedAndClose()
                    }
                    .disabled(purchasing)

                    StitchedPillButton(app.text("common.cancel"), role: .cream, fullWidth: true) {
                        isPresented = false
                    }
                }
                .padding(20)
            }
        }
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
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 10) {
                        if items.isEmpty {
                            Text(app.text("editor.layersEmpty"))
                                .font(PeelTypography.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(items.sorted { $0.zIndex > $1.zIndex }) { item in
                                Menu {
                                    Button(app.text("editor.front")) { onMoveLayer(item.id, true) }
                                    Button(app.text("editor.back")) { onMoveLayer(item.id, false) }
                                    Button(app.text("common.delete"), role: .destructive) { onRemoveLayer(item) }
                                } label: {
                                    HStack(spacing: 12) {
                                        if let uri = item.stickerImageURL, uri.hasPrefix("local-custom://"),
                                           let customImg = EditorCustomStickerStore.shared.image(forURI: uri) {
                                            Image(uiImage: customImg)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 34, height: 34)
                                        } else if item.stickerId == "tape_sage_grid" {
                                            WashiTapeStrip(style: .sageGrid, width: 34, height: 14, rotationDegrees: -4)
                                                .frame(width: 34, height: 34)
                                        } else if let stickerId = item.stickerId {
                                            StickerArtwork(name: stickerId, label: "", tint: Palette.sageSoft)
                                                .frame(width: 34, height: 34)
                                        } else if item.type == "text_box" {
                                            Image(systemName: "character.textbox")
                                                .foregroundStyle(Palette.lavender)
                                                .frame(width: 34, height: 34)
                                        } else {
                                            Image(systemName: item.type == "polaroid_photo" ? "photo" : "note.text")
                                                .foregroundStyle(Palette.inkSecondary)
                                                .frame(width: 34, height: 34)
                                        }
                                        Text(layerTitle(item))
                                            .font(PeelTypography.body(size: 15.5, weight: .medium))
                                            .foregroundStyle(Palette.ink)
                                        Spacer()
                                        Image(systemName: "ellipsis.circle")
                                            .foregroundStyle(Palette.inkTertiary)
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 52)
                                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(app.text("editor.layers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var singularStickerLabel: String {
        let key = "editor.layer.sticker"
        let localized = app.text(key)
        if localized != key { return localized }
        switch app.languageCode {
        case "zh": return "贴纸"
        case "ja": return "シール"
        case "ko": return "스티커"
        default: return "Sticker"
        }
    }

    private func layerTitle(_ item: CanvasItem) -> String {
        switch item.type {
        case "polaroid_photo":
            return app.text("editor.photo")
        case "text_box":
            let trimmed = (item.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? app.text("editor.textBox.layer") : trimmed
        case "sticky_note":
            let trimmed = (item.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? app.text("editor.note") : trimmed
        case "washi_tape":
            return app.text("shop.category.washi_tape")
        default:
            guard let stickerId = item.stickerId, !stickerId.isEmpty else {
                return singularStickerLabel
            }
            if stickerId.hasPrefix("tape_") {
                return app.text("shop.category.washi_tape")
            }
            if stickerId.hasPrefix("custom_") {
                return app.text("editor.customStickers.title")
            }
            if MoodCatalog.all.contains(where: { $0.id == stickerId }) {
                return "\(singularStickerLabel) · \(app.text(MoodCatalog.labelKey(for: stickerId)))"
            }
            if let gachaItem = app.commerce.items.first(where: {
                $0.id == stickerId || $0.assetKey == stickerId || EditorStickersSheet.resolvedGachaAssetKey(for: $0) == stickerId
            }) {
                return gachaItem.title(language: app.languageCode)
            }
            if app.languageCode == "en" {
                let readable = stickerId
                    .replacingOccurrences(of: "stk_", with: "")
                    .replacingOccurrences(of: "item_", with: "")
                    .split(separator: "_")
                    .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                    .joined(separator: " ")
                if !readable.isEmpty {
                    return "\(singularStickerLabel) · \(readable)"
                }
            } else if let pack = app.commerce.catalog.first(where: { $0.items.contains(where: { $0.itemKey == stickerId }) }) {
                return "\(singularStickerLabel) · \(pack.title(language: app.languageCode))"
            }
            return singularStickerLabel
        }
    }
}

import PenguinCore
import SwiftUI
import UIKit

struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var externalService: FriendsService? = nil
    @State private var ownedService = FriendsService()
    @State private var codeInput = ""
    @State private var visitingFriend: FriendSummary?
    @State private var giftingFriend: FriendSummary?
    @State private var showPrivacyInfo = false

    private var service: FriendsService {
        externalService ?? ownedService
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                myCodeCard
                privacyBanner

                if !service.isConfigured(commerce: app.commerce) {
                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 22, leading: 20, bottom: 22, trailing: 20),
                        seed: 19
                    ) {
                        VStack(spacing: 10) {
                            StickerImageView(asset: .penguinIdle, size: CGSize(width: 68, height: 68))
                            Text(app.text("social.friends.offlineTitle"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    addFriendCard
                    if let err = service.errorMessage {
                        Text(err)
                            .font(PeelTypography.body(size: 13, weight: .medium))
                            .foregroundStyle(Palette.coral)
                            .padding(.horizontal, 4)
                    }
                    if !service.snapshot.incomingRequests.isEmpty {
                        incomingSection
                    }
                    friendsSection
                    if !service.snapshot.outgoingRequests.isEmpty {
                        outgoingSection
                    }
                }
            }
            .padding(20)
        }
        .background {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x4652_4E44))
                .ignoresSafeArea()
        }
        .navigationTitle(app.text("social.friends.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.languageCode) {
            await service.refresh(commerce: app.commerce, language: app.languageCode)
        }
        .refreshable {
            await service.refresh(commerce: app.commerce, language: app.languageCode)
        }
        .sheet(item: $visitingFriend) { friend in
            FriendCottageVisitSheet(friend: friend)
        }
        .sheet(item: $giftingFriend) { friend in
            FriendGiftPackSheet(friend: friend, service: service)
        }
        .sheet(isPresented: $showPrivacyInfo) {
            FriendsPrivacyInfoSheet()
        }
    }

    private var myCodeCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
            seed: 11
        ) {
            HStack(spacing: 12) {
                FriendPenguinBadge(penguin: PublicPenguinSubset(
                    name: app.penguin.state.name,
                    outfit: app.penguin.state.outfit,
                    mood: app.penguin.state.mood,
                    affectionXP: app.penguin.state.affectionXP,
                    room: app.penguin.state.room
                ), size: 54)

                VStack(alignment: .leading, spacing: 4) {
                    Text(app.text("social.friends.myCode"))
                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Text(app.commerce.profile.displayCode)
                        .font(.system(.title3, design: .monospaced).weight(.bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 6)

                StitchedPillButton(
                    app.text("social.friends.copyCode"),
                    role: .cream,
                    compact: true
                ) {
                    PeelHaptics.soft(quietMode: quietMode)
                    UIPasteboard.general.string = app.commerce.profile.displayCode
                    app.showToast(app.text("social.friends.copied"))
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .lavender, width: 88, height: 18, rotationDegrees: -1.4)
                .offset(y: -7)
        }
        .padding(.top, 4)
    }

    private var privacyBanner: some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            showPrivacyInfo = true
        } label: {
            HStack(spacing: 8) {
                StationeryLockShieldIcon(size: 20)
                Text(app.text("social.friends.privacyNote"))
                    .font(PeelTypography.body(size: 13, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "info.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Palette.sageSoft.opacity(0.62), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.45), lineWidth: 0.9))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var addFriendCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
            seed: 29
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField(app.text("social.friends.addPlaceholder"), text: $codeInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1)
                        )

                    StitchedPillButton(
                        app.text("social.friends.addButton"),
                        role: .primary,
                        compact: true
                    ) {
                        Task {
                            if await service.sendRequest(displayCode: codeInput, commerce: app.commerce) {
                                PeelHaptics.celebrate(quietMode: quietMode)
                                codeInput = ""
                            }
                        }
                    }
                    .disabled(codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Text(String(
                    format: app.text("social.friends.greetLimit"),
                    locale: Locale(identifier: app.languageCode),
                    service.snapshot.greetingsSentToday,
                    service.snapshot.maxGreetingsPerDay
                ))
                .font(PeelTypography.body(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
            }
        }
    }

    private var incomingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("social.friends.incoming"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            ForEach(service.snapshot.incomingRequests) { req in
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
                    seed: 37
                ) {
                    HStack(spacing: 12) {
                        FriendPenguinBadge(penguin: req.penguin, size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(req.penguin.name)
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                            Text(req.displayCode)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        StitchedPillButton(app.text("social.friends.accept"), role: .primary, compact: true) {
                            Task { await service.respond(friendID: req.id, accept: true, commerce: app.commerce) }
                        }
                        StitchedPillButton(app.text("social.friends.decline"), role: .cream, compact: true) {
                            Task { await service.respond(friendID: req.id, accept: false, commerce: app.commerce) }
                        }
                    }
                }
            }
        }
    }

    private var friendsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("social.friends.list"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            if service.snapshot.friends.isEmpty {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 22, leading: 20, bottom: 22, trailing: 20),
                    seed: 43
                ) {
                    VStack(spacing: 10) {
                        StickerImageView(asset: .penguinIdle, size: CGSize(width: 68, height: 68))
                        Text(app.text("social.friends.empty"))
                            .font(PeelTypography.body(size: 14.5, weight: .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                ForEach(Array(service.snapshot.friends.enumerated()), id: \.element.id) { idx, friend in
                    friendRow(friend, index: idx)
                }
            }
        }
    }

    private func shortGreetVerb(_ raw: String) -> String {
        for sep in ["(", "（"] {
            if let range = raw.range(of: sep) {
                let prefix = raw[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty {
                    return prefix
                }
            }
        }
        return raw
    }

    private func friendRow(_ friend: FriendSummary, index: Int) -> some View {
        let canGreet = !friend.greetedToday && service.snapshot.greetingsSentToday < service.snapshot.maxGreetingsPerDay
        let tapeStyles: [WashiTapeStyle] = [.sageGrid, .coral, .butter]

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 18, leading: 14, bottom: 14, trailing: 14),
            seed: index * 19 + 51
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    FriendPenguinBadge(penguin: friend.penguin, size: 54)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(friend.penguin.name)
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                        Text(friend.displayCode)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                        if friend.receivedGreetingToday {
                            HStack(spacing: 4) {
                                Image(systemName: "hand.wave.fill")
                                    .font(PeelTypography.body(size: 11, weight: .semibold))
                                Text(app.text("social.friends.receivedGreeting"))
                                    .font(PeelTypography.body(size: 12, weight: .semibold))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(Palette.fish)
                        }
                    }

                    Spacer()

                    Menu {
                        Button {
                            Task {
                                if await service.report(friendID: friend.id, commerce: app.commerce) {
                                    app.showToast(app.text("social.friends.reported"))
                                }
                            }
                        } label: {
                            Label(app.text("social.friends.report"), systemImage: "exclamationmark.bubble")
                        }
                        Button(role: .destructive) {
                            Task { await service.remove(friendID: friend.id, commerce: app.commerce) }
                        } label: {
                            Label(app.text("social.friends.remove"), systemImage: "person.badge.minus")
                        }
                        Button(role: .destructive) {
                            Task { await service.block(friendID: friend.id, commerce: app.commerce) }
                        } label: {
                            Label(app.text("social.friends.block"), systemImage: "hand.raised.fill")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(PeelTypography.body(size: 20, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }

                // Compact single-line 3-button action row (guaranteed single line across all 7 languages)
                HStack(spacing: 6) {
                    compactActionPill(
                        role: canGreet ? .primary : .cream,
                        disabled: !canGreet
                    ) {
                        Task {
                            if let delta = await service.greet(friend: friend, commerce: app.commerce) {
                                PeelHaptics.celebrate(quietMode: quietMode)
                                app.showToast(app.format("social.friends.greetSuccess", delta))
                            }
                        }
                    } label: {
                        if friend.greetedToday {
                            Text(app.text("social.friends.greeted"))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        } else {
                            HStack(spacing: 4) {
                                Text(shortGreetVerb(app.text("social.friends.greet")))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 14, height: 14))
                                Text("+5")
                                    .font(PeelTypography.fishDigits(size: 12, weight: .bold))
                                    .lineLimit(1)
                            }
                        }
                    }

                    compactActionPill(role: .cream) {
                        PeelHaptics.soft(quietMode: quietMode)
                        visitingFriend = friend
                    } label: {
                        Text(app.text("social.friends.visit"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }

                    compactActionPill(role: .cream) {
                        PeelHaptics.soft(quietMode: quietMode)
                        giftingFriend = friend
                    } label: {
                        Text(app.text("social.friends.gift"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            WashiTapeStrip(
                style: tapeStyles[index % tapeStyles.count],
                width: 64,
                height: 16,
                rotationDegrees: index.isMultiple(of: 2) ? -1.8 : 1.8
            )
            .offset(x: 18, y: -6)
        }
        .padding(.top, 4)
    }

    private func compactActionPill<Label: View>(
        role: StitchedPillRole,
        disabled: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .font(PeelTypography.body(size: 13, weight: .semibold))
                .foregroundStyle(role.foregroundColor)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    Capsule()
                        .fill(role.fillColor)
                        .overlay {
                            Capsule()
                                .inset(by: 2.8)
                                .strokeBorder(
                                    role.stitchColor,
                                    style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [4, 2.8])
                                )
                        }
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    role == .cream ? Palette.stitchLine.opacity(0.65) : Palette.ink.opacity(0.10),
                                    lineWidth: 0.8
                                )
                        }
                        .shadow(color: Palette.shadow.opacity(0.12), radius: 4, x: 0, y: 2)
                }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled && role == .cream ? 0.78 : 1.0)
    }

    private var outgoingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("social.friends.outgoing"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            ForEach(service.snapshot.outgoingRequests) { req in
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
                    seed: 67
                ) {
                    HStack(spacing: 12) {
                        FriendPenguinBadge(penguin: req.penguin, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(req.penguin.name)
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                            Text("\(req.displayCode) • \(app.text("social.friends.pendingLabel"))")
                                .font(PeelTypography.body(size: 12.5, weight: .regular))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        StitchedPillButton(app.text("social.friends.remove"), role: .cream, compact: true) {
                            Task { await service.remove(friendID: req.id, commerce: app.commerce) }
                        }
                    }
                }
            }
        }
    }
}

struct FriendPenguinBadge: View {
    let penguin: PublicPenguinSubset
    let size: CGFloat

    var body: some View {
        let stage = PenguinLeveling.progress(forXP: penguin.affectionXP).stage
        ZStack {
            Circle()
                .fill(Palette.butterSoft.opacity(0.65))
                .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1))
            PenguinRigView(
                state: .waving,
                outfitSlots: penguin.outfit,
                stage: stage,
                size: size * 0.94,
                isInteractive: false,
                showGroundShadow: false
            )
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct FriendCottageVisitSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let friend: FriendSummary

    @State private var hostBounceAnim: PenguinAnimState?

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var friendStage: PenguinGrowthStage {
        PenguinLeveling.progress(forXP: friend.penguin.affectionXP).stage
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 20, leading: 16, bottom: 18, trailing: 16),
                    seed: 79
                ) {
                    VStack(spacing: 12) {
                        ZStack(alignment: .bottomTrailing) {
                            RoomSceneView(
                                latestMoodStickerID: "stk_mood_happy",
                                overrideAnimState: hostBounceAnim,
                                topContentInset: 8,
                                previewRoomOverride: friend.penguin.room,
                                isPreviewStage: true,
                                onPet: {
                                    PeelHaptics.soft(quietMode: quietMode)
                                    hostBounceAnim = .happyBounce
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(1200))
                                        hostBounceAnim = nil
                                    }
                                }
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 242)

                            VStack(spacing: 3) {
                                PenguinRigView(
                                    state: .waving,
                                    outfitSlots: friend.penguin.outfit,
                                    stage: friendStage,
                                    size: 78,
                                    isInteractive: false,
                                    showGroundShadow: true
                                )
                                Text(friend.penguin.name)
                                    .font(PeelTypography.body(size: 11.5, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(Palette.paperCream.opacity(0.92), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 0.8))
                            }
                            .padding(.trailing, 22)
                            .padding(.bottom, 12)
                            .allowsHitTesting(false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1)
                        )
                        .shadow(color: Palette.shadow.opacity(0.10), radius: 6, y: 2)

                        Text("\(friend.penguin.name) (\(friend.displayCode))")
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                }
                .overlay(alignment: .top) {
                    WashiTapeStrip(style: .butter, width: 92, height: 18, rotationDegrees: -1.5)
                        .offset(y: -7)
                }
                .padding(.top, 6)

                Spacer()
            }
            .padding(20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5649_5354))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("social.friends.visitTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }
}

struct FriendGiftPackSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let friend: FriendSummary
    let service: FriendsService
    @State private var sendingPackID: String?
    @State private var localErrorMessage: String?
    @State private var showMembership = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.format("social.gift.subtitle", friend.penguin.name))
                        .font(PeelTypography.body(size: 14.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let err = localErrorMessage ?? service.errorMessage, !err.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(Palette.coral)
                            Text(err)
                                .font(PeelTypography.body(size: 13, weight: .medium))
                                .foregroundStyle(Palette.coral)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.coral.opacity(0.45), lineWidth: 1)
                        )
                    }

                    ForEach(Array(app.commerce.catalog.filter { $0.status == "published" }.enumerated()), id: \.element.id) { idx, pack in
                        giftRow(pack, index: idx)
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x4749_4654))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("social.gift.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
            .sheet(isPresented: $showMembership) {
                PaywallView()
            }
            .onAppear {
                localErrorMessage = nil
                service.errorMessage = nil
            }
        }
    }

    private func giftRow(_ pack: StickerPack, index: Int) -> some View {
        let price = app.commerce.isPro ? pack.proPriceFish : pack.regularPriceFish
        let proBlocked = pack.isProExclusive && !app.commerce.isPro
        let canAfford = app.commerce.balance >= price
        let canSend = !proBlocked && canAfford && sendingPackID == nil

        let buttonTitle: String = {
            if proBlocked { return app.text("social.gift.proRequired") }
            if !canAfford { return app.text("social.gift.insufficientFish") }
            if price == 0 { return app.text("social.gift.free") }
            return app.format("social.gift.send", price)
        }()

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
            seed: index * 13 + 17
        ) {
            HStack(spacing: 12) {
                if let firstItem = pack.items.first {
                    StickerArtwork(
                        name: firstItem.itemKey,
                        label: pack.title(language: app.languageCode),
                        tint: Palette.lavenderSoft,
                        source: firstItem.thumbnailURL ?? firstItem.imageURL
                    )
                    .frame(width: 52, height: 52)
                }

                Text(pack.title(language: app.languageCode))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.84)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 6)

                StitchedPillButton(
                    buttonTitle,
                    role: canSend ? .primary : .cream,
                    compact: true,
                    trailingSticker: (!proBlocked && canAfford && price > 0) ? UIStickerAsset.badgeFishCoin.rawValue : nil
                ) {
                    if proBlocked {
                        PeelHaptics.soft(quietMode: quietMode)
                        showMembership = true
                        return
                    }
                    guard canAfford else {
                        PeelHaptics.soft(quietMode: quietMode)
                        localErrorMessage = app.text("social.gift.insufficientFish")
                        return
                    }
                    localErrorMessage = nil
                    service.errorMessage = nil
                    sendingPackID = pack.id
                    Task {
                        let ok = await service.giftStickerPack(to: friend, pack: pack, commerce: app.commerce)
                        sendingPackID = nil
                        if ok {
                            PeelHaptics.celebrate(quietMode: quietMode)
                            app.showToast(app.format("social.gift.sent", friend.penguin.name))
                            dismiss()
                        } else {
                            PeelHaptics.soft(quietMode: quietMode)
                            localErrorMessage = service.errorMessage ?? app.text("shop.offline")
                        }
                    }
                }
                .disabled(sendingPackID != nil)
            }
        }
    }
}

private struct FriendsPrivacyInfoSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5052_5643))
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
                        seed: 31
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                StationeryLockShieldIcon(size: 24)
                                Text(app.text("social.friends.privacyNote"))
                                    .font(PeelTypography.cardTitle)
                                    .foregroundStyle(Palette.ink)
                            }
                            Text(app.text("social.friends.privacySheetBody"))
                                .font(PeelTypography.body(size: 14.5, weight: .regular))
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(app.text("social.friends.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.height(260), .medium])
    }
}

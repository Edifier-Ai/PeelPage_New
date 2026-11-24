import PenguinCore
import SwiftUI
import UIKit

struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @State private var service = FriendsService()
    @State private var codeInput = ""
    @State private var visitingFriend: FriendSummary?
    @State private var giftingFriend: FriendSummary?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                myCodeCard
                privacyBanner

                if !service.isConfigured(commerce: app.commerce) {
                    offlineCard
                } else {
                    addFriendCard
                    if let err = service.errorMessage {
                        Text(err)
                            .font(.system(.footnote, design: .rounded))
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
        .background(Palette.canvas.ignoresSafeArea())
        .navigationTitle(app.text("social.friends.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await service.refresh(commerce: app.commerce)
        }
        .refreshable {
            await service.refresh(commerce: app.commerce)
        }
        .sheet(item: $visitingFriend) { friend in
            FriendCottageVisitSheet(friend: friend)
        }
        .sheet(item: $giftingFriend) { friend in
            FriendGiftPackSheet(friend: friend, service: service)
        }
    }

    private var myCodeCard: some View {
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
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .foregroundStyle(Palette.inkSecondary)
                Text(app.commerce.profile.displayCode)
                    .font(.system(.title3, design: .monospaced).weight(.bold))
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            Button {
                UIPasteboard.general.string = app.commerce.profile.displayCode
                app.showToast(app.text("social.friends.copied"))
            } label: {
                Text(app.text("social.friends.copyCode"))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
            .buttonStyle(PaperButtonStyle(role: .quiet))
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var privacyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Palette.sage)
                .font(.system(size: 16))
            Text(app.text("social.friends.privacyNote"))
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("sageSoft").opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var offlineCard: some View {
        VStack(spacing: 12) {
            StickerImageView(asset: .badgeCloudLocked, size: CGSize(width: 72, height: 72))
            Text(app.text("social.friends.offlineTitle"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)
            Text(app.text("social.friends.offlineBody"))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var addFriendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField(app.text("social.friends.addPlaceholder"), text: $codeInput)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))

                Button {
                    Task {
                        if await service.sendRequest(displayCode: codeInput, commerce: app.commerce) {
                            codeInput = ""
                        }
                    }
                } label: {
                    Text(app.text("social.friends.addButton"))
                }
                .buttonStyle(PaperButtonStyle(role: .primary))
                .disabled(codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Text(String(
                format: app.text("social.friends.greetLimit"),
                locale: Locale(identifier: app.languageCode),
                service.snapshot.greetingsSentToday,
                service.snapshot.maxGreetingsPerDay
            ))
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Palette.inkSecondary)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var incomingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("social.friends.incoming"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)
            ForEach(service.snapshot.incomingRequests) { req in
                HStack(spacing: 12) {
                    FriendPenguinBadge(penguin: req.penguin, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(req.penguin.name)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        Text(req.displayCode)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    Button(app.text("social.friends.accept")) {
                        Task { await service.respond(friendID: req.id, accept: true, commerce: app.commerce) }
                    }
                    .buttonStyle(PaperButtonStyle(role: .primary))
                    Button(app.text("social.friends.decline")) {
                        Task { await service.respond(friendID: req.id, accept: false, commerce: app.commerce) }
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                .padding(14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
            }
        }
    }

    private var friendsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("social.friends.list"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)

            if service.snapshot.friends.isEmpty {
                VStack(spacing: 10) {
                    StickerImageView(asset: .penguinIdle, size: CGSize(width: 68, height: 68))
                    Text(app.text("social.friends.empty"))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(22)
                .frame(maxWidth: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
            } else {
                ForEach(service.snapshot.friends) { friend in
                    friendRow(friend)
                }
            }
        }
    }

    private func friendRow(_ friend: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                FriendPenguinBadge(penguin: friend.penguin, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(friend.penguin.name)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text(friend.displayCode)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.inkSecondary)
                    if friend.receivedGreetingToday {
                        Label(app.text("social.friends.receivedGreeting"), systemImage: "hand.wave.fill")
                            .font(.system(.caption2, design: .rounded).weight(.medium))
                            .foregroundStyle(Palette.fish)
                    }
                }
                Spacer()
                Menu {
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
                        .font(.system(size: 20))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }

            HStack(spacing: 8) {
                let canGreet = !friend.greetedToday && service.snapshot.greetingsSentToday < service.snapshot.maxGreetingsPerDay
                Button {
                    Task {
                        if let delta = await service.greet(friend: friend, commerce: app.commerce) {
                            app.showToast(app.format("social.friends.greetSuccess", delta))
                        }
                    }
                } label: {
                    Text(friend.greetedToday ? app.text("social.friends.greeted") : app.text("social.friends.greet"))
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                }
                .buttonStyle(PaperButtonStyle(role: canGreet ? .primary : .quiet))
                .disabled(!canGreet)

                Button {
                    visitingFriend = friend
                } label: {
                    Text(app.text("social.friends.visit"))
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                }
                .buttonStyle(PaperButtonStyle(role: .quiet))

                Button {
                    giftingFriend = friend
                } label: {
                    Text(app.text("social.friends.gift"))
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                }
                .buttonStyle(PaperButtonStyle(role: .quiet))
            }
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var outgoingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("social.friends.outgoing"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)
            ForEach(service.snapshot.outgoingRequests) { req in
                HStack(spacing: 12) {
                    FriendPenguinBadge(penguin: req.penguin, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(req.penguin.name)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        Text("\(req.displayCode) • \(app.text("social.friends.pendingLabel"))")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    Button(app.text("social.friends.remove")) {
                        Task { await service.remove(friendID: req.id, commerce: app.commerce) }
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                .padding(14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
            }
        }
    }
}

struct FriendPenguinBadge: View {
    let penguin: PublicPenguinSubset
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color("glacierSoft"))
            StickerImageView(asset: .penguinIdle, size: CGSize(width: size * 0.86, height: size * 0.86))
            if let aura = penguin.outfit[PenguinOutfitSlot.aura.rawValue], !aura.isEmpty {
                StickerArtwork(name: aura, label: "", tint: Color("butterSoft"))
                    .frame(width: size * 0.42, height: size * 0.42)
                    .offset(x: -size * 0.22, y: -size * 0.24)
            }
            if let head = penguin.outfit[PenguinOutfitSlot.head.rawValue], !head.isEmpty {
                StickerArtwork(name: head, label: "", tint: Color("lavenderSoft"))
                    .frame(width: size * 0.4, height: size * 0.4)
                    .offset(y: -size * 0.28)
            }
            if let neck = penguin.outfit[PenguinOutfitSlot.neck.rawValue], !neck.isEmpty {
                StickerArtwork(name: neck, label: "", tint: Color("sageSoft"))
                    .frame(width: size * 0.44, height: size * 0.3)
                    .offset(y: size * 0.08)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct FriendCottageVisitSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let friend: FriendSummary

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(Color("glacierSoft"))
                            .frame(height: 240)
                        HStack(spacing: 24) {
                            VStack(spacing: 6) {
                                FriendPenguinBadge(penguin: PublicPenguinSubset(
                                    name: app.penguin.state.name,
                                    outfit: app.penguin.state.outfit,
                                    mood: app.penguin.state.mood,
                                    affectionXP: app.penguin.state.affectionXP,
                                    room: app.penguin.state.room
                                ), size: 108)
                                Text(app.penguin.state.name)
                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                            }
                            VStack(spacing: 6) {
                                FriendPenguinBadge(penguin: friend.penguin, size: 108)
                                Text(friend.penguin.name)
                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                            }
                        }
                    }

                    Text("\(friend.penguin.name) (\(friend.displayCode))")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(Palette.ink)

                    Text(app.text("social.friends.visitSubtitle"))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))

                Spacer()
            }
            .padding(20)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("social.friends.visitTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(app.format("social.gift.subtitle", friend.penguin.name))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)

                    ForEach(app.commerce.catalog.filter { $0.status == "published" }) { pack in
                        giftRow(pack)
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("social.gift.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
    }

    private func giftRow(_ pack: StickerPack) -> some View {
        let price = app.commerce.isPro ? pack.proPriceFish : pack.regularPriceFish
        let proBlocked = pack.isProExclusive && !app.commerce.isPro
        let canAfford = app.commerce.balance >= price

        return HStack(spacing: 12) {
            if let firstItem = pack.items.first {
                StickerArtwork(name: firstItem.itemKey, label: pack.title(language: app.languageCode), tint: Color("lavenderSoft"), source: firstItem.thumbnailURL ?? firstItem.imageURL)
                    .frame(width: 52, height: 52)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(pack.title(language: app.languageCode))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(pack.detail(language: app.languageCode))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                sendingPackID = pack.id
                Task {
                    let ok = await service.giftStickerPack(to: friend, pack: pack, commerce: app.commerce)
                    sendingPackID = nil
                    if ok {
                        app.showToast(app.format("social.gift.sent", friend.penguin.name))
                        dismiss()
                    }
                }
            } label: {
                if proBlocked {
                    Text(app.text("social.gift.proRequired"))
                } else if !canAfford {
                    Text(app.text("social.gift.insufficientFish"))
                } else if price == 0 {
                    Text(app.text("social.gift.free"))
                } else {
                    Text(app.format("social.gift.send", price))
                }
            }
            .buttonStyle(PaperButtonStyle(role: (!proBlocked && canAfford) ? .primary : .quiet))
            .disabled(proBlocked || !canAfford || sendingPackID != nil)
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

import Foundation
import PenguinCore
import SwiftUI

struct MailboxLetter: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let body: String
    let giftFish: Int
    var giftItemID: String? = nil
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, body
        case giftFish = "gift_fish"
        case giftItemID = "gift_item_id"
        case createdAt = "created_at"
    }

    static var fallbackLetters: [MailboxLetter] {
        localizedFallbackLetters(language: CommerceProfile.preferredSystemLanguageCode())
    }

    static func localizedFallbackLetters(language: String) -> [MailboxLetter] {
        [
            MailboxLetter(
                id: "welcome_cottage_letter",
                title: L10n.text("world.mailbox.welcomeTitle", language: language),
                body: L10n.text("world.mailbox.welcomeBody", language: language),
                giftFish: 30,
                giftItemID: nil,
                createdAt: Date()
            ),
            MailboxLetter(
                id: "aurora_festival_letter",
                title: L10n.text("world.mailbox.festivalTitle", language: language),
                body: L10n.text("world.mailbox.festivalBody", language: language),
                giftFish: 0,
                giftItemID: nil,
                createdAt: Date().addingTimeInterval(-3600)
            ),
            MailboxLetter(
                id: "antarctica_postcards_letter",
                title: L10n.text("world.mailbox.postcardTipTitle", language: language),
                body: L10n.text("world.mailbox.postcardTipBody", language: language),
                giftFish: 0,
                giftItemID: nil,
                createdAt: Date().addingTimeInterval(-7200)
            )
        ]
    }
}

private struct RemoteAnnouncementRow: Decodable {
    let id: String
    let titleI18n: [String: String]?
    let bodyI18n: [String: String]?
    let giftFish: Int?
    let giftItemID: String?
    let startsAt: Date?
    let endsAt: Date?
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case titleI18n = "title_i18n"
        case bodyI18n = "body_i18n"
        case giftFish = "gift_fish"
        case giftItemID = "gift_item_id"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case createdAt = "created_at"
    }
}

private struct ClaimAnnouncementGiftResponse: Decodable {
    let status: String?
    let giftFish: Int?
    let giftItemID: String?
    let fishBalance: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case giftFish = "gift_fish"
        case giftItemID = "gift_item_id"
        case fishBalance = "fish_balance"
    }
}

@MainActor
enum MailboxService {
    private static let readKey = "peel.world.mailbox.readIDs"

    static func readIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: readKey) ?? [])
    }

    static func markRead(_ id: String) {
        var ids = readIDs()
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: readKey)
    }

    static func fetchLetters(
        remote: RemoteEndpoint?,
        language: String = "en",
        accessToken: String = KeychainTokenStore.accessToken
    ) async -> [MailboxLetter] {
        let fallbacks = MailboxLetter.localizedFallbackLetters(language: language)
        guard let remote else { return fallbacks }
        let url = remote.baseURL.appending(path: "rest/v1/announcements")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,title_i18n,body_i18n,gift_fish,gift_item_id,starts_at,ends_at,created_at"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "20")
        ]
        guard let requestURL = components?.url else { return fallbacks }
        var req = URLRequest(url: requestURL)
        req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        let bearer = accessToken.isEmpty ? remote.anonKey : accessToken
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return fallbacks
            }
            let rows = try announcementDecoder().decode([RemoteAnnouncementRow].self, from: data)
            let now = Date()
            let mapped: [MailboxLetter] = rows.compactMap { row in
                if let startsAt = row.startsAt, startsAt > now { return nil }
                if let endsAt = row.endsAt, endsAt <= now { return nil }
                let title = resolveLocalizedText(row.titleI18n ?? [:], language: language)
                let body = resolveLocalizedText(row.bodyI18n ?? [:], language: language)
                guard !title.isEmpty || !body.isEmpty else { return nil }
                return MailboxLetter(
                    id: row.id,
                    title: title.isEmpty ? L10n.text("world.mailbox.title", language: language) : title,
                    body: body,
                    giftFish: max(0, row.giftFish ?? 0),
                    giftItemID: row.giftItemID?.trimmingCharacters(in: .whitespacesAndNewlines),
                    createdAt: row.createdAt ?? row.startsAt ?? now
                )
            }
            return mapped.isEmpty ? fallbacks : mapped
        } catch {
            return fallbacks
        }
    }

    static func claimGift(letter: MailboxLetter, commerce: CommerceService) async {
        let idempotencyKey = "mail:gift:\(letter.id)"
        if let remote = commerce.remote, UUID(uuidString: letter.id) != nil {
            do {
                try await commerce.ensureAuthenticatedSession()
                let root = remote.baseURL.absoluteString.hasSuffix("/")
                    ? remote.baseURL.absoluteString
                    : remote.baseURL.absoluteString + "/"
                if let rpcURL = URL(string: root + "rest/v1/rpc/claim_announcement_gift") {
                    let body = try JSONSerialization.data(withJSONObject: [
                        "p_announcement_id": letter.id,
                        "p_idempotency_key": idempotencyKey
                    ])
                    var req = URLRequest(url: rpcURL)
                    req.httpMethod = "POST"
                    req.httpBody = body
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
                    let bearer = commerce.accessToken.isEmpty ? remote.anonKey : commerce.accessToken
                    req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

                    let (data, response) = try await URLSession.shared.data(for: req)
                    if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                        let decoded = try? JSONDecoder().decode(ClaimAnnouncementGiftResponse.self, from: data)
                        commerce.applyAnnouncementGiftResult(
                            fishBalance: decoded?.fishBalance,
                            giftItemID: decoded?.giftItemID ?? letter.giftItemID
                        )
                        return
                    }
                }
            } catch {
                // Fall back to local grant only when offline or unconfigured
            }
        }

        if letter.giftFish > 0 {
            ProgressLocalStore.grantLocalFallback(
                commerce: commerce,
                amount: letter.giftFish,
                reason: "announcement_gift",
                idempotencyKey: idempotencyKey,
                refID: letter.id
            )
        }
        if let itemID = letter.giftItemID, !itemID.isEmpty {
            commerce.applyAnnouncementGiftResult(fishBalance: nil, giftItemID: itemID)
        }
    }

    private static func resolveLocalizedText(_ map: [String: String], language: String) -> String {
        if let exact = map[language]?.trimmingCharacters(in: .whitespacesAndNewlines), !exact.isEmpty {
            return exact
        }
        let short = String(language.prefix(2)).lowercased()
        if let shortVal = map[short]?.trimmingCharacters(in: .whitespacesAndNewlines), !shortVal.isEmpty {
            return shortVal
        }
        if let en = map["en"]?.trimmingCharacters(in: .whitespacesAndNewlines), !en.isEmpty {
            return en
        }
        for fallbackCode in ["zh", "ja", "ko", "de", "fr", "es"] {
            if let val = map[fallbackCode]?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                return val
            }
        }
        return map.values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
    }

    private static func announcementDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
        }
        return decoder
    }
}

struct MailboxSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var letters: [MailboxLetter] = []
    @State private var readIDs: Set<String> = []
    @State private var loading = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if letters.isEmpty && !loading {
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
                            seed: 19
                        ) {
                            EmptyStage(
                                asset: .emptyJournal,
                                title: app.text("world.mailbox.title"),
                                bodyText: app.text("world.mailbox.empty")
                            )
                        }
                    } else {
                        ForEach(Array(letters.enumerated()), id: \.element.id) { idx, letter in
                            letterCard(letter, index: idx)
                        }
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x4D41_494C))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("world.mailbox.title"))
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
            .task {
                readIDs = MailboxService.readIDs()
                letters = MailboxLetter.localizedFallbackLetters(language: app.languageCode)
                loading = true
                if app.commerce.remote != nil && app.commerce.accessToken.isEmpty {
                    try? await app.commerce.ensureAuthenticatedSession()
                }
                letters = await MailboxService.fetchLetters(
                    remote: app.commerce.remote,
                    language: app.languageCode,
                    accessToken: app.commerce.accessToken
                )
                loading = false
            }
        }
    }

    private func formattedLetterDate(_ date: Date) -> String {
        date.formatted(
            .dateTime.year().month(.wide).day()
                .locale(Locale(identifier: app.languageCode))
        )
    }

    private func letterCard(_ letter: MailboxLetter, index: Int) -> some View {
        let isRead = readIDs.contains(letter.id)
        let tapeStyles: [WashiTapeStyle] = [.coral, .lavender, .sageGrid]
        let hasGift = letter.giftFish > 0 || !(letter.giftItemID?.isEmpty ?? true)

        return DeckledPaperCard(
            fill: isRead ? Palette.paperCream : Palette.butterSoft.opacity(0.65),
            padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
            seed: abs(letter.id.hashValue % 97) + 1
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !isRead {
                        Circle()
                            .fill(Palette.coral)
                            .frame(width: 8, height: 8)
                    }
                    Text(letter.title)
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Text(formattedLetterDate(letter.createdAt))
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }

                Text(letter.body)
                    .font(PeelTypography.body(size: 14.5, weight: .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !isRead {
                    HStack(spacing: 10) {
                        if hasGift {
                            let buttonTitle = letter.giftFish > 0
                                ? app.format("world.mailbox.claimGift", letter.giftFish)
                                : app.text("world.mailbox.claimItemGift")
                            StitchedPillButton(
                                buttonTitle,
                                role: .primary,
                                compact: true,
                                trailingSticker: letter.giftFish > 0 ? UIStickerAsset.badgeFishCoin.rawValue : nil
                            ) {
                                Task {
                                    await MailboxService.claimGift(letter: letter, commerce: app.commerce)
                                    PeelHaptics.celebrate(quietMode: quietMode)
                                    MailboxService.markRead(letter.id)
                                    readIDs = MailboxService.readIDs()
                                }
                            }
                        } else {
                            StitchedPillButton(app.text("world.mailbox.markRead"), role: .cream, compact: true) {
                                PeelHaptics.soft(quietMode: quietMode)
                                MailboxService.markRead(letter.id)
                                readIDs = MailboxService.readIDs()
                            }
                        }
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            WashiTapeStrip(
                style: tapeStyles[index % tapeStyles.count],
                width: 66,
                height: 16,
                rotationDegrees: index.isMultiple(of: 2) ? -1.8 : 1.6
            )
            .offset(x: 18, y: -6)
        }
        .padding(.top, 4)
    }
}

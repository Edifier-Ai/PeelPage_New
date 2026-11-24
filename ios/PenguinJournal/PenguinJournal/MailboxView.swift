import Foundation
import PenguinCore
import SwiftUI

struct MailboxLetter: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let body: String
    let giftFish: Int
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, body
        case giftFish = "gift_fish"
        case createdAt = "created_at"
    }

    static let fallbackLetters: [MailboxLetter] = [
        MailboxLetter(
            id: "welcome_cottage_letter",
            title: "Welcome to Your Polar Cottage",
            body: "Your penguin has fluffed the cushions and polished the window. Write a journal page anytime to warm up the cottage!",
            giftFish: 0,
            createdAt: Date()
        ),
        MailboxLetter(
            id: "aurora_festival_letter",
            title: "Aurora Lanterns Are Glowing",
            body: "The 14-day Aurora Lantern Festival is live! Check the Festival board in the cottage to unlock cozy decor.",
            giftFish: 0,
            createdAt: Date().addingTimeInterval(-3600)
        )
    ]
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

    static func fetchLetters(remote: RemoteEndpoint?) async -> [MailboxLetter] {
        guard let remote else { return MailboxLetter.fallbackLetters }
        let url = remote.baseURL.appending(path: "rest/v1/announcements")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,title,body,gift_fish,created_at"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "20")
        ]
        guard let requestURL = components?.url else { return MailboxLetter.fallbackLetters }
        var req = URLRequest(url: requestURL)
        req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(remote.anonKey)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return MailboxLetter.fallbackLetters
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let rows = try decoder.decode([MailboxLetter].self, from: data)
            return rows.isEmpty ? MailboxLetter.fallbackLetters : rows
        } catch {
            return MailboxLetter.fallbackLetters
        }
    }
}

struct MailboxSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var letters: [MailboxLetter] = MailboxLetter.fallbackLetters
    @State private var readIDs: Set<String> = []
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if letters.isEmpty {
                        EmptyStage(
                            asset: .emptyJournal,
                            title: app.text("world.mailbox.title"),
                            bodyText: app.text("world.mailbox.empty")
                        )
                    } else {
                        ForEach(letters) { letter in
                            letterCard(letter)
                        }
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("world.mailbox.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .task {
                readIDs = MailboxService.readIDs()
                loading = true
                letters = await MailboxService.fetchLetters(remote: app.commerce.remote)
                loading = false
            }
        }
    }

    private func letterCard(_ letter: MailboxLetter) -> some View {
        let isRead = readIDs.contains(letter.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isRead {
                    Circle()
                        .fill(Palette.coral)
                        .frame(width: 8, height: 8)
                }
                Text(letter.title)
                    .font(.system(.headline, design: .rounded))
                Spacer()
                Text(letter.createdAt, style: .date)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Palette.inkTertiary)
            }
            Text(letter.body)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)

            HStack {
                if !isRead {
                    Button(app.text("world.mailbox.markRead")) {
                        MailboxService.markRead(letter.id)
                        readIDs = MailboxService.readIDs()
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                if letter.giftFish > 0 && !isRead {
                    Button(app.format("world.mailbox.claimGift", letter.giftFish)) {
                        Task {
                            _ = await app.commerce.claimReward(reason: "return_gift", ref: "mail:\(letter.id)")
                            MailboxService.markRead(letter.id)
                            readIDs = MailboxService.readIDs()
                        }
                    }
                    .buttonStyle(PaperButtonStyle())
                }
            }
        }
        .padding(16)
        .background(isRead ? Palette.surface : Color("butterSoft"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }
}

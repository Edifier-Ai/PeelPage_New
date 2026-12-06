import Foundation
import PenguinCore

struct PublicPenguinSubset: Codable, Equatable, Sendable {
    var name: String = "Pip"
    var outfit: [String: String] = [:]
    var mood: String = "calm"
    var affectionXP: Int = 0
    var room: PenguinRoomLayout = .init()

    init(
        name: String = "Pip",
        outfit: [String: String] = [:],
        mood: String = "calm",
        affectionXP: Int = 0,
        room: PenguinRoomLayout = .init()
    ) {
        self.name = name
        self.outfit = outfit
        self.mood = mood
        self.affectionXP = affectionXP
        self.room = room
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Pip"
        outfit = try container.decodeIfPresent([String: String].self, forKey: .outfit) ?? [:]
        mood = try container.decodeIfPresent(String.self, forKey: .mood) ?? "calm"
        affectionXP = try container.decodeIfPresent(Int.self, forKey: .affectionXP) ?? 0
        room = try container.decodeIfPresent(PenguinRoomLayout.self, forKey: .room) ?? .init()
    }
}

struct FriendSummary: Codable, Identifiable, Equatable {
    var id: String
    var displayCode: String
    var penguin: PublicPenguinSubset
    var greetedToday: Bool
    var receivedGreetingToday: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case displayCode = "display_code"
        case penguin
        case greetedToday = "greeted_today"
        case receivedGreetingToday = "received_greeting_today"
    }
}

struct FriendRequestSummary: Codable, Identifiable, Equatable {
    var id: String
    var displayCode: String
    var penguin: PublicPenguinSubset
    var createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case displayCode = "display_code"
        case penguin
        case createdAt = "created_at"
    }
}

struct FriendsSnapshot: Codable, Equatable {
    var friends: [FriendSummary] = []
    var incomingRequests: [FriendRequestSummary] = []
    var outgoingRequests: [FriendRequestSummary] = []
    var greetingsSentToday: Int = 0
    var maxGreetingsPerDay: Int = 3

    enum CodingKeys: String, CodingKey {
        case friends
        case incomingRequests = "incoming_requests"
        case outgoingRequests = "outgoing_requests"
        case greetingsSentToday = "greetings_sent_today"
        case maxGreetingsPerDay = "max_greetings_per_day"
    }
}

@MainActor
@Observable
final class FriendsService {
    private(set) var snapshot = FriendsSnapshot()
    private(set) var isLoading = false
    var errorMessage: String?

    init() {}

    func isConfigured(commerce: CommerceService) -> Bool {
        commerce.remote != nil
    }

    func refresh(commerce: CommerceService, language: String? = nil) async {
        guard commerce.remote != nil else {
            snapshot = FriendsSnapshot()
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let data = try await callRPC(name: "list_friends", body: [:], commerce: commerce)
            snapshot = try JSONDecoder().decode(FriendsSnapshot.self, from: data)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendRequest(displayCode: String, commerce: CommerceService) async -> Bool {
        let trimmed = displayCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return false }
        errorMessage = nil
        do {
            _ = try await callRPC(
                name: "friend_request",
                body: ["p_display_code": trimmed],
                commerce: commerce
            )
            await refresh(commerce: commerce)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func respond(friendID: String, accept: Bool, commerce: CommerceService) async {
        errorMessage = nil
        do {
            _ = try await callRPC(
                name: "friend_respond",
                body: ["p_friend_id": friendID, "p_accept": accept],
                commerce: commerce
            )
            await refresh(commerce: commerce)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(friendID: String, commerce: CommerceService) async {
        errorMessage = nil
        do {
            _ = try await callRPC(
                name: "friend_remove",
                body: ["p_friend_id": friendID],
                commerce: commerce
            )
            await refresh(commerce: commerce)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func block(friendID: String, commerce: CommerceService) async {
        errorMessage = nil
        do {
            _ = try await callRPC(
                name: "friend_block",
                body: ["p_friend_id": friendID],
                commerce: commerce
            )
            await refresh(commerce: commerce)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func greet(friend: FriendSummary, commerce: CommerceService) async -> Int? {
        errorMessage = nil
        guard commerce.remote != nil else { return nil }
        let key = "greet:\(friend.id):\(DateKeys.day(Date(), timeZone: TimeZone(secondsFromGMT: 0) ?? .current)):\(UUID().uuidString)"
        do {
            let data = try await callRPC(
                name: "friend_greet",
                body: ["p_friend_id": friend.id, "p_idempotency_key": key],
                commerce: commerce
            )
            let decoded = try JSONDecoder().decode(GreetResponse.self, from: data)
            await commerce.refreshRemote()
            await refresh(commerce: commerce)
            return decoded.delta
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func giftStickerPack(to friend: FriendSummary, pack: StickerPack, commerce: CommerceService) async -> Bool {
        errorMessage = nil
        let key = "gift:\(pack.id):\(friend.displayCode):\(UUID().uuidString)"
        do {
            _ = try await callRPC(
                name: "gift_sticker_pack",
                body: [
                    "p_friend_display_code": friend.displayCode,
                    "p_pack_id": pack.id,
                    "p_idempotency_key": key
                ],
                commerce: commerce
            )
            await commerce.refreshRemote()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func callRPC(name: String, body: [String: Any], commerce: CommerceService) async throws -> Data {
        guard let remote = commerce.remote else {
            throw NSError(domain: "PeelPage.Social", code: 1, userInfo: [NSLocalizedDescriptionKey: "Supabase is not configured"])
        }
        if commerce.accessToken.isEmpty {
            try await commerce.ensureAuthenticatedSession()
        }
        guard !commerce.accessToken.isEmpty else {
            throw NSError(domain: "PeelPage.Social", code: 2, userInfo: [NSLocalizedDescriptionKey: "Session unavailable"])
        }
        let root = remote.baseURL.absoluteString.hasSuffix("/") ? remote.baseURL.absoluteString : remote.baseURL.absoluteString + "/"
        guard let url = URL(string: root + "rest/v1/rpc/\(name)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(commerce.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "request failed"
            throw NSError(domain: "PeelPage.Social", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return data
    }
}

private struct GreetResponse: Decodable {
    var status: String
    var delta: Int?
    var fishBalance: Int?

    enum CodingKeys: String, CodingKey {
        case status, delta
        case fishBalance = "fish_balance"
    }
}

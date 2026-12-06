import Foundation

public struct LittlePalGame: Decodable, Sendable {
    public struct Match: Decodable, Sendable {
        public let cells: [[Int]]
        public let turn: Int?
        public let winner: Int?
        public let isDraw: Bool

        private enum CodingKeys: String, CodingKey { case cells, turn, result }

        public init(from decoder: Decoder) throws {
            let input = try decoder.container(keyedBy: CodingKeys.self)
            cells = try input.decode([[Int]].self, forKey: .cells)
            turn = try input.decodeIfPresent(Int.self, forKey: .turn)
            winner = try? input.decode(Int.self, forKey: .result)
            isDraw = (try? input.decode(String.self, forKey: .result)) == "draw"
        }
    }
    public let revision: Int
    public let player: Int?
    public let match: Match?
    public let treats: Int
    public let feedableTreats: Int?
    public let canPlay: Bool
}

public enum LittlePalGameAction: String, Encodable, Sendable { case start, drop, feed }

private struct LittlePalGameWrite: Encodable {
    let action: LittlePalGameAction
    let revision: Int
    let column: Int?
}

public struct LittlePalAlert: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: String
    public let entityId: String
    public let title: String
    public let readAt: String?
    public let resolvedAt: String?
    public var opensDateSettings: Bool { kind == "LITTLE_PAL_DATE" }
    public var opensTogetherNote: Bool { kind == "TOGETHER_NOTE_LEFT" }
    public var opensConnectFour: Bool {
        ["LITTLE_PAL_GAME_STARTED", "LITTLE_PAL_GAME_TURN", "LITTLE_PAL_GAME_WON"].contains(kind)
    }

    public func isActive(in relationshipID: UUID) -> Bool {
        resolvedAt == nil && UUID(uuidString: entityId) == relationshipID &&
            (opensDateSettings || opensTogetherNote || opensConnectFour || kind == "LITTLE_PAL_ADOPTION")
    }
}

private struct LittlePalAlertPage: Decodable { let items: [LittlePalAlert] }

protocol LittlePalService: Sendable {
    func littlePal(relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace
    func saveLittlePal(_ action: LittlePalAction, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace
}

extension LockedInAPI: LittlePalService {
    func connectFour(in id: UUID, ownerID: String, action: LittlePalGameAction? = nil,
                     revision: Int = 0, column: Int? = nil) async throws -> LittlePalGame {
        let payload = try action.map { try JSONEncoder().encode(LittlePalGameWrite(action: $0, revision: revision, column: column)) }
        return try await decode(LittlePalGame.self, data: request(littlePalPath(id) + "/connect-four",
            method: payload == nil ? "GET" : "POST", body: payload, ownerID: ownerID, purpose: .littlePal))
    }
    func setLittlePalPushToken(_ token: String?, ownerID: String) async throws {
        let body = try JSONEncoder().encode(["token": token])
        _ = try await request("/api/journey/little-pal/push-device", method: "PUT", body: body, ownerID: ownerID)
    }

    func littlePalAlerts() async throws -> [LittlePalAlert] {
        try await decode(LittlePalAlertPage.self,
                         data: request("/api/journey/notifications")).items
    }

    func markLittlePalAlertRead(_ id: String) async throws {
        guard let value = Int64(id), value > 0, String(value) == id else { throw LockedInError.unexpectedResponse }
        _ = try await request("/api/journey/notifications/\(value)/read", method: "PUT")
    }

    func littlePal(relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        try await decodeLittlePal(request(littlePalPath(relationshipID), ownerID: ownerID, purpose: .littlePal))
    }

    func saveLittlePal(_ action: LittlePalAction, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        let input: LittlePalWrite
        switch action {
        case .proposeAdoption(let raw, let version):
            guard let name = LittlePalName.normalized(raw) else { throw LockedInError.invalidLittlePal }
            input = .init(action: "proposeAdoption", name: name, version: version)
        case .confirmAdoption(let version):
            input = .init(action: "confirmAdoption", version: version)
        case .withdrawAdoption(let version):
            input = .init(action: "withdrawAdoption", version: version)
        case .proposeDay(let day):
            guard LittlePalDayMath.acceptsStartDay(day) else { throw LockedInError.invalidLittlePal }
            input = .init(action: "proposeDay", day: day)
        case .confirmDay(let version):
            guard (1...2_000_000_000).contains(version) else { throw LockedInError.littlePalChanged }
            input = .init(action: "confirmDay", version: version)
        case .withdrawDay(let version):
            guard (1...2_000_000_000).contains(version) else { throw LockedInError.littlePalChanged }
            input = .init(action: "withdrawDay", version: version)
        }
        return try await decodeLittlePal(request(littlePalPath(relationshipID), method: "POST",
                                                  body: JSONEncoder().encode(input), ownerID: ownerID, purpose: .littlePal))
    }

    private func littlePalPath(_ id: UUID) -> String {
        "/api/journey/relationships/\(id.uuidString.lowercased())/little-pal"
    }

    private func decodeLittlePal(_ data: Data) throws -> LittlePalSpace {
        let value = try decode(LittlePalSpace.self, data: data)
        guard value.isValid else { throw LockedInError.unexpectedResponse }
        return value
    }
}

private struct LittlePalWrite: Encodable {
    let action: String
    var name: String? = nil
    var day: String? = nil
    var version: Int? = nil
}

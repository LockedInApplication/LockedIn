import Foundation

public enum RoomShelfID: Hashable, Codable, Sendable {
    case marriage, dateIdeas, unsorted, custom(UUID)

    var key: String {
        switch self {
        case .marriage: "marriage"
        case .dateIdeas: "date-ideas"
        case .unsorted: "unsorted"
        case .custom(let id): id.uuidString.lowercased()
        }
    }

    public init(from decoder: any Decoder) throws {
        let field = try decoder.singleValueContainer()
        let key = try field.decode(String.self)
        switch key {
        case "marriage": self = .marriage
        case "date-ideas": self = .dateIdeas
        case "unsorted": self = .unsorted
        default:
            guard let id = UUID(uuidString: key) else {
                throw DecodingError.dataCorruptedError(in: field, debugDescription: "Expected a Room to Talk shelf.")
            }
            self = .custom(id)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var field = encoder.singleValueContainer()
        try field.encode(key)
    }
}

public struct RoomShelf: Identifiable, Decodable, Equatable, Sendable {
    public let id: RoomShelfID
    public let name: String
}

public enum RoomPhase: String, Decodable, Sendable {
    case saved = "SAVED", suggested = "SUGGESTED", talkNext = "TALK_NEXT", discussed = "DISCUSSED"
}

public enum RoomMember: String, Decodable, Sendable {
    case you, partner
}

public struct RoomTopic: Identifiable, Decodable, Equatable, Sendable {
    public let id: UUID
    public let question: String
    public let yours: Bool
    public internal(set) var shelf: RoomShelfID
    public internal(set) var phase: RoomPhase
    public internal(set) var suggestedBy: RoomMember?
    public internal(set) var inPersonBy: RoomMember?
    public internal(set) var takeaway: String?
    public internal(set) var messageCount: Int

    public var hasThread: Bool { phase == .talkNext || messageCount > 0 }
}

public struct RoomLibrary: Decodable, Equatable, Sendable {
    public internal(set) var shelves: [RoomShelf]
    public internal(set) var topics: [RoomTopic]

    public func topic(_ id: UUID) -> RoomTopic? { topics.first { $0.id == id } }
    public func shelf(_ id: RoomShelfID) -> RoomShelf? { shelves.first { $0.id == id } }

    mutating func update(_ topic: RoomTopic) {
        topics.removeAll { $0.id == topic.id }
        topics.insert(topic, at: 0)
    }

    mutating func removeShelf(_ shelf: RoomShelfID) {
        shelves.removeAll { $0.id == shelf }
        for index in topics.indices where topics[index].shelf == shelf { topics[index].shelf = .unsorted }
    }

    var isConsistent: Bool {
        let ids = Set(shelves.map(\.id))
        return ids.contains(.unsorted) && shelves.count == ids.count && topics.count == Set(topics.map(\.id)).count &&
            topics.allSatisfy { ids.contains($0.shelf) && $0.messageCount >= 0 && ($0.phase == .suggested) == ($0.suggestedBy != nil) }
    }
}

public enum RoomMessageKind: String, Codable, CaseIterable, Sendable {
    case reply = "REPLY", question = "QUESTION"
}

public struct RoomQuote: Decodable, Equatable, Sendable {
    public let id: UUID
    public let body: String
    public let yours: Bool
}

public struct RoomMessage: Identifiable, Decodable, Equatable, Sendable {
    public let id: UUID
    public let kind: RoomMessageKind
    public let body: String
    public let yours: Bool
    public let replyTo: RoomQuote?
    let createdAt: String

    public var canAnswer: Bool { !yours && kind == .question }

    static func merged(_ current: [Self], _ new: [Self]) -> [Self] {
        var byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        for item in new { byID[item.id] = item }
        return byID.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }
}

struct RoomThreadPage: Decodable, Sendable {
    let messages: [RoomMessage]
    let before: UUID?
}

public enum RoomText {
    public static let shelfLimit = 48
    public static let topicLimit = 200
    public static let replyLimit = 420
    public static let takeawayLimit = 280

    public static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public static func cleaned(_ text: String, max: Int) -> String? {
        let value = trimmed(text)
        return !value.isEmpty && value.utf16.count <= max && !value.utf16.contains(0) ? value : nil
    }
}

public enum RoomTopicAction: Equatable, Sendable {
    case suggest, withdraw, start, later, discuss(String?), reopen

    var key: String {
        switch self {
        case .suggest: "suggest"
        case .withdraw: "withdraw"
        case .start: "start"
        case .later: "later"
        case .discuss: "discuss"
        case .reopen: "reopen"
        }
    }

    func allows(_ topic: RoomTopic) -> Bool {
        switch self {
        case .suggest: topic.phase == .saved
        case .withdraw: topic.phase == .suggested && topic.suggestedBy == .you
        case .start, .later: topic.phase == .suggested && topic.suggestedBy == .partner
        case .discuss: topic.phase == .talkNext || topic.phase == .saved
        case .reopen: topic.phase == .discussed
        }
    }
}

public enum RoomEdit: Equatable, Sendable {
    case addShelf(RoomShelfID, String)
    case deleteShelf(RoomShelfID)
    case addTopic(UUID, String, RoomShelfID)
    case moveTopic(UUID, RoomShelfID)
    case transition(UUID, RoomTopicAction)
    case inPerson(UUID, Bool)
    case message(UUID, id: UUID, kind: RoomMessageKind, body: String, replyTo: UUID?)

    var hasValidInput: Bool {
        switch self {
        case .addShelf(.custom, let name): RoomText.cleaned(name, max: RoomText.shelfLimit) == name
        case .addShelf, .deleteShelf(.unsorted): false
        case .addTopic(_, let question, _): RoomText.cleaned(question, max: RoomText.topicLimit) == question
        case .transition(_, .discuss(.some(let text))): RoomText.cleaned(text, max: RoomText.takeawayLimit) == text
        case .message(_, _, let kind, let body, let replyTo):
            RoomText.cleaned(body, max: RoomText.replyLimit) == body && (replyTo == nil || kind == .reply)
        default: true
        }
    }
}

public enum RoomReceipt: Sendable {
    case shelf(RoomShelf)
    case deletedShelf(RoomShelfID)
    case topic(RoomTopic)
    case message(topicID: UUID, RoomMessage)
}

protocol RoomTalkService: Sendable {
    func readRoom(in relationshipID: UUID, ownerID: String) async throws -> RoomLibrary
    func readRoomThread(_ id: UUID, before: UUID?, in relationshipID: UUID, ownerID: String) async throws -> RoomThreadPage
    func writeRoom(_ edit: RoomEdit, in relationshipID: UUID, ownerID: String) async throws -> RoomReceipt
}

import Foundation

public enum ChatKey: Hashable, Sendable {
    case shared(UUID)
    case discovery(UUID)
}

public struct InboxThread: Identifiable, Equatable, Sendable {
    public enum Source: Equatable, Sendable { case together, direct, discovery }

    public let id: ChatKey
    public let partnerName: String
    public let source: Source

    public init(id: ChatKey, partnerName: String, source: Source) {
        self.id = id
        self.partnerName = partnerName
        self.source = source
    }
}

public struct InboxPage: Equatable, Sendable {
    public let threads: [InboxThread]
    public let nextCursor: UUID?
    public let isPartial: Bool
    let sharedByDiscoveryID: [UUID: UUID]

    init(threads: [InboxThread], nextCursor: UUID?, isPartial: Bool, sharedByDiscoveryID: [UUID: UUID] = [:]) {
        self.threads = threads
        self.nextCursor = nextCursor
        self.isPartial = isPartial
        self.sharedByDiscoveryID = sharedByDiscoveryID
    }
}

public struct ChatMessage: Identifiable, Decodable, Equatable, Sendable {
    public enum Author: String, Decodable, Sendable {
        case me = "self"
        case partner
    }

    public let id: UUID
    public let sequence: String
    public let author: Author
    public let text: String
    public let createdAt: String
}

public struct ChatPage: Decodable, Equatable, Sendable {
    public let items: [ChatMessage]
    public let nextCursor: String?
}

public enum ReportReason: String, CaseIterable, Identifiable, Sendable {
    case harassment = "HARASSMENT"
    case impersonation = "IMPERSONATION"
    case spam = "SPAM"
    case other = "OTHER"

    public var id: Self { self }
}

public enum ReportDetail {
    public static let limit = 1_000

    public static func normalized(_ text: String) -> String? {
        let detail = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard detail.utf16.count <= limit, !detail.utf16.contains(0) else { return nil }
        return detail
    }
}

public enum MessageText {
    public static let limit = 2_000
    // Match ECMAScript String.trim(), which the API applies before saving.
    private static let webWhitespace = CharacterSet(charactersIn:
        "\u{0009}\u{000A}\u{000B}\u{000C}\u{000D}\u{0020}\u{00A0}\u{1680}" +
        "\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}" +
        "\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")

    public static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: webWhitespace) }

    public static func normalized(_ text: String) -> String? {
        let message = trimmed(text)
        guard !message.isEmpty, !message.utf16.contains(0), message.utf16.count <= limit else { return nil }
        return message
    }
}

protocol InboxService: Sendable {
    func inbox(ownerID: String, before: UUID?) async throws -> InboxPage
    func messages(in chat: ChatKey, ownerID: String, before: String?) async throws -> ChatPage
    func sendMessage(_ text: String, in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> ChatMessage
    func block(_ chat: ChatKey, ownerID: String) async throws
    func report(_ messageID: UUID, in chat: ChatKey, ownerID: String, reason: ReportReason, detail: String, requestID: UUID) async throws
}

extension LockedInError {
    var endsSession: Bool {
        self == .sessionExpired || self == .emailNotVerified || self == .accountChanged
    }
}

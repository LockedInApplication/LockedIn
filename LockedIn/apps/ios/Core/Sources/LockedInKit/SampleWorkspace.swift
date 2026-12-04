import Foundation

actor SampleWorkspace: WorkspaceService, InboxService {
    private let owner = "sample-avery"
    private let pair = UUID(uuidString: "a1146de0-8076-409e-b34d-04b7f8b340e9")!
    private let chatID = UUID(uuidString: "12c0ef44-af7e-4edd-b102-16cf90ad4c1f")!
    private var chat: ChatKey { .shared(chatID) }
    private var yours: HomeNotes.Note?
    private var blocked = false
    private var receipts: [UUID: ChatMessage] = [:]
    private var transcript: [ChatMessage] = [
        .init(id: UUID(), sequence: "1", author: .partner, text: "Still up for a walk this weekend?", createdAt: "2026-12-04T16:05:00Z"),
    ]

    func signIn(email: String, password: String) async throws -> String { owner }

    func overview() async throws -> WorkspaceOverview {
        .init(user: .init(id: owner, name: "Avery", email: "avery@example.test"),
              relationship: .init(id: pair, isMutuallyLockedIn: true, partner: .init(name: "Sam")),
              messaging: .init(enabled: true, conversationId: blocked ? nil : chatID))
    }

    func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        guard relationshipID == pair, ownerID == owner else { throw LockedInError.spaceUnavailable }
        return .init(yours: yours,
                     partner: .init(text: "I’m glad we made time for that walk. Let’s do it again soon.", updatedAt: "2026-12-04T16:00:00Z"))
    }

    func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        guard relationshipID == pair, ownerID == owner else { throw LockedInError.spaceUnavailable }
        guard let text = NoteText.normalized(text) else { throw LockedInError.invalidNote }
        yours = .init(text: text, updatedAt: Date().ISO8601Format())
        return try await notes(relationshipID: relationshipID, ownerID: ownerID)
    }

    func inbox(ownerID: String, before: UUID?) async throws -> InboxPage {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        return .init(threads: blocked ? [] : [.init(id: chat, partnerName: "Sam", source: .together)], nextCursor: nil, isPartial: false)
    }

    func messages(in chat: ChatKey, ownerID: String, before: String?) async throws -> ChatPage {
        try check(chat, ownerID: ownerID)
        return .init(items: transcript, nextCursor: nil)
    }

    func sendMessage(_ text: String, in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> ChatMessage {
        try check(chat, ownerID: ownerID)
        guard let message = MessageText.normalized(text) else { throw LockedInError.invalidMessage }
        if let saved = receipts[requestID] { return saved }
        let saved = ChatMessage(id: UUID(), sequence: String(transcript.count + 1), author: .me, text: message, createdAt: Date().ISO8601Format())
        receipts[requestID] = saved
        transcript.append(saved)
        return saved
    }

    func block(_ chat: ChatKey, ownerID: String) async throws {
        try check(chat, ownerID: ownerID)
        blocked = true
        receipts = [:]
        transcript = []
    }

    func report(_ messageID: UUID, in chat: ChatKey, ownerID: String, reason: ReportReason, detail: String, requestID: UUID) async throws {
        try check(chat, ownerID: ownerID)
        guard transcript.contains(where: { $0.id == messageID && $0.author == .partner }) else { throw LockedInError.spaceUnavailable }
    }

    private func check(_ candidate: ChatKey, ownerID: String) throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard chat == candidate, !blocked else { throw LockedInError.spaceUnavailable }
    }

    func close() async { await discardSession() }
    func discardSession() async {
        yours = nil
        blocked = true
        receipts = [:]
        transcript = []
    }
}

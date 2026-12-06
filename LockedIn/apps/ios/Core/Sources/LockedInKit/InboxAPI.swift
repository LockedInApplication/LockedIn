import Foundation

extension LockedInAPI: InboxService, DirectLockInService {
    func inbox(ownerID: String, before: UUID?) async throws -> InboxPage {
        let overview = try await overview()
        guard overview.user.id == ownerID else { throw LockedInError.accountChanged }
        async let discovery = discoveryThreads(ownerID: ownerID, before: before)

        let direct = overview.directChats ?? []
        let togetherID = overview.togetherChatID
        let togetherName = overview.relationship.flatMap { relationship in
            relationship.isMutuallyLockedIn ? relationship.partner.messagingDisplayName : nil
        }
        var aliases: [UUID: UUID] = [:]
        for row in direct {
            if let connectionID = row.discoveryConnectionId { aliases[connectionID] = row.conversationId }
        }
        var threads = direct.map {
            let isTogether = $0.conversationId == togetherID
            return InboxThread(id: .shared($0.conversationId),
                               partnerName: (isTogether ? togetherName : nil) ?? $0.partner.publicName,
                               source: isTogether ? .together : .direct)
        }
        var isPartial = false
        if let togetherID, !threads.contains(where: { $0.id == .shared(togetherID) }) {
            do {
                let metadata: ChatMetadata = try await owned(ChatKey.shared(togetherID).path, ownerID: ownerID)
                guard metadata.id == togetherID else { throw LockedInError.unexpectedResponse }
                if metadata.canChat {
                    threads.insert(.init(id: .shared(togetherID), partnerName: togetherName ?? metadata.partner.publicName,
                                         source: .together), at: 0)
                    if let connectionID = metadata.opening?.connectionId { aliases[connectionID] = togetherID }
                }
            } catch let failure as LockedInError {
                if failure.endsSession { throw failure }
                isPartial = failure != .spaceUnavailable
            }
        }

        let page = try await discovery
        var seen = Set(threads.map(\.id))
        for row in page.items where row.canChat == true && aliases[row.id] == nil {
            let key = row.directConversationId.map(ChatKey.shared) ?? .discovery(row.id)
            if let sharedID = row.directConversationId { aliases[row.id] = sharedID }
            if seen.insert(key).inserted {
                threads.append(.init(id: key, partnerName: row.partner.publicName, source: row.directConversationId == nil ? .discovery : .direct))
            }
        }
        return .init(threads: threads, nextCursor: page.nextCursor, isPartial: isPartial || page.isPartial, sharedByDiscoveryID: aliases)
    }

    func messages(in chat: ChatKey, ownerID: String, before: String?) async throws -> ChatPage {
        try await owned(paged("\(chat.path)/messages", before: before), ownerID: ownerID)
    }

    func directLockIn(in chat: ChatKey, ownerID: String) async throws -> DirectLockInState? {
        guard case .shared(let id) = chat else { return nil }
        let metadata: DirectLockInMetadata = try await owned(chat.path, ownerID: ownerID)
        guard metadata.id == id else { throw LockedInError.unexpectedResponse }
        guard metadata.canChat else { throw LockedInError.spaceUnavailable }
        return metadata.lockIn
    }

    func chooseDirectLockIn(_ choice: DirectLockInChoice, in chat: ChatKey, ownerID: String) async throws -> DirectLockInState? {
        guard case .shared = chat else { throw LockedInError.spaceUnavailable }
        let state: DirectLockInState? = try await owned("\(chat.path)/lock-in", ownerID: ownerID, body: choice.body,
                                                        header: chat.ownerHeader, purpose: .directLockIn)
        guard choice.accepts(state) else { throw LockedInError.unexpectedResponse }
        return state
    }

    func sendMessage(_ text: String, in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> ChatMessage {
        guard let message = MessageText.normalized(text) else { throw LockedInError.invalidMessage }
        let saved: ChatMessage = try await owned("\(chat.path)/messages", ownerID: ownerID,
                                                  body: ["text": message, "requestId": requestID.wireValue], header: chat.ownerHeader)
        guard saved.author == .me, saved.text.utf8.elementsEqual(message.utf8) else { throw LockedInError.unexpectedResponse }
        return saved
    }

    func block(_ chat: ChatKey, ownerID: String) async throws {
        let path: String
        let body: [String: String]
        switch chat {
        case .shared:
            path = "\(chat.path)/block"
            body = [:]
        case .discovery(let id):
            path = "/api/discovery/blocks"
            body = ["connectionId": id.wireValue]
        }
        let _: ChatReceipt = try await owned(path, ownerID: ownerID, body: body, header: chat.ownerHeader)
    }

    func report(_ messageID: UUID, in chat: ChatKey, ownerID: String, reason: ReportReason, detail: String, requestID: UUID) async throws {
        guard let explanation = ReportDetail.normalized(detail) else { throw LockedInError.invalidReport }
        var body = ["reason": reason.rawValue, "requestId": requestID.wireValue]
        if !explanation.isEmpty { body["detail"] = explanation }
        let path: String
        switch chat {
        case .shared:
            path = "\(chat.path)/reports"
            body["messageId"] = messageID.wireValue
        case .discovery:
            path = "/api/discovery/reports"
            body["sourceType"] = "MESSAGE"
            body["sourceId"] = messageID.wireValue
        }
        let receipt: ChatReceipt = try await owned(path, ownerID: ownerID, body: body, header: chat.ownerHeader)
        guard receipt.received == true else { throw LockedInError.unexpectedResponse }
    }

    private func discoveryThreads(ownerID: String, before: UUID?) async throws -> DiscoveryThreads {
        do {
            let capability: DiscoveryCapability = try await owned("/api/discovery/me", ownerID: ownerID)
            guard capability.chatEnabled == true, capability.canChat ?? capability.canDiscover else { return .empty }
            return try await owned(paged("/api/discovery/connections", before: before?.wireValue), ownerID: ownerID)
        } catch let failure as LockedInError {
            if failure.endsSession { throw failure }
            return .init(items: [], nextCursor: nil, isPartial: failure != .spaceUnavailable)
        }
    }

    private func owned<T: Decodable>(_ path: String, ownerID: String, body: [String: String]? = nil,
                                    header: String = "X-Messaging-Owner", purpose: RequestPurpose = .standard) async throws -> T {
        let data = try await request(path, method: body == nil ? "GET" : "POST", body: body.map { try JSONEncoder().encode($0) },
                                     ownerID: body == nil ? nil : ownerID, ownerHeader: header, purpose: purpose)
        guard try decode(EnvelopeOwner.self, data: data).ownerId == ownerID else { throw LockedInError.accountChanged }
        return try decode(EnvelopeValue<T>.self, data: data).value
    }

    private func paged(_ path: String, before: String?) -> String {
        guard let before else { return path }
        var target = URLComponents()
        target.path = path
        target.queryItems = [URLQueryItem(name: "before", value: before)]
        return target.string ?? path
    }
}

private struct EnvelopeOwner: Decodable { let ownerId: String }
private struct EnvelopeValue<T: Decodable>: Decodable { let value: T }

private struct ChatMetadata: Decodable {
    struct Opening: Decodable { let connectionId: UUID }
    let id: UUID
    let canChat: Bool
    let partner: ChatPartner
    let opening: Opening?
}

private struct DirectLockInMetadata: Decodable {
    let id: UUID
    let canChat: Bool
    let lockIn: DirectLockInState?
}

private struct ChatReceipt: Decodable {
    let id: UUID
    let received: Bool?
}

private struct DiscoveryCapability: Decodable {
    let canDiscover: Bool
    let canChat: Bool?
    let chatEnabled: Bool?
}

private struct DiscoveryThreads: Decodable, Sendable {
    struct Row: Decodable, Sendable {
        let id: UUID
        let canChat: Bool?
        let directConversationId: UUID?
        let partner: ChatPartner
    }
    let items: [Row]
    let nextCursor: UUID?
    private let partial: Bool?

    var isPartial: Bool { partial == true }
    static let empty = Self(items: [], nextCursor: nil, isPartial: false)

    init(items: [Row], nextCursor: UUID?, isPartial: Bool) {
        self.items = items
        self.nextCursor = nextCursor
        self.partial = isPartial
    }
}

private extension ChatKey {
    var path: String {
        switch self {
        case .shared(let id): "/api/messaging/conversations/\(id.wireValue)"
        case .discovery(let id): "/api/discovery/connections/\(id.wireValue)"
        }
    }

    var ownerHeader: String {
        switch self {
        case .shared: "X-Messaging-Owner"
        case .discovery: "X-Discovery-Owner"
        }
    }
}

private extension UUID {
    var wireValue: String { uuidString.lowercased() }
}

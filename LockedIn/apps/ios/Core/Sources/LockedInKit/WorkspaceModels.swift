import Foundation

public struct WorkspaceOverview: Decodable, Equatable, Sendable {
    public struct Member: Decodable, Equatable, Sendable {
        public let id: String
        public let name: String?
        public let email: String
    }

    public struct Relationship: Decodable, Equatable, Sendable {
        public struct Partner: Decodable, Equatable, Sendable {
            public let name: String
            private let email: String?

            init(name: String, email: String? = nil) {
                self.name = name
                self.email = email
            }

            public var messagingDisplayName: String? {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                // The overview can use the account email as its last-resort name.
                guard !trimmed.isEmpty, trimmed.caseInsensitiveCompare(email ?? "") != .orderedSame else { return nil }
                return trimmed
            }
        }

        public let id: UUID
        public let isMutuallyLockedIn: Bool
        public let partner: Partner
        public private(set) var mutuallyLockedInAt: String?

        public func firstNoteHeadline(now: Date = .now) -> String {
            guard let raw = mutuallyLockedInAt,
                  let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw))
                    ?? (try? Date.ISO8601FormatStyle().parse(raw)),
                  (0..<86_400).contains(now.timeIntervalSince(date))
            else { return "Start with a little note" }
            return "You’re both locked in"
        }
    }

    public let user: Member
    public let relationship: Relationship?
    let messaging: MessagingLink?
    let directChats: [DirectThread]?
    let canInviteToChat: Bool?
    let lockIn: DirectLockInState?
    let simplePlans: [TogetherPlan]?
    let checkInWorkspace: CheckInWorkspace?
    let atlasWorkspace: AtlasWorkspace?

    public var togetherChatID: UUID? { messaging?.enabled == true ? messaging?.conversationId : nil }
    var allowsDirectInvite: Bool {
        messaging?.enabled == true && canInviteToChat == true && relationship?.isMutuallyLockedIn != true
    }

    var withoutPrivateSnapshots: Self {
        .init(user: user, relationship: relationship, messaging: messaging, directChats: directChats,
              canInviteToChat: canInviteToChat, lockIn: lockIn)
    }

    var withoutTogether: Self {
        .init(user: user, relationship: nil,
              messaging: messaging.map { .init(enabled: $0.enabled, conversationId: nil) },
              directChats: directChats?.filter { $0.conversationId != togetherChatID })
    }

    init(user: Member, relationship: Relationship?, messaging: MessagingLink? = nil,
         directChats: [DirectThread]? = nil, canInviteToChat: Bool? = nil, lockIn: DirectLockInState? = nil,
         simplePlans: [TogetherPlan]? = nil, checkInWorkspace: CheckInWorkspace? = nil, atlasWorkspace: AtlasWorkspace? = nil) {
        self.user = user
        self.relationship = relationship
        self.messaging = messaging
        self.directChats = directChats
        self.canInviteToChat = canInviteToChat
        self.lockIn = lockIn
        self.simplePlans = simplePlans
        self.checkInWorkspace = checkInWorkspace
        self.atlasWorkspace = atlasWorkspace
    }

    private enum CodingKeys: String, CodingKey {
        case user, relationship, messaging, directChats, canInviteToChat, lockIn, simplePlans, atlas
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        user = try fields.decode(Member.self, forKey: .user)
        relationship = try fields.decodeIfPresent(Relationship.self, forKey: .relationship)
        messaging = try fields.decodeIfPresent(MessagingLink.self, forKey: .messaging)
        directChats = try fields.decodeIfPresent([DirectThread].self, forKey: .directChats)
        canInviteToChat = try fields.decodeIfPresent(Bool.self, forKey: .canInviteToChat)
        lockIn = try fields.decodeIfPresent(DirectLockInState.self, forKey: .lockIn)
        // Keep the rest of the workspace available if the plans feed is absent,
        // blocked, or contains an unrecognized record. Only [] means empty.
        if relationship?.isMutuallyLockedIn == true,
           let decoded = try? fields.decode([TogetherPlan].self, forKey: .simplePlans),
           Set(decoded.map(\.id)).count == decoded.count {
            simplePlans = decoded
        } else {
            simplePlans = nil
        }
        if relationship?.isMutuallyLockedIn == true, let checkIns = try? CheckInWorkspace(from: decoder), checkIns.consistent {
            checkInWorkspace = checkIns
        } else {
            checkInWorkspace = nil
        }
        if relationship?.isMutuallyLockedIn == true, let atlas = try? fields.decode(AtlasWorkspace.self, forKey: .atlas), atlas.consistent {
            atlasWorkspace = atlas
        } else {
            atlasWorkspace = nil
        }
    }

    struct MessagingLink: Decodable, Equatable, Sendable {
        let enabled: Bool
        let conversationId: UUID?
    }

    struct DirectThread: Decodable, Equatable, Sendable {
        let conversationId: UUID
        let discoveryConnectionId: UUID?
        let partner: ChatPartner
    }
}

struct ChatPartner: Decodable, Equatable, Sendable {
    let publicName: String
}

public struct HomeNotes: Decodable, Equatable, Sendable {
    public struct Note: Decodable, Equatable, Sendable {
        public let text: String
        public let updatedAt: String
    }

    public let yours: Note?
    public let partner: Note?

    public init(yours: Note?, partner: Note?) {
        self.yours = yours
        self.partner = partner
    }

    private enum CodingKeys: String, CodingKey { case yours, partner }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        // Both keys are part of the contract. Explicit null means no note.
        self.yours = try fields.decode(Note?.self, forKey: .yours)
        self.partner = try fields.decode(Note?.self, forKey: .partner)
    }
}

public enum LockedInError: Error, Equatable, Sendable {
    case invalidOrigin, invalidNote, invalidMessage, invalidReport, wrongCredentials, emailNotVerified, sessionExpired
    case accountChanged, spaceUnavailable, connection, tooManyRequests, unexpectedResponse
    case invalidInviteEmail, inviteUnavailable, lockInChanged, planChanged, planNotReady, invalidPlan, planSuggestionLimit
    case invalidMemoryTitle, invalidMemoryPhoto, memoryShelfFull, memoryChanged
    case invalidMemoryEdit, invalidMemoryVoice, memoryEnvelopeLimit, memoryEnvelopeHasCaptions, memoryPinLimit
    case invalidRoomEdit, roomChanged, roomShelfExists, roomShelfLimit, roomTopicLimit
    case invalidCheckIn, checkInChanged
    case invalidAtlasEdit, atlasChanged
    case invalidDiscoveryProfile, discoveryProfileChanged, discoveryProfileUnavailable, discoveryPhotosNeedReview
    case discoveryBrowseChanged, discoveryCandidateUnavailable, discoveryLocationRequired, discoveryMatchingRequired
    case invalidLittlePal, littlePalChanged
}

public enum NoteText {
    public static let limit = 280

    public static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.utf16.contains(0), trimmed.utf16.count <= limit else { return nil }
        return trimmed
    }
}

public protocol WorkspaceService: Sendable {
    func signIn(email: String, password: String) async throws -> String
    func overview() async throws -> WorkspaceOverview
    func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes
    func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes
    func close() async
    func discardSession() async
}

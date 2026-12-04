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
        }

        public let id: UUID
        public let isMutuallyLockedIn: Bool
        public let partner: Partner
    }

    public let user: Member
    public let relationship: Relationship?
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
    case invalidOrigin, invalidNote, wrongCredentials, emailNotVerified, sessionExpired
    case accountChanged, spaceUnavailable, connection, tooManyRequests, unexpectedResponse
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

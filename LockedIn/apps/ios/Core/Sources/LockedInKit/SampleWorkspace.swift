import Foundation

actor SampleWorkspace: WorkspaceService {
    private let owner = "sample-avery"
    private let pair = UUID(uuidString: "a1146de0-8076-409e-b34d-04b7f8b340e9")!
    private var yours: HomeNotes.Note?

    func signIn(email: String, password: String) async throws -> String { owner }

    func overview() async throws -> WorkspaceOverview {
        .init(user: .init(id: owner, name: "Avery", email: "avery@example.test"),
              relationship: .init(id: pair, isMutuallyLockedIn: true, partner: .init(name: "Sam")))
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

    func close() async { yours = nil }
    func discardSession() async { yours = nil }
}

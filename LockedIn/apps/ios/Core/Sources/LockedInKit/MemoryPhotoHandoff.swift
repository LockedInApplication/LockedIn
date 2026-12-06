import Foundation

/// The app can become inactive while iOS presents Photos or Face ID. Only a
/// draft with an open picker can wait for fresh access; backgrounding ends it.
public struct MemoryPhotoHandoff: Sendable {
    public struct Session: Equatable, Sendable {
        public let ownerID: String
        public let relationshipID: UUID
        public let accessID: UUID

        public init(ownerID: String, relationshipID: UUID, accessID: UUID) {
            self.ownerID = ownerID
            self.relationshipID = relationshipID
            self.accessID = accessID
        }
    }

    private enum State {
        case open(Session), waitingForAccess, discarded
    }

    private let ownerID: String
    private let relationshipID: UUID
    private var state: State

    public init(session: Session) {
        ownerID = session.ownerID
        relationshipID = session.relationshipID
        state = .open(session)
    }

    public var session: Session? {
        if case .open(let session) = state { return session }
        return nil
    }

    @discardableResult public mutating func deactivate(choosingPhoto: Bool) -> Bool {
        if case .discarded = state { return false }
        state = choosingPhoto ? .waitingForAccess : .discarded
        return choosingPhoto
    }

    public mutating func discard() { state = .discarded }

    public mutating func revalidate(_ checked: Session) -> Bool {
        guard checked.ownerID == ownerID, checked.relationshipID == relationshipID else {
            discard()
            return false
        }
        switch state {
        case .waitingForAccess:
            state = .open(checked)
            return true
        case .open(let old) where old == checked:
            return true
        case .open, .discarded:
            discard()
            return false
        }
    }
}

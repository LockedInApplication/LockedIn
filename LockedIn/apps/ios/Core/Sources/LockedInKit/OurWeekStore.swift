import Foundation
import Observation

@MainActor @Observable public final class OurWeekStore {
    private struct Access {
        let relationshipID: UUID
        let id = UUID()
    }

    public private(set) var value: TogetherOurWeek?
    public private(set) var issue: LockedInError?
    public private(set) var isLoading = false
    private var access: Access?
    @ObservationIgnored private var visit = UUID()
    @ObservationIgnored private var request: UUID?

    private let service: any OurWeekService
    private let ownerID: String
    private let onSessionFailure: @MainActor (LockedInError) async -> Void

    init(service: any OurWeekService, ownerID: String, onSessionFailure: @escaping @MainActor (LockedInError) async -> Void) {
        self.service = service
        self.ownerID = ownerID
        self.onSessionFailure = onSessionFailure
    }

    public func accessID(in relationshipID: UUID) -> UUID? {
        access?.relationshipID == relationshipID ? access?.id : nil
    }

    func allowAccess(in relationshipID: UUID) {
        guard access?.relationshipID != relationshipID else { return }
        hidePrivateContent()
        access = .init(relationshipID: relationshipID)
    }

    func hidePrivateContent() {
        access = nil
        closeRecap()
    }

    /// Keep the access check, but never keep an unopened recap or its pending work.
    public func closeRecap() {
        visit = UUID()
        request = nil
        value = nil
        issue = nil
        isLoading = false
    }

    public func load(in relationshipID: UUID, accessID scope: UUID) async {
        guard accessID(in: relationshipID) == scope, !Task.isCancelled else { return }
        // A new visit or refresh supersedes an older task that might still be
        // unwinding from cancellation. Only the latest reply can update the UI.
        let attempt = UUID()
        request = attempt
        isLoading = true
        issue = nil
        defer {
            if request == attempt {
                request = nil
                isLoading = false
            }
        }
        do {
            let recap = try await service.fetchOurWeek(relationshipID: relationshipID, ownerID: ownerID)
            guard access?.id == scope, request == attempt, !Task.isCancelled else { return }
            value = recap
        } catch {
            guard access?.id == scope, request == attempt, !Task.isCancelled else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            if failure == .spaceUnavailable || failure.endsSession { hidePrivateContent() }
            value = nil
            issue = failure
            if failure.endsSession { await onSessionFailure(failure) }
        }
    }

    public func readThumbnail(_ photoID: UUID, in relationshipID: UUID, accessID scope: UUID) async throws -> Data {
        guard accessID(in: relationshipID) == scope, value?.memories.contains(where: { $0.id == photoID }) == true else {
            throw LockedInError.spaceUnavailable
        }
        let openedVisit = visit
        try Task.checkCancellation()
        let bytes: Data
        do {
            bytes = try await service.readMemoryPhoto(photoID, size: .thumbnail, relationshipID: relationshipID, ownerID: ownerID)
        } catch {
            if access?.id == scope, visit == openedVisit, !Task.isCancelled, let failure = error as? LockedInError {
                if failure.endsSession {
                    hidePrivateContent()
                    await onSessionFailure(failure)
                } else if failure == .spaceUnavailable && !isLoading {
                    // The item may have been removed, or the whole recap may
                    // now be denied. Recheck the recap before deciding.
                    await load(in: relationshipID, accessID: scope)
                }
            }
            throw error
        }
        try Task.checkCancellation()
        guard access?.id == scope, visit == openedVisit,
              value?.memories.contains(where: { $0.id == photoID }) == true else {
            throw LockedInError.spaceUnavailable
        }
        return bytes
    }
}

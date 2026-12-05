import Foundation
import Observation

@MainActor @Observable public final class TogetherMemoriesStore {
    public private(set) var photos: [TogetherMemory]?
    public private(set) var galleryIssue: LockedInError?
    public private(set) var isLoading = false
    public private(set) var isSharing = false

    private struct Access {
        let relationshipID: UUID
        let id = UUID()
    }

    private var access: Access?
    @ObservationIgnored private var galleryRevision = UUID()
    @ObservationIgnored private var checkingUnavailablePhoto = false
    private let service: any TogetherMemoryService
    private let ownerID: String
    private let onSessionFailure: @MainActor (LockedInError) async -> Void

    init(service: any TogetherMemoryService, ownerID: String,
         onSessionFailure: @escaping @MainActor (LockedInError) async -> Void) {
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
        publish(nil)
        galleryIssue = nil
        isLoading = false
        isSharing = false
        checkingUnavailablePhoto = false
    }

    public func load(in relationshipID: UUID) async {
        guard let scope = accessID(in: relationshipID), !isLoading, !isSharing, !Task.isCancelled else { return }
        let revision = galleryRevision
        isLoading = true
        galleryIssue = nil
        defer { if access?.id == scope { isLoading = false } }
        do {
            let fetched = try await service.fetchMemories(relationshipID: relationshipID, ownerID: ownerID)
            guard access?.id == scope, galleryRevision == revision, !Task.isCancelled else { return }
            publish(fetched)
        } catch {
            if access?.id == scope, galleryRevision == revision, !Task.isCancelled {
                publish(nil)
                galleryIssue = (error as? LockedInError) ?? .unexpectedResponse
            }
            await observeFailure(error, scope: scope)
        }
    }

    public func readPhoto(_ id: UUID, size: MemoryPhotoSize, in relationshipID: UUID, accessID scope: UUID) async throws -> Data {
        guard accessID(in: relationshipID) == scope, photos?.contains(where: { $0.id == id }) == true else {
            throw LockedInError.spaceUnavailable
        }
        try Task.checkCancellation()
        let bytes: Data
        do {
            bytes = try await service.readMemoryPhoto(id, size: size, relationshipID: relationshipID, ownerID: ownerID)
        } catch {
            if (error as? LockedInError) == .spaceUnavailable {
                await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
            } else {
                await observeFailure(error, scope: scope)
            }
            throw error
        }
        try Task.checkCancellation()
        guard access?.id == scope, photos?.contains(where: { $0.id == id }) == true else {
            throw LockedInError.spaceUnavailable
        }
        return bytes
    }

    func canShare(in relationshipID: UUID, accessID scope: UUID) -> Bool {
        accessID(in: relationshipID) == scope && photos != nil && !isSharing && !isLoading
    }

    func share(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, uploadID: UUID,
               in relationshipID: UUID, accessID scope: UUID) async throws -> UUID {
        guard canShare(in: relationshipID, accessID: scope) else { throw LockedInError.spaceUnavailable }
        guard let title = TogetherMemory.normalizedTitle(title) else { throw LockedInError.invalidMemoryTitle }
        try Task.checkCancellation()
        if let sourcePlanID, let existing = photos?.first(where: { $0.sourcePlanID == sourcePlanID }) {
            return existing.id
        }
        isSharing = true
        defer { if access?.id == scope { isSharing = false } }
        do {
            let receipt = try await service.sharePhoto(photo, title: title, sourcePlanID: sourcePlanID,
                                                       uploadID: uploadID, relationshipID: relationshipID, ownerID: ownerID)
            try requireCurrent(scope)
            let refreshed: [TogetherMemory]
            do {
                refreshed = try await service.fetchMemories(relationshipID: relationshipID, ownerID: ownerID)
            } catch LockedInError.tooManyRequests {
                // The upload was acknowledged. Report an unconfirmed save so
                // a retry keeps the original ID rather than adding another photo.
                throw LockedInError.unexpectedResponse
            }
            try requireCurrent(scope)
            guard let saved = refreshed.first(where: { $0.id == receipt.id && $0.sourcePlanID == sourcePlanID }),
                  sourcePlanID != nil || (saved.yours && saved.title == title) else {
                throw LockedInError.unexpectedResponse
            }
            publish(refreshed)
            return receipt.id
        } catch {
            await observeFailure(error, scope: scope)
            throw error
        }
    }

    private func recheckAfterUnavailablePhoto(in relationshipID: UUID, scope: UUID) async {
        // A photo and its space can both return 404. Check the gallery before
        // revoking access, or a web deletion would also close unrelated photos.
        guard accessID(in: relationshipID) == scope, !checkingUnavailablePhoto, !Task.isCancelled else { return }
        checkingUnavailablePhoto = true
        let revision = galleryRevision
        defer { if access?.id == scope { checkingUnavailablePhoto = false } }
        do {
            let fetched = try await service.fetchMemories(relationshipID: relationshipID, ownerID: ownerID)
            try requireCurrent(scope)
            if galleryRevision == revision {
                publish(fetched)
                galleryIssue = nil
            }
        } catch {
            if access?.id == scope, !Task.isCancelled {
                hidePrivateContent()
                galleryIssue = (error as? LockedInError) ?? .unexpectedResponse
            }
            await observeFailure(error, scope: scope)
        }
    }

    private func publish(_ photos: [TogetherMemory]?) {
        galleryRevision = UUID()
        self.photos = photos
    }

    private func requireCurrent(_ scope: UUID) throws {
        try Task.checkCancellation()
        guard access?.id == scope else { throw LockedInError.spaceUnavailable }
    }

    private func observeFailure(_ error: any Error, scope: UUID) async {
        guard let failure = error as? LockedInError else { return }
        if failure.endsSession {
            await onSessionFailure(failure)
        } else if failure == .spaceUnavailable, access?.id == scope, !Task.isCancelled {
            hidePrivateContent()
            galleryIssue = failure
        }
    }
}

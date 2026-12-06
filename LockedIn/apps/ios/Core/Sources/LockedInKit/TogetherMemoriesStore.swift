import Foundation
import Observation

@MainActor @Observable public final class TogetherMemoriesStore {
    private var gallery: MemoryGallery?
    public var photos: [TogetherMemory]? { gallery?.photos }
    public var envelopes: [MemoryEnvelope]? { gallery?.envelopes }
    public private(set) var galleryIssue: LockedInError?
    public private(set) var isLoading = false
    public private(set) var isSharing = false

    private struct Access {
        let relationshipID: UUID
        let id = UUID()
    }

    private var access: Access?
    @ObservationIgnored private var galleryRevision = UUID()
    @ObservationIgnored private var loadingGallery = false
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
        loadingGallery = false
        isSharing = false
        checkingUnavailablePhoto = false
    }

    public func load(in relationshipID: UUID, quietly: Bool = false) async {
        guard let scope = accessID(in: relationshipID), !loadingGallery, !checkingUnavailablePhoto, !isSharing,
              !Task.isCancelled else { return }
        let revision = galleryRevision
        loadingGallery = true
        isLoading = !quietly || gallery == nil
        galleryIssue = nil
        defer {
            if access?.id == scope {
                loadingGallery = false
                isLoading = false
            }
        }
        do {
            let fetched = try await service.fetchMemoryGallery(relationshipID: relationshipID, ownerID: ownerID)
            guard access?.id == scope, galleryRevision == revision, !isSharing, !Task.isCancelled else { return }
            publish(fetched)
        } catch {
            if access?.id == scope, galleryRevision == revision, !Task.isCancelled {
                let failure = (error as? LockedInError) ?? .unexpectedResponse
                let intermittent = failure == .connection || failure == .tooManyRequests || failure == .unexpectedResponse
                if !quietly || !intermittent || gallery == nil {
                    publish(nil)
                    galleryIssue = failure
                }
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

    public func readVoice(photoID: UUID, pinID: UUID, noteID: UUID, in relationshipID: UUID,
                          accessID scope: UUID) async throws -> MemoryVoiceClip {
        func currentNote() -> MemoryNote? { gallery?.pin(pinID, on: photoID)?.notes.first { $0.id == noteID } }
        guard accessID(in: relationshipID) == scope, let note = currentNote(), let duration = note.voiceDurationMs else {
            throw LockedInError.spaceUnavailable
        }
        try Task.checkCancellation()
        let clip: MemoryVoiceClip
        do {
            clip = try await service.fetchMemoryVoice(photoID: photoID, pinID: pinID, noteID: noteID,
                                                      relationshipID: relationshipID, ownerID: ownerID)
        } catch {
            if (error as? LockedInError) == .spaceUnavailable {
                await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
            } else { await observeFailure(error, scope: scope) }
            throw error
        }
        try requireCurrent(scope)
        guard currentNote() == note, clip.durationMs == duration else { throw LockedInError.memoryChanged }
        return clip
    }

    /// A lost response may have saved an edit. Invalidate an earlier quiet
    /// read so this recheck can confirm what actually reached the server.
    public func recheckUnconfirmedSave(in relationshipID: UUID, accessID scope: UUID) async {
        guard accessID(in: relationshipID) == scope, !checkingUnavailablePhoto, !Task.isCancelled else { return }
        galleryRevision = UUID()
        await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
    }

    public func apply(_ edit: MemoryEdit, in relationshipID: UUID, accessID scope: UUID) async throws {
        guard canShare(in: relationshipID, accessID: scope), let gallery else { throw LockedInError.spaceUnavailable }
        let edit = try edit.validated()
        try edit.check(in: gallery)
        try Task.checkCancellation()
        galleryRevision = UUID() // Invalidate a quiet read that began before this write.
        isSharing = true
        defer { if access?.id == scope { isSharing = false } }
        do {
            let receipt = try await service.applyMemoryEdit(edit, relationshipID: relationshipID, ownerID: ownerID)
            let checked = try await refreshAfterWrite(in: relationshipID, scope: scope)
            publish(checked)
            guard edit.isReflected(in: checked, receiptID: receipt) else { throw LockedInError.memoryChanged }
        } catch {
            if (error as? LockedInError) == .spaceUnavailable, access?.id == scope {
                await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
                if access?.id == scope { throw LockedInError.memoryChanged }
            } else if let failure = error as? LockedInError,
                      failure == .memoryChanged || failure == .memoryEnvelopeHasCaptions || failure == .memoryPinLimit {
                await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
            } else {
                await observeFailure(error, scope: scope)
            }
            throw error
        }
    }

    func canShare(in relationshipID: UUID, accessID scope: UUID) -> Bool {
        accessID(in: relationshipID) == scope && gallery != nil && !isSharing && !isLoading
    }

    func share(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, envelopeID: UUID? = nil, uploadID: UUID,
               in relationshipID: UUID, accessID scope: UUID) async throws -> UUID {
        guard canShare(in: relationshipID, accessID: scope) else { throw LockedInError.spaceUnavailable }
        guard let title = TogetherMemory.normalizedTitle(title) else { throw LockedInError.invalidMemoryTitle }
        if let envelopeID, gallery?.envelope(envelopeID) == nil { throw LockedInError.memoryChanged }
        try Task.checkCancellation()
        if let sourcePlanID, let existing = photos?.first(where: { $0.sourcePlanID == sourcePlanID }) {
            return existing.id
        }
        galleryRevision = UUID()
        isSharing = true
        defer { if access?.id == scope { isSharing = false } }
        do {
            let receipt = try await service.sharePhoto(photo, title: title, sourcePlanID: sourcePlanID,
                                                       envelopeID: envelopeID, uploadID: uploadID,
                                                       relationshipID: relationshipID, ownerID: ownerID)
            let refreshed = try await refreshAfterWrite(in: relationshipID, scope: scope)
            guard let saved = refreshed.photo(receipt.id), saved.sourcePlanID == sourcePlanID,
                  sourcePlanID != nil || (saved.yours && saved.title == title) else {
                throw LockedInError.unexpectedResponse
            }
            publish(refreshed)
            if sourcePlanID == nil, saved.envelopeID != envelopeID { throw LockedInError.memoryChanged }
            return receipt.id
        } catch {
            if envelopeID != nil, (error as? LockedInError) == .spaceUnavailable, access?.id == scope {
                await recheckAfterUnavailablePhoto(in: relationshipID, scope: scope)
                if access?.id == scope { throw LockedInError.memoryChanged }
            } else { await observeFailure(error, scope: scope) }
            throw error
        }
    }

    private func refreshAfterWrite(in relationshipID: UUID, scope: UUID) async throws -> MemoryGallery {
        try requireCurrent(scope)
        let fetched: MemoryGallery
        do {
            fetched = try await service.fetchMemoryGallery(relationshipID: relationshipID, ownerID: ownerID)
        } catch LockedInError.tooManyRequests {
            // Acknowledged writes must retain their IDs if confirmation is interrupted.
            throw LockedInError.unexpectedResponse
        }
        try requireCurrent(scope)
        return fetched
    }

    private func recheckAfterUnavailablePhoto(in relationshipID: UUID, scope: UUID) async {
        // A photo and its space can both return 404. Check the gallery before
        // revoking access, or a web deletion would also close unrelated photos.
        guard accessID(in: relationshipID) == scope, !checkingUnavailablePhoto, !Task.isCancelled else { return }
        checkingUnavailablePhoto = true
        let revision = galleryRevision
        defer { if access?.id == scope { checkingUnavailablePhoto = false } }
        do {
            let fetched = try await service.fetchMemoryGallery(relationshipID: relationshipID, ownerID: ownerID)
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

    private func publish(_ gallery: MemoryGallery?) {
        galleryRevision = UUID()
        self.gallery = gallery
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

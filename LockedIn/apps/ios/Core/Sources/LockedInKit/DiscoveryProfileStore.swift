import Foundation
import Observation

public enum DiscoveryProfileAction: Equatable, Sendable { case publish, pause, resume }

public struct DiscoveryProfileConfirmation: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let action: DiscoveryProfileAction
    let revision: Int
    let publicationVersion: Int
    let paused: Bool
}

@MainActor @Observable public final class DiscoveryProfileStore {
    public private(set) var access: DiscoveryProfileAccess?
    public private(set) var profile: OwnDiscoveryProfile?
    private var approvedPhotoRevision: Int?
    public var needsPhotoReview: Bool {
        guard let profile, profile.requiresWebPhotoReview else { return false }
        return approvedPhotoRevision != profile.revision
    }
    public private(set) var confirmation: DiscoveryProfileConfirmation?
    public private(set) var issue: LockedInError?
    public private(set) var notice: String?
    public private(set) var isLoading = false
    public private(set) var isWriting = false
    public var isBusy: Bool { isLoading || isWriting }

    private let service: any DiscoveryProfileService
    private let ownerID: String
    public var preferencesClient: DiscoveryPreferencesClient? {
        guard isValid, let api = service as? LockedInAPI else { return nil }
        return DiscoveryPreferencesClient(api: api, ownerID: ownerID)
    }

    public func handlePreferencesFailure(_ error: any Error) async {
        guard let failure = error as? LockedInError, failure.endsSession else { return }
        await accept(failure, visit: currentVisit)
    }
    private let onSessionFailure: @MainActor (LockedInError) async -> Void
    @ObservationIgnored private var currentVisit = UUID()
    @ObservationIgnored private var isValid = true
    @ObservationIgnored private var writeWaiters: [CheckedContinuation<Void, Never>] = []

    init(service: any DiscoveryProfileService, ownerID: String,
         onSessionFailure: @escaping @MainActor (LockedInError) async -> Void) {
        self.service = service
        self.ownerID = ownerID
        self.onSessionFailure = onSessionFailure
    }

    public func hidePrivateContent() {
        currentVisit = UUID()
        isLoading = false
        confirmation = nil
        access = nil
        profile = nil
        approvedPhotoRevision = nil
        notice = nil
        issue = nil
    }

    func invalidate() {
        isValid = false
        hidePrivateContent()
    }

    public func load() async {
        let visit = currentVisit
        while isWriting, current(visit) {
            await withCheckedContinuation { writeWaiters.append($0) }
        }
        guard current(visit), !isLoading else { return }
        cancelConfirmation()
        isLoading = true
        issue = nil
        defer { if currentVisit == visit { isLoading = false } }
        do {
            let (permissions, snapshot) = try await read()
            guard current(visit) else { return }
            access = permissions
            profile = snapshot
            approvedPhotoRevision = nil
            if snapshot.requiresWebPhotoReview, let client = preferencesClient, let draft = snapshot.draft {
                let ids = draft.photoIds ?? []
                do {
                    let photos = try await client.photos()
                    guard current(visit) else { return }
                    if photos.draftIds.map({ $0.uuidString.lowercased() }) == ids.map({ $0.lowercased() }),
                       (ids.isEmpty || permissions.canManagePhotos), photos.approves(ids) {
                        approvedPhotoRevision = snapshot.revision
                    }
                } catch {
                    if let failure = error as? LockedInError, failure.endsSession {
                        await accept(failure, visit: visit)
                    }
                }
            }
        } catch {
            guard current(visit) else { return }
            // Do not show a previously loaded visibility state as current if we couldn't check it.
            access = nil
            profile = nil
            await accept(error, visit: visit)
        }
    }

    public func canBegin(_ action: DiscoveryProfileAction) -> Bool {
        guard isValid, !isBusy, let access, let profile else { return false }
        return allows(action, access: access, profile: profile)
    }

    public func begin(_ action: DiscoveryProfileAction) {
        guard canBegin(action), confirmation == nil, let profile else { return }
        issue = nil
        confirmation = .init(action: action, revision: profile.revision,
                             publicationVersion: profile.publicationVersion, paused: profile.paused)
    }

    public func cancelConfirmation() { confirmation = nil }

    @discardableResult public func saveDraft(_ fields: DiscoveryProfileFields, revision: Int) async -> Bool {
        guard isValid, !isBusy, !Task.isCancelled, let access, let profile, access.canEdit, !profile.suspended else { return false }
        guard profile.revision == revision else { issue = .discoveryProfileChanged; return false }
        let baseline = profile.draft ?? profile.published
        guard let prepared = fields.prepared(in: access),
              fields.photoIds == baseline?.photoIds, fields.photoPrompts == baseline?.photoPrompts else {
            issue = .invalidDiscoveryProfile
            return false
        }
        cancelConfirmation()
        let visit = startWrite()
        defer { endWrite() }
        do {
            try Task.checkCancellation()
            let saved = try await service.saveDiscoveryDraft(prepared, at: revision, ownerID: ownerID)
            guard current(visit) else { return false }
            guard saved.revision > revision, saved.draft != nil else { throw LockedInError.unexpectedResponse }
            self.profile = saved
            notice = "Private draft saved. Nothing was published."
            return true
        } catch {
            await accept(error, visit: visit)
            return false
        }
    }

    @discardableResult public func confirm(_ pending: DiscoveryProfileConfirmation, adultAttested: Bool = false) async -> Bool {
        guard !Task.isCancelled, confirmation == pending, canBegin(pending.action),
              pending.action != .publish || adultAttested else { return false }
        cancelConfirmation()
        let visit = startWrite()
        defer { endWrite() }
        do {
            let (permissions, latest) = try await read()
            guard current(visit) else { return false }
            access = permissions
            profile = latest
            guard latest.paused == pending.paused, latest.publicationVersion == pending.publicationVersion,
                  pending.action != .publish || latest.revision == pending.revision else {
                throw LockedInError.discoveryProfileChanged
            }
            guard allows(pending.action, access: permissions, profile: latest) else {
                throw LockedInError.discoveryProfileUnavailable
            }
            try Task.checkCancellation()
            let updated: OwnDiscoveryProfile
            switch pending.action {
            case .publish:
                updated = try await service.publishDiscoveryDraft(at: pending.revision, ownerID: ownerID)
                guard updated.published != nil, updated.publicationVersion > pending.publicationVersion else {
                    throw LockedInError.unexpectedResponse
                }
            case .pause, .resume:
                let paused = pending.action == .pause
                updated = try await service.setDiscoveryPaused(paused, ownerID: ownerID)
                guard updated.paused == paused else { throw LockedInError.unexpectedResponse }
            }
            guard current(visit) else { return false }
            profile = updated
            switch pending.action {
            case .publish: notice = updated.paused || permissions.lockedIn
                ? "Profile published. Discovery stays paused."
                : "Profile published. Earlier invitations still show the information you sent."
            case .pause: notice = "Discovery paused. Existing conversations are unchanged."
            case .resume: notice = "Discovery visibility resumed."
            }
            return true
        } catch {
            await accept(error, visit: visit)
            return false
        }
    }

    public func clearIssue() { issue = nil }

    private func read() async throws -> (DiscoveryProfileAccess, OwnDiscoveryProfile) {
        async let permissions = service.discoveryProfileAccess(ownerID: ownerID)
        async let snapshot = service.ownDiscoveryProfile(ownerID: ownerID)
        return try await (permissions, snapshot)
    }

    private func allows(_ action: DiscoveryProfileAction, access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) -> Bool {
        switch action {
        case .publish:
            // A new, unpaused publication should never quietly become visible when Lock In ends.
            access.canEdit && !profile.suspended && (!access.lockedIn || profile.paused) &&
                profile.revision > 0 && profile.hasUnpublishedChanges && !needsPhotoReview &&
                profile.draft?.prepared(in: access) != nil
        case .pause:
            profile.published != nil && !profile.paused
        case .resume:
            profile.published != nil && profile.paused && !profile.suspended && access.canDiscover && !access.lockedIn
        }
    }

    private func startWrite() -> UUID {
        issue = nil
        notice = nil
        isWriting = true
        return currentVisit
    }

    private func endWrite() {
        isWriting = false
        let waiters = writeWaiters
        writeWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    private func accept(_ error: any Error, visit: UUID) async {
        guard current(visit) else { return }
        let failure = error as? LockedInError ?? .unexpectedResponse
        if failure.endsSession {
            invalidate()
            await onSessionFailure(failure)
        } else {
            issue = failure
        }
    }

    private func current(_ visit: UUID) -> Bool {
        isValid && currentVisit == visit && !Task.isCancelled
    }
}

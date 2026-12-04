import Foundation
import Observation

@MainActor @Observable public final class LockedInStore {
    public private(set) var overview: WorkspaceOverview?
    public private(set) var notes: HomeNotes?
    public private(set) var inbox: InboxStore?
    public private(set) var error: LockedInError?
    public private(set) var notice: String?
    public private(set) var isEditingNote = false
    public private(set) var isReplacingNote = false
    public private(set) var isSharingNote = false
    public private(set) var isSample = false
    public private(set) var isBusy = false
    public private(set) var inviteFormID: UUID?
    public private(set) var inviteReceipt: DirectInviteReceipt?
    public private(set) var inviteError: LockedInError?
    public private(set) var isSendingInvite = false
    public var draft = ""
    public var inviteEmail = ""

    private let makeLiveService: @MainActor () throws -> any WorkspaceService
    private var connection: Connection?
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    private struct Connection {
        let id = UUID()
        let service: any WorkspaceService
        let ownerID: String
    }

    public init(makeLiveService: @escaping @MainActor () throws -> any WorkspaceService) {
        self.makeLiveService = makeLiveService
    }

    public var canShareNote: Bool {
        isEditingNote && notes != nil && !isBusy && NoteText.normalized(draft) != nil
    }

    public var canInvite: Bool {
        overview?.allowsDirectInvite == true && connection?.service is any DirectInviteService
    }

    public var canSendInvite: Bool {
        canInvite && inviteFormID != nil && inviteReceipt == nil && !isBusy &&
            InviteEmail.normalized(inviteEmail) != nil
    }

    public func signIn(email: String, password: String) async {
        guard !isBusy, connection == nil, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else { return }
        await enter(makeService: makeLiveService, email: email, password: password, sample: false)
    }

    public func openSample(startWithInvite: Bool = false) async {
        guard !isBusy, connection == nil else { return }
        await enter(makeService: { SampleWorkspace(startWithInvite: startWithInvite) }, email: "", password: "", sample: true)
    }

    private func enter(makeService: @MainActor () throws -> any WorkspaceService, email: String, password: String, sample: Bool) async {
        isBusy = true
        error = nil
        defer { finishOperation() }
        var opening: (any WorkspaceService)?
        do {
            let service = try makeService()
            opening = service
            let ownerID = try await service.signIn(email: email, password: password)
            let next = Connection(service: service, ownerID: ownerID)
            let summary = try await checkedOverview(next)
            connection = next
            isSample = sample
            if let messaging = service as? any InboxService {
                inbox = InboxStore(service: messaging, ownerID: ownerID) { [weak self] failure in
                    guard let self, self.connection?.id == next.id else { return }
                    await self.handle(failure)
                }
            }
            await openOverview(summary, connection: next)
        } catch {
            self.error = (error as? LockedInError) ?? .unexpectedResponse
            await opening?.discardSession()
        }
    }

    @discardableResult public func refresh() async -> Bool {
        guard let connection else { return false }
        while isBusy, !Task.isCancelled, self.connection?.id == connection.id {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
        guard !Task.isCancelled, self.connection?.id == connection.id else { return false }
        isBusy = true
        error = nil
        defer { finishOperation() }
        do {
            let summary = try await checkedOverview(connection)
            guard !Task.isCancelled, self.connection?.id == connection.id else { return false }
            await openOverview(summary, connection: connection)
            return !Task.isCancelled && self.connection?.id == connection.id
        } catch {
            guard !Task.isCancelled, self.connection?.id == connection.id else { return false }
            notes = nil
            await handle(error)
            return false
        }
    }

    public func openTogether(in chat: ChatKey) async -> Bool {
        guard case .shared(let id) = chat, await refresh() else { return false }
        // The server leaves the relationship intact after a chat block but no
        // longer includes Lock In for a denied chat.
        return overview?.relationship?.isMutuallyLockedIn == true && overview?.togetherChatID == id &&
            overview?.lockIn == .locked
    }

    public func beginInvite() {
        guard canInvite, !isBusy, inviteFormID == nil else { return }
        if isSample { inviteEmail = "sam@example.test" }
        inviteFormID = UUID()
    }

    public func cancelInvite() {
        inviteFormID = nil
        inviteEmail = ""
        inviteError = nil
        inviteReceipt = nil
    }

    public func sendInvite(formID: UUID) async {
        guard inviteFormID == formID, canSendInvite, !Task.isCancelled,
              let connection, let invites = connection.service as? any DirectInviteService,
              let address = InviteEmail.normalized(inviteEmail) else { return }
        isBusy = true
        isSendingInvite = true
        inviteError = nil
        defer { isSendingInvite = false; finishOperation() }
        do {
            let receipt = try await invites.createDirectInvite(email: address, ownerID: connection.ownerID)
            guard self.connection?.id == connection.id, inviteFormID == formID, !Task.isCancelled else { return }
            inviteReceipt = receipt
            inviteEmail = ""
        } catch {
            guard self.connection?.id == connection.id else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            if failure.endsSession { await handle(failure) }
            else if inviteFormID == formID, !Task.isCancelled { inviteError = failure }
        }
    }

    @discardableResult public func simulateSampleInviteAcceptance() async -> Bool {
        guard isSample, let simulation = connection?.service as? SampleWorkspace, let formID = inviteFormID,
              inviteReceipt != nil else { return false }
        let accepted = await simulation.acceptSampleInvite()
        guard accepted, inviteFormID == formID, !Task.isCancelled else { return false }
        cancelInvite()
        return true
    }

    public func beginNote() {
        guard !isBusy, let notes else { return }
        draft = notes.yours?.text ?? ""
        isReplacingNote = notes.yours != nil
        error = nil
        notice = nil
        isEditingNote = true
    }

    public func cancelNote() {
        guard !isBusy else { return }
        clearDraft()
        error = nil
    }

    public func shareNote() async {
        guard canShareNote, let connection, let pair = overview?.relationship, pair.isMutuallyLockedIn,
              let text = NoteText.normalized(draft) else { return }
        isBusy = true
        isSharingNote = true
        error = nil
        notice = nil
        defer {
            isSharingNote = false
            finishOperation()
        }
        do {
            let saved = try await connection.service.share(text, relationshipID: pair.id, ownerID: connection.ownerID)
            guard self.connection?.id == connection.id else { return }
            guard saved.yours?.text == text else { throw LockedInError.unexpectedResponse }
            notes = saved
            clearDraft()
            notice = isSample ? "Saved in this sample space." : "Note shared with \(pair.partner.name)."
        } catch {
            guard self.connection?.id == connection.id else { return }
            await handle(error, notesOnly: true)
        }
    }

    public func signOut() async {
        guard !isBusy else { return }
        isBusy = true
        error = nil
        defer { finishOperation() }
        await disconnect(signOutRemotely: true)
    }

    private func checkedOverview(_ connection: Connection) async throws -> WorkspaceOverview {
        let summary = try await connection.service.overview()
        guard summary.user.id == connection.ownerID else { throw LockedInError.accountChanged }
        return summary
    }

    private func openOverview(_ summary: WorkspaceOverview, connection: Connection) async {
        guard self.connection?.id == connection.id else { return }
        if overview?.relationship?.id != summary.relationship?.id || summary.relationship?.isMutuallyLockedIn != true {
            clearDraft()
            notice = nil
            notes = nil
        }
        overview = summary
        if !summary.allowsDirectInvite { cancelInvite() }
        guard let pair = summary.relationship, pair.isMutuallyLockedIn else { return }
        do {
            let fetched = try await connection.service.notes(relationshipID: pair.id, ownerID: connection.ownerID)
            guard self.connection?.id == connection.id else { return }
            notes = fetched
        } catch {
            guard self.connection?.id == connection.id else { return }
            notes = nil
            await handle(error, notesOnly: true)
        }
    }

    private func handle(_ cause: any Error, notesOnly: Bool = false) async {
        let failure = (cause as? LockedInError) ?? .unexpectedResponse
        error = failure
        switch failure {
        case .sessionExpired, .emailNotVerified, .accountChanged:
            await disconnect(signOutRemotely: false)
        case .spaceUnavailable:
            // Contact restrictions can deny notes without ending the relationship.
            // Only an unavailable overview invalidates the checked relationship.
            if !notesOnly, let member = overview?.user { overview = .init(user: member, relationship: nil) }
            notes = nil
            notice = nil
            clearDraft()
        default: break
        }
    }

    private func clearDraft() {
        draft = ""
        isEditingNote = false
        isReplacingNote = false
    }

    private func disconnect(signOutRemotely: Bool) async {
        let previous = connection
        connection = nil
        inbox?.invalidate()
        inbox = nil
        overview = nil
        notes = nil
        notice = nil
        isSample = false
        cancelInvite()
        clearDraft()
        if signOutRemotely { await previous?.service.close() }
        else { await previous?.service.discardSession() }
    }

    private func finishOperation() {
        isBusy = false
        let waiting = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiting { waiter.resume() }
    }
}

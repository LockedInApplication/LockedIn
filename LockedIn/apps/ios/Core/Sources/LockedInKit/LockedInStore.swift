import Foundation
import Observation

@MainActor @Observable public final class LockedInStore {
    public private(set) var overview: WorkspaceOverview?
    public private(set) var notes: HomeNotes?
    public private(set) var error: LockedInError?
    public private(set) var notice: String?
    public private(set) var isEditingNote = false
    public private(set) var isReplacingNote = false
    public private(set) var isSharingNote = false
    public private(set) var isSample = false
    public private(set) var isBusy = false
    public var draft = ""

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

    public func signIn(email: String, password: String) async {
        guard !isBusy, connection == nil, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else { return }
        await enter(makeService: makeLiveService, email: email, password: password, sample: false)
    }

    public func openSample() async {
        guard !isBusy, connection == nil else { return }
        await enter(makeService: { SampleWorkspace() }, email: "", password: "", sample: true)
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
            await openOverview(summary, connection: next)
        } catch {
            self.error = (error as? LockedInError) ?? .unexpectedResponse
            await opening?.discardSession()
        }
    }

    public func refresh() async {
        guard let connection else { return }
        while isBusy, !Task.isCancelled, self.connection?.id == connection.id {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
        guard !Task.isCancelled, self.connection?.id == connection.id else { return }
        isBusy = true
        error = nil
        defer { finishOperation() }
        do {
            await openOverview(try await checkedOverview(connection), connection: connection)
        } catch {
            notes = nil
            await handle(error)
        }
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
            guard saved.yours?.text == text else { throw LockedInError.unexpectedResponse }
            notes = saved
            clearDraft()
            notice = isSample ? "Saved in this sample space." : "Note shared with \(pair.partner.name)."
        } catch {
            await handle(error)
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
        if overview?.relationship?.id != summary.relationship?.id || summary.relationship?.isMutuallyLockedIn != true {
            clearDraft()
            notice = nil
            notes = nil
        }
        overview = summary
        guard let pair = summary.relationship, pair.isMutuallyLockedIn else { return }
        do {
            notes = try await connection.service.notes(relationshipID: pair.id, ownerID: connection.ownerID)
        } catch {
            notes = nil
            await handle(error)
        }
    }

    private func handle(_ cause: any Error) async {
        let failure = (cause as? LockedInError) ?? .unexpectedResponse
        error = failure
        switch failure {
        case .sessionExpired, .emailNotVerified, .accountChanged:
            await disconnect(signOutRemotely: false)
        case .spaceUnavailable:
            if let member = overview?.user { overview = .init(user: member, relationship: nil) }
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
        overview = nil
        notes = nil
        notice = nil
        isSample = false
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

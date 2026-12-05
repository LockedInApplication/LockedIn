import Foundation
import Observation

@MainActor @Observable public final class LockedInStore {
    public private(set) var overview: WorkspaceOverview?
    public private(set) var notes: HomeNotes?
    public private(set) var plans: [TogetherPlan]?
    public private(set) var completingPlanID: UUID?
    public private(set) var planIssue: PlanIssue?
    public private(set) var memories: TogetherMemoriesStore?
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
    @ObservationIgnored private var plansEpoch = UUID()
    @ObservationIgnored private var planAttempt: PlanAttempt?

    public struct PlanIssue: Equatable, Sendable {
        public let id: UUID
        public let error: LockedInError
    }

    private struct PlanAttempt {
        let id: UUID
        let version: Int
        let relationshipID: UUID
        let requestID = UUID()
    }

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
        let epoch = plansEpoch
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
                inbox = InboxStore(service: messaging, ownerID: ownerID, onContactBlocked: { [weak self] in
                    guard let self, self.connection?.id == next.id else { return }
                    // Blocking is account-wide: a separate chat can represent
                    // the same contact. Only a new check can restore Together content.
                    self.hidePrivateTogetherContent()
                }) { [weak self] failure in
                    guard let self, self.connection?.id == next.id else { return }
                    await self.handle(failure)
                }
            }
            if let gallery = service as? any TogetherMemoryService {
                let sessionID = next.id
                memories = .init(service: gallery, ownerID: ownerID) { [weak self] failure in
                    guard let self, self.connection?.id == sessionID else { return }
                    await self.handle(failure)
                }
            }
            await openOverview(summary, connection: next, plansEpoch: epoch)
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
        let epoch = plansEpoch
        isBusy = true
        error = nil
        defer { finishOperation() }
        do {
            let summary = try await checkedOverview(connection)
            guard !Task.isCancelled, self.connection?.id == connection.id else { return false }
            await openOverview(summary, connection: connection, plansEpoch: epoch)
            return !Task.isCancelled && self.connection?.id == connection.id
        } catch {
            guard !Task.isCancelled, self.connection?.id == connection.id else { return false }
            notes = nil
            hidePrivateTogetherContent()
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

    public func canCompletePlan(_ id: UUID, version: Int, in relationshipID: UUID, at time: Date) -> Bool {
        !isBusy && overview?.relationship?.id == relationshipID && overview?.relationship?.isMutuallyLockedIn == true &&
            connection?.service is any TogetherPlanService &&
            plans?.first(where: { $0.id == id && $0.version == version })?.canComplete(at: time) == true
    }

    public func hidePlans() {
        plansEpoch = UUID()
        plans = nil
        planIssue = nil
    }

    public func hidePrivateTogetherContent() {
        hidePlans()
        memories?.hidePrivateContent()
    }

    public func refreshPlanDetail(_ planID: UUID, in relationshipID: UUID) async {
        guard await refresh(), overview?.relationship?.id == relationshipID,
              plans?.contains(where: { $0.id == planID && $0.status == .done }) == true else { return }
        await memories?.load(in: relationshipID)
    }

    public func canSaveMemory(in relationshipID: UUID, accessID: UUID) -> Bool {
        !isBusy && memories?.canShare(in: relationshipID, accessID: accessID) == true
    }

    public func saveMemory(_ photo: PreparedMemoryPhoto, title: String, uploadID: UUID,
                           in relationshipID: UUID, accessID: UUID) async throws -> UUID {
        guard !isBusy, let memories else { throw LockedInError.spaceUnavailable }
        return try await memories.share(photo, title: title, sourcePlanID: nil, uploadID: uploadID,
                                       in: relationshipID, accessID: accessID)
    }

    public func canSavePlanMemory(_ planID: UUID, in relationshipID: UUID, accessID: UUID) -> Bool {
        canSaveMemory(in: relationshipID, accessID: accessID) &&
            plans?.contains(where: { $0.id == planID && $0.status == .done }) == true
    }

    public func savePlanMemory(_ photo: PreparedMemoryPhoto, planID: UUID, title: String? = nil, uploadID: UUID,
                               in relationshipID: UUID, accessID: UUID) async throws -> UUID {
        guard !isBusy, let memories, memories.canShare(in: relationshipID, accessID: accessID) else {
            throw LockedInError.spaceUnavailable
        }
        guard let plan = plans?.first(where: { $0.id == planID }), plan.status == .done else {
            throw LockedInError.planChanged
        }
        do {
            return try await memories.share(photo, title: title ?? TogetherMemory.title(forPlan: plan.title),
                                            sourcePlanID: plan.id, uploadID: uploadID, in: relationshipID, accessID: accessID)
        } catch LockedInError.planChanged {
            if memories.accessID(in: relationshipID) == accessID, !Task.isCancelled { await refresh() }
            throw LockedInError.planChanged
        }
    }

    public func completePlan(_ id: UUID, version: Int, in relationshipID: UUID) async {
        guard !Task.isCancelled, canCompletePlan(id, version: version, in: relationshipID, at: .now),
              let connection, let service = connection.service as? any TogetherPlanService else { return }
        let epoch = plansEpoch
        if planAttempt?.id != id || planAttempt?.version != version || planAttempt?.relationshipID != relationshipID {
            planAttempt = .init(id: id, version: version, relationshipID: relationshipID)
        }
        guard let attempt = planAttempt else { return }
        isBusy = true
        completingPlanID = id
        planIssue = nil
        defer {
            completingPlanID = nil
            finishOperation()
        }
        do {
            try await service.markPlanComplete(id, version: version, relationshipID: relationshipID, ownerID: connection.ownerID,
                                               requestID: attempt.requestID)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return }
            try await refreshPlanSnapshot(connection, epoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch), overview?.relationship?.id == relationshipID,
                  planIssue?.id != id, let plans else { return }
            let current = plans.first { $0.id == id }
            if current?.status != .done || (current?.version ?? 0) <= version {
                // The acknowledgement only contains an ID. Do not invent the
                // new status, or retry with a new ID after a lost response.
                planIssue = .init(id: id, error: current?.version == version ? .unexpectedResponse : .planChanged)
            } else {
                planAttempt = nil
            }
        } catch {
            await handlePlanFailure(error, id: id, connection: connection, epoch: epoch)
        }
    }

    private func isCurrentPlanAccess(_ connection: Connection, epoch: UUID) -> Bool {
        !Task.isCancelled && self.connection?.id == connection.id && plansEpoch == epoch
    }

    private func refreshPlanSnapshot(_ connection: Connection, epoch: UUID) async throws {
        let summary = try await checkedOverview(connection)
        guard isCurrentPlanAccess(connection, epoch: epoch) else { return }
        applyOverview(summary, plansEpoch: epoch)
    }

    private func handlePlanFailure(_ cause: any Error, id: UUID, connection: Connection, epoch: UUID) async {
        guard self.connection?.id == connection.id else { return }
        let failure = (cause as? LockedInError) ?? .unexpectedResponse
        if failure.endsSession { await handle(failure); return }
        guard isCurrentPlanAccess(connection, epoch: epoch) else { return }
        planIssue = .init(id: id, error: failure)
        if failure == .spaceUnavailable {
            plans = nil
            planAttempt = nil
            memories?.hidePrivateContent()
        } else if failure == .planChanged || failure == .planNotReady {
            planAttempt = nil
            do {
                try await refreshPlanSnapshot(connection, epoch: epoch)
            } catch {
                guard self.connection?.id == connection.id else { return }
                if let freshError = error as? LockedInError, freshError.endsSession { await handle(freshError) }
                else if isCurrentPlanAccess(connection, epoch: epoch) { plans = nil }
            }
        }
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

    private func applyOverview(_ summary: WorkspaceOverview, plansEpoch epoch: UUID) {
        if overview?.relationship?.id != summary.relationship?.id || summary.relationship?.isMutuallyLockedIn != true {
            clearDraft()
            notice = nil
            notes = nil
            planAttempt = nil
            planIssue = nil
            memories?.hidePrivateContent()
        }
        // Keep the plan payload only in the snapshot we can clear when covered.
        overview = summary.withoutPlans
        if !summary.allowsDirectInvite { cancelInvite() }
        if epoch == plansEpoch {
            let snapshot = summary.relationship?.isMutuallyLockedIn == true ? summary.simplePlans : nil
            if let attempt = planAttempt, let received = snapshot?.first(where: { $0.id == attempt.id }),
               received.status == .done, received.version <= attempt.version {
                // A DONE record must have advanced past the submitted revision.
                // Keep the request ID so a later coherent read can resolve it.
                plans = snapshot?.filter { $0.id != received.id }
                planIssue = .init(id: received.id, error: .unexpectedResponse)
                return
            }
            plans = snapshot
            if let attempt = planAttempt, let plans,
               !plans.contains(where: { $0.id == attempt.id && $0.version == attempt.version && $0.status == .accepted }) {
                planAttempt = nil
            }
            if let issue = planIssue, plans?.contains(where: { $0.id == issue.id && $0.status == .done }) == true {
                planIssue = nil
            }
        }
    }

    private func openOverview(_ summary: WorkspaceOverview, connection: Connection, plansEpoch: UUID) async {
        guard self.connection?.id == connection.id else { return }
        applyOverview(summary, plansEpoch: plansEpoch)
        guard let pair = summary.relationship, pair.isMutuallyLockedIn else { return }
        do {
            let fetched = try await connection.service.notes(relationshipID: pair.id, ownerID: connection.ownerID)
            guard self.connection?.id == connection.id else { return }
            notes = fetched
            // Notes and Memories use the same active-pair and block checks.
            // A check begun before covering the app may not restore photo access.
            if self.plansEpoch == plansEpoch, !Task.isCancelled { memories?.allowAccess(in: pair.id) }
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
            hidePrivateTogetherContent()
            if !notesOnly, let member = overview?.user {
                applyOverview(.init(user: member, relationship: nil), plansEpoch: plansEpoch)
            }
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
        hidePrivateTogetherContent()
        memories = nil
        planAttempt = nil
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

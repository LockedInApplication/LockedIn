import Foundation
import Observation

@MainActor @Observable public final class LockedInStore {
    public private(set) var overview: WorkspaceOverview?
    public private(set) var notes: HomeNotes?
    public private(set) var plans: [TogetherPlan]?
    public private(set) var littlePal: LittlePalStore?
    public private(set) var updatingPlanID: UUID?
    public private(set) var planIssue: PlanIssue?
    public private(set) var memories: TogetherMemoriesStore?
    public private(set) var ourWeek: OurWeekStore?
    public private(set) var roomTalk: RoomTalkStore?
    public private(set) var checkIns: CheckInWorkspace?
    public private(set) var checkInIssue: LockedInError?
    public private(set) var isUpdatingCheckIn = false
    public private(set) var atlas: AtlasWorkspace?
    public private(set) var atlasIssue: LockedInError?
    public private(set) var isUpdatingAtlas = false
    public private(set) var leaveConfirmation: LeaveTogetherConfirmation?
    public private(set) var isLeavingTogether = false
    public private(set) var leaveIssue: LockedInError?
    public private(set) var leftTogether = false
    public private(set) var inbox: InboxStore?
    public private(set) var discoveryProfile: DiscoveryProfileStore?
    public private(set) var discoveryBrowse: DiscoveryBrowseStore?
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
    @ObservationIgnored private var endedSpaces = Set<UUID>()

    public struct PlanIssue: Equatable, Sendable {
        public let id: UUID?
        public let error: LockedInError
    }

    private struct PlanAttempt {
        let relationshipID: UUID
        let command: TogetherPlanCommand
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
            if let pal = service as? any LittlePalService {
                let sessionID = next.id
                littlePal = .init(service: pal, ownerID: ownerID) { [weak self] failure in
                    guard let self, self.connection?.id == sessionID else { return }
                    await self.handle(failure)
                }
            }
            if let discovery = service as? any DiscoveryProfileService {
                let sessionID = next.id
                discoveryProfile = .init(service: discovery, ownerID: ownerID) { [weak self] failure in
                    guard let self, self.connection?.id == sessionID else { return }
                    await self.handle(failure)
                }
            }
            if let browse = service as? any DiscoveryBrowseService {
                let sessionID = next.id
                discoveryBrowse = .init(service: browse, ownerID: ownerID, onBlocked: { [weak self] in
                    guard let self, self.connection?.id == sessionID else { return }
                    self.hidePrivateTogetherContent()
                    self.inbox?.clearAfterExternalBlock()
                }, onSessionFailure: { [weak self] failure in
                    guard let self, self.connection?.id == sessionID else { return }
                    await self.handle(failure)
                })
            }
            if let messaging = service as? any InboxService {
                inbox = InboxStore(service: messaging, ownerID: ownerID, onContactBlocked: { [weak self] in
                    guard let self, self.connection?.id == next.id else { return }
                    // Blocking is account-wide: a separate chat can represent
                    // the same contact. Only a new check can restore Together content.
                    self.hidePrivateTogetherContent()
                    self.discoveryBrowse?.hidePrivateContent()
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
            if let recap = service as? any OurWeekService {
                let sessionID = next.id
                ourWeek = .init(service: recap, ownerID: ownerID) { [weak self] failure in
                    guard let self, self.connection?.id == sessionID else { return }
                    await self.handle(failure)
                }
            }
            if let room = service as? any RoomTalkService {
                let sessionID = next.id
                roomTalk = .init(service: room, ownerID: ownerID) { [weak self] failure in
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

    public func canSuggestPlan(in relationshipID: UUID) -> Bool {
        !isBusy && plans != nil && overview?.relationship?.id == relationshipID &&
            overview?.relationship?.isMutuallyLockedIn == true && connection?.service is any TogetherPlanService
    }

    public func canChangePlan(_ id: UUID, version: Int, action: TogetherPlanAction, in relationshipID: UUID, at time: Date = .now) -> Bool {
        guard canSuggestPlan(in: relationshipID), (1...2_000_000_000).contains(version),
              let current = plans?.first(where: { $0.id == id && $0.version == version }) else { return false }
        return action.allows(current, at: time)
    }

    public func hidePlans() {
        plansEpoch = UUID()
        planAttempt = nil
        plans = nil
        planIssue = nil
    }

    public func hidePrivateTogetherContent(keepingLittlePalWidget: Bool = false) {
        hidePlans()
        littlePal?.hidePrivateContent(keepingWidgetLease: keepingLittlePalWidget)
        memories?.hidePrivateContent()
        ourWeek?.hidePrivateContent()
        roomTalk?.hidePrivateContent()
        checkIns = nil
        checkInIssue = nil
        atlas = nil
        atlasIssue = nil
        cancelLeaveTogether()
    }

    public func confirmSampleLittlePalDay(_ version: Int, in relationshipID: UUID) async {
        guard isSample else { return }
        await littlePal?.confirmSampleDayAsPartner(version, in: relationshipID)
    }

    public func loadLittlePalAlerts(in relationshipID: UUID) async throws -> [LittlePalAlert] {
        guard let current = connection, let api = current.service as? LockedInAPI,
              overview?.relationship?.id == relationshipID else { return [] }
        let alerts = try await api.littlePalAlerts()
        guard connection?.ownerID == current.ownerID, overview?.relationship?.id == relationshipID,
              !Task.isCancelled else { return [] }
        return alerts.filter { $0.isActive(in: relationshipID) }
    }

    public func littlePalGame(in id: UUID, action: LittlePalGameAction? = nil,
                              revision: Int = 0, column: Int? = nil) async throws -> LittlePalGame {
        guard let current = connection, let api = current.service as? LockedInAPI,
              littlePal?.accessibleRelationshipID == id else { throw LockedInError.unexpectedResponse }
        let game = try await api.connectFour(in: id, ownerID: current.ownerID, action: action, revision: revision, column: column)
        guard connection?.id == current.id, littlePal?.accessibleRelationshipID == id,
              !Task.isCancelled else { throw CancellationError() }
        return game
    }

    public func markLittlePalAlertRead(_ alert: LittlePalAlert, in relationshipID: UUID) async {
        guard alert.isActive(in: relationshipID), overview?.relationship?.id == relationshipID,
              let api = connection?.service as? LockedInAPI else { return }
        try? await api.markLittlePalAlertRead(alert.id)
    }

    public func canManageTogether(in relationshipID: UUID) -> Bool {
        overview?.relationship?.id == relationshipID && connection?.service is any LeaveTogetherService
    }

    public func beginLeaveTogether(in relationshipID: UUID) {
        guard !isBusy, canManageTogether(in: relationshipID), leaveConfirmation == nil else { return }
        leaveIssue = nil
        leaveConfirmation = .init(relationshipID: relationshipID)
    }

    public func cancelLeaveTogether() { leaveConfirmation = nil }

    @discardableResult public func confirmLeaveTogether(_ confirmation: LeaveTogetherConfirmation) async -> Bool {
        let id = confirmation.relationshipID
        guard !isBusy, !Task.isCancelled, leaveConfirmation == confirmation, canManageTogether(in: id),
              let previous = overview, let connection, let service = connection.service as? any LeaveTogetherService else { return false }
        cancelLeaveTogether()
        leaveIssue = nil
        isBusy = true
        isLeavingTogether = true
        let epoch = plansEpoch
        var sent = false
        var reviewed = previous
        defer { isLeavingTogether = false; finishOperation() }
        do {
            // Check the authenticated account and the reviewed relationship
            // again. A blocked chat must not stop someone from leaving.
            let current = try await checkedOverview(connection)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            guard current.relationship?.id == id else {
                hidePrivateTogetherContent()
                await openOverview(current, connection: connection, plansEpoch: plansEpoch)
                return false
            }
            reviewed = current
            sent = true
            try await service.leaveTogether(id, ownerID: connection.ownerID)
        } catch {
            guard self.connection?.id == connection.id else { return false }
            let issue = error as? LockedInError ?? .unexpectedResponse
            if issue.endsSession {
                await handle(issue)
                return false
            }
            if sent {
                // The server might have received the change despite a lost
                // acknowledgement. Check the result, never repeat the POST.
                do {
                    let checked = try await checkedOverview(connection)
                    guard self.connection?.id == connection.id else { return false }
                    if checked.relationship?.id != id {
                        rememberLeave(reviewed, id: id)
                        await openOverview(checked, connection: connection, plansEpoch: plansEpoch)
                        return true
                    }
                    await openOverview(checked, connection: connection, plansEpoch: epoch)
                } catch {
                    guard self.connection?.id == connection.id else { return false }
                    if let failure = error as? LockedInError, failure.endsSession {
                        await handle(failure)
                        return false
                    }
                    // Do not continue displaying private material while the
                    // result of a submitted leave is unknown.
                    notes = nil
                    clearDraft()
                    hidePrivateTogetherContent()
                }
            }
            leaveIssue = issue
            return false
        }
        guard self.connection?.id == connection.id else { return false }
        rememberLeave(reviewed, id: id)
        do {
            let fresh = try await checkedOverview(connection)
            if self.connection?.id == connection.id {
                await openOverview(fresh, connection: connection, plansEpoch: plansEpoch)
            }
        } catch {
            if self.connection?.id == connection.id, let failure = error as? LockedInError, failure.endsSession { await handle(failure) }
        }
        return true
    }

    private func rememberLeave(_ reviewed: WorkspaceOverview, id: UUID) {
        endedSpaces.insert(id)
        if let chat = reviewed.togetherChatID ?? overview?.togetherChatID { inbox?.endTogetherChat(chat) }
        hidePrivateTogetherContent()
        applyOverview(reviewed.withoutTogether, plansEpoch: plansEpoch)
        error = nil
        leaveIssue = nil
        leftTogether = true
    }

    public func atlasAccessID(in relationshipID: UUID) -> UUID? {
        guard atlas != nil, overview?.relationship?.id == relationshipID else { return nil }
        return plansEpoch
    }

    public func canChangeAtlas(_ action: AtlasAction, key: String, chapterID: UUID?, in relationshipID: UUID) -> Bool {
        !isBusy && atlasAccessID(in: relationshipID) != nil && connection?.service is any AtlasService &&
            atlas?.word(key).map { action.allowed(for: $0, chapterID: chapterID) } == true
    }

    @discardableResult public func updateAtlas(_ action: AtlasAction, key: String, chapterID: UUID?, in relationshipID: UUID) async -> Bool {
        guard !Task.isCancelled, canChangeAtlas(action, key: key, chapterID: chapterID, in: relationshipID),
              let previous = atlas?.word(key), let connection, let service = connection.service as? any AtlasService else { return false }
        let epoch = plansEpoch
        isBusy = true
        isUpdatingAtlas = true
        atlasIssue = nil
        defer { isUpdatingAtlas = false; finishOperation() }
        do {
            let before = try await checkedOverview(connection)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            await openOverview(before, connection: connection, plansEpoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch), atlasAccessID(in: relationshipID) == epoch,
                  let latest = atlas?.word(key) else { return false }
            guard action.allowed(for: latest, chapterID: chapterID), sameAtlasReview(for: action, old: previous, latest: latest) else {
                atlasIssue = .atlasChanged
                return false
            }
            try await service.writeAtlas(action, key: key, chapterID: chapterID, in: relationshipID, ownerID: connection.ownerID)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            let after = try await checkedOverview(connection)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            await openOverview(after, connection: connection, plansEpoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch), atlasAccessID(in: relationshipID) == epoch else { return false }
            guard let chapter = atlas?.word(key)?.chapter, action.confirmed(by: chapter, previousID: chapterID) else {
                atlasIssue = .atlasChanged
                return false
            }
            return true
        } catch {
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            let issue = (error as? LockedInError) ?? .unexpectedResponse
            if issue.endsSession {
                await handle(issue)
            } else if issue == .spaceUnavailable {
                hidePrivateTogetherContent()
                atlasIssue = issue
            } else {
                if issue == .atlasChanged, let fresh = try? await checkedOverview(connection), isCurrentPlanAccess(connection, epoch: epoch) {
                    await openOverview(fresh, connection: connection, plansEpoch: epoch)
                }
                if isCurrentPlanAccess(connection, epoch: epoch) { atlasIssue = issue }
            }
            return false
        }
    }

    public func readSavedAtlasChapter(_ id: UUID, key: String, in relationshipID: UUID) async throws -> AtlasSavedChapter {
        guard let epoch = atlasAccessID(in: relationshipID), atlas?.word(key)?.hasSavedChapter(id) == true,
              let connection, let service = connection.service as? any AtlasService,
              await refresh(), isCurrentPlanAccess(connection, epoch: epoch), atlasAccessID(in: relationshipID) == epoch,
              atlas?.word(key)?.hasSavedChapter(id) == true else { throw LockedInError.spaceUnavailable }
        do {
            let result = try await service.readSavedAtlasChapter(id, word: key, in: relationshipID, ownerID: connection.ownerID)
            guard isCurrentPlanAccess(connection, epoch: epoch), atlasAccessID(in: relationshipID) == epoch,
                  atlas?.word(key)?.hasSavedChapter(id) == true else { throw LockedInError.spaceUnavailable }
            return result
        } catch {
            if isCurrentPlanAccess(connection, epoch: epoch), let issue = error as? LockedInError, issue.endsSession {
                await handle(issue)
            }
            throw error
        }
    }

    public func simulateSampleAtlasPartner(key: String) async {
        guard isSample, !isBusy, atlas?.word(key)?.chapter != nil, let connection, let sample = connection.service as? SampleWorkspace else { return }
        let epoch = plansEpoch
        isBusy = true
        defer { finishOperation() }
        await sample.simulateAtlasPartner(key: key)
        if let latest = try? await checkedOverview(connection), isCurrentPlanAccess(connection, epoch: epoch) {
            await openOverview(latest, connection: connection, plansEpoch: epoch)
        }
    }

    private func sameAtlasReview(for action: AtlasAction, old: AtlasWord, latest: AtlasWord) -> Bool {
        switch action {
        case .heard: old.chapter?.partner.response == latest.chapter?.partner.response
        case .choose: old.chapter?.proposals == latest.chapter?.proposals
        default: true
        }
    }

    public func canChangeCheckIn(_ change: CheckInChange, in relationshipID: UUID) -> Bool {
        !isBusy && overview?.relationship?.id == relationshipID && connection?.service is any CheckInService &&
            checkIns.map(change.allowed) == true
    }

    @discardableResult public func updateCheckIn(_ change: CheckInChange, in relationshipID: UUID) async -> Bool {
        guard !Task.isCancelled, canChangeCheckIn(change, in: relationshipID), let prior = checkIns,
              let connection, let service = connection.service as? any CheckInService else { return false }
        let epoch = plansEpoch
        isBusy = true
        isUpdatingCheckIn = true
        checkInIssue = nil
        defer { isUpdatingCheckIn = false; finishOperation() }
        do {
            // These existing routes take a session-bound request. Verify the
            // account, pair, and exact reviewed response before each write.
            let latest = try await checkedOverview(connection)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            await openOverview(latest, connection: connection, plansEpoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch),
                  overview?.relationship?.id == relationshipID, let fresh = checkIns else { return false }
            guard change.allowed(in: fresh), sameCheckInChoice(for: change, earlier: prior, latest: fresh) else {
                checkInIssue = .checkInChanged
                return false
            }
            try await service.writeCheckIn(change, in: relationshipID, ownerID: connection.ownerID)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            let confirmed = try await checkedOverview(connection)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            await openOverview(confirmed, connection: connection, plansEpoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch), overview?.relationship?.id == relationshipID,
                  let checkIns else { return false }
            guard change.confirmed(by: checkIns, after: fresh) else {
                checkInIssue = .checkInChanged
                return false
            }
            return true
        } catch {
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return false }
            let issue = (error as? LockedInError) ?? .unexpectedResponse
            if issue.endsSession { await handle(issue) }
            else if issue == .spaceUnavailable {
                hidePrivateTogetherContent()
                checkInIssue = issue
            } else {
                // Never automatically repeat a consent or a suggestion after
                // an uncertain response. A later tap must recheck what's saved.
                checkInIssue = issue
            }
            return false
        }
    }

    private func sameCheckInChoice(for change: CheckInChange, earlier: CheckInWorkspace, latest: CheckInWorkspace) -> Bool {
        switch change {
        case .choose, .withdraw:
            earlier.session?.id == latest.session?.id &&
                earlier.conversationSelection.ownChoice == latest.conversationSelection.ownChoice
        case .save(let id, _), .consent(let id, _):
            earlier.session?.id == id && latest.session?.questions == earlier.session?.questions
        }
    }

    public func simulateSampleCheckInPartner() async {
        guard isSample, !isBusy, checkIns != nil, let connection, let sample = connection.service as? SampleWorkspace else { return }
        let epoch = plansEpoch
        isBusy = true
        defer { finishOperation() }
        await sample.simulateCheckInPartner()
        if let latest = try? await checkedOverview(connection), isCurrentPlanAccess(connection, epoch: epoch) {
            await openOverview(latest, connection: connection, plansEpoch: epoch)
        }
    }

    public func refreshPlanDetail(_ planID: UUID, in relationshipID: UUID) async {
        guard await refresh(), overview?.relationship?.id == relationshipID,
              plans?.contains(where: { $0.id == planID && ($0.status == .done || $0.hasMemory) }) == true else { return }
        await memories?.load(in: relationshipID)
    }

    public func canSaveMemory(in relationshipID: UUID, accessID: UUID) -> Bool {
        !isBusy && memories?.canShare(in: relationshipID, accessID: accessID) == true
    }

    public func saveMemory(_ photo: PreparedMemoryPhoto, title: String, envelopeID: UUID? = nil, uploadID: UUID,
                           in relationshipID: UUID, accessID: UUID) async throws -> UUID {
        guard !isBusy, let memories else { throw LockedInError.spaceUnavailable }
        return try await memories.share(photo, title: title, sourcePlanID: nil, envelopeID: envelopeID, uploadID: uploadID,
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
        _ = await changePlan(id, version: version, action: .done, in: relationshipID)
    }

    public func suggestPlan(_ draft: TogetherPlanDraft, in relationshipID: UUID) async -> UUID? {
        guard canSuggestPlan(in: relationshipID) else { return nil }
        return await writePlan(.suggest(draft), in: relationshipID)
    }

    public func changePlan(_ id: UUID, version: Int, action: TogetherPlanAction, in relationshipID: UUID) async -> Bool {
        guard canChangePlan(id, version: version, action: action, in: relationshipID) else { return false }
        return await writePlan(.change(id, version: version, action: action), in: relationshipID) != nil
    }

    private func writePlan(_ command: TogetherPlanCommand, in relationshipID: UUID) async -> UUID? {
        guard !Task.isCancelled, let connection, let service = connection.service as? any TogetherPlanService else { return nil }
        let epoch = plansEpoch
        if planAttempt?.command != command || planAttempt?.relationshipID != relationshipID {
            planAttempt = .init(relationshipID: relationshipID, command: command)
        }
        guard let attempt = planAttempt else { return nil }
        isBusy = true
        updatingPlanID = command.planID
        planIssue = nil
        defer {
            updatingPlanID = nil
            finishOperation()
        }
        do {
            let id = try await service.writePlan(command, relationshipID: relationshipID, ownerID: connection.ownerID,
                                                 requestID: attempt.requestID)
            guard isCurrentPlanAccess(connection, epoch: epoch) else { return nil }
            try await refreshPlanSnapshot(connection, epoch: epoch)
            guard isCurrentPlanAccess(connection, epoch: epoch), overview?.relationship?.id == relationshipID else { return nil }
            guard let plans else { throw LockedInError.spaceUnavailable }
            // The receipt only contains an ID. Show the result only once the
            // refreshed list confirms it. Reuse the key after an uncertain reply.
            if let planIssue, planIssue.id == command.planID { return nil }
            guard let current = plans.first(where: { $0.id == id }) else {
                planIssue = .init(id: command.planID, error: .unexpectedResponse)
                return nil
            }
            if case .change(_, let version, let action) = command,
               current.version <= version || !action.matchesResult(current) {
                planIssue = .init(id: id, error: current.version <= version ? .unexpectedResponse : .planChanged)
                return nil
            }
            planAttempt = nil
            return id
        } catch {
            await handlePlanFailure(error, id: command.planID, connection: connection, epoch: epoch)
            return nil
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

    private func handlePlanFailure(_ cause: any Error, id: UUID?, connection: Connection, epoch: UUID) async {
        guard self.connection?.id == connection.id else { return }
        let failure = (cause as? LockedInError) ?? .unexpectedResponse
        if failure.endsSession { await handle(failure); return }
        guard isCurrentPlanAccess(connection, epoch: epoch) else { return }
        if failure == .spaceUnavailable {
            hidePrivateTogetherContent()
        }
        planIssue = .init(id: id, error: failure)
        if failure == .planChanged || failure == .planNotReady || failure == .planSuggestionLimit {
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
        if let current = connection, let api = current.service as? LockedInAPI {
            try? await api.setLittlePalPushToken(nil, ownerID: current.ownerID)
        }
        await disconnect(signOutRemotely: true)
    }

    public func registerLittlePalPushToken(_ token: String?) async throws {
        guard let current = connection, let api = current.service as? LockedInAPI,
              overview?.user.id == current.ownerID else { return }
        try await api.setLittlePalPushToken(token, ownerID: current.ownerID)
    }

    public func accountPhoto(_ scope: AccountPhotoScope) async throws -> Data? {
        try await withAccountPhotoAPI { try await $0.accountPhoto(scope, ownerID: $1) }
    }

    public func saveAccountPhoto(_ photo: PreparedMemoryPhoto) async throws -> Data {
        try await withAccountPhotoAPI { try await $0.saveAccountPhoto(photo, ownerID: $1) }
    }

    public func removeAccountPhoto() async throws {
        try await withAccountPhotoAPI { try await $0.removeAccountPhoto(ownerID: $1) }
    }

    private func withAccountPhotoAPI<T>(_ action: (LockedInAPI, String) async throws -> T) async throws -> T {
        guard let current = connection, let api = current.service as? LockedInAPI,
              overview?.user.id == current.ownerID else { throw LockedInError.spaceUnavailable }
        do {
            try Task.checkCancellation()
            let value = try await action(api, current.ownerID)
            try Task.checkCancellation()
            guard connection?.id == current.id else { throw CancellationError() }
            return value
        } catch {
            if !Task.isCancelled, connection?.id == current.id,
               let failure = error as? LockedInError, failure.endsSession {
                await handle(failure)
            }
            throw error
        }
    }

    private func checkedOverview(_ connection: Connection) async throws -> WorkspaceOverview {
        let summary = try await connection.service.overview()
        guard summary.user.id == connection.ownerID else { throw LockedInError.accountChanged }
        if let id = summary.relationship?.id, endedSpaces.contains(id) { return summary.withoutTogether }
        return summary
    }

    private func applyOverview(_ summary: WorkspaceOverview, plansEpoch epoch: UUID) {
        if overview?.relationship?.id != summary.relationship?.id {
            cancelLeaveTogether()
            leaveIssue = nil
            if summary.relationship != nil { leftTogether = false }
        }
        if overview?.relationship?.id != summary.relationship?.id || summary.relationship?.isMutuallyLockedIn != true {
            clearDraft()
            notice = nil
            notes = nil
            planAttempt = nil
            planIssue = nil
            memories?.hidePrivateContent()
            littlePal?.hidePrivateContent()
            ourWeek?.hidePrivateContent()
            roomTalk?.hidePrivateContent()
            checkIns = nil
            checkInIssue = nil
            atlas = nil
            atlasIssue = nil
        }
        // Keep private payloads only in the snapshots we clear when covered.
        overview = summary.withoutPrivateSnapshots
        if !summary.allowsDirectInvite { cancelInvite() }
        if epoch == plansEpoch {
            let snapshot = summary.relationship?.isMutuallyLockedIn == true ? summary.simplePlans : nil
            if let attempt = planAttempt, case .change(let id, let version, let action) = attempt.command,
               let received = snapshot?.first(where: { $0.id == id }) {
                if action.matchesResult(received), received.version <= version {
                    // A changed row must have advanced; retain the retry key.
                    plans = snapshot?.filter { $0.id != id }
                    planIssue = .init(id: id, error: .unexpectedResponse)
                    return
                }
                if received.version > version {
                    planAttempt = nil
                    if planIssue?.id == id, action.matchesResult(received) { planIssue = nil }
                }
            }
            plans = snapshot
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
            // A check that started before covering the app may not restore a
            // private Memories or recap access scope.
            if self.plansEpoch == plansEpoch, !Task.isCancelled {
                memories?.allowAccess(in: pair.id)
                littlePal?.allowAccess(in: pair.id)
                ourWeek?.allowAccess(in: pair.id)
                roomTalk?.allowAccess(in: pair.id)
                checkIns = summary.checkInWorkspace
                atlas = summary.atlasWorkspace
            }
        } catch {
            guard self.connection?.id == connection.id else { return }
            notes = nil
            checkIns = nil
            atlas = nil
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
        discoveryProfile?.invalidate()
        discoveryProfile = nil
        discoveryBrowse?.invalidate()
        discoveryBrowse = nil
        overview = nil
        notes = nil
        notice = nil
        isSample = false
        cancelInvite()
        clearDraft()
        hidePrivateTogetherContent()
        memories = nil
        littlePal = nil
        ourWeek = nil
        roomTalk = nil
        planAttempt = nil
        leaveIssue = nil
        leftTogether = false
        endedSpaces.removeAll()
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

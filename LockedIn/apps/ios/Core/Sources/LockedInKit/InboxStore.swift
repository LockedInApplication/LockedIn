import Foundation
import Observation

@MainActor @Observable public final class InboxStore {
    public private(set) var listing: InboxPage?
    public private(set) var selected: InboxThread?
    public private(set) var transcript: ChatPage?
    public private(set) var listError: LockedInError?
    public private(set) var chatError: LockedInError?
    public private(set) var listNotice: String?
    public private(set) var chatNotice: String?
    public private(set) var isLoadingInbox = false
    public private(set) var otherReport: OtherReport?
    public private(set) var lockIn: DirectLockInState?
    public private(set) var lockInError: LockedInError?
    public var draft = ""

    public struct OtherReport: Identifiable, Equatable, Sendable {
        public let id = UUID()
        fileprivate let messageID: UUID
    }

    private enum Work { case reading, sending, safety, lockIn }
    private var work: Work?
    private var deferredLatest: ChatPage?
    private var unavailableThreads = Set<ChatKey>()
    private var endedTogetherThreads = Set<ChatKey>()
    private var knownDiscoveryAliases: [UUID: UUID] = [:]
    private let service: any InboxService
    private let ownerID: String
    private let onContactBlocked: @MainActor () -> Void
    private let onSessionEnded: @MainActor (LockedInError) async -> Void
    @ObservationIgnored private var listTicket: UUID?
    @ObservationIgnored private var chatTicket: UUID?
    @ObservationIgnored private var isValid = true
    @ObservationIgnored private var isVisible = true
    @ObservationIgnored private var sendAttempt: SendAttempt?
    @ObservationIgnored private var reportAttempt: ReportAttempt?
    @ObservationIgnored private var savedComposers: [ChatKey: ComposerState] = [:]

    private struct SendAttempt {
        let text: String
        let id = UUID()
    }

    private struct ComposerState {
        let draft: String
        let sendAttempt: SendAttempt?
        let reportAttempt: ReportAttempt?
    }

    private struct ReportAttempt {
        let messageID: UUID
        let reason: ReportReason
        let detail: String
        let id = UUID()
    }

    init(service: any InboxService, ownerID: String, onContactBlocked: @escaping @MainActor () -> Void = {},
         onSessionEnded: @escaping @MainActor (LockedInError) async -> Void = { _ in }) {
        self.service = service
        self.ownerID = ownerID
        self.onContactBlocked = onContactBlocked
        self.onSessionEnded = onSessionEnded
    }

    public var isLoadingChat: Bool { work == .reading }
    public var isSending: Bool { work == .sending }
    public var isSubmittingOtherReport: Bool { otherReport != nil && work == .safety }
    public var isChoosingLockIn: Bool { work == .lockIn }
    public var canUseChat: Bool { transcript != nil && work != .sending && work != .safety && work != .lockIn }
    public var canSend: Bool { canUseChat && MessageText.normalized(draft) != nil }
    public var hasNewerMessages: Bool { deferredLatest != nil }

    public func canOpen(_ key: ChatKey) -> Bool { !endedTogetherThreads.contains(key) && !unavailableThreads.contains(key) }

    func endTogetherChat(_ id: UUID) {
        let aliases = knownDiscoveryAliases.filter { $0.value == id }.keys.map(ChatKey.discovery)
        let closed = Set([.shared(id)] + aliases)
        endedTogetherThreads.formUnion(closed)
        for key in closed { removeFromInbox(key) }
        if let selected, closed.contains(selected.id) { closeThread() }
    }

    public func refreshInbox() async { await loadInbox(before: nil) }

    public func loadMoreThreads() async {
        guard let before = listing?.nextCursor else { return }
        await loadInbox(before: before)
    }

    public func open(_ thread: InboxThread) {
        guard isValid, thread.id != selected?.id, canOpen(thread.id) else { return }
        closeThread()
        listNotice = nil
        selected = thread
        if let saved = savedComposers.removeValue(forKey: thread.id) {
            draft = saved.draft
            sendAttempt = saved.sendAttempt
            reportAttempt = saved.reportAttempt
        }
    }

    public func closeThread() {
        if let selected, canOpen(selected.id), !draft.isEmpty || sendAttempt != nil || reportAttempt != nil {
            savedComposers[selected.id] = .init(draft: draft, sendAttempt: sendAttempt, reportAttempt: reportAttempt)
        }
        clearChatDisplay()
        selected = nil
        clearDrafts()
    }

    public func refreshChat() async { await readMessages(before: nil) }

    public func loadOlderMessages() async {
        guard let before = transcript?.nextCursor else { return }
        await readMessages(before: before)
    }

    public func chooseLockIn(_ choice: DirectLockInChoice, in chat: ChatKey) async {
        guard isValid, isVisible, !Task.isCancelled, canUseChat, otherReport == nil,
              selected?.id == chat, lockIn?.allows(choice) == true,
              let direct = service as? any DirectLockInService else { return }
        await withChat(.lockIn) { thread, ticket in
            try await updateLockIn(ticket: ticket) {
                try await direct.chooseDirectLockIn(choice, in: thread.id, ownerID: ownerID)
            }
        }
    }

    // The simulator uses the same consent state, but cannot act on a live service.
    public func simulateSamplePartnerLockIn() async {
        guard let simulation = service as? SampleWorkspace, isVisible, canUseChat, otherReport == nil,
              case .requested(let id) = lockIn else { return }
        await withChat(.lockIn) { thread, ticket in
            try await updateLockIn(ticket: ticket) {
                try await simulation.confirmAsSamplePartner(in: thread.id, ownerID: ownerID, requestID: id)
            }
        }
    }

    public func showNewerMessages() {
        guard isVisible, canUseChat, let page = deferredLatest else { return }
        supersedeRead()
        transcript = page
        deferredLatest = nil
    }

    public func sendDraft() async {
        guard canSend, let text = MessageText.normalized(draft) else { return }
        if sendAttempt?.text.utf8.elementsEqual(text.utf8) != true { sendAttempt = .init(text: text) }
        guard let attempt = sendAttempt else { return }
        await withChat(.sending) { thread, ticket in
            let saved = try await service.sendMessage(attempt.text, in: thread.id, ownerID: ownerID, requestID: attempt.id)
            guard isCurrent(ticket) else { return }
            guard saved.author == .me, saved.text == attempt.text else { throw LockedInError.unexpectedResponse }
            transcript = .init(items: uniqueMessages((transcript?.items ?? []) + [saved]), nextCursor: transcript?.nextCursor)
            if MessageText.normalized(draft)?.utf8.elementsEqual(attempt.text.utf8) == true { draft = "" }
            sendAttempt = nil
        }
    }

    public func blockContact() async {
        guard canUseChat else { return }
        await withChat(.safety) { thread, ticket in
            try await service.block(thread.id, ownerID: ownerID)
            // A confirmed account-level restriction outlives the chat view.
            if isValid { onContactBlocked() }
            guard isCurrent(ticket) else { return }
            removeFromInbox(thread.id)
            closeThread()
            listNotice = "Contact blocked."
        }
    }

    public func reportMessage(_ messageID: UUID, reason: ReportReason) async {
        guard otherReport == nil, canReport(messageID) else { return }
        if reason == .other {
            otherReport = .init(messageID: messageID)
            return
        }
        await sendReport(messageID, reason: reason, detail: "")
    }

    public func submitOtherReport(_ report: OtherReport, detail: String) async {
        guard otherReport == report, canReport(report.messageID) else { return }
        guard let detail = ReportDetail.normalized(detail) else {
            chatError = .invalidReport
            return
        }
        await sendReport(report.messageID, reason: .other, detail: detail)
    }

    public func cancelOtherReport() {
        guard !isSubmittingOtherReport else { return }
        otherReport = nil
    }

    private func canReport(_ messageID: UUID) -> Bool {
        isValid && isVisible && !Task.isCancelled && canUseChat &&
            transcript?.items.contains(where: { $0.id == messageID && $0.author == .partner }) == true
    }

    private func sendReport(_ messageID: UUID, reason: ReportReason, detail: String) async {
        if reportAttempt?.messageID != messageID || reportAttempt?.reason != reason || reportAttempt?.detail != detail {
            reportAttempt = .init(messageID: messageID, reason: reason, detail: detail)
        }
        guard let attempt = reportAttempt else { return }
        await withChat(.safety) { thread, ticket in
            try await service.report(attempt.messageID, in: thread.id, ownerID: ownerID, reason: attempt.reason,
                                     detail: attempt.detail, requestID: attempt.id)
            guard isCurrent(ticket) else { return }
            reportAttempt = nil
            if reason == .other { otherReport = nil }
            chatNotice = "Message reported for moderator review."
        }
    }

    // Keep drafts in memory, but never restore an old transcript from a request
    // that finished after the workspace was covered.
    public func hidePrivateContent() {
        isVisible = false
        listTicket = nil
        isLoadingInbox = false
        listing = nil
        listError = nil
        listNotice = nil
        clearChatDisplay()
    }

    public func setVisible(_ visible: Bool) {
        if visible { isVisible = true }
        else if isVisible { hidePrivateContent() }
    }

    func clearAfterExternalBlock() {
        let shouldRefresh = isVisible
        hidePrivateContent()
        closeThread()
        setVisible(shouldRefresh)
        if shouldRefresh { Task { await refreshInbox() } }
    }

    func invalidate() {
        isValid = false
        hidePrivateContent()
        closeThread()
        savedComposers.removeAll()
    }

    private func loadInbox(before: UUID?) async {
        guard isValid, isVisible, listTicket == nil, !Task.isCancelled else { return }
        let ticket = UUID()
        listTicket = ticket
        isLoadingInbox = true
        defer {
            if listTicket == ticket {
                listTicket = nil
                isLoadingInbox = false
            }
        }
        do {
            let page = try await service.inbox(ownerID: ownerID, before: before)
            guard listTicket == ticket, !Task.isCancelled else { return }
            let existing = before == nil ? [] : listing?.threads ?? []
            for (discoveryID, sharedID) in page.sharedByDiscoveryID {
                knownDiscoveryAliases[discoveryID] = sharedID
                let oldKey = ChatKey.discovery(discoveryID)
                let newKey = ChatKey.shared(sharedID)
                if endedTogetherThreads.contains(newKey) {
                    endedTogetherThreads.insert(oldKey)
                    savedComposers.removeValue(forKey: oldKey)
                    continue
                }
                if let composer = savedComposers.removeValue(forKey: oldKey), savedComposers[newKey] == nil {
                    savedComposers[newKey] = composer
                }
            }
            unavailableThreads.subtract(page.threads.map(\.id))
            let canonical = (existing + page.threads).filter {
                if endedTogetherThreads.contains($0.id) { return false }
                if case .discovery(let id) = $0.id { return page.sharedByDiscoveryID[id] == nil }
                return true
            }
            var seen = Set<ChatKey>()
            listing = .init(threads: canonical.filter { seen.insert($0.id).inserted },
                            nextCursor: page.nextCursor == before ? nil : page.nextCursor,
                            isPartial: page.isPartial, sharedByDiscoveryID: page.sharedByDiscoveryID)
            listError = nil
        } catch {
            guard listTicket == ticket, !Task.isCancelled else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            if failure.endsSession { await endSession(failure) }
            else {
                if failure == .spaceUnavailable { listing = nil }
                listError = failure
            }
        }
    }

    private func readMessages(before: String?) async {
        await withChat(.reading) { thread, ticket in
            let page = try await service.messages(in: thread.id, ownerID: ownerID, before: before)
            guard isCurrent(ticket) else { return }
            let existing = transcript?.items ?? []
            if let before {
                transcript = .init(items: uniqueMessages(page.items + existing), nextCursor: page.nextCursor == before ? nil : page.nextCursor)
            } else {
                try await mergeLatest(page, existing: existing, key: thread.id, ticket: ticket)
                guard isCurrent(ticket), case .shared = thread.id, let direct = service as? any DirectLockInService else { return }
                try await updateLockIn(ticket: ticket) {
                    try await direct.directLockIn(in: thread.id, ownerID: ownerID)
                }
            }
        }
    }

    private func updateLockIn(ticket: UUID, load: () async throws -> DirectLockInState?) async throws {
        do {
            let state = try await load()
            guard isCurrent(ticket) else { return }
            lockIn = state
            lockInError = nil
        } catch {
            guard isCurrent(ticket) else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            lockIn = nil
            if failure.endsSession || failure == .spaceUnavailable { throw failure }
            lockInError = failure
        }
    }

    private func mergeLatest(_ page: ChatPage, existing: [ChatMessage], key: ChatKey, ticket: UUID) async throws {
        var refreshed = ChatPage(items: uniqueMessages(page.items), nextCursor: page.nextCursor)
        if let tail = existing.last, !refreshed.items.isEmpty {
            var cursors = Set<String>()
            while !refreshed.items.contains(where: { $0.id == tail.id }), let cursor = refreshed.nextCursor,
                  cursors.count < 5, cursors.insert(cursor).inserted {
                let older = try await service.messages(in: key, ownerID: ownerID, before: cursor)
                guard isCurrent(ticket) else { return }
                if older.items.isEmpty { break }
                refreshed = .init(items: uniqueMessages(older.items + refreshed.items), nextCursor: older.nextCursor)
            }
            if !refreshed.items.contains(where: { $0.id == tail.id }), refreshed.nextCursor != nil {
                // Don't splice disjoint history into a misleading transcript.
                deferredLatest = page
                return
            }
        }
        deferredLatest = nil
        if let first = refreshed.items.first, let index = existing.firstIndex(where: { $0.id == first.id }), index > 0 {
            transcript = .init(items: uniqueMessages(Array(existing.prefix(index)) + refreshed.items), nextCursor: transcript?.nextCursor)
        } else {
            transcript = refreshed
        }
    }

    private func withChat(_ state: Work, action: (InboxThread, UUID) async throws -> Void) async {
        guard isValid, isVisible, let thread = selected, !Task.isCancelled else { return }
        if state != .reading { supersedeRead() }
        guard work == nil else { return }
        let ticket = UUID()
        chatTicket = ticket
        work = state
        if state != .reading {
            chatError = nil
            chatNotice = nil
        }
        defer {
            if chatTicket == ticket {
                chatTicket = nil
                work = nil
            }
        }
        do {
            try await action(thread, ticket)
            // Passive polling must not wipe an actionable send or report error.
            if isCurrent(ticket), state != .reading || (sendAttempt == nil && reportAttempt == nil) {
                chatError = nil
            }
        } catch {
            guard isCurrent(ticket) else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            if failure.endsSession {
                await endSession(failure)
            } else {
                if state == .reading || failure == .spaceUnavailable { clearLockIn() }
                if failure == .spaceUnavailable {
                    transcript = nil
                    deferredLatest = nil
                    clearDrafts()
                    chatNotice = nil
                    removeFromInbox(thread.id)
                }
                chatError = failure
            }
        }
    }

    private func isCurrent(_ ticket: UUID) -> Bool { isValid && isVisible && chatTicket == ticket && !Task.isCancelled }

    private func supersedeRead() {
        // A button the user confirmed wins over a passive read. The old
        // response is discarded by its ticket, even if the network finishes.
        if work == .reading {
            chatTicket = nil
            work = nil
        }
    }

    private func endSession(_ failure: LockedInError) async {
        invalidate()
        await onSessionEnded(failure)
    }

    private func removeFromInbox(_ key: ChatKey) {
        unavailableThreads.insert(key)
        savedComposers.removeValue(forKey: key)
        listTicket = nil
        isLoadingInbox = false
        guard let listing else { return }
        self.listing = .init(threads: listing.threads.filter { $0.id != key }, nextCursor: listing.nextCursor,
                             isPartial: listing.isPartial, sharedByDiscoveryID: listing.sharedByDiscoveryID)
    }

    private func clearChatDisplay() {
        chatTicket = nil
        work = nil
        transcript = nil
        deferredLatest = nil
        chatError = nil
        chatNotice = nil
        otherReport = nil
        clearLockIn()
    }

    private func clearLockIn() {
        lockIn = nil
        lockInError = nil
    }

    private func clearDrafts() {
        draft = ""
        sendAttempt = nil
        reportAttempt = nil
        otherReport = nil
    }

    private func uniqueMessages(_ items: [ChatMessage]) -> [ChatMessage] {
        var ids = Set<UUID>()
        return items.filter { ids.insert($0.id).inserted }
    }
}

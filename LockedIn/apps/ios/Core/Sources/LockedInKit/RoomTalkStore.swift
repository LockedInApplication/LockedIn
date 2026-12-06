import Foundation
import Observation

@MainActor @Observable public final class RoomTalkStore {
    private struct Access {
        let relationshipID: UUID
        let id = UUID()
    }

    public private(set) var library: RoomLibrary?
    public private(set) var libraryIssue: LockedInError?
    public private(set) var writeIssue: LockedInError?
    public private(set) var isLoading = false
    public private(set) var isWriting = false
    public private(set) var threadID: UUID?
    public private(set) var messages: [RoomMessage] = []
    public private(set) var before: UUID?
    public private(set) var hasLoadedThread = false
    public private(set) var isLoadingThread = false
    public private(set) var threadIssue: LockedInError?

    private var access: Access?
    @ObservationIgnored private var visit = UUID()
    @ObservationIgnored private var libraryRead: UUID?
    @ObservationIgnored private var threadRead: UUID?
    @ObservationIgnored private var writing: UUID?
    private let service: any RoomTalkService
    private let ownerID: String
    private let onSessionFailure: @MainActor (LockedInError) async -> Void

    init(service: any RoomTalkService, ownerID: String, onSessionFailure: @escaping @MainActor (LockedInError) async -> Void) {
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
        closeRoom()
    }

    public func closeRoom() {
        visit = UUID()
        libraryRead = nil
        writing = nil
        library = nil
        libraryIssue = nil
        writeIssue = nil
        isLoading = false
        isWriting = false
        closeThread()
    }

    public func closeThread() {
        threadRead = nil
        threadID = nil
        before = nil
        messages = []
        threadIssue = nil
        hasLoadedThread = false
        isLoadingThread = false
    }

    public func load(in relationshipID: UUID, accessID scope: UUID) async {
        let opened = visit
        guard current(scope, visit: opened), accessID(in: relationshipID) == scope, !isWriting else { return }
        let request = UUID()
        libraryRead = request
        isLoading = true
        defer { if libraryRead == request { libraryRead = nil; isLoading = false } }
        do {
            let fresh = try await service.readRoom(in: relationshipID, ownerID: ownerID)
            guard current(scope, visit: opened), libraryRead == request else { return }
            library = fresh
            libraryIssue = nil
            if let threadID, fresh.topic(threadID)?.hasThread != true { closeThread() }
        } catch {
            guard current(scope, visit: opened), libraryRead == request else { return }
            if let problem = await check(error) { libraryIssue = problem }
        }
    }

    public func loadThread(_ id: UUID, earlier: Bool = false, in relationshipID: UUID, accessID scope: UUID) async {
        let opened = visit
        guard current(scope, visit: opened), accessID(in: relationshipID) == scope, !isWriting,
              library?.topic(id)?.hasThread == true else { return }
        if threadID != id {
            guard !earlier else { return }
            closeThread()
            threadID = id
        }
        let cursor = earlier ? before : nil
        guard !earlier || (cursor != nil && !isLoadingThread) else { return }
        let request = UUID()
        threadRead = request
        isLoadingThread = true
        defer { if threadRead == request { threadRead = nil; isLoadingThread = false } }
        do {
            let page = try await service.readRoomThread(id, before: cursor, in: relationshipID, ownerID: ownerID)
            guard current(scope, visit: opened), threadRead == request, threadID == id else { return }
            if earlier {
                messages = RoomMessage.merged(messages, page.messages)
                before = page.before
            } else if page.before != nil, page.messages.contains(where: { next in messages.contains { $0.id == next.id } }) {
                if messages.first?.id == page.messages.first?.id { before = page.before }
                messages = RoomMessage.merged(messages, page.messages)
            } else {
                messages = page.messages
                before = page.before
            }
            hasLoadedThread = true
            threadIssue = nil
        } catch {
            guard current(scope, visit: opened), threadRead == request, threadID == id else { return }
            if let problem = await check(error) { threadIssue = problem }
        }
    }

    public func canApply(_ edit: RoomEdit, in relationshipID: UUID, accessID scope: UUID) -> Bool {
        guard !isWriting, edit.hasValidInput, accessID(in: relationshipID) == scope, let library else { return false }
        switch edit {
        case .addShelf: return true
        case .deleteShelf(let shelf): return library.shelf(shelf) != nil
        case .addTopic(_, _, let shelf): return library.shelf(shelf) != nil
        case .moveTopic(let id, let shelf):
            return library.topic(id).map { $0.phase != .suggested } == true && library.shelf(shelf) != nil
        case .transition(let id, let action): return library.topic(id).map(action.allows) == true
        case .inPerson(let id, _): return library.topic(id)?.phase == .talkNext
        case .message(let id, _, _, _, let replyTo):
            return threadID == id && hasLoadedThread && library.topic(id)?.phase == .talkNext &&
                (replyTo.map { id in messages.contains { $0.id == id && $0.canAnswer } } ?? true)
        }
    }

    public func clearWriteIssue() { writeIssue = nil }

    @discardableResult public func apply(_ edit: RoomEdit, in relationshipID: UUID, accessID scope: UUID) async -> RoomReceipt? {
        guard !Task.isCancelled, canApply(edit, in: relationshipID, accessID: scope) else { return nil }
        let opened = visit
        let request = UUID()
        writing = request
        isWriting = true
        writeIssue = nil
        // A read begun before the write may still return. Never replace its
        // server-confirmed result with that older snapshot.
        libraryRead = nil
        threadRead = nil
        isLoading = false
        isLoadingThread = false
        defer { if writing == request { writing = nil; isWriting = false } }
        do {
            let receipt = try await service.writeRoom(edit, in: relationshipID, ownerID: ownerID)
            guard current(scope, visit: opened), writing == request else { return nil }
            accept(receipt)
            return receipt
        } catch {
            guard current(scope, visit: opened), writing == request else { return nil }
            guard let problem = await check(error) else { return nil }
            writeIssue = problem
            if problem == .roomChanged {
                writing = nil
                isWriting = false
                await load(in: relationshipID, accessID: scope)
                if accessID(in: relationshipID) == scope, let id = threadID {
                    await loadThread(id, in: relationshipID, accessID: scope)
                }
            }
            return nil
        }
    }

    private func accept(_ receipt: RoomReceipt) {
        switch receipt {
        case .shelf(let shelf):
            guard library?.shelf(shelf.id) == nil else { return }
            let index = library?.shelves.firstIndex { $0.id == .unsorted } ?? 0
            library?.shelves.insert(shelf, at: index)
        case .deletedShelf(let id): library?.removeShelf(id)
        case .topic(let topic): library?.update(topic)
        case .message(let id, let message):
            let isNew = threadID != id || !messages.contains { $0.id == message.id }
            if threadID == id { messages = RoomMessage.merged(messages, [message]) }
            if isNew, var topic = library?.topic(id) {
                topic.messageCount += 1
                library?.update(topic)
            }
        }
    }

    private func current(_ scope: UUID, visit opened: UUID) -> Bool {
        !Task.isCancelled && access?.id == scope && visit == opened
    }

    private func check(_ cause: any Error) async -> LockedInError? {
        let problem = (cause as? LockedInError) ?? .unexpectedResponse
        if problem.endsSession {
            hidePrivateContent()
            await onSessionFailure(problem)
            return nil
        }
        if problem == .spaceUnavailable {
            hidePrivateContent()
            libraryIssue = problem
            return nil
        }
        return problem
    }
}

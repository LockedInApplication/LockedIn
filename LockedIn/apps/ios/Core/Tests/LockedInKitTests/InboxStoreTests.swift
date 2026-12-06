import Foundation
import Testing
@testable import LockedInKit

private let thread = InboxThread(id: .shared(UUID(uuidString: "69174044-cab4-4bd9-9b75-49537f367bb3")!), partnerName: "Sam", source: .direct)
private let early = ChatMessage(id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!, sequence: "1", author: .partner,
                                text: "Did you make it home?", createdAt: "2026-12-04T16:00:00Z")
private let later = ChatMessage(id: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!, sequence: "2", author: .partner,
                                text: "Good night", createdAt: "2026-12-04T16:05:00Z")
private let afterGap = ChatMessage(id: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!, sequence: "42", author: .partner,
                                   text: "Back again", createdAt: "2026-12-04T18:05:00Z")
private let gap = ChatMessage(id: UUID(uuidString: "66666666-6666-4666-8666-666666666666")!, sequence: "41", author: .partner,
                              text: "I'm leaving now.", createdAt: "2026-12-04T18:00:00Z")

@MainActor @Suite struct InboxStoreTests {
    @Test func preservesDraftAndRetriesWithTheSameRequestAfterALostReceipt() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        inbox.draft = " I'm home. "
        await inbox.sendDraft()
        #expect(inbox.draft == " I'm home. ")
        #expect(inbox.chatError == .connection)
        #expect(inbox.transcript?.items == [later])
        await inbox.sendDraft()
        let ids = await server.sends
        #expect(ids.count == 2)
        #expect(Set(ids).count == 1)
        #expect(inbox.draft.isEmpty)
        #expect(inbox.transcript?.items.map(\.text) == ["Good night", "I'm home."])
    }

    @Test func keepsEarlierMessagesWhenRefreshingAndDeduplicatesOverlap() async {
        let inbox = InboxStore(service: ChatFixture(), ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.loadOlderMessages()
        await inbox.refreshChat()
        #expect(inbox.transcript?.items == [early, later])
        #expect(inbox.transcript?.nextCursor == nil)
    }

    @Test func recoversAnInterruptedSendAfterGoingBackAndReopening() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        inbox.draft = "I'm home."
        await inbox.sendDraft()
        inbox.closeThread()
        inbox.open(thread)
        await inbox.refreshChat()
        #expect(inbox.draft == "I'm home.")
        inbox.draft = "I'm home."
        await inbox.sendDraft()
        #expect(Set(await server.sends).count == 1)
    }

    @Test func backfillsAConversationWhenTheLatestPageMissesTheOpenTranscript() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.loadOlderMessages()
        await server.advancePastLatestPage()
        await inbox.refreshChat()
        #expect(inbox.transcript?.items == [early, later, gap, afterGap])
        #expect(inbox.transcript?.nextCursor == nil)
    }

    @Test func denialRemovesTheTranscriptDraftAndInboxEntry() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        await inbox.refreshInbox()
        inbox.open(thread)
        await inbox.refreshChat()
        inbox.draft = "Not yet sent"
        await server.failReads(.spaceUnavailable)
        await inbox.refreshChat()
        #expect(inbox.transcript == nil)
        #expect(inbox.draft.isEmpty)
        #expect(inbox.listing?.threads.isEmpty == true)
        #expect(inbox.chatError == .spaceUnavailable)
        #expect(!inbox.canSend)
    }

    @Test func concealingTheAppDiscardsALateReadUntilFreshAccessIsChecked() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await server.holdNextRead()
        let pending = Task { await inbox.refreshChat() }
        await server.waitForRead()
        inbox.hidePrivateContent()
        await server.releaseRead()
        await pending.value
        #expect(inbox.transcript == nil)
        #expect(!inbox.canSend)
        await inbox.refreshChat()
        #expect(inbox.transcript == nil)
        inbox.setVisible(true)
        await inbox.refreshChat()
        #expect(inbox.transcript?.items == [later])
    }

    @Test func blockingClearsTheOpenChatAndReturnsToTheInbox() async {
        let inbox = InboxStore(service: ChatFixture(), ownerID: "person-a")
        await inbox.refreshInbox()
        inbox.open(thread)
        await inbox.refreshChat()
        inbox.draft = "Not yet sent"
        await inbox.blockContact()
        #expect(inbox.selected == nil)
        #expect(inbox.transcript == nil)
        #expect(inbox.draft.isEmpty)
        #expect(inbox.listing?.threads.isEmpty == true)
    }

    @Test func aConfirmedBlockTakesPriorityOverAPollThatStartedWhileTheDialogWasOpen() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        await inbox.refreshInbox()
        inbox.open(thread)
        await inbox.refreshChat()
        await server.holdNextRead()
        let poll = Task { await inbox.refreshChat() }
        await server.waitForRead()
        await inbox.blockContact()
        await server.releaseRead()
        await poll.value
        #expect(await server.blocks == 1)
        #expect(inbox.selected == nil)
        #expect(inbox.transcript == nil)
        #expect(inbox.listing?.threads.isEmpty == true)
    }

    @Test func choosingOtherDoesNotSendAReport() async {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()

        await inbox.reportMessage(later.id, reason: .other)

        #expect(await server.reports.isEmpty)
        #expect(inbox.chatNotice == nil)
        #expect(inbox.otherReport != nil)
    }

    @Test func sendingOtherIncludesOnlyTheSelectedMessageAndExplanation() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.loadOlderMessages()
        await inbox.reportMessage(early.id, reason: .other)
        let form = try #require(inbox.otherReport)

        await inbox.submitOtherReport(form, detail: "  Here is what happened.\n")
        await inbox.submitOtherReport(form, detail: "  Here is what happened.\n")

        let reports = await server.reports
        #expect(reports.count == 1)
        #expect(reports.first?.messageID == early.id)
        #expect(reports.first?.chat == thread.id)
        #expect(reports.first?.ownerID == "person-a")
        #expect(reports.first?.reason == .other)
        #expect(reports.first?.detail == "Here is what happened.")
        #expect(inbox.otherReport == nil)
        #expect(inbox.chatNotice != nil)
    }

    @Test func cancelingOtherCannotSubmitEvenIfTheSameMessageIsOpenedAgain() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.reportMessage(later.id, reason: .other)
        let canceled = try #require(inbox.otherReport)

        inbox.cancelOtherReport()
        #expect(inbox.otherReport == nil)
        await inbox.reportMessage(later.id, reason: .other)
        let reopened = try #require(inbox.otherReport)
        await inbox.submitOtherReport(canceled, detail: "Canceled context")

        #expect(await server.reports.isEmpty)
        #expect(inbox.otherReport == reopened)
        #expect(inbox.chatNotice == nil)
    }

    @Test func failedOtherReportCanBeRetriedWithoutSendingASecondReport() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await server.loseNextReportReceipt()
        await inbox.reportMessage(later.id, reason: .other)
        let report = try #require(inbox.otherReport)

        await inbox.submitOtherReport(report, detail: "Some context")
        #expect(inbox.chatError == .connection)
        #expect(inbox.otherReport == report)
        #expect(inbox.chatNotice == nil)

        await inbox.refreshChat()
        #expect(inbox.chatError == .connection)
        await inbox.submitOtherReport(report, detail: "Some context")
        let reports = await server.reports
        #expect(reports.count == 2)
        #expect(Set(reports.map(\.requestID)).count == 1)
        #expect(inbox.otherReport == nil)
        #expect(inbox.chatNotice != nil)
    }

    @Test func concealingChatDiscardsTheUnsentOtherReport() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.reportMessage(later.id, reason: .other)
        let draft = try #require(inbox.otherReport)

        inbox.hidePrivateContent()
        inbox.setVisible(true)
        await inbox.refreshChat()
        await inbox.submitOtherReport(draft, detail: "Old context")

        #expect(inbox.otherReport == nil)
        #expect(await server.reports.isEmpty)
    }

    @Test func otherValidatesContextButStillAllowsAnExplicitReportWithoutIt() async throws {
        let server = ChatFixture()
        let inbox = InboxStore(service: server, ownerID: "person-a")
        inbox.open(thread)
        await inbox.refreshChat()
        await inbox.reportMessage(later.id, reason: .other)
        let report = try #require(inbox.otherReport)
        for invalid in [String(repeating: "🌱", count: 501), "Some\u{0000} context"] {
            await inbox.submitOtherReport(report, detail: invalid)
            #expect(inbox.chatError == .invalidReport)
            #expect(inbox.otherReport == report)
        }
        #expect(await server.reports.isEmpty)

        await inbox.submitOtherReport(report, detail: "")
        let reports = await server.reports
        #expect(reports.count == 1)
        #expect(reports.first?.detail == "")
        #expect(inbox.otherReport == nil)
    }

    @Test func accountChangeEndsTheWorkspaceWithoutLoggingTheOtherAccountOut() async throws {
        let server = ChatFixture()
        let workspace = LockedInStore { server }
        await workspace.signIn(email: "avery@example.test", password: "fixture")
        let inbox = try #require(workspace.inbox)
        inbox.open(thread)
        await inbox.refreshChat()
        await server.failReads(.accountChanged)
        await inbox.refreshChat()
        #expect(workspace.overview == nil)
        #expect(workspace.inbox == nil)
        #expect(inbox.transcript == nil)
        #expect(workspace.error == .accountChanged)
        #expect(await server.remoteSignOuts == 0)
        #expect(await server.discards == 1)
    }

    @Test func sampleRepliesAreOfflineAndResetWhenYouExit() async throws {
        let workspace = LockedInStore {
            Issue.record("Sample must not construct a live service")
            throw LockedInError.connection
        }
        await workspace.openSample()
        let inbox = try #require(workspace.inbox)
        await inbox.refreshInbox()
        let row = try #require(inbox.listing?.threads.first)
        #expect(row.partnerName == "Sam")
        #expect(row.id == workspace.overview?.togetherChatID.map(ChatKey.shared))
        inbox.open(row)
        await inbox.refreshChat()
        inbox.draft = "A sample-only reply."
        await inbox.sendDraft()
        #expect(inbox.transcript?.items.last?.text == "A sample-only reply.")
        await workspace.signOut()
        #expect(inbox.transcript == nil)
        #expect(inbox.listing == nil)
        await workspace.openSample()
        let reopened = try #require(workspace.inbox)
        reopened.open(row)
        await reopened.refreshChat()
        #expect(reopened.transcript?.items.contains(where: { $0.text == "A sample-only reply." }) == false)
    }
}

private actor ChatFixture: InboxService, WorkspaceService {
    struct Report: Sendable {
        let messageID: UUID
        let chat: ChatKey
        let ownerID: String
        let reason: ReportReason
        let detail: String
        let requestID: UUID
    }

    private(set) var sends: [UUID] = []
    private(set) var reports: [Report] = []
    private(set) var blocks = 0
    private(set) var remoteSignOuts = 0
    private(set) var discards = 0
    private var readError: LockedInError?
    private var loseReportReceipt = false
    private var hold = false
    private var hasGap = false
    private var heldRead: CheckedContinuation<Void, Never>?
    private var readStarted: CheckedContinuation<Void, Never>?

    func signIn(email: String, password: String) async throws -> String { "person-a" }
    func overview() async throws -> WorkspaceOverview {
        .init(user: .init(id: "person-a", name: "Avery", email: "avery@example.test"), relationship: nil)
    }
    func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes { throw LockedInError.spaceUnavailable }
    func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes { throw LockedInError.spaceUnavailable }
    func close() async { remoteSignOuts += 1 }
    func discardSession() async { discards += 1 }
    func failReads(_ error: LockedInError) { readError = error }
    func loseNextReportReceipt() { loseReportReceipt = true }
    func holdNextRead() { hold = true }
    func advancePastLatestPage() { hasGap = true }

    func waitForRead() async {
        if heldRead != nil { return }
        await withCheckedContinuation { readStarted = $0 }
    }

    func releaseRead() {
        heldRead?.resume()
        heldRead = nil
    }

    func inbox(ownerID: String, before: UUID?) async throws -> InboxPage { .init(threads: [thread], nextCursor: nil, isPartial: false) }

    func messages(in chat: ChatKey, ownerID: String, before: String?) async throws -> ChatPage {
        if let readError { throw readError }
        if hold {
            hold = false
            await withCheckedContinuation {
                heldRead = $0
                readStarted?.resume()
                readStarted = nil
            }
        }
        if before == "2" { return .init(items: [early, later], nextCursor: nil) }
        if before == "42" { return .init(items: [later, gap], nextCursor: "2") }
        return hasGap ? .init(items: [afterGap], nextCursor: "42") : .init(items: [later], nextCursor: "2")
    }

    func sendMessage(_ text: String, in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> ChatMessage {
        sends.append(requestID)
        if sends.count == 1 { throw LockedInError.connection }
        return .init(id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!, sequence: "3",
                     author: .me, text: text, createdAt: "2026-12-04T16:10:00Z")
    }

    func block(_ chat: ChatKey, ownerID: String) async throws { blocks += 1 }
    func report(_ messageID: UUID, in chat: ChatKey, ownerID: String, reason: ReportReason, detail: String, requestID: UUID) async throws {
        reports.append(.init(messageID: messageID, chat: chat, ownerID: ownerID, reason: reason, detail: detail, requestID: requestID))
        if loseReportReceipt {
            loseReportReceipt = false
            throw LockedInError.connection
        }
    }
}

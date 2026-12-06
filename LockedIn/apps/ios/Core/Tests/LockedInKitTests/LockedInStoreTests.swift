import Foundation
import Testing
@testable import LockedInKit

private actor FixtureWorkspace: WorkspaceService {
    var readCount = 0
    var writes: [String] = []
    var closed = false
    var discarded = false
    var noteError: LockedInError?
    var writeError: LockedInError?
    var overviewError: LockedInError?
    var echoesWrite = true
    private var holdWrite = false
    private var heldWrite: CheckedContinuation<Void, Never>?
    private var writeStarted: CheckedContinuation<Void, Never>?
    let viewerID: String
    let locked: Bool

    init(viewerID: String = "person-a", locked: Bool = true) {
        self.viewerID = viewerID
        self.locked = locked
    }

    func signIn(email: String, password: String) async throws -> String { "person-a" }

    func overview() async throws -> WorkspaceOverview {
        if let overviewError { throw overviewError }
        return WorkspaceOverview(
            user: .init(id: viewerID, name: "Ava", email: "ava@example.test"),
            relationship: .init(id: pairID, isMutuallyLockedIn: locked, partner: .init(name: "Sam"))
        )
    }

    func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        #expect(relationshipID == pairID)
        #expect(ownerID == "person-a")
        readCount += 1
        if let noteError { throw noteError }
        return .init(yours: nil, partner: .init(text: "Thinking of you.", updatedAt: "2026-12-04T13:00:00Z"))
    }

    func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        #expect(relationshipID == pairID)
        #expect(ownerID == "person-a")
        writes.append(text)
        if let writeError { throw writeError }
        if holdWrite {
            await withCheckedContinuation { continuation in
                heldWrite = continuation
                writeStarted?.resume()
                writeStarted = nil
            }
        }
        let saved = echoesWrite ? HomeNotes.Note(text: text, updatedAt: "2026-12-04T14:00:00Z") : nil
        return .init(yours: saved, partner: nil)
    }

    func close() async { closed = true }
    func discardSession() async { discarded = true }
    func denyNotes() { noteError = .spaceUnavailable }
    func failWrites() { writeError = .connection }
    func expireSession() { overviewError = .sessionExpired }
    func stopEchoingWrites() { echoesWrite = false }
    func goOffline() { overviewError = .connection }
    func holdWrites() { holdWrite = true }
    func waitForHeldWrite() async {
        if heldWrite == nil { await withCheckedContinuation { writeStarted = $0 } }
    }
    func releaseWrite() {
        holdWrite = false
        heldWrite?.resume()
        heldWrite = nil
    }
}

@MainActor @Test func refusesAnOverviewForAnotherAccount() async {
    let fixture = FixtureWorkspace(viewerID: "person-b")
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    #expect(store.overview == nil)
    #expect(await fixture.readCount == 0)
    #expect(await fixture.discarded)
    #expect(!(await fixture.closed))
    #expect(store.error == .accountChanged)
}

@MainActor @Test func doesNotRequestNotesBeforeMutualLockIn() async {
    let fixture = FixtureWorkspace(locked: false)
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    #expect(store.overview?.relationship?.isMutuallyLockedIn == false)
    #expect(await fixture.readCount == 0)
    #expect(store.notes == nil)
    store.beginNote()
    #expect(!store.isEditingNote)
}

@MainActor @Test func deniedNotesClearPreviouslyDisplayedContent() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    #expect(store.notes?.partner?.text == "Thinking of you.")
    store.beginNote()
    store.draft = "A private draft"
    await fixture.denyNotes()
    await store.refresh()
    #expect(store.notes == nil)
    #expect(store.overview?.relationship?.id == pairID)
    #expect(store.draft.isEmpty)
    #expect(!store.isEditingNote)
    await store.shareNote()
    #expect(await fixture.writes.isEmpty)
}

@MainActor @Test func aFailedWritePreservesTheDraft() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    store.beginNote()
    store.draft = "See you soon."
    await fixture.failWrites()
    await store.shareNote()
    #expect(store.isEditingNote)
    #expect(store.draft == "See you soon.")
    #expect(store.error == .connection)
    #expect(store.notice == nil)
}

@MainActor @Test func doesNotConfirmASaveWithoutTheSavedNote() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    store.beginNote()
    store.draft = "See you soon."
    await fixture.stopEchoingWrites()
    await store.shareNote()
    #expect(store.isEditingNote)
    #expect(store.draft == "See you soon.")
    #expect(store.notice == nil)
    #expect(store.error == .unexpectedResponse)
}

@MainActor @Test func anOfflineRefreshKeepsTheDraftButDisablesSharing() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    store.beginNote()
    store.draft = "See you soon."
    await fixture.goOffline()
    await store.refresh()
    #expect(store.isEditingNote)
    #expect(store.draft == "See you soon.")
    #expect(store.notes == nil)
    #expect(!store.canShareNote)
    #expect(store.error == .connection)
}

@MainActor @Test func revalidationWaitsForAnInFlightShare() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    store.beginNote()
    store.draft = "See you soon."
    await fixture.holdWrites()
    let sharing = Task { await store.shareNote() }
    await fixture.waitForHeldWrite()
    let release = Task { await fixture.releaseWrite() }
    await store.refresh()
    await release.value
    await sharing.value
    #expect(await fixture.readCount == 2)
}

@MainActor @Test func sharesAndClearsNotesOnSignOut() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    store.beginNote()
    store.draft = "  See you soon.  "
    await store.shareNote()
    #expect(await fixture.writes == ["See you soon."])
    #expect(store.notes?.yours?.text == "See you soon.")
    #expect(!store.isEditingNote)
    await store.signOut()
    #expect(store.overview == nil)
    #expect(store.notes == nil)
    #expect(store.draft.isEmpty)
    #expect(await fixture.closed)
    #expect(!(await fixture.discarded))
}

@MainActor @Test func clearsPrivateStateWhenTheSessionExpires() async {
    let fixture = FixtureWorkspace()
    let store = LockedInStore(makeLiveService: { fixture })
    await store.signIn(email: "ava@example.test", password: "fixture-password")
    await fixture.expireSession()
    await store.refresh()
    #expect(store.overview == nil)
    #expect(store.notes == nil)
    #expect(store.error == .sessionExpired)
    #expect(await fixture.discarded)
    #expect(!(await fixture.closed))
}

@MainActor @Test func sampleSpaceUsesTheSameNoteFlowWithoutOpeningTheLiveService() async {
    let store = LockedInStore(makeLiveService: {
        Issue.record("Opening the sample must not construct the live service")
        return FixtureWorkspace()
    })
    await store.openSample()
    #expect(store.isSample)
    #expect(store.overview?.relationship?.isMutuallyLockedIn == true)
    store.beginNote()
    store.draft = "A sample note"
    await store.shareNote()
    #expect(store.notes?.yours?.text == "A sample note")
    await store.signOut()
    await store.openSample()
    #expect(store.isSample)
    #expect(store.notes?.yours == nil)
}

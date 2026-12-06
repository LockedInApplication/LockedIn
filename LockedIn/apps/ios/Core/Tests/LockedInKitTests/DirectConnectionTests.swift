import Foundation
import Testing
@testable import LockedInKit

private let origin = URL(string: "https://workspace.example.test")!
private let chatID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
private let requestID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
private let otherRequestID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
private let chatPath = "/api/messaging/conversations/33333333-3333-4333-8333-333333333333"

@Suite struct DirectConnectionTests {
    @Test func createsAnEmailInviteAndReturnsTheSameOriginWebLink() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        let receipt = try await api.createDirectInvite(email: "  SAM@example.test\n", ownerID: "person-a")
        #expect(receipt.webURL?.absoluteString == "https://workspace.example.test/journey?invite=22222222-2222-4222-8222-222222222222")
        let post = try #require(await fixture.posts.last)
        #expect(post.httpMethod == "POST")
        #expect(post.url?.path == "/api/journey/invites")
        #expect(post.url?.query == nil)
        #expect(post.value(forHTTPHeaderField: "Origin") == origin.absoluteString)
        #expect(try body(post) == ["email": "sam@example.test"])
    }

    @Test func rejectsASelfInviteAndAnInviteFromTheWrongAccountBeforeSending() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        await #expect(throws: LockedInError.invalidInviteEmail) {
            try await api.createDirectInvite(email: " AVERY@EXAMPLE.TEST ", ownerID: "person-a")
        }
        await #expect(throws: LockedInError.accountChanged) {
            try await api.createDirectInvite(email: "sam@example.test", ownerID: "signed-out-owner")
        }
        #expect(await fixture.posts.isEmpty)
    }

    @MainActor @Test func enteringAnEmailAndCancelingAnInviteNeverSendsIt() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture only")
        #expect(store.canInvite)
        store.beginInvite()
        let original = try #require(store.inviteFormID)
        store.inviteEmail = "sam@example.test"
        #expect(await fixture.posts.isEmpty)
        store.cancelInvite()
        store.beginInvite()
        store.inviteEmail = "someone-else@example.test"
        await store.sendInvite(formID: original)
        #expect(await fixture.posts.isEmpty)
        let current = try #require(store.inviteFormID)
        await store.sendInvite(formID: current)
        #expect(await fixture.posts.count == 1)
        #expect(store.inviteReceipt?.webURL != nil)
        store.cancelInvite()
        #expect(store.inviteReceipt == nil)
        #expect(store.inviteEmail.isEmpty)
    }

    @Test func confirmsOnlyTheExactReceivedLockInRequestWithAnOwnerHeader() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        #expect(try await api.directLockIn(in: .shared(chatID), ownerID: "person-a") == .received(requestID))
        #expect(try await api.chooseDirectLockIn(.confirm(requestID), in: .shared(chatID), ownerID: "person-a") == .locked)
        let post = try #require(await fixture.posts.last)
        #expect(post.url?.path == chatPath + "/lock-in")
        #expect(post.value(forHTTPHeaderField: "X-Messaging-Owner") == "person-a")
        #expect(try body(post) == ["action": "confirm", "requestId": "44444444-4444-4444-8444-444444444444"])
    }

    @Test func treatsAChangedRequestDifferentlyFromASessionChange() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        await #expect(throws: LockedInError.lockInChanged) {
            try await api.chooseDirectLockIn(.confirm(otherRequestID), in: .shared(chatID), ownerID: "person-a")
        }
        await #expect(throws: LockedInError.accountChanged) {
            try await api.chooseDirectLockIn(.confirm(requestID), in: .shared(chatID), ownerID: "another-account")
        }
    }

    @MainActor @Test func acceptingAnInviteAddsTheSameChatButDoesNotUnlockTogether() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture only")
        let inbox = try #require(store.inbox)
        await inbox.refreshInbox()
        #expect(inbox.listing?.threads.isEmpty == true)
        await fixture.acceptInviteOnWeb()
        await inbox.refreshInbox()
        let thread = try #require(inbox.listing?.threads.first)
        #expect(thread.id == .shared(chatID))
        #expect(thread.source == .direct)
        #expect(await store.openTogether(in: thread.id) == false)
        #expect(store.notes == nil)
    }

    @MainActor @Test func staleConsentCannotSendOrOpenTogetherAndMatchingConsentCan() async throws {
        let fixture = DirectConnectionWire()
        await fixture.acceptInviteOnWeb()
        let api = try makeAPI(fixture)
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture only")
        let inbox = try #require(store.inbox)
        await inbox.refreshInbox()
        let thread = try #require(inbox.listing?.threads.first)
        inbox.open(thread)
        await inbox.refreshChat()
        #expect(inbox.lockIn == .received(requestID))
        await inbox.chooseLockIn(.confirm(otherRequestID), in: thread.id)
        await inbox.chooseLockIn(.request, in: thread.id)
        #expect(await fixture.posts.isEmpty)
        #expect(await store.openTogether(in: thread.id) == false)
        await inbox.chooseLockIn(.confirm(requestID), in: thread.id)
        #expect(inbox.lockIn == .locked)
        #expect(await store.openTogether(in: .shared(otherRequestID)) == false)
        #expect(await store.openTogether(in: thread.id))
        #expect(store.overview?.relationship?.isMutuallyLockedIn == true)
        #expect(store.overview?.togetherChatID == chatID)
        await fixture.goOffline()
        #expect(await store.openTogether(in: thread.id) == false)
    }

    @MainActor @Test func chatDenialClearsTheConsentAndPreventsMutation() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        let inbox = InboxStore(service: api, ownerID: "person-a")
        inbox.open(.init(id: .shared(chatID), partnerName: "Sam", source: .direct))
        await inbox.refreshChat()
        #expect(inbox.lockIn == .received(requestID))
        await fixture.denyChatAccess()
        await inbox.refreshChat()
        #expect(inbox.lockIn == nil)
        #expect(inbox.transcript == nil)
        await inbox.chooseLockIn(.confirm(requestID), in: .shared(chatID))
        #expect(await fixture.posts.isEmpty)
    }

    @MainActor @Test func aFreshDenialCannotOpenTogetherFromAFormerlyAllowedChat() async throws {
        let fixture = DirectConnectionWire()
        let api = try makeAPI(fixture)
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture only")
        _ = try await api.chooseDirectLockIn(.confirm(requestID), in: .shared(chatID), ownerID: "person-a")
        #expect(await store.openTogether(in: .shared(chatID)))
        await fixture.denyChatAccess()
        #expect(await store.openTogether(in: .shared(chatID)) == false)
        // Blocking chat does not end an active Together relationship.
        #expect(store.overview?.relationship?.isMutuallyLockedIn == true)
    }

    @MainActor @Test func theNewSampleRequiresInviteAcceptanceAndBothPeopleBeforeOpeningTogether() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample(startWithInvite: true)
        #expect(store.overview?.relationship == nil)
        store.beginInvite()
        store.inviteEmail = "sam@example.test"
        await store.sendInvite(formID: try #require(store.inviteFormID))
        #expect(store.inviteReceipt != nil)
        #expect(store.inviteReceipt?.webURL == nil)
        let inbox = try #require(store.inbox)
        await inbox.refreshInbox()
        #expect(inbox.listing?.threads.isEmpty == true)
        await store.simulateSampleInviteAcceptance()
        await inbox.refreshInbox()
        let thread = try #require(inbox.listing?.threads.first)
        inbox.open(thread)
        await inbox.refreshChat()
        #expect(inbox.lockIn == .available)
        await inbox.chooseLockIn(.request, in: thread.id)
        guard case .requested = inbox.lockIn else {
            Issue.record("One choice should leave the request waiting for Sam")
            return
        }
        #expect(await store.openTogether(in: thread.id) == false)
        await inbox.simulateSamplePartnerLockIn()
        #expect(inbox.lockIn == .locked)
        #expect(await store.openTogether(in: thread.id))
        #expect(store.notes != nil)
    }
}

private func makeAPI(_ fixture: DirectConnectionWire) throws -> LockedInAPI {
    try LockedInAPI(origin: origin) { request in try await fixture.load(request) }
}

private func body(_ request: URLRequest) throws -> [String: String] {
    try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
}

private actor DirectConnectionWire {
    private(set) var posts: [URLRequest] = []
    private var accepted = false
    private var locked = false
    private var denied = false
    private var offline = false

    func acceptInviteOnWeb() { accepted = true }
    func denyChatAccess() { denied = true }
    func goOffline() { offline = true }

    func load(_ request: URLRequest) throws -> (Data, Int) {
        if offline { throw URLError(.notConnectedToInternet) }
        let path = request.url?.path
        if request.httpMethod == "POST", path != "/api/auth/sign-in/email" { posts.append(request) }
        switch path {
        case "/api/auth/sign-in/email":
            return reply(#"{"user":{"id":"person-a","emailVerified":true}}"#)
        case "/api/journey/overview":
            let pair = locked ? #"{"id":"66666666-6666-4666-8666-666666666666","isMutuallyLockedIn":true,"partner":{"name":"Sam"}}"# : "null"
            let direct = accepted && !locked ? #"[{"conversationId":"33333333-3333-4333-8333-333333333333","discoveryConnectionId":null,"partner":{"publicName":"Sam","avatarPreset":"initials"}}]"# : "[]"
            let togetherChat = locked ? #""33333333-3333-4333-8333-333333333333""# : "null"
            let lockIn = locked && !denied ? #","lockIn":{"state":"locked"}"# : ""
            return reply("""
                {"user":{"id":"person-a","email":"avery@example.test","name":"Avery"},"relationship":\(pair),
                "messaging":{"enabled":true,"conversationId":\(togetherChat)},"canInviteToChat":\(!locked),"directChats":\(direct)\(lockIn)}
                """)
        case "/api/discovery/me":
            return reply(#"{"ownerId":"person-a","value":{"canDiscover":false,"canChat":false,"chatEnabled":true}}"#)
        case "/api/journey/invites":
            return reply(#"{"token":"22222222-2222-4222-8222-222222222222","expiresAt":"2026-12-11T21:00:00.000Z"}"#, 201)
        case chatPath:
            let state = locked ? #"{"state":"locked"}"# : #"{"state":"received","requestId":"44444444-4444-4444-8444-444444444444"}"#
            return reply("""
                {"ownerId":"person-a","value":{"id":"33333333-3333-4333-8333-333333333333","canChat":\(!denied),
                "inTogether":\(locked),"partner":{"publicName":"Sam","avatarPreset":"initials"},"lockIn":\(state)}}
                """)
        case chatPath + "/messages":
            return reply(#"{"ownerId":"person-a","value":{"items":[],"nextCursor":null}}"#)
        case chatPath + "/lock-in":
            guard request.value(forHTTPHeaderField: "X-Messaging-Owner") == "person-a" else {
                return reply(#"{"error":"Your account changed. Reload before saving."}"#, 409)
            }
            guard try body(request) == ["action": "confirm", "requestId": requestID.uuidString.lowercased()] else {
                return reply(#"{"error":"This Lock In request changed. Review the latest choice."}"#, 409)
            }
            locked = true
            return reply(#"{"ownerId":"person-a","value":{"state":"locked"}}"#)
        case "/api/journey/relationships/66666666-6666-4666-8666-666666666666/home-notes":
            return reply(#"{"partner":null,"yours":null}"#)
        default:
            throw LockedInError.unexpectedResponse
        }
    }

    private func reply(_ json: String, _ status: Int = 200) -> (Data, Int) { (Data(json.utf8), status) }
}

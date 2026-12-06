import Foundation
import Testing
@testable import LockedInKit

private let inboxOrigin = URL(string: "https://workspace.example.test")!
private let sharedID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let reusedID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
private let discoveryID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
private let receiptID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
private let requestID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!

private func reply(_ body: String) -> (Data, Int) { (Data(body.utf8), 200) }

private let overviewWithSharedChat = #"""
    {"user":{"id":"person-a","name":"Avery","email":"avery@example.test"},
    "relationship":{"id":"7da74369-aa9e-4407-8ed6-a1f95486268a","partner":{"name":"Sam"},"isMutuallyLockedIn":true},
    "messaging":{"enabled":true,"conversationId":"11111111-1111-4111-8111-111111111111"},
    "directChats":[{"conversationId":"11111111-1111-4111-8111-111111111111",
    "discoveryConnectionId":"22222222-2222-4222-8222-222222222222","partner":{"publicName":"Public Sam","avatarPreset":"moon"}},
    {"conversationId":"55555555-5555-4555-8555-555555555555","partner":{"publicName":"Direct Morgan"}}]}
    """#

@Suite struct InboxAPI {
    @Test func listsTheCanonicalThreadOnceAndKeepsOtherAuthorizedDiscoverChats() async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            switch request.url?.path {
            case "/api/journey/overview": reply(overviewWithSharedChat)
            case "/api/discovery/me":
                reply(#"{"ownerId":"person-a","value":{"canDiscover":false,"canChat":true,"chatEnabled":true}}"#)
            case "/api/discovery/connections":
                reply(#"""
                    {"ownerId":"person-a","value":{"items":[
                    {"id":"22222222-2222-4222-8222-222222222222","canChat":true,"directConversationId":"11111111-1111-4111-8111-111111111111","partner":{"publicName":"Sam"}},
                    {"id":"33333333-3333-4333-8333-333333333333","canChat":true,"partner":{"publicName":"Jules"}},
                    {"id":"44444444-4444-4444-8444-444444444444","canChat":false,"partner":{"publicName":"Unavailable"}}
                    ],"nextCursor":"44444444-4444-4444-8444-444444444444"}}
                    """#)
            default:
                throw LockedInError.unexpectedResponse
            }
        })
        let page = try await api.inbox(ownerID: "person-a", before: nil)
        #expect(page.threads.map(\.id) == [.shared(sharedID), .shared(requestID), .discovery(discoveryID)])
        #expect(page.threads.map(\.partnerName) == ["Sam", "Direct Morgan", "Jules"])
        #expect(page.threads.first?.source == .together)
        #expect(page.nextCursor == receiptID)
    }

    @Test func stillOpensDirectThreadsWhenDiscoveryCannotLoad() async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            if request.url?.path == "/api/journey/overview" { return reply(overviewWithSharedChat) }
            throw URLError(.notConnectedToInternet)
        })
        let page = try await api.inbox(ownerID: "person-a", before: nil)
        #expect(page.threads.map(\.id) == [.shared(sharedID), .shared(requestID)])
        #expect(page.isPartial)
    }

    @Test(arguments: [
        ("Sam", true, true, "Sam"),
        ("sam@example.test", true, true, "Your partner"),
        ("Sam", false, true, "Your partner"),
        ("Sam", true, false, nil),
    ] as [(String, Bool, Bool, String?)])
    func namesOnlyAnAuthorizedTogetherThread(name: String, lockedIn: Bool, canChat: Bool, expected: String?) async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            switch request.url?.path {
            case "/api/journey/overview":
                reply("""
                    {"user":{"id":"person-a","name":"Avery","email":"avery@example.test"},
                    "relationship":{"id":"7da74369-aa9e-4407-8ed6-a1f95486268a","partner":{"name":"\(name)","email":"sam@example.test"},"isMutuallyLockedIn":\(lockedIn)},
                    "messaging":{"enabled":true,"conversationId":"11111111-1111-4111-8111-111111111111"}}
                    """)
            case "/api/discovery/me":
                reply(#"{"ownerId":"person-a","value":{"canDiscover":false,"canChat":false,"chatEnabled":true}}"#)
            case "/api/messaging/conversations/11111111-1111-4111-8111-111111111111":
                reply(#"{"ownerId":"person-a","value":{"id":"11111111-1111-4111-8111-111111111111","canChat":\#(canChat),"partner":{"publicName":"Your partner"}}}"#)
            default:
                throw LockedInError.unexpectedResponse
            }
        })
        let page = try await api.inbox(ownerID: "person-a", before: nil)
        #expect(page.threads.map(\.partnerName) == (expected.map { [$0] } ?? []))
    }

    @MainActor @Test func pagingReplacesADiscoverRowReusedByADirectInvite() async throws {
        let reuse = ReuseFixture()
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            switch request.url?.path {
            case "/api/journey/overview":
                if await reuse.isReused { return reply(overviewWithSharedChat) }
                return reply(#"{"user":{"id":"person-a","name":"Avery","email":"avery@example.test"},"relationship":null}"#)
            case "/api/discovery/me":
                return reply(#"{"ownerId":"person-a","value":{"canDiscover":true,"canChat":true,"chatEnabled":true}}"#)
            case "/api/discovery/connections":
                if request.url?.query != nil { return reply(#"{"ownerId":"person-a","value":{"items":[],"nextCursor":null}}"#) }
                return reply(#"""
                    {"ownerId":"person-a","value":{"items":[{"id":"22222222-2222-4222-8222-222222222222","canChat":true,"partner":{"publicName":"Sam"}}],
                    "nextCursor":"44444444-4444-4444-8444-444444444444"}}
                    """#)
            default:
                throw LockedInError.unexpectedResponse
            }
        })
        let store = InboxStore(service: api, ownerID: "person-a")
        await store.refreshInbox()
        #expect(store.listing?.threads.map(\.id) == [.discovery(reusedID)])
        await reuse.reuse()
        await store.loadMoreThreads()
        #expect(store.listing?.threads.map(\.id) == [.shared(sharedID), .shared(requestID)])
    }

    @Test(arguments: [false, true])
    func usesTheExistingSendRouteAndOwnerHeader(discovery: Bool) async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            #expect(request.url?.path == (discovery
                ? "/api/discovery/connections/33333333-3333-4333-8333-333333333333/messages"
                : "/api/messaging/conversations/11111111-1111-4111-8111-111111111111/messages"))
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Origin") == "https://workspace.example.test")
            #expect(request.value(forHTTPHeaderField: discovery ? "X-Discovery-Owner" : "X-Messaging-Owner") == "person-a")
            #expect(request.value(forHTTPHeaderField: "X-Together-Owner") == nil)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            let body = try #require(request.httpBody)
            #expect(try JSONDecoder().decode([String: String].self, from: body) == [
                "text": "See you soon.", "requestId": "55555555-5555-4555-8555-555555555555",
            ])
            return reply(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444","sequence":"23","author":"self","text":"See you soon.","createdAt":"2026-12-04T18:00:00.000Z"}}"#)
        })
        let saved = try await api.sendMessage(" See you soon.\n", in: discovery ? .discovery(discoveryID) : .shared(sharedID),
                                              ownerID: "person-a", requestID: requestID)
        #expect(saved.id == receiptID)
        #expect(saved.author == .me)
    }

    @Test func rejectsForeignMessagesBeforeUsingThePayload() async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            #expect(request.url?.query == "before=22")
            #expect(request.httpMethod == "GET")
            return reply(#"{"ownerId":"other-person","value":{"items":[],"nextCursor":null}}"#)
        })
        await #expect(throws: LockedInError.accountChanged) {
            try await api.messages(in: .shared(sharedID), ownerID: "person-a", before: "22")
        }
    }

    @Test func refusesOverlongOrEmptyTextAndDoesNotTreatPartnerTextAsASendReceipt() async throws {
        #expect(MessageText.normalized(String(repeating: "🌱", count: 1_000))?.utf16.count == 2_000)
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            let body = try #require(request.httpBody)
            #expect(try JSONDecoder().decode([String: String].self, from: body)["text"] == "Hi")
            return reply(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444","sequence":"23","author":"partner","text":"Hi","createdAt":"2026-12-04T18:00:00Z"}}"#)
        })
        for draft in ["  ", "Hi\u{0}", String(repeating: "🌱", count: 1_001)] {
            await #expect(throws: LockedInError.invalidMessage) {
                try await api.sendMessage(draft, in: .shared(sharedID), ownerID: "person-a", requestID: requestID)
            }
        }
        await #expect(throws: LockedInError.unexpectedResponse) {
            try await api.sendMessage("Hi", in: .shared(sharedID), ownerID: "person-a", requestID: requestID)
        }
    }

    @Test func trimsAPastedBOMTheSameWayAsTheWebServer() async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            #expect(body["text"] == "Hi")
            return reply(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444","sequence":"23","author":"self","text":"Hi","createdAt":"2026-12-04T18:00:00Z"}}"#)
        })
        let saved = try await api.sendMessage("\u{FEFF}Hi\u{2029}", in: .shared(sharedID), ownerID: "person-a", requestID: requestID)
        #expect(saved.text == "Hi")
        #expect(MessageText.normalized("\u{0085}Hi\u{200B}") == "\u{0085}Hi\u{200B}")
    }

    @Test(arguments: [false, true])
    func usesExistingSafetyRoutesWithoutSendingTheTranscript(discovery: Bool) async throws {
        let api = try LockedInAPI(origin: inboxOrigin, send: { request in
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: discovery ? "X-Discovery-Owner" : "X-Messaging-Owner") == "person-a")
            let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            let expectedBlock = discovery ? "/api/discovery/blocks" : "/api/messaging/conversations/11111111-1111-4111-8111-111111111111/block"
            if request.url?.path == expectedBlock {
                #expect(body == (discovery ? ["connectionId": "33333333-3333-4333-8333-333333333333"] : [:]))
                return reply(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444"}}"#)
            }
            #expect(request.url?.path == (discovery ? "/api/discovery/reports" : "/api/messaging/conversations/11111111-1111-4111-8111-111111111111/reports"))
            let evidence = discovery ? ["sourceType": "MESSAGE", "sourceId": "44444444-4444-4444-8444-444444444444"]
                                     : ["messageId": "44444444-4444-4444-8444-444444444444"]
            #expect(body == evidence.merging(["reason": "SPAM", "detail": "Repeated ads", "requestId": "55555555-5555-4555-8555-555555555555"]) { _, new in new })
            return reply(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444","received":true}}"#)
        })
        let thread: ChatKey = discovery ? .discovery(discoveryID) : .shared(sharedID)
        try await api.report(receiptID, in: thread, ownerID: "person-a", reason: .spam, detail: "Repeated ads", requestID: requestID)
        try await api.block(thread, ownerID: "person-a")
    }
}

private actor ReuseFixture {
    private(set) var isReused = false
    func reuse() { isReused = true }
}

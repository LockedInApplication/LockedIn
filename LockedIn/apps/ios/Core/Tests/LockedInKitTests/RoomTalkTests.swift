import Foundation
import Testing
@testable import LockedInKit

private let roomPair = UUID(uuidString: "d1146de0-8076-409e-b34d-04b7f8b340e9")!
private let roomTopic = UUID(uuidString: "d2146de0-8076-409e-b34d-04b7f8b340e9")!
private let roomReply = UUID(uuidString: "d3146de0-8076-409e-b34d-04b7f8b340e9")!
private let roomOrigin = URL(string: "https://room.example.test")!
private let roomBase = "/api/journey/relationships/\(roomPair.uuidString.lowercased())/room-to-talk"

@Suite struct RoomTalkTests {
    @Test func readsAndWritesTheExistingPrivateRoutes() async throws {
        let wire = RoomWire()
        let api = try makeRoomAPI(wire)
        let library = try await api.readRoom(in: roomPair, ownerID: "avery")
        #expect(library.shelves.map(\.id) == [.dateIdeas, .unsorted])
        #expect(library.topics.first?.phase == .talkNext)
        let earlier = try await api.readRoomThread(roomTopic, before: roomReply, in: roomPair, ownerID: "avery")
        #expect(earlier.messages.isEmpty)
        _ = try await api.writeRoom(.transition(roomTopic, .discuss(nil)), in: roomPair, ownerID: "avery")
        _ = try await api.writeRoom(.message(roomTopic, id: roomReply, kind: .reply, body: "Let’s try it.", replyTo: nil),
                                    in: roomPair, ownerID: "avery")
        let requests = await wire.requests
        #expect(requests.map(\.url?.path) == [roomBase, "\(roomBase)/topics/\(roomTopic.uuidString.lowercased())/messages",
                "\(roomBase)/topics/\(roomTopic.uuidString.lowercased())/state", "\(roomBase)/topics/\(roomTopic.uuidString.lowercased())/messages"])
        #expect(requests[1].url?.query == "before=\(roomReply.uuidString.lowercased())")
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Cache-Control") == "no-store" })
        for request in requests.suffix(2) {
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "X-Together-Owner") == "avery")
            #expect(request.value(forHTTPHeaderField: "Origin") == roomOrigin.absoluteString)
        }
        let discuss = try requestBody(requests[2])
        let reply = try requestBody(requests[3])
        #expect(discuss["action"] as? String == "discuss" && discuss["takeaway"] is NSNull)
        #expect(reply["replyToId"] is NSNull && reply["kind"] as? String == "REPLY")
        #expect(reply["id"] as? String == roomReply.uuidString.lowercased())
    }

    @MainActor @Test func signInDoesNotPrefetchTheRoomAndCoverDropsAnOutstandingRead() async throws {
        let wire = RoomWire(holdRoom: true)
        let store = try await signInForRoom(wire)
        let room = try #require(store.roomTalk)
        let scope = try #require(room.accessID(in: roomPair))
        #expect(await wire.requests.isEmpty)
        let reading = Task { await room.load(in: roomPair, accessID: scope) }
        await wire.waitForRoom()
        store.hidePrivateTogetherContent()
        await wire.releaseRoom()
        await reading.value
        #expect(room.library == nil)
        #expect(room.accessID(in: roomPair) == nil)
        #expect(await room.apply(.transition(roomTopic, .discuss(nil)), in: roomPair, accessID: scope) == nil)
        #expect(await wire.requests.count == 1)
    }

    @MainActor @Test(arguments: [true, false])
    func aStaleTopicDoesNotSignOutButAnAccountGuardDoes(stale: Bool) async throws {
        let wire = RoomWire(writeFailure: stale ? "This topic has changed. Check its latest status and try again." :
                                "Your account changed. Reload before saving.")
        let store = try await signInForRoom(wire)
        let room = try #require(store.roomTalk)
        let scope = try #require(room.accessID(in: roomPair))
        await room.load(in: roomPair, accessID: scope)
        #expect(await room.apply(.transition(roomTopic, .discuss(nil)), in: roomPair, accessID: scope) == nil)
        if stale {
            #expect(store.overview?.user.id == "avery")
            #expect(room.writeIssue == .roomChanged)
            #expect(await wire.requests.count == 3)
        } else {
            #expect(store.overview == nil)
            #expect(room.library == nil)
        }
    }

    @MainActor @Test func sampleTopicKeepsTheHistoryAfterAnExplicitDiscussion() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let room = try #require(store.roomTalk)
        let scope = try #require(room.accessID(in: pair))
        await room.load(in: pair, accessID: scope)
        let incoming = try #require(room.library?.topics.first(where: { $0.suggestedBy == .partner }))
        #expect(await room.apply(.transition(incoming.id, .withdraw), in: pair, accessID: scope) == nil)
        #expect(await room.apply(.transition(incoming.id, .start), in: pair, accessID: scope) != nil)
        await room.loadThread(incoming.id, in: pair, accessID: scope)
        let send = RoomEdit.message(incoming.id, id: roomReply, kind: .question, body: "Where would we go first?", replyTo: nil)
        #expect(await room.apply(send, in: pair, accessID: scope) != nil)
        // The same stable ID used after a lost response must not duplicate a post.
        #expect(await room.apply(send, in: pair, accessID: scope) != nil)
        #expect(room.messages.filter { $0.id == roomReply }.count == 1)
        #expect(await room.apply(.transition(incoming.id, .discuss("Start close to home.")), in: pair, accessID: scope) != nil)
        #expect(room.library?.topics.first { $0.id == incoming.id }?.takeaway == "Start close to home.")
        #expect(room.messages.contains { $0.id == roomReply })
        #expect(await room.apply(.message(incoming.id, id: UUID(), kind: .reply, body: "Late reply", replyTo: nil),
                                 in: pair, accessID: scope) == nil)
        room.closeRoom()
        #expect(room.library == nil && room.messages.isEmpty)
    }

    @MainActor @Test func deletingASampleShelfMovesTopicsRatherThanDeletingThem() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let room = try #require(store.roomTalk)
        let scope = try #require(room.accessID(in: pair))
        await room.load(in: pair, accessID: scope)
        let shelf = RoomShelfID.custom(UUID())
        let id = UUID()
        #expect(await room.apply(.addShelf(shelf, "Little adventures"), in: pair, accessID: scope) != nil)
        #expect(await room.apply(.addTopic(id, "Where should we go?", shelf), in: pair, accessID: scope) != nil)
        #expect(await room.apply(.deleteShelf(shelf), in: pair, accessID: scope) != nil)
        #expect(room.library?.topics.first { $0.id == id }?.shelf == .unsorted)
        #expect(room.library?.shelves.contains { $0.id == shelf } == false)
    }

    @MainActor @Test func earlierRepliesMergeWithoutDuplicatesAndAreClearedWhenTheRoomCloses() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let room = try #require(store.roomTalk)
        let scope = try #require(room.accessID(in: pair))
        await room.load(in: pair, accessID: scope)
        let open = try #require(room.library?.topics.first(where: { $0.phase == .talkNext }))
        await room.loadThread(open.id, in: pair, accessID: scope)
        var identifiers = room.messages.map(\.id)
        for index in 0..<52 {
            let id = UUID()
            identifiers.append(id)
            let reply = RoomEdit.message(open.id, id: id, kind: .reply, body: "Sample reply \(index)", replyTo: nil)
            #expect(await room.apply(reply, in: pair, accessID: scope) != nil)
        }
        room.closeThread()
        await room.loadThread(open.id, in: pair, accessID: scope)
        #expect(room.messages.count == 50 && room.before != nil)
        await room.loadThread(open.id, earlier: true, in: pair, accessID: scope)
        #expect(room.messages.count == 53)
        #expect(Set(room.messages.map(\.id)) == Set(identifiers))
        #expect(room.before == nil)
        room.closeRoom()
        #expect(room.threadID == nil && room.messages.isEmpty)
    }
}

private func requestBody(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func makeRoomAPI(_ wire: RoomWire) throws -> LockedInAPI {
    try LockedInAPI(origin: roomOrigin) { try await wire.send($0) }
}

@MainActor private func signInForRoom(_ wire: RoomWire) async throws -> LockedInStore {
    let api = try makeRoomAPI(wire)
    let store = LockedInStore { api }
    await store.signIn(email: "avery@example.test", password: "fixture")
    return store
}

private actor RoomWire {
    private let writeFailure: String?
    private let holdRoom: Bool
    private var waiting: CheckedContinuation<Void, Never>?
    private var held: CheckedContinuation<Void, Never>?
    private(set) var requests: [URLRequest] = []

    init(holdRoom: Bool = false, writeFailure: String? = nil) {
        self.holdRoom = holdRoom
        self.writeFailure = writeFailure
    }

    func waitForRoom() async { if held == nil { await withCheckedContinuation { waiting = $0 } } }
    func releaseRoom() { held?.resume(); held = nil }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let path = try #require(request.url?.path)
        switch path {
        case "/api/auth/sign-in/email":
            return response(#"{"user":{"id":"avery","emailVerified":true}}"#)
        case "/api/journey/overview":
            return response("""
                {"user":{"id":"avery","email":"avery@example.test","name":"Avery"},
                "relationship":{"id":"\(roomPair)","isMutuallyLockedIn":true,"partner":{"name":"Sam"}}}
                """)
        case "/api/journey/relationships/\(roomPair.uuidString.lowercased())/home-notes":
            return response(#"{"yours":null,"partner":null}"#)
        default:
            requests.append(request)
            if let writeFailure, request.httpMethod == "POST" {
                return response("{\"error\":\"\(writeFailure)\"}", 409)
            }
            if path == roomBase {
                if holdRoom {
                    await withCheckedContinuation { continuation in
                        held = continuation
                        waiting?.resume()
                        waiting = nil
                    }
                }
                return response("""
                    {"shelves":[{"id":"date-ideas","name":"Date ideas"},{"id":"unsorted","name":"Unsorted"}],"topics":[\(topic("TALK_NEXT"))]}
                    """)
            }
            if path.hasSuffix("/state") { return response(topic("DISCUSSED")) }
            if path.hasSuffix("/messages"), request.httpMethod == "POST" {
                return response("""
                    {"id":"\(roomReply)","kind":"REPLY","body":"Let’s try it.","yours":true,"createdAt":"2026-12-04T12:00:00.000Z","replyTo":null}
                    """, 201)
            }
            if path.hasSuffix("/messages") { return response(#"{"messages":[],"before":null}"#) }
            throw LockedInError.unexpectedResponse
        }
    }

    private func topic(_ phase: String) -> String {
        """
        {"id":"\(roomTopic)","shelf":"date-ideas","question":"What should we try next?","phase":"\(phase)","yours":true,
        "updatedAt":"2026-12-04T12:00:00.000Z","suggestedBy":null,"inPersonBy":null,"takeaway":null,"messageCount":0}
        """
    }

    private func response(_ json: String, _ status: Int = 200) -> (Data, Int) { (Data(json.utf8), status) }
}

import Foundation
import Testing
@testable import LockedInKit

private let recapSpace = UUID(uuidString: "a1146de0-8076-409e-b34d-04b7f8b340e9")!
private let recapPlan = UUID(uuidString: "ab22ad22-df52-4ce5-9923-85e4cac2a045")!
private let recapPhoto = UUID(uuidString: "fccdc6fa-53e0-4a5b-bc5e-3e0ff3744e18")!
private let recapPath = "/api/journey/relationships/a1146de0-8076-409e-b34d-04b7f8b340e9/our-week"
private let thumbnailPath = "/api/journey/relationships/a1146de0-8076-409e-b34d-04b7f8b340e9/memories/fccdc6fa-53e0-4a5b-bc5e-3e0ff3744e18/thumbnail"

@Suite struct OurWeekTests {
    @Test func theRecapUsesTheExistingPrivateReadAndRetainsOriginalRecordIDs() async throws {
        let wire = RecapTransport()
        let api = try recapAPI(wire)
        let recap = try await api.fetchOurWeek(relationshipID: recapSpace, ownerID: "person-a")
        #expect(recap.startsOn == (try instant("2026-11-16T00:00:00Z")))
        #expect(recap.endsOn == (try instant("2026-11-22T00:00:00Z")))
        #expect(recap.plans.map(\.id) == [recapPlan])
        #expect(recap.plans.first?.completedAt == (try instant("2026-11-22T23:59:59.999Z")))
        #expect(recap.memories.map(\.id) == [recapPhoto])
        #expect(recap.memories.first?.envelopeTitle == "Museum day")
        #expect(recap.topic?.title == "Weekend ideas")
        let attempts = await wire.requests
        let read = try #require(attempts.first)
        #expect(attempts.count == 1)
        #expect(read.url?.path == recapPath)
        #expect(read.httpMethod == "GET" && read.httpBody == nil)
        #expect(read.value(forHTTPHeaderField: "X-Together-Owner") == "person-a")
        #expect(read.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(read.value(forHTTPHeaderField: "Cache-Control") == "no-store")
    }

    @Test func anEmptyWeekIsDifferentFromAFailedRead() async throws {
        let wire = RecapTransport()
        await wire.replyWithEmptyWeek()
        let recap = try await recapAPI(wire).fetchOurWeek(relationshipID: recapSpace, ownerID: "person-a")
        #expect(recap.isEmpty)
        #expect(recap.startsOn == (try instant("2026-11-16T00:00:00Z")))
    }

    @Test func aHighlightOutsideTheRecapIntervalIsRejected() async throws {
        let wire = RecapTransport()
        await wire.placeHighlightAfterWeek()
        let api = try recapAPI(wire)
        await #expect(throws: LockedInError.unexpectedResponse) {
            try await api.fetchOurWeek(relationshipID: recapSpace, ownerID: "person-a")
        }
    }

    @Test func theSampleWeekRollsOverAtMondayMidnightUTC() throws {
        let sunday = try instant("2026-11-22T23:59:59Z")
        let monday = try instant("2026-11-23T00:00:00Z")
        let before = OurWeekPeriod.lastCompleted(at: sunday)
        let after = OurWeekPeriod.lastCompleted(at: monday)
        #expect(before.start == (try instant("2026-11-09T00:00:00Z")))
        #expect(before.end == (try instant("2026-11-15T00:00:00Z")))
        #expect(after.start == (try instant("2026-11-16T00:00:00Z")))
        #expect(after.end == (try instant("2026-11-22T00:00:00Z")))
    }

    @MainActor @Test func signingInDoesNotFetchAnOptionalRecap() async throws {
        let wire = RecapTransport()
        let store = try await signInForRecap(wire)
        let recap = try #require(store.ourWeek)
        #expect(recap.accessID(in: recapSpace) != nil)
        #expect(recap.value == nil)
        #expect(await wire.requests.allSatisfy { $0.url?.path != recapPath })
    }

    @MainActor @Test func aLateRecapDoesNotReopenPrivateContentAfterTheAppIsCovered() async throws {
        let wire = RecapTransport()
        let store = try await signInForRecap(wire)
        let recap = try #require(store.ourWeek)
        let scope = try #require(recap.accessID(in: recapSpace))
        await wire.holdNextRecap()
        let opening = Task { await recap.load(in: recapSpace, accessID: scope) }
        await wire.waitForHeldReply()
        store.hidePrivateTogetherContent()
        await wire.releaseReply()
        await opening.value
        #expect(recap.value == nil)
        #expect(recap.accessID(in: recapSpace) == nil)
        #expect(!recap.isLoading)
    }

    @MainActor @Test func aDeniedRecapClearsTheSnapshotAndBlocksFurtherReadsWithTheOldScope() async throws {
        let wire = RecapTransport()
        let store = try await signInForRecap(wire)
        let recap = try #require(store.ourWeek)
        let scope = try #require(recap.accessID(in: recapSpace))
        await recap.load(in: recapSpace, accessID: scope)
        #expect(recap.value?.plans.first?.id == recapPlan)
        await wire.failRecap(with: 404)
        await recap.load(in: recapSpace, accessID: scope)
        #expect(recap.value == nil)
        #expect(recap.issue == .spaceUnavailable)
        #expect(recap.accessID(in: recapSpace) == nil)
        await recap.load(in: recapSpace, accessID: scope)
        #expect(await wire.requests.filter { $0.url?.path == recapPath }.count == 2)
    }

    @MainActor @Test func aChangedOwnerClearsTheSignedInRecap() async throws {
        let wire = RecapTransport()
        let store = try await signInForRecap(wire)
        let recap = try #require(store.ourWeek)
        let scope = try #require(recap.accessID(in: recapSpace))
        await wire.failRecap(with: 409)
        await recap.load(in: recapSpace, accessID: scope)
        #expect(store.overview == nil)
        #expect(store.error == .accountChanged)
        #expect(recap.value == nil)
    }

    @MainActor @Test func recapPhotosUseOnlyTheExistingPrivateThumbnailRoute() async throws {
        let wire = RecapTransport()
        let store = try await signInForRecap(wire)
        let recap = try #require(store.ourWeek)
        let scope = try #require(recap.accessID(in: recapSpace))
        await recap.load(in: recapSpace, accessID: scope)
        await #expect(throws: LockedInError.spaceUnavailable) {
            try await recap.readThumbnail(recapPlan, in: recapSpace, accessID: scope)
        }
        _ = try await recap.readThumbnail(recapPhoto, in: recapSpace, accessID: scope)
        let reads = await wire.requests.filter { $0.url?.path.contains("/memories") == true }
        #expect(reads.map(\.url?.path) == [thumbnailPath])
        #expect(reads.first?.value(forHTTPHeaderField: "Accept") == "image/jpeg")
        #expect(reads.first?.value(forHTTPHeaderField: "Cache-Control") == "no-store")
    }

    @MainActor @Test func theOfflineRecapLinksToTheSamplePlansAndPhotos() async throws {
        let store = LockedInStore {
            Issue.record("The sample recap must never construct an online service.")
            throw LockedInError.invalidOrigin
        }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let shelf = try #require(store.memories)
        let recap = try #require(store.ourWeek)
        let scope = try #require(recap.accessID(in: pair))
        await recap.load(in: pair, accessID: scope)
        let value = try #require(recap.value)
        let plan = try #require(value.plans.first)
        let photo = try #require(value.memories.first)
        await shelf.load(in: pair)
        #expect(store.plans?.first { $0.id == plan.id }?.status == .done)
        #expect(shelf.photos?.first { $0.id == photo.id }?.title == photo.title)
        #expect(value.topic != nil)
    }
}

private func instant(_ timestamp: String) throws -> Date {
    try Date.ISO8601FormatStyle(includingFractionalSeconds: timestamp.contains(".")).parse(timestamp)
}

private func recapAPI(_ wire: RecapTransport) throws -> LockedInAPI {
    try LockedInAPI(origin: URL(string: "https://recap.example.test")!) { try await wire.send($0) }
}

@MainActor private func signInForRecap(_ wire: RecapTransport) async throws -> LockedInStore {
    let store = LockedInStore { try recapAPI(wire) }
    await store.signIn(email: "person-a@example.test", password: "fixture")
    _ = try #require(store.overview?.relationship?.id)
    return store
}

private actor RecapTransport {
    private(set) var requests: [URLRequest] = []
    private var resultCode = 200
    private var empty = false
    private var lateHighlight = false
    private var hold = false
    private var pending: CheckedContinuation<Void, Never>?
    private var didHold: CheckedContinuation<Void, Never>?

    func replyWithEmptyWeek() { empty = true }
    func placeHighlightAfterWeek() { lateHighlight = true }
    func failRecap(with status: Int) { resultCode = status }
    func holdNextRecap() { hold = true }

    func waitForHeldReply() async {
        if pending == nil { await withCheckedContinuation { didHold = $0 } }
    }

    func releaseReply() { pending?.resume(); pending = nil }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        switch request.url?.path {
        case "/api/auth/sign-in/email":
            return (Data(#"{"user":{"id":"person-a","emailVerified":true}}"#.utf8), 200)
        case "/api/journey/overview":
            return (Data("""
                {"user":{"id":"person-a","email":"person-a@example.test"},
                 "relationship":{"id":"\(recapSpace)","isMutuallyLockedIn":true,"partner":{"name":"Sam"}},"simplePlans":[]}
                """.utf8), 200)
        case "/api/journey/relationships/a1146de0-8076-409e-b34d-04b7f8b340e9/home-notes":
            return (Data(#"{"yours":null,"partner":null}"#.utf8), 200)
        case recapPath:
            let (isEmpty, status, nextWeek) = (empty, resultCode, lateHighlight)
            if hold {
                hold = false
                await withCheckedContinuation { continuation in
                    pending = continuation
                    didHold?.resume()
                    didHold = nil
                }
            }
            if status != 200 { return (Data("{}".utf8), status) }
            if isEmpty {
                return (Data(#"{"startsOn":"2026-11-16","endsOn":"2026-11-22","plans":[],"memories":[],"topic":null}"#.utf8), 200)
            }
            return (Data("""
                {"startsOn":"2026-11-16","endsOn":"2026-11-22",
                 "plans":[{"id":"\(recapPlan)","title":"Go to the museum",
                           "completedAt":"\(nextWeek ? "2026-11-23T00:00:00.000Z" : "2026-11-22T23:59:59.999Z")"}],
                 "memories":[{"id":"\(recapPhoto)","title":"The light room",
                              "sharedAt":"2026-11-16T00:00:00.000Z","envelopeTitle":"Museum day"}],
                 "topic":{"title":"Weekend ideas","discussedAt":"2026-11-19T09:00:00.000Z"}}
                """.utf8), 200)
        case thumbnailPath:
            return (Data([0xff, 0xd8, 0xff, 0xdb]), 200)
        default: return (Data("{}".utf8), 500)
        }
    }
}

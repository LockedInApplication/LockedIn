import Foundation
import Testing
@testable import LockedInKit

private let browseOrigin = URL(string: "https://discovery.example.test")!
private let rileyID = UUID(uuidString: "f2102963-b9e3-46ad-8087-5b46c0fe1c29")!
private let julesID = UUID(uuidString: "f3102963-b9e3-46ad-8087-5b46c0fe1c29")!
private let browsePhotoID = UUID(uuidString: "f4102963-b9e3-46ad-8087-5b46c0fe1c29")!
private let referenceTime = Date(timeIntervalSince1970: 1_800_000_000)

private extension UUID {
    var wireValue: String { uuidString.lowercased() }
}

@Suite struct DiscoveryBrowseTests {
    @MainActor @Test func previewPhotoRequiresTheVisibleProfileAndClearsWithThePage() async throws {
        let wire = BrowseWire()
        let store = try makeBrowse(wire)
        #expect(await store.previewPhoto(browsePhotoID, in: rileyID) == nil)
        await store.load()
        #expect(await store.previewPhoto(browsePhotoID, in: julesID) == nil)
        #expect(await store.previewPhoto(browsePhotoID, in: rileyID)?.starts(with: [0xff, 0xd8, 0xff]) == true)
        store.hidePrivateContent()
        #expect(await store.previewPhoto(browsePhotoID, in: rileyID) == nil)
    }
    @MainActor @Test func unavailableStatesDoNotReadAnyCandidates() async throws {
        let cases: [(BrowseWire.Gate, DiscoveryBrowseGate)] = [
            (.locked, .lockedIn), (.unpublished, .unpublished), (.paused, .paused),
            (.matching, .matching), (.expired, .location), (.unavailable, .unavailable),
            (.missingCity, .profileCity)
        ]
        for (mode, gate) in cases {
            let wire = BrowseWire(gate: mode)
            let store = try makeBrowse(wire)
            await store.load()
            #expect(store.gate == gate)
            #expect(store.page == nil)
            let reads = await wire.paths
            #expect(reads == (mode == .locked || mode == .unavailable
                ? ["/api/discovery/me"] : ["/api/discovery/me", "/api/discovery/profile"]))
        }
    }

    @MainActor @Test func confirmedAreaUsesOnlyItsPolicyAndExpiresWithoutAnotherRequest() async throws {
        let world = BrowseWire(location: .worldwide)
        let globe = try makeBrowse(world)
        await globe.load()
        #expect(globe.search == .nearby)
        #expect(await world.searchQueries == [["mode": "nearby"]])
        #expect(await !world.paths.contains("/api/discovery/distance-preferences"))

        var clock = referenceTime
        let metro = BrowseWire(location: .metro)
        let store = try makeBrowse(metro, now: { clock })
        await store.load()
        #expect(store.search == .city("confirmed-city"))
        #expect(await metro.searchQueries == [["areaId": "confirmed-city"]])
        await store.load(city: "home-city")
        #expect(await metro.searchQueries.count == 1)
        let expiration = try #require(store.expiresAt)
        clock = expiration
        store.expire(expiration)
        #expect(store.gate == .location)
        #expect(store.page == nil && store.candidate == nil)
        await store.nextPage()
        #expect(await metro.searchQueries.count == 1)
    }

    @MainActor @Test func aSavedDistanceRangeNeverFallsBackToCityAndCityQueriesAreEncoded() async throws {
        let distance = BrowseWire(savedDistance: true)
        let ranged = try makeBrowse(distance)
        await ranged.load()
        #expect(ranged.search == .distance)
        #expect(ranged.distance?.preference?.maxDistanceMiles == 25)
        #expect(await distance.searchQueries == [["mode": "distance"]])
        await ranged.load(city: "home-city")
        #expect(await distance.searchQueries.count == 1)

        let city = BrowseWire()
        let store = try makeBrowse(city)
        await store.load()
        #expect(store.search == .city("home-city"))
        await store.load(city: "river+side&park")
        #expect(store.search == .city("river+side&park"))
        let searches = await city.searchQueries
        #expect(searches == [["areaId": "home-city"], ["areaId": "river+side&park"]])
        #expect(await city.searchURL?.absoluteString.contains("river%2Bside%26park") == true)
    }

    @MainActor @Test func paginationAcceptsAnEmptyContinuationAndRefreshStartsOverOnAStaleCursor() async throws {
        let wire = BrowseWire(emptyFirst: true)
        let store = try makeBrowse(wire)
        await store.load()
        #expect(store.page?.items.isEmpty == true)
        #expect(store.page?.nextCursor == "next_1")
        await store.nextPage()
        #expect(store.page?.items.map(\.id) == [julesID])
        #expect(store.hasPreviousPage)
        await store.previousPage()
        #expect(store.page?.items.isEmpty == true)
        await wire.rejectContinuation()
        await store.nextPage()
        #expect(store.page == nil && store.issue == .discoveryBrowseChanged)
        await store.load()
        #expect(store.issue == nil && !store.hasPreviousPage)
        #expect(await wire.searchQueries.map { $0["before"] } == [nil, "next_1", nil, "next_1", nil])
    }

    @MainActor @Test func detailIsFetchedAgainAndARevokedProfileIsRemoved() async throws {
        let wire = BrowseWire()
        let store = try makeBrowse(wire)
        await store.load()
        #expect(store.page?.items.first?.fields.bio == "The list snapshot")
        await store.openCandidate(rileyID)
        #expect(store.candidate?.fields.bio == "The latest published introduction")
        #expect(store.candidate?.photoPrompt(for: .init(id: browsePhotoID, width: 640, height: 400)) == "My happy place")
        let photo = await store.photo(browsePhotoID, in: rileyID)
        #expect(photo?.starts(with: [0xff, 0xd8, 0xff]) == true)
        #expect(await store.photo(UUID(), in: rileyID) == nil)
        #expect(await store.photo(browsePhotoID, in: julesID) == nil)
        let media = await wire.requests.filter { $0.url?.path.hasSuffix("/media") == true }
        #expect(media.count == 1)
        #expect(media.first?.url?.host == browseOrigin.host)
        #expect(media.first?.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        await wire.revokeProfile()
        await store.openCandidate(rileyID)
        #expect(store.candidate == nil)
        #expect(store.detailIssue == .discoveryCandidateUnavailable)
        #expect(store.page?.items.map(\.id) == [julesID])
    }

    @MainActor @Test func newlyPausedAccountClearsResultsBeforeLoadingDetail() async throws {
        let wire = BrowseWire()
        let store = try makeBrowse(wire)
        await store.load()
        await wire.pause()
        await store.openCandidate(rileyID)
        #expect(store.gate == .paused)
        #expect(store.page == nil && store.candidate == nil)
        #expect(await !wire.paths.contains("/api/discovery/profiles/\(rileyID.wireValue)"))
    }

    @MainActor @Test func coveringTheAppDropsAnInFlightDetail() async throws {
        let wire = BrowseWire()
        let store = try makeBrowse(wire)
        await store.load()
        await wire.pauseDetailRead()
        let opening = Task { await store.openCandidate(rileyID) }
        await wire.waitForDetailRead()
        store.hidePrivateContent()
        await wire.finishDetailRead()
        await opening.value
        #expect(store.page == nil && store.candidate == nil && !store.isOpening)
    }

    @MainActor @Test func reportingAndBlockingOnlyTouchTheSelectedCandidate() async throws {
        let wire = BrowseWire()
        var blocked = false
        let store = try makeBrowse(wire, onBlocked: { blocked = true })
        await store.load()
        await store.openCandidate(rileyID)
        #expect(await wire.writes.isEmpty)
        let requestID = UUID()
        #expect(await !store.report(.photo(UUID()), in: rileyID, reason: .other, detail: "", requestID: UUID()))
        #expect(await store.report(.photo(browsePhotoID), in: rileyID, reason: .other, detail: " Context ", requestID: requestID))
        #expect(await !store.report(.photo(browsePhotoID), in: rileyID, reason: .other, detail: "Context", requestID: requestID))
        #expect(store.safetyNotice == "Report received for moderator review." && !blocked)
        #expect(await !store.block(julesID))
        #expect(await store.block(rileyID))
        #expect(blocked && store.candidate == nil && store.safetyNotice == nil)
        #expect(store.page?.items.map(\.id) == [julesID])
        await store.load() // The upstream fixture still returns Riley.
        #expect(store.page?.items.map(\.id) == [julesID])
        let writes = await wire.writes
        #expect(writes.compactMap { $0.url?.path } == ["/api/discovery/reports", "/api/discovery/blocks"])
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "X-Discovery-Owner") == "viewer" })
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "Origin") == browseOrigin.absoluteString })
        let report = try object(writes[0])
        #expect(report["sourceType"] == "PHOTO" && report["sourceId"] == browsePhotoID.wireValue)
        #expect(report["requestId"] == requestID.wireValue && report["detail"] == "Context")
        #expect(report["blockAlso"] == nil)
        #expect(try object(writes[1]) == ["profileId": rileyID.wireValue])
    }

    @MainActor @Test func switchingAccountsNeverInstallsAnotherPersonsResults() async throws {
        let wire = BrowseWire()
        var failure: LockedInError?
        let store = try makeBrowse(wire, onSessionFailure: { failure = $0 })
        await store.load()
        await wire.changeAccount()
        await store.nextPage()
        #expect(failure == .accountChanged)
        #expect(store.page == nil && store.candidate == nil && store.access == nil)
    }
}

@MainActor private func makeBrowse(_ wire: BrowseWire, now: @escaping @MainActor () -> Date = { referenceTime },
                                  onBlocked: @escaping @MainActor () -> Void = {},
                                  onSessionFailure: @escaping @MainActor (LockedInError) async -> Void = { _ in }) throws -> DiscoveryBrowseStore {
    let api = try LockedInAPI(origin: browseOrigin) { try await wire.load($0) }
    return .init(service: api, ownerID: "viewer", now: now, onBlocked: onBlocked, onSessionFailure: onSessionFailure)
}

private func object(_ request: URLRequest) throws -> [String: String] {
    let bytes = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: bytes) as? [String: String])
}

private actor BrowseWire {
    enum Gate { case open, locked, unpublished, paused, matching, expired, unavailable, missingCity }
    enum Location { case legacy, worldwide, metro }
    private var gate: Gate
    private let location: Location
    private let savedDistance: Bool
    private let emptyFirst: Bool
    private var revoked = false
    private var noContinuation = false
    private var owner = "viewer"
    private var detailPaused = false
    private var detailRead: CheckedContinuation<Void, Never>?
    private var detailStarted: CheckedContinuation<Void, Never>?
    private(set) var requests: [URLRequest] = []
    var paths: [String] { requests.compactMap { $0.url?.path } }
    var writes: [URLRequest] { requests.filter { $0.httpMethod == "POST" } }
    var searchURL: URL? { requests.last { $0.url?.path == "/api/discovery/candidates" }?.url }
    var searchQueries: [[String: String]] {
        requests.filter { $0.url?.path == "/api/discovery/candidates" }.map {
            let parts = $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            return Dictionary(uniqueKeysWithValues: (parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        }
    }

    init(gate: Gate = .open, location: Location = .legacy, savedDistance: Bool = false, emptyFirst: Bool = false) {
        self.gate = gate
        self.location = location
        self.savedDistance = savedDistance
        self.emptyFirst = emptyFirst
    }

    func pause() { gate = .paused }
    func revokeProfile() { revoked = true }
    func rejectContinuation() { noContinuation = true }
    func changeAccount() { owner = "another-viewer" }
    func pauseDetailRead() { detailPaused = true }
    func waitForDetailRead() async {
        if detailRead != nil { return }
        await withCheckedContinuation { detailStarted = $0 }
    }
    func finishDetailRead() { detailRead?.resume(); detailRead = nil }

    func load(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        let path = try #require(request.url?.path)
        switch path {
        case "/api/discovery/me":
            let open = gate != .locked && gate != .unavailable
            var me: [String: Any] = ["canDiscover": open, "canManageProfile": gate != .unavailable,
              "discoveryLockedIn": gate == .locked, "areas": [
                ["id": "home-city", "label": "Home City"], ["id": "river+side&park", "label": "Riverside"],
                ["id": "confirmed-city", "label": "Confirmed City"]]]
            if gate == .matching { me["matching"] = ["required": true, "complete": false] }
            if location != .legacy || gate == .expired {
                let expiry = gate == .expired ? referenceTime : referenceTime.addingTimeInterval(600)
                me["location"] = ["required": true, "mode": location == .worldwide ? "worldwide" : "metro",
                                  "areaId": location == .worldwide ? NSNull() as Any : "confirmed-city",
                                  "expiresAt": ISO8601DateFormatter().string(from: expiry)]
            }
            return try reply(me)
        case "/api/discovery/profile":
            let published = card(julesID, bio: "", area: gate == .missingCity ? "some-old-city" : "home-city")
            return try reply(["draft": NSNull(), "published": gate == .unpublished ? NSNull() as Any : published,
                              "revision": 1, "publicationVersion": 1, "paused": gate == .paused,
                              "adultAttested": true, "suspended": false])
        case "/api/discovery/distance-preferences":
            let preference: Any = savedDistance ? ["maxDistanceMiles": 25, "areaLabel": "Approximate area"] : NSNull()
            return try reply(["configured": true, "preference": preference])
        case "/api/discovery/candidates":
            let continued = request.url?.query?.contains("before=next_1") == true
            if continued && noContinuation { return (Data(#"{"error":"Please check your discovery search."}"#.utf8), 400) }
            var riley = card(rileyID, bio: "The list snapshot")
            riley["photos"] = [["id": browsePhotoID.wireValue, "width": 640, "height": 400]]
            let results = continued ? [card(julesID, bio: "")] :
                emptyFirst ? [] : [riley, card(julesID, bio: "")]
            return try reply(["items": results, "nextCursor": continued ? NSNull() as Any : "next_1"])
        case "/api/discovery/profiles/\(rileyID.wireValue)":
            if revoked { return (Data(#"{"error":"This profile is not available."}"#.utf8), 404) }
            if detailPaused {
                detailPaused = false
                await withCheckedContinuation {
                    detailRead = $0
                    detailStarted?.resume()
                    detailStarted = nil
                }
            }
            var fresh = card(rileyID, bio: "The latest published introduction")
            fresh["photos"] = [["id": browsePhotoID.wireValue, "src": "https://ignore.example.test/photo", "width": 640, "height": 400]]
            fresh["photoPrompts"] = [["photoId": browsePhotoID.wireValue, "key": "happy_place"]]
            return try reply(fresh)
        case "/api/discovery/photos/\(browsePhotoID.wireValue)/media":
            return (Data([0xff, 0xd8, 0xff, 0x00]), 200)
        case "/api/discovery/reports", "/api/discovery/blocks":
            return try reply(["id": UUID().wireValue, "received": true])
        default: throw LockedInError.unexpectedResponse
        }
    }

    private func card(_ id: UUID, bio: String, area: String = "home-city") -> [String: Any] {
        ["id": id.wireValue, "publicName": id == rileyID ? "Riley" : "Jules", "avatarPreset": "sun",
         "bio": bio, "areaId": area, "pace": NSNull(), "interests": [], "intention": "LONG_TERM"]
    }

    private func reply(_ value: [String: Any]) throws -> (Data, Int) {
        (try JSONSerialization.data(withJSONObject: ["ownerId": owner, "value": value]), 200)
    }
}

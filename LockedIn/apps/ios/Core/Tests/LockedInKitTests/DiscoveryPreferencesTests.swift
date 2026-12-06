import Foundation
import Testing
@testable import LockedInKit

@Suite struct DiscoveryPreferencesTests {
    @Test func matchingRejectsStaleRevisionWithoutEndingSession() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["revision"] as? String == "old")
            #expect(json["confirmBirthDateChange"] as? Bool == true)
            return (Data(#"{"error":"Your saved matching preferences changed. Reload them before saving again."}"#.utf8), 409)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        await #expect(throws: DiscoveryPreferenceError.matchingChanged) {
            try await client.saveMatching(.init(revision: "old", birthDate: "1995-01-01",
                gender: .woman, meet: [.man], all: false, minAge: 20, maxAge: 40, confirmsBirthday: true))
        }
    }

    @Test func locationAcceptsAccuracyBoundaryAndDecodesExpiry() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
            #expect(request.url?.path == "/api/discovery/location-check")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Double])
            #expect(json == ["latitude": 42.36, "longitude": -71.06, "accuracyMeters": 5000])
            return (Data(#"{"ownerId":"viewer","value":{"required":true,"mode":"worldwide","areaId":null,"expiresAt":"2026-12-07T00:00:00.000Z"}}"#.utf8), 200)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        let confirmed = try await client.confirmLocation(latitude: 42.36, longitude: -71.06, accuracy: 5000)
        #expect(confirmed.expiresAt == "2026-12-07T00:00:00.000Z")
    }

    @Test func matchingDoesNotDecodeAnotherAccountsPrivateSettings() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { _ in
            (Data(#"{"ownerId":"different","value":{"required":true,"settings":null}}"#.utf8), 200)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        await #expect(throws: LockedInError.accountChanged) { try await client.matching() }
    }

    @Test func distanceRemovalClearsSavedLocation() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
            #expect(request.httpMethod == "DELETE")
            #expect(request.url?.path == "/api/discovery/distance-preferences")
            return (Data(#"{"ownerId":"viewer","value":{"configured":true,"preference":null}}"#.utf8), 200)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        let response = try await client.removeDistance()
        #expect(response.preference == nil)
    }

    @Test func matchingCreatesWithExplicitNullsAndOwnerHeader() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
            #expect(request.url?.path == "/api/discovery/match-preferences")
            #expect(request.httpMethod == "PUT")
            #expect(request.value(forHTTPHeaderField: "X-Discovery-Owner") == "viewer")
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["revision"] is NSNull)
            #expect(json["maxAge"] is NSNull)
            #expect(json["meetGenders"] as? String == "all")
            return (Data(#"{"ownerId":"viewer","value":{"required":true,"settings":null}}"#.utf8), 200)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        _ = try await client.saveMatching(.init(revision: nil, birthDate: "1995-01-02", gender: .woman,
                                                meet: [], all: true, minAge: 18, maxAge: nil, confirmsBirthday: false))
    }

    @Test func inaccurateLocationNeverReachesServer() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { _ in
            Issue.record("An inaccurate location was sent")
            throw LockedInError.unexpectedResponse
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        await #expect(throws: DiscoveryPreferenceError.inaccurateLocation) {
            try await client.confirmLocation(latitude: 0, longitude: 0, accuracy: 5001)
        }
    }

    @Test func distanceUsesTheSelectedTokenAndRange() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
            #expect(request.url?.path == "/api/discovery/distance-preferences")
            #expect(request.httpMethod == "PUT")
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["maxDistanceMiles"] as? Int == 10)
            #expect(json["locationToken"] as? String == "selected-token")
            return (Data(#"{"ownerId":"viewer","value":{"configured":true,"preference":{"maxDistanceMiles":10,"areaLabel":"Boston"}}}"#.utf8), 200)
        }
        let client = DiscoveryPreferencesClient(api: api, ownerID: "viewer")
        let reply = try await client.saveDistance(miles: 10, token: "selected-token")
        #expect(reply.preference?.areaLabel == "Boston")
    }
}

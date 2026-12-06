import Foundation

protocol DiscoveryBrowseService: DiscoveryProfileService {
    func discoveryDistanceSettings(ownerID: String) async throws -> DiscoveryDistanceSettings
    func discoveryCandidates(search: DiscoverySearch, before: String?, ownerID: String) async throws -> DiscoveryCandidatePage
    func discoveryCandidate(id: UUID, ownerID: String) async throws -> DiscoveryCandidate
    func readDiscoveryPhoto(id: UUID, ownerID: String) async throws -> Data
    func blockDiscoveryCandidate(id: UUID, ownerID: String) async throws
    func reportDiscoveryCandidate(id: UUID, source: DiscoveryReportSource, reason: ReportReason, detail: String,
                                  requestID: UUID, ownerID: String) async throws
}

extension LockedInAPI: DiscoveryBrowseService {
    func discoveryDistanceSettings(ownerID: String) async throws -> DiscoveryDistanceSettings {
        try await browseReply("/api/discovery/distance-preferences", ownerID: ownerID)
    }

    func discoveryCandidates(search: DiscoverySearch, before: String?, ownerID: String) async throws -> DiscoveryCandidatePage {
        var url = URLComponents()
        url.path = "/api/discovery/candidates"
        let query: URLQueryItem
        switch search {
        case .nearby: query = .init(name: "mode", value: "nearby")
        case .distance: query = .init(name: "mode", value: "distance")
        case .city(let id):
            guard (1...100).contains(id.utf16.count) else { throw LockedInError.discoveryBrowseChanged }
            query = .init(name: "areaId", value: id)
        }
        url.queryItems = [query]
        if let before {
            guard DiscoveryCandidatePage.validCursor(before) else { throw LockedInError.discoveryBrowseChanged }
            url.queryItems?.append(.init(name: "before", value: before))
        }
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let path = url.string else { throw LockedInError.unexpectedResponse }
        let reply: DiscoveryCandidatePage = try await browseReply(path, ownerID: ownerID)
        guard reply.isConsistent, before == nil || reply.nextCursor != before else { throw LockedInError.discoveryBrowseChanged }
        return reply
    }

    func discoveryCandidate(id: UUID, ownerID: String) async throws -> DiscoveryCandidate {
        let profile: DiscoveryCandidate = try await browseReply("/api/discovery/profiles/\(id.uuidString.lowercased())", ownerID: ownerID)
        guard profile.id == id else { throw LockedInError.unexpectedResponse }
        return profile
    }

    func readDiscoveryPhoto(id: UUID, ownerID: String) async throws -> Data {
        // Use the authorized media route, never a URL supplied by a card.
        let data = try await request("/api/discovery/photos/\(id.uuidString.lowercased())/media",
                                     purpose: .discoveryBrowse, accept: "image/jpeg")
        guard data.count <= 8 * 1_024 * 1_024, data.starts(with: [0xff, 0xd8, 0xff]) else {
            throw LockedInError.unexpectedResponse
        }
        return data
    }

    func blockDiscoveryCandidate(id: UUID, ownerID: String) async throws {
        let payload = try JSONEncoder().encode(["profileId": id.uuidString.lowercased()])
        let _: DiscoverySafetyReceipt = try await browseReply("/api/discovery/blocks", ownerID: ownerID, body: payload)
    }

    func reportDiscoveryCandidate(id: UUID, source: DiscoveryReportSource, reason: ReportReason, detail: String,
                                  requestID: UUID, ownerID: String) async throws {
        guard let detail = ReportDetail.normalized(detail) else { throw LockedInError.invalidReport }
        let sourceType: String
        let sourceID: UUID
        switch source {
        case .profile: (sourceType, sourceID) = ("PROFILE", id)
        case .photo(let photo): (sourceType, sourceID) = ("PHOTO", photo)
        }
        let body = try JSONEncoder().encode(["sourceType": sourceType, "sourceId": sourceID.uuidString.lowercased(),
                                            "reason": reason.rawValue, "detail": detail, "requestId": requestID.uuidString.lowercased()])
        let receipt: DiscoverySafetyReceipt = try await browseReply("/api/discovery/reports", ownerID: ownerID, body: body)
        guard receipt.received == true else { throw LockedInError.unexpectedResponse }
    }

    private func browseReply<T: Decodable>(_ path: String, ownerID: String, body: Data? = nil) async throws -> T {
        try await discoveryResponse(path, ownerID: ownerID, method: body == nil ? "GET" : "POST", body: body, purpose: .discoveryBrowse)
    }
}

private struct DiscoverySafetyReceipt: Decodable {
    let id: UUID
    let received: Bool?
}

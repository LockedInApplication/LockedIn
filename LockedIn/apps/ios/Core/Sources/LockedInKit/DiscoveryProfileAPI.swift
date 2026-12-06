import Foundation

protocol DiscoveryProfileService: Sendable {
    func discoveryProfileAccess(ownerID: String) async throws -> DiscoveryProfileAccess
    func ownDiscoveryProfile(ownerID: String) async throws -> OwnDiscoveryProfile
    func saveDiscoveryDraft(_ fields: DiscoveryProfileFields, at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile
    func publishDiscoveryDraft(at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile
    func setDiscoveryPaused(_ paused: Bool, ownerID: String) async throws -> OwnDiscoveryProfile
}

extension LockedInAPI: DiscoveryProfileService {
    func discoveryProfileAccess(ownerID: String) async throws -> DiscoveryProfileAccess {
        try await discoveryResponse("/api/discovery/me", ownerID: ownerID)
    }

    func ownDiscoveryProfile(ownerID: String) async throws -> OwnDiscoveryProfile {
        try await discoveryResponse("/api/discovery/profile", ownerID: ownerID)
    }

    func saveDiscoveryDraft(_ fields: DiscoveryProfileFields, at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile {
        let body = try JSONEncoder().encode(DiscoveryDraftWrite(fields: fields, revision: revision))
        return try await discoveryResponse("/api/discovery/profile", ownerID: ownerID, method: "PUT", body: body)
    }

    func publishDiscoveryDraft(at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile {
        let body = try JSONEncoder().encode(DiscoveryPublishWrite(draftRevision: revision))
        return try await discoveryResponse("/api/discovery/profile/publish", ownerID: ownerID, method: "POST", body: body)
    }

    func setDiscoveryPaused(_ paused: Bool, ownerID: String) async throws -> OwnDiscoveryProfile {
        let body = try JSONEncoder().encode(["paused": paused])
        return try await discoveryResponse("/api/discovery/profile/visibility", ownerID: ownerID, method: "POST", body: body)
    }

    func discoveryResponse<T: Decodable>(_ path: String, ownerID: String, method: String = "GET", body: Data? = nil,
                                         purpose: RequestPurpose = .discoveryProfile, contentType: String = "application/json") async throws -> T {
        let data = try await request(path, method: method, body: body, ownerID: method == "GET" ? nil : ownerID,
                                     ownerHeader: "X-Discovery-Owner", purpose: purpose, contentType: contentType)
        let envelope = try decode(DiscoveryOwnerReply<T>.self, data: data)
        guard envelope.ownerId == ownerID else { throw LockedInError.accountChanged }
        return envelope.value
    }
}

private struct DiscoveryOwnerReply<Value: Decodable>: Decodable {
    let ownerId: String
    let value: Value
}

private struct DiscoveryDraftWrite: Encodable {
    enum Keys: String, CodingKey { case revision }
    let fields: DiscoveryProfileFields
    let revision: Int

    func encode(to encoder: any Encoder) throws {
        try fields.encode(to: encoder)
        var fields = encoder.container(keyedBy: Keys.self)
        try fields.encode(revision, forKey: .revision)
    }
}

private struct DiscoveryPublishWrite: Encodable {
    let draftRevision: Int
    let adultAttested = true
}

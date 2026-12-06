import Foundation

public struct DiscoveryOwnPhotos: Decodable, Sendable {
    public struct Photo: Decodable, Sendable, Identifiable {
        public let id: UUID
        public let src: String?
        public let state: String
        public let reason: String
        public let decisionRevision: Int
        public let canAppeal: Bool
    }
    public let items: [Photo]
    public let draftIds: [UUID]
    public let publishedIds: [UUID]

    func approves(_ ids: [String]) -> Bool {
        ids.allSatisfy { id in items.contains { $0.id.uuidString.lowercased() == id.lowercased() && $0.state == "APPROVED" } }
    }
}

extension DiscoveryPreferencesClient {
    private static let photosPath = "/api/discovery/photos"

    public func photos() async throws -> DiscoveryOwnPhotos {
        try await api.discoveryResponse(Self.photosPath, ownerID: ownerID)
    }

    public func photoBytes(_ id: UUID) async throws -> Data {
        try await api.readDiscoveryPhoto(id: id, ownerID: ownerID)
    }

    public func profile() async throws -> OwnDiscoveryProfile {
        try await api.ownDiscoveryProfile(ownerID: ownerID)
    }

    public func uploadPhoto(_ photo: PreparedMemoryPhoto, requestID: UUID, revision: Int, replacing: UUID?) async throws -> OwnDiscoveryProfile {
        struct Receipt: Decodable { let profile: OwnDiscoveryProfile }
        var fields = [("requestId", requestID.uuidString.lowercased()), ("draftRevision", String(revision))]
        if let replacing { fields.append(("replacePhotoId", replacing.uuidString.lowercased())) }
        let multipart = MemoryMultipart(fields: fields, attachment: ("file", "discovery.jpg", "image/jpeg", photo.jpeg))
        let receipt: Receipt = try await api.discoveryResponse(Self.photosPath, ownerID: ownerID, method: "POST",
            body: multipart.body, contentType: multipart.contentType)
        return receipt.profile
    }

    public func orderPhotos(_ ids: [UUID], in profile: OwnDiscoveryProfile) async throws -> OwnDiscoveryProfile {
        guard var draft = profile.draft else { throw LockedInError.invalidDiscoveryProfile }
        draft.selectDiscoveryPhotos(ids)
        return try await api.saveDiscoveryDraft(draft, at: profile.revision, ownerID: ownerID)
    }

    public func deletePhoto(_ id: UUID, revision: Int, requestID: UUID) async throws -> OwnDiscoveryProfile {
        struct Write: Encodable { let requestId: UUID; let draftRevision: Int }
        return try await api.discoveryResponse(Self.photosPath + "/" + id.uuidString.lowercased(), ownerID: ownerID,
            method: "DELETE", body: JSONEncoder().encode(Write(requestId: requestID, draftRevision: revision)))
    }

    public func requestPhotoReview(_ photo: DiscoveryOwnPhotos.Photo, appeal: Bool, requestID: UUID) async throws {
        struct Write: Encodable { let requestId: UUID; let decisionRevision: Int }
        struct Receipt: Decodable {}
        let _: Receipt = try await api.discoveryResponse(Self.photosPath + "/" + photo.id.uuidString.lowercased() + (appeal ? "/appeal" : "/retry"),
            ownerID: ownerID, method: "POST", body: JSONEncoder().encode(Write(requestId: requestID, decisionRevision: photo.decisionRevision)))
    }
}

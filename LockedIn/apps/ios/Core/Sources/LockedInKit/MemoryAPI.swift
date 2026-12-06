import Foundation

extension LockedInAPI: TogetherMemoryService {
    func fetchMemoryGallery(relationshipID: UUID, ownerID: String) async throws -> MemoryGallery {
        let data = try await request(memoryPath(relationshipID), ownerID: ownerID)
        let gallery = try decode(MemoryGallery.self, data: data)
        guard gallery.isConsistent else { throw LockedInError.unexpectedResponse }
        return gallery
    }

    func readMemoryPhoto(_ id: UUID, size: MemoryPhotoSize, relationshipID: UUID, ownerID: String) async throws -> Data {
        let path = "\(memoryPath(relationshipID))/\(id.uuidString.lowercased())/\(size.rawValue)"
        let data = try await request(path, ownerID: ownerID, accept: "image/jpeg")
        // The private media routes return only normalized JPEGs, not public URLs.
        guard data.count <= 768 * 1024, data.starts(with: [0xff, 0xd8, 0xff]) else {
            throw LockedInError.unexpectedResponse
        }
        return data
    }

    func sharePhoto(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, envelopeID: UUID? = nil, uploadID: UUID,
                    relationshipID: UUID, ownerID: String) async throws -> MemoryReceipt {
        guard let title = TogetherMemory.normalizedTitle(title) else {
            throw LockedInError.invalidMemoryTitle
        }
        var fields = [("id", uploadID.memoryPathPart), ("title", title)]
        if let sourcePlanID { fields.append(("sourcePlanId", sourcePlanID.memoryPathPart)) }
        if let envelopeID { fields.append(("envelopeId", envelopeID.memoryPathPart)) }
        let multipart = MemoryMultipart(fields: fields, attachment: ("file", "memory.jpg", "image/jpeg", photo.jpeg))
        let data = try await request(memoryPath(relationshipID), method: "POST", body: multipart.body, ownerID: ownerID,
                                     purpose: .memoryUpload, contentType: multipart.contentType)
        let receipt = try decode(MemoryReceipt.self, data: data)
        guard receipt.id == uploadID || (sourcePlanID != nil && receipt.existing == true) else {
            throw LockedInError.unexpectedResponse
        }
        return receipt
    }

    func memoryPath(_ relationshipID: UUID) -> String {
        "/api/journey/relationships/\(relationshipID.memoryPathPart)/memories"
    }
}

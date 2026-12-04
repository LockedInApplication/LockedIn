import Foundation

extension LockedInAPI: TogetherMemoryService {
    func fetchMemories(relationshipID: UUID, ownerID: String) async throws -> [TogetherMemory] {
        let data = try await request(memoryPath(relationshipID), ownerID: ownerID)
        let gallery = try decode(MemoryGallery.self, data: data).photos
        let linked = gallery.compactMap(\.sourcePlanID)
        guard Set(gallery.map(\.id)).count == gallery.count, Set(linked).count == linked.count else {
            throw LockedInError.unexpectedResponse
        }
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

    func sharePlanPhoto(_ photo: PreparedMemoryPhoto, planID: UUID, title: String, uploadID: UUID,
                        relationshipID: UUID, ownerID: String) async throws -> MemoryReceipt {
        guard !title.isEmpty, title.utf16.count <= 80, !title.utf16.contains(0) else {
            throw LockedInError.invalidMemoryPhoto
        }
        let boundary = "LockedIn-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in [("id", uploadID.uuidString.lowercased()), ("title", title),
                             ("sourcePlanId", planID.uuidString.lowercased())] {
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8)
        }
        body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"memory.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
        body.append(photo.jpeg)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        let data = try await request(memoryPath(relationshipID), method: "POST", body: body, ownerID: ownerID,
                                     purpose: .memoryUpload, contentType: "multipart/form-data; boundary=\(boundary)")
        let receipt = try decode(MemoryReceipt.self, data: data)
        guard receipt.id == uploadID || receipt.existing == true else { throw LockedInError.unexpectedResponse }
        return receipt
    }

    private func memoryPath(_ relationshipID: UUID) -> String {
        "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/memories"
    }

    private struct MemoryGallery: Decodable { let photos: [TogetherMemory] }
}

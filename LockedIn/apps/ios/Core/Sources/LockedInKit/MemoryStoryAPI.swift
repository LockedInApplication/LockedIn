import Foundation

extension LockedInAPI {
    func applyMemoryEdit(_ edit: MemoryEdit, relationshipID: UUID, ownerID: String) async throws -> UUID? {
        let base = memoryPath(relationshipID)
        func envelope(_ id: UUID) -> String { "\(base)/envelopes/\(id.memoryPathPart)" }
        func photo(_ id: UUID) -> String { "\(base)/\(id.memoryPathPart)" }
        func note(_ photoID: UUID, _ pinID: UUID) -> String { "\(photo(photoID))/pins/\(pinID.memoryPathPart)/note" }
        func sendJSON<T: Encodable>(_ path: String, method: String, body: T) async throws -> Data {
            try await request(path, method: method, body: JSONEncoder().encode(body), ownerID: ownerID, purpose: .memoryEdit)
        }
        func delete(_ path: String) async throws -> Data {
            try await request(path, method: "DELETE", ownerID: ownerID, purpose: .memoryEdit)
        }
        func sendNote(_ path: String, method: String, draft: MemoryNoteDraft, fields: [(String, String)]) async throws -> Data {
            let multipart: MemoryMultipart
            switch draft {
            case .text(let text):
                multipart = .init(fields: fields + [("text", text)])
            case .voice(let clip):
                multipart = .init(fields: fields, attachment: ("voice", "memory.wav", "audio/wav", clip.wav))
            }
            return try await request(path, method: method, body: multipart.body, ownerID: ownerID, purpose: .memoryEdit,
                                     contentType: multipart.contentType)
        }
        func checkedID(_ expected: UUID, data: Data) throws -> UUID {
            guard try decode(StoryReceipt.self, data: data).id == expected else { throw LockedInError.unexpectedResponse }
            return expected
        }
        switch try edit.validated() {
        case .createEnvelope(let id, let fields):
            let bytes = try await sendJSON(base + "/envelopes", method: "POST", body: EnvelopeWrite(fields: fields, id: id))
            return try checkedID(id, data: bytes)
        case .updateEnvelope(let id, let fields, let cover):
            let bytes = try await sendJSON(envelope(id), method: "PUT", body: EnvelopeWrite(fields: fields, cover: cover))
            return try checkedID(id, data: bytes)
        case .removeEnvelope(let id):
            guard try await decode(StoryReceipt.self, data: delete(envelope(id))).removed == true else {
                throw LockedInError.unexpectedResponse
            }
        case .setCaption(let id, let text):
            let path = envelope(id) + "/caption"
            let bytes: Data
            if let text { bytes = try await sendJSON(path, method: "PUT", body: ["text": text]) }
            else { bytes = try await delete(path) }
            guard try decode(StoryReceipt.self, data: bytes).saved == true else { throw LockedInError.unexpectedResponse }
        case .filePhotos(let ids, let source, let destination):
            let bytes = try await sendJSON(base + "/filing", method: "PUT", body: PhotoFiling(ids: ids, source: source, destination: destination))
            guard try decode(StoryReceipt.self, data: bytes).filed == ids.count else { throw LockedInError.unexpectedResponse }
        case .removePhoto(let id):
            guard try await decode(StoryReceipt.self, data: delete(photo(id))).removed == true else { throw LockedInError.unexpectedResponse }
        case .addPin(let photoID, let id, let title, let point, let draft):
            let fields = [("id", id.memoryPathPart), ("title", title), ("x", String(point.x)), ("y", String(point.y))]
            let bytes = try await sendNote(photo(photoID) + "/pins", method: "POST", draft: draft, fields: fields)
            return try checkedID(id, data: bytes)
        case .shareNote(let photoID, let pinID, let draft):
            let bytes = try await sendNote(note(photoID, pinID), method: "PUT", draft: draft, fields: [])
            let receipt = try decode(StoryReceipt.self, data: bytes)
            guard let id = receipt.id else { throw LockedInError.unexpectedResponse }
            if case .voice(let voice) = draft, receipt.voiceDurationMs != voice.durationMs {
                throw LockedInError.unexpectedResponse
            }
            return id
        case .removeNote(let photoID, let pinID, let part):
            guard try await decode(StoryReceipt.self, data: delete(note(photoID, pinID) + "/" + part.rawValue)).removed == true else {
                throw LockedInError.unexpectedResponse
            }
        }
        return nil
    }

    func fetchMemoryVoice(photoID: UUID, pinID: UUID, noteID: UUID,
                          relationshipID: UUID, ownerID: String) async throws -> MemoryVoiceClip {
        let path = "\(memoryPath(relationshipID))/\(photoID.memoryPathPart)/pins/\(pinID.memoryPathPart)/notes/\(noteID.memoryPathPart)/voice"
        return try await MemoryVoiceClip(wav: request(path, ownerID: ownerID, accept: "audio/wav"))
    }
}

extension UUID {
    var memoryPathPart: String { uuidString.lowercased() }
}

struct MemoryMultipart {
    let body: Data
    let contentType: String

    init(fields: [(String, String)], attachment: (field: String, filename: String, mime: String, bytes: Data)? = nil) {
        let boundary = "LockedIn-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in fields {
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8)
        }
        if let attachment {
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(attachment.field)\"; filename=\"\(attachment.filename)\"\r\nContent-Type: \(attachment.mime)\r\n\r\n".utf8)
            body.append(attachment.bytes)
            body.append(contentsOf: "\r\n".utf8)
        }
        body.append(contentsOf: "--\(boundary)--\r\n".utf8)
        self.body = body
        contentType = "multipart/form-data; boundary=\(boundary)"
    }
}

private struct StoryReceipt: Decodable {
    let id: UUID?
    let filed: Int?
    let removed: Bool?
    let saved: Bool?
    let voiceDurationMs: Int?
}

private struct EnvelopeWrite: Encodable {
    let fields: MemoryEnvelopeFields
    var id: UUID?
    var cover: UUID?
    private enum CodingKeys: String, CodingKey { case id, title, day, tone, coverPhotoId }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fields.title, forKey: .title)
        try container.encode(fields.day, forKey: .day)
        try container.encode(fields.tone, forKey: .tone)
        if let id { try container.encode(id.memoryPathPart, forKey: .id) }
        else { try container.encode(cover?.memoryPathPart, forKey: .coverPhotoId) }
    }
}

private struct PhotoFiling: Encodable {
    let ids: [UUID]
    let source: UUID?
    let destination: UUID?
    private enum CodingKeys: String, CodingKey { case photoIds, fromEnvelopeId, envelopeId }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ids.map(\.memoryPathPart), forKey: .photoIds)
        try container.encode(source?.memoryPathPart, forKey: .fromEnvelopeId)
        try container.encode(destination?.memoryPathPart, forKey: .envelopeId)
    }
}

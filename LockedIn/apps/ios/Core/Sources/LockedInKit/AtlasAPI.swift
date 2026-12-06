import Foundation

extension LockedInAPI: AtlasService {
    func writeAtlas(_ action: AtlasAction, key: String, chapterID: UUID?, in relationshipID: UUID, ownerID: String) async throws {
        guard AtlasWord.validKey(key), action.validInput else { throw LockedInError.invalidAtlasEdit }
        if action == .start {
            let path = "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/atlas/\(key)"
            let data = try await request(path, method: "POST", ownerID: ownerID, purpose: .atlas)
            guard try decode(AtlasReceipt.self, data: data).chapterId != nil else { throw LockedInError.unexpectedResponse }
            return
        }
        guard let chapterID else { throw LockedInError.invalidAtlasEdit }
        let base = "/api/journey/atlas/\(chapterID.uuidString.lowercased())"
        let encoder = JSONEncoder()
        let path: String
        let method: String
        let body: Data
        switch action {
        case .start: throw LockedInError.invalidAtlasEdit
        case .meaning(let meaning):
            (path, method, body) = ("/response", "PUT", try encoder.encode(meaning))
        case .heard(let summary):
            (path, method, body) = ("/heard", "PUT", try encoder.encode(["summary": summary]))
        case .confirm(let response, _, let status):
            (path, method, body) = ("/heard/\(response.uuidString.lowercased())/confirm", "POST", try encoder.encode(["status": status]))
        case .propose(let definition):
            (path, method, body) = ("/shared-definition", "PUT", try encoder.encode(["definition": definition]))
        case .choose(let selection):
            (path, method, body) = ("/shared-definition/select", "POST", try encoder.encode(selection))
        case .resolve(let kind, let version, let definition):
            let draft = AtlasDraftBody(definition: definition, kind: kind, expectedVersion: version)
            (path, method, body) = ("/shared-definition/resolve", "PUT", try encoder.encode(draft))
        case .approve(let draft):
            (path, method, body) = ("/shared-definition/approve", "POST", try encoder.encode(["candidateVersion": draft.version]))
        }
        let data = try await request(base + path, method: method, body: body, ownerID: ownerID, purpose: .atlas)
        let receipt = try decode(AtlasReceipt.self, data: data)
        if case .approve = action {
            guard receipt.approved == true else { throw LockedInError.unexpectedResponse }
        } else {
            guard receipt.saved == true else { throw LockedInError.unexpectedResponse }
        }
    }

    func readSavedAtlasChapter(_ id: UUID, word key: String, in relationshipID: UUID, ownerID: String) async throws -> AtlasSavedChapter {
        let data = try await request("/api/journey/atlas/\(id.uuidString.lowercased())", ownerID: ownerID)
        let chapter = try decode(AtlasSavedChapter.self, data: data)
        guard chapter.id == id, chapter.word.key == key else { throw LockedInError.unexpectedResponse }
        return chapter
    }
}

private struct AtlasReceipt: Decodable { let saved: Bool?; let approved: Bool?; let chapterId: UUID? }
private struct AtlasDraftBody: Encodable {
    let definition: String
    let kind: AtlasResolutionKind
    let expectedVersion: Int
}

import Foundation

extension LockedInAPI: RoomTalkService {
    func readRoom(in relationshipID: UUID, ownerID: String) async throws -> RoomLibrary {
        let data = try await request(roomPath(relationshipID), ownerID: ownerID)
        let library = try decode(RoomLibrary.self, data: data)
        guard library.isConsistent else { throw LockedInError.unexpectedResponse }
        return library
    }

    func readRoomThread(_ id: UUID, before: UUID?, in relationshipID: UUID, ownerID: String) async throws -> RoomThreadPage {
        var path = roomTopicPath(relationshipID, topic: id) + "/messages"
        if let before { path += "?before=\(before.uuidString.lowercased())" }
        let data = try await request(path, ownerID: ownerID)
        let page = try decode(RoomThreadPage.self, data: data)
        guard page.messages.count <= 50, Set(page.messages.map(\.id)).count == page.messages.count,
              page.before == nil || (page.before == page.messages.first?.id && page.before != before) else {
            throw LockedInError.unexpectedResponse
        }
        return page
    }

    func writeRoom(_ edit: RoomEdit, in relationshipID: UUID, ownerID: String) async throws -> RoomReceipt {
        guard edit.hasValidInput else { throw LockedInError.invalidRoomEdit }
        let base = roomPath(relationshipID)
        let encoder = JSONEncoder()
        func write(_ path: String, _ method: String, data: Data? = nil) async throws -> Data {
            try await request(path, method: method, body: data, ownerID: ownerID, purpose: .roomTalk)
        }
        func topic(_ data: Data, matching id: UUID) throws -> RoomTopic {
            let updated = try decode(RoomTopic.self, data: data)
            guard updated.id == id, updated.messageCount >= 0, (updated.phase == .suggested) == (updated.suggestedBy != nil) else {
                throw LockedInError.unexpectedResponse
            }
            return updated
        }
        switch edit {
        case .addShelf(let id, let name):
            let body = try encoder.encode(["id": id.key, "name": name])
            let data = try await write(base + "/shelves", "POST", data: body)
            let shelf = try decode(RoomShelf.self, data: data)
            guard shelf.id == id, shelf.name == name else { throw LockedInError.unexpectedResponse }
            return .shelf(shelf)
        case .deleteShelf(let id):
            let data = try await write(base + "/shelves/" + id.key, "DELETE")
            guard try decode(DeletedShelf.self, data: data).movedTopicCount >= 0 else { throw LockedInError.unexpectedResponse }
            return .deletedShelf(id)
        case .addTopic(let id, let question, let shelf):
            let body = try encoder.encode(["id": id.uuidString.lowercased(), "question": question, "shelf": shelf.key])
            let data = try await write(base + "/topics", "POST", data: body)
            let created = try topic(data, matching: id)
            guard created.yours, created.question == question else { throw LockedInError.unexpectedResponse }
            return .topic(created)
        case .moveTopic(let id, let shelf):
            let data = try await write(roomTopicPath(relationshipID, topic: id) + "/shelf", "PUT", data: encoder.encode(["shelf": shelf.key]))
            return try .topic(topic(data, matching: id))
        case .transition(let id, let action):
            let body: Data
            if case .discuss(let takeaway) = action { body = try encoder.encode(Discuss(takeaway: takeaway)) }
            else { body = try encoder.encode(["action": action.key]) }
            let data = try await write(roomTopicPath(relationshipID, topic: id) + "/state", "POST", data: body)
            return try .topic(topic(data, matching: id))
        case .inPerson(let id, let saved):
            let data = try await write(roomTopicPath(relationshipID, topic: id) + "/in-person", "PUT", data: encoder.encode(["saved": saved]))
            return try .topic(topic(data, matching: id))
        case .message(let topicID, let id, let kind, let text, let replyTo):
            let body = try encoder.encode(Message(id: id.uuidString.lowercased(), kind: kind, body: text,
                                                  replyToId: replyTo?.uuidString.lowercased()))
            let data = try await write(roomTopicPath(relationshipID, topic: topicID) + "/messages", "POST", data: body)
            let saved = try decode(RoomMessage.self, data: data)
            guard saved.id == id, saved.yours, saved.body == text, saved.kind == kind, saved.replyTo?.id == replyTo else {
                throw LockedInError.unexpectedResponse
            }
            return .message(topicID: topicID, saved)
        }
    }

    private func roomPath(_ id: UUID) -> String {
        "/api/journey/relationships/\(id.uuidString.lowercased())/room-to-talk"
    }

    private func roomTopicPath(_ id: UUID, topic: UUID) -> String {
        roomPath(id) + "/topics/" + topic.uuidString.lowercased()
    }
}

private struct DeletedShelf: Decodable { let movedTopicCount: Int }

private struct Discuss: Encodable {
    let takeaway: String?
    private enum Key: String, CodingKey { case action, takeaway }

    func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Key.self)
        try fields.encode("discuss", forKey: .action)
        try fields.encode(takeaway, forKey: .takeaway)
    }
}

private struct Message: Encodable {
    let id: String
    let kind: RoomMessageKind
    let body: String
    let replyToId: String?
    private enum Key: String, CodingKey { case id, kind, body, replyToId }

    func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Key.self)
        try fields.encode(id, forKey: .id)
        try fields.encode(kind, forKey: .kind)
        try fields.encode(body, forKey: .body)
        try fields.encode(replyToId, forKey: .replyToId)
    }
}

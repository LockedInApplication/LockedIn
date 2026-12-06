import Foundation

extension LockedInAPI: CheckInService {
    func writeCheckIn(_ change: CheckInChange, in relationshipID: UUID, ownerID: String) async throws {
        let base = "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/conversation-choice"
        let encoder = JSONEncoder()
        switch change {
        case .choose(let key):
            let data = try await request(base, method: "POST", body: encoder.encode(Choice(packKey: key)),
                                         ownerID: ownerID, purpose: .checkIn)
            let result = try decode(ChoiceReceipt.self, data: data)
            guard !result.started || result.sessionId != nil else { throw LockedInError.unexpectedResponse }
        case .withdraw:
            let data = try await request(base, method: "DELETE", ownerID: ownerID, purpose: .checkIn)
            guard try decode(Withdrawal.self, data: data).withdrawn else { throw LockedInError.unexpectedResponse }
        case .save(let id, let answers):
            let path = "/api/journey/sessions/\(id.uuidString.lowercased())/responses"
            let data = try await request(path, method: "PUT", body: encoder.encode(answers), ownerID: ownerID, purpose: .checkIn)
            let session = try decode(CheckInSession.self, data: data)
            guard session.id == id, session.ownResponse != nil else { throw LockedInError.unexpectedResponse }
        case .consent(let id, _):
            let path = "/api/journey/sessions/\(id.uuidString.lowercased())/reveal"
            let data = try await request(path, method: "POST", ownerID: ownerID, purpose: .checkIn)
            let session = try decode(CheckInSession.self, data: data)
            guard session.id == id, session.ownResponse?.revealConsented == true else { throw LockedInError.unexpectedResponse }
        }
    }
}

private struct Choice: Encodable {
    let packKey: String?
    private enum Keys: String, CodingKey { case packKey }

    func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Keys.self)
        try fields.encode(packKey, forKey: .packKey)
    }
}

private struct ChoiceReceipt: Decodable { let started: Bool; let sessionId: UUID? }
private struct Withdrawal: Decodable { let withdrawn: Bool }

import Foundation

public struct LeaveTogetherConfirmation: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let relationshipID: UUID
}

protocol LeaveTogetherService: Sendable {
    func leaveTogether(_ relationshipID: UUID, ownerID: String) async throws
}

extension LockedInAPI: LeaveTogetherService {
    func leaveTogether(_ relationshipID: UUID, ownerID: String) async throws {
        let path = "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/leave"
        let data = try await request(path, method: "POST", ownerID: ownerID)
        guard try decode(LeaveReceipt.self, data: data).left else { throw LockedInError.unexpectedResponse }
    }
}

private struct LeaveReceipt: Decodable { let left: Bool }

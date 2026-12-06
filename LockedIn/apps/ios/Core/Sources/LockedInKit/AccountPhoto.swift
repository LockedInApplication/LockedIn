import Foundation

public enum AccountPhotoScope: Hashable, Sendable {
    case own
    case chat(ChatKey)
    case together(UUID)

    var path: String {
        let root = "/api/profile/account-photo"
        switch self {
        case .own: return root
        case .chat(.shared(let id)): return "\(root)/chat/\(id.uuidString.lowercased())"
        case .chat(.discovery(let id)): return "\(root)/connection/\(id.uuidString.lowercased())"
        case .together(let id): return "\(root)/together/\(id.uuidString.lowercased())"
        }
    }
}

extension LockedInAPI {
    func accountPhoto(_ scope: AccountPhotoScope, ownerID: String) async throws -> Data? {
        let data = try await request(scope.path, ownerID: ownerID,
                                     ownerHeader: "X-Profile-Owner", accept: "image/jpeg")
        return data.isEmpty ? nil : try checkedAccountPhoto(data)
    }

    func saveAccountPhoto(_ photo: PreparedMemoryPhoto, ownerID: String) async throws -> Data {
        let data = try await request(AccountPhotoScope.own.path, method: "PUT", body: photo.jpeg, ownerID: ownerID,
                                     ownerHeader: "X-Profile-Owner", accept: "image/jpeg", contentType: "image/jpeg")
        return try checkedAccountPhoto(data)
    }

    func removeAccountPhoto(ownerID: String) async throws {
        _ = try await request(AccountPhotoScope.own.path, method: "DELETE", ownerID: ownerID,
                              ownerHeader: "X-Profile-Owner")
    }

    private func checkedAccountPhoto(_ data: Data) throws -> Data {
        guard data.count <= 700 * 1024, data.starts(with: [0xff, 0xd8, 0xff]) else { throw LockedInError.unexpectedResponse }
        return data
    }
}

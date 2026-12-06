import Foundation

public struct DirectInviteReceipt: Equatable, Sendable {
    // The offline sample never produces a shareable link.
    public let webURL: URL?
}

public enum InviteEmail {
    public static func normalized(_ value: String) -> String? {
        let email = MessageText.trimmed(value).lowercased()
        let pattern = #"^[a-z0-9_+'-]+(?:\.[a-z0-9_+'-]+)*@(?:[a-z0-9][a-z0-9-]*\.)+[a-z]{2,}$"#
        guard !email.isEmpty, email.utf8.count <= 254, email.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return email
    }
}

public enum DirectLockInState: Decodable, Equatable, Sendable {
    case available, requested(UUID), received(UUID), locked

    private enum Fields: CodingKey { case state, requestId }
    private enum Status: String, Decodable { case available, requested, received, locked }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Fields.self)
        switch try fields.decode(Status.self, forKey: .state) {
        case .available: self = .available
        case .requested: self = .requested(try fields.decode(UUID.self, forKey: .requestId))
        case .received: self = .received(try fields.decode(UUID.self, forKey: .requestId))
        case .locked: self = .locked
        }
    }

    func allows(_ choice: DirectLockInChoice) -> Bool {
        switch (self, choice) {
        case (.available, .request): true
        case (.requested(let expected), .withdraw(let id)),
             (.received(let expected), .confirm(let id)),
             (.received(let expected), .pass(let id)): expected == id
        default: false
        }
    }
}

public enum DirectLockInChoice: Equatable, Sendable {
    case request, confirm(UUID), withdraw(UUID), pass(UUID)

    var body: [String: String] {
        switch self {
        case .request: ["action": "request"]
        case .confirm(let id): ["action": "confirm", "requestId": id.uuidString.lowercased()]
        case .withdraw(let id): ["action": "withdraw", "requestId": id.uuidString.lowercased()]
        case .pass(let id): ["action": "pass", "requestId": id.uuidString.lowercased()]
        }
    }

    func accepts(_ state: DirectLockInState?) -> Bool {
        switch (self, state) {
        case (.request, .requested), (.request, .locked), (.confirm, .locked),
             (.withdraw, .available), (.withdraw, nil), (.pass, .available), (.pass, nil): true
        default: false
        }
    }
}

protocol DirectInviteService: Sendable {
    func createDirectInvite(email: String, ownerID: String) async throws -> DirectInviteReceipt
}

protocol DirectLockInService: Sendable {
    func directLockIn(in chat: ChatKey, ownerID: String) async throws -> DirectLockInState?
    func chooseDirectLockIn(_ choice: DirectLockInChoice, in chat: ChatKey, ownerID: String) async throws -> DirectLockInState?
}

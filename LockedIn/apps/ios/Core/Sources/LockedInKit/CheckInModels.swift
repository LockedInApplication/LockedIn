import Foundation

public struct CheckInPack: Decodable, Equatable, Identifiable, Sendable {
    public let key: String
    public let title: String
    public let description: String
    public let questionCount: Int
    public var id: String { key }
}

public struct CheckInQuestion: Decodable, Equatable, Identifiable, Sendable {
    public struct Option: Decodable, Equatable, Identifiable, Sendable {
        public let value: String
        public let label: String
        public var id: String { value }
    }

    public let key: String
    public let label: String
    public let helper: String
    public let options: [Option]
    public var id: String { key }
}

public struct CheckInAnswers: Codable, Equatable, Sendable {
    public static let contextLimit = 600
    public let answers: [String: String]
    public let shareKeys: [String]
    public let contextNotes: [String: String]
    public let contextShareKeys: [String]

    public init?(questions: [CheckInQuestion], answers: [String: String], shareKeys: Set<String>,
                 contextNotes: [String: String], contextShareKeys: Set<String>) {
        guard !questions.isEmpty, questions.count == answers.count,
              questions.allSatisfy({ q in q.options.contains { $0.value == answers[q.key] } }) else { return nil }
        let keys = Set(questions.map(\.key))
        let notes = contextNotes.filter { keys.contains($0.key) }
            .mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.value.isEmpty }
        guard notes.values.allSatisfy({ $0.utf16.count <= Self.contextLimit && !$0.utf16.contains(0) }) else { return nil }
        self.answers = answers
        self.shareKeys = shareKeys.intersection(keys).sorted()
        self.contextNotes = notes
        self.contextShareKeys = contextShareKeys.intersection(self.shareKeys).intersection(notes.keys).sorted()
    }

    func matches(_ questions: [CheckInQuestion]) -> Bool {
        Self(questions: questions, answers: answers, shareKeys: Set(shareKeys),
             contextNotes: contextNotes, contextShareKeys: Set(contextShareKeys)) == self
    }
}

public struct CheckInReflection: Decodable, Equatable, Sendable {
    public let content: CheckInAnswers
    public internal(set) var revealConsented: Bool

    init(content: CheckInAnswers, revealConsented: Bool = false) {
        self.content = content
        self.revealConsented = revealConsented
    }

    private enum Keys: String, CodingKey { case revealConsented }

    public init(from decoder: any Decoder) throws {
        content = try CheckInAnswers(from: decoder)
        revealConsented = try decoder.container(keyedBy: Keys.self).decode(Bool.self, forKey: .revealConsented)
    }
}

public struct CheckInPartnerState: Decodable, Equatable, Sendable {
    public let name: String
    public internal(set) var submitted: Bool
    public internal(set) var revealConsented: Bool
}

public struct CheckInComparison: Decodable, Equatable, Identifiable, Sendable {
    public let key: String
    public let label: String
    public let ownAnswer: String
    public let partnerAnswer: String
    public let aligned: Bool
    public let ownContext: String?
    public let partnerContext: String?
    public var id: String { key }
}

public struct CheckInSession: Decodable, Equatable, Identifiable, Sendable {
    public enum Step: Equatable, Sendable {
        case answer, waitForAnswers, review, waitForConsent, shared
    }

    public let id: UUID
    public let topic: String
    public let packKey: String
    public let questions: [CheckInQuestion]
    public internal(set) var ownResponse: CheckInReflection?
    public internal(set) var partnerState: CheckInPartnerState
    var bothRevealed: Bool
    var includedComparison: [CheckInComparison]

    public var step: Step {
        guard let ownResponse else { return .answer }
        guard partnerState.submitted else { return .waitForAnswers }
        guard ownResponse.revealConsented else { return .review }
        return bothRevealed && partnerState.revealConsented ? .shared : .waitForConsent
    }

    // The server supplies the intersection. Never render a comparison before
    // both consent flags agree, or for an answer not selected by this account.
    public var comparison: [CheckInComparison] {
        guard step == .shared, let response = ownResponse?.content else { return [] }
        return includedComparison.filter { response.shareKeys.contains($0.key) }.map { item in
            .init(key: item.key, label: item.label, ownAnswer: item.ownAnswer, partnerAnswer: item.partnerAnswer, aligned: item.aligned,
                  ownContext: response.contextShareKeys.contains(item.key) ? item.ownContext : nil, partnerContext: item.partnerContext)
        }
    }

    init(id: UUID, topic: String, packKey: String, questions: [CheckInQuestion], ownResponse: CheckInReflection?,
         partnerState: CheckInPartnerState, bothRevealed: Bool = false, comparison: [CheckInComparison] = []) {
        self.id = id
        self.topic = topic
        self.packKey = packKey
        self.questions = questions
        self.ownResponse = ownResponse
        self.partnerState = partnerState
        self.bothRevealed = bothRevealed
        includedComparison = comparison
    }

    private enum Keys: String, CodingKey {
        case id, topic, packKey, questions, ownResponse, partnerState, bothRevealed, alignment
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        let questions = try fields.decode([CheckInQuestion].self, forKey: .questions)
        guard !questions.isEmpty, Set(questions.map(\.key)).count == questions.count,
              questions.allSatisfy({ !$0.options.isEmpty && Set($0.options.map(\.value)).count == $0.options.count }) else {
            throw LockedInError.unexpectedResponse
        }
        let own = try fields.decode(CheckInReflection?.self, forKey: .ownResponse)
        let partner = try fields.decode(CheckInPartnerState.self, forKey: .partnerState)
        let both = try fields.decode(Bool.self, forKey: .bothRevealed)
        let items = both && own?.revealConsented == true && partner.submitted && partner.revealConsented
            ? try fields.decode([CheckInComparison].self, forKey: .alignment) : []
        guard Set(items.map(\.key)).count == items.count else { throw LockedInError.unexpectedResponse }
        self.init(id: try fields.decode(UUID.self, forKey: .id), topic: try fields.decode(String.self, forKey: .topic),
                  packKey: try fields.decode(String.self, forKey: .packKey), questions: questions, ownResponse: own,
                  partnerState: partner, bothRevealed: both, comparison: items)
    }
}

public struct CheckInSnapshot: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let topic: String
    public let revealedAt: String
    public let alignment: [CheckInComparison]
}

public struct CheckInChoice: Decodable, Equatable, Sendable {
    public let submitted: Bool
    public let packKey: String?
    public let name: String?
}

public struct CheckInChoices: Decodable, Equatable, Sendable {
    public internal(set) var ownChoice: CheckInChoice
    public internal(set) var partnerChoice: CheckInChoice
}

public struct CheckInWorkspace: Decodable, Equatable, Sendable {
    public let conversationPacks: [CheckInPack]
    public internal(set) var conversationSelection: CheckInChoices
    public internal(set) var session: CheckInSession?
    public internal(set) var checkInHistory: [CheckInSnapshot]
    public var canChooseTopic: Bool { session == nil || session?.step == .shared }

    var consistent: Bool {
        Set(conversationPacks.map(\.key)).count == conversationPacks.count &&
            Set(checkInHistory.map(\.id)).count == checkInHistory.count &&
            checkInHistory.allSatisfy { Set($0.alignment.map(\.key)).count == $0.alignment.count }
    }
}

public enum CheckInChange: Equatable, Sendable {
    case choose(String?), withdraw, save(UUID, CheckInAnswers), consent(UUID, CheckInReflection)

    func allowed(in workspace: CheckInWorkspace) -> Bool {
        switch self {
        case .choose(let pack):
            return workspace.canChooseTopic &&
                (pack.map { key in workspace.conversationPacks.contains { $0.key == key } } ?? true) &&
                (!workspace.conversationSelection.ownChoice.submitted || workspace.conversationSelection.ownChoice.packKey != pack)
        case .withdraw: return workspace.canChooseTopic && workspace.conversationSelection.ownChoice.submitted
        case .save(let id, let response):
            guard let checkIn = workspace.session, id == checkIn.id, checkIn.step == .answer else { return false }
            return response.matches(checkIn.questions)
        case .consent(let id, let reviewed):
            return workspace.session?.id == id && workspace.session?.step == .review && workspace.session?.ownResponse == reviewed
        }
    }

    func confirmed(by workspace: CheckInWorkspace, after earlier: CheckInWorkspace) -> Bool {
        switch self {
        case .choose(let key):
            let own = workspace.conversationSelection.ownChoice
            if own.submitted, own.packKey == key { return true }
            guard let current = workspace.session, current.id != earlier.session?.id else { return false }
            return key == nil || current.packKey == key
        case .withdraw: return !workspace.conversationSelection.ownChoice.submitted
        case .save(let id, let response):
            return workspace.session?.id == id && workspace.session?.ownResponse?.content == response
        case .consent(let id, let reviewed):
            return workspace.session?.id == id && workspace.session?.ownResponse?.revealConsented == true &&
                workspace.session?.ownResponse?.content == reviewed.content
        }
    }
}

protocol CheckInService: Sendable {
    func writeCheckIn(_ change: CheckInChange, in relationshipID: UUID, ownerID: String) async throws
}

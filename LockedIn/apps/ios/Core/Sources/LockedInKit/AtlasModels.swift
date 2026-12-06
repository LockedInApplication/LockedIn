import Foundation

public enum AtlasText {
    public static let promptLimit = 500
    public static let draftLimit = 800

    public static func clean(_ text: String, limit: Int = promptLimit) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (8...limit).contains(value.utf16.count) && !value.utf16.contains(0) ? value : nil
    }
}

public struct AtlasMeaning: Encodable, Equatable, Sendable {
    public let definition: String
    public let example: String
    public let notMeaning: String

    public init?(definition: String, example: String, notMeaning: String) {
        guard let definition = AtlasText.clean(definition), let example = AtlasText.clean(example),
              let notMeaning = AtlasText.clean(notMeaning) else { return nil }
        self.definition = definition
        self.example = example
        self.notMeaning = notMeaning
    }
}

public enum AtlasStatus: String, Decodable, Sendable {
    case collecting = "COLLECTING", discovering = "DISCOVERING", checking = "CHECKING", proposing = "PROPOSING"
    case choosing = "CHOOSING", resolving = "RESOLVING", proposed = "PROPOSED", shared = "SHARED"

    var permitsUnderstanding: Bool { self == .discovering || self == .checking }
}

public enum AtlasHeardStatus: String, Codable, CaseIterable, Sendable {
    case pending = "PENDING", confirmed = "CONFIRMED", almost = "ALMOST", missing = "MISSING"
}

public struct AtlasResponse: Decodable, Equatable, Sendable {
    public let id: UUID
    public let definition: String
    public let example: String
    public let notMeaning: String
    public internal(set) var heardSummary: String?
    public internal(set) var heardStatus: AtlasHeardStatus?

    public var canSummarize: Bool { heardSummary == nil || heardStatus == .almost || heardStatus == .missing }

    func matches(_ wording: AtlasMeaning) -> Bool {
        definition == wording.definition && example == wording.example && notMeaning == wording.notMeaning
    }
}

public struct AtlasPartnerResponse: Equatable, Sendable {
    public let name: String
    public internal(set) var submitted: Bool
    public internal(set) var response: AtlasResponse?
}

public struct AtlasProposal: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let definition: String
    public let proposedByCurrentUser: Bool
    public let proposedByName: String
}

public enum AtlasSelection: Codable, Equatable, Sendable {
    case proposal(UUID), blend, keepBoth

    private enum Mode: String, Codable { case proposal = "PROPOSAL", blend = "BLEND", keepBoth = "KEEP_BOTH" }
    private enum Keys: String, CodingKey { case mode, proposalId }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        switch try fields.decode(Mode.self, forKey: .mode) {
        case .proposal: self = try .proposal(fields.decode(UUID.self, forKey: .proposalId))
        case .blend: self = .blend
        case .keepBoth: self = .keepBoth
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Keys.self)
        switch self {
        case .proposal(let id):
            try fields.encode(Mode.proposal, forKey: .mode)
            try fields.encode(id.uuidString.lowercased(), forKey: .proposalId)
        case .blend, .keepBoth:
            try fields.encode(self == .blend ? Mode.blend : .keepBoth, forKey: .mode)
            try fields.encodeNil(forKey: .proposalId)
        }
    }
}

public enum AtlasResolutionKind: String, Encodable, Sendable {
    case blend = "BLEND", revision = "REVISION", paired = "PAIRED"
}

public struct AtlasCandidate: Equatable, Sendable {
    public let version: Int
    public let definition: String
}

public struct AtlasChapter: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: String
    public internal(set) var status: AtlasStatus
    public internal(set) var sharedDefinition: String?
    public internal(set) var candidateVersion: Int
    public internal(set) var ownFinalApproval: Bool
    public internal(set) var partnerFinalApproval: Bool
    public internal(set) var proposals: [AtlasProposal]
    public internal(set) var ownSelection: AtlasSelection?
    public internal(set) var partnerSelection: AtlasSelection?
    public internal(set) var ownResponse: AtlasResponse?
    public internal(set) var partner: AtlasPartnerResponse

    public var candidate: AtlasCandidate? {
        guard candidateVersion > 0, let sharedDefinition else { return nil }
        return .init(version: candidateVersion, definition: sharedDefinition)
    }

    public var bothUnderstood: Bool { ownResponse?.heardStatus == .confirmed && partner.response?.heardStatus == .confirmed }
    public var ownProposal: AtlasProposal? { proposals.first(where: \.proposedByCurrentUser) }
    public var partnerProposal: AtlasProposal? { proposals.first { !$0.proposedByCurrentUser } }
    public var canCheckUnderstanding: Bool { status.permitsUnderstanding && ownResponse != nil && partner.response != nil }

    init(id: UUID, createdAt: String, status: AtlasStatus, sharedDefinition: String? = nil, candidateVersion: Int = 0,
         ownFinalApproval: Bool = false, partnerFinalApproval: Bool = false, proposals: [AtlasProposal] = [],
         ownSelection: AtlasSelection? = nil, partnerSelection: AtlasSelection? = nil,
         ownResponse: AtlasResponse? = nil, partner: AtlasPartnerResponse) {
        self.id = id
        self.createdAt = createdAt
        self.status = status
        self.sharedDefinition = sharedDefinition
        self.candidateVersion = candidateVersion
        self.ownFinalApproval = ownFinalApproval
        self.partnerFinalApproval = partnerFinalApproval
        self.proposals = proposals
        self.ownSelection = ownSelection
        self.partnerSelection = partnerSelection
        self.ownResponse = ownResponse
        self.partner = partner
    }

    private enum Keys: String, CodingKey {
        case id, createdAt, status, sharedDefinition, candidateVersion, ownFinalApproval, partnerFinalApproval
        case proposals, ownSelection, partnerSelection, ownResponse, partnerResponse
    }

    private struct PartnerInfo: Decodable { let name: String; let submitted: Bool }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        let own = try fields.decodeIfPresent(AtlasResponse.self, forKey: .ownResponse)
        let selection = try fields.decodeIfPresent(AtlasSelection.self, forKey: .ownSelection)
        let peer = try fields.superDecoder(forKey: .partnerResponse)
        let info = try PartnerInfo(from: peer)
        let proposals = try fields.decode([AtlasProposal].self, forKey: .proposals)
        let ownProposals = proposals.filter(\.proposedByCurrentUser)
        let proposalCards = ownProposals.isEmpty ? [] : proposals
        guard proposalCards.count <= 2, ownProposals.count <= 1, Set(proposalCards.map(\.id)).count == proposalCards.count else {
            throw LockedInError.unexpectedResponse
        }
        self.init(id: try fields.decode(UUID.self, forKey: .id), createdAt: try fields.decode(String.self, forKey: .createdAt),
                  status: try fields.decode(AtlasStatus.self, forKey: .status),
                  sharedDefinition: try fields.decodeIfPresent(String.self, forKey: .sharedDefinition),
                  candidateVersion: try fields.decode(Int.self, forKey: .candidateVersion),
                  ownFinalApproval: try fields.decode(Bool.self, forKey: .ownFinalApproval),
                  partnerFinalApproval: try fields.decode(Bool.self, forKey: .partnerFinalApproval),
                  proposals: proposalCards, ownSelection: selection,
                  partnerSelection: selection == nil ? nil : try fields.decodeIfPresent(AtlasSelection.self, forKey: .partnerSelection),
                  ownResponse: own, partner: .init(name: info.name, submitted: info.submitted,
                    response: own != nil && info.submitted ? try AtlasResponse(from: peer) : nil))
    }
}

public struct AtlasHistoryEntry: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let definition: String?
    public let sharedAt: String
}

public struct AtlasWord: Decodable, Equatable, Identifiable, Sendable {
    public let key: String
    public let title: String
    public let icon: String
    public let color: String
    public let description: String
    public let mysteryPrompt: String
    public internal(set) var versionCount: Int
    public internal(set) var previousDefinitions: [AtlasHistoryEntry]?
    public internal(set) var chapter: AtlasChapter?
    public var id: String { key }

    func hasSavedChapter(_ id: UUID) -> Bool {
        (chapter?.id == id && chapter?.status == .shared) || (previousDefinitions?.contains { $0.id == id } ?? false)
    }

    static func validKey(_ key: String) -> Bool {
        (1...48).contains(key.utf8.count) && key.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }
}

public struct AtlasWorkspace: Decodable, Equatable, Sendable {
    public internal(set) var words: [AtlasWord]
    public func word(_ key: String) -> AtlasWord? { words.first { $0.key == key } }

    var consistent: Bool {
        Set(words.map(\.key)).count == words.count && words.allSatisfy { word in
            let historyIDs = (word.previousDefinitions ?? []).map(\.id)
            return AtlasWord.validKey(word.key) && word.versionCount >= 0 && Set(historyIDs).count == historyIDs.count
        }
    }
}

public struct AtlasSavedChapter: Decodable, Equatable, Sendable {
    public struct Word: Decodable, Equatable, Sendable {
        public let key: String
        public let title: String
    }
    public struct Partner: Decodable, Equatable, Sendable {
        public let name: String
        public let response: AtlasResponse?
    }
    public let id: UUID
    public let word: Word
    public let createdAt: String
    public let sharedAt: String
    public let sharedDefinition: String?
    public let ownResponse: AtlasResponse?
    public let partner: Partner
}

public enum AtlasAction: Equatable, Sendable {
    case start
    case meaning(AtlasMeaning)
    case heard(String)
    case confirm(responseID: UUID, summary: String, status: AtlasHeardStatus)
    case propose(String)
    case choose(AtlasSelection)
    case resolve(AtlasResolutionKind, version: Int, wording: String)
    case approve(AtlasCandidate)

    var validInput: Bool {
        switch self {
        case .heard(let text), .propose(let text): AtlasText.clean(text) == text
        case .confirm(_, let text, let status): !text.isEmpty && status != .pending
        case .resolve(_, let version, let text): version >= 0 && AtlasText.clean(text, limit: AtlasText.draftLimit) == text
        case .approve(let draft): draft.version > 0 && !draft.definition.isEmpty
        default: true
        }
    }

    func allowed(for word: AtlasWord, chapterID: UUID?) -> Bool {
        guard validInput, word.chapter?.id == chapterID else { return false }
        if self == .start { return word.chapter == nil || word.chapter?.status == .shared }
        guard let chapter = word.chapter else { return false }
        switch self {
        case .start: return false
        case .meaning: return chapter.status == .collecting && chapter.ownResponse == nil
        case .heard: return chapter.canCheckUnderstanding && chapter.ownResponse?.canSummarize == true
        case .confirm(let id, let summary, _):
            guard let peer = chapter.partner.response else { return false }
            return chapter.canCheckUnderstanding && peer.id == id && peer.heardStatus == .pending && peer.heardSummary == summary
        case .propose:
            return (chapter.status.permitsUnderstanding || chapter.status == .proposing) &&
                chapter.bothUnderstood && chapter.ownProposal == nil
        case .choose(let selection):
            guard chapter.status == .choosing, chapter.ownSelection == nil, chapter.bothUnderstood,
                  chapter.ownProposal != nil, chapter.partnerProposal != nil else { return false }
            if case .proposal(let id) = selection { return chapter.proposals.contains { $0.id == id } }
            return true
        case .resolve(let kind, let version, let wording):
            guard chapter.candidateVersion == version, chapter.bothUnderstood else { return false }
            if kind == .revision { return chapter.status == .proposed && chapter.sharedDefinition != wording }
            return chapter.status == .resolving
        case .approve(let reviewed):
            return chapter.status == .proposed && chapter.bothUnderstood && chapter.candidate == reviewed && !chapter.ownFinalApproval
        }
    }

    func confirmed(by chapter: AtlasChapter, previousID: UUID?) -> Bool {
        if self == .start { return chapter.id != previousID }
        guard chapter.id == previousID else { return false }
        switch self {
        case .start: return false
        case .meaning(let meaning): return chapter.ownResponse?.matches(meaning) == true
        case .heard(let summary): return chapter.ownResponse?.heardSummary == summary
        case .confirm(let id, _, let status):
            return chapter.partner.response?.id == id && chapter.partner.response?.heardStatus == status
        case .propose(let wording): return chapter.ownProposal?.definition == wording
        case .choose(let selection): return chapter.ownSelection == selection
        case .resolve(_, let version, let wording): return chapter.candidateVersion > version && chapter.sharedDefinition == wording
        case .approve(let draft): return chapter.candidate == draft && chapter.ownFinalApproval
        }
    }
}

protocol AtlasService: Sendable {
    func writeAtlas(_ action: AtlasAction, key: String, chapterID: UUID?, in relationshipID: UUID, ownerID: String) async throws
    func readSavedAtlasChapter(_ id: UUID, word key: String, in relationshipID: UUID, ownerID: String) async throws -> AtlasSavedChapter
}

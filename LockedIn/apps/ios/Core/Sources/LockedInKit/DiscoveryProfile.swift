import Foundation

public struct DiscoveryProfileAccess: Decodable, Equatable, Sendable {
    public struct Area: Decodable, Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
    }
    public struct Location: Decodable, Hashable, Sendable {
        public let required: Bool
        public let mode: String?
        public let areaId: String?
        public let expiresAt: String?
    }
    struct Matching: Decodable, Equatable, Sendable {
        let required: Bool
        let complete: Bool
        let revision: String?
    }
    struct Photos: Decodable, Equatable, Sendable {
        let enabled: Bool
        let configured: Bool
    }
    public let canDiscover: Bool
    private let canManageProfile: Bool?
    private let discoveryLockedIn: Bool?
    public let areas: [Area]
    public let location: Location?
    let matching: Matching?
    let hasSavedMatchingSettings: Bool?
    let photos: Photos?

    public var canEdit: Bool { canManageProfile ?? canDiscover }
    public var lockedIn: Bool { discoveryLockedIn == true }
    public var worldwide: Bool { location?.mode == "worldwide" }
    public var needsMatching: Bool { matching?.required == true && matching?.complete == false }
    public var requiresMatchingSetup: Bool { matching?.required == true }
    public var canManageMatching: Bool { matching != nil || hasSavedMatchingSettings == true }
    public var canManagePhotos: Bool { photos?.enabled == true && photos?.configured == true }
    public var needsLocation: Bool {
        location?.required == true && (checkExpiresAt.map { $0 <= .now } != false || (!worldwide && location?.areaId == nil))
    }
    public var allowedAreas: [Area] { worldwide ? [.init(id: "nearby", label: "Nearby")] : areas }
    public func label(for area: String) -> String? { allowedAreas.first { $0.id == area }?.label }

    static func sample(lockedIn: Bool) -> Self {
        .init(canDiscover: !lockedIn, canManageProfile: true, discoveryLockedIn: lockedIn,
              areas: [.init(id: "sample-city", label: "Sample City")], location: nil,
              matching: nil, hasSavedMatchingSettings: nil, photos: nil)
    }
}

public struct DiscoveryProfileFields: Codable, Equatable, Sendable {
    public enum Avatar: String, CaseIterable, Codable, Sendable { case initials, spark, sun, moon, leaf }
    public enum Intention: String, CaseIterable, Codable, Sendable {
        case longTerm = "LONG_TERM"
        case openToLongTerm = "OPEN_TO_LONG_TERM"

        public var label: String { self == .longTerm ? "A long-term relationship" : "Open to a long-term relationship" }
    }
    public struct Prompt: Codable, Equatable, Sendable {
        public enum Key: String, CaseIterable, Codable, Sendable {
            case showingUp = "showing_up"
            case sunday
            case caredFor = "cared_for"
            case together, tradition

            public var label: String {
                switch self {
                case .showingUp: "What does showing up for someone look like to you?"
                case .sunday: "A Sunday I’d happily repeat…"
                case .caredFor: "What makes you feel cared for?"
                case .together: "Something I’d love to try together…"
                case .tradition: "A tradition I’d like to start…"
                }
            }
        }
        public var key: Key
        public var answer: String
        public init(key: Key, answer: String) { self.key = key; self.answer = answer }
    }
    struct PhotoPrompt: Codable, Equatable, Sendable {
        let photoId: String
        let key: String
    }
    public struct About: Codable, Equatable, Sendable {
        public enum Pets: String, CaseIterable, Codable, Sendable {
            case have, open, none
            public var label: String {
                switch self { case .have: "Have pets"; case .open: "Open to pets"; case .none: "No pets" }
            }
        }
        public enum FamilyPlans: String, CaseIterable, Codable, Sendable {
            case want, dontWant = "dont_want", open, unsure
            public var label: String {
                switch self {
                case .want: "Want children"
                case .dontWant: "Don’t want children"
                case .open: "Open to children"
                case .unsure: "Still figuring it out"
                }
            }
        }
        public var heightCm: Int?
        public var languages: [String]?
        public var pets: Pets?
        public var familyPlans: FamilyPlans?
        public init() {}
    }

    public var publicName: String
    public var avatarPreset: Avatar
    public var bio: String
    public var intention: Intention
    public var interests: [String]
    public var pace: String?
    public var areaId: String
    public private(set) var photoIds: [String]?
    mutating func selectDiscoveryPhotos(_ ids: [UUID]) {
        let selected = ids.map { $0.uuidString.lowercased() }
        photoIds = selected
        photoPrompts = photoPrompts?.filter { selected.contains($0.photoId.lowercased()) }
    }
    private var promptAnswer: String?
    private var prompts: [Prompt]?
    private(set) var photoPrompts: [PhotoPrompt]?
    public var about: About?

    public var writtenPrompts: [Prompt] {
        get { prompts ?? (promptAnswer.map { [.init(key: .showingUp, answer: $0)] } ?? []) }
        set { prompts = newValue; promptAnswer = nil }
    }

    public init(publicName: String = "", areaId: String = "") {
        self.publicName = publicName
        self.areaId = areaId
        avatarPreset = .leaf
        bio = ""
        intention = .longTerm
        interests = []
    }

    public func prepared(in access: DiscoveryProfileAccess) -> Self? {
        var result = self
        result.publicName = Self.clean(publicName)
        result.bio = Self.clean(bio)
        result.pace = pace.map(Self.clean).flatMap { $0.isEmpty ? nil : $0 }
        result.interests = interests.map(Self.clean)
        if let prompts {
            result.prompts = prompts.map { .init(key: $0.key, answer: Self.clean($0.answer)) }
        }
        if let languages = about?.languages { result.about?.languages = languages.map(Self.clean) }
        let names = result.interests.map { $0.lowercased(with: Locale(identifier: "en_US")) }
        let answers = result.writtenPrompts
        guard access.label(for: areaId) != nil,
              Self.valid(result.publicName, 60, required: true), Self.valid(result.bio, 500),
              Self.valid(result.pace ?? "", 240), result.interests.count <= 5,
              result.interests.allSatisfy({ Self.valid($0, 30, required: true) }),
              Set(names).count == names.count,
              answers.count <= 3, Set(answers.map(\.key)).count == answers.count,
              answers.allSatisfy({ Self.valid($0.answer, 240, required: true) }),
              (result.about?.languages ?? []).count <= 5,
              (result.about?.languages ?? []).allSatisfy({ Self.valid($0, 30, required: true) }),
              result.about?.heightCm.map({ (90...250).contains($0) }) != false else { return nil }
        return result
    }

    private static func clean(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func valid(_ value: String, _ max: Int, required: Bool = false) -> Bool {
        (!required || !value.isEmpty) && value.utf16.count <= max && !value.utf16.contains(0)
    }

    private enum CodingKeys: String, CodingKey {
        case publicName, avatarPreset, bio, intention, interests, pace, areaId, photoIds, promptAnswer, prompts, photoPrompts, about
    }
    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(publicName, forKey: .publicName)
        try fields.encode(avatarPreset, forKey: .avatarPreset)
        try fields.encode(bio, forKey: .bio)
        try fields.encode(intention, forKey: .intention)
        try fields.encode(interests, forKey: .interests)
        try fields.encode(pace, forKey: .pace) // The API requires this key even when nil.
        try fields.encode(areaId, forKey: .areaId)
        try fields.encodeIfPresent(photoIds, forKey: .photoIds)
        try fields.encodeIfPresent(promptAnswer, forKey: .promptAnswer)
        try fields.encodeIfPresent(prompts, forKey: .prompts)
        try fields.encodeIfPresent(photoPrompts, forKey: .photoPrompts)
        try fields.encodeIfPresent(about, forKey: .about)
    }
}

public struct OwnDiscoveryProfile: Decodable, Equatable, Sendable {
    public var draft: DiscoveryProfileFields?
    public var revision: Int
    public var published: DiscoveryProfileFields?
    public var publicationVersion: Int
    public var paused: Bool
    public var adultAttested: Bool
    public let suspended: Bool

    public var requiresWebPhotoReview: Bool {
        guard let draft else { return false }
        return (draft.photoIds ?? []) != (published?.photoIds ?? []) ||
            (draft.photoPrompts ?? []) != (published?.photoPrompts ?? [])
    }
    public var hasUnpublishedChanges: Bool {
        guard var draft else { return false }
        guard var published else { return true }
        // The public response omits empty photo lists and old empty prompt answers.
        draft.substituteEmptyOptionals()
        published.substituteEmptyOptionals()
        return draft != published
    }
    static let empty = Self(draft: nil, revision: 0, published: nil, publicationVersion: 0,
                            paused: false, adultAttested: false, suspended: false)
}

private extension DiscoveryProfileFields {
    mutating func substituteEmptyOptionals() {
        if photoIds?.isEmpty == true { photoIds = nil }
        if promptAnswer?.isEmpty == true { promptAnswer = nil }
        if photoPrompts?.isEmpty == true { photoPrompts = nil }
    }
}

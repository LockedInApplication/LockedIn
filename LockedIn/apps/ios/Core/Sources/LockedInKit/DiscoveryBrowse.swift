import Foundation

public enum DiscoverySearch: Equatable, Sendable {
    case nearby, distance, city(String)
}

public enum DiscoveryBrowseGate: Equatable, Sendable {
    case unavailable, lockedIn, unpublished, paused, matching, location, profileCity
}

public struct DiscoveryDistanceSettings: Decodable, Equatable, Sendable {
    public struct Preference: Decodable, Equatable, Sendable {
        public let maxDistanceMiles: Int
        public let areaLabel: String?
    }
    public let configured: Bool
    public let preference: Preference?
}

public struct DiscoveryCandidate: Identifiable, Decodable, Equatable, Sendable {
    public struct Photo: Identifiable, Decodable, Equatable, Sendable {
        public let id: UUID
        public let width: Int
        public let height: Int
    }
    public struct Recommendation: Decodable, Equatable, Sendable {
        public let sameArea: Bool
        public let sameIntention: Bool
        public let sharedInterests: [String]
    }
    public let id: UUID
    public let fields: DiscoveryProfileFields
    public let photos: [Photo]
    public let recommendation: Recommendation?

    init(id: UUID, fields: DiscoveryProfileFields, photos: [Photo] = [], recommendation: Recommendation? = nil) {
        self.id = id
        self.fields = fields
        self.photos = photos
        self.recommendation = recommendation
    }

    private enum CodingKeys: String, CodingKey { case id, photos, recommendation }

    public init(from decoder: any Decoder) throws {
        let keys = try decoder.container(keyedBy: CodingKeys.self)
        id = try keys.decode(UUID.self, forKey: .id)
        fields = try DiscoveryProfileFields(from: decoder)
        photos = try keys.decodeIfPresent([Photo].self, forKey: .photos) ?? []
        recommendation = try keys.decodeIfPresent(Recommendation.self, forKey: .recommendation)
        guard photos.count <= 3, Set(photos.map(\.id)).count == photos.count,
              photos.allSatisfy({ $0.width > 0 && $0.height > 0 }) else { throw LockedInError.unexpectedResponse }
    }

    public func photoPrompt(for photo: Photo) -> String? {
        switch fields.photoPrompts?.first(where: { UUID(uuidString: $0.photoId) == photo.id })?.key {
        case "story": "The story behind this photo…"
        case "happy_place": "My happy place"
        case "favorite_memory": "A memory I’d relive"
        default: nil
        }
    }
}

public struct DiscoveryCandidatePage: Decodable, Equatable, Sendable {
    public let items: [DiscoveryCandidate]
    public let nextCursor: String?

    var isConsistent: Bool {
        items.count <= 12 && Set(items.map(\.id)).count == items.count &&
            nextCursor.map(Self.validCursor) != false
    }

    static func validCursor(_ value: String) -> Bool {
        (1...512).contains(value.utf8.count) && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
}

public enum DiscoveryReportSource: Hashable, Sendable {
    case profile, photo(UUID)
}

extension DiscoveryProfileAccess {
    var checkExpiresAt: Date? {
        guard location?.required == true, let value = location?.expiresAt else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let time = formatter.date(from: value) { return time }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    func browseGate(profile: OwnDiscoveryProfile, now: Date) -> DiscoveryBrowseGate? {
        if lockedIn { return .lockedIn }
        if !canDiscover || profile.suspended { return .unavailable }
        guard let published = profile.published else { return .unpublished }
        if profile.paused { return .paused }
        if !worldwide && label(for: published.areaId) == nil { return .profileCity }
        if needsMatching { return .matching }
        if location?.required == true {
            guard let expiry = checkExpiresAt, expiry > now,
                  worldwide || location?.areaId.flatMap(label(for:)) != nil else { return .location }
        }
        return nil
    }
}

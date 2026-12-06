import Foundation

public enum DiscoveryMatchGender: String, Codable, CaseIterable, Sendable {
    case woman = "WOMAN", man = "MAN", nonbinary = "NONBINARY", another = "ANOTHER_GENDER"

    public var label: String {
        switch self {
        case .woman: "Woman"
        case .man: "Man"
        case .nonbinary: "Nonbinary"
        case .another: "Another gender"
        }
    }
}

public enum DiscoveryMeetGenders: Codable, Sendable {
    case all, selected([DiscoveryMatchGender])

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if (try? value.decode(String.self)) == "all" { self = .all }
        else { self = .selected(try value.decode([DiscoveryMatchGender].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .all: try value.encode("all")
        case .selected(let genders): try value.encode(genders)
        }
    }
}

public struct DiscoveryMatchPreferences: Decodable, Sendable {
    public struct Settings: Decodable, Sendable {
        public let birthDate: String
        public let gender: DiscoveryMatchGender
        public let meetGenders: DiscoveryMeetGenders
        public let minAge: Int
        public let maxAge: Int?
        public let revision: String
    }
    public let required: Bool
    public let settings: Settings?
    public let requiresBirthDateConfirmation: Bool?
}

public struct DiscoveryMatchingUpdate: Encodable, Sendable {
    private enum Keys: String, CodingKey { case revision, birthDate, gender, meetGenders, minAge, maxAge, confirmBirthDateChange }
    let revision: String?
    let birthDate: String
    let gender: DiscoveryMatchGender
    let meetGenders: DiscoveryMeetGenders
    let minAge: Int
    let maxAge: Int?
    let confirmsBirthday: Bool

    public init(revision: String?, birthDate: String, gender: DiscoveryMatchGender, meet: [DiscoveryMatchGender],
                all: Bool, minAge: Int, maxAge: Int?, confirmsBirthday: Bool) {
        self.revision = revision
        self.birthDate = birthDate
        self.gender = gender
        self.meetGenders = all ? .all : .selected(meet)
        self.minAge = minAge
        self.maxAge = maxAge
        self.confirmsBirthday = confirmsBirthday
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.container(keyedBy: Keys.self)
        try value.encode(revision, forKey: .revision)
        try value.encode(birthDate, forKey: .birthDate)
        try value.encode(gender, forKey: .gender)
        try value.encode(meetGenders, forKey: .meetGenders)
        try value.encode(minAge, forKey: .minAge)
        try value.encode(maxAge, forKey: .maxAge)
        if confirmsBirthday { try value.encode(true, forKey: .confirmBirthDateChange) }
    }
}

public struct DiscoverySearchLocation: Decodable, Sendable {
    public let label: String
    public let token: String
}

public enum DiscoveryPreferenceError: Error, Equatable, Sendable {
    case inaccurateLocation, matchingChanged, birthdayConfirmation, birthdayCooldown, invalidMatching, invalidLocationToken

    public var copy: String {
        switch self {
        case .inaccurateLocation: "Your location wasn’t precise enough. Try again where your iPhone has a clearer signal."
        case .matchingChanged: "Your saved matching preferences changed. Reload them before saving again."
        case .birthdayConfirmation: "Confirm your birthday before continuing."
        case .birthdayCooldown: "You can change your birthday or set up again after the 30-day correction window ends."
        case .invalidMatching: "Check your birthday, who you’re open to meeting, and your age preferences. Discover is for adults 18 and older."
        case .invalidLocationToken: "Search for your location again before saving."
        }
    }
}

public struct DiscoveryPreferencesClient: Sendable {
    let api: LockedInAPI
    let ownerID: String
    private static let matchingPath = "/api/discovery/match-preferences"
    private static let distancePath = "/api/discovery/distance-preferences"

    public func access() async throws -> DiscoveryProfileAccess {
        try await api.discoveryProfileAccess(ownerID: ownerID)
    }

    public func matching() async throws -> DiscoveryMatchPreferences {
        try await reply(Self.matchingPath)
    }

    public func saveMatching(_ update: DiscoveryMatchingUpdate) async throws -> DiscoveryMatchPreferences {
        try await reply(Self.matchingPath, method: "PUT", body: JSONEncoder().encode(update))
    }

    public func removeMatching() async throws -> DiscoveryMatchPreferences {
        try await reply(Self.matchingPath, method: "DELETE")
    }

    public func confirmLocation(latitude: Double, longitude: Double, accuracy: Double) async throws -> DiscoveryProfileAccess.Location {
        guard accuracy.isFinite, (0...5000).contains(accuracy),
              (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            throw DiscoveryPreferenceError.inaccurateLocation
        }
        return try await reply("/api/discovery/location-check", method: "POST",
                               body: JSONEncoder().encode(["latitude": latitude, "longitude": longitude, "accuracyMeters": accuracy]))
    }

    public func distance() async throws -> DiscoveryDistanceSettings {
        try await reply(Self.distancePath)
    }

    public func searchLocations(_ query: String) async throws -> [DiscoverySearchLocation] {
        struct Result: Decodable { let locations: [DiscoverySearchLocation] }
        let response: Result = try await reply(Self.distancePath + "/locations", method: "POST",
                                                body: JSONEncoder().encode(["query": query]))
        return response.locations
    }

    public func saveDistance(miles: Int, token: String?) async throws -> DiscoveryDistanceSettings {
        struct Update: Encodable { let maxDistanceMiles: Int; let locationToken: String? }
        return try await reply(Self.distancePath, method: "PUT",
                               body: JSONEncoder().encode(Update(maxDistanceMiles: miles, locationToken: token)))
    }

    public func removeDistance() async throws -> DiscoveryDistanceSettings {
        try await reply(Self.distancePath, method: "DELETE")
    }

    private func reply<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        try await api.discoveryResponse(path, ownerID: ownerID, method: method, body: body,
                                        purpose: path == Self.matchingPath ? .discoveryMatching : .discoveryBrowse)
    }
}

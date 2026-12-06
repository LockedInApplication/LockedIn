import Foundation

public struct LittlePalSpace: Decodable, Equatable, Sendable {
    public struct Pet: Decodable, Equatable, Sendable {
        public enum Species: String, Decodable, Sendable { case fox = "FOX" }
        public let species: Species
        public let name: String
    }

    public struct Proposal: Decodable, Equatable, Sendable {
        public let day: String
        public let version: Int
        public let yours: Bool
    }

    public let pet: Pet?
    public let startDay: String?
    public let proposal: Proposal?
    public struct AdoptionProposal: Decodable, Equatable, Sendable {
        public let name: String
        public let version: Int
        public let yours: Bool
    }
    private let adoptionRevision: Int?
    public var adoptionVersion: Int? { adoptionRevision }
    public let adoptionProposal: AdoptionProposal?

    private enum CodingKeys: String, CodingKey {
        case pet, startDay, proposal, adoptionProposal
        case adoptionRevision = "adoptionVersion"
    }

    init(pet: Pet?, startDay: String?, proposal: Proposal?, adoptionRevision: Int? = 0,
         adoptionProposal: AdoptionProposal? = nil) {
        self.pet = pet
        self.startDay = startDay
        self.proposal = proposal
        self.adoptionRevision = adoptionRevision
        self.adoptionProposal = adoptionProposal
    }

    static let empty = Self(pet: nil, startDay: nil, proposal: nil)

    var isValid: Bool {
        (pet.map { LittlePalName.normalized($0.name) == $0.name } ?? true) &&
        (adoptionRevision.map { (0...2_000_000_000).contains($0) } ?? true) &&
        (adoptionProposal.map { pet == nil && $0.version == adoptionRevision && $0.version > 0 &&
            LittlePalName.normalized($0.name) == $0.name } ?? true) &&
        (startDay.map { $0 >= LittlePalDayMath.earliestDay && TogetherPlan.parseCalendarDay($0) != nil } ?? true) &&
        (proposal.map { $0.day >= LittlePalDayMath.earliestDay && TogetherPlan.parseCalendarDay($0.day) != nil &&
            (1...2_000_000_000).contains($0.version) } ?? true)
    }
}

public enum LittlePalName {
    public static let limit = 32

    public static func normalized(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf16.count <= limit,
              !name.unicodeScalars.contains(where: { scalar in
                  scalar.properties.generalCategory == .control || scalar.value == 0x2028 || scalar.value == 0x2029
              }) else { return nil }
        return name
    }
}

public enum LittlePalAction: Equatable, Sendable {
    case proposeAdoption(name: String, version: Int)
    case confirmAdoption(version: Int)
    case withdrawAdoption(version: Int)
    case proposeDay(day: String)
    case confirmDay(version: Int)
    case withdrawDay(version: Int)
}

public enum LittlePalDayMath {
    public static let earliestDay = "1900-01-01"
    public static var relationshipCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    public static func relationshipDay(for date: Date) -> String {
        TogetherPlanOrdering.dayKey(date, timeZone: .gmt)
    }

    public static func acceptsStartDay(_ day: String, now: Date = .now) -> Bool {
        day >= earliestDay && day <= relationshipDay(for: now) && TogetherPlan.parseCalendarDay(day) != nil
    }

    public static func scheduledDays(in plans: [TogetherPlan], now: Date = .now,
                                     timeZone: TimeZone = .autoupdatingCurrent) -> [String] {
        let today = TogetherPlanOrdering.dayKey(now, timeZone: timeZone)
        let eligible = plans.compactMap { plan -> String? in
            guard plan.status == .accepted, let day = plan.day, day >= today, plan.calendarDate != nil else { return nil }
            return day
        }
        return Array(Set(eligible).sorted().prefix(3))
    }

    public static func daysUntil(_ day: String, now: Date = .now,
                                 timeZone: TimeZone = .autoupdatingCurrent) -> Int? {
        dayDistance(from: TogetherPlanOrdering.dayKey(now, timeZone: timeZone), to: day)
    }

    public static func daysTogether(since day: String?, now: Date = .now) -> Int? {
        guard let day, acceptsStartDay(day, now: now) else { return nil }
        return dayDistance(from: day, to: relationshipDay(for: now))
    }

    // Convert date-only values in the same UTC calendar before subtracting.
    // That measures day changes, not elapsed 24-hour periods across DST.
    private static func dayDistance(from start: String, to end: String) -> Int? {
        guard let start = TogetherPlan.parseCalendarDay(start), let end = TogetherPlan.parseCalendarDay(end),
              let days = relationshipCalendar.dateComponents([.day], from: start, to: end).day, days >= 0 else { return nil }
        return days
    }
}

public struct LittlePalRoomSummary: Sendable {
    public let nextDate: String?
    public let daysTogether: Int?
    public let needsDateReview: Bool

    public init(space: LittlePalSpace, plans: [TogetherPlan], now: Date = .now,
                timeZone: TimeZone = .autoupdatingCurrent) {
        nextDate = LittlePalDayMath.scheduledDays(in: plans, now: now, timeZone: timeZone).first
        daysTogether = LittlePalDayMath.daysTogether(since: space.startDay, now: now)
        needsDateReview = space.proposal?.yours == false
    }
}

public enum LittlePalGreeting: Equatable, Sendable {
    case animated, still

    public init(reduceMotion: Bool) {
        self = reduceMotion ? .still : .animated
    }
}

import Foundation

public struct TogetherOurWeek: Decodable, Equatable, Sendable {
    public struct Plan: Decodable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        public let completedAt: Date
    }

    public struct Memory: Decodable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        public let sharedAt: Date
        public let envelopeTitle: String?
    }

    public struct Topic: Decodable, Equatable, Sendable {
        public let title: String
        public let discussedAt: Date
    }

    public let startsOn: Date
    public let endsOn: Date
    public let plans: [Plan]
    public let memories: [Memory]
    public let topic: Topic?

    public var isEmpty: Bool { plans.isEmpty && memories.isEmpty && topic == nil }

    init(period: OurWeekPeriod, plans: [Plan], memories: [Memory], topic: Topic?) {
        startsOn = period.start
        endsOn = period.end
        self.plans = plans
        self.memories = memories
        self.topic = topic
    }

    private enum CodingKeys: String, CodingKey { case startsOn, endsOn, plans, memories, topic }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        guard let start = TogetherPlan.parseCalendarDay(try fields.decode(String.self, forKey: .startsOn)),
              let end = TogetherPlan.parseCalendarDay(try fields.decode(String.self, forKey: .endsOn)),
              end == start.addingTimeInterval(6 * OurWeekPeriod.day),
              OurWeekPeriod.calendar.component(.weekday, from: start) == 2 else {
            throw DecodingError.dataCorruptedError(forKey: .startsOn, in: fields, debugDescription: "Expected a Monday–Sunday UTC week.")
        }
        let period = OurWeekPeriod(start: start, end: end)
        let plans = try fields.decode([Plan].self, forKey: .plans)
        let memories = try fields.decode([Memory].self, forKey: .memories)
        let topic = try fields.decodeIfPresent(Topic.self, forKey: .topic)
        guard Set(plans.map(\.id)).count == plans.count, Set(memories.map(\.id)).count == memories.count,
              plans.allSatisfy({ period.contains($0.completedAt) }), memories.allSatisfy({ period.contains($0.sharedAt) }),
              topic.map({ period.contains($0.discussedAt) }) ?? true else {
            throw DecodingError.dataCorruptedError(forKey: .startsOn, in: fields, debugDescription: "Inconsistent weekly highlights.")
        }
        self.init(period: period, plans: plans, memories: memories, topic: topic)
    }
}

struct OurWeekPeriod {
    static let day: TimeInterval = 86_400
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    let start: Date
    let end: Date // inclusive label, at the start of Sunday

    func contains(_ instant: Date) -> Bool { instant >= start && instant < end.addingTimeInterval(Self.day) }

    // Only used to date the offline example. The live week comes from the API.
    static func lastCompleted(at now: Date) -> Self {
        let calendar = Self.calendar
        let sinceMonday = (calendar.component(.weekday, from: now) + 5) % 7
        let monday = calendar.startOfDay(for: now).addingTimeInterval(-Double(sinceMonday) * day)
        return .init(start: monday.addingTimeInterval(-7 * day), end: monday.addingTimeInterval(-day))
    }
}

protocol OurWeekService: Sendable {
    func fetchOurWeek(relationshipID: UUID, ownerID: String) async throws -> TogetherOurWeek
    func readMemoryPhoto(_ id: UUID, size: MemoryPhotoSize, relationshipID: UUID, ownerID: String) async throws -> Data
}

extension LockedInAPI: OurWeekService {
    func fetchOurWeek(relationshipID: UUID, ownerID: String) async throws -> TogetherOurWeek {
        let path = "/api/journey/relationships/\(relationshipID.memoryPathPart)/our-week"
        let data = try await request(path, ownerID: ownerID)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let stamp = try value.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(stamp) { return date }
            return try Date.ISO8601FormatStyle().parse(stamp)
        }
        do { return try decoder.decode(TogetherOurWeek.self, from: data) }
        catch { throw LockedInError.unexpectedResponse }
    }
}

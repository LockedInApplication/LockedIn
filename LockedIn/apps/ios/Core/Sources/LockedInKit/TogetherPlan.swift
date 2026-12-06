import Foundation

public struct TogetherPlan: Identifiable, Decodable, Equatable, Sendable {
    public enum Status: String, Decodable, Sendable {
        case pending = "PENDING", accepted = "ACCEPTED", done = "DONE"
        case passed = "PASSED", withdrawn = "WITHDRAWN", canceled = "CANCELED"
    }

    public let id: UUID
    public let title: String
    public let note: String?
    public let day: String?
    public let completionOpensAt: Date?
    public let status: Status
    public let version: Int
    public let yours: Bool
    public let proposerName: String
    public let resolvedBy: String?
    public internal(set) var hasMemory: Bool

    // A calendar day has no local time zone. Format this value in UTC.
    public var calendarDate: Date? { day.flatMap(Self.parseCalendarDay) }

    public var completionAvailableAt: Date? {
        // Match the web/API fallback for plans recorded before a zone was saved.
        completionOpensAt ?? calendarDate?.addingTimeInterval(12 * 60 * 60)
    }

    public func canComplete(at time: Date) -> Bool {
        status == .accepted && (1...2_000_000_000).contains(version) &&
            (day == nil || calendarDate != nil) && (completionAvailableAt.map { $0 <= time } ?? true)
    }

    init(id: UUID, title: String, note: String?, day: String?, completionOpensAt: Date?,
         status: Status, version: Int, yours: Bool, proposerName: String, resolvedBy: String?, hasMemory: Bool = false) {
        self.id = id
        self.title = title
        self.note = note
        self.day = day
        self.completionOpensAt = completionOpensAt
        self.status = status
        self.version = version
        self.yours = yours
        self.proposerName = proposerName
        self.resolvedBy = resolvedBy
        self.hasMemory = hasMemory
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, note, day, completionOpensAt, status, version, yours, proposerName, resolvedBy, hasMemory
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let day = try fields.decodeIfPresent(String.self, forKey: .day)
        if let day, Self.parseCalendarDay(day) == nil {
            throw DecodingError.dataCorruptedError(forKey: .day, in: fields, debugDescription: "Expected an ISO calendar day.")
        }
        let opensAt: Date?
        if let opening = try fields.decodeIfPresent(String.self, forKey: .completionOpensAt) {
            let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            guard let parsed = (try? iso.parse(opening)) ?? (try? Date.ISO8601FormatStyle().parse(opening)) else {
                throw DecodingError.dataCorruptedError(forKey: .completionOpensAt, in: fields, debugDescription: "Expected a plan completion timestamp.")
            }
            opensAt = parsed
        } else {
            opensAt = nil
        }
        self.init(id: try fields.decode(UUID.self, forKey: .id), title: try fields.decode(String.self, forKey: .title),
                  note: try fields.decodeIfPresent(String.self, forKey: .note), day: day, completionOpensAt: opensAt,
                  status: try fields.decode(Status.self, forKey: .status), version: try fields.decode(Int.self, forKey: .version),
                  yours: try fields.decode(Bool.self, forKey: .yours), proposerName: try fields.decode(String.self, forKey: .proposerName),
                  resolvedBy: try fields.decodeIfPresent(String.self, forKey: .resolvedBy),
                  hasMemory: try fields.decodeIfPresent(Bool.self, forKey: .hasMemory) ?? false)
    }

    public static func parseCalendarDay(_ day: String) -> Date? {
        let utc = TimeZone(secondsFromGMT: 0)!
        guard day.utf8.count == 10, let date = try? Date.ISO8601FormatStyle().parse(day + "T00:00:00Z"),
              TogetherPlanOrdering.dayKey(date, timeZone: utc) == day else { return nil }
        return date
    }
}

public enum TogetherPlanOrdering {
    public static func nextUp(in plans: [TogetherPlan], now: Date = .now,
                              timeZone: TimeZone = .autoupdatingCurrent) -> TogetherPlan? {
        let today = dayKey(now, timeZone: timeZone)
        return plans.filter { $0.status == .accepted && ($0.day.map { $0 >= today } ?? true) }
            .min { ($0.day ?? "9999-99-99") < ($1.day ?? "9999-99-99") }
    }

    public static func agreed(in plans: [TogetherPlan], now: Date = .now,
                              timeZone: TimeZone = .autoupdatingCurrent) -> [TogetherPlan] {
        let today = dayKey(now, timeZone: timeZone)
        func rank(_ day: String?) -> Int { day.map { $0 >= today ? 0 : 2 } ?? 1 }
        return plans.filter { $0.status == .accepted }.sorted {
            (rank($0.day), $0.day ?? "") < (rank($1.day), $1.day ?? "")
        }
    }

    public static func dayKey(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

public struct TogetherPlanDraft: Encodable, Equatable, Sendable {
    public static let earliestDay = "1900-01-01"
    public static let titleLimit = 120
    public static let noteLimit = 600

    public let title: String
    public let note: String?
    public let day: String?
    public let timeZone: String?

    private static let ianaTimeZones = Set(TimeZone.knownTimeZoneIdentifiers + ["UTC", "GMT"])

    public init?(title: String, note: String = "", day: String? = nil, timeZone: TimeZone = .autoupdatingCurrent) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...Self.titleLimit).contains(title.utf16.count), !title.utf16.contains(0),
              note.utf16.count <= Self.noteLimit, !note.utf16.contains(0),
              day.map({ $0 >= Self.earliestDay && TogetherPlan.parseCalendarDay($0) != nil }) ?? true else { return nil }
        self.title = title
        self.note = note.isEmpty ? nil : note
        self.day = day
        self.timeZone = day != nil && Self.ianaTimeZones.contains(timeZone.identifier) ? timeZone.identifier : nil
    }
}

public enum TogetherPlanAction: Equatable, Sendable {
    case accept, counter(TogetherPlanDraft), pass, withdraw, done, undoDone, cancel

    var wireValue: String {
        switch self {
        case .accept: "accept"
        case .counter: "counter"
        case .pass: "pass"
        case .withdraw: "withdraw"
        case .done: "done"
        case .undoDone: "undo-done"
        case .cancel: "cancel"
        }
    }

    // Mirror the web plan policy; the server still checks the state and revision.
    func allows(_ plan: TogetherPlan, at time: Date) -> Bool {
        switch self {
        case .accept, .counter, .pass: plan.status == .pending && !plan.yours
        case .withdraw: plan.status == .pending && plan.yours
        case .done: plan.canComplete(at: time)
        case .undoDone: plan.status == .done
        case .cancel: plan.status == .accepted
        }
    }

    var nextStatus: TogetherPlan.Status {
        switch self {
        case .accept, .undoDone: .accepted
        case .counter: .pending
        case .pass: .passed
        case .withdraw: .withdrawn
        case .done: .done
        case .cancel: .canceled
        }
    }

    func matchesResult(_ plan: TogetherPlan) -> Bool {
        guard plan.status == nextStatus else { return false }
        if case .counter = self { return plan.yours }
        return true
    }
}

enum TogetherPlanCommand: Equatable, Sendable {
    case suggest(TogetherPlanDraft)
    case change(UUID, version: Int, action: TogetherPlanAction)

    var planID: UUID? {
        if case .change(let id, _, _) = self { return id }
        return nil
    }
}

protocol TogetherPlanService: Sendable {
    func writePlan(_ command: TogetherPlanCommand, relationshipID: UUID, ownerID: String, requestID: UUID) async throws -> UUID
}

extension TogetherPlanService {
    func markPlanComplete(_ id: UUID, version: Int, relationshipID: UUID, ownerID: String, requestID: UUID) async throws {
        _ = try await writePlan(.change(id, version: version, action: .done), relationshipID: relationshipID,
                                ownerID: ownerID, requestID: requestID)
    }
}

import Foundation

public struct LittlePalWidgetSnapshot: Codable, Equatable, Sendable {
    public let hasFox: Bool
    public let scheduledDays: [String]
    public let startDay: String?
    public let expiresAt: Date

    public init(hasFox: Bool, scheduledDays: [String], startDay: String?, verifiedAt: Date) {
        self.hasFox = hasFox
        self.scheduledDays = Array(Set(scheduledDays.filter { TogetherPlan.parseCalendarDay($0) != nil }).sorted().prefix(3))
        self.startDay = startDay.flatMap { LittlePalDayMath.acceptsStartDay($0, now: verifiedAt) ? $0 : nil }
        expiresAt = verifiedAt.addingTimeInterval(86400)
    }

    public func isFresh(at date: Date) -> Bool {
        expiresAt.timeIntervalSince(date) > 0 && expiresAt.timeIntervalSince(date) <= 86400
    }

    public func daysTogether(now: Date) -> Int? {
        isFresh(at: now) ? LittlePalDayMath.daysTogether(since: startDay, now: now) : nil
    }

    public func daysUntilPlan(now: Date, timeZone: TimeZone = .autoupdatingCurrent) -> Int? {
        guard isFresh(at: now) else { return nil }
        return scheduledDays.compactMap { LittlePalDayMath.daysUntil($0, now: now, timeZone: timeZone) }.min()
    }
}

public enum LittlePalWidgetLink {
    public static var url: URL { URL(string: "lockedin://little-pal")! }
    public static func matches(_ candidate: URL) -> Bool { candidate.absoluteString == url.absoluteString }
}

public enum LittlePalWidgetCache {
    public static let appGroup = "group.com.lockedinapplication.lockedin.widgets"
    public static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("little-pal-v1.json")
    }

    public static func read() -> LittlePalWidgetSnapshot? {
        guard let url, let bytes = try? Data(contentsOf: url), bytes.count <= 1024 else { return nil }
        return try? JSONDecoder().decode(LittlePalWidgetSnapshot.self, from: bytes)
    }
}

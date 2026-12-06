import Foundation
import Testing
@testable import LockedInKit

@Suite struct LittlePalWidgetTests {
    @Test func snapshotContainsOnlyAllowedFieldsAndExpires() throws {
        let now = try #require(TogetherPlan.parseCalendarDay("2026-12-05"))
        let snapshot = LittlePalWidgetSnapshot(hasFox: true, scheduledDays: ["2026-12-05", "2026-12-06"],
                                               startDay: "2026-12-01", verifiedAt: now)
        let keys = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        #expect(Set(keys.keys) == ["hasFox", "scheduledDays", "startDay", "expiresAt"])
        #expect(snapshot.daysUntilPlan(now: now, timeZone: .gmt) == 0)
        #expect(snapshot.daysTogether(now: now) == 4)
        #expect(snapshot.daysTogether(now: now.addingTimeInterval(-1)) == nil)
        #expect(snapshot.daysUntilPlan(now: now.addingTimeInterval(86400), timeZone: .gmt) == nil)
    }

    @Test func localMidnightAdvancesPendingDatesWithoutAdvancingTheUTCCount() throws {
        let now = try #require(TogetherPlan.parseCalendarDay("2026-12-05"))
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let snapshot = LittlePalWidgetSnapshot(hasFox: true, scheduledDays: ["2026-12-04", "2026-12-07"],
                                               startDay: nil, verifiedAt: now)
        #expect(snapshot.daysUntilPlan(now: now, timeZone: zone) == 0)
        #expect(snapshot.daysUntilPlan(now: now.addingTimeInterval(6 * 3600), timeZone: zone) == 2)
        #expect(snapshot.daysTogether(now: now) == nil)
    }

    @Test func widgetLinkCarriesNoPairInformation() throws {
        #expect(LittlePalWidgetLink.matches(LittlePalWidgetLink.url))
        #expect(!LittlePalWidgetLink.matches(try #require(URL(string: "lockedin://little-pal?pair=123"))))
        #expect(!LittlePalWidgetLink.matches(try #require(URL(string: "https://little-pal"))))
    }
}

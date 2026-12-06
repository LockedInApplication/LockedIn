import Foundation
import Testing
@testable import LockedInKit

struct LittlePalTests {
    @Test func firstNoteHeadlineDistinguishesNewAndEstablishedPairs() throws {
        let json = """
        {"id":"9F31A7E6-AF74-4DCF-A7A2-CB9D51F0500C","isMutuallyLockedIn":true,"partner":{"name":"Sam"},"mutuallyLockedInAt":"2024-03-01T08:00:00.000Z"}
        """
        let pair = try JSONDecoder().decode(WorkspaceOverview.Relationship.self, from: Data(json.utf8))
        #expect(pair.firstNoteHeadline(now: instant("2024-03-01T09:00:00Z")) == "You’re both locked in")
        #expect(pair.firstNoteHeadline(now: instant("2024-03-02T09:00:00Z")) == "Start with a little note")
    }

    @Test func reducedMotionStillGreetsWithoutAnimating() {
        #expect(LittlePalGreeting(reduceMotion: true) == .still)
        #expect(LittlePalGreeting(reduceMotion: false) == .animated)
    }

    private let ny = TimeZone(identifier: "America/New_York")!
    private let spaceID = UUID(uuidString: "9f31a7e6-af74-4dcf-a7a2-cb9d51f0500c")!

    @Test func togetherNoteAlertOpensOnlyItsOwnNote() throws {
        let json = """
        {"id":"43","kind":"TOGETHER_NOTE_LEFT","entityId":"\(spaceID)","title":"Your partner left you a note","readAt":null,"resolvedAt":null}
        """
        let alert = try JSONDecoder().decode(LittlePalAlert.self, from: Data(json.utf8))
        #expect(alert.isActive(in: spaceID))
        #expect(!alert.isActive(in: UUID()))
        #expect(!alert.opensDateSettings)
        #expect(alert.opensTogetherNote)
    }

    @Test func dateAlertTargetsSettingsOnlyInItsOwnActiveRelationship() throws {
        let json = """
        {"id":"42","kind":"LITTLE_PAL_DATE","entityId":"\(spaceID)","title":"Review a date","readAt":null,"resolvedAt":null}
        """
        let alert = try JSONDecoder().decode(LittlePalAlert.self, from: Data(json.utf8))
        #expect(alert.opensDateSettings)
        #expect(alert.isActive(in: spaceID))
        #expect(!alert.isActive(in: UUID()))
        let closed = json.replacingOccurrences(of: "\"resolvedAt\":null", with: "\"resolvedAt\":\"2024-03-01\"")
        let resolved = try JSONDecoder().decode(LittlePalAlert.self, from: Data(closed.utf8))
        #expect(!resolved.isActive(in: spaceID))
    }

    @Test func roomSummarizesOnlyConfirmedDatesAndKeepsPendingReviewVisible() throws {
        let now = instant("2024-03-01T09:00:00Z")
        let pending = try JSONDecoder().decode(LittlePalSpace.self, from: Data(#"{"pet":null,"startDay":null,"proposal":{"day":"2024-02-29","version":7,"yours":false}}"#.utf8))
        let agreed = try JSONDecoder().decode(LittlePalSpace.self, from: Data(#"{"pet":null,"startDay":"2024-02-29","proposal":null}"#.utf8))
        func plan(_ day: String, _ status: TogetherPlan.Status) -> TogetherPlan {
            .init(id: UUID(), title: "Dinner", note: nil, day: day, completionOpensAt: nil,
                  status: status, version: 1, yours: true, proposerName: "A", resolvedBy: nil)
        }
        let draft = LittlePalRoomSummary(space: pending, plans: [plan("2024-03-02", .pending)], now: now, timeZone: ny)
        #expect(draft.nextDate == nil)
        #expect(draft.daysTogether == nil)
        #expect(draft.needsDateReview)
        let confirmed = LittlePalRoomSummary(space: agreed, plans: [plan("2024-03-02", .pending), plan("2024-03-03", .accepted)], now: now, timeZone: ny)
        #expect(confirmed.nextDate == "2024-03-03")
        #expect(confirmed.daysTogether == 1)
        #expect(!confirmed.needsDateReview)
    }

    @Test func usesOnlyEligibleDatedPlans() {
        func plan(_ day: String?, _ state: TogetherPlan.Status) -> TogetherPlan {
            .init(id: UUID(), title: "Private plan", note: "Private notes", day: day, completionOpensAt: nil,
                  status: state, version: 2, yours: true, proposerName: "A", resolvedBy: nil)
        }
        // 03:00 UTC on March 11 is still March 10 in New York after the DST shift.
        let now = instant("2024-03-11T03:00:00Z")
        let plans = [plan(nil, .accepted), plan("2024-03-09", .accepted), plan("2024-03-10", .pending),
                     plan("2024-03-10", .canceled), plan("2024-03-10", .done), plan("2024-03-10", .accepted),
                     plan("2024-03-11", .accepted), plan("2024-03-11", .accepted), plan("2024-03-12", .accepted),
                     plan("2024-03-13", .accepted)]
        #expect(LittlePalDayMath.scheduledDays(in: plans, now: now, timeZone: ny) == ["2024-03-10", "2024-03-11", "2024-03-12"])
        #expect(LittlePalDayMath.scheduledDays(in: [plan(nil, .accepted)], now: now, timeZone: ny).isEmpty)
    }

    @Test func countsCalendarDaysAcrossDSTAndLeapDay() {
        #expect(LittlePalDayMath.daysTogether(since: "2024-02-28", now: instant("2024-03-01T00:01:00Z")) == 2)
        #expect(LittlePalDayMath.daysUntil("2024-03-11", now: instant("2024-03-10T05:00:00Z"), timeZone: ny) == 1)
        #expect(LittlePalDayMath.daysTogether(since: "2024-03-01", now: instant("2024-03-01T00:01:00Z")) == 0)
        #expect(LittlePalDayMath.daysTogether(since: "2024-03-02", now: instant("2024-03-01T00:01:00Z")) == nil)
        #expect(LittlePalDayMath.daysTogether(since: "2025-02-29", now: instant("2025-03-01T00:01:00Z")) == nil)
    }

    @Test func doesNotCountAnUnconfirmedDate() throws {
        let bytes = Data(#"{"pet":{"species":"FOX","name":"Maple"},"startDay":null,"proposal":{"day":"2024-02-29","version":7,"yours":false}}"#.utf8)
        let space = try JSONDecoder().decode(LittlePalSpace.self, from: bytes)
        #expect(space.pet?.name == "Maple")
        #expect(space.proposal?.version == 7)
        #expect(space.proposal?.yours == false)
        #expect(LittlePalDayMath.daysTogether(since: space.startDay, now: instant("2024-03-01T09:00:00Z")) == nil)
    }

    @Test func onlySendsTheReviewedVersionAndAccount() async throws {
        let api = try LockedInAPI(origin: URL(string: "https://lockedin.example")!, send: { req in
            #expect(req.url?.path == "/api/journey/relationships/9f31a7e6-af74-4dcf-a7a2-cb9d51f0500c/little-pal")
            #expect(req.httpMethod == "POST")
            #expect(req.value(forHTTPHeaderField: "X-Together-Owner") == "owner-1")
            #expect(req.value(forHTTPHeaderField: "Origin") == "https://lockedin.example")
            let body = try #require(req.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["version"] as? Int == 7)
            #expect(json["action"] as? String == "confirmDay")
            #expect(Set(json.keys) == ["action", "version"])
            return (Data(#"{"pet":null,"startDay":"2024-02-29","proposal":null}"#.utf8), 200)
        })
        let space = try await api.saveLittlePal(.confirmDay(version: 7), relationshipID: spaceID, ownerID: "owner-1")
        #expect(space.startDay == "2024-02-29")
    }

    @Test @MainActor func doesNotRestoreARevokedSpace() async throws {
        let service = WaitingPalAPI()
        let store = LittlePalStore(service: service, ownerID: "owner-1") { _ in }
        store.allowAccess(in: spaceID)
        let read = Task { await store.load(in: spaceID) }
        await service.waitForRead()
        store.hidePrivateContent()
        let late = try JSONDecoder().decode(LittlePalSpace.self, from: Data(#"{"pet":{"species":"FOX","name":"Maple"},"startDay":"2024-02-29","proposal":null}"#.utf8))
        await service.reply(late)
        await read.value
        #expect(store.data == nil)
        #expect(store.accessibleRelationshipID == nil)
        #expect(store.lastVerifiedAt == nil)
    }

    @Test func sampleRequiresASeparatePartnerChoiceWithoutTouchingTheNetwork() async throws {
        let sample = SampleWorkspace()
        let account = try await sample.signIn(email: "", password: "")
        let pair = try #require(try await sample.overview().relationship?.id)
        let request = try await sample.saveLittlePal(.proposeAdoption(name: "Maple", version: 0), relationshipID: pair, ownerID: account)
        #expect(request.pet == nil)
        #expect(request.adoptionProposal?.name == "Maple")
        await #expect(throws: LockedInError.littlePalChanged) {
            try await sample.saveLittlePal(.confirmAdoption(version: 1), relationshipID: pair, ownerID: account)
        }
        let adopted = try await sample.confirmLittlePalAdoptionAsPartner(1, relationshipID: pair, ownerID: account)
        #expect(adopted.pet?.name == "Maple")
        let pending = try await sample.saveLittlePal(.proposeDay(day: "2024-02-29"), relationshipID: pair, ownerID: account)
        let version = try #require(pending.proposal?.version)
        #expect(pending.startDay == nil)
        await #expect(throws: LockedInError.littlePalChanged) {
            try await sample.saveLittlePal(.confirmDay(version: version), relationshipID: pair, ownerID: account)
        }
        let confirmed = try await sample.confirmLittlePalDayAsPartner(version, relationshipID: pair, ownerID: account)
        #expect(confirmed.startDay == "2024-02-29")
        #expect(confirmed.proposal == nil)
    }

    private func instant(_ raw: String) -> Date { ISO8601DateFormatter().date(from: raw)! }
}

private actor WaitingPalAPI: LittlePalService {
    private var pending: CheckedContinuation<LittlePalSpace, Never>?
    private var listener: CheckedContinuation<Void, Never>?

    func littlePal(relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        await withCheckedContinuation { reply in
            pending = reply
            listener?.resume()
            listener = nil
        }
    }
    func saveLittlePal(_ action: LittlePalAction, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        throw LockedInError.unexpectedResponse
    }
    func waitForRead() async {
        guard pending == nil else { return }
        await withCheckedContinuation { listener = $0 }
    }
    func reply(_ value: LittlePalSpace) { pending?.resume(returning: value); pending = nil }
}

import Foundation
import Testing
@testable import LockedInKit

private let planSite = URL(string: "https://workspace.example.test")!
private let plansPairID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let planID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
private let wrongID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
private let otherID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
private let actionID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
private let plansPath = "/api/journey/relationships/11111111-1111-4111-8111-111111111111/plans/22222222-2222-4222-8222-222222222222"
private let notesPath = "/api/journey/relationships/11111111-1111-4111-8111-111111111111/home-notes"

@Suite struct TogetherPlanTests {
    @Test func nextUpUsesTheLocalCalendarDayAndOnlyAgreedPlans() throws {
        let instant = try Date.ISO8601FormatStyle().parse("2026-12-04T02:00:00Z")
        let east = try #require(TimeZone(identifier: "America/New_York"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let today = try decodePlan(day: "2026-12-03")
        let tomorrow = try decodePlan(id: otherID, day: "2026-12-04")
        let unscheduled = try decodePlan(id: wrongID)
        let pending = try decodePlan(id: actionID, day: "2026-12-03", status: "PENDING")
        let alreadyDone = try decodePlan(id: actionID, day: "2026-12-03", status: "DONE")
        let all = [pending, alreadyDone, unscheduled, tomorrow, today]
        #expect(TogetherPlanOrdering.nextUp(in: all, now: instant, timeZone: east)?.id == planID)
        #expect(TogetherPlanOrdering.nextUp(in: all, now: instant, timeZone: utc)?.id == otherID)
        #expect(TogetherPlanOrdering.agreed(in: all, now: instant, timeZone: utc).map(\.id) == [otherID, wrongID, planID])
        #expect(TogetherPlanOrdering.nextUp(in: [today], now: instant, timeZone: utc) == nil)
    }

    @Test func completionWaitsForTheServerTimeAndUsesItsLegacyFallback() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-12-04T06:00:00Z")
        let scheduled = try decodePlan(day: "2026-12-04", opens: "2026-12-04T07:00:00.000Z")
        let open = try decodePlan(day: "2026-12-04", opens: "2026-12-04T05:00:00.000Z")
        let legacy = try decodePlan(day: "2026-12-04")
        #expect(!scheduled.canComplete(at: now))
        #expect(open.canComplete(at: now))
        #expect(!legacy.canComplete(at: now))
        #expect(legacy.canComplete(at: try Date.ISO8601FormatStyle().parse("2026-12-04T12:00:00Z")))
        #expect(try decodePlan().canComplete(at: now))
        #expect(try !decodePlan(status: "DONE").canComplete(at: now))
    }

    @Test func sendsOnlyAnOwnerBoundVersionedDoneCommand() async throws {
        let fixture = PlansWire()
        let api = try makePlansAPI(fixture)
        try await api.markPlanComplete(planID, version: 7, relationshipID: plansPairID, ownerID: "person-a", requestID: actionID)
        let request = try #require(await fixture.commands.first)
        #expect(request.path == plansPath)
        #expect(request.method == "POST")
        #expect(request.owner == "person-a")
        #expect(request.origin == "https://workspace.example.test")
        #expect(request.payload == .init(action: "done", version: 7, requestId: "55555555-5555-4555-8555-555555555555"))
        #expect(request.fieldNames == ["action", "version", "requestId"])
    }

    @MainActor @Test func openingPlansDoesNotWriteAndCompletionUsesTheRefreshedRecord() async throws {
        let fixture = PlansWire()
        let store = try await signedIn(fixture)
        let plan = try #require(store.plans?.first)
        #expect(plan.status == .accepted)
        #expect(plan.note == "Let’s take the long route.")
        #expect(await fixture.commands.isEmpty)
        await store.completePlan(plan.id, version: plan.version, in: plansPairID)
        #expect(store.plans?.first?.status == .done)
        #expect(store.plans?.first?.version == 8)
        #expect(store.plans?.first?.resolvedBy == "You")
    }

    @MainActor @Test func noMutationUsesAnUnconfirmedSpaceOrDifferentPlanVersion() async throws {
        let fixture = PlansWire()
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: wrongID)
        await store.completePlan(wrongID, version: 7, in: plansPairID)
        await store.completePlan(planID, version: 6, in: plansPairID)
        await fixture.rejectAccess()
        await store.refresh()
        #expect(store.plans == nil)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(await fixture.commands.isEmpty)
    }

    @MainActor @Test func aFutureScheduledPlanCannotBeCompletedOnThisDeviceYet() async throws {
        let fixture = PlansWire()
        await fixture.scheduleFarAhead()
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(store.plans?.first?.status == .accepted)
        #expect(await fixture.commands.isEmpty)
    }

    @MainActor @Test func aLostReplyKeepsTheSameRequestIDWhenRetried() async throws {
        let fixture = PlansWire(mode: .lostReply)
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(store.plans?.first?.status == .accepted)
        #expect(store.planIssue?.error == .connection)
        await store.completePlan(planID, version: 7, in: plansPairID)
        let requests = await fixture.commands
        #expect(requests.count == 2)
        #expect(requests.first?.payload.requestId == requests.last?.payload.requestId)
        #expect(store.plans?.first?.status == .done)
        #expect(store.planIssue == nil)
    }

    @MainActor @Test(arguments: [true, false])
    func completionIsNotShownWithoutAMatchingReceiptAndCurrentServerState(wrongReceipt: Bool) async throws {
        let fixture = PlansWire(mode: wrongReceipt ? .wrongReceipt : .ackWithoutUpdate)
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(store.plans?.first?.status == .accepted)
        #expect(store.planIssue != nil)
    }

    @MainActor @Test func aDoneReplyWithoutAnAdvancedVersionCannotBeDisplayedAsCompleted() async throws {
        let fixture = PlansWire(mode: .unadvancedCompletion)
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(store.plans?.contains { $0.id == planID && $0.status == .done } != true)
        #expect(store.planIssue?.error == .unexpectedResponse)
        await store.refresh()
        #expect(store.plans?.contains { $0.id == planID && $0.status == .done } != true)
    }

    @MainActor @Test func aPlanConflictReloadsWithoutSigningTheUserOutOrWritingAgain() async throws {
        let fixture = PlansWire(mode: .changed)
        let store = try await signedIn(fixture)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(store.overview?.user.id == "person-a")
        #expect(store.plans?.first?.status == .canceled)
        #expect(store.plans?.first?.version == 8)
        #expect(store.planIssue?.error == .planChanged)
        #expect(await fixture.commands.count == 1)
    }

    @MainActor @Test func privatePlansNeedAFreshOverviewAfterTheAppIsCovered() async throws {
        let fixture = PlansWire()
        let store = try await signedIn(fixture)
        store.hidePlans()
        #expect(store.plans == nil)
        await store.completePlan(planID, version: 7, in: plansPairID)
        #expect(await fixture.commands.isEmpty)
        #expect(await store.refresh())
        #expect(store.plans?.first?.id == planID)
        await store.signOut()
        #expect(store.plans == nil)
    }

    @MainActor @Test func aSignInReadStartedBeforeTheAppWasCoveredCannotRevealPlans() async throws {
        let fixture = PlansWire()
        await fixture.holdNextOverview()
        let api = try makePlansAPI(fixture)
        let store = LockedInStore { api }
        let signIn = Task { await store.signIn(email: "avery@example.test", password: "test fixture") }
        await fixture.waitForHeldOverview()
        store.hidePlans()
        await fixture.rejectAccess()
        await fixture.releaseOverview()
        await signIn.value
        #expect(store.plans == nil)
        await store.refresh()
        #expect(store.overview?.user.id == "person-a")
        #expect(store.plans == nil)
    }

    @MainActor @Test func aBlockReceiptAfterSwitchingTabsStillInvalidatesPlans() async throws {
        let fixture = PlansWire()
        let store = try await signedIn(fixture)
        #expect(store.plans?.first?.id == planID)
        let inbox = try #require(store.inbox)
        inbox.open(.init(id: .shared(otherID), partnerName: "Sam", source: .together))
        await inbox.refreshChat()
        try #require(inbox.canUseChat)
        let block = Task { await inbox.blockContact() }
        await fixture.waitForHeldBlock()
        inbox.hidePrivateContent()
        await fixture.releaseBlock()
        await block.value
        #expect(store.plans == nil)
    }

    @MainActor @Test func deniedNotesAccessInvalidatesTheEarlierPlansSnapshot() async throws {
        let fixture = PlansWire()
        let store = try await signedIn(fixture)
        #expect(store.plans?.first?.id == planID)
        await fixture.rejectNotes()
        await store.refresh()
        #expect(store.overview?.relationship?.id == plansPairID)
        #expect(store.notes == nil)
        #expect(store.plans == nil)
    }

    @MainActor @Test func anOldMalformedPlanDoesNotBreakTheRestOfTogether() async throws {
        let fixture = PlansWire()
        await fixture.returnUnknownPlanStatus()
        let store = try await signedIn(fixture)
        #expect(store.overview?.relationship?.isMutuallyLockedIn == true)
        #expect(store.notes != nil)
        #expect(store.plans == nil)
    }

    @MainActor @Test func samplePlansCompleteWithoutARealService() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship)
        let plan = try #require(store.plans?.first(where: { $0.canComplete(at: .now) }))
        await store.completePlan(plan.id, version: plan.version, in: pair.id)
        #expect(store.plans?.first(where: { $0.id == plan.id })?.status == .done)
        await store.signOut()
        await store.openSample()
        #expect(store.plans?.first(where: { $0.id == plan.id })?.status == .accepted)
    }
}

private func makePlansAPI(_ fixture: PlansWire) throws -> LockedInAPI {
    try LockedInAPI(origin: planSite) { try await fixture.load($0) }
}

@MainActor private func signedIn(_ fixture: PlansWire) async throws -> LockedInStore {
    let api = try makePlansAPI(fixture)
    let store = LockedInStore { api }
    await store.signIn(email: "avery@example.test", password: "test fixture")
    return store
}

private func decodePlan(id: UUID = planID, day: String? = nil, opens: String? = nil, status: String = "ACCEPTED") throws -> TogetherPlan {
    try JSONDecoder().decode(TogetherPlan.self, from: Data(row(id: id, day: day, opens: opens, status: status).utf8))
}

private func row(id: UUID = planID, day: String? = nil, opens: String? = nil, status: String, version: Int = 7) -> String {
    let scheduled = day.map { "\"\($0)\"" } ?? "null"
    let available = opens.map { "\"\($0)\"" } ?? "null"
    let resolution = status == "DONE" ? #""You""# : "null"
    return """
        {"id":"\(id.uuidString.lowercased())","title":"Walk together","note":"Let’s take the long route.","day":\(scheduled),
        "completionOpensAt":\(available),"status":"\(status)","version":\(version),"yours":true,"proposerName":"Avery","resolvedBy":\(resolution)}
        """
}

private actor PlansWire {
    enum Mode: Sendable { case normal, lostReply, wrongReceipt, ackWithoutUpdate, unadvancedCompletion, changed }
    struct Payload: Decodable, Equatable {
        let action: String
        let version: Int
        let requestId: String
    }
    struct Command {
        let path: String?
        let method: String?
        let owner: String?
        let origin: String?
        let payload: Payload
        let fieldNames: Set<String>
    }

    private let mode: Mode
    private var status = "ACCEPTED"
    private var version = 7
    private var access = true
    private var notesAccess = true
    private var scheduled = false
    private var pauseOverview = false
    private var resumeOverview: CheckedContinuation<Void, Never>?
    private var onOverviewHeld: CheckedContinuation<Void, Never>?
    private var resumeBlock: CheckedContinuation<Void, Never>?
    private var onBlockHeld: CheckedContinuation<Void, Never>?
    private var appliedID: String?
    private(set) var commands: [Command] = []

    init(mode: Mode = .normal) { self.mode = mode }
    func rejectAccess() { access = false }
    func rejectNotes() { notesAccess = false }
    func scheduleFarAhead() { scheduled = true }
    func returnUnknownPlanStatus() { status = "LEGACY" }
    func holdNextOverview() { pauseOverview = true }
    func waitForHeldOverview() async {
        if resumeOverview != nil { return }
        await withCheckedContinuation { onOverviewHeld = $0 }
    }
    func releaseOverview() {
        resumeOverview?.resume()
        resumeOverview = nil
    }
    func waitForHeldBlock() async {
        if resumeBlock != nil { return }
        await withCheckedContinuation { onBlockHeld = $0 }
    }
    func releaseBlock() {
        resumeBlock?.resume()
        resumeBlock = nil
    }

    func load(_ request: URLRequest) async throws -> (Data, Int) {
        switch request.url?.path {
        case "/api/auth/sign-in/email":
            return response(#"{"user":{"id":"person-a","emailVerified":true}}"#)
        case "/api/journey/overview":
            let plans = access ? "[" + row(day: scheduled ? "2099-10-20" : nil, opens: scheduled ? "2099-10-20T04:00:00.000Z" : nil,
                                           status: status, version: version) + "]" : "null"
            let snapshot = response("""
                {"user":{"id":"person-a","name":"Avery","email":"avery@example.test"},"simplePlans":\(plans),
                "relationship":{"id":"11111111-1111-4111-8111-111111111111","isMutuallyLockedIn":true,"partner":{"name":"Sam"}}}
                """)
            if pauseOverview {
                pauseOverview = false
                await withCheckedContinuation { continuation in
                    resumeOverview = continuation
                    onOverviewHeld?.resume()
                    onOverviewHeld = nil
                }
            }
            return snapshot
        case notesPath:
            return notesAccess ? response(#"{"yours":null,"partner":null}"#) : response(#"{"error":"Notes aren’t available in this space."}"#, 404)
        case "/api/messaging/conversations/44444444-4444-4444-8444-444444444444":
            return response(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444","canChat":true,"partner":{"publicName":"Sam"},"lockIn":{"state":"locked"}}}"#)
        case "/api/messaging/conversations/44444444-4444-4444-8444-444444444444/messages":
            return response(#"{"ownerId":"person-a","value":{"items":[],"nextCursor":null}}"#)
        case "/api/messaging/conversations/44444444-4444-4444-8444-444444444444/block":
            await withCheckedContinuation { continuation in
                resumeBlock = continuation
                onBlockHeld?.resume()
                onBlockHeld = nil
            }
            access = false
            return response(#"{"ownerId":"person-a","value":{"id":"44444444-4444-4444-8444-444444444444"}}"#)
        case "/api/auth/sign-out": return response("{}")
        case plansPath:
            let body = try #require(request.httpBody)
            let input = try JSONDecoder().decode(Payload.self, from: body)
            let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            commands.append(.init(path: request.url?.path, method: request.httpMethod,
                                  owner: request.value(forHTTPHeaderField: "X-Roadmap-Owner"),
                                  origin: request.value(forHTTPHeaderField: "Origin"), payload: input, fieldNames: Set(fields.keys)))
            if mode == .changed {
                status = "CANCELED"
                version = 8
                return response(#"{"error":"This plan changed. Review the latest version before replying."}"#, 409)
            }
            if mode == .wrongReceipt { return response(#"{"id":"33333333-3333-4333-8333-333333333333"}"#) }
            if mode != .ackWithoutUpdate, appliedID != input.requestId {
                status = "DONE"
                if mode != .unadvancedCompletion { version += 1 }
                appliedID = input.requestId
                if mode == .lostReply { throw URLError(.networkConnectionLost) }
            }
            return response(#"{"id":"22222222-2222-4222-8222-222222222222"}"#)
        default: throw LockedInError.unexpectedResponse
        }
    }

    private func response(_ json: String, _ status: Int = 200) -> (Data, Int) { (Data(json.utf8), status) }
}

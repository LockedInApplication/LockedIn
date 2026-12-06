import Foundation
import Testing
@testable import LockedInKit

private let editingPairID = UUID(uuidString: "a5146de0-8076-409e-b34d-04b7f8b340e9")!
private let createdID = UUID(uuidString: "a6146de0-8076-409e-b34d-04b7f8b340e9")!
private let requestID = UUID(uuidString: "a7146de0-8076-409e-b34d-04b7f8b340e9")!
private let origin = URL(string: "https://lockedin.example.test")!
private let createPath = "/api/journey/relationships/\(editingPairID.uuidString.lowercased())/plans"

@Suite struct PlanEditingTests {
    @Test func draftsTrimInputAndValidateTheSameFieldsAsTheWeb() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let draft = try #require(TogetherPlanDraft(title: "  Make dinner\n", note: "  At home  ", day: "2028-02-29", timeZone: zone))
        #expect(draft.title == "Make dinner")
        #expect(draft.note == "At home")
        #expect(draft.timeZone == "America/Los_Angeles")
        #expect(TogetherPlanDraft(title: "  Go ") == nil)
        #expect(TogetherPlanDraft(title: String(repeating: "🤍", count: 61)) == nil)
        #expect(TogetherPlanDraft(title: "Cook together", note: String(repeating: "a", count: 601)) == nil)
        #expect(TogetherPlanDraft(title: "Cook together", day: "1899-12-31") == nil)
        #expect(TogetherPlanDraft(title: "Cook together", day: "2027-02-29") == nil)
        #expect(TogetherPlanDraft(title: "Cook together", note: " \n ")?.note == nil)
        #expect(TogetherPlanDraft(title: "Cook together")?.timeZone == nil)
    }

    @Test func suggestionsAndRepliesUseTheWebPayloadsWithAnOwnerAndRevision() async throws {
        let wire = PlanWriteWire()
        let api = try makeAPI(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        #expect(try await api.writePlan(.suggest(draft), relationshipID: editingPairID, ownerID: "avery", requestID: requestID) == createdID)
        let actions: [(TogetherPlanAction, String)] = [
            (.accept, "accept"), (.counter(draft), "counter"), (.pass, "pass"), (.withdraw, "withdraw"),
            (.done, "done"), (.undoDone, "undo-done"), (.cancel, "cancel"),
        ]
        for (action, _) in actions {
            _ = try await api.writePlan(.change(createdID, version: 3, action: action), relationshipID: editingPairID,
                                        ownerID: "avery", requestID: UUID())
        }
        let calls = await wire.calls
        let create = try #require(calls.first)
        #expect(create.path == createPath)
        #expect(create.payload == .init(requestId: requestID.uuidString.lowercased(), plan: .init(title: "Cook together")))
        #expect(create.keys == ["plan", "requestId"])
        #expect(calls.count == 8)
        #expect(calls.allSatisfy { $0.method == "POST" && $0.owner == "avery" && $0.origin == origin.absoluteString })
        for (call, (_, action)) in zip(calls.dropFirst(), actions) {
            #expect(call.path == "\(createPath)/\(createdID.uuidString.lowercased())")
            #expect(call.payload.action == action)
            #expect(call.payload.version == 3)
            #expect(call.payload.plan?.title == (action == "counter" ? "Cook together" : nil))
            #expect(call.keys == (action == "counter" ? ["action", "plan", "requestId", "version"] : ["action", "requestId", "version"]))
        }
    }

    @MainActor @Test func anUncertainSuggestionRetriesWithTheSameRequestID() async throws {
        let wire = PlanWriteWire(mode: .lostReply)
        let store = try await signIn(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        #expect(await store.suggestPlan(draft, in: editingPairID) == nil)
        #expect(store.planIssue?.error == .connection)
        #expect(store.plans?.isEmpty == true)
        #expect(await store.suggestPlan(draft, in: editingPairID) == createdID)
        #expect(store.plans?.map(\.id) == [createdID])
        #expect(store.planIssue == nil)
        let calls = await wire.calls
        #expect(calls.count == 2)
        #expect(calls.first?.payload.requestId == calls.last?.payload.requestId)
    }

    @MainActor @Test func aNewSuggestionWaitsForConfirmationInTheSharedList() async throws {
        let wire = PlanWriteWire(mode: .ackWithoutUpdate)
        let store = try await signIn(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        #expect(await store.suggestPlan(draft, in: editingPairID) == nil)
        #expect(store.plans?.isEmpty == true)
        #expect(store.planIssue?.error == .unexpectedResponse)
    }

    @MainActor @Test func thePendingLimitIsNotTreatedAsAnAccountChange() async throws {
        let wire = PlanWriteWire(mode: .limit)
        let store = try await signIn(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        #expect(await store.suggestPlan(draft, in: editingPairID) == nil)
        #expect(store.planIssue?.error == .planSuggestionLimit)
        #expect(store.overview?.user.id == "avery")
    }

    @MainActor @Test func accountGuardStillSignsOutOnAnUnrelatedConflict() async throws {
        let wire = PlanWriteWire(mode: .wrongAccount)
        let store = try await signIn(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        #expect(await store.suggestPlan(draft, in: editingPairID) == nil)
        #expect(store.overview == nil)
        #expect(store.plans == nil)
    }

    @MainActor @Test func anOutstandingSuggestionCannotRevealPlansAfterCoveringTheApp() async throws {
        let wire = PlanWriteWire(mode: .pauseWrite)
        let store = try await signIn(wire)
        let draft = try #require(TogetherPlanDraft(title: "Cook together"))
        let pending = Task { await store.suggestPlan(draft, in: editingPairID) }
        await wire.waitForWrite()
        store.hidePlans()
        await wire.releaseWrite()
        #expect(await pending.value == nil)
        #expect(store.plans == nil)
        #expect(await store.suggestPlan(draft, in: editingPairID) == nil)
        #expect(await wire.calls.count == 1)
        #expect(await store.refresh())
        #expect(store.plans?.map(\.id) == [createdID])
    }

    @MainActor @Test func sampleSupportsSuggestionReplyCounterAndCancelWithoutALiveAccount() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let incoming = try #require(store.plans?.first(where: { $0.status == .pending && !$0.yours }))
        let draft = try #require(TogetherPlanDraft(title: "Bake together", note: "Bring the recipe.", day: "2026-11-08"))
        #expect(await store.suggestPlan(draft, in: UUID()) == nil)
        let id = try #require(await store.suggestPlan(draft, in: pair))
        let suggested = try #require(store.plans?.first(where: { $0.id == id }))
        #expect(suggested.yours && suggested.status == .pending && suggested.day == "2026-11-08")
        #expect(await !store.changePlan(id, version: suggested.version, action: .accept, in: pair))
        #expect(await store.changePlan(id, version: suggested.version, action: .withdraw, in: pair))
        #expect(store.plans?.first(where: { $0.id == id })?.status == .withdrawn)
        #expect(await store.changePlan(incoming.id, version: incoming.version, action: .counter(draft), in: pair))
        let counter = try #require(store.plans?.first(where: { $0.id == incoming.id }))
        #expect(counter.yours && counter.status == .pending && counter.version == incoming.version + 1)
        #expect(counter.title == draft.title && counter.note == draft.note)
        #expect(await !store.changePlan(incoming.id, version: incoming.version, action: .accept, in: pair))
        let agreed = try #require(store.plans?.first(where: { $0.status == .accepted && $0.canComplete(at: .now) }))
        #expect(await store.changePlan(agreed.id, version: agreed.version, action: .done, in: pair))
        let done = try #require(store.plans?.first(where: { $0.id == agreed.id && $0.status == .done }))
        #expect(await store.changePlan(done.id, version: done.version, action: .undoDone, in: pair))
        #expect(await store.changePlan(done.id, version: done.version + 1, action: .cancel, in: pair))
        #expect(store.plans?.first(where: { $0.id == done.id })?.status == .canceled)
    }

    @MainActor @Test(arguments: [true, false])
    func incomingSuggestionsCanBeAcceptedOrPassed(accept: Bool) async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let incoming = try #require(store.plans?.first(where: { $0.status == .pending && !$0.yours }))
        #expect(await !store.changePlan(incoming.id, version: incoming.version, action: .withdraw, in: pair))
        #expect(await store.changePlan(incoming.id, version: incoming.version, action: accept ? .accept : .pass, in: pair))
        #expect(store.plans?.first(where: { $0.id == incoming.id })?.status == (accept ? .accepted : .passed))
    }
}

private func makeAPI(_ wire: PlanWriteWire) throws -> LockedInAPI {
    try LockedInAPI(origin: origin) { try await wire.load($0) }
}

@MainActor private func signIn(_ wire: PlanWriteWire) async throws -> LockedInStore {
    let api = try makeAPI(wire)
    let store = LockedInStore { api }
    await store.signIn(email: "avery@example.test", password: "fixture")
    return store
}

private actor PlanWriteWire {
    enum Mode { case success, lostReply, ackWithoutUpdate, limit, wrongAccount, pauseWrite }
    struct Fields: Decodable, Equatable { let title: String }
    struct Input: Decodable, Equatable {
        let requestId: String
        var version: Int? = nil
        var action: String? = nil
        var plan: Fields? = nil
    }
    struct Call {
        let path: String
        let method: String?
        let owner: String?
        let origin: String?
        let payload: Input
        let keys: Set<String>
    }

    private let mode: Mode
    private var created = false
    private var wait: CheckedContinuation<Void, Never>?
    private var paused: CheckedContinuation<Void, Never>?
    private(set) var calls: [Call] = []

    init(mode: Mode = .success) { self.mode = mode }

    func waitForWrite() async {
        if paused == nil { await withCheckedContinuation { wait = $0 } }
    }

    func releaseWrite() { paused?.resume(); paused = nil }

    func load(_ request: URLRequest) async throws -> (Data, Int) {
        let path = try #require(request.url?.path)
        switch path {
        case "/api/auth/sign-in/email":
            return response(#"{"user":{"id":"avery","emailVerified":true}}"#)
        case "/api/journey/overview":
            let rows = created ? """
                [{"id":"\(createdID)","title":"Cook together","status":"PENDING","version":1,"yours":true,"proposerName":"Avery"}]
                """ : "[]"
            return response("""
                {"user":{"id":"avery","email":"avery@example.test","name":"Avery"},"relationship":{"id":"\(editingPairID)",
                "isMutuallyLockedIn":true,"partner":{"name":"Sam"}},"simplePlans":\(rows)}
                """)
        case "/api/journey/relationships/\(editingPairID.uuidString.lowercased())/home-notes":
            return response(#"{"yours":null,"partner":null}"#)
        default:
            guard path == createPath || path.hasPrefix(createPath + "/") else { throw LockedInError.unexpectedResponse }
            let body = try #require(request.httpBody)
            let input = try JSONDecoder().decode(Input.self, from: body)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            calls.append(.init(path: path, method: request.httpMethod, owner: request.value(forHTTPHeaderField: "X-Roadmap-Owner"),
                               origin: request.value(forHTTPHeaderField: "Origin"), payload: input, keys: Set(json.keys)))
            if mode == .limit { return response(#"{"error":"Reply to or withdraw an open suggestion before adding another one."}"#, 409) }
            if mode == .wrongAccount { return response(#"{"error":"Account changed."}"#, 409) }
            if path == createPath && mode != .ackWithoutUpdate { created = true }
            if mode == .lostReply && calls.count == 1 { throw URLError(.networkConnectionLost) }
            if mode == .pauseWrite {
                await withCheckedContinuation { continuation in
                    paused = continuation
                    wait?.resume()
                    wait = nil
                }
            }
            return response("{\"id\":\"\(createdID)\"}", path == createPath ? 201 : 200)
        }
    }

    private func response(_ json: String, _ code: Int = 200) -> (Data, Int) { (Data(json.utf8), code) }
}

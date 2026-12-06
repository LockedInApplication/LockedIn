import Foundation
import Testing
@testable import LockedInKit

private let testCheckInPair = UUID(uuidString: "e1146de0-8076-409e-b34d-04b7f8b340e9")!
private let testCheckInID = UUID(uuidString: "e2146de0-8076-409e-b34d-04b7f8b340e9")!

@Suite struct CheckInTests {
    @Test func answeringDoesNotOptIntoRevealingAnswersOrContext() throws {
        let active = try fixtureSession()
        let draft = try #require(CheckInAnswers(questions: active.questions, answers: ["one": "ok"],
                                                shareKeys: [], contextNotes: ["one": "  Only for me  "], contextShareKeys: ["one"]))
        #expect(draft.shareKeys.isEmpty)
        #expect(draft.contextShareKeys.isEmpty)
        #expect(draft.contextNotes["one"] == "Only for me")
        #expect(CheckInAnswers(questions: active.questions, answers: ["one": "invalid"],
                               shareKeys: ["one"], contextNotes: [:], contextShareKeys: []) == nil)
    }

    @Test func inconsistentRevealFlagsDiscardTheComparisonBeforeItCanBeDisplayed() throws {
        let privateSession = try fixtureSession(ownConsent: true, partnerConsent: false, both: true)
        #expect(privateSession.step == .waitForConsent)
        #expect(privateSession.comparison.isEmpty)
        #expect(privateSession.includedComparison.isEmpty)
        let shared = try fixtureSession(ownConsent: true, partnerConsent: true, both: true)
        #expect(shared.step == .shared)
        #expect(shared.comparison.count == 1)
        #expect(shared.comparison.first?.ownContext == nil)
    }

    @Test func choicesAndExplicitConsentUseTheWebRoutes() async throws {
        let wire = CheckInWire()
        let api = try checkInAPI(wire)
        let review = try #require(try fixtureSession().ownResponse)
        try await api.writeCheckIn(.choose(nil), in: testCheckInPair, ownerID: "avery")
        try await api.writeCheckIn(.save(testCheckInID, review.content), in: testCheckInPair, ownerID: "avery")
        try await api.writeCheckIn(.consent(testCheckInID, review), in: testCheckInPair, ownerID: "avery")
        let writes = await wire.writes
        #expect(writes.map(\.httpMethod) == ["POST", "PUT", "POST"])
        #expect(writes.map(\.url?.path) == [
            "/api/journey/relationships/\(testCheckInPair.uuidString.lowercased())/conversation-choice",
            "/api/journey/sessions/\(testCheckInID.uuidString.lowercased())/responses",
            "/api/journey/sessions/\(testCheckInID.uuidString.lowercased())/reveal",
        ])
        let body = try #require(writes[0].httpBody)
        let pick = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(pick["packKey"] is NSNull)
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "X-Together-Owner") == "avery" })
    }

    @MainActor @Test func aDifferentSavedResponseRequiresAReviewBeforeConsentCanBeSent() async throws {
        let wire = CheckInWire(reviseBeforeWriting: true)
        let api = try checkInAPI(wire)
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture")
        let snapshot = try #require(store.checkIns?.session?.ownResponse)
        #expect(await !store.updateCheckIn(.consent(testCheckInID, snapshot), in: testCheckInPair))
        #expect(await wire.writes.isEmpty)
        #expect(store.checkInIssue == .checkInChanged)
        #expect(store.checkIns?.session?.ownResponse?.content.contextNotes["one"] == "Changed on another device")
    }

    @MainActor @Test func sampleRequiresAMatchedTopicAndTwoSeparateDecisionsToReveal() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        #expect(await store.updateCheckIn(.choose("connection"), in: pair))
        #expect(store.checkIns?.session == nil)
        await store.simulateSampleCheckInPartner()
        let session = try #require(store.checkIns?.session)
        let questions = session.questions
        let choices = Dictionary(uniqueKeysWithValues: questions.map { ($0.key, $0.options[0].value) })
        let first = try #require(questions.first?.key)
        let draft = try #require(CheckInAnswers(questions: questions, answers: choices, shareKeys: [first],
                                                contextNotes: [first: "For both of us"], contextShareKeys: [first]))
        #expect(await store.updateCheckIn(.save(session.id, draft), in: pair))
        let review = try #require(store.checkIns?.session?.ownResponse)
        #expect(await !store.updateCheckIn(.consent(session.id, review), in: pair))
        #expect(store.checkIns?.session?.step == .waitForAnswers)
        await store.simulateSampleCheckInPartner()
        #expect(store.checkIns?.session?.step == .review)
        #expect(await store.updateCheckIn(.consent(session.id, review), in: pair))
        #expect(store.checkIns?.session?.step == .waitForConsent)
        #expect(store.checkIns?.session?.comparison.isEmpty == true)
        await store.simulateSampleCheckInPartner()
        #expect(store.checkIns?.session?.step == .shared)
        #expect(store.checkIns?.session?.comparison.map(\.id) == [first])
        #expect(store.checkIns?.session?.comparison.first?.ownContext == "For both of us")
        #expect(await store.updateCheckIn(.choose("direction"), in: pair))
        await store.simulateSampleCheckInPartner()
        #expect(store.checkIns?.checkInHistory.first?.id == session.id)
        #expect(store.checkIns?.session?.step == .answer)
        store.hidePrivateTogetherContent()
        #expect(store.checkIns == nil)
        #expect(store.overview?.checkInWorkspace == nil)
    }
}

private func checkInAPI(_ wire: CheckInWire) throws -> LockedInAPI {
    try LockedInAPI(origin: URL(string: "https://check-in.example.test")!) { try await wire.load($0) }
}

private func fixtureSession(ownConsent: Bool = false, partnerConsent: Bool = false, both: Bool = false) throws -> CheckInSession {
    try JSONDecoder().decode(CheckInSession.self, from: Data(fixtureJSON(ownConsent: ownConsent, partnerConsent: partnerConsent, both: both).utf8))
}

private func fixtureJSON(ownConsent: Bool = false, partnerConsent: Bool = false, both: Bool = false,
                         revised: Bool = false) -> String {
    """
    {"id":"\(testCheckInID)","topic":"Quality time","packKey":"connection",
    "questions":[{"key":"one","label":"How are you?","helper":"Answer for today.","options":[{"value":"ok","label":"OK"}]}],
    "ownResponse":{"answers":{"one":"ok"},"shareKeys":["one"],"contextShareKeys":[],
                    "contextNotes":\(revised ? #"{"one":"Changed on another device"}"# : "{}"),"revealConsented":\(ownConsent)},
    "partnerState":{"name":"Sam","submitted":true,"revealConsented":\(partnerConsent)},
    "bothRevealed":\(both),"alignment":[{"key":"one","label":"How are you?","ownAnswer":"OK","partnerAnswer":"OK","aligned":true,
        "ownContext":"Not selected","partnerContext":null}]}
    """
}

private actor CheckInWire {
    let reviseBeforeWriting: Bool
    var reads = 0
    private(set) var writes: [URLRequest] = []

    init(reviseBeforeWriting: Bool = false) { self.reviseBeforeWriting = reviseBeforeWriting }

    func load(_ request: URLRequest) throws -> (Data, Int) {
        let path = try #require(request.url?.path)
        if path == "/api/auth/sign-in/email" { return response(#"{"user":{"id":"avery","emailVerified":true}}"#) }
        if path == "/api/journey/overview" {
            reads += 1
            return response("""
                {"user":{"id":"avery","name":"Avery","email":"avery@example.test"},"relationship":{"id":"\(testCheckInPair)",
                "isMutuallyLockedIn":true,"partner":{"name":"Sam"}},"conversationPacks":[{"key":"connection","title":"Quality time",
                "description":"Explore what helps you connect.","questionCount":1}],
                "conversationSelection":{"ownChoice":{"submitted":false,"packKey":null},"partnerChoice":{"submitted":false,"packKey":null,"name":"Sam"}},
                "session":\(fixtureJSON(revised: reviseBeforeWriting && reads > 1)),"checkInHistory":[]}
                """)
        }
        if path.hasSuffix("/home-notes") { return response(#"{"yours":null,"partner":null}"#) }
        writes.append(request)
        if path.hasSuffix("/conversation-choice") { return response(#"{"started":false}"#) }
        if path.hasSuffix("/responses") { return response(fixtureJSON()) }
        if path.hasSuffix("/reveal") { return response(fixtureJSON(ownConsent: true)) }
        throw LockedInError.unexpectedResponse
    }

    func response(_ json: String) -> (Data, Int) { (Data(json.utf8), 200) }
}

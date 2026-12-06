import Foundation
import Testing
@testable import LockedInKit

private let atlasTestPair = UUID(uuidString: "f1146de0-8076-409e-b34d-04b7f8b340e9")!
private let atlasTestChapter = UUID(uuidString: "f2146de0-8076-409e-b34d-04b7f8b340e9")!
private let atlasTestPeer = UUID(uuidString: "f3146de0-8076-409e-b34d-04b7f8b340e9")!

@Suite struct AtlasTests {
    @Test func partnerContentIsNotDecodedBeforeBothMeaningsAreReady() throws {
        let chapter = try JSONDecoder().decode(AtlasChapter.self, from: Data("""
            {"id":"\(atlasTestChapter)","status":"COLLECTING","createdAt":"2026-12-04T12:00:00Z","sharedDefinition":null,
            "candidateVersion":0,"ownFinalApproval":false,"partnerFinalApproval":false,"proposals":[],"ownSelection":null,
            "partnerSelection":{"mode":"BLEND","proposalId":null},"ownResponse":null,
            "partnerResponse":{"submitted":true,"name":"Sam","id":"\(atlasTestPeer)","definition":"Private partner response",
                "example":"Private example","notMeaning":"Private boundary","heardSummary":null,"heardStatus":null}}
            """.utf8))
        #expect(chapter.partner.submitted)
        #expect(chapter.partner.response == nil)
        #expect(chapter.partnerSelection == nil)
    }

    @Test func approvalAndRevisionUseTheServerVersionAndNeverSubmitPrivateTextWithApproval() async throws {
        let wire = AtlasTestWire()
        let site = URL(string: "https://atlas.example.test")!
        let api = try LockedInAPI(origin: site) { await wire.load($0) }
        let candidate = AtlasCandidate(version: 7, definition: "Listen first and make a little space.")
        try await api.writeAtlas(.approve(candidate), key: "support", chapterID: atlasTestChapter, in: atlasTestPair, ownerID: "avery")
        try await api.writeAtlas(.resolve(.revision, version: 7, wording: "Listen first and ask what helps."),
                                 key: "support", chapterID: atlasTestChapter, in: atlasTestPair, ownerID: "avery")
        let requests = await wire.requests
        #expect(requests.count == 2)
        let base = "/api/journey/atlas/\(atlasTestChapter.uuidString.lowercased())/shared-definition"
        #expect(requests.map(\.url?.path) == [base + "/approve", base + "/resolve"])
        #expect(requests.map(\.httpMethod) == ["POST", "PUT"])
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Together-Owner") == "avery" })
        let approval = try object(requests[0])
        let revision = try object(requests[1])
        #expect(Set(approval.keys) == ["candidateVersion"])
        #expect(approval["candidateVersion"] as? Int == 7)
        #expect(revision["expectedVersion"] as? Int == 7 && revision["kind"] as? String == "REVISION")
    }

    @MainActor @Test func sampleAtlasRequiresBothApprovalsAgainAfterARevisionAndKeepsEarlierChapters() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let key = "support"
        #expect(await store.updateAtlas(.start, key: key, chapterID: nil, in: pair))
        let chapterID = try #require(store.atlas?.word(key)?.chapter?.id)
        let wording = try #require(AtlasMeaning(definition: "Care looks like listening first.", example: "When you took a walk with me.",
                                              notMeaning: "It does not mean fixing everything."))
        #expect(await store.updateAtlas(.meaning(wording), key: key, chapterID: chapterID, in: pair))
        #expect(store.atlas?.word(key)?.chapter?.partner.response == nil)
        #expect(await !store.updateAtlas(.propose("Not ready yet."), key: key, chapterID: chapterID, in: pair))
        await store.simulateSampleAtlasPartner(key: key)
        #expect(await store.updateAtlas(.heard("You want me to listen and ask what helps."), key: key, chapterID: chapterID, in: pair))
        await store.simulateSampleAtlasPartner(key: key)
        let summary = try #require(store.atlas?.word(key)?.chapter?.partner.response)
        let heard = try #require(summary.heardSummary)
        let confirm = AtlasAction.confirm(responseID: summary.id, summary: heard, status: .confirmed)
        #expect(await store.updateAtlas(confirm, key: key, chapterID: chapterID, in: pair))
        #expect(await store.updateAtlas(.propose("We listen before offering advice."), key: key, chapterID: chapterID, in: pair))
        await store.simulateSampleAtlasPartner(key: key)
        #expect(await store.updateAtlas(.choose(.blend), key: key, chapterID: chapterID, in: pair))
        await store.simulateSampleAtlasPartner(key: key)
        #expect(store.atlas?.word(key)?.chapter?.status == .resolving)
        #expect(await store.updateAtlas(.resolve(.blend, version: 0, wording: "Listen, then ask how to help."),
                                        key: key, chapterID: chapterID, in: pair))
        let first = try #require(store.atlas?.word(key)?.chapter?.candidate)
        #expect(await store.updateAtlas(.approve(first), key: key, chapterID: chapterID, in: pair))
        #expect(store.atlas?.word(key)?.chapter?.status == .proposed)
        #expect(await store.updateAtlas(.resolve(.revision, version: first.version, wording: "Listen, then ask what would help most."),
                                        key: key, chapterID: chapterID, in: pair))
        #expect(store.atlas?.word(key)?.chapter?.ownFinalApproval == false)
        #expect(await !store.updateAtlas(.approve(first), key: key, chapterID: chapterID, in: pair))
        let second = try #require(store.atlas?.word(key)?.chapter?.candidate)
        #expect(await store.updateAtlas(.approve(second), key: key, chapterID: chapterID, in: pair))
        await store.simulateSampleAtlasPartner(key: key)
        #expect(store.atlas?.word(key)?.chapter?.status == .shared)
        #expect(await store.updateAtlas(.start, key: key, chapterID: chapterID, in: pair))
        let saved = try await store.readSavedAtlasChapter(chapterID, key: key, in: pair)
        #expect(saved.sharedDefinition == second.definition)
        #expect(saved.partner.response != nil)
        store.hidePrivateTogetherContent()
        #expect(store.atlas == nil)
        await #expect(throws: LockedInError.spaceUnavailable) {
            try await store.readSavedAtlasChapter(chapterID, key: key, in: pair)
        }
    }

    @MainActor @Test func anApprovalReviewsTheLatestServerDraftBeforeSending() async throws {
        let wire = AtlasReviewWire()
        let api = try LockedInAPI(origin: URL(string: "https://atlas.example.test")!) { try await wire.load($0) }
        let store = LockedInStore { api }
        await store.signIn(email: "avery@example.test", password: "fixture")
        let first = try #require(store.atlas?.word("support")?.chapter?.candidate)
        #expect(first.version == 1)
        #expect(await !store.updateAtlas(.approve(first), key: "support", chapterID: atlasTestChapter, in: atlasTestPair))
        #expect(store.atlasIssue == .atlasChanged)
        #expect(store.atlas?.word("support")?.chapter?.candidate?.version == 2)
        #expect(await wire.writes == 0)
    }
}

private func object(_ request: URLRequest) throws -> [String: Any] {
    let body = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
}

private actor AtlasTestWire {
    private(set) var requests: [URLRequest] = []

    func load(_ request: URLRequest) -> (Data, Int) {
        requests.append(request)
        return request.url?.path.hasSuffix("/approve") == true
            ? (Data(#"{"approved":true,"complete":false}"#.utf8), 200)
            : (Data(#"{"saved":true}"#.utf8), 200)
    }
}

private actor AtlasReviewWire {
    var reads = 0
    private(set) var writes = 0

    func load(_ request: URLRequest) throws -> (Data, Int) {
        let path = try #require(request.url?.path)
        if path.hasSuffix("/sign-in/email") {
            return reply(#"{"user":{"id":"avery","emailVerified":true}}"#)
        }
        if path.hasSuffix("/home-notes") {
            return reply(#"{"yours":null,"partner":null}"#)
        }
        guard path == "/api/journey/overview" else {
            writes += 1
            return reply(#"{"approved":true}"#)
        }
        reads += 1
        let wording = reads == 1 ? "Listen before helping." : "Listen first, then ask what helps."
        return reply("""
            {"user":{"id":"avery","email":"avery@example.test","name":"Avery"},"relationship":{"id":"\(atlasTestPair)",
             "isMutuallyLockedIn":true,"partner":{"name":"Sam"}},"atlas":{"words":[{"key":"support","title":"Support","icon":"✦",
             "color":"coral","description":"Discover what care means to each of you.","mysteryPrompt":"Name a moment.","versionCount":0,
             "chapter":{"id":"\(atlasTestChapter)","status":"PROPOSED","createdAt":"2026-12-04T12:00:00Z","sharedDefinition":"\(wording)",
             "candidateVersion":\(reads),"ownFinalApproval":false,"partnerFinalApproval":false,"proposals":[],"ownSelection":null,
             "ownResponse":{"id":"\(atlasTestPair)","definition":"Care is listening.","example":"When we sat together.",
             "notMeaning":"It is not guessing.","heardSummary":"You want to feel heard.","heardStatus":"CONFIRMED"},
             "partnerResponse":{"submitted":true,"name":"Sam","id":"\(atlasTestPeer)","definition":"Care is hearing me.",
             "example":"When you listened.","notMeaning":"It is not fixing it.","heardSummary":"You want me to listen.","heardStatus":"CONFIRMED"}}}]}}
            """)
    }

    private func reply(_ json: String) -> (Data, Int) { (Data(json.utf8), 200) }
}

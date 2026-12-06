import Foundation
import Testing
@testable import LockedInKit

private let discoveryFixtureOrigin = URL(string: "https://profiles.example.test")!

@Suite struct DiscoveryProfileTests {
    @MainActor @Test func savingIsPrivateAndOnlyExplicitAdultConsentCanPublish() async throws {
        let wire = DiscoveryProfileWire()
        let store = try profileStore(wire)
        await store.load()
        var fields = DiscoveryProfileFields(publicName: "  Avery   Brooks ", areaId: "sample-city")
        fields.bio = "A quiet café.\nA long walk."
        fields.interests = [" cooking  ", "Old   films"]
        #expect(await store.saveDraft(fields, revision: 0))
        #expect(store.profile?.published == nil)
        #expect(store.profile?.draft?.publicName == "Avery Brooks")
        #expect(store.profile?.draft?.bio == "A quiet café. A long walk.")
        #expect(store.profile?.draft?.interests == ["cooking", "Old films"])

        store.begin(.publish)
        let cancelled = try #require(store.confirmation)
        #expect(await !store.confirm(cancelled))
        store.cancelConfirmation()
        #expect(await !store.confirm(cancelled, adultAttested: true))
        #expect(await wire.writes.count == 1)
        #expect(store.profile?.published == nil)

        store.begin(.publish)
        let accepted = try #require(store.confirmation)
        #expect(await store.confirm(accepted, adultAttested: true))
        #expect(await !store.confirm(accepted, adultAttested: true))
        #expect(store.profile?.published == store.profile?.draft)
        let writes = await wire.writes
        #expect(writes.map(\.httpMethod) == ["PUT", "POST"])
        #expect(writes.map { $0.url?.path } == ["/api/discovery/profile", "/api/discovery/profile/publish"])
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "X-Discovery-Owner") == "avery" })
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "Origin") == discoveryFixtureOrigin.absoluteString })
        #expect(writes.allSatisfy { $0.value(forHTTPHeaderField: "Cache-Control") == "no-store" })
        let saved = try dictionary(writes[0])
        #expect(saved["revision"] as? Int == 0)
        #expect(saved["pace"] is NSNull)
        let published = try dictionary(writes[1])
        #expect(published["draftRevision"] as? Int == 1)
        #expect(published["adultAttested"] as? Bool == true)
    }

    @MainActor @Test func pauseAndResumeNeverPublishUnreviewedDraftEdits() async throws {
        let wire = DiscoveryProfileWire(published: .init(publicName: "Avery", areaId: "sample-city"))
        let store = try profileStore(wire)
        await store.load()
        var draft = try #require(store.profile?.draft)
        draft.bio = "A new introduction, still private."
        #expect(await store.saveDraft(draft, revision: 1))
        store.begin(.pause)
        let pause = try #require(store.confirmation)
        #expect(await store.confirm(pause))
        #expect(store.profile?.paused == true)
        store.begin(.resume)
        let resume = try #require(store.confirmation)
        #expect(await store.confirm(resume))
        #expect(store.profile?.paused == false)
        #expect(store.profile?.publicationVersion == 1)
        #expect(store.profile?.published?.bio == "")
        #expect(store.profile?.draft?.bio == "A new introduction, still private.")
        let writes = await wire.writes
        #expect(writes.suffix(2).allSatisfy { $0.url?.path == "/api/discovery/profile/visibility" })
        #expect(try dictionary(writes[1])["paused"] as? Bool == true)
        #expect(try dictionary(writes[2])["paused"] as? Bool == false)
    }

    @MainActor @Test func ifLockInChangesDuringConfirmationResumeDoesNotSendAWrite() async throws {
        let wire = DiscoveryProfileWire(published: .init(publicName: "Avery", areaId: "sample-city"), paused: true)
        let store = try profileStore(wire)
        await store.load()
        store.begin(.resume)
        let accepted = try #require(store.confirmation)
        await wire.lockIn()
        #expect(await !store.confirm(accepted))
        #expect(store.issue == .discoveryProfileUnavailable)
        #expect(store.profile?.paused == true)
        #expect(store.access?.lockedIn == true)
        #expect(!store.canBegin(.resume))
        #expect(await wire.writes.isEmpty)
    }

    @MainActor @Test func staleSaveKeepsAccountOpenAndChangedDraftCannotBePublishedFromOldReview() async throws {
        let wire = DiscoveryProfileWire()
        let store = try profileStore(wire)
        await store.load()
        let draft = DiscoveryProfileFields(publicName: "My draft", areaId: "sample-city")
        #expect(await store.saveDraft(draft, revision: 0))
        store.begin(.publish)
        let pending = try #require(store.confirmation)
        await wire.editOnWeb(.init(publicName: "Web draft", areaId: "sample-city"))
        #expect(await !store.confirm(pending, adultAttested: true))
        #expect(store.issue == .discoveryProfileChanged)
        #expect(store.profile?.draft?.publicName == "Web draft")
        await wire.editOnWeb(.init(publicName: "Newer web draft", areaId: "sample-city"))
        #expect(await !store.saveDraft(draft, revision: 2))
        #expect(store.issue == .discoveryProfileChanged)
        #expect(await wire.writes.map(\.httpMethod) == ["PUT", "PUT"])
        await store.load()
        #expect(store.profile?.draft?.publicName == "Newer web draft")
        #expect(store.profile?.published == nil)
    }

    @MainActor @Test func aTextEditPreservesWebPhotoOrderPhotoPromptsAndOlderWrittenPrompt() async throws {
        let fields = try JSONDecoder().decode(DiscoveryProfileFields.self, from: Data(#"""
        {"publicName":"Avery","avatarPreset":"leaf","bio":"Older bio","intention":"LONG_TERM",
        "interests":[],"pace":null,"areaId":"sample-city",
        "photoIds":["989235d9-d93c-410e-846f-09763a39fdfe"],"promptAnswer":"Being there.",
        "photoPrompts":[{"photoId":"989235d9-d93c-410e-846f-09763a39fdfe","key":"happy_place"}],
        "about":{"heightCm":174,"familyPlans":"open"}}
        """#.utf8))
        let wire = DiscoveryProfileWire(published: fields, paused: true)
        let store = try profileStore(wire)
        await store.load()
        var edit = try #require(store.profile?.draft)
        edit.bio = "New bio"
        #expect(await store.saveDraft(edit, revision: 1))
        let write = try #require(await wire.writes.first)
        let saved = try dictionary(write)
        #expect(saved["photoIds"] as? [String] == fields.photoIds)
        #expect((saved["photoPrompts"] as? [[String: String]])?.first?["key"] == "happy_place")
        #expect(saved["promptAnswer"] as? String == "Being there.")
        #expect((saved["about"] as? [String: Any])?["heightCm"] as? Int == 174)
        #expect(store.canBegin(.publish))
        // Unreviewed photo changes can be saved on the web, but this app does not publish them.
        await wire.editOnWeb(.init(publicName: "Avery", areaId: "sample-city"))
        await store.load()
        #expect(store.profile?.requiresWebPhotoReview == true)
        #expect(!store.canBegin(.publish))
    }

    @MainActor @Test func coveringCancelsConsentAndAChangedAccountClearsPrivateData() async throws {
        let wire = DiscoveryProfileWire(published: .init(publicName: "Avery", areaId: "sample-city"), paused: true)
        var failure: LockedInError?
        let store = try profileStore(wire) { failure = $0 }
        await store.load()
        store.begin(.resume)
        let pending = try #require(store.confirmation)
        store.hidePrivateContent()
        #expect(await !store.confirm(pending))
        #expect(store.profile == nil)
        await wire.changeAccount()
        await store.load()
        #expect(store.profile == nil && store.access == nil)
        #expect(failure == .accountChanged)
        #expect(await wire.writes.isEmpty)
    }

    @MainActor @Test func theOfflinePairedSampleStaysPausedAfterLeavingUntilResumeIsConfirmed() async throws {
        let workspace = LockedInStore { throw LockedInError.invalidOrigin }
        await workspace.openSample()
        let store = try #require(workspace.discoveryProfile)
        await store.load()
        #expect(store.profile?.paused == true)
        #expect(!store.canBegin(.resume))
        let pair = try #require(workspace.overview?.relationship?.id)
        workspace.beginLeaveTogether(in: pair)
        let leave = try #require(workspace.leaveConfirmation)
        #expect(await workspace.confirmLeaveTogether(leave))
        await store.load()
        #expect(store.profile?.paused == true)
        #expect(store.canBegin(.resume))
    }

    @Test func validationUsesSupportedCitiesAndCaseInsensitiveUniqueInterests() {
        let access = DiscoveryProfileAccess.sample(lockedIn: false)
        var fields = DiscoveryProfileFields(publicName: "Avery", areaId: "somewhere-else")
        #expect(fields.prepared(in: access) == nil)
        fields.areaId = "sample-city"
        fields.interests = ["Walks", "  walks "]
        #expect(fields.prepared(in: access) == nil)
        fields.interests = ["Walks"]
        fields.publicName = String(repeating: "🌿", count: 31)
        #expect(fields.prepared(in: access) == nil)
        fields.publicName = "Avery"
        #expect(fields.prepared(in: access) != nil)
    }
}

@MainActor private func profileStore(_ wire: DiscoveryProfileWire, failure: @escaping @MainActor (LockedInError) async -> Void = { _ in }) throws -> DiscoveryProfileStore {
    let api = try LockedInAPI(origin: discoveryFixtureOrigin) { try await wire.load($0) }
    return .init(service: api, ownerID: "avery", onSessionFailure: failure)
}

private func dictionary(_ request: URLRequest) throws -> [String: Any] {
    let bytes = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
}

private actor DiscoveryProfileWire {
    private var profile: OwnDiscoveryProfile
    private var lockedIn = false
    private var owner = "avery"
    private(set) var writes: [URLRequest] = []

    init(published: DiscoveryProfileFields? = nil, paused: Bool = false) {
        let version = published == nil ? 0 : 1
        profile = .init(draft: published, revision: version, published: published, publicationVersion: version,
                        paused: paused, adultAttested: published != nil, suspended: false)
    }

    func lockIn() { lockedIn = true }
    func changeAccount() { owner = "another-account" }
    func editOnWeb(_ fields: DiscoveryProfileFields) { profile.draft = fields; profile.revision += 1 }

    func load(_ request: URLRequest) throws -> (Data, Int) {
        switch (request.httpMethod, request.url?.path) {
        case ("GET", "/api/discovery/me"):
            return try reply(["canManageProfile": true, "canDiscover": !lockedIn, "discoveryLockedIn": lockedIn,
                              "areas": [["id": "sample-city", "label": "Sample City"]]])
        case ("GET", "/api/discovery/profile"):
            break
        case ("PUT", "/api/discovery/profile"):
            writes.append(request)
            let json = try dictionary(request)
            guard json["revision"] as? Int == profile.revision else {
                return (Data(#"{"error":"Your draft changed. Reload before publishing or saving."}"#.utf8), 409)
            }
            profile.draft = try JSONDecoder().decode(DiscoveryProfileFields.self, from: #require(request.httpBody))
            profile.revision += 1
        case ("POST", "/api/discovery/profile/publish"):
            writes.append(request)
            let json = try dictionary(request)
            guard json["draftRevision"] as? Int == profile.revision, json["adultAttested"] as? Bool == true else {
                throw LockedInError.unexpectedResponse
            }
            profile.published = profile.draft
            profile.publicationVersion += 1
            profile.adultAttested = true
        case ("POST", "/api/discovery/profile/visibility"):
            writes.append(request)
            let json = try dictionary(request)
            profile.paused = try #require(json["paused"] as? Bool)
        default: throw LockedInError.unexpectedResponse
        }
        return try reply(["revision": profile.revision, "publicationVersion": profile.publicationVersion,
                          "paused": profile.paused, "suspended": profile.suspended, "adultAttested": profile.adultAttested,
                          "draft": encode(profile.draft), "published": encode(profile.published)])
    }

    private func encode(_ fields: DiscoveryProfileFields?) throws -> Any {
        guard let fields else { return NSNull() }
        return try JSONSerialization.jsonObject(with: JSONEncoder().encode(fields))
    }

    private func reply(_ value: [String: Any]) throws -> (Data, Int) {
        (try JSONSerialization.data(withJSONObject: ["ownerId": owner, "value": value]), 200)
    }
}

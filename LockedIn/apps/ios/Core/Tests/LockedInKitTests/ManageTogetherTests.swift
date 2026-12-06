import Foundation
import Testing
@testable import LockedInKit

private let leavePair = UUID(uuidString: "ab146de0-8076-409e-b34d-04b7f8b340e9")!
private let leaveChat = UUID(uuidString: "ab246de0-8076-409e-b34d-04b7f8b340e9")!
private let unrelatedChat = UUID(uuidString: "ab346de0-8076-409e-b34d-04b7f8b340e9")!
private let leaveAlias = UUID(uuidString: "ab446de0-8076-409e-b34d-04b7f8b340e9")!
private let leaveSite = URL(string: "https://leave.example.test")!

@Suite struct ManageTogetherTests {
    @MainActor @Test func stayOrCancelDoesNotWriteAndTheOldConfirmationCannotBeReused() async throws {
        let wire = LeaveWire()
        let store = try await signInToManage(wire)
        store.beginLeaveTogether(in: leavePair)
        let confirmation = try #require(store.leaveConfirmation)
        #expect(await wire.leaves.isEmpty)
        store.cancelLeaveTogether()
        #expect(await !store.confirmLeaveTogether(confirmation))
        #expect(store.overview?.relationship?.id == leavePair)
        #expect(await wire.leaves.isEmpty)
    }

    @MainActor @Test func theConfirmationCannotLeaveADifferentOrAlreadyEndedSpace() async throws {
        let wire = LeaveWire()
        let store = try await signInToManage(wire)
        store.beginLeaveTogether(in: UUID())
        #expect(store.leaveConfirmation == nil)
        store.beginLeaveTogether(in: leavePair)
        let confirmation = try #require(store.leaveConfirmation)
        await wire.endFromOtherDevice()
        #expect(await !store.confirmLeaveTogether(confirmation))
        #expect(await wire.leaves.isEmpty)
        #expect(store.overview?.relationship == nil)
    }

    @MainActor @Test func confirmedLeaveRemovesOnlyTheLinkedChatEvenAfterAnOlderListReturns() async throws {
        let wire = LeaveWire(staleReadAfterLeave: true)
        let store = try await signInToManage(wire)
        let inbox = try #require(store.inbox)
        await inbox.refreshInbox()
        let linked = try #require(inbox.listing?.threads.first { $0.id == .shared(leaveChat) })
        inbox.open(linked)
        inbox.draft = "An unsent message"
        store.beginLeaveTogether(in: leavePair)
        let confirmation = try #require(store.leaveConfirmation)
        #expect(await store.confirmLeaveTogether(confirmation))
        #expect(store.leftTogether)
        #expect(store.overview?.relationship == nil)
        #expect(store.notes == nil && store.plans == nil && store.atlas == nil && store.checkIns == nil)
        #expect(inbox.selected == nil && inbox.draft.isEmpty)
        #expect(!inbox.canOpen(.shared(leaveChat)) && !inbox.canOpen(.discovery(leaveAlias)))
        await inbox.refreshInbox()
        #expect(inbox.listing?.threads.map(\.id) == [.shared(unrelatedChat)])
        #expect(inbox.canOpen(.shared(unrelatedChat)))
        let writes = await wire.leaves
        #expect(writes.count == 1)
        let request = try #require(writes.first)
        #expect(request.url?.path == "/api/journey/relationships/\(leavePair.uuidString.lowercased())/leave")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Together-Owner") == "avery")
        #expect(request.value(forHTTPHeaderField: "Origin") == leaveSite.absoluteString)
    }

    @MainActor @Test func aLostAcknowledgementChecksTheServerWithoutRepeatingLeave() async throws {
        let wire = LeaveWire(loseAcknowledgement: true)
        let store = try await signInToManage(wire)
        store.beginLeaveTogether(in: leavePair)
        let confirmation = try #require(store.leaveConfirmation)
        #expect(await store.confirmLeaveTogether(confirmation))
        #expect(store.leftTogether)
        #expect(await wire.leaves.count == 1)
    }

    @MainActor @Test func sampleLeaveDoesNotReachTheLiveServiceAndCoverCancelsUnconfirmedIntent() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        store.beginLeaveTogether(in: pair)
        let first = try #require(store.leaveConfirmation)
        store.hidePrivateTogetherContent()
        #expect(await !store.confirmLeaveTogether(first))
        #expect(store.overview?.relationship?.id == pair)
        await store.refresh()
        store.beginLeaveTogether(in: pair)
        let second = try #require(store.leaveConfirmation)
        #expect(await store.confirmLeaveTogether(second))
        #expect(store.overview?.relationship == nil)
        #expect(store.leftTogether && store.isSample)
    }
}

@MainActor private func signInToManage(_ wire: LeaveWire) async throws -> LockedInStore {
    let api = try LockedInAPI(origin: leaveSite) { try await wire.load($0) }
    let store = LockedInStore { api }
    await store.signIn(email: "avery@example.test", password: "fixture")
    return store
}

private actor LeaveWire {
    let staleReadAfterLeave: Bool
    let loseAcknowledgement: Bool
    var ended = false
    private(set) var leaves: [URLRequest] = []

    init(staleReadAfterLeave: Bool = false, loseAcknowledgement: Bool = false) {
        self.staleReadAfterLeave = staleReadAfterLeave
        self.loseAcknowledgement = loseAcknowledgement
    }

    func endFromOtherDevice() { ended = true }

    func load(_ request: URLRequest) throws -> (Data, Int) {
        let path = try #require(request.url?.path)
        switch path {
        case "/api/auth/sign-in/email": return response(#"{"user":{"id":"avery","emailVerified":true}}"#)
        case "/api/journey/overview":
            let showsPair = !ended || staleReadAfterLeave
            let relationship = showsPair
                ? "{\"id\":\"\(leavePair)\",\"isMutuallyLockedIn\":true,\"partner\":{\"name\":\"Sam\"}}" : "null"
            let conversation = showsPair ? "\"\(leaveChat)\"" : "null"
            let linked = showsPair
                ? "{\"conversationId\":\"\(leaveChat)\",\"discoveryConnectionId\":\"\(leaveAlias)\",\"partner\":{\"publicName\":\"Sam\"}}," : ""
            return response("""
                {"user":{"id":"avery","email":"avery@example.test","name":"Avery"},"relationship":\(relationship),
                 "messaging":{"enabled":true,"conversationId":\(conversation)},
                 "directChats":[\(linked){"conversationId":"\(unrelatedChat)","partner":{"publicName":"Jules"}}],"simplePlans":[]}
                """)
        case "/api/discovery/me":
            return response(#"{"ownerId":"avery","value":{"canDiscover":false,"chatEnabled":false}}"#)
        case "/api/journey/relationships/\(leavePair.uuidString.lowercased())/home-notes":
            return response(#"{"yours":null,"partner":null}"#)
        case "/api/journey/relationships/\(leavePair.uuidString.lowercased())/leave":
            leaves.append(request)
            ended = true
            if loseAcknowledgement { throw URLError(.networkConnectionLost) }
            return response(#"{"left":true}"#)
        default: throw LockedInError.unexpectedResponse
        }
    }

    func response(_ json: String) -> (Data, Int) { (Data(json.utf8), 200) }
}

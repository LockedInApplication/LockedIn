import Foundation
import Testing
@testable import LockedInKit

private let origin = URL(string: "https://workspace.example.test")!
let pairID = UUID(uuidString: "7da74369-aa9e-4407-8ed6-a1f95486268a")!

@Test func sendsExistingEmailSignInWithoutAnyCredentialsInTheURL() async throws {
    let api = try LockedInAPI(origin: origin, send: { request in
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://workspace.example.test/api/auth/sign-in/email")
        #expect(request.timeoutInterval >= 65 && request.timeoutInterval <= 120)
        #expect(request.value(forHTTPHeaderField: "Origin") == "https://workspace.example.test")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: body) == [
            "email": "ava@example.test", "password": "fixture-password"
        ])
        return (Data(#"{"user":{"id":"person-a","emailVerified":true},"token":"ignored"}"#.utf8), 200)
    })
    #expect(try await api.signIn(email: "  ava@example.test  ", password: "fixture-password") == "person-a")
}

@Test func writesTheExistingPrivateNoteContract() async throws {
    let api = try LockedInAPI(origin: origin, send: { request in
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/api/journey/relationships/7da74369-aa9e-4407-8ed6-a1f95486268a/home-notes")
        #expect(request.value(forHTTPHeaderField: "Origin") == "https://workspace.example.test")
        #expect(request.value(forHTTPHeaderField: "X-Together-Owner") == "person-a")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        let body = try #require(request.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: body) == ["text": "See you soon."])
        return (Data(#"{"yours":{"text":"See you soon.","updatedAt":"2026-12-04T20:00:00.000Z"},"partner":null}"#.utf8), 200)
    })
    let notes = try await api.share(" See you soon.\n", relationshipID: pairID, ownerID: "person-a")
    #expect(notes.yours?.text == "See you soon.")
    #expect(notes.partner == nil)
}

@Test func decodesOnlyTheNeededWorkspaceFields() async throws {
    let api = try LockedInAPI(origin: origin, send: { request in
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/api/journey/overview")
        #expect(request.timeoutInterval >= 65 && request.timeoutInterval <= 120)
        return (Data(#"{"user":{"id":"person-a","email":"ava@example.test","name":"Ava"},"pendingInvites":[],"relationship":{"id":"7da74369-aa9e-4407-8ed6-a1f95486268a","isMutuallyLockedIn":true,"partner":{"name":"Sam","email":"sam@example.test"}}}"#.utf8), 200)
    })
    let overview = try await api.overview()
    #expect(overview.user.name == "Ava")
    #expect(overview.relationship?.id == pairID)
    #expect(overview.relationship?.partner.name == "Sam")
    #expect(overview.relationship?.isMutuallyLockedIn == true)
}

@Test func rejectsInsecureOrAmbiguousAPIOriginsBeforeSendingAnything() {
    for address in ["http://workspace.example.test", "https://user@workspace.example.test", "https://workspace.example.test/login", "https://workspace.example.test?mode=demo"] {
        #expect(throws: LockedInError.invalidOrigin) {
            try LockedInAPI(origin: URL(string: address)!, send: { _ in
                Issue.record("Invalid origin must never be contacted")
                return (Data(), 500)
            })
        }
    }
}

@Test func handlesExpiredSessionsUnverifiedAccountsAndOwnerConflicts() async throws {
    let verification = try LockedInAPI(origin: origin, send: { _ in
        (Data(#"{"code":"EMAIL_NOT_VERIFIED"}"#.utf8), 403)
    })
    await #expect(throws: LockedInError.emailNotVerified) {
        try await verification.signIn(email: "ava@example.test", password: "fixture-password")
    }
    let expired = try LockedInAPI(origin: origin, send: { _ in (Data(), 401) })
    await #expect(throws: LockedInError.sessionExpired) { try await expired.overview() }
    let conflict = try LockedInAPI(origin: origin, send: { _ in (Data(), 409) })
    await #expect(throws: LockedInError.accountChanged) {
        try await conflict.notes(relationshipID: pairID, ownerID: "person-a")
    }
}

@Test func validatesNoteAtTheServerBoundary() async throws {
    #expect(NoteText.normalized(String(repeating: "🌱", count: 140))?.utf16.count == 280)
    #expect(NoteText.normalized(String(repeating: "🌱", count: 141)) == nil)
    let api = try LockedInAPI(origin: origin, send: { _ in
        Issue.record("Invalid drafts must never be transmitted")
        return (Data(), 500)
    })
    for text in [" \n", "Hi\u{0} Sam", String(repeating: "🌱", count: 141)] {
        await #expect(throws: LockedInError.invalidNote) {
            try await api.share(text, relationshipID: pairID, ownerID: "person-a")
        }
    }
}

@Test func rejectsAResponseThatDoesNotContainTheNotesContract() async throws {
    let api = try LockedInAPI(origin: origin, send: { _ in (Data(#"{"error":"Unexpected"}"#.utf8), 200) })
    await #expect(throws: LockedInError.unexpectedResponse) {
        try await api.notes(relationshipID: pairID, ownerID: "person-a")
    }
}

import Foundation
import Testing
@testable import LockedInKit

@Test func chatAccountPhotoRequestIsScopedAndOwnerBound() async throws {
    let id = try #require(UUID(uuidString: "709fcd86-5434-40ba-b24d-88a39ed0c00d"))
    let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { request in
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/api/profile/account-photo/chat/709fcd86-5434-40ba-b24d-88a39ed0c00d")
        #expect(request.value(forHTTPHeaderField: "X-Profile-Owner") == "viewer")
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        return (Data(), 204)
    }
    #expect(try await api.accountPhoto(.chat(.shared(id)), ownerID: "viewer") == nil)
}

@Test func accountPhotoRejectsNonJPEGResponse() async throws {
    let api = try LockedInAPI(origin: URL(string: "https://example.test")!) { _ in (Data("bad response".utf8), 200) }
    await #expect(throws: LockedInError.unexpectedResponse) {
        try await api.accountPhoto(.own, ownerID: "viewer")
    }
}

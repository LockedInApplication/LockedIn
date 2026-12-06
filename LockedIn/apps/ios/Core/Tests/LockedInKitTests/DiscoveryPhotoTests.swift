import Foundation
import Testing
@testable import LockedInKit

@Test func onlyApprovedPhotosCanBePublished() throws {
    let photos = try JSONDecoder().decode(DiscoveryOwnPhotos.self, from: Data(#"""
    {"items":[{"id":"989235d9-d93c-410e-846f-09763a39fdfe","state":"APPROVED","reason":"Approved","decisionRevision":1,"canAppeal":false},{"id":"989235d9-d93c-410e-846f-09763a39fdff","state":"NEEDS_REVIEW","reason":"Waiting","decisionRevision":1,"canAppeal":false}],"draftIds":[],"publishedIds":[]}
    """#.utf8))
    #expect(photos.approves(["989235d9-d93c-410e-846f-09763a39fdfe"]))
    #expect(!photos.approves(["989235d9-d93c-410e-846f-09763a39fdff"]))
    #expect(!photos.approves(["989235d9-d93c-410e-846f-09763a39fdfd"]))
}

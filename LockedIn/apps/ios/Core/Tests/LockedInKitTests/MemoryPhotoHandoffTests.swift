import Foundation
import Testing
@testable import LockedInKit

@Suite struct MemoryPhotoHandoffTests {
    private let original = MemoryPhotoHandoff.Session(ownerID: "owner", relationshipID: UUID(), accessID: UUID())

    @Test func aSystemPhotoPromptSuspendsTheDraftAndAllowsTheSameSpaceToResume() {
        var handoff = MemoryPhotoHandoff(session: original)
        handoff.deactivate(choosingPhoto: true)
        #expect(handoff.session == nil)
        let refreshed = MemoryPhotoHandoff.Session(ownerID: original.ownerID,
                                                   relationshipID: original.relationshipID, accessID: UUID())
        let restored = handoff.revalidate(refreshed)
        #expect(restored)
        #expect(handoff.session == refreshed)
    }

    @Test func leavingTheAppDuringThePickerDiscardsTheDraft() {
        var handoff = MemoryPhotoHandoff(session: original)
        handoff.deactivate(choosingPhoto: true)
        handoff.discard()
        let restored = handoff.revalidate(original)
        #expect(!restored)
        #expect(handoff.session == nil)
    }

    @Test func anInterruptionWithoutAnOpenPickerDiscardsTheDraft() {
        var handoff = MemoryPhotoHandoff(session: original)
        handoff.deactivate(choosingPhoto: false)
        let restored = handoff.revalidate(original)
        #expect(!restored)
        #expect(handoff.session == nil)
    }

    @Test(arguments: [true, false])
    func thePickerCannotResumeAgainstADifferentAccountOrSpace(changedAccount: Bool) {
        var handoff = MemoryPhotoHandoff(session: original)
        handoff.deactivate(choosingPhoto: true)
        let other = MemoryPhotoHandoff.Session(ownerID: changedAccount ? "another owner" : original.ownerID,
                                              relationshipID: changedAccount ? original.relationshipID : UUID(), accessID: UUID())
        let restored = handoff.revalidate(other)
        #expect(!restored)
        #expect(handoff.session == nil)
    }

    @Test func aNewAccessTokenWithoutAPhotoPromptDoesNotRestoreAnOldDraft() {
        var handoff = MemoryPhotoHandoff(session: original)
        let replaced = MemoryPhotoHandoff.Session(ownerID: original.ownerID,
                                                  relationshipID: original.relationshipID, accessID: UUID())
        let restored = handoff.revalidate(replaced)
        #expect(!restored)
        #expect(handoff.session == nil)
    }
}

import Foundation
import Testing
@testable import LockedInKit

@Suite struct MemoryEnvelopeTuckTests {
    private let envelopeID = UUID()

    @Test func aBatchStillInLoosePhotosDoesNotShowACompletedTuck() {
        let loose = TogetherMemory(id: UUID(), title: "Still loose", sourcePlanID: nil, calendarDate: nil, yours: true)
        #expect(MemoryEnvelopeTuck(envelopeID: envelopeID, photoIDs: [loose.id], gallery: [loose]) == nil)
    }

    @Test func onlyPhotosConfirmedInTheRequestedEnvelopeAreCelebrated() {
        let first = photo(in: envelopeID)
        let second = photo(in: envelopeID)
        let elsewhere = photo(in: UUID())
        #expect(MemoryEnvelopeTuck(envelopeID: envelopeID, photoIDs: [first.id, elsewhere.id],
                                  gallery: [first, second, elsewhere]) == nil)
        let cue = MemoryEnvelopeTuck(envelopeID: envelopeID, photoIDs: [second.id, first.id], gallery: [first, second])
        #expect(cue?.photoIDs == [second.id, first.id])
        #expect(cue?.envelopeID == envelopeID)
    }

    @Test func aTuckMovesThePrintIntoThePocketBeforeTheHandWithdraws() {
        let incoming = MemoryEnvelopeTuckPose(progress: 0)
        let holding = MemoryEnvelopeTuckPose(progress: 0.43)
        let released = MemoryEnvelopeTuckPose(progress: 0.72)
        let resting = MemoryEnvelopeTuckPose(progress: 1)
        #expect(incoming.printY < holding.printY)
        #expect(holding.printY < released.printY)
        #expect(released.printY == resting.printY)
        #expect(holding.handOpacity > 0.5)
        #expect(resting.handX > released.handX)
        #expect(resting.handOpacity == 0)
    }

    @Test func aTuckHoldsItsEndpointsWhenTheAnimationClockRunsPastThem() {
        #expect(MemoryEnvelopeTuckPose(progress: -1) == MemoryEnvelopeTuckPose(progress: 0))
        #expect(MemoryEnvelopeTuckPose(progress: 2) == MemoryEnvelopeTuckPose(progress: 1))
    }

    private func photo(in envelopeID: UUID) -> TogetherMemory {
        .init(id: UUID(), title: "Shared photo", sourcePlanID: nil, calendarDate: nil, yours: true, envelopeID: envelopeID)
    }
}

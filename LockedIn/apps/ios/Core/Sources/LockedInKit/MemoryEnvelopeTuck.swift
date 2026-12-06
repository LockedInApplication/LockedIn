import Foundation

/// A cue can only be built from a gallery that already shows the saved filing.
public struct MemoryEnvelopeTuck: Sendable {
    public let envelopeID: UUID
    public let photoIDs: [UUID]

    public init?(envelopeID: UUID, photoIDs: [UUID], gallery: [TogetherMemory]) {
        let filed = Set(gallery.lazy.filter { $0.envelopeID == envelopeID }.map(\.id))
        let requested = Set(photoIDs)
        guard !photoIDs.isEmpty, requested.count == photoIDs.count, requested.isSubset(of: filed) else { return nil }
        self.envelopeID = envelopeID
        self.photoIDs = photoIDs
    }
}

/// Coordinates relative to the paper illustration. The hand approaches, holds
/// the print while it moves into the pocket, then releases and withdraws.
public struct MemoryEnvelopeTuckPose: Equatable, Sendable {
    public static let duration: TimeInterval = 1.08
    public let printX: Double
    public let printY: Double
    public let printAngle: Double
    public let handX: Double
    public let handY: Double
    public let handOpacity: Double

    public init(progress: Double) {
        let progress = progress.isFinite ? progress : 1
        let reach = Self.ease(progress / 0.17)
        let slide = Self.ease((progress - 0.17) / 0.51)
        let withdraw = Self.ease((progress - 0.70) / 0.30)
        printX = 0.52 - slide * 0.04
        printY = 0.24 + slide * 0.23
        printAngle = -13 + slide * 6
        handX = printX + 0.121 + (1 - reach) * 0.21 + withdraw * 0.33
        handY = printY - 0.19 - (1 - reach) * 0.12 - withdraw * 0.16
        handOpacity = min(1, reach * 2.5) * (1 - Self.ease((progress - 0.76) / 0.24))
    }

    private static func ease(_ fraction: Double) -> Double {
        let clamped = min(1, max(0, fraction))
        return clamped * clamped * (3 - 2 * clamped)
    }
}

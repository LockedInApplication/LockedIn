import Foundation

public enum MemoryEnvelopeTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case clay = "CLAY", olive = "OLIVE", linen = "LINEN", slate = "SLATE"

    public var id: Self { self }
    public var label: String {
        switch self {
        case .clay: "Terracotta"
        case .olive: "Olive"
        case .linen: "Linen"
        case .slate: "Blue hour"
        }
    }
}

public struct MemoryEnvelope: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let day: String?
    public let tone: MemoryEnvelopeTone
    public let coverPhotoID: UUID?
    public let captions: [MemoryCaption]

    public var calendarDate: Date? { day.flatMap(TogetherPlan.parseCalendarDay) }

    private enum CodingKeys: String, CodingKey {
        case id, title, day, tone, captions
        case coverPhotoID = "coverPhotoId"
    }
}

public struct MemoryEnvelopeFields: Equatable, Sendable {
    public let title: String
    public let day: String?
    public let tone: MemoryEnvelopeTone

    public init(title: String, day: String?, tone: MemoryEnvelopeTone) {
        self.title = title
        self.day = day
        self.tone = tone
    }

    func validated() throws -> Self {
        guard let title = MemoryText.normalized(title, limit: 65),
              day.map({ $0 >= "1900-01-01" && TogetherPlan.parseCalendarDay($0) != nil }) ?? true else {
            throw LockedInError.invalidMemoryEdit
        }
        return .init(title: title, day: day, tone: tone)
    }
}

public struct MemoryCaption: Decodable, Equatable, Identifiable, Sendable {
    public let text: String
    public let yours: Bool
    public var id: Bool { yours }
}

public struct MemoryPoint: Equatable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) { self.x = x; self.y = y }
    var isOnPhoto: Bool { (0...10_000).contains(x) && (0...10_000).contains(y) }
}

public struct MemoryPin: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let x: Int
    public let y: Int
    public let notes: [MemoryNote]
}

public struct MemoryNote: Decodable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let yours: Bool
    public let text: String?
    public let voiceDurationMs: Int?
    public let updatedAt: String
}

public enum MemoryNotePart: String, Sendable {
    case text, voice
    func exists(in note: MemoryNote) -> Bool {
        switch self {
        case .text: note.text != nil
        case .voice: note.voiceDurationMs != nil
        }
    }
}

public enum MemoryNoteDraft: Equatable, Sendable {
    case text(String), voice(MemoryVoiceClip)

    func validated() throws -> Self {
        switch self {
        case .text(let raw):
            guard let text = MemoryText.normalized(raw, limit: 220) else { throw LockedInError.invalidMemoryEdit }
            return .text(text)
        case .voice: return self
        }
    }

    func matches(_ note: MemoryNote) -> Bool {
        switch self {
        case .text(let text): note.text == text
        case .voice(let clip): note.voiceDurationMs == clip.durationMs
        }
    }
}

public enum MemoryText {
    public static func normalized(_ text: String, limit: Int) -> String? {
        let clean = MessageText.trimmed(text)
        guard !clean.isEmpty, clean.utf16.count <= limit, !clean.utf16.contains(0) else { return nil }
        return clean
    }
}

struct MemoryGallery: Decodable, Equatable, Sendable {
    let photos: [TogetherMemory]
    let envelopes: [MemoryEnvelope]

    func photo(_ id: UUID) -> TogetherMemory? { photos.first { $0.id == id } }
    func envelope(_ id: UUID) -> MemoryEnvelope? { envelopes.first { $0.id == id } }
    func pin(_ id: UUID, on photoID: UUID) -> MemoryPin? { photo(photoID)?.pins.first { $0.id == id } }

    var isConsistent: Bool {
        let planIDs = photos.compactMap(\.sourcePlanID)
        let envelopeIDs = Set(envelopes.map(\.id))
        return Set(photos.map(\.id)).count == photos.count && Set(planIDs).count == planIDs.count &&
            envelopeIDs.count == envelopes.count &&
            photos.allSatisfy { photo in
                (photo.envelopeID.map { envelopeIDs.contains($0) } ?? true) &&
                Set(photo.pins.map(\.id)).count == photo.pins.count &&
                photo.pins.allSatisfy { pin in
                    MemoryPoint(x: pin.x, y: pin.y).isOnPhoto &&
                    Set(pin.notes.map(\.id)).count == pin.notes.count &&
                    Set(pin.notes.map(\.yours)).count == pin.notes.count
                }
            } &&
            envelopes.allSatisfy { envelope in
                Set(envelope.captions.map(\.yours)).count == envelope.captions.count &&
                (envelope.day == nil || envelope.calendarDate != nil)
            }
    }
}

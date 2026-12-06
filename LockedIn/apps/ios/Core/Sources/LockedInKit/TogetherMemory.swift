import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct TogetherMemory: Decodable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let sourcePlanID: UUID?
    public let calendarDate: Date?
    public let yours: Bool
    public let envelopeID: UUID?
    public let pins: [MemoryPin]

    init(id: UUID, title: String, sourcePlanID: UUID?, calendarDate: Date?, yours: Bool,
         envelopeID: UUID? = nil, pins: [MemoryPin] = []) {
        self.id = id
        self.title = title
        self.sourcePlanID = sourcePlanID
        self.calendarDate = calendarDate
        self.yours = yours
        self.envelopeID = envelopeID
        self.pins = pins
    }

    public static let titleLimit = 80

    public static func normalizedTitle(_ title: String) -> String? {
        let trimmed = MessageText.trimmed(title)
        guard !trimmed.isEmpty, !trimmed.utf16.contains(0), trimmed.utf16.count <= titleLimit else { return nil }
        return trimmed
    }

    public static func title(forPlan title: String) -> String {
        let trimmed = MessageText.trimmed(title)
        var units = Array(trimmed.utf16.prefix(titleLimit))
        if let last = units.last, (0xd800...0xdbff).contains(last) { units.removeLast() }
        return normalizedTitle(String(decoding: units, as: UTF16.self)) ?? "A memory together"
    }

    private enum CodingKeys: String, CodingKey { case id, title, sourcePlanId, day, yours, envelopeId, pins }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let day = try fields.decodeIfPresent(String.self, forKey: .day)
        let date = day.flatMap(TogetherPlan.parseCalendarDay)
        if day != nil, date == nil {
            throw DecodingError.dataCorruptedError(forKey: .day, in: fields, debugDescription: "Expected an ISO calendar day.")
        }
        self.init(id: try fields.decode(UUID.self, forKey: .id), title: try fields.decode(String.self, forKey: .title),
                  sourcePlanID: try fields.decodeIfPresent(UUID.self, forKey: .sourcePlanId), calendarDate: date,
                  yours: try fields.decode(Bool.self, forKey: .yours),
                  envelopeID: try fields.decodeIfPresent(UUID.self, forKey: .envelopeId),
                  pins: try fields.decode([MemoryPin].self, forKey: .pins))
    }
}

/// Only the re-encoded JPEG is kept for preview and sharing. Never upload the
/// asset's original filename, container, EXIF, location, or other metadata.
public struct PreparedMemoryPhoto: Sendable {
    public let jpeg: Data
    private static let stillTypes: Set<String> = [
        UTType.jpeg.identifier, UTType.png.identifier, UTType.heic.identifier, UTType.heif.identifier, UTType.webP.identifier,
    ]

    public init(data: Data) throws {
        let invalid = LockedInError.invalidMemoryPhoto
        guard !data.isEmpty, data.count <= 50 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source), Self.stillTypes.contains(type as String),
              let fields = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = fields[kCGImagePropertyPixelWidth] as? Int, (80...10_000).contains(width),
              let height = fields[kCGImagePropertyPixelHeight] as? Int, (80...10_000).contains(height),
              width * height <= 80_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1200,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary), image.width >= 80, image.height >= 80 else { throw invalid }
        for quality in [0.82, 0.68, 0.5] {
            let output = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { break }
            CGImageDestinationAddImage(dest, image, [
                kCGImageDestinationLossyCompressionQuality: quality,
                kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1),
            ] as CFDictionary)
            if CGImageDestinationFinalize(dest), output.length <= 640 * 1024 {
                jpeg = output as Data
                return
            }
        }
        throw invalid
    }
}

public enum MemoryPhotoSize: String, Sendable {
    case thumbnail
    case full = "media"
}

struct MemoryReceipt: Decodable, Equatable, Sendable {
    let id: UUID
    let existing: Bool?
}

protocol TogetherMemoryService: Sendable {
    func fetchMemoryGallery(relationshipID: UUID, ownerID: String) async throws -> MemoryGallery
    func readMemoryPhoto(_ id: UUID, size: MemoryPhotoSize, relationshipID: UUID, ownerID: String) async throws -> Data
    func sharePhoto(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, envelopeID: UUID?, uploadID: UUID,
                    relationshipID: UUID, ownerID: String) async throws -> MemoryReceipt
    func applyMemoryEdit(_ edit: MemoryEdit, relationshipID: UUID, ownerID: String) async throws -> UUID?
    func fetchMemoryVoice(photoID: UUID, pinID: UUID, noteID: UUID,
                          relationshipID: UUID, ownerID: String) async throws -> MemoryVoiceClip
}

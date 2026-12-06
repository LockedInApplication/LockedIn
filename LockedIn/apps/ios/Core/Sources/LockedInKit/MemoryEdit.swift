import Foundation

public enum MemoryEdit: Sendable {
    case createEnvelope(id: UUID, fields: MemoryEnvelopeFields)
    case updateEnvelope(id: UUID, fields: MemoryEnvelopeFields, coverPhotoID: UUID?)
    case removeEnvelope(UUID)
    case setCaption(envelopeID: UUID, text: String?)
    case filePhotos(ids: [UUID], from: UUID?, into: UUID?)
    case removePhoto(UUID)
    case addPin(photoID: UUID, id: UUID, title: String, point: MemoryPoint, note: MemoryNoteDraft)
    case shareNote(photoID: UUID, pinID: UUID, note: MemoryNoteDraft)
    case removeNote(photoID: UUID, pinID: UUID, part: MemoryNotePart)

    func validated() throws -> Self {
        switch self {
        case .createEnvelope(let id, let fields):
            return .createEnvelope(id: id, fields: try fields.validated())
        case .updateEnvelope(let id, let fields, let cover):
            return .updateEnvelope(id: id, fields: try fields.validated(), coverPhotoID: cover)
        case .setCaption(let id, let raw?):
            guard let text = MemoryText.normalized(raw, limit: 160) else { throw LockedInError.invalidMemoryEdit }
            return .setCaption(envelopeID: id, text: text)
        case .filePhotos(let ids, let source, let destination):
            guard (1...24).contains(ids.count), Set(ids).count == ids.count, source != destination else {
                throw LockedInError.invalidMemoryEdit
            }
            return self
        case .addPin(let photo, let id, let raw, let point, let draft):
            guard let title = MemoryText.normalized(raw, limit: 48), point.isOnPhoto else {
                throw LockedInError.invalidMemoryEdit
            }
            return .addPin(photoID: photo, id: id, title: title, point: point, note: try draft.validated())
        case .shareNote(let photo, let pin, let draft):
            return .shareNote(photoID: photo, pinID: pin, note: try draft.validated())
        default: return self
        }
    }

    /// Fast checks against the checked gallery. Membership, ownership, and
    /// the final state still come from the server on every write.
    func check(in gallery: MemoryGallery) throws {
        let changed = LockedInError.memoryChanged
        switch self {
        case .createEnvelope(let id, _):
            guard gallery.envelope(id) != nil || gallery.envelopes.count < 24 else {
                throw LockedInError.memoryEnvelopeLimit
            }
        case .updateEnvelope(let id, _, let cover):
            guard gallery.envelope(id) != nil,
                  cover.map({ gallery.photo($0)?.envelopeID == id }) ?? true else { throw changed }
        case .removeEnvelope(let id):
            guard let envelope = gallery.envelope(id) else { throw changed }
            guard envelope.captions.isEmpty else { throw LockedInError.memoryEnvelopeHasCaptions }
        case .setCaption(let id, _):
            guard gallery.envelope(id) != nil else { throw changed }
        case .filePhotos(let ids, let source, let destination):
            guard destination.map({ gallery.envelope($0) != nil }) ?? true,
                  ids.allSatisfy({ id in
                      guard let photo = gallery.photo(id) else { return false }
                      return photo.envelopeID == source || photo.envelopeID == destination
                  }) else { throw changed }
        case .removePhoto(let id):
            guard gallery.photo(id)?.yours == true else { throw changed }
        case .addPin(let photoID, let id, _, _, _):
            guard let photo = gallery.photo(photoID) else { throw changed }
            guard photo.pins.count < 8 || photo.pins.contains(where: { $0.id == id }) else {
                throw LockedInError.memoryPinLimit
            }
        case .shareNote(let photo, let pin, _):
            guard gallery.pin(pin, on: photo) != nil else { throw changed }
        case .removeNote(let photo, let pin, let part):
            guard let mine = gallery.pin(pin, on: photo)?.notes.first(where: \.yours), part.exists(in: mine) else {
                throw changed
            }
        }
    }

    func isReflected(in gallery: MemoryGallery, receiptID: UUID?) -> Bool {
        switch self {
        case .createEnvelope(let id, let fields):
            return gallery.envelope(id)?.matches(fields) == true
        case .updateEnvelope(let id, let fields, let cover):
            guard let envelope = gallery.envelope(id) else { return false }
            return envelope.matches(fields) && envelope.coverPhotoID == cover
        case .removeEnvelope(let id): return gallery.envelope(id) == nil
        case .setCaption(let id, let text):
            guard let envelope = gallery.envelope(id) else { return false }
            return envelope.captions.first(where: \.yours)?.text == text
        case .filePhotos(let ids, _, let destination):
            return ids.allSatisfy {
                guard let photo = gallery.photo($0) else { return false }
                return photo.envelopeID == destination
            }
        case .removePhoto(let id): return gallery.photo(id) == nil
        case .addPin(let photo, let id, let title, let point, let draft):
            guard let pin = gallery.pin(id, on: photo), pin.title == title, pin.x == point.x, pin.y == point.y,
                  let note = pin.notes.first(where: \.yours) else { return false }
            return draft.matches(note)
        case .shareNote(let photo, let pin, let draft):
            guard let id = receiptID, let note = gallery.pin(pin, on: photo)?.notes.first(where: { $0.id == id && $0.yours }) else {
                return false
            }
            return draft.matches(note)
        case .removeNote(let photo, let pin, let part):
            guard let mine = gallery.pin(pin, on: photo)?.notes.first(where: \.yours) else { return true }
            return !part.exists(in: mine)
        }
    }
}

private extension MemoryEnvelope {
    func matches(_ fields: MemoryEnvelopeFields) -> Bool {
        title == fields.title && day == fields.day && tone == fields.tone
    }
}

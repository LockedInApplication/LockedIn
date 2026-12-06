import Foundation

/// Process-local sample records. No cookies, network or microphone needed.
struct SampleMemoryShelf {
    private(set) var photos: [TogetherMemory] = []
    private var envelopes: [MemoryEnvelope] = []
    private var images: [UUID: Data] = [:]
    private var recordings: [UUID: MemoryVoiceClip] = [:]
    private var revision = 0

    var gallery: MemoryGallery { .init(photos: photos, envelopes: envelopes) }

    init(image: Data?) {
        guard let image else { return }
        let photoID = UUID(), noteID = UUID()
        let pin = MemoryPin(id: UUID(), title: "The still water", x: 6400, y: 6600,
                            notes: [.init(id: noteID, yours: false, text: "We stayed until the light changed.",
                                          voiceDurationMs: MemoryVoiceClip.sample.durationMs, updatedAt: "sample-0")])
        images[photoID] = image
        recordings[noteID] = .sample
        photos = [.init(id: photoID, title: "By the lake", sourcePlanID: nil, calendarDate: nil, yours: false, pins: [pin])]
    }

    func image(_ id: UUID) throws -> Data {
        guard let bytes = images[id] else { throw LockedInError.spaceUnavailable }
        return bytes
    }

    func voice(photoID: UUID, pinID: UUID, noteID: UUID) throws -> MemoryVoiceClip {
        guard gallery.pin(pinID, on: photoID)?.notes.contains(where: { $0.id == noteID }) == true,
              let clip = recordings[noteID] else { throw LockedInError.spaceUnavailable }
        return clip
    }

    mutating func addPhoto(_ photo: PreparedMemoryPhoto, id: UUID, title: String, sourcePlanID: UUID?,
                           envelopeID: UUID?, day: Date?) throws {
        guard envelopeID.map({ gallery.envelope($0) != nil }) ?? true else { throw LockedInError.spaceUnavailable }
        guard photos.count < 24 else { throw LockedInError.memoryShelfFull }
        images[id] = photo.jpeg
        photos.insert(.init(id: id, title: title, sourcePlanID: sourcePlanID, calendarDate: day, yours: true,
                            envelopeID: envelopeID), at: 0)
    }

    mutating func apply(_ edit: MemoryEdit) throws -> UUID? {
        let edit = try edit.validated()
        try edit.check(in: gallery)
        switch edit {
        case .createEnvelope(let id, let fields):
            if gallery.envelope(id) == nil {
                envelopes.insert(.init(id: id, title: fields.title, day: fields.day, tone: fields.tone,
                                       coverPhotoID: nil, captions: []), at: 0)
            }
            return id
        case .updateEnvelope(let id, let fields, let cover):
            let index = try envelopeIndex(id)
            envelopes[index] = .init(id: id, title: fields.title, day: fields.day, tone: fields.tone,
                                     coverPhotoID: cover, captions: envelopes[index].captions)
            return id
        case .removeEnvelope(let id):
            envelopes.removeAll { $0.id == id }
            for index in photos.indices where photos[index].envelopeID == id {
                photos[index] = photos[index].filed(in: nil)
            }
        case .setCaption(let envelopeID, let text):
            let index = try envelopeIndex(envelopeID)
            let old = envelopes[index]
            var captions = old.captions.filter { !$0.yours }
            if let text { captions.insert(.init(text: text, yours: true), at: 0) }
            envelopes[index] = .init(id: old.id, title: old.title, day: old.day, tone: old.tone,
                                     coverPhotoID: old.coverPhotoID, captions: captions)
        case .filePhotos(let ids, _, let destination):
            for index in photos.indices where ids.contains(photos[index].id) && photos[index].envelopeID != destination {
                clearCover(of: photos[index].id)
                photos[index] = photos[index].filed(in: destination)
            }
        case .removePhoto(let id):
            if let photo = gallery.photo(id) {
                for note in photo.pins.flatMap(\.notes) { recordings[note.id] = nil }
            }
            clearCover(of: id)
            photos.removeAll { $0.id == id }
            images[id] = nil
        case .addPin(let photoID, let id, let title, let point, let draft):
            let index = try photoIndex(photoID)
            var pins = photos[index].pins
            if !pins.contains(where: { $0.id == id }) {
                let note = makeNote(previous: nil, draft: draft)
                pins.append(.init(id: id, title: title, x: point.x, y: point.y, notes: [note]))
                photos[index] = photos[index].withPins(pins)
            }
            return id
        case .shareNote(let photoID, let pinID, let draft):
            let index = try photoIndex(photoID)
            var pins = photos[index].pins
            guard let position = pins.firstIndex(where: { $0.id == pinID }) else { throw LockedInError.memoryChanged }
            let pin = pins[position]
            let note = makeNote(previous: pin.notes.first(where: \.yours), draft: draft)
            pins[position] = pin.withNotes(pin.notes.filter { !$0.yours } + [note])
            photos[index] = photos[index].withPins(pins)
            return note.id
        case .removeNote(let photoID, let pinID, let part):
            let index = try photoIndex(photoID)
            var pins = photos[index].pins
            guard let position = pins.firstIndex(where: { $0.id == pinID }) else { throw LockedInError.memoryChanged }
            let pin = pins[position]
            guard let mine = pin.notes.first(where: \.yours) else { throw LockedInError.memoryChanged }
            let remainingText = part == .text ? nil : mine.text
            let remainingVoice = part == .voice ? nil : mine.voiceDurationMs
            if part == .voice { recordings[mine.id] = nil }
            var notes = pin.notes.filter { !$0.yours }
            if remainingText != nil || remainingVoice != nil {
                let version = nextVersion()
                notes.append(.init(id: mine.id, yours: true, text: remainingText, voiceDurationMs: remainingVoice, updatedAt: version))
            }
            if notes.isEmpty { pins.remove(at: position) }
            else { pins[position] = pin.withNotes(notes) }
            photos[index] = photos[index].withPins(pins)
        }
        return nil
    }

    private mutating func makeNote(previous: MemoryNote?, draft: MemoryNoteDraft) -> MemoryNote {
        let id = previous?.id ?? UUID()
        let version = nextVersion()
        switch draft {
        case .text(let text):
            return .init(id: id, yours: true, text: text, voiceDurationMs: previous?.voiceDurationMs, updatedAt: version)
        case .voice(let clip):
            recordings[id] = clip
            return .init(id: id, yours: true, text: previous?.text, voiceDurationMs: clip.durationMs, updatedAt: version)
        }
    }

    private mutating func nextVersion() -> String { revision += 1; return "sample-\(revision)" }

    private func envelopeIndex(_ id: UUID) throws -> Int {
        guard let index = envelopes.firstIndex(where: { $0.id == id }) else { throw LockedInError.memoryChanged }
        return index
    }

    private func photoIndex(_ id: UUID) throws -> Int {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { throw LockedInError.memoryChanged }
        return index
    }

    private mutating func clearCover(of photoID: UUID) {
        for index in envelopes.indices where envelopes[index].coverPhotoID == photoID {
            let old = envelopes[index]
            envelopes[index] = .init(id: old.id, title: old.title, day: old.day, tone: old.tone,
                                     coverPhotoID: nil, captions: old.captions)
        }
    }
}

private extension TogetherMemory {
    func withPins(_ pins: [MemoryPin]) -> Self {
        .init(id: id, title: title, sourcePlanID: sourcePlanID, calendarDate: calendarDate, yours: yours,
              envelopeID: envelopeID, pins: pins)
    }
    func filed(in envelopeID: UUID?) -> Self {
        .init(id: id, title: title, sourcePlanID: sourcePlanID, calendarDate: calendarDate, yours: yours,
              envelopeID: envelopeID, pins: pins)
    }
}

private extension MemoryPin {
    func withNotes(_ notes: [MemoryNote]) -> Self { .init(id: id, title: title, x: x, y: y, notes: notes) }
}

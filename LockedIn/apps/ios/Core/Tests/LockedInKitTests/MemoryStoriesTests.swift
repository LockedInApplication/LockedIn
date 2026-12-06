import Foundation
import Testing
@testable import LockedInKit

private let storyOrigin = URL(string: "https://workspace.example.test")!
private let storySpace = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let storyPhoto = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
private let storyEnvelope = UUID(uuidString: "abcdef11-abcd-4aaa-8aaa-333333333333")!
private let storyPin = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
private let storyNote = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
private let basePath = "/api/journey/relationships/11111111-1111-4111-8111-111111111111/memories"
private let photoPath = basePath + "/22222222-2222-4222-8222-222222222222"
private let pinPath = photoPath + "/pins/44444444-4444-4444-8444-444444444444"
private let voicePath = pinPath + "/notes/55555555-5555-4555-8555-555555555555/voice"

@Suite struct MemoryStoriesTests {
    @Test func speechIsEncodedInTheWebsExactWAVFormat() throws {
        let clip = try MemoryVoiceClip(samples: [32767, -32768] + Array(repeating: 0, count: 3998))
        #expect(clip.durationMs == 250)
        #expect(clip.wav.count == 8044)
        #expect(Array(clip.wav.prefix(48)) == [
            82, 73, 70, 70, 100, 31, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32, 16, 0, 0, 0,
            1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0, 100, 97, 116, 97, 64, 31, 0, 0,
            255, 127, 0, 128,
        ])
        #expect(try MemoryVoiceClip(wav: clip.wav) == clip)
        #expect(try MemoryVoiceClip(samples: Array(repeating: 0, count: 160_000)).durationMs == 10_000)
    }

    @Test func invalidAudioIsNotAcceptedAsASharedClip() throws {
        #expect(throws: LockedInError.invalidMemoryVoice) { try MemoryVoiceClip(samples: Array(repeating: 0, count: 3999)) }
        #expect(throws: LockedInError.invalidMemoryVoice) { try MemoryVoiceClip(samples: Array(repeating: 0, count: 160_001)) }
        var stereo = MemoryVoiceClip.sample.wav
        stereo[22] = 2
        #expect(throws: LockedInError.invalidMemoryVoice) { try MemoryVoiceClip(wav: stereo) }
        #expect(throws: LockedInError.invalidMemoryVoice) { try MemoryVoiceClip(wav: Data()) }
    }

    @Test func theGalleryPreservesBothCaptionsAndNotePartsFromTheWeb() async throws {
        let api = try storyAPI(StoryTransport())
        let gallery = try await api.fetchMemoryGallery(relationshipID: storySpace, ownerID: "member")
        let album = try #require(gallery.envelopes.first)
        let photo = try #require(gallery.photos.first)
        let pin = try #require(photo.pins.first)
        #expect(album.id == storyEnvelope)
        #expect(album.tone == .olive)
        #expect(album.captions.map(\.text) == ["My side", "Your side"])
        #expect(album.coverPhotoID == storyPhoto)
        #expect(photo.envelopeID == storyEnvelope)
        #expect(pin.x == 2250 && pin.y == 7300)
        #expect(pin.notes.count == 2)
        #expect(pin.notes.first?.voiceDurationMs == 750)
        #expect(pin.notes.first?.text == "The tide was out.")
        #expect(pin.notes.last?.yours == false)
    }

    @Test func filingAndEnvelopeEditSendExplicitNullsAndCanonicalIDs() async throws {
        let wire = StoryTransport()
        let api = try storyAPI(wire)
        let edit = MemoryEnvelopeFields(title: " The coast ", day: nil, tone: .linen)
        _ = try await api.applyMemoryEdit(.updateEnvelope(id: storyEnvelope, fields: edit, coverPhotoID: nil),
                                          relationshipID: storySpace, ownerID: "member")
        _ = try await api.applyMemoryEdit(.filePhotos(ids: [storyPhoto], from: storyEnvelope, into: nil),
                                          relationshipID: storySpace, ownerID: "member")
        let requests = await wire.writes
        #expect(requests.map(\.httpMethod) == ["PUT", "PUT"])
        #expect(requests.map(\.url?.path) == [basePath + "/envelopes/abcdef11-abcd-4aaa-8aaa-333333333333", basePath + "/filing"])
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Together-Owner") == "member" })
        let changesBody = try #require(requests.first?.httpBody)
        let changes = try #require(JSONSerialization.jsonObject(with: changesBody) as? [String: Any])
        #expect(changes["title"] as? String == "The coast")
        #expect(changes["day"] is NSNull)
        #expect(changes["coverPhotoId"] is NSNull)
        #expect(changes["tone"] as? String == "LINEN")
        let filingBody = try #require(requests.last?.httpBody)
        let filing = try #require(JSONSerialization.jsonObject(with: filingBody) as? [String: Any])
        #expect(filing["fromEnvelopeId"] as? String == "abcdef11-abcd-4aaa-8aaa-333333333333")
        #expect(filing["envelopeId"] is NSNull)
        #expect(filing["photoIds"] as? [String] == ["22222222-2222-4222-8222-222222222222"])
    }

    @Test func textAndVoiceCanBeSentSeparatelyWithoutReplacingTheOtherPart() async throws {
        let wire = StoryTransport()
        let api = try storyAPI(wire)
        let clip = MemoryVoiceClip.sample
        _ = try await api.applyMemoryEdit(.addPin(photoID: storyPhoto, id: storyPin, title: " Bay ",
                                                  point: .init(x: 2250, y: 7300), note: .text(" Low tide ")),
                                          relationshipID: storySpace, ownerID: "member")
        _ = try await api.applyMemoryEdit(.shareNote(photoID: storyPhoto, pinID: storyPin, note: .voice(clip)),
                                          relationshipID: storySpace, ownerID: "member")
        let requests = await wire.writes
        #expect(requests.map(\.url?.path) == [photoPath + "/pins", pinPath + "/note"])
        #expect(requests.map(\.httpMethod) == ["POST", "PUT"])
        let text = String(decoding: try #require(requests.first?.httpBody), as: UTF8.self)
        #expect(text.contains("name=\"title\"\r\n\r\nBay\r\n"))
        #expect(text.contains("name=\"x\"\r\n\r\n2250\r\n"))
        #expect(text.contains("name=\"y\"\r\n\r\n7300\r\n"))
        #expect(text.contains("name=\"text\"\r\n\r\nLow tide\r\n"))
        #expect(!text.contains("name=\"voice\""))
        let voice = try #require(requests.last?.httpBody)
        #expect(voice.range(of: clip.wav) != nil)
        let voiceEncoding = String(decoding: voice, as: UTF8.self)
        #expect(voiceEncoding.contains("name=\"voice\"; filename=\"memory.wav\"\r\nContent-Type: audio/wav"))
        #expect(!voiceEncoding.contains("name=\"text\""))
    }

    @Test func aPrivateVoiceRequestUsesThePhotoPinAndNoteIDs() async throws {
        let wire = StoryTransport()
        let api = try storyAPI(wire)
        let clip = try await api.fetchMemoryVoice(photoID: storyPhoto, pinID: storyPin, noteID: storyNote,
                                                  relationshipID: storySpace, ownerID: "member")
        #expect(clip == .sample)
        let request = try #require(await wire.requests.last)
        #expect(request.url?.path == voicePath)
        #expect(request.value(forHTTPHeaderField: "Accept") == "audio/wav")
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @MainActor @Test func someoneElsePhotoCannotBeRemovedAndAnEnvelopeWithCaptionsStays() async throws {
        let wire = StoryTransport()
        let shelf = TogetherMemoriesStore(service: try storyAPI(wire), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        await #expect(throws: LockedInError.memoryChanged) {
            try await shelf.apply(.removePhoto(storyPhoto), in: storySpace, accessID: scope)
        }
        await #expect(throws: LockedInError.memoryEnvelopeHasCaptions) {
            try await shelf.apply(.removeEnvelope(storyEnvelope), in: storySpace, accessID: scope)
        }
        #expect(await wire.writes.isEmpty)
    }

    @MainActor @Test func aVoiceReplyAfterCoverCannotStartPlayback() async throws {
        let wire = StoryTransport(waitOnVoice: true)
        let shelf = TogetherMemoriesStore(service: try storyAPI(wire), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        let playback = Task {
            try await shelf.readVoice(photoID: storyPhoto, pinID: storyPin, noteID: storyNote, in: storySpace, accessID: scope)
        }
        await wire.waitForHeldReply()
        shelf.hidePrivateContent()
        await wire.releaseReply()
        await #expect(throws: LockedInError.spaceUnavailable) { try await playback.value }
        #expect(shelf.photos == nil && shelf.envelopes == nil)
    }

    @MainActor @Test func aSuccessfulCaptionResponseDoesNotInventASavedCaption() async throws {
        let shelf = TogetherMemoriesStore(service: try storyAPI(StoryTransport()), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        await #expect(throws: LockedInError.memoryChanged) {
            try await shelf.apply(.setCaption(envelopeID: storyEnvelope, text: "An unconfirmed edit"), in: storySpace, accessID: scope)
        }
        #expect(shelf.envelopes?.first?.captions.first?.text == "My side")
    }

    @MainActor @Test func anAcknowledgedWriteFromAPreviousScopeCannotReopenMemories() async throws {
        let wire = StoryTransport(waitOnCaption: true)
        let shelf = TogetherMemoriesStore(service: try storyAPI(wire), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        let write = Task {
            try await shelf.apply(.setCaption(envelopeID: storyEnvelope, text: "A new caption"), in: storySpace, accessID: scope)
        }
        await wire.waitForHeldReply()
        shelf.hidePrivateContent()
        await wire.releaseReply()
        await #expect(throws: LockedInError.spaceUnavailable) { try await write.value }
        #expect(shelf.envelopes == nil && shelf.photos == nil)
        #expect(await wire.requests.filter { $0.httpMethod == "GET" }.count == 1)
    }

    @MainActor @Test func aQuietRefreshKeepsContentOnAConnectionFailureButClearsItOnAccessLoss() async throws {
        let wire = StoryTransport()
        let shelf = TogetherMemoriesStore(service: try storyAPI(wire), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        await wire.failGallery(with: 500)
        await shelf.load(in: storySpace, quietly: true)
        #expect(shelf.photos?.first?.id == storyPhoto)
        #expect(shelf.accessID(in: storySpace) == scope)
        await wire.failGallery(with: 404)
        await shelf.load(in: storySpace, quietly: true)
        #expect(shelf.photos == nil && shelf.envelopes == nil)
        #expect(shelf.accessID(in: storySpace) == nil)
    }

    @MainActor @Test func aPhotoMovedByThePartnerIsNotConfirmedInItsOriginalEnvelope() async throws {
        let wire = StoryTransport()
        let shelf = TogetherMemoriesStore(service: try storyAPI(wire), ownerID: "member", onSessionFailure: { _ in })
        shelf.allowAccess(in: storySpace)
        let scope = try #require(shelf.accessID(in: storySpace))
        await shelf.load(in: storySpace)
        let sample = LockedInStore { throw LockedInError.invalidOrigin }
        await sample.openSample()
        let pair = try #require(sample.overview?.relationship?.id)
        let sampleShelf = try #require(sample.memories)
        let sampleScope = try #require(sampleShelf.accessID(in: pair))
        await sampleShelf.load(in: pair)
        let samplePhoto = try #require(sampleShelf.photos?.first)
        let image = try await sampleShelf.readPhoto(samplePhoto.id, size: .full, in: pair, accessID: sampleScope)
        let prepared = try PreparedMemoryPhoto(data: image)
        await #expect(throws: LockedInError.memoryChanged) {
            try await shelf.share(prepared, title: "Sunset", sourcePlanID: nil, envelopeID: storyEnvelope, uploadID: storyPin,
                                  in: storySpace, accessID: scope)
        }
        let confirmed = try #require(shelf.photos?.first { $0.id == storyPin })
        #expect(confirmed.yours && confirmed.envelopeID == nil)
    }

    @MainActor @Test func offlineEnvelopesDoNotDeleteTheirPhotosAndStories() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: pair))
        await shelf.load(in: pair)
        let photo = try #require(shelf.photos?.first)
        let fields = MemoryEnvelopeFields(title: "Coastal walks", day: "2026-11-12", tone: .clay)
        try await shelf.apply(.createEnvelope(id: storyEnvelope, fields: fields), in: pair, accessID: scope)
        try await shelf.apply(.filePhotos(ids: [photo.id], from: nil, into: storyEnvelope), in: pair, accessID: scope)
        try await shelf.apply(.updateEnvelope(id: storyEnvelope, fields: fields, coverPhotoID: photo.id), in: pair, accessID: scope)
        #expect(shelf.envelopes?.first?.coverPhotoID == photo.id)
        try await shelf.apply(.setCaption(envelopeID: storyEnvelope, text: "Where we stopped"), in: pair, accessID: scope)
        await #expect(throws: LockedInError.memoryEnvelopeHasCaptions) {
            try await shelf.apply(.removeEnvelope(storyEnvelope), in: pair, accessID: scope)
        }
        try await shelf.apply(.setCaption(envelopeID: storyEnvelope, text: nil), in: pair, accessID: scope)
        try await shelf.apply(.removeEnvelope(storyEnvelope), in: pair, accessID: scope)
        #expect(shelf.envelopes?.contains(where: { $0.id == storyEnvelope }) == false)
        #expect(shelf.photos?.first?.id == photo.id)
        #expect(shelf.photos?.first?.envelopeID == nil)
        #expect(shelf.photos?.first?.pins == photo.pins)
    }

    @MainActor @Test func offlineVoiceAndTextStaySeparateBehindAPhoto() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let pair = try #require(store.overview?.relationship?.id)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: pair))
        await shelf.load(in: pair)
        let photo = try #require(shelf.photos?.first)
        try await shelf.apply(.addPin(photoID: photo.id, id: storyPin, title: "The shore",
                                       point: .init(x: 5000, y: 5000), note: .text("We took the long way.")),
                              in: pair, accessID: scope)
        try await shelf.apply(.shareNote(photoID: photo.id, pinID: storyPin, note: .voice(.sample)),
                              in: pair, accessID: scope)
        let note = try #require(shelf.photos?.first?.pins.first(where: { $0.id == storyPin })?.notes.first)
        #expect(note.text == "We took the long way.")
        #expect(note.voiceDurationMs == 750)
        #expect(try await shelf.readVoice(photoID: photo.id, pinID: storyPin, noteID: note.id, in: pair, accessID: scope) == .sample)
        try await shelf.apply(.removeNote(photoID: photo.id, pinID: storyPin, part: .voice), in: pair, accessID: scope)
        #expect(shelf.photos?.first?.pins.first(where: { $0.id == storyPin })?.notes.first?.text == "We took the long way.")
        #expect(shelf.photos?.first?.pins.first(where: { $0.id == storyPin })?.notes.first?.voiceDurationMs == nil)
    }
}

private func storyAPI(_ transport: StoryTransport) throws -> LockedInAPI {
    try LockedInAPI(origin: storyOrigin) { try await transport.send($0) }
}

private actor StoryTransport {
    private(set) var requests: [URLRequest] = []
    var writes: [URLRequest] { requests.filter { $0.httpMethod != "GET" } }
    private let waitOnVoice: Bool
    private let waitOnCaption: Bool
    private var held: CheckedContinuation<Void, Never>?
    private var galleryStatus: Int?
    private var uploadedPhotoIsLoose = false

    init(waitOnVoice: Bool = false, waitOnCaption: Bool = false) {
        self.waitOnVoice = waitOnVoice
        self.waitOnCaption = waitOnCaption
    }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        switch (request.httpMethod, request.url?.path) {
        case ("GET", basePath):
            if let galleryStatus { return (Data("{}".utf8), galleryStatus) }
            let newPhoto = uploadedPhotoIsLoose ? """
                ,{"id":"\(storyPin)","title":"Sunset","yours":true,"envelopeId":null,"pins":[]}
                """ : ""
            return (Data("""
                {"envelopes":[{"id":"\(storyEnvelope)","title":"By the coast","day":"2026-11-12","tone":"OLIVE",
                "coverPhotoId":"\(storyPhoto)","captions":[{"text":"My side","yours":true},{"text":"Your side","yours":false}]}],
                "photos":[{"id":"\(storyPhoto)","title":"Low tide","envelopeId":"\(storyEnvelope)","yours":false,
                "width":300,"height":240,"createdAt":"2026-11-12T16:00:00Z",
                "pins":[{"id":"\(storyPin)","title":"The bay","x":2250,"y":7300,
                "notes":[{"id":"\(storyNote)","yours":true,"text":"The tide was out.","voiceDurationMs":750,"updatedAt":"2026-11-12T17:00:00Z"},
                {"id":"66666666-6666-4666-8666-666666666666","yours":false,"text":"We walked down together.","voiceDurationMs":null,"updatedAt":"2026-11-12T18:00:00Z"}]}]}\(newPhoto)]}
                """.utf8), 200)
        case ("POST", basePath):
            uploadedPhotoIsLoose = true
            return id(storyPin)
        case ("GET", voicePath):
            if waitOnVoice { await withCheckedContinuation { held = $0 } }
            return (MemoryVoiceClip.sample.wav, 200)
        case ("PUT", basePath + "/envelopes/abcdef11-abcd-4aaa-8aaa-333333333333"): return id(storyEnvelope)
        case ("PUT", basePath + "/envelopes/abcdef11-abcd-4aaa-8aaa-333333333333/caption"):
            if waitOnCaption { await withCheckedContinuation { held = $0 } }
            return (Data(#"{"saved":true}"#.utf8), 200)
        case ("PUT", basePath + "/filing"): return (Data(#"{"filed":1}"#.utf8), 200)
        case ("POST", photoPath + "/pins"): return id(storyPin)
        case ("PUT", pinPath + "/note"):
            return (Data("{\"id\":\"\(storyNote)\",\"voiceDurationMs\":\(MemoryVoiceClip.sample.durationMs)}".utf8), 200)
        default: return (Data("{}".utf8), 500)
        }
    }

    func waitForHeldReply() async { while held == nil { await Task.yield() } }
    func releaseReply() { held?.resume(); held = nil }
    func failGallery(with status: Int) { galleryStatus = status }

    private func id(_ id: UUID) -> (Data, Int) { (Data("{\"id\":\"\(id)\"}".utf8), 200) }
}

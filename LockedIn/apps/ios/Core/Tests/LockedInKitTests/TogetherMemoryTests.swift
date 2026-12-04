import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LockedInKit

private let memoryOrigin = URL(string: "https://workspace.example.test")!
private let memoryPairID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
private let memoryPlanID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
private let uploadID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
private let otherPhotoID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
private let unrelatedPhotoID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
private let memoryPath = "/api/journey/relationships/11111111-1111-4111-8111-111111111111/memories"

@Suite struct TogetherMemoryTests {
    @Test func uploadingASharedPhotoUsesTheExistingWebMultipartContract() async throws {
        let wire = MemoryWire()
        let api = try memoryAPI(wire)
        let photo = try PreparedMemoryPhoto(data: fixtureImage())
        let receipt = try await api.sharePlanPhoto(photo, planID: memoryPlanID, title: "Coffee and a walk",
                                                  uploadID: uploadID, relationshipID: memoryPairID, ownerID: "person-a")
        #expect(receipt.id == uploadID)
        let request = try #require(await wire.requests.last)
        #expect(request.url?.path == memoryPath)
        #expect(request.url?.host == "workspace.example.test")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Origin") == "https://workspace.example.test")
        #expect(request.value(forHTTPHeaderField: "X-Together-Owner") == "person-a")
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        let contentType = try #require(request.value(forHTTPHeaderField: "Content-Type"))
        #expect(contentType.hasPrefix("multipart/form-data; boundary="))
        let boundary = try #require(contentType.split(separator: "=").last)
        let body = try #require(request.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("--\(boundary)\r\nContent-Disposition: form-data; name=\"id\"\r\n\r\n33333333-3333-4333-8333-333333333333\r\n"))
        #expect(text.contains("name=\"title\"\r\n\r\nCoffee and a walk\r\n"))
        #expect(text.contains("name=\"sourcePlanId\"\r\n\r\n22222222-2222-4222-8222-222222222222\r\n"))
        #expect(text.contains("name=\"file\"; filename=\"memory.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"))
        #expect(text.hasSuffix("\r\n--\(boundary)--\r\n"))
        #expect(body.range(of: photo.jpeg) != nil)
    }

    @Test func theExistingPrivateGalleryAndPhotoRoutesOpenAPartnersPhoto() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        let api = try memoryAPI(wire)
        let photos = try await api.fetchMemories(relationshipID: memoryPairID, ownerID: "person-a")
        let first = try #require(photos.first)
        #expect(first.id == otherPhotoID)
        #expect(first.title == "Coffee by the lake")
        #expect(!first.yours)
        #expect(first.sourcePlanID == memoryPlanID)
        #expect(first.calendarDate == (try Date.ISO8601FormatStyle().parse("2026-12-02T00:00:00Z")))
        for size: MemoryPhotoSize in [.thumbnail, .full] {
            let jpg = try await api.readMemoryPhoto(first.id, size: size, relationshipID: memoryPairID, ownerID: "person-a")
            #expect(CGImageSourceCreateWithData(jpg as CFData, nil) != nil)
        }
        let requests = await wire.requests
        #expect(requests.map(\.url?.path) == [memoryPath, "\(memoryPath)/44444444-4444-4444-8444-444444444444/thumbnail",
                                              "\(memoryPath)/44444444-4444-4444-8444-444444444444/media"])
        #expect(requests.allSatisfy { $0.httpMethod == "GET" && $0.cachePolicy == .reloadIgnoringLocalCacheData })
        #expect(requests.last?.value(forHTTPHeaderField: "Accept") == "image/jpeg")
    }

    @Test func photoPreparationRotatesAndDownsamplesWithoutCarryingLocation() throws {
        let sourceBytes = try fixtureImage(width: 1600, height: 1000, orientedWithLocation: true)
        let source = try #require(CGImageSourceCreateWithData(sourceBytes as CFData, nil))
        let original = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(original[kCGImagePropertyGPSDictionary] != nil)
        let prepared = try PreparedMemoryPhoto(data: sourceBytes)
        let image = try #require(CGImageSourceCreateWithData(prepared.jpeg as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
        #expect(CGImageSourceGetType(image) as String? == "public.jpeg")
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 750)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 1200)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyOrientation] as? Int != 6)
    }

    @Test func photoPreparationRejectsNonImagesAndTinyImages() throws {
        let tiny = try fixtureImage(width: 40, height: 100)
        #expect(throws: LockedInError.invalidMemoryPhoto) { try PreparedMemoryPhoto(data: tiny) }
        #expect(throws: LockedInError.invalidMemoryPhoto) { try PreparedMemoryPhoto(data: Data("text".utf8)) }
    }

    @Test func aSpaceAtItsPhotoLimitIsNotAnAccountChange() async throws {
        let wire = MemoryWire()
        await wire.rejectUploadAsFull()
        let api = try memoryAPI(wire)
        let photo = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.memoryShelfFull) {
            try await api.sharePlanPhoto(photo, planID: memoryPlanID, title: "Coffee and a walk",
                                        uploadID: uploadID, relationshipID: memoryPairID, ownerID: "person-a")
        }
    }

    @MainActor @Test func aCompletedPlanSavesIntoTheSharedGalleryOnlyOnRequest() async throws {
        let wire = MemoryWire()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        #expect(shelf.photos == [])
        #expect(await wire.uploads.isEmpty)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        let id = try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                                in: memoryPairID, accessID: access)
        #expect(id == uploadID)
        #expect(shelf.photos?.first?.sourcePlanID == memoryPlanID)
        #expect(shelf.photos?.first?.id == uploadID)
        let partnerView = try await memoryAPI(wire).fetchMemories(relationshipID: memoryPairID, ownerID: "person-b")
        #expect(partnerView.first?.id == id)
        #expect(partnerView.first?.yours == false)
    }

    @MainActor @Test func anAgreedPlanCannotUploadAPhotoAsIfItWereCompleted() async throws {
        let wire = MemoryWire()
        await wire.makePlanIncomplete()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.planChanged) {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: access)
        }
        #expect(await wire.uploads.isEmpty)
    }

    @MainActor @Test func aRetryAfterALostReceiptDoesNotInventANewUploadID() async throws {
        let wire = MemoryWire()
        await wire.loseFirstUploadReply()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.connection) {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: access)
        }
        #expect(shelf.photos == [])
        #expect(try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                               in: memoryPairID, accessID: access) == uploadID)
        let requests = await wire.uploads
        #expect(requests.count == 2)
        #expect(requests.allSatisfy {
            String(data: $0.httpBody ?? Data(), encoding: .isoLatin1)?.contains(
                "name=\"id\"\r\n\r\n33333333-3333-4333-8333-333333333333\r\n"
            ) == true
        })
    }

    @MainActor @Test func whenThePartnerWinsTheRaceItOpensTheirOnePhoto() async throws {
        let wire = MemoryWire()
        await wire.partnerWillSaveFirst()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        #expect(try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                               in: memoryPairID, accessID: access) == otherPhotoID)
        #expect(shelf.photos?.map(\.id) == [otherPhotoID])
        #expect(shelf.photos?.first?.yours == false)
    }

    @MainActor @Test func aReplyForAPhotoLinkedToAnotherPlanCannotConfirmThisSave() async throws {
        let wire = MemoryWire()
        await wire.acknowledgeTheWrongPlan()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.unexpectedResponse) {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: access)
        }
        #expect(shelf.photos == [])
        #expect(store.overview?.user.id == "person-a")
    }

    @MainActor @Test func aCoveredSceneCannotUseALatePhotoOrPreviousDraft() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        await wire.holdNextMedia()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let access = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let pending = Task { try await shelf.readPhoto(otherPhotoID, size: .full, in: memoryPairID, accessID: access) }
        await wire.waitForHeldMedia()
        store.hidePrivateTogetherContent()
        #expect(shelf.photos == nil)
        await wire.releaseMedia()
        await #expect(throws: LockedInError.spaceUnavailable) { try await pending.value }
        #expect(await store.refresh())
        let freshAccess = try #require(shelf.accessID(in: memoryPairID))
        #expect(freshAccess != access)
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.spaceUnavailable) {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: access)
        }
        #expect(await wire.uploads.isEmpty)
    }

    @MainActor @Test func losingTogetherAccessClearsTheGalleryEvenIfTheRelationshipStillAppears() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        await shelf.load(in: memoryPairID)
        #expect(shelf.photos?.first?.id == otherPhotoID)
        await wire.denyNotes()
        await store.refresh()
        #expect(store.overview?.relationship?.id == memoryPairID)
        #expect(shelf.photos == nil)
        #expect(shelf.accessID(in: memoryPairID) == nil)
    }

    @MainActor @Test func deletingOnePhotoOnTheWebDoesNotCloseThePrivateGallery() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        await wire.addUnrelatedPhoto()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        #expect(shelf.photos?.map(\.id) == [otherPhotoID, unrelatedPhotoID])
        await wire.deletePartnerPhoto()
        await #expect(throws: LockedInError.spaceUnavailable) {
            try await shelf.readPhoto(otherPhotoID, size: .full, in: memoryPairID, accessID: scope)
        }
        #expect(shelf.photos?.map(\.id) == [unrelatedPhotoID])
        #expect(shelf.accessID(in: memoryPairID) == scope)
    }

    @MainActor @Test func aDeniedGalleryRecheckAfterAMedia404ClosesAccess() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        await wire.denyGallery()
        await #expect(throws: LockedInError.spaceUnavailable) {
            try await shelf.readPhoto(otherPhotoID, size: .full, in: memoryPairID, accessID: scope)
        }
        let requestedGalleryCount = await wire.requests.filter { $0.url?.path == memoryPath && $0.httpMethod == "GET" }.count
        #expect(requestedGalleryCount == 2)
        #expect(shelf.photos == nil)
        #expect(shelf.accessID(in: memoryPairID) == nil)
    }

    @MainActor @Test func refreshingACompletedPlanPicksUpAPhotoSavedOnTheWeb() async throws {
        let wire = MemoryWire()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        await shelf.load(in: memoryPairID)
        #expect(shelf.photos == [])
        await wire.hasPartnerPhoto()
        await store.refreshPlanDetail(memoryPlanID, in: memoryPairID)
        #expect(shelf.photos?.first?.id == otherPhotoID)
        #expect(await wire.uploads.isEmpty)
    }

    @MainActor @Test func anOldGalleryReplyCannotReplaceTheReopenedSpace() async throws {
        let wire = MemoryWire()
        await wire.hasPartnerPhoto()
        await wire.holdNext(.gallery)
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let oldRead = Task { await shelf.load(in: memoryPairID) }
        await wire.waitForHeldReply()
        store.hidePrivateTogetherContent()
        await wire.deletePartnerPhoto()
        await wire.addUnrelatedPhoto()
        #expect(await store.refresh())
        await shelf.load(in: memoryPairID)
        #expect(shelf.photos?.map(\.id) == [unrelatedPhotoID])
        await wire.releaseReply()
        await oldRead.value
        #expect(shelf.photos?.map(\.id) == [unrelatedPhotoID])
    }

    @MainActor @Test func anUploadReplyCannotOpenAPhotoAfterLosingAccess() async throws {
        let wire = MemoryWire()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        await wire.holdNext(.upload)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        let share = Task {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: scope)
        }
        await wire.waitForHeldReply()
        store.hidePrivateTogetherContent()
        await wire.releaseReply()
        await #expect(throws: LockedInError.spaceUnavailable) { try await share.value }
        #expect(shelf.photos == nil)
        #expect(!shelf.isSharing)
        let requestedGalleryCount = await wire.requests.filter { $0.url?.path == memoryPath && $0.httpMethod == "GET" }.count
        #expect(requestedGalleryCount == 1)
    }

    @MainActor @Test func anOwnerConflictEndsTheSessionWithoutPublishingThePhoto() async throws {
        let wire = MemoryWire()
        await wire.rejectUploadForOwnerChange()
        let store = try await signedInForMemories(wire)
        let shelf = try #require(store.memories)
        let scope = try #require(shelf.accessID(in: memoryPairID))
        await shelf.load(in: memoryPairID)
        let prepared = try PreparedMemoryPhoto(data: fixtureImage())
        await #expect(throws: LockedInError.accountChanged) {
            try await store.savePlanMemory(prepared, planID: memoryPlanID, uploadID: uploadID,
                                           in: memoryPairID, accessID: scope)
        }
        #expect(store.overview == nil)
        #expect(store.memories == nil)
        #expect(shelf.photos == nil)
    }

    @MainActor @Test func samplePhotosAndSavesNeverContactTheLiveService() async throws {
        let store = LockedInStore { throw LockedInError.invalidOrigin }
        await store.openSample()
        let shelf = try #require(store.memories)
        let pair = try #require(store.overview?.relationship?.id)
        let access = try #require(shelf.accessID(in: pair))
        await shelf.load(in: pair)
        let original = try #require(shelf.photos?.first)
        let bytes = try await shelf.readPhoto(original.id, size: .full, in: pair, accessID: access)
        let prepared = try PreparedMemoryPhoto(data: bytes)
        let plan = try #require(store.plans?.first(where: { $0.status == .accepted }))
        await store.completePlan(plan.id, version: plan.version, in: pair)
        #expect(try await store.savePlanMemory(prepared, planID: plan.id, uploadID: uploadID,
                                               in: pair, accessID: access) == uploadID)
        #expect(shelf.photos?.first?.sourcePlanID == plan.id)
        await store.signOut()
        #expect(shelf.photos == nil)
        await store.openSample()
        let reset = try #require(store.memories)
        await reset.load(in: pair)
        #expect(reset.photos?.contains { $0.id == uploadID } == false)
    }
}

private func memoryAPI(_ wire: MemoryWire) throws -> LockedInAPI {
    try LockedInAPI(origin: memoryOrigin, send: { try await wire.reply($0) })
}

@MainActor private func signedInForMemories(_ wire: MemoryWire) async throws -> LockedInStore {
    let api = try memoryAPI(wire)
    let store = LockedInStore { api }
    await store.signIn(email: "avery@example.test", password: "test fixture")
    return store
}

private func fixtureImage(width: Int = 180, height: Int = 120, orientedWithLocation: Bool = false) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(red: 0.42, green: 0.28, blue: 0.20, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    let properties: [CFString: Any] = orientedWithLocation ? [
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 44.0, kCGImagePropertyGPSLatitudeRef: "N",
                                        kCGImagePropertyGPSLongitude: 32.0, kCGImagePropertyGPSLongitudeRef: "E"],
    ] : [:]
    CGImageDestinationAddImage(dest, image, properties as CFDictionary)
    try #require(CGImageDestinationFinalize(dest))
    return data as Data
}

private actor MemoryWire {
    enum HeldRoute: Equatable { case gallery, upload, media }
    private(set) var requests: [URLRequest] = []
    var uploads: [URLRequest] { requests.filter { $0.url?.path == memoryPath && $0.httpMethod == "POST" } }
    private var photoOwner: String?
    private var photoID: UUID?
    private var uploadResponse: (Data, Int)?
    private var done = true
    private var loseReply = false
    private var partnerWins = false
    private var wrongLink = false
    private var notesDenied = false
    private var galleryDenied = false
    private var secondPhoto = false
    private var routeToHold: HeldRoute?
    private var heldReply: CheckedContinuation<Void, Never>?

    func hasPartnerPhoto() { photoID = otherPhotoID; photoOwner = "person-b" }
    func addUnrelatedPhoto() { secondPhoto = true }
    func deletePartnerPhoto() { photoID = nil }
    func denyGallery() { galleryDenied = true }
    func makePlanIncomplete() { done = false }
    func loseFirstUploadReply() { loseReply = true }
    func partnerWillSaveFirst() { partnerWins = true }
    func acknowledgeTheWrongPlan() { wrongLink = true }
    func denyNotes() { notesDenied = true }
    func holdNext(_ route: HeldRoute) { routeToHold = route }
    func holdNextMedia() { holdNext(.media) }
    func waitForHeldMedia() async { await waitForHeldReply() }
    func releaseMedia() { releaseReply() }
    func waitForHeldReply() async { while heldReply == nil { await Task.yield() } }
    func releaseReply() { heldReply?.resume(); heldReply = nil }
    func rejectUploadAsFull() {
        uploadResponse = json(#"{"error":"This space can hold 24 photos. Remove a photo you added before adding another."}"#, status: 409)
    }
    func rejectUploadForOwnerChange() {
        uploadResponse = json(#"{"error":"Your account changed. Reload before saving."}"#, status: 409)
    }

    func reply(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        switch (request.url?.path, request.httpMethod) {
        case ("/api/auth/sign-in/email", "POST"):
            return json(#"{"user":{"id":"person-a","emailVerified":true}}"#)
        case ("/api/auth/sign-out", "POST"): return json("{}")
        case ("/api/journey/overview", "GET"):
            return json("""
                {"user":{"id":"person-a","name":"Avery","email":"avery@example.test"},
                 "relationship":{"id":"11111111-1111-4111-8111-111111111111","isMutuallyLockedIn":true,"partner":{"name":"Sam"}},
                 "simplePlans":[{"id":"22222222-2222-4222-8222-222222222222","title":"Coffee and a walk",
                   "day":"2026-12-02","status":"\(done ? "DONE" : "ACCEPTED")","version":2,"yours":true,"proposerName":"Avery"}]}
                """)
        case ("/api/journey/relationships/11111111-1111-4111-8111-111111111111/home-notes", "GET"):
            return notesDenied ? json("{}", status: 404) : json(#"{"yours":null,"partner":null}"#)
        case (memoryPath, "POST"):
            if let uploadResponse { return uploadResponse }
            if partnerWins {
                hasPartnerPhoto()
                return json(#"{"id":"44444444-4444-4444-8444-444444444444","existing":true}"#)
            }
            photoID = uploadID
            photoOwner = "person-a"
            if loseReply { loseReply = false; throw LockedInError.connection }
            await holdReplyIfNeeded(.upload)
            return json(#"{"id":"33333333-3333-4333-8333-333333333333"}"#, status: 201)
        case (memoryPath, "GET"):
            if galleryDenied { return json(#"{"error":"This memory is not available."}"#, status: 404) }
            let owner = photoOwner == request.value(forHTTPHeaderField: "X-Together-Owner")
            var records: [String] = []
            if let photoID {
                records.append("""
                    {"id":"\(photoID)","title":"Coffee by the lake","day":"2026-12-02",
                     "sourcePlanId":"\(wrongLink ? otherPhotoID : memoryPlanID)","yours":\(owner),
                     "width":180,"height":120,"createdAt":"2026-12-03T17:00:00Z","envelopeId":null,"pins":[]}
                    """)
            }
            if secondPhoto {
                records.append("""
                    {"id":"55555555-5555-4555-8555-555555555555","title":"At the park","yours":true,
                     "width":180,"height":120,"createdAt":"2026-12-02T17:00:00Z","envelopeId":null,"pins":[]}
                    """)
            }
            let response = json(#"{"photos":["# + records.joined(separator: ",") + #"],"envelopes":[]}"#)
            await holdReplyIfNeeded(.gallery)
            return response
        case ("\(memoryPath)/44444444-4444-4444-8444-444444444444/thumbnail", "GET"),
             ("\(memoryPath)/44444444-4444-4444-8444-444444444444/media", "GET"):
            if galleryDenied || photoID != otherPhotoID { return json(#"{"error":"This memory is not available."}"#, status: 404) }
            await holdReplyIfNeeded(.media)
            return (try fixtureImage(), 200)
        default: return json(#"{"error":"Unexpected request in the test fixture."}"#, status: 500)
        }
    }

    private func holdReplyIfNeeded(_ route: HeldRoute) async {
        guard routeToHold == route else { return }
        routeToHold = nil
        await withCheckedContinuation { heldReply = $0 }
    }

    private func json(_ body: String, status: Int = 200) -> (Data, Int) { (Data(body.utf8), status) }
}

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// A small, synthetic image for the offline gallery, not a member upload.
private func sampleLandscape() -> Data? {
    let width = 640, height = 400
    guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    func paint(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        canvas.setFillColor(red: red, green: green, blue: blue, alpha: 1)
    }
    paint(0.95, 0.77, 0.67)
    canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
    paint(1, 0.92, 0.74)
    canvas.fillEllipse(in: CGRect(x: 440, y: 252, width: 91, height: 91))
    paint(0.52, 0.40, 0.47)
    canvas.move(to: CGPoint(x: 0, y: 140))
    for (x, y) in [(0, 224), (110, 268), (210, 209), (331, 298), (456, 211), (551, 271), (640, 224), (640, 140)] {
        canvas.addLine(to: CGPoint(x: x, y: y))
    }
    canvas.closePath()
    canvas.fillPath()
    paint(0.30, 0.47, 0.47)
    canvas.fill(CGRect(x: 0, y: 0, width: width, height: 177))
    paint(0.70, 0.72, 0.64)
    for (x, y, length) in [(64, 117, 105), (190, 49, 142), (308, 86, 148), (442, 139, 90), (507, 30, 88)] {
        canvas.fill(CGRect(x: x, y: y, width: length, height: 3))
    }
    let output = NSMutableData()
    guard let image = canvas.makeImage(),
          let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? output as Data : nil
}

actor SampleWorkspace: WorkspaceService, InboxService, DirectInviteService, DirectLockInService, TogetherPlanService,
                       TogetherMemoryService, OurWeekService, RoomTalkService, CheckInService, AtlasService, LeaveTogetherService,
                       DiscoveryBrowseService, LittlePalService {
    private enum Stage: Equatable {
        case uninvited, invited, chatting(DirectLockInState), together, leftTogether
    }

    private let owner = "sample-avery"
    private let pair = UUID(uuidString: "a1146de0-8076-409e-b34d-04b7f8b340e9")!
    private let chatID = UUID(uuidString: "12c0ef44-af7e-4edd-b102-16cf90ad4c1f")!
    private var chat: ChatKey { .shared(chatID) }
    private var yours: HomeNotes.Note?
    private var blocked = false
    private let invitationPractice: Bool
    private var stage: Stage {
        didSet {
            if stage == .together && discovery.revision > 0 { discovery.paused = true }
        }
    }
    private var discovery: OwnDiscoveryProfile = .empty
    private var sampleDiscoveryBlocks = Set<UUID>()
    private var receipts: [UUID: ChatMessage] = [:]
    private var planReceipts: [UUID: (command: TogetherPlanCommand, id: UUID)] = [:]
    private var plans: [TogetherPlan]
    private var memoryShelf: SampleMemoryShelf
    private var room: SampleRoomTalk
    private var checkIns = SampleCheckIns()
    private var atlas = SampleAtlas()
    private var samplePal = LittlePalSpace.empty
    private var palProposalVersion = 0
    private let recapExample: RecapExample?

    private struct RecapExample {
        let period: OurWeekPeriod
        let planID: UUID
        let photoID: UUID?
    }

    private var transcript: [ChatMessage] = [
        .init(id: UUID(), sequence: "1", author: .partner, text: "Still up for a walk this weekend?", createdAt: "2026-12-04T16:05:00Z"),
    ]

    init(startWithInvite: Bool = false) {
        invitationPractice = startWithInvite
        stage = startWithInvite ? .uninvited : .together
        let today = Date.now
        plans = [
            .init(id: UUID(uuidString: "52f88e54-0cd7-4638-bfbc-bb74c701014c")!, title: "Coffee and a walk",
                  note: "Meet at the corner café, then take the long way home.", day: TogetherPlanOrdering.dayKey(today, timeZone: .current),
                  completionOpensAt: Calendar.current.startOfDay(for: today), status: .accepted, version: 2,
                  yours: false, proposerName: "Sam", resolvedBy: nil),
            .init(id: UUID(uuidString: "a4359572-7de9-4547-95fc-327ecfa71d05")!, title: "Try a new dinner spot",
                  note: nil, day: nil, completionOpensAt: nil, status: .accepted, version: 2,
                  yours: true, proposerName: "Avery", resolvedBy: nil),
        ]
        memoryShelf = .init(image: startWithInvite ? nil : sampleLandscape())
        room = .init(seed: !startWithInvite)
        if startWithInvite {
            recapExample = nil
        } else {
            var fields = DiscoveryProfileFields(publicName: "Avery", areaId: "sample-city")
            fields.bio = "A weekend walk and a corner café."
            fields.interests = ["Long walks", "Cooking"]
            discovery = .init(draft: fields, revision: 1, published: fields, publicationVersion: 1,
                              paused: true, adultAttested: true, suspended: false)
            plans.append(.init(id: UUID(), title: "Make pizza together", note: "We can each pick a topping.", day: nil,
                               completionOpensAt: nil, status: .pending, version: 1, yours: false, proposerName: "Sam", resolvedBy: nil))
            let week = OurWeekPeriod.lastCompleted(at: today)
            let date = week.end.addingTimeInterval(-OurWeekPeriod.day)
            let completed = TogetherPlan(id: UUID(), title: "Coffee at the market",
                note: "We tried the little café by the flower stalls.", day: TogetherPlanOrdering.dayKey(date, timeZone: OurWeekPeriod.calendar.timeZone),
                completionOpensAt: date, status: .done, version: 3, yours: true, proposerName: "Avery", resolvedBy: "You")
            plans.append(completed)
            recapExample = .init(period: week, planID: completed.id, photoID: memoryShelf.photos.first?.id)
        }
    }

    private var hasChat: Bool {
        switch stage {
        case .uninvited, .invited, .leftTogether: false
        case .chatting, .together: !blocked
        }
    }

    func signIn(email: String, password: String) async throws -> String { owner }

    func littlePal(relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        try requireLittlePal(relationshipID, ownerID: ownerID)
        return samplePal
    }

    func saveLittlePal(_ action: LittlePalAction, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        try requireLittlePal(relationshipID, ownerID: ownerID)
        switch action {
        case .proposeAdoption(let raw, let version):
            guard let name = LittlePalName.normalized(raw) else { throw LockedInError.invalidLittlePal }
            guard samplePal.pet == nil, samplePal.adoptionVersion == version else { throw LockedInError.littlePalChanged }
            samplePal = .init(pet: nil, startDay: samplePal.startDay, proposal: samplePal.proposal,
                              adoptionRevision: version + 1, adoptionProposal: .init(name: name, version: version + 1, yours: true))
        case .confirmAdoption:
            throw LockedInError.littlePalChanged
        case .withdrawAdoption(let version):
            guard let proposal = samplePal.adoptionProposal, proposal.yours, proposal.version == version else {
                throw LockedInError.littlePalChanged
            }
            samplePal = .init(pet: nil, startDay: samplePal.startDay, proposal: samplePal.proposal, adoptionRevision: version + 1)
        case .proposeDay(let day):
            guard LittlePalDayMath.acceptsStartDay(day) else { throw LockedInError.invalidLittlePal }
            if samplePal.startDay != day, samplePal.proposal?.day != day {
                palProposalVersion += 1
                samplePal = .init(pet: samplePal.pet, startDay: samplePal.startDay,
                                  proposal: .init(day: day, version: palProposalVersion, yours: true),
                                  adoptionRevision: samplePal.adoptionVersion, adoptionProposal: samplePal.adoptionProposal)
            }
        case .withdrawDay(let version):
            guard let proposal = samplePal.proposal, proposal.yours, proposal.version == version else {
                throw LockedInError.littlePalChanged
            }
            samplePal = .init(pet: samplePal.pet, startDay: samplePal.startDay, proposal: nil,
                              adoptionRevision: samplePal.adoptionVersion, adoptionProposal: samplePal.adoptionProposal)
        case .confirmDay:
            // Sample proposals are made by Avery; only the explicit Sam simulation can accept.
            throw LockedInError.littlePalChanged
        }
        return samplePal
    }

    func confirmLittlePalDayAsPartner(_ version: Int, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        try requireLittlePal(relationshipID, ownerID: ownerID)
        guard let proposal = samplePal.proposal, proposal.yours, proposal.version == version else {
            throw LockedInError.littlePalChanged
        }
        samplePal = .init(pet: samplePal.pet, startDay: proposal.day, proposal: nil,
                          adoptionRevision: samplePal.adoptionVersion, adoptionProposal: samplePal.adoptionProposal)
        return samplePal
    }

    func confirmLittlePalAdoptionAsPartner(_ version: Int, relationshipID: UUID, ownerID: String) async throws -> LittlePalSpace {
        try requireLittlePal(relationshipID, ownerID: ownerID)
        guard let proposal = samplePal.adoptionProposal, proposal.yours, proposal.version == version else {
            throw LockedInError.littlePalChanged
        }
        samplePal = .init(pet: .init(species: .fox, name: proposal.name), startDay: samplePal.startDay,
                          proposal: samplePal.proposal, adoptionRevision: version + 1)
        return samplePal
    }

    private func requireLittlePal(_ id: UUID, ownerID: String) throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard stage == .together, id == pair, !blocked else { throw LockedInError.spaceUnavailable }
    }

    func discoveryProfileAccess(ownerID: String) async throws -> DiscoveryProfileAccess {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        return .sample(lockedIn: stage == .together)
    }

    func ownDiscoveryProfile(ownerID: String) async throws -> OwnDiscoveryProfile {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        return discovery
    }

    func saveDiscoveryDraft(_ fields: DiscoveryProfileFields, at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile {
        let access = try await discoveryProfileAccess(ownerID: ownerID)
        guard revision == discovery.revision else { throw LockedInError.discoveryProfileChanged }
        guard let draft = fields.prepared(in: access) else { throw LockedInError.invalidDiscoveryProfile }
        discovery.draft = draft
        discovery.revision += 1
        return discovery
    }

    func publishDiscoveryDraft(at revision: Int, ownerID: String) async throws -> OwnDiscoveryProfile {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard revision == discovery.revision, let draft = discovery.draft else { throw LockedInError.discoveryProfileChanged }
        discovery.published = draft
        discovery.adultAttested = true
        discovery.publicationVersion += 1
        return discovery
    }

    func setDiscoveryPaused(_ paused: Bool, ownerID: String) async throws -> OwnDiscoveryProfile {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard paused || stage != .together else { throw LockedInError.discoveryProfileUnavailable }
        discovery.paused = paused
        return discovery
    }

    private static let discoveryPhoto = DiscoveryCandidate.Photo(
        id: UUID(uuidString: "d731eac1-8db5-45ed-9da5-4aa650571909")!, width: 640, height: 400
    )

    private static let sampleCandidates: [DiscoveryCandidate] = {
        let records: [(String, String, DiscoveryProfileFields.Avatar, [String], String)] = [
            ("074b42d4-9144-40ef-9f3e-90b48432c85f", "Riley", .sun, ["Cooking", "Long walks"],
             "A slow morning, a good playlist, and somewhere new to walk."),
            ("1cac3262-8ad7-4ff9-a772-cc235d2034e4", "Jules", .moon, ["Films", "Bookstores"],
             "Ask me what I’m reading. I always have a second book going."),
            ("2ca0012c-285b-4fa2-ba7c-73a8bd78309b", "Jordan", .spark, ["Coffee", "Board games"],
             "I’ll pick the café if you pick the game.")
        ]
        return records.enumerated().map { index, entry in
            let (id, name, avatar, interests, bio) = entry
            var fields = DiscoveryProfileFields(publicName: name, areaId: "sample-city")
            fields.avatarPreset = avatar
            fields.interests = interests
            fields.bio = bio
            if index == 0 {
                fields.writtenPrompts = [.init(key: .sunday, answer: "A trail by the lake, then making dinner for friends.")]
            }
            return .init(id: UUID(uuidString: id)!, fields: fields,
                         photos: index == 0 ? [discoveryPhoto] : [],
                         recommendation: .init(sameArea: true, sameIntention: true, sharedInterests: []))
        }
    }()

    private func checkSampleBrowse(_ ownerID: String) throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard stage != .together, discovery.published != nil, !discovery.paused else {
            throw LockedInError.discoveryProfileUnavailable
        }
    }

    func discoveryDistanceSettings(ownerID: String) async throws -> DiscoveryDistanceSettings {
        try checkSampleBrowse(ownerID)
        return .init(configured: false, preference: nil)
    }

    func discoveryCandidates(search: DiscoverySearch, before: String?, ownerID: String) async throws -> DiscoveryCandidatePage {
        try checkSampleBrowse(ownerID)
        guard search == .city("sample-city"), before == nil || before == "sample_more" else {
            throw LockedInError.discoveryBrowseChanged
        }
        let rows = before == nil ? Self.sampleCandidates.prefix(2) : Self.sampleCandidates.suffix(1)
        return .init(items: rows.filter { !sampleDiscoveryBlocks.contains($0.id) },
                     nextCursor: before == nil ? "sample_more" : nil)
    }

    func discoveryCandidate(id: UUID, ownerID: String) async throws -> DiscoveryCandidate {
        try checkSampleBrowse(ownerID)
        guard !sampleDiscoveryBlocks.contains(id), let candidate = Self.sampleCandidates.first(where: { $0.id == id }) else {
            throw LockedInError.discoveryCandidateUnavailable
        }
        return candidate
    }

    func readDiscoveryPhoto(id: UUID, ownerID: String) async throws -> Data {
        try checkSampleBrowse(ownerID)
        guard id == Self.discoveryPhoto.id, let first = Self.sampleCandidates.first, !sampleDiscoveryBlocks.contains(first.id),
              let data = sampleLandscape() else { throw LockedInError.discoveryCandidateUnavailable }
        return data
    }

    func blockDiscoveryCandidate(id: UUID, ownerID: String) async throws {
        _ = try await discoveryCandidate(id: id, ownerID: ownerID)
        sampleDiscoveryBlocks.insert(id)
    }

    func reportDiscoveryCandidate(id: UUID, source: DiscoveryReportSource, reason: ReportReason, detail: String,
                                  requestID: UUID, ownerID: String) async throws {
        let candidate = try await discoveryCandidate(id: id, ownerID: ownerID)
        if case .photo(let id) = source, !candidate.photos.contains(where: { $0.id == id }) {
            throw LockedInError.discoveryCandidateUnavailable
        }
    }

    func overview() async throws -> WorkspaceOverview {
        let photographed = Set(memoryShelf.photos.compactMap(\.sourcePlanID))
        let snapshot = plans.map { plan in
            var item = plan
            item.hasMemory = photographed.contains(item.id)
            return item
        }
        return .init(user: .init(id: owner, name: "Avery", email: "avery@example.test"),
              relationship: stage == .together ? .init(id: pair, isMutuallyLockedIn: true, partner: .init(name: "Sam")) : nil,
              messaging: .init(enabled: true, conversationId: stage == .together && hasChat ? chatID : nil),
              canInviteToChat: stage == .uninvited || stage == .invited,
              lockIn: invitationPractice && stage == .together && hasChat ? .locked : nil,
              simplePlans: stage == .together && !blocked ? snapshot : nil,
              checkInWorkspace: stage == .together && !blocked ? checkIns.workspace : nil,
              atlasWorkspace: stage == .together && !blocked ? atlas.workspace : nil)
    }

    func writePlan(_ command: TogetherPlanCommand, relationshipID: UUID, ownerID: String, requestID: UUID) async throws -> UUID {
        try checkMemories(relationshipID, ownerID: ownerID)
        if let prior = planReceipts[requestID] {
            guard prior.command == command else { throw LockedInError.planChanged }
            return prior.id
        }
        let updated: TogetherPlan
        switch command {
        case .suggest(let draft):
            guard plans.filter({ $0.status == .pending }).count < 20 else { throw LockedInError.planSuggestionLimit }
            updated = .init(id: UUID(), title: draft.title, note: draft.note, day: draft.day, completionOpensAt: opening(for: draft),
                            status: .pending, version: 1, yours: true, proposerName: "Avery", resolvedBy: nil)
        case .change(let id, let version, let action):
            guard let index = plans.firstIndex(where: { $0.id == id }) else { throw LockedInError.spaceUnavailable }
            let plan = plans[index]
            guard plan.version == version else { throw LockedInError.planChanged }
            guard action.allows(plan, at: .now) else {
                throw action == .done && plan.status == .accepted ? LockedInError.planNotReady : .planChanged
            }
            if case .counter(let draft) = action {
                updated = .init(id: id, title: draft.title, note: draft.note, day: draft.day,
                                completionOpensAt: draft.day == plan.day ? plan.completionOpensAt : opening(for: draft),
                                status: .pending, version: version + 1, yours: true, proposerName: "Avery", resolvedBy: nil)
            } else {
                updated = .init(id: id, title: plan.title, note: plan.note, day: plan.day, completionOpensAt: plan.completionOpensAt,
                                status: action.nextStatus, version: version + 1, yours: plan.yours, proposerName: plan.proposerName,
                                resolvedBy: action.nextStatus == .accepted ? nil : "You")
            }
            plans.remove(at: index)
        }
        plans.insert(updated, at: 0)
        planReceipts[requestID] = (command, updated.id)
        return updated.id
    }

    private func opening(for draft: TogetherPlanDraft) -> Date? {
        guard let day = draft.day.flatMap(TogetherPlan.parseCalendarDay),
              let zone = draft.timeZone.flatMap(TimeZone.init(identifier:)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.dateComponents([.year, .month, .day], from: day)
        calendar.timeZone = zone
        return calendar.date(from: date)
    }

    func fetchMemoryGallery(relationshipID: UUID, ownerID: String) async throws -> MemoryGallery {
        try checkMemories(relationshipID, ownerID: ownerID)
        return memoryShelf.gallery
    }

    func fetchOurWeek(relationshipID: UUID, ownerID: String) async throws -> TogetherOurWeek {
        try checkMemories(relationshipID, ownerID: ownerID)
        let week = OurWeekPeriod.lastCompleted(at: .now)
        guard let recapExample, recapExample.period.start == week.start else {
            return .init(period: week, plans: [], memories: [], topic: nil)
        }
        let completed = plans.filter { $0.id == recapExample.planID && $0.status == .done }.map {
            TogetherOurWeek.Plan(id: $0.id, title: $0.title, completedAt: week.start.addingTimeInterval(5.5 * OurWeekPeriod.day))
        }
        let photos = memoryShelf.photos.filter { $0.id == recapExample.photoID }.map { photo in
            TogetherOurWeek.Memory(id: photo.id, title: photo.title, sharedAt: week.start.addingTimeInterval(4.5 * OurWeekPeriod.day),
                envelopeTitle: photo.envelopeID.flatMap { memoryShelf.gallery.envelope($0)?.title })
        }
        return .init(period: week, plans: completed, memories: photos, topic: .init(
            title: "What made us laugh this week?", discussedAt: week.start.addingTimeInterval(2.5 * OurWeekPeriod.day)))
    }

    func readRoom(in relationshipID: UUID, ownerID: String) async throws -> RoomLibrary {
        try checkMemories(relationshipID, ownerID: ownerID)
        return room.library
    }

    func readRoomThread(_ id: UUID, before: UUID?, in relationshipID: UUID, ownerID: String) async throws -> RoomThreadPage {
        try checkMemories(relationshipID, ownerID: ownerID)
        return try room.readThread(id, before: before)
    }

    func writeRoom(_ edit: RoomEdit, in relationshipID: UUID, ownerID: String) async throws -> RoomReceipt {
        try checkMemories(relationshipID, ownerID: ownerID)
        return try room.apply(edit)
    }

    func writeCheckIn(_ change: CheckInChange, in relationshipID: UUID, ownerID: String) async throws {
        try checkMemories(relationshipID, ownerID: ownerID)
        try checkIns.apply(change)
    }

    func simulateCheckInPartner() {
        if stage == .together, !blocked { checkIns.simulatePartner() }
    }

    func writeAtlas(_ action: AtlasAction, key: String, chapterID: UUID?, in relationshipID: UUID, ownerID: String) async throws {
        try checkMemories(relationshipID, ownerID: ownerID)
        try atlas.apply(action, key: key, chapterID: chapterID)
    }

    func readSavedAtlasChapter(_ id: UUID, word key: String, in relationshipID: UUID, ownerID: String) async throws -> AtlasSavedChapter {
        try checkMemories(relationshipID, ownerID: ownerID)
        guard let chapter = atlas.archive[id], chapter.word.key == key else { throw LockedInError.spaceUnavailable }
        return chapter
    }

    func simulateAtlasPartner(key: String) {
        if stage == .together, !blocked { atlas.simulatePartner(key: key) }
    }

    func readMemoryPhoto(_ id: UUID, size: MemoryPhotoSize, relationshipID: UUID, ownerID: String) async throws -> Data {
        try checkMemories(relationshipID, ownerID: ownerID)
        return try memoryShelf.image(id)
    }

    func sharePhoto(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, envelopeID: UUID?, uploadID: UUID,
                    relationshipID: UUID, ownerID: String) async throws -> MemoryReceipt {
        try checkMemories(relationshipID, ownerID: ownerID)
        if let prior = memoryShelf.gallery.photo(uploadID) {
            guard prior.sourcePlanID == sourcePlanID else { throw LockedInError.memoryChanged }
            return .init(id: prior.id, existing: nil)
        }
        let date: Date?
        if let sourcePlanID {
            if let existing = memoryShelf.photos.first(where: { $0.sourcePlanID == sourcePlanID }) {
                return .init(id: existing.id, existing: true)
            }
            guard let plan = plans.first(where: { $0.id == sourcePlanID }), plan.status == .done else {
                throw LockedInError.planChanged
            }
            date = plan.calendarDate
        } else {
            date = nil
        }
        try memoryShelf.addPhoto(photo, id: uploadID, title: title, sourcePlanID: sourcePlanID, envelopeID: envelopeID, day: date)
        return .init(id: uploadID, existing: nil)
    }

    func applyMemoryEdit(_ edit: MemoryEdit, relationshipID: UUID, ownerID: String) async throws -> UUID? {
        try checkMemories(relationshipID, ownerID: ownerID)
        return try memoryShelf.apply(edit)
    }

    func fetchMemoryVoice(photoID: UUID, pinID: UUID, noteID: UUID,
                          relationshipID: UUID, ownerID: String) async throws -> MemoryVoiceClip {
        try checkMemories(relationshipID, ownerID: ownerID)
        return try memoryShelf.voice(photoID: photoID, pinID: pinID, noteID: noteID)
    }

    private func checkMemories(_ relationshipID: UUID, ownerID: String) throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard relationshipID == pair, stage == .together, !blocked else { throw LockedInError.spaceUnavailable }
    }

    func createDirectInvite(email: String, ownerID: String) async throws -> DirectInviteReceipt {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard InviteEmail.normalized(email) == "sam@example.test" else { throw LockedInError.invalidInviteEmail }
        guard stage == .uninvited || stage == .invited else { throw LockedInError.inviteUnavailable }
        stage = .invited
        return .init(webURL: nil)
    }

    func acceptSampleInvite() -> Bool {
        guard stage == .invited else { return false }
        stage = .chatting(.available)
        transcript = []
        return true
    }

    func directLockIn(in chat: ChatKey, ownerID: String) async throws -> DirectLockInState? {
        try check(chat, ownerID: ownerID)
        if case .chatting(let state) = stage { return state }
        return invitationPractice && stage == .together ? .locked : nil
    }

    func chooseDirectLockIn(_ choice: DirectLockInChoice, in chat: ChatKey, ownerID: String) async throws -> DirectLockInState? {
        try check(chat, ownerID: ownerID)
        guard case .chatting(let current) = stage, current.allows(choice) else { throw LockedInError.lockInChanged }
        switch choice {
        case .request: stage = .chatting(.requested(UUID()))
        case .withdraw, .pass: stage = .chatting(.available)
        case .confirm: stage = .together
        }
        return try await directLockIn(in: chat, ownerID: ownerID)
    }

    func confirmAsSamplePartner(in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> DirectLockInState? {
        try check(chat, ownerID: ownerID)
        guard stage == .chatting(.requested(requestID)) else { throw LockedInError.lockInChanged }
        stage = .together
        return .locked
    }

    func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        guard stage == .together, relationshipID == pair, ownerID == owner else { throw LockedInError.spaceUnavailable }
        return .init(yours: yours,
                     partner: invitationPractice ? nil : .init(text: "I’m glad we made time for that walk. Let’s do it again soon.", updatedAt: "2026-12-04T16:00:00Z"))
    }

    func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        guard stage == .together, relationshipID == pair, ownerID == owner else { throw LockedInError.spaceUnavailable }
        guard let text = NoteText.normalized(text) else { throw LockedInError.invalidNote }
        yours = .init(text: text, updatedAt: Date().ISO8601Format())
        return try await notes(relationshipID: relationshipID, ownerID: ownerID)
    }

    func leaveTogether(_ relationshipID: UUID, ownerID: String) async throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard relationshipID == pair, stage == .together else { throw LockedInError.spaceUnavailable }
        stage = .leftTogether
    }

    func inbox(ownerID: String, before: UUID?) async throws -> InboxPage {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        let threads: [InboxThread] = hasChat ? [.init(id: chat, partnerName: "Sam", source: stage == .together ? .together : .direct)] : []
        return .init(threads: threads, nextCursor: nil, isPartial: false)
    }

    func messages(in chat: ChatKey, ownerID: String, before: String?) async throws -> ChatPage {
        try check(chat, ownerID: ownerID)
        return .init(items: transcript, nextCursor: nil)
    }

    func sendMessage(_ text: String, in chat: ChatKey, ownerID: String, requestID: UUID) async throws -> ChatMessage {
        try check(chat, ownerID: ownerID)
        guard let message = MessageText.normalized(text) else { throw LockedInError.invalidMessage }
        if let saved = receipts[requestID] { return saved }
        let saved = ChatMessage(id: UUID(), sequence: String(transcript.count + 1), author: .me, text: message, createdAt: Date().ISO8601Format())
        receipts[requestID] = saved
        transcript.append(saved)
        return saved
    }

    func block(_ chat: ChatKey, ownerID: String) async throws {
        try check(chat, ownerID: ownerID)
        blocked = true
        receipts = [:]
        transcript = []
    }

    func report(_ messageID: UUID, in chat: ChatKey, ownerID: String, reason: ReportReason, detail: String, requestID: UUID) async throws {
        try check(chat, ownerID: ownerID)
        guard transcript.contains(where: { $0.id == messageID && $0.author == .partner }) else { throw LockedInError.spaceUnavailable }
    }

    private func check(_ candidate: ChatKey, ownerID: String) throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard chat == candidate, hasChat else { throw LockedInError.spaceUnavailable }
    }

    func close() async { await discardSession() }
    func discardSession() async {
        yours = nil
        blocked = true
        receipts = [:]
        planReceipts = [:]
        plans = []
        transcript = []
    }
}

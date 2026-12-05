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

actor SampleWorkspace: WorkspaceService, InboxService, DirectInviteService, DirectLockInService, TogetherPlanService, TogetherMemoryService {
    private enum Stage: Equatable {
        case uninvited, invited, chatting(DirectLockInState), together
    }

    private let owner = "sample-avery"
    private let pair = UUID(uuidString: "a1146de0-8076-409e-b34d-04b7f8b340e9")!
    private let chatID = UUID(uuidString: "12c0ef44-af7e-4edd-b102-16cf90ad4c1f")!
    private var chat: ChatKey { .shared(chatID) }
    private var yours: HomeNotes.Note?
    private var blocked = false
    private let invitationPractice: Bool
    private var stage: Stage
    private var receipts: [UUID: ChatMessage] = [:]
    private var planReceipts: [UUID: (id: UUID, version: Int)] = [:]
    private var plans: [TogetherPlan]
    private var memoryPhotos: [TogetherMemory] = []
    private var memoryImages: [UUID: Data] = [:]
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
        if !startWithInvite, let image = sampleLandscape() {
            let id = UUID()
            memoryImages[id] = image
            memoryPhotos = [.init(id: id, title: "By the lake", sourcePlanID: nil, calendarDate: nil, yours: false)]
        }
    }

    private var hasChat: Bool {
        switch stage {
        case .uninvited, .invited: false
        case .chatting, .together: !blocked
        }
    }

    func signIn(email: String, password: String) async throws -> String { owner }

    func overview() async throws -> WorkspaceOverview {
        .init(user: .init(id: owner, name: "Avery", email: "avery@example.test"),
              relationship: stage == .together ? .init(id: pair, isMutuallyLockedIn: true, partner: .init(name: "Sam")) : nil,
              messaging: .init(enabled: true, conversationId: stage == .together && hasChat ? chatID : nil),
              canInviteToChat: stage == .uninvited || stage == .invited,
              lockIn: invitationPractice && stage == .together && hasChat ? .locked : nil,
              simplePlans: stage == .together && !blocked ? plans : nil)
    }

    func markPlanComplete(_ id: UUID, version: Int, relationshipID: UUID, ownerID: String, requestID: UUID) async throws {
        guard ownerID == owner else { throw LockedInError.accountChanged }
        guard relationshipID == pair, stage == .together, !blocked,
              let index = plans.firstIndex(where: { $0.id == id }) else { throw LockedInError.spaceUnavailable }
        if let prior = planReceipts[requestID] {
            guard prior.id == id, prior.version == version else { throw LockedInError.planChanged }
            return
        }
        let plan = plans[index]
        guard plan.version == version, plan.status == .accepted else { throw LockedInError.planChanged }
        guard plan.canComplete(at: .now) else { throw LockedInError.planNotReady }
        plans[index] = .init(id: id, title: plan.title, note: plan.note, day: plan.day, completionOpensAt: plan.completionOpensAt,
                             status: .done, version: version + 1, yours: plan.yours, proposerName: plan.proposerName, resolvedBy: "You")
        planReceipts[requestID] = (id, version)
    }

    func fetchMemories(relationshipID: UUID, ownerID: String) async throws -> [TogetherMemory] {
        try checkMemories(relationshipID, ownerID: ownerID)
        return memoryPhotos
    }

    func readMemoryPhoto(_ id: UUID, size: MemoryPhotoSize, relationshipID: UUID, ownerID: String) async throws -> Data {
        try checkMemories(relationshipID, ownerID: ownerID)
        guard let data = memoryImages[id] else { throw LockedInError.spaceUnavailable }
        return data
    }

    func sharePhoto(_ photo: PreparedMemoryPhoto, title: String, sourcePlanID: UUID?, uploadID: UUID,
                    relationshipID: UUID, ownerID: String) async throws -> MemoryReceipt {
        try checkMemories(relationshipID, ownerID: ownerID)
        if let prior = memoryPhotos.first(where: { $0.id == uploadID }) {
            guard prior.sourcePlanID == sourcePlanID else { throw LockedInError.memoryChanged }
            return .init(id: prior.id, existing: nil)
        }
        let date: Date?
        if let sourcePlanID {
            if let existing = memoryPhotos.first(where: { $0.sourcePlanID == sourcePlanID }) {
                return .init(id: existing.id, existing: true)
            }
            guard let plan = plans.first(where: { $0.id == sourcePlanID }), plan.status == .done else {
                throw LockedInError.planChanged
            }
            date = plan.calendarDate
        } else {
            date = nil
        }
        guard memoryPhotos.count < 24 else { throw LockedInError.memoryShelfFull }
        memoryImages[uploadID] = photo.jpeg
        memoryPhotos.insert(.init(id: uploadID, title: title, sourcePlanID: sourcePlanID, calendarDate: date, yours: true), at: 0)
        return .init(id: uploadID, existing: nil)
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

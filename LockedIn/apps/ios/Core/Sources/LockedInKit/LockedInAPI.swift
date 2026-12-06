import Foundation

public struct LockedInAPI: WorkspaceService, DirectInviteService, TogetherPlanService {
    typealias Load = @Sendable (URLRequest) async throws -> (Data, Int)
    enum RequestPurpose: Equatable { case standard, directInvite, directLockIn, roadmapPlan, memoryUpload, memoryEdit, roomTalk, checkIn, atlas, discoveryProfile, discoveryBrowse, discoveryMatching, littlePal }

    private static let openingTimeout: TimeInterval = 90
    private static let requestTimeout: TimeInterval = 15
    private let origin: URL
    private let send: Load
    private let discard: @Sendable () -> Void

    public init(origin: URL) throws {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        config.timeoutIntervalForRequest = Self.openingTimeout
        config.timeoutIntervalForResource = Self.openingTimeout + 10
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        do {
            try self.init(origin: origin, send: { request in
                let (data, response) = try await session.data(for: request)
                guard let response = response as? HTTPURLResponse else { throw LockedInError.unexpectedResponse }
                return (data, response.statusCode)
            }, discard: { session.invalidateAndCancel() })
        } catch {
            session.invalidateAndCancel()
            throw error
        }
    }

    init(origin: URL, send: @escaping Load, discard: @escaping @Sendable () -> Void = {}) throws {
        guard var parts = URLComponents(url: origin, resolvingAgainstBaseURL: false),
              parts.scheme == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { throw LockedInError.invalidOrigin }
        parts.path = ""
        guard let root = parts.url else { throw LockedInError.invalidOrigin }
        self.origin = root
        self.send = send
        self.discard = discard
    }

    public func signIn(email: String, password: String) async throws -> String {
        let body = try JSONEncoder().encode(["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "password": password])
        let payload = try await request("/api/auth/sign-in/email", method: "POST", body: body, signingIn: true)
        let response = try decode(SignInReply.self, data: payload)
        guard response.user.emailVerified else { throw LockedInError.emailNotVerified }
        guard !response.user.id.isEmpty else { throw LockedInError.unexpectedResponse }
        return response.user.id
    }

    public func overview() async throws -> WorkspaceOverview {
        try await decode(WorkspaceOverview.self, data: request("/api/journey/overview"))
    }

    func createDirectInvite(email: String, ownerID: String) async throws -> DirectInviteReceipt {
        guard let address = InviteEmail.normalized(email) else { throw LockedInError.invalidInviteEmail }
        // This legacy route binds the sender to its authenticated session. Check the
        // identity and feature gate on this same, isolated session before posting.
        let summary = try await overview()
        guard summary.user.id == ownerID else { throw LockedInError.accountChanged }
        guard summary.allowsDirectInvite else { throw LockedInError.inviteUnavailable }
        guard summary.user.email.lowercased() != address else { throw LockedInError.invalidInviteEmail }
        try Task.checkCancellation()
        let body = try JSONEncoder().encode(["email": address])
        let data = try await request("/api/journey/invites", method: "POST", body: body, purpose: .directInvite)
        let saved = try decode(InviteReply.self, data: data)
        guard UUID(uuidString: saved.token) != nil,
              var page = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            throw LockedInError.unexpectedResponse
        }
        page.path = "/journey"
        page.queryItems = [URLQueryItem(name: "invite", value: saved.token)]
        guard let url = page.url else { throw LockedInError.unexpectedResponse }
        return .init(webURL: url)
    }

    public func notes(relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        try await decode(HomeNotes.self, data: request(notesPath(relationshipID), ownerID: ownerID))
    }

    func writePlan(_ command: TogetherPlanCommand, relationshipID: UUID, ownerID: String, requestID: UUID) async throws -> UUID {
        var path = "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/plans"
        let requestId = requestID.uuidString.lowercased()
        let payload: PlanWrite
        switch command {
        case .suggest(let draft):
            payload = .init(requestId: requestId, plan: draft)
        case .change(let id, let version, let action):
            guard (1...2_000_000_000).contains(version) else { throw LockedInError.planChanged }
            path += "/\(id.uuidString.lowercased())"
            let draft: TogetherPlanDraft?
            if case .counter(let fields) = action { draft = fields }
            else { draft = nil }
            payload = .init(requestId: requestId, action: action.wireValue, version: version, plan: draft)
        }
        let data = try await request(path, method: "POST", body: JSONEncoder().encode(payload), ownerID: ownerID,
                                     ownerHeader: "X-Roadmap-Owner", purpose: .roadmapPlan)
        let receipt = try decode(PlanReceipt.self, data: data)
        if let id = command.planID, receipt.id != id { throw LockedInError.unexpectedResponse }
        return receipt.id
    }

    public func share(_ text: String, relationshipID: UUID, ownerID: String) async throws -> HomeNotes {
        guard let trimmed = NoteText.normalized(text) else { throw LockedInError.invalidNote }
        let body = try JSONEncoder().encode(["text": trimmed])
        return try await decode(HomeNotes.self, data: request(notesPath(relationshipID), method: "PUT", body: body, ownerID: ownerID))
    }

    public func close() async {
        defer { discard() }
        _ = try? await request("/api/auth/sign-out", method: "POST", body: Data("{}".utf8))
    }

    public func discardSession() async { discard() }

    private func notesPath(_ relationshipID: UUID) -> String {
        "/api/journey/relationships/\(relationshipID.uuidString.lowercased())/home-notes"
    }

    func request(_ path: String, method: String = "GET", body: Data? = nil, ownerID: String? = nil,
                 ownerHeader: String = "X-Together-Owner", signingIn: Bool = false,
                 purpose: RequestPurpose = .standard, accept: String = "application/json",
                 contentType: String = "application/json") async throws -> Data {
        guard path.hasPrefix("/api/"), let url = URL(string: path, relativeTo: origin)?.absoluteURL,
              url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port else { throw LockedInError.invalidOrigin }
        // The first request can have to wait for the web service and API to wake.
        let isOpening = signingIn || path == "/api/journey/overview"
        let timeout = isOpening ? Self.openingTimeout : purpose == .memoryUpload ? 40 : Self.requestTimeout
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.mainDocumentURL = origin
        request.httpMethod = method
        request.httpBody = body
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if method != "GET" { request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin") }
        if let ownerID { request.setValue(ownerID, forHTTPHeaderField: ownerHeader) }

        let (data, status): (Data, Int)
        do { (data, status) = try await send(request) }
        catch let error as LockedInError { throw error }
        catch { throw LockedInError.connection }

        if (200..<300).contains(status) { return data }
        let problem = try? JSONDecoder().decode(ErrorReply.self, from: data)
        if problem?.code == "EMAIL_NOT_VERIFIED" { throw LockedInError.emailNotVerified }
        if purpose == .littlePal {
            if status == 400 { throw LockedInError.invalidLittlePal }
            if status == 409, problem?.code == "LITTLE_PAL_CHANGED" { throw LockedInError.littlePalChanged }
        }
        if purpose == .directInvite {
            if status == 400 { throw LockedInError.invalidInviteEmail }
            if status == 409 { throw LockedInError.inviteUnavailable }
        }
        // These two business conflicts are distinct from the same status used by
        // the account-identity guard. Unknown conflicts still fail closed.
        if purpose == .directLockIn, status == 409,
           problem?.error == "This Lock In request changed. Review the latest choice." ||
           problem?.error == "You can’t lock in from this chat right now." {
            throw LockedInError.lockInChanged
        }
        if purpose == .roadmapPlan, status == 400 { throw LockedInError.invalidPlan }
        if purpose == .roadmapPlan, status == 409 {
            switch problem?.error {
            case "This plan changed. Review the latest version before replying.",
                 "That action isn’t available for this plan.",
                 "This request was already used for a different change.":
                throw LockedInError.planChanged
            case "You can mark this plan done once its scheduled day starts.":
                throw LockedInError.planNotReady
            case "Reply to or withdraw an open suggestion before adding another one.":
                throw LockedInError.planSuggestionLimit
            default: break
            }
        }
        if purpose == .memoryUpload {
            if status == 400 || status == 413 { throw LockedInError.invalidMemoryPhoto }
            if status == 409 {
                switch problem?.error {
                case "This plan isn’t marked done. Return to Plans to check its status.": throw LockedInError.planChanged
                case "This space can hold 24 photos. Remove a photo you added before adding another.": throw LockedInError.memoryShelfFull
                case "This photo is already saved. Open it from Memories.": throw LockedInError.memoryChanged
                default: break
                }
            }
        }
        if purpose == .memoryEdit {
            if status == 400 { throw LockedInError.invalidMemoryEdit }
            if status == 413 { throw LockedInError.invalidMemoryVoice }
            if status == 409 {
                switch problem?.error {
                case "This space can hold 24 envelopes.": throw LockedInError.memoryEnvelopeLimit
                case "Each person needs to remove their own caption before the envelope can be removed.": throw LockedInError.memoryEnvelopeHasCaptions
                case "This photo already has eight details. Add your side to an existing pin.": throw LockedInError.memoryPinLimit
                case "Choose a cover photo that is still in this envelope.",
                     "One of these photos was moved. Reopen the picker to see where it is now.":
                    throw LockedInError.memoryChanged
                default: break
                }
            }
        }
        if purpose == .roomTalk {
            if status == 400 { throw LockedInError.invalidRoomEdit }
            if status == 409 {
                switch problem?.error {
                case "This topic has changed. Check its latest status and try again.",
                     "This shelf was already saved with a different name.",
                     "This topic was already saved with a different question.",
                     "This reply was already sent with different wording.":
                    throw LockedInError.roomChanged
                case "You already have a shelf with that name.": throw LockedInError.roomShelfExists
                case "This room can hold up to 24 custom shelves. Pick an existing shelf for your topic.": throw LockedInError.roomShelfLimit
                case "This room has reached its 250-topic limit.": throw LockedInError.roomTopicLimit
                default: break
                }
            }
        }
        if purpose == .checkIn {
            if status == 400 { throw LockedInError.invalidCheckIn }
            if status == 409 {
                switch problem?.error {
                case "Earlier check-in chapters cannot be changed.",
                     "Answers cannot be changed after you consent to reveal them.",
                     "Finish the current check-in together before choosing another conversation.":
                    throw LockedInError.checkInChanged
                default: break
                }
            }
        }
        if purpose == .atlas {
            if status == 400 { throw LockedInError.invalidAtlasEdit }
            if status == 409 {
                switch problem?.error {
                case "This meaning chapter can no longer be edited.",
                     "The understanding check is already complete for this chapter.",
                     "Both private meanings must be ready first.",
                     "Your partner has not submitted what they heard yet.",
                     "Confirm that both people feel understood before defining shared ground.",
                     "The definition choice has already begun.",
                     "Both personal proposals must be ready before choosing.",
                     "Your partner moved this choice forward. Refresh and continue together.",
                     "A newer shared draft is ready. Refresh before editing it.",
                     "A newer shared draft is ready. Review it before approving.":
                    throw LockedInError.atlasChanged
                default: break
                }
            }
        }
        if purpose == .discoveryProfile {
            if status == 400 { throw LockedInError.invalidDiscoveryProfile }
            if status == 403 || status == 404 { throw LockedInError.discoveryProfileUnavailable }
            if status == 409 {
                switch problem?.error {
                case "Your draft changed. Reload before publishing or saving.": throw LockedInError.discoveryProfileChanged
                case "Your photo or draft changed. Reload before trying again.",
                     "This photo changed or is not eligible for this decision.": throw LockedInError.discoveryProfileChanged
                case "Remove any photos that are not approved before publishing.",
                     "New photo publication is paused. Remove the photos from your draft to publish without them.":
                    throw LockedInError.discoveryPhotosNeedReview
                default: break
                }
            }
        }
        if purpose == .discoveryMatching {
            switch (status, problem?.error) {
            case (400, _): throw DiscoveryPreferenceError.invalidMatching
            case (409, "Your saved matching preferences changed. Reload them before saving again."):
                throw DiscoveryPreferenceError.matchingChanged
            case (409, "Confirm your birthday to continue after a change or recent removal."):
                throw DiscoveryPreferenceError.birthdayConfirmation
            case (409, "You can change your birthday or set up again once the 30-day correction window ends."):
                throw DiscoveryPreferenceError.birthdayCooldown
            default: break
            }
        }
        if purpose == .discoveryBrowse {
            switch (status, problem?.error) {
            case (403, "Confirm your current location before using local Discovery."):
                throw LockedInError.discoveryLocationRequired
            case (403, "Complete your private matching setup before using Discovery."):
                throw LockedInError.discoveryMatchingRequired
            case (409, "Your Discovery preferences changed. Refresh your search."), (400, "Please check your discovery search."):
                throw LockedInError.discoveryBrowseChanged
            case (400, "Please check your safety request."): throw LockedInError.invalidReport
            case (400, "Search for your location again before saving."): throw DiscoveryPreferenceError.invalidLocationToken
            case (403, _): throw LockedInError.discoveryProfileUnavailable
            case (404, _): throw LockedInError.discoveryCandidateUnavailable
            default: break // Account changes still fail closed.
            }
        }
        switch status {
        case 401: throw signingIn ? LockedInError.wrongCredentials : .sessionExpired
        case 403, 404: throw LockedInError.spaceUnavailable
        case 409: throw LockedInError.accountChanged
        case 429: throw LockedInError.tooManyRequests
        default: throw LockedInError.unexpectedResponse
        }
    }

    func decode<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw LockedInError.unexpectedResponse }
    }

    private struct SignInReply: Decodable {
        struct User: Decodable {
            let id: String
            let emailVerified: Bool
        }
        let user: User
    }

    private struct InviteReply: Decodable { let token: String }
    private struct ErrorReply: Decodable { let code: String?; let error: String? }
    private struct PlanWrite: Encodable {
        let requestId: String
        var action: String? = nil
        var version: Int? = nil
        var plan: TogetherPlanDraft? = nil
    }
    private struct PlanReceipt: Decodable { let id: UUID }
}

// JSON endpoints never need to redirect. Never forward credentials or cookies to another URL.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

import Foundation
import Observation

@MainActor @Observable public final class DiscoveryBrowseStore {
    public private(set) var access: DiscoveryProfileAccess?
    public private(set) var distance: DiscoveryDistanceSettings?
    public private(set) var gate: DiscoveryBrowseGate?
    public private(set) var search: DiscoverySearch?
    public private(set) var expiresAt: Date?
    public private(set) var page: DiscoveryCandidatePage?
    public private(set) var candidate: DiscoveryCandidate?
    public private(set) var issue: LockedInError?
    public private(set) var detailIssue: LockedInError?
    public private(set) var safetyIssue: LockedInError?
    public private(set) var safetyNotice: String?
    public private(set) var notice: String?
    public private(set) var isLoading = false
    public private(set) var isOpening = false
    public private(set) var isSubmittingSafety = false
    public var hasPreviousPage: Bool { cursors.count > 1 }

    private let service: any DiscoveryBrowseService
    private let ownerID: String
    private let onSessionFailure: @MainActor (LockedInError) async -> Void
    private let onBlocked: @MainActor () -> Void
    private let now: @MainActor () -> Date
    private var cursors: [String?] = [nil]
    @ObservationIgnored private var requestedCity: String?
    @ObservationIgnored private var blocked = Set<UUID>()
    @ObservationIgnored private var visit = UUID()
    @ObservationIgnored private var detailVisit = UUID()
    @ObservationIgnored private var isValid = true
    @ObservationIgnored private var writtenReports = Set<UUID>()
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    init(service: any DiscoveryBrowseService, ownerID: String,
         now: @escaping @MainActor () -> Date = { .now },
         onBlocked: @escaping @MainActor () -> Void = {},
         onSessionFailure: @escaping @MainActor (LockedInError) async -> Void = { _ in }) {
        self.service = service
        self.ownerID = ownerID
        self.now = now
        self.onBlocked = onBlocked
        self.onSessionFailure = onSessionFailure
    }

    public func hidePrivateContent() {
        visit = UUID()
        closeCandidate()
        access = nil
        distance = nil
        search = nil
        gate = nil
        expiresAt = nil
        page = nil
        issue = nil
        notice = nil
        cursors = [nil]
        isLoading = false
    }

    func invalidate() {
        isValid = false
        hidePrivateContent()
        blocked.removeAll()
        writtenReports.removeAll()
        requestedCity = nil
    }

    public func load(city: String? = nil) async {
        let opening = visit
        while isSubmittingSafety, current(opening) {
            await withCheckedContinuation { waiters.append($0) }
        }
        guard current(opening), !isLoading else { return }
        if let city {
            guard case .city = search, access?.location?.required != true, access?.label(for: city) != nil else { return }
            requestedCity = city
        }
        hidePrivateContent()
        let ticket = visit
        isLoading = true
        defer { if visit == ticket { isLoading = false } }
        do {
            let access = try await service.discoveryProfileAccess(ownerID: ownerID)
            guard current(ticket) else { return }
            self.access = access
            guard access.canDiscover, !access.lockedIn else {
                gate = access.lockedIn ? .lockedIn : .unavailable
                return
            }
            let profile = try await service.ownDiscoveryProfile(ownerID: ownerID)
            guard current(ticket) else { return }
            if let blocked = access.browseGate(profile: profile, now: now()) { gate = blocked; return }
            guard let published = profile.published else { return }
            let query: DiscoverySearch
            if access.worldwide {
                query = .nearby
            } else if access.location?.required == true, let area = access.location?.areaId {
                query = .city(area)
            } else {
                let settings = try await service.discoveryDistanceSettings(ownerID: ownerID)
                guard current(ticket) else { return }
                distance = settings
                let area = requestedCity.flatMap { access.label(for: $0) != nil ? $0 : nil } ?? published.areaId
                query = settings.preference != nil ? .distance : .city(area)
            }
            search = query
            expiresAt = access.checkExpiresAt
            try await fetchPage(search: query, history: [nil], ticket: ticket)
        } catch {
            await resolve(error, in: ticket, forPage: true)
        }
    }

    public func nextPage() async {
        guard let next = page?.nextCursor else { return }
        await paginate(cursors + [next])
    }

    public func previousPage() async {
        guard hasPreviousPage else { return }
        await paginate(Array(cursors.dropLast()))
    }

    public func expire(_ deadline: Date) {
        guard expiresAt == deadline, deadline <= now() else { return }
        hidePrivateContent()
        gate = .location
    }

    public func closeCandidate() {
        detailVisit = UUID()
        candidate = nil
        detailIssue = nil
        safetyIssue = nil
        safetyNotice = nil
        isOpening = false
    }

    public func openCandidate(_ id: UUID) async {
        guard isValid, !Task.isCancelled, !isLoading, !isSubmittingSafety, gate == nil,
              page?.items.contains(where: { $0.id == id }) == true, !blocked.contains(id) else { return }
        if let expiresAt, expiresAt <= now() { expire(expiresAt); return }
        closeCandidate()
        notice = nil
        let ticket = visit
        let detail = detailVisit
        isOpening = true
        defer { if detailVisit == detail { isOpening = false } }
        do {
            let latest = try await service.discoveryProfileAccess(ownerID: ownerID)
            guard current(ticket), detailVisit == detail else { return }
            guard latest.canDiscover, !latest.lockedIn else {
                hidePrivateContent()
                gate = latest.lockedIn ? .lockedIn : .unavailable
                return
            }
            if latest.needsMatching { hidePrivateContent(); gate = .matching; return }
            guard latest.location == access?.location, latest.matching == access?.matching else {
                hidePrivateContent()
                issue = .discoveryBrowseChanged
                return
            }
            let owner = try await service.ownDiscoveryProfile(ownerID: ownerID)
            guard current(ticket), detailVisit == detail else { return }
            if let blocked = latest.browseGate(profile: owner, now: now()) {
                hidePrivateContent()
                gate = blocked
                return
            }
            let fresh = try await service.discoveryCandidate(id: id, ownerID: ownerID)
            guard current(ticket), detailVisit == detail, !blocked.contains(id) else { return }
            if let expiresAt, expiresAt <= now() { expire(expiresAt); return }
            candidate = fresh
        } catch {
            guard detailVisit == detail else { return }
            if current(ticket), error as? LockedInError == .discoveryCandidateUnavailable, let page {
                self.page = .init(items: page.items.filter { $0.id != id }, nextCursor: page.nextCursor)
            }
            await resolve(error, in: ticket, forPage: false)
        }
    }

    public func photo(_ photoID: UUID, in profileID: UUID) async -> Data? {
        guard isValid, !Task.isCancelled, candidate?.id == profileID,
              candidate?.photos.contains(where: { $0.id == photoID }) == true else { return nil }
        let ticket = visit
        let detail = detailVisit
        do {
            let bytes = try await service.readDiscoveryPhoto(id: photoID, ownerID: ownerID)
            guard current(ticket), detailVisit == detail else { return nil }
            if let expiresAt, expiresAt <= now() { expire(expiresAt); return nil }
            return bytes
        } catch let failure as LockedInError where failure.endsSession {
            if detailVisit == detail { await resolve(failure, in: ticket, forPage: false) }
            return nil
        } catch {
            return nil
        }
    }

    public func clearSafetyIssue() { safetyIssue = nil }

    public func previewPhoto(_ photoID: UUID, in profileID: UUID) async -> Data? {
        func visibleOnPage() -> Bool {
            gate == nil && page?.items.contains {
                $0.id == profileID && $0.photos.first?.id == photoID
            } == true
        }
        let ticket = visit
        guard current(ticket), visibleOnPage() else { return nil }
        do {
            let bytes = try await service.readDiscoveryPhoto(id: photoID, ownerID: ownerID)
            guard current(ticket), visibleOnPage() else { return nil }
            if let expiresAt, expiresAt <= now() { expire(expiresAt); return nil }
            return bytes
        } catch let failure as LockedInError where failure.endsSession {
            if current(ticket) { await resolve(failure, in: ticket, forPage: true) }
            return nil
        } catch { return nil }
    }

    @discardableResult public func block(_ profileID: UUID) async -> Bool {
        await submitSafety(for: profileID) {
            try await service.blockDiscoveryCandidate(id: profileID, ownerID: ownerID)
            guard isValid else { return }
            blocked.insert(profileID)
            if let page { self.page = .init(items: eligible(page.items), nextCursor: page.nextCursor) }
            onBlocked()
            closeCandidate()
            notice = "Contact blocked."
        }
    }

    @discardableResult public func report(_ source: DiscoveryReportSource, in profileID: UUID, reason: ReportReason,
                                          detail: String, requestID: UUID) async -> Bool {
        guard let detail = ReportDetail.normalized(detail), !writtenReports.contains(requestID) else { return false }
        if case .photo(let id) = source,
           candidate?.photos.contains(where: { $0.id == id }) != true { return false }
        return await submitSafety(for: profileID) {
            try await service.reportDiscoveryCandidate(id: profileID, source: source, reason: reason, detail: detail,
                                                        requestID: requestID, ownerID: ownerID)
            guard isValid else { return }
            writtenReports.insert(requestID)
            if candidate?.id == profileID { safetyNotice = "Report received for moderator review." }
        }
    }

    private func submitSafety(for id: UUID, write: () async throws -> Void) async -> Bool {
        guard isValid, !Task.isCancelled, !isSubmittingSafety, candidate?.id == id, gate == nil else { return false }
        if let expiresAt, expiresAt <= now() { expire(expiresAt); return false }
        let ticket = visit
        let detail = detailVisit
        safetyIssue = nil
        safetyNotice = nil
        isSubmittingSafety = true
        defer {
            isSubmittingSafety = false
            let waiting = waiters
            waiters.removeAll()
            for waiter in waiting { waiter.resume() }
        }
        do {
            try Task.checkCancellation()
            try await write()
            return current(ticket)
        } catch {
            guard current(ticket), detailVisit == detail else { return false }
            let failure = error as? LockedInError ?? .unexpectedResponse
            if failure.endsSession { await resolve(failure, in: ticket, forPage: false) }
            else { safetyIssue = failure }
            return false
        }
    }

    private func paginate(_ history: [String?]) async {
        guard isValid, !Task.isCancelled, !isLoading, !isSubmittingSafety,
              let search, gate == nil else { return }
        let ticket = visit
        isLoading = true
        issue = nil
        defer { if visit == ticket { isLoading = false } }
        do { try await fetchPage(search: search, history: history, ticket: ticket) }
        catch { await resolve(error, in: ticket, forPage: true) }
    }

    private func fetchPage(search: DiscoverySearch, history: [String?], ticket: UUID) async throws {
        if let expiresAt, expiresAt <= now() { expire(expiresAt); return }
        let fresh = try await service.discoveryCandidates(search: search, before: history.last ?? nil, ownerID: ownerID)
        guard current(ticket) else { return }
        if let expiresAt, expiresAt <= now() { expire(expiresAt); return }
        guard fresh.isConsistent, fresh.nextCursor.map({ !history.contains($0) }) != false else {
            throw LockedInError.discoveryBrowseChanged
        }
        page = .init(items: eligible(fresh.items), nextCursor: fresh.nextCursor)
        cursors = history
    }

    private func eligible(_ items: [DiscoveryCandidate]) -> [DiscoveryCandidate] {
        items.filter { !blocked.contains($0.id) }
    }

    private func resolve(_ error: any Error, in ticket: UUID, forPage: Bool) async {
        guard current(ticket) else { return }
        let failure = error as? LockedInError ?? .unexpectedResponse
        if failure.endsSession {
            invalidate()
            await onSessionFailure(failure)
        } else if failure == .discoveryLocationRequired || failure == .discoveryMatchingRequired {
            hidePrivateContent()
            gate = failure == .discoveryLocationRequired ? .location : .matching
        } else if failure == .discoveryProfileUnavailable {
            hidePrivateContent()
            gate = .unavailable
        } else if forPage {
            page = nil
            issue = failure
        } else {
            candidate = nil
            detailIssue = failure
        }
    }

    private func current(_ ticket: UUID) -> Bool {
        isValid && visit == ticket && !Task.isCancelled
    }
}

import Foundation
import Observation

@MainActor @Observable public final class LittlePalStore {
    public private(set) var accessibleRelationshipID: UUID?
    public private(set) var data: LittlePalSpace?
    public private(set) var lastVerifiedAt: Date?
    public private(set) var isBusy = false
    public private(set) var issue: LockedInError?
    // A widget can keep its last verified lease while the app is merely covered.
    public private(set) var widgetRelationshipID: UUID?

    @ObservationIgnored private var work: UUID?
    private let service: any LittlePalService
    private let ownerID: String
    private let onSessionFailure: @MainActor (LockedInError) async -> Void

    init(service: any LittlePalService, ownerID: String,
         onSessionFailure: @escaping @MainActor (LockedInError) async -> Void) {
        self.service = service
        self.ownerID = ownerID
        self.onSessionFailure = onSessionFailure
    }

    func allowAccess(in id: UUID) {
        guard accessibleRelationshipID != id else { return }
        hidePrivateContent(keepingWidgetLease: widgetRelationshipID == id)
        accessibleRelationshipID = id
    }

    func hidePrivateContent(keepingWidgetLease: Bool = false) {
        work = nil
        accessibleRelationshipID = nil
        data = nil
        lastVerifiedAt = nil
        issue = nil
        isBusy = false
        if !keepingWidgetLease { widgetRelationshipID = nil }
    }

    public func load(in id: UUID, quietly: Bool = false) async {
        await perform(in: id, quietly: quietly) { try await self.service.littlePal(relationshipID: id, ownerID: self.ownerID) }
    }

    public func save(_ action: LittlePalAction, in id: UUID) async {
        guard data != nil else { return }
        await perform(in: id) { try await self.service.saveLittlePal(action, relationshipID: id, ownerID: self.ownerID) }
    }

    public func confirmSampleAdoptionAsPartner(_ version: Int, in id: UUID) async {
        guard let sample = service as? SampleWorkspace else { return }
        await perform(in: id) { try await sample.confirmLittlePalAdoptionAsPartner(version, relationshipID: id, ownerID: self.ownerID) }
    }

    func confirmSampleDayAsPartner(_ version: Int, in id: UUID) async {
        guard let sample = service as? SampleWorkspace else { return }
        await perform(in: id) { try await sample.confirmLittlePalDayAsPartner(version, relationshipID: id, ownerID: self.ownerID) }
    }

    private func perform(in id: UUID, quietly: Bool = false, request: () async throws -> LittlePalSpace) async {
        guard accessibleRelationshipID == id, work == nil, !Task.isCancelled else { return }
        let ticket = UUID()
        work = ticket
        isBusy = true
        if !quietly { issue = nil }
        defer { if work == ticket { work = nil; isBusy = false } }
        do {
            let value = try await request()
            guard work == ticket, !Task.isCancelled else { return }
            apply(value, in: id)
            if !quietly || issue != .littlePalChanged { issue = nil }
        } catch {
            guard work == ticket, !Task.isCancelled else { return }
            let failure = (error as? LockedInError) ?? .unexpectedResponse
            if failure == .littlePalChanged {
                do {
                    let latest = try await service.littlePal(relationshipID: id, ownerID: ownerID)
                    guard work == ticket, !Task.isCancelled else { return }
                    apply(latest, in: id)
                } catch {
                    guard work == ticket, !Task.isCancelled else { return }
                    await fail((error as? LockedInError) ?? .unexpectedResponse)
                    return
                }
            }
            await fail(failure)
        }
    }

    private func apply(_ value: LittlePalSpace, in id: UUID) {
        data = value
        lastVerifiedAt = .now
        widgetRelationshipID = id
    }

    private func fail(_ failure: LockedInError) async {
        if failure == .spaceUnavailable || failure.endsSession {
            data = nil
            lastVerifiedAt = nil
            widgetRelationshipID = nil
        }
        issue = failure
        if failure.endsSession { await onSessionFailure(failure) }
    }
}

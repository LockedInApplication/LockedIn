import LockedInKit
import SwiftUI

struct PlansView: View {
    let store: LockedInStore
    let relationshipID: UUID

    private var hasSpace: Bool { store.hasPlansSpace(relationshipID) }

    var body: some View {
        WorkspacePage {
            Text("Plans")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text(store.isSample ? "Sample plans · Changes stay on this device." : "Things you’ve agreed to do together.")
                .foregroundStyle(LockedInTheme.muted)
            if hasSpace, let plans = store.plans {
                if plans.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("No plans yet.").font(.system(.title2, design: .serif))
                        Text("Your shared plans will appear here.").foregroundStyle(LockedInTheme.muted)
                    }
                    .lockedInCard()
                } else {
                    TimelineView(.everyMinute) { clock in
                        VStack(alignment: .leading, spacing: 24) {
                            section("Coming up", TogetherPlanOrdering.agreed(in: plans, now: clock.date))
                            section("Suggestions", plans.filter { $0.status == .pending })
                            section("Past plans", plans.filter { $0.status != .pending && $0.status != .accepted })
                        }
                    }
                }
                if !store.isSample {
                    Link(destination: LockedInSite.page("/journey?view=roadmap")) {
                        Label("Suggest or edit plans on the web", systemImage: "arrow.up.right")
                            .font(.subheadline)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            } else {
                PlansUnavailable(store: store, message: "Plans aren’t available in this space right now.")
            }
        }
        .navigationTitle("Plans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: relationshipID) { if hasSpace, !store.isSample { await store.refresh() } }
        .refreshable { await store.refresh() }
    }

    @ViewBuilder private func section(_ title: String, _ plans: [TogetherPlan]) -> some View {
        if !plans.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
                ForEach(plans) { plan in
                    NavigationLink(value: TogetherRoute.plan(relationshipID: relationshipID, planID: plan.id)) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: plan.title).font(.headline)
                                Text(plan.calendarCopy).font(.subheadline).foregroundStyle(LockedInTheme.muted)
                                if plan.status != .accepted {
                                    Text(plan.statusCopy).font(.footnote.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                                }
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right").foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                        }
                        .lockedInCard()
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PlanDetailView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let planID: UUID
    let onOpenMemory: (UUID) -> Void

    private var plan: TogetherPlan? {
        guard store.hasPlansSpace(relationshipID) else { return nil }
        return store.plans?.first { $0.id == planID }
    }

    var body: some View {
        WorkspacePage {
            if let plan {
                VStack(alignment: .leading, spacing: 10) {
                    Label(plan.statusCopy, systemImage: plan.status == .done ? "checkmark.circle" : "calendar")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                    Text(verbatim: plan.title)
                        .font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text(plan.calendarCopy).foregroundStyle(LockedInTheme.muted)
                }
                if let note = plan.note, !note.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Plan note").font(.headline)
                        Text(verbatim: note).fixedSize(horizontal: false, vertical: true)
                    }
                    .lockedInCard()
                }
                if plan.status == .accepted {
                    TimelineView(.everyMinute) { clock in completion(plan, now: clock.date) }
                } else if plan.status == .done {
                    Text(plan.resolvedBy.map { $0 == "You" ? "Marked complete by you." : "Marked complete by \($0)." }
                         ?? "This plan is complete.")
                        .foregroundStyle(LockedInTheme.muted)
                    PlanMemorySection(store: store, relationshipID: relationshipID, plan: plan, onOpen: onOpenMemory)
                } else if plan.status == .pending {
                    Text("You can mark it complete once you’ve both agreed. Replying to suggestions is on the web for now.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if let issue = store.planIssue, issue.id == planID {
                    Text(issue.error.planCompletionCopy).font(.footnote).foregroundStyle(LockedInTheme.accent)
                }
            } else {
                PlansUnavailable(store: store, message: unavailableCopy)
            }
        }
        .navigationTitle("Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: planID) { if store.hasPlansSpace(relationshipID), !store.isSample { await store.refresh() } }
        .refreshable { await store.refreshPlanDetail(planID, in: relationshipID) }
    }

    private var unavailableCopy: String {
        if let issue = store.planIssue, issue.id == planID { return issue.error.planCompletionCopy }
        return "This plan isn’t available in your space right now."
    }

    private func completion(_ plan: TogetherPlan, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let opening = plan.completionAvailableAt, opening > now {
                Text("You can mark this complete on \(opening.formatted(date: .abbreviated, time: .shortened)).")
                    .foregroundStyle(LockedInTheme.muted)
            } else {
                Text(store.isSample ? "This only updates the sample." : "Both of you will see the plan as complete.")
                    .foregroundStyle(LockedInTheme.muted)
            }
            Button {
                Task { await store.completePlan(plan.id, version: plan.version, in: relationshipID) }
            } label: {
                if store.completingPlanID == plan.id { ProgressView("Updating plan…").tint(.white) }
                else { Text("Mark complete") }
            }
            .buttonStyle(LockedInPrimary())
            .disabled(!store.canCompletePlan(plan.id, version: plan.version, in: relationshipID, at: now))
        }
    }
}

private struct PlansUnavailable: View {
    let store: LockedInStore
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.isBusy { ProgressView("Checking your plans…") }
            else {
                Text(message).foregroundStyle(LockedInTheme.muted)
                Button("Refresh plans") { Task { await store.refresh() } }
                    .frame(minHeight: 44)
            }
        }
        .lockedInCard()
    }
}

private extension LockedInStore {
    func hasPlansSpace(_ relationshipID: UUID) -> Bool {
        overview?.relationship?.id == relationshipID && overview?.relationship?.isMutuallyLockedIn == true
    }
}

extension TogetherPlan {
    var calendarCopy: String {
        guard let calendarDate else { return "No day picked yet" }
        let utc = TimeZone(secondsFromGMT: 0)!
        return calendarDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: utc))
    }

    fileprivate var statusCopy: String {
        switch status {
        case .accepted: "Agreed"
        case .pending: yours ? "Waiting for their reply" : "\(proposerName) suggested"
        case .done: "Completed"
        case .passed: "Passed"
        case .withdrawn: "Withdrawn"
        case .canceled: "Canceled"
        }
    }
}

private extension LockedInError {
    var planCompletionCopy: String {
        switch self {
        case .connection, .unexpectedResponse: "Couldn’t confirm the update. Try again to check the same plan."
        default: copy
        }
    }
}

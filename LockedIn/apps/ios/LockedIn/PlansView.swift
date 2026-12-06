import LockedInKit
import SwiftUI

struct PlansView: View {
    let store: LockedInStore
    let relationshipID: UUID
    @State private var editor: PlanEditorRequest?

    private var hasSpace: Bool { store.hasPlansSpace(relationshipID) }

    var body: some View {
        WorkspacePage {
            Text("Plans")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text(store.isSample ? "Sample plans · Changes stay on this device." : "Suggest something you’d both enjoy. Picking a day is optional.")
                .foregroundStyle(LockedInTheme.muted)
            if hasSpace, let plans = store.plans {
                Button {
                    editor = .init()
                } label: {
                    Label("Suggest a plan", systemImage: "plus")
                }
                .buttonStyle(LockedInPrimary())
                .disabled(!store.canSuggestPlan(in: relationshipID))
                if plans.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("No plans yet.").font(.system(.title2, design: .serif))
                        Text("What would you like to do together?").foregroundStyle(LockedInTheme.muted)
                        ForEach(["Cook together", "Try a new spot", "Make time to talk"], id: \.self) { title in
                            Button(title) { editor = .init(title: title) }
                                .frame(minHeight: 44, alignment: .leading)
                                .disabled(!store.canSuggestPlan(in: relationshipID))
                        }
                    }
                    .lockedInCard()
                } else {
                    TimelineView(.everyMinute) { clock in
                        VStack(alignment: .leading, spacing: 24) {
                            section("Needs a reply", plans.filter { $0.status == .pending && !$0.yours })
                            section("Waiting for a reply", plans.filter { $0.status == .pending && $0.yours })
                            section("Coming up", TogetherPlanOrdering.agreed(in: plans, now: clock.date))
                            section("Past plans", plans.filter { $0.status != .pending && $0.status != .accepted })
                        }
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
        .sheet(item: $editor) { PlanEditor(store: store, relationshipID: relationshipID, request: $0) }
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
    @State private var editor: PlanEditorRequest?
    @State private var showingCancelAlert = false
    @State private var cancelVersion: Int?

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
                } else if plan.status == .pending {
                    pendingActions(for: plan)
                } else if let actor = plan.resolvedBy {
                    Text("\(plan.status == .done ? "Marked complete" : plan.statusCopy) by \(actor == "You" ? "you" : actor).")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if plan.status == .done || plan.hasMemory {
                    PlanMemorySection(store: store, relationshipID: relationshipID, plan: plan)
                }
                if plan.status == .done { planButton("Undo completion", for: plan, action: .undoDone) }
                if store.updatingPlanID == planID { ProgressView("Updating plan…") }
                if let issue = store.planIssue, issue.id == planID {
                    Text(issue.error.planUpdateCopy).font(.footnote).foregroundStyle(LockedInTheme.accent)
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
        .sheet(item: $editor) { PlanEditor(store: store, relationshipID: relationshipID, request: $0) }
        .alert("Cancel this plan?", isPresented: $showingCancelAlert, presenting: cancelVersion) { version in
            Button("Keep plan", role: .cancel) {}
            Button("Cancel plan", role: .destructive) { update(.cancel, version: version) }
        } message: { _ in
            Text("It’ll move to Past plans for both of you.")
        }
    }

    private var unavailableCopy: String {
        if let issue = store.planIssue, issue.id == planID { return issue.error.planUpdateCopy }
        return "This plan isn’t available in your space right now."
    }

    @ViewBuilder private func pendingActions(for plan: TogetherPlan) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if plan.yours {
                Text(store.isSample ? "This suggestion stays in the sample." : "You’ll see their reply here.")
                    .foregroundStyle(LockedInTheme.muted)
                planButton("Withdraw suggestion", for: plan, action: .withdraw)
            } else {
                Button("Accept plan") { update(.accept, version: plan.version) }
                    .buttonStyle(LockedInPrimary())
                    .disabled(!store.canChangePlan(plan.id, version: plan.version, action: .accept, in: relationshipID))
                Button("Suggest a change") { editor = .init(plan: plan) }
                    .frame(minHeight: 44, alignment: .leading)
                    .disabled(!store.canChangePlan(plan.id, version: plan.version, action: .accept, in: relationshipID))
                planButton("Pass", for: plan, action: .pass)
            }
        }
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
            Button("Mark complete") { update(.done, version: plan.version) }
                .buttonStyle(LockedInPrimary())
                .disabled(!store.canChangePlan(plan.id, version: plan.version, action: .done, in: relationshipID, at: now))
            Button("Cancel plan") {
                cancelVersion = plan.version
                showingCancelAlert = true
            }
            .frame(minHeight: 44, alignment: .leading)
            .disabled(!store.canChangePlan(plan.id, version: plan.version, action: .cancel, in: relationshipID))
        }
    }

    private func planButton(_ label: String, for plan: TogetherPlan, action: TogetherPlanAction) -> some View {
        Button(label) { update(action, version: plan.version) }
            .frame(minHeight: 44, alignment: .leading)
            .disabled(!store.canChangePlan(plan.id, version: plan.version, action: action, in: relationshipID))
    }

    private func update(_ action: TogetherPlanAction, version: Int) {
        Task { await store.changePlan(planID, version: version, action: action, in: relationshipID) }
    }
}

private struct PlanEditorRequest: Identifiable {
    let id = UUID()
    var plan: TogetherPlan?
    var title = ""
}

private struct PlanEditor: View {
    let store: LockedInStore
    let relationshipID: UUID
    let request: PlanEditorRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var title: String
    @State private var note: String
    @State private var picksDay: Bool
    @State private var day: Date
    @State private var isSending = false
    @State private var attempted = false

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    private static let earliest = TogetherPlan.parseCalendarDay(TogetherPlanDraft.earliestDay)!

    init(store: LockedInStore, relationshipID: UUID, request: PlanEditorRequest) {
        self.store = store
        self.relationshipID = relationshipID
        self.request = request
        _title = State(initialValue: request.plan?.title ?? request.title)
        _note = State(initialValue: request.plan?.note ?? "")
        _picksDay = State(initialValue: request.plan?.day != nil)
        let today = TogetherPlanOrdering.dayKey(.now, timeZone: .autoupdatingCurrent)
        _day = State(initialValue: max(request.plan?.calendarDate ?? TogetherPlan.parseCalendarDay(today) ?? .now, Self.earliest))
    }

    private var heading: String { request.plan == nil ? "Suggest a plan" : "Suggest a change" }
    private var spaceAvailable: Bool { store.hasPlansSpace(relationshipID) && store.plans != nil }
    private var revisionChanged: Bool {
        guard let plan = request.plan, let plans = store.plans else { return false }
        return !plans.contains { $0.id == plan.id && $0.version == plan.version && $0.status == .pending && !$0.yours }
    }
    private var draft: TogetherPlanDraft? {
        TogetherPlanDraft(title: title, note: note, day: picksDay ? TogetherPlanOrdering.dayKey(day, timeZone: .gmt) : nil)
    }
    private var issue: LockedInError? {
        guard attempted, let issue = store.planIssue, issue.id == request.plan?.id else { return nil }
        return issue.error
    }
    private var retrying: Bool { issue == .connection || issue == .unexpectedResponse }
    private var canSend: Bool { !isSending && !revisionChanged && draft != nil && store.canSuggestPlan(in: relationshipID) }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if phase == .active, spaceAvailable {
                    Text(heading).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text(store.isSample ? "Your changes stay in this sample space." : "Your partner can accept, pass, or suggest a change.")
                        .foregroundStyle(LockedInTheme.muted)
                    fields.disabled(isSending || retrying || revisionChanged)
                    if revisionChanged {
                        Text("This plan changed. Close this draft to see the latest details.")
                            .font(.footnote).foregroundStyle(LockedInTheme.accent)
                    } else if let issue {
                        Text(issue.planUpdateCopy).font(.footnote).foregroundStyle(LockedInTheme.accent)
                    }
                    Button(action: send) {
                        if isSending { ProgressView("Sending…").tint(.white) }
                        else if retrying { Text("Try again") }
                        else { Text(request.plan == nil ? "Send suggestion" : "Send change") }
                    }
                    .buttonStyle(LockedInPrimary())
                    .disabled(!canSend)
                } else {
                    LockedInWordmark().accessibilityHidden(true)
                }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }.disabled(isSending)
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .onChange(of: phase) { _, newPhase in if newPhase == .background { dismiss() } }
        .onChange(of: spaceAvailable) { _, available in if !available { dismiss() } }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Plan title").font(.headline)
                TextField("What would you like to do?", text: $title)
                    .accessibilityLabel("Plan title")
                    .textFieldStyle(.roundedBorder)
                Text("3–\(TogetherPlanDraft.titleLimit) characters")
                    .font(.caption).foregroundStyle(LockedInTheme.muted)
            }
            Toggle("Pick a day", isOn: $picksDay)
            if picksDay {
                DatePicker("Day", selection: $day, in: Self.earliest..., displayedComponents: .date)
                    .environment(\.calendar, Self.utcCalendar)
                    .environment(\.timeZone, .gmt)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Note (optional)").font(.headline)
                TextField("Anything they should know?", text: $note, axis: .vertical)
                    .accessibilityLabel("Note (optional)")
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                if note.utf16.count > TogetherPlanDraft.noteLimit {
                    Text("Keep your note to \(TogetherPlanDraft.noteLimit) characters.")
                        .font(.caption).foregroundStyle(LockedInTheme.accent)
                }
            }
        }
        .lockedInCard()
    }

    private func send() {
        guard canSend, let draft else { return }
        isSending = true
        attempted = true
        Task {
            let sent: Bool
            if let plan = request.plan {
                sent = await store.changePlan(plan.id, version: plan.version, action: .counter(draft), in: relationshipID)
            } else {
                sent = await store.suggestPlan(draft, in: relationshipID) != nil
            }
            isSending = false
            if sent { dismiss() }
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
    var planUpdateCopy: String {
        switch self {
        case .connection, .unexpectedResponse: "Couldn’t confirm that update. Try again before changing the details."
        default: copy
        }
    }
}

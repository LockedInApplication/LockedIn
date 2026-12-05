import LockedInKit
import SwiftUI

enum TogetherRoute: Hashable {
    case plans(UUID)
    case plan(relationshipID: UUID, planID: UUID)
    case memories(UUID)
    case memory(relationshipID: UUID, photoID: UUID)
}

struct TogetherView: View {
    @Bindable var store: LockedInStore
    let onInbox: () -> Void
    let onMessage: (InboxThread) -> Void
    @State private var path: [TogetherRoute] = []

    private var spaceID: UUID? {
        guard let pair = store.overview?.relationship, pair.isMutuallyLockedIn else { return nil }
        return pair.id
    }

    var body: some View {
        NavigationStack(path: $path) {
            home
                .navigationTitle("Together")
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: TogetherRoute.self) { route in
                    switch route {
                    case .plans(let id): PlansView(store: store, relationshipID: id)
                    case .plan(let relationshipID, let planID):
                        PlanDetailView(store: store, relationshipID: relationshipID, planID: planID) { photoID in
                            path.append(.memory(relationshipID: relationshipID, photoID: photoID))
                        }
                    case .memories(let id):
                        MemoriesView(store: store, relationshipID: id) { photoID in
                            path.append(.memory(relationshipID: id, photoID: photoID))
                        }
                    case .memory(let relationshipID, let photoID):
                        MemoryDetailView(store: store, relationshipID: relationshipID, photoID: photoID)
                    }
                }
        }
        .onChange(of: spaceID) { _, _ in path.removeAll() }
    }

    private var home: some View {
        WorkspacePage {
            HStack {
                LockedInWordmark()
                Spacer()
                if !store.isSample, store.overview?.relationship != nil {
                    Link(destination: LockedInSite.page("/journey?view=options")) {
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .background(LockedInTheme.paper, in: .circle)
                    }
                    .accessibilityLabel("Manage Together on the web")
                }
            }

            if store.isSample {
                Label("Sample space · Only on this device", systemImage: "sparkles")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(LockedInTheme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(LockedInTheme.blush, in: .capsule)
            }

            if let pair = store.overview?.relationship, pair.isMutuallyLockedIn {
                hero(partner: pair.partner.name)
                letter(partner: pair.partner.name)
                if let chatID = store.overview?.togetherChatID, store.inbox?.canOpen(.shared(chatID)) == true {
                    Button {
                        onMessage(.init(id: .shared(chatID), partnerName: pair.partner.name, source: .together))
                    } label: {
                        Label("Message \(pair.partner.name)", systemImage: "bubble.left")
                    }
                    .buttonStyle(LockedInPrimary())
                }
                if let plans = store.plans, !plans.isEmpty {
                    TimelineView(.everyMinute) { clock in
                        if let next = TogetherPlanOrdering.nextUp(in: plans, now: clock.date) {
                            nextUp(next, relationshipID: pair.id)
                        }
                    }
                }
                spaceDestinations(relationshipID: pair.id)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A space for two.")
                        .font(.system(.largeTitle, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    Text(store.error?.copy ?? "Together opens when you both choose to lock in.")
                        .foregroundStyle(LockedInTheme.muted)
                    if store.canInvite {
                        Button("Invite someone you know") { store.beginInvite() }
                            .buttonStyle(LockedInPrimary())
                            .disabled(store.isBusy)
                    }
                    Button("Open Inbox", action: onInbox)
                        .frame(minHeight: 44, alignment: .leading)
                    if !store.isSample {
                        Link("Open Together on the web", destination: LockedInSite.page("/journey"))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    if store.error != nil { refreshButton }
                }
                .lockedInCard()
            }
        }
        .refreshable { await store.refresh() }
    }

    private func hero(partner: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TOGETHER")
                .font(.caption.weight(.semibold)).tracking(3)
                .foregroundStyle(LockedInTheme.accent)
            (Text("You ") + Text("&").italic().foregroundColor(LockedInTheme.accent) + Text(verbatim: " \(partner)"))
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text("You both chose to lock in.").foregroundStyle(LockedInTheme.muted)
        }
    }

    private func letter(partner: String) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("A LITTLE NOTE").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(LockedInTheme.accent)
                Spacer()
                Image(systemName: "envelope").foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
            }
            if let notes = store.notes {
                if let note = notes.partner { noteBlock(note.text, caption: "From \(partner)") }
                if let note = notes.yours { noteBlock(note.text, caption: "Your note to \(partner)") }
                if notes.partner == nil, notes.yours == nil {
                    Text("No notes yet.").font(.system(.title2, design: .serif))
                    Text("Leave \(partner) something to find next time they open LockedIn.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if !store.isEditingNote {
                    if let notice = store.notice { Text(notice).font(.footnote).foregroundStyle(LockedInTheme.accent) }
                    Button(notes.yours != nil ? "Edit your note" : notes.partner != nil ? "Write one back" : "Write the first note") {
                        store.beginNote()
                    }
                    .font(.headline)
                    .frame(minHeight: 44, alignment: .leading)
                    .disabled(store.isBusy)
                }
            } else if !store.isEditingNote {
                if store.isBusy { ProgressView("Opening your notes…") }
                else {
                    Text(store.error?.copy ?? "Couldn’t open your notes.").foregroundStyle(LockedInTheme.muted)
                    refreshButton
                }
            }
            if store.isEditingNote { composer(partner: partner, replaces: store.isReplacingNote) }
        }
        .lockedInCard()
    }

    private func noteBlock(_ text: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.footnote.weight(.semibold)).foregroundStyle(LockedInTheme.muted)
            Text(verbatim: "“\(text)”").font(.system(.title3, design: .serif))
        }
        .accessibilityElement(children: .combine)
    }

    private func composer(partner: String, replaces: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Note to \(partner)").font(.headline)
            TextEditor(text: $store.draft)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 98)
                .padding(8)
                .background(LockedInTheme.canvas, in: .rect(cornerRadius: 12))
                .accessibilityLabel("Note to \(partner)")
                .disabled(store.isSharingNote)
            Text("\(store.draft.utf16.count) / \(NoteText.limit)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(store.draft.utf16.count > NoteText.limit ? LockedInTheme.accent : LockedInTheme.muted)
                .accessibilityLabel("\(store.draft.utf16.count) of \(NoteText.limit) characters")
            Text(replaces ? "Sharing replaces your previous note." : "Only you and \(partner) can see it after you share.")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            if let error = store.error { Text(error.copy).font(.footnote).foregroundStyle(LockedInTheme.accent) }
            if store.notes == nil, !store.isBusy { refreshButton }
            Button(store.isSharingNote ? "Sharing…" : "Share note") { Task { await store.shareNote() } }
                .buttonStyle(LockedInPrimary())
                .disabled(!store.canShareNote)
            Button("Cancel") { store.cancelNote() }
                .frame(minHeight: 44, alignment: .leading)
                .disabled(store.isBusy)
        }
    }

    private var refreshButton: some View {
        Button("Refresh Together") { Task { await store.refresh() } }
            .frame(minHeight: 44, alignment: .leading)
            .disabled(store.isBusy)
    }

    private func nextUp(_ plan: TogetherPlan, relationshipID: UUID) -> some View {
        NavigationLink(value: TogetherRoute.plan(relationshipID: relationshipID, planID: plan.id)) {
            HStack(spacing: 14) {
                Image(systemName: "calendar").font(.title3).foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("NEXT UP").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(LockedInTheme.accent)
                    Text(verbatim: plan.title).font(.headline)
                    Text(plan.calendarCopy).font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }
            .lockedInCard()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private func spaceDestinations(relationshipID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Your space").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            if !store.isSample {
                destination("Talk", subtitle: "Topics, check-ins, and Atlas", icon: "bubble.left.and.bubble.right", view: "talk")
            }
            NavigationLink(value: TogetherRoute.plans(relationshipID)) {
                destinationRow("Plans", subtitle: "Things you’ve agreed to do", icon: "calendar", indicator: "chevron.right")
            }
            .buttonStyle(.plain)
            NavigationLink(value: TogetherRoute.memories(relationshipID)) {
                destinationRow("Memories", subtitle: "Photos you’ve shared", icon: "photo.on.rectangle", indicator: "chevron.right")
            }
            .buttonStyle(.plain)
            if !store.isSample {
                destination("Our Week Together", subtitle: "A private look back", icon: "calendar.badge.clock", view: "our-week")
            }
        }
    }

    private func destination(_ title: String, subtitle: String, icon: String, view: String) -> some View {
        Link(destination: LockedInSite.page("/journey?view=\(view)")) {
            destinationRow(title, subtitle: subtitle, icon: icon, indicator: "arrow.up.right")
        }
        .accessibilityHint("Opens on the web")
    }

    private func destinationRow(_ title: String, subtitle: String, icon: String, indicator: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .frame(width: 40, height: 40)
                .background(LockedInTheme.blush, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(LockedInTheme.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
            Spacer(minLength: 6)
            Image(systemName: indicator).font(.caption).accessibilityHidden(true)
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

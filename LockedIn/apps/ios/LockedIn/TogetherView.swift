import LockedInKit
import SwiftUI

enum TogetherRoute: Hashable {
    case littlePal(UUID)
    case littlePalNotes(UUID)
    case littlePalGame(UUID)
    case plans(UUID)
    case plan(relationshipID: UUID, planID: UUID)
    case memories(UUID)
    case envelope(relationshipID: UUID, envelopeID: UUID)
    case memory(relationshipID: UUID, photoID: UUID)
    case ourWeek(UUID)
    case talk(UUID)
    case room(UUID, RoomDestination)
    case checkIns(UUID, CheckInPage)
    case atlas(UUID, AtlasPage)
    case manage(UUID)
}

struct TogetherView: View {
    @Bindable var store: LockedInStore
    let visible: Bool
    let onInbox: () -> Void
    let onDiscover: () -> Void
    let onMessage: (InboxThread) -> Void
    let onChatSafety: (InboxThread) -> Void
    let onDiscoveryVisibility: (() -> Void)?
    let palLinkRequest: UUID?
    let palLinkOpensDate: Bool
    let onPalLinkHandled: () -> Void
    @State private var path: [TogetherRoute] = []
    @State private var palAlerts: [LittlePalAlert] = []
    @State private var opensPalSettings = false
    @State private var dismissedFirstNote: String?

    private var spaceID: UUID? {
        guard let pair = store.overview?.relationship, pair.isMutuallyLockedIn else { return nil }
        return pair.id
    }

    private var readyPalLink: UUID? {
        guard visible, let id = spaceID, store.littlePal?.accessibleRelationshipID == id else { return nil }
        return palLinkRequest
    }

    private var galleryPollingID: UUID? {
        guard visible, !store.isSample else { return nil }
        switch path.last {
        case .memories(let id), .envelope(let id, _), .memory(let id, _):
            return id == spaceID ? id : nil
        default: return nil
        }
    }

    private var hasRecapRoute: Bool {
        path.contains { route in if case .ourWeek = route { true } else { false } }
    }

    private var hasRoomRoute: Bool {
        path.contains { route in if case .room = route { true } else { false } }
    }

    private var roomTopicOnTop: UUID? {
        if case .room(_, let destination) = path.last { return destination.topicID }
        return nil
    }

    var body: some View {
        NavigationStack(path: $path) {
            home
                .navigationTitle("Together")
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: TogetherRoute.self) { route in
                    switch route {
                    case .littlePal(let id):
                        LittlePalView(store: store, relationshipID: id, visible: visible && path.last == route,
                                      opensSettings: opensPalSettings) { compose in
                            guard visible, path.last == route, spaceID == id,
                                  store.littlePal?.accessibleRelationshipID == id else { return }
                            if compose, !store.isEditingNote { store.beginNote() }
                            path.append(.littlePalNotes(id))
                        }
                    case .littlePalNotes(let id):
                        WorkspacePage {
                            if visible, let pair = store.overview?.relationship,
                               pair.id == id, store.littlePal?.accessibleRelationshipID == id {
                                letter(partner: pair.partner.name)
                            }
                        }
                        .navigationTitle("A little note")
                        .navigationBarTitleDisplayMode(.inline)
                        .task(id: visible && path.last == route) {
                            if visible, path.last == route, !store.isSample { await store.refresh() }
                        }
                    case .littlePalGame(let id):
                        WorkspacePage {
                            if visible, spaceID == id, store.littlePal?.accessibleRelationshipID == id {
                                LittlePalConnectFour(store: store, relationshipID: id, startOpen: true) {}
                            }
                        }
                        .navigationTitle("Connect Four")
                        .navigationBarTitleDisplayMode(.inline)
                    case .plans(let id): PlansView(store: store, relationshipID: id)
                    case .plan(let relationshipID, let planID):
                        PlanDetailView(store: store, relationshipID: relationshipID, planID: planID)
                    case .memories(let id):
                        MemoriesView(store: store, relationshipID: id) { envelopeID in
                            path.append(.envelope(relationshipID: id, envelopeID: envelopeID))
                        }
                    case .envelope(let relationshipID, let envelopeID):
                        MemoryEnvelopeView(store: store, relationshipID: relationshipID, envelopeID: envelopeID) {
                            if path.last == route { path.removeLast() }
                        }
                    case .memory(let relationshipID, let photoID):
                        MemoryDetailView(store: store, relationshipID: relationshipID, photoID: photoID) {
                            if path.last == route { path.removeLast() }
                        }
                    case .ourWeek(let id):
                        OurWeekView(store: store, relationshipID: id, visible: visible, isTop: path.last == route)
                    case .talk(let id):
                        TalkView(relationshipID: id)
                    case .room(let id, let destination):
                        RoomTalkView(store: store, relationshipID: id, destination: destination,
                                     visible: visible, onTop: path.last == route, onOpen: { next in
                            if path.last == route { path.append(.room(id, next)) }
                        }, onBack: {
                            if path.last == route { path.removeLast() }
                        })
                    case .checkIns(let id, let page):
                        CheckInsView(store: store, relationshipID: id, page: page, visible: visible, onTop: path.last == route) {
                            if path.last == route { path.removeLast() }
                        }
                    case .atlas(let id, let page):
                        AtlasView(store: store, relationshipID: id, page: page, visible: visible, onTop: path.last == route)
                    case .manage(let id):
                        ManageTogetherView(store: store, relationshipID: id, visible: visible,
                                           onInbox: onInbox, onChatSafety: onChatSafety,
                                           onDiscoveryVisibility: onDiscoveryVisibility)
                    }
                }
        }
        .modifier(MemoryPhotoPresentation(store: store, visible: visible) { relationshipID, photoID in
            path.append(.memory(relationshipID: relationshipID, photoID: photoID))
        })
        .onChange(of: spaceID) { _, _ in path.removeAll() }
        .onChange(of: store.overview?.relationship?.id) { _, _ in path.removeAll() }
        .onChange(of: store.littlePal?.accessibleRelationshipID) { _, scope in
            if case .littlePalNotes(let id) = path.last, scope != id {
                store.cancelNote()
                path.removeLast()
            }
        }
        .task(id: readyPalLink) {
            guard readyPalLink != nil, let id = spaceID else { return }
            opensPalSettings = palLinkOpensDate
            path = [.littlePal(id)]
            onPalLinkHandled()
        }
        .onChange(of: hasRecapRoute) { _, open in if !open { store.ourWeek?.closeRecap() } }
        .onChange(of: hasRoomRoute) { _, open in if !open { store.roomTalk?.closeRoom() } }
        .onChange(of: roomTopicOnTop) { _, topic in if topic == nil { store.roomTalk?.closeThread() } }
        .onChange(of: visible) { _, visible in
            if !visible {
                store.ourWeek?.closeRecap()
                store.roomTalk?.closeRoom()
            }
        }
        .task(id: galleryPollingID) {
            guard let id = galleryPollingID else { return }
            if store.memories?.photos != nil { await store.memories?.load(in: id, quietly: true) }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                await store.memories?.load(in: id, quietly: true)
            }
        }
        .task(id: visible && path.isEmpty && !store.isSample ? spaceID : nil) {
            palAlerts = []
            guard visible, path.isEmpty, !store.isSample, let id = spaceID else { return }
            while !Task.isCancelled {
                if let alerts = try? await store.loadLittlePalAlerts(in: id), !Task.isCancelled {
                    palAlerts = alerts
                }
                do { try await Task.sleep(for: .seconds(20)) }
                catch { return }
            }
        }
    }

    private var home: some View {
        WorkspacePage {
            HStack {
                LockedInWordmark()
                Spacer()
                if let id = store.overview?.relationship?.id, store.canManageTogether(in: id) {
                    NavigationLink(value: TogetherRoute.manage(id)) {
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .background(LockedInTheme.paper, in: .circle)
                    }
                    .accessibilityLabel("Manage Together")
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
                hero(partner: pair.partner.name, relationshipID: pair.id)
                ForEach(palAlerts.filter { $0.isActive(in: pair.id) }) { alert in
                    Button {
                        opensPalSettings = alert.opensDateSettings
                        path.append(alert.opensConnectFour ? .littlePalGame(pair.id) :
                            alert.opensTogetherNote ? .littlePalNotes(pair.id) : .littlePal(pair.id))
                        Task { await store.markLittlePalAlertRead(alert, in: pair.id) }
                    } label: {
                        Label(alert.title, systemImage: alert.readAt == nil ? "bell.badge" : "bell")
                    }
                    .buttonStyle(.bordered)
                }
                letter(partner: pair.partner.name, firstNote: pair)
                if let chatID = store.overview?.togetherChatID, store.inbox?.canOpen(.shared(chatID)) == true {
                    let name = pair.partner.messagingDisplayName ?? "Your partner"
                    Button {
                        onMessage(.init(id: .shared(chatID), partnerName: name, source: .together))
                    } label: {
                        Label(pair.partner.messagingDisplayName.map { "Message \($0)" } ?? "Message your partner", systemImage: "bubble.left")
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
                if store.leftTogether, store.overview?.relationship == nil { leftTogetherCard }
                togetherWelcome
            }
        }
        .refreshable { await store.refresh() }
    }

    private var togetherWelcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("TOGETHER")
                .font(.caption.weight(.bold)).tracking(3)
                .foregroundStyle(LockedInTheme.accent)
            Text("Make time for \(Text("someone.").italic())")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text("Start with a chat. When you both choose to lock in, you’ll have a private place to talk and make plans.")
                .foregroundStyle(LockedInTheme.muted)
            Image("TogetherWelcomeCoffees")
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 14))
                .accessibilityLabel("Two coffees on a café table, one with a heart in the foam")
            if store.canInvite {
                Button("Invite someone you know") { store.beginInvite() }
                    .buttonStyle(LockedInPrimary())
                    .disabled(store.isBusy)
                Button("Open Inbox", action: onInbox).frame(minHeight: 44, alignment: .leading)
            } else {
                Button("Open Inbox", action: onInbox).buttonStyle(LockedInPrimary())
            }
            DisclosureGroup("How locking in works") {
                Text("Start in Inbox. Each person chooses Lock In separately. Together opens only after you both agree.")
                    .foregroundStyle(LockedInTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            .frame(minHeight: 44, alignment: .leading)
            Button("Meet someone new", action: onDiscover).frame(minHeight: 44, alignment: .leading)
            if let error = store.error {
                Text(error.copy).foregroundStyle(LockedInTheme.muted)
                refreshButton
            }
        }
        .lockedInCard()
    }

    private var leftTogetherCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.isSample ? "You left the sample space." : "You left Together.")
                .font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("Your Discovery visibility hasn’t changed.")
                .foregroundStyle(LockedInTheme.muted)
            if let onDiscoveryVisibility {
                Button("Discovery visibility", action: onDiscoveryVisibility)
                    .frame(minHeight: 44, alignment: .leading)
            } else if !store.isSample {
                Link(destination: LockedInSite.page(TogetherSettingsLink.discovery)) {
                    Label("Discovery visibility", systemImage: "arrow.up.right")
                        .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityHint("Opens on the web")
            }
        }
        .lockedInCard()
    }

    private func hero(partner: String, relationshipID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PartnerAccountPhoto(store: store, scope: .together(relationshipID), name: partner,
                active: visible && path.isEmpty, size: 54, refreshes: true)
            Text("TOGETHER")
                .font(.caption.weight(.semibold)).tracking(3)
                .foregroundStyle(LockedInTheme.accent)
            (Text("You ") + Text("&").italic().foregroundColor(LockedInTheme.accent) + Text(verbatim: " \(partner)"))
                .font(LockedInTheme.title())
                .accessibilityAddTraits(.isHeader)
            Text("You both chose to lock in.").foregroundStyle(LockedInTheme.muted)
        }
    }

    private func letter(partner: String, firstNote: WorkspaceOverview.Relationship? = nil) -> some View {
        let skipKey = firstNote.flatMap { pair in
            store.overview.map { "lockedin:first-note:\($0.user.id):\(pair.id.uuidString)" }
        }
        let showWelcome = skipKey.map { key in
            dismissedFirstNote != key && !UserDefaults.standard.bool(forKey: key)
                && store.notes != nil && store.notes?.partner == nil && store.notes?.yours == nil
                && !store.isEditingNote
        } ?? false
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("A LITTLE NOTE").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(LockedInTheme.accent)
                Spacer()
                Image(systemName: "envelope").foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
            }
            if let notes = store.notes {
                if let note = notes.partner { noteBlock(note.text, caption: "From \(partner)") }
                if let note = notes.yours { noteBlock(note.text, caption: "Your note to \(partner)") }
                if notes.partner == nil, notes.yours == nil {
                    Text(showWelcome ? firstNote?.firstNoteHeadline() ?? "Start with a little note" : "No notes yet.")
                        .font(.system(.title2, design: .serif))
                    Text("Leave \(partner) something to find next time they open LockedIn.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if !store.isEditingNote {
                    if let notice = store.notice { Text(notice).font(.footnote).foregroundStyle(LockedInTheme.accent) }
                    if showWelcome, let skipKey {
                        Button("Leave your first note") { store.beginNote() }
                            .buttonStyle(LockedInPrimary()).disabled(store.isBusy)
                        Button("Explore Together") {
                            UserDefaults.standard.set(true, forKey: skipKey)
                            dismissedFirstNote = skipKey
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    } else {
                        Button(notes.yours != nil ? "Edit your note" : notes.partner != nil ? "Write one back" : "Write the first note") {
                            store.beginNote()
                        }
                        .font(.headline)
                        .frame(minHeight: 44, alignment: .leading)
                        .disabled(store.isBusy)
                    }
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
        .lockedInCard(surface: LockedInTheme.peach)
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
            Text("Your space").font(LockedInTheme.title(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 12)], alignment: .leading, spacing: 12) {
            if store.roomTalk != nil {
                NavigationLink(value: TogetherRoute.talk(relationshipID)) {
                    destinationRow("Talk", subtitle: "Topics, check-ins, and Atlas", icon: "bubble.left.and.bubble.right", indicator: "chevron.right")
                }
                .buttonStyle(.plain)
            } else if !store.isSample {
                destination("Talk", subtitle: "Topics, check-ins, and Atlas", icon: "bubble.left.and.bubble.right", view: "talk")
            }
            NavigationLink(value: TogetherRoute.plans(relationshipID)) {
                destinationRow("Plans", subtitle: "Suggestions and shared plans", icon: "calendar", indicator: "chevron.right")
            }
            .buttonStyle(.plain)
            NavigationLink(value: TogetherRoute.memories(relationshipID)) {
                destinationRow("Memories", subtitle: "Photos you’ve shared", icon: "photo.on.rectangle", indicator: "chevron.right")
            }
            .buttonStyle(.plain)
            if store.littlePal != nil {
                NavigationLink(value: TogetherRoute.littlePal(relationshipID)) {
                    destinationRow("Our Little Pal", subtitle: "Raise a pet together", icon: "pawprint", indicator: "chevron.right")
                }
                .buttonStyle(.plain)
            }
            if store.ourWeek != nil {
                NavigationLink(value: TogetherRoute.ourWeek(relationshipID)) {
                    destinationRow("Our Week Together", subtitle: "A private look back", icon: "calendar.badge.clock", indicator: "chevron.right")
                }
                .buttonStyle(.plain)
            }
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
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(LockedInTheme.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(LockedInTheme.text(strong: true)).foregroundStyle(LockedInTheme.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(LockedInTheme.blush, in: .rect(cornerRadius: 16))
        .contentShape(Rectangle())
    }
}

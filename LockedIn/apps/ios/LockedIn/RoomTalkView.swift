import LockedInKit
import SwiftUI

struct TalkView: View {
    let relationshipID: UUID

    var body: some View {
        WorkspacePage {
            Text("Talk").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("Find the right place for what you two want to talk about.").foregroundStyle(LockedInTheme.muted)
            NavigationLink(value: TogetherRoute.room(relationshipID, .library)) {
                RoomRow(title: "Room to Talk", detail: "Questions for later and conversations for two", icon: "bubble.left.and.bubble.right")
            }
            .buttonStyle(.plain)
            NavigationLink(value: TogetherRoute.checkIns(relationshipID, .current)) {
                RoomRow(title: "Check-ins", detail: "Answer on your own. Choose what to share together.", icon: "checkmark.bubble")
            }
            .buttonStyle(.plain)
            NavigationLink(value: TogetherRoute.atlas(relationshipID, .landmarks)) {
                RoomRow(title: "Atlas", detail: "Explore what words like support and space mean to each of you.", icon: "map")
            }
            .buttonStyle(.plain)
        }
        .navigationTitle("Talk")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

}

enum RoomDestination: Hashable {
    case library, shelf(RoomShelfID), topic(UUID)

    var topicID: UUID? {
        if case .topic(let id) = self { return id }
        return nil
    }
}

struct RoomTalkView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let destination: RoomDestination
    let visible: Bool
    let onTop: Bool
    let onOpen: (RoomDestination) -> Void
    let onBack: () -> Void

    @State private var editor: RoomEditorRequest?
    @State private var afterEditor: RoomDestination?
    @State private var confirmShelfRemoval = false

    private struct LoadKey: Equatable { let active: Bool; let scope: UUID? }

    private var room: RoomTalkStore? { store.roomTalk }
    private var scope: UUID? { room?.accessID(in: relationshipID) }
    private var loadKey: LoadKey { .init(active: visible && onTop, scope: scope) }
    private var partner: String { store.overview?.relationship?.partner.name ?? "your partner" }

    var body: some View {
        WorkspacePage {
            if visible, let room, let scope, let library = room.library {
                if let problem = room.libraryIssue { roomIssue(problem) }
                if let problem = room.writeIssue { roomIssue(problem) }
                switch destination {
                case .library: libraryPage(library, room: room)
                case .shelf(let id): shelfPage(id, library: library, room: room)
                case .topic(let id): topicPage(id, library: library, room: room, scope: scope)
                }
            } else if visible {
                if let problem = room?.libraryIssue {
                    roomIssue(problem)
                } else if scope != nil || store.isBusy {
                    ProgressView("Opening Room to Talk…")
                } else {
                    roomIssue(.spaceUnavailable)
                }
            }
        }
        .navigationTitle(destination.topicID == nil ? "Room to Talk" : "Topic")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: loadKey) {
            let key = loadKey
            guard key.active, key.scope != nil else { return }
            await refresh()
            guard !store.isSample else { return }
            while !Task.isCancelled, loadKey == key {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard loadKey == key else { return }
                await refresh()
            }
        }
        .refreshable { await refresh() }
        .sheet(item: $editor, onDismiss: {
            if visible, onTop, let next = afterEditor { onOpen(next) }
            afterEditor = nil
        }) { request in
            if let room, let scope {
                RoomEditor(room: room, relationshipID: relationshipID, scope: scope,
                           request: request, sample: store.isSample) { receipt in
                    switch request.kind {
                    case .newShelf:
                        if case .shelf(let shelf) = receipt { afterEditor = .shelf(shelf.id) }
                    case .newTopic:
                        if case .topic(let topic) = receipt { afterEditor = .topic(topic.id) }
                    default: break
                    }
                }
            }
        }
        .alert("Delete this shelf?", isPresented: $confirmShelfRemoval) {
            Button("Keep shelf", role: .cancel) {}
            Button("Delete shelf", role: .destructive) {
                guard case .shelf(let id) = destination else { return }
                Task { if await apply(.deleteShelf(id)) != nil { onBack() } }
            }
        } message: {
            Text("The shelf will be removed for both of you. Topics, replies, and takeaways will move to Unsorted.")
        }
        .onChange(of: visible) { _, shown in
            if !shown { editor = nil; afterEditor = nil; confirmShelfRemoval = false }
        }
    }

    private func libraryPage(_ library: RoomLibrary, room: RoomTalkStore) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            heading("Room to Talk", label: "TOGETHER · TALK", detail: "Questions for later. Conversations worth coming back to.")
            Button("Add a topic") { begin(.newTopic(.unsorted)) }
                .buttonStyle(LockedInPrimary()).disabled(room.isWriting)
            let incoming = library.topics.filter { $0.phase == .suggested && $0.suggestedBy == .partner }
            let outgoing = library.topics.filter { $0.phase == .suggested && $0.suggestedBy == .you }
            topics("Suggestions", Array((incoming + outgoing).prefix(3)))
            topics("Talk next", Array(library.topics.filter { $0.phase == .talkNext }.prefix(3)))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle("Your shelves")
                    Spacer(minLength: 12)
                    Button("New shelf") { begin(.newShelf) }
                        .frame(minHeight: 44).disabled(room.isWriting)
                }
                ForEach(library.shelves) { shelf in
                    let items = library.topics.filter { $0.shelf == shelf.id }
                    let discussed = items.filter { $0.phase == .discussed }.count
                    NavigationLink(value: TogetherRoute.room(relationshipID, .shelf(shelf.id))) {
                        RoomRow(title: shelf.name, detail: "\(items.count) \(items.count == 1 ? "topic" : "topics")"
                                + (discussed > 0 ? " · \(discussed) discussed" : ""), icon: "books.vertical")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func shelfPage(_ id: RoomShelfID, library: RoomLibrary, room: RoomTalkStore) -> some View {
        if let shelf = library.shelf(id) {
            heading(shelf.name, label: "ROOM TO TALK · SHELF")
            Button("Add a topic") { begin(.newTopic(id)) }
                .buttonStyle(LockedInPrimary()).disabled(room.isWriting)
            let items = library.topics.filter { $0.shelf == id }
            topics("Talk next", items.filter { $0.phase == .talkNext })
            topics("To talk about", items.filter { $0.phase == .saved || $0.phase == .suggested })
            topics("Discussed", items.filter { $0.phase == .discussed })
            if items.isEmpty {
                Text("No topics on this shelf yet. Add a question you’d like to come back to together.")
                    .foregroundStyle(LockedInTheme.muted).lockedInCard()
            }
            if id != .unsorted {
                Button("Delete shelf", role: .destructive) { confirmShelfRemoval = true }
                    .frame(minHeight: 44).disabled(room.isWriting)
            }
        } else {
            Text("This shelf isn’t available. Go back to see your remaining shelves.")
                .foregroundStyle(LockedInTheme.muted)
        }
    }

    @ViewBuilder private func topicPage(_ id: UUID, library: RoomLibrary, room: RoomTalkStore, scope: UUID) -> some View {
        if let topic = library.topic(id) {
            heading(topic.question, label: topic.phase == .talkNext ? "OPENING QUESTION" : library.shelf(topic.shelf)?.name ?? "TOPIC",
                    detail: "\(topic.stateCopy) · Added by \(topic.yours ? "you" : partner)")
            if let person = topic.inPersonBy {
                Text("Saved for in person by \(person == .you ? "you" : partner). You can still reply here.")
                    .foregroundStyle(LockedInTheme.muted)
            }
            if topic.phase == .discussed, let takeaway = topic.takeaway {
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("Our takeaway")
                    Text(verbatim: takeaway).foregroundStyle(LockedInTheme.muted)
                }
                .lockedInCard()
            }
            if topic.hasThread {
                RoomConversation(room: room, relationshipID: relationshipID, scope: scope, topic: topic,
                                 partner: partner, active: onTop)
                    .id(topic.id)
            }
            topicActions(topic, room: room)
        } else {
            Text("This topic isn’t available. Go back to Room to Talk to see your shelves.")
                .foregroundStyle(LockedInTheme.muted)
        }
    }

    private func topicActions(_ topic: RoomTopic, room: RoomTalkStore) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch topic.phase {
            case .saved:
                Button("Suggest we talk") { change(.transition(topic.id, .suggest)) }
                    .buttonStyle(LockedInPrimary())
            case .suggested:
                if topic.suggestedBy == .you {
                    Text("Waiting for \(partner).").foregroundStyle(LockedInTheme.muted)
                    Button("Withdraw suggestion") { change(.transition(topic.id, .withdraw)) }.frame(minHeight: 44)
                } else {
                    Button("Let’s talk") { change(.transition(topic.id, .start)) }.buttonStyle(LockedInPrimary())
                    Button("Later") { change(.transition(topic.id, .later)) }.frame(minHeight: 44)
                }
            case .talkNext:
                Button(topic.inPersonBy == nil ? "Save for in person" : "Remove in-person label") {
                    change(.inPerson(topic.id, topic.inPersonBy == nil))
                }
                .frame(minHeight: 44)
            case .discussed:
                Button("Reopen topic") { change(.transition(topic.id, .reopen)) }.buttonStyle(LockedInPrimary())
            }
            if topic.phase == .saved || topic.phase == .talkNext {
                Button("Mark discussed") { begin(.discuss(topic)) }.frame(minHeight: 44)
            }
            if topic.phase != .suggested {
                Button("Move to shelf") { begin(.move(topic)) }.frame(minHeight: 44)
            }
        }
        .disabled(room.isWriting)
    }

    private func heading(_ title: String, label: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: label).font(.caption.weight(.semibold)).tracking(2).foregroundStyle(LockedInTheme.accent)
            Text(verbatim: title).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            if let detail { Text(verbatim: detail).foregroundStyle(LockedInTheme.muted) }
            Label(store.isSample ? "Sample room · Only on this device" : "Only you and \(partner)", systemImage: "lock")
                .font(.footnote.weight(.medium)).foregroundStyle(LockedInTheme.muted)
        }
    }

    @ViewBuilder private func topics(_ title: String, _ items: [RoomTopic]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle(title)
                ForEach(items) { topic in
                    NavigationLink(value: TogetherRoute.room(relationshipID, .topic(topic.id))) {
                        RoomRow(title: topic.question, detail: topic.stateCopy, icon: "bubble.left")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func roomIssue(_ problem: LockedInError) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(problem == .spaceUnavailable ? "Room to Talk isn’t available in this space right now." : problem.copy)
                .foregroundStyle(LockedInTheme.muted)
            Button("Refresh Room to Talk") { Task { await refresh() } }
                .frame(minHeight: 44)
        }
        .lockedInCard()
    }

    private func begin(_ kind: RoomEditorRequest.Kind) {
        room?.clearWriteIssue()
        editor = .init(kind: kind)
    }

    private func change(_ edit: RoomEdit) {
        Task { _ = await apply(edit) }
    }

    private func apply(_ edit: RoomEdit) async -> RoomReceipt? {
        guard visible, onTop, let room, let scope else { return nil }
        return await room.apply(edit, in: relationshipID, accessID: scope)
    }

    private func refresh() async {
        guard loadKey.active, let room else { return }
        guard let scope else {
            await store.refresh()
            return
        }
        await room.load(in: relationshipID, accessID: scope)
        if !Task.isCancelled, let id = destination.topicID, room.threadID == id, !room.isLoadingThread {
            await room.loadThread(id, in: relationshipID, accessID: scope)
        }
    }
}

private struct RoomRow: View {
    let title: String
    let detail: String
    let icon: String
    var indicator = "chevron.right"

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(LockedInTheme.accent)
                .frame(width: 40, height: 40)
                .background(LockedInTheme.blush, in: .rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.headline).foregroundStyle(LockedInTheme.ink)
                Text(verbatim: detail).font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Spacer(minLength: 5)
            Image(systemName: indicator).font(.footnote.weight(.semibold))
                .foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
        }
        .lockedInCard()
        .accessibilityElement(children: .combine)
    }
}

private func sectionTitle(_ text: String) -> some View {
    Text(text).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
}

private extension RoomTopic {
    var stateCopy: String {
        switch phase {
        case .saved: "Saved"
        case .suggested: suggestedBy == .you ? "Suggestion sent" : "Suggested to you"
        case .talkNext: inPersonBy == nil ? "Talk next" : "Saved for in person"
        case .discussed: "Discussed"
        }
    }
}

private struct RoomConversation: View {
    let room: RoomTalkStore
    let relationshipID: UUID
    let scope: UUID
    let topic: RoomTopic
    let partner: String
    let active: Bool
    @State private var bodyText = ""
    @State private var kind: RoomMessageKind = .reply
    @State private var answer: RoomMessage?
    @State private var attempt: RoomEdit?
    @FocusState private var writing: Bool

    private var messages: [RoomMessage] { room.threadID == topic.id ? room.messages : [] }
    private var writable: Bool { topic.phase == .talkNext }
    private var loaded: Bool { room.threadID == topic.id && room.hasLoadedThread }
    private var text: String? { RoomText.cleaned(bodyText, max: RoomText.replyLimit) }
    private var canSend: Bool {
        guard writable, loaded, let text else { return false }
        return room.canApply(.message(topic.id, id: topic.id, kind: kind, body: text, replyTo: answer?.id),
                             in: relationshipID, accessID: scope)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(writable ? "Conversation" : "Conversation history")
            if room.threadID == topic.id, let issue = room.threadIssue {
                Text(issue.copy).font(.footnote).foregroundStyle(LockedInTheme.accent)
                Button("Try replies again") { load() }.frame(minHeight: 44)
            }
            if room.threadID == topic.id, room.before != nil {
                Button("Show earlier replies") { load(earlier: true) }
                    .frame(minHeight: 44).disabled(room.isLoadingThread || room.isWriting)
            }
            if !loaded && room.threadIssue == nil { ProgressView("Opening the conversation…") }
            else if loaded && messages.isEmpty {
                Text("No replies yet.").foregroundStyle(LockedInTheme.muted)
            }
            ForEach(messages) { message in bubble(message) }
            if writable && loaded {
                composer
            } else if !RoomText.trimmed(bodyText).isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("This topic isn’t open for replies. You can still copy your unsent draft.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    Text(verbatim: bodyText).textSelection(.enabled)
                    Button("Discard draft") { clearDraft() }.frame(minHeight: 44)
                }
                .lockedInCard()
            }
        }
        .task(id: active) {
            if active && room.threadID != topic.id {
                await room.loadThread(topic.id, in: relationshipID, accessID: scope)
            }
        }
    }

    private func bubble(_ message: RoomMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((message.yours ? "You" : partner) + (message.kind == .question ? " · Follow-up" : ""))
                .font(.footnote.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
            if let quote = message.replyTo {
                Text("\(quote.yours ? "You" : partner): \(quote.body)")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted).lineLimit(3)
            }
            Text(verbatim: message.body).fixedSize(horizontal: false, vertical: true)
            if writable && message.canAnswer {
                Button("Answer") {
                    kind = .reply
                    answer = message
                    writing = true
                }
                .frame(minHeight: 44).disabled(room.isWriting)
            }
        }
        .lockedInCard()
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Message type", selection: $kind) {
                Text("Reply").tag(RoomMessageKind.reply)
                Text("Follow-up").tag(RoomMessageKind.question)
            }
            .pickerStyle(.segmented)
            .disabled(room.isWriting)
            .onChange(of: kind) { _, next in if next == .question { answer = nil } }
            if let answer {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Answering \(partner): \(answer.body)").font(.footnote).lineLimit(3)
                    Button("Clear reply") { self.answer = nil }.frame(minHeight: 44).disabled(room.isWriting)
                }
            }
            let label = kind == .question ? "Follow-up question" : "Your reply"
            TextField(label, text: $bodyText, axis: .vertical)
                .accessibilityLabel(label)
                .focused($writing)
                .lineLimit(2...6)
                .textFieldStyle(.roundedBorder)
                .disabled(room.isWriting)
            if bodyText.utf16.count > RoomText.replyLimit {
                Text("Keep it to \(RoomText.replyLimit) characters.").font(.footnote).foregroundStyle(LockedInTheme.accent)
            }
            if attempt != nil, let issue = room.writeIssue {
                Text(issue.copy).font(.footnote).foregroundStyle(LockedInTheme.accent)
            }
            Button(kind == .question ? "Send question" : "Send reply", action: send)
                .buttonStyle(LockedInPrimary()).disabled(!canSend)
        }
        .lockedInCard()
    }

    private func load(earlier: Bool = false) {
        Task { await room.loadThread(topic.id, earlier: earlier, in: relationshipID, accessID: scope) }
    }

    private func send() {
        guard canSend, let text else { return }
        var id = UUID()
        if case .message(let topicID, let prior, let previousKind, let wording, let quote)? = attempt,
           topicID == topic.id, previousKind == kind, wording == text, quote == answer?.id { id = prior }
        let command = RoomEdit.message(topic.id, id: id, kind: kind, body: text, replyTo: answer?.id)
        attempt = command
        Task {
            if await room.apply(command, in: relationshipID, accessID: scope) != nil { clearDraft() }
        }
    }

    private func clearDraft() {
        bodyText = ""
        kind = .reply
        answer = nil
        attempt = nil
        writing = false
    }
}

private struct RoomEditorRequest: Identifiable {
    enum Kind {
        case newTopic(RoomShelfID), newShelf, move(RoomTopic), discuss(RoomTopic)
    }

    let id = UUID()
    let kind: Kind

    var heading: String {
        switch kind {
        case .newTopic: "Add a topic"
        case .newShelf: "New shelf"
        case .move: "Move to shelf"
        case .discuss: "Mark discussed"
        }
    }
}

private struct RoomEditor: View {
    let room: RoomTalkStore
    let relationshipID: UUID
    let scope: UUID
    let request: RoomEditorRequest
    let sample: Bool
    let onSaved: (RoomReceipt) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var text: String
    @State private var shelf: RoomShelfID

    init(room: RoomTalkStore, relationshipID: UUID, scope: UUID, request: RoomEditorRequest, sample: Bool,
         onSaved: @escaping (RoomReceipt) -> Void) {
        self.room = room
        self.relationshipID = relationshipID
        self.scope = scope
        self.request = request
        self.sample = sample
        self.onSaved = onSaved
        switch request.kind {
        case .newTopic(let shelf): _shelf = State(initialValue: shelf); _text = State(initialValue: "")
        case .newShelf: _shelf = State(initialValue: .unsorted); _text = State(initialValue: "")
        case .move(let topic): _shelf = State(initialValue: topic.shelf); _text = State(initialValue: "")
        case .discuss(let topic): _shelf = State(initialValue: .unsorted); _text = State(initialValue: topic.takeaway ?? "")
        }
    }

    private var allowed: Bool { room.accessID(in: relationshipID) == scope && room.library != nil }
    private var shelves: [RoomShelf] { room.library?.shelves ?? [] }
    private var command: RoomEdit? {
        switch request.kind {
        case .newTopic:
            RoomText.cleaned(text, max: RoomText.topicLimit).map { .addTopic(request.id, $0, shelf) }
        case .newShelf:
            RoomText.cleaned(text, max: RoomText.shelfLimit).map { .addShelf(.custom(request.id), $0) }
        case .move(let topic):
            .moveTopic(topic.id, shelf)
        case .discuss(let topic):
            if RoomText.trimmed(text).isEmpty { .transition(topic.id, .discuss(nil)) }
            else { RoomText.cleaned(text, max: RoomText.takeawayLimit).map { .transition(topic.id, .discuss($0)) } }
        }
    }
    private var retrying: Bool { room.writeIssue == .connection || room.writeIssue == .unexpectedResponse }
    private var canSave: Bool { command.map { room.canApply($0, in: relationshipID, accessID: scope) } == true }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if phase == .active, allowed {
                    Text(request.heading).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    if sample { Text("Your changes stay in this sample room.").foregroundStyle(LockedInTheme.muted) }
                    fields.disabled(room.isWriting || retrying)
                    if let issue = room.writeIssue {
                        Text(issue.copy).font(.footnote).foregroundStyle(LockedInTheme.accent)
                    }
                    Button(action: save) {
                        if room.isWriting { ProgressView("Saving…").tint(.white) }
                        else { Text(retrying ? "Try again" : submitLabel) }
                    }
                    .buttonStyle(LockedInPrimary()).disabled(!canSave)
                } else {
                    LockedInWordmark().accessibilityHidden(true)
                }
            }
            .navigationTitle(request.heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }.disabled(room.isWriting)
                }
            }
        }
        .interactiveDismissDisabled(room.isWriting)
        .onChange(of: phase) { _, next in if next == .background { dismiss() } }
        .onChange(of: allowed) { _, valid in if !valid { dismiss() } }
        .onChange(of: shelves.map(\.id)) { _, available in if !available.contains(shelf) { shelf = .unsorted } }
    }

    private var submitLabel: String {
        switch request.kind {
        case .newTopic: "Save topic"
        case .newShelf: "Create shelf"
        case .move: "Move topic"
        case .discuss: "Mark discussed"
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch request.kind {
            case .newTopic:
                input("Your question", limit: RoomText.topicLimit)
                shelfPicker
            case .newShelf:
                input("Shelf name", limit: RoomText.shelfLimit, multiline: false)
            case .move:
                shelfPicker
            case .discuss:
                Text("Your conversation stays here. You can leave a takeaway for both of you, or leave it blank.")
                    .foregroundStyle(LockedInTheme.muted)
                input("Takeaway (optional)", limit: RoomText.takeawayLimit)
            }
        }
        .lockedInCard()
    }

    private func input(_ label: String, limit: Int, multiline: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.headline)
            TextField(label, text: $text, axis: multiline ? .vertical : .horizontal)
                .accessibilityLabel(label)
                .lineLimit(multiline ? 2...5 : 1...1)
                .textFieldStyle(.roundedBorder)
            if text.utf16.count > limit {
                Text("Keep it to \(limit) characters.").font(.footnote).foregroundStyle(LockedInTheme.accent)
            }
        }
    }

    private var shelfPicker: some View {
        Picker("Shelf", selection: $shelf) {
            ForEach(shelves) { item in Text(verbatim: item.name).tag(item.id) }
        }
        .pickerStyle(.menu)
    }

    private func save() {
        guard canSave, let command else { return }
        Task {
            if let receipt = await room.apply(command, in: relationshipID, accessID: scope) {
                onSaved(receipt)
                dismiss()
            }
        }
    }
}

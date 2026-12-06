import LockedInKit
import SwiftUI

@MainActor struct MemoryAccess {
    let store: LockedInStore
    let relationshipID: UUID
    let id: UUID

    var shelf: TogetherMemoriesStore? {
        guard let shelf = store.memories, shelf.accessID(in: relationshipID) == id else { return nil }
        return shelf
    }

    var canEdit: Bool {
        guard let shelf else { return false }
        return shelf.photos != nil && !shelf.isLoading && !shelf.isSharing
    }

    func apply(_ edit: MemoryEdit) async throws {
        guard let shelf else { throw LockedInError.spaceUnavailable }
        try await shelf.apply(edit, in: relationshipID, accessID: id)
    }
}

struct MemoryEnvelopeShelf: View {
    let store: LockedInStore
    let relationshipID: UUID
    let accessID: UUID
    let onOpenEnvelope: (UUID) -> Void

    @State private var newEnvelope = false
    @State private var created: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var access: MemoryAccess { .init(store: store, relationshipID: relationshipID, id: accessID) }
    private var envelopes: [MemoryEnvelope] { access.shelf?.envelopes ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                newEnvelope = true
            } label: {
                Label("New envelope", systemImage: "envelope.badge.plus").memoryActionLabel()
            }
            .disabled(!access.canEdit || envelopes.count >= 24)
            if envelopes.count >= 24 {
                Text("Your shelf has room for 24 envelopes.").font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Text("On your shelf").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            if envelopes.isEmpty {
                Text("Make an envelope for a memory you want to keep together.")
                    .foregroundStyle(LockedInTheme.muted)
            } else if let photos = access.shelf?.photos {
                let columns: [GridItem] = [
                    GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 144), spacing: 12, alignment: .top)
                ]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(envelopes) { envelope in
                        let inside = photos.filter { $0.envelopeID == envelope.id }
                        NavigationLink(value: TogetherRoute.envelope(relationshipID: relationshipID, envelopeID: envelope.id)) {
                            MemoryEnvelopeCard(access: access, envelope: envelope, photos: inside)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Open envelope \(envelope.title)")
                        .accessibilityValue(envelope.summary(count: inside.count))
                        .accessibilityAddTraits(.isButton)
                    }
                }
            }
        }
        .sheet(isPresented: $newEnvelope, onDismiss: openCreated) {
            MemoryEnvelopeEditor(access: access, envelope: nil) { id in
                created = id
                newEnvelope = false
            }
        }
    }

    private func openCreated() {
        defer { created = nil }
        guard let created, envelopes.contains(where: { $0.id == created }) else { return }
        onOpenEnvelope(created)
    }
}

private struct MemoryEnvelopeCard: View {
    let access: MemoryAccess
    let envelope: MemoryEnvelope
    let photos: [TogetherMemory]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoryEnvelopeArtwork(access: access, envelope: envelope, photos: photos, face: .sealed)
                .frame(maxWidth: 220)
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(LockedInTheme.blush.opacity(0.68))
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: envelope.title).font(.system(.title3, design: .serif))
                Text(envelope.summary(count: photos.count))
                    .font(.caption).foregroundStyle(LockedInTheme.muted)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(LockedInTheme.ink)
        .background(LockedInTheme.paper)
        .clipShape(.rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(LockedInTheme.rule) }
        .contentShape(.rect(cornerRadius: 14))
    }
}

struct MemoryEnvelopeView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let envelopeID: UUID
    let onRemoved: () -> Void

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        WorkspacePage {
            if let accessID, let shelf = store.memories, let photos = shelf.photos,
               let envelope = shelf.envelopes?.first(where: { $0.id == envelopeID }) {
                MemoryEnvelopeContents(access: .init(store: store, relationshipID: relationshipID, id: accessID),
                                       shelf: shelf, envelope: envelope, photos: photos,
                                       onRemoved: onRemoved)
                    .id(accessID)
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "This envelope is no longer on your shelf.")
                    .lockedInCard()
            }
        }
        .navigationTitle("Envelope")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: accessID) {
            if store.memories?.photos == nil { await store.memories?.load(in: relationshipID) }
        }
        .refreshable { await refreshMemories(store, in: relationshipID) }
    }
}

private struct MemoryEnvelopeContents: View {
    let access: MemoryAccess
    let shelf: TogetherMemoriesStore
    let envelope: MemoryEnvelope
    let photos: [TogetherMemory]
    let onRemoved: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(MemoryTuckFeedback.self) private var tuckFeedback
    @State private var back = false
    @State private var sheet: Sheet?
    @State private var confirmation: Removal?
    @State private var issue: String?
    @State private var working = false
    @State private var pendingTuck: [UUID] = []

    private var inside: [TogetherMemory] { photos.filter { $0.envelopeID == envelope.id } }

    private enum Sheet: String, Identifiable {
        case customize, tuck, caption
        var id: Self { self }
    }
    private enum Removal: String, Identifiable {
        case caption, envelope
        var id: Self { self }
        var title: String { self == .caption ? "Remove your caption?" : "Remove this envelope?" }
        var message: String {
            self == .caption ? "This removes your caption for both of you." :
                "The photos and their notes will go back to Loose photos."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            if back {
                flipButton
                postcard
                    .transition(reduceMotion ? .identity : .opacity)
            } else {
                front
                    .transition(reduceMotion ? .identity : .opacity)
            }
            if let issue { Text(issue).memoryIssue() }
        }
        .sheet(item: $sheet, onDismiss: showTuck) { item in
            switch item {
            case .customize:
                MemoryEnvelopeEditor(access: access, envelope: envelope) { _ in sheet = nil }
            case .tuck:
                MemoryFilingSheet(access: access, destination: envelope.id) { ids in
                    pendingTuck = ids
                    sheet = nil
                }
            case .caption:
                MemoryCaptionSheet(access: access, envelope: envelope) { sheet = nil }
            }
        }
        .alert(item: $confirmation) { removal in
            Alert(title: Text(removal.title), message: Text(removal.message),
                  primaryButton: .destructive(Text("Remove")) { remove(removal) },
                  secondaryButton: .cancel())
        }
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                faceLabel("ENVELOPE / FRONT")
                Text(verbatim: envelope.title)
                    .font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                Text(envelope.summary(count: inside.count)).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
            envelopeFrontArtwork
                .frame(maxWidth: 252)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(LockedInTheme.blush.opacity(0.68), in: .rect(cornerRadius: 16))
                .clipShape(.rect(cornerRadius: 16))
            MemoryPhotoEntry(store: access.store, relationshipID: access.relationshipID, accessID: access.id,
                             plan: nil, envelopeID: envelope.id)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 15) { tuckButton; flipButton }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 3) { tuckButton; flipButton }
            }
            Divider().padding(.vertical, 3)
            Text("Photos inside").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            if inside.isEmpty {
                Text("Nothing tucked in yet. Add a photo or tuck one in from Loose photos.")
                    .foregroundStyle(LockedInTheme.muted).lockedInCard()
            } else {
                MemoryPhotoGrid(shelf: shelf, relationshipID: access.relationshipID, accessID: access.id, photos: inside)
            }
            Button("Customize envelope") { sheet = .customize }
                .frame(minHeight: 44).disabled(!access.canEdit)
            if envelope.captions.isEmpty {
                Button("Remove envelope", role: .destructive) { confirmation = .envelope }
                    .frame(minHeight: 44).disabled(!access.canEdit)
            } else {
                Text("An envelope with a caption can’t be removed. Each person can remove their own caption.")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
        }
    }

    @ViewBuilder private var envelopeFrontArtwork: some View {
        if !reduceMotion, let event = tuckFeedback.event, event.onEnvelope, event.access.id == access.id,
           event.tuck.envelopeID == envelope.id,
           MemoryEnvelopeTuck(envelopeID: envelope.id, photoIDs: event.tuck.photoIDs, gallery: inside) != nil {
            MemoryTuckArtwork(event: event, envelope: envelope, photos: inside).id(event.id)
        } else {
            MemoryEnvelopeArtwork(access: access, envelope: envelope, photos: inside, face: .open)
        }
    }

    private var tuckButton: some View {
        Button { sheet = .tuck } label: {
            Label("Tuck in photos", systemImage: "tray.and.arrow.down")
                .frame(minHeight: 44, alignment: .leading)
        }
        .disabled(!access.canEdit || !photos.contains { $0.envelopeID == nil })
    }

    private var flipButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { back.toggle() }
            issue = nil
        } label: {
            Label(back ? "Back to photos" : "Flip to captions", systemImage: "arrow.left.arrow.right")
                .frame(minHeight: 44, alignment: .leading)
        }
        .disabled(working)
    }

    private var postcard: some View {
        let palette = MemoryEnvelopePalette(envelope.tone)
        let mine = envelope.captions.first(where: \.yours)
        let theirs = envelope.captions.first { !$0.yours }
        let partner = access.store.overview?.relationship?.partner.name
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    faceLabel("ENVELOPE / BACK")
                    Text(verbatim: envelope.title)
                        .font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Image(systemName: "sparkle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(LockedInTheme.accent)
                    .frame(width: 37, height: 42)
                    .background(palette.paper.opacity(0.20))
                    .overlay { Rectangle().strokeBorder(LockedInTheme.accent, style: StrokeStyle(lineWidth: 1, dash: [2, 2])) }
                    .rotationEffect(.degrees(5))
                    .accessibilityHidden(true)
            }
            PostcardRule().stroke(LockedInTheme.rule, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(height: 1)
                .accessibilityHidden(true)
            captionBlock("Your caption", text: mine?.text)
            VStack(alignment: .leading, spacing: 2) {
                Button(mine == nil ? "Write your caption" : "Edit your caption") { sheet = .caption }
                    .frame(minHeight: 44).disabled(!access.canEdit)
                if mine != nil {
                    Button("Remove your caption", role: .destructive) { confirmation = .caption }
                        .frame(minHeight: 44).disabled(!access.canEdit)
                }
            }
            Divider()
            captionBlock(partner.map { "\($0)’s caption" } ?? "Partner’s caption", text: theirs?.text)
        }
        .padding(18)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                LockedInTheme.paper
                palette.paper.frame(height: 5)
            }
        }
        .clipShape(.rect(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(LockedInTheme.rule) }
    }

    private func captionBlock(_ title: String, text: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            faceLabel(title)
            if let text {
                Text("“\(text)”").font(.system(.title3, design: .serif).italic())
            } else {
                Text("Nothing written yet.").foregroundStyle(LockedInTheme.muted)
            }
        }
    }

    private func faceLabel(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.caption.weight(.semibold)).tracking(1.5)
            .foregroundStyle(LockedInTheme.accent)
    }

    private func showTuck() {
        defer { pendingTuck = [] }
        tuckFeedback.show(photoIDs: pendingTuck, in: envelope.id, access: access, onEnvelope: true)
    }

    private func remove(_ removal: Removal) {
        guard access.canEdit, !working else { return }
        working = true
        issue = nil
        Task {
            defer { working = false }
            do {
                try await access.apply(removal == .caption ? .setCaption(envelopeID: envelope.id, text: nil) :
                                       .removeEnvelope(envelope.id))
                if removal == .envelope, access.shelf != nil { onRemoved() }
            } catch { issue = error.memoryEditCopy }
        }
    }
}

private struct PostcardRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { pen in
            pen.move(to: CGPoint(x: rect.minX, y: rect.midY))
            pen.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct MemoryEnvelopeEditor: View {
    let access: MemoryAccess
    let envelope: MemoryEnvelope?
    let onSaved: (UUID) -> Void

    @State private var title: String
    @State private var day: Date
    @State private var hasDate: Bool
    @State private var tone: MemoryEnvelopeTone
    @State private var cover: UUID?
    @State private var retryFields: MemoryEnvelopeFields?
    @State private var newID = UUID()

    init(access: MemoryAccess, envelope: MemoryEnvelope?, onSaved: @escaping (UUID) -> Void) {
        self.access = access
        self.envelope = envelope
        self.onSaved = onSaved
        _title = .init(initialValue: envelope?.title ?? "")
        _day = .init(initialValue: envelope?.calendarDate ?? .now)
        _hasDate = .init(initialValue: envelope?.day != nil)
        _tone = .init(initialValue: envelope?.tone ?? .clay)
        _cover = .init(initialValue: envelope?.coverPhotoID)
    }

    var body: some View {
        let id = envelope?.id ?? newID
        let fields = MemoryEnvelopeFields(title: title, day: hasDate ? memoryDay(day) : nil, tone: tone)
        let photos = (access.shelf?.photos ?? []).filter { $0.envelopeID == id }
        let coverStillInside = cover.map { selected in photos.contains { $0.id == selected } } ?? true
        MemoryEditSheet(access: access, title: envelope == nil ? "New envelope" : "Customize envelope",
                        action: envelope == nil ? "Create envelope" : "Save envelope",
                        canSave: MemoryText.normalized(title, limit: 65) != nil && coverStillInside &&
                            (envelope == nil || access.shelf?.envelopes?.contains { $0.id == id } == true),
                        save: {
            let edit: MemoryEdit = if envelope == nil {
                .createEnvelope(id: id, fields: retryFields ?? fields)
            } else {
                .updateEnvelope(id: id, fields: fields, coverPhotoID: cover)
            }
            do { try await access.apply(edit) }
            catch {
                if envelope == nil, (error as? LockedInError) == .connection || (error as? LockedInError) == .unexpectedResponse {
                    retryFields = fields
                }
                throw error
            }
            onSaved(id)
        }, mayHaveSaved: retryFields != nil) {
            Group {
                TextField("Name this envelope", text: $title, prompt: Text("A weekend away"))
                    .accessibilityLabel("Name this envelope")
                    .memoryInput()
                MemoryLengthHint(text: title, limit: 65)
                Picker("Paper color", selection: $tone) {
                    ForEach(MemoryEnvelopeTone.allCases) { tone in
                        Label(tone.label, systemImage: "envelope").tag(tone)
                    }
                }
                Toggle("Add a date", isOn: $hasDate)
                if hasDate {
                    DatePicker("Envelope date", selection: $day,
                               in: memoryCalendar.date(from: DateComponents(year: 1900, month: 1, day: 1))!...,
                               displayedComponents: .date)
                        .environment(\.calendar, memoryCalendar)
                        .environment(\.timeZone, memoryCalendar.timeZone)
                }
                if envelope != nil {
                    Picker("Cover photo", selection: $cover) {
                        Text("Automatic").tag(nil as UUID?)
                        if !coverStillInside {
                            Text("Photo no longer inside").tag(cover)
                        }
                        ForEach(photos) { photo in Text(verbatim: photo.title).tag(Optional(photo.id)) }
                    }
                }
            }
            .disabled(retryFields != nil)
            Text("Both of you can open this envelope in Together.")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
        }
    }
}

private struct MemoryCaptionSheet: View {
    let access: MemoryAccess
    let envelope: MemoryEnvelope
    let onSaved: () -> Void
    @State private var caption: String

    init(access: MemoryAccess, envelope: MemoryEnvelope, onSaved: @escaping () -> Void) {
        self.access = access
        self.envelope = envelope
        self.onSaved = onSaved
        _caption = .init(initialValue: envelope.captions.first(where: \.yours)?.text ?? "")
    }

    var body: some View {
        MemoryEditSheet(access: access, title: "Your caption", action: "Save caption",
                        canSave: MemoryText.normalized(caption, limit: 160) != nil, save: {
            try await access.apply(.setCaption(envelopeID: envelope.id, text: caption))
            onSaved()
        }) {
            Text("Your partner can read this on the back of the envelope.")
                .foregroundStyle(LockedInTheme.muted)
            TextEditor(text: $caption).accessibilityLabel("Your caption")
                .scrollContentBackground(.hidden).frame(minHeight: 110).memoryInput()
            MemoryLengthHint(text: caption, limit: 160)
        }
    }
}

private struct MemoryFilingSheet: View {
    let access: MemoryAccess
    let destination: UUID
    let onSaved: ([UUID]) -> Void
    @State private var selection: Set<UUID> = []

    var body: some View {
        let loose = (access.shelf?.photos ?? []).filter { $0.envelopeID == nil }
        let selected = selection.intersection(loose.map(\.id))
        MemoryEditSheet(access: access, title: "Tuck in photos", action: "Tuck into envelope",
                        canSave: !selected.isEmpty, save: {
            let ids = loose.map(\.id).filter { selected.contains($0) }
            try await access.apply(.filePhotos(ids: ids, from: nil, into: destination))
            onSaved(ids)
        }) {
            if loose.isEmpty { Text("There are no loose photos to tuck in.") }
            ForEach(loose) { photo in
                Button {
                    if selection.contains(photo.id) { selection.remove(photo.id) }
                    else if selected.count < 24 { selection.insert(photo.id) }
                } label: {
                    Label(photo.title, systemImage: selected.contains(photo.id) ? "checkmark.circle.fill" : "circle")
                        .memoryActionLabel()
                }
                .accessibilityAddTraits(selected.contains(photo.id) ? .isSelected : [])
            }
            Text("\(selected.count) selected · up to 24 at a time").font(.footnote).foregroundStyle(LockedInTheme.muted)
        }
    }
}

struct MemoryFilePhotoSheet: View {
    let access: MemoryAccess
    let photo: TogetherMemory
    let onSaved: (UUID) -> Void
    @State private var destination: UUID?

    var body: some View {
        let envelopes = access.shelf?.envelopes ?? []
        MemoryEditSheet(access: access, title: "Tuck into an envelope", action: "Move photo",
                        canSave: destination.map { id in envelopes.contains { $0.id == id } } == true, save: {
            guard let destination else { return }
            try await access.apply(.filePhotos(ids: [photo.id], from: photo.envelopeID, into: destination))
            onSaved(destination)
        }) {
            Picker("Envelope", selection: $destination) {
                Text("Choose an envelope").tag(nil as UUID?)
                ForEach(envelopes) { envelope in Text(verbatim: envelope.title).tag(Optional(envelope.id)) }
            }
        }
    }
}

struct MemoryEditSheet<Content: View>: View {
    let access: MemoryAccess
    let title: String
    let action: String
    let canSave: Bool
    let save: @MainActor () async throws -> Void
    var mayHaveSaved = false
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var saving = false
    @State private var issue: String?

    private var visible: Bool { phase == .active && access.shelf != nil }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if visible {
                    content.disabled(saving)
                    if mayHaveSaved {
                        Text("Couldn’t confirm the save. It may already be in Memories. Retry this same draft, or close and check.")
                            .memoryIssue()
                    } else if let issue { Text(issue).memoryIssue() }
                    Button(saving ? "Saving…" : action, action: submit)
                        .buttonStyle(LockedInPrimary())
                        .disabled(!canSave || !access.canEdit || saving)
                } else {
                    Text("This memory isn’t available right now.").foregroundStyle(LockedInTheme.muted)
                }
            }
            .navigationTitle(visible ? title : "Memories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(mayHaveSaved ? "Close" : "Cancel", action: close).disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving || mayHaveSaved)
        .onChange(of: phase) { _, next in if next == .background { dismiss() } }
        .onChange(of: access.shelf == nil) { _, lost in if lost { dismiss() } }
    }

    private func close() {
        if mayHaveSaved, let shelf = access.shelf {
            saving = true
            Task {
                await shelf.recheckUnconfirmedSave(in: access.relationshipID, accessID: access.id)
                dismiss()
            }
        } else {
            dismiss()
        }
    }

    private func submit() {
        guard canSave, access.canEdit, phase == .active, !saving else { return }
        saving = true
        issue = nil
        Task {
            defer { saving = false }
            do { try await save() }
            catch { issue = error.memoryEditCopy }
        }
    }
}

struct MemoryLengthHint: View {
    let text: String
    let limit: Int

    var body: some View {
        if MessageText.trimmed(text).utf16.count > limit {
            Text("Use up to \(limit) characters.").memoryIssue()
        }
    }
}

extension View {
    func memoryInput() -> some View {
        padding(12).frame(minHeight: 48)
            .background(LockedInTheme.paper, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(LockedInTheme.rule).allowsHitTesting(false) }
    }

    func memoryActionLabel() -> some View {
        frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }

    func memoryIssue() -> some View { font(.footnote).foregroundStyle(LockedInTheme.accent) }
}

extension Error {
    var memoryEditCopy: String { (self as? LockedInError ?? .unexpectedResponse).memoryCopy }
}

private extension MemoryEnvelope {
    func summary(count: Int) -> String {
        let quantity = count == 1 ? "1 photo" : "\(count) photos"
        guard let day = calendarDate else { return quantity }
        let date = day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: memoryCalendar.timeZone))
        return "\(date) · \(quantity)"
    }
}

private var memoryCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func memoryDay(_ date: Date) -> String {
    let day = memoryCalendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
}

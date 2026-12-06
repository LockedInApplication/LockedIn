import AVFAudio
import LockedInKit
import SwiftUI
import UIKit

struct MemoryStoryView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let accessID: UUID
    let photo: TogetherMemory
    let permission: MemoryVoicePermission
    let onRemovePhoto: () -> Void

    @Environment(\.scenePhase) private var phase
    @Environment(MemoryTuckFeedback.self) private var tuckFeedback
    @State private var image: UIImage?
    @State private var retry = 0
    @State private var imageFailed = false
    @State private var selected: UUID?
    @State private var placing = false
    @State private var showPins = true
    @State private var draft: StoryDraft?
    @State private var filing = false
    @State private var filedEnvelopeID: UUID?
    @State private var removal: Removal?
    @State private var notice: String?
    @State private var issue: String?
    @State private var working = false
    @State private var playback = MemoryVoicePlayback()

    private struct ResumeKey: Equatable {
        let active: Bool
        let intent: UUID?
        let isDraftOpen: Bool
    }

    private enum Removal: Identifiable {
        case photo
        case note(UUID, MemoryNotePart)

        var id: String {
            switch self {
            case .photo: "photo"
            case .note(let id, let part): id.uuidString + part.rawValue
            }
        }
        var title: String {
            switch self {
            case .photo: "Remove this photo?"
            case .note(_, .text): "Remove your text?"
            case .note(_, .voice): "Remove your voice note?"
            }
        }
        var message: String {
            switch self {
            case .photo: "The photo and all its pinned notes will be removed for both of you."
            case .note: "Your partner’s notes will stay. If this is the last note here, its pin will be removed too."
            }
        }
    }

    private var access: MemoryAccess { .init(store: store, relationshipID: relationshipID, id: accessID) }
    private var partner: String { store.overview?.relationship?.partner.name ?? "Your partner" }
    private var pin: MemoryPin? { photo.pins.first { $0.id == selected } ?? photo.pins.first }
    private var disabled: Bool { working || !access.canEdit || phase != .active }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let image {
                canvas(image)
            } else if imageFailed {
                VStack(alignment: .leading) {
                    Text("Couldn’t open this photo.").foregroundStyle(LockedInTheme.muted)
                    Button("Retry photo") { retry += 1 }.frame(minHeight: 44)
                }
                .lockedInCard()
            } else {
                ProgressView("Opening photo…").lockedInCard()
            }
            HStack {
                Text(photo.yours ? "Photo by you" : "Photo by \(partner)")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
                Spacer(minLength: 8)
                if image != nil, !photo.pins.isEmpty, !placing {
                    Button(showPins ? "Hide pins" : "Show pins") { showPins.toggle() }
                        .frame(minHeight: 44)
                }
            }

            if placing {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Where’s the memory?").font(.headline)
                    Text("Tap a spot on the photo.").foregroundStyle(LockedInTheme.muted)
                    Button("Cancel placing pin") { placing = false }.frame(minHeight: 44)
                }
                .lockedInCard()
            } else {
                buttons
                if let notice { Text(notice).font(.footnote).foregroundStyle(LockedInTheme.muted) }
                if let pin { pinDetail(pin) }
                else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Just the photo").font(.system(.title3, design: .serif))
                        Text("Pin a detail you remember. Your partner can add their side any time.")
                            .foregroundStyle(LockedInTheme.muted)
                    }
                    .lockedInCard()
                }
                filingButtons
            }
            if let issue { Text(issue).memoryIssue() }
        }
        .task(id: retry, loadPhoto)
        .onChange(of: pin?.notes) { _, _ in playback.stop() }
        .onChange(of: phase) { _, next in
            if next != .active {
                playback.stop()
                placing = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if audioInterruptionBegan(event) { playback.stop() }
        }
        .onReceive(memoryAudioRoutes) { event in
            if audioOutputWasDisconnected(event) { playback.stop() }
        }
        .onDisappear { playback.stop() }
        .sheet(item: $draft) { route in
            MemoryStoryComposer(access: access, photoID: photo.id, draft: route, permission: permission,
                                onRequestPermission: {
                draft = nil
                permission.request(for: route.voiceTarget)
            }) { id in
                selected = id
                showPins = true
                draft = nil
                notice = "Your note was shared."
            }
        }
        .sheet(isPresented: $filing, onDismiss: showTuck) {
            MemoryFilePhotoSheet(access: access, photo: photo) { envelopeID in
                filedEnvelopeID = envelopeID
                filing = false
                notice = "Photo tucked into the envelope."
            }
        }
        .alert(item: $removal) { target in
            Alert(title: Text(target.title), message: Text(target.message),
                  primaryButton: .destructive(Text("Remove")) { remove(target) },
                  secondaryButton: .cancel())
        }
        .task(id: ResumeKey(active: phase == .active, intent: permission.ready?.id, isDraftOpen: draft != nil)) {
            resumeVoiceDraft()
        }
    }

    private func showTuck() {
        defer { filedEnvelopeID = nil }
        if let filedEnvelopeID { tuckFeedback.show(photoIDs: [photo.id], in: filedEnvelopeID, access: access) }
    }

    private func canvas(_ image: UIImage) -> some View {
        let ratio = max(0.001, image.size.width / max(1, image.size.height))
        return Image(uiImage: image).resizable().aspectRatio(ratio, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityLabel("Shared photo")
            .overlay {
                GeometryReader { geometry in
                    if showPins || placing {
                        ForEach(Array(photo.pins.enumerated()), id: \.element.id) { index, marker in
                            markerButton(index: index, marker: marker)
                                .position(markerPosition(marker, within: geometry.size))
                                .accessibilityHidden(placing)
                        }
                    }
                    if placing {
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { tap in
                                place(tap, within: geometry.size)
                            }
                            .accessibilityRepresentation {
                                Menu("Choose a spot on the photo") {
                                    ForEach(VoiceOverPhotoSpot.allCases) { spot in
                                        Button(spot.rawValue) {
                                            place(spot.point(in: geometry.size), within: geometry.size)
                                        }
                                    }
                                }
                            }
                    }
                }
            }
            .frame(maxWidth: ratio * 490)
            .frame(maxWidth: .infinity)
    }

    private func markerPosition(_ marker: MemoryPin, within size: CGSize) -> CGPoint {
        .init(x: size.width * CGFloat(marker.x) / 10_000, y: size.height * CGFloat(marker.y) / 10_000)
    }

    private func markerButton(index: Int, marker: MemoryPin) -> some View {
        let active = pin?.id == marker.id
        return Button {
            select(marker.id)
        } label: {
            Text("\(index + 1)").font(.caption.bold())
                .foregroundStyle(active ? .white : LockedInTheme.ink)
                .frame(width: 28, height: 28)
                .background(active ? LockedInTheme.action : LockedInTheme.paper, in: .circle)
                .overlay { Circle().strokeBorder(LockedInTheme.rule, lineWidth: 1.5) }
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(placing)
        .accessibilityLabel("Pin \(index + 1): \(marker.title)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 8) {
            if photo.pins.count < 8 {
                Button {
                    playback.stop()
                    notice = nil
                    issue = nil
                    placing = true
                } label: {
                    Label("Pin a detail", systemImage: "pin")
                }
                .buttonStyle(LockedInPrimary())
                .disabled(disabled || image == nil)
            } else {
                Text("This photo has eight pinned details. You can add your side to one of them.")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            if !photo.pins.isEmpty {
                Picker("Pinned details", selection: Binding(get: { pin?.id }, set: { if let id = $0 { select(id) } })) {
                    ForEach(Array(photo.pins.enumerated()), id: \.element.id) { index, detail in
                        Text("\(index + 1) · \(detail.title)").tag(Optional(detail.id))
                    }
                }
                .frame(minHeight: 44)
            }
        }
    }

    private func pinDetail(_ pin: MemoryPin) -> some View {
        let mine = pin.notes.first(where: \.yours)
        return VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: pin.title).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            ForEach(pin.notes.sorted { $0.yours && !$1.yours }) { note in
                VStack(alignment: .leading, spacing: 6) {
                    Text(note.yours ? "Your side" : partner)
                        .font(.caption.weight(.semibold)).foregroundStyle(LockedInTheme.muted)
                    if let text = note.text { Text(verbatim: text).font(.system(.body, design: .serif)) }
                    if let ms = note.voiceDurationMs {
                        MemoryVoicePlayButton(id: note.id, label: note.yours ? "Play your voice note" : "Play \(partner)’s voice note",
                                              playback: playback) {
                            guard let shelf = access.shelf else { throw LockedInError.spaceUnavailable }
                            return try await shelf.readVoice(photoID: photo.id, pinID: pin.id, noteID: note.id,
                                                             in: relationshipID, accessID: accessID)
                        }
                        .disabled(phase != .active || working)
                        .accessibilityHint(ms < 1500 ? "About one second" : "About \((ms + 500) / 1000) seconds")
                    }
                }
                .padding(.vertical, 6)
            }
            Divider()
            Button(mine?.voiceDurationMs == nil ? "Record your side" : "Replace voice note") { edit(pin, format: .voice) }
                .frame(minHeight: 44).disabled(disabled)
            Button(mine?.text == nil ? "Write your side" : "Edit text") { edit(pin, format: .text) }
                .frame(minHeight: 44).disabled(disabled)
            if mine?.voiceDurationMs != nil {
                Button("Remove voice note", role: .destructive) { removal = .note(pin.id, .voice) }
                    .frame(minHeight: 44).disabled(disabled)
            }
            if mine?.text != nil {
                Button("Remove text", role: .destructive) { removal = .note(pin.id, .text) }
                    .frame(minHeight: 44).disabled(disabled)
            }
        }
        .lockedInCard()
    }

    private var filingButtons: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let envelope = photo.envelopeID {
                Button("Move to Loose photos") {
                    change(.filePhotos(ids: [photo.id], from: envelope, into: nil), success: "Moved to Loose photos.")
                }
                .frame(minHeight: 44).disabled(disabled)
            } else if access.shelf?.envelopes?.isEmpty == false {
                Button("Tuck into an envelope") {
                    playback.stop()
                    filing = true
                }
                .frame(minHeight: 44).disabled(disabled)
            }
            if photo.yours {
                Button("Remove photo", role: .destructive) { removal = .photo }
                    .frame(minHeight: 44).disabled(disabled)
            }
        }
    }

    private func place(_ tap: CGPoint, within size: CGSize) {
        guard placing, !disabled, size.width > 0, size.height > 0 else { return }
        placing = false
        let point = MemoryPoint(x: axis(tap.x / size.width), y: axis(tap.y / size.height))
        if let existing = photo.pins.first(where: { marker in
            CGFloat(abs(marker.x - point.x)) * size.width < 440_000 &&
                CGFloat(abs(marker.y - point.y)) * size.height < 440_000
        }) {
            select(existing.id)
            notice = "There’s already a detail here. You can add your side."
        } else if photo.pins.count < 8 {
            draft = .init(target: .point(point), format: .voice)
        }
    }

    private func axis(_ fraction: CGFloat) -> Int { Int((max(0, min(1, fraction)) * 10_000).rounded()) }

    private func select(_ id: UUID) {
        playback.stop()
        selected = id
        placing = false
        notice = nil
    }

    private func edit(_ pin: MemoryPin, format: StoryFormat) {
        guard !disabled else { return }
        playback.stop()
        notice = nil
        issue = nil
        draft = .init(target: .existing(pin), format: format)
    }

    private func resumeVoiceDraft() {
        guard phase == .active, draft == nil, let ready = permission.ready, access.shelf != nil else { return }
        permission.discardContinuation()
        switch ready.target {
        case .point(let point):
            if photo.pins.count < 8 { draft = .init(target: .point(point), format: .voice) }
        case .pin(let id):
            if let pin = photo.pins.first(where: { $0.id == id }) {
                draft = .init(target: .existing(pin), format: .voice)
            }
        }
    }

    private func remove(_ target: Removal) {
        switch target {
        case .photo:
            change(.removePhoto(photo.id), removePhoto: true)
        case .note(let id, let part):
            change(.removeNote(photoID: photo.id, pinID: id, part: part), success: "Your note was updated.")
        }
    }

    private func change(_ edit: MemoryEdit, success: String? = nil, removePhoto: Bool = false) {
        guard !disabled else { return }
        working = true
        playback.stop()
        issue = nil
        notice = nil
        Task {
            defer { working = false }
            do {
                try await access.apply(edit)
                guard access.shelf != nil else { return }
                if removePhoto { onRemovePhoto() }
                else { notice = success }
            } catch { issue = error.memoryEditCopy }
        }
    }

    private func loadPhoto() async {
        imageFailed = false
        do {
            guard let shelf = access.shelf else { return }
            let bytes = try await shelf.readPhoto(photo.id, size: .full, in: relationshipID, accessID: accessID)
            guard !Task.isCancelled, access.shelf != nil else { return }
            guard let image = UIImage(data: bytes) else { throw LockedInError.unexpectedResponse }
            self.image = image
        } catch {
            if !Task.isCancelled { imageFailed = true }
        }
    }
}

private enum VoiceOverPhotoSpot: String, CaseIterable, Identifiable {
    case topLeft = "Top left", top = "Top center", topRight = "Top right"
    case left = "Middle left", center = "Center", right = "Middle right"
    case bottomLeft = "Bottom left", bottom = "Bottom center", bottomRight = "Bottom right"

    var id: Self { self }

    func point(in size: CGSize) -> CGPoint {
        guard let index = Self.allCases.firstIndex(of: self) else { return .zero }
        return CGPoint(x: size.width * (0.1 + CGFloat(index % 3) * 0.4),
                       y: size.height * (0.1 + CGFloat(index / 3) * 0.4))
    }
}

private enum StoryFormat: String, CaseIterable {
    case voice = "Voice"
    case text = "Text"
}

private struct StoryDraft: Identifiable {
    enum Target {
        case point(MemoryPoint)
        case existing(MemoryPin)
    }
    let id = UUID()
    let target: Target
    let format: StoryFormat

    var existing: MemoryPin? {
        if case .existing(let pin) = target { return pin }
        return nil
    }

    var voiceTarget: MemoryVoicePermission.Target {
        switch target {
        case .point(let point): .point(point)
        case .existing(let pin): .pin(pin.id)
        }
    }
}

private struct MemoryStoryComposer: View {
    let access: MemoryAccess
    let photoID: UUID
    let draft: StoryDraft
    let permission: MemoryVoicePermission
    let onRequestPermission: () -> Void
    let onSaved: (UUID) -> Void

    @State private var title = ""
    @State private var text: String
    @State private var format: StoryFormat
    @State private var clip: MemoryVoiceClip?
    @State private var recording = false
    @State private var unconfirmedCreate: MemoryEdit?

    init(access: MemoryAccess, photoID: UUID, draft: StoryDraft, permission: MemoryVoicePermission,
         onRequestPermission: @escaping () -> Void, onSaved: @escaping (UUID) -> Void) {
        self.access = access
        self.photoID = photoID
        self.draft = draft
        self.permission = permission
        self.onRequestPermission = onRequestPermission
        self.onSaved = onSaved
        _format = .init(initialValue: draft.format)
        _text = .init(initialValue: draft.existing?.notes.first(where: \.yours)?.text ?? "")
    }

    private var note: MemoryNoteDraft? {
        switch format {
        case .voice: clip.map(MemoryNoteDraft.voice)
        case .text: MemoryText.normalized(text, limit: 220).map(MemoryNoteDraft.text)
        }
    }

    var body: some View {
        MemoryEditSheet(access: access, title: draft.existing?.title ?? "A new detail",
                        action: format == .voice ? "Share voice note" : "Share note",
                        canSave: note != nil && (draft.existing != nil || MemoryText.normalized(title, limit: 48) != nil) &&
                            !recording, save: share, mayHaveSaved: unconfirmedCreate != nil) {
            Text("ONLY YOU · DRAFT").font(.caption2.weight(.bold)).tracking(2)
                .foregroundStyle(LockedInTheme.accent)
            if draft.existing == nil {
                Picker("Note format", selection: $format) {
                    ForEach(StoryFormat.allCases, id: \.self) { choice in Text(choice.rawValue).tag(choice) }
                }
                .pickerStyle(.segmented)
                .disabled(recording || unconfirmedCreate != nil)
                if format == .text || access.store.isSample || permission.status == .granted {
                    TextField("Name this detail", text: $title, prompt: Text("The little thing we remember"))
                        .accessibilityLabel("Name this detail").memoryInput()
                        .disabled(unconfirmedCreate != nil)
                    MemoryLengthHint(text: title, limit: 48)
                }
            }
            if format == .voice {
                MemoryVoiceDraftView(clip: $clip, isRecording: $recording, isSample: access.store.isSample,
                                     disabled: unconfirmedCreate != nil, permission: permission, requestPermission: onRequestPermission)
            } else {
                Text("What do you remember?").font(.headline)
                TextEditor(text: $text).accessibilityLabel("What do you remember?")
                    .scrollContentBackground(.hidden).frame(minHeight: 120).memoryInput()
                    .disabled(unconfirmedCreate != nil)
                MemoryLengthHint(text: text, limit: 220)
            }
            Text("Nothing new is shared until you choose to share it.")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
        }
    }

    private func share() async throws {
        guard let note, !recording else { return }
        let edit: MemoryEdit
        let pinID: UUID
        switch draft.target {
        case .point(let point):
            pinID = draft.id
            edit = unconfirmedCreate ?? .addPin(photoID: photoID, id: pinID, title: title, point: point, note: note)
        case .existing(let pin):
            pinID = pin.id
            edit = .shareNote(photoID: photoID, pinID: pinID, note: note)
        }
        do { try await access.apply(edit) }
        catch {
            if draft.existing == nil, (error as? LockedInError) == .connection || (error as? LockedInError) == .unexpectedResponse {
                unconfirmedCreate = edit
            }
            throw error
        }
        onSaved(pinID)
    }
}

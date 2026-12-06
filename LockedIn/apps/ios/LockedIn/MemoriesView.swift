import LockedInKit
import PhotosUI
import SwiftUI
import UIKit

struct MemoriesView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let onOpenEnvelope: (UUID) -> Void

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        WorkspacePage {
            Text("Memories")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text(store.isSample ? "Sample photos · Changes stay on this device." : "A private place for the photos you’ve shared.")
                .foregroundStyle(LockedInTheme.muted)
            if let shelf = store.memories, let accessID, let photos = shelf.photos {
                MemoryPhotoEntry(store: store, relationshipID: relationshipID, accessID: accessID, plan: nil)
                MemoryEnvelopeShelf(store: store, relationshipID: relationshipID, accessID: accessID, onOpenEnvelope: onOpenEnvelope)
                    .id(accessID)
                let loose = photos.filter { $0.envelopeID == nil }
                Text("Loose photos").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
                if loose.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Nothing loose right now.").font(.headline)
                        Text("Add a photo here, or open an envelope to see what’s tucked inside.")
                            .foregroundStyle(LockedInTheme.muted)
                    }
                    .lockedInCard()
                } else {
                    MemoryPhotoGrid(shelf: shelf, relationshipID: relationshipID, accessID: accessID, photos: loose)
                }
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "Couldn’t open your memories.")
                    .lockedInCard()
            }
        }
        .navigationTitle("Memories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: accessID) { await store.memories?.load(in: relationshipID) }
        .refreshable { await refreshMemories(store, in: relationshipID) }
    }
}

struct MemoryDetailView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let photoID: UUID
    let onRemovePhoto: () -> Void

    @Environment(\.scenePhase) private var phase
    @State private var microphone = MemoryVoicePermission()
    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        WorkspacePage {
            if let shelf = store.memories, let accessID, let photo = shelf.photos?.first(where: { $0.id == photoID }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(photo.sourcePlanID == nil ? "BEHIND THE PHOTO" : "MEMORY FROM PLANS")
                        .font(.caption2.weight(.bold)).tracking(2)
                        .foregroundStyle(LockedInTheme.accent)
                    Text(verbatim: photo.title)
                        .font(.system(.largeTitle, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    if let day = photo.calendarDate {
                        Text(day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(secondsFromGMT: 0)!)))
                            .foregroundStyle(LockedInTheme.muted)
                    }
                }
                MemoryStoryView(store: store, relationshipID: relationshipID, accessID: accessID, photo: photo,
                                permission: microphone, onRemovePhoto: onRemovePhoto)
                    .id(accessID)
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "This photo is no longer available.")
                    .lockedInCard()
            }
        }
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: accessID) {
            if store.memories?.photos == nil { await store.memories?.load(in: relationshipID) }
        }
        .refreshable { await refreshMemories(store, in: relationshipID) }
        .onChange(of: phase) { _, next in
            if next == .background { microphone.discardContinuation() }
            else if next == .active { microphone.updateStatus() }
        }
        .onDisappear { microphone.discardContinuation() }
    }
}

struct PlanMemorySection: View {
    let store: LockedInStore
    let relationshipID: UUID
    let plan: TogetherPlan

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        Group {
            if let accessID, let photos = store.memories?.photos {
                if plan.status == .done || photos.contains(where: { $0.sourcePlanID == plan.id }) {
                    MemoryPhotoEntry(store: store, relationshipID: relationshipID, accessID: accessID, plan: plan)
                        .lockedInCard()
                }
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "Couldn’t check for a memory.")
                    .lockedInCard()
            }
        }
        .task(id: accessID) { await store.memories?.load(in: relationshipID) }
    }
}

struct MemoryPhotoEntry: View {
    let store: LockedInStore
    let relationshipID: UUID
    let accessID: UUID
    let plan: TogetherPlan?
    var envelopeID: UUID? = nil
    @Environment(MemoryPhotoFlow.self) private var photoFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let plan, let photo = store.memories?.photos?.first(where: { $0.sourcePlanID == plan.id }) {
                NavigationLink(value: TogetherRoute.memory(relationshipID: relationshipID, photoID: photo.id)) {
                    Label("Open memory", systemImage: "photo")
                }
                .buttonStyle(LockedInPrimary())
            } else {
                if plan != nil {
                    Text("Keep a photo from this plan in your shared Memories.")
                        .font(.subheadline).foregroundStyle(LockedInTheme.muted)
                }
                Button {
                    guard let ownerID = store.overview?.user.id,
                          store.canSavePhoto(from: plan, in: relationshipID, accessID: accessID) else { return }
                    photoFlow.draft = .init(session: .init(ownerID: ownerID, relationshipID: relationshipID, accessID: accessID),
                                            planID: plan?.id, envelopeID: envelopeID,
                                            initialTitle: plan.map { TogetherMemory.title(forPlan: $0.title) } ?? "")
                } label: {
                    Label(plan == nil ? "Add a photo" : "Save a memory", systemImage: "photo")
                }
                .buttonStyle(LockedInPrimary())
                .disabled(!store.canSavePhoto(from: plan, in: relationshipID, accessID: accessID))
            }
        }
    }
}

@MainActor @Observable private final class MemoryPhotoFlow {
    var draft: MemoryDraftRoute?
    var visible = false
}

/// Present from the stable Together stack, not one of the gated galleries.
/// The root can still clear private gallery data while iOS owns the picker.
struct MemoryPhotoPresentation: ViewModifier {
    let store: LockedInStore
    let visible: Bool
    let onOpen: (UUID, UUID) -> Void

    @Environment(\.scenePhase) private var phase
    @State private var flow = MemoryPhotoFlow()
    @State private var tuck = MemoryTuckFeedback()
    @State private var pending: SharedDestination?

    private struct SharedDestination {
        let photoID: UUID
        let session: MemoryPhotoHandoff.Session
        let planID: UUID?
        let envelopeID: UUID?
    }

    func body(content: Content) -> some View {
        @Bindable var flow = self.flow
        content
            .environment(flow)
            .environment(tuck)
            .sheet(item: $flow.draft, onDismiss: openSharedPhoto) { route in
                MemoryPhotoComposer(store: store, flow: flow, route: route) { id, session in
                    pending = .init(photoID: id, session: session, planID: route.planID, envelopeID: route.envelopeID)
                    flow.draft = nil
                }
            }
            .overlay(alignment: .bottom) { tuckConfirmation }
            .onChange(of: visible, initial: true) { _, visible in
                flow.visible = visible
                if !visible { tuck.clear() }
            }
            .onChange(of: phase) { _, next in
                if next != .active { tuck.clear() }
                if next == .background {
                    flow.draft = nil
                    pending = nil
                }
            }
    }

    @ViewBuilder private var tuckConfirmation: some View {
        if visible, phase == .active, let event = tuck.event, let shelf = event.access.shelf, let photos = shelf.photos,
           let envelope = shelf.envelopes?.first(where: { $0.id == event.tuck.envelopeID }),
           MemoryEnvelopeTuck(envelopeID: envelope.id, photoIDs: event.tuck.photoIDs, gallery: photos) != nil {
            MemoryTuckToast(event: event, envelope: envelope, photos: photos.filter { $0.envelopeID == envelope.id }) {
                tuck.clear(event.id)
            }
            .id(event.id)
            .padding(.horizontal, 18)
            .padding(.bottom, 13)
        }
    }

    private func openSharedPhoto() {
        defer { pending = nil }
        guard phase == .active, visible, let pending, store.overview?.user.id == pending.session.ownerID,
              store.memories?.accessID(in: pending.session.relationshipID) == pending.session.accessID,
              store.memories?.photos?.contains(where: { $0.id == pending.photoID && $0.sourcePlanID == pending.planID }) == true else {
            return
        }
        onOpen(pending.session.relationshipID, pending.photoID)
        if let envelopeID = pending.envelopeID {
            tuck.show(photoIDs: [pending.photoID], in: envelopeID,
                      access: .init(store: store, relationshipID: pending.session.relationshipID, id: pending.session.accessID))
        }
    }
}

private struct MemoryDraftRoute: Identifiable {
    let id = UUID()
    let session: MemoryPhotoHandoff.Session
    let planID: UUID?
    let envelopeID: UUID?
    let initialTitle: String
}

private struct MemoryPhotoComposer: View {
    let store: LockedInStore
    let flow: MemoryPhotoFlow
    let route: MemoryDraftRoute
    let onSaved: (UUID, MemoryPhotoHandoff.Session) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var nameFocused: Bool
    @State private var title: String
    @State private var handoff: MemoryPhotoHandoff
    @State private var choosingPhoto = false
    @State private var picked: PhotosPickerItem?
    @State private var selection: Selection?
    @State private var issue: LockedInError?
    @State private var preparing = false
    @State private var sending = false
    @State private var retryUploadID: UUID?
    @State private var savedElsewhereID: UUID?

    private struct Selection {
        let item: PhotosPickerItem
        let photo: PreparedMemoryPhoto
        let preview: UIImage
    }

    private enum AccessCheck: Equatable {
        case checking, unavailable, ready(MemoryPhotoHandoff.Session)
    }

    private struct PickedPhotoKey: Equatable {
        let item: PhotosPickerItem?
        let session: MemoryPhotoHandoff.Session?
    }

    init(store: LockedInStore, flow: MemoryPhotoFlow, route: MemoryDraftRoute,
         onSaved: @escaping (UUID, MemoryPhotoHandoff.Session) -> Void) {
        self.store = store
        self.flow = flow
        self.route = route
        self.onSaved = onSaved
        _title = State(initialValue: route.initialTitle)
        _handoff = State(initialValue: .init(session: route.session))
    }

    private var relationshipID: UUID { route.session.relationshipID }
    private var envelopeID: UUID? { route.envelopeID }
    private var plan: TogetherPlan? { store.plans?.first { $0.id == route.planID && $0.status == .done } }

    private var accessCheck: AccessCheck {
        guard phase == .active, flow.visible else { return .checking }
        guard flow.draft?.id == route.id, store.overview?.user.id == route.session.ownerID,
              store.overview?.relationship?.id == relationshipID,
              let shelf = store.memories, let accessID = shelf.accessID(in: relationshipID) else { return .unavailable }
        guard shelf.photos != nil else { return shelf.galleryIssue == nil ? .checking : .unavailable }
        if route.planID != nil, plan == nil { return .unavailable }
        if let envelopeID, shelf.envelopes?.contains(where: { $0.id == envelopeID }) != true { return .unavailable }
        return .ready(.init(ownerID: route.session.ownerID, relationshipID: relationshipID, accessID: accessID))
    }

    private var session: MemoryPhotoHandoff.Session? {
        guard case .ready(let checked) = accessCheck, handoff.session == checked else { return nil }
        return checked
    }

    private var pickedKey: PickedPhotoKey { .init(item: picked, session: session) }
    private var idleGalleryLoadID: UUID? {
        guard phase == .active, flow.visible, flow.draft?.id == route.id, let shelf = store.memories,
              shelf.photos == nil, shelf.galleryIssue == nil, !shelf.isLoading else { return nil }
        return shelf.accessID(in: relationshipID)
    }
    private var currentSelection: Selection? { selection?.item == picked ? selection : nil }
    private var fieldsLocked: Bool { sending || retryUploadID != nil || savedElsewhereID != nil }
    private var canSubmit: Bool {
        guard let session else { return false }
        return currentSelection != nil && !preparing && !sending && savedElsewhereID == nil &&
            TogetherMemory.normalizedTitle(title) != nil &&
            store.canSavePhoto(from: plan, in: relationshipID, accessID: session.accessID)
    }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if session != nil {
                    if let plan, plan.calendarDate != nil {
                        Text("Plan date · \(plan.calendarCopy)").foregroundStyle(LockedInTheme.muted)
                    }
                    if let envelopeID, let envelope = store.memories?.envelopes?.first(where: { $0.id == envelopeID }) {
                        Text("Saving into \(envelope.title)").foregroundStyle(LockedInTheme.muted)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name this memory").font(.headline).accessibilityHidden(true)
                        TextField("Name this memory", text: $title, prompt: Text("Saturday at four"))
                            .accessibilityLabel("Name this memory")
                            .textInputAutocapitalization(.sentences)
                            .submitLabel(.done)
                            .focused($nameFocused)
                            .onSubmit { nameFocused = false }
                            .padding(12)
                            .frame(minHeight: 48)
                            .background(LockedInTheme.paper, in: .rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LockedInTheme.rule).allowsHitTesting(false))
                            .disabled(fieldsLocked)
                        if MessageText.trimmed(title).utf16.count > TogetherMemory.titleLimit {
                            Text("Use up to \(TogetherMemory.titleLimit) characters.")
                                .font(.footnote).foregroundStyle(LockedInTheme.accent)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        let pickerTitle = currentSelection == nil ? "Choose a photo" : "Choose a different photo"
                        Text("Photo").font(.headline)
                        Button {
                            nameFocused = false
                            choosingPhoto = true
                        } label: {
                            Label(pickerTitle, systemImage: "photo")
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .disabled(fieldsLocked || preparing || choosingPhoto)
                    }
                    if let selection = currentSelection, !preparing {
                        Image(uiImage: selection.preview).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 260)
                            .clipShape(.rect(cornerRadius: 16))
                            .accessibilityLabel("Selected photo preview")
                    }
                    if preparing { ProgressView("Preparing photo…") }
                    Text(store.isSample ? "This photo stays on this device in the sample space."
                         : "Only you and your partner can see this photo after you share it.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    if let savedElsewhereID {
                        Text("This photo was shared, but it’s now in a different location in Memories.").memoryIssue()
                        Button("Open shared photo") {
                            if let session { onSaved(savedElsewhereID, session) }
                        }.buttonStyle(LockedInPrimary())
                    } else if let issue {
                        Text(issue == .connection || issue == .unexpectedResponse
                             ? "Couldn’t confirm the save. Try sharing the same photo again."
                             : issue.copy)
                            .font(.footnote).foregroundStyle(LockedInTheme.accent)
                    }
                    if savedElsewhereID == nil {
                        Button(sending ? "Sharing…" : "Share photo", action: share)
                            .buttonStyle(LockedInPrimary())
                            .disabled(!canSubmit)
                    }
                } else if phase == .active, accessCheck == .checking {
                    ProgressView("Checking your space…")
                } else {
                    Text("This memory isn’t available right now.").foregroundStyle(LockedInTheme.muted)
                }
            }
            .navigationTitle(route.planID == nil ? "Share a photo" : "Save a memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel).disabled(sending)
                }
            }
        }
        // Keep the Photos presentation attached even when the private form is
        // hidden during the system handoff.
        .photosPicker(isPresented: $choosingPhoto, selection: $picked, matching: .images, preferredItemEncoding: .current)
        .interactiveDismissDisabled(fieldsLocked)
        .onChange(of: phase) { _, next in
            switch next {
            case .active: break
            case .inactive:
                if !handoff.deactivate(choosingPhoto: choosingPhoto) { dismiss() }
            case .background:
                handoff.discard()
                dismiss()
            @unknown default:
                handoff.discard()
                dismiss()
            }
        }
        .onChange(of: accessCheck, initial: true) { _, check in
            switch check {
            case .checking: break
            case .unavailable:
                handoff.discard()
                dismiss()
            case .ready(let checked):
                if !handoff.revalidate(checked) { dismiss() }
            }
        }
        .onChange(of: idleGalleryLoadID, initial: true) { _, scope in
            guard let scope else { return }
            // A destination may already be loading. If that view's load is
            // canceled, observing idle lets this stable presenter retry it.
            Task {
                guard idleGalleryLoadID == scope else { return }
                await store.memories?.load(in: relationshipID)
            }
        }
        .task(id: pickedKey) { await prepare(pickedKey) }
    }

    private func prepare(_ key: PickedPhotoKey) async {
        guard let item = key.item, key.session != nil, pickedKey == key, currentSelection == nil else {
            if pickedKey == key { preparing = false }
            return
        }
        preparing = true
        selection = nil
        issue = nil
        defer { if pickedKey == key { preparing = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw LockedInError.invalidMemoryPhoto }
            try Task.checkCancellation()
            let photo = try await Task.detached(priority: .userInitiated) { try PreparedMemoryPhoto(data: data) }.value
            guard !Task.isCancelled, pickedKey == key else { return }
            guard let preview = UIImage(data: photo.jpeg) else { throw LockedInError.invalidMemoryPhoto }
            selection = .init(item: item, photo: photo, preview: preview)
        } catch {
            if !Task.isCancelled, pickedKey == key { issue = .invalidMemoryPhoto }
        }
    }

    private func share() {
        guard canSubmit, let session, let selection = currentSelection,
              let title = TogetherMemory.normalizedTitle(title) else { return }
        let uploadID = retryUploadID ?? UUID()
        nameFocused = false
        sending = true
        issue = nil
        Task {
            defer { sending = false }
            do {
                let id: UUID
                if let planID = route.planID {
                    id = try await store.savePlanMemory(selection.photo, planID: planID, title: title, uploadID: uploadID,
                                                        in: relationshipID, accessID: session.accessID)
                } else {
                    id = try await store.saveMemory(selection.photo, title: title, envelopeID: envelopeID, uploadID: uploadID,
                                                    in: relationshipID, accessID: session.accessID)
                }
                if self.session == session { onSaved(id, session) }
            } catch {
                if self.session == session {
                    let failure = (error as? LockedInError) ?? .unexpectedResponse
                    issue = failure
                    // A lost response may already have saved the photo. Keep
                    // the ID, name and image together until the retry is confirmed.
                    if failure == .connection || failure == .unexpectedResponse { retryUploadID = uploadID }
                    if failure == .memoryChanged, route.planID == nil,
                        store.memories?.photos?.contains(where: {
                            $0.id == uploadID && $0.yours && $0.title == title && $0.envelopeID != envelopeID
                        }) == true {
                        savedElsewhereID = uploadID
                    }
                }
            }
        }
    }

    private func cancel() {
        let authorized = session
        handoff.discard()
        dismiss()
        if retryUploadID != nil, let authorized {
            Task { await store.memories?.recheckUnconfirmedSave(in: relationshipID, accessID: authorized.accessID) }
        }
    }
}

private extension LockedInStore {
    func canSavePhoto(from plan: TogetherPlan?, in relationshipID: UUID, accessID: UUID) -> Bool {
        if let plan { return canSavePlanMemory(plan.id, in: relationshipID, accessID: accessID) }
        return canSaveMemory(in: relationshipID, accessID: accessID)
    }
}

struct MemoryPhotoGrid: View {
    let shelf: TogetherMemoriesStore
    let relationshipID: UUID
    let accessID: UUID
    let photos: [TogetherMemory]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 12)], alignment: .leading, spacing: 16) {
            ForEach(photos) { photo in
                NavigationLink(value: TogetherRoute.memory(relationshipID: relationshipID, photoID: photo.id)) {
                    VStack(alignment: .leading, spacing: 7) {
                        MemoryPicture(shelf: shelf, relationshipID: relationshipID, accessID: accessID,
                                      photoID: photo.id, size: .thumbnail)
                            .id(accessID)
                        Text(verbatim: photo.title).font(.subheadline.weight(.semibold))
                        Text(photo.pins.isEmpty ? "Shared photo" : "\(photo.pins.count) pinned \(photo.pins.count == 1 ? "detail" : "details")")
                            .font(.caption).foregroundStyle(LockedInTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(LockedInTheme.paper, in: .rect(cornerRadius: 15))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(photo.title)
            }
        }
    }
}

struct MemoryPicture: View {
    let shelf: TogetherMemoriesStore
    let relationshipID: UUID
    let accessID: UUID
    let photoID: UUID
    let size: MemoryPhotoSize
    var paperPrint = false

    @State private var image: UIImage?
    @State private var failed = false
    @State private var reload = 0

    var body: some View {
        Group {
            if size == .thumbnail {
                Rectangle().fill(paperPrint ? Color(red: 0.86, green: 0.81, blue: 0.74) : LockedInTheme.blush)
                    .aspectRatio(1.25, contentMode: .fit)
                    .overlay {
                        if let image {
                            GeometryReader { frame in
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: frame.size.width, height: frame.size.height).clipped()
                            }
                        } else if failed || paperPrint {
                            Image(systemName: "photo").foregroundStyle(LockedInTheme.muted)
                        } else {
                            ProgressView()
                        }
                    }
                    .clipShape(.rect(cornerRadius: paperPrint ? 0 : 10))
                    .accessibilityHidden(true)
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 16))
                    .accessibilityLabel("Shared photo")
            } else if failed {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Couldn’t open this photo.").foregroundStyle(LockedInTheme.muted)
                    Button("Retry photo") { reload += 1 }.frame(minHeight: 44, alignment: .leading)
                }
                .lockedInCard()
            } else {
                ProgressView("Opening photo…").lockedInCard()
            }
        }
        .task(id: reload) {
            failed = false
            do {
                let bytes = try await shelf.readPhoto(photoID, size: size, in: relationshipID, accessID: accessID)
                guard !Task.isCancelled, shelf.accessID(in: relationshipID) == accessID else { return }
                guard let picture = UIImage(data: bytes) else { throw LockedInError.unexpectedResponse }
                image = picture
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

struct MemoryLoadState: View {
    let store: LockedInStore
    let relationshipID: UUID
    let fallback: String

    var body: some View {
        if store.isBusy || store.memories?.isLoading == true {
            ProgressView("Opening memories…")
        } else {
            Text(store.memories?.galleryIssue?.memoryCopy ?? fallback).foregroundStyle(LockedInTheme.muted)
            Button("Refresh memories") { Task { await refreshMemories(store, in: relationshipID) } }
                .frame(minHeight: 44, alignment: .leading)
        }
    }
}

@MainActor func refreshMemories(_ store: LockedInStore, in relationshipID: UUID) async {
    if store.memories?.accessID(in: relationshipID) == nil { await store.refresh() }
    await store.memories?.load(in: relationshipID)
}

extension LockedInError {
    var memoryCopy: String {
        switch self {
        case .spaceUnavailable: "Memories aren’t available in this space right now."
        case .unexpectedResponse: "Couldn’t confirm the change. Try again or refresh Memories."
        default: copy
        }
    }
}

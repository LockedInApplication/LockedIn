import LockedInKit
import PhotosUI
import SwiftUI
import UIKit

struct MemoriesView: View {
    let store: LockedInStore
    let relationshipID: UUID

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        WorkspacePage {
            Text("Memories")
                .font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text(store.isSample ? "Sample photos · Changes stay on this device." : "A private place for the photos you’ve shared.")
                .foregroundStyle(LockedInTheme.muted)
            if let shelf = store.memories, let accessID, let photos = shelf.photos {
                if photos.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("No photos yet.").font(.system(.title2, design: .serif))
                        Text("Save a photo from a completed plan to keep a memory here.")
                            .foregroundStyle(LockedInTheme.muted)
                    }
                    .lockedInCard()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 12)], alignment: .leading, spacing: 16) {
                        ForEach(photos) { photo in
                            NavigationLink(value: TogetherRoute.memory(relationshipID: relationshipID, photoID: photo.id)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    MemoryPicture(shelf: shelf, relationshipID: relationshipID, accessID: accessID,
                                                  photoID: photo.id, size: .thumbnail)
                                        .id(accessID)
                                    Text(verbatim: photo.title)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(8)
                                .background(LockedInTheme.paper, in: .rect(cornerRadius: 15))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(photo.title)
                        }
                    }
                }
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "Couldn’t open your memories.")
                    .lockedInCard()
            }
            if !store.isSample {
                Link(destination: LockedInSite.page("/journey?view=memories")) {
                    Label("Envelopes and stories on the web", systemImage: "arrow.up.right")
                        .font(.subheadline).frame(minHeight: 44, alignment: .leading)
                }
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

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        WorkspacePage {
            if let shelf = store.memories, let accessID, let photo = shelf.photos?.first(where: { $0.id == photoID }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(photo.sourcePlanID == nil ? "SHARED PHOTO" : "MEMORY FROM PLANS")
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
                MemoryPicture(shelf: shelf, relationshipID: relationshipID, accessID: accessID, photoID: photo.id, size: .full)
                    .id(accessID)
                if store.isSample {
                    Text("Only in this sample space.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                } else {
                    Text(photo.yours ? "Shared by you." : "Shared by your partner.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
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
    }
}

struct PlanMemorySection: View {
    let store: LockedInStore
    let relationshipID: UUID
    let plan: TogetherPlan
    let onOpen: (UUID) -> Void
    @State private var draft: MemoryDraftRoute?
    @State private var pending: SharedDestination?

    private struct SharedDestination {
        let photoID: UUID
        let accessID: UUID
    }

    private var accessID: UUID? { store.memories?.accessID(in: relationshipID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let shelf = store.memories, let photos = shelf.photos, let accessID {
                if let photo = photos.first(where: { $0.sourcePlanID == plan.id }) {
                    NavigationLink(value: TogetherRoute.memory(relationshipID: relationshipID, photoID: photo.id)) {
                        Label("Open memory", systemImage: "photo")
                    }
                    .buttonStyle(LockedInPrimary())
                } else {
                    Text("Keep a photo from this plan in your shared Memories.")
                        .font(.subheadline).foregroundStyle(LockedInTheme.muted)
                    Button {
                        draft = .init(accessID: accessID)
                    } label: {
                        Label("Save a memory", systemImage: "photo")
                    }
                    .buttonStyle(LockedInPrimary())
                    .disabled(!store.canSavePlanMemory(plan.id, in: relationshipID, accessID: accessID))
                }
            } else {
                MemoryLoadState(store: store, relationshipID: relationshipID, fallback: "Couldn’t check for a memory.")
            }
        }
        .lockedInCard()
        .task(id: accessID) { await store.memories?.load(in: relationshipID) }
        .onChange(of: accessID) { _, _ in
            draft = nil
            pending = nil
        }
        .sheet(item: $draft, onDismiss: openSharedPhoto) { route in
            PlanMemoryComposer(store: store, relationshipID: relationshipID, plan: plan, accessID: route.accessID) { id in
                pending = .init(photoID: id, accessID: route.accessID)
                draft = nil
            }
        }
    }

    private func openSharedPhoto() {
        defer { pending = nil }
        guard let pending, accessID == pending.accessID,
              store.memories?.photos?.contains(where: { $0.id == pending.photoID && $0.sourcePlanID == plan.id }) == true else {
            return
        }
        onOpen(pending.photoID)
    }
}

private struct MemoryDraftRoute: Identifiable {
    let id = UUID()
    let accessID: UUID
}

private struct PlanMemoryComposer: View {
    let store: LockedInStore
    let relationshipID: UUID
    let plan: TogetherPlan
    let accessID: UUID
    let onSaved: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var picked: PhotosPickerItem?
    @State private var selection: Selection?
    @State private var issue: LockedInError?
    @State private var preparing = false
    @State private var sending = false

    private struct Selection {
        let uploadID = UUID()
        let item: PhotosPickerItem
        let photo: PreparedMemoryPhoto
        let preview: UIImage
    }

    private var hasAccess: Bool { phase == .active && store.memories?.accessID(in: relationshipID) == accessID }
    private var currentSelection: Selection? { selection?.item == picked ? selection : nil }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if hasAccess {
                    Text(verbatim: TogetherMemory.title(forPlan: plan.title))
                        .font(.system(.largeTitle, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    if plan.calendarDate != nil {
                        Text(plan.calendarCopy).foregroundStyle(LockedInTheme.muted)
                    }
                    Text(store.isSample ? "This photo stays on this device in the sample space."
                         : "Only you and your partner can see this photo after you share it.")
                        .foregroundStyle(LockedInTheme.muted)
                    if let selection = currentSelection, !preparing {
                        Image(uiImage: selection.preview).resizable().scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(.rect(cornerRadius: 16))
                            .accessibilityLabel("Selected photo preview")
                    }
                    PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .current) {
                        Label(currentSelection == nil ? "Choose a photo" : "Choose a different photo", systemImage: "photo")
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .disabled(sending)
                    if preparing { ProgressView("Preparing photo…") }
                    if let issue {
                        Text(issue == .connection || issue == .unexpectedResponse
                             ? "Couldn’t confirm the save. Try sharing the same photo again."
                             : issue.copy)
                            .font(.footnote).foregroundStyle(LockedInTheme.accent)
                    }
                    Button(sending ? "Sharing…" : "Share photo", action: share)
                        .buttonStyle(LockedInPrimary())
                        .disabled(currentSelection == nil || preparing || sending ||
                                  !store.canSavePlanMemory(plan.id, in: relationshipID, accessID: accessID))
                } else {
                    Text("This memory isn’t available right now.").foregroundStyle(LockedInTheme.muted)
                }
            }
            .navigationTitle("Save a memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(sending)
                }
            }
        }
        .interactiveDismissDisabled(sending)
        .task(id: picked) { await prepare(picked) }
    }

    private func prepare(_ item: PhotosPickerItem?) async {
        guard let item, hasAccess else { return }
        preparing = true
        selection = nil
        issue = nil
        defer { if picked == item { preparing = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw LockedInError.invalidMemoryPhoto }
            try Task.checkCancellation()
            let photo = try await Task.detached(priority: .userInitiated) { try PreparedMemoryPhoto(data: data) }.value
            guard !Task.isCancelled, picked == item, hasAccess else { return }
            guard let preview = UIImage(data: photo.jpeg) else { throw LockedInError.invalidMemoryPhoto }
            selection = .init(item: item, photo: photo, preview: preview)
        } catch {
            if !Task.isCancelled, picked == item, hasAccess { issue = .invalidMemoryPhoto }
        }
    }

    private func share() {
        guard hasAccess, let selection = currentSelection, !sending, !preparing else { return }
        sending = true
        issue = nil
        Task {
            defer { sending = false }
            do {
                let id = try await store.savePlanMemory(selection.photo, planID: plan.id, uploadID: selection.uploadID,
                                                        in: relationshipID, accessID: accessID)
                if hasAccess { onSaved(id) }
            } catch {
                if hasAccess { issue = (error as? LockedInError) ?? .unexpectedResponse }
            }
        }
    }
}

private struct MemoryPicture: View {
    let shelf: TogetherMemoriesStore
    let relationshipID: UUID
    let accessID: UUID
    let photoID: UUID
    let size: MemoryPhotoSize

    @State private var image: UIImage?
    @State private var failed = false
    @State private var reload = 0

    var body: some View {
        Group {
            if size == .thumbnail {
                Rectangle().fill(LockedInTheme.blush)
                    .aspectRatio(1.25, contentMode: .fit)
                    .overlay {
                        if let image {
                            GeometryReader { frame in
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: frame.size.width, height: frame.size.height).clipped()
                            }
                        } else if failed {
                            Image(systemName: "photo").foregroundStyle(LockedInTheme.muted)
                        } else {
                            ProgressView()
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10))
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

private struct MemoryLoadState: View {
    let store: LockedInStore
    let relationshipID: UUID
    let fallback: String

    var body: some View {
        if store.isBusy || store.memories?.isLoading == true {
            ProgressView("Opening memories…")
        } else {
            Text(store.memories?.galleryIssue?.copy ?? fallback).foregroundStyle(LockedInTheme.muted)
            Button("Refresh memories") { Task { await refreshMemories(store, in: relationshipID) } }
                .frame(minHeight: 44, alignment: .leading)
        }
    }
}

@MainActor private func refreshMemories(_ store: LockedInStore, in relationshipID: UUID) async {
    if store.memories?.accessID(in: relationshipID) == nil { await store.refresh() }
    await store.memories?.load(in: relationshipID)
}

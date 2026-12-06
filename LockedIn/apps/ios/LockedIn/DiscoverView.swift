import LockedInKit
import PhotosUI
import SwiftUI
import UIKit

enum DiscoveryRoute: Hashable {
    case profile, visibility, photos, candidate(UUID)
    case preferences(DiscoveryPreferencePage, DiscoveryProfileAccess.Location? = nil)
}

struct DiscoverView: View {
    let store: DiscoveryProfileStore
    let browse: DiscoveryBrowseStore?
    let sample: Bool
    let active: Bool
    let keepsSystemHandoff: Bool
    @Binding var path: [DiscoveryRoute]
    let onInbox: () -> Void
    let onBackToTogether: () -> Void

    private var seesResults: Bool {
        guard active, browse != nil else { return false }
        switch path.last {
        case nil, .candidate: return true
        default: return false
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            WorkspacePage {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Discover").font(LockedInTheme.title()).accessibilityAddTraits(.isHeader)
                        Text("Meet someone at your pace.").foregroundStyle(LockedInTheme.muted)
                    }
                    Spacer(minLength: 0)
                    if !sample, browse?.access?.canManageMatching == true {
                        NavigationLink(value: DiscoveryRoute.preferences(.matching)) {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                                .background(LockedInTheme.blush, in: .rect(cornerRadius: 14))
                        }
                        .accessibilityLabel("Matching preferences")
                    }
                    if browse?.gate != .unpublished {
                        NavigationLink(value: DiscoveryRoute.profile) {
                            Image(systemName: "person.crop.circle").frame(width: 44, height: 44)
                                .background(LockedInTheme.blush, in: .rect(cornerRadius: 14))
                        }
                        .accessibilityLabel("Open Discovery profile")
                    }
                }
                if sample {
                    Text("Sample · Changes stay on this device.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                if let browse, seesResults {
                    DiscoveryResults(store: browse, sample: sample, onInbox: onInbox, onTogether: onBackToTogether)
                } else if browse == nil && !sample {
                    DiscoveryWebLink("Browse Discover on the web", path: "/discover")
                }
            }
            .refreshable { if seesResults { await browse?.load() } }
            .navigationTitle("Discover")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DiscoveryRoute.self) { route in
                switch route {
                case .profile, .visibility:
                    DiscoveryProfileView(store: store, sample: sample, visible: active && path.last == route,
                                         visibilityOnly: route == .visibility, onBackToTogether: onBackToTogether)
                case .candidate(let id):
                    if let browse {
                        DiscoveryCandidateView(store: browse, id: id, sample: sample, visible: active && path.last == route) {
                            if path.last == route { path.removeLast() }
                        }
                    }
                case .preferences(let page, let location):
                    if let client = store.preferencesClient,
                       (page == .location ? keepsSystemHandoff : active), path.last == route {
                        DiscoveryPreferenceScreen(page: page, client: client, location: location,
                                                  onFailure: store.handlePreferencesFailure) {
                            if path.last == route { path.removeLast() }
                        }
                    }
                case .photos:
                    if keepsSystemHandoff, let client = store.preferencesClient {
                        DiscoveryPhotosView(client: client, active: active, onFailure: store.handlePreferencesFailure)
                    }
                }
            }
        }
        .onChange(of: active) { _, active in
            guard !active else { return }
            store.hidePrivateContent()
            if case .candidate = path.last { path.removeLast() }
            if case .preferences(let page, _) = path.last, page != .location || !keepsSystemHandoff { path.removeLast() }
        }
        .onChange(of: keepsSystemHandoff) { _, keep in
            guard !keep else { return }
            switch path.last {
            case .photos, .preferences(.location, _): path.removeLast()
            default: break
            }
        }
        .onChange(of: path) { before, routes in
            if routes.isEmpty { store.hidePrivateContent() }
            if case .candidate = before.last, before.last != routes.last { browse?.closeCandidate() }
        }
        .onChange(of: seesResults) { _, visible in if !visible { browse?.hidePrivateContent() } }
        .task(id: seesResults) { if seesResults { await browse?.load() } }
        .task(id: seesResults ? browse?.expiresAt : nil) {
            guard seesResults, let browse, let expiry = browse.expiresAt else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow)))
                browse.expire(expiry)
            } catch { /* Privacy cover or a changed location cancels this timer. */ }
        }
    }
}

private struct DiscoveryProfileView: View {
    let store: DiscoveryProfileStore
    let sample: Bool
    let visible: Bool
    let visibilityOnly: Bool
    let onBackToTogether: () -> Void
    @State private var editor: DiscoveryDraftForm?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        WorkspacePage {
            if visible {
                if sample {
                    Label("Sample · Changes stay on this device", systemImage: "sparkles")
                        .font(.footnote.weight(.medium)).foregroundStyle(LockedInTheme.accent)
                }
                if let notice = store.notice {
                    Text(notice).font(.subheadline).foregroundStyle(LockedInTheme.accent)
                }
                if let issue = store.issue {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(issue.copy).foregroundStyle(LockedInTheme.muted)
                        Button("Refresh profile") { Task { await store.load() } }.frame(minHeight: 44).disabled(store.isBusy)
                    }
                    .lockedInCard()
                }
                if let access = store.access, let profile = store.profile {
                    if !visibilityOnly && profile.published == nil && access.canEdit && !profile.suspended && !profile.paused {
                        guidedSetup(access, profile: profile)
                    } else if visibilityOnly {
                        visibility(access, profile: profile)
                        NavigationLink("Open Discovery profile", value: DiscoveryRoute.profile).frame(minHeight: 44)
                    } else {
                        profileDetails(access, profile: profile)
                    }
                } else if store.issue == nil {
                    ProgressView("Opening your Discovery profile…")
                }
                if visibilityOnly {
                    Button("Back to Together", action: onBackToTogether).frame(minHeight: 44)
                }
            }
        }
        .navigationTitle(visibilityOnly ? "Discovery visibility" : "Discovery profile")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .refreshable { await store.load() }
        .task(id: visible) { if visible { await store.load() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && visible && editor == nil && store.confirmation == nil {
                Task { await store.load() }
            }
        }
        .onChange(of: visible) { _, active in
            if !active { editor = nil; store.cancelConfirmation() }
        }
        .sheet(item: $editor) { form in
            DiscoveryDraftSheet(store: store, form: form)
        }
        .sheet(item: Binding(get: { visible ? store.confirmation : nil },
                             set: { if $0 == nil { store.cancelConfirmation() } })) { confirmation in
            DiscoveryConfirmationSheet(store: store, confirmation: confirmation, sample: sample)
                .presentationDetents(confirmation.action == .publish ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func guidedSetup(_ access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) -> some View {
        let total = access.requiresMatchingSetup ? 3 : 2
        let step = profile.draft == nil ? 1 : access.needsMatching ? 2 : total
        let title = step == 1 ? "Create your profile" : access.needsMatching ? "Set private preferences" : "Preview and publish"
        return VStack(alignment: .leading, spacing: 14) {
            Text("Discover setup · Step \(step) of \(total)")
                .font(.footnote.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
            Text(title).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            if profile.draft == nil {
                Text("Your draft stays private.").foregroundStyle(LockedInTheme.muted)
                Button("Create your profile") { openSetupDraft(access, profile: profile) }
                    .buttonStyle(LockedInPrimary()).disabled(store.isBusy)
            } else if access.needsMatching {
                Text("Your birthday and preferences won’t appear on your profile.")
                    .foregroundStyle(LockedInTheme.muted)
                if !sample {
                    NavigationLink("Set private preferences", value: DiscoveryRoute.preferences(.matching))
                        .buttonStyle(LockedInPrimary()).disabled(store.isBusy)
                }
                Button("Edit private draft") { openSetupDraft(access, profile: profile) }
                    .frame(minHeight: 44).disabled(store.isBusy)
            } else {
                Text("Check what eligible people will see before you publish. Your matching preferences stay private.")
                    .foregroundStyle(LockedInTheme.muted)
                if !sample && (access.canManagePhotos || profile.requiresWebPhotoReview) {
                    NavigationLink(value: DiscoveryRoute.photos) {
                        Label("Manage profile photos", systemImage: "photo.on.rectangle")
                    }.frame(minHeight: 44)
                }
                if let draft = profile.draft {
                    DiscoveryProfilePreview(title: "What others will see", fields: draft, access: access)
                }
                if store.needsPhotoReview {
                    Text("Check your photo status. Only approved photos can be published.").foregroundStyle(LockedInTheme.muted)
                } else if access.lockedIn {
                    Text("Your draft stays private while you’re locked in.").foregroundStyle(LockedInTheme.muted)
                } else if profile.draft?.prepared(in: access) == nil {
                    Text("Update your private draft before publishing.").foregroundStyle(LockedInTheme.muted)
                } else {
                    Button("Review and publish") { store.begin(.publish) }
                        .buttonStyle(LockedInPrimary()).disabled(!store.canBegin(.publish))
                }
                Button("Edit private draft") { openSetupDraft(access, profile: profile) }
                    .frame(minHeight: 44).disabled(store.isBusy)
            }
        }
        .lockedInCard()
    }

    private func openSetupDraft(_ access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) {
        store.clearIssue()
        editor = DiscoveryDraftForm(profile: profile, access: access)
    }

    private func visibility(_ access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Discovery visibility").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(visibilityStatus(access, profile: profile))
                .font(.subheadline.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 6)
                .foregroundStyle(LockedInTheme.accent).background(LockedInTheme.blush, in: .capsule)
            if profile.suspended || (!access.canEdit && !access.canDiscover) {
                Text("Discovery isn’t available for this account right now.").foregroundStyle(LockedInTheme.muted)
            } else if access.lockedIn {
                Text("You can’t resume Discovery while you’re locked in. Leaving Together doesn’t resume a paused profile.")
                    .foregroundStyle(LockedInTheme.muted)
            } else if profile.published == nil {
                Text("Your private draft won’t appear in Discover. Publish it when you’re ready.")
                    .foregroundStyle(LockedInTheme.muted)
            } else if !access.canDiscover {
                Text("Discovery isn’t available for this account right now.").foregroundStyle(LockedInTheme.muted)
            } else if profile.paused {
                Text("People won’t find you in Discover. Existing connections may still see your published profile.")
                    .foregroundStyle(LockedInTheme.muted)
            } else if access.needsMatching || access.needsLocation {
                Text("Your profile is published. Finish Discovery setup to appear in people’s results.")
                    .foregroundStyle(LockedInTheme.muted)
            } else {
                Text("Eligible people can find your published profile. Pausing won’t close your chats.")
                    .foregroundStyle(LockedInTheme.muted)
            }
            if profile.published != nil {
                let action: DiscoveryProfileAction = profile.paused ? .resume : .pause
                Button(profile.paused ? "Resume visibility" : "Pause Discovery") { store.begin(action) }
                    .font(.headline).frame(minHeight: 44)
                    .disabled(!store.canBegin(action))
            }
            if store.isWriting { ProgressView("Saving your change…") }
        }
        .lockedInCard()
    }

    private func visibilityStatus(_ access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) -> String {
        if profile.suspended { return "Unavailable" }
        if profile.published == nil { return "Not published" }
        if access.lockedIn || profile.paused { return "Paused" }
        return "Published"
    }

    @ViewBuilder private func profileDetails(_ access: DiscoveryProfileAccess, profile: OwnDiscoveryProfile) -> some View {
        if let published = profile.published {
            HStack {
                Label(visibilityStatus(access, profile: profile), systemImage: profile.paused || access.lockedIn ? "pause.circle" : "person.crop.circle")
                    .font(LockedInTheme.text(14, relativeTo: .subheadline, strong: true))
                    .foregroundStyle(LockedInTheme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(LockedInTheme.blush, in: .capsule)
                Spacer(minLength: 0)
            }
            if access.canEdit && !profile.suspended {
                Button { openSetupDraft(access, profile: profile) } label: {
                    Label("Edit profile", systemImage: "pencil")
                }.buttonStyle(LockedInPrimary()).disabled(store.isBusy)
            }
            DiscoveryProfilePreview(title: "Published profile", fields: published, access: access,
                                    publishedPhotoClient: visible && !sample ? store.preferencesClient : nil)
        }
        if access.canEdit && !profile.suspended && (profile.published == nil || profile.hasUnpublishedChanges) {
            if let draft = profile.draft, profile.hasUnpublishedChanges {
                DiscoveryProfilePreview(title: "Private draft", fields: draft, access: access)
            }
            VStack(alignment: .leading, spacing: 8) {
                if profile.draft == nil && profile.published == nil {
                    Text("A first impression, at your pace.").font(.system(.title2, design: .serif))
                    Text("Start with a name and make it yours. You can save a draft without sharing it.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if profile.published == nil {
                    Button(profile.draft == nil ? "Set up your profile" : "Edit private draft") {
                        openSetupDraft(access, profile: profile)
                    }
                    .font(.headline).frame(minHeight: 44)
                    .disabled(store.isBusy)
                }
                if profile.hasUnpublishedChanges {
                    if store.needsPhotoReview {
                        Text("Check your photo status. Only approved photos can be published.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    } else if access.lockedIn && !profile.paused {
                        Text("You can save a private draft now and publish it when you’re no longer locked in.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    } else if profile.draft?.prepared(in: access) == nil {
                        Text("Review and save the draft with your current Discovery settings before publishing.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    } else {
                        Button("Review and publish") { store.begin(.publish) }
                            .buttonStyle(LockedInPrimary()).disabled(!store.canBegin(.publish))
                    }
                }
            }
            .lockedInCard()
        }
        if !sample {
            VStack(alignment: .leading, spacing: 8) {
            Text("Profile settings").font(LockedInTheme.title(23, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            if access.canManagePhotos || profile.published?.photoIds?.isEmpty == false ||
                profile.draft?.photoIds?.isEmpty == false || store.issue == .discoveryPhotosNeedReview {
                NavigationLink(value: DiscoveryRoute.photos) {
                    Label("Manage profile photos", systemImage: "photo.on.rectangle")
                }.frame(minHeight: 44)
            }
            if access.canManageMatching {
                NavigationLink(value: DiscoveryRoute.preferences(.matching)) {
                    Label("Matching preferences", systemImage: "slider.horizontal.3")
                }.frame(minHeight: 44)
            }
            if access.needsLocation {
                NavigationLink("Confirm your location", value: DiscoveryRoute.preferences(.location, access.location)).frame(minHeight: 44)
            }
            }.lockedInCard(surface: LockedInTheme.blush)
        }
        visibility(access, profile: profile)
    }
}

private struct DiscoveryPhotosView: View {
    let client: DiscoveryPreferencesClient
    let active: Bool
    let onFailure: (any Error) async -> Void
    @State private var gallery: DiscoveryOwnPhotos?
    @State private var profile: OwnDiscoveryProfile?
    @State private var access: DiscoveryProfileAccess?
    @State private var picked: PhotosPickerItem?
    @State private var choosingPhoto = false
    @State private var prepared: PreparedMemoryPhoto?
    @State private var replacement: UUID?
    @State private var requestID = UUID()
    @State private var deleteID: UUID?
    @State private var action: Task<Void, Never>?
    @State private var issue: String?
    @State private var notice: String?
    @State private var mediaVersion = UUID()

    private var canUpload: Bool { access?.canManagePhotos == true && profile?.suspended == false && profile?.draft != nil }

    var body: some View {
        WorkspacePage {
            VStack(alignment: .leading, spacing: 16) {
                Text("Profile photos").font(.system(.title2, design: .serif))
                Text("Optional · up to 3. If you don’t publish a photo, people see your avatar.")
                    .foregroundStyle(LockedInTheme.muted)
                if let gallery, let profile {
                    if canUpload {
                        uploadControls(gallery)
                    } else if profile.draft == nil {
                        Text("Save a private profile draft before adding photos.")
                    } else {
                        Text("New uploads are unavailable right now.")
                    }
                    ForEach(gallery.items) { photo in
                        row(photo, gallery: gallery, profile: profile)
                    }
                    if !gallery.items.isEmpty {
                        Text("Replacing or removing a photo from your draft doesn’t change what people see until you publish. Delete now removes it immediately.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    }
                } else if issue == nil { ProgressView("Loading profile photos…") }
                if let notice { Text(notice).foregroundStyle(LockedInTheme.muted) }
                if let issue { Text(issue).foregroundStyle(LockedInTheme.accent) }
                Button("Refresh photo status") { run { try await load() } }
                    .frame(minHeight: 44)
            }
            .disabled(action != nil)
            .lockedInCard()
        }
        .navigationTitle("Discovery photos").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .photosPicker(isPresented: $choosingPhoto, selection: $picked, matching: .images, preferredItemEncoding: .current)
        .task(id: active) {
            guard active, gallery == nil else { return }
            do { try await load() } catch { await display(error) }
        }
        .task(id: active ? picked : nil) {
            guard active else { return }
            prepared = nil
            guard let picked else { return }
            do {
                guard let bytes = try await picked.loadTransferable(type: Data.self) else { throw LockedInError.invalidMemoryPhoto }
                let photo = try await Task.detached(priority: .userInitiated) { try PreparedMemoryPhoto(data: bytes) }.value
                try Task.checkCancellation()
                prepared = photo
                requestID = UUID()
                issue = nil
            } catch {
                if !Task.isCancelled { issue = "Choose a still photo at least 80 pixels wide and tall." }
            }
        }
        .onDisappear { action?.cancel(); picked = nil; prepared = nil }
        .confirmationDialog("Delete this photo now?", isPresented: Binding(
            get: { deleteID != nil }, set: { if !$0 { deleteID = nil } }
        ), titleVisibility: .visible, presenting: deleteID) { id in
            Button("Delete photo", role: .destructive) {
                guard let revision = profile?.revision else { return }
                let request = UUID()
                run {
                    _ = try await client.deletePhoto(id, revision: revision, requestID: request)
                    try await load()
                    notice = "Photo deleted."
                }
            }
        } message: { _ in
            Text("This removes the photo from your draft and Discover immediately. Restricted evidence may be retained if it was reported.")
        }
    }

    private func uploadControls(_ gallery: DiscoveryOwnPhotos) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cloudinary screens uploaded photos before they can be published.")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            if !gallery.draftIds.isEmpty {
                Picker("Photo slot", selection: $replacement) {
                    Text("Add a new photo").tag(nil as UUID?)
                    ForEach(Array(gallery.draftIds.enumerated()), id: \.element) { index, id in
                        Text("Replace photo \(index + 1)").tag(Optional(id))
                    }
                }
                .onChange(of: replacement) { picked = nil; prepared = nil }
            }
            Button { choosingPhoto = true } label: {
                Label(replacement == nil ? "Choose photo" : "Choose replacement", systemImage: "photo.badge.plus")
                    .frame(minHeight: 44)
            }
            .disabled(gallery.draftIds.count >= 3 && replacement == nil)
            if let prepared, let image = UIImage(data: prepared.jpeg) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                    .accessibilityLabel("Selected photo, not uploaded")
                Button(replacement == nil ? "Upload photo" : "Upload replacement") {
                    guard let revision = profile?.revision else { return }
                    let replacing = replacement
                    let request = requestID
                    run {
                        _ = try await client.uploadPhoto(prepared, requestID: request, revision: revision, replacing: replacing)
                        try Task.checkCancellation()
                        picked = nil; self.prepared = nil; replacement = nil
                        try await load()
                        notice = "Photo saved privately. Check its review status before publishing."
                    }
                }.buttonStyle(LockedInPrimary())
                Button("Clear selection") { picked = nil; self.prepared = nil }
            }
        }
    }

    private func row(_ photo: DiscoveryOwnPhotos.Photo, gallery: DiscoveryOwnPhotos, profile: OwnDiscoveryProfile) -> some View {
        let index = gallery.draftIds.firstIndex(of: photo.id)
        let published = gallery.publishedIds.contains(photo.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text(index.map { $0 == 0 ? "Main photo" : "Photo \($0 + 1)" } ?? (published ? "Only in your published profile" : "Saved photo")).font(.headline)
            if photo.src != nil && photo.state != "REJECTED" {
                DiscoveryOwnPhotoThumbnail(client: client, id: photo.id).id(mediaVersion)
            }
            Text(published && photo.state == "APPROVED" ? (profile.paused ? "Published · Discovery paused" : "Published on your profile") : photo.reason)
                .foregroundStyle(LockedInTheme.muted)
            if let index, access?.canEdit == true {
                if canUpload {
                    HStack {
                        Button("Move earlier") { move(index, to: index - 1, gallery: gallery, profile: profile) }.disabled(index == 0)
                        Button("Move later") { move(index, to: index + 1, gallery: gallery, profile: profile) }.disabled(index == gallery.draftIds.count - 1)
                    }.frame(minHeight: 44)
                }
                Button("Remove from draft") { order(gallery.draftIds.filter { $0 != photo.id }, profile: profile) }.frame(minHeight: 44)
            }
            if photo.canAppeal || (canUpload && photo.state == "CHECK_FAILED") {
                Button(photo.canAppeal ? "Appeal" : "Retry check") {
                    run {
                        try await client.requestPhotoReview(photo, appeal: photo.canAppeal, requestID: UUID())
                        try await load()
                    }
                }.frame(minHeight: 44)
            }
            Button("Delete now", role: .destructive) { deleteID = photo.id }.frame(minHeight: 44)
        }
    }

    private func move(_ index: Int, to next: Int, gallery: DiscoveryOwnPhotos, profile: OwnDiscoveryProfile) {
        var ids = gallery.draftIds
        guard ids.indices.contains(next) else { return }
        ids.swapAt(index, next)
        order(ids, profile: profile)
    }

    private func order(_ ids: [UUID], profile: OwnDiscoveryProfile) {
        run {
            _ = try await client.orderPhotos(ids, in: profile)
            try await load()
            notice = "Private photo changes saved. Publish to update Discover."
        }
    }

    private func load() async throws {
        async let photos = client.photos()
        async let snapshot = client.profile()
        async let permissions = client.access()
        let (next, nextProfile, nextAccess) = try await (photos, snapshot, permissions)
        try Task.checkCancellation()
        guard next.draftIds.map({ $0.uuidString.lowercased() }) == (nextProfile.draft?.photoIds ?? []).map({ $0.lowercased() }),
              next.publishedIds.map({ $0.uuidString.lowercased() }) == (nextProfile.published?.photoIds ?? []).map({ $0.lowercased() }) else {
            throw LockedInError.discoveryProfileChanged
        }
        gallery = next; profile = nextProfile; access = nextAccess
        mediaVersion = UUID()
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard action == nil else { return }
        issue = nil; notice = nil
        action = Task {
            defer { action = nil }
            do { try await work() } catch { await display(error) }
        }
    }

    private func display(_ error: any Error) async {
        guard !Task.isCancelled else { return }
        issue = (error as? LockedInError)?.copy ?? "Couldn’t update your photos. Refresh photo status and try again."
        await onFailure(error)
    }
}

private struct DiscoveryPublishedGallery: View {
    let client: DiscoveryPreferencesClient
    let ids: [UUID]
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 4) {
            if ids.count == 1, let id = ids.first {
                photo(id)
            } else {
                TabView(selection: $selection) {
                    ForEach(ids.indices, id: \.self) { index in
                        photo(ids[index]).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 320)
                HStack {
                    control("Previous photo", icon: "chevron.left", offset: -1)
                    Spacer()
                    Text("\(selection + 1) of \(ids.count)")
                        .font(LockedInTheme.text(13, relativeTo: .footnote))
                        .accessibilityLabel("Photo \(selection + 1) of \(ids.count)")
                    Spacer()
                    control("Next photo", icon: "chevron.right", offset: 1)
                }
            }
        }
    }

    private func photo(_ id: UUID) -> some View {
        DiscoveryOwnPhotoThumbnail(client: client, id: id, publishedPreview: true)
            .frame(maxWidth: .infinity, minHeight: 280, maxHeight: 320)
            .background(LockedInTheme.blush, in: .rect(cornerRadius: 14))
    }

    private func control(_ label: String, icon: String, offset: Int) -> some View {
        Button { selection += offset } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!ids.indices.contains(selection + offset))
    }
}

private struct DiscoveryOwnPhotoThumbnail: View {
    let client: DiscoveryPreferencesClient
    let id: UUID
    var publishedPreview = false
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: publishedPreview ? 420 : 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel(publishedPreview ? "Your published Discovery photo" : "Your Discovery photo")
            } else if publishedPreview {
                if failed {
                    Button("Retry photo") { attempt += 1 }.frame(minHeight: 44)
                } else {
                    ProgressView("Loading photo…").frame(maxWidth: .infinity, minHeight: 100)
                }
            }
        }
        .task(id: attempt) {
            failed = false
            let bytes = try? await client.photoBytes(id)
            guard !Task.isCancelled else { return }
            image = bytes.flatMap { UIImage(data: $0) }
            failed = image == nil
        }
    }
}

private struct DiscoveryDraftForm: Identifiable {
    let id = UUID()
    let profile: OwnDiscoveryProfile
    let access: DiscoveryProfileAccess

    var fields: DiscoveryProfileFields {
        var fields = profile.draft ?? profile.published ?? .init(areaId: access.allowedAreas.first?.id ?? "")
        if access.worldwide { fields.areaId = "nearby" }
        else if access.label(for: fields.areaId) == nil { fields.areaId = "" }
        return fields
    }
}

private struct DiscoveryDraftSheet: View {
    let store: DiscoveryProfileStore
    let form: DiscoveryDraftForm
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DiscoveryProfileFields
    @State private var interests: String
    @State private var languages: String
    @State private var height: String
    @State private var heightInInches = false
    @State private var validate = false

    init(store: DiscoveryProfileStore, form: DiscoveryDraftForm) {
        self.store = store
        self.form = form
        let fields = form.fields
        _draft = State(initialValue: fields)
        _interests = State(initialValue: fields.interests.joined(separator: ", "))
        _languages = State(initialValue: fields.about?.languages?.joined(separator: ", ") ?? "")
        _height = State(initialValue: fields.about?.heightCm.map(String.init) ?? "")
    }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if form.profile.published == nil {
                    Label(form.access.requiresMatchingSetup ? "Step 1 of 3" : "Step 1 of 2", systemImage: "circle.lefthalf.filled")
                        .font(LockedInTheme.text(13, relativeTo: .footnote, strong: true))
                        .foregroundStyle(LockedInTheme.accent)
                    Text("Create your profile").font(LockedInTheme.title()).accessibilityAddTraits(.isHeader)
                }
                Label("Your draft stays private.", systemImage: "lock").foregroundStyle(LockedInTheme.muted)
                VStack(alignment: .leading, spacing: 14) {
                    labeledField("Public name (required)") {
                        TextField("Public name", text: $draft.publicName).textContentType(.nickname)
                    }
                    labeledField("Short introduction (optional)") {
                        TextField("Short introduction", text: $draft.bio, axis: .vertical).lineLimit(3...6)
                    }
                    if form.access.worldwide {
                        Text("Confirm your location separately in Discover. Other people only see Nearby.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    } else {
                        labeledField("Discovery city (required)") {
                            Picker("Discovery city", selection: $draft.areaId) {
                                Text("Select a supported city").tag("")
                                ForEach(form.access.allowedAreas) { area in Text(area.label).tag(area.id) }
                            }
                        }
                    }
                }
                .textFieldStyle(.roundedBorder).lockedInCard()
                DisclosureGroup("Optional profile details") {
                    VStack(alignment: .leading, spacing: 14) {
                        labeledField("Avatar") {
                            Picker("Avatar", selection: $draft.avatarPreset) {
                                ForEach(DiscoveryProfileFields.Avatar.allCases, id: \.self) { avatar in
                                    Text(avatar.rawValue.capitalized).tag(avatar)
                                }
                            }
                        }
                        labeledField("What are you looking for?") {
                            Picker("What are you looking for?", selection: $draft.intention) {
                                ForEach(DiscoveryProfileFields.Intention.allCases, id: \.self) { option in Text(option.label).tag(option) }
                            }
                        }
                        labeledField("Interests") {
                            TextField("Interests", text: $interests)
                            Text("Up to five, separated by commas; 30 characters each.")
                                .font(.footnote).foregroundStyle(LockedInTheme.muted)
                        }
                        labeledField("Communication pace (optional)") {
                            TextField("Communication pace", text: Binding(get: { draft.pace ?? "" }, set: { draft.pace = $0 }))
                        }
                        extras
                    }
                    .padding(.top, 10)
                    .textFieldStyle(.roundedBorder)
                }
                .lockedInCard()
                if draft.publicName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Enter a public name to continue.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                } else if draft.areaId.isEmpty {
                    Text("Choose a Discovery city to continue.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                if validate && prepared == nil {
                    Text("Add a public name (up to 60 characters) and choose a city. Keep the introduction under 500 characters, other answers under 240, and use up to five different interests of 30 characters each.")
                        .font(.footnote).foregroundStyle(LockedInTheme.accent)
                }
                if let issue = store.issue { Text(issue.copy).font(.footnote).foregroundStyle(LockedInTheme.accent) }
                Button(store.isWriting ? "Saving…" : form.profile.published == nil ? "Save draft and continue" : "Save private draft") {
                    validate = true
                    guard let prepared else { return }
                    Task { if await store.saveDraft(prepared, revision: form.profile.revision) { dismiss() } }
                }
                .buttonStyle(LockedInPrimary()).disabled(store.isBusy)
            }
            .navigationTitle(form.profile.published == nil ? "Create your profile" : "Private draft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.clearIssue(); dismiss() }.disabled(store.isWriting)
                }
            }
        }
        .interactiveDismissDisabled(store.isWriting)
    }

    private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold))
            content()
        }
    }

    private var extras: some View {
        DisclosureGroup("Prompts and about you (optional)") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Only add details you want people to see if you publish.")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
                ForEach(draft.writtenPrompts, id: \.key) { prompt in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(prompt.key.label).font(.subheadline)
                        TextField("Your answer", text: Binding(get: {
                            draft.writtenPrompts.first { $0.key == prompt.key }?.answer ?? ""
                        }, set: { answer in
                            draft.writtenPrompts = draft.writtenPrompts.map { $0.key == prompt.key ? .init(key: $0.key, answer: answer) : $0 }
                        }), axis: .vertical)
                        Button("Remove prompt") { draft.writtenPrompts.removeAll { $0.key == prompt.key } }
                            .frame(minHeight: 44)
                    }
                }
                if draft.writtenPrompts.count < 3 {
                    Menu("Add written prompt") {
                        ForEach(DiscoveryProfileFields.Prompt.Key.allCases.filter { key in
                            !draft.writtenPrompts.contains { $0.key == key }
                        }, id: \.self) { key in
                            Button(key.label) { draft.writtenPrompts.append(.init(key: key, answer: "")) }
                        }
                    }
                    .frame(minHeight: 44)
                }
                labeledField("Height units") {
                    Picker("Height units", selection: $heightInInches) {
                        Text("Centimeters").tag(false)
                        Text("Feet and inches").tag(true)
                    }
                }
                labeledField("Height") {
                    Picker("Height", selection: Binding(get: {
                        guard let cm = Int(height) else { return 0 }
                        return heightInInches ? Int((Double(cm) / 2.54).rounded()) : cm
                    }, set: { value in
                        height = value == 0 ? "" : String(heightInInches
                            ? min(250, max(90, Int((Double(value) * 2.54).rounded()))) : value)
                    })) {
                        Text("Don’t show").tag(0)
                        ForEach(heightInInches ? 35...98 : 90...250, id: \.self) { value in
                            Text(heightInInches ? "\(value / 12)′ \(value % 12)″" : "\(value) cm").tag(value)
                        }
                    }
                }
                labeledField("Languages") {
                    TextField("Languages", text: $languages)
                    Text("Up to five, separated by commas.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                labeledField("Pets") {
                Picker("Pets", selection: Binding(get: { draft.about?.pets }, set: { value in
                    var about = draft.about ?? .init()
                    about.pets = value
                    draft.about = about
                })) {
                    Text("Don’t show").tag(nil as DiscoveryProfileFields.About.Pets?)
                    ForEach(DiscoveryProfileFields.About.Pets.allCases, id: \.self) { pet in Text(pet.label).tag(Optional(pet)) }
                }
                }
                labeledField("Family plans") {
                Picker("Family plans", selection: Binding(get: { draft.about?.familyPlans }, set: { value in
                    var about = draft.about ?? .init()
                    about.familyPlans = value
                    draft.about = about
                })) {
                    Text("Don’t show").tag(nil as DiscoveryProfileFields.About.FamilyPlans?)
                    ForEach(DiscoveryProfileFields.About.FamilyPlans.allCases, id: \.self) { option in Text(option.label).tag(Optional(option)) }
                }
                }
            }
            .padding(.top, 10).textFieldStyle(.roundedBorder)
        }
        .lockedInCard()
    }

    private var prepared: DiscoveryProfileFields? {
        var fields = draft
        fields.interests = list(interests)
        let height = height.trimmingCharacters(in: .whitespacesAndNewlines)
        let languages = list(languages)
        if fields.about != nil || !languages.isEmpty || !height.isEmpty {
            var about = fields.about ?? .init()
            if height.isEmpty { about.heightCm = nil }
            else {
                guard let number = Int(height), (90...250).contains(number) else { return nil }
                about.heightCm = number
            }
            about.languages = languages.isEmpty ? nil : languages
            fields.about = about
        }
        return fields.prepared(in: form.access)
    }

    private func list(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

struct DiscoveryProfilePreview: View {
    let title: String
    let fields: DiscoveryProfileFields
    let access: DiscoveryProfileAccess
    var publishedPhotoClient: DiscoveryPreferencesClient? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                .accessibilityAddTraits(.isHeader)
            Label(fields.publicName, systemImage: avatarSymbol)
                .font(LockedInTheme.title(24, relativeTo: .title2))
            Text(fields.intention.label).foregroundStyle(LockedInTheme.muted)
            if let city = access.label(for: fields.areaId) { Text(city).foregroundStyle(LockedInTheme.muted) }
            if let publishedPhotoClient {
                let ids = (fields.photoIds ?? []).compactMap { UUID(uuidString: $0) }
                if !ids.isEmpty {
                    DiscoveryPublishedGallery(client: publishedPhotoClient, ids: ids).id(ids)
                }
            }
            if !fields.bio.isEmpty { Text(fields.bio) }
            if !fields.interests.isEmpty { Text("Interests: \(fields.interests.joined(separator: ", "))") }
            if let pace = fields.pace, !pace.isEmpty { Text("Communication pace: \(pace)") }
            if let height = fields.about?.heightCm { Text("Height: \(height) cm") }
            if let languages = fields.about?.languages, !languages.isEmpty { Text("Languages: \(languages.joined(separator: ", "))") }
            if let pets = fields.about?.pets { Text(pets.label) }
            if let family = fields.about?.familyPlans { Text(family.label) }
            ForEach(fields.writtenPrompts, id: \.key) { prompt in
                VStack(alignment: .leading, spacing: 4) {
                    Text(prompt.key.label).font(.subheadline.weight(.semibold))
                    Text(prompt.answer)
                }
            }
            if publishedPhotoClient == nil, let count = fields.photoIds?.count, count > 0 {
                Text("\(count) \(count == 1 ? "photo" : "photos")")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
        }
        .lockedInCard()
    }

    private var avatarSymbol: String {
        switch fields.avatarPreset {
        case .leaf: "leaf"
        case .sun: "sun.max"
        case .moon: "moon"
        case .spark: "sparkles"
        case .initials: "person.crop.circle"
        }
    }
}

private struct DiscoveryConfirmationSheet: View {
    let store: DiscoveryProfileStore
    let confirmation: DiscoveryProfileConfirmation
    let sample: Bool
    @State private var adultAttested = false

    var body: some View {
        WorkspacePage {
            Text(title).font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(LockedInTheme.muted)
            if sample { Text("This only changes the sample.").font(.footnote).foregroundStyle(LockedInTheme.muted) }
            if confirmation.action == .publish, let fields = store.profile?.draft, let access = store.access {
                DiscoveryProfilePreview(title: "What you’re publishing", fields: fields, access: access)
                Toggle("I’m 18 or older and choose to share this profile with eligible Discovery participants.", isOn: $adultAttested)
                    .lockedInCard()
                Text("This is not identity or age verification. People keep the profile information you sent with earlier invitations.")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Button(actionLabel) { Task { await store.confirm(confirmation, adultAttested: adultAttested) } }
                .buttonStyle(LockedInPrimary())
                .disabled(store.confirmation != confirmation || store.isBusy || (confirmation.action == .publish && !adultAttested))
            Button("Cancel") { store.cancelConfirmation() }.frame(minHeight: 44)
        }
    }

    private var actionLabel: String {
        switch confirmation.action {
        case .publish: "Publish profile"
        case .pause: "Pause Discovery"
        case .resume: "Resume visibility"
        }
    }
    private var title: String { actionLabel + "?" }
    private var detail: String {
        switch confirmation.action {
        case .publish:
            return store.profile?.paused == true
                ? "This updates your published profile. Discovery stays paused."
                : "This makes your saved draft your published profile. Review it before you share."
        case .pause:
            return "People won’t find you in Discover. Existing conversations stay open, and existing connections may still see your published profile."
        case .resume:
            return "Your published profile can appear to eligible people in Discover. Unpublished edits stay private."
        }
    }
}

struct DiscoveryWebLink: View {
    let title: String
    let path: String

    init(_ title: String, path: String) { self.title = title; self.path = path }

    var body: some View {
        Link(destination: LockedInSite.page(path)) {
            Label(title, systemImage: "arrow.up.right").frame(minHeight: 44)
        }
    }
}

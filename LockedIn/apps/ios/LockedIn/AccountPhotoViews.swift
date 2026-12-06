import LockedInKit
import PhotosUI
import SwiftUI
import UIKit

struct AccountPhotoPortrait: View {
    let name: String
    let image: UIImage?
    let size: CGFloat

    private var initials: String {
        let value = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
        return value.isEmpty ? "?" : String(value).uppercased()
    }

    var body: some View {
        Circle()
            .fill(LockedInTheme.blush)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: size, height: size)
                } else {
                    Text(initials).font(LockedInTheme.text(strong: true)).foregroundStyle(LockedInTheme.accent)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .accessibilityHidden(true)
    }
}

struct PartnerAccountPhoto: View {
    let store: LockedInStore
    let scope: AccountPhotoScope
    let name: String
    let active: Bool
    var size: CGFloat = 44
    var refreshes = false
    @State private var image: UIImage?
    @State private var loadedScope: AccountPhotoScope?

    var body: some View {
        AccountPhotoPortrait(name: name, image: active && loadedScope == scope ? image : nil, size: size)
            .task(id: active && !store.isSample ? scope : nil) {
                image = nil
                loadedScope = nil
                guard active, !store.isSample else { return }
                repeat {
                    let bytes = try? await store.accountPhoto(scope)
                    guard !Task.isCancelled else { return }
                    image = bytes.flatMap { UIImage(data: $0) }
                    loadedScope = scope
                    guard refreshes else { return }
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                } while !Task.isCancelled
            }
            .onDisappear { image = nil; loadedScope = nil }
    }
}

struct AccountPhotoEditor: View {
    let store: LockedInStore
    let account: WorkspaceOverview.Member
    let active: Bool
    @Environment(\.scenePhase) private var phase
    @State private var image: UIImage?
    @State private var selection: PhotosPickerItem?
    @State private var selecting = false
    @State private var prepared: PreparedMemoryPhoto?
    @State private var work: Task<Void, Never>?
    @State private var remove = false
    @State private var discoveryChoices: [UUID] = []
    @State private var showsDiscoveryChoices = false
    @State private var isPreparing = false
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                AccountPhotoPortrait(name: account.name ?? "Your account",
                    image: active ? (prepared.flatMap { UIImage(data: $0.jpeg) } ?? image) : nil, size: 58)
                VStack(alignment: .leading, spacing: 5) {
                    Text(account.name ?? "Your account").font(LockedInTheme.title(25, relativeTo: .title2))
                    Text(store.isSample ? "Sample account" : account.email)
                        .font(LockedInTheme.text(14, relativeTo: .subheadline))
                        .foregroundStyle(LockedInTheme.muted)
                }
            }
            if !store.isSample {
                Text("Your account photo appears in your chats and Together. It doesn’t change your Discovery photos.")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
                if work != nil || isPreparing {
                    ProgressView(isPreparing ? "Preparing photo…" : "Updating account photo…")
                }
                if let prepared {
                    Text("Preview · not saved").font(.footnote).foregroundStyle(LockedInTheme.muted)
                    Button("Save account photo") {
                        run {
                            let bytes = try await store.saveAccountPhoto(prepared)
                            try Task.checkCancellation()
                            image = UIImage(data: bytes)
                            self.prepared = nil
                            selection = nil
                        }
                    }.buttonStyle(LockedInPrimary()).disabled(work != nil)
                    Button("Cancel photo change") { preparedClear() }.frame(minHeight: 44).disabled(work != nil)
                } else {
                    Button(image == nil ? "Add account photo" : "Change account photo", systemImage: "photo") {
                        selecting = true
                    }.frame(minHeight: 44).disabled(work != nil || isPreparing)
                    if let discovery = store.discoveryProfile?.preferencesClient {
                        Button("Use a published Discovery photo", systemImage: "person.crop.rectangle") {
                            run {
                                let gallery = try await discovery.photos()
                                try Task.checkCancellation()
                                discoveryChoices = gallery.publishedIds.filter { id in
                                    gallery.items.contains { $0.id == id && $0.state == "APPROVED" && $0.src != nil }
                                }
                                if discoveryChoices.isEmpty { issue = "You don’t have a published Discovery photo to copy yet." }
                                else { showsDiscoveryChoices = true }
                            }
                        }.frame(minHeight: 44).disabled(work != nil || isPreparing)
                    }
                    if image != nil {
                        Button("Remove account photo", role: .destructive) { remove = true }
                            .frame(minHeight: 44).disabled(work != nil || isPreparing)
                    }
                }
                if let issue { Text(issue).font(.footnote).foregroundStyle(LockedInTheme.accent) }
            }
        }
        .lockedInCard(surface: LockedInTheme.blush)
        .photosPicker(isPresented: $selecting, selection: $selection, matching: .images, preferredItemEncoding: .current)
        .task(id: active) {
            guard active, !store.isSample else { image = nil; return }
            do {
                let bytes = try await store.accountPhoto(.own)
                guard !Task.isCancelled, work == nil else { return }
                image = bytes.flatMap { UIImage(data: $0) }
            } catch let failure as LockedInError where failure == .spaceUnavailable {
                // Older backends do not expose the new endpoint yet.
            } catch {
                if !Task.isCancelled { issue = "Couldn’t load your account photo. Try again later." }
            }
        }
        .task(id: active ? selection : nil) {
            guard active, let selection else { isPreparing = false; return }
            isPreparing = true
            issue = nil
            defer { if !Task.isCancelled { isPreparing = false } }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else { throw LockedInError.invalidMemoryPhoto }
                let photo = try await Task.detached(priority: .userInitiated) { try PreparedMemoryPhoto(data: data) }.value
                try Task.checkCancellation()
                prepared = photo
            } catch {
                if !Task.isCancelled {
                    issue = "Choose a still photo at least 80 pixels wide and tall."
                    self.selection = nil
                }
            }
        }
        .onChange(of: phase) { _, next in
            if next == .background { clearPrivatePhoto() }
        }
        .onDisappear { clearPrivatePhoto() }
        .confirmationDialog("Remove your account photo?", isPresented: $remove, titleVisibility: .visible) {
            Button("Remove photo", role: .destructive) {
                run {
                    try await store.removeAccountPhoto()
                    try Task.checkCancellation()
                    image = nil
                }
            }
        } message: {
            Text("Your initials will appear in its place. Your Discovery photos won’t change.")
        }
        .confirmationDialog("Copy a Discovery photo", isPresented: $showsDiscoveryChoices, titleVisibility: .visible) {
            ForEach(Array(discoveryChoices.enumerated()), id: \.element) { index, id in
                Button(index == 0 ? "Preview first photo" : "Preview photo \(index + 1)") {
                    guard let discovery = store.discoveryProfile?.preferencesClient else { return }
                    run {
                        let bytes = try await discovery.photoBytes(id)
                        let photo = try await Task.detached(priority: .userInitiated) { try PreparedMemoryPhoto(data: bytes) }.value
                        try Task.checkCancellation()
                        prepared = photo
                    }
                }
            }
        } message: {
            Text("You’ll preview it before saving. This won’t change your Discovery profile.")
        }
    }

    private func preparedClear() { prepared = nil; selection = nil }

    private func clearPrivatePhoto() {
        work?.cancel()
        image = nil
        preparedClear()
        remove = false
        discoveryChoices = []
        showsDiscoveryChoices = false
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard active, work == nil else { return }
        issue = nil
        work = Task {
            defer { work = nil }
            do { try await operation() }
            catch { if !Task.isCancelled { issue = "Couldn’t update your account photo. Please try again." } }
        }
    }
}

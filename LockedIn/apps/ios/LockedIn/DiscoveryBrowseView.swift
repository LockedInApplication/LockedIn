import LockedInKit
import SwiftUI
import UIKit

struct DiscoveryResults: View {
    let store: DiscoveryBrowseStore
    let sample: Bool
    let onInbox: () -> Void
    let onTogether: () -> Void

    var body: some View {
        if let gate = store.gate {
            blocked(gate)
        } else if let issue = store.issue {
            VStack(alignment: .leading, spacing: 10) {
                Text("Couldn’t open Discover").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
                Text(issue.copy).foregroundStyle(LockedInTheme.muted)
                Button("Refresh Discover") { Task { await store.load() } }.frame(minHeight: 44)
            }
            .lockedInCard()
        } else if let page = store.page {
            results(page)
        } else {
            ProgressView("Opening Discover…")
        }
    }

    private func results(_ page: DiscoveryCandidatePage) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(store.search == .nearby ? "People nearby" : "People to get to know")
                .font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            if let notice = store.notice {
                Text(sample ? "Contact blocked in the sample." : notice).foregroundStyle(LockedInTheme.accent)
            }
            searchControls
            if page.items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.nextCursor != nil ? "No profiles on this page." : "No profiles to show here yet.")
                        .font(.system(.title3, design: .serif))
                    Text(page.nextCursor == nil ? "We don’t expand your search automatically."
                         : "You can see more results without changing your preferences.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                .lockedInCard()
            } else {
                ForEach(page.items) { candidate in
                    NavigationLink(value: DiscoveryRoute.candidate(candidate.id)) {
                        DiscoveryPreviewCard(store: store, candidate: candidate)
                    }
                    .buttonStyle(.plain).disabled(store.isLoading || store.isSubmittingSafety)
                }
            }
            if store.isLoading {
                ProgressView("Checking results…")
            } else if store.hasPreviousPage || page.nextCursor != nil {
                HStack(spacing: 24) {
                    if store.hasPreviousPage {
                        Button("Previous people") { Task { await store.previousPage() } }.frame(minHeight: 44)
                    }
                    if page.nextCursor != nil {
                        Button("More people") { Task { await store.nextPage() } }.frame(minHeight: 44)
                    }
                }
            }
        }
    }

    @ViewBuilder private var searchControls: some View {
        switch store.search {
        case .nearby:
            Text("Browsing near your confirmed area. Your precise location and distance aren’t shown.")
                .font(.subheadline).foregroundStyle(LockedInTheme.muted)
        case .distance:
            if let preference = store.distance?.preference {
                Text("Using your saved \(preference.maxDistanceMiles) mi range. Results aren’t ordered by nearest distance.")
                    .font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
        case .city(let city):
            if let access = store.access, access.location?.required != true, access.areas.count > 1 {
                Picker("Explore an area", selection: Binding(get: { city }, set: { next in
                    Task { await store.load(city: next) }
                })) {
                    ForEach(access.areas) { area in Text(area.label).tag(area.id) }
                }
            } else if let label = store.access?.label(for: city) {
                Text("Browsing \(label)").font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
        case nil: EmptyView()
        }
        if !sample {
            if store.access?.canManageMatching == true {
                DiscoveryWebLink("Matching preferences on the web", path: "/discover/matching")
            }
            if store.access?.location?.required == true {
                DiscoveryWebLink("Update confirmed area on the web", path: "/discover")
            } else if store.distance?.configured == true || store.distance?.preference != nil {
                DiscoveryWebLink("Distance preferences on the web", path: "/discover")
            }
        }
    }

    private func blocked(_ gate: DiscoveryBrowseGate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if gate == .unpublished {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(LockedInTheme.accent)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .accessibilityHidden(true)
            }
            Text(title(gate)).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(detail(gate)).foregroundStyle(LockedInTheme.muted)
            switch gate {
            case .lockedIn:
                Button("Open Together", action: onTogether).frame(minHeight: 44)
            case .paused:
                NavigationLink("Manage visibility", value: DiscoveryRoute.visibility).frame(minHeight: 44)
            case .unpublished:
                NavigationLink("Set up your profile", value: DiscoveryRoute.profile).buttonStyle(LockedInPrimary())
                Text("Your draft stays private.").font(.footnote).foregroundStyle(LockedInTheme.muted)
            case .profileCity:
                NavigationLink("Set up your profile", value: DiscoveryRoute.profile).frame(minHeight: 44)
            case .matching:
                if !sample { DiscoveryWebLink("Set up matching on the web", path: "/discover/matching") }
            case .location:
                if !sample { DiscoveryWebLink("Confirm your location on the web", path: "/discover") }
            case .unavailable: EmptyView()
            }
            Button("Go to Inbox", action: onInbox).frame(minHeight: 44)
        }
        .lockedInCard()
    }

    private func title(_ gate: DiscoveryBrowseGate) -> String {
        switch gate {
        case .lockedIn: "Discovery is paused while you’re locked in."
        case .unavailable: "Discovery isn’t available right now."
        case .unpublished: "Make it yours"
        case .paused: "Your visibility is paused."
        case .matching: "Choose who you’re open to meeting."
        case .location: "Confirm your current area."
        case .profileCity: "Choose a city to use Discovery."
        }
    }

    private func detail(_ gate: DiscoveryBrowseGate) -> String {
        switch gate {
        case .lockedIn, .unavailable: "You can still access your existing conversations in Inbox."
        case .unpublished: "Start with a private draft. Publish when you’re ready to be seen."
        case .paused: "Turn on visibility when you’re ready to browse again. Your chats stay open."
        case .matching: "We show people when your preferences fit both ways."
        case .location: "Confirm your area before browsing nearby. Other people won’t see your precise location."
        case .profileCity: "Publish your profile with a supported city, then come back to browse."
        }
    }
}

private struct DiscoveryPreviewCard: View {
    let store: DiscoveryBrowseStore
    let candidate: DiscoveryCandidate
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 14).fill(LockedInTheme.blush)
                .frame(height: 165)
                .overlay {
                if let image {
                    GeometryReader { proxy in
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    }
                } else {
                    Text(candidate.fields.publicName.prefix(1).uppercased())
                        .font(.system(size: 48, design: .serif)).foregroundStyle(LockedInTheme.accent)
                }
            }
            .clipShape(.rect(cornerRadius: 14)).accessibilityHidden(true)
            Text(candidate.fields.publicName).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(candidate.fields.intention.label).font(.subheadline.weight(.medium))
                .foregroundStyle(LockedInTheme.accent)
            if !candidate.fields.bio.isEmpty { Text(candidate.fields.bio).lineLimit(3) }
            if let interest = candidate.recommendation?.sharedInterests.first {
                Label("Shared interest: \(interest)", systemImage: "sparkle")
                    .font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
            Label("View profile", systemImage: "arrow.right")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(.white).background(LockedInTheme.accent, in: .rect(cornerRadius: 12))
        }
        .lockedInCard().foregroundStyle(LockedInTheme.ink)
        .accessibilityElement(children: .combine)
        .task(id: candidate.photos.first?.id) {
            image = nil
            guard let photo = candidate.photos.first,
                  let bytes = await store.previewPhoto(photo.id, in: candidate.id),
                  !Task.isCancelled else { return }
            image = UIImage(data: bytes)
        }
        .onDisappear { image = nil }
    }
}

struct DiscoveryCandidateView: View {
    let store: DiscoveryBrowseStore
    let id: UUID
    let sample: Bool
    let visible: Bool
    let goBack: () -> Void
    @State private var confirmBlock = false
    @State private var reportOpen = false

    var body: some View {
        WorkspacePage {
            if visible {
                if let profile = store.candidate, profile.id == id, let access = store.access {
                    if sample { Text("Sample profile").font(.footnote).foregroundStyle(LockedInTheme.accent) }
                    DiscoveryProfilePreview(title: "Discovery profile", fields: profile.fields, access: access)
                    ForEach(profile.photos) { photo in
                        DiscoveryCandidatePhoto(store: store, profile: profile.id, photo: photo.id, caption: profile.photoPrompt(for: photo))
                    }
                    if let why = profile.recommendation { recommendations(why, nearby: profile.fields.areaId == "nearby") }
                    if !sample {
                        DiscoveryWebLink("Start a conversation on the web", path: "/connections?profile=\(id.uuidString.lowercased())")
                    }
                    safety
                } else if store.isOpening {
                    ProgressView("Checking this profile…")
                } else {
                    Text("Profile unavailable").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text(store.detailIssue?.copy ?? "Go back to Discover to see your current options.")
                        .foregroundStyle(LockedInTheme.muted)
                    Button("Back to Discover", action: goBack).frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("Discovery profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: visible) { if visible { await store.openCandidate(id) } }
        .onChange(of: visible) { _, active in if !active { confirmBlock = false; reportOpen = false } }
        .onChange(of: store.candidate?.id) { _, id in if id == nil { confirmBlock = false; reportOpen = false } }
        .alert("Block this contact?", isPresented: $confirmBlock) {
            Button("Keep contact", role: .cancel) {}
            Button("Block contact", role: .destructive) {
                Task { if await store.block(id) { goBack() } }
            }
        } message: {
            Text(sample ? "Only the sample changes." :
                "This stops new contact and closes starter conversations. It doesn’t end an existing Together space or erase messages already shared.")
        }
        .sheet(isPresented: $reportOpen) {
            if let candidate = store.candidate, candidate.id == id {
                DiscoveryReportSheet(store: store, candidate: candidate, sample: sample)
            }
        }
    }

    private func recommendations(_ why: DiscoveryCandidate.Recommendation, nearby: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Why you’re seeing this profile").font(.headline).accessibilityAddTraits(.isHeader)
            if why.sameArea { Text(nearby ? "Nearby" : "Same Discovery city") }
            Text(why.sameIntention ? "Same relationship goal" : "Compatible relationship goals")
            if !why.sharedInterests.isEmpty { Text("Shared interests: \(why.sharedInterests.joined(separator: ", "))") }
        }
        .font(.subheadline)
        .lockedInCard()
    }

    private var safety: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Safety & contact controls").font(.headline).accessibilityAddTraits(.isHeader)
            if let notice = store.safetyNotice {
                Text(sample ? "Sample report only. Nothing was sent." : notice).foregroundStyle(LockedInTheme.accent)
            }
            if let issue = store.safetyIssue { Text(issue.copy).foregroundStyle(LockedInTheme.muted) }
            Button("Report profile or photo") { store.clearSafetyIssue(); reportOpen = true }.frame(minHeight: 44)
            Button("Block contact", role: .destructive) { store.clearSafetyIssue(); confirmBlock = true }
                .foregroundStyle(LockedInTheme.accent).frame(minHeight: 44)
        }
        .disabled(store.isSubmittingSafety)
        .lockedInCard()
    }
}

private struct DiscoveryCandidatePhoto: View {
    let store: DiscoveryBrowseStore
    let profile: UUID
    let photo: UUID
    let caption: String?
    @State private var image: UIImage?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 14)).accessibilityLabel("Discovery photo")
                if let caption { Text(caption).font(.subheadline) }
            } else if loaded {
                Text("Photo unavailable").font(.footnote).foregroundStyle(LockedInTheme.muted)
            } else {
                ProgressView("Opening photo…")
            }
        }
        .task(id: photo) {
            let data = await store.photo(photo, in: profile)
            guard !Task.isCancelled else { return }
            image = data.flatMap { UIImage(data: $0) }
            loaded = true
        }
        .onDisappear { image = nil; loaded = false }
    }
}

private struct DiscoveryReportSheet: View {
    let store: DiscoveryBrowseStore
    let candidate: DiscoveryCandidate
    let sample: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var source: DiscoveryReportSource = .profile
    @State private var reason: ReportReason = .other
    @State private var detail = ""
    @State private var attempt: ReportAttempt?

    private struct ReportAttempt: Equatable {
        let source: DiscoveryReportSource
        let reason: ReportReason
        let detail: String
        var requestID = UUID()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What are you reporting?", selection: $source) {
                        Text("Profile").tag(DiscoveryReportSource.profile)
                        ForEach(Array(candidate.photos.enumerated()), id: \.element.id) { index, photo in
                            Text("Discovery photo \(index + 1)").tag(DiscoveryReportSource.photo(photo.id))
                        }
                    }
                    Picker("Reason", selection: $reason) {
                        ForEach(ReportReason.allCases) { reason in Text(reason.label).tag(reason) }
                    }
                    TextField("Optional context", text: $detail, axis: .vertical).lineLimit(3...6)
                } footer: {
                    Text(sample ? "This is practice. Nothing is sent." : "Moderators can review the selected content and the context you include.")
                }
                .disabled(store.isSubmittingSafety)
                if ReportDetail.normalized(detail) == nil {
                    Text("Use up to 1,000 characters.").foregroundStyle(LockedInTheme.accent)
                }
                if let issue = store.safetyIssue { Text(issue.copy).foregroundStyle(LockedInTheme.accent) }
                Button(store.isSubmittingSafety ? "Sending report…" : "Send report", action: send)
                    .disabled(store.isSubmittingSafety || ReportDetail.normalized(detail) == nil)
            }
            .navigationTitle("Report content")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.clearSafetyIssue(); dismiss() }.disabled(store.isSubmittingSafety)
                }
            }
        }
        .interactiveDismissDisabled(store.isSubmittingSafety)
    }

    private func send() {
        guard let detail = ReportDetail.normalized(detail) else { return }
        let next: ReportAttempt
        if let prior = attempt, prior.source == source, prior.reason == reason, prior.detail == detail { next = prior }
        else { next = .init(source: source, reason: reason, detail: detail) }
        attempt = next
        Task {
            if await store.report(next.source, in: candidate.id, reason: next.reason, detail: next.detail, requestID: next.requestID) {
                dismiss()
            }
        }
    }
}

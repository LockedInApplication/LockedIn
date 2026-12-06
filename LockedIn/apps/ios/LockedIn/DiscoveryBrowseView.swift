import LockedInKit
import SwiftUI
import UIKit

struct DiscoveryResults: View {
    let store: DiscoveryBrowseStore
    let sample: Bool
    let onInbox: () -> Void
    let onTogether: () -> Void
    @State private var areaExpanded = false

    var body: some View {
        if store.gate == .unpublished {
            unpublishedCard
        } else if let gate = store.gate {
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
            if let notice = store.notice {
                Text(sample ? "Contact blocked in the sample." : notice).foregroundStyle(LockedInTheme.accent)
            }
            DisclosureGroup(isExpanded: $areaExpanded) {
                VStack(alignment: .leading, spacing: 8) { searchControls }
                    .padding(.top, 4)
            } label: {
                Label(areaTitle, systemImage: "location")
                    .font(LockedInTheme.text(strong: true))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .background(LockedInTheme.blush, in: .rect(cornerRadius: 14))
            if page.items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "person.2").font(.title2).foregroundStyle(LockedInTheme.accent)
                        .accessibilityHidden(true)
                    Text(page.nextCursor != nil ? "No profiles on this page" : "No profiles to show yet")
                        .font(LockedInTheme.title(23, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                    Text(page.nextCursor == nil ? "No profiles fit this search right now. Your preferences won’t change unless you update them."
                         : "You can see more results without changing your preferences.")
                        .foregroundStyle(LockedInTheme.muted)
                    if page.nextCursor == nil {
                        if !sample, store.access?.canManageMatching == true {
                            NavigationLink("Review preferences", value: DiscoveryRoute.preferences(.matching))
                                .buttonStyle(LockedInPrimary())
                        } else {
                            Button("Check again") { Task { await store.load() } }.buttonStyle(LockedInPrimary())
                                .disabled(store.isLoading || store.isSubmittingSafety)
                        }
                    }
                }
                .lockedInCard(surface: LockedInTheme.blush)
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

    private var areaTitle: String {
        switch store.search {
        case .distance:
            if let miles = store.distance?.preference?.maxDistanceMiles { return "Your area · \(miles) mi" }
        case .city(let id):
            if let city = store.access?.label(for: id) { return city }
        default: break
        }
        return "Your area"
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
            if store.access?.location?.required == true {
                NavigationLink("Update confirmed area", value: DiscoveryRoute.preferences(.location, store.access?.location)).frame(minHeight: 44)
            } else if store.distance?.configured == true || store.distance?.preference != nil {
                NavigationLink("Distance preferences", value: DiscoveryRoute.preferences(.distance)).frame(minHeight: 44)
            }
        }
    }

    private func blocked(_ gate: DiscoveryBrowseGate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title(gate)).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(detail(gate)).foregroundStyle(LockedInTheme.muted)
            switch gate {
            case .lockedIn:
                Button("Open Together", action: onTogether).frame(minHeight: 44)
            case .paused:
                NavigationLink("Manage visibility", value: DiscoveryRoute.visibility).frame(minHeight: 44)
            case .unpublished: EmptyView()
            case .profileCity:
                NavigationLink("Set up your profile", value: DiscoveryRoute.profile).frame(minHeight: 44)
            case .matching:
                if !sample { NavigationLink("Set up private matching", value: DiscoveryRoute.preferences(.matching)).frame(minHeight: 44) }
            case .location:
                if !sample { NavigationLink("Confirm your location", value: DiscoveryRoute.preferences(.location, store.access?.location)).frame(minHeight: 44) }
            case .unavailable: EmptyView()
            }
            Button("Go to Inbox", action: onInbox).frame(minHeight: 44)
        }
        .lockedInCard()
    }

    private var unpublishedCard: some View {
        VStack(spacing: 14) {
            DiscoverWelcomeIllustration()
                .aspectRatio(2, contentMode: .fit)
                .frame(maxWidth: 248)
                .accessibilityHidden(true)
            Text(title(.unpublished))
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(LockedInTheme.accent)
                .accessibilityAddTraits(.isHeader)
            Text(detail(.unpublished))
                .foregroundStyle(LockedInTheme.muted)
            NavigationLink("Set up your profile", value: DiscoveryRoute.profile)
                .buttonStyle(LockedInPrimary())
                .padding(.top, 8)
            Text("Your draft stays private.")
                .font(.system(.subheadline, design: .serif).italic())
                .foregroundStyle(LockedInTheme.muted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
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

private struct DiscoverWelcomeIllustration: View {
    var body: some View {
        Canvas { context, size in
            var context = context
            context.scaleBy(x: size.width / 250, y: size.height / 125)
            let ink = GraphicsContext.Shading.color(LockedInTheme.accent)
            let paper = GraphicsContext.Shading.color(LockedInTheme.blush)
            let stroke = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            func draw(_ path: Path, fill: GraphicsContext.Shading? = nil) {
                if let fill { context.fill(path, with: fill) }
                context.stroke(path, with: ink, style: stroke)
            }
            draw(Path(ellipseIn: CGRect(x: 160, y: 89, width: 72, height: 19)), fill: paper)
            draw(Path { p in
                p.move(to: CGPoint(x: 211, y: 59))
                p.addCurve(to: CGPoint(x: 210, y: 84), control1: CGPoint(x: 245, y: 48), control2: CGPoint(x: 239, y: 88))
                p.move(to: CGPoint(x: 214, y: 64))
                p.addQuadCurve(to: CGPoint(x: 213, y: 78), control: CGPoint(x: 235, y: 57))
            })
            draw(Path { p in
                p.move(to: CGPoint(x: 169, y: 56))
                p.addQuadCurve(to: CGPoint(x: 183, y: 95), control: CGPoint(x: 171, y: 91))
                p.addQuadCurve(to: CGPoint(x: 207, y: 94), control: CGPoint(x: 194, y: 100))
                p.addQuadCurve(to: CGPoint(x: 219, y: 56), control: CGPoint(x: 218, y: 88))
                p.closeSubpath()
            }, fill: paper)
            draw(Path(ellipseIn: CGRect(x: 169, y: 51, width: 50, height: 10)), fill: ink)
            draw(Path { p in
                for x in [191.0, 201.0] {
                    p.move(to: CGPoint(x: x, y: 44))
                    p.addCurve(to: CGPoint(x: x + 9, y: 8), control1: CGPoint(x: x - 12, y: 29), control2: CGPoint(x: x + 20, y: 23))
                }
            })
            draw(Path { p in
                p.move(to: CGPoint(x: 45, y: 108))
                p.addLines([CGPoint(x: 62, y: 49), CGPoint(x: 86, y: 106), CGPoint(x: 45, y: 108)])
                p.closeSubpath()
            }, fill: paper)
            draw(Path { p in
                p.addLines([CGPoint(x: 62, y: 49), CGPoint(x: 155, y: 40), CGPoint(x: 178, y: 111), CGPoint(x: 84, y: 119)])
                p.closeSubpath()
            }, fill: paper)
            for (x, y) in [(104.0, 95.0), (14.0, 118.0)] {
                draw(Path { p in
                    p.move(to: CGPoint(x: x, y: y))
                    p.addQuadCurve(to: CGPoint(x: x + 32, y: y - 29), control: CGPoint(x: x + 22, y: y - 13))
                    for (dx, dy) in [(10.0, -8.0), (20.0, -17.0)] {
                        let a = CGPoint(x: x + dx, y: y + dy)
                        p.move(to: a)
                        p.addQuadCurve(to: a, control: CGPoint(x: a.x - 12, y: a.y - 27))
                        p.addQuadCurve(to: a, control: CGPoint(x: a.x + 28, y: a.y - 10))
                    }
                })
            }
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
                .frame(height: 242)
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
            Text(candidate.fields.publicName).font(LockedInTheme.title(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            Text(candidate.fields.intention.label).font(.subheadline.weight(.medium))
                .foregroundStyle(LockedInTheme.accent)
            if !candidate.fields.bio.isEmpty { Text(candidate.fields.bio).lineLimit(3) }
            if let interest = candidate.recommendation?.sharedInterests.first {
                Label("You both like \(interest)", systemImage: "sparkle")
                    .font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
            Label("View profile", systemImage: "arrow.right")
                .font(LockedInTheme.text(strong: true)).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(.white).background(LockedInTheme.action, in: .rect(cornerRadius: 12))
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
                    ForEach(profile.photos) { photo in
                        DiscoveryCandidatePhoto(store: store, profile: profile.id, photo: photo.id, caption: profile.photoPrompt(for: photo))
                    }
                    DiscoveryProfilePreview(title: "Discovery profile", fields: profile.fields, access: access)
                    if let why = profile.recommendation { recommendations(why, nearby: profile.fields.areaId == "nearby") }
                    if !sample {
                        Link("Start a conversation on the web", destination: LockedInSite.page("/connections?profile=\(id.uuidString.lowercased())"))
                            .buttonStyle(LockedInPrimary())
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

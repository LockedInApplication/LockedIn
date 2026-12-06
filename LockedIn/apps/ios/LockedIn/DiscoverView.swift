import LockedInKit
import SwiftUI

enum DiscoveryRoute: Hashable {
    case profile, visibility, candidate(UUID)
    case preferences(DiscoveryPreferencePage, DiscoveryProfileAccess.Location? = nil)
}

struct DiscoverView: View {
    let store: DiscoveryProfileStore
    let browse: DiscoveryBrowseStore?
    let sample: Bool
    let active: Bool
    let keepsLocationRequest: Bool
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
                LockedInWordmark()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Discover").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text("Meet someone at your pace.").foregroundStyle(LockedInTheme.muted)
                }
                if sample {
                    Text("Sample · Changes stay on this device.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                if browse?.gate != .unpublished {
                    NavigationLink(value: DiscoveryRoute.profile) {
                    Label("Open Discovery profile", systemImage: "person.crop.circle")
                        .font(.headline).frame(minHeight: 44)
                    }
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
                       (page == .location ? keepsLocationRequest : active), path.last == route {
                        DiscoveryPreferenceScreen(page: page, client: client, location: location,
                                                  onFailure: store.handlePreferencesFailure) {
                            if path.last == route { path.removeLast() }
                        }
                    }
                }
            }
        }
        .onChange(of: active) { _, active in
            guard !active else { return }
            store.hidePrivateContent()
            if case .candidate = path.last { path.removeLast() }
            if case .preferences(let page, _) = path.last, page != .location || !keepsLocationRequest { path.removeLast() }
        }
        .onChange(of: keepsLocationRequest) { _, keep in
            if !keep, case .preferences(.location, _) = path.last { path.removeLast() }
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
                        visibility(access, profile: profile)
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
                if let draft = profile.draft {
                    DiscoveryProfilePreview(title: "What others will see", fields: draft, access: access)
                }
                if profile.requiresWebPhotoReview {
                    Text("Review your photo changes on the web before publishing.").foregroundStyle(LockedInTheme.muted)
                } else if access.lockedIn {
                    Text("Your draft stays private while you’re locked in.").foregroundStyle(LockedInTheme.muted)
                } else if profile.draft?.prepared(in: access) == nil {
                    Text("Update your private draft before publishing.").foregroundStyle(LockedInTheme.muted)
                } else {
                    Button("Review and publish") { store.begin(.publish) }
                        .buttonStyle(LockedInPrimary()).disabled(!store.canBegin(.publish))
                }
                if !sample && (access.canManagePhotos || profile.requiresWebPhotoReview) {
                    DiscoveryWebLink("Manage profile photos on the web", path: "/discover/profile#discovery-photos-heading")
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
        if let published = profile.published { DiscoveryProfilePreview(title: "Published profile", fields: published, access: access) }
        if access.canEdit && !profile.suspended {
            if let draft = profile.draft, profile.hasUnpublishedChanges {
                DiscoveryProfilePreview(title: "Private draft", fields: draft, access: access)
            }
            VStack(alignment: .leading, spacing: 8) {
                if profile.draft == nil && profile.published == nil {
                    Text("A first impression, at your pace.").font(.system(.title2, design: .serif))
                    Text("Start with a name and make it yours. You can save a draft without sharing it.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                Button(profile.draft == nil && profile.published == nil ? "Set up your profile" : "Edit private draft") {
                    store.clearIssue()
                    editor = DiscoveryDraftForm(profile: profile, access: access)
                }
                .font(.headline).frame(minHeight: 44)
                .disabled(store.isBusy)
                if profile.hasUnpublishedChanges {
                    if profile.requiresWebPhotoReview {
                        Text("This draft has photo changes. Review them on the web before publishing.")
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
            if access.canManagePhotos || profile.published?.photoIds?.isEmpty == false ||
                profile.draft?.photoIds?.isEmpty == false || store.issue == .discoveryPhotosNeedReview {
                DiscoveryWebLink("Manage profile photos on the web", path: "/discover/profile#discovery-photos-heading")
            }
            if access.canManageMatching {
                NavigationLink("Matching preferences", value: DiscoveryRoute.preferences(.matching)).frame(minHeight: 44)
            }
            if access.needsLocation {
                NavigationLink("Confirm your location", value: DiscoveryRoute.preferences(.location, access.location)).frame(minHeight: 44)
            }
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
                Text("This stays private until you publish it.").foregroundStyle(LockedInTheme.muted)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                .accessibilityAddTraits(.isHeader)
            Label(fields.publicName, systemImage: avatarSymbol)
                .font(.system(.title2, design: .serif))
            Text(fields.intention.label).foregroundStyle(LockedInTheme.muted)
            if let city = access.label(for: fields.areaId) { Text(city).foregroundStyle(LockedInTheme.muted) }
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
            if let count = fields.photoIds?.count, count > 0 {
                Text("\(count) \(count == 1 ? "photo" : "photos") · Managed on the web")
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

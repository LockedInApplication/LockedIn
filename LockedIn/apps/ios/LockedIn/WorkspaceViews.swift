import LockedInKit
import SwiftUI
import WidgetKit
import UserNotifications

enum LittlePalWidgetPublisher {
    static func scope(_ owner: String, _ pair: UUID, sample: Bool) -> String {
        "\(sample)/\(pair.uuidString)/\(owner)"
    }

    static func sync(_ snapshot: LittlePalWidgetSnapshot?, keepingExisting: Bool) {
        guard let url = LittlePalWidgetCache.url else { return }
        let old = LittlePalWidgetCache.read()
        if let snapshot {
            if let old, old.hasFox == snapshot.hasFox, old.scheduledDays == snapshot.scheduledDays,
               old.startDay == snapshot.startDay, old.isFresh(at: .now),
               snapshot.expiresAt.timeIntervalSince(old.expiresAt) < 3600 { return }
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            do { try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            catch {
                try? FileManager.default.removeItem(at: url)
            }
        } else {
            guard !keepingExisting, FileManager.default.fileExists(atPath: url.path) else { return }
            try? FileManager.default.removeItem(at: url)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct WorkspaceRoot: View {
    let store: LockedInStore
    var push: LittlePalPushDelegate? = nil
    @Environment(\.scenePhase) private var phase
    @State private var needsRecheck = false
    @State private var widgetLink: WidgetLink?
    @AppStorage("littlePalWidgetConsent") private var widgetConsent = ""

    private struct WidgetLink {
        let id = UUID()
        let owner: String?
        let pair: UUID?
        var opensDateSettings = false
    }
    private struct PushRegistration: Equatable {
        let owner: String?
        let token: String?
    }

    private var pushPair: UUID? {
        guard !store.isSample, let pair = store.overview?.relationship, pair.isMutuallyLockedIn else { return nil }
        return pair.id
    }

    private var verifiedWidgetLink: UUID? {
        guard !covered, let widgetLink, let owner = store.overview?.user.id,
              let pair = store.littlePal?.accessibleRelationshipID,
              widgetLink.owner == nil || (widgetLink.owner == owner && widgetLink.pair == pair)
        else { return nil }
        return widgetLink.id
    }

    private struct WidgetState: Equatable {
        let snapshot: LittlePalWidgetSnapshot?
        let keepExisting: Bool
    }

    private var allowedWidgetPair: UUID? {
        guard let account = store.overview?.user, let pair = store.overview?.relationship,
              pair.isMutuallyLockedIn,
              widgetConsent == LittlePalWidgetPublisher.scope(account.id, pair.id, sample: store.isSample)
        else { return nil }
        return pair.id
    }

    private var widgetState: WidgetState {
        guard let id = allowedWidgetPair, let pal = store.littlePal,
              pal.widgetRelationshipID == id else { return .init(snapshot: nil, keepExisting: false) }
        guard !covered, let data = pal.data, let verifiedAt = pal.lastVerifiedAt, let plans = store.plans else {
            return .init(snapshot: nil, keepExisting: true)
        }
        return .init(snapshot: .init(hasFox: data.pet != nil, scheduledDays: LittlePalDayMath.scheduledDays(in: plans),
                                     startDay: data.startDay, verifiedAt: verifiedAt), keepExisting: false)
    }

    private var widgetRefreshPair: UUID? {
        guard !covered, let id = allowedWidgetPair, store.littlePal?.accessibleRelationshipID == id else { return nil }
        return id
    }

    private struct RecheckKey: Equatable {
        let phase: ScenePhase
        let owner: String?
        let waitingForSignIn: Bool
    }

    private var covered: Bool { needsRecheck || (store.overview != nil && phase != .active) }
    private var recheckKey: RecheckKey {
        .init(phase: phase, owner: store.overview?.user.id, waitingForSignIn: store.overview == nil && store.isBusy)
    }

    var body: some View {
        Group {
            if let account = store.overview?.user {
                WorkspaceTabs(store: store, account: account, covered: covered,
                              palLinkRequest: verifiedWidgetLink, palLinkOpensDate: widgetLink?.opensDateSettings == true,
                              onPalLinkHandled: { widgetLink = nil })
                    .id(account.id)
            } else {
                SignInView(store: store)
            }
        }
        .accessibilityHidden(covered)
        .allowsHitTesting(!covered)
        .overlay {
            if covered {
                ZStack {
                    LockedInTheme.canvas.ignoresSafeArea()
                    VStack(spacing: 18) {
                        LockedInWordmark()
                        if phase == .active { ProgressView("Opening your space…") }
                    }
                }
            }
        }
        .onChange(of: phase) { _, next in
            if next != .active {
                needsRecheck = true
                store.cancelInvite()
                store.hidePrivateTogetherContent(keepingLittlePalWidget: true)
                store.inbox?.hidePrivateContent()
                store.discoveryProfile?.hidePrivateContent()
                store.discoveryBrowse?.hidePrivateContent()
            }
        }
        .onChange(of: widgetState, initial: true) { _, state in
            LittlePalWidgetPublisher.sync(state.snapshot, keepingExisting: state.keepExisting)
        }
        .task(id: pushPair) {
            guard pushPair != nil, push != nil else { return }
            if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true,
               !Task.isCancelled {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        .task(id: PushRegistration(owner: store.overview?.user.id, token: push?.token)) {
            guard let token = push?.token, store.overview?.user.id != nil else { return }
            try? await store.registerLittlePalPushToken(token)
        }
        .onChange(of: push?.tapped, initial: true) { _, tap in
            guard tap != nil else { return }
            widgetLink = .init(owner: store.overview?.user.id, pair: store.overview?.relationship?.id,
                               opensDateSettings: push?.tappedDate == true)
        }
        .onOpenURL { url in
            guard LittlePalWidgetLink.matches(url) else { return }
            let owner = store.overview?.user.id
            let pair = store.overview?.relationship
            guard owner == nil || pair?.isMutuallyLockedIn == true else { return }
            widgetLink = .init(owner: owner, pair: pair?.id)
        }
        .onChange(of: store.overview?.user.id) { _, id in
            if let owner = widgetLink?.owner, owner != id { widgetLink = nil }
        }
        .onChange(of: store.overview?.relationship?.id) { _, id in
            if let pair = widgetLink?.pair, pair != id { widgetLink = nil }
        }
        .task(id: widgetRefreshPair) {
            guard let pair = widgetRefreshPair else { return }
            await store.littlePal?.load(in: pair, quietly: true)
        }
        .task(id: recheckKey) {
            guard phase == .active, needsRecheck, !recheckKey.waitingForSignIn else { return }
            if store.overview != nil { await store.refresh() }
            if !Task.isCancelled { needsRecheck = false }
        }
    }
}

private struct SignInView: View {
    let store: LockedInStore
    @State private var email = ""
    @State private var password = ""
    @State private var isSigningIn = false
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    var body: some View {
        WorkspacePage {
            LockedInWordmark()
            VStack(alignment: .leading, spacing: 10) {
                Text("Welcome back.")
                    .font(.system(.largeTitle, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Text("Pick up where you left off.")
                    .foregroundStyle(LockedInTheme.muted)
            }
            VStack(alignment: .leading, spacing: 14) {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .padding(12)
                    .frame(minHeight: 48)
                    .background(LockedInTheme.canvas, in: .rect(cornerRadius: 12))
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focus, equals: .password)
                    .onSubmit { signIn() }
                    .padding(12)
                    .frame(minHeight: 48)
                    .background(LockedInTheme.canvas, in: .rect(cornerRadius: 12))
                if let error = store.error {
                    Text(error.copy).foregroundStyle(LockedInTheme.accent)
                    if error == .emailNotVerified {
                        Link("Verify your email on the web", destination: LockedInSite.page("/verify-email?pending=1"))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
                Button(action: signIn) {
                    if store.isBusy { ProgressView().tint(.white).accessibilityLabel("Opening LockedIn") }
                    else { Text("Log in") }
                }
                .buttonStyle(LockedInPrimary())
                .disabled(!canSubmit)
                if isSigningIn {
                    Text("Connecting to LockedIn. The first connection can take a minute.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
                Link("Forgot your password?", destination: LockedInSite.page("/forgot-password"))
                    .frame(minHeight: 44, alignment: .leading)
                Link("Create an account on the web", destination: LockedInSite.page("/signup"))
                    .frame(minHeight: 44, alignment: .leading)
            }
            .lockedInCard()

            VStack(alignment: .leading, spacing: 7) {
                Button("Try a sample space") {
                    password = ""
                    focus = nil
                    Task { await store.openSample() }
                }
                .font(.headline)
                .frame(minHeight: 44, alignment: .leading)
                .disabled(store.isBusy)
                Text("Look around with sample data. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(LockedInTheme.muted)
                Button("Try a sample invite") {
                    password = ""
                    focus = nil
                    Task { await store.openSample(startWithInvite: true) }
                }
                .font(.headline)
                .frame(minHeight: 44, alignment: .leading)
                .disabled(store.isBusy)
            }
        }
    }

    private var canSubmit: Bool { !store.isBusy && !isSigningIn && email.contains("@") && !password.isEmpty }

    private func signIn() {
        guard canSubmit else { return }
        let address = email
        let credential = password
        password = ""
        focus = nil
        isSigningIn = true
        Task {
            await store.signIn(email: address, password: credential)
            isSigningIn = false
        }
    }
}

private struct WorkspaceTabs: View {
    let store: LockedInStore
    let account: WorkspaceOverview.Member
    let covered: Bool
    let palLinkRequest: UUID?
    let palLinkOpensDate: Bool
    let onPalLinkHandled: () -> Void
    @State private var tab = Tab.together
    @State private var safetyTarget: ChatKey?
    @State private var discoveryPath: [DiscoveryRoute] = []
    @Environment(\.scenePhase) private var phase

    private enum Tab { case discover, inbox, together, profile }

    var body: some View {
        TabView(selection: $tab) {
            Group {
                if let discovery = store.discoveryProfile {
                    DiscoverView(store: discovery, browse: store.discoveryBrowse, sample: store.isSample,
                                 active: tab == .discover && phase == .active && !covered,
                                 keepsSystemHandoff: tab == .discover && phase != .background,
                                 path: $discoveryPath, onInbox: openInbox, onBackToTogether: {
                        discoveryPath.removeAll()
                        tab = .together
                    })
                } else {
                    WebFeatureView(title: "Discover", copy: "Meet people with intention.", symbol: "safari",
                                   path: "/discover", sample: store.isSample)
                }
            }
            .tabItem { Label("Discover", systemImage: "safari") }.tag(Tab.discover)
            Group {
                if let inbox = store.inbox {
                    InboxView(store: inbox, sample: store.isSample,
                              isActive: tab == .inbox && phase == .active && !covered,
                              safetyTarget: safetyTarget,
                              onInvite: store.canInvite ? { store.beginInvite() } : nil,
                              onSafetyOpened: { key in
                        if safetyTarget == key { safetyTarget = nil }
                    }, onBackToManage: { key in
                        guard tab == .inbox, inbox.selected?.id == key else { return }
                        inbox.closeThread()
                        tab = .together
                    },
                              onOpenTogether: { chat in
                        guard tab == .inbox, inbox.selected?.id == chat, inbox.lockIn == .locked,
                              await store.openTogether(in: chat),
                              tab == .inbox, inbox.selected?.id == chat, inbox.lockIn == .locked else { return false }
                        tab = .together
                        return true
                    })
                } else {
                    WebFeatureView(title: "Inbox", copy: "Open your conversations on the web.", symbol: "envelope",
                                   path: "/connections", sample: store.isSample)
                }
            }
            .tabItem { Label("Inbox", systemImage: "envelope") }.tag(Tab.inbox)
            TogetherView(store: store, visible: tab == .together && phase == .active && !covered,
                         onInbox: openInbox, onDiscover: { tab = .discover }, onMessage: { thread in
                safetyTarget = nil
                store.inbox?.open(thread)
                tab = .inbox
            }, onChatSafety: { thread in
                guard let inbox = store.inbox, inbox.canOpen(thread.id) else { openInbox(); return }
                inbox.open(thread)
                safetyTarget = thread.id
                tab = .inbox
            }, onDiscoveryVisibility: store.discoveryProfile != nil ? { openDiscovery(.visibility) } : nil,
                         palLinkRequest: palLinkRequest, palLinkOpensDate: palLinkOpensDate, onPalLinkHandled: onPalLinkHandled)
            .tabItem { Label("Together", systemImage: "link") }.tag(Tab.together)
            ProfileView(store: store, account: account,
                        onDiscoveryProfile: store.discoveryProfile != nil ? { openDiscovery(.profile) } : nil)
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(Tab.profile)
        }
        .tint(LockedInTheme.accent)
        .onChange(of: palLinkRequest, initial: true) { _, request in
            if request != nil { tab = .together }
        }
        .onChange(of: tab) { _, next in if next != .inbox { safetyTarget = nil } }
        .onChange(of: covered) { _, next in if next { safetyTarget = nil } }
        .sheet(isPresented: Binding(get: { store.inviteFormID != nil },
                                    set: { if !$0 { store.cancelInvite() } })) {
            if let formID = store.inviteFormID {
                DirectInviteSheet(store: store, formID: formID) { tab = .inbox }
                    .id(formID)
            }
        }
        .task(id: tab == .together && phase == .active && !covered && !store.isSample) {
            guard tab == .together, phase == .active, !covered, !store.isSample else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                await store.refresh()
            }
        }
    }

    private func openInbox() {
        safetyTarget = nil
        store.inbox?.closeThread()
        tab = .inbox
    }

    private func openDiscovery(_ destination: DiscoveryRoute) {
        discoveryPath = [destination]
        tab = .discover
    }
}

private struct DirectInviteSheet: View {
    @Bindable var store: LockedInStore
    let formID: UUID
    let onInbox: () -> Void
    @Environment(\.scenePhase) private var phase
    @FocusState private var editingEmail: Bool

    var body: some View {
        NavigationStack {
            WorkspacePage {
                if let receipt = store.inviteReceipt {
                    Text("Invitation ready")
                        .font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    if let url = receipt.webURL {
                        Text("Ask them to check their email, or share this private link directly. They’ll need the email you invited to accept.")
                            .foregroundStyle(LockedInTheme.muted)
                        ShareLink(item: url) {
                            Label("Share private link", systemImage: "square.and.arrow.up")
                                .frame(minHeight: 44, alignment: .leading)
                        }
                    } else if store.isSample {
                        Text("No email was sent. Pretend Sam opened the invite on the web.")
                            .foregroundStyle(LockedInTheme.muted)
                        Button("Simulate Sam accepting") {
                            Task { if await store.simulateSampleInviteAcceptance() { onInbox() } }
                        }
                        .buttonStyle(LockedInPrimary())
                    }
                    Text("Accepting opens a chat. It doesn’t lock either of you in.")
                        .foregroundStyle(LockedInTheme.muted)
                    if !store.isSample {
                        Button("Go to Inbox") {
                            store.cancelInvite()
                            onInbox()
                        }
                        .buttonStyle(LockedInPrimary())
                    }
                } else {
                    Text(store.isSample ? "Practice inviting Sam. Nothing is emailed." :
                            "Send a private invite to chat. Accepting won’t lock either of you in.")
                        .foregroundStyle(LockedInTheme.muted)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Their email").font(.headline)
                        TextField("name@example.com", text: $store.inviteEmail)
                            .accessibilityLabel("Their email")
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($editingEmail)
                            .padding(12)
                            .frame(minHeight: 48)
                            .background(LockedInTheme.canvas, in: .rect(cornerRadius: 12))
                            .disabled(store.isSendingInvite)
                        if let error = store.inviteError {
                            Text(store.isSample && error == .invalidInviteEmail ? "Use sam@example.test for this sample." : error.copy)
                                .font(.footnote).foregroundStyle(LockedInTheme.accent)
                        } else if InviteEmail.normalized(store.inviteEmail) == nil && !store.inviteEmail.isEmpty {
                            Text("Enter a valid email address.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                        }
                        Button {
                            editingEmail = false
                            Task { await store.sendInvite(formID: formID) }
                        } label: {
                            if store.isSendingInvite { ProgressView("Sending invite…").tint(.white) }
                            else { Text(store.isSample ? "Create sample invite" : "Send private invite") }
                        }
                        .buttonStyle(LockedInPrimary())
                        .disabled(!store.canSendInvite)
                    }
                    .lockedInCard()
                }
            }
            .opacity(phase == .active ? 1 : 0)
            .accessibilityHidden(phase != .active)
            .allowsHitTesting(phase == .active)
            .navigationTitle("Invite someone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.inviteReceipt == nil ? "Cancel" : "Done") { store.cancelInvite() }
                        .disabled(store.isSendingInvite)
                }
            }
        }
        .interactiveDismissDisabled(store.isSendingInvite)
    }
}

private struct WebFeatureView: View {
    let title: String
    let copy: String
    let symbol: String
    let path: String
    let sample: Bool

    var body: some View {
        WorkspacePage {
            LockedInWordmark()
            Text(title).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                Text(copy).font(.title3)
                Text(sample ? "This section isn’t part of the sample space." : "This part of LockedIn is on the web for now. You may need to log in there.")
                    .foregroundStyle(LockedInTheme.muted)
                if !sample {
                    Link(destination: LockedInSite.page(path)) {
                        Label("Open \(title) on the web", systemImage: "arrow.up.right")
                            .font(.headline)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
            .lockedInCard()
        }
    }
}

private struct ProfileView: View {
    let store: LockedInStore
    let account: WorkspaceOverview.Member
    let onDiscoveryProfile: (() -> Void)?

    var body: some View {
        WorkspacePage {
            Text("Profile").font(LockedInTheme.title()).accessibilityAddTraits(.isHeader)
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 42)).foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(account.name ?? "Your account").font(LockedInTheme.title(25, relativeTo: .title2))
                    Text(store.isSample ? "Sample account" : account.email)
                        .font(LockedInTheme.text(14, relativeTo: .subheadline))
                        .foregroundStyle(LockedInTheme.muted)
                }
            }.lockedInCard(surface: LockedInTheme.blush)
            if let onDiscoveryProfile {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Discovery profile").font(LockedInTheme.title(23, relativeTo: .title2))
                    Text("Preview what people see and manage your photos.").foregroundStyle(LockedInTheme.muted)
                    Button("Open Discovery profile", action: onDiscoveryProfile).buttonStyle(LockedInPrimary())
                }.lockedInCard()
            }
            if !store.isSample {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Account & privacy").font(LockedInTheme.title(23, relativeTo: .title2))
                    Link(destination: LockedInSite.page("/profile")) {
                        Label("Account settings on the web", systemImage: "arrow.up.right").frame(minHeight: 44)
                    }
                    Link(destination: LockedInSite.page("/privacy")) {
                        Label("Together privacy notice", systemImage: "lock.shield").frame(minHeight: 44)
                    }
                }
                .lockedInCard()
            }
            Button(store.isSample ? "Exit sample space" : "Log out") { Task { await store.signOut() } }
                .frame(minHeight: 44, alignment: .leading)
                .disabled(store.isBusy)
        }
    }
}

extension LockedInError {
    var copy: String {
        switch self {
        case .wrongCredentials: "That email and password didn’t match. Try again or reset your password."
        case .emailNotVerified: "Verify your email before opening LockedIn."
        case .sessionExpired: "Your session ended. Log in to pick up where you left off."
        case .accountChanged: "Your account changed. Log in again to keep your space private."
        case .spaceUnavailable: "Notes aren’t available in this space right now."
        case .invalidNote: "Write a note of up to 280 characters."
        case .invalidLittlePal: "Check the name or date and try again."
        case .littlePalChanged: "Your partner made a change. Check what’s shown and try again."
        case .invalidMessage: "Write a message of up to 2,000 characters."
        case .invalidReport: "Check the report details and try again."
        case .invalidInviteEmail: "Enter a valid email address other than your own."
        case .inviteUnavailable: "A new invitation can’t be sent right now."
        case .lockInChanged: "This Lock In request changed. Refresh the chat before trying again."
        case .planChanged: "This plan changed. Check the latest details before trying again."
        case .invalidPlan: "Check the title, day, and note, then try again."
        case .planSuggestionLimit: "Reply to or withdraw an open suggestion before adding another one."
        case .invalidRoomEdit: "Check what you wrote and try again."
        case .roomChanged: "This topic changed. Check its latest status and try again."
        case .roomShelfExists: "You already have a shelf with that name."
        case .roomShelfLimit: "This room can hold 24 custom shelves. Choose an existing shelf."
        case .roomTopicLimit: "This room has reached its 250-topic limit."
        case .invalidCheckIn: "Check your choices and try again."
        case .checkInChanged: "This check-in changed. Review the latest choices before continuing."
        case .invalidAtlasEdit: "Check what you wrote and try again."
        case .atlasChanged: "This chapter changed. Review the latest wording before continuing."
        case .invalidDiscoveryProfile: "Check your profile details and try again."
        case .discoveryProfileChanged: "Your Discovery profile changed elsewhere. Refresh it before trying again."
        case .discoveryProfileUnavailable: "This Discovery change isn’t available right now. Refresh your profile to check your options."
        case .discoveryPhotosNeedReview: "Review your Discovery photos on the web before publishing."
        case .discoveryBrowseChanged: "Your Discovery search changed. Refresh to see current results."
        case .discoveryCandidateUnavailable: "This profile or photo is no longer available."
        case .discoveryLocationRequired: "Confirm your location to browse nearby."
        case .discoveryMatchingRequired: "Finish private matching setup first."
        case .invalidMemoryTitle: "Give this memory a name of up to 80 characters."
        case .invalidMemoryPhoto: "Couldn’t prepare that photo. Try a different still image."
        case .memoryShelfFull: "This space can hold 24 photos. Remove one of your photos before adding another."
        case .memoryChanged: "This memory changed. Check the latest version and try again."
        case .invalidMemoryEdit: "Check the details and try again."
        case .invalidMemoryVoice: "Record a voice note between a quarter second and 10 seconds."
        case .memoryEnvelopeLimit: "This space can hold 24 envelopes."
        case .memoryEnvelopeHasCaptions: "Each of you needs to remove your own caption before removing this envelope."
        case .memoryPinLimit: "This photo already has eight details. Add your side to an existing detail."
        case .planNotReady: "You can mark this complete when its scheduled day starts."
        case .tooManyRequests: "Give it a moment, then try again."
        case .connection: "Couldn’t reach LockedIn. Check your connection and try again."
        case .invalidOrigin, .unexpectedResponse: "Couldn’t open LockedIn right now. Try again in a moment."
        }
    }
}

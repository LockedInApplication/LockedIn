import LockedInKit
import SwiftUI

struct WorkspaceRoot: View {
    let store: LockedInStore
    @Environment(\.scenePhase) private var phase
    @State private var needsRecheck = false

    private var covered: Bool { store.overview != nil && (phase != .active || needsRecheck) }

    var body: some View {
        Group {
            if let account = store.overview?.user {
                WorkspaceTabs(store: store, account: account, covered: covered)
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
            if next != .active, store.overview != nil {
                needsRecheck = true
                store.inbox?.hidePrivateContent()
            }
        }
        .task(id: phase) {
            if phase == .active, needsRecheck {
                await store.refresh()
                if !Task.isCancelled { needsRecheck = false }
            }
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
    @State private var tab = Tab.together
    @Environment(\.scenePhase) private var phase

    private enum Tab { case discover, inbox, together, profile }

    var body: some View {
        TabView(selection: $tab) {
            WebFeatureView(title: "Discover", copy: "Meet people with intention.", symbol: "safari",
                           path: "/discover", sample: store.isSample)
                .tabItem { Label("Discover", systemImage: "safari") }.tag(Tab.discover)
            Group {
                if let inbox = store.inbox {
                    InboxView(store: inbox, sample: store.isSample, isActive: tab == .inbox && phase == .active && !covered)
                } else {
                    WebFeatureView(title: "Inbox", copy: "Open your conversations on the web.", symbol: "envelope",
                                   path: "/connections", sample: store.isSample)
                }
            }
            .tabItem { Label("Inbox", systemImage: "envelope") }.tag(Tab.inbox)
            TogetherView(store: store) { thread in
                store.inbox?.open(thread)
                tab = .inbox
            }
                .tabItem { Label("Together", systemImage: "link") }.tag(Tab.together)
            ProfileView(store: store, account: account)
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(Tab.profile)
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

    var body: some View {
        WorkspacePage {
            LockedInWordmark()
            Text("Profile").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Text(account.name ?? "Your profile").font(.system(.title2, design: .serif))
                if store.isSample {
                    Text("Sample account").foregroundStyle(LockedInTheme.muted)
                } else {
                    Text(verbatim: account.email).foregroundStyle(LockedInTheme.muted)
                    Link("Profile and settings on the web", destination: LockedInSite.page("/profile"))
                        .frame(minHeight: 44, alignment: .leading)
                    Link("Together privacy notice", destination: LockedInSite.page("/privacy"))
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            .lockedInCard()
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
        case .invalidMessage: "Write a message of up to 2,000 characters."
        case .invalidReport: "Check the report details and try again."
        case .tooManyRequests: "Give it a moment, then try again."
        case .connection: "Couldn’t reach LockedIn. Check your connection and try again."
        case .invalidOrigin, .unexpectedResponse: "Couldn’t open LockedIn right now. Try again in a moment."
        }
    }
}

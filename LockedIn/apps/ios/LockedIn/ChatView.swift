import LockedInKit
import SwiftUI

struct ChatView: View {
    @Bindable var store: InboxStore
    let accountPhotos: LockedInStore
    let thread: InboxThread
    let sample: Bool
    let isActive: Bool
    let openSafetyOnEntry: Bool
    let onSafetyOpened: () -> Void
    let onBackToManage: () -> Void
    let onOpenTogether: (ChatKey) async -> Bool
    @Environment(\.scenePhase) private var phase
    @State private var followsLatest = true
    @State private var confirmBlock = false
    @State private var confirmReport = false
    @State private var reportTarget: UUID?
    @State private var pendingLockIn: DirectLockInChoice?
    @State private var openingTogether = false
    @State private var openTogetherFailed = false
    @State private var safety: SafetyEntry?

    private enum SafetyEntry: String, Identifiable {
        case chat, manage
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            if sample {
                Text("Sample chat · Nothing is sent")
                    .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    .padding(.vertical, 8)
            }
            if let error = store.chatError { chatError(error) }
            if let notice = store.chatNotice {
                Text(sample ? "Sample report only. Nothing was sent." : notice)
                    .font(.footnote).foregroundStyle(LockedInTheme.accent)
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            if store.hasNewerMessages {
                Button("Show newer messages") {
                    followsLatest = true
                    store.showNewerMessages()
                }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
            }
            if let page = store.transcript {
                lockInPanel
                history(page)
                composer
            } else if store.chatError == nil {
                Spacer()
                ProgressView("Opening your chat…")
                Spacer()
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LockedInTheme.canvas.ignoresSafeArea())
        .foregroundStyle(LockedInTheme.ink)
        .font(LockedInTheme.text())
        .navigationTitle(store.chatError == .spaceUnavailable ? "Chat unavailable" : thread.partnerName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if store.chatError == .spaceUnavailable {
                    Text("Chat unavailable").font(.headline)
                } else {
                    HStack(spacing: 8) {
                        PartnerAccountPhoto(store: accountPhotos, scope: .chat(thread.id), name: thread.partnerName,
                            active: isActive && store.canUseChat && store.transcript != nil, size: 30, refreshes: true)
                        Text(thread.partnerName).font(.headline).lineLimit(1)
                    }
                    .accessibilityAddTraits(.isHeader)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refreshChat() } }
                    if !sample {
                        Link(destination: LockedInSite.page(thread.webPath)) {
                            Label("Open on the web", systemImage: "arrow.up.right")
                        }
                    }
                    Button("Chat safety", systemImage: "hand.raised") { safety = .chat }
                    Button("Block contact", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                        .disabled(!store.canUseChat)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Chat options")
                }
            }
        }
        .confirmationDialog("Block contact?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block contact", role: .destructive) {
                if isActive && store.canUseChat { Task { await store.blockContact() } }
            }
            Button("Keep chat", role: .cancel) {}
        } message: {
            Text(blockContactExplanation)
        }
        .confirmationDialog("Report this message?", isPresented: $confirmReport, titleVisibility: .visible, presenting: reportTarget) { id in
            ForEach(ReportReason.allCases) { reason in
                Button(reason.label) { Task { await store.reportMessage(id, reason: reason) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(sample ? "This is practice. Nothing is sent." : "Choose a reason. Moderators can review the selected message.")
        }
        .alert(pendingLockIn == .request ? "Ask to lock in?" : "Lock in together?",
               isPresented: Binding(get: { pendingLockIn != nil }, set: { if !$0 { pendingLockIn = nil } }),
               presenting: pendingLockIn) { choice in
            Button(choice == .request ? "Send request" : "Yes, lock in") { chooseLockIn(choice) }
            Button("Not yet", role: .cancel) {}
        } message: { _ in
            Text(sample ? "This stays in the sample. Together opens only once you both choose to lock in." :
                    "If you both agree, Together opens, Discovery pauses for both of you, and new invitations stop. You keep your existing chats and plans.")
        }
        .onChange(of: store.lockIn) { _, _ in pendingLockIn = nil; openTogetherFailed = false }
        .onChange(of: phase) { _, next in if next != .active { pendingLockIn = nil } }
        .onChange(of: openSafetyOnEntry, initial: true) { _, open in
            guard open, isActive else { return }
            safety = .manage
            onSafetyOpened()
        }
        .onChange(of: isActive) { _, active in
            if !active { safety = nil; confirmBlock = false }
        }
        .sheet(item: $safety) { entry in
            ChatSafetySheet(store: store, sample: sample, onBackToManage: entry == .manage ? onBackToManage : nil)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: Binding(get: { store.otherReport }, set: { if $0 == nil { store.cancelOtherReport() } })) { report in
            OtherReportSheet(store: store, report: report, sample: sample)
        }
    }

    @ViewBuilder private var lockInPanel: some View {
        if store.lockIn != nil || store.lockInError != nil || store.isChoosingLockIn {
            VStack(alignment: .leading, spacing: 4) {
                switch store.lockIn {
                case .available:
                    Button("Ask to lock in") { pendingLockIn = .request }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                case .requested(let id):
                    Text("Lock in together").font(LockedInTheme.title(22, relativeTo: .title2))
                    Label("You chose to lock in", systemImage: "checkmark.circle")
                    Label("Waiting for their choice", systemImage: "clock")
                    Text("You’ve asked to lock in. You can keep chatting while they decide.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    Button("Withdraw request") { chooseLockIn(.withdraw(id)) }
                        .font(.subheadline).frame(minHeight: 44)
                    if sample {
                        Button("Simulate Sam choosing Lock In") { Task { await store.simulateSamplePartnerLockIn() } }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                case .received(let id):
                    Text("Lock in together").font(LockedInTheme.title(22, relativeTo: .title2))
                    Label("\(thread.partnerName) chose to lock in", systemImage: "checkmark.circle")
                    Label("Waiting for your choice", systemImage: "clock")
                    Text("You can keep chatting either way.").font(.footnote).foregroundStyle(LockedInTheme.muted)
                    VStack(alignment: .leading) { incomingLockInActions(id) }
                case .locked:
                    Label("Just the two of you", systemImage: "heart.fill")
                        .font(LockedInTheme.title(20, relativeTo: .headline))
                        .foregroundStyle(LockedInTheme.accent)
                    Button(openingTogether ? "Opening Together…" : "Open Together") {
                        openingTogether = true
                        openTogetherFailed = false
                        Task {
                            openTogetherFailed = !(await onOpenTogether(thread.id))
                            openingTogether = false
                        }
                    }
                    .font(LockedInTheme.text(14, relativeTo: .subheadline, strong: true)).frame(minHeight: 44)
                    .disabled(openingTogether)
                    if openTogetherFailed {
                        Text("Couldn’t open Together from this chat. Try again in a moment.")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    }
                case nil: EmptyView()
                }
                if let failure = store.lockInError {
                    Text(failure.copy).font(.footnote).foregroundStyle(LockedInTheme.muted)
                    Button("Refresh Lock In") { Task { await store.refreshChat() } }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                if store.isChoosingLockIn { ProgressView("Saving your choice…").font(.footnote) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 560, alignment: .leading)
            .background(store.lockIn == .locked ? LockedInTheme.peach : LockedInTheme.blush, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16).padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .center)
            .disabled(store.isChoosingLockIn || !store.canUseChat)
        }
    }

    @ViewBuilder private func incomingLockInActions(_ id: UUID) -> some View {
        Button("Choose to lock in") { pendingLockIn = .confirm(id) }
            .buttonStyle(LockedInPrimary())
        Button("Not now") { chooseLockIn(.pass(id)) }
            .font(.subheadline).frame(minHeight: 44)
    }

    private func chooseLockIn(_ choice: DirectLockInChoice) {
        Task { await store.chooseLockIn(choice, in: thread.id) }
    }

    private func history(_ page: ChatPage) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if page.nextCursor != nil {
                        Button("Load earlier messages") {
                            let anchor = page.items.first?.id
                            Task {
                                await store.loadOlderMessages()
                                if let anchor { proxy.scrollTo(anchor, anchor: .top) }
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                        .disabled(store.isLoadingChat)
                    }
                    if page.items.isEmpty {
                        Text("Say hello when you’re ready.")
                            .foregroundStyle(LockedInTheme.muted).padding(.vertical, 24)
                    }
                    ForEach(page.items) { bubble($0).id($0.id) }
                    Color.clear.frame(height: 1).id("latest-message")
                        .onAppear { followsLatest = true }
                        .onDisappear { followsLatest = false }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .refreshable { await store.refreshChat() }
            .onChange(of: page.items.last?.id, initial: true) { previous, next in
                if next != nil && (previous == nil || followsLatest || page.items.last?.author == .me) {
                    proxy.scrollTo("latest-message", anchor: .bottom)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !followsLatest, !page.items.isEmpty {
                    Button {
                        proxy.scrollTo("latest-message", anchor: .bottom)
                    } label: {
                        Label("Jump to latest", systemImage: "arrow.down")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(LockedInTheme.paper, in: .capsule)
                    }
                    .padding(.trailing, 16).padding(.bottom, 8)
                }
            }
        }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        let mine = message.author == .me
        return HStack(alignment: .bottom, spacing: 6) {
            if mine { Spacer(minLength: 42) }
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: mine ? "You" : thread.partnerName)
                    .font(.caption.weight(.semibold)).foregroundStyle(LockedInTheme.muted)
                Text(verbatim: message.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(mine ? LockedInTheme.blush : store.lockIn == .locked ? LockedInTheme.peach : LockedInTheme.paper,
                        in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: mine ? 18 : 6,
                                                   bottomTrailingRadius: mine ? 6 : 18, topTrailingRadius: 18))
            .accessibilityElement(children: .combine)
            if !mine {
                Button {
                    reportTarget = message.id
                    confirmReport = true
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Report message")
                }
                .buttonStyle(.plain)
                .foregroundStyle(LockedInTheme.muted)
                .disabled(!store.canUseChat)
                Spacer(minLength: 6)
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Write a message", text: $store.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(10)
                    .frame(minHeight: 44)
                    .background(LockedInTheme.canvas, in: .rect(cornerRadius: 12))
                    .disabled(store.isSending)
                Button { Task { await store.sendDraft() } } label: {
                    if store.isSending {
                        ProgressView().frame(width: 44, height: 44).accessibilityLabel("Sending")
                    } else {
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                            .frame(width: 44, height: 44).accessibilityLabel("Send message")
                    }
                }
                .disabled(!store.canSend)
            }
            if MessageText.trimmed(store.draft).utf16.count > MessageText.limit {
                Text("Keep your message to 2,000 characters.").font(.footnote).foregroundStyle(LockedInTheme.accent)
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(LockedInTheme.paper)
        .overlay(alignment: .top) { Divider().allowsHitTesting(false) }
    }

    private func chatError(_ error: LockedInError) -> some View {
        HStack(spacing: 10) {
            Text(error == .spaceUnavailable ? "This chat isn’t available anymore." : error.copy)
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            Spacer()
            if error != .spaceUnavailable {
                Button("Refresh") { Task { await store.refreshChat() } }
                    .font(.footnote.weight(.semibold)).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
    }
}

private let blockContactExplanation =
    "This stops chat. It doesn’t end Together or erase sent messages. Unblocking won’t reopen this chat."

private struct ChatSafetySheet: View {
    let store: InboxStore
    let sample: Bool
    let onBackToManage: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var confirmBlock = false

    var body: some View {
        WorkspacePage {
            Text("Chat safety").font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
            if sample {
                Text("Sample chat · Nothing is sent").font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Report a message").font(.headline)
                Text("Tap ⋯ next to a message you received, then choose a reason.")
                    .foregroundStyle(LockedInTheme.muted)
                Button("Show messages") { dismiss() }.frame(minHeight: 44)
            }
            .lockedInCard()
            Button("Block contact", role: .destructive) { confirmBlock = true }
                .foregroundStyle(LockedInTheme.accent)
                .frame(minHeight: 44)
                .disabled(!store.canUseChat)
            if let onBackToManage {
                Button("Back to Manage Together") {
                    dismiss()
                    onBackToManage()
                }
                .frame(minHeight: 44)
            } else {
                Button("Done") { dismiss() }.frame(minHeight: 44)
            }
        }
        .confirmationDialog("Block contact?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block contact", role: .destructive) {
                guard phase == .active, store.canUseChat else { return }
                dismiss()
                Task { await store.blockContact() }
            }
            Button("Keep chat", role: .cancel) {}
        } message: {
            Text(blockContactExplanation)
        }
    }
}

private struct OtherReportSheet: View {
    let store: InboxStore
    let report: InboxStore.OtherReport
    let sample: Bool
    @Environment(\.scenePhase) private var phase
    @State private var detail = ""
    @State private var triedToSend = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Add an explanation", text: $detail, axis: .vertical)
                        .accessibilityLabel("What happened? (optional)")
                        .lineLimit(4...8)
                        .disabled(store.isSubmittingOtherReport)
                } header: {
                    Text("What happened? (optional)")
                } footer: {
                    Text(sample ? "This is practice. Nothing is sent." :
                        "Moderators can review your explanation and the message you selected.")
                }
                if ReportDetail.normalized(detail) == nil {
                    Text("Keep your explanation to 1,000 characters and remove any unsupported characters.")
                        .font(.footnote).foregroundStyle(LockedInTheme.accent)
                }
                if triedToSend, let error = store.chatError {
                    Text(error.copy).font(.footnote).foregroundStyle(LockedInTheme.accent)
                }
                Section {
                    Button {
                        let explanation = detail
                        triedToSend = true
                        Task { await store.submitOtherReport(report, detail: explanation) }
                    } label: {
                        if store.isSubmittingOtherReport {
                            ProgressView("Sending report…")
                        } else {
                            Text("Send report").fontWeight(.semibold)
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(!store.canUseChat || ReportDetail.normalized(detail) == nil)
                }
            }
            .opacity(phase == .active ? 1 : 0)
            .accessibilityHidden(phase != .active)
            .allowsHitTesting(phase == .active)
            .scrollContentBackground(.hidden)
            .background(LockedInTheme.canvas)
            .navigationTitle("Report message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.cancelOtherReport() }
                        .disabled(store.isSubmittingOtherReport)
                }
            }
        }
        .interactiveDismissDisabled(store.isSubmittingOtherReport)
    }
}

private extension InboxThread {
    var webPath: String {
        switch id {
        case .shared(let conversation): "/messages/\(conversation.uuidString.lowercased())"
        case .discovery(let connection): "/connections/\(connection.uuidString.lowercased())"
        }
    }
}

extension ReportReason {
    var label: String {
        switch self {
        case .harassment: "Harassment"
        case .impersonation: "Impersonation"
        case .spam: "Spam"
        case .other: "Other"
        }
    }
}

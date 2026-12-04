import LockedInKit
import SwiftUI

struct ChatView: View {
    @Bindable var store: InboxStore
    let thread: InboxThread
    let sample: Bool
    @State private var followsLatest = true
    @State private var confirmBlock = false
    @State private var confirmReport = false
    @State private var reportTarget: UUID?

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
        .navigationTitle(store.chatError == .spaceUnavailable ? "Chat unavailable" : thread.partnerName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refreshChat() } }
                    if !sample {
                        Link(destination: LockedInSite.page(thread.webPath)) {
                            Label("Open on the web", systemImage: "arrow.up.right")
                        }
                    }
                    Button("Block contact", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                        .disabled(!store.canUseChat)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Chat options")
                }
            }
        }
        .confirmationDialog("Block contact?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block contact", role: .destructive) { Task { await store.blockContact() } }
            Button("Keep chat", role: .cancel) {}
        } message: {
            Text("This stops chat. It doesn’t end Together or erase sent messages. Unblocking won’t reopen this chat.")
        }
        .confirmationDialog("Report this message?", isPresented: $confirmReport, titleVisibility: .visible, presenting: reportTarget) { id in
            ForEach(ReportReason.allCases) { reason in
                Button(reason.label) { Task { await store.reportMessage(id, reason: reason) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(sample ? "This is practice. Nothing is sent." : "Choose a reason. Moderators can review the selected message.")
        }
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
            .background(mine ? LockedInTheme.blush : LockedInTheme.paper, in: .rect(cornerRadius: 16))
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

private extension InboxThread {
    var webPath: String {
        switch id {
        case .shared(let conversation): "/messages/\(conversation.uuidString.lowercased())"
        case .discovery(let connection): "/connections/\(connection.uuidString.lowercased())"
        }
    }
}

private extension ReportReason {
    var label: String {
        switch self {
        case .harassment: "Harassment"
        case .impersonation: "Impersonation"
        case .spam: "Spam"
        case .other: "Other"
        }
    }
}

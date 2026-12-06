import LockedInKit
import SwiftUI

struct InboxView: View {
    let store: InboxStore
    let sample: Bool
    let isActive: Bool
    let safetyTarget: ChatKey?
    let onInvite: (() -> Void)?
    let onSafetyOpened: (ChatKey) -> Void
    let onBackToManage: (ChatKey) -> Void
    let onOpenTogether: (ChatKey) async -> Bool

    private struct Focus: Hashable {
        let visible: Bool
        let conversation: ChatKey?
    }

    var body: some View {
        NavigationStack {
            WorkspacePage {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Inbox").font(LockedInTheme.title()).accessibilityAddTraits(.isHeader)
                    Text(sample ? "Sample space · Only on this device" : "Pick up where you left off.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if let notice = store.listNotice {
                    Text(sample ? "Contact blocked in this sample." : notice).foregroundStyle(LockedInTheme.accent)
                }
                if let onInvite {
                    Button(action: onInvite) {
                        Label("Invite someone", systemImage: "envelope")
                    }
                    .buttonStyle(LockedInPrimary())
                }
                if !sample {
                    Link(destination: LockedInSite.page("/connections")) {
                        Label("Review invitations on the web", systemImage: "envelope")
                            .frame(minHeight: 44, alignment: .leading)
                            .lockedInCard(surface: LockedInTheme.peach)
                    }
                }
                Text("Messages").font(LockedInTheme.title(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                threadList
            }
            .refreshable { await store.refreshInbox() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: selectedKey) { key in
                if let selected = store.selected, selected.id == key {
                    ChatView(store: store, thread: selected, sample: sample, isActive: isActive,
                             openSafetyOnEntry: isActive && safetyTarget == key,
                             onSafetyOpened: { onSafetyOpened(key) }, onBackToManage: { onBackToManage(key) },
                             onOpenTogether: onOpenTogether)
                    .id(key)
                }
            }
        }
        .onChange(of: isActive, initial: true) { _, visible in store.setVisible(visible) }
        .task(id: Focus(visible: isActive, conversation: store.selected?.id)) {
            guard isActive else { return }
            store.setVisible(true)
            guard let key = store.selected?.id else {
                await store.refreshInbox()
                return
            }
            await store.refreshChat()
            guard !sample else { return }
            while !Task.isCancelled, store.selected?.id == key {
                do { try await Task.sleep(for: .seconds(15)) }
                catch { return }
                guard store.selected?.id == key else { return }
                await store.refreshChat()
            }
        }
    }

    private var selectedKey: Binding<ChatKey?> {
        Binding(get: { store.selected?.id }, set: { if $0 == nil { store.closeThread() } })
    }

    @ViewBuilder private var threadList: some View {
        if let error = store.listError {
            retry(error == .spaceUnavailable ? "Conversations aren’t available right now." : error.copy)
        } else if store.listing?.isPartial == true {
            retry("Some conversations couldn’t load.")
        }
        if let page = store.listing {
            if page.threads.isEmpty && !page.isPartial && page.nextCursor == nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No conversations yet.").font(.system(.title2, design: .serif))
                    Text("When someone accepts your invite, their chat appears here.")
                        .foregroundStyle(LockedInTheme.muted)
                    Button("Check for chats") { Task { await store.refreshInbox() } }
                        .frame(minHeight: 44, alignment: .leading)
                        .disabled(store.isLoadingInbox)
                }
                .lockedInCard()
            }
            VStack(spacing: 10) {
                ForEach(page.threads) { row in
                    Button { store.open(row) } label: { threadRow(row) }
                        .buttonStyle(.plain)
                }
            }
            if page.nextCursor != nil {
                Button("Load more conversations") { Task { await store.loadMoreThreads() } }
                    .frame(minHeight: 44, alignment: .leading)
                    .disabled(store.isLoadingInbox)
            }
        } else if store.listError == nil {
            ProgressView("Opening your conversations…")
        }
    }

    private func retry(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message).foregroundStyle(LockedInTheme.muted)
            Button("Try again") { Task { await store.refreshInbox() } }
                .frame(minHeight: 44, alignment: .leading)
                .disabled(store.isLoadingInbox)
        }
    }

    private func threadRow(_ thread: InboxThread) -> some View {
        HStack(spacing: 14) {
            Text(String(thread.partnerName.prefix(1)).uppercased())
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(LockedInTheme.blush, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: thread.partnerName).font(.headline)
                Text(thread.source.label).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(LockedInTheme.accent)
                .accessibilityHidden(true)
        }
        .lockedInCard()
        .accessibilityElement(children: .combine)
    }
}

private extension InboxThread.Source {
    var label: String {
        switch self {
        case .together: "Together"
        case .direct: "Direct invitation"
        case .discovery: "Discover"
        }
    }
}

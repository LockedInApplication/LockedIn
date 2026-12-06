import LockedInKit
import SwiftUI

enum TogetherSettingsLink {
    static let discovery = "/discover/profile#discovery-visibility"
    static let reporting = "/profile#together-reporting"
}

struct ManageTogetherView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let visible: Bool
    let onInbox: () -> Void
    let onChatSafety: (InboxThread) -> Void
    let onDiscoveryVisibility: (() -> Void)?

    private var linkedChat: InboxThread? {
        guard let pair = store.overview?.relationship, pair.id == relationshipID,
              let id = store.overview?.togetherChatID, store.inbox?.canOpen(.shared(id)) == true else { return nil }
        return .init(id: .shared(id), partnerName: pair.partner.messagingDisplayName ?? "Your partner", source: .together)
    }

    private var confirmation: Binding<LeaveTogetherConfirmation?> {
        Binding(get: {
            guard visible, store.leaveConfirmation?.relationshipID == relationshipID else { return nil }
            return store.leaveConfirmation
        }, set: {
            if $0 == nil, store.leaveConfirmation?.relationshipID == relationshipID { store.cancelLeaveTogether() }
        })
    }

    var body: some View {
        WorkspacePage {
            if visible && store.canManageTogether(in: relationshipID) {
                Text("Manage Together").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Your participation is always voluntary.").font(.system(.title2, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    Text("You can leave Together at any time.").foregroundStyle(LockedInTheme.muted)
                    if store.isLeavingTogether {
                        ProgressView("Leaving Together…")
                    } else {
                        Button("Leave Together", role: .destructive) { store.beginLeaveTogether(in: relationshipID) }
                            .font(.headline)
                            .frame(minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 14)
                            .foregroundStyle(LockedInTheme.accent)
                            .background(LockedInTheme.blush, in: .rect(cornerRadius: 11))
                            .buttonStyle(.plain)
                            .disabled(store.isBusy)
                    }
                    if let issue = store.leaveIssue {
                        Text(issue == .connection || issue == .unexpectedResponse
                             ? "Couldn’t confirm whether you left. Refresh to check before trying again." : issue.copy)
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                        Button("Refresh Together") { Task { await store.refresh() } }.frame(minHeight: 44)
                    }
                }
                .lockedInCard()
                shortcuts.disabled(store.isLeavingTogether)
            }
        }
        .navigationTitle("Manage Together")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: confirmation) { pending in
            LeaveTogetherSheet(store: store, pending: pending)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: visible) { _, active in if !active { store.cancelLeaveTogether() } }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where other things live").font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            if let linkedChat {
                Button { onChatSafety(linkedChat) } label: {
                    ManageTogetherRow(title: "Chat safety", detail: "Block a contact or learn how to report a message.",
                                      icon: "bubble.left")
                }
                .buttonStyle(.plain)
            } else {
                Button(action: onInbox) {
                    ManageTogetherRow(title: "Open Inbox", detail: "Block or report from the chat you want to manage.", icon: "envelope")
                }
                .buttonStyle(.plain)
            }
            if let onDiscoveryVisibility {
                Button(action: onDiscoveryVisibility) {
                    ManageTogetherRow(title: "Discovery visibility", detail: "Check who can see your Discovery profile.", icon: "safari")
                }
                .buttonStyle(.plain)
            } else {
                webShortcut("Discovery visibility", detail: "Check who can see your Discovery profile.",
                            icon: "safari", path: TogetherSettingsLink.discovery)
            }
            webShortcut("Together reporting", detail: "See what we count or opt out privately.",
                        icon: "checkmark.shield", path: TogetherSettingsLink.reporting)
        }
    }

    @ViewBuilder private func webShortcut(_ title: String, detail: String, icon: String, path: String) -> some View {
        let row = ManageTogetherRow(title: title, detail: detail, icon: icon, external: true)
        if store.isSample {
            row.opacity(0.65).accessibilityHint("Available on the web when signed in")
        } else {
            Link(destination: LockedInSite.page(path)) { row }
                .buttonStyle(.plain)
                .accessibilityHint("Opens on the web")
        }
    }
}

private struct LeaveTogetherSheet: View {
    let store: LockedInStore
    let pending: LeaveTogetherConfirmation

    var body: some View {
        WorkspacePage {
            Text("Leave Together?").font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("Leaving ends Together for both of you. You’ll both lose access to this space, its plans and memories, and any chat linked to it. Your other chats stay open. Neither profile becomes visible in Discovery automatically.")
                .foregroundStyle(LockedInTheme.muted)
            if store.isSample {
                Text("This only leaves the sample space.").font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            VStack(spacing: 10) {
                Button("Leave Together", role: .destructive) {
                    Task { await store.confirmLeaveTogether(pending) }
                }
                .buttonStyle(LockedInPrimary())
                .disabled(store.isBusy || store.leaveConfirmation != pending)
                Button("Stay in Together") { store.cancelLeaveTogether() }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(LockedInTheme.ink)
                    .background(LockedInTheme.paper, in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(LockedInTheme.rule).allowsHitTesting(false))
                    .buttonStyle(.plain)
            }
        }
    }
}

private struct ManageTogetherRow: View {
    let title: String
    let detail: String
    let icon: String
    var external = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(LockedInTheme.accent)
                .frame(width: 38, height: 38)
                .background(LockedInTheme.blush, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(LockedInTheme.ink)
                Text(detail).font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Spacer(minLength: 6)
            Image(systemName: external ? "arrow.up.right" : "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
        }
        .lockedInCard()
        .accessibilityElement(children: .combine)
    }
}

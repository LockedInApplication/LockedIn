import LockedInKit
import SwiftUI

enum CheckInPage: Hashable { case current, topics, past }

struct CheckInsView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let page: CheckInPage
    let visible: Bool
    let onTop: Bool
    let onBack: () -> Void

    @State private var pendingPack: CheckInPack?
    @State private var confirmChoice = false

    private var heading: String {
        switch page {
        case .current: "Check-ins"
        case .topics: "Choose a topic"
        case .past: "Past check-ins"
        }
    }
    private var partner: String { store.overview?.relationship?.partner.name ?? "your partner" }

    var body: some View {
        WorkspacePage {
            if visible, store.overview?.relationship?.id == relationshipID {
                pageTitle(heading)
                if store.isSample {
                    Label("Sample check-in · Only on this device", systemImage: "lock")
                        .font(.footnote.weight(.medium)).foregroundStyle(LockedInTheme.muted)
                }
                if let issue = store.checkInIssue {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(issue == .connection || issue == .unexpectedResponse
                             ? "Couldn’t confirm that change. Refresh to see what was saved." : issue.copy)
                            .foregroundStyle(LockedInTheme.muted)
                        Button("Refresh check-in") { Task { await store.refresh() } }.frame(minHeight: 44)
                    }
                    .lockedInCard()
                }
                if let workspace = store.checkIns {
                    switch page {
                    case .current: current(workspace)
                    case .topics: topics(workspace)
                    case .past: history(workspace)
                    }
                } else if store.isBusy { ProgressView("Opening check-ins…") }
                else if store.checkInIssue == nil {
                    Text("Check-ins aren’t available in this space right now.").foregroundStyle(LockedInTheme.muted)
                    Button("Try again") { Task { await store.refresh() } }.frame(minHeight: 44)
                }
            }
        }
        .navigationTitle(heading)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: visible && onTop) {
            if visible, onTop, !store.isSample { await store.refresh() }
        }
        .refreshable { await store.refresh() }
        .alert("Suggest this check-in?", isPresented: $confirmChoice, presenting: pendingPack) { topic in
            Button("Cancel", role: .cancel) {}
            Button("Suggest topic") { choose(.choose(topic.key)) }
        } message: { topic in
            Text("“\(topic.title)” starts only if your choices meet. Your answers begin privately.")
        }
        .onChange(of: visible) { _, active in if !active { pendingPack = nil; confirmChoice = false } }
    }

    @ViewBuilder private func current(_ workspace: CheckInWorkspace) -> some View {
        if let session = workspace.session {
            switch session.step {
            case .answer:
                ReflectionForm(store: store, session: session, relationshipID: relationshipID).id(session.id)
            case .waitForAnswers:
                waiting("Your reflection is saved.", detail: "\(partner) can answer when they’re ready. Your answers are still private.")
                if store.isSample { simulate("Have Sam answer (sample)") }
            case .review:
                if let response = session.ownResponse {
                    CheckInRevealReview(store: store, session: session, response: response, relationshipID: relationshipID)
                }
            case .waitForConsent:
                waiting("You chose what to reveal.", detail: "The comparison opens only after \(partner) consents too.")
                if store.isSample { simulate("Have Sam consent (sample)") }
            case .shared:
                Text("Where you are now").font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
                Text("This is a snapshot of the answers you both chose to share, not a score.")
                    .foregroundStyle(LockedInTheme.muted)
                SharedCheckIn(items: session.comparison, partner: partner)
                chooseLink("Choose another check-in")
                NavigationLink("Open Plans", value: TogetherRoute.plans(relationshipID)).frame(minHeight: 44)
            }
        } else {
            Text("Answer on your own. Choose what you share, together.")
                .foregroundStyle(LockedInTheme.muted)
            chooseLink("Choose a check-in")
        }
        NavigationLink(value: TogetherRoute.checkIns(relationshipID, .past)) {
            Label("Past check-ins", systemImage: "clock.arrow.circlepath").frame(minHeight: 44)
        }
    }

    private func chooseLink(_ title: String) -> some View {
        NavigationLink(title, value: TogetherRoute.checkIns(relationshipID, .topics))
            .buttonStyle(LockedInPrimary())
    }

    @ViewBuilder private func topics(_ workspace: CheckInWorkspace) -> some View {
        if workspace.canChooseTopic {
            Text("Suggest a topic to \(partner). You’ll each answer privately once your choices meet.")
                .foregroundStyle(LockedInTheme.muted)
            let selection = workspace.conversationSelection
            if selection.partnerChoice.submitted {
                waiting("\(partner) suggested", detail: name(selection.partnerChoice.packKey, in: workspace))
            }
            if selection.ownChoice.submitted {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your choice").font(.headline)
                    Text(name(selection.ownChoice.packKey, in: workspace)).foregroundStyle(LockedInTheme.muted)
                    Button("Withdraw choice") { choose(.withdraw) }
                        .frame(minHeight: 44).disabled(!store.canChangeCheckIn(.withdraw, in: relationshipID))
                }
                .lockedInCard()
                if store.isSample { simulate("Have Sam choose a topic (sample)") }
            }
            ForEach(workspace.conversationPacks) { pack in
                Button {
                    pendingPack = pack
                    confirmChoice = true
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: pack.title).font(.headline).foregroundStyle(LockedInTheme.ink)
                        Text(verbatim: pack.description).font(.subheadline).foregroundStyle(LockedInTheme.muted)
                        Text("\(pack.questionCount) private prompts").font(.caption).foregroundStyle(LockedInTheme.accent)
                    }
                    .lockedInCard()
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .disabled(!store.canChangeCheckIn(.choose(pack.key), in: relationshipID))
            }
            Button("Either works for me") { choose(.choose(nil)) }
                .frame(minHeight: 44).disabled(!store.canChangeCheckIn(.choose(nil), in: relationshipID))
            if store.isUpdatingCheckIn { ProgressView("Saving your choice…") }
        } else {
            Text("Finish your current check-in together before choosing a new topic.")
                .foregroundStyle(LockedInTheme.muted)
            Button("Continue current check-in", action: onBack).buttonStyle(LockedInPrimary())
        }
    }

    @ViewBuilder private func history(_ workspace: CheckInWorkspace) -> some View {
        Text("Only the answers you both chose to share are shown here.")
            .foregroundStyle(LockedInTheme.muted)
        if workspace.checkInHistory.isEmpty {
            Text("No past check-ins yet.").foregroundStyle(LockedInTheme.muted).lockedInCard()
        }
        ForEach(workspace.checkInHistory) { chapter in
            DisclosureGroup {
                SharedCheckIn(items: chapter.alignment, partner: partner).padding(.top, 10)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: chapter.topic).font(.headline)
                    if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(chapter.revealedAt) {
                        Text("Shared \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    } else if let date = try? Date.ISO8601FormatStyle().parse(chapter.revealedAt) {
                        Text("Shared \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.footnote).foregroundStyle(LockedInTheme.muted)
                    }
                }
            }
            .lockedInCard()
        }
    }

    private func name(_ key: String?, in workspace: CheckInWorkspace) -> String {
        guard let key else { return "Either topic" }
        return workspace.conversationPacks.first { $0.key == key }?.title ?? "Unavailable topic"
    }

    private func waiting(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(LockedInTheme.muted)
        }
        .lockedInCard()
    }

    private func choose(_ change: CheckInChange) {
        Task {
            if await store.updateCheckIn(change, in: relationshipID), store.checkIns?.canChooseTopic == false { onBack() }
        }
    }

    private func simulate(_ title: String) -> some View {
        Button(title) {
            Task {
                await store.simulateSampleCheckInPartner()
                if page == .topics, store.checkIns?.canChooseTopic == false { onBack() }
            }
        }
        .frame(minHeight: 44).disabled(store.isBusy)
    }
}

private struct ReflectionForm: View {
    let store: LockedInStore
    let session: CheckInSession
    let relationshipID: UUID

    @State private var answers: [String: String] = [:]
    @State private var sharing: Set<String> = []
    @State private var notes: [String: String] = [:]
    @State private var sharingContext: Set<String> = []

    private var change: CheckInChange? {
        CheckInAnswers(questions: session.questions, answers: answers, shareKeys: sharing,
                       contextNotes: notes, contextShareKeys: sharingContext).map { .save(session.id, $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("MY ANSWERS · PRIVATE")
                .font(.caption.weight(.semibold)).tracking(2).foregroundStyle(LockedInTheme.accent)
            Text(verbatim: session.topic).font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("Answer for yourself. Sharing is off by default.")
                .foregroundStyle(LockedInTheme.muted)
            ForEach(session.questions) { question in questionCard(question) }
            Text("\(sharing.count) of \(session.questions.count) answers selected to share")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            Button {
                guard let change else { return }
                Task { await store.updateCheckIn(change, in: relationshipID) }
            } label: {
                if store.isUpdatingCheckIn { ProgressView("Saving privately…").tint(.white) }
                else { Text("Save my answers privately") }
            }
            .buttonStyle(LockedInPrimary())
            .disabled(change.map { !store.canChangeCheckIn($0, in: relationshipID) } ?? true)
        }
    }

    private func questionCard(_ question: CheckInQuestion) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(verbatim: question.label).font(.headline).accessibilityAddTraits(.isHeader)
            Text(verbatim: question.helper).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            ForEach(question.options) { option in
                let selected = answers[question.key] == option.value
                Button {
                    answers[question.key] = option.value
                } label: {
                    Label(option.label, systemImage: selected ? "largecircle.fill.circle" : "circle")
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Toggle("Include this answer if we both choose to share it", isOn: Binding(
                get: { sharing.contains(question.key) }, set: { checked in
                    if checked { sharing.insert(question.key) }
                    else { sharing.remove(question.key); sharingContext.remove(question.key) }
                }
            ))
            .font(.subheadline)
            DisclosureGroup("Add context (optional)") {
                TextField("What I hope you understand", text: Binding(get: { notes[question.key] ?? "" }, set: { text in
                    notes[question.key] = text
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sharingContext.remove(question.key) }
                }), axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
                if (notes[question.key]?.utf16.count ?? 0) > CheckInAnswers.contextLimit {
                    Text("Keep it to \(CheckInAnswers.contextLimit) characters.").font(.footnote).foregroundStyle(LockedInTheme.accent)
                }
                Toggle("Also reveal this written context", isOn: Binding(
                    get: { sharingContext.contains(question.key) }, set: { checked in
                        if checked { sharingContext.insert(question.key) }
                        else { sharingContext.remove(question.key) }
                    }
                ))
                .font(.subheadline)
                .disabled(!sharing.contains(question.key) || (notes[question.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(.subheadline)
        }
        .lockedInCard()
        .disabled(store.isUpdatingCheckIn)
    }
}

private struct CheckInRevealReview: View {
    let store: LockedInStore
    let session: CheckInSession
    let response: CheckInReflection
    let relationshipID: UUID
    @State private var reviewed: CheckInReflection?
    @State private var confirming = false

    var body: some View {
        let picked = session.questions.filter { response.content.shareKeys.contains($0.key) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Both reflections are ready.").font(.system(.title, design: .serif)).accessibilityAddTraits(.isHeader)
            Text(picked.isEmpty ? "You haven’t selected any answers to compare. You can still continue." :
                    "Only answers you both selected will be compared, after you both consent. Unselected answers stay private.")
                .foregroundStyle(LockedInTheme.muted)
            ForEach(picked) { question in
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: question.label).font(.headline)
                    if let answer = question.options.first(where: { $0.value == response.content.answers[question.key] }) {
                        Text(verbatim: answer.label)
                    }
                    if response.content.contextShareKeys.contains(question.key), let context = response.content.contextNotes[question.key] {
                        Text(verbatim: context).font(.subheadline).foregroundStyle(LockedInTheme.muted)
                    }
                }
                .lockedInCard()
            }
            Button("Review reveal consent") {
                reviewed = response
                confirming = true
            }
            .buttonStyle(LockedInPrimary())
            .disabled(!store.canChangeCheckIn(.consent(session.id, response), in: relationshipID))
            if store.isUpdatingCheckIn { ProgressView("Saving your choice…") }
        }
        .alert("Consent to reveal?", isPresented: $confirming, presenting: reviewed) { choice in
            Button("Not now", role: .cancel) {}
            Button("Consent and continue") {
                Task { await store.updateCheckIn(.consent(session.id, choice), in: relationshipID) }
            }
        } message: { _ in
            Text("The comparison opens only when you’ve both consented. You can’t change your submitted answers after you consent.")
        }
    }
}

private struct SharedCheckIn: View {
    let items: [CheckInComparison]
    let partner: String

    var body: some View {
        if items.isEmpty {
            Text("There are no mutually shared answers in this check-in.").foregroundStyle(LockedInTheme.muted)
                .lockedInCard()
        }
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: 10) {
                Text(item.aligned ? "Shared ground" : "Worth discussing").font(.caption.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                Text(verbatim: item.label).font(.headline)
                answer("You", item.ownAnswer, item.ownContext)
                answer(partner, item.partnerAnswer, item.partnerContext)
            }
            .lockedInCard()
        }
    }

    private func answer(_ name: String, _ answer: String, _ context: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: name).font(.caption.weight(.semibold)).foregroundStyle(LockedInTheme.muted)
            Text(verbatim: answer)
            if let context { Text(verbatim: context).font(.footnote).foregroundStyle(LockedInTheme.muted) }
        }
    }
}

private func pageTitle(_ text: String) -> some View {
    Text(text).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
}

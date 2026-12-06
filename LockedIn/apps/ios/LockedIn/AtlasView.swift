import LockedInKit
import SwiftUI

enum AtlasPage: Hashable {
    case landmarks, word(String), saved(word: String, chapterID: UUID)
}

struct AtlasView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let page: AtlasPage
    let visible: Bool
    let onTop: Bool

    var body: some View {
        WorkspacePage {
            if visible, let atlas = store.atlas, let scope = store.atlasAccessID(in: relationshipID) {
                if let issue = store.atlasIssue {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(issue == .connection || issue == .unexpectedResponse
                             ? "Couldn’t confirm that change. Refresh to see what was saved." : issue.copy)
                        Button("Refresh Atlas") { Task { await store.refresh() } }.frame(minHeight: 44)
                    }
                    .lockedInCard()
                }
                switch page {
                case .landmarks: landmarks(atlas.words)
                case .word(let key):
                    if let word = atlas.word(key) {
                        AtlasLandmarkView(store: store, relationshipID: relationshipID, word: word).id(word.chapter?.id)
                    } else { Text("This landmark isn’t available.") }
                case .saved(let key, let id):
                    SavedAtlasChapterView(store: store, relationshipID: relationshipID, key: key, chapterID: id, scope: scope)
                        .id(scope)
                }
            } else if visible {
                Text("The Atlas of Us").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                if store.isBusy { ProgressView("Opening Atlas…") }
                else {
                    Text("Atlas isn’t available in this space right now.").foregroundStyle(LockedInTheme.muted)
                    Button("Try again") { Task { await store.refresh() } }.frame(minHeight: 44)
                }
            }
        }
        .navigationTitle(page == .landmarks ? "Atlas" : "Atlas chapter")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: visible && onTop) {
            guard visible, onTop, !store.isSample else { return }
            if case .saved = page { return }
            await store.refresh()
        }
        .refreshable { await store.refresh() }
    }

    private func landmarks(_ words: [AtlasWord]) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            atlasKicker("TOGETHER · UNDERSTAND EACH OTHER")
            Text("The Atlas of Us").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("Explore what support, space, and quality time mean to each of you. Start privately, then find wording you both agree on.")
                .foregroundStyle(LockedInTheme.muted)
            if store.isSample {
                Label("Sample Atlas · Only on this device", systemImage: "lock").font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Text("\(words.filter { $0.versionCount > 0 }.count) of \(words.count) landmarks shared")
                .font(.footnote.weight(.medium)).foregroundStyle(LockedInTheme.accent)
            ForEach(words) { word in
                NavigationLink(value: TogetherRoute.atlas(relationshipID, .word(word.key))) {
                    HStack(spacing: 14) {
                        AtlasWordMark(word: word)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: word.title).font(.system(.title3, design: .serif)).foregroundStyle(LockedInTheme.ink)
                            Text(word.chapter?.status == .shared ? "Shared" : word.chapter != nil ? "In progress" : "Unexplored")
                                .font(.footnote).foregroundStyle(LockedInTheme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                    }
                    .lockedInCard()
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct AtlasLandmarkView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let word: AtlasWord
    @State private var confirming = false
    @State private var reviewed: AtlasCandidate?

    private var chapter: AtlasChapter? { word.chapter }
    private var partner: String { chapter?.partner.name ?? store.overview?.relationship?.partner.name ?? "your partner" }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                AtlasWordMark(word: word)
                VStack(alignment: .leading, spacing: 4) {
                    atlasKicker("ATLAS LANDMARK")
                    Text(verbatim: word.title).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                }
            }
            if let chapter {
                if chapter.status == .shared {
                    sharedChapter(chapter)
                } else if let own = chapter.ownResponse {
                    if let peer = chapter.partner.response {
                        discovery(chapter, own: own, peer: peer)
                        if chapter.bothUnderstood { sharedBuilder(chapter).id(chapter.candidateVersion) }
                    } else {
                        notice("Your meaning is saved.", detail: "Neither answer opens until \(partner) adds their private meaning.")
                        if store.isSample { simulate("Have Sam add a meaning (sample)") }
                    }
                } else {
                    AtlasPrivateMeaning(store: store, relationshipID: relationshipID, word: word, chapterID: chapter.id)
                }
            } else {
                Text(verbatim: word.description).foregroundStyle(LockedInTheme.muted)
                notice("Start with your own meaning.", detail: "Neither meaning opens until both are ready. A shared chapter needs two approvals.")
                primary("Explore \(word.title)", .start)
            }
            if let history = word.previousDefinitions, !history.isEmpty {
                atlasHeading("Earlier chapters")
                ForEach(history) { item in
                    NavigationLink(value: TogetherRoute.atlas(relationshipID, .saved(word: word.key, chapterID: item.id))) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(atlasDate(item.sharedAt).map { "Shared \($0)" } ?? "Saved chapter").font(.headline)
                            if let definition = item.definition { Text(verbatim: definition).lineLimit(3).foregroundStyle(LockedInTheme.muted) }
                        }
                        .lockedInCard()
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
            if store.isUpdatingAtlas { ProgressView("Saving to Atlas…") }
        }
        .alert("Approve this exact wording?", isPresented: $confirming, presenting: reviewed) { draft in
            Button("Not now", role: .cancel) {}
            Button("Approve wording") { run(.approve(draft)) }
        } message: { draft in
            Text("Your approval is for version \(draft.version). Both people must approve the same version before it becomes a shared chapter.")
        }
    }

    private func sharedChapter(_ chapter: AtlasChapter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            atlasKicker("A SHARED LANDMARK")
            atlasHeading("For us, \(word.title.lowercased()) means…")
            Text(verbatim: chapter.sharedDefinition ?? "No shared wording was saved.").font(.title3)
            Text("You can keep this chapter and explore the word again whenever life changes.")
                .foregroundStyle(LockedInTheme.muted)
            NavigationLink("Open saved chapter", value: TogetherRoute.atlas(relationshipID, .saved(word: word.key, chapterID: chapter.id)))
                .frame(minHeight: 44)
            secondary("Explore a new chapter", .start)
        }
        .lockedInCard()
    }

    private func discovery(_ chapter: AtlasChapter, own: AtlasResponse, peer: AtlasResponse) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            atlasHeading("Two meanings discovered")
            AtlasMeaningCard(title: "What you mean", response: own)
            AtlasMeaningCard(title: "What \(partner) means", response: peer)
            atlasHeading("Did you feel understood?")
            if chapter.canCheckUnderstanding, own.canSummarize {
                if own.heardStatus == .almost || own.heardStatus == .missing {
                    Text("\(partner) asked you to try again. Think about what was most important to them.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                form("What you heard from \(partner)", button: "Send understanding check", initial: own.heardSummary ?? "",
                     sample: "You want time to talk without rushing to a solution.", action: AtlasAction.heard)
            } else {
                AtlasHeardCard(title: "What you heard from \(partner)", response: own,
                               confirmed: "\(partner) felt understood.")
            }
            if chapter.canCheckUnderstanding, let summary = peer.heardSummary, peer.heardStatus == .pending {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What \(partner) heard from you").font(.headline)
                    Text(verbatim: summary)
                    Text("Does this capture what you meant?").foregroundStyle(LockedInTheme.muted)
                    secondary("Yes, that’s it", .confirm(responseID: peer.id, summary: summary, status: .confirmed))
                    secondary("Almost", .confirm(responseID: peer.id, summary: summary, status: .almost))
                    secondary("Something’s missing", .confirm(responseID: peer.id, summary: summary, status: .missing))
                }
                .lockedInCard()
            } else {
                AtlasHeardCard(title: "What \(partner) heard from you", response: peer, confirmed: "You confirmed this.")
            }
            if store.isSample, chapter.canCheckUnderstanding, !chapter.bothUnderstood,
               own.heardStatus == .pending || peer.heardStatus == .almost || peer.heardStatus == .missing {
                simulate("Have Sam check and summarize (sample)")
            }
            if !chapter.bothUnderstood {
                Text("The next step opens after you both confirm you feel understood.").foregroundStyle(LockedInTheme.muted)
            }
        }
    }

    @ViewBuilder private func sharedBuilder(_ chapter: AtlasChapter) -> some View {
        if let own = chapter.ownProposal, let peer = chapter.partnerProposal {
            atlasHeading("Two possible wordings")
            Text("Neither is the default. You can choose one wording, write a blend, or keep both.")
                .foregroundStyle(LockedInTheme.muted)
            ForEach([own, peer]) { proposal in
                VStack(alignment: .leading, spacing: 7) {
                    Text(proposal.proposedByCurrentUser ? "Your wording" : "\(proposal.proposedByName)’s wording").font(.headline)
                    Text(verbatim: proposal.definition)
                    if chapter.status == .choosing, chapter.ownSelection == nil {
                        secondary("Choose this wording", .choose(.proposal(proposal.id)))
                    }
                }
                .lockedInCard()
            }
            switch chapter.status {
            case .choosing:
                if chapter.ownSelection == nil {
                    primary("Build a blended version", .choose(.blend))
                    secondary("Keep both meanings together", .choose(.keepBoth))
                } else {
                    notice("Your choice is saved.", detail: "Waiting for \(partner) to choose independently.")
                    if store.isSample { simulate("Have Sam make a choice (sample)") }
                }
            case .resolving:
                form("Write a blend", button: "Offer this blend", limit: AtlasText.draftLimit) {
                    .resolve(.blend, version: chapter.candidateVersion, wording: $0)
                }
                let paired = [own.definition, peer.definition].joined(separator: "\n\n—and—\n\n")
                if AtlasText.clean(paired, limit: AtlasText.draftLimit) != nil {
                    secondary("Keep both as a paired definition", .resolve(.paired, version: chapter.candidateVersion, wording: paired))
                } else {
                    Text("Both originals are above. Write a shorter blend to fit the draft limit.").foregroundStyle(LockedInTheme.muted)
                }
            case .proposed:
                if let draft = chapter.candidate { finalDraft(draft, chapter: chapter) }
            default:
                EmptyView()
            }
        } else if let own = chapter.ownProposal {
            notice("Your proposal is saved.", detail: "You’ll see both wordings after \(partner) writes theirs.")
            Text(verbatim: own.definition).lockedInCard()
            if store.isSample { simulate("Have Sam write a proposal (sample)") }
        } else {
            atlasHeading("Write your own proposal")
            Text("\(partner) writes separately. You’ll see both versions before choosing.").foregroundStyle(LockedInTheme.muted)
            form("One possible shared definition", button: "Save my proposal",
                 sample: "We can listen first, then ask what would help.", action: AtlasAction.propose)
        }
    }

    private func finalDraft(_ draft: AtlasCandidate, chapter: AtlasChapter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            atlasKicker("FINAL DRAFT · VERSION \(draft.version)")
            atlasHeading("Does this wording belong to both of you?")
            Text(verbatim: draft.definition).font(.title3)
            Text("You: \(chapter.ownFinalApproval ? "approved" : "not yet approved")")
                .foregroundStyle(LockedInTheme.muted)
            Text("\(partner): \(chapter.partnerFinalApproval ? "approved" : "not yet approved")")
                .foregroundStyle(LockedInTheme.muted)
            if !chapter.ownFinalApproval {
                Button("Approve this exact wording") {
                    reviewed = draft
                    confirming = true
                }
                .buttonStyle(LockedInPrimary())
                .disabled(!can(.approve(draft)))
            } else if store.isSample { simulate("Have Sam approve this version (sample)") }
            DisclosureGroup("Suggest a revision") {
                Text("A revision creates a new version. You’ll each need to approve again.")
                    .foregroundStyle(LockedInTheme.muted).padding(.vertical, 8)
                form("Revised wording", button: "Offer revised wording", initial: draft.definition, limit: AtlasText.draftLimit) {
                    .resolve(.revision, version: draft.version, wording: $0)
                }
            }
        }
        .lockedInCard()
    }

    private func form(_ label: String, button: String, initial: String = "", limit: Int = AtlasText.promptLimit, sample: String? = nil,
                      action: @escaping (String) -> AtlasAction) -> some View {
        AtlasTextForm(label: label, button: button, initial: initial, limit: limit, sample: store.isSample ? sample : nil,
                      action: action, can: can, submit: run)
    }

    private func can(_ action: AtlasAction) -> Bool {
        store.canChangeAtlas(action, key: word.key, chapterID: chapter?.id, in: relationshipID)
    }

    private func run(_ action: AtlasAction) {
        Task { await store.updateAtlas(action, key: word.key, chapterID: chapter?.id, in: relationshipID) }
    }

    private func primary(_ title: String, _ action: AtlasAction) -> some View {
        Button(title) { run(action) }.buttonStyle(LockedInPrimary()).disabled(!can(action))
    }

    private func secondary(_ title: String, _ action: AtlasAction) -> some View {
        Button(title) { run(action) }.frame(minHeight: 44, alignment: .leading).disabled(!can(action))
    }

    private func simulate(_ title: String) -> some View {
        Button(title) { Task { await store.simulateSampleAtlasPartner(key: word.key) } }
            .frame(minHeight: 44).disabled(store.isBusy)
    }

    private func notice(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            atlasHeading(title)
            Text(detail).foregroundStyle(LockedInTheme.muted)
        }
        .lockedInCard()
    }
}

private struct AtlasPrivateMeaning: View {
    let store: LockedInStore
    let relationshipID: UUID
    let word: AtlasWord
    let chapterID: UUID

    @State private var definition = ""
    @State private var example = ""
    @State private var notMeaning = ""

    private var meaning: AtlasMeaning? { .init(definition: definition, example: example, notMeaning: notMeaning) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            atlasKicker("PRIVATE · ONLY YOU CAN SEE THIS")
            atlasHeading("What does \(word.title.lowercased()) mean to you?")
            atlasInput("In my words", text: $definition)
            Text(verbatim: word.mysteryPrompt).font(.subheadline).foregroundStyle(LockedInTheme.muted)
            atlasInput("A moment that shows it", text: $example)
            atlasInput("What it is not", text: $notMeaning)
            if store.isSample {
                Button("Fill with sample meanings") {
                    definition = "Listening before we try to fix things."
                    example = "We took a quiet walk after a long day."
                    notMeaning = "It is not guessing what I need."
                }
                .frame(minHeight: 44, alignment: .leading)
            }
            Text("Each answer needs at least 8 characters. Your meaning opens to your partner only after they save theirs.")
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            Button("Save my meaning privately") {
                guard let meaning else { return }
                Task { await store.updateAtlas(.meaning(meaning), key: word.key, chapterID: chapterID, in: relationshipID) }
            }
            .buttonStyle(LockedInPrimary())
            .disabled(meaning.map { !store.canChangeAtlas(.meaning($0), key: word.key, chapterID: chapterID,
                                                          in: relationshipID) } ?? true)
        }
        .lockedInCard()
        .disabled(store.isUpdatingAtlas)
    }
}

private struct AtlasTextForm: View {
    let label: String
    let button: String
    let limit: Int
    let sample: String?
    let action: (String) -> AtlasAction
    let can: (AtlasAction) -> Bool
    let submit: (AtlasAction) -> Void
    @State private var text: String

    init(label: String, button: String, initial: String, limit: Int, sample: String?, action: @escaping (String) -> AtlasAction,
         can: @escaping (AtlasAction) -> Bool, submit: @escaping (AtlasAction) -> Void) {
        self.label = label
        self.button = button
        self.limit = limit
        self.sample = sample
        self.action = action
        self.can = can
        self.submit = submit
        _text = State(initialValue: initial)
    }

    var body: some View {
        let command = AtlasText.clean(text, limit: limit).map(action)
        VStack(alignment: .leading, spacing: 9) {
            atlasInput(label, text: $text, limit: limit)
            if let sample {
                Button("Fill with sample text") { text = sample }.frame(minHeight: 44, alignment: .leading)
            }
            Button(button) {
                if let command, can(command) { submit(command) }
            }
            .buttonStyle(LockedInPrimary())
            .disabled(command.map(can) != true)
        }
        .lockedInCard()
    }
}

private struct SavedAtlasChapterView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let key: String
    let chapterID: UUID
    let scope: UUID

    @State private var value: AtlasSavedChapter?
    @State private var issue: LockedInError?
    @State private var loading = false

    var body: some View {
        if let value, store.atlasAccessID(in: relationshipID) == scope {
            atlasKicker("SAVED CHAPTER · READ-ONLY")
            Text(verbatim: value.word.title).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            if let date = atlasDate(value.sharedAt) {
                Text("Shared \(date)").foregroundStyle(LockedInTheme.muted)
            }
            VStack(alignment: .leading, spacing: 7) {
                atlasHeading("Your shared meaning")
                Text(verbatim: value.sharedDefinition ?? "No shared wording was saved.")
            }
            .lockedInCard()
            AtlasMeaningCard(title: "What you meant", response: value.ownResponse)
            AtlasMeaningCard(title: "What \(value.partner.name) meant", response: value.partner.response)
            AtlasHeardCard(title: "What you heard", response: value.ownResponse, confirmed: "\(value.partner.name) confirmed this.")
            AtlasHeardCard(title: "What \(value.partner.name) heard", response: value.partner.response, confirmed: "You confirmed this.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let issue {
                    Text(issue == .spaceUnavailable ? "This saved chapter isn’t available." : issue.copy)
                        .foregroundStyle(LockedInTheme.muted)
                    Button("Try again") { Task { await load() } }.frame(minHeight: 44)
                } else { ProgressView("Opening the saved chapter…") }
            }
            .lockedInCard()
            .task(id: scope) { await load() }
        }
    }

    private func load() async {
        guard !loading, !Task.isCancelled, store.atlasAccessID(in: relationshipID) == scope else { return }
        loading = true
        issue = nil
        defer { loading = false }
        do {
            let chapter = try await store.readSavedAtlasChapter(chapterID, key: key, in: relationshipID)
            if !Task.isCancelled, store.atlasAccessID(in: relationshipID) == scope { value = chapter }
        } catch {
            if !Task.isCancelled { issue = (error as? LockedInError) ?? .unexpectedResponse }
        }
    }
}

private struct AtlasMeaningCard: View {
    let title: String
    let response: AtlasResponse?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline).foregroundStyle(LockedInTheme.accent)
            if let response {
                Text(verbatim: response.definition).font(.system(.title3, design: .serif))
                Text("A moment").font(.caption.weight(.semibold))
                Text(verbatim: response.example).foregroundStyle(LockedInTheme.muted)
                Text("What it is not").font(.caption.weight(.semibold))
                Text(verbatim: response.notMeaning).foregroundStyle(LockedInTheme.muted)
            } else { Text("No meaning was saved.").foregroundStyle(LockedInTheme.muted) }
        }
        .lockedInCard()
    }
}

private struct AtlasHeardCard: View {
    let title: String
    let response: AtlasResponse?
    let confirmed: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            if let heard = response?.heardSummary {
                Text(verbatim: heard)
                if response?.heardStatus == .confirmed {
                    Label(confirmed, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(LockedInTheme.accent)
                } else {
                    Text(response?.heardStatus == .pending ? "Waiting for a check." : "A new summary is needed.")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
            } else { Text("No understanding summary yet.").foregroundStyle(LockedInTheme.muted) }
        }
        .lockedInCard()
    }
}

private struct AtlasWordMark: View {
    let word: AtlasWord

    var body: some View {
        Text(verbatim: word.icon)
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(LockedInTheme.accent)
            .frame(width: 58, height: 58)
            .background(LockedInTheme.blush, in: .circle)
            .accessibilityHidden(true)
    }
}

private func atlasKicker(_ text: String) -> some View {
    Text(text).font(.caption.weight(.semibold)).tracking(2).foregroundStyle(LockedInTheme.accent)
}

private func atlasHeading(_ text: String) -> some View {
    Text(text).font(.system(.title2, design: .serif)).accessibilityAddTraits(.isHeader)
}

private func atlasInput(_ label: String, text: Binding<String>, limit: Int = AtlasText.promptLimit) -> some View {
    VStack(alignment: .leading, spacing: 5) {
        Text(label).font(.headline)
        TextField(label, text: text, axis: .vertical)
            .accessibilityLabel(label)
            .lineLimit(2...5)
            .textFieldStyle(.roundedBorder)
        if text.wrappedValue.utf16.count > limit {
            Text("Keep this to \(limit) characters.").font(.footnote).foregroundStyle(LockedInTheme.accent)
        }
    }
}

private func atlasDate(_ text: String) -> String? {
    let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ??
        (try? Date.ISO8601FormatStyle().parse(text))
    return date?.formatted(date: .abbreviated, time: .omitted)
}

import Foundation

struct SampleAtlas {
    var workspace = AtlasWorkspace(words: [
        .init(key: "support", title: "Support", icon: "✦", color: "coral",
              description: "Explore what care looks like when life feels heavy or hopeful.",
              mysteryPrompt: "Think of one small moment when support felt real.", versionCount: 0),
        .init(key: "space", title: "Space", icon: "◌", color: "sage",
              description: "Talk about the room you need to feel like yourself.",
              mysteryPrompt: "Think of a moment when a little space helped you.", versionCount: 0),
        .init(key: "quality-time", title: "Quality time", icon: "☀", color: "gold",
              description: "Notice what makes time together feel present and chosen.",
              mysteryPrompt: "Name an ordinary moment that felt meaningful.", versionCount: 0),
    ])
    private(set) var archive: [UUID: AtlasSavedChapter] = [:]

    mutating func apply(_ action: AtlasAction, key: String, chapterID: UUID?) throws {
        guard let index = workspace.words.firstIndex(where: { $0.key == key }),
              action.allowed(for: workspace.words[index], chapterID: chapterID) else { throw LockedInError.atlasChanged }
        if action == .start {
            if let id = workspace.words[index].chapter?.id, let saved = archive[id] {
                let entry = AtlasHistoryEntry(id: id, definition: saved.sharedDefinition, sharedAt: saved.sharedAt)
                workspace.words[index].previousDefinitions = [entry] + (workspace.words[index].previousDefinitions ?? [])
            }
            workspace.words[index].chapter = .init(id: UUID(), createdAt: Date.now.ISO8601Format(), status: .collecting,
                                                   partner: .init(name: "Sam", submitted: false, response: nil))
            return
        }
        guard var chapter = workspace.words[index].chapter else { throw LockedInError.atlasChanged }
        switch action {
        case .start: break
        case .meaning(let meaning):
            chapter.ownResponse = .init(id: UUID(), definition: meaning.definition, example: meaning.example,
                                        notMeaning: meaning.notMeaning, heardSummary: nil, heardStatus: nil)
            if chapter.partner.submitted { chapter.status = .discovering }
        case .heard(let summary):
            chapter.ownResponse?.heardSummary = summary
            chapter.ownResponse?.heardStatus = .pending
            chapter.status = .checking
        case .confirm(_, _, let status): chapter.partner.response?.heardStatus = status
        case .propose(let definition):
            chapter.proposals.append(.init(id: UUID(), definition: definition, proposedByCurrentUser: true, proposedByName: "Avery"))
            chapter.status = .proposing
        case .choose(let choice): chapter.ownSelection = choice
        case .resolve(_, _, let wording): offer(wording, to: &chapter)
        case .approve: chapter.ownFinalApproval = true
        }
        workspace.words[index].chapter = chapter
    }

    mutating func simulatePartner(key: String) {
        guard let index = workspace.words.firstIndex(where: { $0.key == key }), var chapter = workspace.words[index].chapter,
              chapter.ownResponse != nil else { return }
        if !chapter.partner.submitted {
            chapter.partner.submitted = true
            chapter.partner.response = .init(id: UUID(), definition: "Listen and ask what would help.",
                                              example: "We talked on a walk without rushing to a solution.",
                                              notMeaning: "Feeling like I need to have all the answers.",
                                              heardSummary: nil, heardStatus: nil)
            chapter.status = .discovering
        } else if chapter.canCheckUnderstanding, !chapter.bothUnderstood {
            if chapter.ownResponse?.heardStatus == .pending { chapter.ownResponse?.heardStatus = .confirmed }
            if chapter.partner.response?.heardStatus != .confirmed {
                chapter.partner.response?.heardSummary = "You want us to make time to listen before trying to fix things."
                chapter.partner.response?.heardStatus = .pending
            }
            chapter.status = .checking
        } else if chapter.status == .proposing && chapter.ownProposal != nil {
            chapter.proposals.append(.init(id: UUID(), definition: "Make room to listen, then ask what would help.", proposedByCurrentUser: false,
                                           proposedByName: "Sam"))
            chapter.status = .choosing
        } else if chapter.status == .choosing, let choice = chapter.ownSelection {
            chapter.partnerSelection = choice
            switch choice {
            case .proposal(let id):
                if let chosen = chapter.proposals.first(where: { $0.id == id }) { offer(chosen.definition, to: &chapter) }
            case .keepBoth:
                offer(chapter.proposals.map(\.definition).joined(separator: "\n\n—and—\n\n"), to: &chapter)
            case .blend: chapter.status = .resolving
            }
        } else if chapter.status == .proposed, chapter.ownFinalApproval {
            chapter.partnerFinalApproval = true
            chapter.status = .shared
            let word = workspace.words[index]
            archive[chapter.id] = .init(id: chapter.id, word: .init(key: word.key, title: word.title), createdAt: chapter.createdAt,
                                        sharedAt: Date.now.ISO8601Format(), sharedDefinition: chapter.sharedDefinition,
                                        ownResponse: chapter.ownResponse, partner: .init(name: chapter.partner.name, response: chapter.partner.response))
            workspace.words[index].versionCount += 1
        }
        workspace.words[index].chapter = chapter
    }

    private func offer(_ wording: String, to chapter: inout AtlasChapter) {
        chapter.sharedDefinition = wording
        chapter.candidateVersion += 1
        chapter.ownFinalApproval = false
        chapter.partnerFinalApproval = false
        chapter.status = .proposed
    }
}

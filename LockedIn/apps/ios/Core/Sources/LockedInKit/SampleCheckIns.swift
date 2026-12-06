import Foundation

struct SampleCheckIns {
    var workspace: CheckInWorkspace

    init() {
        workspace = .init(conversationPacks: [
            .init(key: "connection", title: "Quality time & connection", description: "Notice what helps you feel close and cared for.", questionCount: 2),
            .init(key: "direction", title: "Where are we going?", description: "Make time to talk about the next chapter.", questionCount: 2),
        ], conversationSelection: .init(ownChoice: .init(submitted: false, packKey: nil, name: nil),
                                        partnerChoice: .init(submitted: false, packKey: nil, name: "Sam")),
           session: nil, checkInHistory: [])
    }

    mutating func apply(_ change: CheckInChange) throws {
        guard change.allowed(in: workspace) else { throw LockedInError.checkInChanged }
        switch change {
        case .choose(let key):
            workspace.conversationSelection.ownChoice = .init(submitted: true, packKey: key, name: nil)
            startIfMatched()
        case .withdraw:
            workspace.conversationSelection.ownChoice = .init(submitted: false, packKey: nil, name: nil)
        case .save(_, let answers):
            workspace.session?.ownResponse = .init(content: answers)
        case .consent:
            workspace.session?.ownResponse?.revealConsented = true
        }
    }

    mutating func simulatePartner() {
        if let session = workspace.session {
            if session.step == .waitForAnswers {
                workspace.session?.partnerState.submitted = true
                return
            }
            if session.step == .waitForConsent {
                workspace.session?.partnerState.revealConsented = true
                workspace.session?.bothRevealed = true
                guard let item = session.questions.first, let partner = item.options.first,
                      let answer = session.ownResponse?.content, answer.shareKeys.contains(item.key),
                      let picked = item.options.first(where: { $0.value == answer.answers[item.key] }) else { return }
                workspace.session?.includedComparison = [
                    .init(key: item.key, label: item.label, ownAnswer: picked.label, partnerAnswer: partner.label,
                          aligned: picked.value == partner.value,
                          ownContext: answer.contextShareKeys.contains(item.key) ? answer.contextNotes[item.key] : nil, partnerContext: nil),
                ]
                return
            }
        }
        let choice = workspace.conversationSelection.ownChoice
        guard workspace.canChooseTopic, choice.submitted else { return }
        workspace.conversationSelection.partnerChoice = .init(submitted: true, packKey: choice.packKey ?? "connection", name: "Sam")
        startIfMatched()
    }

    private mutating func startIfMatched() {
        let choices = workspace.conversationSelection
        guard choices.ownChoice.submitted, choices.partnerChoice.submitted,
              let key = choices.ownChoice.packKey ?? choices.partnerChoice.packKey,
              choices.ownChoice.packKey == nil || choices.partnerChoice.packKey == nil || choices.ownChoice.packKey == choices.partnerChoice.packKey,
              let pack = workspace.conversationPacks.first(where: { $0.key == key }) else { return }
        if let prior = workspace.session, prior.step == .shared {
            workspace.checkInHistory.insert(.init(id: prior.id, topic: prior.topic, revealedAt: Date.now.ISO8601Format(),
                                                  alignment: prior.comparison), at: 0)
        }
        workspace.session = .init(id: UUID(), topic: pack.title, packKey: key, questions: questions(for: key), ownResponse: nil,
                                  partnerState: .init(name: "Sam", submitted: false, revealConsented: false))
        workspace.conversationSelection = .init(ownChoice: .init(submitted: false, packKey: nil, name: nil),
                                                 partnerChoice: .init(submitted: false, packKey: nil, name: "Sam"))
    }

    private func questions(for key: String) -> [CheckInQuestion] {
        [
            .init(key: "\(key)-first", label: key == "direction" ? "How does the next chapter feel to you?" : "How connected have you felt lately?",
                  helper: "Choose what fits today.",
                  options: [.init(value: "good", label: "In a good place"), .init(value: "mixed", label: "It has been mixed")]),
            .init(key: "\(key)-next", label: "What would help right now?", helper: "Small steps are fine.",
                  options: [.init(value: "time", label: "More time together"), .init(value: "talk", label: "A quiet conversation")]),
        ]
    }
}

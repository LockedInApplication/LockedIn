import Foundation

struct SampleRoomTalk {
    var library: RoomLibrary
    private var replies: [UUID: [RoomMessage]] = [:]

    init(seed: Bool) {
        let incoming = RoomTopic(id: UUID(), question: "What’s one small adventure we’d try this month?", yours: false,
                                 shelf: .dateIdeas, phase: .suggested, suggestedBy: .partner, messageCount: 0)
        let open = RoomTopic(id: UUID(), question: "What would make a slow Sunday feel special?", yours: true,
                             shelf: .unsorted, phase: .talkNext, messageCount: 1)
        library = .init(shelves: [.init(id: .marriage, name: "Marriage"), .init(id: .dateIdeas, name: "Date ideas"),
                                 .init(id: .unsorted, name: "Unsorted")], topics: seed ? [incoming, open] : [])
        if seed {
            replies[open.id] = [.init(id: UUID(), kind: .question, body: "What about breakfast somewhere new?",
                                     yours: false, replyTo: nil, createdAt: Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))]
        }
    }

    func readThread(_ id: UUID, before: UUID?) throws -> RoomThreadPage {
        guard library.topic(id) != nil else { throw LockedInError.spaceUnavailable }
        let items = replies[id, default: []]
        let end: Int
        if let before {
            guard let cursor = items.firstIndex(where: { $0.id == before }) else { throw LockedInError.spaceUnavailable }
            end = cursor
        } else { end = items.count }
        let start = max(0, end - 50)
        return .init(messages: Array(items[start..<end]), before: start > 0 ? items[start].id : nil)
    }

    mutating func apply(_ edit: RoomEdit) throws -> RoomReceipt {
        guard edit.hasValidInput else { throw LockedInError.invalidRoomEdit }
        switch edit {
        case .addShelf(let id, let name):
            if let prior = library.shelf(id) {
                guard prior.name == name else { throw LockedInError.roomChanged }
                return .shelf(prior)
            }
            guard !library.shelves.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                throw LockedInError.roomShelfExists
            }
            guard library.shelves.filter({ if case .custom = $0.id { true } else { false } }).count < 24 else {
                throw LockedInError.roomShelfLimit
            }
            let shelf = RoomShelf(id: id, name: name)
            library.shelves.insert(shelf, at: library.shelves.count - 1)
            return .shelf(shelf)
        case .deleteShelf(let id):
            guard library.shelf(id) != nil else { throw LockedInError.spaceUnavailable }
            library.removeShelf(id)
            return .deletedShelf(id)
        case .addTopic(let id, let question, let shelf):
            if let prior = library.topic(id) {
                guard prior.yours, prior.question == question else { throw LockedInError.roomChanged }
                return .topic(prior)
            }
            guard library.shelf(shelf) != nil else { throw LockedInError.spaceUnavailable }
            guard library.topics.count < 250 else { throw LockedInError.roomTopicLimit }
            let topic = RoomTopic(id: id, question: question, yours: true, shelf: shelf, phase: .saved, messageCount: 0)
            library.update(topic)
            return .topic(topic)
        case .moveTopic(let id, let shelf):
            guard var topic = library.topic(id), library.shelf(shelf) != nil else { throw LockedInError.spaceUnavailable }
            guard topic.phase != .suggested else { throw LockedInError.roomChanged }
            topic.shelf = shelf
            library.update(topic)
            return .topic(topic)
        case .transition(let id, let action):
            guard var topic = library.topic(id) else { throw LockedInError.spaceUnavailable }
            guard action.allows(topic) else { throw LockedInError.roomChanged }
            switch action {
            case .suggest:
                topic.phase = .suggested
                topic.suggestedBy = .you
            case .start:
                topic.phase = .talkNext
                topic.suggestedBy = nil
            case .withdraw, .later, .reopen:
                topic.phase = .saved
                topic.suggestedBy = nil
            case .discuss(let takeaway):
                topic.phase = .discussed
                topic.takeaway = takeaway
                topic.inPersonBy = nil
            }
            library.update(topic)
            return .topic(topic)
        case .inPerson(let id, let value):
            guard var topic = library.topic(id) else { throw LockedInError.spaceUnavailable }
            guard topic.phase == .talkNext else { throw LockedInError.roomChanged }
            topic.inPersonBy = value ? topic.inPersonBy ?? .you : nil
            library.update(topic)
            return .topic(topic)
        case .message(let topicID, let id, let kind, let body, let replyTo):
            guard var topic = library.topic(topicID) else { throw LockedInError.spaceUnavailable }
            let items = replies[topicID, default: []]
            if let prior = items.first(where: { $0.id == id }) {
                guard prior.yours, prior.kind == kind, prior.body == body, prior.replyTo?.id == replyTo else {
                    throw LockedInError.roomChanged
                }
                return .message(topicID: topicID, prior)
            }
            guard topic.phase == .talkNext else { throw LockedInError.roomChanged }
            let quote: RoomQuote?
            if let replyTo {
                guard let prompt = items.first(where: { $0.id == replyTo && $0.canAnswer }) else {
                    throw LockedInError.spaceUnavailable
                }
                quote = .init(id: prompt.id, body: prompt.body, yours: prompt.yours)
            } else { quote = nil }
            let message = RoomMessage(id: id, kind: kind, body: body, yours: true, replyTo: quote,
                                      createdAt: Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            replies[topicID, default: []].append(message)
            topic.messageCount += 1
            library.update(topic)
            return .message(topicID: topicID, message)
        }
    }
}

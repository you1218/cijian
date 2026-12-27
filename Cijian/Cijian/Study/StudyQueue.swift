import Foundation

/// Builds and serves cards in the v3 study order.
final class StudyQueue {
    private let store: CollectionStore
    private let deckID: Int64
    private var learning: [LearningEntry] = []
    private var main: [Int64] = []
    private var learningCutoff: Int64 = 0
    private var learnAhead: Int64 = 1200
    private var nextDayAt: Int64 = 0
    private var currentDay = 0

    init(store: CollectionStore, deckID: Int64) throws {
        self.store = store
        self.deckID = deckID
        try rebuild()
    }

    func rebuild() throws {
        let built = try store.buildStudyQueue(deckID: deckID)
        learning = built.learning
        main = built.main
        learningCutoff = built.learningCutoff
        learnAhead = built.learnAhead
        nextDayAt = built.nextDayAt
        currentDay = built.today
    }

    func nextCard() throws -> StudyCard? {
        let timing = try store.schedulerTiming()
        if timing.today != currentDay {
            try rebuild()
        }
        guard let cardID = nextCardID(now: timing.now) else { return nil }
        return try store.loadStudyCard(cardID)
    }

    func didAnswer(cardID: Int64) throws {
        remove(cardID)
        let rows = try store.db.query("select queue, due, reps from cards where id = ?", [.int(cardID)])
        if let row = rows.first {
            let queue = Int(row[0].int64)
            let due = row[1].int64
            let reps = Int(row[2].int64)
            if queue == 1, due < nextDayAt {
                requeueLearning(LearningEntry(id: cardID, due: due, reps: reps))
            }
        }
        updateLearningCutoff()
    }

    private func nextCardID(now: Int64) -> Int64? {
        if let entry = learning.first(where: { $0.due <= learningCutoff }) {
            return entry.id
        }
        if let cardID = main.first {
            return cardID
        }
        let ahead = learningCutoff + learnAhead
        return learning.first(where: { $0.due > learningCutoff && $0.due <= ahead })?.id
    }

    private func remove(_ cardID: Int64) {
        if let index = learning.firstIndex(where: { $0.id == cardID }) {
            learning.remove(at: index)
        } else if main.first == cardID {
            main.removeFirst()
        } else {
            main.removeAll { $0 == cardID }
        }
    }

    private func requeueLearning(_ entry: LearningEntry) {
        var placed = entry
        let ahead = learningCutoff + learnAhead
        // Avoid showing the same learning card again immediately when nothing else is waiting.
        if placed.due <= ahead, main.isEmpty, let next = learning.first,
           next.due >= placed.due, next.due + 1 < ahead {
            placed.due = next.due + 1
        }
        let index = learning.firstIndex { existing in
            compareLearning(existing, placed) == .orderedDescending
        } ?? learning.count
        learning.insert(placed, at: index)
    }

    private func updateLearningCutoff() {
        learningCutoff = Int64(Date().timeIntervalSince1970)
    }
}

struct LearningEntry {
    var id: Int64
    var due: Int64
    var reps: Int
}

private func compareLearning(_ lhs: LearningEntry, _ rhs: LearningEntry) -> ComparisonResult {
    let leftUnseen = lhs.reps == 0
    let rightUnseen = rhs.reps == 0
    if leftUnseen != rightUnseen {
        return leftUnseen ? .orderedDescending : .orderedAscending
    }
    if lhs.due < rhs.due { return .orderedAscending }
    if lhs.due > rhs.due { return .orderedDescending }
    return .orderedSame
}

extension CollectionStore {
    struct BuiltStudyQueue {
        var learning: [LearningEntry]
        var main: [Int64]
        var learningCutoff: Int64
        var learnAhead: Int64
        var nextDayAt: Int64
        var today: Int
    }

    func buildStudyQueue(deckID: Int64) throws -> BuiltStudyQueue {
        try ensureTodayPlan()
        let timing = try schedulerTiming()
        let options = try queueSortOptions(deckID: deckID)
        let decks = try activeStudyDecks(deckID: deckID)
        var limits = try StudyLimitTree(store: self, rootID: deckID, decks: decks, today: timing.today)

        let learning = try gatherIntradayLearning(decks: decks, nextDayAt: timing.nextDayAt)
        let dayLearning = try gatherDueCards(decks: decks, queue: 3, today: timing.today, order: options.reviewOrder, limits: &limits)
        let reviews = try gatherDueCards(decks: decks, queue: 2, today: timing.today, order: options.reviewOrder, limits: &limits)
        var newCards = try gatherNewCards(decks: decks, options: options, today: timing.today, limits: &limits)

        sortNewCards(&newCards, order: options.newSort, today: timing.today)
        let reviewsWithDayLearning = mix(
            reviews.map(\.id),
            dayLearning.map(\.id),
            mode: options.dayLearnMix
        )
        let main = mix(reviewsWithDayLearning, newCards.map(\.id), mode: options.newMix)
        let sortedLearning = learning.sorted { compareLearning($0, $1) == .orderedAscending }
        return BuiltStudyQueue(
            learning: sortedLearning,
            main: main,
            learningCutoff: timing.now,
            learnAhead: timing.learnAhead,
            nextDayAt: timing.nextDayAt,
            today: timing.today
        )
    }

    private struct QueueSortOptions {
        var newGather = 0
        var newSort = 0
        var reviewOrder = 0
        var newMix = 0
        var dayLearnMix = 0
    }

    private struct QueuedCardRef {
        var id: Int64
        var noteID: Int64
        var deckID: Int64
        var due: Int64
        var ordinal: Int
        var mod: Int64
        var interval: Int
        var factor: Int
    }

    private func queueSortOptions(deckID: Int64) throws -> QueueSortOptions {
        let kind = try db.query("select kind from decks where id = ?", [.int(deckID)]).first?.first?.data ?? Data()
        let configID = CollectionSchema.deckConfigID(kind: kind) ?? 1
        let blob = try db.query("select config from deck_config where id = ?", [.int(configID)]).first?.first?.data ?? Data()
        var options = QueueSortOptions()
        var reader = ProtobufReader(blob)
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (34, 0): options.newGather = Int(reader.readVarint() ?? 0)
            case (32, 0): options.newSort = Int(reader.readVarint() ?? 0)
            case (33, 0): options.reviewOrder = Int(reader.readVarint() ?? 0)
            case (30, 0): options.newMix = Int(reader.readVarint() ?? 0)
            case (31, 0): options.dayLearnMix = Int(reader.readVarint() ?? 0)
            default: reader.skip(wire: field.wire)
            }
        }
        return options
    }

    private func activeStudyDecks(deckID: Int64) throws -> [(id: Int64, name: String)] {
        let rootName = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        let prefix = rootName + "\u{1f}"
        let rows = try db.query("select id, name from decks order by name")
        return rows.compactMap { row in
            let name = row[1].string
            if row[0].int64 == deckID || name.hasPrefix(prefix) {
                return (row[0].int64, name)
            }
            return nil
        }
    }

    private func gatherIntradayLearning(decks: [(id: Int64, name: String)], nextDayAt: Int64) throws -> [LearningEntry] {
        guard !decks.isEmpty else { return [] }
        let placeholders = decks.map { _ in "?" }.joined(separator: ",")
        let rows = try db.query(
            "select id, due, reps from cards where did in (\(placeholders)) and queue = 1 and due < ?",
            decks.map { .int($0.id) } + [.int(nextDayAt)]
        )
        return rows.map {
            LearningEntry(id: $0[0].int64, due: $0[1].int64, reps: Int($0[2].int64))
        }
    }

    private func gatherDueCards(
        decks: [(id: Int64, name: String)],
        queue: Int,
        today: Int,
        order: Int,
        limits: inout StudyLimitTree
    ) throws -> [QueuedCardRef] {
        guard !decks.isEmpty else { return [] }
        let placeholders = decks.map { _ in "?" }.joined(separator: ",")
        let rows = try db.query(
            """
            select id, nid, did, due, ord, mod, ivl, factor
            from cards
            where did in (\(placeholders)) and queue = ? and due <= ?
            """,
            decks.map { .int($0.id) } + [.int(Int64(queue)), .int(Int64(today))]
        )
        let deckIndex = Dictionary(uniqueKeysWithValues: decks.enumerated().map { ($0.element.id, $0.offset) })
        var cards = rows.map {
            QueuedCardRef(
                id: $0[0].int64,
                noteID: $0[1].int64,
                deckID: $0[2].int64,
                due: $0[3].int64,
                ordinal: Int($0[4].int64),
                mod: $0[5].int64,
                interval: Int($0[6].int64),
                factor: Int($0[7].int64)
            )
        }
        cards.sort { lhs, rhs in
            reviewSort(lhs, rhs, order: order, deckIndex: deckIndex, today: today)
        }
        var selected: [QueuedCardRef] = []
        for card in cards {
            if limits.rootReached(.review) { break }
            if !limits.reached(card.deckID, .review) {
                selected.append(card)
                limits.decrement(card.deckID, .review)
            }
        }
        return selected
    }

    private func gatherNewCards(
        decks: [(id: Int64, name: String)],
        options: QueueSortOptions,
        today: Int,
        limits: inout StudyLimitTree
    ) throws -> [QueuedCardRef] {
        let salt = knuthSalt(today)
        switch options.newGather {
        case 1:
            return try gatherNewCardsSorted(decks: decks, sortSQL: "due asc, ord asc", limits: &limits)
        case 2:
            return try gatherNewCardsSorted(decks: decks, sortSQL: "due desc, ord asc", limits: &limits)
        case 3:
            return try gatherNewCardsSorted(decks: decks, sortSQL: nil, hashNotes: true, salt: salt, limits: &limits)
        case 4:
            return try gatherNewCardsSorted(decks: decks, sortSQL: nil, hashCards: true, salt: salt, limits: &limits)
        case 5:
            return try gatherNewCardsByDeck(decks: decks, randomNotes: true, salt: salt, limits: &limits)
        default:
            return try gatherNewCardsByDeck(decks: decks, randomNotes: false, salt: salt, limits: &limits)
        }
    }

    private func gatherNewCardsByDeck(
        decks: [(id: Int64, name: String)],
        randomNotes: Bool,
        salt: Int64,
        limits: inout StudyLimitTree
    ) throws -> [QueuedCardRef] {
        var selected: [QueuedCardRef] = []
        for deck in decks {
            if limits.rootReached(.new) { break }
            if limits.reached(deck.id, .new) { continue }
            var cards = try newCards(in: deck.id)
            if randomNotes {
                cards.sort {
                    let left = fnvHash($0.noteID, salt)
                    let right = fnvHash($1.noteID, salt)
                    if left != right { return left < right }
                    return $0.ordinal < $1.ordinal
                }
            } else {
                cards.sort {
                    if $0.due != $1.due { return $0.due < $1.due }
                    return $0.ordinal < $1.ordinal
                }
            }
            for card in cards {
                if limits.reached(deck.id, .new) { break }
                selected.append(card)
                limits.decrement(deck.id, .new)
            }
        }
        return selected
    }

    private func gatherNewCardsSorted(
        decks: [(id: Int64, name: String)],
        sortSQL: String?,
        hashNotes: Bool = false,
        hashCards: Bool = false,
        salt: Int64 = 0,
        limits: inout StudyLimitTree
    ) throws -> [QueuedCardRef] {
        var cards: [QueuedCardRef] = []
        for deck in decks {
            cards.append(contentsOf: try newCards(in: deck.id))
        }
        if hashNotes {
            cards.sort {
                let left = fnvHash($0.noteID, salt)
                let right = fnvHash($1.noteID, salt)
                if left != right { return left < right }
                return $0.ordinal < $1.ordinal
            }
        } else if hashCards {
            cards.sort { fnvHash($0.id, salt) < fnvHash($1.id, salt) }
        } else if sortSQL == "due desc, ord asc" {
            cards.sort {
                if $0.due != $1.due { return $0.due > $1.due }
                return $0.ordinal < $1.ordinal
            }
        } else {
            cards.sort {
                if $0.due != $1.due { return $0.due < $1.due }
                return $0.ordinal < $1.ordinal
            }
        }
        var selected: [QueuedCardRef] = []
        for card in cards {
            if limits.rootReached(.new) { break }
            if !limits.reached(card.deckID, .new) {
                selected.append(card)
                limits.decrement(card.deckID, .new)
            }
        }
        return selected
    }

    private func newCards(in deckID: Int64) throws -> [QueuedCardRef] {
        let rows = try db.query(
            "select id, nid, did, due, ord, mod, ivl, factor from cards where did = ? and queue = 0",
            [.int(deckID)]
        )
        return rows.map {
            QueuedCardRef(
                id: $0[0].int64,
                noteID: $0[1].int64,
                deckID: $0[2].int64,
                due: $0[3].int64,
                ordinal: Int($0[4].int64),
                mod: $0[5].int64,
                interval: Int($0[6].int64),
                factor: Int($0[7].int64)
            )
        }
    }

    private func sortNewCards(_ cards: inout [QueuedCardRef], order: Int, today: Int) {
        switch order {
        case 1:
            break
        case 2:
            for index in cards.indices {
                cards[index].mod = fnvHash(cards[index].id, Int64(today))
            }
            cards.sort {
                if $0.ordinal != $1.ordinal { return $0.ordinal < $1.ordinal }
                return $0.mod < $1.mod
            }
        case 3:
            cards.sort {
                let left = fnvHash($0.noteID, Int64(today))
                let right = fnvHash($1.noteID, Int64(today))
                if left != right { return left < right }
                return $0.ordinal < $1.ordinal
            }
        case 4:
            cards.sort { fnvHash($0.id, Int64(today)) < fnvHash($1.id, Int64(today)) }
        default:
            cards = cards.enumerated().sorted { lhs, rhs in
                if lhs.element.ordinal != rhs.element.ordinal {
                    return lhs.element.ordinal < rhs.element.ordinal
                }
                return lhs.offset < rhs.offset
            }.map(\.element)
        }
    }

    private func reviewSort(
        _ lhs: QueuedCardRef,
        _ rhs: QueuedCardRef,
        order: Int,
        deckIndex: [Int64: Int],
        today: Int
    ) -> Bool {
        func hash(_ card: QueuedCardRef) -> Int64 { fnvHash(card.id, card.mod) }
        switch order {
        case 1:
            if lhs.due != rhs.due { return lhs.due < rhs.due }
            let leftDeck = deckIndex[lhs.deckID] ?? 0
            let rightDeck = deckIndex[rhs.deckID] ?? 0
            if leftDeck != rightDeck { return leftDeck < rightDeck }
        case 2:
            let leftDeck = deckIndex[lhs.deckID] ?? 0
            let rightDeck = deckIndex[rhs.deckID] ?? 0
            if leftDeck != rightDeck { return leftDeck < rightDeck }
            if lhs.due != rhs.due { return lhs.due < rhs.due }
        case 3:
            if lhs.interval != rhs.interval { return lhs.interval < rhs.interval }
        case 4:
            if lhs.interval != rhs.interval { return lhs.interval > rhs.interval }
        case 5:
            if lhs.factor != rhs.factor { return lhs.factor < rhs.factor }
        case 6:
            if lhs.factor != rhs.factor { return lhs.factor > rhs.factor }
        case 9:
            if lhs.noteID != rhs.noteID { return lhs.noteID < rhs.noteID }
            if lhs.ordinal != rhs.ordinal { return lhs.ordinal < rhs.ordinal }
        case 10:
            if lhs.noteID != rhs.noteID { return lhs.noteID > rhs.noteID }
            if lhs.ordinal != rhs.ordinal { return lhs.ordinal < rhs.ordinal }
        case 8:
            break
        default:
            if lhs.due != rhs.due { return lhs.due < rhs.due }
        }
        return hash(lhs) < hash(rhs)
    }
}

private func mix(_ one: [Int64], _ two: [Int64], mode: Int) -> [Int64] {
    switch mode {
    case 1: return one + two
    case 2: return two + one
    default: return intersperse(one, two)
    }
}

private func intersperse(_ one: [Int64], _ two: [Int64]) -> [Int64] {
    var result: [Int64] = []
    result.reserveCapacity(one.count + two.count)
    var oneIdx = 0
    var twoIdx = 0
    let ratio = Float(one.count + 1) / Float(two.count + 1)
    while oneIdx < one.count || twoIdx < two.count {
        if oneIdx < one.count && twoIdx < two.count {
            let relative = Float(twoIdx + 1) * ratio
            if relative < Float(oneIdx + 1) {
                result.append(two[twoIdx])
                twoIdx += 1
            } else {
                result.append(one[oneIdx])
                oneIdx += 1
            }
        } else if oneIdx < one.count {
            result.append(one[oneIdx])
            oneIdx += 1
        } else {
            result.append(two[twoIdx])
            twoIdx += 1
        }
    }
    return result
}

private func knuthSalt(_ today: Int) -> Int64 {
    Int64(UInt32(truncatingIfNeeded: today) &* 2_654_435_761)
}

private func fnvHash(_ values: Int64...) -> Int64 {
    var hash: UInt64 = 0xcbf29ce484222325
    for value in values {
        var bits = UInt64(bitPattern: value)
        for _ in 0..<8 {
            hash ^= bits & 0xff
            hash = hash &* 0x100000001b3
            bits >>= 8
        }
    }
    return Int64(bitPattern: hash)
}

private struct StudyLimitTree {
    enum Kind { case new, review }

    private struct Node {
        var parent: Int64?
        var children: [Int64]
        var newLimit: Int
        var reviewLimit: Int
        var capNewToReview: Bool
    }

    private var nodes: [Int64: Node] = [:]
    private let rootID: Int64

    init(store: CollectionStore, rootID: Int64, decks: [(id: Int64, name: String)], today: Int) throws {
        let ignoreReview = (try? store.configBool("newCardsIgnoreReviewLimit")) == true
        let applyParents = (try? store.configBool("applyAllParentLimits")) == true
        var treeDecks = decks
        var treeRoot = rootID
        if applyParents {
            let parentIDs = try store.deckAndParentIDs(rootID).filter { $0 != rootID }
            let parentRows = try parentIDs.reversed().compactMap { id -> (id: Int64, name: String)? in
                guard let name = try store.db.scalarText("select name from decks where id = ?", [.int(id)]) else { return nil }
                return (id, name)
            }
            treeDecks = parentRows + decks
            treeRoot = parentRows.first?.id ?? rootID
        }
        self.rootID = treeRoot

        for deck in treeDecks {
            let limits = try store.todayPlanLimits(for: deck.id)
            let studied = try store.studiedToday(deckID: deck.id, today: today)
            var review = limits.reviewsPerDay - studied.review
            var newLimit = limits.newPerDay - studied.new
            if !ignoreReview {
                review -= studied.new
                newLimit = min(newLimit, review)
            }
            nodes[deck.id] = Node(
                parent: nil,
                children: [],
                newLimit: max(0, newLimit),
                reviewLimit: max(0, review),
                capNewToReview: !ignoreReview
            )
        }

        for deck in treeDecks where deck.id != self.rootID {
            guard let parentName = parentName(of: deck.name),
                  let parentID = treeDecks.first(where: { $0.name == parentName })?.id else { continue }
            nodes[deck.id]?.parent = parentID
            nodes[parentID]?.children.append(deck.id)
            if var child = nodes[deck.id], let parent = nodes[parentID] {
                child.newLimit = min(child.newLimit, parent.newLimit)
                child.reviewLimit = min(child.reviewLimit, parent.reviewLimit)
                nodes[deck.id] = child
            }
        }
    }

    func rootReached(_ kind: Kind) -> Bool {
        reached(rootID, kind)
    }

    func reached(_ deckID: Int64, _ kind: Kind) -> Bool {
        guard let node = nodes[deckID] else { return true }
        switch kind {
        case .new: return node.newLimit == 0
        case .review: return node.reviewLimit == 0
        }
    }

    mutating func decrement(_ deckID: Int64, _ kind: Kind) {
        guard var node = nodes[deckID] else { return }
        let beforeNew = node.newLimit
        let beforeReview = node.reviewLimit
        switch kind {
        case .review:
            node.reviewLimit = max(0, node.reviewLimit - 1)
            if node.capNewToReview {
                node.newLimit = min(node.newLimit, node.reviewLimit)
            }
        case .new:
            node.newLimit = max(0, node.newLimit - 1)
        }
        nodes[deckID] = node
        if (beforeReview > 0 && node.reviewLimit == 0) || (beforeNew > 0 && node.newLimit == 0) {
            capDescendants(deckID, newLimit: node.newLimit, reviewLimit: node.reviewLimit)
        }
        if let parent = node.parent {
            decrement(parent, kind)
        }
    }

    private mutating func capDescendants(_ deckID: Int64, newLimit: Int, reviewLimit: Int) {
        guard var node = nodes[deckID] else { return }
        node.newLimit = min(node.newLimit, newLimit)
        node.reviewLimit = min(node.reviewLimit, reviewLimit)
        nodes[deckID] = node
        for child in node.children {
            capDescendants(child, newLimit: node.newLimit, reviewLimit: node.reviewLimit)
        }
    }
}

private func parentName(of name: String) -> String? {
    guard let range = name.range(of: "\u{1f}", options: .backwards) else { return nil }
    return String(name[..<range.lowerBound])
}

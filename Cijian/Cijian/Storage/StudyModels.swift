import Foundation

struct DeckSummary: Identifiable, Hashable {
    var id: Int64
    var name: String
    var newCount: Int
    var learnCount: Int
    var reviewCount: Int
    var cardCount: Int = 0
    var collapsed: Bool = false

    var displayName: String {
        name.replacingOccurrences(of: "\u{1f}", with: "::")
    }

    var pathComponents: [String] {
        name.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
    }

    var shortName: String {
        pathComponents.last ?? name
    }

    var parentName: String? {
        let parts = pathComponents
        guard parts.count > 1 else { return nil }
        return parts.dropLast().joined(separator: "\u{1f}")
    }

    var dueTotal: Int { newCount + learnCount + reviewCount }
}

struct DeckTreeRow: Identifiable, Hashable {
    var deck: DeckSummary
    var depth: Int
    var hasChildren: Bool
    var expanded: Bool

    var id: Int64 { deck.id }
}

struct StudyCard: Identifiable {
    var id: Int64
    var noteID: Int64
    var deckID: Int64
    var ordinal: Int
    var type: Int
    var queue: Int
    var due: Int
    var interval: Int
    var factor: Int
    var reps: Int
    var lapses: Int
    var left: Int
    var data: String
    var questionHTML: String
    var answerHTML: String
    var css: String
}

struct DeckOverview {
    var deck: DeckSummary
    var unseenCount: Int
    var learningCount: Int
    var reviewCount: Int
}

struct CustomStudyDefaults {
    var availableNew: Int
    var availableReview: Int
}

struct DeckDailyLimits: Identifiable, Hashable {
    var id: Int64
    var name: String
    var newPerDay: Int
    var reviewsPerDay: Int
    var usesSharedPreset: Bool
    var newCount: Int = 0
    var learnCount: Int = 0
    var reviewCount: Int = 0
    var cardCount: Int = 0
    var collapsed: Bool = false

    var displayName: String {
        name.replacingOccurrences(of: "\u{1f}", with: "::")
    }

    var pathComponents: [String] {
        name.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
    }

    var shortName: String {
        pathComponents.last ?? name
    }

    var parentName: String? {
        let parts = pathComponents
        guard parts.count > 1 else { return nil }
        return parts.dropLast().joined(separator: "\u{1f}")
    }

    var dueTotal: Int { newCount + learnCount + reviewCount }
}

struct DeckLimitTreeRow: Identifiable, Hashable {
    var deck: DeckDailyLimits
    var depth: Int
    var hasChildren: Bool
    var expanded: Bool

    var id: Int64 { deck.id }
}

struct StorageUsage {
    var collectionBytes: Int64 = 0
    var mediaBytes: Int64 = 0
    var avatarBytes: Int64 = 0
    var tempBytes: Int64 = 0

    var totalBytes: Int64 { collectionBytes + mediaBytes + avatarBytes + tempBytes }

    func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct DeckLimits {
    var newPerDay: Int = 20
    var reviewsPerDay: Int = 200
    var learnSteps: [Double] = [1, 10]
    var relearnSteps: [Double] = [10]
    var graduatingGood: Int = 1
    var graduatingEasy: Int = 4
    var initialEase: Int = 2500
    var easyMultiplier: Double = 1.3
    var hardMultiplier: Double = 1.2
    var intervalMultiplier: Double = 1.0
    var lapseMultiplier: Double = 0.0
    var maxInterval: Int = 36500
    var minLapseInterval: Int = 1
}

enum Rating: Int, CaseIterable {
    case again = 1
    case hard = 2
    case good = 3
    case easy = 4

    var title: String {
        switch self {
        case .again: return L10n.t("重来", "Again")
        case .hard: return L10n.t("困难", "Hard")
        case .good: return L10n.t("良好", "Good")
        case .easy: return L10n.t("简单", "Easy")
        }
    }
}

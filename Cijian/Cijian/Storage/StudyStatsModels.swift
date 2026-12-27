import Foundation

enum StatsDeckScope: Equatable, Hashable {
    case all
    case deck(id: Int64, name: String)

    var title: String {
        switch self {
        case .all: return L10n.t("全部牌组", "All decks")
        case .deck(_, let name): return name.replacingOccurrences(of: "\u{1f}", with: "::")
        }
    }

    var deckID: Int64? {
        switch self {
        case .all: return nil
        case .deck(let id, _): return id
        }
    }
}

struct StatsToday {
    var cards: Int
    var reviews: Int
    var milliseconds: Int
    var again: Int
    var learn: Int
    var review: Int
    var relearn: Int
    var filtered: Int
    var matureReviews: Int
    var maturePassed: Int

    var minutesText: String { String(format: "%.2f", Double(milliseconds) / 60_000.0) }

    var averageSecondsText: String {
        guard cards > 0 else { return "0.00" }
        return String(format: "%.2f", Double(milliseconds) / 1000.0 / Double(cards))
    }

    var againPercentText: String {
        guard reviews > 0 else { return "0%" }
        return String(format: "%.2f%%", Double(again) * 100.0 / Double(reviews))
    }

    var maturePassText: String? {
        guard matureReviews > 0 else { return nil }
        let rate = Double(maturePassed) * 100.0 / Double(matureReviews)
        return L10n.t(
            String(format: "今天熟练卡片通过率 %.1f%%（%d 次）", rate, matureReviews),
            String(format: "Mature card pass rate today %.1f%% (%d reviews)", rate, matureReviews)
        )
    }
}

struct StatsDayPoint: Identifiable, Hashable {
    var day: Int
    var date: Date
    var reviews: Int
    var cards: Int
    var milliseconds: Int
    var learn: Int = 0
    var review: Int = 0
    var relearn: Int = 0
    var filtered: Int = 0
    var level: Int = 0

    var id: Int { day }

    var minutes: Double { Double(milliseconds) / 60_000.0 }

    var averageSecondsText: String {
        guard cards > 0 else { return "0.00" }
        return String(format: "%.2f", Double(milliseconds) / 1000.0 / Double(cards))
    }
}

@MainActor
final class StatsSession: ObservableObject {
    @Published var scope: StatsDeckScope = .all
    @Published var decks: [DeckSummary] = []
    var locksScope = false

    init() {
        restore()
    }

    func lock(to deck: DeckSummary) {
        locksScope = true
        scope = .deck(id: deck.id, name: deck.name)
    }

    func remember() {
        guard !locksScope else { return }
        AccountWorkspace.shared.updatePrefs { prefs in
            switch scope {
            case .all:
                prefs.statsScopeDeckID = nil
                prefs.statsScopeDeckName = nil
            case .deck(let id, let name):
                prefs.statsScopeDeckID = String(id)
                prefs.statsScopeDeckName = name
            }
        }
    }

    func reconcile() {
        guard case .deck(let id, _) = scope else { return }
        if let deck = decks.first(where: { $0.id == id }) {
            scope = .deck(id: deck.id, name: deck.name)
        } else {
            scope = .all
            remember()
        }
    }

    private func restore() {
        let prefs = AccountWorkspace.shared.loadPrefs()
        let name = prefs.statsScopeDeckName ?? ""
        if let raw = prefs.statsScopeDeckID, let id = Int64(raw), id != 0, !name.isEmpty {
            scope = .deck(id: id, name: name)
        }
    }
}

struct StatsDuePoint: Identifiable, Hashable {
    var offset: Int
    var count: Int
    var cumulative: Int = 0

    var id: Int { offset }

    var label: String {
        switch offset {
        case 0: return L10n.t("今天", "Today")
        case 1: return L10n.t("明天", "Tomorrow")
        default: return L10n.t("\(offset) 天后", "In \(offset) days")
        }
    }
}

struct StatsCardCounts {
    var unseen = 0
    var learning = 0
    var relearning = 0
    var young = 0
    var mature = 0
    var suspended = 0
    var buried = 0

    var total: Int { unseen + learning + relearning + young + mature + suspended + buried }

    var rows: [(title: String, count: Int)] {
        [
            (L10n.t("未学习", "New"), unseen),
            (L10n.t("学习中", "Learning"), learning),
            (L10n.t("重学中", "Relearning"), relearning),
            (L10n.t("欠熟练", "Young"), young),
            (L10n.t("已熟练", "Mature"), mature),
            (L10n.t("已暂停", "Suspended"), suspended),
            (L10n.t("已搁置", "Buried"), buried)
        ]
    }

    func percentText(_ count: Int) -> String {
        guard total > 0 else { return "0%" }
        return String(format: "%.2f%%", Double(count) * 100.0 / Double(total))
    }
}

struct StatsRecentDeck: Identifiable, Hashable {
    var id: Int64
    var name: String

    var displayName: String {
        name.replacingOccurrences(of: "\u{1f}", with: "::")
    }
}

struct StatsDashboard {
    var today: StatsToday
    var dueSoon: [StatsDuePoint]
    var dueTomorrow: Int
    var dueWeekTotal: Int
    var heatmap: [StatsDayPoint]
    var cards: StatsCardCounts
    var recentDecks: [StatsRecentDeck]
}

struct StatsSeriesSummary {
    var points: [StatsDayPoint]
    var studyDays: Int
    var totalDays: Int
    var reviews: Int
    var cardsAdded: Int = 0

    var averageReviewsAll: Double {
        guard totalDays > 0 else { return 0 }
        return Double(reviews) / Double(totalDays)
    }

    var averageReviewsStudied: Double {
        guard studyDays > 0 else { return 0 }
        return Double(reviews) / Double(studyDays)
    }
}

struct StatsForecast {
    var points: [StatsDuePoint]
    var total: Int
    var averagePerDay: Double
    var tomorrow: Int
    var dailyWorkload: Int
}

struct StatsBucket: Identifiable, Hashable {
    var label: String
    var count: Int
    var id: String { label }
}

struct StatsAnswerGroup: Identifiable {
    var title: String
    var again: Int
    var hard: Int
    var good: Int
    var easy: Int
    var id: String { title }
}

struct StatsRetentionRow: Identifiable {
    var title: String
    var youngRate: Double?
    var matureRate: Double?
    var allRate: Double?
    var total: Int
    var id: String { title }
}

struct StatsHourPoint: Identifiable {
    var hour: Int
    var reviews: Int
    var successRate: Double?
    var id: Int { hour }
}

enum StatsRange: String, CaseIterable, Identifiable {
    case month
    case quarter
    case year
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: return L10n.t("1 个月", "1 month")
        case .quarter: return L10n.t("3 个月", "3 months")
        case .year: return L10n.t("1 年", "1 year")
        case .all: return L10n.t("全部", "All")
        }
    }

    var days: Int? {
        switch self {
        case .month: return 31
        case .quarter: return 92
        case .year: return 365
        case .all: return nil
        }
    }

    static func options(spanDays: Int) -> [StatsRange] {
        var items: [StatsRange] = []
        if spanDays >= 31 { items.append(.month) }
        if spanDays >= 92 { items.append(.quarter) }
        if spanDays >= 365 { items.append(.year) }
        items.append(.all)
        return items
    }
}

enum StatsIntervalSpan: String, CaseIterable, Identifiable {
    case month
    case half
    case most
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: return L10n.t("1 个月", "1 month")
        case .half: return "50%"
        case .most: return "95%"
        case .all: return L10n.t("全部", "All")
        }
    }
}

enum StatsMaturityFilter: String, CaseIterable, Identifiable {
    case young
    case mature
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .young: return L10n.t("欠熟练", "Young")
        case .mature: return L10n.t("已熟练", "Mature")
        case .all: return L10n.t("所有", "All")
        }
    }
}

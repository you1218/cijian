import Foundation

final class CollectionStore {
    let db: SQLiteDB

    init(path: URL) throws {
        self.db = try SQLiteDB(path: path.path)
        let version: Int64
        do {
            version = try db.scalarInt("select ver from col")
        } catch {
            throw AppError.message(L10n.t("这份词库无法读取", "Couldn't read this collection"))
        }
        if version < 18 {
            throw AppError.message(L10n.t("这份词库还是旧格式（schema \(version)），请换一份较新的词笺包。", "This collection still uses an old format (schema \(version)). Please import a newer deck package."))
        }
    }

    func close() {
        try? db.exec("pragma wal_checkpoint(truncate)")
        db.close()
    }

    func collectionCreatedAt() throws -> Int64 {
        let rows = try db.query("select crt from col where id = 1")
        guard let row = rows.first else { throw AppError.message(L10n.t("词库缺少元数据", "The collection is missing metadata")) }
        return row[0].int64
    }

    func decksForStudy() throws -> [DeckSummary] {
        try ensureTodayPlan()
        let timing = try schedulerTiming()
        let rows = try db.query("select id, name, common from decks order by name")
        var decks: [DeckSummary] = []
        for row in rows {
            let id = row[0].int64
            let name = row[1].string
            let counts = try dueCounts(deckID: id, deckName: name, timing: timing)
            if name == CollectionFactory.archiveDeckName { continue }
            let cardCount = try totalCardCount(deckID: id, deckName: name)
            // Hide the default deck when it has no cards and no children.
            if id == 1 {
                let prefix = name + "\u{1f}"
                let hasChildren = rows.contains { $0[1].string.hasPrefix(prefix) && $0[1].string != CollectionFactory.archiveDeckName }
                if !hasChildren, cardCount == 0 { continue }
            }
            decks.append(
                DeckSummary(
                    id: id,
                    name: name,
                    newCount: counts.new,
                    learnCount: counts.learn,
                    reviewCount: counts.review,
                    cardCount: cardCount,
                    collapsed: CollectionSchema.isDeckCollapsed(row[2].data)
                )
            )
        }
        return decks
    }

    func deckOverview(deckID: Int64) throws -> DeckOverview {
        try ensureTodayPlan()
        let timing = try schedulerTiming()
        let name = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        let counts = try dueCounts(deckID: deckID, deckName: name, timing: timing)
        let collapsed = CollectionSchema.parseDeckCommon(
            try db.query("select common from decks where id = ?", [.int(deckID)]).first?.first?.data ?? Data()
        ).collapsed
        let deck = DeckSummary(
            id: deckID,
            name: name,
            newCount: counts.new,
            learnCount: counts.learn,
            reviewCount: counts.review,
            collapsed: collapsed
        )
        return DeckOverview(
            deck: deck,
            unseenCount: counts.new,
            learningCount: counts.learn,
            reviewCount: counts.review
        )
    }

    func customStudyDefaults(deckID: Int64) throws -> CustomStudyDefaults {
        try ensureTodayPlan()
        let timing = try schedulerTiming()
        let deckName = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        let ids = try childDeckIDs(deckID: deckID, deckName: deckName)
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let args = ids.map { SQLiteValue.int($0) }
        let availableNew = Int(try db.scalarInt(
            "select count() from cards where did in (\(placeholders)) and queue = 0",
            args
        ))
        let availableReview = Int(try db.scalarInt(
            "select count() from cards where did in (\(placeholders)) and queue = 2 and due <= ?",
            args + [.int(Int64(timing.today))]
        ))
        return CustomStudyDefaults(
            availableNew: availableNew,
            availableReview: availableReview
        )
    }

    func extendTodayLimits(deckID: Int64, extraNew: Int, extraReview: Int) throws {
        try ensureTodayPlan()
        let timing = try schedulerTiming()
        var targets = [deckID]
        // Parent caps are lifted only when this collection option is on.
        if (try? configBool("applyAllParentLimits")) == true {
            targets.append(contentsOf: try deckAndParentIDs(deckID).filter { $0 != deckID })
        }
        let now = Int64(Date().timeIntervalSince1970)
        for id in targets {
            guard let row = try db.query("select common, kind from decks where id = ?", [.int(id)]).first else { continue }
            var common = CollectionSchema.parseDeckCommon(row[0].data)
            if common.lastDayStudied != timing.today {
                common.lastDayStudied = timing.today
                common.newStudied = 0
                common.reviewStudied = 0
                common.learningStudied = 0
                common.millisecondsStudied = 0
            }
            common.newStudied -= extraNew
            common.reviewStudied -= extraReview
            var kind = row[1].data
            if id == deckID {
                kind = CollectionSchema.settingDeckExtend(kind, extendNew: extraNew > 0 ? extraNew : nil, extendRev: extraReview > 0 ? extraReview : nil)
            }
            try db.run(
                "update decks set common = ?, kind = ?, mtime_secs = ?, usn = -1 where id = ?",
                [.blob(CollectionSchema.encodeDeckCommon(common)), .blob(kind), .int(now), .int(id)]
            )
        }
        try db.run("update col set mod = ?", [.int(now * 1000)])
    }

    func reviewedToday(deckID: Int64) throws -> Int {
        let timing = try schedulerTiming()
        let deckName = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        let ids = try childDeckIDs(deckID: deckID, deckName: deckName)
        guard !ids.isEmpty else { return 0 }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let dayStartMS = try studyDayStartMS(day: timing.today)
        return Int(
            try db.scalarInt(
                "select count(distinct revlog.cid) from revlog join cards on cards.id = revlog.cid where cards.did in (\(placeholders)) and revlog.id >= ?",
                ids.map { SQLiteValue.int($0) } + [.int(dayStartMS)]
            )
        )
    }

    func answer(card: StudyCard, rating: Rating, elapsedMS: Int) throws {
        let timing = try schedulerTiming()
        let limits = try limits(for: card.deckID)
        var updated = card
        let previousInterval = card.interval
        let previousType = card.type

        applyAnswer(&updated, rating: rating, limits: limits, timing: timing, fuzz: true)

        updated.reps += 1
        let nowMS = Int64(Date().timeIntervalSince1970 * 1000)
        let nowSec = nowMS / 1000
        try db.run(
            """
            update cards set mod = ?, usn = -1, type = ?, queue = ?, due = ?, ivl = ?, factor = ?,
            reps = ?, lapses = ?, left = ?, data = ? where id = ?
            """,
            [
                .int(nowSec), .int(Int64(updated.type)), .int(Int64(updated.queue)), .int(Int64(updated.due)),
                .int(Int64(updated.interval)), .int(Int64(updated.factor)), .int(Int64(updated.reps)),
                .int(Int64(updated.lapses)), .int(Int64(updated.left)), .text(updated.data), .int(card.id)
            ]
        )

        let reviewKind: Int
        switch previousType {
        case 0, 1: reviewKind = 0
        case 3: reviewKind = 2
        default: reviewKind = 1
        }
        let loggedInterval = updated.queue == 1 ? -max(updated.due - Int(timing.now), 1) : updated.interval
        let lastInterval = (previousType == 1 || previousType == 3) ? -600 : previousInterval
        try db.run(
            "insert into revlog (id, cid, usn, ease, ivl, lastIvl, factor, time, type) values (?, ?, -1, ?, ?, ?, ?, ?, ?)",
            [
                .int(nowMS), .int(card.id), .int(Int64(rating.rawValue)), .int(Int64(loggedInterval)),
                .int(Int64(lastInterval)), .int(Int64(updated.factor)), .int(Int64(min(elapsedMS, 60_000))),
                .int(Int64(reviewKind))
            ]
        )
        try db.run("update col set mod = ?", [.int(nowMS)])
        try recordStudyStats(card: card, previousType: previousType, elapsedMS: elapsedMS, today: timing.today)
    }

    func previewInterval(card: StudyCard, rating: Rating) -> String {
        let limits = (try? limits(for: card.deckID)) ?? DeckLimits()
        var copy = card
        let now = Int64(Date().timeIntervalSince1970)
        let timing = (try? schedulerTiming()) ?? SchedulerTiming(now: now, today: 0, rollover: StudyDayClock.defaultRollover, learnCutoff: now + 1200, nextDayAt: StudyDayClock.nextDayAt(now: now, rollover: StudyDayClock.defaultRollover), learnAhead: 1200)
        applyAnswer(&copy, rating: rating, limits: limits, timing: timing, fuzz: true)
        let collapse = Int((try? configNumber("collapseTime")) ?? 1200)
        if copy.queue == 1 {
            var seconds = max(1, copy.due - Int(timing.now))
            let secsUntilRollover = max(0, Int(timing.nextDayAt - timing.now))
            if seconds >= secsUntilRollover {
                seconds = (((seconds - secsUntilRollover) / 86_400) + 1) * 86_400
            }
            return formatInterval(seconds: seconds, collapse: collapse)
        }
        return formatInterval(seconds: max(copy.interval, 1) * 86_400, collapse: collapse)
    }

    func begin() throws { try db.exec("begin immediate") }
    func commit() throws { try db.exec("commit") }
    func rollback() throws { try db.exec("rollback") }

    // MARK: - Private study

    struct SchedulerTiming {
        var now: Int64
        var today: Int
        var rollover: Int
        var learnCutoff: Int64
        var nextDayAt: Int64
        var learnAhead: Int64
    }

    func schedulerTiming() throws -> SchedulerTiming {
        let createdAt = try collectionCreatedAt()
        let rollover = rolloverHour()
        let now = Int64(Date().timeIntervalSince1970)
        let today = StudyDayClock.todayIndex(now: now, createdAt: createdAt, rollover: rollover)
        // Learning cards due within the learn-ahead window are counted, default 20 minutes.
        let learnAhead = Int64((try? configNumber("collapseTime")) ?? 1200)
        let nextDayAt = StudyDayClock.nextDayAt(now: now, rollover: rollover)
        return SchedulerTiming(now: now, today: today, rollover: rollover, learnCutoff: now + learnAhead, nextDayAt: nextDayAt, learnAhead: learnAhead)
    }

    func rolloverHour() -> Int {
        let stored = Int((try? configNumber("rollover")) ?? Double(StudyDayClock.defaultRollover))
        return StudyDayClock.clampedRollover(stored)
    }

    func setRolloverHour(_ hour: Int) throws {
        try setConfigNumber("rollover", value: StudyDayClock.clampedRollover(hour))
    }

    func studyDayStartMS(day: Int) throws -> Int64 {
        let createdAt = try collectionCreatedAt()
        return StudyDayClock.dayStart(day: day, createdAt: createdAt, rollover: rolloverHour()) * 1000
    }

    func studyDayIndex(for timestamp: Int64) throws -> Int {
        StudyDayClock.dayIndex(for: timestamp, createdAt: try collectionCreatedAt(), rollover: rolloverHour())
    }

    func configNumber(_ key: String) throws -> Double? {
        guard let text = try db.scalarText("select cast(val as text) from config where key = ?", [.text(key)]) else {
            return nil
        }
        return Double(text.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
    }

    func setConfigNumber(_ key: String, value: Int) throws {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        let now = Int64(Date().timeIntervalSince1970)
        if try db.scalarInt("select exists(select 1 from config where key = ?)", [.text(key)]) == 1 {
            try db.run(
                "update config set val = ?, mtime_secs = ?, usn = -1 where key = ?",
                [.blob(data), .int(now), .text(key)]
            )
        } else {
            try db.run(
                "insert into config (key, usn, mtime_secs, val) values (?, -1, ?, ?)",
                [.text(key), .int(now), .blob(data)]
            )
        }
        try db.run("update col set mod = ?", [.int(now * 1000)])
    }

    func configBool(_ key: String) throws -> Bool? {
        guard let text = try db.scalarText("select cast(val as text) from config where key = ?", [.text(key)]) else {
            return nil
        }
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1": return true
        case "false", "0": return false
        default: return nil
        }
    }

    private func totalCardCount(deckID: Int64, deckName: String) throws -> Int {
        let ids = try childDeckIDs(deckID: deckID, deckName: deckName)
        guard !ids.isEmpty else { return 0 }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        return Int(try db.scalarInt(
            "select count() from cards where did in (\(placeholders))",
            ids.map { SQLiteValue.int($0) }
        ))
    }

    func childDeckIDs(deckID: Int64, deckName: String) throws -> [Int64] {
        let prefix = deckName + "\u{1f}"
        let rows = try db.query("select id, name from decks")
        return rows.compactMap { row in
            let name = row[1].string
            if row[0].int64 == deckID || name.hasPrefix(prefix) { return row[0].int64 }
            return nil
        }
    }

    private struct DueCountParts {
        var new = 0
        var review = 0
        var interday = 0
        var intraday = 0

        static func += (lhs: inout DueCountParts, rhs: DueCountParts) {
            lhs.new += rhs.new
            lhs.review += rhs.review
            lhs.interday += rhs.interday
            lhs.intraday += rhs.intraday
        }
    }

    private func dueCounts(deckID: Int64, deckName: String, timing: SchedulerTiming) throws -> (new: Int, learn: Int, review: Int) {
        let parts = try cappedDueCounts(deckID: deckID, deckName: deckName, timing: timing)
        return (parts.new, parts.intraday + parts.interday, parts.review)
    }

    private func cappedDueCounts(deckID: Int64, deckName: String, timing: SchedulerTiming) throws -> DueCountParts {
        // Count only cards that live in this deck; children are capped by their own limits first.
        var parts = try uncappedDueCounts(deckID: deckID, timing: timing)
        for child in try immediateChildDecks(of: deckName) {
            parts += try cappedDueCounts(deckID: child.id, deckName: child.name, timing: timing)
        }
        let remaining = try remainingLimits(deckID: deckID, timing: timing)
        let shownInterday = min(parts.interday, remaining.review)
        let reviewSlotsLeft = max(0, remaining.review - shownInterday)
        let shownReview = min(parts.review, reviewSlotsLeft)
        var shownNew = min(parts.new, remaining.new)
        // By default, new cards are also capped by the review slots still unused today.
        if (try? configBool("newCardsIgnoreReviewLimit")) != true {
            shownNew = min(shownNew, max(0, reviewSlotsLeft - shownReview))
        }
        return DueCountParts(new: shownNew, review: shownReview, interday: shownInterday, intraday: parts.intraday)
    }

    private func uncappedDueCounts(deckID: Int64, timing: SchedulerTiming) throws -> DueCountParts {
        DueCountParts(
            new: Int(try db.scalarInt("select count() from cards where did = ? and queue = 0", [.int(deckID)])),
            review: Int(try db.scalarInt(
                "select count() from cards where did = ? and queue = 2 and due <= ?",
                [.int(deckID), .int(Int64(timing.today))]
            )),
            interday: Int(try db.scalarInt(
                "select count() from cards where did = ? and queue = 3 and due <= ?",
                [.int(deckID), .int(Int64(timing.today))]
            )),
            intraday: Int(try db.scalarInt(
                "select count() from cards where did = ? and queue = 1 and due < ?",
                [.int(deckID), .int(timing.learnCutoff)]
            ))
        )
    }

    private func immediateChildDecks(of deckName: String) throws -> [(id: Int64, name: String)] {
        let prefix = deckName + "\u{1f}"
        let rows = try db.query("select id, name from decks")
        return rows.compactMap { row in
            let name = row[1].string
            guard name.hasPrefix(prefix) else { return nil }
            let rest = name.dropFirst(prefix.count)
            guard !rest.contains("\u{1f}") else { return nil }
            return (row[0].int64, name)
        }
    }

    private func remainingLimits(deckID: Int64, timing: SchedulerTiming) throws -> (new: Int, review: Int) {
        var newLimit = Int.max
        var reviewLimit = Int.max
        var ids = [deckID]
        // Parent limits apply to a subdeck only when "limits start from top" is on.
        if (try? configBool("applyAllParentLimits")) == true {
            ids = try deckAndParentIDs(deckID)
        }
        let ignoreReviewLimit = (try? configBool("newCardsIgnoreReviewLimit")) == true
        for id in ids {
            let limits = try todayPlanLimits(for: id)
            let studied = try studiedToday(deckID: id, today: timing.today)
            // Custom study raises today's cap by lowering the studied count, which can go negative.
            var deckNew = limits.newPerDay - studied.new
            var deckReview = limits.reviewsPerDay - studied.review
            // Today's new cards also spend review quota unless that option is off.
            // A negative new-today count from custom study increases the leftover review quota.
            if !ignoreReviewLimit {
                deckReview -= studied.new
                deckNew = min(deckNew, deckReview)
            }
            newLimit = min(newLimit, max(0, deckNew))
            reviewLimit = min(reviewLimit, max(0, deckReview))
        }
        return (newLimit == Int.max ? 0 : newLimit, reviewLimit == Int.max ? 0 : reviewLimit)
    }

    func studiedToday(deckID: Int64, today: Int) throws -> (new: Int, review: Int) {
        let blob = try db.query("select common from decks where id = ?", [.int(deckID)]).first?.first?.data ?? Data()
        let common = CollectionSchema.parseDeckCommon(blob)
        if common.lastDayStudied == today {
            return (common.newStudied, common.reviewStudied)
        }
        return try studiedTodayFromRevlog(deckID: deckID, today: today)
    }

    private func studiedTodayFromRevlog(deckID: Int64, today: Int) throws -> (new: Int, review: Int) {
        let deckName = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        let ids = try childDeckIDs(deckID: deckID, deckName: deckName)
        guard !ids.isEmpty else { return (0, 0) }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let args = ids.map { SQLiteValue.int($0) }
        let dayStartMS = try studyDayStartMS(day: today)
        let newStudied = Int(try db.scalarInt(
            """
            select count() from cards c
            where c.did in (\(placeholders)) and exists(select 1 from revlog r where r.cid = c.id and r.id >= ?)
              and not exists(select 1 from revlog r2 where r2.cid = c.id and r2.id < ?)
            """,
            args + [.int(dayStartMS), .int(dayStartMS)]
        ))
        let reviewStudied = Int(try db.scalarInt(
            """
            select count() from revlog r join cards c on c.id = r.cid
            where c.did in (\(placeholders)) and r.id >= ? and r.type in (1, 2)
            """,
            args + [.int(dayStartMS)]
        ))
        return (newStudied, reviewStudied)
    }

    func deckAndParentIDs(_ deckID: Int64) throws -> [Int64] {
        let name = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        var ids = [deckID]
        var current = name
        while let parent = parentDeckName(current) {
            if let pid = try db.query("select id from decks where name = ?", [.text(parent)]).first?.first?.int64 {
                ids.append(pid)
            }
            current = parent
        }
        return ids
    }

    private func parentDeckName(_ name: String) -> String? {
        guard let range = name.range(of: "\u{1f}", options: .backwards) else { return nil }
        return String(name[..<range.lowerBound])
    }

    private func recordStudyStats(card: StudyCard, previousType: Int, elapsedMS: Int, today: Int) throws {
        let now = Int64(Date().timeIntervalSince1970)
        for id in try deckAndParentIDs(card.deckID) {
            guard let row = try db.query("select common from decks where id = ?", [.int(id)]).first else { continue }
            var common = CollectionSchema.parseDeckCommon(row[0].data)
            if common.lastDayStudied != today {
                common.lastDayStudied = today
                common.newStudied = 0
                common.reviewStudied = 0
                common.learningStudied = 0
                common.millisecondsStudied = 0
            }
            if previousType == 0 {
                common.newStudied += 1
            } else if previousType == 2 {
                common.reviewStudied += 1
            } else {
                common.learningStudied += 1
            }
            common.millisecondsStudied += min(elapsedMS, 60_000)
            try db.run(
                "update decks set common = ?, mtime_secs = ?, usn = -1 where id = ?",
                [.blob(CollectionSchema.encodeDeckCommon(common)), .int(now), .int(id)]
            )
        }
    }

    func limits(for deckID: Int64) throws -> DeckLimits {
        var limits = DeckLimits()
        let kind = try db.query("select kind from decks where id = ?", [.int(deckID)]).first?.first?.data ?? Data()
        let configID = CollectionSchema.deckConfigID(kind: kind) ?? 1
        let blob = try db.query("select config from deck_config where id = ?", [.int(configID)]).first?.first?.data ?? Data()
        CollectionSchema.fillLimits(blob, into: &limits)
        return limits
    }

    /// Today's study plan is fixed the first time this collection is opened on a study day.
    func todayPlanLimits(for deckID: Int64) throws -> DeckLimits {
        try ensureTodayPlan()
        var limits = try limits(for: deckID)
        let blob = try db.query("select common from decks where id = ?", [.int(deckID)]).first?.first?.data ?? Data()
        let common = CollectionSchema.parseDeckCommon(blob)
        let today = try schedulerTiming().today
        if common.todayPlanReady, common.planDay == today {
            limits.newPerDay = common.todayNewLimit
            limits.reviewsPerDay = common.todayReviewLimit
        }
        return limits
    }

    func ensureTodayPlan() throws {
        let today = try schedulerTiming().today
        let rows = try db.query("select id, name, common, kind from decks")
        let now = Int64(Date().timeIntervalSince1970)
        var changed = false
        for row in rows {
            let name = row[1].string
            if name == CollectionFactory.archiveDeckName { continue }
            if CollectionSchema.isFilteredDeck(row[3].data) { continue }
            var common = CollectionSchema.parseDeckCommon(row[2].data)
            if common.todayPlanReady, common.planDay == today { continue }
            let limits = try limits(for: row[0].int64)
            common.planDay = today
            common.todayNewLimit = limits.newPerDay
            common.todayReviewLimit = limits.reviewsPerDay
            common.todayPlanReady = true
            try db.run(
                "update decks set common = ? where id = ?",
                [.blob(CollectionSchema.encodeDeckCommon(common)), .int(row[0].int64)]
            )
            changed = true
        }
        if changed {
            try db.run("update col set mod = ?", [.int(now * 1000)])
        }
    }

    func dailyLimitsForAllDecks() throws -> (newPerDay: Int, reviewsPerDay: Int) {
        let decks = try deckDailyLimits()
        guard !decks.isEmpty else {
            let limits = try limits(for: 1)
            return (limits.newPerDay, limits.reviewsPerDay)
        }
        var counts: [String: (count: Int, newPerDay: Int, reviewsPerDay: Int)] = [:]
        for deck in decks {
            let key = "\(deck.newPerDay)/\(deck.reviewsPerDay)"
            let current = counts[key] ?? (0, deck.newPerDay, deck.reviewsPerDay)
            counts[key] = (current.count + 1, deck.newPerDay, deck.reviewsPerDay)
        }
        let common = counts.values.max { $0.count < $1.count }!
        return (common.newPerDay, common.reviewsPerDay)
    }

    func deckDailyLimits() throws -> [DeckDailyLimits] {
        let rows = try db.query("select id, name, kind from decks order by name")
        var usage: [Int64: Int] = [:]
        var parsed: [(id: Int64, name: String, kind: Data, configID: Int64)] = []
        for row in rows {
            let kind = row[2].data
            if CollectionSchema.isFilteredDeck(kind) { continue }
            let configID = CollectionSchema.deckConfigID(kind: kind) ?? 1
            usage[configID, default: 0] += 1
            parsed.append((row[0].int64, row[1].string, kind, configID))
        }
        let studyDecks = Dictionary(uniqueKeysWithValues: try decksForStudy().map { ($0.id, $0) })
        return try parsed.compactMap { item in
            guard let study = studyDecks[item.id] else { return nil }
            let limits = try limits(for: item.id)
            return DeckDailyLimits(
                id: item.id,
                name: item.name,
                newPerDay: limits.newPerDay,
                reviewsPerDay: limits.reviewsPerDay,
                usesSharedPreset: (usage[item.configID] ?? 0) > 1,
                newCount: study.newCount,
                learnCount: study.learnCount,
                reviewCount: study.reviewCount,
                cardCount: study.cardCount,
                collapsed: study.collapsed
            )
        }
    }

    func applyDailyLimitsToAllDecks(newPerDay: Int, reviewsPerDay: Int) throws {
        let now = Int64(Date().timeIntervalSince1970)
        let configs = try db.query("select id, config from deck_config")
        for row in configs {
            let updated = CollectionSchema.settingDailyLimits(row[1].data, newPerDay: newPerDay, reviewsPerDay: reviewsPerDay)
            try db.run(
                "update deck_config set config = ?, mtime_secs = ?, usn = -1 where id = ?",
                [.blob(updated), .int(now), .int(row[0].int64)]
            )
        }
        try db.run("update col set mod = ?", [.int(now * 1000)])
    }

    func applyDailyLimits(deckID: Int64, newPerDay: Int, reviewsPerDay: Int) throws {
        guard let row = try db.query("select name, kind from decks where id = ?", [.int(deckID)]).first else {
            throw AppError.message(L10n.t("找不到这个牌组", "Couldn't find this deck"))
        }
        let kind = row[1].data
        if CollectionSchema.isFilteredDeck(kind) {
            throw AppError.message(L10n.t("筛选牌组没有单独的每日上限", "Filtered decks don't have their own daily limits"))
        }
        let configID = CollectionSchema.deckConfigID(kind: kind) ?? 1
        let shared = try decksUsingConfig(configID) > 1
        let now = Int64(Date().timeIntervalSince1970)
        let targetConfigID: Int64
        if shared {
            targetConfigID = try cloneDeckConfig(configID, named: row[0].string.replacingOccurrences(of: "\u{1f}", with: "::"), now: now)
            let updatedKind = CollectionSchema.settingDeckConfigID(kind, configID: targetConfigID)
            try db.run(
                "update decks set kind = ?, mtime_secs = ?, usn = -1 where id = ?",
                [.blob(updatedKind), .int(now), .int(deckID)]
            )
        } else {
            targetConfigID = configID
        }
        let blob = try db.query("select config from deck_config where id = ?", [.int(targetConfigID)]).first?.first?.data ?? Data()
        let updated = CollectionSchema.settingDailyLimits(blob, newPerDay: newPerDay, reviewsPerDay: reviewsPerDay)
        try db.run(
            "update deck_config set config = ?, mtime_secs = ?, usn = -1 where id = ?",
            [.blob(updated), .int(now), .int(targetConfigID)]
        )
        try db.run("update col set mod = ?", [.int(now * 1000)])
    }

    private func decksUsingConfig(_ configID: Int64) throws -> Int {
        var count = 0
        for row in try db.query("select kind from decks") {
            let kind = row[0].data
            if CollectionSchema.isFilteredDeck(kind) { continue }
            if (CollectionSchema.deckConfigID(kind: kind) ?? 1) == configID {
                count += 1
            }
        }
        return count
    }

    private func cloneDeckConfig(_ configID: Int64, named name: String, now: Int64) throws -> Int64 {
        let blob = try db.query("select config from deck_config where id = ?", [.int(configID)]).first?.first?.data ?? Data()
        var newID = now * 1000
        while try db.scalarInt("select exists(select 1 from deck_config where id = ?)", [.int(newID)]) == 1 {
            newID += 1
        }
        try db.run(
            "insert into deck_config (id, name, mtime_secs, usn, config) values (?, ?, ?, -1, ?)",
            [.int(newID), .text(name), .int(now), .blob(blob)]
        )
        return newID
    }

    func loadStudyCard(_ cardID: Int64) throws -> StudyCard {
        let rows = try db.query(
            """
            select c.id, c.nid, c.did, c.ord, c.type, c.queue, c.due, c.ivl, c.factor, c.reps, c.lapses, c.left, c.data,
                   n.mid, n.flds
            from cards c join notes n on n.id = c.nid where c.id = ?
            """,
            [.int(cardID)]
        )
        guard let row = rows.first else { throw AppError.message(L10n.t("找不到这张卡片", "Couldn't find this card")) }
        let noteTypeID = row[13].int64
        let values = row[14].string.components(separatedBy: "\u{1f}")
        let fieldNames = try db.query("select name from fields where ntid = ? order by ord", [.int(noteTypeID)]).map { $0[0].string }
        let fields = CardRenderer.fieldMap(names: fieldNames, values: values)
        let notetypeConfig = try db.query("select config from notetypes where id = ?", [.int(noteTypeID)]).first?.first?.data ?? Data()
        let parsed = CollectionSchema.notetypeConfig(notetypeConfig)
        let ordinal = Int(row[3].int64)
        let templateBlob = try db.query(
            "select config from templates where ntid = ? and ord = ?",
            [.int(noteTypeID), .int(Int64(parsed.isCloze ? 0 : ordinal))]
        ).first?.first?.data ?? Data()
        let template = CollectionSchema.templateConfig(templateBlob)
        let question = CardRenderer.render(
            template: template.question,
            fields: fields,
            frontSide: nil,
            ordinal: ordinal,
            isCloze: parsed.isCloze
        )
        let answer = CardRenderer.render(
            template: template.answer,
            fields: fields,
            frontSide: question,
            ordinal: ordinal,
            isCloze: parsed.isCloze
        )
        return StudyCard(
            id: row[0].int64,
            noteID: row[1].int64,
            deckID: row[2].int64,
            ordinal: ordinal,
            type: Int(row[4].int64),
            queue: Int(row[5].int64),
            due: Int(row[6].int64),
            interval: Int(row[7].int64),
            factor: Int(row[8].int64),
            reps: Int(row[9].int64),
            lapses: Int(row[10].int64),
            left: Int(row[11].int64),
            data: row[12].string,
            questionHTML: question,
            answerHTML: answer,
            css: parsed.css
        )
    }

    private func applyAnswer(_ card: inout StudyCard, rating: Rating, limits: DeckLimits, timing: SchedulerTiming, fuzz: Bool) {
        if card.type == 0 || card.type == 1 || card.type == 3 || card.queue == 0 || card.queue == 1 || card.queue == 3 {
            applyLearning(&card, rating: rating, limits: limits, timing: timing, fuzz: fuzz)
            return
        }
        if rating == .again {
            applyLearningAgain(&card, limits: limits, timing: timing, fuzz: fuzz)
            return
        }
        applyReview(&card, rating: rating, limits: limits, timing: timing, fuzz: fuzz)
    }

    private func applyLearning(_ card: inout StudyCard, rating: Rating, limits: DeckLimits, timing: SchedulerTiming, fuzz: Bool) {
        let steps = card.type == 3 || card.type == 2 ? limits.relearnSteps : limits.learnSteps
        let remaining = learningRemaining(card, steps: steps)
        switch rating {
        case .again:
            applyLearningAgain(&card, limits: limits, timing: timing, fuzz: fuzz)
        case .hard:
            let delay = hardLearningDelay(steps: steps, remaining: remaining)
            scheduleLearning(&card, delaySeconds: delay, remaining: remaining, timing: timing)
        case .good:
            if remaining <= 1 || steps.isEmpty {
                graduate(&card, easy: false, limits: limits, timing: timing, fuzz: fuzz)
            } else {
                let nextRemaining = remaining - 1
                let delay = stepDelay(steps: steps, remaining: nextRemaining)
                scheduleLearning(&card, delaySeconds: delay, remaining: nextRemaining, timing: timing)
            }
        case .easy:
            graduate(&card, easy: true, limits: limits, timing: timing, fuzz: fuzz)
        }
    }

    private func applyLearningAgain(_ card: inout StudyCard, limits: DeckLimits, timing: SchedulerTiming, fuzz: Bool) {
        let steps = card.type == 2 || card.type == 3 ? limits.relearnSteps : limits.learnSteps
        if card.type == 2 {
            card.lapses += 1
            card.factor = max(1300, (card.factor == 0 ? limits.initialEase : card.factor) - 200)
            card.type = 3
            let lapseInterval = Float(max(card.interval, 1)) * Float(limits.lapseMultiplier)
            card.interval = scheduledReviewInterval(lapseInterval, card: card, limits: limits, minimum: limits.minLapseInterval, fuzz: fuzz)
        } else if card.type == 0 {
            card.type = 1
        }
        let remaining = max(steps.count, 1)
        let delay = stepDelay(steps: steps, remaining: remaining)
        scheduleLearning(&card, delaySeconds: delay, remaining: remaining, timing: timing)
    }

    private func applyReview(_ card: inout StudyCard, rating: Rating, limits: DeckLimits, timing: SchedulerTiming, fuzz: Bool) {
        let currentInterval = Float(max(card.interval, 1))
        let daysLate = Float(max(0, timing.today - card.due))
        let factor = Float(card.factor == 0 ? limits.initialEase : card.factor) / 1000.0
        let hardMinimum = limits.hardMultiplier <= 1 ? 1 : card.interval + 1
        let hard = scheduledReviewInterval(currentInterval * Float(limits.hardMultiplier) * Float(limits.intervalMultiplier), card: card, limits: limits, minimum: hardMinimum, fuzz: fuzz)
        if rating == .hard {
            card.factor = max(1300, (card.factor == 0 ? limits.initialEase : card.factor) - 150)
            card.interval = hard
        } else {
            let goodMinimum = limits.hardMultiplier <= 1 ? card.interval + 1 : hard + 1
            let good = scheduledReviewInterval((currentInterval + daysLate / 2) * factor * Float(limits.intervalMultiplier), card: card, limits: limits, minimum: goodMinimum, fuzz: fuzz)
            if rating == .good {
                card.interval = good
            } else {
                card.factor = (card.factor == 0 ? limits.initialEase : card.factor) + 150
                card.interval = scheduledReviewInterval((currentInterval + daysLate) * factor * Float(limits.easyMultiplier) * Float(limits.intervalMultiplier), card: card, limits: limits, minimum: good + 1, fuzz: fuzz)
            }
        }
        card.type = 2
        card.queue = 2
        card.due = timing.today + card.interval
        card.left = 0
    }

    private func graduate(_ card: inout StudyCard, easy: Bool, limits: DeckLimits, timing: SchedulerTiming, fuzz: Bool) {
        if card.type == 3 {
            let bonus = easy ? 1 : 0
            card.interval = min(limits.maxInterval, max(limits.minLapseInterval, card.interval + bonus))
        } else {
            let ideal = easy ? limits.graduatingEasy : limits.graduatingGood
            card.interval = scheduledReviewInterval(Float(ideal), card: card, limits: limits, minimum: 1, fuzz: fuzz)
            if card.factor == 0 { card.factor = limits.initialEase }
        }
        card.type = 2
        card.queue = 2
        card.due = timing.today + card.interval
        card.left = 0
    }

    private func scheduleLearning(_ card: inout StudyCard, delaySeconds: Int, remaining: Int, timing: SchedulerTiming) {
        if card.type == 0 { card.type = 1 }
        if card.type == 2 { card.type = 3 }
        card.queue = 1
        card.due = Int(timing.now + Int64(delaySeconds))
        card.left = remaining
        if card.factor == 0 { card.factor = 2500 }
    }

    private func learningRemaining(_ card: StudyCard, steps: [Double]) -> Int {
        if card.type == 0 || card.queue == 0 { return max(steps.count, 1) }
        let left = card.left % 1000
        return left > 0 ? left : max(steps.count, 1)
    }

    private func stepDelay(steps: [Double], remaining: Int) -> Int {
        guard !steps.isEmpty else { return 60 }
        let index = max(0, steps.count - remaining)
        let minutes = steps[min(index, steps.count - 1)]
        return max(1, Int((minutes * 60).rounded()))
    }

    private func hardLearningDelay(steps: [Double], remaining: Int) -> Int {
        let current = stepDelay(steps: steps, remaining: remaining)
        if remaining >= steps.count {
            let next = steps.count > 1 ? stepDelay(steps: steps, remaining: remaining - 1) : current * 2
            return (current + max(current, next)) / 2
        }
        return current
    }

    private func scheduledReviewInterval(_ interval: Float, card: StudyCard, limits: DeckLimits, minimum: Int, fuzz: Bool) -> Int {
        let maximum = max(limits.maxInterval, 1)
        let minimum = min(max(minimum, 1), maximum)
        if fuzz {
            return IntervalBalancer.scheduledDays(store: self, card: card, interval: interval, minimum: minimum, maximum: maximum)
        }
        return min(max(Int(interval.rounded()), minimum), maximum)
    }

    private func formatInterval(seconds: Int, collapse: Int) -> String {
        let secs = Float(seconds)
        let minute: Float = 60
        let hour: Float = 3_600
        let day: Float = 86_400
        let year: Float = 365 * day
        let month: Float = year / 12
        let text: String
        if secs < minute {
            text = L10n.t("\(max(seconds, 0)) 秒", "\(max(seconds, 0))s")
        } else if secs < hour {
            text = L10n.t("\(Int((secs / minute).rounded())) 分", "\(Int((secs / minute).rounded()))m")
        } else if secs < day {
            text = formatDecimal((secs / hour * 10).rounded() / 10, unit: L10n.t("小时", "h"))
        } else if secs < month {
            text = L10n.t("\(Int((secs / day).rounded())) 天", "\(Int((secs / day).rounded()))d")
        } else if secs < year {
            text = formatDecimal((secs / month * 10).rounded() / 10, unit: L10n.t("月", "mo"))
        } else {
            text = formatDecimal((secs / year * 10).rounded() / 10, unit: L10n.t("年", "y"))
        }
        if seconds <= 0 { return text }
        return seconds < collapse ? "<" + text : text
    }

    private func formatDecimal(_ amount: Float, unit: String) -> String {
        if amount == amount.rounded() {
            return "\(Int(amount.rounded())) \(unit)"
        }
        return String(format: "%.1f \(unit)", amount)
    }
}

func intValue(_ value: Any) -> Int64 {
    if let number = value as? NSNumber { return number.int64Value }
    if let text = value as? String { return Int64(text) ?? 0 }
    if let value = value as? Int64 { return value }
    if let value = value as? Int { return Int64(value) }
    return 0
}

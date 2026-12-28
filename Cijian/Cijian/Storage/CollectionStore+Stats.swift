import Foundation

extension CollectionStore {
    func statsDashboard(scope: StatsDeckScope) throws -> StatsDashboard {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let today = try statsToday(clock: clock, deckIDs: ids)
        let due = try statsForecast(clock: clock, deckIDs: ids, days: 7)
        let heatmap = try statsDailySeries(clock: clock, deckIDs: ids, days: nil)
        return StatsDashboard(
            today: today,
            dueSoon: due.points,
            dueTomorrow: due.tomorrow,
            dueWeekTotal: due.total,
            heatmap: rankedHeatmap(heatmap.points),
            cards: try statsCardCounts(deckIDs: ids),
            recentDecks: try statsRecentDecks(clock: clock)
        )
    }

    func statsReviewSeries(scope: StatsDeckScope, range: StatsRange) throws -> StatsSeriesSummary {
        let clock = try statsClock()
        var summary = try statsDailySeries(clock: clock, deckIDs: try scopedDeckIDs(scope), days: range.days)
        summary.points = compressed(summary.points)
        return summary
    }

    func statsAddedSeries(scope: StatsDeckScope, range: StatsRange) throws -> StatsSeriesSummary {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let startDay: Int
        if let days = range.days {
            startDay = clock.today - days + 1
        } else {
            startDay = try firstStudyDay(clock: clock, deckIDs: ids)
        }
        let startMS = range.days == nil ? 0 : try dayStartMS(day: startDay, clock: clock)
        let endMS = try dayStartMS(day: clock.today + 1, clock: clock)
        var counts: [Int: Int] = [:]
        let filter = deckFilter(ids, column: "did")
        let rows = try db.query(
            """
            select id, count()
            from cards
            where id >= ? and id < ? \(filter.sql)
            group by id
            """,
            [.int(startMS), .int(endMS)] + filter.args
        )
        var total = 0
        for row in rows {
            let day = StudyDayClock.dayIndex(for: row[0].int64 / 1000, createdAt: clock.crt, rollover: clock.rollover)
            let count = Int(row[1].int64)
            counts[day, default: 0] += count
            total += count
        }
        var points: [StatsDayPoint] = []
        var studyDays = 0
        let seriesStart = range.days == nil ? min(startDay, counts.keys.min() ?? startDay) : startDay
        if seriesStart <= clock.today {
            for day in seriesStart...clock.today {
                let count = counts[day] ?? 0
                if count > 0 { studyDays += 1 }
                points.append(
                    StatsDayPoint(
                        day: day,
                        date: date(for: day, clock: clock),
                        reviews: count,
                        cards: count,
                        milliseconds: 0
                    )
                )
            }
        }
        return StatsSeriesSummary(
            points: compressed(points),
            studyDays: studyDays,
            totalDays: max(points.count, 1),
            reviews: total,
            cardsAdded: total
        )
    }

    func statsAvailableRanges(scope: StatsDeckScope, forecast: Bool) throws -> [StatsRange] {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let span: Int
        if forecast {
            span = try maxFutureDueOffset(clock: clock, deckIDs: ids)
        } else {
            let start = try firstStudyDay(clock: clock, deckIDs: ids)
            span = max(1, clock.today - start + 1)
        }
        return StatsRange.options(spanDays: span)
    }

    func statsHeatmap(scope: StatsDeckScope, range: StatsRange, includeForecast: Bool) throws -> (points: [StatsDayPoint], today: Int) {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        var points = rankedHeatmap(try statsDailySeries(clock: clock, deckIDs: ids, days: range.days).points)
        if includeForecast {
            let forecastDays = try maxFutureDueOffset(clock: clock, deckIDs: ids)
            let forecast = try statsForecast(clock: clock, deckIDs: ids, days: forecastDays)
            let ranked = rankValues(forecast.points.map(\.count))
            for (index, item) in forecast.points.enumerated() where item.offset > 0 {
                points.append(
                    StatsDayPoint(
                        day: clock.today + item.offset,
                        date: date(for: clock.today + item.offset, clock: clock),
                        reviews: item.count,
                        cards: 0,
                        milliseconds: 0,
                        level: item.count == 0 ? 0 : ranked[index]
                    )
                )
            }
        }
        return (points, clock.today)
    }

    func statsForecast(scope: StatsDeckScope, range: StatsRange) throws -> StatsForecast {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let days: Int
        switch range {
        case .month: days = 31
        case .quarter: days = 92
        case .year: days = 365
        case .all:
            days = try maxFutureDueOffset(clock: clock, deckIDs: ids)
        }
        return try statsForecast(clock: clock, deckIDs: ids, days: max(days, 1))
    }

    func statsCardCounts(scope: StatsDeckScope) throws -> StatsCardCounts {
        try statsCardCounts(deckIDs: try scopedDeckIDs(scope))
    }

    func statsIntervals(scope: StatsDeckScope, span: StatsIntervalSpan) throws -> (buckets: [StatsBucket], median: Int) {
        let ids = try scopedDeckIDs(scope)
        let filter = deckFilter(ids, column: "did")
        let values = try db.query(
            "select ivl from cards where type = 2 and queue >= 0 \(filter.sql) order by ivl",
            filter.args
        ).map { max(0, Int($0[0].int64)) }
        let median = percentile(values, 0.5)
        let cap: Int
        switch span {
        case .month: cap = 31
        case .half: cap = max(percentile(values, 0.5), 1)
        case .most: cap = max(percentile(values, 0.95), 1)
        case .all: cap = max(values.last ?? 1, 1)
        }
        return (histogram(values, cap: cap, unit: L10n.t("天", "d")), median)
    }

    func statsEase(scope: StatsDeckScope) throws -> (buckets: [StatsBucket], median: Int) {
        let ids = try scopedDeckIDs(scope)
        let filter = deckFilter(ids, column: "did")
        let values = try db.query(
            "select factor from cards where type = 2 and queue >= 0 and factor > 0 \(filter.sql) order by factor",
            filter.args
        ).map { Int(($0[0].int64 + 5) / 10) }
        let median = percentile(values, 0.5)
        var counts: [Int: Int] = [:]
        for value in values {
            let bucket = (value / 10) * 10
            counts[bucket, default: 0] += 1
        }
        let buckets = counts.keys.sorted().map { StatsBucket(label: "\($0)%", count: counts[$0] ?? 0) }
        return (buckets, median)
    }

    func statsAnswerButtons(scope: StatsDeckScope, range: StatsRange) throws -> [StatsAnswerGroup] {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let startMS = try rangeStartMS(clock: clock, days: range.days, deckIDs: ids)
        let filter = revlogFilter(ids)
        let rows = try db.query(
            """
            select
              case
                when revlog.type in (0, 2) then 0
                when revlog.lastIvl >= 21 then 2
                else 1
              end as grp,
              revlog.ease,
              count()
            from revlog \(filter.join)
            where revlog.id >= ? and revlog.type between 0 and 3 \(filter.sql)
            group by grp, revlog.ease
            """,
            [.int(startMS)] + filter.args
        )
        var groups = [
            StatsAnswerGroup(title: L10n.t("学习中", "Learning"), again: 0, hard: 0, good: 0, easy: 0),
            StatsAnswerGroup(title: L10n.t("欠熟练", "Young"), again: 0, hard: 0, good: 0, easy: 0),
            StatsAnswerGroup(title: L10n.t("已熟练", "Mature"), again: 0, hard: 0, good: 0, easy: 0)
        ]
        for row in rows {
            let index = Int(row[0].int64)
            guard groups.indices.contains(index) else { continue }
            let count = Int(row[2].int64)
            switch Int(row[1].int64) {
            case 1: groups[index].again += count
            case 2: groups[index].hard += count
            case 3: groups[index].good += count
            case 4: groups[index].easy += count
            default: break
            }
        }
        return groups
    }

    func statsRetention(scope: StatsDeckScope, maturity: StatsMaturityFilter) throws -> [StatsRetentionRow] {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let startStudy = try firstStudyDay(clock: clock, deckIDs: ids)
        let span = max(1, clock.today - startStudy + 1)
        var periods: [(String, Int?)] = [
            (L10n.t("今天", "Today"), 1),
            (L10n.t("昨天", "Yesterday"), 2),
            (L10n.t("上周", "Last week"), 7)
        ]
        if span >= 31 { periods.append((L10n.t("上个月", "Last month"), 31)) }
        periods.append((L10n.t("全部", "All"), nil))
        return try periods.map { title, days in
            let startDay: Int
            let endDay: Int
            if title == L10n.t("昨天", "Yesterday") {
                startDay = clock.today - 1
                endDay = clock.today - 1
            } else if let days {
                startDay = clock.today - days + 1
                endDay = clock.today
            } else {
                startDay = startStudy
                endDay = clock.today
            }
            return try retentionRow(
                title: title,
                clock: clock,
                deckIDs: ids,
                startDay: startDay,
                endDay: endDay,
                maturity: maturity
            )
        }
    }

    func statsHourly(scope: StatsDeckScope, range: StatsRange) throws -> [StatsHourPoint] {
        let clock = try statsClock()
        let ids = try scopedDeckIDs(scope)
        let startMS = try rangeStartMS(clock: clock, days: range.days, deckIDs: ids)
        let filter = revlogFilter(ids)
        let rows = try db.query(
            """
            select cast(strftime('%H', revlog.id / 1000, 'unixepoch', 'localtime') as integer) as hour,
                   count(),
                   sum(case when revlog.ease > 1 then 1 else 0 end)
            from revlog \(filter.join)
            where revlog.id >= ? and revlog.type between 0 and 3 \(filter.sql)
            group by hour
            """,
            [.int(startMS)] + filter.args
        )
        var map: [Int: (Int, Int)] = [:]
        for row in rows {
            map[Int(row[0].int64)] = (Int(row[1].int64), Int(row[2].int64))
        }
        return (0..<24).map { hour in
            let item = map[hour] ?? (0, 0)
            let rate = item.0 > 0 ? Double(item.1) * 100.0 / Double(item.0) : nil
            return StatsHourPoint(hour: hour, reviews: item.0, successRate: rate)
        }
    }

    func statsDeckChoices() throws -> [DeckSummary] {
        try decksForStudy()
    }

    // MARK: - Internals

    private struct StatsClock {
        var crt: Int64
        var today: Int
        var rollover: Int
    }

    private func statsClock() throws -> StatsClock {
        let createdAt = try collectionCreatedAt()
        let timing = try schedulerTiming()
        return StatsClock(crt: createdAt, today: timing.today, rollover: timing.rollover)
    }

    private func scopedDeckIDs(_ scope: StatsDeckScope) throws -> [Int64]? {
        if let deckID = scope.deckID {
            let name = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
            return try childDeckIDs(deckID: deckID, deckName: name)
        }
        return try studyDeckIDs()
    }

    func archiveDeckID() throws -> Int64? {
        try db.query("select id from decks where name = ?", [.text(CollectionFactory.archiveDeckName)]).first?.first?.int64
    }

    func studyDeckIDs() throws -> [Int64] {
        let archiveID = try archiveDeckID()
        return try db.query("select id from decks").compactMap { row in
            let id = row[0].int64
            if let archiveID, id == archiveID { return nil }
            return id
        }
    }

    private func dayStartMS(day: Int, clock: StatsClock) throws -> Int64 {
        StudyDayClock.dayStart(day: day, createdAt: clock.crt, rollover: clock.rollover) * 1000
    }

    private func date(for day: Int, clock: StatsClock) -> Date {
        StudyDayClock.displayDate(day: day, createdAt: clock.crt, rollover: clock.rollover)
    }

    private func rangeStartMS(clock: StatsClock, days: Int?, deckIDs: [Int64]?) throws -> Int64 {
        let start: Int
        if let days {
            start = clock.today - days + 1
        } else {
            start = try firstStudyDay(clock: clock, deckIDs: deckIDs)
        }
        return try dayStartMS(day: start, clock: clock)
    }

    private func firstStudyDay(clock: StatsClock, deckIDs: [Int64]?) throws -> Int {
        let filter = revlogFilter(deckIDs)
        let first = try db.scalarInt(
            "select coalesce(min(revlog.id), 0) from revlog \(filter.join) where revlog.type between 0 and 3 \(filter.sql)",
            filter.args
        )
        if first <= 0 { return clock.today }
        return StudyDayClock.dayIndex(for: first / 1000, createdAt: clock.crt, rollover: clock.rollover)
    }

    private func deckFilter(_ ids: [Int64]?, column: String) -> (sql: String, args: [SQLiteValue]) {
        guard let ids else { return ("", []) }
        if ids.isEmpty { return (" and 0", []) }
        return (" and \(column) in (\(ids.map { _ in "?" }.joined(separator: ",")))", ids.map { .int($0) })
    }

    private func revlogFilter(_ ids: [Int64]?) -> (join: String, sql: String, args: [SQLiteValue]) {
        guard let ids else { return ("", "", []) }
        if ids.isEmpty { return ("", " and 0", []) }
        return (
            "join cards on cards.id = revlog.cid",
            " and cards.did in (\(ids.map { _ in "?" }.joined(separator: ",")))",
            ids.map { .int($0) }
        )
    }

    private func statsToday(clock: StatsClock, deckIDs: [Int64]?) throws -> StatsToday {
        let start = try dayStartMS(day: clock.today, clock: clock)
        let filter = revlogFilter(deckIDs)
        let row = try db.query(
            """
            select count(),
                   count(distinct revlog.cid),
                   coalesce(sum(revlog.time), 0),
                   coalesce(sum(case when revlog.ease = 1 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.type = 0 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.type = 1 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.type = 2 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.type = 3 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.lastIvl >= 21 then 1 else 0 end), 0),
                   coalesce(sum(case when revlog.lastIvl >= 21 and revlog.ease > 1 then 1 else 0 end), 0)
            from revlog \(filter.join)
            where revlog.id >= ? and revlog.type between 0 and 3 \(filter.sql)
            """,
            [.int(start)] + filter.args
        ).first
        return StatsToday(
            cards: Int(row?[1].int64 ?? 0),
            reviews: Int(row?[0].int64 ?? 0),
            milliseconds: Int(row?[2].int64 ?? 0),
            again: Int(row?[3].int64 ?? 0),
            learn: Int(row?[4].int64 ?? 0),
            review: Int(row?[5].int64 ?? 0),
            relearn: Int(row?[6].int64 ?? 0),
            filtered: Int(row?[7].int64 ?? 0),
            matureReviews: Int(row?[8].int64 ?? 0),
            maturePassed: Int(row?[9].int64 ?? 0)
        )
    }

    private func statsDailySeries(clock: StatsClock, deckIDs: [Int64]?, days: Int?) throws -> StatsSeriesSummary {
        let startDay: Int
        if let days {
            startDay = clock.today - days + 1
        } else {
            startDay = try firstStudyDay(clock: clock, deckIDs: deckIDs)
        }
        let startMS = try dayStartMS(day: startDay, clock: clock)
        let filter = revlogFilter(deckIDs)
        let rows = try db.query(
            """
            select revlog.id, revlog.cid, revlog.time, revlog.type
            from revlog \(filter.join)
            where revlog.id >= ? and revlog.type between 0 and 3 \(filter.sql)
            """,
            [.int(startMS)] + filter.args
        )
        var reviewCounts: [Int: Int] = [:]
        var cardSets: [Int: Set<Int64>] = [:]
        var milliseconds: [Int: Int] = [:]
        var learnCounts: [Int: Int] = [:]
        var reviewTypeCounts: [Int: Int] = [:]
        var relearnCounts: [Int: Int] = [:]
        var filteredCounts: [Int: Int] = [:]
        for row in rows {
            let day = StudyDayClock.dayIndex(for: row[0].int64 / 1000, createdAt: clock.crt, rollover: clock.rollover)
            reviewCounts[day, default: 0] += 1
            cardSets[day, default: []].insert(row[1].int64)
            milliseconds[day, default: 0] += Int(row[2].int64)
            switch Int(row[3].int64) {
            case 0: learnCounts[day, default: 0] += 1
            case 1: reviewTypeCounts[day, default: 0] += 1
            case 2: relearnCounts[day, default: 0] += 1
            case 3: filteredCounts[day, default: 0] += 1
            default: break
            }
        }
        var map: [Int: StatsDayPoint] = [:]
        for day in reviewCounts.keys {
            map[day] = StatsDayPoint(
                day: day,
                date: date(for: day, clock: clock),
                reviews: reviewCounts[day] ?? 0,
                cards: cardSets[day]?.count ?? 0,
                milliseconds: milliseconds[day] ?? 0,
                learn: learnCounts[day] ?? 0,
                review: reviewTypeCounts[day] ?? 0,
                relearn: relearnCounts[day] ?? 0,
                filtered: filteredCounts[day] ?? 0
            )
        }
        var points: [StatsDayPoint] = []
        var studyDays = 0
        var reviews = 0
        if startDay <= clock.today {
            for day in startDay...clock.today {
                let point = map[day] ?? StatsDayPoint(day: day, date: date(for: day, clock: clock), reviews: 0, cards: 0, milliseconds: 0)
                if point.reviews > 0 { studyDays += 1 }
                reviews += point.reviews
                points.append(point)
            }
        }
        return StatsSeriesSummary(
            points: points,
            studyDays: studyDays,
            totalDays: points.count,
            reviews: reviews
        )
    }

    private func compressed(_ points: [StatsDayPoint]) -> [StatsDayPoint] {
        guard points.count > 120 else { return points }
        var weeks: [StatsDayPoint] = []
        var index = 0
        while index < points.count {
            let slice = Array(points[index..<min(index + 7, points.count)])
            weeks.append(
                StatsDayPoint(
                    day: slice[0].day,
                    date: slice[0].date,
                    reviews: slice.reduce(0) { $0 + $1.reviews },
                    cards: slice.reduce(0) { $0 + $1.cards },
                    milliseconds: slice.reduce(0) { $0 + $1.milliseconds },
                    learn: slice.reduce(0) { $0 + $1.learn },
                    review: slice.reduce(0) { $0 + $1.review },
                    relearn: slice.reduce(0) { $0 + $1.relearn },
                    filtered: slice.reduce(0) { $0 + $1.filtered }
                )
            )
            index += 7
        }
        return weeks
    }

    private func statsForecast(clock: StatsClock, deckIDs: [Int64]?, days: Int) throws -> StatsForecast {
        let filter = deckFilter(deckIDs, column: "did")
        let rows = try db.query(
            """
            select case when due < ? then 0 else due - ? end as offset, count()
            from cards
            where queue = 2 \(filter.sql)
            group by offset
            """,
            [.int(Int64(clock.today)), .int(Int64(clock.today))] + filter.args
        )
        var counts: [Int: Int] = [:]
        for row in rows {
            counts[Int(row[0].int64)] = Int(row[1].int64)
        }
        var points: [StatsDuePoint] = []
        var running = 0
        var total = 0
        for offset in 0..<days {
            let count = counts[offset] ?? 0
            running += count
            total += count
            points.append(StatsDuePoint(offset: offset, count: count, cumulative: running))
        }
        let workloadRows = try db.query(
            "select ivl from cards where queue = 2 and ivl > 0 \(filter.sql)",
            filter.args
        )
        let workload = workloadRows.reduce(0.0) { $0 + 1.0 / Double(max($1[0].int64, 1)) }
        return StatsForecast(
            points: points,
            total: total,
            averagePerDay: days > 0 ? Double(total) / Double(days) : 0,
            tomorrow: counts[1] ?? 0,
            dailyWorkload: Int(workload.rounded())
        )
    }

    private func maxFutureDueOffset(clock: StatsClock, deckIDs: [Int64]?) throws -> Int {
        let filter = deckFilter(deckIDs, column: "did")
        let maxDue = try db.scalarInt("select coalesce(max(due), 0) from cards where queue = 2 \(filter.sql)", filter.args)
        return max(1, Int(maxDue) - clock.today + 1)
    }

    private func statsCardCounts(deckIDs: [Int64]?) throws -> StatsCardCounts {
        let filter = deckFilter(deckIDs, column: "did")
        var counts = StatsCardCounts()
        counts.suspended = Int(try db.scalarInt("select count() from cards where queue = -1 \(filter.sql)", filter.args))
        counts.buried = Int(try db.scalarInt("select count() from cards where queue in (-2, -3) \(filter.sql)", filter.args))
        counts.unseen = Int(try db.scalarInt("select count() from cards where queue >= 0 and type = 0 \(filter.sql)", filter.args))
        counts.learning = Int(try db.scalarInt("select count() from cards where queue >= 0 and type = 1 \(filter.sql)", filter.args))
        counts.relearning = Int(try db.scalarInt("select count() from cards where queue >= 0 and type = 3 \(filter.sql)", filter.args))
        counts.young = Int(try db.scalarInt("select count() from cards where queue >= 0 and type = 2 and ivl < 21 \(filter.sql)", filter.args))
        counts.mature = Int(try db.scalarInt("select count() from cards where queue >= 0 and type = 2 and ivl >= 21 \(filter.sql)", filter.args))
        return counts
    }

    private func statsRecentDecks(clock: StatsClock) throws -> [StatsRecentDeck] {
        let startMS = try dayStartMS(day: clock.today - 30, clock: clock)
        let rows = try db.query(
            """
            select cards.did, decks.name, max(revlog.id)
            from revlog
            join cards on cards.id = revlog.cid
            join decks on decks.id = cards.did
            where revlog.id >= ? and revlog.type between 0 and 3
              and decks.name != ?
            group by cards.did
            order by max(revlog.id) desc
            """,
            [.int(startMS), .text(CollectionFactory.archiveDeckName)]
        )
        return rows.map { row in
            StatsRecentDeck(
                id: row[0].int64,
                name: row[1].string
            )
        }
    }

    private func retentionRow(
        title: String,
        clock: StatsClock,
        deckIDs: [Int64]?,
        startDay: Int,
        endDay: Int,
        maturity: StatsMaturityFilter
    ) throws -> StatsRetentionRow {
        let startMS = try dayStartMS(day: startDay, clock: clock)
        let endMS = try dayStartMS(day: endDay + 1, clock: clock)
        let filter = revlogFilter(deckIDs)
        func rate(extra: String) throws -> (Double?, Int) {
            let row = try db.query(
                """
                select count(), coalesce(sum(case when revlog.ease > 1 then 1 else 0 end), 0)
                from revlog \(filter.join)
                where revlog.id >= ? and revlog.id < ? and revlog.type = 1 and revlog.lastIvl >= 1 \(extra) \(filter.sql)
                """,
                [.int(startMS), .int(endMS)] + filter.args
            ).first
            let total = Int(row?[0].int64 ?? 0)
            let passed = Int(row?[1].int64 ?? 0)
            guard total > 0 else { return (nil, 0) }
            return (Double(passed) * 100.0 / Double(total), total)
        }
        let young = try rate(extra: "and revlog.lastIvl < 21")
        let mature = try rate(extra: "and revlog.lastIvl >= 21")
        let all = try rate(extra: "")
        let total: Int
        switch maturity {
        case .young: total = young.1
        case .mature: total = mature.1
        case .all: total = all.1
        }
        return StatsRetentionRow(
            title: title,
            youngRate: young.0,
            matureRate: mature.0,
            allRate: all.0,
            total: total
        )
    }

    private func rankedHeatmap(_ points: [StatsDayPoint]) -> [StatsDayPoint] {
        let levels = rankValues(points.map(\.reviews))
        return zip(points, levels).map { point, level in
            var copy = point
            copy.level = point.reviews == 0 ? 0 : level
            return copy
        }
    }

    private func rankValues(_ values: [Int]) -> [Int] {
        let studied = values.filter { $0 > 0 }.sorted()
        guard !studied.isEmpty else { return Array(repeating: 0, count: values.count) }
        return values.map { value in
            guard value > 0 else { return 0 }
            let rank = studied.lastIndex(where: { $0 <= value }) ?? 0
            let percentile = Double(rank) / Double(max(studied.count - 1, 1))
            switch percentile {
            case ..<0.25: return 1
            case ..<0.50: return 2
            case ..<0.75: return 3
            default: return 4
            }
        }
    }

    private func percentile(_ values: [Int], _ p: Double) -> Int {
        guard !values.isEmpty else { return 0 }
        let index = min(values.count - 1, max(0, Int((Double(values.count - 1) * p).rounded())))
        return values[index]
    }

    private func histogram(_ values: [Int], cap: Int, unit: String) -> [StatsBucket] {
        guard !values.isEmpty else { return [] }
        let width = max(1, cap / 12)
        var counts: [Int: Int] = [:]
        for value in values where value <= cap {
            let bucket = (value / width) * width
            counts[bucket, default: 0] += 1
        }
        return counts.keys.sorted().map { start in
            let end = start + width - 1
            let label = width == 1 ? "\(start)\(unit)" : "\(start)-\(end)\(unit)"
            return StatsBucket(label: label, count: counts[start] ?? 0)
        }
    }
}

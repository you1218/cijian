import Charts
import SwiftUI

enum StatsTheme {
    static func heatColor(level: Int, forecast: Bool = false) -> Color {
        if level <= 0 { return Color.secondary.opacity(0.12) }
        let base = forecast ? Color.blue : Color.green
        switch level {
        case 1: return base.opacity(0.28)
        case 2: return base.opacity(0.48)
        case 3: return base.opacity(0.72)
        default: return base.opacity(0.95)
        }
    }
}

enum StatsCopy {
    static var filteredTitle: String { L10n.t("已筛选", "Filtered") }
    static var filteredHint: String { L10n.t("在筛选牌组里完成的复习。筛选牌组是临时抽出来的一组卡片，比如自定义学习里单独拿出来练的那些。平时按普通牌组学习时，这项是 0。", "Reviews done in a filtered deck. A filtered deck is a temporary group of cards, such as cards pulled out for custom study. This is 0 during ordinary deck study.") }
    static var heatmapHint: String { L10n.t("颜色越深，表示当天复习越多。点某一天可以看完整记录，左右切换日期。", "Darker colors mean more reviews that day. Tap a day to see the full record, and swipe to change dates.") }
    static var easeHint: String { L10n.t("简易度越低，这张卡片出现得越勤。", "Lower ease means the card appears more often.") }
    static var retentionHint: String { L10n.t("只统计间隔大于等于 1 天的复习。", "Only reviews with an interval of at least 1 day are counted.") }
    static var todayHint: String { L10n.t("这里是今天的学习情况。点这块可以打开完整统计。", "This is today's study summary. Tap it to open full statistics.") }
}

struct StatsHintButton: View {
    var title: String
    var message: String
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .alert(title, isPresented: $showing) {
            Button(L10n.t("好", "OK"), role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

struct StatsSectionCard<Content: View>: View {
    var title: String
    var subtitle: String? = nil
    var hintTitle: String? = nil
    var hintMessage: String? = nil
    var showsDisclosure = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.headline)
                    if let hintTitle, let hintMessage {
                        StatsHintButton(title: hintTitle, message: hintMessage)
                    }
                    if showsDisclosure {
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StatsMetricRow: View {
    var title: String
    var value: String
    var hintTitle: String? = nil
    var hintMessage: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let hintTitle, let hintMessage {
                StatsHintButton(title: hintTitle, message: hintMessage)
            }
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}

struct StatsRangePicker: View {
    @Binding var range: StatsRange
    var options: [StatsRange]

    var body: some View {
        Picker(L10n.t("范围", "Range"), selection: $range) {
            ForEach(options) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }
}

func resolvedStatsRange(_ range: StatsRange, options: [StatsRange], resetToFirst: Bool) -> StatsRange {
    if resetToFirst || !options.contains(range) {
        return options.first ?? .all
    }
    return range
}

struct StatsScopeBar: View {
    @EnvironmentObject private var session: StatsSession

    var body: some View {
        if session.locksScope {
            HStack(spacing: 8) {
                Text(L10n.t("牌组", "Deck"))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(session.scope.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        } else {
            StatsDeckBar()
        }
    }
}

struct StatsDeckBar: View {
    @EnvironmentObject private var session: StatsSession
    @State private var picking = false

    var body: some View {
        Button {
            picking = true
        } label: {
            HStack(spacing: 8) {
                Text(L10n.t("牌组", "Deck"))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(session.scope.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking) {
            StatsDeckTreeSheet()
                .environmentObject(session)
        }
        .accessibilityLabel(L10n.t("选择牌组", "Choose deck"))
        .accessibilityValue(session.scope.title)
    }
}

struct StatsDeckTreeSheet: View {
    @EnvironmentObject private var session: StatsSession
    @Environment(\.dismiss) private var dismiss
    @State private var expandedIDs: Set<Int64> = []

    var body: some View {
        NavigationStack {
            List {
                Button {
                    choose(.all)
                } label: {
                    HStack {
                        Text(L10n.t("全部牌组", "All decks"))
                        Spacer()
                        if session.scope == .all {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .foregroundStyle(.primary)

                ForEach(visibleRows) { row in
                    HStack(spacing: 8) {
                        if row.hasChildren {
                            Button {
                                toggle(row.deck.id)
                            } label: {
                                Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Color.clear.frame(width: 28, height: 32)
                        }
                        Button {
                            choose(.deck(id: row.deck.id, name: row.deck.name))
                        } label: {
                            HStack {
                                Text(row.deck.shortName)
                                Spacer()
                                if session.scope.deckID == row.deck.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                    .padding(.leading, CGFloat(row.depth) * 16)
                    .contentShape(Rectangle())
                }
            }
            .navigationTitle(L10n.t("选择牌组", "Choose deck"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel")) { dismiss() }
                }
            }
            .onAppear(perform: seedExpansion)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var visibleRows: [DeckTreeRow] {
        let decks = session.decks
        let childrenByParent = Dictionary(grouping: decks, by: { $0.parentName ?? "" })
        let roots = decks.filter { deck in
            guard let parent = deck.parentName else { return true }
            return !decks.contains(where: { $0.name == parent })
        }
        var rows: [DeckTreeRow] = []
        func walk(_ deck: DeckSummary, depth: Int) {
            let children = (childrenByParent[deck.name] ?? []).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            let expanded = expandedIDs.contains(deck.id)
            rows.append(DeckTreeRow(deck: deck, depth: depth, hasChildren: !children.isEmpty, expanded: expanded))
            if expanded {
                for child in children { walk(child, depth: depth + 1) }
            }
        }
        for root in roots.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            walk(root, depth: 0)
        }
        return rows
    }

    private func seedExpansion() {
        let parents = Set(session.decks.compactMap(\.parentName))
        expandedIDs = Set(session.decks.compactMap { parents.contains($0.name) ? $0.id : nil })
    }

    private func toggle(_ id: Int64) {
        if expandedIDs.contains(id) {
            expandedIDs.remove(id)
        } else {
            expandedIDs.insert(id)
        }
    }

    private func choose(_ scope: StatsDeckScope) {
        session.scope = scope
        session.remember()
        dismiss()
    }
}

struct StatsTodayCard: View {
    var today: StatsToday
    var compact = false
    var hintTitle: String? = nil
    var hintMessage: String? = nil
    var showsDisclosure = false

    var body: some View {
        StatsSectionCard(
            title: L10n.t("今天", "Today"),
            subtitle: today.reviews == 0 ? L10n.t("今天还没有学习记录", "No study records yet today") : L10n.t("今天在 \(today.minutesText) 分内背过 \(today.cards) 张卡片", "Studied \(today.cards) cards today in \(today.minutesText) min"),
            hintTitle: hintTitle,
            hintMessage: hintMessage,
            showsDisclosure: showsDisclosure
        ) {
            HStack(spacing: 12) {
                metricTile(L10n.t("卡片", "Cards"), "\(today.cards)")
                metricTile(L10n.t("回答", "Answers"), "\(today.reviews)")
                metricTile(L10n.t("用时", "Time"), L10n.t("\(today.minutesText) 分", "\(today.minutesText) min"))
            }
            if !compact {
                StatsMetricRow(title: L10n.t("平均每张", "Average per card"), value: L10n.t("\(today.averageSecondsText) 秒", "\(today.averageSecondsText)s"))
                StatsMetricRow(title: L10n.t("重来", "Again"), value: "\(today.again)（\(today.againPercentText)）")
                StatsMetricRow(title: L10n.t("学习", "Learn"), value: "\(today.learn)")
                StatsMetricRow(title: L10n.t("复习", "Review"), value: "\(today.review)")
                StatsMetricRow(title: L10n.t("重新学习", "Relearn"), value: "\(today.relearn)")
                StatsMetricRow(
                    title: StatsCopy.filteredTitle,
                    value: "\(today.filtered)",
                    hintTitle: StatsCopy.filteredTitle,
                    hintMessage: StatsCopy.filteredHint
                )
                if let mature = today.maturePassText {
                    Text(mature)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func metricTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.monospacedDigit().weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatsHeatmapView: View {
    var points: [StatsDayPoint]
    var today: Int
    var selectedDay: Int? = nil
    var onSelect: ((StatsDayPoint) -> Void)?

    private let cell: CGFloat = 11
    private let gap: CGFloat = 3

    var body: some View {
        let columns = weekColumns
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: gap) {
                        VStack(alignment: .trailing, spacing: gap) {
                            ForEach(Array([L10n.t("日", "S"), L10n.t("一", "M"), L10n.t("二", "T"), L10n.t("三", "W"), L10n.t("四", "T"), L10n.t("五", "F"), L10n.t("六", "S")].enumerated()), id: \.offset) { _, label in
                                Text(label)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 14, height: cell)
                            }
                        }
                        ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { row in
                                    cellView(column[row])
                                }
                            }
                            .id(index)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    proxy.scrollTo(max(columns.count - 1, 0), anchor: .trailing)
                }
            }
            HStack(spacing: 6) {
                Text(L10n.t("少", "Less"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(StatsTheme.heatColor(level: level))
                        .frame(width: 11, height: 11)
                }
                Text(L10n.t("多", "More"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var weekColumns: [[StatsDayPoint?]] {
        guard let first = points.first else { return [] }
        let calendar = Calendar.current
        let leading = calendar.component(.weekday, from: first.date) - 1
        var cells: [StatsDayPoint?] = Array(repeating: nil, count: leading) + points.map { Optional($0) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { start in
            Array(cells[start..<min(start + 7, cells.count)])
        }
    }

    @ViewBuilder
    private func cellView(_ point: StatsDayPoint?) -> some View {
        let forecast = (point?.day ?? 0) > today
        let selected = point?.day == selectedDay
        RoundedRectangle(cornerRadius: 2)
            .fill(point == nil ? Color.clear : StatsTheme.heatColor(level: point?.level ?? 0, forecast: forecast))
            .frame(width: cell, height: cell)
            .overlay {
                if point?.day == today || selected {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(selected ? Color.accentColor : Color.primary.opacity(0.55), lineWidth: selected ? 1.5 : 1)
                }
            }
            .onTapGesture {
                if let point { onSelect?(point) }
            }
    }
}

struct StatsDayInspector: View {
    var points: [StatsDayPoint]
    var today: Int
    @Binding var selected: StatsDayPoint?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let day = current {
                    dateSwitcher(day)
                    VStack(spacing: 10) {
                        if day.day > today {
                            StatsMetricRow(title: L10n.t("到期复习", "Due reviews"), value: L10n.reviews(day.reviews))
                        } else {
                            StatsMetricRow(title: L10n.t("卡片", "Cards"), value: L10n.cards(day.cards))
                            StatsMetricRow(title: L10n.t("回答", "Answers"), value: L10n.reviews(day.reviews))
                            StatsMetricRow(title: L10n.t("用时", "Time"), value: L10n.t(String(format: "%.2f 分", day.minutes), String(format: "%.2f min", day.minutes)))
                            StatsMetricRow(title: L10n.t("平均每张", "Average per card"), value: L10n.t("\(day.averageSecondsText) 秒", "\(day.averageSecondsText)s"))
                            StatsMetricRow(title: L10n.t("学习", "Learn"), value: "\(day.learn)")
                            StatsMetricRow(title: L10n.t("复习", "Review"), value: "\(day.review)")
                            StatsMetricRow(title: L10n.t("重新学习", "Relearn"), value: "\(day.relearn)")
                            StatsMetricRow(
                                title: StatsCopy.filteredTitle,
                                value: "\(day.filtered)",
                                hintTitle: StatsCopy.filteredTitle,
                                hintMessage: StatsCopy.filteredHint
                            )
                        }
                    }
                    if day.reviews == 0 && day.day <= today {
                        Text(L10n.t("这天没有学习", "No study on this day"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle(L10n.t("当天学习", "Day details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("完成", "Done")) { selected = nil }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 40).onEnded { value in
                    if value.translation.width < -40 {
                        move(1)
                    } else if value.translation.width > 40 {
                        move(-1)
                    }
                }
            )
        }
        .presentationDetents([.height(460)])
        .presentationDragIndicator(.visible)
    }

    private var current: StatsDayPoint? {
        guard let selected else { return nil }
        return points.first(where: { $0.day == selected.day }) ?? selected
    }

    private func dateSwitcher(_ day: StatsDayPoint) -> some View {
        HStack {
            Button {
                move(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .disabled(!canMove(-1))
            Spacer()
            VStack(spacing: 2) {
                Text(day.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(L10n.locale)))
                    .font(.headline)
                if day.day == today {
                    Text(L10n.t("今天", "Today"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                move(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .disabled(!canMove(1))
        }
        .buttonStyle(.plain)
    }

    private func canMove(_ step: Int) -> Bool {
        guard let current, let index = points.firstIndex(where: { $0.day == current.day }) else { return false }
        return points.indices.contains(index + step)
    }

    private func move(_ step: Int) {
        guard let current, let index = points.firstIndex(where: { $0.day == current.day }) else { return }
        let next = index + step
        guard points.indices.contains(next) else { return }
        selected = points[next]
    }
}

struct StatsBarChart: View {
    var points: [StatsDayPoint]
    var value: (StatsDayPoint) -> Double
    var yLabel: String
    @State private var selected: StatsDayPoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart(points) { point in
                BarMark(
                    x: .value(L10n.t("日期", "Date"), point.date, unit: .day),
                    y: .value(yLabel, value(point))
                )
                .foregroundStyle(selected?.day == point.day ? Color.accentColor : Color.accentColor.opacity(0.75))
            }
            .chartXSelection(value: selectedDate)
            .frame(height: 180)
            if let selected {
                Text(detailText(selected))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var selectedDate: Binding<Date?> {
        Binding(
            get: { selected?.date },
            set: { date in
                guard let date else {
                    selected = nil
                    return
                }
                selected = points.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) })
            }
        )
    }

    private func detailText(_ point: StatsDayPoint) -> String {
        let day = point.date.formatted(Date.FormatStyle().month().day().locale(L10n.locale))
        return L10n.t(
            "\(day)：回答 \(point.reviews) 次 · 卡片 \(point.cards) 张 · \(String(format: "%.2f", point.minutes)) 分",
            "\(day): \(point.reviews) answers · \(point.cards) cards · \(String(format: "%.2f", point.minutes)) min"
        )
    }
}

struct StatsDueChart: View {
    var points: [StatsDuePoint]
    var showCumulative: Bool = false
    @State private var selected: StatsDuePoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(points) { point in
                    BarMark(
                        x: .value(L10n.t("天", "Day"), point.offset),
                        y: .value(L10n.t("到期", "Due"), point.count)
                    )
                    .foregroundStyle(Color.green.opacity(selected?.offset == point.offset ? 1 : 0.75))
                }
                if showCumulative {
                    ForEach(points) { point in
                        LineMark(
                            x: .value(L10n.t("天", "Day"), point.offset),
                            y: .value(L10n.t("累计", "Total"), point.cumulative)
                        )
                        .foregroundStyle(Color.secondary)
                    }
                }
            }
            .chartXSelection(value: selectedOffset)
            .frame(height: 180)
            if let selected {
                Text(L10n.t("\(selected.label)：\(selected.count) 次复习", "\(selected.label): \(selected.count) reviews"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var selectedOffset: Binding<Int?> {
        Binding(
            get: { selected?.offset },
            set: { offset in
                selected = points.first(where: { $0.offset == offset })
            }
        )
    }
}

struct StatsBucketChart: View {
    var buckets: [StatsBucket]
    var color: Color = .accentColor

    var body: some View {
        Chart(buckets) { bucket in
            BarMark(
                x: .value(L10n.t("区间", "Bucket"), bucket.label),
                y: .value(L10n.t("数量", "Count"), bucket.count)
            )
            .foregroundStyle(color.opacity(0.8))
        }
        .frame(height: 180)
    }
}

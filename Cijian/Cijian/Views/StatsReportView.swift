import Charts
import SwiftUI

struct StatsReportView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession

    var body: some View {
        List {
            Section(L10n.t("学习记录", "Study history")) {
                NavigationLink(L10n.t("复习", "Reviews")) { StatsReviewReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("新增", "Added")) { StatsAddedReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("回答按钮", "Answer buttons")) { StatsAnswerReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("日程表", "Calendar")) { StatsCalendarReport().environmentObject(model).environmentObject(session) }
            }
            Section(L10n.t("卡片状态", "Card status")) {
                NavigationLink(L10n.t("卡片数量", "Card counts")) { StatsCardReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("到期预测", "Forecast")) { StatsForecastReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("复习间隔", "Intervals")) { StatsIntervalReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("卡片简易度", "Ease")) { StatsEaseReport().environmentObject(model).environmentObject(session) }
            }
            Section(L10n.t("记忆效果", "Retention")) {
                NavigationLink(L10n.t("记忆保留率", "Retention")) { StatsRetentionReport().environmentObject(model).environmentObject(session) }
                NavigationLink(L10n.t("逐小时分析", "Hourly")) { StatsHourlyReport().environmentObject(model).environmentObject(session) }
            }
        }
        .navigationTitle(L10n.t("完整报告", "Full report"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            StatsScopeBar()
        }
    }
}

private struct StatsReviewReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var showsTime = false
    @State private var summary: StatsSeriesSummary?
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("复习", "Reviews"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            Picker(L10n.t("显示", "Show"), selection: $showsTime) {
                Text(L10n.t("次数", "Count")).tag(false)
                Text(L10n.t("用时", "Time")).tag(true)
            }
            .pickerStyle(.segmented)
            if let summary {
                StatsBarChart(
                    points: summary.points,
                    value: { showsTime ? $0.minutes : Double($0.reviews) },
                    yLabel: showsTime ? L10n.t("分钟", "Minutes") : L10n.t("次数", "Count")
                )
                StatsMetricRow(title: L10n.t("学习天数", "Days studied"), value: "\(summary.studyDays)/\(summary.totalDays)")
                StatsMetricRow(title: L10n.t("总计", "Total"), value: L10n.reviews(summary.reviews))
                StatsMetricRow(title: L10n.t("日均（含未学习）", "Daily average (including idle days)"), value: L10n.t(String(format: "%.0f 次", summary.averageReviewsAll), String(format: "%.0f reviews", summary.averageReviewsAll)))
                StatsMetricRow(title: L10n.t("日均（只计学习日）", "Daily average (study days only)"), value: L10n.t(String(format: "%.0f 次", summary.averageReviewsStudied), String(format: "%.0f reviews", summary.averageReviewsStudied)))
            }
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            summary = try model.withCollection { try $0.statsReviewSeries(scope: session.scope, range: range) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsAddedReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var summary: StatsSeriesSummary?
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("新增", "Added"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            if let summary {
                StatsBarChart(points: summary.points, value: { Double($0.reviews) }, yLabel: L10n.t("新增", "Added"))
                StatsMetricRow(title: L10n.t("总计", "Total"), value: L10n.cards(summary.cardsAdded))
                StatsMetricRow(title: L10n.t("平均", "Average"), value: L10n.t(String(format: "%.0f 张/天", summary.averageReviewsAll), String(format: "%.0f cards/day", summary.averageReviewsAll)))
            }
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            summary = try model.withCollection { try $0.statsAddedSeries(scope: session.scope, range: range) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsAnswerReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var groups: [StatsAnswerGroup] = []
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("回答按钮", "Answer buttons"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            Chart {
                ForEach(groups) { group in
                    BarMark(x: .value(L10n.t("类型", "Type"), group.title), y: .value(L10n.t("次数", "Count"), group.again))
                        .foregroundStyle(by: .value(L10n.t("按钮", "Button"), L10n.t("重来", "Again")))
                    BarMark(x: .value(L10n.t("类型", "Type"), group.title), y: .value(L10n.t("次数", "Count"), group.hard))
                        .foregroundStyle(by: .value(L10n.t("按钮", "Button"), L10n.t("困难", "Hard")))
                    BarMark(x: .value(L10n.t("类型", "Type"), group.title), y: .value(L10n.t("次数", "Count"), group.good))
                        .foregroundStyle(by: .value(L10n.t("按钮", "Button"), L10n.t("良好", "Good")))
                    BarMark(x: .value(L10n.t("类型", "Type"), group.title), y: .value(L10n.t("次数", "Count"), group.easy))
                        .foregroundStyle(by: .value(L10n.t("按钮", "Button"), L10n.t("简单", "Easy")))
                }
            }
            .chartForegroundStyleScale([
                L10n.t("重来", "Again"): Color.red,
                L10n.t("困难", "Hard"): Color.orange,
                L10n.t("良好", "Good"): Color.green,
                L10n.t("简单", "Easy"): Color.blue
            ])
            .frame(height: 220)
            ForEach(groups) { group in
                StatsMetricRow(
                    title: group.title,
                    value: L10n.t(
                        "重来 \(group.again) · 困难 \(group.hard) · 良好 \(group.good) · 简单 \(group.easy)",
                        "Again \(group.again) · Hard \(group.hard) · Good \(group.good) · Easy \(group.easy)"
                    )
                )
            }
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            groups = try model.withCollection { try $0.statsAnswerButtons(scope: session.scope, range: range) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsCalendarReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var includeForecast = false
    @State private var points: [StatsDayPoint] = []
    @State private var todayDay = 0
    @State private var selectedDay: StatsDayPoint?
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("日程表", "Calendar"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            Picker(L10n.t("内容", "Content"), selection: $includeForecast) {
                Text(L10n.t("今天", "Today")).tag(false)
                Text(L10n.t("含预测", "With forecast")).tag(true)
            }
            .pickerStyle(.segmented)
            StatsHeatmapView(points: points, today: todayDay, selectedDay: selectedDay?.day) { day in
                selectedDay = day
            }
        }
        .sheet(isPresented: Binding(
            get: { selectedDay != nil },
            set: { if !$0 { selectedDay = nil } }
        )) {
            StatsDayInspector(points: points, today: todayDay, selected: $selectedDay)
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: includeForecast) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            let result = try model.withCollection { try $0.statsHeatmap(scope: session.scope, range: range, includeForecast: includeForecast) }
            points = result.points
            todayDay = result.today
            if let selectedDay {
                self.selectedDay = points.first(where: { $0.day == selectedDay.day })
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsCardReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var cards = StatsCardCounts()
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("卡片数量", "Card counts"), errorText: errorText) {
            Chart(cards.rows, id: \.title) { row in
                SectorMark(
                    angle: .value(L10n.t("数量", "Count"), row.count),
                    innerRadius: .ratio(0.55)
                )
                .foregroundStyle(by: .value(L10n.t("类型", "Type"), row.title))
            }
            .frame(height: 220)
            ForEach(cards.rows, id: \.title) { row in
                StatsMetricRow(title: row.title, value: "\(row.count)  \(cards.percentText(row.count))")
            }
            StatsMetricRow(title: L10n.t("总计", "Total"), value: "\(cards.total)")
        }
        .onAppear(perform: load)
        .onChange(of: session.scope) { _, _ in load() }
    }

    private func load() {
        do {
            cards = try model.withCollection { try $0.statsCardCounts(scope: session.scope) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsForecastReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var forecast: StatsForecast?
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("到期预测", "Forecast"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            if let forecast {
                StatsDueChart(points: forecast.points, showCumulative: true)
                StatsMetricRow(title: L10n.t("总计", "Total"), value: L10n.t("\(forecast.total) 次复习", "\(forecast.total) reviews"))
                StatsMetricRow(title: L10n.t("平均", "Average"), value: L10n.t(String(format: "%.0f 次/天", forecast.averagePerDay), String(format: "%.0f reviews/day", forecast.averagePerDay)))
                StatsMetricRow(title: L10n.t("明天到期", "Due tomorrow"), value: L10n.reviews(forecast.tomorrow))
                StatsMetricRow(title: L10n.t("每日工作量", "Daily workload"), value: L10n.t("\(forecast.dailyWorkload) 次/天", "\(forecast.dailyWorkload) reviews/day"))
            }
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: true) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            forecast = try model.withCollection { try $0.statsForecast(scope: session.scope, range: range) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsIntervalReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var span: StatsIntervalSpan = .most
    @State private var buckets: [StatsBucket] = []
    @State private var median = 0
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("复习间隔", "Intervals"), errorText: errorText) {
            Picker(L10n.t("范围", "Range"), selection: $span) {
                ForEach(StatsIntervalSpan.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            StatsBucketChart(buckets: buckets, color: .cyan)
            StatsMetricRow(title: L10n.t("间隔中位数", "Median interval"), value: L10n.days(median))
        }
        .onAppear(perform: load)
        .onChange(of: span) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load() }
    }

    private func load() {
        do {
            let result = try model.withCollection { try $0.statsIntervals(scope: session.scope, span: span) }
            buckets = result.buckets
            median = result.median
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsEaseReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var buckets: [StatsBucket] = []
    @State private var median = 0
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("卡片简易度", "Ease"), errorText: errorText) {
            StatsBucketChart(buckets: buckets, color: .green)
            StatsMetricRow(
                title: L10n.t("简易度中位数", "Median ease"),
                value: "\(median)%",
                hintTitle: L10n.t("简易度", "Ease"),
                hintMessage: StatsCopy.easeHint
            )
        }
        .onAppear(perform: load)
        .onChange(of: session.scope) { _, _ in load() }
    }

    private func load() {
        do {
            let result = try model.withCollection { try $0.statsEase(scope: session.scope) }
            buckets = result.buckets
            median = result.median
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsRetentionReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var maturity: StatsMaturityFilter = .all
    @State private var rows: [StatsRetentionRow] = []
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("记忆保留率", "Retention"), errorText: errorText) {
            HStack(spacing: 6) {
                Text(L10n.t("记忆保留率", "Retention"))
                    .font(.subheadline.weight(.semibold))
                StatsHintButton(title: L10n.t("记忆保留率", "Retention"), message: StatsCopy.retentionHint)
            }
            Picker(L10n.t("类型", "Type"), selection: $maturity) {
                ForEach(StatsMaturityFilter.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title)
                        .font(.subheadline.weight(.semibold))
                    StatsMetricRow(title: L10n.t("欠熟练", "Young"), value: percent(row.youngRate))
                    StatsMetricRow(title: L10n.t("已熟练", "Mature"), value: percent(row.matureRate))
                    StatsMetricRow(title: L10n.t("总计", "Total"), value: percent(row.allRate))
                    StatsMetricRow(title: L10n.t("复习次数", "Reviews"), value: "\(row.total)")
                }
                .padding(.vertical, 4)
            }
        }
        .onAppear(perform: load)
        .onChange(of: maturity) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load() }
    }

    private func percent(_ value: Double?) -> String {
        guard let value else { return "-" }
        return String(format: "%.1f%%", value)
    }

    private func load() {
        do {
            rows = try model.withCollection { try $0.statsRetention(scope: session.scope, maturity: maturity) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct StatsHourlyReport: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var session: StatsSession
    @State private var range: StatsRange = .all
    @State private var rangeOptions: [StatsRange] = [.all]
    @State private var points: [StatsHourPoint] = []
    @State private var errorText: String?

    var body: some View {
        reportBody(title: L10n.t("逐小时分析", "Hourly"), errorText: errorText) {
            StatsRangePicker(range: $range, options: rangeOptions)
            Chart(points) { point in
                BarMark(
                    x: .value(L10n.t("小时", "Hour"), point.hour),
                    y: .value(L10n.t("次数", "Count"), point.reviews)
                )
                .foregroundStyle(Color.blue.opacity(0.75))
            }
            .frame(height: 200)
            ForEach(points.filter { $0.reviews > 0 }) { point in
                StatsMetricRow(
                    title: String(format: "%02d:00", point.hour),
                    value: L10n.t("\(point.reviews) 次 · \(point.successRate.map { String(format: "%.0f%%", $0) } ?? "-")", "\(point.reviews) reviews · \(point.successRate.map { String(format: "%.0f%%", $0) } ?? "-")")
                )
            }
        }
        .onAppear { load(resetRange: true) }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: session.scope) { _, _ in load(resetRange: true) }
    }

    private func load(resetRange: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            rangeOptions = options
            let next = resolvedStatsRange(range, options: options, resetToFirst: resetRange)
            if next != range {
                range = next
                return
            }
            points = try model.withCollection { try $0.statsHourly(scope: session.scope, range: range) }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

@ViewBuilder
private func reportBody<Content: View>(title: String, errorText: String?, @ViewBuilder content: () -> Content) -> some View {
    ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            if let errorText {
                Text(errorText).foregroundStyle(.red)
            }
            content()
        }
        .padding(16)
    }
    .background(Color(.systemGroupedBackground))
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .top, spacing: 0) {
        StatsScopeBar()
    }
}

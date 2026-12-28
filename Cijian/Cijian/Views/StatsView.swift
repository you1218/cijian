import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    var lockedDeck: DeckSummary? = nil
    @StateObject private var session = StatsSession()
    @State private var dashboard: StatsDashboard?
    @State private var errorText: String?
    @State private var selectedDay: StatsDayPoint?
    @State private var monthShowsTime = false
    @State private var reviewRange: StatsRange = .all
    @State private var reviewOptions: [StatsRange] = [.all]
    @State private var reviewSummary: StatsSeriesSummary?

    var body: some View {
        Group {
            if let dashboard {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if lockedDeck == nil {
                            recentDecks(dashboard)
                        }
                        StatsTodayCard(today: dashboard.today)
                        dueCard(dashboard)
                        heatmapCard(dashboard)
                        reviewCard
                        cardsCard(dashboard.cards)
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
            } else if let errorText {
                ContentUnavailableView(L10n.t("读不出统计", "Couldn't load statistics"), systemImage: "chart.bar", description: Text(errorText))
            } else {
                ProgressView(L10n.t("正在统计…", "Calculating…"))
            }
        }
        .navigationTitle(L10n.t("学习统计", "Statistics"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(L10n.t("完整报告", "Full report")) {
                    StatsReportView()
                        .environmentObject(model)
                        .environmentObject(session)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            StatsScopeBar()
                .environmentObject(session)
        }
        .sheet(isPresented: Binding(
            get: { selectedDay != nil },
            set: { if !$0 { selectedDay = nil } }
        )) {
            StatsDayInspector(
                points: dashboard?.heatmap ?? [],
                today: dashboard?.heatmap.last?.day ?? 0,
                selected: $selectedDay
            )
        }
        .onAppear {
            if let lockedDeck {
                session.lock(to: lockedDeck)
            }
            reload(resetReviewRange: true)
        }
        .onChange(of: session.scope) { _, _ in
            session.remember()
            reload(resetReviewRange: true)
        }
        .onChange(of: reviewRange) { _, _ in reloadReview() }
        .onChange(of: model.decks.count) { _, _ in reload() }
        .onChange(of: model.studyDayStamp) { _, _ in reload() }
        .environmentObject(session)
    }

    @ViewBuilder
    private func recentDecks(_ dashboard: StatsDashboard) -> some View {
        if !dashboard.recentDecks.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dashboard.recentDecks) { deck in
                        Button {
                            session.scope = .deck(id: deck.id, name: deck.name)
                        } label: {
                            Text(deck.displayName)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    (session.scope.deckID == deck.id ? Color.accentColor.opacity(0.16) : Color(.tertiarySystemFill)),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func dueCard(_ dashboard: StatsDashboard) -> some View {
        StatsSectionCard(title: L10n.t("未来 7 天到期", "Due in the next 7 days")) {
            StatsDueChart(points: dashboard.dueSoon)
            StatsMetricRow(title: L10n.t("明天到期", "Due tomorrow"), value: L10n.reviews(dashboard.dueTomorrow))
            StatsMetricRow(title: L10n.t("7 天合计", "7-day total"), value: L10n.reviews(dashboard.dueWeekTotal))
        }
    }

    private func heatmapCard(_ dashboard: StatsDashboard) -> some View {
        let studied = dashboard.heatmap.filter { $0.reviews > 0 }.count
        let reviews = dashboard.heatmap.reduce(0) { $0 + $1.reviews }
        return StatsSectionCard(
            title: L10n.t("日程", "Calendar"),
            hintTitle: L10n.t("日程", "Calendar"),
            hintMessage: StatsCopy.heatmapHint
        ) {
            StatsHeatmapView(
                points: dashboard.heatmap,
                today: dashboard.heatmap.last?.day ?? 0,
                selectedDay: selectedDay?.day
            ) { day in
                selectedDay = day
            }
            StatsMetricRow(title: L10n.t("学习天数", "Days studied"), value: L10n.days(studied))
            StatsMetricRow(title: L10n.t("复习次数", "Reviews"), value: L10n.reviews(reviews))
        }
    }

    private var reviewCard: some View {
        StatsSectionCard(title: L10n.t("复习", "Reviews")) {
            StatsRangePicker(range: $reviewRange, options: reviewOptions)
            Picker(L10n.t("显示", "Show"), selection: $monthShowsTime) {
                Text(L10n.t("次数", "Count")).tag(false)
                Text(L10n.t("用时", "Time")).tag(true)
            }
            .pickerStyle(.segmented)
            if let reviewSummary {
                StatsBarChart(
                    points: reviewSummary.points,
                    value: { monthShowsTime ? $0.minutes : Double($0.reviews) },
                    yLabel: monthShowsTime ? L10n.t("分钟", "Minutes") : L10n.t("次数", "Count")
                )
                StatsMetricRow(title: L10n.t("学习天数", "Days studied"), value: "\(reviewSummary.studyDays)/\(reviewSummary.totalDays)")
                StatsMetricRow(title: L10n.t("总计", "Total"), value: L10n.reviews(reviewSummary.reviews))
                StatsMetricRow(title: L10n.t("日均（含未学习）", "Daily average (including idle days)"), value: L10n.t(String(format: "%.0f 次", reviewSummary.averageReviewsAll), String(format: "%.0f reviews", reviewSummary.averageReviewsAll)))
                StatsMetricRow(title: L10n.t("日均（只计学习日）", "Daily average (study days only)"), value: L10n.t(String(format: "%.0f 次", reviewSummary.averageReviewsStudied), String(format: "%.0f reviews", reviewSummary.averageReviewsStudied)))
            }
        }
    }

    private func cardsCard(_ cards: StatsCardCounts) -> some View {
        StatsSectionCard(title: L10n.t("卡片构成", "Card breakdown"), subtitle: L10n.t("共 \(cards.total) 张", "\(cards.total) cards")) {
            ForEach(cards.rows, id: \.title) { row in
                StatsMetricRow(title: row.title, value: "\(row.count)  \(cards.percentText(row.count))")
            }
        }
    }

    private func reload(resetReviewRange: Bool = false) {
        do {
            session.decks = try model.withCollection { try $0.statsDeckChoices() }
            if let lockedDeck {
                session.lock(to: lockedDeck)
            } else {
                session.reconcile()
            }
            dashboard = try model.withCollection { try $0.statsDashboard(scope: session.scope) }
            if let selectedDay {
                self.selectedDay = dashboard?.heatmap.first(where: { $0.day == selectedDay.day }) ?? selectedDay
            }
            errorText = nil
            reloadReview(resetToFirst: resetReviewRange)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func reloadReview(resetToFirst: Bool = false) {
        do {
            let options = try model.withCollection { try $0.statsAvailableRanges(scope: session.scope, forecast: false) }
            reviewOptions = options
            let next = resolvedStatsRange(reviewRange, options: options, resetToFirst: resetToFirst)
            if next != reviewRange {
                reviewRange = next
                return
            }
            reviewSummary = try model.withCollection { try $0.statsReviewSeries(scope: session.scope, range: reviewRange) }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

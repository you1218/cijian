import SwiftUI

struct DeckOverviewView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let deck: DeckSummary
    @State private var overview: DeckOverview?
    @State private var dashboard: StatsDashboard?
    @State private var heatmap: [StatsDayPoint] = []
    @State private var heatmapToday = 0
    @State private var selectedDay: StatsDayPoint?
    @State private var studying = false
    @State private var customStudy = false
    @State private var showingStats = false
    @State private var showingCards = false
    @State private var confirmingDelete = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let overview {
                        Button {
                            showingCards = true
                        } label: {
                            Text(overview.deck.displayName)
                                .font(.largeTitle.weight(.bold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 24)
                        .accessibilityHint(L10n.t("查看卡片构成", "View card breakdown"))

                        HStack(alignment: .center, spacing: 28) {
                            VStack(alignment: .leading, spacing: 10) {
                                countLine(title: L10n.t("未学习", "New"), value: overview.unseenCount, color: .blue)
                                countLine(title: L10n.t("学习中", "Learning"), value: overview.learningCount, color: .red)
                                countLine(title: L10n.t("待复习", "Due"), value: overview.reviewCount, color: .green)
                            }
                            Spacer()
                            Button {
                                studying = true
                            } label: {
                                Text(overview.deck.dueTotal == 0 ? L10n.t("今天没有到期卡片", "No cards due today") : L10n.t("开始学习", "Study"))
                                    .font(.headline)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 10)
                            }
                            .glassActionButton(prominent: true)
                            .disabled(overview.deck.dueTotal == 0)
                        }
                        .padding(.horizontal, 8)

                        if let dashboard {
                            Button {
                                showingStats = true
                            } label: {
                                StatsTodayCard(
                                    today: dashboard.today,
                                    hintTitle: L10n.t("今天", "Today"),
                                    hintMessage: StatsCopy.todayHint,
                                    showsDisclosure: true
                                )
                            }
                            .buttonStyle(.plain)

                            StatsSectionCard(title: L10n.t("未来 7 天到期", "Due in the next 7 days")) {
                                StatsDueChart(points: dashboard.dueSoon)
                                StatsMetricRow(title: L10n.t("明天到期", "Due tomorrow"), value: L10n.reviews(dashboard.dueTomorrow))
                                StatsMetricRow(title: L10n.t("7 天合计", "7-day total"), value: L10n.reviews(dashboard.dueWeekTotal))
                            }
                        }

                        scheduleCard

                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    } else {
                        ProgressView(L10n.t("正在读取牌组…", "Loading deck…"))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L10n.t("学习情况", "Study"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showingStats) {
                StatsView(lockedDeck: deck)
                    .environmentObject(model)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "house")
                            .font(.system(size: 15, weight: .regular))
                    }
                    .accessibilityLabel(L10n.t("返回主页", "Back to home"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("自定义学习", "Custom study")) {
                        customStudy = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("删除", "Delete"), role: .destructive) {
                        confirmingDelete = true
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 30)
                    .onEnded { value in
                        guard value.startLocation.x < 48,
                              value.translation.width > 80,
                              abs(value.translation.height) < 70 else { return }
                        dismiss()
                    }
            )
            .fullScreenCover(isPresented: $studying, onDismiss: reload) {
                ReviewView(deck: deck)
                    .environmentObject(model)
            }
            .sheet(isPresented: $customStudy, onDismiss: reload) {
                CustomStudyView(deck: deck)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showingCards) {
                NavigationStack {
                    ScrollView {
                        if let cards = dashboard?.cards {
                            StatsSectionCard(title: L10n.t("卡片构成", "Card breakdown"), subtitle: L10n.t("共 \(cards.total) 张", "\(cards.total) cards")) {
                                ForEach(cards.rows, id: \.title) { row in
                                    StatsMetricRow(title: row.title, value: "\(row.count)  \(cards.percentText(row.count))")
                                }
                            }
                            .padding(16)
                        } else {
                            ProgressView(L10n.t("正在统计…", "Calculating…"))
                                .padding(.top, 48)
                        }
                    }
                    .background(Color(.systemGroupedBackground))
                    .navigationTitle(L10n.t("卡片构成", "Card breakdown"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L10n.t("完成", "Done")) { showingCards = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: Binding(
                get: { selectedDay != nil },
                set: { if !$0 { selectedDay = nil } }
            )) {
                StatsDayInspector(
                    points: heatmap,
                    today: heatmapToday,
                    selected: $selectedDay
                )
            }
            .alert(L10n.t("删除这个牌组？", "Delete this deck?"), isPresented: $confirmingDelete) {
                Button(L10n.t("删除并保留学习记录", "Delete and keep study records")) {
                    deleteDeck(clearRecords: false)
                }
                Button(L10n.t("删除并清除学习记录", "Delete and clear study records"), role: .destructive) {
                    deleteDeck(clearRecords: true)
                }
                Button(L10n.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(L10n.t("保留学习记录时，这些记录暂时不会计入统计。以后再导入同一批词，原来的进度可以恢复。", "If you keep study records, they stay on this device but are left out of statistics. Importing the same notes later can restore that progress."))
            }
            .onAppear(perform: reload)
            .onChange(of: model.decks.count) { _, _ in reload() }
            .onChange(of: model.studyDayStamp) { _, _ in reload() }
        }
    }

    private var scheduleCard: some View {
        let studied = heatmap.filter { $0.reviews > 0 }.count
        let reviews = heatmap.reduce(0) { $0 + $1.reviews }
        return StatsSectionCard(
            title: L10n.t("日程", "Calendar"),
            hintTitle: L10n.t("日程", "Calendar"),
            hintMessage: StatsCopy.heatmapHint
        ) {
            StatsHeatmapView(
                points: heatmap,
                today: heatmapToday,
                selectedDay: selectedDay?.day
            ) { day in
                selectedDay = day
            }
            StatsMetricRow(title: L10n.t("学习天数", "Days studied"), value: L10n.days(studied))
            StatsMetricRow(title: L10n.t("复习次数", "Reviews"), value: L10n.reviews(reviews))
        }
    }

    private func countLine(title: String, value: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Text("\(title):")
            Text("\(value)")
                .font(.title3.monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
        }
        .font(.title3)
    }

    private func deleteDeck(clearRecords: Bool) {
        if let error = model.deleteDeck(deck, clearRecords: clearRecords) {
            errorText = error
            return
        }
        dismiss()
    }

    private func reload() {
        do {
            overview = try model.loadOverview(deck: deck)
            let scope = StatsDeckScope.deck(id: deck.id, name: deck.name)
            dashboard = try model.withCollection { try $0.statsDashboard(scope: scope) }
            let series = try model.withCollection {
                try $0.statsHeatmap(scope: scope, range: .all, includeForecast: false)
            }
            heatmap = series.points
            heatmapToday = series.today
            if let selectedDay {
                self.selectedDay = heatmap.first(where: { $0.day == selectedDay.day }) ?? selectedDay
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct CustomStudyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let deck: DeckSummary

    private enum Mode: String, CaseIterable, Identifiable {
        case newLimit
        case reviewLimit
        var id: String { rawValue }
        var title: String {
            switch self {
            case .newLimit: return L10n.t("新卡片", "New cards")
            case .reviewLimit: return L10n.t("复习", "Reviews")
            }
        }
    }

    @State private var mode: Mode = .newLimit
    @State private var amount = 10
    @State private var defaults: CustomStudyDefaults?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L10n.t("类型", "Type"), selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                }

                Section {
                    LabeledContent(L10n.t("牌组里还剩", "Remaining in deck"), value: L10n.cards(availableCount))
                    NumberAdjuster(title: L10n.t("这次增加", "Add this time"), value: $amount, range: 1...10000)
                    HStack(spacing: 10) {
                        ForEach([10, 20, 50], id: \.self) { preset in
                            Button(L10n.cards(preset)) { amount = preset }
                                .buttonStyle(.bordered)
                                .tint(amount == preset ? Color.accentColor : Color.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                } header: {
                    HStack(spacing: 6) {
                        Text(L10n.t("增加数量", "Amount"))
                        StatsHintButton(
                            title: L10n.t("自定义学习", "Custom study"),
                            message: L10n.t("点数字可以输入，点旁边的箭头可以用滚轮选择。这里只增加今天的上限，明天会回到原来的每日数量。", "Tap the number to type, or tap the arrows to use the wheel. This only raises today's limit. Tomorrow it returns to the usual daily amount.")
                        )
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        confirm()
                    } label: {
                        Text(L10n.t("增加 \(amount) 张", "Add \(amount) cards"))
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(amount < 1)
                }
            }
            .navigationTitle(L10n.t("增加今日上限", "Raise today's limit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel")) { dismiss() }
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var availableCount: Int {
        mode == .newLimit ? (defaults?.availableNew ?? 0) : (defaults?.availableReview ?? 0)
    }

    private func load() {
        do {
            defaults = try model.customStudyDefaults(deck: deck)
            amount = 10
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func confirm() {
        guard amount > 0 else { return }
        do {
            if mode == .newLimit {
                try model.extendTodayLimits(deck: deck, extraNew: amount, extraReview: 0)
            } else {
                try model.extendTodayLimits(deck: deck, extraNew: 0, extraReview: amount)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

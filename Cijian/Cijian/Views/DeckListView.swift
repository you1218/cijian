import SwiftUI

struct DeckListView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var language: LanguageStore
    @State private var selectedDeck: DeckSummary?
    @State private var expandedIDs: Set<Int64> = []
    @State private var didSeedExpansion = false
    @State private var showingProfile = false
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if model.decks.isEmpty {
                    ContentUnavailableView {
                        Label(L10n.t("还没有可背的牌组", "No decks to study yet"), systemImage: "rectangle.stack")
                    } description: {
                        Text(
                            model.sampleDeckURL == nil
                            ? L10n.t("到选项里导入词笺包后，这里会列出牌组。", "Import a deck package from Options and decks will appear here.")
                            : L10n.t("可以先导入示例牌组，或到选项里导入自己的词笺包。", "Import the sample deck, or import your own deck package from Options.")
                        )
                    } actions: {
                        if model.sampleDeckURL != nil {
                            Button(L10n.t("导入示例牌组", "Import sample deck")) {
                                Task {
                                    if let error = await model.importSampleDeck() {
                                        model.errorText = error
                                    }
                                }
                            }
                            .disabled(model.isBusy || !model.collectionReady)
                        }
                    }
                } else {
                    List {
                        ForEach(visibleRows) { row in
                            deckRow(row)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .environment(\.locale, language.language.locale)
            .disabled(!model.collectionReady)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingProfile = true
                    } label: {
                        AvatarView(size: 32, revision: model.avatarRevision)
                    }
                    .disabled(!model.collectionReady)
                    .accessibilityLabel(L10n.t("用户信息", "Profile"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .regular))
                    }
                    .disabled(!model.collectionReady)
                    .accessibilityLabel(L10n.t("选项", "Options"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.isBusy, !model.statusText.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(model.statusText).font(.footnote)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                }
            }
            .alert(L10n.t("导入没有完成", "Import did not finish"), isPresented: Binding(
                get: { model.errorText != nil },
                set: { if !$0 { model.errorText = nil } }
            )) {
                Button(L10n.t("好", "OK"), role: .cancel) { model.errorText = nil }
            } message: {
                Text(model.errorText ?? "")
            }
            .alert(item: Binding(
                get: { showingSettings ? nil : model.importReport },
                set: { model.importReport = $0 }
            )) { report in
                Alert(
                    title: Text(L10n.t("导入完成", "Import finished")),
                    message: Text(report.summary),
                    dismissButton: .default(Text(L10n.t("好", "OK")))
                )
            }
            .fullScreenCover(item: $selectedDeck, onDismiss: {
                model.refreshDecks()
            }) { deck in
                DeckOverviewView(deck: deck)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showingProfile) {
                ProfileView()
                    .environmentObject(model)
            }
            .sheet(isPresented: $showingSettings, onDismiss: { model.refreshDecks() }) {
                SettingsView()
                    .environmentObject(model)
                    .environmentObject(LanguageStore.shared)
                    .environmentObject(AppearanceStore.shared)
            }
            .onAppear {
                seedExpansionIfNeeded()
                model.refreshDecks()
            }
            .onChange(of: model.decks.isEmpty) { _, isEmpty in
                if isEmpty {
                    didSeedExpansion = false
                    expandedIDs = []
                } else {
                    seedExpansionIfNeeded()
                }
            }
        }
    }

    private var visibleRows: [DeckTreeRow] {
        let childrenByParent = Dictionary(grouping: model.decks, by: { $0.parentName ?? "" })
        let roots = model.decks.filter { deck in
            guard let parent = deck.parentName else { return true }
            return !model.decks.contains(where: { $0.name == parent })
        }

        var rows: [DeckTreeRow] = []
        func walk(_ deck: DeckSummary, depth: Int) {
            let children = (childrenByParent[deck.name] ?? []).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            let expanded = expandedIDs.contains(deck.id)
            rows.append(DeckTreeRow(deck: deck, depth: depth, hasChildren: !children.isEmpty, expanded: expanded))
            if expanded {
                for child in children {
                    walk(child, depth: depth + 1)
                }
            }
        }
        for root in roots.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            walk(root, depth: 0)
        }
        return rows
    }

    private func deckRow(_ row: DeckTreeRow) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if row.hasChildren {
                Button {
                    toggle(row.deck.id)
                } label: {
                    Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 28)
                }
                .buttonStyle(.plain)
            } else {
                Color.clear.frame(width: 18, height: 28)
            }

            Button {
                selectedDeck = row.deck
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.deck.shortName)
                            .foregroundStyle(.primary)
                            .font(row.depth == 0 ? .body.weight(.semibold) : .body)
                        Text(row.deck.dueTotal == 0 ? L10n.t("今天没有到期卡片", "No cards due today") : L10n.t("新卡 \(row.deck.newCount) · 学习 \(row.deck.learnCount) · 复习 \(row.deck.reviewCount)", "New \(row.deck.newCount) · Learn \(row.deck.learnCount) · Review \(row.deck.reviewCount)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    dueBadges(row.deck)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .padding(.vertical, 4)
    }

    private func dueBadges(_ deck: DeckSummary) -> some View {
        HStack(spacing: 8) {
            countLabel(deck.newCount, color: .blue)
            countLabel(deck.learnCount, color: .red)
            countLabel(deck.reviewCount, color: .green)
        }
        .font(.subheadline.monospacedDigit().weight(.semibold))
    }

    private func countLabel(_ value: Int, color: Color) -> some View {
        Text("\(value)")
            .foregroundStyle(value == 0 ? Color.secondary.opacity(0.45) : color)
            .frame(minWidth: 18, alignment: .trailing)
    }

    private func toggle(_ id: Int64) {
        if expandedIDs.contains(id) {
            expandedIDs.remove(id)
        } else {
            expandedIDs.insert(id)
        }
    }

    private func seedExpansionIfNeeded() {
        guard !didSeedExpansion, !model.decks.isEmpty else { return }
        let parents = Set(model.decks.compactMap(\.parentName))
        expandedIDs = Set(
            model.decks.compactMap { deck in
                parents.contains(deck.name) && !deck.collapsed ? deck.id : nil
            }
        )
        didSeedExpansion = true
    }
}

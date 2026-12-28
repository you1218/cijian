import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var appearance: AppearanceStore
    @Environment(\.dismiss) private var dismiss
    @State private var allNew = 20
    @State private var allReview = 200
    @State private var mixedLimits = false
    @State private var errorText: String?
    @State private var confirmingClear = false
    @State private var nothingToClear = false
    @State private var pendingImport: PendingImport?
    @State private var showingImporter = false
    @State private var exportingBackup = false
    @State private var exportDocument: BackupFileDocument?
    @State private var exportTempURL: URL?
    @State private var showingBackupAccounts = false
    @State private var backupAccounts: [String] = []
    @State private var selectedBackupAccounts: Set<String> = []
    @State private var pendingBackupURL: URL?
    @State private var importSheetError: String?
    @State private var nextDayStartHour = 4
    @State private var activeWheel: SettingsWheel?
    @State private var wheelSelection = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(L10n.t("每日学习", "New cards / day"), value: L10n.cards(allNew))
                    LabeledContent(L10n.t("每日复习", "Reviews / day"), value: L10n.cards(allReview))
                    if mixedLimits {
                        Text(L10n.t("有的牌组单独设置了上限", "Some decks have their own limits"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text(L10n.t("学习上限", "Study limits"))
                        StatsHintButton(
                            title: L10n.t("学习上限", "Study limits"),
                            message: L10n.t("每日学习是每天最多新学多少张，每日复习是每天最多复习多少张。这里显示的是全部牌组当前的默认数量，不能在本页直接改，避免误操作。要修改全部牌组，或单独改某一个牌组，点右边的设置。改完后从下一个学习日开始生效，今天已经定下的计划不变。今天还想多学，到牌组里用自定义学习增加。", "Daily study is the most new cards per day. Daily review is the most reviews per day. This page only shows the current default for all decks, so it can't be edited here by accident. To change every deck, or just one deck, tap Settings. A change starts with the next study day. Today's plan stays as it was set. To study more today, use custom study on the deck.")
                        )
                        Spacer()
                        NavigationLink(L10n.t("设置", "Settings")) {
                            DeckLimitSettingsView()
                                .environmentObject(model)
                        }
                        .font(.subheadline)
                        .disabled(!model.canEditStudyLimits)
                    }
                }

                Section {
                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Button(L10n.t("导入词笺包", "Import deck package")) {
                        pendingImport = .package
                        showingImporter = true
                    }
                    .disabled(model.isBusy)
                    if model.sampleDeckURL != nil {
                        Button(L10n.t("导入示例牌组", "Import sample deck")) {
                            Task {
                                if let error = await model.importSampleDeck() {
                                    errorText = error
                                }
                            }
                        }
                        .disabled(model.isBusy)
                    }
                    Button(L10n.t("导入当前账号备份", "Import backup for this account")) {
                        pendingImport = .backup
                        showingImporter = true
                    }
                    Button(L10n.t("导出当前账号备份", "Export backup for this account")) {
                        exportCurrentAccount()
                    }
                    if model.isBusy {
                        HStack {
                            ProgressView()
                            Text(model.statusText.isEmpty ? L10n.t("正在处理…", "Working…") : model.statusText)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(L10n.t("词库", "Decks"))
                } footer: {
                    Text(L10n.t("词笺包请选择 .apkg 文件。导入会合并到当前账号，并保留已有学习记录。", "Choose an .apkg file. Importing merges into this account and keeps existing study records."))
                }

                Section {
                    LabeledContent(L10n.t("总共占用", "Total"), value: model.storageUsage.text(model.storageUsage.totalBytes))
                    LabeledContent(L10n.t("词库", "Collection"), value: model.storageUsage.text(model.storageUsage.collectionBytes))
                    LabeledContent(L10n.t("媒体", "Media"), value: model.storageUsage.text(model.storageUsage.mediaBytes))
                    LabeledContent(L10n.t("头像", "Avatar"), value: model.storageUsage.text(model.storageUsage.avatarBytes))
                    Button {
                        Task {
                            await model.refreshStorageUsage()
                            if model.storageUsage.tempBytes == 0 {
                                nothingToClear = true
                            } else {
                                confirmingClear = true
                            }
                        }
                    } label: {
                        LabeledContent(L10n.t("临时文件", "Temporary files"), value: model.storageUsage.text(model.storageUsage.tempBytes))
                    }
                    .foregroundStyle(.primary)
                    .disabled(model.isBusy)
                } header: {
                    Text(L10n.t("存储", "Storage"))
                }

                Section {
                    settingsChoiceRow(
                        title: L10n.t("下一天开始于", "Next day starts at"),
                        value: hourText(nextDayStartHour)
                    ) {
                        openWheel(.hour, selection: hourText(nextDayStartHour))
                    }
                    .disabled(!model.collectionReady || model.isBusy)
                } header: {
                    HStack(spacing: 6) {
                        Text(L10n.t("学习日", "Study day"))
                        StatsHintButton(
                            title: L10n.t("下一天开始于", "Next day starts at"),
                            message: L10n.t("过了这个时间，才会进入下一个学习日，并按当天上限生成新的计划。默认是凌晨 4:00。如果经常学到很晚，可以改成你通常已经睡着的时间。", "After this time, the next study day begins and a new plan is made from that day's limits. The default is 4:00. If you often study late, set this to a time when you are usually asleep.")
                        )
                        Spacer()
                    }
                }

                Section {
                    settingsChoiceRow(
                        title: L10n.t("语言", "Language"),
                        value: language.language.nativeName
                    ) {
                        openWheel(.language, selection: language.language.nativeName)
                    }
                } header: {
                    Text(L10n.t("语言", "Language"))
                }

                Section {
                    settingsChoiceRow(
                        title: L10n.t("外观", "Appearance"),
                        value: appearance.appearance.title
                    ) {
                        openWheel(.appearance, selection: appearance.appearance.title)
                    }
                } header: {
                    Text(L10n.t("外观", "Appearance"))
                }

                Section(L10n.t("关于", "About")) {
                    LabeledContent(L10n.t("版本", "Version"), value: model.appVersionText)
                    LabeledContent(L10n.t("开发者", "Developer"), value: "Alex")
                    if let mailURL = URL(string: "mailto:alex_wang716@hotmail.com") {
                        Link(destination: mailURL) {
                            LabeledContent(L10n.t("邮箱", "Email"), value: "alex_wang716@hotmail.com")
                        }
                    }
                    NavigationLink(L10n.t("功能手册", "User Guide")) {
                        DocumentView(document: .guide)
                    }
                    NavigationLink(L10n.t("隐私说明", "Privacy Notice")) {
                        DocumentView(document: .privacy)
                    }
                    NavigationLink(L10n.t("使用须知", "Terms of Use")) {
                        DocumentView(document: .terms)
                    }
                    NavigationLink(L10n.t("开源许可", "Open Source Licenses")) {
                        ThirdPartyNoticeView()
                    }
                }

            }
            .onAppear(perform: loadNextDayStartHour)
            .sheet(item: $activeWheel) { wheel in
                settingsWheelSheet(wheel)
            }
            .navigationTitle(L10n.t("选项", "Options"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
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
            }
            .alert(L10n.t("清除临时文件？", "Clear temporary files?"), isPresented: $confirmingClear) {
                Button(L10n.t("清除", "Clear"), role: .destructive) { model.clearRuntimeCache() }
                Button(L10n.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(L10n.t("只会清理导入或备份留下的临时文件，不会动单词、学习记录和媒体。", "This only removes leftover files from imports or backups. Cards, study records, and media stay."))
            }
            .alert(L10n.t("无需清理", "Nothing to clear"), isPresented: $nothingToClear) {
                Button(L10n.t("好", "OK"), role: .cancel) {}
            } message: {
                Text(L10n.t("当前没有可清理的临时文件。", "There are no temporary files to clear."))
            }
            .alert(item: $model.importReport) { report in
                Alert(
                    title: Text(L10n.t("导入完成", "Import finished")),
                    message: Text(report.summary),
                    dismissButton: .default(Text(L10n.t("好", "OK")))
                )
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: pendingImport == .backup
                    ? [.data, .zip, UTType(filenameExtension: "cjbackup") ?? .data]
                    : [UTType(filenameExtension: "apkg") ?? .data, .data]
            ) { result in
                let kind = pendingImport
                pendingImport = nil
                switch kind {
                case .backup:
                    handleBackupImport(result)
                case .package:
                    if case .success(let url) = result {
                        errorText = nil
                        Task {
                            if let error = await model.importPackage(from: url) {
                                errorText = error
                            }
                        }
                    } else if case .failure(let error) = result {
                        errorText = error.localizedDescription
                    }
                case nil:
                    break
                }
            }
            .sheet(isPresented: $showingBackupAccounts) {
                backupAccountSheet
            }
            .fileExporter(
                isPresented: $exportingBackup,
                document: exportDocument,
                contentType: UTType(filenameExtension: "cjbackup") ?? .data,
                defaultFilename: model.username.isEmpty ? "cijian-backup" : model.username
            ) { _ in
                model.collectionService.discardImportedCopy(exportTempURL)
                exportTempURL = nil
                exportDocument = nil
            }
            .onChange(of: showingBackupAccounts) { _, showing in
                if !showing {
                    model.collectionService.discardImportedCopy(pendingBackupURL)
                    pendingBackupURL = nil
                }
            }
            .preferredColorScheme(appearance.resolvedScheme)
            .task {
                await refreshSettings()
            }
            .onChange(of: model.isBusy) { _, busy in
                if !busy {
                    Task { await refreshSettings() }
                }
            }
            .task(id: model.isBusy) {
                guard model.isBusy else { return }
                while !Task.isCancelled, model.isBusy {
                    await model.refreshStorageUsage()
                    try? await Task.sleep(nanoseconds: 800_000_000)
                }
            }
        }
    }

    private var backupAccountSheet: some View {
        NavigationStack {
            List {
                if let importSheetError {
                    Text(importSheetError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Section {
                    ForEach(backupAccounts, id: \.self) { name in
                        Button {
                            if selectedBackupAccounts.contains(name) {
                                selectedBackupAccounts.remove(name)
                            } else {
                                selectedBackupAccounts.insert(name)
                            }
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if selectedBackupAccounts.contains(name) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } footer: {
                    Text(L10n.t("选中的账号会合并进当前账号「\(model.username)」。", "Selected accounts are merged into the current account “\(model.username)”."))
                }
            }
            .navigationTitle(L10n.t("导入账号备份", "Import account backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", "Cancel")) {
                        showingBackupAccounts = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("导入", "Import")) {
                        importSelectedBackupAccounts()
                    }
                    .disabled(selectedBackupAccounts.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func settingsChoiceRow(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(value)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private func openWheel(_ wheel: SettingsWheel, selection: String) {
        wheelSelection = selection
        activeWheel = wheel
    }

    private func settingsWheelSheet(_ wheel: SettingsWheel) -> some View {
        let options = wheelOptions(wheel)
        return WheelSheet(
            title: wheel.title,
            onCancel: { activeWheel = nil },
            onDone: {
                applyWheel(wheel)
                activeWheel = nil
            }
        ) {
            NameWheelPicker(names: options, selection: $wheelSelection)
        }
        .onAppear {
            if !options.contains(wheelSelection) {
                wheelSelection = options.first ?? ""
            }
        }
    }

    private func wheelOptions(_ wheel: SettingsWheel) -> [String] {
        switch wheel {
        case .hour:
            return (0..<24).map(hourText)
        case .language:
            return AppLanguage.allCases.map(\.nativeName)
        case .appearance:
            return AppAppearance.allCases.map(\.title)
        }
    }

    private func applyWheel(_ wheel: SettingsWheel) {
        switch wheel {
        case .hour:
            if let hour = (0..<24).first(where: { hourText($0) == wheelSelection }) {
                nextDayStartHour = hour
                saveNextDayStartHour(hour)
            }
        case .language:
            if let item = AppLanguage.allCases.first(where: { $0.nativeName == wheelSelection }) {
                language.select(item)
            }
        case .appearance:
            if let item = AppAppearance.allCases.first(where: { $0.title == wheelSelection }) {
                appearance.select(item)
            }
        }
    }

    private func hourText(_ hour: Int) -> String {
        String(format: "%d:00", hour)
    }

    private func loadNextDayStartHour() {
        if let hour = try? model.nextDayStartHour() {
            nextDayStartHour = hour
        }
    }

    private func saveNextDayStartHour(_ hour: Int) {
        do {
            if try model.nextDayStartHour() == hour { return }
            try model.setNextDayStartHour(hour)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
            loadNextDayStartHour()
        }
    }

    private func handleBackupImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let localURL = try copyBackupToTemporaryFile(url)
                model.collectionService.discardImportedCopy(url)
                let accounts: [String]
                do {
                    accounts = try model.previewBackup(at: localURL)
                } catch {
                    model.collectionService.discardImportedCopy(localURL)
                    throw error
                }
                guard !accounts.isEmpty else {
                    model.collectionService.discardImportedCopy(localURL)
                    throw AppError.message(L10n.t("这份备份里没有账号", "This backup does not contain any accounts"))
                }
                pendingBackupURL = localURL
                backupAccounts = accounts
                let current = AccountKey.normalize(model.username)
                selectedBackupAccounts = Set(accounts.filter { AccountKey.normalize($0) == current })
                importSheetError = nil
                showingBackupAccounts = true
                errorText = nil
            } catch {
                errorText = error.localizedDescription
            }
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }

    private func importSelectedBackupAccounts() {
        guard let pendingBackupURL else {
            importSheetError = L10n.t("读不出这份备份", "Couldn't read this backup")
            return
        }
        let names = backupAccounts.filter { selectedBackupAccounts.contains($0) }
        do {
            try model.importBackupAccountsIntoCurrentAccount(names, from: pendingBackupURL)
            importSheetError = nil
            showingBackupAccounts = false
        } catch {
            importSheetError = error.localizedDescription
        }
    }

    private func copyBackupToTemporaryFile(_ url: URL) throws -> URL {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("cijian-import-backup-\(UUID().uuidString).cjbackup")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    private func exportCurrentAccount() {
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(model.username)-backup.cjbackup")
            exportTempURL = url
            try model.exportAccounts([model.username], to: url)
            exportDocument = BackupFileDocument(url: url)
            exportingBackup = true
        } catch {
            model.collectionService.discardImportedCopy(exportTempURL)
            exportTempURL = nil
            errorText = error.localizedDescription
        }
    }

    private func refreshSettings() async {
        loadLimits()
        guard !model.isBusy else { return }
        await model.refreshStorageUsage()
    }

    private func loadLimits() {
        let service = model.collectionService
        Task {
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let store = try service.openCollection()
                    defer { store.close() }
                    return (try store.deckDailyLimits(), try store.dailyLimitsForAllDecks())
                }.value
                allNew = loaded.1.newPerDay
                allReview = loaded.1.reviewsPerDay
                mixedLimits = loaded.0.contains { $0.newPerDay != allNew || $0.reviewsPerDay != allReview }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

private enum PendingImport {
    case package
    case backup
}

private struct ThirdPartyNoticeView: View {
    var body: some View {
        ScrollView {
            Text(licenseText)
                .font(.footnote.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(L10n.t("开源许可", "Open Source Licenses"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var licenseText: String {
        guard let url = Bundle.main.url(forResource: "zstd-LICENSE", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return L10n.t("许可文本暂时打不开。", "The license text can't be opened right now.")
        }
        return "zstd\n\n\(text)"
    }
}

private enum SettingsWheel: String, Identifiable {
    case hour
    case language
    case appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hour: return L10n.t("下一天开始于", "Next day starts at")
        case .language: return L10n.t("语言", "Language")
        case .appearance: return L10n.t("外观", "Appearance")
        }
    }
}

private struct DeckLimitSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var decks: [DeckDailyLimits] = []
    @State private var expandedIDs: Set<Int64> = []
    @State private var didSeedExpansion = false
    @State private var allNew = 20
    @State private var allReview = 200
    @State private var savedNew = 20
    @State private var savedReview = 200
    @State private var confirmingAll = false
    @State private var errorText: String?
    @State private var editingDeck: DeckDailyLimits?

    var body: some View {
        List {
            Section {
                NumberAdjuster(title: L10n.t("每日学习", "New cards / day"), value: $allNew, range: 0...10000, onCommit: promptAllIfNeeded)
                NumberAdjuster(title: L10n.t("每日复习", "Reviews / day"), value: $allReview, range: 0...10000, onCommit: promptAllIfNeeded)
            } header: {
                HStack(spacing: 6) {
                    Text(L10n.t("全部牌组", "All decks"))
                    StatsHintButton(
                        title: L10n.t("全部牌组的上限", "Limits for all decks"),
                        message: L10n.t("这里的每日学习和每日复习会对所有牌组生效。改完后，已经单独设置过的牌组也会被改成这个数量。只想改某一个牌组，到下面的列表里点进去设置。修改从下一个学习日开始生效，今天的计划不变。", "These daily study and review limits apply to every deck. After a change, decks with their own limits are also set to this amount. To change only one deck, open it in the list below. The change starts on the next study day. Today's plan stays the same.")
                    )
                }
            }

            Section {
                ForEach(visibleRows) { row in
                    deckRow(row)
                }
            } header: {
                HStack(spacing: 6) {
                    Text(L10n.t("单独设置", "Per deck"))
                    StatsHintButton(
                        title: L10n.t("单独设置", "Per deck"),
                        message: L10n.t("这里按牌组分别查看和修改每天的学习和复习数量。点进某个牌组即可修改，不会改到其他牌组。修改从下一个学习日开始生效，今天的计划不变。", "View and change daily study and review limits for each deck. Opening a deck changes only that deck. The change starts on the next study day. Today's plan stays the same.")
                    )
                }
            }

            if let errorText {
                Text(errorText).foregroundStyle(.red)
            }
        }
        .navigationTitle(L10n.t("学习上限", "Study limits"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(L10n.t("修改全部牌组的上限？", "Change limits for all decks?"), isPresented: $confirmingAll) {
            Button(L10n.t("修改全部牌组", "Change all decks"), role: .destructive) {
                saveAllIfNeeded()
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                allNew = savedNew
                allReview = savedReview
            }
        } message: {
            Text(L10n.t("这会把所有牌组的每日学习和每日复习都改成 \(allNew) 张和 \(allReview) 张，包括已经单独设置过的牌组。", "This sets every deck to \(allNew) new cards and \(allReview) reviews per day, including decks that already have their own limits."))
        }
        .navigationDestination(item: $editingDeck) { deck in
            DeckLimitEditor(deck: deck)
                .environmentObject(model)
        }
        .onAppear(perform: load)
        .onChange(of: model.decks.count) { _, _ in load() }
    }

    private var visibleRows: [DeckLimitTreeRow] {
        let childrenByParent = Dictionary(grouping: decks, by: { $0.parentName ?? "" })
        let roots = decks.filter { deck in
            guard let parent = deck.parentName else { return true }
            return !decks.contains(where: { $0.name == parent })
        }
        var rows: [DeckLimitTreeRow] = []
        func walk(_ deck: DeckDailyLimits, depth: Int) {
            let children = (childrenByParent[deck.name] ?? []).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            let expanded = expandedIDs.contains(deck.id)
            rows.append(DeckLimitTreeRow(deck: deck, depth: depth, hasChildren: !children.isEmpty, expanded: expanded))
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

    private func deckRow(_ row: DeckLimitTreeRow) -> some View {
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
            }

            Button {
                editingDeck = row.deck
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.deck.shortName)
                            .foregroundStyle(.primary)
                            .font(row.depth == 0 ? .body.weight(.semibold) : .body)
                            .multilineTextAlignment(.leading)
                        Text(subtitle(row.deck))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(L10n.t("学习 \(row.deck.newPerDay)", "Study \(row.deck.newPerDay)"))
                        Text(L10n.t("复习 \(row.deck.reviewsPerDay)", "Review \(row.deck.reviewsPerDay)"))
                    }
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .padding(.vertical, 4)
    }

    private func subtitle(_ deck: DeckDailyLimits) -> String {
        let today = deck.dueTotal == 0 ? L10n.t("今天没有到期卡片", "No cards due today") : L10n.t("新卡 \(deck.newCount) · 学习 \(deck.learnCount) · 复习 \(deck.reviewCount)", "New \(deck.newCount) · Learn \(deck.learnCount) · Review \(deck.reviewCount)")
        return L10n.t("\(today) · 共 \(deck.cardCount) 词", "\(today) · \(deck.cardCount) words")
    }

    private func toggle(_ id: Int64) {
        if expandedIDs.contains(id) {
            expandedIDs.remove(id)
        } else {
            expandedIDs.insert(id)
        }
    }

    private func load() {
        do {
            decks = try model.deckDailyLimits()
            let limits = try model.dailyLimitsForAllDecks()
            if !confirmingAll {
                allNew = limits.newPerDay
                allReview = limits.reviewsPerDay
                savedNew = allNew
                savedReview = allReview
            }
            if !didSeedExpansion {
                let parents = Set(decks.compactMap(\.parentName))
                expandedIDs = Set(decks.compactMap { parents.contains($0.name) && !$0.collapsed ? $0.id : nil })
                didSeedExpansion = true
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func promptAllIfNeeded() {
        guard allNew != savedNew || allReview != savedReview else { return }
        confirmingAll = true
    }

    private func saveAllIfNeeded() {
        guard allNew != savedNew || allReview != savedReview else { return }
        do {
            try model.applyDailyLimitsToAllDecks(newPerDay: allNew, reviewsPerDay: allReview)
            savedNew = allNew
            savedReview = allReview
            errorText = nil
            load()
        } catch {
            allNew = savedNew
            allReview = savedReview
            errorText = error.localizedDescription
        }
    }
}

private struct DeckLimitEditor: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckDailyLimits
    @State private var newPerDay = 20
    @State private var reviewsPerDay = 200
    @State private var savedNew = 20
    @State private var savedReview = 200
    @State private var errorText: String?

    var body: some View {
        Form {
            Section {
                NumberAdjuster(title: L10n.t("每日学习", "New cards / day"), value: $newPerDay, range: 0...10000, onCommit: saveIfNeeded)
                NumberAdjuster(title: L10n.t("每日复习", "Reviews / day"), value: $reviewsPerDay, range: 0...10000, onCommit: saveIfNeeded)
            } header: {
                HStack(spacing: 6) {
                    Text(L10n.t("这个牌组", "This deck"))
                    StatsHintButton(
                        title: L10n.t("这个牌组的上限", "This deck's limits"),
                        message: deck.usesSharedPreset
                            ? L10n.t("这个牌组目前和其他牌组共用默认上限。修改后会单独使用自己的每日数量。修改从下一个学习日开始生效，今天的计划不变。今天还想多学，用自定义学习增加。", "This deck currently shares the default limits. After a change it will use its own daily amounts. The change starts on the next study day. Today's plan stays the same. To study more today, use custom study.")
                            : L10n.t("这里只改这个牌组每天的学习和复习数量。修改从下一个学习日开始生效，今天的计划不变。今天还想多学，用自定义学习增加。", "This only changes this deck's daily study and review amounts. The change starts on the next study day. Today's plan stays the same. To study more today, use custom study.")
                    )
                }
            }
            if let errorText {
                Section {
                    Text(errorText).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(deck.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            newPerDay = deck.newPerDay
            reviewsPerDay = deck.reviewsPerDay
            savedNew = deck.newPerDay
            savedReview = deck.reviewsPerDay
        }
        .onDisappear(perform: saveIfNeeded)
    }

    private func saveIfNeeded() {
        guard newPerDay != savedNew || reviewsPerDay != savedReview else { return }
        do {
            try model.applyDailyLimits(deck: deck, newPerDay: newPerDay, reviewsPerDay: reviewsPerDay)
            savedNew = newPerDay
            savedReview = reviewsPerDay
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

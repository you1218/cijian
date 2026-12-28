import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var username: String = ""
    @Published var isLoggedIn = false
    @Published var accounts: [LocalAccount] = []
    @Published var decks: [DeckSummary] = []
    @Published var statusText = ""
    @Published var errorText: String?
    @Published var isBusy = false
    @Published var storageUsage = StorageUsage()
    @Published var avatarRevision = 0
    @Published var collectionReady = false
    @Published var importReport: ImportReport?
    @Published var pendingImportURL: URL?
    @Published var studyDayStamp = ""

    let collectionService = CollectionService()

    var canEditStudyLimits: Bool { !isBusy }

    var sampleDeckURL: URL? {
        Bundle.main.url(forResource: "SampleDeck", withExtension: "apkg")
    }

    init() {
        collectionService.clearRuntimeCache()
        refreshAccounts()
        if let last = AccountWorkspace.shared.lastAccountName(),
           accounts.contains(where: { AccountKey.normalize($0.displayName) == AccountKey.normalize(last) }) {
            try? openAccount(last)
        }
    }

    func refreshAccounts() {
        accounts = AccountWorkspace.shared.listAccounts()
    }

    func openAccount(_ name: String) throws {
        try AccountWorkspace.shared.activate(username: name)
        username = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoggedIn = true
        errorText = nil
        try collectionService.prepareActiveAccount()
        refreshCollectionReady()
        refreshDecks()
        bumpAvatar()
        refreshAccounts()
        Task { await refreshStorageUsage() }
        if let pendingImportURL {
            self.pendingImportURL = nil
            Task { await importPackage(from: pendingImportURL) }
        }
    }

    func login(username: String) {
        do {
            try openAccount(username)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func logout(clearAccountData: Bool = false) {
        if clearAccountData, !username.isEmpty {
            try? AccountWorkspace.shared.clearAccountData(username: username)
        }
        AccountWorkspace.shared.deactivate()
        isLoggedIn = false
        collectionReady = false
        decks = []
        storageUsage = StorageUsage()
        statusText = ""
        username = ""
        refreshAccounts()
        bumpAvatar()
    }

    func refreshCollectionReady() {
        collectionReady = collectionService.hasUsableCollection()
    }

    func refreshDecks() {
        refreshCollectionReady()
        guard collectionReady else {
            decks = []
            return
        }
        do {
            let store = try collectionService.openCollection()
            defer { store.close() }
            decks = try store.decksForStudy()
            let timing = try store.schedulerTiming()
            studyDayStamp = "\(timing.today)-\(timing.rollover)-\(timing.nextDayAt)"
        } catch {
            errorText = error.localizedDescription
        }
    }

    func refreshForCurrentStudyDay() {
        guard isLoggedIn else { return }
        refreshDecks()
    }

    func nextDayStartHour() throws -> Int {
        let store = try collectionService.openCollection()
        defer { store.close() }
        return store.rolloverHour()
    }

    func setNextDayStartHour(_ hour: Int) throws {
        let store = try collectionService.openCollection()
        defer { store.close() }
        try store.setRolloverHour(hour)
        refreshDecks()
    }

    func makeStudySession(deck: DeckSummary) throws -> StudySession {
        let store = try collectionService.openCollection()
        return try StudySession(store: store, deck: deck)
    }

    func loadOverview(deck: DeckSummary) throws -> DeckOverview {
        let store = try collectionService.openCollection()
        defer { store.close() }
        return try store.deckOverview(deckID: deck.id)
    }

    func customStudyDefaults(deck: DeckSummary) throws -> CustomStudyDefaults {
        let store = try collectionService.openCollection()
        defer { store.close() }
        return try store.customStudyDefaults(deckID: deck.id)
    }

    func extendTodayLimits(deck: DeckSummary, extraNew: Int, extraReview: Int) throws {
        let store = try collectionService.openCollection()
        defer { store.close() }
        try store.extendTodayLimits(deckID: deck.id, extraNew: extraNew, extraReview: extraReview)
        refreshDecks()
    }

    func dailyLimitsForAllDecks() throws -> (newPerDay: Int, reviewsPerDay: Int) {
        let store = try collectionService.openCollection()
        defer { store.close() }
        return try store.dailyLimitsForAllDecks()
    }

    func deckDailyLimits() throws -> [DeckDailyLimits] {
        let store = try collectionService.openCollection()
        defer { store.close() }
        return try store.deckDailyLimits()
    }

    func applyDailyLimitsToAllDecks(newPerDay: Int, reviewsPerDay: Int) throws {
        let store = try collectionService.openCollection()
        defer { store.close() }
        try store.applyDailyLimitsToAllDecks(newPerDay: newPerDay, reviewsPerDay: reviewsPerDay)
        refreshDecks()
    }

    func applyDailyLimits(deck: DeckDailyLimits, newPerDay: Int, reviewsPerDay: Int) throws {
        let store = try collectionService.openCollection()
        defer { store.close() }
        try store.applyDailyLimits(deckID: deck.id, newPerDay: newPerDay, reviewsPerDay: reviewsPerDay)
        refreshDecks()
    }

    func withCollection<T>(_ work: (CollectionStore) throws -> T) throws -> T {
        guard collectionReady else {
            throw AppError.message(L10n.t("词库还在准备，请稍后再试", "The collection is still being prepared. Try again in a moment."))
        }
        let store = try collectionService.openCollection()
        defer { store.close() }
        return try work(store)
    }

    @discardableResult
    func importPackage(from url: URL) async -> String? {
        isBusy = true
        statusText = L10n.t("正在导入词笺包…", "Importing deck package…")
        defer {
            isBusy = false
            statusText = ""
        }
        do {
            let report = try await Task.detached(priority: .userInitiated) { [collectionService] in
                try collectionService.importPackage(from: url)
            }.value
            collectionService.discardImportedCopy(url)
            importReport = report
            refreshDecks()
            await refreshStorageUsage()
            return nil
        } catch {
            collectionService.discardImportedCopy(url)
            return error.localizedDescription
        }
    }

    @discardableResult
    func importSampleDeck() async -> String? {
        guard let sampleDeckURL else {
            return L10n.t("示例牌组还没有放进应用。", "The sample deck is not in the app yet.")
        }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cijian-sample-\(UUID().uuidString).apkg")
        do {
            try FileManager.default.copyItem(at: sampleDeckURL, to: tempURL)
        } catch {
            return error.localizedDescription
        }
        return await importPackage(from: tempURL)
    }

    func deleteDeck(_ deck: DeckSummary, clearRecords: Bool) -> String? {
        do {
            try collectionService.deleteDeck(deckID: deck.id, clearRecords: clearRecords)
            refreshDecks()
            Task { await refreshStorageUsage() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func exportAccounts(_ names: [String], to url: URL) throws {
        try collectionService.exportAccounts(names, to: url)
    }

    func previewBackup(at url: URL) throws -> [String] {
        try collectionService.previewBackupAccounts(in: url)
    }

    func importBackup(accounts names: [String], from url: URL) throws {
        try collectionService.importAccounts(names, from: url)
        refreshAccounts()
        if isLoggedIn {
            refreshDecks()
            Task { await refreshStorageUsage() }
        }
    }

    func importBackupAccountsIntoCurrentAccount(_ names: [String], from url: URL) throws {
        try collectionService.importBackupAccounts(names, intoCurrentAccountFrom: url)
        refreshAccounts()
        refreshDecks()
        bumpAvatar()
        Task { await refreshStorageUsage() }
    }

    func handleIncomingFile(_ url: URL) {
        if url.pathExtension.lowercased() == "apkg" {
            if isLoggedIn {
                Task {
                    if let error = await importPackage(from: url) {
                        errorText = error
                    }
                }
            } else {
                collectionService.discardImportedCopy(pendingImportURL)
                pendingImportURL = url
                errorText = L10n.t("请先进入一个账号，再导入这个词笺包。", "Open an account first, then import this deck package.")
            }
        }
    }

    func bumpAvatar() {
        avatarRevision += 1
    }

    var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    func refreshStorageUsage() async {
        let service = collectionService
        let usage = await Task.detached(priority: .utility) {
            service.storageUsage()
        }.value
        storageUsage = usage
    }

    func clearRuntimeCache() {
        collectionService.clearRuntimeCache()
        Task { await refreshStorageUsage() }
    }
}

@MainActor
final class StudySession: ObservableObject {
    @Published var card: StudyCard?
    @Published var showingAnswer = false
    @Published var finished = false
    @Published var reviewed = 0
    @Published var errorText: String?
    @Published var startedAt = Date()

    let deck: DeckSummary
    private let store: CollectionStore
    private let queue: StudyQueue

    init(store: CollectionStore, deck: DeckSummary) throws {
        self.store = store
        self.deck = deck
        self.queue = try StudyQueue(store: store, deckID: deck.id)
        refreshReviewedCount()
        loadNext()
    }

    deinit {
        store.close()
    }

    func reveal() {
        showingAnswer = true
    }

    func answer(_ rating: Rating) {
        guard let card else { return }
        let elapsed = Int(Date().timeIntervalSince(startedAt) * 1000)
        do {
            try store.answer(card: card, rating: rating, elapsedMS: elapsed)
            try queue.didAnswer(cardID: card.id)
            refreshReviewedCount()
            loadNext()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func intervalLabel(_ rating: Rating) -> String {
        guard let card else { return "" }
        return store.previewInterval(card: card, rating: rating)
    }

    private func refreshReviewedCount() {
        reviewed = (try? store.reviewedToday(deckID: deck.id)) ?? reviewed
    }

    private func loadNext() {
        do {
            card = try queue.nextCard()
            showingAnswer = false
            startedAt = Date()
            finished = card == nil
        } catch {
            errorText = error.localizedDescription
            finished = true
        }
    }
}

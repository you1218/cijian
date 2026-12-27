import Foundation

final class CollectionService {
    private let packageSource: DeckPackageSource
    private let archiveStore: AccountArchiveStore

    init(
        packageSource: DeckPackageSource = LocalDeckPackageSource(),
        archiveStore: AccountArchiveStore = LocalAccountArchiveStore()
    ) {
        self.packageSource = packageSource
        self.archiveStore = archiveStore
    }

    var root: URL {
        AccountWorkspace.shared.activeRoot ?? AccountWorkspace.shared.appRoot
    }

    var collectionURL: URL { root.appendingPathComponent(CollectionFactory.fileName) }
    var mediaURL: URL { root.appendingPathComponent(CollectionFactory.mediaFolderName, isDirectory: true) }

    func prepareActiveAccount() throws {
        let root = try AccountWorkspace.shared.rootForActiveAccount()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaURL, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: collectionURL.path) {
            try CollectionFactory.createEmpty(at: collectionURL)
        }
    }

    func hasUsableCollection() -> Bool {
        guard AccountWorkspace.shared.isActive,
              FileManager.default.fileExists(atPath: collectionURL.path) else { return false }
        guard let store = try? CollectionStore(path: collectionURL) else { return false }
        store.close()
        return true
    }

    func openCollection() throws -> CollectionStore {
        try prepareActiveAccount()
        return try CollectionStore(path: collectionURL)
    }

    func importPackage(from url: URL) throws -> ImportReport {
        try prepareActiveAccount()
        let loaded = try packageSource.loadPackage(from: url)
        defer { loaded.cleanup() }
        let source = try CollectionStore(path: loaded.collectionURL)
        defer { source.close() }
        let destination = try openCollection()
        defer { destination.close() }
        do {
            return try destination.mergePackage(from: source, mediaFiles: loaded.mediaFiles, mediaFolder: mediaURL)
        } catch {
            throw AppError.message(L10n.t("导入失败，当前账号的词库没有改动。\(error.localizedDescription)", "Import failed. This account's collection was left unchanged. \(error.localizedDescription)"))
        }
    }

    func deleteDeck(deckID: Int64, clearRecords: Bool) throws {
        let store = try openCollection()
        defer { store.close() }
        try store.deleteDeck(deckID: deckID, clearRecords: clearRecords)
    }

    func exportAccounts(_ usernames: [String], to url: URL) throws {
        try archiveStore.exportAccounts(usernames, to: url)
    }

    func previewBackupAccounts(in url: URL) throws -> [String] {
        try archiveStore.previewAccounts(in: url)
    }

    func importAccounts(_ usernames: [String], from url: URL) throws {
        let available = try archiveStore.previewAccounts(in: url)
        for username in usernames {
            guard let sourceName = available.first(where: { AccountKey.normalize($0) == AccountKey.normalize(username) }) else {
                throw AppError.message(L10n.t("备份里没有账号 \(username)", "This backup does not contain \(username)"))
            }
            try importAccount(named: sourceName, into: sourceName, from: url)
        }
    }

    func importBackupAccounts(_ sourceNames: [String], intoCurrentAccountFrom url: URL) throws {
        let current = AccountWorkspace.shared.loadPrefs().displayUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else {
            throw AppError.message(L10n.t("请先选择一个本地账号", "Please choose a local account first"))
        }
        guard !sourceNames.isEmpty else {
            throw AppError.message(L10n.t("请选择要导入的账号", "Choose at least one account to import"))
        }
        let available = try archiveStore.previewAccounts(in: url)
        for sourceName in sourceNames {
            guard available.contains(where: { AccountKey.normalize($0) == AccountKey.normalize(sourceName) }) else {
                throw AppError.message(L10n.t("备份里没有账号 \(sourceName)", "This backup does not contain \(sourceName)"))
            }
            try importAccount(named: sourceName, into: current, from: url)
        }
    }

    func storageUsage() -> StorageUsage {
        guard AccountWorkspace.shared.isActive else { return StorageUsage() }
        return StorageUsage(
            collectionBytes: fileSize(collectionURL) + fileSize(URL(fileURLWithPath: collectionURL.path + "-wal")) + fileSize(URL(fileURLWithPath: collectionURL.path + "-shm")),
            mediaBytes: folderSize(mediaURL),
            avatarBytes: fileSize(root.appendingPathComponent("avatar.jpg")),
            tempBytes: leftoverTempFiles().reduce(0) { $0 + itemSize($1) }
        )
    }

    func clearRuntimeCache() {
        for file in leftoverTempFiles() {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func discardImportedCopy(_ url: URL?) {
        guard let url else { return }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let roots = ownedTemporaryRoots()
        guard roots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func importAccount(named sourceName: String, into destinationName: String, from url: URL) throws {
        try AccountWorkspace.shared.prepareAccountDirectory(username: destinationName)
        let root = AccountWorkspace.shared.root(for: destinationName)
        let collection = root.appendingPathComponent(CollectionFactory.fileName)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("cijian-backup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try archiveStore.extractAccount(sourceName, from: url, to: temp)
        let sourceCollection = temp.appendingPathComponent(CollectionFactory.fileName)
        guard FileManager.default.fileExists(atPath: sourceCollection.path) else {
            throw AppError.message(L10n.t("备份里没有可用的词库", "This backup does not contain a usable collection"))
        }
        try CollectionUpgrade.ensureReadableCollection(at: sourceCollection)

        if noteCount(at: collection) == 0 {
            try replaceAccountContents(from: temp, to: root, displayName: destinationName)
            try AccountWorkspace.shared.registerAccount(username: destinationName)
            try ensureCollection(for: destinationName)
            return
        }

        let source = try CollectionStore(path: sourceCollection)
        defer { source.close() }
        try ensureCollection(for: destinationName)
        let destination = try CollectionStore(path: collection)
        defer { destination.close() }
        let mediaFolder = temp.appendingPathComponent(CollectionFactory.mediaFolderName, isDirectory: true)
        let mediaFiles = loadMediaFiles(in: mediaFolder)
        _ = try destination.mergePackage(from: source, mediaFiles: mediaFiles, mediaFolder: root.appendingPathComponent(CollectionFactory.mediaFolderName, isDirectory: true))
        copyAvatarIfNeeded(from: temp, to: root)
        try AccountWorkspace.shared.registerAccount(username: destinationName)
    }

    private func replaceAccountContents(from source: URL, to destination: URL, displayName: String) throws {
        let parent = destination.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(destination.lastPathComponent + ".restoring", isDirectory: true)
        if FileManager.default.fileExists(atPath: staging.path) {
            try FileManager.default.removeItem(at: staging)
        }
        try FileManager.default.copyItem(at: source, to: staging)
        var prefs = (try? JSONDecoder().decode(AccountPrefs.self, from: Data(contentsOf: staging.appendingPathComponent("account.json"))))
            ?? AccountPrefs(displayUsername: displayName)
        prefs.displayUsername = displayName
        try JSONEncoder().encode(prefs).write(to: staging.appendingPathComponent("account.json"), options: .atomic)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: staging, to: destination)
    }

    private func ensureCollection(for username: String) throws {
        let root = AccountWorkspace.shared.root(for: username)
        let collection = root.appendingPathComponent(CollectionFactory.fileName)
        try FileManager.default.createDirectory(at: root.appendingPathComponent(CollectionFactory.mediaFolderName, isDirectory: true), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: collection.path) {
            try CollectionFactory.createEmpty(at: collection)
        } else {
            try CollectionUpgrade.ensureReadableCollection(at: collection)
        }
    }

    private func noteCount(at collection: URL) -> Int {
        guard FileManager.default.fileExists(atPath: collection.path),
              let store = try? CollectionStore(path: collection) else { return 0 }
        defer { store.close() }
        return Int((try? store.db.scalarInt("select count() from notes")) ?? 0)
    }

    private func loadMediaFiles(in folder: URL) -> [(name: String, data: Data)] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        return files.compactMap { file in
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: file) else { return nil }
            return (file.lastPathComponent, data)
        }
    }

    private func copyAvatarIfNeeded(from source: URL, to destination: URL) {
        let sourceAvatar = source.appendingPathComponent("avatar.jpg")
        let destinationAvatar = destination.appendingPathComponent("avatar.jpg")
        guard FileManager.default.fileExists(atPath: sourceAvatar.path),
              !FileManager.default.fileExists(atPath: destinationAvatar.path) else { return }
        try? FileManager.default.copyItem(at: sourceAvatar, to: destinationAvatar)
    }

    private func leftoverTempFiles() -> [URL] {
        var leftovers: [URL] = []
        let temp = FileManager.default.temporaryDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: [.isDirectoryKey]) {
            leftovers += files.filter { url in
                let name = url.lastPathComponent
                let lowered = name.lowercased()
                return name.hasPrefix("cijian-") || lowered.hasSuffix(".cjbackup") || lowered.hasSuffix(".apkg")
            }
        }
        let usersRoot = AccountWorkspace.shared.usersRoot
        if let files = try? FileManager.default.contentsOfDirectory(at: usersRoot, includingPropertiesForKeys: [.isDirectoryKey]) {
            leftovers += files.filter { $0.lastPathComponent.hasSuffix(".restoring") }
        }
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.isRegularFileKey]) {
            leftovers += files.filter { url in
                let ext = url.pathExtension.lowercased()
                return ext == "apkg" || ext == "cjbackup"
            }
        }
        return leftovers
    }

    private func ownedTemporaryRoots() -> [String] {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
        return [temporary, inbox]
    }

    private func itemSize(_ url: URL) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        return isDirectory.boolValue ? folderSize(url) : fileSize(url)
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    private func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}

import CryptoKit
import Foundation

enum AccountKey {
    static let algorithmVersion = 1

    static func normalize(_ username: String) -> String {
        username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
    }

    static func id(for username: String) -> String {
        let digest = SHA256.hash(data: Data(normalize(username).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

struct LocalAccount: Identifiable, Hashable {
    var id: String
    var displayName: String
}

struct AccountPrefs: Codable {
    var displayUsername: String
    var avatarPreset: String?
    var usesPhotoAvatar: Bool = false
    var statsScopeDeckID: String?
    var statsScopeDeckName: String?
    var lastLoginAt: TimeInterval?

    init(
        displayUsername: String,
        avatarPreset: String? = nil,
        usesPhotoAvatar: Bool = false,
        statsScopeDeckID: String? = nil,
        statsScopeDeckName: String? = nil,
        lastLoginAt: TimeInterval? = nil
    ) {
        self.displayUsername = displayUsername
        self.avatarPreset = avatarPreset
        self.usesPhotoAvatar = usesPhotoAvatar
        self.statsScopeDeckID = statsScopeDeckID
        self.statsScopeDeckName = statsScopeDeckName
        self.lastLoginAt = lastLoginAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayUsername = try container.decodeIfPresent(String.self, forKey: .displayUsername) ?? ""
        avatarPreset = try container.decodeIfPresent(String.self, forKey: .avatarPreset)
        usesPhotoAvatar = try container.decodeIfPresent(Bool.self, forKey: .usesPhotoAvatar) ?? false
        statsScopeDeckID = try container.decodeIfPresent(String.self, forKey: .statsScopeDeckID)
        statsScopeDeckName = try container.decodeIfPresent(String.self, forKey: .statsScopeDeckName)
        lastLoginAt = try container.decodeIfPresent(TimeInterval.self, forKey: .lastLoginAt)
    }
}

final class AccountWorkspace: @unchecked Sendable {
    static let shared = AccountWorkspace()
    static let lastAccountDefaultsKey = "lastAccountName"

    private let lock = NSLock()
    private let fileManager = FileManager.default
    private var accountKeyStorage: String?

    var appRoot: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Cijian", isDirectory: true)
    }

    var usersRoot: URL {
        appRoot.appendingPathComponent("users", isDirectory: true)
    }

    var accountKey: String? {
        lock.lock()
        defer { lock.unlock() }
        return accountKeyStorage
    }

    var isActive: Bool { accountKey != nil }

    var activeRoot: URL? {
        guard let accountKey else { return nil }
        return usersRoot.appendingPathComponent(accountKey, isDirectory: true)
    }

    func rootForActiveAccount() throws -> URL {
        guard let root = activeRoot else {
            throw AppError.message(L10n.t("请先选择一个本地账号", "Please choose a local account first"))
        }
        return root
    }

    func root(for username: String) -> URL {
        usersRoot.appendingPathComponent(AccountKey.id(for: username), isDirectory: true)
    }

    func listAccounts() -> [LocalAccount] {
        try? prepareAppDirectories()
        let index = loadIndex() ?? AccountIndex(algorithm: AccountKey.algorithmVersion, accounts: [:])
        return index.accounts
            .map { LocalAccount(id: $0.key, displayName: $0.value) }
            .sorted { lhs, rhs in
                let left = lastLoginTime(for: lhs.id)
                let right = lastLoginTime(for: rhs.id)
                if left != right { return left > right }
                return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
            }
    }

    private func lastLoginTime(for key: String) -> TimeInterval {
        if let recorded = loadPrefs(for: key)?.lastLoginAt {
            return recorded
        }
        let url = prefsURL(for: key)
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return modified?.timeIntervalSince1970 ?? 0
    }

    func lastAccountName() -> String? {
        UserDefaults.standard.string(forKey: Self.lastAccountDefaultsKey)
    }

    func rememberLastAccount(_ username: String?) {
        if let username, !username.isEmpty {
            UserDefaults.standard.set(username, forKey: Self.lastAccountDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.lastAccountDefaultsKey)
        }
    }

    func activate(username: String) throws {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppError.message(L10n.t("请输入账号名", "Please enter an account name"))
        }
        let key = AccountKey.id(for: trimmed)
        try prepareAppDirectories()
        lock.lock()
        accountKeyStorage = key
        lock.unlock()
        try prepareAccountDirectory(key: key)
        var prefs = loadPrefs(for: key) ?? AccountPrefs(displayUsername: trimmed)
        prefs.displayUsername = trimmed
        prefs.lastLoginAt = Date().timeIntervalSince1970
        try savePrefs(prefs, for: key)
        rememberDisplayName(trimmed, for: key)
        rememberLastAccount(trimmed)
    }

    func deactivate() {
        lock.lock()
        accountKeyStorage = nil
        lock.unlock()
        rememberLastAccount(nil)
    }

    func clearAccountData(username: String) throws {
        let key = AccountKey.id(for: username)
        let root = usersRoot.appendingPathComponent(key, isDirectory: true)
        if fileManager.fileExists(atPath: root.path) {
            try fileManager.removeItem(at: root)
        }
        forgetDisplayName(for: key)
        if lastAccountName().map(AccountKey.normalize) == AccountKey.normalize(username) {
            rememberLastAccount(nil)
        }
    }

    func loadPrefs() -> AccountPrefs {
        guard let accountKey else { return AccountPrefs(displayUsername: "") }
        return loadPrefs(for: accountKey) ?? AccountPrefs(displayUsername: "")
    }

    func loadPrefs(username: String) -> AccountPrefs {
        loadPrefs(for: AccountKey.id(for: username)) ?? AccountPrefs(displayUsername: username)
    }

    func updatePrefs(_ mutate: (inout AccountPrefs) -> Void) {
        guard let accountKey else { return }
        var prefs = loadPrefs(for: accountKey) ?? AccountPrefs(displayUsername: "")
        mutate(&prefs)
        try? savePrefs(prefs, for: accountKey)
    }

    func prepareAccountDirectory(username: String) throws {
        try prepareAppDirectories()
        try prepareAccountDirectory(key: AccountKey.id(for: username))
    }

    func registerAccount(username: String) throws {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try prepareAppDirectories()
        let key = AccountKey.id(for: trimmed)
        try prepareAccountDirectory(key: key)
        rememberDisplayName(trimmed, for: key)
    }

    private static let indexFileName = "account-index.json"

    private struct AccountIndex: Codable {
        var algorithm: Int
        var accounts: [String: String]
    }

    private func prepareAppDirectories() throws {
        try fileManager.createDirectory(at: appRoot, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: usersRoot, withIntermediateDirectories: true)
        try ensureIndex()
    }

    private func prepareAccountDirectory(key: String) throws {
        let root = usersRoot.appendingPathComponent(key, isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: root.appendingPathComponent("media", isDirectory: true), withIntermediateDirectories: true)
    }

    private func prefsURL(for key: String) -> URL {
        usersRoot.appendingPathComponent(key, isDirectory: true).appendingPathComponent("account.json")
    }

    private func loadPrefs(for key: String) -> AccountPrefs? {
        guard let data = try? Data(contentsOf: prefsURL(for: key)) else { return nil }
        return try? JSONDecoder().decode(AccountPrefs.self, from: data)
    }

    private func savePrefs(_ prefs: AccountPrefs, for key: String) throws {
        try prepareAccountDirectory(key: key)
        let data = try JSONEncoder().encode(prefs)
        try data.write(to: prefsURL(for: key), options: .atomic)
    }

    private func indexURL() -> URL {
        appRoot.appendingPathComponent(Self.indexFileName)
    }

    private func ensureIndex() throws {
        if fileManager.fileExists(atPath: indexURL().path) {
            let data = try Data(contentsOf: indexURL())
            let index = try JSONDecoder().decode(AccountIndex.self, from: data)
            if index.algorithm != AccountKey.algorithmVersion {
                throw AppError.message(L10n.t("账号存储格式需要更新，请重新安装后再试", "The account storage format needs an update. Please reinstall and try again."))
            }
            return
        }
        try writeIndex(AccountIndex(algorithm: AccountKey.algorithmVersion, accounts: [:]))
    }

    private func rememberDisplayName(_ username: String, for key: String) {
        var index = loadIndex() ?? AccountIndex(algorithm: AccountKey.algorithmVersion, accounts: [:])
        index.algorithm = AccountKey.algorithmVersion
        index.accounts[key] = username
        try? writeIndex(index)
    }

    private func forgetDisplayName(for key: String) {
        var index = loadIndex() ?? AccountIndex(algorithm: AccountKey.algorithmVersion, accounts: [:])
        index.accounts.removeValue(forKey: key)
        try? writeIndex(index)
    }

    private func loadIndex() -> AccountIndex? {
        guard let data = try? Data(contentsOf: indexURL()) else { return nil }
        return try? JSONDecoder().decode(AccountIndex.self, from: data)
    }

    private func writeIndex(_ index: AccountIndex) throws {
        let data = try JSONEncoder().encode(index)
        try data.write(to: indexURL(), options: .atomic)
    }
}

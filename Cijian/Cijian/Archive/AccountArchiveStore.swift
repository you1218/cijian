import Foundation

protocol AccountArchiveStore {
    func exportAccounts(_ usernames: [String], to url: URL) throws
    func previewAccounts(in url: URL) throws -> [String]
    func extractAccount(_ username: String, from url: URL, to folder: URL) throws
}

struct LocalAccountArchiveStore: AccountArchiveStore {
    func exportAccounts(_ usernames: [String], to url: URL) throws {
        var files: [(name: String, data: Data)] = []
        let manifest = try JSONEncoder().encode(BackupManifest(accounts: usernames))
        files.append(("manifest.json", manifest))
        for username in usernames {
            try checkpointCollection(username: username)
            let key = AccountKey.id(for: username)
            let root = AccountWorkspace.shared.root(for: username)
            try appendFolder(root, prefix: "accounts/\(key)", into: &files)
            let prefs = AccountWorkspace.shared.loadPrefs(username: username)
            files.append(("accounts/\(key)/display-name.txt", Data(prefs.displayUsername.utf8)))
        }
        try ZipWriter.archive(files).write(to: url, options: .atomic)
    }

    func previewAccounts(in url: URL) throws -> [String] {
        let entries = try readEntries(in: url)
        if let manifest = entries.first(where: { $0.name == "manifest.json" }),
           let decoded = try? JSONDecoder().decode(BackupManifest.self, from: manifest.data) {
            return decoded.accounts
        }
        var names: [String] = []
        var seen = Set<String>()
        for (_, items) in groupedAccounts(in: entries) {
            let name = resolvedDisplayName(in: items).trimmingCharacters(in: .whitespacesAndNewlines)
            let key = AccountKey.normalize(name)
            guard !name.isEmpty, seen.insert(key).inserted else { continue }
            names.append(name)
        }
        return names
    }

    func extractAccount(_ username: String, from url: URL, to folder: URL) throws {
        let items = try accountEntries(username: username, in: url)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeAccount(displayName: username, items: items, into: folder)
    }

    private func accountEntries(username: String, in url: URL) throws -> [ZipReader.Entry] {
        let entries = try readEntries(in: url)
        let grouped = groupedAccounts(in: entries)
        let wantedKey = AccountKey.id(for: username)
        if let items = grouped[wantedKey], !items.isEmpty {
            return items
        }
        let wanted = AccountKey.normalize(username)
        for (_, items) in grouped {
            if AccountKey.normalize(resolvedDisplayName(in: items)) == wanted {
                return items
            }
        }
        throw AppError.message(L10n.t("备份里没有这个账号", "This backup does not contain that account"))
    }

    private func groupedAccounts(in entries: [ZipReader.Entry]) -> [String: [ZipReader.Entry]] {
        var grouped: [String: [ZipReader.Entry]] = [:]
        for entry in entries {
            let parts = entry.name.split(separator: "/")
            guard parts.count >= 2, parts[0] == "accounts" else { continue }
            grouped[String(parts[1]), default: []].append(entry)
        }
        return grouped
    }

    private func writeAccount(displayName: String, items: [ZipReader.Entry], into root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let prefix = items.compactMap { entry -> String? in
            let parts = entry.name.split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0] == "accounts" else { return nil }
            return "accounts/\(parts[1])/"
        }.first ?? ""
        for item in items {
            guard let relative = extractedRelativePath(item.name, prefix: prefix) else { continue }
            let dest = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try item.data.write(to: dest, options: .atomic)
        }
        var prefs = (try? JSONDecoder().decode(AccountPrefs.self, from: Data(contentsOf: root.appendingPathComponent("account.json"))))
            ?? AccountPrefs(displayUsername: displayName)
        prefs.displayUsername = displayName
        try JSONEncoder().encode(prefs).write(to: root.appendingPathComponent("account.json"), options: .atomic)
        try Data(displayName.utf8).write(to: root.appendingPathComponent("display-name.txt"), options: .atomic)
    }

    private func resolvedDisplayName(in items: [ZipReader.Entry]) -> String {
        if let prefs = items.last(where: { $0.name.hasSuffix("/account.json") }).flatMap({ try? JSONDecoder().decode(AccountPrefs.self, from: $0.data) }),
           !prefs.displayUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return prefs.displayUsername
        }
        return items.last(where: { $0.name.hasSuffix("/display-name.txt") }).flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
    }

    private func readEntries(in url: URL) throws -> [ZipReader.Entry] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AppError.message(L10n.t("读不出这份备份", "Couldn't read this backup"))
        }
        return try ZipReader.entries(in: data)
    }

    private func appendFolder(_ folder: URL, prefix: String, into files: inout [(name: String, data: Data)]) throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        for case let file as URL in enumerator {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            let resolved = file.resolvingSymlinksInPath().standardizedFileURL
            let rootPath = root.path
            let filePath = resolved.path
            guard filePath.hasPrefix(rootPath + "/") else { continue }
            let relative = String(filePath.dropFirst(rootPath.count + 1))
            guard !relative.isEmpty, !relative.split(separator: "/").contains("..") else { continue }
            // The folder may already contain an older display-name.txt. Export writes the current name once, after the folder.
            guard relative != "display-name.txt" else { continue }
            files.append(("\(prefix)/\(relative)", try Data(contentsOf: resolved)))
        }
    }

    private func extractedRelativePath(_ name: String, prefix: String) -> String? {
        guard !prefix.isEmpty else { return nil }
        let normalized = name.replacingOccurrences(of: "\\", with: "/")
        guard normalized.hasPrefix(prefix) else { return nil }
        var relative = String(normalized.dropFirst(prefix.count))
        // Older device backups stored "/private" + file name after the account folder.
        if relative.hasPrefix("/private") {
            relative.removeFirst("/private".count)
        }
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }
        guard !relative.isEmpty, !relative.hasSuffix("/") else { return nil }
        guard !relative.split(separator: "/").contains("..") else { return nil }
        return relative
    }

    private func checkpointCollection(username: String) throws {
        let collection = AccountWorkspace.shared.root(for: username).appendingPathComponent(CollectionFactory.fileName)
        guard FileManager.default.fileExists(atPath: collection.path) else { return }
        let store = try CollectionStore(path: collection)
        store.close()
    }
}

private struct BackupManifest: Codable {
    var accounts: [String]
}

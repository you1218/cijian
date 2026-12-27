import Foundation

protocol DeckPackageSource {
    func loadPackage(from url: URL) throws -> LoadedDeckPackage
}

struct LoadedDeckPackage {
    var collectionURL: URL
    var mediaFiles: [(name: String, data: Data)]
    var cleanup: () -> Void
}

struct LocalDeckPackageSource: DeckPackageSource {
    func loadPackage(from url: URL) throws -> LoadedDeckPackage {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        guard url.pathExtension.lowercased() == "apkg" else {
            throw AppError.message(L10n.t("请选择 .apkg 词笺包", "Please choose an .apkg deck package"))
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AppError.message(L10n.t("读不出这个词笺包", "Couldn't read this deck package"))
        }
        let entries = try ZipReader.entries(in: data)
        guard !entries.isEmpty else {
            throw AppError.message(L10n.t("这个词笺包是空的", "This deck package is empty"))
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("cijian-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        do {
            let collectionURL = try extractCollection(entries, to: temp)
            let mediaFiles = try extractMedia(entries)
            return LoadedDeckPackage(
                collectionURL: collectionURL,
                mediaFiles: mediaFiles,
                cleanup: { try? FileManager.default.removeItem(at: temp) }
            )
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    private func extractCollection(_ entries: [ZipReader.Entry], to temp: URL) throws -> URL {
        let collections = entries.filter { $0.name.hasPrefix("collection.") }
        let ranked = collections.sorted { lhs, rhs in
            rank(lhs.name) < rank(rhs.name)
        }
        guard let entry = ranked.first else {
            throw AppError.message(L10n.t("词笺包里没有可用的词库文件", "This deck package does not contain a usable collection"))
        }
        var payload = entry.data
        if entry.name.hasSuffix("21b") || looksLikeZstd(payload) {
            payload = try ZstdCodec.decompress(payload, expectedSize: nil)
        }
        let url = temp.appendingPathComponent(CollectionFactory.fileName)
        try payload.write(to: url, options: .atomic)
        try CollectionUpgrade.ensureReadableCollection(at: url)
        return url
    }

    private func extractMedia(_ entries: [ZipReader.Entry]) throws -> [(name: String, data: Data)] {
        guard let mediaEntry = entries.first(where: { $0.name == "media" }) else { return [] }
        var mediaData = mediaEntry.data
        if looksLikeZstd(mediaData) {
            mediaData = try ZstdCodec.decompress(mediaData, expectedSize: nil)
        }
        let map = try mediaMap(from: mediaData)
        var files: [(name: String, data: Data)] = []
        for (key, realName) in map {
            guard let entry = entries.first(where: { $0.name == key }) else { continue }
            var payload = entry.data
            if looksLikeZstd(payload) {
                payload = try ZstdCodec.decompress(payload, expectedSize: nil)
            }
            files.append((realName, payload))
        }
        return files
    }

    private func mediaMap(from data: Data) throws -> [String: String] {
        if let object = try? JSONSerialization.jsonObject(with: data),
           let map = object as? [String: String] {
            return map
        }
        if let map = protobufMediaMap(from: data) {
            return map
        }
        throw AppError.message(L10n.t("词笺包里的媒体清单无法读取", "Couldn't read the media list in this deck package"))
    }

    /// Latest packages store the media list as repeated entries: name, size, checksum.
    /// The zip file name is the entry index, unless an older package recorded the original index.
    private func protobufMediaMap(from data: Data) -> [String: String]? {
        var reader = ProtobufReader(data)
        var map: [String: String] = [:]
        var index = 0
        var sawEntry = false
        while let field = reader.nextField() {
            guard field.number == 1, field.wire == 2, let bytes = reader.readBytes() else {
                reader.skip(wire: field.wire)
                continue
            }
            guard let entry = mediaEntry(from: bytes) else { return nil }
            sawEntry = true
            let key = entry.legacyIndex.map(String.init) ?? String(index)
            if !entry.name.isEmpty {
                map[key] = entry.name
            }
            index += 1
        }
        if !data.isEmpty && !sawEntry { return nil }
        return map
    }

    private func mediaEntry(from data: Data) -> (name: String, legacyIndex: UInt32?)? {
        var reader = ProtobufReader(data)
        var name = ""
        var legacyIndex: UInt32?
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 2):
                guard let value = reader.readString() else { return nil }
                name = value
            case (255, 0):
                guard let value = reader.readVarint() else { return nil }
                legacyIndex = UInt32(value)
            default:
                reader.skip(wire: field.wire)
            }
        }
        return (name, legacyIndex)
    }

    private func rank(_ name: String) -> Int {
        if name.hasSuffix("21b") { return 0 }
        if name.hasSuffix("21") { return 1 }
        return 2
    }

    private func looksLikeZstd(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x28 && data[1] == 0xb5 && data[2] == 0x2f && data[3] == 0xfd
    }
}

import Foundation

enum CollectionUpgrade {
    static func ensureReadableCollection(at url: URL) throws {
        let db: SQLiteDB
        do {
            db = try SQLiteDB(path: url.path)
        } catch {
            throw AppError.message(L10n.t("词笺包里的词库无法读取", "Couldn't read the collection in this deck package"))
        }
        defer { db.close() }

        let version: Int64
        do {
            version = try db.scalarInt("select ver from col")
        } catch {
            throw AppError.message(L10n.t("词笺包里的词库无法读取", "Couldn't read the collection in this deck package"))
        }

        if version >= 18 {
            let hasDecks = try db.scalarInt("select exists(select 1 from sqlite_master where type = 'table' and name = 'decks')")
            guard hasDecks == 1 else {
                throw AppError.message(L10n.t("这份词库缺少牌组数据，请换一份词笺包。", "This collection is missing deck data. Please use another deck package."))
            }
            return
        }

        do {
            try upgradeLegacy(db)
        } catch {
            throw AppError.message(L10n.t("这份词库还是旧格式，而且无法转换成当前可用的词库。请换一份较新的词笺包。", "This collection still uses an old format and couldn't be converted. Please import a newer deck package."))
        }
    }

    private static func upgradeLegacy(_ db: SQLiteDB) throws {
        try createCurrentTables(db)
        try convertJSONMetadata(db)
        try seedConfigIfNeeded(db)
        try db.run("update col set ver = 18")
    }

    private static func createCurrentTables(_ db: SQLiteDB) throws {
        try db.exec(
            """
            create table if not exists config (
                key text not null primary key,
                usn integer not null,
                mtime_secs integer not null,
                val blob not null
            );
            create table if not exists decks (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                common blob not null,
                kind blob not null
            );
            create table if not exists deck_config (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null
            );
            create table if not exists notetypes (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null
            );
            create table if not exists fields (
                ntid integer not null,
                ord integer not null,
                name text not null,
                config blob not null,
                primary key (ntid, ord)
            ) without rowid;
            create table if not exists templates (
                ntid integer not null,
                ord integer not null,
                name text not null,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null,
                primary key (ntid, ord)
            ) without rowid;
            create table if not exists tags (
                tag text primary key not null collate unicase,
                usn integer not null,
                collapsed boolean not null,
                config blob null
            ) without rowid;
            create index if not exists ix_notes_guid on notes (guid);
            create index if not exists ix_cards_nid on cards (nid);
            create index if not exists ix_cards_did on cards (did);
            create index if not exists ix_revlog_cid on revlog (cid);
            """
        )
    }

    private static func convertJSONMetadata(_ db: SQLiteDB) throws {
        let models = try jsonObject(db, column: "models")
        let decks = try jsonObject(db, column: "decks")
        let configs = try jsonObject(db, column: "dconf")
        guard !models.isEmpty, !decks.isEmpty else {
            throw AppError.message(L10n.t("这份词库缺少模板或牌组", "This collection is missing templates or decks"))
        }
        for value in models.values {
            if let model = value as? [String: Any] {
                try CollectionSchema.applyNotetype(db: db, model: model)
            }
        }
        for value in configs.values {
            if let config = value as? [String: Any] {
                try CollectionSchema.applyDeckConfig(db: db, config: config)
            }
        }
        if try db.scalarInt("select exists(select 1 from deck_config where id = 1)") == 0 {
            let now = Int64(Date().timeIntervalSince1970)
            try db.run(
                "insert into deck_config (id, name, mtime_secs, usn, config) values (1, ?, ?, 0, ?)",
                [.text("Default"), .int(now), .blob(CollectionSchema.defaultDeckConfigBlob())]
            )
        }
        for value in decks.values {
            if let deck = value as? [String: Any] {
                try CollectionSchema.applyDeck(db: db, deck: deck)
            }
        }
    }

    private static func seedConfigIfNeeded(_ db: SQLiteDB) throws {
        let conf = (try? jsonObject(db, column: "conf")) ?? [:]
        try insertConfigIfMissing(db, key: "rollover", value: conf["rollover"] ?? 4)
        try insertConfigIfMissing(db, key: "collapseTime", value: conf["collapseTime"] ?? 1200)
        try insertConfigIfMissing(db, key: "newCardsIgnoreReviewLimit", value: conf["newCardsIgnoreReviewLimit"] ?? false)
        try insertConfigIfMissing(db, key: "applyAllParentLimits", value: conf["applyAllParentLimits"] ?? false)
    }

    private static func insertConfigIfMissing(_ db: SQLiteDB, key: String, value: Any) throws {
        if try db.scalarInt("select exists(select 1 from config where key = ?)", [.text(key)]) == 1 {
            return
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        try db.run(
            "insert into config (key, usn, mtime_secs, val) values (?, 0, 0, ?)",
            [.text(key), .blob(data)]
        )
    }

    private static func jsonObject(_ db: SQLiteDB, column: String) throws -> [String: Any] {
        guard let text = try db.scalarText("select \(column) from col where id = 1"),
              let data = text.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }
}

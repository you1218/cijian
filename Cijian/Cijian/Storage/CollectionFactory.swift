import Foundation

enum CollectionFactory {
    static let fileName = "collection.sqlite"
    static let mediaFolderName = "media"
    static let archiveDeckName = "__archive__"

    static func createEmpty(at url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let db = try SQLiteDB(path: url.path, createIfNeeded: true)
        defer { db.close() }
        try db.exec("pragma journal_mode = wal")
        try createSchema(db)
        try seedDefaults(db)
    }

    static func createSchema(_ db: SQLiteDB) throws {
        try db.exec(
            """
            create table col (
                id integer primary key,
                crt integer not null,
                mod integer not null,
                scm integer not null,
                ver integer not null,
                dty integer not null,
                usn integer not null,
                ls integer not null,
                conf text not null,
                models text not null,
                decks text not null,
                dconf text not null,
                tags text not null
            );
            create table notes (
                id integer primary key,
                guid text not null,
                mid integer not null,
                mod integer not null,
                usn integer not null,
                tags text not null,
                flds text not null,
                sfld integer not null,
                csum integer not null,
                flags integer not null,
                data text not null
            );
            create table cards (
                id integer primary key,
                nid integer not null,
                did integer not null,
                ord integer not null,
                mod integer not null,
                usn integer not null,
                type integer not null,
                queue integer not null,
                due integer not null,
                ivl integer not null,
                factor integer not null,
                reps integer not null,
                lapses integer not null,
                left integer not null,
                odue integer not null,
                odid integer not null,
                flags integer not null,
                data text not null
            );
            create table revlog (
                id integer primary key,
                cid integer not null,
                usn integer not null,
                ease integer not null,
                ivl integer not null,
                lastIvl integer not null,
                factor integer not null,
                time integer not null,
                type integer not null
            );
            create table graves (
                usn integer not null,
                oid integer not null,
                type integer not null
            );
            create table config (
                key text not null primary key,
                usn integer not null,
                mtime_secs integer not null,
                val blob not null
            );
            create table decks (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                common blob not null,
                kind blob not null
            );
            create table deck_config (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null
            );
            create table notetypes (
                id integer primary key not null,
                name text not null collate unicase,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null
            );
            create table fields (
                ntid integer not null,
                ord integer not null,
                name text not null,
                config blob not null,
                primary key (ntid, ord)
            ) without rowid;
            create table templates (
                ntid integer not null,
                ord integer not null,
                name text not null,
                mtime_secs integer not null,
                usn integer not null,
                config blob not null,
                primary key (ntid, ord)
            ) without rowid;
            create table tags (
                tag text primary key not null collate unicase,
                usn integer not null,
                collapsed boolean not null,
                config blob null
            ) without rowid;
            create index ix_notes_guid on notes (guid);
            create index ix_cards_nid on cards (nid);
            create index ix_cards_did on cards (did);
            create index ix_revlog_cid on revlog (cid);
            """
        )
    }

    static func seedDefaults(_ db: SQLiteDB) throws {
        let now = Int64(Date().timeIntervalSince1970)
        let crt = now - (now % 86_400)
        try db.run(
            "insert into col (id, crt, mod, scm, ver, dty, usn, ls, conf, models, decks, dconf, tags) values (1, ?, ?, ?, 18, 0, 0, 0, '{}', '{}', '{}', '{}', '{}')",
            [.int(crt), .int(now * 1000), .int(now * 1000)]
        )
        try db.run(
            "insert into deck_config (id, name, mtime_secs, usn, config) values (1, ?, ?, 0, ?)",
            [.text("Default"), .int(now), .blob(CollectionSchema.defaultDeckConfigBlob())]
        )
        try db.run(
            "insert into decks (id, name, mtime_secs, usn, common, kind) values (1, ?, ?, 0, ?, ?)",
            [.text("Default"), .int(now), .blob(CollectionSchema.defaultDeckCommonBlob()), .blob(CollectionSchema.defaultDeckKindBlob())]
        )
        try insertConfig(db, key: "rollover", value: 4)
        try insertConfig(db, key: "collapseTime", value: 1200)
        try insertConfig(db, key: "newCardsIgnoreReviewLimit", value: false)
        try insertConfig(db, key: "applyAllParentLimits", value: false)
    }

    private static func insertConfig(_ db: SQLiteDB, key: String, value: Any) throws {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        try db.run(
            "insert into config (key, usn, mtime_secs, val) values (?, 0, 0, ?)",
            [.text(key), .blob(data)]
        )
    }
}

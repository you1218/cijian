import Foundation

struct ImportReport: Identifiable {
    var id = UUID()
    var addedNotes = 0
    var updatedNotes = 0
    var restoredNotes = 0
    var mediaFiles = 0

    var summary: String {
        L10n.t(
            "新增 \(addedNotes) 张，更新 \(updatedNotes) 张，恢复 \(restoredNotes) 张，媒体 \(mediaFiles) 个。",
            "Added \(addedNotes), updated \(updatedNotes), restored \(restoredNotes), media \(mediaFiles)."
        )
    }
}

extension CollectionStore {
    func mergePackage(from source: CollectionStore, mediaFiles: [(name: String, data: Data)], mediaFolder: URL) throws -> ImportReport {
        try begin()
        do {
            var report = ImportReport()
            let sourceToday = try source.schedulerTiming().today
            let localToday = try schedulerTiming().today
            let notetypeMap = try mergeNotetypes(from: source)
            let configMap = try mergeDeckConfigs(from: source)
            let deckMap = try mergeDecks(from: source, configMap: configMap)
            try mergeNotesAndCards(from: source, notetypeMap: notetypeMap, deckMap: deckMap, dayOffset: localToday - sourceToday, report: &report)
            try restoreStudyRecords(from: source, dayOffset: localToday - sourceToday)
            try commit()
            report.mediaFiles = try writeMedia(mediaFiles, to: mediaFolder)
            return report
        } catch {
            try? rollback()
            throw error
        }
    }

    func deleteDeck(deckID: Int64, clearRecords: Bool) throws {
        let name = try db.scalarText("select name from decks where id = ?", [.int(deckID)]) ?? ""
        guard !name.isEmpty, name != CollectionFactory.archiveDeckName else {
            throw AppError.message(L10n.t("找不到这个牌组", "Couldn't find this deck"))
        }
        let ids = try childDeckIDs(deckID: deckID, deckName: name).filter { $0 != (try archiveDeckID() ?? -1) }
        guard !ids.isEmpty else { return }
        try begin()
        do {
            if clearRecords {
                try purgeDecks(ids)
            } else {
                try archiveDecks(ids)
            }
            try commit()
        } catch {
            try? rollback()
            throw error
        }
    }

    private func mergeNotetypes(from source: CollectionStore) throws -> [Int64: Int64] {
        var map: [Int64: Int64] = [:]
        for row in try source.db.query("select id, name, mtime_secs, usn, config from notetypes") {
            let sourceID = row[0].int64
            let name = row[1].string
            if let existing = try db.query("select id from notetypes where name = ?", [.text(name)]).first {
                map[sourceID] = existing[0].int64
                continue
            }
            var targetID = sourceID
            if try db.scalarInt("select exists(select 1 from notetypes where id = ?)", [.int(targetID)]) == 1 {
                targetID = try nextID(table: "notetypes")
            }
            try db.run(
                "insert into notetypes (id, name, mtime_secs, usn, config) values (?, ?, ?, 0, ?)",
                [.int(targetID), .text(name), .int(row[2].int64), .blob(row[4].data)]
            )
            for field in try source.db.query("select ord, name, config from fields where ntid = ?", [.int(sourceID)]) {
                try db.run(
                    "insert into fields (ntid, ord, name, config) values (?, ?, ?, ?)",
                    [.int(targetID), .int(field[0].int64), .text(field[1].string), .blob(field[2].data)]
                )
            }
            for template in try source.db.query("select ord, name, mtime_secs, usn, config from templates where ntid = ?", [.int(sourceID)]) {
                try db.run(
                    "insert into templates (ntid, ord, name, mtime_secs, usn, config) values (?, ?, ?, ?, 0, ?)",
                    [.int(targetID), .int(template[0].int64), .text(template[1].string), .int(template[2].int64), .blob(template[4].data)]
                )
            }
            map[sourceID] = targetID
        }
        return map
    }

    private func mergeDeckConfigs(from source: CollectionStore) throws -> [Int64: Int64] {
        var map: [Int64: Int64] = [:]
        for row in try source.db.query("select id, name, mtime_secs, usn, config from deck_config") {
            let sourceID = row[0].int64
            if sourceID == 1, try db.scalarInt("select exists(select 1 from deck_config where id = 1)") == 1 {
                map[sourceID] = 1
                continue
            }
            let name = row[1].string
            if let existing = try db.query("select id from deck_config where name = ?", [.text(name)]).first {
                map[sourceID] = existing[0].int64
                continue
            }
            var targetID = sourceID
            if try db.scalarInt("select exists(select 1 from deck_config where id = ?)", [.int(targetID)]) == 1 {
                targetID = try nextID(table: "deck_config")
            }
            try db.run(
                "insert into deck_config (id, name, mtime_secs, usn, config) values (?, ?, ?, 0, ?)",
                [.int(targetID), .text(name), .int(row[2].int64), .blob(row[4].data)]
            )
            map[sourceID] = targetID
        }
        return map
    }

    private func mergeDecks(from source: CollectionStore, configMap: [Int64: Int64]) throws -> [Int64: Int64] {
        var map: [Int64: Int64] = [:]
        let sourceDecks = try source.db.query("select id, name, mtime_secs, common, kind from decks order by name")
        for row in sourceDecks {
            let sourceID = row[0].int64
            var name = row[1].string
            if name == CollectionFactory.archiveDeckName { continue }
            let sourceGUIDs = try source.noteGUIDs(deckID: sourceID, deckName: name)
            if sourceID == 1, sourceGUIDs.isEmpty { 
                map[sourceID] = 1
                continue
            }
            if let existing = try db.query("select id, name from decks where name = ?", [.text(name)]).first {
                let localID = existing[0].int64
                let localGUIDs = try noteGUIDs(deckID: localID, deckName: name)
                let knownGUIDs = try allNoteGUIDs()
                if localGUIDs.isEmpty || !localGUIDs.isDisjoint(with: sourceGUIDs) || sourceGUIDs.isSubset(of: knownGUIDs) {
                    map[sourceID] = localID
                    continue
                }
                name = try uniqueDeckName(name)
            }
            var targetID = sourceID
            if try db.scalarInt("select exists(select 1 from decks where id = ?)", [.int(targetID)]) == 1 {
                targetID = try nextID(table: "decks")
            }
            var kind = row[4].data
            if let configID = CollectionSchema.deckConfigID(kind: kind), let mapped = configMap[configID] {
                kind = CollectionSchema.settingDeckConfigID(kind, configID: mapped)
            }
            try db.run(
                "insert into decks (id, name, mtime_secs, usn, common, kind) values (?, ?, ?, 0, ?, ?)",
                [.int(targetID), .text(name), .int(row[2].int64), .blob(row[3].data), .blob(kind)]
            )
            map[sourceID] = targetID
        }
        return map
    }

    private func mergeNotesAndCards(
        from source: CollectionStore,
        notetypeMap: [Int64: Int64],
        deckMap: [Int64: Int64],
        dayOffset: Int,
        report: inout ImportReport
    ) throws {
        let archiveID = try archiveDeckID()
        for note in try source.db.query("select id, guid, mid, mod, tags, flds, sfld, csum, flags, data from notes") {
            let guid = note[1].string
            let sourceNoteID = note[0].int64
            let mappedType = notetypeMap[note[2].int64] ?? note[2].int64
            if let local = try db.query("select id from notes where guid = ?", [.text(guid)]).first {
                let localNoteID = local[0].int64
                try db.run(
                    "update notes set mid = ?, tags = ?, flds = ?, sfld = ?, csum = ?, flags = ?, data = ?, mod = ? where id = ?",
                    [
                        .int(mappedType), .text(note[4].string), .text(note[5].string), .int(note[6].int64),
                        .int(note[7].int64), .int(note[8].int64), .text(note[9].string),
                        .int(Int64(Date().timeIntervalSince1970)), .int(localNoteID)
                    ]
                )
                let restored = try restoreArchivedCards(noteID: localNoteID, archiveID: archiveID, source: source, sourceNoteID: sourceNoteID, deckMap: deckMap)
                if restored {
                    report.restoredNotes += 1
                } else {
                    report.updatedNotes += 1
                }
                try ensureCards(for: localNoteID, source: source, sourceNoteID: sourceNoteID, deckMap: deckMap, dayOffset: dayOffset)
                continue
            }
            var targetNoteID = sourceNoteID
            if try db.scalarInt("select exists(select 1 from notes where id = ?)", [.int(targetNoteID)]) == 1 {
                targetNoteID = try nextID(table: "notes")
            }
            try db.run(
                "insert into notes (id, guid, mid, mod, usn, tags, flds, sfld, csum, flags, data) values (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)",
                [
                    .int(targetNoteID), .text(guid), .int(mappedType), .int(note[3].int64),
                    .text(note[4].string), .text(note[5].string), .int(note[6].int64),
                    .int(note[7].int64), .int(note[8].int64), .text(note[9].string)
                ]
            )
            try insertCards(for: targetNoteID, source: source, sourceNoteID: sourceNoteID, deckMap: deckMap, dayOffset: dayOffset)
            report.addedNotes += 1
        }
    }

    private func restoreStudyRecords(from source: CollectionStore, dayOffset: Int) throws {
        for note in try source.db.query("select id, guid from notes") {
            let sourceNoteID = note[0].int64
            guard let localNote = try db.query("select id from notes where guid = ?", [.text(note[1].string)]).first else { continue }
            let localNoteID = localNote[0].int64
            for card in try source.db.query(
                "select id, did, ord, type, queue, due, ivl, factor, reps, lapses, left, odue, odid, flags, data from cards where nid = ?",
                [.int(sourceNoteID)]
            ) {
                guard let localCard = try db.query(
                    "select id, reps from cards where nid = ? and ord = ?",
                    [.int(localNoteID), .int(card[2].int64)]
                ).first else { continue }
                let localCardID = localCard[0].int64
                let sourceCardID = card[0].int64
                let sourceReviews = try source.db.scalarInt("select count() from revlog where cid = ?", [.int(sourceCardID)])
                let localReviews = try db.scalarInt("select count() from revlog where cid = ?", [.int(localCardID)])
                let sourceHasStudy = card[8].int64 > 0 || sourceReviews > 0
                let localHasStudy = localCard[1].int64 > 0 || localReviews > 0
                if !localHasStudy && sourceHasStudy {
                    let remapped = remappedImportedCard(card, dayOffset: dayOffset)
                    try db.run(
                        """
                        update cards set type = ?, queue = ?, due = ?, ivl = ?, factor = ?, reps = ?, lapses = ?, left = ?, odue = ?, odid = ?, flags = ?, data = ?, mod = ?
                        where id = ?
                        """,
                        [
                            .int(remapped[3].int64), .int(remapped[4].int64), .int(remapped[5].int64), .int(remapped[6].int64),
                            .int(remapped[7].int64), .int(remapped[8].int64), .int(remapped[9].int64), .int(remapped[10].int64),
                            .int(remapped[11].int64), .int(remapped[12].int64), .int(remapped[13].int64), .text(remapped[14].string),
                            .int(Int64(Date().timeIntervalSince1970)), .int(localCardID)
                        ]
                    )
                }
                if sourceReviews > 0 {
                    try copyRevlog(from: source, sourceCardID: sourceCardID, to: localCardID)
                }
            }
        }
    }

    private func copyRevlog(from source: CollectionStore, sourceCardID: Int64, to cardID: Int64) throws {
        for row in try source.db.query(
            "select id, ease, ivl, lastIvl, factor, time, type from revlog where cid = ?",
            [.int(sourceCardID)]
        ) {
            let reviewID = row[0].int64
            if let existing = try db.query("select cid from revlog where id = ?", [.int(reviewID)]).first {
                if existing[0].int64 == cardID { continue }
                if try revlogAlreadyCopied(cardID: cardID, row: row) { continue }
                try insertRevlog(id: try nextReviewID(), cardID: cardID, row: row)
                continue
            }
            try insertRevlog(id: reviewID, cardID: cardID, row: row)
        }
    }

    private func revlogAlreadyCopied(cardID: Int64, row: [SQLiteValue]) throws -> Bool {
        try db.scalarInt(
            """
            select exists(
                select 1 from revlog
                where cid = ? and ease = ? and ivl = ? and lastIvl = ? and factor = ? and time = ? and type = ?
            )
            """,
            [
                .int(cardID), .int(row[1].int64), .int(row[2].int64), .int(row[3].int64),
                .int(row[4].int64), .int(row[5].int64), .int(row[6].int64)
            ]
        ) == 1
    }

    private func insertRevlog(id: Int64, cardID: Int64, row: [SQLiteValue]) throws {
        try db.run(
            "insert into revlog (id, cid, usn, ease, ivl, lastIvl, factor, time, type) values (?, ?, 0, ?, ?, ?, ?, ?, ?)",
            [
                .int(id), .int(cardID), .int(row[1].int64), .int(row[2].int64), .int(row[3].int64),
                .int(row[4].int64), .int(row[5].int64), .int(row[6].int64)
            ]
        )
    }

    private func nextReviewID() throws -> Int64 {
        let current = try db.scalarInt("select coalesce(max(id), 0) from revlog")
        return max(current + 1, Int64(Date().timeIntervalSince1970 * 1000))
    }

    private func restoreArchivedCards(
        noteID: Int64,
        archiveID: Int64?,
        source: CollectionStore,
        sourceNoteID: Int64,
        deckMap: [Int64: Int64]
    ) throws -> Bool {
        guard let archiveID else { return false }
        let archived = try db.query("select id, ord, odid from cards where nid = ? and did = ?", [.int(noteID), .int(archiveID)])
        guard !archived.isEmpty else { return false }
        for card in archived {
            let originalDeck = card[2].int64
            let restoredDeck: Int64
            if originalDeck != 0, try db.scalarInt("select exists(select 1 from decks where id = ?)", [.int(originalDeck)]) == 1 {
                restoredDeck = originalDeck
            } else if let sourceDeck = try source.db.query("select did from cards where nid = ? and ord = ?", [.int(sourceNoteID), .int(card[1].int64)]).first {
                restoredDeck = deckMap[sourceDeck[0].int64] ?? 1
            } else {
                restoredDeck = 1
            }
            try db.run("update cards set did = ?, odid = 0 where id = ?", [.int(restoredDeck), .int(card[0].int64)])
        }
        return true
    }

    private func ensureCards(
        for noteID: Int64,
        source: CollectionStore,
        sourceNoteID: Int64,
        deckMap: [Int64: Int64],
        dayOffset: Int
    ) throws {
        let existingOrds = Set(try db.query("select ord from cards where nid = ?", [.int(noteID)]).map { $0[0].int64 })
        for card in try source.db.query(
            "select id, did, ord, type, queue, due, ivl, factor, reps, lapses, left, odue, odid, flags, data from cards where nid = ?",
            [.int(sourceNoteID)]
        ) where !existingOrds.contains(card[2].int64) {
            try insertCard(card, noteID: noteID, deckMap: deckMap, dayOffset: dayOffset)
        }
    }

    private func insertCards(for noteID: Int64, source: CollectionStore, sourceNoteID: Int64, deckMap: [Int64: Int64], dayOffset: Int) throws {
        for card in try source.db.query(
            "select id, did, ord, type, queue, due, ivl, factor, reps, lapses, left, odue, odid, flags, data from cards where nid = ?",
            [.int(sourceNoteID)]
        ) {
            try insertCard(card, noteID: noteID, deckMap: deckMap, dayOffset: dayOffset)
        }
    }

    /// Review and day-learning due values are day numbers in the source collection.
    /// Shift them so the same cards stay due on the same study day after import.
    private func remappedImportedCard(_ card: [SQLiteValue], dayOffset: Int) -> [SQLiteValue] {
        var copy = card
        let queue = card[4].int64
        let type = card[3].int64
        let dayBased = queue == 2 || queue == 3 || ((queue == -2 || queue == -3) && (type == 2 || type == 3))
        if dayBased {
            copy[5] = .int(card[5].int64 + Int64(dayOffset))
        }
        if card[12].int64 != 0, type == 2 || type == 3 {
            copy[11] = .int(card[11].int64 + Int64(dayOffset))
        }
        return copy
    }

    private func insertCard(_ card: [SQLiteValue], noteID: Int64, deckMap: [Int64: Int64], dayOffset: Int) throws {
        var cardID = card[0].int64
        if try db.scalarInt("select exists(select 1 from cards where id = ?)", [.int(cardID)]) == 1 {
            cardID = try nextID(table: "cards")
        }
        let deckID = deckMap[card[1].int64] ?? 1
        let now = Int64(Date().timeIntervalSince1970)
        let remapped = remappedImportedCard(card, dayOffset: dayOffset)
        try db.run(
            """
            insert into cards (id, nid, did, ord, mod, usn, type, queue, due, ivl, factor, reps, lapses, left, odue, odid, flags, data)
            values (?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .int(cardID), .int(noteID), .int(deckID), .int(remapped[2].int64), .int(now),
                .int(remapped[3].int64), .int(remapped[4].int64), .int(remapped[5].int64), .int(remapped[6].int64),
                .int(remapped[7].int64), .int(remapped[8].int64), .int(remapped[9].int64), .int(remapped[10].int64),
                .int(remapped[11].int64), .int(remapped[12].int64), .int(remapped[13].int64), .text(remapped[14].string)
            ]
        )
    }

    private func archiveDecks(_ ids: [Int64]) throws {
        let archiveID = try ensureArchiveDeck()
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let args = ids.map { SQLiteValue.int($0) }
        try db.run(
            "update cards set odid = did, did = ? where did in (\(placeholders))",
            [.int(archiveID)] + args
        )
        try db.run("delete from decks where id in (\(placeholders))", args)
        try touchCollection()
    }

    private func purgeDecks(_ ids: [Int64]) throws {
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let args = ids.map { SQLiteValue.int($0) }
        let cardIDs = try db.query("select id, nid from cards where did in (\(placeholders))", args)
        for card in cardIDs {
            try db.run("delete from revlog where cid = ?", [.int(card[0].int64)])
            try db.run("delete from cards where id = ?", [.int(card[0].int64)])
            let remaining = try db.scalarInt("select count() from cards where nid = ?", [.int(card[1].int64)])
            if remaining == 0 {
                try db.run("delete from notes where id = ?", [.int(card[1].int64)])
            }
        }
        try db.run("delete from decks where id in (\(placeholders))", args)
        try touchCollection()
    }

    private func ensureArchiveDeck() throws -> Int64 {
        if let id = try archiveDeckID() { return id }
        let id = try nextID(table: "decks")
        let now = Int64(Date().timeIntervalSince1970)
        try db.run(
            "insert into decks (id, name, mtime_secs, usn, common, kind) values (?, ?, ?, 0, ?, ?)",
            [.int(id), .text(CollectionFactory.archiveDeckName), .int(now), .blob(CollectionSchema.defaultDeckCommonBlob()), .blob(CollectionSchema.defaultDeckKindBlob())]
        )
        return id
    }

    private func noteGUIDs(deckID: Int64, deckName: String) throws -> Set<String> {
        let ids = try childDeckIDs(deckID: deckID, deckName: deckName)
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let rows = try db.query(
            "select distinct notes.guid from notes join cards on cards.nid = notes.id where cards.did in (\(placeholders))",
            ids.map { SQLiteValue.int($0) }
        )
        return Set(rows.map { $0[0].string })
    }

    private func allNoteGUIDs() throws -> Set<String> {
        Set(try db.query("select guid from notes").map { $0[0].string })
    }

    private func uniqueDeckName(_ name: String) throws -> String {
        var index = 2
        var candidate = "\(name) (\(index))"
        while try db.scalarInt("select exists(select 1 from decks where name = ?)", [.text(candidate)]) == 1 {
            index += 1
            candidate = "\(name) (\(index))"
        }
        return candidate
    }

    private func nextID(table: String) throws -> Int64 {
        let current = try db.scalarInt("select coalesce(max(id), 0) from \(table)")
        return max(current + 1, Int64(Date().timeIntervalSince1970 * 1000))
    }

    private func writeMedia(_ files: [(name: String, data: Data)], to folder: URL) throws -> Int {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var written = 0
        for file in files {
            guard !file.name.contains("/"), !file.name.contains("..") else { continue }
            let dest = folder.appendingPathComponent(file.name)
            try file.data.write(to: dest, options: .atomic)
            written += 1
        }
        return written
    }

    private func touchCollection() throws {
        try db.run("update col set mod = ?", [.int(Int64(Date().timeIntervalSince1970 * 1000))])
    }
}

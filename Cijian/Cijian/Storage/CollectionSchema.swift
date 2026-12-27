import Foundation

enum CollectionSchema {
    struct NotetypeInfo {
        var css: String
        var isCloze: Bool
    }

    struct TemplateInfo {
        var question: String
        var answer: String
    }

    static func notetypeConfig(_ blob: Data) -> NotetypeInfo {
        var reader = ProtobufReader(blob)
        var info = NotetypeInfo(css: "", isCloze: false)
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 0):
                info.isCloze = (reader.readVarint() ?? 0) == 1
            case (3, 2):
                info.css = reader.readString() ?? ""
            default:
                reader.skip(wire: field.wire)
            }
        }
        return info
    }

    static func templateConfig(_ blob: Data) -> TemplateInfo {
        var reader = ProtobufReader(blob)
        var info = TemplateInfo(question: "{{Front}}", answer: "{{FrontSide}}<hr id=answer>{{Back}}")
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 2):
                info.question = reader.readString() ?? info.question
            case (2, 2):
                info.answer = reader.readString() ?? info.answer
            default:
                reader.skip(wire: field.wire)
            }
        }
        return info
    }

    static func isDeckCollapsed(_ blob: Data) -> Bool {
        parseDeckCommon(blob).collapsed
    }

    struct DeckCommonState {
        var collapsed = false
        var browserCollapsed = false
        var lastDayStudied = 0
        var newStudied = 0
        var reviewStudied = 0
        var learningStudied = 0
        var millisecondsStudied = 0
        var planDay = 0
        var todayNewLimit = 0
        var todayReviewLimit = 0
        var todayPlanReady = false
        var other = Data()
    }

    static func parseDeckCommon(_ blob: Data) -> DeckCommonState {
        var reader = ProtobufReader(blob)
        var state = DeckCommonState()
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 0): state.collapsed = (reader.readVarint() ?? 0) != 0
            case (2, 0): state.browserCollapsed = (reader.readVarint() ?? 0) != 0
            case (3, 0): state.lastDayStudied = Int(reader.readVarint() ?? 0)
            case (4, 0): state.newStudied = Int(Int64(bitPattern: reader.readVarint() ?? 0))
            case (5, 0): state.reviewStudied = Int(Int64(bitPattern: reader.readVarint() ?? 0))
            case (6, 0): state.learningStudied = Int(Int64(bitPattern: reader.readVarint() ?? 0))
            case (7, 0): state.millisecondsStudied = Int(reader.readVarint() ?? 0)
            case (8, 0): state.planDay = Int(reader.readVarint() ?? 0)
            case (9, 0): state.todayNewLimit = Int(reader.readVarint() ?? 0)
            case (10, 0): state.todayReviewLimit = Int(reader.readVarint() ?? 0)
            case (11, 0): state.todayPlanReady = (reader.readVarint() ?? 0) != 0
            case (255, 2): state.other = reader.readBytes() ?? Data()
            default: reader.skip(wire: field.wire)
            }
        }
        return state
    }

    static func encodeDeckCommon(_ state: DeckCommonState) -> Data {
        var writer = ProtobufWriter()
        writer.writeBool(1, state.collapsed)
        writer.writeBool(2, state.browserCollapsed)
        writer.writeUInt(3, UInt64(max(0, state.lastDayStudied)))
        writer.writeInt64(4, Int64(state.newStudied))
        writer.writeInt64(5, Int64(state.reviewStudied))
        writer.writeInt64(6, Int64(state.learningStudied))
        writer.writeUInt(7, UInt64(max(0, state.millisecondsStudied)))
        if state.todayPlanReady {
            writer.writeUIntAllowingZero(8, UInt64(max(0, state.planDay)))
            writer.writeUIntAllowingZero(9, UInt64(max(0, state.todayNewLimit)))
            writer.writeUIntAllowingZero(10, UInt64(max(0, state.todayReviewLimit)))
            writer.writeBool(11, true)
        }
        writer.writeBytes(255, state.other)
        return writer.data
    }

    static func settingDeckExtend(_ blob: Data, extendNew: Int?, extendRev: Int?) -> Data {
        let kind = deckKind(blob)
        var deck: [String: Any] = [
            "conf": kind.configID,
            "extendNew": extendNew ?? kind.extendNew,
            "extendRev": extendRev ?? kind.extendRev,
            "desc": kind.description,
            "dyn": kind.filtered ? 1 : 0
        ]
        if kind.markdown { deck["md"] = true }
        return encodeDeckKind(deck)
    }

    static func settingDeckConfigID(_ blob: Data, configID: Int64) -> Data {
        let kind = deckKind(blob)
        var deck: [String: Any] = [
            "conf": configID,
            "extendNew": kind.extendNew,
            "extendRev": kind.extendRev,
            "desc": kind.description,
            "dyn": kind.filtered ? 1 : 0
        ]
        if kind.markdown { deck["md"] = true }
        return encodeDeckKind(deck)
    }

    static func isFilteredDeck(_ blob: Data) -> Bool {
        deckKind(blob).filtered
    }

    static func settingDailyLimits(_ blob: Data, newPerDay: Int, reviewsPerDay: Int) -> Data {
        var reader = ProtobufReader(blob)
        var writer = ProtobufWriter()
        while !reader.isAtEnd {
            let start = reader.offset
            guard let field = reader.nextField() else { break }
            reader.skip(wire: field.wire)
            if field.number == 9 || field.number == 10 { continue }
            writer.appendRaw(blob.subdata(in: start..<reader.offset))
        }
        writer.writeUIntAllowingZero(9, UInt64(max(0, newPerDay)))
        writer.writeUIntAllowingZero(10, UInt64(max(0, reviewsPerDay)))
        return writer.data
    }

    static func deckConfigID(kind: Data) -> Int64? {
        var reader = ProtobufReader(kind)
        while let field = reader.nextField() {
            if field.number == 1, field.wire == 2, let nested = reader.readBytes() {
                var inner = ProtobufReader(nested)
                while let item = inner.nextField() {
                    if item.number == 1, item.wire == 0 {
                        return Int64(bitPattern: inner.readVarint() ?? 1)
                    }
                    inner.skip(wire: item.wire)
                }
                return 1
            }
            reader.skip(wire: field.wire)
        }
        return 1
    }

    static func fillLimits(_ blob: Data, into limits: inout DeckLimits) {
        var reader = ProtobufReader(blob)
        while let field = reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 5):
                if let value = reader.readFloat() { limits.learnSteps.append(Double(value)) }
            case (1, 2):
                limits.learnSteps.append(contentsOf: readPackedFloats(&reader))
            case (2, 5):
                if let value = reader.readFloat() { limits.relearnSteps.append(Double(value)) }
            case (2, 2):
                limits.relearnSteps.append(contentsOf: readPackedFloats(&reader))
            case (9, 0):
                limits.newPerDay = Int(reader.readVarint() ?? 20)
            case (10, 0):
                limits.reviewsPerDay = Int(reader.readVarint() ?? 200)
            case (11, 5):
                if let value = reader.readFloat() { limits.initialEase = Int((value * 1000).rounded()) }
            case (12, 5):
                if let value = reader.readFloat() { limits.easyMultiplier = Double(value) }
            case (13, 5):
                if let value = reader.readFloat() { limits.hardMultiplier = Double(value) }
            case (14, 5):
                if let value = reader.readFloat() { limits.lapseMultiplier = Double(value) }
            case (15, 5):
                if let value = reader.readFloat() { limits.intervalMultiplier = Double(value) }
            case (16, 0):
                limits.maxInterval = Int(reader.readVarint() ?? 36500)
            case (17, 0):
                limits.minLapseInterval = Int(reader.readVarint() ?? 1)
            case (18, 0):
                limits.graduatingGood = Int(reader.readVarint() ?? 1)
            case (19, 0):
                limits.graduatingEasy = Int(reader.readVarint() ?? 4)
            default:
                reader.skip(wire: field.wire)
            }
        }
        if limits.learnSteps.count > 2 {
            // The defaults were seeded, then real packed values appended.
            limits.learnSteps.removeFirst(2)
        }
        if limits.relearnSteps.count > 1 {
            limits.relearnSteps.removeFirst()
        }
        if limits.learnSteps.isEmpty { limits.learnSteps = [1, 10] }
        if limits.relearnSteps.isEmpty { limits.relearnSteps = [10] }
    }

    static func applyNotetype(db: SQLiteDB, model: [String: Any]) throws {
        let id = intValue(model["id"] ?? 0)
        let mtime = intValue(model["mod"] ?? 0)
        if let existing = try db.query("select mtime_secs from notetypes where id = ?", [.int(id)]).first,
           existing[0].int64 > mtime {
            return
        }
        let config = encodeNotetypeConfig(model)
        try db.run("delete from fields where ntid = ?", [.int(id)])
        try db.run("delete from templates where ntid = ?", [.int(id)])
        try db.run(
            "insert or replace into notetypes (id, name, mtime_secs, usn, config) values (?, ?, ?, ?, ?)",
            [.int(id), .text(model["name"] as? String ?? "未命名"), .int(mtime), .int(intValue(model["usn"] ?? 0)), .blob(config)]
        )
        for (index, field) in (model["flds"] as? [[String: Any]] ?? []).enumerated() {
            try db.run(
                "insert into fields (ntid, ord, name, config) values (?, ?, ?, ?)",
                [.int(id), .int(Int64(index)), .text(field["name"] as? String ?? "字段"), .blob(encodeFieldConfig(field))]
            )
        }
        for (index, template) in (model["tmpls"] as? [[String: Any]] ?? []).enumerated() {
            try db.run(
                "insert into templates (ntid, ord, name, mtime_secs, usn, config) values (?, ?, ?, ?, ?, ?)",
                [
                    .int(id), .int(Int64(index)), .text(template["name"] as? String ?? "卡片"),
                    .int(mtime), .int(intValue(model["usn"] ?? 0)), .blob(encodeTemplateConfig(template))
                ]
            )
        }
    }

    static func applyDeck(db: SQLiteDB, deck: [String: Any]) throws {
        let id = intValue(deck["id"] ?? 0)
        let mtime = intValue(deck["mod"] ?? 0)
        if let existing = try db.query("select mtime_secs from decks where id = ?", [.int(id)]).first,
           existing[0].int64 > mtime {
            return
        }
        let name = (deck["name"] as? String ?? "牌组").replacingOccurrences(of: "::", with: "\u{1f}")
        var common = encodeDeckCommon(deck)
        if let existing = try db.query("select common from decks where id = ?", [.int(id)]).first {
            var merged = parseDeckCommon(common)
            let previous = parseDeckCommon(existing[0].data)
            if merged.other.isEmpty { merged.other = previous.other }
            if !merged.todayPlanReady {
                merged.planDay = previous.planDay
                merged.todayNewLimit = previous.todayNewLimit
                merged.todayReviewLimit = previous.todayReviewLimit
                merged.todayPlanReady = previous.todayPlanReady
            }
            common = encodeDeckCommon(merged)
        }
        try db.run(
            "insert or replace into decks (id, name, mtime_secs, usn, common, kind) values (?, ?, ?, ?, ?, ?)",
            [
                .int(id), .text(name), .int(mtime), .int(intValue(deck["usn"] ?? 0)),
                .blob(common), .blob(encodeDeckKind(deck))
            ]
        )
    }

    static func applyDeckConfig(db: SQLiteDB, config: [String: Any]) throws {
        let id = intValue(config["id"] ?? 0)
        let mtime = intValue(config["mod"] ?? 0)
        if let existing = try db.query("select mtime_secs from deck_config where id = ?", [.int(id)]).first,
           existing[0].int64 > mtime {
            return
        }
        try db.run(
            "insert or replace into deck_config (id, name, mtime_secs, usn, config) values (?, ?, ?, ?, ?)",
            [
                .int(id), .text(config["name"] as? String ?? "默认"), .int(mtime),
                .int(intValue(config["usn"] ?? 0)), .blob(encodeDeckConfig(config))
            ]
        )
    }

    // MARK: - Decode helpers

    private static func readPackedFloats(_ reader: inout ProtobufReader) -> [Double] {
        guard let bytes = reader.readBytes() else { return [] }
        var values: [Double] = []
        var offset = 0
        while offset + 4 <= bytes.count {
            let bits = bytes.subdata(in: offset..<(offset + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            values.append(Double(Float(bitPattern: UInt32(littleEndian: bits))))
            offset += 4
        }
        return values
    }

    private static func deckKind(_ blob: Data) -> (filtered: Bool, configID: Int64, description: String, extendNew: Int, extendRev: Int, markdown: Bool) {
        var reader = ProtobufReader(blob)
        while let field = reader.nextField() {
            if field.number == 2, field.wire == 2 {
                return (true, 1, "", 0, 0, false)
            }
            if field.number == 1, field.wire == 2, let nested = reader.readBytes() {
                var inner = ProtobufReader(nested)
                var configID: Int64 = 1
                var description = ""
                var extendNew = 0
                var extendRev = 0
                var markdown = false
                while let item = inner.nextField() {
                    switch (item.number, item.wire) {
                    case (1, 0): configID = Int64(bitPattern: inner.readVarint() ?? 1)
                    case (2, 0): extendNew = Int(inner.readVarint() ?? 0)
                    case (3, 0): extendRev = Int(inner.readVarint() ?? 0)
                    case (4, 2): description = inner.readString() ?? ""
                    case (5, 0): markdown = (inner.readVarint() ?? 0) != 0
                    default: inner.skip(wire: item.wire)
                    }
                }
                return (false, configID == 0 ? 1 : configID, description, extendNew, extendRev, markdown)
            }
            reader.skip(wire: field.wire)
        }
        return (false, 1, "", 0, 10, false)
    }

    // MARK: - Encode helpers

    private static func encodeNotetypeConfig(_ model: [String: Any]) -> Data {
        var writer = ProtobufWriter()
        writer.writeUInt(1, UInt64(intValue(model["type"] ?? 0)))
        writer.writeUInt(2, UInt64(intValue(model["sortf"] ?? 0)))
        writer.writeString(3, model["css"] as? String ?? "")
        writer.writeString(5, model["latexPre"] as? String ?? "")
        writer.writeString(6, model["latexPost"] as? String ?? "")
        if (model["latexsvg"] as? Bool) == true { writer.writeBool(7, true) }
        return writer.data
    }

    private static func encodeFieldConfig(_ field: [String: Any]) -> Data {
        var writer = ProtobufWriter()
        writer.writeString(3, field["font"] as? String ?? "Arial")
        writer.writeUInt(4, UInt64(intValue(field["size"] ?? 20)))
        return writer.data
    }

    private static func encodeTemplateConfig(_ template: [String: Any]) -> Data {
        var writer = ProtobufWriter()
        writer.writeString(1, template["qfmt"] as? String ?? "{{Front}}")
        writer.writeString(2, template["afmt"] as? String ?? "{{Back}}")
        writer.writeString(3, template["bqfmt"] as? String ?? "")
        writer.writeString(4, template["bafmt"] as? String ?? "")
        return writer.data
    }

    private static func encodeDeckCommon(_ deck: [String: Any]) -> Data {
        var state = DeckCommonState()
        state.collapsed = (deck["collapsed"] as? Bool) ?? false
        state.browserCollapsed = (deck["browserCollapsed"] as? Bool) ?? false
        let newToday = todayPair(deck["newToday"])
        let revToday = todayPair(deck["revToday"])
        let lrnToday = todayPair(deck["lrnToday"])
        let timeToday = todayPair(deck["timeToday"])
        state.lastDayStudied = max(newToday.day, revToday.day, lrnToday.day, timeToday.day)
        state.newStudied = newToday.amount
        state.reviewStudied = revToday.amount
        state.learningStudied = lrnToday.amount
        state.millisecondsStudied = timeToday.amount
        state.planDay = Int(intValue(deck["planDay"] ?? 0))
        state.todayNewLimit = Int(intValue(deck["todayNewLimit"] ?? 0))
        state.todayReviewLimit = Int(intValue(deck["todayReviewLimit"] ?? 0))
        state.todayPlanReady = (deck["todayPlanReady"] as? Bool) ?? false
        return encodeDeckCommon(state)
    }

    private static func todayPair(_ value: Any?) -> (day: Int, amount: Int) {
        let items = value as? [Any] ?? []
        guard items.count >= 2 else { return (0, 0) }
        return (Int(intValue(items[0])), Int(intValue(items[1])))
    }

    private static func encodeDeckKind(_ deck: [String: Any]) -> Data {
        var normal = ProtobufWriter()
        normal.writeInt64(1, intValue(deck["conf"] ?? 1))
        normal.writeUInt(2, UInt64(max(0, intValue(deck["extendNew"] ?? 0))))
        normal.writeUInt(3, UInt64(max(0, intValue(deck["extendRev"] ?? 0))))
        normal.writeString(4, deck["desc"] as? String ?? "")
        if (deck["md"] as? Bool) == true { normal.writeBool(5, true) }
        var kind = ProtobufWriter()
        if intValue(deck["dyn"] ?? 0) == 1 {
            var filtered = ProtobufWriter()
            filtered.writeBool(1, true)
            kind.writeMessage(2, filtered.data)
        } else {
            kind.writeMessage(1, normal.data)
        }
        return kind.data
    }

    private static func encodeDeckConfig(_ config: [String: Any]) -> Data {
        let new = config["new"] as? [String: Any] ?? [:]
        let rev = config["rev"] as? [String: Any] ?? [:]
        let lapse = config["lapse"] as? [String: Any] ?? [:]
        var writer = ProtobufWriter()
        let delays = (new["delays"] as? [Any] ?? [1, 10]).map { Float(doubleValue($0)) }
        let relearn = (lapse["delays"] as? [Any] ?? [10]).map { Float(doubleValue($0)) }
        writer.writePackedFloats(1, delays)
        writer.writePackedFloats(2, relearn)
        writer.writeUInt(9, UInt64(intValue(new["perDay"] ?? 20)))
        writer.writeUInt(10, UInt64(intValue(rev["perDay"] ?? 200)))
        writer.writeFloat(11, Float(intValue(new["initialFactor"] ?? 2500)) / 1000)
        writer.writeFloat(12, Float(doubleValue(rev["ease4"] ?? 1.3)))
        writer.writeFloat(13, Float(doubleValue(rev["hardFactor"] ?? 1.2)))
        writer.writeFloat(14, Float(doubleValue(lapse["mult"] ?? 0)))
        writer.writeFloat(15, Float(doubleValue(rev["ivlFct"] ?? 1)))
        writer.writeUInt(16, UInt64(intValue(rev["maxIvl"] ?? 36500)))
        writer.writeUInt(17, UInt64(intValue(lapse["minInt"] ?? 1)))
        let ints = new["ints"] as? [Any] ?? [1, 4]
        writer.writeUInt(18, UInt64(intValue(ints.first ?? 1)))
        writer.writeUInt(19, UInt64(ints.count > 1 ? intValue(ints[1]) : 4))
        return writer.data
    }

    static func defaultDeckCommonBlob() -> Data {
        encodeDeckCommon(DeckCommonState())
    }

    static func defaultDeckKindBlob(configID: Int64 = 1) -> Data {
        encodeDeckKind(["conf": configID, "extendNew": 0, "extendRev": 0, "desc": "", "dyn": 0])
    }

    static func defaultDeckConfigBlob() -> Data {
        encodeDeckConfig([
            "new": ["delays": [1, 10], "initialFactor": 2500, "ints": [1, 4], "perDay": 20],
            "rev": ["ease4": 1.3, "ivlFct": 1, "maxIvl": 36500, "perDay": 200, "hardFactor": 1.2],
            "lapse": ["delays": [10], "minInt": 1, "mult": 0]
        ])
    }

    private static func doubleValue(_ value: Any) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let text = value as? String { return Double(text) ?? 0 }
        return 0
    }
}

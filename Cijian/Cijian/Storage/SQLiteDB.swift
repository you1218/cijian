import Foundation

final class SQLiteDB {
    private var db: OpaquePointer?

    init(path: String, createIfNeeded: Bool = false) throws {
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if createIfNeeded {
            flags |= SQLITE_OPEN_CREATE
        }
        if sqlite3_open_v2(path, &db, flags, nil) != SQLITE_OK {
            throw AppError.message(L10n.t("无法打开词库文件", "Couldn't open the collection file"))
        }
        sqlite3_busy_timeout(db, 30000)
        try registerUnicase()
    }

    deinit {
        close()
    }

    func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? L10n.t("SQL 执行失败", "SQL execution failed")
            sqlite3_free(error)
            throw AppError.message(message)
        }
    }

    func scalarInt(_ sql: String, _ args: [SQLiteValue] = []) throws -> Int64 {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(stmt, 0)
    }

    func scalarText(_ sql: String, _ args: [SQLiteValue] = []) throws -> String? {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, 0)
    }

    func query(_ sql: String, _ args: [SQLiteValue] = []) throws -> [[SQLiteValue]] {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        var rows: [[SQLiteValue]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let count = Int(sqlite3_column_count(stmt))
            var row: [SQLiteValue] = []
            row.reserveCapacity(count)
            for index in 0..<count {
                row.append(columnValue(stmt, Int32(index)))
            }
            rows.append(row)
        }
        return rows
    }

    func run(_ sql: String, _ args: [SQLiteValue] = []) throws {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        let step = sqlite3_step(stmt)
        guard step == SQLITE_DONE || step == SQLITE_ROW else {
            throw AppError.message(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func prepare(_ sql: String, _ args: [SQLiteValue]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw AppError.message(String(cString: sqlite3_errmsg(db)))
        }
        for (index, arg) in args.enumerated() {
            let i = Int32(index + 1)
            switch arg {
            case .null:
                sqlite3_bind_null(stmt, i)
            case .int(let value):
                sqlite3_bind_int64(stmt, i, value)
            case .double(let value):
                sqlite3_bind_double(stmt, i, value)
            case .text(let value):
                sqlite3_bind_text(stmt, i, value, -1, SQLITE_TRANSIENT)
            case .blob(let value):
                value.withUnsafeBytes { raw in
                    _ = sqlite3_bind_blob(stmt, i, raw.baseAddress, Int32(value.count), SQLITE_TRANSIENT)
                }
            }
        }
        return stmt
    }

    private func columnValue(_ stmt: OpaquePointer, _ index: Int32) -> SQLiteValue {
        switch sqlite3_column_type(stmt, index) {
        case SQLITE_INTEGER:
            return .int(sqlite3_column_int64(stmt, index))
        case SQLITE_FLOAT:
            return .double(sqlite3_column_double(stmt, index))
        case SQLITE_TEXT:
            return .text(columnText(stmt, index) ?? "")
        case SQLITE_BLOB:
            let count = Int(sqlite3_column_bytes(stmt, index))
            if count == 0 { return .blob(Data()) }
            let bytes = sqlite3_column_blob(stmt, index)
            return .blob(Data(bytes: bytes!, count: count))
        default:
            return .null
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard let ptr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
    }

    private func registerUnicase() throws {
        let compare: @convention(c) (UnsafeMutableRawPointer?, Int32, UnsafeRawPointer?, Int32, UnsafeRawPointer?) -> Int32 = { _, lhsLen, lhsPtr, rhsLen, rhsPtr in
            let lhs = lhsPtr.map { String(bytes: UnsafeRawBufferPointer(start: $0, count: Int(lhsLen)), encoding: .utf8) ?? "" } ?? ""
            let rhs = rhsPtr.map { String(bytes: UnsafeRawBufferPointer(start: $0, count: Int(rhsLen)), encoding: .utf8) ?? "" } ?? ""
            let foldedLHS = lhs.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            let foldedRHS = rhs.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            if foldedLHS < foldedRHS { return -1 }
            if foldedLHS > foldedRHS { return 1 }
            return 0
        }
        let result = sqlite3_create_collation_v2(db, "unicase", SQLITE_UTF8, nil, compare, nil)
        if result != SQLITE_OK {
            throw AppError.message(L10n.t("无法注册词库排序规则", "Couldn't register the collection collation"))
        }
    }
}

enum SQLiteValue {
    case null
    case int(Int64)
    case double(Double)
    case text(String)
    case blob(Data)

    var int64: Int64 {
        switch self {
        case .int(let value): return value
        case .double(let value): return Int64(value)
        case .text(let value): return Int64(value) ?? 0
        default: return 0
        }
    }

    var string: String {
        switch self {
        case .text(let value): return value
        case .int(let value): return String(value)
        case .double(let value): return String(value)
        default: return ""
        }
    }

    var data: Data {
        switch self {
        case .blob(let value): return value
        case .text(let value): return Data(value.utf8)
        default: return Data()
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

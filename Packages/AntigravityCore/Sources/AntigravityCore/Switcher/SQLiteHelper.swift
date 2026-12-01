import Foundation
import SQLite3

public enum SQLiteError: LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case executeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "无法打开 SQLite 数据库: \(msg)"
        case .prepareFailed(let msg): return "SQL 编译失败: \(msg)"
        case .executeFailed(let msg): return "SQL 执行失败: \(msg)"
        }
    }
}

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class SQLiteConnection {
    private var db: OpaquePointer?

    public init(path: String, readOnly: Bool = false, busyTimeoutMs: Int32 = 2000) throws {
        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX)

        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let errMsg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let handle { sqlite3_close(handle) }
            throw SQLiteError.openFailed(errMsg)
        }
        self.db = opened
        sqlite3_busy_timeout(opened, busyTimeoutMs)
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public func execute(_ sql: String, bindings: [String] = []) throws {
        guard let db else { throw SQLiteError.executeFailed("连接已关闭") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        for (index, value) in bindings.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), value, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        }

        let rc = sqlite3_step(statement)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw SQLiteError.executeFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func querySingleString(_ sql: String, bindings: [String] = []) -> String? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        for (index, value) in bindings.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), value, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        }

        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        guard let cStr = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: cStr)
    }

    public func queryBlobs(_ sql: String) -> [[Data?]] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
            return []
        }
        defer { sqlite3_finalize(statement) }

        let colCount = Int(sqlite3_column_count(statement))
        var rows: [[Data?]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [Data?] = []
            row.reserveCapacity(colCount)
            for col in 0..<colCount {
                let colIdx = Int32(col)
                if sqlite3_column_type(statement, colIdx) == SQLITE_NULL {
                    row.append(nil)
                } else if let ptr = sqlite3_column_blob(statement, colIdx) {
                    let count = Int(sqlite3_column_bytes(statement, colIdx))
                    row.append(Data(bytes: ptr, count: count))
                } else {
                    row.append(nil)
                }
            }
            rows.append(row)
        }
        return rows
    }

    public func listTableNames() -> [String] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type='table'"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
            return []
        }
        defer { sqlite3_finalize(statement) }

        var names: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(statement, 0) {
                names.append(String(cString: cStr))
            }
        }
        return names
    }
}

// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class SQLiteSession: @unchecked Sendable {
    public let id: String
    public var db: OpaquePointer?

    public init(id: String, path: String) throws {
        self.id = id
        let expanded = ProcessRunner.expandPath(path)
        let dir = URL(fileURLWithPath: expanded).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(expanded, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK, let handle else {
            let errMsg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open failed (\(rc))"
            if let handle { sqlite3_close(handle) }
            throw FlowRuntimeError("SQLite open failed: \(errMsg)")
        }
        self.db = handle
    }

    public func execute(_ sql: String, parameters: [PADValue] = []) throws -> (table: PADDataTable, affected: Int) {
        guard let db else { throw FlowRuntimeError("SQL connection is closed") }
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (PADDataTable(), 0) }

        var remaining: UnsafePointer<CChar>?
        let utf8 = Array(trimmed.utf8CString)
        var columns: [String] = []
        var rows: [[PADValue]] = []
        var totalAffected = 0
        var paramCursor = 0

        try utf8.withUnsafeBufferPointer { buf in
            var ptr = buf.baseAddress
            while let cur = ptr, cur.pointee != 0 {
                var stmt: OpaquePointer?
                let prep = sqlite3_prepare_v2(db, cur, -1, &stmt, &remaining)
                guard prep == SQLITE_OK else {
                    throw FlowRuntimeError("SQL error: \(String(cString: sqlite3_errmsg(db)))")
                }
                defer { sqlite3_finalize(stmt) }

                if let stmt {
                    let bindCount = Int(sqlite3_bind_parameter_count(stmt))
                    if bindCount > 0 {
                        for bIdx in 1...bindCount {
                            guard paramCursor < parameters.count else {
                                throw FlowRuntimeError("SQL query expects more parameters than provided (\(parameters.count))")
                            }
                            let val = parameters[paramCursor]
                            paramCursor += 1
                            try bindValue(val, to: stmt, index: Int32(bIdx), db: db)
                        }
                    }

                    let colCount = Int(sqlite3_column_count(stmt))
                    if colCount > 0 && columns.isEmpty {
                        columns = (0..<colCount).map { idx in
                            String(cString: sqlite3_column_name(stmt, Int32(idx)))
                        }
                    }
                    while true {
                        let rc = sqlite3_step(stmt)
                        if rc == SQLITE_ROW {
                            var row: [PADValue] = []
                            for c in 0..<Int32(colCount) {
                                switch sqlite3_column_type(stmt, c) {
                                case SQLITE_INTEGER:
                                    row.append(.number(Double(sqlite3_column_int64(stmt, c))))
                                case SQLITE_FLOAT:
                                    row.append(.number(sqlite3_column_double(stmt, c)))
                                case SQLITE_TEXT:
                                    if let txt = sqlite3_column_text(stmt, c) {
                                        row.append(.text(String(cString: txt)))
                                    } else {
                                        row.append(.empty)
                                    }
                                case SQLITE_NULL:
                                    row.append(.empty)
                                case SQLITE_BLOB:
                                    if let bytes = sqlite3_column_blob(stmt, c) {
                                        let len = Int(sqlite3_column_bytes(stmt, c))
                                        let data = Data(bytes: bytes, count: max(0, len))
                                        row.append(.text(data.base64EncodedString()))
                                    } else {
                                        row.append(.empty)
                                    }
                                default:
                                    if let txt = sqlite3_column_text(stmt, c) {
                                        row.append(.text(String(cString: txt)))
                                    } else {
                                        row.append(.empty)
                                    }
                                }
                            }
                            rows.append(row)
                        } else if rc == SQLITE_DONE {
                            break
                        } else {
                            throw FlowRuntimeError("SQL step failed: \(String(cString: sqlite3_errmsg(db)))")
                        }
                    }
                    if sqlite3_stmt_readonly(stmt) == 0 {
                        totalAffected += Int(sqlite3_changes(db))
                    }
                }
                ptr = remaining
            }
        }
        return (PADDataTable(columns: columns, rows: rows), totalAffected)
    }

    private func bindValue(_ value: PADValue, to stmt: OpaquePointer, index: Int32, db: OpaquePointer) throws {
        let rc: Int32
        switch value {
        case .empty:
            rc = sqlite3_bind_null(stmt, index)
        case .boolean(let b):
            rc = sqlite3_bind_int64(stmt, index, b ? 1 : 0)
        case .number(let n):
            if n.isFinite && n.rounded(.towardZero) == n && n >= Double(Int64.min) && n < Double(Int64.max) {
                rc = sqlite3_bind_int64(stmt, index, Int64(n))
            } else {
                rc = sqlite3_bind_double(stmt, index, n)
            }
        default:
            let s = value.asString
            rc = sqlite3_bind_text(stmt, index, s, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        }
        if rc != SQLITE_OK {
            throw FlowRuntimeError("SQL bind failed at parameter \(index): \(String(cString: sqlite3_errmsg(db)))")
        }
    }

    public func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    deinit {
        close()
    }
}

extension ActionExecutorRegistry {
    func registerDatabase() {
        register("db.open_sqlite") { step, ctx in
            let path = try ctx.evalString(step, "DatabasePath")
            let id = "sql_\(UUID().uuidString.prefix(6))"
            let session = try SQLiteSession(id: id, path: path)
            ctx.sqlSessions[id] = session
            ctx.setOutput(step, key: "SQLConnection", value: .sqlConnection(id))
        }

        register("db.execute_sql") { step, ctx in
            let val = try ctx.evalValue(step, "SQLConnection")
            let id: String
            if case .sqlConnection(let sid) = val { id = sid } else { id = val.asString }
            guard let session = ctx.sqlSessions[id] else {
                throw FlowRuntimeError("SQL connection '\(id)' is not open")
            }
            let sql = try ctx.evalString(step, "SQLStatement")
            var params: [PADValue] = []
            let rawParamExpr = ctx.param(step, "ParametersJSON").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawParamExpr.isEmpty && rawParamExpr != "[]" {
                let evaled = try ctx.evalValue(step, "ParametersJSON")
                if case .list(let items) = evaled {
                    params = items
                } else {
                    let text = evaled.asString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && text != "[]" {
                        let parsed = try PADValue.fromJSONString(text)
                        if case .list(let items) = parsed {
                            params = items
                        } else {
                            throw FlowRuntimeError("ParametersJSON must evaluate to a List or JSON array")
                        }
                    }
                }
            }
            let result = try session.execute(sql, parameters: params)
            ctx.setOutput(step, key: "QueryResult", value: .dataTable(result.table))
            ctx.setOutput(step, key: "AffectedRows", value: .number(Double(result.affected)))
        }

        register("db.transaction") { step, ctx in
            let val = try ctx.evalValue(step, "SQLConnection")
            let id: String
            if case .sqlConnection(let sid) = val { id = sid } else { id = val.asString }
            guard let session = ctx.sqlSessions[id] else {
                throw FlowRuntimeError("SQL connection '\(id)' is not open")
            }
            let op = try ctx.evalString(step, "Operation")
            let sql: String
            switch op {
            case "Commit": sql = "COMMIT;"
            case "Rollback": sql = "ROLLBACK;"
            default: sql = "BEGIN TRANSACTION;"
            }
            _ = try session.execute(sql)
        }

        register("db.close") { step, ctx in
            let val = try ctx.evalValue(step, "SQLConnection")
            let id: String
            if case .sqlConnection(let sid) = val { id = sid } else { id = val.asString }
            ctx.sqlSessions.removeValue(forKey: id)?.close()
        }
    }
}

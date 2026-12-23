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

public struct PADDataRow: Codable, Equatable, Sendable {
    public var columns: [String]
    public var values: [PADValue]

    public init(columns: [String] = [], values: [PADValue] = []) {
        self.columns = columns
        self.values = values
    }

    public func columnIndex(named name: String) -> Int? {
        columns.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func value(at index: Int) -> PADValue? {
        guard index >= 0, index < values.count else { return nil }
        return values[index]
    }

    public func value(named name: String) -> PADValue? {
        if let idx = columnIndex(named: name), idx < values.count {
            return values[idx]
        }
        return nil
    }

    public var asDictionary: [String: PADValue] {
        var dict: [String: PADValue] = [:]
        for (idx, val) in values.enumerated() {
            let colName = idx < columns.count ? columns[idx] : "Column\(idx + 1)"
            dict[colName] = val
        }
        return dict
    }
}

public struct PADDataTable: Codable, Equatable, Sendable {
    public var columns: [String]
    public var rows: [[PADValue]]

    public init(columns: [String] = [], rows: [[PADValue]] = []) {
        self.columns = columns
        self.rows = rows
    }

    public var rowsCount: Int { rows.count }
    public var columnsCount: Int { columns.count }

    public func columnIndex(named name: String) -> Int? {
        columns.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func dataRow(at index: Int) -> PADDataRow? {
        guard index >= 0, index < rows.count else { return nil }
        return PADDataRow(columns: columns, values: rows[index])
    }

    public func rowObject(at index: Int) -> [String: PADValue]? {
        dataRow(at: index)?.asDictionary
    }

    public func toCSVString(delimiter: String = ",", includeHeaders: Bool = true) -> String {
        func escape(_ text: String) -> String {
            if text.contains(delimiter) || text.contains("\"") || text.contains("\n") || text.contains("\r") {
                return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return text
        }
        var lines: [String] = []
        if includeHeaders && !columns.isEmpty {
            lines.append(columns.map { escape($0) }.joined(separator: delimiter))
        }
        for row in rows {
            lines.append(row.map { escape($0.asString) }.joined(separator: delimiter))
        }
        return lines.joined(separator: "\n")
    }
}

public struct PADFileInfo: Codable, Equatable, Sendable {
    public var fullName: String

    public init(fullName: String) {
        self.fullName = (fullName as NSString).standardizingPath
    }

    public var url: URL { URL(fileURLWithPath: fullName) }
    public var name: String { url.lastPathComponent }
    public var nameWithoutExtension: String { url.deletingPathExtension().lastPathComponent }
    public var fileExtension: String {
        let ext = url.pathExtension
        return ext.isEmpty ? "" : ".\(ext)"
    }
    public var directory: String { url.deletingLastPathComponent().path }
    public var rootPath: String { "/" }
    public var exists: Bool { FileManager.default.fileExists(atPath: fullName) }

    public var attributes: [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfItem(atPath: fullName)
    }

    public var size: Int64 {
        (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    public var creationTime: Date {
        (attributes?[.creationDate] as? Date) ?? Date.distantPast
    }

    public var lastModified: Date {
        (attributes?[.modificationDate] as? Date) ?? Date.distantPast
    }

    public var lastAccessed: Date {
        (try? url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate) ?? lastModified
    }

    public var isHidden: Bool {
        (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? name.hasPrefix(".")
    }

    public var isReadOnly: Bool {
        !FileManager.default.isWritableFile(atPath: fullName)
    }
}

public struct PADFolderInfo: Codable, Equatable, Sendable {
    public var fullName: String

    public init(fullName: String) {
        self.fullName = (fullName as NSString).standardizingPath
    }

    public var url: URL { URL(fileURLWithPath: fullName) }
    public var name: String { url.lastPathComponent }
    public var parent: String { url.deletingLastPathComponent().path }
    public var rootPath: String { "/" }
    public var exists: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: fullName, isDirectory: &isDir) && isDir.boolValue
    }
    public var creationTime: Date {
        ((try? FileManager.default.attributesOfItem(atPath: fullName))?[.creationDate] as? Date) ?? Date.distantPast
    }
    public var lastModified: Date {
        ((try? FileManager.default.attributesOfItem(atPath: fullName))?[.modificationDate] as? Date) ?? Date.distantPast
    }
    public var lastAccessed: Date {
        (try? url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate) ?? lastModified
    }
    public var isEmpty: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: fullName)) ?? []).isEmpty
    }
    public var isHidden: Bool {
        (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? name.hasPrefix(".")
    }
    public var isReadOnly: Bool {
        !FileManager.default.isWritableFile(atPath: fullName)
    }
}

public struct PADErrorInfo: Codable, Equatable, Sendable {
    public var message: String
    public var actionName: String
    public var subflowName: String
    public var stepIndex: Int
    public var errorType: String
    public var timestamp: Date

    public init(
        message: String,
        actionName: String = "",
        subflowName: String = "Main",
        stepIndex: Int = 0,
        errorType: String = "ActionError",
        timestamp: Date = Date()
    ) {
        self.message = message
        self.actionName = actionName
        self.subflowName = subflowName
        self.stepIndex = stepIndex
        self.errorType = errorType
        self.timestamp = timestamp
    }
}

private enum CachedDateFormatters {
    private static let lock = NSLock()
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f
    }()
    private static let timeOfDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    private static let parseFormatters: [DateFormatter] = {
        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "MM/dd/yyyy HH:mm:ss",
            "MM/dd/yyyy HH:mm",
            "MM/dd/yyyy",
            "dd/MM/yyyy HH:mm:ss",
            "dd/MM/yyyy",
            "MMM d, yyyy HH:mm:ss",
            "MMM d, yyyy"
        ]
        return formats.map { fmt in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = fmt
            return f
        }
    }()

    static func isoString(_ date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return isoFormatter.string(from: date)
    }

    static func weekdayString(_ date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return weekdayFormatter.string(from: date)
    }

    static func timeOfDayString(_ date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return timeOfDayFormatter.string(from: date)
    }

    static func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let d = isoFractionalFormatter.date(from: trimmed) { return d }
        if let d = isoFormatter.date(from: trimmed) { return d }
        for f in parseFormatters {
            if let d = f.date(from: trimmed) { return d }
        }
        return nil
    }
}

public enum PADValue: Codable, Equatable, Sendable {
    case empty
    case text(String)
    case number(Double)
    case boolean(Bool)
    case date(Date)
    case list([PADValue])
    case object([String: PADValue])
    case dataTable(PADDataTable)
    case dataRow(PADDataRow)
    case file(PADFileInfo)
    case folder(PADFolderInfo)
    case image(Data)
    case uiElement(PADUIElementRef)
    case xmlNode(String)
    case excelInstance(String)
    case browserInstance(String)
    case terminalSession(String)
    case sqlConnection(String)
    case error(PADErrorInfo)

    public var typeName: String {
        switch self {
        case .empty: return "Empty"
        case .text: return "Text"
        case .number: return "Numeric"
        case .boolean: return "Boolean"
        case .date: return "DateTime"
        case .list: return "List"
        case .object: return "Custom Object"
        case .dataTable: return "DataTable"
        case .dataRow: return "DataRow"
        case .file: return "File"
        case .folder: return "Folder"
        case .image: return "Image"
        case .uiElement: return "UI Element"
        case .xmlNode: return "XML Node"
        case .excelInstance: return "Excel Instance"
        case .browserInstance: return "Browser Instance"
        case .terminalSession: return "Terminal Session"
        case .sqlConnection: return "SQL Connection"
        case .error: return "Error"
        }
    }

    public var asString: String {
        switch self {
        case .empty:
            return ""
        case .text(let s):
            return s
        case .number(let d):
            if d.isFinite && d.rounded() == d && abs(d) < Double(Int64.max) {
                return String(Int64(d))
            }
            return String(d)
        case .boolean(let b):
            return b ? "True" : "False"
        case .date(let date):
            return CachedDateFormatters.isoString(date)
        case .list(let items):
            return "[" + items.map { $0.asString }.joined(separator: ", ") + "]"
        case .object(let dict):
            return toJSONString() ?? "\(dict)"
        case .dataTable(let table):
            return table.toCSVString()
        case .dataRow(let row):
            return "[" + row.values.map { $0.asString }.joined(separator: ", ") + "]"
        case .file(let f):
            return f.fullName
        case .folder(let d):
            return d.fullName
        case .image(let data):
            return "<Image \(data.count) bytes>"
        case .uiElement(let el):
            return el.name
        case .xmlNode(let xml):
            return xml
        case .excelInstance(let id):
            return "ExcelInstance(\(id))"
        case .browserInstance(let id):
            return "BrowserInstance(\(id))"
        case .terminalSession(let id):
            return "TerminalSession(\(id))"
        case .sqlConnection(let id):
            return "SQLConnection(\(id))"
        case .error(let err):
            return "[\(err.actionName)] \(err.message)"
        }
    }

    public var asDouble: Double? {
        switch self {
        case .number(let d): return d.isFinite ? d : nil
        case .boolean(let b): return b ? 1.0 : 0.0
        case .text(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let d = Double(trimmed), d.isFinite else { return nil }
            return d
        case .date(let d): return d.timeIntervalSince1970
        default: return nil
        }
    }

    public var asInt: Int? {
        guard let d = asDouble, d.isFinite, d >= Double(Int.min), d < Double(Int.max) else {
            return nil
        }
        return Int(d)
    }

    public var asBool: Bool {
        switch self {
        case .empty: return false
        case .boolean(let b): return b
        case .number(let d): return d != 0 && !d.isNaN
        case .text(let s):
            let lower = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "true" || lower == "1" || lower == "yes" { return true }
            if lower == "false" || lower == "0" || lower == "no" || lower.isEmpty { return false }
            return true
        case .list(let l): return !l.isEmpty
        case .object(let o): return !o.isEmpty
        case .dataTable(let t): return !t.rows.isEmpty
        case .dataRow(let r): return !r.values.isEmpty
        case .file(let f): return f.exists
        case .folder(let f): return f.exists
        default: return true
        }
    }

    public var asDate: Date? {
        switch self {
        case .date(let d): return d
        case .text(let s): return PADValue.parseDate(s)
        case .number(let ts): return ts.isFinite ? Date(timeIntervalSince1970: ts) : nil
        default: return nil
        }
    }

    public var asList: [PADValue] {
        switch self {
        case .list(let items): return items
        case .dataTable(let table):
            return table.rows.indices.compactMap { idx in
                table.dataRow(at: idx).map { .dataRow($0) }
            }
        case .dataRow(let row): return row.values
        case .empty: return []
        default: return [self]
        }
    }

    public var asObject: [String: PADValue] {
        switch self {
        case .object(let dict): return dict
        case .dataRow(let row): return row.asDictionary
        default: return [:]
        }
    }

    public static func parseDate(_ string: String) -> Date? {
        CachedDateFormatters.parse(string)
    }

    public func property(named name: String) -> PADValue? {
        let key = name.lowercased()
        switch self {
        case .text(let s):
            switch key {
            case "length": return .number(Double(s.count))
            case "trimmed": return .text(s.trimmingCharacters(in: .whitespacesAndNewlines))
            case "toupper", "upper": return .text(s.uppercased())
            case "tolower", "lower": return .text(s.lowercased())
            case "isempty": return .boolean(s.isEmpty)
            default: return nil
            }
        case .list(let items):
            switch key {
            case "count": return .number(Double(items.count))
            case "isempty", "empty": return .boolean(items.isEmpty)
            case "first": return items.first ?? .empty
            case "last": return items.last ?? .empty
            default: return nil
            }
        case .object(let dict):
            if let exact = dict[name] { return exact }
            return dict.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
        case .dataRow(let row):
            switch key {
            case "count": return .number(Double(row.values.count))
            case "columns": return .list(row.columns.map { .text($0) })
            case "isempty": return .boolean(row.values.isEmpty)
            default: return row.value(named: name)
            }
        case .dataTable(let table):
            switch key {
            case "rowscount": return .number(Double(table.rowsCount))
            case "columnscount": return .number(Double(table.columnsCount))
            case "columns", "columnheadersrow": return .list(table.columns.map { .text($0) })
            case "isempty": return .boolean(table.rows.isEmpty)
            default: return nil
            }
        case .file(let f):
            switch key {
            case "fullname", "path": return .text(f.fullName)
            case "name": return .text(f.name)
            case "namewithoutextension": return .text(f.nameWithoutExtension)
            case "extension": return .text(f.fileExtension)
            case "directory": return .folder(PADFolderInfo(fullName: f.directory))
            case "rootpath": return .text(f.rootPath)
            case "size": return .number(Double(f.size))
            case "creationtime": return .date(f.creationTime)
            case "lastmodified": return .date(f.lastModified)
            case "lastaccessed": return .date(f.lastAccessed)
            case "ishidden": return .boolean(f.isHidden)
            case "isreadonly": return .boolean(f.isReadOnly)
            case "exists": return .boolean(f.exists)
            default: return nil
            }
        case .folder(let d):
            switch key {
            case "fullname", "path": return .text(d.fullName)
            case "name": return .text(d.name)
            case "parent": return .folder(PADFolderInfo(fullName: d.parent))
            case "rootpath": return .text(d.rootPath)
            case "creationtime": return .date(d.creationTime)
            case "lastmodified": return .date(d.lastModified)
            case "lastaccessed": return .date(d.lastAccessed)
            case "isempty": return .boolean(d.isEmpty)
            case "ishidden": return .boolean(d.isHidden)
            case "isreadonly": return .boolean(d.isReadOnly)
            case "exists": return .boolean(d.exists)
            default: return nil
            }
        case .date(let dt):
            let cal = Calendar.current
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: dt)
            switch key {
            case "year": return .number(Double(comps.year ?? 0))
            case "month": return .number(Double(comps.month ?? 0))
            case "day": return .number(Double(comps.day ?? 0))
            case "hour": return .number(Double(comps.hour ?? 0))
            case "minute": return .number(Double(comps.minute ?? 0))
            case "second": return .number(Double(comps.second ?? 0))
            case "millisecond": return .number(Double((comps.nanosecond ?? 0) / 1_000_000))
            case "dayofweek": return .text(CachedDateFormatters.weekdayString(dt))
            case "dayofyear": return .number(Double(cal.ordinality(of: .day, in: .year, for: dt) ?? 0))
            case "date": return .date(cal.startOfDay(for: dt))
            case "timeofday": return .text(CachedDateFormatters.timeOfDayString(dt))
            case "timestamp", "epoch": return .number(dt.timeIntervalSince1970)
            default: return nil
            }
        case .error(let err):
            switch key {
            case "message", "errordetails": return .text(err.message)
            case "actionname": return .text(err.actionName)
            case "subflowname": return .text(err.subflowName)
            case "stepindex", "actionindex": return .number(Double(err.stepIndex))
            case "location": return .text("\(err.subflowName):\(err.stepIndex)")
            case "errortype": return .text(err.errorType)
            case "timestamp": return .date(err.timestamp)
            default: return nil
            }
        case .image(let data):
            switch key {
            case "bytecount", "size": return .number(Double(data.count))
            default: return nil
            }
        default:
            return nil
        }
    }

    public func subscriptValue(_ keyOrIndex: PADValue) -> PADValue? {
        switch self {
        case .list(let items):
            guard let idx = keyOrIndex.asInt else { return nil }
            let resolved = idx < 0 ? (items.count + idx) : idx
            guard resolved >= 0, resolved < items.count else { return nil }
            return items[resolved]
        case .object(let dict):
            let key = keyOrIndex.asString
            return dict[key] ?? dict.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
        case .dataTable(let table):
            guard let idx = keyOrIndex.asInt else { return nil }
            let resolved = idx < 0 ? (table.rowsCount + idx) : idx
            return table.dataRow(at: resolved).map { .dataRow($0) }
        case .dataRow(let row):
            // Support both numeric column index (%Row[0]%) and column name (%Row['Title']%).
            if case .number = keyOrIndex, let idx = keyOrIndex.asInt {
                return row.value(at: idx)
            }
            let name = keyOrIndex.asString
            if let byName = row.value(named: name) {
                return byName
            }
            if let idx = keyOrIndex.asInt {
                return row.value(at: idx)
            }
            return nil
        case .text(let s):
            guard let idx = keyOrIndex.asInt else { return nil }
            let resolved = idx < 0 ? (s.count + idx) : idx
            guard resolved >= 0, resolved < s.count else { return nil }
            let strIdx = s.index(s.startIndex, offsetBy: resolved)
            return .text(String(s[strIdx]))
        default:
            return nil
        }
    }

    public func slice(start: Int?, end: Int?) -> PADValue? {
        switch self {
        case .list(let items):
            let count = items.count
            let lo = max(0, min(count, (start ?? 0) < 0 ? count + (start ?? 0) : (start ?? 0)))
            let hi = max(lo, min(count, (end ?? count) < 0 ? count + (end ?? count) : (end ?? count)))
            return .list(Array(items[lo..<hi]))
        case .text(let s):
            let chars = Array(s)
            let count = chars.count
            let lo = max(0, min(count, (start ?? 0) < 0 ? count + (start ?? 0) : (start ?? 0)))
            let hi = max(lo, min(count, (end ?? count) < 0 ? count + (end ?? count) : (end ?? count)))
            return .text(String(chars[lo..<hi]))
        default:
            return nil
        }
    }

    public func toAnyJSON() -> Any {
        switch self {
        case .empty: return NSNull()
        case .text(let s): return s
        case .number(let d): return d.isFinite ? d : NSNull()
        case .boolean(let b): return b
        case .date(let d): return CachedDateFormatters.isoString(d)
        case .list(let arr): return arr.map { $0.toAnyJSON() }
        case .object(let dict): return dict.mapValues { $0.toAnyJSON() }
        case .dataTable(let table):
            return table.rows.indices.compactMap { idx in
                table.rowObject(at: idx)?.mapValues { $0.toAnyJSON() }
            }
        case .dataRow(let row):
            return row.asDictionary.mapValues { $0.toAnyJSON() }
        case .file(let f): return f.fullName
        case .folder(let f): return f.fullName
        case .image(let data): return data.base64EncodedString()
        case .uiElement(let el): return el.name
        case .xmlNode(let s): return s
        case .excelInstance(let s): return s
        case .browserInstance(let s): return s
        case .terminalSession(let s): return s
        case .sqlConnection(let s): return s
        case .error(let e):
            return ["Message": e.message, "ActionName": e.actionName, "SubflowName": e.subflowName, "StepIndex": e.stepIndex]
        }
    }

    public func toJSONString(pretty: Bool = true) -> String? {
        let obj = toAnyJSON()
        if JSONSerialization.isValidJSONObject(obj) {
            let opts: JSONSerialization.WritingOptions = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
            guard let data = try? JSONSerialization.data(withJSONObject: obj, options: opts) else {
                return nil
            }
            return String(data: data, encoding: .utf8)
        }
        // Encode scalar primitives cleanly as valid JSON via single-element array wrapper.
        guard let data = try? JSONSerialization.data(withJSONObject: [obj], options: []),
              var encoded = String(data: data, encoding: .utf8),
              encoded.count >= 2 else {
            return nil
        }
        encoded.removeFirst()
        encoded.removeLast()
        return encoded
    }

    public static func fromAnyJSON(_ any: Any) -> PADValue {
        switch any {
        case is NSNull:
            return .empty
        case let b as Bool:
            return .boolean(b)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return .boolean(n.boolValue)
            }
            return .number(n.doubleValue)
        case let s as String:
            return .text(s)
        case let arr as [Any]:
            return .list(arr.map { fromAnyJSON($0) })
        case let dict as [String: Any]:
            return .object(dict.mapValues { fromAnyJSON($0) })
        default:
            return .text(String(describing: any))
        }
    }

    public static func fromJSONString(_ json: String) throws -> PADValue {
        guard let data = json.data(using: .utf8) else {
            throw NSError(domain: "PADValue", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 JSON"])
        }
        let parsed = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return fromAnyJSON(parsed)
    }

    public var prettySummary: String {
        switch self {
        case .empty: return "(Empty)"
        case .text(let s):
            let clean = s.replacingOccurrences(of: "\n", with: "↵")
            return clean.count > 80 ? String(clean.prefix(80)) + "…" : clean
        case .number: return asString
        case .boolean(let b): return b ? "True" : "False"
        case .date: return asString
        case .list(let items): return "List (\(items.count) items)"
        case .object(let dict): return "Custom Object (\(dict.count) properties)"
        case .dataTable(let t): return "DataTable (\(t.rowsCount) rows × \(t.columnsCount) cols)"
        case .dataRow(let r): return "DataRow (\(r.values.count) fields)"
        case .file(let f): return "File: \(f.name)"
        case .folder(let d): return "Folder: \(d.name)"
        case .image(let data): return "Image (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)))"
        case .uiElement(let el): return "UI Element: \(el.name)"
        case .xmlNode(let s): return "XML (\(s.count) chars)"
        case .excelInstance(let id): return "Excel (\(id))"
        case .browserInstance(let id): return "Browser (\(id))"
        case .terminalSession(let id): return "Terminal (\(id))"
        case .sqlConnection(let id): return "SQL (\(id))"
        case .error(let err): return "Error: \(err.message)"
        }
    }
}

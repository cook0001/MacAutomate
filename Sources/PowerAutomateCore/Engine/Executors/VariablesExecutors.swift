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

extension ActionExecutorRegistry {
    func registerVariables() {
        register("flow.log_message") { step, ctx in
            let msg = try ctx.evalString(step, "Message")
            let severityRaw = try ctx.evalString(step, "Severity")
            let severity: LogSeverity
            switch severityRaw {
            case "Warning": severity = .warning
            case "Error": severity = .error
            case "Success": severity = .success
            default: severity = .info
            }
            ctx.log(severity, msg)
        }

        register("variables.set") { step, ctx in
            let val = try ctx.evalValue(step, "Value")
            ctx.setOutput(step, key: "Variable", value: val)
        }

        register("variables.increase") { step, ctx in
            let varName = ctx.scope.normalizedKey(ctx.param(step, "VariableName"))
            guard !varName.isEmpty else {
                throw FlowRuntimeError("Variable name cannot be empty", actionName: "Increase variable")
            }
            let delta = try ctx.evalDouble(step, "Value")
            let cur = ctx.scope.get(varName)?.asDouble ?? 0
            ctx.scope.set(varName, value: .number(cur + delta))
        }

        register("variables.decrease") { step, ctx in
            let varName = ctx.scope.normalizedKey(ctx.param(step, "VariableName"))
            guard !varName.isEmpty else {
                throw FlowRuntimeError("Variable name cannot be empty", actionName: "Decrease variable")
            }
            let delta = try ctx.evalDouble(step, "Value")
            let cur = ctx.scope.get(varName)?.asDouble ?? 0
            ctx.scope.set(varName, value: .number(cur - delta))
        }

        register("variables.truncate_number") { step, ctx in
            let num = try ctx.evalDouble(step, "Number")
            let op = try ctx.evalString(step, "Operation")
            let result: Double
            switch op {
            case "Get integer part": result = trunc(num)
            case "Get decimal part": result = num - trunc(num)
            default:
                let places = try ctx.evalInt(step, "DecimalPlaces")
                let factor = pow(10.0, Double(places))
                result = (num * factor).rounded() / factor
            }
            ctx.setOutput(step, key: "TruncatedValue", value: .number(result))
        }

        register("variables.random_number") { step, ctx in
            let minV = try ctx.evalInt(step, "MinValue")
            let maxV = try ctx.evalInt(step, "MaxValue")
            let lo = min(minV, maxV)
            let hi = max(minV, maxV)
            if try ctx.evalBool(step, "GenerateMultiple") {
                let count = max(0, try ctx.evalInt(step, "Count"))
                let items = (0..<count).map { _ in PADValue.number(Double(Int.random(in: lo...hi))) }
                ctx.setOutput(step, key: "RandomNumber", value: .list(items))
            } else {
                ctx.setOutput(step, key: "RandomNumber", value: .number(Double(Int.random(in: lo...hi))))
            }
        }

        register("variables.create_list") { step, ctx in
            let raw = try ctx.evalString(step, "InitialItems").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty {
                ctx.setOutput(step, key: "List", value: .list([]))
                return
            }
            let sep: Character = raw.contains("\n") ? "\n" : ","
            let items = raw.split(separator: sep).map { PADValue.text(String($0).trimmingCharacters(in: .whitespaces)) }
            ctx.setOutput(step, key: "List", value: .list(items))
        }

        register("variables.add_to_list") { step, ctx in
            let item = try ctx.evalValue(step, "Item")
            try Self.mutateList(step: step, key: "List", ctx: ctx) { $0.append(item) }
        }

        register("variables.remove_from_list") { step, ctx in
            let by = try ctx.evalString(step, "RemoveBy")
            if by == "Index" {
                let idx = try ctx.evalInt(step, "Index")
                try Self.mutateList(step: step, key: "List", ctx: ctx) { list in
                    if idx >= 0 && idx < list.count { list.remove(at: idx) }
                }
            } else {
                let val = try ctx.evalValue(step, "Value")
                try Self.mutateList(step: step, key: "List", ctx: ctx) { list in
                    list.removeAll { ExpressionEvaluator.areEqual($0, val) }
                }
            }
        }

        register("variables.clear_list") { step, ctx in
            try Self.mutateList(step: step, key: "List", ctx: ctx) { $0.removeAll() }
        }

        register("variables.sort_list") { step, ctx in
            let asc = (try ctx.evalString(step, "SortOrder")) != "Descending"
            try Self.mutateList(step: step, key: "List", ctx: ctx) { list in
                let allNumeric = list.allSatisfy {
                    if let d = $0.asDouble { return d.isFinite }
                    return false
                }
                list.sort { a, b in
                    let order: ComparisonResult
                    if allNumeric, let da = a.asDouble, let db = b.asDouble {
                        order = da < db ? .orderedAscending : (da > db ? .orderedDescending : .orderedSame)
                    } else {
                        order = a.asString.localizedStandardCompare(b.asString)
                    }
                    return asc ? (order == .orderedAscending) : (order == .orderedDescending)
                }
            }
        }

        register("variables.shuffle_list") { step, ctx in
            try Self.mutateList(step: step, key: "List", ctx: ctx) { $0.shuffle() }
        }

        register("variables.merge_lists") { step, ctx in
            let first = (try ctx.evalValue(step, "FirstList")).asList
            let second = (try ctx.evalValue(step, "SecondList")).asList
            ctx.setOutput(step, key: "MergedList", value: .list(first + second))
        }

        register("variables.reverse_list") { step, ctx in
            try Self.mutateList(step: step, key: "List", ctx: ctx) { $0.reverse() }
        }

        register("variables.remove_duplicates") { step, ctx in
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            try Self.mutateList(step: step, key: "List", ctx: ctx) { list in
                var seen = Set<String>()
                list = list.filter { item in
                    let k = ignoreCase ? item.asString.lowercased() : item.asString
                    return seen.insert(k).inserted
                }
            }
        }

        register("variables.subtract_lists") { step, ctx in
            let first = (try ctx.evalValue(step, "FirstList")).asList
            let second = (try ctx.evalValue(step, "SecondList")).asList
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            let result = first.filter { item in
                !second.contains { other in Self.listItemsMatch(item, other, ignoreCase: ignoreCase) }
            }
            ctx.setOutput(step, key: "ListDifference", value: .list(result))
        }

        register("variables.find_common_items") { step, ctx in
            let first = (try ctx.evalValue(step, "FirstList")).asList
            let second = (try ctx.evalValue(step, "SecondList")).asList
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            var common: [PADValue] = []
            for item in first {
                let inSecond = second.contains { Self.listItemsMatch(item, $0, ignoreCase: ignoreCase) }
                let alreadyAdded = common.contains { Self.listItemsMatch(item, $0, ignoreCase: ignoreCase) }
                if inSecond && !alreadyAdded {
                    common.append(item)
                }
            }
            ctx.setOutput(step, key: "CommonItems", value: .list(common))
        }

        register("variables.filter_list") { step, ctx in
            let list = (try ctx.evalValue(step, "List")).asList
            let op = try ctx.evalString(step, "Operator")
            let target: PADValue = (op == "Is empty" || op == "Is not empty") ? .empty : (try ctx.evalValue(step, "Value"))
            let filtered = try list.filter { item in
                try ExpressionEvaluator.evaluateConditionValues(lhs: item, op: op, rhs: target)
            }
            ctx.setOutput(step, key: "FilteredList", value: .list(filtered))
        }

        register("variables.set_list_item") { step, ctx in
            let idx = try ctx.evalInt(step, "Index")
            let val = try ctx.evalValue(step, "Value")
            try Self.mutateList(step: step, key: "List", ctx: ctx) { list in
                guard idx >= 0 && idx < list.count else {
                    throw FlowRuntimeError("List index \(idx) out of bounds (count: \(list.count))")
                }
                list[idx] = val
            }
        }

        register("variables.create_datatable") { step, ctx in
            let colsRaw = try ctx.evalString(step, "Columns")
            let cols = colsRaw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            var rows: [[PADValue]] = []
            let rowsJSON = try ctx.evalString(step, "RowsJSON").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rowsJSON.isEmpty && rowsJSON != "[]" {
                let parsed = try PADValue.fromJSONString(rowsJSON)
                guard case .list(let rList) = parsed else {
                    throw FlowRuntimeError("RowsJSON must be a JSON array of row arrays", actionName: "Create new data table")
                }
                rows = rList.map { $0.asList }
            }
            ctx.setOutput(step, key: "DataTable", value: .dataTable(PADDataTable(columns: cols, rows: rows)))
        }

        register("variables.insert_row") { step, ctx in
            let rowVal = try ctx.evalValue(step, "RowValues")
            let cells: [PADValue]
            if case .list(let items) = rowVal {
                cells = items
            } else {
                cells = rowVal.asString.split(separator: ",", omittingEmptySubsequences: false).map {
                    .text(String($0).trimmingCharacters(in: .whitespaces))
                }
            }
            let loc = try ctx.evalString(step, "Location")
            let idx = loc == "Before row index" ? (try ctx.evalInt(step, "RowIndex")) : nil
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                if let i = idx, i >= 0, i <= table.rows.count {
                    table.rows.insert(cells, at: i)
                } else {
                    table.rows.append(cells)
                }
            }
        }

        register("variables.update_datatable") { step, ctx in
            let colRaw = try ctx.evalString(step, "Column")
            let rowIdx = try ctx.evalInt(step, "Row")
            let newVal = try ctx.evalValue(step, "Value")
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                guard rowIdx >= 0, rowIdx < table.rows.count else {
                    throw FlowRuntimeError("Row index \(rowIdx) out of bounds")
                }
                let colIdx = try Self.resolveColumnIndex(colRaw, in: table)
                while table.rows[rowIdx].count <= colIdx { table.rows[rowIdx].append(.empty) }
                table.rows[rowIdx][colIdx] = newVal
            }
        }

        register("variables.delete_row") { step, ctx in
            let rowIdx = try ctx.evalInt(step, "Row")
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                if rowIdx >= 0 && rowIdx < table.rows.count {
                    table.rows.remove(at: rowIdx)
                }
            }
        }

        register("variables.insert_column") { step, ctx in
            let colName = try ctx.evalString(step, "ColumnName")
            let loc = try ctx.evalString(step, "Location")
            let colIdxOpt = loc == "Before column index" ? (try ctx.evalInt(step, "ColumnIndex")) : nil
            let defaultVal = try ctx.evalValue(step, "DefaultValue")
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                let insertAt: Int
                if let requested = colIdxOpt {
                    insertAt = max(0, min(requested, table.columns.count))
                } else {
                    insertAt = table.columns.count
                }
                table.columns.insert(colName, at: insertAt)
                for r in table.rows.indices {
                    while table.rows[r].count < insertAt {
                        table.rows[r].append(.empty)
                    }
                    if insertAt <= table.rows[r].count {
                        table.rows[r].insert(defaultVal, at: insertAt)
                    } else {
                        table.rows[r].append(defaultVal)
                    }
                }
            }
        }

        register("variables.delete_column") { step, ctx in
            let colRaw = try ctx.evalString(step, "Column")
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                let colIdx = try Self.resolveColumnIndex(colRaw, in: table)
                if colIdx < table.columns.count {
                    table.columns.remove(at: colIdx)
                }
                for r in table.rows.indices where colIdx < table.rows[r].count {
                    table.rows[r].remove(at: colIdx)
                }
            }
        }

        register("variables.filter_datatable") { step, ctx in
            let table = try Self.requireDataTable(step: step, key: "DataTable", ctx: ctx)
            let colRaw = try ctx.evalString(step, "Column")
            let colIdx = try Self.resolveColumnIndex(colRaw, in: table)
            let op = try ctx.evalString(step, "Operator")
            let target: PADValue = (op == "Is empty" || op == "Is not empty") ? .empty : (try ctx.evalValue(step, "Value"))
            let filteredRows = try table.rows.filter { row in
                let cell = colIdx < row.count ? row[colIdx] : .empty
                return try ExpressionEvaluator.evaluateConditionValues(lhs: cell, op: op, rhs: target)
            }
            ctx.setOutput(step, key: "FilteredTable", value: .dataTable(PADDataTable(columns: table.columns, rows: filteredRows)))
        }

        register("variables.sort_datatable") { step, ctx in
            let colRaw = try ctx.evalString(step, "Column")
            let asc = (try ctx.evalString(step, "SortOrder")) != "Descending"
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                let colIdx = try Self.resolveColumnIndex(colRaw, in: table)
                let allNumeric = table.rows.allSatisfy { row in
                    let cell = colIdx < row.count ? row[colIdx] : .empty
                    if let d = cell.asDouble { return d.isFinite }
                    return false
                }
                table.rows.sort { a, b in
                    let ca = colIdx < a.count ? a[colIdx] : .empty
                    let cb = colIdx < b.count ? b[colIdx] : .empty
                    let order: ComparisonResult
                    if allNumeric, let da = ca.asDouble, let db = cb.asDouble {
                        order = da < db ? .orderedAscending : (da > db ? .orderedDescending : .orderedSame)
                    } else {
                        order = ca.asString.localizedStandardCompare(cb.asString)
                    }
                    return asc ? (order == .orderedAscending) : (order == .orderedDescending)
                }
            }
        }

        register("variables.delete_duplicate_rows") { step, ctx in
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                var seen = Set<[String]>()
                table.rows = table.rows.filter { row in
                    let key = row.map { ignoreCase ? $0.asString.lowercased() : $0.asString }
                    return seen.insert(key).inserted
                }
            }
        }

        register("variables.delete_empty_rows") { step, ctx in
            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                table.rows.removeAll { row in
                    row.allSatisfy { $0.asString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                }
            }
        }

        register("variables.retrieve_column") { step, ctx in
            let table = try Self.requireDataTable(step: step, key: "DataTable", ctx: ctx)
            let colRaw = try ctx.evalString(step, "Column")
            let colIdx = try Self.resolveColumnIndex(colRaw, in: table)
            let values = table.rows.map { row in colIdx < row.count ? row[colIdx] : .empty }
            ctx.setOutput(step, key: "ColumnValues", value: .list(values))
        }

        register("variables.merge_datatables") { step, ctx in
            let t1 = try Self.requireDataTable(step: step, key: "FirstTable", ctx: ctx)
            let t2 = try Self.requireDataTable(step: step, key: "SecondTable", ctx: ctx)
            let mode = try ctx.evalString(step, "Mode")

            if mode == "Join side by side" {
                let w1 = max(t1.columns.count, t1.rows.map(\.count).max() ?? 0)
                let w2 = max(t2.columns.count, t2.rows.map(\.count).max() ?? 0)
                var cols = t1.columns
                while cols.count < w1 { cols.append("Column\(cols.count + 1)") }
                var usedLower = Set(cols.map { $0.lowercased() })
                for i in 0..<w2 {
                    let base = i < t2.columns.count ? t2.columns[i] : "Column\(w1 + i + 1)"
                    var name = base
                    var suffix = 2
                    while usedLower.contains(name.lowercased()) {
                        name = "\(base)_\(suffix)"
                        suffix += 1
                    }
                    usedLower.insert(name.lowercased())
                    cols.append(name)
                }
                let rowCount = max(t1.rows.count, t2.rows.count)
                var mergedRows: [[PADValue]] = []
                mergedRows.reserveCapacity(rowCount)
                for r in 0..<rowCount {
                    var left = r < t1.rows.count ? t1.rows[r] : []
                    while left.count < w1 { left.append(.empty) }
                    var right = r < t2.rows.count ? t2.rows[r] : []
                    while right.count < w2 { right.append(.empty) }
                    mergedRows.append(left + right)
                }
                ctx.setOutput(step, key: "MergedTable", value: .dataTable(PADDataTable(columns: cols, rows: mergedRows)))
            } else {
                var cols = t1.columns
                var colIndexByLower: [String: Int] = [:]
                for (i, c) in cols.enumerated() { colIndexByLower[c.lowercased()] = i }

                var t2ToMergedCol: [Int] = []
                for (i, c) in t2.columns.enumerated() {
                    if let existing = colIndexByLower[c.lowercased()] {
                        t2ToMergedCol.append(existing)
                    } else {
                        let newIdx = cols.count
                        cols.append(c)
                        colIndexByLower[c.lowercased()] = newIdx
                        t2ToMergedCol.append(newIdx)
                    }
                    _ = i
                }
                let maxT1Width = max(cols.count, t1.rows.map(\.count).max() ?? 0)
                let width = max(maxT1Width, t2.rows.map(\.count).max() ?? 0)
                while cols.count < width { cols.append("Column\(cols.count + 1)") }

                var mergedRows: [[PADValue]] = []
                for row in t1.rows {
                    var padded = row
                    while padded.count < width { padded.append(.empty) }
                    mergedRows.append(padded)
                }
                for row in t2.rows {
                    var mapped = Array(repeating: PADValue.empty, count: width)
                    for (srcCol, val) in row.enumerated() {
                        let dstCol = srcCol < t2ToMergedCol.count ? t2ToMergedCol[srcCol] : srcCol
                        if dstCol < mapped.count {
                            mapped[dstCol] = val
                        }
                    }
                    mergedRows.append(mapped)
                }
                ctx.setOutput(step, key: "MergedTable", value: .dataTable(PADDataTable(columns: cols, rows: mergedRows)))
            }
        }

        register("variables.find_replace_datatable") { step, ctx in
            let mode = try ctx.evalString(step, "Mode")
            let findText = try ctx.evalString(step, "TextToFind")
            let isReplace = mode == "Find and replace"
            let replaceText = isReplace ? (try ctx.evalString(step, "ReplaceWith")) : ""
            let useRegex = try ctx.evalBool(step, "UseRegex")
            let compiledRegex: NSRegularExpression? = useRegex ? try NSRegularExpression(pattern: findText) : nil
            var matches: [[PADValue]] = []

            try Self.mutateDataTable(step: step, key: "DataTable", ctx: ctx) { table in
                for r in table.rows.indices {
                    for c in table.rows[r].indices {
                        let cellStr = table.rows[r][c].asString
                        let isMatch: Bool
                        if let regex = compiledRegex {
                            isMatch = regex.firstMatch(in: cellStr, range: NSRange(cellStr.startIndex..., in: cellStr)) != nil
                        } else {
                            isMatch = cellStr.contains(findText)
                        }
                        if isMatch {
                            matches.append([.number(Double(r)), .number(Double(c)), table.rows[r][c]])
                            if isReplace {
                                let updated: String
                                if let regex = compiledRegex {
                                    updated = regex.stringByReplacingMatches(
                                        in: cellStr,
                                        range: NSRange(cellStr.startIndex..., in: cellStr),
                                        withTemplate: replaceText
                                    )
                                } else {
                                    updated = cellStr.replacingOccurrences(of: findText, with: replaceText)
                                }
                                table.rows[r][c] = .text(updated)
                            }
                        }
                    }
                }
            }
            ctx.setOutput(step, key: "Matches", value: .dataTable(PADDataTable(columns: ["Row", "Column", "Value"], rows: matches)))
        }

        register("variables.json_to_object") { step, ctx in
            let json = try ctx.evalString(step, "JSON")
            let val = try PADValue.fromJSONString(json)
            ctx.setOutput(step, key: "CustomObject", value: val)
        }

        register("variables.object_to_json") { step, ctx in
            let val = try ctx.evalValue(step, "CustomObject")
            let pretty = try ctx.evalBool(step, "PrettyPrint")
            let json = val.toJSONString(pretty: pretty) ?? val.asString
            ctx.setOutput(step, key: "JSON", value: .text(json))
        }

        register("variables.set_property") { step, ctx in
            let varName = ctx.scope.normalizedKey(ctx.param(step, "CustomObject"))
            let prop = try ctx.evalString(step, "PropertyName")
            let newVal = try ctx.evalValue(step, "Value")
            var dict = (ctx.scope.get(varName) ?? .object([:])).asObject
            dict[prop] = newVal
            ctx.scope.set(varName, value: .object(dict))
        }

        register("variables.create_object") { step, ctx in
            let raw = try ctx.evalString(step, "InitialJSON").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty || raw == "{}" {
                ctx.setOutput(step, key: "CustomObject", value: .object([:]))
                return
            }
            let parsed = try PADValue.fromJSONString(raw)
            guard case .object = parsed else {
                throw FlowRuntimeError("InitialJSON must be a JSON object ({...})", actionName: "Create custom object")
            }
            ctx.setOutput(step, key: "CustomObject", value: parsed)
        }

        register("variables.remove_property") { step, ctx in
            let varName = ctx.scope.normalizedKey(ctx.param(step, "CustomObject"))
            let prop = try ctx.evalString(step, "PropertyName")
            guard let existing = ctx.scope.get(varName), case .object(var dict) = existing else {
                throw FlowRuntimeError("'\(varName)' is not a Custom Object")
            }
            if dict.removeValue(forKey: prop) == nil {
                if let ciKey = dict.keys.first(where: { $0.caseInsensitiveCompare(prop) == .orderedSame }) {
                    dict.removeValue(forKey: ciKey)
                }
            }
            ctx.scope.set(varName, value: .object(dict))
        }

        register("variables.merge_objects") { step, ctx in
            let first = try ctx.evalValue(step, "FirstObject")
            let second = try ctx.evalValue(step, "SecondObject")
            guard case .object(var merged) = first else {
                throw FlowRuntimeError("FirstObject must be a Custom Object")
            }
            guard case .object(let right) = second else {
                throw FlowRuntimeError("SecondObject must be a Custom Object")
            }
            for (k, v) in right {
                if merged[k] == nil, let ciKey = merged.keys.first(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) {
                    merged.removeValue(forKey: ciKey)
                }
                merged[k] = v
            }
            ctx.setOutput(step, key: "MergedObject", value: .object(merged))
        }
    }

    private static func listItemsMatch(_ a: PADValue, _ b: PADValue, ignoreCase: Bool) -> Bool {
        if ignoreCase {
            return a.asString.caseInsensitiveCompare(b.asString) == .orderedSame
        }
        return ExpressionEvaluator.areEqual(a, b)
    }

    private static func requireDataTable(step: FlowStep, key: String, ctx: ExecutionContext) throws -> PADDataTable {
        let val = try ctx.evalValue(step, key)
        guard case .dataTable(let table) = val else {
            throw FlowRuntimeError("'\(ctx.param(step, key))' is not a DataTable")
        }
        return table
    }

    private static func resolveColumnIndex(_ colRaw: String, in table: PADDataTable) throws -> Int {
        if let namedIdx = table.columnIndex(named: colRaw) {
            return namedIdx
        }
        let maxWidth = max(table.columns.count, table.rows.map(\.count).max() ?? 0)
        if let idx = Int(colRaw.trimmingCharacters(in: .whitespaces)), idx >= 0, (maxWidth == 0 || idx < maxWidth) {
            return idx
        }
        throw FlowRuntimeError("Column '\(colRaw)' not found in DataTable")
    }

    private static func mutateList(step: FlowStep, key: String, ctx: ExecutionContext, _ body: (inout [PADValue]) throws -> Void) throws {
        let varName = ctx.scope.normalizedKey(ctx.param(step, key))
        let existing = try ctx.scope.get(varName) ?? ctx.evalValue(step, key)
        var arr = existing.asList
        try body(&arr)
        ctx.scope.set(varName, value: .list(arr))
    }

    private static func mutateDataTable(step: FlowStep, key: String, ctx: ExecutionContext, _ body: (inout PADDataTable) throws -> Void) throws {
        let varName = ctx.scope.normalizedKey(ctx.param(step, key))
        let existing = try ctx.scope.get(varName) ?? ctx.evalValue(step, key)
        guard case .dataTable(var table) = existing else {
            throw FlowRuntimeError("'\(varName)' is not a DataTable")
        }
        try body(&table)
        ctx.scope.set(varName, value: .dataTable(table))
    }
}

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
    func registerExcel() {
        register("excel.launch") { step, ctx in
            let mode = try ctx.evalString(step, "LaunchMode")
            let id = "excel_\(UUID().uuidString.prefix(6))"
            let session: ExcelWorkbookSession
            if mode == "And open the following document" {
                let path = (try ctx.evalString(step, "DocumentPath") as NSString).expandingTildeInPath
                session = try ExcelWorkbookSession.open(path: path, id: id)
            } else {
                session = ExcelWorkbookSession(id: id)
            }
            ctx.excelSessions[id] = session
            ctx.setOutput(step, key: "ExcelInstance", value: .excelInstance(id))
        }

        register("excel.read") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let sheet = session.activeSheet
            let mode = try ctx.evalString(step, "RetrieveMode")
            let firstHeaders = try ctx.evalBool(step, "FirstLineHeaders")

            if mode == "The value of a single cell" {
                let col = ExcelWorkbookSession.columnNumber(from: try ctx.evalString(step, "StartColumn"))
                let row = max(1, try ctx.evalInt(step, "StartRow"))
                ctx.setOutput(step, key: "ExcelData", value: .text(sheet.getCell(row1Based: row, col1Based: col)))
                return
            }

            let startRow: Int
            let endRow: Int
            let startCol: Int
            let endCol: Int

            if mode == "Values from a range of cells" {
                startCol = ExcelWorkbookSession.columnNumber(from: try ctx.evalString(step, "StartColumn"))
                startRow = max(1, try ctx.evalInt(step, "StartRow"))
                endCol = max(startCol, ExcelWorkbookSession.columnNumber(from: try ctx.evalString(step, "EndColumn")))
                endRow = max(startRow, try ctx.evalInt(step, "EndRow"))
            } else {
                startCol = 1
                startRow = 1
                endRow = max(1, sheet.firstFreeRow - 1)
                endCol = max(1, sheet.firstFreeColumn - 1)
            }

            var grid: [[String]] = []
            for r in startRow...endRow {
                var rowArr: [String] = []
                for c in startCol...endCol {
                    rowArr.append(sheet.getCell(row1Based: r, col1Based: c))
                }
                grid.append(rowArr)
            }

            var cols: [String]
            if firstHeaders, let headerRow = grid.first {
                cols = headerRow.enumerated().map { idx, val in val.isEmpty ? "Column\(idx + 1)" : val }
                grid.removeFirst()
            } else {
                cols = (startCol...endCol).map { ExcelWorkbookSession.columnLetters(from: $0) }
            }
            let rows = grid.map { r in r.map { PADValue.text($0) } }
            ctx.setOutput(step, key: "ExcelData", value: .dataTable(PADDataTable(columns: cols, rows: rows)))
        }

        register("excel.write") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let val = try ctx.evalValue(step, "ValueToWrite")
            let col = ExcelWorkbookSession.columnNumber(from: try ctx.evalString(step, "Column"))
            let row = max(1, try ctx.evalInt(step, "Row"))
            var sheet = session.activeSheet

            switch val {
            case .dataTable(let table):
                for (rOffset, rVals) in table.rows.enumerated() {
                    for (cOffset, cell) in rVals.enumerated() {
                        sheet.setCell(row1Based: row + rOffset, col1Based: col + cOffset, value: cell.asString)
                    }
                }
            case .list(let items):
                for (offset, item) in items.enumerated() {
                    sheet.setCell(row1Based: row + offset, col1Based: col, value: item.asString)
                }
            default:
                sheet.setCell(row1Based: row, col1Based: col, value: val.asString)
            }
            session.activeSheet = sheet
        }

        register("excel.get_first_free") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let sheet = session.activeSheet
            ctx.setOutput(step, key: "FirstFreeColumn", value: .number(Double(sheet.firstFreeColumn)))
            ctx.setOutput(step, key: "FirstFreeRow", value: .number(Double(sheet.firstFreeRow)))
        }

        register("excel.add_worksheet") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let name = try ctx.evalString(step, "Name")
            session.sheets.append(ExcelSheetModel(name: name))
            session.activeSheetIndex = session.sheets.count - 1
        }

        register("excel.set_active_worksheet") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let key = try ctx.evalString(step, "NameOrIndex")
            if let idx = Int(key), idx >= 1, idx <= session.sheets.count {
                session.activeSheetIndex = idx - 1
            } else if let idx = session.sheets.firstIndex(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame }) {
                session.activeSheetIndex = idx
            } else {
                throw FlowRuntimeError("Worksheet '\(key)' not found")
            }
        }

        register("excel.insert_row") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let row = max(1, try ctx.evalInt(step, "RowIndex"))
            var sheet = session.activeSheet
            let idx = min(row - 1, sheet.cells.count)
            sheet.cells.insert([], at: idx)
            session.activeSheet = sheet
        }

        register("excel.delete_row") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let row = max(1, try ctx.evalInt(step, "RowIndex"))
            var sheet = session.activeSheet
            let idx = row - 1
            if idx >= 0 && idx < sheet.cells.count {
                sheet.cells.remove(at: idx)
            }
            session.activeSheet = sheet
        }

        register("excel.save") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            let mode = try ctx.evalString(step, "SaveMode")
            let path = mode == "Save document as" ? (try ctx.evalString(step, "DocumentPath") as NSString).expandingTildeInPath : nil
            try session.save(to: path)
        }

        register("excel.close") { step, ctx in
            let session = try Self.resolveExcel(step, ctx)
            if (try ctx.evalString(step, "BeforeClosing")) == "Save document" {
                try session.save()
            }
            ctx.excelSessions.removeValue(forKey: session.id)
        }
    }

    private static func resolveExcel(_ step: FlowStep, _ ctx: ExecutionContext) throws -> ExcelWorkbookSession {
        let val = try ctx.evalValue(step, "ExcelInstance")
        let id: String
        if case .excelInstance(let eid) = val { id = eid } else { id = val.asString }
        guard let session = ctx.excelSessions[id] else {
            throw FlowRuntimeError("Excel instance '\(id)' is not open")
        }
        return session
    }
}

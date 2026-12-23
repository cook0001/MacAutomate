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

public struct ExcelSheetModel: Sendable {
    public var name: String
    public var cells: [[String]] // 0-indexed rows/cols
    public var originalRelativePath: String?

    public init(name: String, cells: [[String]] = [], originalRelativePath: String? = nil) {
        self.name = name
        self.cells = cells
        self.originalRelativePath = originalRelativePath
    }

    public mutating func ensureSize(row: Int, col: Int) {
        while cells.count <= row { cells.append([]) }
        while cells[row].count <= col { cells[row].append("") }
    }

    public mutating func setCell(row1Based: Int, col1Based: Int, value: String) {
        let r = max(0, row1Based - 1)
        let c = max(0, col1Based - 1)
        ensureSize(row: r, col: c)
        cells[r][c] = value
    }

    public func getCell(row1Based: Int, col1Based: Int) -> String {
        let r = row1Based - 1
        let c = col1Based - 1
        guard r >= 0, r < cells.count, c >= 0, c < cells[r].count else { return "" }
        return cells[r][c]
    }

    public var firstFreeRow: Int {
        var maxRow = 0
        for (idx, row) in cells.enumerated() {
            if row.contains(where: { !$0.isEmpty }) {
                maxRow = idx + 1
            }
        }
        return maxRow + 1
    }

    public var firstFreeColumn: Int {
        var maxCol = 0
        for row in cells {
            for (cIdx, val) in row.enumerated() where !val.isEmpty {
                maxCol = max(maxCol, cIdx + 1)
            }
        }
        return maxCol + 1
    }
}

public final class ExcelWorkbookSession: @unchecked Sendable {
    public let id: String
    public var filePath: String?
    public var sourceArchivePath: String?
    public var sheets: [ExcelSheetModel]
    public var activeSheetIndex: Int = 0

    public init(
        id: String,
        filePath: String? = nil,
        sheets: [ExcelSheetModel] = [ExcelSheetModel(name: "Sheet1")],
        sourceArchivePath: String? = nil
    ) {
        self.id = id
        self.filePath = filePath
        self.sourceArchivePath = sourceArchivePath
        self.sheets = sheets.isEmpty ? [ExcelSheetModel(name: "Sheet1")] : sheets
    }

    public var activeSheet: ExcelSheetModel {
        get {
            guard !sheets.isEmpty else { return ExcelSheetModel(name: "Sheet1") }
            let idx = max(0, min(activeSheetIndex, sheets.count - 1))
            return sheets[idx]
        }
        set {
            if sheets.isEmpty {
                sheets = [newValue]
                activeSheetIndex = 0
                return
            }
            let idx = max(0, min(activeSheetIndex, sheets.count - 1))
            sheets[idx] = newValue
        }
    }

    public static func columnNumber(from ref: String) -> Int {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        if let num = Int(trimmed) { return max(1, num) }
        var result = 0
        for ch in trimmed.uppercased() {
            if let ascii = ch.asciiValue, ascii >= 65, ascii <= 90 {
                result = result * 26 + Int(ascii - 64)
            }
        }
        return max(1, result)
    }

    public static func columnLetters(from index1Based: Int) -> String {
        var n = max(1, index1Based)
        var out = ""
        while n > 0 {
            let rem = (n - 1) % 26
            out = String(UnicodeScalar(65 + rem)!) + out
            n = (n - 1) / 26
        }
        return out
    }

    public static func open(path: String, id: String) throws -> ExcelWorkbookSession {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if ext == "csv" || ext == "tsv" {
            let text = try String(contentsOfFile: path, encoding: .utf8)
            let delim: Character = ext == "tsv" ? "\t" : ","
            let rows = parseCSV(text: text, delimiter: delim)
            let sheetName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            return ExcelWorkbookSession(id: id, filePath: path, sheets: [ExcelSheetModel(name: sheetName, cells: rows)])
        }

        let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("xlsx_read_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-qq", "-o", "--", path, "-d", tmpDir.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw NSError(domain: "XLSXArchive", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to unpack .xlsx file at '\(path)'"])
        }

        let sharedStrings = parseSharedStrings(in: tmpDir)
        let sheetDescriptors = parseWorkbookSheets(in: tmpDir)
        var models: [ExcelSheetModel] = []
        let canonicalRoot = tmpDir.standardizedFileURL.path + "/"

        for desc in sheetDescriptors {
            let relativeTarget: String
            if desc.target.hasPrefix("/") {
                relativeTarget = String(desc.target.dropFirst())
            } else if desc.target.hasPrefix("xl/") {
                relativeTarget = desc.target
            } else {
                relativeTarget = "xl/\(desc.target)"
            }
            let sheetURL = tmpDir.appendingPathComponent(relativeTarget).standardizedFileURL
            guard sheetURL.path.hasPrefix(canonicalRoot) else {
                throw NSError(domain: "XLSXArchive", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid worksheet path '\(desc.target)' in workbook archive"])
            }
            if FileManager.default.fileExists(atPath: sheetURL.path) {
                let cells = try parseWorksheetXML(url: sheetURL, sharedStrings: sharedStrings)
                models.append(ExcelSheetModel(name: desc.name, cells: cells, originalRelativePath: relativeTarget))
            }
        }
        return ExcelWorkbookSession(id: id, filePath: path, sheets: models, sourceArchivePath: path)
    }

    public func save(to targetPath: String? = nil) throws {
        let dest = targetPath ?? filePath ?? ""
        guard !dest.isEmpty else {
            throw NSError(domain: "XLSXArchive", code: 2, userInfo: [NSLocalizedDescriptionKey: "No file path specified to save Excel workbook"])
        }
        let ext = URL(fileURLWithPath: dest).pathExtension.lowercased()
        if ext == "csv" || ext == "tsv" {
            let delim = ext == "tsv" ? "\t" : ","
            let table = PADDataTable(columns: [], rows: activeSheet.cells.map { $0.map { .text($0) } })
            try table.toCSVString(delimiter: delim, includeHeaders: false).write(toFile: dest, atomically: true, encoding: .utf8)
            filePath = dest
            return
        }

        let fm = FileManager.default
        let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("xlsx_write_\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let canPatchExisting: Bool
        if let src = sourceArchivePath, fm.fileExists(atPath: src),
           URL(fileURLWithPath: src).pathExtension.lowercased() == "xlsx" {
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-qq", "-o", "--", src, "-d", tmpDir.path]
            try unzip.run()
            unzip.waitUntilExit()
            canPatchExisting = (unzip.terminationStatus == 0)
        } else {
            canPatchExisting = false
        }

        if canPatchExisting {
            try patchUnpackedArchive(in: tmpDir)
        } else {
            try buildFreshArchive(in: tmpDir)
        }

        let destURL = URL(fileURLWithPath: dest)
        try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let stagedZip = tmpDir.deletingLastPathComponent().appendingPathComponent("xlsx_staged_\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: stagedZip) }

        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = tmpDir
        zipProc.arguments = ["-qr", stagedZip.path, "."]
        try zipProc.run()
        zipProc.waitUntilExit()
        guard zipProc.terminationStatus == 0 else {
            throw NSError(domain: "XLSXArchive", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to write .xlsx archive"])
        }
        if fm.fileExists(atPath: destURL.path) {
            _ = try fm.replaceItemAt(destURL, withItemAt: stagedZip)
        } else {
            try fm.moveItem(at: stagedZip, to: destURL)
        }
        filePath = dest
        sourceArchivePath = dest
    }

    /// Patches worksheet <sheetData> in an unpacked existing .xlsx while preserving styles.xml, themes, charts, docProps, column widths, merged cells, and cell style indices.
    private func patchUnpackedArchive(in tmpDir: URL) throws {
        let fm = FileManager.default
        let canonicalRoot = tmpDir.standardizedFileURL.path + "/"
        let sheetsDir = tmpDir.appendingPathComponent("xl/worksheets")
        try fm.createDirectory(at: sheetsDir, withIntermediateDirectories: true)

        var newSheetsToRegister: [(name: String, relPath: String, sheetNum: Int)] = []
        var existingCount = 0

        for idx in sheets.indices {
            let sheet = sheets[idx]
            if let origRel = sheet.originalRelativePath {
                let targetURL = tmpDir.appendingPathComponent(origRel).standardizedFileURL
                if targetURL.path.hasPrefix(canonicalRoot), fm.fileExists(atPath: targetURL.path) {
                    try patchWorksheetXML(at: targetURL, sheet: sheet)
                    existingCount += 1
                    continue
                }
            }
            // Newly added worksheet
            var nextNum = sheets.count + newSheetsToRegister.count + 1
            while fm.fileExists(atPath: sheetsDir.appendingPathComponent("sheet\(nextNum).xml").path) {
                nextNum += 1
            }
            let relPath = "xl/worksheets/sheet\(nextNum).xml"
            let targetURL = tmpDir.appendingPathComponent(relPath)
            try buildWorksheetXML(sheet: sheet).write(to: targetURL, atomically: true, encoding: .utf8)
            sheets[idx].originalRelativePath = relPath
            newSheetsToRegister.append((sheet.name, "worksheets/sheet\(nextNum).xml", nextNum))
        }

        if !newSheetsToRegister.isEmpty {
            try registerAdditionalSheets(newSheetsToRegister, in: tmpDir)
        }
        _ = existingCount
    }

    private func patchWorksheetXML(at url: URL, sheet: ExcelSheetModel) throws {
        let doc = try XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever])
        guard let root = doc.rootElement(),
              let sheetData = Self.childElements(root, localName: "sheetData").first else {
            try buildWorksheetXML(sheet: sheet).write(to: url, atomically: true, encoding: .utf8)
            return
        }

        // Preserve existing per-cell style attribute `s` and per-row attributes (ht, customHeight, s)
        var existingCellStyles: [String: String] = [:]
        var existingRowAttrs: [Int: [XMLNode]] = [:]
        for rowEl in Self.childElements(sheetData, localName: "row") {
            if let rNum = rowEl.attribute(forName: "r")?.stringValue.flatMap(Int.init) {
                let keptAttrs = (rowEl.attributes ?? []).filter { ($0.name ?? "") != "r" }
                if !keptAttrs.isEmpty {
                    existingRowAttrs[rNum] = keptAttrs.compactMap { $0.copy() as? XMLNode }
                }
            }
            for cEl in Self.childElements(rowEl, localName: "c") {
                if let ref = cEl.attribute(forName: "r")?.stringValue,
                   let style = cEl.attribute(forName: "s")?.stringValue {
                    existingCellStyles[ref] = style
                }
            }
        }

        sheetData.setChildren([])
        for (rIdx, row) in sheet.cells.enumerated() {
            let row1 = rIdx + 1
            let rowEl = XMLElement(name: "row")
            if let attr = XMLNode.attribute(withName: "r", stringValue: "\(row1)") as? XMLNode {
                rowEl.addAttribute(attr)
            }
            if let preserved = existingRowAttrs[row1] {
                for a in preserved { rowEl.addAttribute(a) }
            }
            var hasCells = false
            for (cIdx, val) in row.enumerated() where !val.isEmpty {
                hasCells = true
                let ref = "\(Self.columnLetters(from: cIdx + 1))\(row1)"
                let cEl = XMLElement(name: "c")
                if let rAttr = XMLNode.attribute(withName: "r", stringValue: ref) as? XMLNode {
                    cEl.addAttribute(rAttr)
                }
                if let sVal = existingCellStyles[ref],
                   let sAttr = XMLNode.attribute(withName: "s", stringValue: sVal) as? XMLNode {
                    cEl.addAttribute(sAttr)
                }
                if Self.isValidOOXMLNumber(val) {
                    let vEl = XMLElement(name: "v", stringValue: val)
                    cEl.addChild(vEl)
                } else {
                    if let tAttr = XMLNode.attribute(withName: "t", stringValue: "inlineStr") as? XMLNode {
                        cEl.addAttribute(tAttr)
                    }
                    let isEl = XMLElement(name: "is")
                    let tEl = XMLElement(name: "t", stringValue: val)
                    if let spAttr = XMLNode.attribute(withName: "xml:space", stringValue: "preserve") as? XMLNode {
                        tEl.addAttribute(spAttr)
                    }
                    isEl.addChild(tEl)
                    cEl.addChild(isEl)
                }
                rowEl.addChild(cEl)
            }
            if hasCells {
                sheetData.addChild(rowEl)
            }
        }

        try doc.xmlData(options: [.nodeCompactEmptyElement]).write(to: url, options: .atomic)
    }

    private func registerAdditionalSheets(_ additions: [(name: String, relPath: String, sheetNum: Int)], in tmpDir: URL) throws {
        let wbURL = tmpDir.appendingPathComponent("xl/workbook.xml")
        let relsURL = tmpDir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        let ctURL = tmpDir.appendingPathComponent("[Content_Types].xml")

        guard let wbDoc = try? XMLDocument(contentsOf: wbURL, options: [.nodeLoadExternalEntitiesNever]),
              let wbRoot = wbDoc.rootElement(),
              let sheetsEl = Self.childElements(wbRoot, localName: "sheets").first,
              let relDoc = try? XMLDocument(contentsOf: relsURL, options: [.nodeLoadExternalEntitiesNever]),
              let relRoot = relDoc.rootElement(),
              let ctDoc = try? XMLDocument(contentsOf: ctURL, options: [.nodeLoadExternalEntitiesNever]),
              let ctRoot = ctDoc.rootElement() else {
            return
        }

        var usedRIds = Set(Self.descendantElements(relRoot, localName: "Relationship").compactMap { $0.attribute(forName: "Id")?.stringValue })
        var maxSheetId = Self.descendantElements(sheetsEl, localName: "sheet")
            .compactMap { $0.attribute(forName: "sheetId")?.stringValue.flatMap(Int.init) }
            .max() ?? 0
        var nextRIdx = usedRIds.count + 1

        for add in additions {
            while usedRIds.contains("rId\(nextRIdx)") { nextRIdx += 1 }
            let rId = "rId\(nextRIdx)"
            usedRIds.insert(rId)
            maxSheetId += 1

            let relEl = XMLElement(name: "Relationship")
            if let a1 = XMLNode.attribute(withName: "Id", stringValue: rId) as? XMLNode { relEl.addAttribute(a1) }
            if let a2 = XMLNode.attribute(withName: "Type", stringValue: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet") as? XMLNode { relEl.addAttribute(a2) }
            if let a3 = XMLNode.attribute(withName: "Target", stringValue: add.relPath) as? XMLNode { relEl.addAttribute(a3) }
            relRoot.addChild(relEl)

            let sheetEl = XMLElement(name: "sheet")
            if let a1 = XMLNode.attribute(withName: "name", stringValue: add.name) as? XMLNode { sheetEl.addAttribute(a1) }
            if let a2 = XMLNode.attribute(withName: "sheetId", stringValue: "\(maxSheetId)") as? XMLNode { sheetEl.addAttribute(a2) }
            if let a3 = XMLNode.attribute(withName: "r:id", stringValue: rId) as? XMLNode { sheetEl.addAttribute(a3) }
            sheetsEl.addChild(sheetEl)

            let ovEl = XMLElement(name: "Override")
            if let a1 = XMLNode.attribute(withName: "PartName", stringValue: "/xl/\(add.relPath)") as? XMLNode { ovEl.addAttribute(a1) }
            if let a2 = XMLNode.attribute(withName: "ContentType", stringValue: "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml") as? XMLNode { ovEl.addAttribute(a2) }
            ctRoot.addChild(ovEl)
        }

        try wbDoc.xmlData(options: [.nodeCompactEmptyElement]).write(to: wbURL, options: .atomic)
        try relDoc.xmlData(options: [.nodeCompactEmptyElement]).write(to: relsURL, options: .atomic)
        try ctDoc.xmlData(options: [.nodeCompactEmptyElement]).write(to: ctURL, options: .atomic)
    }

    private func buildFreshArchive(in tmpDir: URL) throws {
        let relsDir = tmpDir.appendingPathComponent("_rels")
        let xlDir = tmpDir.appendingPathComponent("xl")
        let xlRelsDir = xlDir.appendingPathComponent("_rels")
        let sheetsDir = xlDir.appendingPathComponent("worksheets")
        try FileManager.default.createDirectory(at: relsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: xlRelsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sheetsDir, withIntermediateDirectories: true)

        let sheetEntries = sheets.enumerated().map { idx, _ in
            "<Override PartName=\"/xl/worksheets/sheet\(idx + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }.joined(separator: "\n")

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          \(sheetEntries)
        </Types>
        """
        try contentTypes.write(to: tmpDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        try rootRels.write(to: relsDir.appendingPathComponent(".rels"), atomically: true, encoding: .utf8)

        var workbookSheetsXML = ""
        var workbookRelsXML = ""
        for idx in sheets.indices {
            let sid = idx + 1
            let safeName = xmlEscape(sheets[idx].name)
            workbookSheetsXML += "<sheet name=\"\(safeName)\" sheetId=\"\(sid)\" r:id=\"rId\(sid)\"/>\n"
            workbookRelsXML += "<Relationship Id=\"rId\(sid)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(sid).xml\"/>\n"
            try buildWorksheetXML(sheet: sheets[idx]).write(to: sheetsDir.appendingPathComponent("sheet\(sid).xml"), atomically: true, encoding: .utf8)
            sheets[idx].originalRelativePath = "xl/worksheets/sheet\(sid).xml"
        }

        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>\(workbookSheetsXML)</sheets>
        </workbook>
        """
        try workbookXML.write(to: xlDir.appendingPathComponent("workbook.xml"), atomically: true, encoding: .utf8)

        let xlRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          \(workbookRelsXML)
        </Relationships>
        """
        try xlRels.write(to: xlRelsDir.appendingPathComponent("workbook.xml.rels"), atomically: true, encoding: .utf8)
    }

    public static func parseCSV(text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == delimiter {
                    row.append(field)
                    field = ""
                } else if c == "\r\n" || c == "\n" || c == "\r" {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    private static func childElements(_ parent: XMLElement, localName: String) -> [XMLElement] {
        (parent.children ?? []).compactMap { $0 as? XMLElement }.filter { ($0.localName ?? $0.name) == localName }
    }

    private static func descendantElements(_ root: XMLElement, localName: String) -> [XMLElement] {
        var result: [XMLElement] = []
        for child in (root.children ?? []).compactMap({ $0 as? XMLElement }) {
            if (child.localName ?? child.name) == localName {
                result.append(child)
            }
            result.append(contentsOf: descendantElements(child, localName: localName))
        }
        return result
    }

    private static func parseSharedStrings(in tmpDir: URL) -> [String] {
        let url = tmpDir.appendingPathComponent("xl/sharedStrings.xml")
        guard let doc = try? XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever]),
              let root = doc.rootElement() else {
            return []
        }
        return childElements(root, localName: "si").map { si in
            descendantElements(si, localName: "t").compactMap(\.stringValue).joined()
        }
    }

    private static func parseWorkbookSheets(in tmpDir: URL) -> [(name: String, target: String)] {
        let wbURL = tmpDir.appendingPathComponent("xl/workbook.xml")
        let relsURL = tmpDir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        var relMap: [String: String] = [:]
        if let relDoc = try? XMLDocument(contentsOf: relsURL, options: [.nodeLoadExternalEntitiesNever]),
           let relRoot = relDoc.rootElement() {
            for r in descendantElements(relRoot, localName: "Relationship") {
                if let rid = r.attribute(forName: "Id")?.stringValue,
                   let target = r.attribute(forName: "Target")?.stringValue {
                    relMap[rid] = target
                }
            }
        }
        guard let wbDoc = try? XMLDocument(contentsOf: wbURL, options: [.nodeLoadExternalEntitiesNever]),
              let wbRoot = wbDoc.rootElement() else {
            return [("Sheet1", "worksheets/sheet1.xml")]
        }
        let sheetNodes = descendantElements(wbRoot, localName: "sheet")
        guard !sheetNodes.isEmpty else {
            return [("Sheet1", "worksheets/sheet1.xml")]
        }
        return sheetNodes.enumerated().map { idx, el in
            let name = el.attribute(forName: "name")?.stringValue ?? "Sheet\(idx + 1)"
            let rId = el.attribute(forName: "r:id")?.stringValue ?? el.attribute(forName: "id")?.stringValue ?? ""
            let target = relMap[rId] ?? "worksheets/sheet\(idx + 1).xml"
            return (name, target)
        }
    }

    private static func parseWorksheetXML(url: URL, sharedStrings: [String]) throws -> [[String]] {
        let doc = try XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever])
        guard let root = doc.rootElement() else { return [] }
        let sheetData = childElements(root, localName: "sheetData").first ?? root
        let rowNodes = childElements(sheetData, localName: "row")
        var grid: [[String]] = []
        for rowEl in rowNodes {
            let rowIdxAttr = rowEl.attribute(forName: "r")?.stringValue.flatMap(Int.init)
            let row0 = max(0, (rowIdxAttr ?? (grid.count + 1)) - 1)
            while grid.count <= row0 { grid.append([]) }
            let cellNodes = childElements(rowEl, localName: "c")
            var nextFallbackCol = 0
            for cEl in cellNodes {
                let ref = cEl.attribute(forName: "r")?.stringValue ?? ""
                let col0 = parseCellColumn0Based(ref) ?? nextFallbackCol
                nextFallbackCol = col0 + 1
                while grid[row0].count <= col0 { grid[row0].append("") }
                let cellType = cEl.attribute(forName: "t")?.stringValue ?? ""
                let vText = childElements(cEl, localName: "v").first?.stringValue
                let inlineText = childElements(cEl, localName: "is").first.map {
                    descendantElements($0, localName: "t").compactMap(\.stringValue).joined()
                }
                let value: String
                if cellType == "s", let idxStr = vText, let idx = Int(idxStr), idx >= 0, idx < sharedStrings.count {
                    value = sharedStrings[idx]
                } else if cellType == "inlineStr" {
                    value = inlineText ?? ""
                } else if cellType == "b" {
                    value = (vText == "1") ? "True" : "False"
                } else {
                    value = vText ?? inlineText ?? ""
                }
                grid[row0][col0] = value
            }
        }
        return grid
    }

    private static func parseCellColumn0Based(_ ref: String) -> Int? {
        let letters = String(ref.prefix(while: { $0.isLetter }))
        guard !letters.isEmpty else { return nil }
        return columnNumber(from: letters) - 1
    }

    private func buildWorksheetXML(sheet: ExcelSheetModel) -> String {
        var rowsXML = ""
        for (rIdx, row) in sheet.cells.enumerated() {
            var cellsXML = ""
            for (cIdx, val) in row.enumerated() where !val.isEmpty {
                let ref = "\(Self.columnLetters(from: cIdx + 1))\(rIdx + 1)"
                if Self.isValidOOXMLNumber(val) {
                    cellsXML += "<c r=\"\(ref)\"><v>\(val)</v></c>"
                } else {
                    cellsXML += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xmlEscape(val))</t></is></c>"
                }
            }
            if !cellsXML.isEmpty {
                rowsXML += "<row r=\"\(rIdx + 1)\">\(cellsXML)</row>\n"
            }
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>\(rowsXML)</sheetData>
        </worksheet>
        """
    }

    private static func isValidOOXMLNumber(_ val: String) -> Bool {
        guard !val.isEmpty, val.trimmingCharacters(in: .whitespacesAndNewlines) == val else { return false }
        let lower = val.lowercased()
        if lower.hasPrefix("0x") || lower.hasPrefix("-0x") || lower.hasPrefix("+0x") { return false }
        if val.hasPrefix("0") && val.count > 1 && !val.hasPrefix("0.") { return false }
        if val.hasPrefix("-0") && val.count > 2 && !val.hasPrefix("-0.") { return false }
        guard let d = Double(val), d.isFinite else { return false }
        return true
    }

    private func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&apos;")
    }
}

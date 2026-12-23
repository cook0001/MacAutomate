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
    func registerFileFolderCompression() {
        // MARK: File
        register("file.copy") { step, ctx in
            let src = Self.expandTilde(try ctx.evalString(step, "SourcePath"))
            let dst = Self.expandTilde(try ctx.evalString(step, "DestinationPath"))
            let ifExists = try ctx.evalString(step, "IfExists")
            let target = Self.resolveDestinationFile(src: src, dst: dst)
            try FileManager.default.createDirectory(atPath: URL(fileURLWithPath: target).deletingLastPathComponent().path, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: target) {
                switch ifExists {
                case "Do nothing":
                    ctx.setOutput(step, key: "CopiedFiles", value: .list([]))
                    return
                case "Error":
                    throw FlowRuntimeError("Destination file already exists: \(target)")
                default:
                    try FileManager.default.removeItem(atPath: target)
                }
            }
            try FileManager.default.copyItem(atPath: src, toPath: target)
            ctx.setOutput(step, key: "CopiedFiles", value: .list([.file(PADFileInfo(fullName: target))]))
        }

        register("file.move") { step, ctx in
            let src = Self.expandTilde(try ctx.evalString(step, "SourcePath"))
            let dst = Self.expandTilde(try ctx.evalString(step, "DestinationPath"))
            let ifExists = try ctx.evalString(step, "IfExists")
            let target = Self.resolveDestinationFile(src: src, dst: dst)
            try FileManager.default.createDirectory(atPath: URL(fileURLWithPath: target).deletingLastPathComponent().path, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: target) {
                if ifExists == "Do nothing" {
                    ctx.setOutput(step, key: "MovedFiles", value: .list([]))
                    return
                }
                try FileManager.default.removeItem(atPath: target)
            }
            try FileManager.default.moveItem(atPath: src, toPath: target)
            ctx.setOutput(step, key: "MovedFiles", value: .list([.file(PADFileInfo(fullName: target))]))
        }

        register("file.delete") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let trash = try ctx.evalBool(step, "MoveToTrash")
            let url = URL(fileURLWithPath: path)
            if trash {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } else {
                try FileManager.default.removeItem(at: url)
            }
        }

        register("file.rename") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let newName = try ProcessRunner.validateSinglePathComponent(try ctx.evalString(step, "NewName"), field: "new file name")
            let ifExists = try ctx.evalString(step, "IfExists")
            let url = URL(fileURLWithPath: path)
            let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
            if FileManager.default.fileExists(atPath: dest.path) {
                if ifExists == "Overwrite" {
                    try FileManager.default.removeItem(at: dest)
                } else {
                    ctx.setOutput(step, key: "RenamedFile", value: .file(PADFileInfo(fullName: path)))
                    return
                }
            }
            try FileManager.default.moveItem(at: url, to: dest)
            ctx.setOutput(step, key: "RenamedFile", value: .file(PADFileInfo(fullName: dest.path)))
        }

        register("file.read_text") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let mode = try ctx.evalString(step, "StoreContentAs")
            let text = try String(contentsOfFile: path, encoding: .utf8)
            if mode.hasPrefix("List") {
                let lines = text.components(separatedBy: .newlines).map { PADValue.text($0) }
                ctx.setOutput(step, key: "FileContents", value: .list(lines))
            } else {
                ctx.setOutput(step, key: "FileContents", value: .text(text))
            }
        }

        register("file.write_text") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let text = try ctx.evalString(step, "TextToWrite")
            let appendNL = try ctx.evalBool(step, "AppendNewLine")
            let mode = try ctx.evalString(step, "IfFileExists")
            let payload = appendNL ? (text + "\n") : text
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if mode == "Append content" && FileManager.default.fileExists(atPath: path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(payload.utf8))
            } else {
                try payload.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        register("file.read_csv") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let delimStr = try ctx.evalString(step, "Delimiter")
            let delim: Character = delimStr == "Tab" ? "\t" : (delimStr.first ?? ",")
            let hasHeaders = try ctx.evalBool(step, "FirstLineContainsColumnNames")
            let trim = try ctx.evalBool(step, "TrimFields")
            let text = try String(contentsOfFile: path, encoding: .utf8)
            var parsed = ExcelWorkbookSession.parseCSV(text: text, delimiter: delim)
            if trim {
                parsed = parsed.map { $0.map { $0.trimmingCharacters(in: .whitespaces) } }
            }
            var columns: [String] = []
            if hasHeaders, let first = parsed.first {
                columns = first
                parsed.removeFirst()
            } else if let maxCols = parsed.map(\.count).max(), maxCols > 0 {
                columns = (1...maxCols).map { "Column\($0)" }
            }
            let rows = parsed.map { row in row.map { PADValue.text($0) } }
            ctx.setOutput(step, key: "CSVTable", value: .dataTable(PADDataTable(columns: columns, rows: rows)))
        }

        register("file.write_csv") { step, ctx in
            let val = try ctx.evalValue(step, "VariableToWrite")
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let delimStr = try ctx.evalString(step, "Delimiter")
            let delim = delimStr == "Tab" ? "\t" : delimStr
            let includeHeaders = try ctx.evalBool(step, "IncludeHeaders")
            let ifExists = try ctx.evalString(step, "IfFileExists")

            let existingSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
            let isAppendingNonEmpty = (ifExists == "Append" && existingSize > 0)
            let csv: String
            switch val {
            case .dataTable(let table):
                csv = table.toCSVString(delimiter: delim, includeHeaders: includeHeaders && !isAppendingNonEmpty)
            case .list(let items):
                let table = PADDataTable(columns: ["Value"], rows: items.map { [$0] })
                csv = table.toCSVString(delimiter: delim, includeHeaders: includeHeaders && !isAppendingNonEmpty)
            case .object(let dict):
                let sortedKeys = dict.keys.sorted()
                let table = PADDataTable(columns: sortedKeys, rows: [sortedKeys.map { dict[$0] ?? .empty }])
                csv = table.toCSVString(delimiter: delim, includeHeaders: includeHeaders && !isAppendingNonEmpty)
            default:
                let table = PADDataTable(columns: ["Value"], rows: [[val]])
                csv = table.toCSVString(delimiter: delim, includeHeaders: false)
            }

            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if isAppendingNonEmpty {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(("\n" + csv).utf8))
            } else {
                try csv.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        register("file.get_path_part") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let info = PADFileInfo(fullName: path)
            ctx.setOutput(step, key: "Directory", value: .text(info.directory))
            ctx.setOutput(step, key: "FileName", value: .text(info.name))
            ctx.setOutput(step, key: "FileNameNoExtension", value: .text(info.nameWithoutExtension))
            ctx.setOutput(step, key: "FileExtension", value: .text(info.fileExtension))
        }

        register("file.get_temp_file") { step, ctx in
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_\(UUID().uuidString).tmp")
            FileManager.default.createFile(atPath: url.path, contents: Data())
            ctx.setOutput(step, key: "TempFile", value: .file(PADFileInfo(fullName: url.path)))
        }

        register("file.wait_for_file") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let waitCreated = (try ctx.evalString(step, "Condition")) != "Deleted"
            let timeout = max(0.1, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                try Task.checkCancellation()
                let exists = FileManager.default.fileExists(atPath: path)
                if exists == waitCreated { return }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for file '\(path)'")
        }

        register("file.to_base64") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            ctx.setOutput(step, key: "Base64Text", value: .text(data.base64EncodedString()))
        }

        register("file.from_base64") { step, ctx in
            let b64 = try ctx.evalString(step, "Base64Text")
            let path = Self.expandTilde(try ctx.evalString(step, "FilePath"))
            guard let data = Data(base64Encoded: b64) else {
                throw FlowRuntimeError("Invalid Base64 data")
            }
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }

        // MARK: Folder
        register("folder.get_special") { step, ctx in
            let name = try ctx.evalString(step, "SpecialFolder")
            let dir: String
            switch name {
            case "Desktop": dir = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? "\(NSHomeDirectory())/Desktop"
            case "Documents": dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path ?? "\(NSHomeDirectory())/Documents"
            case "Downloads": dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? "\(NSHomeDirectory())/Downloads"
            case "Applications": dir = "/Applications"
            case "Temporary": dir = NSTemporaryDirectory()
            default: dir = NSHomeDirectory()
            }
            ctx.setOutput(step, key: "SpecialFolderPath", value: .folder(PADFolderInfo(fullName: dir)))
        }

        register("folder.create") { step, ctx in
            let parent = Self.expandTilde(try ctx.evalString(step, "ParentFolder"))
            let name = try ProcessRunner.validateSinglePathComponent(try ctx.evalString(step, "FolderName"), field: "folder name")
            let dest = URL(fileURLWithPath: parent).appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            ctx.setOutput(step, key: "NewFolder", value: .folder(PADFolderInfo(fullName: dest.path)))
        }

        register("folder.delete") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FolderPath"))
            let trash = try ctx.evalBool(step, "MoveToTrash")
            let url = URL(fileURLWithPath: path)
            if trash {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } else {
                try FileManager.default.removeItem(at: url)
            }
        }

        register("folder.empty") { step, ctx in
            let path = Self.expandTilde(try ctx.evalString(step, "FolderPath"))
            let items = try FileManager.default.contentsOfDirectory(atPath: path)
            for item in items {
                try FileManager.default.removeItem(atPath: (path as NSString).appendingPathComponent(item))
            }
        }

        register("folder.copy") { step, ctx in
            let src = Self.expandTilde(try ctx.evalString(step, "SourceFolder"))
            let dstParent = Self.expandTilde(try ctx.evalString(step, "DestinationFolder"))
            let overwrite = try ctx.evalBool(step, "Overwrite")
            let dest = URL(fileURLWithPath: dstParent).appendingPathComponent(URL(fileURLWithPath: src).lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) && overwrite {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: URL(fileURLWithPath: src), to: dest)
            ctx.setOutput(step, key: "CopiedFolder", value: .folder(PADFolderInfo(fullName: dest.path)))
        }

        register("folder.move") { step, ctx in
            let src = Self.expandTilde(try ctx.evalString(step, "SourceFolder"))
            let dstParent = Self.expandTilde(try ctx.evalString(step, "DestinationFolder"))
            let dest = URL(fileURLWithPath: dstParent).appendingPathComponent(URL(fileURLWithPath: src).lastPathComponent)
            try FileManager.default.moveItem(at: URL(fileURLWithPath: src), to: dest)
            ctx.setOutput(step, key: "MovedFolder", value: .folder(PADFolderInfo(fullName: dest.path)))
        }

        register("folder.rename") { step, ctx in
            let src = Self.expandTilde(try ctx.evalString(step, "FolderPath"))
            let newName = try ProcessRunner.validateSinglePathComponent(try ctx.evalString(step, "NewName"), field: "new folder name")
            let url = URL(fileURLWithPath: src)
            let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
            try FileManager.default.moveItem(at: url, to: dest)
            ctx.setOutput(step, key: "RenamedFolder", value: .folder(PADFolderInfo(fullName: dest.path)))
        }

        register("folder.get_files") { step, ctx in
            let folder = Self.expandTilde(try ctx.evalString(step, "FolderPath"))
            let filter = try ctx.evalString(step, "FileFilter")
            let recursive = try ctx.evalBool(step, "IncludeSubfolders")
            let files = try Self.listFolderItems(folder: folder, isDirTarget: false, filter: filter, recursive: recursive)
            ctx.setOutput(step, key: "Files", value: .list(files.map { .file(PADFileInfo(fullName: $0)) }))
        }

        register("folder.get_subfolders") { step, ctx in
            let folder = Self.expandTilde(try ctx.evalString(step, "FolderPath"))
            let recursive = try ctx.evalBool(step, "IncludeSubfolders")
            let dirs = try Self.listFolderItems(folder: folder, isDirTarget: true, filter: "*", recursive: recursive)
            ctx.setOutput(step, key: "Folders", value: .list(dirs.map { .folder(PADFolderInfo(fullName: $0)) }))
        }

        // MARK: Compression
        register("compression.zip") { step, ctx in
            let archive = Self.expandTilde(try ctx.evalString(step, "ArchivePath"))
            let srcVal = try ctx.evalValue(step, "SourcePaths")
            let sources: [String]
            if case .list(let items) = srcVal {
                sources = items.map { Self.expandTilde($0.asString) }
            } else {
                let raw = srcVal.asString
                let sep: Character = raw.contains("\n") ? "\n" : ","
                sources = raw.split(separator: sep).map { Self.expandTilde(String($0).trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            }
            guard !sources.isEmpty else { throw FlowRuntimeError("No source files specified for ZIP") }
            let archiveURL = URL(fileURLWithPath: archive)
            try FileManager.default.createDirectory(at: archiveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: archive) { try FileManager.default.removeItem(atPath: archive) }

            for src in sources {
                let srcURL = URL(fileURLWithPath: src)
                let res = try await ProcessRunner.run(
                    executable: "/usr/bin/zip",
                    arguments: ["-rq", archiveURL.path, "--", srcURL.lastPathComponent],
                    workingDirectory: srcURL.deletingLastPathComponent().path
                )
                guard res.exitCode == 0 else {
                    throw FlowRuntimeError("ZIP compression failed (exit \(res.exitCode)): \(res.stderr)")
                }
            }
            ctx.setOutput(step, key: "ZipFile", value: .file(PADFileInfo(fullName: archive)))
        }

        register("compression.unzip") { step, ctx in
            let archive = Self.expandTilde(try ctx.evalString(step, "ArchivePath"))
            let dest = Self.expandTilde(try ctx.evalString(step, "DestinationFolder"))
            try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
            let res = try await ProcessRunner.run(
                executable: "/usr/bin/unzip",
                arguments: ["-qq", "-o", "--", archive, "-d", dest]
            )
            guard res.exitCode == 0 else {
                throw FlowRuntimeError("Unzip failed (exit \(res.exitCode)): \(res.stderr)")
            }
        }
    }

    static func expandTilde(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    private static func resolveDestinationFile(src: String, dst: String) -> String {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: dst, isDirectory: &isDir), isDir.boolValue {
            return (dst as NSString).appendingPathComponent(URL(fileURLWithPath: src).lastPathComponent)
        }
        return dst
    }

    private static func listFolderItems(folder: String, isDirTarget: Bool, filter: String, recursive: Bool) throws -> [String] {
        let rootURL = URL(fileURLWithPath: folder)
        var results: [String] = []
        let globPattern = filter.trimmingCharacters(in: .whitespacesAndNewlines)

        func matchesFilter(_ name: String) -> Bool {
            if globPattern.isEmpty || globPattern == "*" { return true }
            return fnmatch(globPattern, name, FNM_CASEFOLD) == 0
        }

        if recursive {
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
                return []
            }
            for case let url as URL in enumerator {
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir == isDirTarget && (isDirTarget || matchesFilter(url.lastPathComponent)) {
                    results.append(url.path)
                }
            }
        } else {
            let items = try FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            for url in items {
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir == isDirTarget && (isDirTarget || matchesFilter(url.lastPathComponent)) {
                    results.append(url.path)
                }
            }
        }
        return results.sorted()
    }
}

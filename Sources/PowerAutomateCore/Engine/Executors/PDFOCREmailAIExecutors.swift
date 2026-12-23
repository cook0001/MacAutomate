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

import AppKit
import Foundation
import PDFKit

extension ActionExecutorRegistry {
    func registerPDFOCREmailAI() {
        // MARK: PDF
        register("pdf.extract_text") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let doc = try Self.openPDFDocument(at: path, password: (try? ctx.evalString(step, "Password")) ?? "")
            let sel = try ctx.evalString(step, "PageSelection")
            let indices = sel == "Range"
                ? Self.parsePageIndices(try ctx.evalString(step, "PageRange"), pageCount: doc.pageCount)
                : Array(0..<doc.pageCount)
            let text = indices.compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
            ctx.setOutput(step, key: "ExtractedPDFText", value: .text(text))
        }

        register("pdf.extract_images") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let destDir = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationFolder"))
            let rawPrefix = try ctx.evalString(step, "FilePrefix")
            let prefix = rawPrefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "page_"
                : try ProcessRunner.validateSinglePathComponent(rawPrefix, field: "file prefix")
            let doc = try Self.openPDFDocument(at: path, password: (try? ctx.evalString(step, "Password")) ?? "")
            try FileManager.default.createDirectory(atPath: destDir, withIntermediateDirectories: true)
            var outFiles: [PADValue] = []
            for idx in 0..<doc.pageCount {
                guard let page = doc.page(at: idx) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale: CGFloat = 2.0
                let imgSize = NSSize(width: bounds.width * scale, height: bounds.height * scale)
                let img = page.thumbnail(of: imgSize, for: .mediaBox)
                if let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    let outURL = URL(fileURLWithPath: destDir).appendingPathComponent("\(prefix)\(idx + 1).png")
                    try png.write(to: outURL)
                    outFiles.append(.file(PADFileInfo(fullName: outURL.path)))
                }
            }
            ctx.setOutput(step, key: "ExtractedImages", value: .list(outFiles))
        }

        register("pdf.extract_pages") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let rangeStr = try ctx.evalString(step, "PageRange")
            let destPath = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationPath"))
            let srcDoc = try Self.openPDFDocument(at: path, password: (try? ctx.evalString(step, "Password")) ?? "")
            let indices = Self.parsePageIndices(rangeStr, pageCount: srcDoc.pageCount)
            let outDoc = PDFDocument()
            for (insertIdx, pageIdx) in indices.enumerated() {
                if let page = srcDoc.page(at: pageIdx) {
                    outDoc.insert(page, at: insertIdx)
                }
            }
            let outURL = URL(fileURLWithPath: destPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard outDoc.write(to: outURL) else {
                throw FlowRuntimeError("Failed to write extracted PDF to '\(destPath)'")
            }
            ctx.setOutput(step, key: "ExtractedPDFFile", value: .file(PADFileInfo(fullName: destPath)))
        }

        register("pdf.merge") { step, ctx in
            let srcVal = try ctx.evalValue(step, "SourceFiles")
            let destPath = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationPath"))
            let files: [String]
            if case .list(let items) = srcVal {
                files = items.map { ProcessRunner.expandPath($0.asString) }
            } else {
                let raw = srcVal.asString
                let sep: Character = raw.contains("\n") ? "\n" : ","
                files = raw.split(separator: sep).map { ProcessRunner.expandPath(String($0).trimmingCharacters(in: .whitespaces)) }
            }
            let merged = PDFDocument()
            let pw = (try? ctx.evalString(step, "Password")) ?? ""
            for file in files where !file.isEmpty {
                let doc = try Self.openPDFDocument(at: file, password: pw)
                for i in 0..<doc.pageCount {
                    if let page = doc.page(at: i) {
                        merged.insert(page, at: merged.pageCount)
                    }
                }
            }
            let outURL = URL(fileURLWithPath: destPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard merged.write(to: outURL) else {
                throw FlowRuntimeError("Failed to save merged PDF")
            }
            ctx.setOutput(step, key: "MergedPDFFile", value: .file(PADFileInfo(fullName: destPath)))
        }

        register("pdf.page_count") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let doc = try Self.openPDFDocument(at: path, password: (try? ctx.evalString(step, "Password")) ?? "")
            ctx.setOutput(step, key: "PageCount", value: .number(Double(doc.pageCount)))
        }

        // MARK: OCR (Apple Vision)
        register("ocr.extract_text") { step, ctx in
            let src = try ctx.evalString(step, "Source")
            let accurate = (try ctx.evalString(step, "RecognitionLevel")) != "Fast"
            let data: Data
            if src == "Image file on disk" {
                let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
                data = try Data(contentsOf: URL(fileURLWithPath: path))
            } else if src == "Captured image asset" {
                data = try ctx.resolveImageAsset(step).pngData
            } else {
                data = try await OCRAndVisionService.captureScreenPNGAsync().data
            }
            let result = try OCRAndVisionService.recognizeText(in: data, accurate: accurate)
            ctx.setOutput(step, key: "OCRText", value: .text(result.fullText))
        }

        register("ocr.wait_for_text") { step, ctx in
            let query = try ctx.evalString(step, "TextToFind")
            let timeout = max(0.5, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                try Task.checkCancellation()
                if let hit = try await OCRAndVisionService.findTextOnScreenAsync(query) {
                    ctx.setOutput(step, key: "FoundX", value: .number(Double(hit.screenPoint.x)))
                    ctx.setOutput(step, key: "FoundY", value: .number(Double(hit.screenPoint.y)))
                    return
                }
                try await Task.sleep(nanoseconds: 350_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for text '\(query)' on screen")
        }

        // MARK: Email
        register("email.send") { step, ctx in
            let provider = try ctx.evalString(step, "Provider")
            let to = try ctx.evalString(step, "To")
            let subject = try ctx.evalString(step, "Subject")
            let body = try ctx.evalString(step, "Body")
            let attachment = ProcessRunner.expandPath(try ctx.evalString(step, "Attachment"))

            if provider == "SMTP Server" {
                let server = try ctx.evalString(step, "SMTPServer").trimmingCharacters(in: .whitespacesAndNewlines)
                let user = Self.sanitizeHeaderValue(try ctx.evalString(step, "Username"))
                let pass = try ctx.evalString(step, "Password")
                let safeTo = Self.sanitizeHeaderValue(to)
                let safeSubject = Self.sanitizeHeaderValue(subject)
                let payload = """
                From: \(user)
                To: \(safeTo)
                Subject: \(safeSubject)

                \(body)
                """
                let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_mail_\(UUID().uuidString).eml")
                try Data(payload.utf8).write(to: tmp, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
                defer { try? FileManager.default.removeItem(at: tmp) }

                guard let smtpURL = URL(string: server) else {
                    throw FlowRuntimeError("Invalid SMTP server URL '\(server)'")
                }
                let recipients = safeTo
                    .split(separator: ",")
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .flatMap { ["--mail-rcpt", $0] }
                let extraArgs = ["--ssl-reqd", "--mail-from", user] + recipients + ["--upload-file", tmp.path]
                _ = try await TransferAndMailService.runCurl(
                    url: smtpURL,
                    username: user,
                    password: pass,
                    extraArgs: extraArgs
                )
                return
            }

            let toList = to.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let script: String
            if provider == "Microsoft Outlook" {
                script = """
                on run argv
                    set subj to item 1 of argv
                    set bodyText to item 2 of argv
                    set attPath to item 3 of argv
                    set recipCount to (item 4 of argv) as integer
                    tell application "Microsoft Outlook"
                        set msg to make new outgoing message with properties {subject:subj, plain text content:bodyText}
                        repeat with i from 1 to recipCount
                            set addr to item (4 + i) of argv
                            make new recipient at msg with properties {email address:{address:addr}}
                        end repeat
                        if attPath is not "" then
                            make new attachment at msg with properties {file:(POSIX file attPath)}
                        end if
                        send msg
                    end tell
                end run
                """
            } else {
                script = """
                on run argv
                    set subj to item 1 of argv
                    set bodyText to item 2 of argv
                    set attPath to item 3 of argv
                    set recipCount to (item 4 of argv) as integer
                    tell application "Mail"
                        set newMsg to make new outgoing message with properties {subject:subj, content:(bodyText & linefeed), visible:false}
                        tell newMsg
                            repeat with i from 1 to recipCount
                                set addr to item (4 + i) of argv
                                make new to recipient at end of to recipients with properties {address:addr}
                            end repeat
                            if attPath is not "" then
                                make new attachment with properties {file name:(POSIX file attPath)} at after last paragraph
                            end if
                        end tell
                        send newMsg
                    end tell
                end run
                """
            }
            let argv = [subject, body, attachment, String(toList.count)] + toList
            let res = try await ProcessRunner.runAppleScript(script, arguments: argv)
            if res.exitCode != 0 {
                throw FlowRuntimeError("Email send failed: \(res.stderr)")
            }
        }

        register("email.retrieve") { step, ctx in
            let client = try ctx.evalString(step, "Client")
            let mailbox = try ctx.evalString(step, "Mailbox")
            let maxCount = max(1, try ctx.evalInt(step, "MaxMessages"))
            let unreadOnly = try ctx.evalBool(step, "UnreadOnly")
            let script: String
            let argv: [String]
            if client == "Microsoft Outlook" {
                script = """
                on run argv
                    set maxC to (item 1 of argv) as integer
                    set unreadOnlyFlag to (item 2 of argv) is "1"
                    tell application "Microsoft Outlook"
                        set msgs to messages of inbox
                        set out to ""
                        set c to 0
                        repeat with m in msgs
                            if c >= maxC then exit repeat
                            if (not unreadOnlyFlag) or (not (is read of m)) then
                                set out to out & (subject of m) & tab & (address of sender of m) & tab & (time received of m as string) & linefeed
                                set c to c + 1
                            end if
                        end repeat
                        return out
                    end tell
                end run
                """
                argv = [String(maxCount), unreadOnly ? "1" : "0"]
            } else {
                script = """
                on run argv
                    set boxName to item 1 of argv
                    set maxC to (item 2 of argv) as integer
                    set unreadOnlyFlag to (item 3 of argv) is "1"
                    tell application "Mail"
                        set msgs to messages of mailbox boxName of account 1
                        set out to ""
                        set c to 0
                        repeat with m in msgs
                            if c >= maxC then exit repeat
                            if (not unreadOnlyFlag) or (not (read status of m)) then
                                set out to out & (subject of m) & tab & (sender of m) & tab & (date received of m as string) & linefeed
                                set c to c + 1
                            end if
                        end repeat
                        return out
                    end tell
                end run
                """
                argv = [mailbox, String(maxCount), unreadOnly ? "1" : "0"]
            }
            let res = try await ProcessRunner.runAppleScript(script, arguments: argv)
            if res.exitCode != 0 {
                throw FlowRuntimeError("Retrieve email failed: \(res.stderr)")
            }
            let rows = res.stdout.split(separator: "\n").map { line in
                line.split(separator: "\t", omittingEmptySubsequences: false).map { PADValue.text(String($0)) }
            }
            ctx.setOutput(step, key: "RetrievedEmails", value: .dataTable(PADDataTable(columns: ["Subject", "Sender", "Date"], rows: rows)))
        }

        // MARK: AI Builder (Multi-Provider)
        register("ai.ocr_extract") { step, ctx in
            let src = try ctx.evalString(step, "Source")
            let prompt = try ctx.evalString(step, "Prompt")
            let fmt = try ctx.evalString(step, "OutputFormat")
            let provider = (try? ctx.evalString(step, "Provider")) ?? "auto"
            let model = (try? ctx.evalString(step, "Model")) ?? ""
            let expectJSON = fmt == "Structured JSON object"

            let mime: String
            let bytes: Data
            switch src {
            case "Image or PDF file on disk":
                let path = (try ctx.evalString(step, "FilePath") as NSString).expandingTildeInPath
                mime = AIProviderClient.mimeType(forPath: path)
                bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            case "Captured image asset":
                mime = "image/png"
                bytes = try ctx.resolveImageAsset(step).pngData
            default:
                mime = "image/png"
                bytes = try await OCRAndVisionService.captureScreenPNGAsync().data
            }

            let raw = try await AIProviderClient.generateContent(
                prompt: prompt,
                attachments: [(mime, bytes)],
                provider: provider,
                model: model,
                expectJSON: expectJSON
            )
            ctx.setOutput(step, key: "ExtractedText", value: .text(raw))
            if expectJSON, let parsed = try? PADValue.fromJSONString(AIProviderClient.stripCodeFences(raw)) {
                ctx.setOutput(step, key: "StructuredData", value: parsed)
            } else {
                ctx.setOutput(step, key: "StructuredData", value: .object([:]))
            }
        }

        register("ai.prompt") { step, ctx in
            let prompt = try ctx.evalString(step, "Prompt")
            let sys = try ctx.evalString(step, "SystemInstruction")
            let attPath = (try ctx.evalString(step, "AttachmentPath") as NSString).expandingTildeInPath
            let returnJSON = try ctx.evalBool(step, "ReturnJSON")
            let provider = (try? ctx.evalString(step, "Provider")) ?? "auto"
            let model = (try? ctx.evalString(step, "Model")) ?? ""

            var attachments: [(String, Data)] = []
            if !attPath.isEmpty {
                guard FileManager.default.fileExists(atPath: attPath) else {
                    throw FlowRuntimeError("Attachment file does not exist: \(attPath)", actionName: "Prompt AI model")
                }
                attachments.append((AIProviderClient.mimeType(forPath: attPath), try Data(contentsOf: URL(fileURLWithPath: attPath))))
            }

            let raw = try await AIProviderClient.generateContent(
                prompt: prompt,
                systemInstruction: sys.isEmpty ? nil : sys,
                attachments: attachments,
                provider: provider,
                model: model,
                expectJSON: returnJSON
            )
            ctx.setOutput(step, key: "ResponseText", value: .text(raw))
            if returnJSON, let parsed = try? PADValue.fromJSONString(AIProviderClient.stripCodeFences(raw)) {
                ctx.setOutput(step, key: "ResponseJSON", value: parsed)
            } else {
                ctx.setOutput(step, key: "ResponseJSON", value: .object([:]))
            }
        }

        register("ai.classify") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let cats = try ctx.evalString(step, "Categories")
            let provider = (try? ctx.evalString(step, "Provider")) ?? "auto"
            let model = (try? ctx.evalString(step, "Model")) ?? ""
            let prompt = """
            Classify the following text into exactly one of these categories: [\(cats)].
            Return valid JSON with keys "category" and "reasoning".

            Text:
            \(text)
            """
            let raw = try await AIProviderClient.generateContent(
                prompt: prompt,
                provider: provider,
                model: model,
                expectJSON: true
            )
            let parsed = (try? PADValue.fromJSONString(AIProviderClient.stripCodeFences(raw)))?.asObject ?? [:]
            ctx.setOutput(step, key: "Category", value: .text(parsed["category"]?.asString ?? raw))
            ctx.setOutput(step, key: "Reasoning", value: .text(parsed["reasoning"]?.asString ?? ""))
        }

        register("ai.summarize") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let style = try ctx.evalString(step, "Style")
            let provider = (try? ctx.evalString(step, "Provider")) ?? "auto"
            let model = (try? ctx.evalString(step, "Model")) ?? ""
            let prompt = "Summarize the following text in the format of '\(style)':\n\n\(text)"
            let raw = try await AIProviderClient.generateContent(
                prompt: prompt,
                provider: provider,
                model: model,
                expectJSON: false
            )
            ctx.setOutput(step, key: "Summary", value: .text(raw))
        }

        register("ai.locate_on_screen") { step, ctx in
            let targetDesc = try ctx.evalString(step, "TargetDescription")
            let afterAction = try ctx.evalString(step, "ClickAction")
            let provider = (try? ctx.evalString(step, "Provider")) ?? "auto"
            let model = (try? ctx.evalString(step, "Model")) ?? ""
            let snap = try await OCRAndVisionService.captureScreenPNGAsync()
            let primaryBounds = CGDisplayBounds(CGMainDisplayID())
            let screenSize = (primaryBounds.width > 0 && primaryBounds.height > 0)
                ? primaryBounds.size
                : CGSize(width: snap.width, height: snap.height)

            let prompt = """
            Locate the UI element described as: "\(targetDesc)".
            Return JSON with keys: "found" (boolean), "xNorm" (0.0 to 1.0 center X), "yNorm" (0.0 to 1.0 center Y from top).
            """
            let raw = try await AIProviderClient.generateContent(
                prompt: prompt,
                attachments: [("image/png", snap.data)],
                provider: provider,
                model: model,
                expectJSON: true
            )
            let obj = (try? PADValue.fromJSONString(AIProviderClient.stripCodeFences(raw)))?.asObject ?? [:]
            let found = obj["found"]?.asBool ?? false
            let xNorm = obj["xNorm"]?.asDouble ?? 0
            let yNorm = obj["yNorm"]?.asDouble ?? 0
            let x = xNorm * screenSize.width
            let y = yNorm * screenSize.height

            ctx.setOutput(step, key: "Found", value: .boolean(found))
            ctx.setOutput(step, key: "FoundX", value: .number(x))
            ctx.setOutput(step, key: "FoundY", value: .number(y))

            if found && afterAction != "Return coordinates only" {
                try InputSynthesisService.requireAccessibilityPermission()
                let pt = CGPoint(x: x, y: y)
                if afterAction == "Move mouse" {
                    await InputSynthesisService.moveMouse(to: pt, smooth: true)
                } else {
                    await InputSynthesisService.sendMouseClick(type: afterAction, at: pt)
                }
            }
        }
    }

    private static func openPDFDocument(at path: String, password: String) throws -> PDFDocument {
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
            throw FlowRuntimeError("Could not open PDF '\(path)'")
        }
        if doc.isLocked {
            let resolvedPw = try KeychainVaultService.resolveSecret(explicitSecret: password, credentialName: "").password
            if resolvedPw.isEmpty || !doc.unlock(withPassword: resolvedPw) {
                throw FlowRuntimeError("PDF '\(path)' is password protected and could not be unlocked")
            }
        }
        return doc
    }

    private static func parsePageIndices(_ rangeStr: String, pageCount: Int) -> [Int] {
        var result: [Int] = []
        for token in rangeStr.split(separator: ",") {
            let trimmed = token.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("-") {
                let parts = trimmed.split(separator: "-")
                if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
                    let lo = max(1, min(a, b))
                    let hi = min(pageCount, max(a, b))
                    if lo <= hi { result.append(contentsOf: (lo...hi).map { $0 - 1 }) }
                }
            } else if let n = Int(trimmed), n >= 1, n <= pageCount {
                result.append(n - 1)
            }
        }
        return result
    }

    private static func sanitizeHeaderValue(_ s: String) -> String {
        s.replacingOccurrences(of: "\r", with: "")
         .replacingOccurrences(of: "\n", with: " ")
         .trimmingCharacters(in: .whitespaces)
    }
}

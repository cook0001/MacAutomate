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

import CommonCrypto
import CryptoKit
import Foundation
import NaturalLanguage

extension ActionExecutorRegistry {
    func registerTextDateTimeCryptoXML() {
        // MARK: Text
        register("text.append_line") { step, ctx in
            let orig = try ctx.evalString(step, "Text")
            let line = try ctx.evalString(step, "LineToAppend")
            let out = orig.isEmpty ? line : (orig + "\n" + line)
            ctx.setOutput(step, key: "Result", value: .text(out))
        }

        register("text.get_subtext") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let startMode = try ctx.evalString(step, "StartMode")
            let startPos = startMode == "Start of text" ? 0 : max(0, try ctx.evalInt(step, "StartIndex"))
            let lenMode = try ctx.evalString(step, "LengthMode")
            let chars = Array(text)
            guard startPos < chars.count else {
                ctx.setOutput(step, key: "Subtext", value: .text(""))
                return
            }
            if lenMode == "End of text" {
                ctx.setOutput(step, key: "Subtext", value: .text(String(chars[startPos...])))
            } else {
                let len = max(0, try ctx.evalInt(step, "Length"))
                let endPos = min(chars.count, startPos + len)
                ctx.setOutput(step, key: "Subtext", value: .text(String(chars[startPos..<endPos])))
            }
        }

        register("text.crop") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let mode = try ctx.evalString(step, "Mode")
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            let opts: String.CompareOptions = ignoreCase ? [.caseInsensitive] : []

            var cropped = ""
            var found = false
            switch mode {
            case "Get text before flag":
                let endFlag = try ctx.evalString(step, "EndFlag")
                if !endFlag.isEmpty, let r = text.range(of: endFlag, options: opts) {
                    cropped = String(text[..<r.lowerBound])
                    found = true
                }
            case "Get text after flag":
                let startFlag = try ctx.evalString(step, "StartFlag")
                if !startFlag.isEmpty, let r = text.range(of: startFlag, options: opts) {
                    cropped = String(text[r.upperBound...])
                    found = true
                }
            default:
                let startFlag = try ctx.evalString(step, "StartFlag")
                let endFlag = try ctx.evalString(step, "EndFlag")
                if !startFlag.isEmpty, !endFlag.isEmpty,
                   let r1 = text.range(of: startFlag, options: opts),
                   let r2 = text.range(of: endFlag, options: opts, range: r1.upperBound..<text.endIndex) {
                    cropped = String(text[r1.upperBound..<r2.lowerBound])
                    found = true
                }
            }
            ctx.setOutput(step, key: "CroppedText", value: .text(cropped))
            ctx.setOutput(step, key: "IsFlagFound", value: .boolean(found))
        }

        register("text.pad") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let dir = try ctx.evalString(step, "PadDirection")
            let padStr = try ctx.evalString(step, "PaddingChar")
            let total = max(0, try ctx.evalInt(step, "TotalLength"))
            let fill = padStr.isEmpty ? " " : padStr
            var result = text
            while result.count < total {
                result = (dir == "Left") ? (fill + result) : (result + fill)
            }
            if result.count > total && text.count < total {
                result = (dir == "Left") ? String(result.suffix(total)) : String(result.prefix(total))
            }
            ctx.setOutput(step, key: "PaddedText", value: .text(result))
        }

        register("text.trim") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let mode = try ctx.evalString(step, "TrimMode")
            let trimmed: String
            switch mode {
            case "Start only":
                trimmed = String(text.drop(while: { $0.isWhitespace }))
            case "End only":
                trimmed = String(text.reversed().drop(while: { $0.isWhitespace }).reversed())
            default:
                trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            ctx.setOutput(step, key: "TrimmedText", value: .text(trimmed))
        }

        register("text.reverse") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            ctx.setOutput(step, key: "ReversedText", value: .text(String(text.reversed())))
        }

        register("text.change_case") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let c = try ctx.evalString(step, "CaseType")
            let res: String
            switch c {
            case "Lower case": res = text.lowercased()
            case "Title case": res = text.localizedCapitalized
            case "Sentence case":
                let lower = text.lowercased()
                res = lower.prefix(1).uppercased() + lower.dropFirst()
            default: res = text.uppercased()
            }
            ctx.setOutput(step, key: "Text", value: .text(res))
        }

        register("text.to_number") { step, ctx in
            let raw = try ctx.evalString(step, "Text").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let num = Double(raw) else {
                throw FlowRuntimeError("Cannot convert '\(raw)' to number")
            }
            ctx.setOutput(step, key: "Number", value: .number(num))
        }

        register("text.from_number") { step, ctx in
            let num = try ctx.evalDouble(step, "Number")
            let places = max(0, try ctx.evalInt(step, "DecimalPlaces"))
            let sep = try ctx.evalBool(step, "UseThousandsSeparator")
            let fmt = NumberFormatter()
            fmt.numberStyle = sep ? .decimal : .none
            fmt.minimumFractionDigits = places
            fmt.maximumFractionDigits = places
            ctx.setOutput(step, key: "FormattedNumber", value: .text(fmt.string(from: NSNumber(value: num)) ?? String(num)))
        }

        register("text.to_datetime") { step, ctx in
            let raw = try ctx.evalString(step, "Text")
            let fmt = try ctx.evalString(step, "CustomFormat")
            let parsed: Date?
            if !fmt.isEmpty {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = fmt
                parsed = df.date(from: raw)
            } else {
                parsed = PADValue.parseDate(raw)
            }
            guard let date = parsed else {
                throw FlowRuntimeError("Could not parse '\(raw)' as DateTime")
            }
            ctx.setOutput(step, key: "DateTime", value: .date(date))
        }

        register("text.from_datetime") { step, ctx in
            let val = try ctx.evalValue(step, "DateTime")
            let date = val.asDate ?? Date()
            let fmt = try ctx.evalString(step, "Format")
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = fmt.isEmpty ? "yyyy-MM-dd HH:mm:ss" : fmt
            ctx.setOutput(step, key: "FormattedDateTime", value: .text(df.string(from: date)))
        }

        register("text.random") { step, ctx in
            let length = max(1, try ctx.evalInt(step, "Length"))
            var pool = ""
            if try ctx.evalBool(step, "UseUppercase") { pool += "ABCDEFGHIJKLMNOPQRSTUVWXYZ" }
            if try ctx.evalBool(step, "UseLowercase") { pool += "abcdefghijklmnopqrstuvwxyz" }
            if try ctx.evalBool(step, "UseDigits") { pool += "0123456789" }
            if try ctx.evalBool(step, "UseSymbols") { pool += "!@#$%^&*()-_=+[]" }
            if pool.isEmpty { pool = "abcdefghijklmnopqrstuvwxyz0123456789" }
            let chars = Array(pool)
            let out = String((0..<length).map { _ in chars.randomElement()! })
            ctx.setOutput(step, key: "RandomText", value: .text(out))
        }

        register("text.join") { step, ctx in
            let list = (try ctx.evalValue(step, "List")).asList
            let delim = try ctx.evalString(step, "Delimiter")
            ctx.setOutput(step, key: "JoinedText", value: .text(list.map(\.asString).joined(separator: delim)))
        }

        register("text.split") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let mode = try ctx.evalString(step, "DelimiterType")
            let parts: [String]
            if mode == "Standard" {
                switch try ctx.evalString(step, "StandardDelimiter") {
                case "Space": parts = text.components(separatedBy: " ")
                case "Tab": parts = text.components(separatedBy: "\t")
                default: parts = text.components(separatedBy: .newlines)
                }
            } else if mode == "Regular expression" {
                let pattern = try ctx.evalString(step, "CustomDelimiter")
                let regex = try NSRegularExpression(pattern: pattern)
                let ns = text as NSString
                let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                var res: [String] = []
                var last = 0
                for m in matches {
                    res.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                    last = m.range.location + m.range.length
                }
                res.append(ns.substring(from: last))
                parts = res
            } else {
                let delim = try ctx.evalString(step, "CustomDelimiter")
                parts = text.components(separatedBy: delim)
            }
            ctx.setOutput(step, key: "TextList", value: .list(parts.map { .text($0) }))
        }

        register("text.parse") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let pattern = try ctx.evalString(step, "TextToFind")
            let isRegex = try ctx.evalBool(step, "IsRegEx")
            let firstOnly = try ctx.evalBool(step, "FirstOccurrenceOnly")
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")

            var foundMatches: [String] = []
            var firstPos = -1

            if isRegex {
                var opts: NSRegularExpression.Options = []
                if ignoreCase { opts.insert(.caseInsensitive) }
                let regex = try NSRegularExpression(pattern: pattern, options: opts)
                let ns = text as NSString
                let all = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                for m in all {
                    if firstPos < 0 { firstPos = m.range.location }
                    foundMatches.append(ns.substring(with: m.range))
                    if firstOnly { break }
                }
            } else {
                var searchRange = text.startIndex..<text.endIndex
                let opts: String.CompareOptions = ignoreCase ? [.caseInsensitive] : []
                while let r = text.range(of: pattern, options: opts, range: searchRange) {
                    if firstPos < 0 { firstPos = text.distance(from: text.startIndex, to: r.lowerBound) }
                    foundMatches.append(String(text[r]))
                    if firstOnly { break }
                    searchRange = r.upperBound..<text.endIndex
                }
            }

            ctx.setOutput(step, key: "Match", value: .text(foundMatches.first ?? ""))
            ctx.setOutput(step, key: "Matches", value: .list(foundMatches.map { .text($0) }))
            ctx.setOutput(step, key: "Position", value: .number(Double(firstPos)))
        }

        register("text.replace") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let find = try ctx.evalString(step, "TextToFind")
            let repl = try ctx.evalString(step, "ReplaceWith")
            let isRegex = try ctx.evalBool(step, "IsRegEx")
            let ignoreCase = try ctx.evalBool(step, "IgnoreCase")
            if isRegex {
                var opts: NSRegularExpression.Options = []
                if ignoreCase { opts.insert(.caseInsensitive) }
                let regex = try NSRegularExpression(pattern: find, options: opts)
                let updated = regex.stringByReplacingMatches(
                    in: text,
                    range: NSRange(text.startIndex..., in: text),
                    withTemplate: repl
                )
                ctx.setOutput(step, key: "Replaced", value: .text(updated))
            } else {
                let opts: String.CompareOptions = ignoreCase ? [.caseInsensitive] : []
                ctx.setOutput(step, key: "Replaced", value: .text(text.replacingOccurrences(of: find, with: repl, options: opts)))
            }
        }

        register("text.escape_regex") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            ctx.setOutput(step, key: "EscapedText", value: .text(NSRegularExpression.escapedPattern(for: text)))
        }

        register("text.recognize_entities") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let tagger = NLTagger(tagSchemes: [.nameType])
            tagger.string = text
            var rows: [[PADValue]] = []
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitPunctuation, .omitWhitespace, .joinNames]) { tag, range in
                if let t = tag, [.personalName, .placeName, .organizationName].contains(t) {
                    rows.append([.text(t.rawValue), .text(String(text[range]))])
                }
                return true
            }
            ctx.setOutput(step, key: "Entities", value: .dataTable(PADDataTable(columns: ["Type", "Entity"], rows: rows)))
        }

        // MARK: Date Time
        register("datetime.current") { step, ctx in
            let mode = try ctx.evalString(step, "TimeZone")
            let now = Date()
            let dt: Date
            switch mode {
            case "Current date only":
                dt = Calendar.current.startOfDay(for: now)
            default:
                // Foundation Date already represents an absolute UTC instant; do not shift by local GMT offset.
                dt = now
            }
            ctx.setOutput(step, key: "CurrentDateTime", value: .date(dt))
        }

        register("datetime.add") { step, ctx in
            let base = (try ctx.evalValue(step, "DateTime")).asDate ?? Date()
            let amount = try ctx.evalInt(step, "AddValue")
            let unit = try ctx.evalString(step, "TimeUnit")
            let comp: Calendar.Component
            switch unit {
            case "Seconds": comp = .second
            case "Minutes": comp = .minute
            case "Hours": comp = .hour
            case "Months": comp = .month
            case "Years": comp = .year
            default: comp = .day
            }
            let result = Calendar.current.date(byAdding: comp, value: amount, to: base) ?? base
            ctx.setOutput(step, key: "ResultedDate", value: .date(result))
        }

        register("datetime.subtract") { step, ctx in
            guard let from = (try ctx.evalValue(step, "FromDate")).asDate,
                  let sub = (try ctx.evalValue(step, "SubtractDate")).asDate else {
                throw FlowRuntimeError("Invalid date value in Subtract dates")
            }
            let diffSeconds = from.timeIntervalSince(sub)
            let unit = try ctx.evalString(step, "DifferenceUnit")
            let val: Double
            switch unit {
            case "Seconds": val = diffSeconds
            case "Minutes": val = diffSeconds / 60.0
            case "Hours": val = diffSeconds / 3600.0
            default: val = diffSeconds / 86400.0
            }
            ctx.setOutput(step, key: "TimeDifference", value: .number(val))
        }

        // MARK: Cryptography
        register("crypto.encrypt_text") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let key = try ctx.evalString(step, "Key")
            let sealed = try Self.encryptAES(data: Data(text.utf8), password: key)
            ctx.setOutput(step, key: "EncryptedText", value: .text(sealed.base64EncodedString()))
        }

        register("crypto.decrypt_text") { step, ctx in
            let b64 = try ctx.evalString(step, "EncryptedText")
            let key = try ctx.evalString(step, "Key")
            guard let raw = Data(base64Encoded: b64) else {
                throw FlowRuntimeError("Invalid Base64 ciphertext")
            }
            let plain = try Self.decryptAES(data: raw, password: key)
            ctx.setOutput(step, key: "DecryptedText", value: .text(String(decoding: plain, as: UTF8.self)))
        }

        register("crypto.encrypt_file") { step, ctx in
            let src = ProcessRunner.expandPath(try ctx.evalString(step, "SourceFile"))
            let dst = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationFile"))
            let key = try ctx.evalString(step, "Key")
            let data = try Data(contentsOf: URL(fileURLWithPath: src))
            let sealed = try Self.encryptAES(data: data, password: key)
            let dstURL = URL(fileURLWithPath: dst)
            try FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try sealed.write(to: dstURL, options: .atomic)
        }

        register("crypto.decrypt_file") { step, ctx in
            let src = ProcessRunner.expandPath(try ctx.evalString(step, "SourceFile"))
            let dst = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationFile"))
            let key = try ctx.evalString(step, "Key")
            let data = try Data(contentsOf: URL(fileURLWithPath: src))
            let plain = try Self.decryptAES(data: data, password: key)
            let dstURL = URL(fileURLWithPath: dst)
            try FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try plain.write(to: dstURL, options: .atomic)
        }

        register("crypto.hash_text") { step, ctx in
            let algo = try ctx.evalString(step, "Algorithm")
            let text = try ctx.evalString(step, "Text")
            ctx.setOutput(step, key: "HashedText", value: .text(Self.hashData(Data(text.utf8), algorithm: algo)))
        }

        register("crypto.hash_file") { step, ctx in
            let algo = try ctx.evalString(step, "Algorithm")
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            ctx.setOutput(step, key: "HashedText", value: .text(Self.hashData(data, algorithm: algo)))
        }

        register("crypto.hmac_text") { step, ctx in
            let algo = try ctx.evalString(step, "Algorithm")
            let text = try ctx.evalString(step, "Text")
            let key = try ctx.evalString(step, "Key")
            let symKey = SymmetricKey(data: Data(key.utf8))
            let hex: String
            if algo == "HMAC-SHA512" {
                let mac = HMAC<SHA512>.authenticationCode(for: Data(text.utf8), using: symKey)
                hex = mac.map { String(format: "%02x", $0) }.joined()
            } else {
                let mac = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: symKey)
                hex = mac.map { String(format: "%02x", $0) }.joined()
            }
            ctx.setOutput(step, key: "HashedText", value: .text(hex))
        }

        // MARK: XML
        register("xml.read_file") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let text = try String(contentsOfFile: path, encoding: .utf8)
            _ = try XMLDocument(xmlString: text, options: [.nodeLoadExternalEntitiesNever])
            ctx.setOutput(step, key: "XmlDocument", value: .xmlNode(text))
        }

        register("xml.write_file") { step, ctx in
            let xmlStr = try ctx.evalString(step, "XmlDocument")
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let doc = try XMLDocument(xmlString: xmlStr, options: [.nodeLoadExternalEntitiesNever, .nodePrettyPrint])
            let dstURL = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try doc.xmlString(options: [.nodePrettyPrint]).write(to: dstURL, atomically: true, encoding: .utf8)
        }

        register("xml.execute_xpath") { step, ctx in
            let xmlStr = try ctx.evalString(step, "XmlDocument")
            let xpath = try ctx.evalString(step, "XPath")
            let doc = try XMLDocument(xmlString: xmlStr, options: [.nodeLoadExternalEntitiesNever])
            let nodes = try doc.nodes(forXPath: xpath)
            let vals = nodes.map { PADValue.text($0.stringValue ?? $0.xmlString) }
            ctx.setOutput(step, key: "XPathResults", value: .list(vals))
        }

        register("xml.get_attribute") { step, ctx in
            let doc = try XMLDocument(xmlString: try ctx.evalString(step, "XmlDocument"), options: [.nodeLoadExternalEntitiesNever])
            let nodes = try doc.nodes(forXPath: try ctx.evalString(step, "XPath"))
            let attrName = try ctx.evalString(step, "AttributeName")
            let val = (nodes.first as? XMLElement)?.attribute(forName: attrName)?.stringValue ?? ""
            ctx.setOutput(step, key: "AttributeValue", value: .text(val))
        }

        register("xml.set_attribute") { step, ctx in
            let doc = try XMLDocument(xmlString: try ctx.evalString(step, "XmlDocument"), options: [.nodeLoadExternalEntitiesNever])
            let nodes = try doc.nodes(forXPath: try ctx.evalString(step, "XPath"))
            let attrName = try ctx.evalString(step, "AttributeName")
            let attrVal = try ctx.evalString(step, "AttributeValue")
            for case let el as XMLElement in nodes {
                el.removeAttribute(forName: attrName)
                guard let attrNode = XMLNode.attribute(withName: attrName, stringValue: attrVal) as? XMLNode else {
                    throw FlowRuntimeError("Invalid XML attribute name '\(attrName)'")
                }
                el.addAttribute(attrNode)
            }
            ctx.setOutput(step, key: "UpdatedXml", value: .xmlNode(doc.xmlString(options: [.nodePrettyPrint])))
        }

        register("xml.get_value") { step, ctx in
            let doc = try XMLDocument(xmlString: try ctx.evalString(step, "XmlDocument"), options: [.nodeLoadExternalEntitiesNever])
            let nodes = try doc.nodes(forXPath: try ctx.evalString(step, "XPath"))
            ctx.setOutput(step, key: "ElementValue", value: .text(nodes.first?.stringValue ?? ""))
        }

        register("xml.set_value") { step, ctx in
            let doc = try XMLDocument(xmlString: try ctx.evalString(step, "XmlDocument"), options: [.nodeLoadExternalEntitiesNever])
            let nodes = try doc.nodes(forXPath: try ctx.evalString(step, "XPath"))
            let val = try ctx.evalString(step, "Value")
            for node in nodes { node.stringValue = val }
            ctx.setOutput(step, key: "UpdatedXml", value: .xmlNode(doc.xmlString(options: [.nodePrettyPrint])))
        }
    }

    private static let pbkdf2Magic = Data("MAPB".utf8)
    private static let pbkdf2SaltLength = 16
    private static let pbkdf2Iterations: UInt32 = 100_000

    private static func derivePBKDF2Key(password: String, salt: Data) throws -> SymmetricKey {
        let passData = Data(password.utf8)
        var derived = Data(count: 32)
        let status = derived.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                passData.withUnsafeBytes { passPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passPtr.bindMemory(to: Int8.self).baseAddress,
                        passData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        pbkdf2Iterations,
                        derivedPtr.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw FlowRuntimeError("PBKDF2 key derivation failed (status \(status))")
        }
        return SymmetricKey(data: derived)
    }

    private static func legacySHA256Key(from password: String) -> SymmetricKey {
        SymmetricKey(data: SHA256.hash(data: Data(password.utf8)))
    }

    private static func encryptAES(data: Data, password: String) throws -> Data {
        var salt = Data(count: pbkdf2SaltLength)
        let rc = salt.withUnsafeMutableBytes { ptr in
            SecRandomCopyBytes(kSecRandomDefault, pbkdf2SaltLength, ptr.baseAddress!)
        }
        guard rc == errSecSuccess else {
            throw FlowRuntimeError("Failed to generate random encryption salt")
        }
        let key = try derivePBKDF2Key(password: password, salt: salt)
        let sealed = try AES.GCM.seal(data, using: key)
        guard let combined = sealed.combined else {
            throw FlowRuntimeError("AES encryption produced empty output")
        }
        var output = Data()
        output.append(pbkdf2Magic)
        output.append(salt)
        output.append(combined)
        return output
    }

    private static func decryptAES(data: Data, password: String) throws -> Data {
        let headerLen = pbkdf2Magic.count + pbkdf2SaltLength
        if data.count > headerLen && data.prefix(pbkdf2Magic.count) == pbkdf2Magic {
            let salt = data.subdata(in: pbkdf2Magic.count..<headerLen)
            let ciphertext = data.subdata(in: headerLen..<data.count)
            let key = try derivePBKDF2Key(password: password, salt: salt)
            let box = try AES.GCM.SealedBox(combined: ciphertext)
            return try AES.GCM.open(box, using: key)
        }
        // Backward-compatible fallback for ciphertexts written before salted PBKDF2.
        let box = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(box, using: legacySHA256Key(from: password))
    }

    private static func hashData(_ data: Data, algorithm: String) -> String {
        switch algorithm.uppercased() {
        case "SHA384": return SHA384.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "SHA512": return SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "MD5": return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        default: return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }
}

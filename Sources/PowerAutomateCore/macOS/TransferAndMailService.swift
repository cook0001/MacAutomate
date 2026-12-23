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

public struct IMAPEmailSummary: Equatable, Sendable {
    public var messageId: String
    public var from: String
    public var subject: String
    public var date: String
    public var preview: String
}

public enum TransferAndMailService {
    public static func transferURL(protocolKind: String, host: String, port: Int?, remotePath: String) throws -> URL {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else {
            throw FlowRuntimeError("Host / server cannot be empty")
        }
        guard !containsControlNewlines(cleanHost) else {
            throw FlowRuntimeError("Host / server contains invalid newline characters")
        }
        let scheme: String
        switch protocolKind.uppercased() {
        case "SFTP": scheme = "sftp"
        case "FTPS":
            // Port 990 uses implicit FTPS; other ports use explicit TLS over ftp:// + --ssl-reqd.
            scheme = (port == 990) ? "ftps" : "ftp"
        case "FTP": scheme = "ftp"
        case "IMAPS": scheme = "imaps"
        case "IMAP": scheme = "imap"
        default: scheme = "sftp"
        }
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = cleanHost
        if let port, port > 0 {
            comps.port = port
        }
        let trimmedPath = remotePath.trimmingCharacters(in: .whitespaces)
        comps.path = trimmedPath.hasPrefix("/") ? trimmedPath : "/\(trimmedPath)"
        guard let url = comps.url else {
            throw FlowRuntimeError("Invalid \(scheme) URL for host '\(cleanHost)'")
        }
        return url
    }

    public static func runCurl(
        url: URL,
        username: String,
        password: String,
        sshPrivateKeyPath: String = "",
        extraArgs: [String] = [],
        timeoutSeconds: Int = 30
    ) async throws -> String {
        var configLines: [String] = [
            "url = \"\(try escapeCurlConfig(url.absoluteString, field: "URL"))\"",
            "max-time = \(max(5, timeoutSeconds))",
            "show-error",
            "silent"
        ]
        if !username.isEmpty || !password.isEmpty {
            let combined = "\(username):\(password)"
            configLines.append("user = \"\(try escapeCurlConfig(combined, field: "credentials"))\"")
        }
        let expandedKey = ProcessRunner.expandPath(sshPrivateKeyPath)
        if !expandedKey.isEmpty {
            configLines.append("key = \"\(try escapeCurlConfig(expandedKey, field: "SSH key path"))\"")
        }
        let configText = configLines.joined(separator: "\n") + "\n"
        let res = try await ProcessRunner.run(
            executable: "/usr/bin/curl",
            arguments: extraArgs + ["--config", "-"],
            stdinData: configText.data(using: .utf8),
            trimTrailingNewlines: false,
            timeoutSeconds: Double(max(5, timeoutSeconds) + 10)
        )
        let errStr = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard res.exitCode == 0 else {
            throw FlowRuntimeError(errStr.isEmpty ? "curl transfer failed (exit \(res.exitCode))" : errStr)
        }
        return res.stdout
    }

    /// Runs OpenSSH `/usr/bin/sftp` in batch mode because Apple's `/usr/bin/curl` lacks libssh2/SFTP support.
    public static func runSFTP(
        host: String,
        port: Int?,
        username: String,
        password: String,
        sshPrivateKeyPath: String = "",
        batchCommands: [String],
        timeoutSeconds: Int = 30
    ) async throws -> String {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, !containsControlNewlines(cleanHost), !cleanHost.hasPrefix("-") else {
            throw FlowRuntimeError("Invalid SFTP host '\(host)'")
        }
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !containsControlNewlines(cleanUser), !cleanUser.hasPrefix("-") else {
            throw FlowRuntimeError("Invalid SFTP username")
        }
        for cmd in batchCommands where containsControlNewlines(cmd) {
            throw FlowRuntimeError("SFTP batch command cannot contain newline characters")
        }

        var args: [String] = [
            "-b", "-",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=\(max(5, timeoutSeconds))"
        ]
        if let port, port > 0 {
            args.append(contentsOf: ["-P", String(port)])
        }
        let expandedKey = ProcessRunner.expandPath(sshPrivateKeyPath)
        if !expandedKey.isEmpty {
            guard !containsControlNewlines(expandedKey) else {
                throw FlowRuntimeError("Invalid SSH private key path")
            }
            args.append(contentsOf: ["-i", expandedKey])
        }

        var envOverrides: [String: String] = [:]
        var askpassDir: URL?
        defer {
            if let askpassDir {
                try? FileManager.default.removeItem(at: askpassDir)
            }
        }

        if !password.isEmpty {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("macautomate_sftp_\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            askpassDir = dir

            let secretFile = dir.appendingPathComponent("secret")
            try Data(password.utf8).write(to: secretFile)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secretFile.path)

            let scriptFile = dir.appendingPathComponent("askpass.sh")
            let escapedSecretPath = secretFile.path.replacingOccurrences(of: "'", with: "'\\''")
            let script = "#!/bin/sh\n/bin/cat '\(escapedSecretPath)'\n"
            try Data(script.utf8).write(to: scriptFile)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptFile.path)

            args.append(contentsOf: ["-o", "BatchMode=no", "-o", "NumberOfPasswordPrompts=1"])
            envOverrides["SSH_ASKPASS"] = scriptFile.path
            envOverrides["SSH_ASKPASS_REQUIRE"] = "force"
            envOverrides["DISPLAY"] = ":0"
        } else {
            args.append(contentsOf: ["-o", "BatchMode=yes"])
        }

        let destination = cleanUser.isEmpty ? cleanHost : "\(cleanUser)@\(cleanHost)"
        args.append("--")
        args.append(destination)

        let batchInput = batchCommands.joined(separator: "\n") + "\n"
        let res = try await ProcessRunner.run(
            executable: "/usr/bin/sftp",
            arguments: args,
            environmentOverrides: envOverrides,
            stdinData: Data(batchInput.utf8),
            trimTrailingNewlines: false,
            timeoutSeconds: Double(max(5, timeoutSeconds) + 15)
        )
        let errStr = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard res.exitCode == 0 else {
            throw FlowRuntimeError(errStr.isEmpty ? "SFTP transfer failed (exit \(res.exitCode))" : errStr)
        }
        return res.stdout
    }

    public static func escapeSFTPArg(_ value: String) throws -> String {
        guard !containsControlNewlines(value), !value.contains("\0") else {
            throw FlowRuntimeError("SFTP path contains invalid control characters")
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    public static func fetchIMAPMessages(
        protocolKind: String,
        host: String,
        port: Int?,
        mailbox: String,
        username: String,
        password: String,
        unreadOnly: Bool,
        maxMessages: Int
    ) async throws -> [IMAPEmailSummary] {
        let box = mailbox.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "INBOX" : mailbox
        guard !containsControlNewlines(box) else {
            throw FlowRuntimeError("Mailbox name contains invalid characters")
        }
        let searchQuery = unreadOnly ? "UNSEEN" : "ALL"
        let searchURL = try transferURL(protocolKind: protocolKind, host: host, port: port, remotePath: box)
        // Use UID SEARCH so IDs remain stable across expunges and match UID FETCH.
        let searchOut = try await runCurl(
            url: searchURL,
            username: username,
            password: password,
            extraArgs: ["-X", "UID SEARCH \(searchQuery)"]
        )

        let uids = parseIMAPSearchIds(searchOut)
        guard !uids.isEmpty else { return [] }
        let selectedUIDs = Array(uids.suffix(max(1, maxMessages)).reversed())

        var messages: [IMAPEmailSummary] = []
        for uid in selectedUIDs {
            // BODY.PEEK avoids marking unseen messages as \Seen while reading them.
            let rawFetch = try await runCurl(
                url: searchURL,
                username: username,
                password: password,
                extraArgs: ["-X", "UID FETCH \(uid) (BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)] BODY.PEEK[TEXT]<0.1024>)"]
            )
            let cleaned = extractRFC822FromIMAPFetch(rawFetch)
            messages.append(parseRFC822Summary(id: uid, raw: cleaned))
        }
        return messages
    }

    public static func parseIMAPSearchIds(_ raw: String) -> [String] {
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.uppercased().hasPrefix("* SEARCH") {
                return trimmed
                    .dropFirst("* SEARCH".count)
                    .split(whereSeparator: { $0.isWhitespace })
                    .map(String.init)
                    .filter { $0.allSatisfy(\.isNumber) }
            }
        }
        return []
    }

    public static func parseRFC822Summary(id: String, raw: String) -> IMAPEmailSummary {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let parts = normalized.components(separatedBy: "\n\n")
        let headerBlock = parts.first ?? ""
        let bodyBlock = parts.dropFirst().joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Unfold RFC 822 continuation lines before parsing headers.
        var unfoldedLines: [String] = []
        for line in headerBlock.components(separatedBy: "\n") {
            if let first = line.first, (first == " " || first == "\t"), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                unfoldedLines.append(line)
            }
        }

        var from = ""
        var subject = ""
        var date = ""
        for line in unfoldedLines {
            if let colon = line.firstIndex(of: ":") {
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
                let val = decodeRFC2047(String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines))
                switch key {
                case "from": if from.isEmpty { from = val }
                case "subject": if subject.isEmpty { subject = val }
                case "date": if date.isEmpty { date = val }
                default: break
                }
            }
        }
        let preview = String(bodyBlock.prefix(240)).replacingOccurrences(of: "\n", with: " ")
        return IMAPEmailSummary(messageId: id, from: from, subject: subject, date: date, preview: preview)
    }

    private static func extractRFC822FromIMAPFetch(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        var headerLines: [String] = []
        var bodyLines: [String] = []
        var inBody = false
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("* ") && trimmed.contains("FETCH") {
                continue
            }
            if trimmed == ")" {
                continue
            }
            if trimmed.hasPrefix("BODY[TEXT]") {
                inBody = true
                continue
            }
            if inBody {
                bodyLines.append(line)
            } else {
                headerLines.append(line)
            }
        }
        let headers = headerLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? headers : "\(headers)\n\n\(body)"
    }

    private static func decodeRFC2047(_ value: String) -> String {
        guard value.contains("=?") else { return value }
        let pattern = #"=\?([^?]+)\?([BbQq])\?([^?]*)\?="#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }
        let ns = value as NSString
        let matches = regex.matches(in: value, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return value }

        var output = ""
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            }
            let enc = ns.substring(with: m.range(at: 2)).uppercased()
            let payload = ns.substring(with: m.range(at: 3))
            if enc == "B", let data = Data(base64Encoded: payload), let text = String(data: data, encoding: .utf8) {
                output += text
            } else if enc == "Q" {
                output += decodeQuotedPrintableHeader(payload)
            } else {
                output += ns.substring(with: m.range)
            }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    private static func decodeQuotedPrintableHeader(_ input: String) -> String {
        let spaced = input.replacingOccurrences(of: "_", with: " ")
        var bytes: [UInt8] = []
        let utf8 = Array(spaced.utf8)
        var i = 0
        while i < utf8.count {
            if utf8[i] == 0x3D, i + 2 < utf8.count,
               let hi = String(bytes: [utf8[i + 1], utf8[i + 2]], encoding: .ascii),
               let b = UInt8(hi, radix: 16) {
                bytes.append(b)
                i += 3
            } else {
                bytes.append(utf8[i])
                i += 1
            }
        }
        return String(bytes: bytes, encoding: .utf8) ?? spaced
    }

    static func escapeCurlConfig(_ value: String, field: String = "value") throws -> String {
        guard !containsControlNewlines(value), !value.contains("\0") else {
            throw FlowRuntimeError("curl \(field) cannot contain newline or NUL characters")
        }
        return value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func containsControlNewlines(_ value: String) -> Bool {
        value.contains("\n") || value.contains("\r")
    }
}

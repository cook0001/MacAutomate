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
    func registerTransferAndIMAP() {
        register("ftp.list_directory") { step, ctx in
            let conn = try Self.resolveFTPParams(step, ctx)
            let rawPath = try ctx.evalString(step, "RemotePath")
            let listing: String
            if conn.proto.uppercased() == "SFTP" {
                let target = rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "." : rawPath
                let cmd = "ls -1 -- \(try TransferAndMailService.escapeSFTPArg(target))"
                let out = try await TransferAndMailService.runSFTP(
                    host: conn.host,
                    port: conn.port,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    batchCommands: [cmd]
                )
                listing = out.components(separatedBy: .newlines)
                    .filter { !$0.hasPrefix("sftp>") }
                    .joined(separator: "\n")
            } else {
                var path = rawPath
                if !path.isEmpty && !path.hasSuffix("/") { path += "/" }
                let url = try TransferAndMailService.transferURL(protocolKind: conn.proto, host: conn.host, port: conn.port, remotePath: path)
                let extra = Self.ftpExtraArgs(proto: conn.proto, port: conn.port) + ["--list-only"]
                listing = try await TransferAndMailService.runCurl(
                    url: url,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    extraArgs: extra
                )
            }
            let items = listing.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { PADValue.text($0) }
            ctx.setOutput(step, key: "Files", value: .list(items))
            ctx.setOutput(step, key: "RawListing", value: .text(listing))
        }

        register("ftp.download_file") { step, ctx in
            let conn = try Self.resolveFTPParams(step, ctx)
            let remote = try ctx.evalString(step, "RemotePath")
            let dest = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationPath"))
            let destURL = URL(fileURLWithPath: dest)
            try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if conn.proto.uppercased() == "SFTP" {
                let cmd = "get -- \(try TransferAndMailService.escapeSFTPArg(remote)) \(try TransferAndMailService.escapeSFTPArg(destURL.path))"
                _ = try await TransferAndMailService.runSFTP(
                    host: conn.host,
                    port: conn.port,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    batchCommands: [cmd]
                )
            } else {
                let url = try TransferAndMailService.transferURL(protocolKind: conn.proto, host: conn.host, port: conn.port, remotePath: remote)
                let extra = Self.ftpExtraArgs(proto: conn.proto, port: conn.port) + ["--output", destURL.path]
                _ = try await TransferAndMailService.runCurl(
                    url: url,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    extraArgs: extra
                )
            }
            ctx.setOutput(step, key: "DownloadedFile", value: .file(PADFileInfo(fullName: destURL.path)))
        }

        register("ftp.upload_file") { step, ctx in
            let conn = try Self.resolveFTPParams(step, ctx)
            let localPath = ProcessRunner.expandPath(try ctx.evalString(step, "LocalFilePath"))
            guard FileManager.default.fileExists(atPath: localPath) else {
                throw FlowRuntimeError("Local file does not exist: \(localPath)", actionName: "Upload FTP/SFTP file")
            }
            let remote = try ctx.evalString(step, "RemotePath")
            if conn.proto.uppercased() == "SFTP" {
                let cmd = "put -- \(try TransferAndMailService.escapeSFTPArg(localPath)) \(try TransferAndMailService.escapeSFTPArg(remote))"
                _ = try await TransferAndMailService.runSFTP(
                    host: conn.host,
                    port: conn.port,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    batchCommands: [cmd]
                )
            } else {
                let url = try TransferAndMailService.transferURL(protocolKind: conn.proto, host: conn.host, port: conn.port, remotePath: remote)
                let extra = Self.ftpExtraArgs(proto: conn.proto, port: conn.port) + ["--upload-file", localPath]
                _ = try await TransferAndMailService.runCurl(
                    url: url,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    extraArgs: extra
                )
            }
        }

        register("ftp.delete_file") { step, ctx in
            let conn = try Self.resolveFTPParams(step, ctx)
            let remote = try ctx.evalString(step, "RemotePath")
            guard !remote.contains("\r"), !remote.contains("\n"), !remote.contains("\0") else {
                throw FlowRuntimeError("Remote path contains invalid control characters", actionName: "Delete FTP/SFTP file")
            }
            if conn.proto.uppercased() == "SFTP" {
                let cmd = "rm -- \(try TransferAndMailService.escapeSFTPArg(remote))"
                _ = try await TransferAndMailService.runSFTP(
                    host: conn.host,
                    port: conn.port,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    batchCommands: [cmd]
                )
            } else {
                let parentDir = (remote as NSString).deletingLastPathComponent
                let quoteCmd = "DELE \(remote)"
                let url = try TransferAndMailService.transferURL(protocolKind: conn.proto, host: conn.host, port: conn.port, remotePath: parentDir.isEmpty ? "/" : "\(parentDir)/")
                let extra = Self.ftpExtraArgs(proto: conn.proto, port: conn.port) + ["--quote", quoteCmd]
                _ = try await TransferAndMailService.runCurl(
                    url: url,
                    username: conn.username,
                    password: conn.password,
                    sshPrivateKeyPath: conn.keyPath,
                    extraArgs: extra
                )
            }
        }

        register("email.imap_retrieve") { step, ctx in
            let proto = try ctx.evalString(step, "Protocol")
            let server = try ctx.evalString(step, "Server")
            let port = try ctx.evalInt(step, "Port")
            let mailbox = try ctx.evalString(step, "Mailbox")
            let unreadOnly = try ctx.evalBool(step, "UnreadOnly")
            let maxMsgs = try ctx.evalInt(step, "MaxMessages")
            let credName = try ctx.evalString(step, "CredentialName")
            let rawUser = try ctx.evalString(step, "Username")
            let rawPass = try ctx.evalString(step, "Password")
            let resolved = try KeychainVaultService.resolveSecret(explicitSecret: rawPass, credentialName: credName)
            let user = rawUser.isEmpty ? (resolved.username ?? "") : rawUser

            let items = try await TransferAndMailService.fetchIMAPMessages(
                protocolKind: proto,
                host: server,
                port: port > 0 ? port : nil,
                mailbox: mailbox,
                username: user,
                password: resolved.password,
                unreadOnly: unreadOnly,
                maxMessages: maxMsgs
            )

            let rows = items.map { m in
                [PADValue.text(m.messageId), .text(m.from), .text(m.subject), .text(m.date), .text(m.preview)]
            }
            let table = PADDataTable(columns: ["MessageId", "From", "Subject", "Date", "Preview"], rows: rows)
            ctx.setOutput(step, key: "RetrievedEmails", value: .dataTable(table))
            ctx.setOutput(step, key: "EmailCount", value: .number(Double(items.count)))
        }
    }

    private static func ftpExtraArgs(proto: String, port: Int?) -> [String] {
        if proto.uppercased() == "FTPS" && port != 990 {
            return ["--ssl-reqd"]
        }
        return []
    }

    private static func resolveFTPParams(_ step: FlowStep, _ ctx: ExecutionContext) throws -> (proto: String, host: String, port: Int?, username: String, password: String, keyPath: String) {
        let proto = try ctx.evalString(step, "Protocol")
        let host = try ctx.evalString(step, "Host")
        let portStr = try ctx.evalString(step, "Port").trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int(portStr)
        let credName = try ctx.evalString(step, "CredentialName")
        let rawUser = try ctx.evalString(step, "Username")
        let rawPass = try ctx.evalString(step, "Password")
        let keyPath = try ctx.evalString(step, "SSHKeyPath")
        let resolved = try KeychainVaultService.resolveSecret(explicitSecret: rawPass, credentialName: credName)
        let user = rawUser.isEmpty ? (resolved.username ?? "") : rawUser
        return (proto, host, port, user, resolved.password, keyPath)
    }
}

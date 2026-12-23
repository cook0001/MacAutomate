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

public struct LaunchAgentStatus: Equatable, Sendable {
    public var label: String
    public var plistPath: String
    public var cliPath: String?
    public var isInstalled: Bool
    public var isLoaded: Bool

    public init(label: String, plistPath: String, cliPath: String?, isInstalled: Bool, isLoaded: Bool) {
        self.label = label
        self.plistPath = plistPath
        self.cliPath = cliPath
        self.isInstalled = isInstalled
        self.isLoaded = isLoaded
    }
}

public enum LaunchAgentService {
    public static let label = "com.macautomate.triggers"

    public static func defaultPlistURL(launchAgentsDir: URL? = nil) -> URL {
        let dir = launchAgentsDir
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        return dir.appendingPathComponent("\(label).plist")
    }

    public static func resolveCLIExecutablePath() -> String? {
        let fm = FileManager.default
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let sibling = execDir.appendingPathComponent("macautomate-cli").path
            if fm.isExecutableFile(atPath: sibling) {
                return sibling
            }
        }
        let bundleCLI = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/macautomate-cli").path
        if fm.isExecutableFile(atPath: bundleCLI) {
            return bundleCLI
        }
        if let arg0 = ProcessInfo.processInfo.arguments.first, !arg0.isEmpty {
            let resolved = URL(fileURLWithPath: arg0).standardizedFileURL.deletingLastPathComponent().appendingPathComponent("macautomate-cli").path
            if fm.isExecutableFile(atPath: resolved) {
                return resolved
            }
        }
        let appCLI = "/Applications/MacAutomate.app/Contents/MacOS/macautomate-cli"
        if fm.isExecutableFile(atPath: appCLI) {
            return appCLI
        }
        return nil
    }

    public static func plistData(cliPath: String, logsDir: URL? = nil) throws -> Data {
        let logs = logsDir
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MacAutomate", isDirectory: true)
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [cliPath, "trigger-daemon"],
            "LimitLoadToSessionType": "Aqua",
            "RunAtLoad": true,
            "KeepAlive": true,
            "ThrottleInterval": 10,
            "StandardOutPath": logs.appendingPathComponent("triggers.log").path,
            "StandardErrorPath": logs.appendingPathComponent("triggers.err.log").path,
            "EnvironmentVariables": [
                "PATH": "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            ]
        ]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    public static func status(launchAgentsDir: URL? = nil) -> LaunchAgentStatus {
        let plistURL = defaultPlistURL(launchAgentsDir: launchAgentsDir)
        let installed = FileManager.default.fileExists(atPath: plistURL.path)
        let loaded = launchAgentsDir == nil ? isDaemonLoaded() : false
        return LaunchAgentStatus(
            label: label,
            plistPath: plistURL.path,
            cliPath: resolveCLIExecutablePath(),
            isInstalled: installed,
            isLoaded: loaded
        )
    }

    public static func isDaemonLoaded() -> Bool {
        let domainTarget = "gui/\(getuid())/\(label)"
        let res = runLaunchctl(["print", domainTarget])
        return res.exitCode == 0
    }

    public static func installAndStart(launchAgentsDir: URL? = nil) throws {
        guard let cliPath = resolveCLIExecutablePath() else {
            throw NSError(
                domain: "LaunchAgentService",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "macautomate-cli binary was not found alongside MacAutomate.app."]
            )
        }
        let fm = FileManager.default
        let plistURL = defaultPlistURL(launchAgentsDir: launchAgentsDir)
        let logsDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MacAutomate", isDirectory: true)
        try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: logsDir, withIntermediateDirectories: true)

        let data = try plistData(cliPath: cliPath, logsDir: logsDir)
        try data.write(to: plistURL, options: .atomic)

        let guiDomain = "gui/\(getuid())"
        _ = runLaunchctl(["bootout", guiDomain, plistURL.path])
        _ = runLaunchctl(["bootout", "\(guiDomain)/\(label)"])

        // Wait briefly for asynchronous launchd teardown before bootstrapping.
        let deadline = Date().addingTimeInterval(1.5)
        while isDaemonLoaded() && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        var bootRes = runLaunchctl(["bootstrap", guiDomain, plistURL.path])
        if bootRes.exitCode != 0 {
            Thread.sleep(forTimeInterval: 0.25)
            bootRes = runLaunchctl(["bootstrap", guiDomain, plistURL.path])
        }
        if bootRes.exitCode != 0 {
            throw NSError(
                domain: "LaunchAgentService",
                code: Int(bootRes.exitCode),
                userInfo: [NSLocalizedDescriptionKey: bootRes.stderr.isEmpty ? "launchctl bootstrap failed" : bootRes.stderr]
            )
        }
    }

    public static func stopAndRemove(launchAgentsDir: URL? = nil) throws {
        let plistURL = defaultPlistURL(launchAgentsDir: launchAgentsDir)
        let guiDomain = "gui/\(getuid())"
        _ = runLaunchctl(["bootout", guiDomain, plistURL.path])
        _ = runLaunchctl(["bootout", "\(guiDomain)/\(label)"])
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    private static func runLaunchctl(_ args: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (1, "", error.localizedDescription)
        }

        // Drain stdout and stderr concurrently before waitUntilExit to avoid 64 KB pipe deadlocks.
        let group = DispatchGroup()
        let lock = NSLock()
        var outData = Data()
        var errData = Data()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            let data = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
            lock.lock()
            outData = data
            lock.unlock()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            let data = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
            lock.lock()
            errData = data
            lock.unlock()
        }

        proc.waitUntilExit()
        group.wait()

        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = (String(data: errData, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (proc.terminationStatus, out, err)
    }
}

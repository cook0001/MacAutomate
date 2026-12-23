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
import JavaScriptCore

extension ActionExecutorRegistry {
    func registerSystemScriptingClipboard() {
        // MARK: Clipboard
        register("clipboard.get_text") { step, ctx in
            let text = await MainActor.run {
                NSPasteboard.general.string(forType: .string) ?? ""
            }
            ctx.setOutput(step, key: "ClipboardText", value: .text(text))
        }

        register("clipboard.set_text") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            await MainActor.run {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }

        register("clipboard.clear") { _, _ in
            await MainActor.run {
                _ = NSPasteboard.general.clearContents()
            }
        }

        // MARK: Scripting
        register("scripting.shell") { step, ctx in
            let shell = try ctx.evalString(step, "Shell")
            let script = try ctx.evalString(step, "Script")
            let cwd = try ctx.evalString(step, "WorkingDirectory")
            let res = try await Self.runSubprocess(
                executable: shell.isEmpty ? "/bin/zsh" : shell,
                arguments: ["-c", script],
                workingDir: cwd.isEmpty ? nil : cwd,
                envOverrides: ctx.environmentOverrides
            )
            ctx.setOutput(step, key: "StandardOutput", value: .text(res.stdout))
            ctx.setOutput(step, key: "StandardError", value: .text(res.stderr))
            ctx.setOutput(step, key: "ExitCode", value: .number(Double(res.exitCode)))
        }

        register("scripting.applescript") { step, ctx in
            let script = try ctx.evalString(step, "Script")
            let res = try await Self.runSubprocess(
                executable: "/usr/bin/osascript",
                arguments: ["-e", script],
                envOverrides: ctx.environmentOverrides
            )
            ctx.setOutput(step, key: "Output", value: .text(res.stdout))
            ctx.setOutput(step, key: "Error", value: .text(res.stderr))
            if res.exitCode != 0 {
                throw FlowRuntimeError("AppleScript error: \(res.stderr)")
            }
        }

        register("scripting.javascript") { step, ctx in
            let runtime = try ctx.evalString(step, "Runtime")
            let script = try ctx.evalString(step, "Script")
            if runtime.hasPrefix("JXA") {
                let res = try await Self.runSubprocess(
                    executable: "/usr/bin/osascript",
                    arguments: ["-l", "JavaScript", "-e", script],
                    envOverrides: ctx.environmentOverrides
                )
                ctx.setOutput(step, key: "Output", value: .text(res.stdout))
                ctx.setOutput(step, key: "Error", value: .text(res.stderr))
                if res.exitCode != 0 {
                    throw FlowRuntimeError("JXA error: \(res.stderr)")
                }
            } else {
                guard let jsCtx = JSContext() else {
                    throw FlowRuntimeError("Could not initialize JavaScriptCore context")
                }
                var jsErr: String?
                jsCtx.exceptionHandler = { _, exception in
                    jsErr = exception?.toString() ?? "JavaScript execution error"
                }
                let result = jsCtx.evaluateScript(script)
                ctx.setOutput(step, key: "Output", value: .text(result?.toString() ?? ""))
                ctx.setOutput(step, key: "Error", value: .text(jsErr ?? ""))
                if let err = jsErr {
                    throw FlowRuntimeError(err)
                }
            }
        }

        register("scripting.python") { step, ctx in
            let rawPythonPath = try ctx.evalString(step, "PythonPath").trimmingCharacters(in: .whitespacesAndNewlines)
            let script = try ctx.evalString(step, "Script")
            let execURL: String
            let args: [String]
            if rawPythonPath.isEmpty || rawPythonPath == "python3" || rawPythonPath == "/usr/bin/env python3" {
                execURL = "/usr/bin/env"
                args = ["python3", "-c", script]
            } else if rawPythonPath.hasPrefix("/usr/bin/env ") {
                let target = String(rawPythonPath.dropFirst("/usr/bin/env ".count)).trimmingCharacters(in: .whitespaces)
                execURL = "/usr/bin/env"
                args = [target.isEmpty ? "python3" : target, "-c", script]
            } else {
                execURL = ProcessRunner.expandPath(rawPythonPath)
                args = ["-c", script]
            }
            let res = try await Self.runSubprocess(
                executable: execURL,
                arguments: args,
                envOverrides: ctx.environmentOverrides
            )
            ctx.setOutput(step, key: "Output", value: .text(res.stdout))
            ctx.setOutput(step, key: "Error", value: .text(res.stderr))
            ctx.setOutput(step, key: "ExitCode", value: .number(Double(res.exitCode)))
            if res.exitCode != 0 {
                throw FlowRuntimeError("Python exited with code \(res.exitCode): \(res.stderr)")
            }
        }

        // MARK: System
        register("system.wait_for_process") { step, ctx in
            let name = try ctx.evalString(step, "ProcessName")
            let waitStart = (try ctx.evalString(step, "Condition")) != "Stop"
            let timeout = try ctx.evalDouble(step, "TimeoutSeconds")
            let deadline = timeout > 0 ? Date().addingTimeInterval(timeout) : Date.distantFuture

            while Date() < deadline {
                try Task.checkCancellation()
                let match = NSWorkspace.shared.runningApplications.first {
                    ($0.localizedName ?? "").localizedCaseInsensitiveContains(name)
                        || ($0.executableURL?.lastPathComponent ?? "").localizedCaseInsensitiveContains(name)
                }
                if (match != nil) == waitStart {
                    ctx.setOutput(step, key: "ProcessId", value: .number(Double(match?.processIdentifier ?? 0)))
                    return
                }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for process '\(name)'")
        }

        register("system.run_application") { step, ctx in
            let appPath = ProcessRunner.expandPath(try ctx.evalString(step, "ApplicationPath"))
            let argsRaw = try ctx.evalString(step, "Arguments")
            let cwd = try ctx.evalString(step, "WorkingDirectory")
            let wait = (try ctx.evalString(step, "AfterLaunch")).contains("Wait")
            let parsedArgs = Self.splitShellArgs(argsRaw)

            if appPath.hasSuffix(".app") || (!appPath.contains("/") && !FileManager.default.isExecutableFile(atPath: appPath)) {
                var openArgs = wait ? ["-W", "-a", appPath] : ["-a", appPath]
                if !parsedArgs.isEmpty {
                    openArgs.append("--args")
                    openArgs.append(contentsOf: parsedArgs)
                }
                let res = try await Self.runSubprocess(executable: "/usr/bin/open", arguments: openArgs, workingDir: cwd.isEmpty ? nil : cwd)
                if res.exitCode != 0 {
                    throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to launch '\(appPath)' (exit \(res.exitCode))" : res.stderr)
                }
                let appName = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
                let launchedPid = NSWorkspace.shared.runningApplications.first {
                    ($0.localizedName ?? "").caseInsensitiveCompare(appName) == .orderedSame
                        || ($0.bundleURL?.path == appPath)
                }?.processIdentifier ?? res.pid
                ctx.setOutput(step, key: "ProcessId", value: .number(Double(launchedPid)))
                ctx.setOutput(step, key: "ExitCode", value: .number(Double(res.exitCode)))
            } else if wait {
                let res = try await Self.runSubprocess(
                    executable: appPath,
                    arguments: parsedArgs,
                    workingDir: cwd.isEmpty ? nil : cwd,
                    envOverrides: ctx.environmentOverrides
                )
                ctx.setOutput(step, key: "ProcessId", value: .number(Double(res.pid)))
                ctx.setOutput(step, key: "ExitCode", value: .number(Double(res.exitCode)))
            } else {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: appPath)
                proc.arguments = parsedArgs
                if !cwd.isEmpty { proc.currentDirectoryURL = URL(fileURLWithPath: ProcessRunner.expandPath(cwd)) }
                try proc.run()
                ctx.setOutput(step, key: "ProcessId", value: .number(Double(proc.processIdentifier)))
                ctx.setOutput(step, key: "ExitCode", value: .number(0))
            }
        }

        register("system.terminate_process") { step, ctx in
            let by = try ctx.evalString(step, "SpecifyBy")
            let force = try ctx.evalBool(step, "Force")
            if by == "Process ID" {
                let pid = pid_t(try ctx.evalInt(step, "ProcessId"))
                if let app = NSRunningApplication(processIdentifier: pid) {
                    _ = force ? app.forceTerminate() : app.terminate()
                } else {
                    kill(pid, force ? SIGKILL : SIGTERM)
                }
            } else {
                let name = try ctx.evalString(step, "ProcessName")
                let matches = NSWorkspace.shared.runningApplications.filter {
                    ($0.localizedName ?? "").localizedCaseInsensitiveContains(name)
                        || ($0.executableURL?.lastPathComponent ?? "").localizedCaseInsensitiveContains(name)
                }
                for app in matches {
                    _ = force ? app.forceTerminate() : app.terminate()
                }
            }
        }

        register("system.ping") { step, ctx in
            let host = try ctx.evalString(step, "HostName").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, !host.hasPrefix("-") else {
                throw FlowRuntimeError("Invalid host name '\(host)'")
            }
            let timeoutSec = max(1, try ctx.evalInt(step, "TimeoutSeconds"))
            let res = try await Self.runSubprocess(
                executable: "/sbin/ping",
                arguments: ["-c", "1", "-W", "\(timeoutSec * 1000)", "--", host]
            )
            ctx.setOutput(step, key: "PingResult", value: .text(res.stdout + res.stderr))
            var ms = 0.0
            if let r = res.stdout.range(of: #"time=([0-9.]+)"#, options: .regularExpression) {
                let slice = res.stdout[r].replacingOccurrences(of: "time=", with: "")
                ms = Double(slice) ?? 0
            }
            ctx.setOutput(step, key: "RoundTripMs", value: .number(ms))
        }

        register("system.set_env") { step, ctx in
            let k = try ctx.evalString(step, "Name")
            let v = try ctx.evalString(step, "Value")
            ctx.environmentOverrides[k] = v
        }

        register("system.get_env") { step, ctx in
            let k = try ctx.evalString(step, "Name")
            let val = ctx.environmentOverrides[k] ?? ProcessInfo.processInfo.environment[k] ?? ""
            ctx.setOutput(step, key: "Value", value: .text(val))
        }

        register("system.delete_env") { step, ctx in
            let k = try ctx.evalString(step, "Name")
            ctx.environmentOverrides.removeValue(forKey: k)
        }

        register("system.take_screenshot") { step, ctx in
            let mode = try ctx.evalString(step, "Mode")
            let region: CGRect?
            if mode == "Region" {
                region = CGRect(
                    x: try ctx.evalDouble(step, "RegionX"),
                    y: try ctx.evalDouble(step, "RegionY"),
                    width: try ctx.evalDouble(step, "RegionWidth"),
                    height: try ctx.evalDouble(step, "RegionHeight")
                )
            } else {
                region = nil
            }
            let snap = try await OCRAndVisionService.captureScreenPNGAsync(region: region)
            let saveTo = try ctx.evalString(step, "SaveToFile")
            if !saveTo.isEmpty {
                let url = URL(fileURLWithPath: ProcessRunner.expandPath(saveTo))
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try snap.data.write(to: url, options: .atomic)
                ctx.setOutput(step, key: "ScreenshotImage", value: .file(PADFileInfo(fullName: url.path)))
            } else {
                ctx.setOutput(step, key: "ScreenshotImage", value: .image(snap.data))
            }
        }

        register("system.get_system_info") { step, ctx in
            let pi = ProcessInfo.processInfo
            var sysinfo = utsname()
            uname(&sysinfo)
            let archCapacity = MemoryLayout.size(ofValue: sysinfo.machine)
            let arch = withUnsafePointer(to: sysinfo.machine) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: archCapacity) {
                    String(cString: $0)
                }
            }
            let info: [String: PADValue] = [
                "HostName": .text(pi.hostName),
                "UserName": .text(pi.userName),
                "FullUserName": .text(pi.fullUserName),
                "OSVersion": .text(pi.operatingSystemVersionString),
                "Architecture": .text(arch),
                "ProcessorCount": .number(Double(pi.processorCount)),
                "PhysicalMemoryGB": .number(Double(pi.physicalMemory) / 1_073_741_824.0),
                "HomeDirectory": .text(NSHomeDirectory())
            ]
            ctx.setOutput(step, key: "SystemInfo", value: .object(info))
        }

        register("system.empty_trash") { _, _ in
            let res = try await ProcessRunner.runAppleScript("tell application \"Finder\" to empty the trash")
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Empty Trash failed" : res.stderr, actionName: "Empty Trash")
            }
        }

        register("system.lock_workstation") { _, _ in
            // Use macOS Control+Command+Q lock shortcut when Accessibility is granted, otherwise put display to sleep.
            if PermissionsService.isAccessibilityGranted() {
                await InputSynthesisService.sendShortcut("control+command+q")
            } else {
                let res = try await Self.runSubprocess(executable: "/usr/bin/pmset", arguments: ["displaysleepnow"])
                if res.exitCode != 0 {
                    throw FlowRuntimeError(res.stderr.isEmpty ? "Lock screen failed (exit \(res.exitCode))" : res.stderr, actionName: "Lock workstation")
                }
            }
        }

        register("system.sleep") { step, ctx in
            let target = try ctx.evalString(step, "Target")
            let arg = target == "Sleep Mac" ? "sleepnow" : "displaysleepnow"
            let res = try await Self.runSubprocess(executable: "/usr/bin/pmset", arguments: [arg])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "pmset \(arg) failed (exit \(res.exitCode))" : res.stderr, actionName: "Sleep Mac or display")
            }
        }

        register("system.play_sound") { step, ctx in
            let src = try ctx.evalString(step, "SoundSource")
            let path: String
            if src == "Audio file" {
                path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            } else {
                let sound = try ProcessRunner.validateSinglePathComponent(try ctx.evalString(step, "SystemSound"), field: "system sound name")
                path = "/System/Library/Sounds/\(sound).aiff"
            }
            let res = try await Self.runSubprocess(executable: "/usr/bin/afplay", arguments: ["--", path])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to play sound '\(path)'" : res.stderr, actionName: "Play sound")
            }
        }

        // MARK: Workstation
        register("workstation.set_volume") { step, ctx in
            let vol = max(0, min(100, try ctx.evalInt(step, "Volume")))
            let muted = try ctx.evalBool(step, "Muted")
            let script = "set volume output volume \(vol) output muted \(muted)"
            let res = try await ProcessRunner.runAppleScript(script)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to set volume" : res.stderr)
            }
        }

        register("workstation.get_volume") { step, ctx in
            let res = try await ProcessRunner.runAppleScript("output volume of (get volume settings)")
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to read volume" : res.stderr)
            }
            ctx.setOutput(step, key: "Volume", value: .number(Double(res.stdout) ?? 0))
        }

        register("workstation.show_desktop") { _, _ in
            await MainActor.run {
                NSWorkspace.shared.hideOtherApplications()
            }
        }

        register("workstation.get_screen_resolution") { step, ctx in
            let info = await MainActor.run { () -> [String: PADValue] in
                let f = NSScreen.main?.frame ?? .zero
                let scale = NSScreen.main?.backingScaleFactor ?? 1.0
                return [
                    "Width": .number(Double(f.width)),
                    "Height": .number(Double(f.height)),
                    "ScaleFactor": .number(Double(scale))
                ]
            }
            ctx.setOutput(step, key: "ScreenInfo", value: .object(info))
        }

        // MARK: Terminal
        register("terminal.open") { step, ctx in
            let mode = try ctx.evalString(step, "Mode")
            let host = mode == "SSH" ? (try ctx.evalString(step, "Host")) : ""
            let cwd = try ctx.evalString(step, "WorkingDirectory")
            let id = "term_\(UUID().uuidString.prefix(6))"
            let sess = try TerminalSessionState(
                id: id,
                workingDirectory: cwd,
                sshTarget: mode == "SSH" ? host : nil,
                envOverrides: ctx.environmentOverrides
            )
            ctx.terminalSessions[id] = sess
            ctx.setOutput(step, key: "TerminalSession", value: .terminalSession(id))
        }

        register("terminal.run_command") { step, ctx in
            let val = try ctx.evalValue(step, "TerminalSession")
            let id: String
            if case .terminalSession(let sid) = val { id = sid } else { id = val.asString }
            guard let sess = ctx.terminalSessions[id] else {
                throw FlowRuntimeError("Terminal session '\(id)' is not open")
            }
            let cmd = try ctx.evalString(step, "Command")
            let res = try await sess.runCommand(cmd)
            ctx.setOutput(step, key: "Output", value: .text(res.output))
            ctx.setOutput(step, key: "ExitCode", value: .number(Double(res.exitCode)))
        }

        register("terminal.close") { step, ctx in
            let val = try ctx.evalValue(step, "TerminalSession")
            let id: String
            if case .terminalSession(let sid) = val { id = sid } else { id = val.asString }
            ctx.terminalSessions.removeValue(forKey: id)?.close()
        }

        // MARK: Run Flow / macOS Native
        register("runflow.apple_shortcut") { step, ctx in
            let name = try ctx.evalString(step, "ShortcutName").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.hasPrefix("-") else {
                throw FlowRuntimeError("Invalid Shortcut name '\(name)'")
            }
            let input = try ctx.evalString(step, "InputText")
            var tmpPath: String?
            var args = ["run"]
            if !input.isEmpty {
                let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_sc_\(UUID().uuidString).txt")
                try input.write(to: url, atomically: true, encoding: .utf8)
                tmpPath = url.path
                args += ["-i", url.path]
            }
            args += ["--", name]
            defer {
                if let p = tmpPath { try? FileManager.default.removeItem(atPath: p) }
            }
            let res = try await Self.runSubprocess(executable: "/usr/bin/shortcuts", arguments: args)
            if res.exitCode != 0 {
                throw FlowRuntimeError("Shortcut '\(name)' failed: \(res.stderr)")
            }
            ctx.setOutput(step, key: "ShortcutOutput", value: .text(res.stdout))
        }

        register("macos.speak") { step, ctx in
            let text = try ctx.evalString(step, "Text")
            let wait = try ctx.evalBool(step, "WaitUntilDone")
            if wait {
                let res = try await Self.runSubprocess(executable: "/usr/bin/say", arguments: ["--", text])
                if res.exitCode != 0 {
                    throw FlowRuntimeError(res.stderr.isEmpty ? "say failed (exit \(res.exitCode))" : res.stderr)
                }
            } else {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/say")
                proc.arguments = ["--", text]
                try proc.run()
            }
        }

        register("macos.spotlight") { step, ctx in
            let query = try ctx.evalString(step, "Query")
            let scope = try ctx.evalString(step, "FolderScope")
            let maxCount = max(1, try ctx.evalInt(step, "MaxResults"))
            var args: [String] = []
            if !scope.isEmpty { args += ["-onlyin", ProcessRunner.expandPath(scope)] }
            args += ["--", query]
            let res = try await Self.runSubprocess(executable: "/usr/bin/mdfind", arguments: args)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Spotlight query failed" : res.stderr)
            }
            let paths = res.stdout.split(separator: "\n").prefix(maxCount).map { PADValue.file(PADFileInfo(fullName: String($0))) }
            ctx.setOutput(step, key: "Results", value: .list(paths))
        }

        register("macos.dark_mode") { step, ctx in
            let mode = try ctx.evalString(step, "Mode")
            let valExpr: String
            switch mode {
            case "Dark": valExpr = "true"
            case "Light": valExpr = "false"
            default: valExpr = "not dark mode"
            }
            let script = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(valExpr)"
            let res = try await ProcessRunner.runAppleScript(script)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to change appearance mode" : res.stderr)
            }
        }

        register("macos.battery_info") { step, ctx in
            let res = try await Self.runSubprocess(executable: "/usr/bin/pmset", arguments: ["-g", "batt"])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "pmset failed" : res.stderr)
            }
            var pct = 100.0
            if let r = res.stdout.range(of: #"([0-9]+)%"#, options: .regularExpression) {
                let s = res.stdout[r].dropLast()
                pct = Double(s) ?? 100.0
            }
            let charging = res.stdout.localizedCaseInsensitiveContains("AC Power")
            ctx.setOutput(step, key: "BatteryInfo", value: .object([
                "Percentage": .number(pct),
                "OnACPower": .boolean(charging),
                "RawOutput": .text(res.stdout)
            ]))
        }

        register("macos.reveal_in_finder") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "Path"))
            guard FileManager.default.fileExists(atPath: path) else {
                throw FlowRuntimeError("Path does not exist: \(path)", actionName: "Reveal in Finder")
            }
            let url = URL(fileURLWithPath: path)
            await MainActor.run {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }

        register("macos.open_url") { step, ctx in
            let raw = try ctx.evalString(step, "URL").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: raw), let scheme = url.scheme, !scheme.isEmpty else {
                throw FlowRuntimeError("Invalid URL: \(raw)", actionName: "Open URL in default browser")
            }
            let opened = await MainActor.run {
                NSWorkspace.shared.open(url)
            }
            if !opened {
                throw FlowRuntimeError("macOS could not open URL: \(raw)", actionName: "Open URL in default browser")
            }
        }
    }

    static func runSubprocess(
        executable: String,
        arguments: [String],
        workingDir: String? = nil,
        envOverrides: [String: String] = [:]
    ) async throws -> (stdout: String, stderr: String, exitCode: Int32, pid: Int32) {
        let res = try await ProcessRunner.run(
            executable: executable,
            arguments: arguments,
            workingDirectory: workingDir,
            environmentOverrides: envOverrides,
            trimTrailingNewlines: true
        )
        return (res.stdout, res.stderr, res.exitCode, res.pid)
    }

    private static func splitShellArgs(_ input: String) -> [String] {
        var args: [String] = []
        var current = ""
        var quote: Character? = nil
        var escaped = false
        for ch in input {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && quote != "'" {
                escaped = true
                continue
            }
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    args.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { args.append(current) }
        return args
    }
}

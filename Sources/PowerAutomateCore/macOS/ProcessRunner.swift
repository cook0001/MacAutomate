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

import Darwin
import Foundation

public struct ProcessResult: Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32
    public let pid: Int32
}

public enum ProcessRunner {
    private static let ignoreSigPipeOnce: Void = {
        _ = Darwin.signal(SIGPIPE, SIG_IGN)
    }()

    private static let sensitiveInheritedEnvKeys: Set<String> = [
        "GEMINI_API_KEY",
        "GOOGLE_API_KEY",
        "OPENAI_API_KEY",
        "ANTHROPIC_API_KEY",
        "XAI_API_KEY",
        "OPENROUTER_API_KEY"
    ]

    private final class ProcessBox: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var cancelled = false
        private var timedOut = false

        func attach(_ proc: Process) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if cancelled { return false }
            process = proc
            return true
        }

        func cancel(isTimeout: Bool = false) {
            lock.lock()
            if isTimeout {
                timedOut = true
            } else {
                cancelled = true
            }
            let proc = process
            lock.unlock()

            guard let proc, proc.isRunning else { return }
            let pid = proc.processIdentifier
            proc.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
                if proc.isRunning, pid > 0 {
                    _ = Darwin.kill(pid, SIGKILL)
                }
            }
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        var didTimeOut: Bool {
            lock.lock()
            defer { lock.unlock() }
            return timedOut
        }

        func clear() {
            lock.lock()
            process = nil
            lock.unlock()
        }
    }

    private final class LockedDataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = Data()

        func set(_ data: Data) {
            lock.lock()
            storage = data
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }

    public static func run(
        executable: String,
        arguments: [String],
        workingDirectory: String? = nil,
        environmentOverrides: [String: String] = [:],
        stdinData: Data? = nil,
        trimTrailingNewlines: Bool = true,
        timeoutSeconds: Double? = nil
    ) async throws -> ProcessResult {
        _ = ignoreSigPipeOnce
        try Task.checkCancellation()
        let box = ProcessBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments

                if let dir = workingDirectory, !dir.isEmpty {
                    proc.currentDirectoryURL = URL(fileURLWithPath: expandPath(dir))
                }

                var env = ProcessInfo.processInfo.environment
                for key in sensitiveInheritedEnvKeys where environmentOverrides[key] == nil {
                    env.removeValue(forKey: key)
                }
                for (k, v) in environmentOverrides {
                    env[k] = v
                }
                proc.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                var inPipe: Pipe?
                if stdinData != nil {
                    let pipe = Pipe()
                    proc.standardInput = pipe
                    inPipe = pipe
                }

                guard box.attach(proc) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                let readGroup = DispatchGroup()
                let outBox = LockedDataBox()
                let errBox = LockedDataBox()

                let timeoutWork: DispatchWorkItem?
                if let timeoutSeconds, timeoutSeconds > 0 {
                    let work = DispatchWorkItem {
                        box.cancel(isTimeout: true)
                    }
                    timeoutWork = work
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: work)
                } else {
                    timeoutWork = nil
                }

                // Enter readGroup before launching proc so terminationHandler cannot notify early.
                readGroup.enter()
                readGroup.enter()

                proc.terminationHandler = { finishedProc in
                    timeoutWork?.cancel()
                    box.clear()
                    readGroup.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                        if box.isCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        if box.didTimeOut {
                            let label = URL(fileURLWithPath: executable).lastPathComponent
                            continuation.resume(throwing: FlowRuntimeError("Process '\(label)' timed out after \(Int(timeoutSeconds ?? 0))s"))
                            return
                        }
                        let rawOut = String(data: outBox.get(), encoding: .utf8) ?? ""
                        let rawErr = String(data: errBox.get(), encoding: .utf8) ?? ""
                        let outStr = trimTrailingNewlines ? stripTrailingNewlines(rawOut) : rawOut
                        let errStr = trimTrailingNewlines ? stripTrailingNewlines(rawErr) : rawErr
                        continuation.resume(returning: ProcessResult(
                            stdout: outStr,
                            stderr: errStr,
                            exitCode: finishedProc.terminationStatus,
                            pid: finishedProc.processIdentifier
                        ))
                    }
                }

                do {
                    try proc.run()
                } catch {
                    timeoutWork?.cancel()
                    box.clear()
                    readGroup.leave()
                    readGroup.leave()
                    continuation.resume(throwing: error)
                    return
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    defer { readGroup.leave() }
                    let data = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
                    outBox.set(data)
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    defer { readGroup.leave() }
                    let data = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                    errBox.set(data)
                }

                if let stdinData, let inPipe {
                    DispatchQueue.global(qos: .userInitiated).async {
                        let writer = inPipe.fileHandleForWriting
                        defer { try? writer.close() }
                        do {
                            try writer.write(contentsOf: stdinData)
                        } catch {
                            // Child closed stdin early (EPIPE); termination status reports any failure.
                        }
                    }
                }
            }
        } onCancel: {
            box.cancel(isTimeout: false)
        }
    }

    /// Runs AppleScript from stdin and passes dynamic parameters safely via `on run argv`.
    public static func runAppleScript(
        _ script: String,
        arguments: [String] = [],
        timeoutSeconds: Double? = nil
    ) async throws -> ProcessResult {
        try await run(
            executable: "/usr/bin/osascript",
            arguments: ["-"] + arguments,
            stdinData: Data(script.utf8),
            timeoutSeconds: timeoutSeconds
        )
    }

    /// Encodes a string as a safe double-quoted JavaScript literal.
    public static func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
              var encoded = String(data: data, encoding: .utf8),
              encoded.count >= 2 else {
            return "\"\""
        }
        encoded.removeFirst()
        encoded.removeLast()
        return encoded
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    public static func expandPath(_ raw: String) -> String {
        (raw as NSString).expandingTildeInPath
    }

    /// Validates a single path component (file or folder name) against path traversal.
    public static func validateSinglePathComponent(_ raw: String, field: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0") else {
            throw FlowRuntimeError("Invalid \(field): '\(raw)' must be a single name without path separators or '..'")
        }
        return trimmed
    }

    private static func stripTrailingNewlines(_ value: String) -> String {
        var result = value
        while let last = result.last, last == "\n" || last == "\r" {
            result.removeLast()
        }
        return result
    }
}

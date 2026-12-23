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

public struct CustomFormFieldSpec: Sendable, Codable, Identifiable {
    public var id: String { key }
    public var key: String
    public var label: String
    public var type: String
    public var defaultValue: String
    public var options: [String]

    enum CodingKeys: String, CodingKey {
        case key, label, type, options
        case defaultValue = "default"
    }

    public init(key: String, label: String? = nil, type: String = "text", defaultValue: String = "", options: [String] = []) {
        self.key = key
        self.label = label ?? key
        self.type = type
        self.defaultValue = defaultValue
        self.options = options
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let key = try c.decode(String.self, forKey: .key)
        self.key = key
        self.label = (try c.decodeIfPresent(String.self, forKey: .label)) ?? key
        self.type = (try c.decodeIfPresent(String.self, forKey: .type)) ?? "text"
        self.defaultValue = (try c.decodeIfPresent(String.self, forKey: .defaultValue)) ?? ""
        self.options = (try c.decodeIfPresent([String].self, forKey: .options)) ?? []
    }

    public static func defaultValues(for fields: [CustomFormFieldSpec]) -> [String: PADValue] {
        var values: [String: PADValue] = [:]
        for field in fields {
            if field.type.lowercased() == "checkbox" {
                let flag = field.defaultValue.lowercased() == "true" || field.defaultValue == "1"
                values[field.key] = .boolean(flag)
            } else {
                values[field.key] = .text(field.defaultValue)
            }
        }
        return values
    }
}

public struct DialogRequest: Sendable {
    public enum Kind: Sendable {
        case message(title: String, message: String, icon: String, buttons: String)
        case input(title: String, message: String, defaultValue: String, inputType: String)
        case selectDate(title: String, message: String, includeTime: Bool)
        case selectFromList(title: String, message: String, items: [String], allowMultiple: Bool)
        case selectFile(title: String, initialFolder: String, allowedExtensions: [String], allowMultiple: Bool)
        case selectFolder(description: String, initialFolder: String)
        case customForm(title: String, message: String, fields: [CustomFormFieldSpec], submitLabel: String)
    }

    public var kind: Kind
    public init(kind: Kind) { self.kind = kind }
}

public struct DialogResponse: Sendable {
    public var buttonPressed: String
    public var value: PADValue

    public init(buttonPressed: String = "OK", value: PADValue = .empty) {
        self.buttonPressed = buttonPressed
        self.value = value
    }
}

public protocol FlowDialogPresenter: AnyObject, Sendable {
    @MainActor
    func presentDialog(_ request: DialogRequest) async -> DialogResponse
    @MainActor
    func cancelActiveDialog()
}

public extension FlowDialogPresenter {
    @MainActor
    func cancelActiveDialog() {}
}

public struct FlowRuntimeError: Error, LocalizedError {
    public let info: PADErrorInfo
    public init(_ message: String, actionName: String = "", subflow: String = "Main", stepIndex: Int = 0) {
        self.info = PADErrorInfo(message: message, actionName: actionName, subflowName: subflow, stepIndex: stepIndex)
    }
    public var errorDescription: String? { info.message }
}

public final class TerminalSessionState: @unchecked Sendable {
    public let id: String
    public var workingDirectory: String
    public var sshTarget: String?

    private let lock = NSLock()
    private var process: Process?
    private var stdinPipe: Pipe?
    private var outputPipe: Pipe?
    private var readBuffer = Data()

    public init(id: String, workingDirectory: String, sshTarget: String? = nil, envOverrides: [String: String] = [:]) throws {
        self.id = id
        self.workingDirectory = workingDirectory.isEmpty ? NSHomeDirectory() : ProcessRunner.expandPath(workingDirectory)
        self.sshTarget = sshTarget

        if sshTarget == nil || sshTarget?.isEmpty == true {
            try startPersistentShell(envOverrides: envOverrides)
        }
    }

    private func startPersistentShell(envOverrides: [String: String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-f", "-s"]
        if FileManager.default.fileExists(atPath: workingDirectory) {
            proc.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }
        var env = ProcessInfo.processInfo.environment
        for key in ["GEMINI_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "XAI_API_KEY", "OPENROUTER_API_KEY"] {
            env.removeValue(forKey: key)
        }
        env["PS1"] = ""
        env["PROMPT"] = ""
        env["RPROMPT"] = ""
        env["TERM"] = "dumb"
        for (k, v) in envOverrides {
            env[k] = v
        }
        proc.environment = env

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = outPipe

        try proc.run()
        self.process = proc
        self.stdinPipe = inPipe
        self.outputPipe = outPipe
    }

    public func runCommand(_ command: String, timeoutSeconds: Double = 60.0) async throws -> (output: String, exitCode: Int32) {
        if let ssh = sshTarget, !ssh.isEmpty {
            guard !ssh.hasPrefix("-") else {
                throw FlowRuntimeError("Invalid SSH target '\(ssh)'")
            }
            let remoteCmd: String
            if !workingDirectory.isEmpty && workingDirectory != NSHomeDirectory() {
                let escapedDir = workingDirectory.replacingOccurrences(of: "'", with: "'\\''")
                remoteCmd = "cd '\(escapedDir)' && \(command)"
            } else {
                remoteCmd = command
            }
            let res = try await ProcessRunner.run(
                executable: "/usr/bin/ssh",
                arguments: ["-o", "BatchMode=yes", "--", ssh, remoteCmd],
                timeoutSeconds: timeoutSeconds
            )
            let combined = [res.stdout, res.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return (combined, res.exitCode)
        }

        return try await Task.detached(priority: .userInitiated) { [self] in
            try self.runPersistentCommandSync(command, timeoutSeconds: timeoutSeconds)
        }.value
    }

    private func runPersistentCommandSync(_ command: String, timeoutSeconds: Double) throws -> (output: String, exitCode: Int32) {
        lock.lock()
        defer { lock.unlock() }

        guard let proc = process, proc.isRunning,
              let inPipe = stdinPipe, let outPipe = outputPipe else {
            throw FlowRuntimeError("Terminal session '\(id)' is not running")
        }

        let marker = "__MA_TERM_DONE_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))__"
        let payload = "\(command)\n__ma_rc=$?\nprintf '\\n\(marker):%d\\n' \"$__ma_rc\"\n"
        guard let payloadData = payload.data(using: .utf8) else {
            throw FlowRuntimeError("Failed to encode terminal command")
        }

        let prevSig = signal(SIGPIPE, SIG_IGN)
        defer { _ = signal(SIGPIPE, prevSig) }
        try inPipe.fileHandleForWriting.write(contentsOf: payloadData)

        let fd = outPipe.fileHandleForReading.fileDescriptor
        let markerBytes = Data("\(marker):".utf8)
        let deadline = Date().addingTimeInterval(max(1.0, timeoutSeconds))
        var chunk = [UInt8](repeating: 0, count: 4096)

        while true {
            if let range = readBuffer.range(of: markerBytes) {
                let afterMarker = readBuffer[range.upperBound...]
                if let nlIdx = afterMarker.firstIndex(of: UInt8(ascii: "\n")) {
                    let outputData = readBuffer[..<range.lowerBound]
                    let codeData = afterMarker[..<nlIdx]
                    let nextStart = afterMarker.index(after: nlIdx)
                    readBuffer = Data(readBuffer[nextStart...])

                    let rawOut = String(data: outputData, encoding: .utf8) ?? ""
                    let trimmedOut = rawOut.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
                    let codeStr = (String(data: codeData, encoding: .utf8) ?? "0").trimmingCharacters(in: .whitespacesAndNewlines)
                    return (trimmedOut, Int32(codeStr) ?? 0)
                }
            }

            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                throw FlowRuntimeError("Terminal command timed out after \(Int(timeoutSeconds))s")
            }

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let waitMs = Int32(min(remaining * 1000.0, 200.0))
            let pollRes = Darwin.poll(&pfd, 1, max(10, waitMs))
            if pollRes > 0 {
                let n = Darwin.read(fd, &chunk, chunk.count)
                if n > 0 {
                    readBuffer.append(contentsOf: chunk[0..<n])
                } else if n == 0 {
                    let tail = String(data: readBuffer, encoding: .utf8) ?? ""
                    readBuffer.removeAll()
                    return (tail.trimmingCharacters(in: .newlines), proc.terminationStatus)
                }
            } else if !proc.isRunning {
                let tail = String(data: readBuffer, encoding: .utf8) ?? ""
                readBuffer.removeAll()
                return (tail.trimmingCharacters(in: .newlines), proc.terminationStatus)
            }
        }
    }

    public func close() {
        lock.lock()
        let proc = process
        let inPipe = stdinPipe
        process = nil
        stdinPipe = nil
        outputPipe = nil
        readBuffer.removeAll()
        lock.unlock()

        try? inPipe?.fileHandleForWriting.close()
        if let proc, proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(0.3)
            while proc.isRunning && Date() < deadline {
                usleep(20_000)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
    }

    deinit {
        close()
    }
}

public final class ExecutionContext: @unchecked Sendable {
    public let flow: FlowDocument
    public let scope: VariableScope
    public var lastError: PADErrorInfo?
    public var excelSessions: [String: ExcelWorkbookSession] = [:]
    public var terminalSessions: [String: TerminalSessionState] = [:]
    public var sqlSessions: [String: SQLiteSession] = [:]
    public var browserSessionIds: Set<String> = []
    public var runtimeSensitiveVariables: Set<String> = []
    public var environmentOverrides: [String: String] = [:]
    public var dialogPresenter: FlowDialogPresenter?
    public var childFlowLoader: ((String) -> FlowDocument?)?
    public var logHandler: ((LogSeverity, String) -> Void)?

    public init(
        flow: FlowDocument,
        initialVariables: [String: PADValue] = [:],
        dialogPresenter: FlowDialogPresenter? = nil,
        childFlowLoader: ((String) -> FlowDocument?)? = nil,
        logHandler: ((LogSeverity, String) -> Void)? = nil
    ) {
        self.flow = flow
        self.scope = VariableScope(initial: initialVariables)
        self.dialogPresenter = dialogPresenter
        self.childFlowLoader = childFlowLoader
        self.logHandler = logHandler

        // Initialize declared input/output defaults
        for decl in flow.inputVariables + flow.outputVariables {
            if scope.get(decl.name) == nil && !decl.defaultValue.isEmpty {
                scope.set(decl.name, value: Self.coerceInitialValue(decl.defaultValue, type: decl.dataType))
            } else if scope.get(decl.name) == nil {
                scope.set(decl.name, value: .empty)
            }
        }
    }

    public static func coerceInitialValue(_ raw: String, type: PADVariableType) -> PADValue {
        switch type {
        case .number: return .number(Double(raw) ?? 0)
        case .boolean: return .boolean(raw.lowercased() == "true" || raw == "1")
        case .list:
            if let parsed = try? PADValue.fromJSONString(raw), case .list = parsed { return parsed }
            return .list(raw.split(separator: ",").map { .text(String($0).trimmingCharacters(in: .whitespaces)) })
        case .customObject:
            if let parsed = try? PADValue.fromJSONString(raw), case .object = parsed { return parsed }
            return .object([:])
        case .dataTable:
            if let parsed = try? PADValue.fromJSONString(raw), case .list(let rowVals) = parsed {
                let rows = rowVals.map { $0.asList }
                let maxCols = rows.map(\.count).max() ?? 0
                let cols = maxCols > 0 ? (1...maxCols).map { "Column\($0)" } : []
                return .dataTable(PADDataTable(columns: cols, rows: rows))
            }
            return .dataTable(PADDataTable())
        case .dateTime:
            if let dt = PADValue.parseDate(raw) { return .date(dt) }
            return .text(raw)
        case .file: return .file(PADFileInfo(fullName: raw))
        case .folder: return .folder(PADFolderInfo(fullName: raw))
        default: return .text(raw)
        }
    }

    public func param(_ step: FlowStep, _ key: String) -> String {
        if let v = step.parameters[key] { return v }
        return ActionCatalog.shared.action(id: step.actionId)?.parameters.first(where: { $0.key == key })?.defaultValue ?? ""
    }

    public func evalValue(_ step: FlowStep, _ key: String) throws -> PADValue {
        try ExpressionEvaluator.evaluateParameter(param(step, key), scope: scope)
    }

    public func evalString(_ step: FlowStep, _ key: String) throws -> String {
        try ExpressionEvaluator.evaluateString(param(step, key), scope: scope)
    }

    public func evalDouble(_ step: FlowStep, _ key: String) throws -> Double {
        try ExpressionEvaluator.evaluateDouble(param(step, key), scope: scope)
    }

    public func evalInt(_ step: FlowStep, _ key: String) throws -> Int {
        try ExpressionEvaluator.evaluateInt(param(step, key), scope: scope)
    }

    public func evalBool(_ step: FlowStep, _ key: String) throws -> Bool {
        try ExpressionEvaluator.evaluateBool(param(step, key), scope: scope)
    }

    public func setOutput(_ step: FlowStep, key: String, value: PADValue, markSensitive: Bool = false) {
        guard !step.disabledOutputs.contains(key) else { return }
        let specDefault = ActionCatalog.shared.action(id: step.actionId)?.outputs.first(where: { $0.key == key })?.defaultVarName ?? key
        let varName = step.outputVariables[key] ?? specDefault
        guard !varName.isEmpty else { return }
        scope.set(varName, value: value)
        if markSensitive {
            runtimeSensitiveVariables.insert(varName.lowercased())
        }
    }

    public func isSensitiveVariable(_ name: String) -> Bool {
        let lower = name.lowercased()
        if runtimeSensitiveVariables.contains(lower) { return true }
        if flow.sensitiveVariables.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { return true }
        if (flow.inputVariables + flow.outputVariables).contains(where: { $0.isSensitive && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return true
        }
        return false
    }

    public func resolveUIElement(_ step: FlowStep, key: String = "UIElementId") throws -> PADUIElementRef {
        let raw = try evalString(step, key).trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: raw), let found = flow.uiElements.first(where: { $0.id == uuid }) {
            return found
        }
        if let byName = flow.uiElements.first(where: { $0.name.caseInsensitiveCompare(raw) == .orderedSame }) {
            return byName
        }
        let norm = Self.normalizedAssetKey(raw)
        if !norm.isEmpty, let fuzzy = flow.uiElements.first(where: { Self.normalizedAssetKey($0.name) == norm }) {
            return fuzzy
        }
        let available = flow.uiElements.map(\.name).joined(separator: ", ")
        let hint = available.isEmpty ? "No UI elements captured in this flow yet." : "Available: \(available)."
        throw FlowRuntimeError("UI element '\(raw)' not found in flow repository. \(hint)")
    }

    public func resolveImageAsset(_ step: FlowStep, key: String = "ImageId") throws -> FlowImageAsset {
        let raw = try evalString(step, key).trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: raw), let found = flow.images.first(where: { $0.id == uuid }) {
            return found
        }
        if let byName = flow.images.first(where: { $0.name.caseInsensitiveCompare(raw) == .orderedSame }) {
            return byName
        }
        let norm = Self.normalizedAssetKey(raw)
        if !norm.isEmpty, let fuzzy = flow.images.first(where: { Self.normalizedAssetKey($0.name) == norm }) {
            return fuzzy
        }
        let available = flow.images.map(\.name).joined(separator: ", ")
        let hint = available.isEmpty ? "No images captured in this flow yet." : "Available: \(available)."
        throw FlowRuntimeError("Image asset '\(raw)' not found in flow repository. \(hint)")
    }

    private static func normalizedAssetKey(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    public func log(_ severity: LogSeverity, _ message: String) {
        logHandler?(severity, message)
    }

    public func cleanupResources() async {
        excelSessions.removeAll()
        for term in terminalSessions.values {
            term.close()
        }
        terminalSessions.removeAll()
        for sql in sqlSessions.values {
            sql.close()
        }
        sqlSessions.removeAll()
        let openBrowsers = browserSessionIds
        browserSessionIds.removeAll()
        if !openBrowsers.isEmpty {
            await MainActor.run {
                for sid in openBrowsers {
                    BrowserBridgeService.shared.close(sessionId: sid)
                }
            }
        }
    }
}

public typealias ActionHandler = @Sendable (FlowStep, ExecutionContext) async throws -> Void

public final class ActionExecutorRegistry: @unchecked Sendable {
    public static let shared = ActionExecutorRegistry()
    private var handlers: [String: ActionHandler] = [:]

    private init() {
        registerVariables()
        registerTextDateTimeCryptoXML()
        registerFileFolderCompression()
        registerSystemScriptingClipboard()
        registerMouseKeyboardUI()
        registerBrowserHTTP()
        registerExcel()
        registerDatabase()
        registerPDFOCREmailAI()
        registerMessageBoxes()
        registerCredentialVault()
        registerTransferAndIMAP()
        registerMacOSAdminHardware()
        registerMacOSProductivityAndVision()
    }

    public func register(_ actionId: String, handler: @escaping ActionHandler) {
        handlers[actionId] = handler
    }

    public func handler(for actionId: String) -> ActionHandler? {
        handlers[actionId]
    }
}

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
import Darwin
import Foundation
import PowerAutomateCore

final class ConsoleDialogFallback: FlowDialogPresenter {
    @MainActor
    func presentDialog(_ request: DialogRequest) async -> DialogResponse {
        switch request.kind {
        case .message(let title, let msg, _, _):
            print("[\(title)] \(msg)")
            return DialogResponse(buttonPressed: "OK", value: .empty)
        case .input(let title, let msg, let def, let inputType):
            if inputType == "Password" {
                fputs("[\(title)] \(msg): ", stdout)
                fflush(stdout)
                let secret = readSecretLine() ?? ""
                let val = secret.isEmpty ? def : secret
                return DialogResponse(buttonPressed: "OK", value: .text(val))
            }
            fputs("[\(title)] \(msg) [default: \(def)]: ", stdout)
            fflush(stdout)
            let line = readLine()
            let val = (line?.isEmpty == false) ? line! : def
            return DialogResponse(buttonPressed: "OK", value: .text(val))
        case .selectDate(_, _, _):
            return DialogResponse(buttonPressed: "OK", value: .date(Date()))
        case .selectFromList(_, _, let items, _):
            return DialogResponse(buttonPressed: "OK", value: .text(items.first ?? ""))
        case .selectFile(_, _, _, _), .selectFolder(_, _):
            return DialogResponse(buttonPressed: "Cancel", value: .text(""))
        case .customForm(let title, let msg, let fields, let submitLabel):
            if !title.isEmpty || !msg.isEmpty {
                print("[\(title)] \(msg)")
            }
            return DialogResponse(buttonPressed: submitLabel, value: .object(CustomFormFieldSpec.defaultValues(for: fields)))
        }
    }

    private func readSecretLine() -> String? {
        guard isatty(STDIN_FILENO) != 0 else {
            return readLine()
        }
        var oldTerm = termios()
        guard tcgetattr(STDIN_FILENO, &oldTerm) == 0 else {
            return readLine()
        }
        var newTerm = oldTerm
        newTerm.c_lflag &= ~UInt(ECHO)
        tcsetattr(STDIN_FILENO, TCSANOW, &newTerm)
        defer {
            tcsetattr(STDIN_FILENO, TCSANOW, &oldTerm)
            fputs("\n", stdout)
            fflush(stdout)
        }
        return readLine()
    }
}

private struct CLIRunOutput: Encodable {
    let flowId: String
    let flowName: String
    let status: String
    let durationMs: Int
    let stepsExecuted: Int
    let errorMessage: String?
    let outputs: [String: String]
}

@main
@MainActor
enum PowerAutomateCLIMain {
    private static var daemonSignalSources: [DispatchSourceSignal] = []

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            printUsage(to: stderr)
            exit(2)
        }

        switch cmd {
        case "-h", "--help", "help":
            printUsage(to: stdout)

        case "list":
            let list = FlowStore.shared.flows
            for f in list {
                print("\(f.id.uuidString)\t\(f.name)\t(\(f.totalStepCount) steps)")
            }

        case "actions":
            let query = args.dropFirst().joined(separator: " ")
            let matches = query.isEmpty ? ActionCatalog.shared.allActions : ActionCatalog.shared.search(query)
            for a in matches {
                print("[\(a.category.rawValue)] \(a.id) - \(a.name) (\(a.robinSymbol))")
            }
            print("Total: \(matches.count) actions")

        case "robin":
            guard args.count >= 2 else {
                printUsage(to: stderr)
                exit(2)
            }
            let target = args[1]
            guard let flow = resolveFlow(target) else {
                fputs("Flow not found: \(target)\n", stderr)
                exit(1)
            }
            print(RobinScriptCodec.serialize(flow: flow))

        case "validate":
            guard args.count >= 2 else {
                printUsage(to: stderr)
                exit(2)
            }
            let target = args[1]
            guard let flow = resolveFlow(target) else {
                fputs("Flow not found: \(target)\n", stderr)
                exit(1)
            }
            let issues = FlowValidator.validate(flow: flow)
            if issues.isEmpty {
                print("OK: '\(flow.name)' has no validation issues.")
                return
            }
            var hasError = false
            for issue in issues {
                if issue.severity == .error { hasError = true }
                let loc = issue.lineNumber.map { "\(issue.subflowName):\($0)" } ?? issue.subflowName
                fputs("[\(issue.severity.rawValue.uppercased())] \(loc) \(issue.message)\n", stderr)
            }
            if hasError {
                exit(1)
            }

        case "run":
            guard args.count >= 2 else {
                printUsage(to: stderr)
                exit(2)
            }
            let target = args[1]
            guard let flow = resolveFlow(target) else {
                fputs("Flow not found: \(target)\n", stderr)
                exit(1)
            }
            let parsed = parseRunFlags(Array(args.dropFirst(2)), for: flow)
            let record = await runHeadless(flow: flow, initialVariables: parsed.initialVariables)
            if parsed.jsonOutput {
                let payload = CLIRunOutput(
                    flowId: record.flowId.uuidString,
                    flowName: record.flowName,
                    status: record.status.rawValue,
                    durationMs: record.durationMs,
                    stepsExecuted: record.stepsExecuted,
                    errorMessage: record.errorMessage,
                    outputs: record.outputSnapshot
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) {
                    print(text)
                }
            } else {
                for entry in record.logs {
                    print("[\(entry.severity.rawValue.uppercased())] \(entry.message)")
                }
                if record.status == .failed {
                    fputs("FAILED: \(record.errorMessage ?? "Unknown error")\n", stderr)
                } else {
                    print("Status: \(record.status.rawValue) (\(record.durationMs) ms, \(record.stepsExecuted) steps)")
                    if !record.outputSnapshot.isEmpty {
                        for key in record.outputSnapshot.keys.sorted() {
                            print("Output \(key) = \(record.outputSnapshot[key] ?? "")")
                        }
                    }
                }
            }
            if record.status == .failed || record.status == .stopped {
                exit(1)
            }

        case "trigger-daemon":
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            var activeFlowIds: Set<UUID> = []
            TriggerSchedulerService.shared.start(store: FlowStore.shared, reloadFromDiskOnTick: true) { flow, source in
                guard !activeFlowIds.contains(flow.id) else { return }
                activeFlowIds.insert(flow.id)
                let engine = FlowExecutionEngine()
                engine.start(
                    flow: flow,
                    dialogPresenter: ConsoleDialogFallback(),
                    childFlowLoader: { FlowStore.shared.flow(named: $0) },
                    triggerSource: "\(source) (Daemon)"
                ) { record in
                    Task { @MainActor in
                        activeFlowIds.remove(flow.id)
                        FlowStore.shared.recordRun(record)
                    }
                }
            }
            installDaemonSignalHandlers()
            fputs("Mac Automate trigger daemon started (\(FlowStore.shared.flows.count) flows loaded)\n", stderr)
            app.run()

        default:
            fputs("Unknown command: \(cmd)\n", stderr)
            printUsage(to: stderr)
            exit(2)
        }
    }

    private static func installDaemonSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                Task { @MainActor in
                    TriggerSchedulerService.shared.stop()
                    ActiveRunRegistry.shared.stopAll()
                    NSApplication.shared.terminate(nil)
                }
            }
            source.resume()
            daemonSignalSources.append(source)
        }
    }

    private struct ParsedRunFlags {
        var initialVariables: [String: PADValue] = [:]
        var jsonOutput = false
    }

    private static func parseRunFlags(_ flags: [String], for flow: FlowDocument) -> ParsedRunFlags {
        var result = ParsedRunFlags()
        var rawInputs: [String: PADValue] = [:]
        var i = 0
        while i < flags.count {
            let flag = flags[i]
            switch flag {
            case "--json":
                result.jsonOutput = true
                i += 1
            case "--input":
                guard i + 1 < flags.count else {
                    fputs("Missing Key=Value after --input\n", stderr)
                    exit(2)
                }
                let pair = flags[i + 1]
                guard let eq = pair.firstIndex(of: "=") else {
                    fputs("Invalid --input format '\(pair)'. Expected Key=Value.\n", stderr)
                    exit(2)
                }
                let key = String(pair[..<eq]).trimmingCharacters(in: .whitespaces)
                let rawVal = String(pair[pair.index(after: eq)...])
                if let decl = flow.inputVariables.first(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame || (!($0.externalName.isEmpty) && $0.externalName.caseInsensitiveCompare(key) == .orderedSame) }) {
                    rawInputs[decl.name] = ExecutionContext.coerceInitialValue(rawVal, type: decl.dataType)
                } else {
                    rawInputs[key] = .text(rawVal)
                }
                i += 2
            case "--inputs-json":
                guard i + 1 < flags.count else {
                    fputs("Missing JSON string after --inputs-json\n", stderr)
                    exit(2)
                }
                do {
                    let parsed = try PADValue.fromJSONString(flags[i + 1])
                    guard case .object(let dict) = parsed else {
                        fputs("--inputs-json must be a JSON object.\n", stderr)
                        exit(2)
                    }
                    for (k, v) in dict {
                        if let decl = flow.inputVariables.first(where: { $0.name.caseInsensitiveCompare(k) == .orderedSame || (!($0.externalName.isEmpty) && $0.externalName.caseInsensitiveCompare(k) == .orderedSame) }) {
                            rawInputs[decl.name] = v
                        } else {
                            rawInputs[k] = v
                        }
                    }
                } catch {
                    fputs("Failed to parse --inputs-json: \(error.localizedDescription)\n", stderr)
                    exit(2)
                }
                i += 2
            default:
                fputs("Unknown option: \(flag)\n", stderr)
                printUsage(to: stderr)
                exit(2)
            }
        }
        result.initialVariables = rawInputs
        return result
    }

    @MainActor
    private static func resolveFlow(_ arg: String) -> FlowDocument? {
        let url = URL(fileURLWithPath: ProcessRunner.expandPath(arg))
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
            do {
                if url.pathExtension.lowercased() == "robin" {
                    let txt = try String(contentsOf: url, encoding: .utf8)
                    return FlowDocument(name: url.deletingPathExtension().lastPathComponent, subflows: RobinScriptCodec.parse(txt))
                }
                let data = try Data(contentsOf: url)
                let dec = JSONDecoder()
                dec.dateDecodingStrategy = .iso8601
                return try dec.decode(FlowDocument.self, from: data)
            } catch {
                fputs("Failed to load flow '\(url.path)': \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
        if let uuid = UUID(uuidString: arg), let byId = FlowStore.shared.flow(id: uuid) {
            return byId
        }
        return FlowStore.shared.flow(named: arg)
    }

    @MainActor
    private static func runHeadless(flow: FlowDocument, initialVariables: [String: PADValue]) async -> FlowRunRecord {
        let engine = FlowExecutionEngine()
        let presenter = ConsoleDialogFallback()
        let record = await engine.runAndWait(
            flow: flow,
            initialVariables: initialVariables,
            dialogPresenter: presenter,
            childFlowLoader: { FlowStore.shared.flow(named: $0) },
            triggerSource: "CLI"
        )
        FlowStore.shared.recordRun(record)
        return record
    }

    private static func printUsage(to stream: UnsafeMutablePointer<FILE>) {
        fputs("""
        Mac Automate CLI
        Usage:
          macautomate-cli list                                       List saved flows
          macautomate-cli actions [query]                            List or search actions
          macautomate-cli robin <name|id|file>                       Print Robin script for a flow
          macautomate-cli validate <name|id|file>                    Validate flow structure and parameters
          macautomate-cli run <name|id|file> [options]               Execute a .padflow, .robin, or saved flow
            --input Key=Value                                        Set an input variable (repeatable)
            --inputs-json '{"Key":"Value"}'                          Set input variables from JSON object
            --json                                                   Emit machine-readable JSON result
          macautomate-cli trigger-daemon                             Run background trigger scheduler daemon
        """, stream)
    }
}

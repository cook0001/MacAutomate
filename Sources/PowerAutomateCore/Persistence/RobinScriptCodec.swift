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

public struct RobinParseDiagnostic: Equatable, Sendable {
    public var lineNumber: Int
    public var text: String

    public init(lineNumber: Int, text: String) {
        self.lineNumber = lineNumber
        self.text = text
    }
}

public struct RobinParseResult: Sendable {
    public var subflows: [Subflow]
    public var unrecognizedLines: [RobinParseDiagnostic]

    public init(subflows: [Subflow], unrecognizedLines: [RobinParseDiagnostic] = []) {
        self.subflows = subflows
        self.unrecognizedLines = unrecognizedLines
    }
}

public enum RobinScriptCodec {
    private struct CatalogEntry: Sendable {
        let def: ActionDefinition
        let upperSymbol: String
    }

    private static let sortedCatalogEntries: [CatalogEntry] = {
        ActionCatalog.shared.allActions
            .filter { !$0.robinSymbol.isEmpty }
            .sorted { $0.robinSymbol.count > $1.robinSymbol.count }
            .map { CatalogEntry(def: $0, upperSymbol: $0.robinSymbol.uppercased()) }
    }()

    private static let positionalOutRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\bOut\s*=>\s*([A-Za-z0-9_%,\s]+)$"#,
        options: .caseInsensitive
    )

    public static func serialize(flow: FlowDocument) -> String {
        var chunks: [String] = []
        for subflow in flow.subflows {
            if subflow.name != "Main" {
                let headerName = subflow.name.contains(" ") ? quoteString(subflow.name) : subflow.name
                chunks.append("FUNCTION \(headerName) GLOBAL")
            }
            let body = serialize(steps: subflow.steps, baseIndent: subflow.name == "Main" ? 0 : 1)
            if !body.isEmpty {
                chunks.append(body)
            }
            if subflow.name != "Main" {
                chunks.append("END FUNCTION")
            }
            chunks.append("")
        }
        return chunks.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    public static func serialize(steps: [FlowStep], baseIndent: Int = 0) -> String {
        let structure = BlockStructureInfo.analyze(steps: steps)
        var lines: [String] = []

        for (idx, step) in steps.enumerated() {
            let indentCount = idx < structure.indentLevels.count ? structure.indentLevels[idx] : 0
            let indent = String(repeating: "    ", count: baseIndent + indentCount)

            if step.hasBreakpoint {
                lines.append(indent + "# @breakpoint")
            }
            if let note = step.comment, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append(indent + "# @note: \(escapeString(note))")
            }
            if !step.disabledOutputs.isEmpty {
                let sortedKeys = step.disabledOutputs.sorted().joined(separator: ",")
                lines.append(indent + "# @disabledOutputs: \(sortedKeys)")
            }

            let prefix = step.isEnabled ? "" : "DISABLE "
            lines.append(indent + prefix + serializeStep(step))

            if step.onError.isCustomized {
                lines.append(contentsOf: serializeOnError(step.onError, indent: indent))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func serializeOnError(_ cfg: OnErrorConfig, indent: String) -> [String] {
        var out: [String] = [indent + "ON ERROR"]
        let inner = indent + "    "
        if cfg.retryEnabled {
            out.append("\(inner)RETRY \(cfg.retryCount) TIMES INTERVAL \(cfg.retryIntervalSec)")
        }
        if !cfg.setVariableName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append("\(inner)SET \(cfg.setVariableName) TO \(formatArg(cfg.setVariableValue))")
        }
        for extra in cfg.additionalVariableRules where !extra.variableName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append("\(inner)SET \(extra.variableName) TO \(formatArg(extra.valueExpression))")
        }
        if !cfg.runSubflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let sub = cfg.runSubflowName.contains(" ") ? quoteString(cfg.runSubflowName) : cfg.runSubflowName
            out.append("\(inner)CALL \(sub)")
        }
        for rule in cfg.errorRules {
            if let data = try? JSONEncoder().encode(rule), let json = String(data: data, encoding: .utf8) {
                out.append("\(inner)RULE \(quoteString(json))")
            }
        }
        if cfg.policy == .continueFlow {
            switch cfg.continueMode {
            case .goToNextAction:
                out.append("\(inner)CONTINUE NEXT")
            case .repeatAction:
                out.append("\(inner)CONTINUE REPEAT")
            case .goToLabel:
                let lbl = cfg.goToLabelName.contains(" ") ? quoteString(cfg.goToLabelName) : cfg.goToLabelName
                out.append("\(inner)CONTINUE LABEL \(lbl)")
            }
        } else {
            out.append("\(inner)THROW ERROR")
        }
        out.append(indent + "END")
        return out
    }

    private static func serializeStep(_ step: FlowStep) -> String {
        let catalog = ActionCatalog.shared
        guard let def = catalog.action(id: step.actionId) else {
            return "# Unknown action: \(step.actionId)"
        }
        func pVal(_ key: String) -> String {
            step.parameters[key] ?? def.parameters.first(where: { $0.key == key })?.defaultValue ?? ""
        }
        func formatCondition(lhs: String, op: String, rhs: String) -> String {
            let sym = robinOp(op)
            if sym == "Is empty" || sym == "Is not empty" {
                return "\(formatArg(lhs)) \(sym)"
            }
            return "\(formatArg(lhs)) \(sym) \(formatArg(rhs))"
        }

        switch step.actionId {
        case "flow.comment":
            return "# \(escapeInlineComment(pVal("Text")))"
        case "variables.set":
            let outName = step.outputVariables["Variable"] ?? "NewVar"
            return "SET \(outName) TO \(formatArg(pVal("Value")))"
        case "conditionals.if":
            return "IF \(formatCondition(lhs: pVal("FirstOperand"), op: pVal("Operator"), rhs: pVal("SecondOperand"))) THEN"
        case "conditionals.else_if":
            return "ELSE IF \(formatCondition(lhs: pVal("FirstOperand"), op: pVal("Operator"), rhs: pVal("SecondOperand"))) THEN"
        case "conditionals.else":
            return "ELSE"
        case "conditionals.end", "loops.end", "conditionals.end_switch", "flow.end_block_error":
            return "END"
        case "conditionals.switch":
            return "SWITCH \(formatArg(pVal("ValueToCheck")))"
        case "conditionals.case":
            let sym = robinOp(pVal("Operator"))
            if sym == "Is empty" || sym == "Is not empty" {
                return "CASE \(sym)"
            }
            return "CASE \(sym) \(formatArg(pVal("Value")))"
        case "conditionals.default_case":
            return "DEFAULT"
        case "loops.loop":
            let idxVar = step.outputVariables["LoopIndex"] ?? "LoopIndex"
            return "LOOP \(idxVar) FROM \(formatArg(pVal("StartIndex"))) TO \(formatArg(pVal("EndIndex"))) STEP \(formatArg(pVal("Increment")))"
        case "loops.loop_condition":
            return "LOOP WHILE \(formatCondition(lhs: pVal("FirstOperand"), op: pVal("Operator"), rhs: pVal("SecondOperand")))"
        case "loops.for_each":
            let itemVar = step.outputVariables["CurrentItem"] ?? "CurrentItem"
            return "LOOP FOREACH \(itemVar) IN \(formatArg(pVal("ValueToIterate")))"
        case "loops.next":
            return "NEXT LOOP"
        case "loops.exit":
            return "EXIT LOOP"
        case "flow.label":
            let name = pVal("Name")
            return "LABEL \(name.contains(" ") ? quoteString(name) : name)"
        case "flow.goto":
            let name = pVal("LabelName")
            return "GOTO \(name.contains(" ") ? quoteString(name) : name)"
        case "flow.run_subflow":
            let name = pVal("SubflowName")
            return "CALL \(name.contains(" ") ? quoteString(name) : name)"
        case "flow.exit_subflow":
            return "EXIT FUNCTION"
        case "flow.wait":
            return "WAIT \(formatArg(pVal("Duration")))"
        case "flow.stop":
            let msg = pVal("ErrorMessage")
            return pVal("Result") == "With error message" ? "EXIT DESCRIPTION: \(formatArg(msg))" : "EXIT"
        case "flow.region":
            let name = pVal("Name")
            return "REGION \(name.contains(" ") ? quoteString(name) : name)"
        case "flow.end_region":
            return "ENDREGION"
        default:
            var parts: [String] = []
            for pSpec in def.parameters {
                let v = pVal(pSpec.key)
                if !v.isEmpty || pSpec.isRequired {
                    parts.append("\(pSpec.key): \(formatArg(v))")
                }
            }
            for oSpec in def.outputs where !step.disabledOutputs.contains(oSpec.key) {
                let outName = step.outputVariables[oSpec.key] ?? oSpec.defaultVarName
                if !outName.isEmpty {
                    parts.append("\(oSpec.key)=> \(outName)")
                }
            }
            return parts.isEmpty ? def.robinSymbol : "\(def.robinSymbol) \(parts.joined(separator: " "))"
        }
    }

    private static func formatArg(_ val: String) -> String {
        if val.isEmpty {
            return "''"
        }
        let hasSpecial = val.contains(where: { $0.isWhitespace || $0.isNewline || $0 == "'" || $0 == "\"" || $0 == "," || $0 == ")" || $0 == "(" || $0 == "\\" })
        if !hasSpecial {
            if val.hasPrefix("%") && val.hasSuffix("%") && val.count >= 2 {
                return val
            }
            if let num = Double(val), num.isFinite {
                return val
            }
            let lower = val.lowercased()
            if lower == "true" || lower == "false" {
                return val
            }
        }
        return quoteString(val)
    }

    private static func quoteString(_ val: String) -> String {
        "'\(escapeString(val))'"
    }

    private static func escapeString(_ val: String) -> String {
        var out = ""
        out.reserveCapacity(val.count + 4)
        for ch in val {
            switch ch {
            case "\\": out.append("\\\\")
            case "'": out.append("\\'")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default: out.append(ch)
            }
        }
        return out
    }

    private static func escapeInlineComment(_ val: String) -> String {
        val.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private static func unescapeString(_ val: String) -> String {
        var out = ""
        out.reserveCapacity(val.count)
        var i = val.startIndex
        while i < val.endIndex {
            let ch = val[i]
            if ch == "\\" {
                let next = val.index(after: i)
                if next < val.endIndex {
                    switch val[next] {
                    case "\\": out.append("\\")
                    case "'": out.append("'")
                    case "\"": out.append("\"")
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    default:
                        out.append("\\")
                        out.append(val[next])
                    }
                    i = val.index(after: next)
                    continue
                }
            }
            out.append(ch)
            i = val.index(after: i)
        }
        return out
    }

    public static func parse(_ script: String) -> [Subflow] {
        parseWithDiagnostics(script).subflows
    }

    public static func parseSteps(_ script: String) -> [FlowStep] {
        parseWithDiagnostics(script).subflows.first?.steps ?? []
    }

    public static func parseWithDiagnostics(_ script: String) -> RobinParseResult {
        var subflows: [Subflow] = [Subflow(name: "Main", steps: [])]
        var currentIndex = 0
        var blockStack: [String] = []
        var unrecognized: [RobinParseDiagnostic] = []

        var pendingBreakpoint = false
        var pendingNote = ""
        var pendingDisabledOutputs: Set<String> = []
        var inOnErrorBlock = false
        var activeOnError = OnErrorConfig()
        var hasPrimaryOnErrorVar = false

        let lines = script.components(separatedBy: .newlines)
        for (idx, rawLine) in lines.enumerated() {
            var line = normalizeSmartQuotes(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            let upper = line.uppercased()

            if inOnErrorBlock {
                if upper == "END" || upper == "END ON ERROR" {
                    if !subflows[currentIndex].steps.isEmpty {
                        subflows[currentIndex].steps[subflows[currentIndex].steps.count - 1].onError = activeOnError
                    }
                    inOnErrorBlock = false
                    activeOnError = OnErrorConfig()
                    hasPrimaryOnErrorVar = false
                } else {
                    parseOnErrorDirective(line, upper: upper, config: &activeOnError, hasPrimaryVar: &hasPrimaryOnErrorVar)
                }
                continue
            }

            if line == "# @breakpoint" {
                pendingBreakpoint = true
                continue
            }
            if line.hasPrefix("# @note:") {
                let rawNote = String(line.dropFirst("# @note:".count)).trimmingCharacters(in: .whitespaces)
                pendingNote = unescapeString(rawNote)
                continue
            }
            if line.hasPrefix("# @disabledOutputs:") {
                let rawKeys = String(line.dropFirst("# @disabledOutputs:".count)).trimmingCharacters(in: .whitespaces)
                pendingDisabledOutputs = Set(rawKeys.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
                continue
            }

            if upper == "ON ERROR" {
                inOnErrorBlock = true
                activeOnError = OnErrorConfig()
                hasPrimaryOnErrorVar = false
                continue
            }

            var enabled = true
            if line.hasPrefix("// [DISABLED] ") {
                enabled = false
                line = String(line.dropFirst("// [DISABLED] ".count)).trimmingCharacters(in: .whitespaces)
            } else if upper.hasPrefix("DISABLE ") {
                enabled = false
                line = String(line.dropFirst("DISABLE ".count)).trimmingCharacters(in: .whitespaces)
            }

            let lineUpper = line.uppercased()

            if lineUpper.hasPrefix("FUNCTION ") {
                var rest = String(line.dropFirst(9)).trimmingCharacters(in: .whitespaces)
                if rest.uppercased().hasSuffix(" GLOBAL") {
                    rest = String(rest.dropLast(7)).trimmingCharacters(in: .whitespaces)
                }
                let fnName = unquote(rest).isEmpty ? "Subflow" : unquote(rest)
                blockStack.removeAll()
                if let existing = subflows.firstIndex(where: { $0.name.caseInsensitiveCompare(fnName) == .orderedSame }) {
                    currentIndex = existing
                } else {
                    subflows.append(Subflow(name: fnName, steps: []))
                    currentIndex = subflows.count - 1
                }
                continue
            }
            if lineUpper == "END FUNCTION" {
                blockStack.removeAll()
                currentIndex = 0
                continue
            }

            var wasUnrecognized = false
            if var step = parseLine(line, blockStack: &blockStack, unrecognized: &wasUnrecognized) {
                step.isEnabled = enabled
                if pendingBreakpoint {
                    step.hasBreakpoint = true
                    pendingBreakpoint = false
                }
                if !pendingNote.isEmpty {
                    step.comment = pendingNote
                    pendingNote = ""
                }
                if !pendingDisabledOutputs.isEmpty {
                    step.disabledOutputs = pendingDisabledOutputs
                    pendingDisabledOutputs.removeAll()
                }
                subflows[currentIndex].steps.append(step)
            }
            if wasUnrecognized {
                unrecognized.append(RobinParseDiagnostic(lineNumber: idx + 1, text: line))
            }
        }
        return RobinParseResult(subflows: subflows, unrecognizedLines: unrecognized)
    }

    private static func parseOnErrorDirective(
        _ line: String,
        upper: String,
        config: inout OnErrorConfig,
        hasPrimaryVar: inout Bool
    ) {
        if upper.hasPrefix("RETRY ") {
            config.retryEnabled = true
            let tokens = line.split(separator: " ").map(String.init)
            if tokens.count >= 2, let count = Int(tokens[1]) {
                config.retryCount = max(1, count)
            }
            if let intervalIdx = tokens.firstIndex(where: { $0.uppercased() == "INTERVAL" }),
               intervalIdx + 1 < tokens.count,
               let sec = Double(tokens[intervalIdx + 1]) {
                config.retryIntervalSec = max(0.1, sec)
            }
        } else if upper.hasPrefix("SET "), let toRange = findTopLevelKeyword(" TO ", in: line) {
            let varName = String(line[line.index(line.startIndex, offsetBy: 4)..<toRange.lowerBound])
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%")))
            let valRaw = unquote(String(line[toRange.upperBound...]).trimmingCharacters(in: .whitespaces))
            if !hasPrimaryVar {
                config.setVariableName = varName
                config.setVariableValue = valRaw
                hasPrimaryVar = true
            } else {
                config.additionalVariableRules.append(OnErrorVariableRule(variableName: varName, valueExpression: valRaw))
            }
        } else if upper.hasPrefix("CALL ") {
            config.runSubflowName = unquote(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
        } else if upper.hasPrefix("RULE ") {
            let jsonText = unquote(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            if let data = jsonText.data(using: .utf8),
               let rule = try? JSONDecoder().decode(OnErrorTypeRule.self, from: data) {
                config.errorRules.append(rule)
            }
        } else if upper == "CONTINUE NEXT" {
            config.policy = .continueFlow
            config.continueMode = .goToNextAction
        } else if upper == "CONTINUE REPEAT" {
            config.policy = .continueFlow
            config.continueMode = .repeatAction
        } else if upper.hasPrefix("CONTINUE LABEL ") {
            config.policy = .continueFlow
            config.continueMode = .goToLabel
            config.goToLabelName = unquote(String(line.dropFirst(15)).trimmingCharacters(in: .whitespaces))
        } else if upper == "THROW ERROR" {
            config.policy = .throwError
        }
    }

    private static func parseLine(
        _ line: String,
        blockStack: inout [String],
        unrecognized: inout Bool
    ) -> FlowStep? {
        if line.hasPrefix("#") || line.hasPrefix("//") {
            let rawText = String(line.drop(while: { $0 == "#" || $0 == "/" || $0 == " " }))
            return FlowStep(actionId: "flow.comment", parameters: ["Text": unescapeString(rawText)])
        }

        let upper = line.uppercased()
        if upper.hasPrefix("SET "), let toRange = findTopLevelKeyword(" TO ", in: line) {
            let varName = String(line[line.index(line.startIndex, offsetBy: 4)..<toRange.lowerBound])
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%")))
            let valRaw = unquote(String(line[toRange.upperBound...]).trimmingCharacters(in: .whitespaces))
            return FlowStep(actionId: "variables.set", parameters: ["Value": valRaw], outputVariables: ["Variable": varName])
        }

        if upper.hasPrefix("IF ") {
            if !matchesSpecializedIfSymbol(line, upper: upper) {
                let body = upper.hasSuffix(" THEN")
                    ? String(line.dropFirst(3).dropLast(5))
                    : String(line.dropFirst(3))
                let expr = stripOuterParens(body.trimmingCharacters(in: .whitespaces))
                let (lhs, op, rhs) = splitCondition(expr)
                blockStack.append("if")
                return FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": lhs, "Operator": op, "SecondOperand": rhs])
            }
        }
        if upper.hasPrefix("ELSE IF ") || upper.hasPrefix("ELSEIF ") {
            let dropLen = upper.hasPrefix("ELSE IF ") ? 8 : 7
            let body = upper.hasSuffix(" THEN")
                ? String(line.dropFirst(dropLen).dropLast(5))
                : String(line.dropFirst(dropLen))
            let expr = stripOuterParens(body.trimmingCharacters(in: .whitespaces))
            let (lhs, op, rhs) = splitCondition(expr)
            return FlowStep(actionId: "conditionals.else_if", parameters: ["FirstOperand": lhs, "Operator": op, "SecondOperand": rhs])
        }
        if upper == "ELSE" {
            return FlowStep(actionId: "conditionals.else")
        }
        if upper.hasPrefix("SWITCH ") {
            let val = unquote(stripOuterParens(String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)))
            blockStack.append("switch")
            return FlowStep(actionId: "conditionals.switch", parameters: ["ValueToCheck": val])
        }
        if upper.hasPrefix("CASE ") {
            let expr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            let (op, rhs) = splitCaseCondition(expr)
            return FlowStep(actionId: "conditionals.case", parameters: ["Operator": op, "Value": rhs])
        }
        if upper == "DEFAULT" {
            return FlowStep(actionId: "conditionals.default_case")
        }
        if upper.hasPrefix("LOOP FOREACH ") {
            let rest = String(line.dropFirst(13)).trimmingCharacters(in: .whitespaces)
            if let inRange = findTopLevelKeyword(" IN ", in: rest) {
                let itemVar = String(rest[..<inRange.lowerBound])
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%")))
                let col = unquote(String(rest[inRange.upperBound...]).trimmingCharacters(in: .whitespaces))
                blockStack.append("loop")
                return FlowStep(actionId: "loops.for_each", parameters: ["ValueToIterate": col], outputVariables: ["CurrentItem": itemVar])
            }
        }
        if upper.hasPrefix("LOOP WHILE ") {
            let expr = stripOuterParens(String(line.dropFirst(11)).trimmingCharacters(in: .whitespaces))
            let (lhs, op, rhs) = splitCondition(expr)
            blockStack.append("loop")
            return FlowStep(actionId: "loops.loop_condition", parameters: ["FirstOperand": lhs, "Operator": op, "SecondOperand": rhs])
        }
        if upper.hasPrefix("LOOP ") {
            let rest = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if let fromRange = findTopLevelKeyword(" FROM ", in: rest) {
                let varName = String(rest[..<fromRange.lowerBound])
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%")))
                let afterFrom = String(rest[fromRange.upperBound...])
                if let toRange = findTopLevelKeyword(" TO ", in: afterFrom) {
                    let startExpr = unquote(String(afterFrom[..<toRange.lowerBound]).trimmingCharacters(in: .whitespaces))
                    let afterTo = String(afterFrom[toRange.upperBound...])
                    if let stepRange = findTopLevelKeyword(" STEP ", in: afterTo) {
                        let endExpr = unquote(String(afterTo[..<stepRange.lowerBound]).trimmingCharacters(in: .whitespaces))
                        let stepExpr = unquote(String(afterTo[stepRange.upperBound...]).trimmingCharacters(in: .whitespaces))
                        blockStack.append("loop")
                        return FlowStep(
                            actionId: "loops.loop",
                            parameters: ["StartIndex": startExpr, "EndIndex": endExpr, "Increment": stepExpr],
                            outputVariables: ["LoopIndex": varName]
                        )
                    }
                }
            }
        }
        if upper == "NEXT LOOP" { return FlowStep(actionId: "loops.next") }
        if upper == "EXIT LOOP" { return FlowStep(actionId: "loops.exit") }
        if upper == "END" || upper == "ENDIF" || upper == "END IF" || upper == "ENDLOOP" || upper == "END LOOP" || upper == "END SWITCH" || upper == "ENDSWITCH" || upper == "END ERROR" {
            if upper == "ENDIF" || upper == "END IF" {
                if blockStack.last == "if" { _ = blockStack.popLast() }
                return FlowStep(actionId: "conditionals.end")
            }
            if upper == "ENDLOOP" || upper == "END LOOP" {
                if blockStack.last == "loop" { _ = blockStack.popLast() }
                return FlowStep(actionId: "loops.end")
            }
            if upper == "END SWITCH" || upper == "ENDSWITCH" {
                if blockStack.last == "switch" { _ = blockStack.popLast() }
                return FlowStep(actionId: "conditionals.end_switch")
            }
            if upper == "END ERROR" {
                if blockStack.last == "error" { _ = blockStack.popLast() }
                return FlowStep(actionId: "flow.end_block_error")
            }
            let top = blockStack.popLast() ?? "if"
            switch top {
            case "loop": return FlowStep(actionId: "loops.end")
            case "switch": return FlowStep(actionId: "conditionals.end_switch")
            case "error": return FlowStep(actionId: "flow.end_block_error")
            default: return FlowStep(actionId: "conditionals.end")
            }
        }
        if upper.hasPrefix("REGION ") {
            return FlowStep(actionId: "flow.region", parameters: ["Name": unquote(String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces))])
        }
        if upper == "ENDREGION" { return FlowStep(actionId: "flow.end_region") }
        if upper.hasPrefix("LABEL ") {
            return FlowStep(actionId: "flow.label", parameters: ["Name": unquote(String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces))])
        }
        if upper.hasPrefix("GOTO ") {
            return FlowStep(actionId: "flow.goto", parameters: ["LabelName": unquote(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))])
        }
        if upper.hasPrefix("CALL ") {
            return FlowStep(actionId: "flow.run_subflow", parameters: ["SubflowName": unquote(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))])
        }
        if upper == "EXIT FUNCTION" { return FlowStep(actionId: "flow.exit_subflow") }
        if upper.hasPrefix("WAIT ") || upper.hasPrefix("WAIT(") {
            let rawDur = upper.hasPrefix("WAIT(")
                ? stripOuterParens(String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces))
                : String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            let cleanedDur = unquote(rawDur.replacingOccurrences(of: "Duration:", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces))
            return FlowStep(actionId: "flow.wait", parameters: ["Duration": cleanedDur])
        }
        if upper == "EXIT" {
            return FlowStep(actionId: "flow.stop", parameters: ["Result": "Successfully"])
        }
        if upper.hasPrefix("EXIT ") {
            let rest = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if rest.uppercased().hasPrefix("DESCRIPTION:") {
                let msg = unquote(String(rest.dropFirst("DESCRIPTION:".count)).trimmingCharacters(in: .whitespaces))
                return FlowStep(actionId: "flow.stop", parameters: ["Result": "With error message", "ErrorMessage": msg])
            }
        }

        guard let def = findCatalogSymbol(line, upper: upper) else {
            unrecognized = true
            return FlowStep(actionId: "flow.comment", parameters: ["Text": line])
        }

        if def.blockRole == .blockStart {
            if def.id == "flow.on_block_error" {
                blockStack.append("error")
            } else if def.category == .loops {
                blockStack.append("loop")
            } else if def.category == .conditionals {
                blockStack.append("if")
            }
        }

        var step = def.makeDefaultStep()
        let argSlice = String(line.dropFirst(def.robinSymbol.count)).trimmingCharacters(in: .whitespaces)
        if !argSlice.isEmpty {
            let (params, outs, positionalOuts) = parseActionArgs(argSlice)
            for (rawKey, val) in params {
                let canonicalKey = def.parameters.first { $0.key.caseInsensitiveCompare(rawKey) == .orderedSame }?.key ?? rawKey
                step.parameters[canonicalKey] = normalizeParsedParameterValue(val, key: canonicalKey, action: def)
            }
            for (rawKey, varName) in outs {
                let canonicalKey = def.outputs.first { $0.key.caseInsensitiveCompare(rawKey) == .orderedSame }?.key ?? rawKey
                step.outputVariables[canonicalKey] = varName
            }
            if !positionalOuts.isEmpty {
                for (i, varName) in positionalOuts.enumerated() where i < def.outputs.count {
                    step.outputVariables[def.outputs[i].key] = varName
                }
            }
        }
        return step
    }

    private static func matchesSpecializedIfSymbol(_ line: String, upper: String) -> Bool {
        guard let def = findCatalogSymbol(line, upper: upper) else { return false }
        return def.id != "conditionals.if" && def.robinSymbol.uppercased().hasPrefix("IF ")
    }

    private static func findCatalogSymbol(_ line: String, upper: String) -> ActionDefinition? {
        for entry in sortedCatalogEntries {
            guard upper.hasPrefix(entry.upperSymbol) else { continue }
            let count = entry.def.robinSymbol.count
            if line.count == count { return entry.def }
            let nextChar = line[line.index(line.startIndex, offsetBy: count)]
            if nextChar.isWhitespace || nextChar == "(" {
                return entry.def
            }
        }
        return nil
    }

    private static func parseActionArgs(_ rawInput: String) -> ([String: String], [String: String], [String]) {
        var working = rawInput.trimmingCharacters(in: .whitespaces)
        var trailingSection = ""

        if working.hasPrefix("("), let closeIdx = findMatchingCloseParen(in: working) {
            let inside = String(working[working.index(after: working.startIndex)..<closeIdx])
            let after = String(working[working.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
            working = inside
            trailingSection = after
        }

        var params: [String: String] = [:]
        var outs: [String: String] = [:]
        var positionalOuts: [String] = []

        func extractKeyValues(from text: String) {
            var cleaned = text
            if let outRegex = positionalOutRegex {
                let ns = cleaned as NSString
                if let m = outRegex.firstMatch(in: cleaned, range: NSRange(location: 0, length: ns.length)) {
                    let listStr = ns.substring(with: m.range(at: 1))
                    positionalOuts.append(contentsOf: listStr
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%"))) }
                        .filter { !$0.isEmpty })
                    cleaned = ns.substring(to: m.range.location)
                }
            }

            let chars = Array(cleaned)
            let count = chars.count
            var i = 0

            func skipSeparators() {
                while i < count && (chars[i].isWhitespace || chars[i] == "," || chars[i] == ")") {
                    i += 1
                }
            }

            while i < count {
                skipSeparators()
                if i >= count { break }

                let keyStart = i
                while i < count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    i += 1
                }
                guard i > keyStart else {
                    i += 1
                    continue
                }
                let key = String(chars[keyStart..<i])

                while i < count && chars[i].isWhitespace { i += 1 }
                guard i < count else { break }

                let isOutput: Bool
                if chars[i] == ":" {
                    isOutput = false
                    i += 1
                } else if chars[i] == "=" && i + 1 < count && chars[i + 1] == ">" {
                    isOutput = true
                    i += 2
                } else {
                    continue
                }

                while i < count && chars[i].isWhitespace { i += 1 }
                guard i < count else { break }

                let rawVal: String
                if chars[i] == "'" || chars[i] == "\"" {
                    let quote = chars[i]
                    let valStart = i
                    i += 1
                    while i < count {
                        if chars[i] == "\\" && i + 1 < count {
                            i += 2
                            continue
                        }
                        if chars[i] == quote {
                            if quote == "'" && i + 1 < count && chars[i + 1] == "'" {
                                i += 2
                                continue
                            }
                            i += 1
                            break
                        }
                        i += 1
                    }
                    rawVal = String(chars[valStart..<i])
                } else {
                    let valStart = i
                    while i < count && !chars[i].isWhitespace && chars[i] != "," && chars[i] != ")" {
                        i += 1
                    }
                    rawVal = String(chars[valStart..<i])
                }

                let val = unquote(rawVal)
                if isOutput {
                    outs[key] = val.trimmingCharacters(in: CharacterSet(charactersIn: "%"))
                } else {
                    params[key] = val
                }
            }
        }

        extractKeyValues(from: working)
        if !trailingSection.isEmpty {
            extractKeyValues(from: trailingSection)
        }
        return (params, outs, positionalOuts)
    }

    private static func normalizeParsedParameterValue(_ val: String, key: String, action: ActionDefinition) -> String {
        if key == "SendClick" {
            switch val.trimmingCharacters(in: .whitespaces).lowercased() {
            case "true", "yes", "left", "click": return "Left click"
            case "false", "no", "none": return "Move only"
            case "double": return "Double click"
            default: break
            }
        }
        if key == "Tolerance", let num = Double(val.trimmingCharacters(in: .whitespaces)), num > 1.0 {
            let normalized = OCRAndVisionService.normalizeMatchThreshold(num)
            return String(format: "%.2f", normalized)
        }
        return val
    }

    private static func findMatchingCloseParen(in str: String) -> String.Index? {
        var depth = 0
        var inSingle = false
        var inDouble = false
        var escaped = false
        for idx in str.indices {
            let ch = str[idx]
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && (inSingle || inDouble) {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if !inSingle && !inDouble {
                if ch == "(" { depth += 1 }
                else if ch == ")" {
                    depth -= 1
                    if depth == 0 { return idx }
                }
            }
        }
        return nil
    }

    private static func findTopLevelKeyword(_ keyword: String, in str: String) -> Range<String.Index>? {
        let chars = Array(str)
        let keyChars = Array(keyword.uppercased())
        let n = chars.count
        let m = keyChars.count
        guard m > 0, n >= m else { return nil }

        var inSingle = false
        var inDouble = false
        var inPercent = false
        var parenDepth = 0
        var i = 0

        while i <= n - m {
            let ch = chars[i]
            if (inSingle || inDouble) && ch == "\\" && i + 1 < n {
                i += 2
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                i += 1
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                i += 1
                continue
            }
            if !inSingle && !inDouble {
                if ch == "%" {
                    let isModuloOp = inPercent
                        && i > 0 && chars[i - 1].isWhitespace
                        && i + 1 < n && chars[i + 1].isWhitespace
                    if !isModuloOp {
                        inPercent.toggle()
                    }
                    i += 1
                    continue
                }
                if !inPercent {
                    if ch == "(" { parenDepth += 1 }
                    else if ch == ")" { parenDepth = max(0, parenDepth - 1) }

                    if parenDepth == 0 {
                        var match = true
                        for j in 0..<m {
                            if String(chars[i + j]).uppercased() != String(keyChars[j]) {
                                match = false
                                break
                            }
                        }
                        if match {
                            let start = str.index(str.startIndex, offsetBy: i)
                            let end = str.index(start, offsetBy: m)
                            return start..<end
                        }
                    }
                }
            }
            i += 1
        }
        return nil
    }

    private static func stripOuterParens(_ s: String) -> String {
        var current = s.trimmingCharacters(in: .whitespaces)
        while current.hasPrefix("("),
              let closeIdx = findMatchingCloseParen(in: current),
              closeIdx == current.index(before: current.endIndex) {
            current = String(current.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return current
    }

    private static func normalizeSmartQuotes(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2018}", with: "'")
         .replacingOccurrences(of: "\u{2019}", with: "'")
         .replacingOccurrences(of: "\u{201C}", with: "\"")
         .replacingOccurrences(of: "\u{201D}", with: "\"")
    }

    private static func unquote(_ s: String) -> String {
        let cleaned = normalizeSmartQuotes(s).trimmingCharacters(in: .whitespaces)
        if cleaned.hasPrefix("'") && cleaned.hasSuffix("'") && cleaned.count >= 2 {
            let inner = String(cleaned.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            return unescapeString(inner)
        }
        if cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count >= 2 {
            let inner = String(cleaned.dropFirst().dropLast())
            return unescapeString(inner)
        }
        return cleaned
    }

    private static func robinOp(_ op: String) -> String {
        switch op {
        case "Equal to (=)": return "="
        case "Not equal to (<>)": return "<>"
        case "Greater than (>)": return ">"
        case "Greater than or equal to (>=)": return ">="
        case "Less than (<)": return "<"
        case "Less than or equal to (<=)": return "<="
        default: return op
        }
    }

    private static func canonicalOp(_ sym: String) -> String {
        switch sym.trimmingCharacters(in: .whitespaces).lowercased() {
        case "=", "==": return "Equal to (=)"
        case "<>", "!=": return "Not equal to (<>)"
        case ">": return "Greater than (>)"
        case ">=": return "Greater than or equal to (>=)"
        case "<": return "Less than (<)"
        case "<=": return "Less than or equal to (<=)"
        case "contains": return "Contains"
        case "does not contain": return "Does not contain"
        case "starts with": return "Starts with"
        case "does not start with": return "Does not start with"
        case "ends with": return "Ends with"
        case "does not end with": return "Does not end with"
        case "is empty": return "Is empty"
        case "is not empty": return "Is not empty"
        case "regex match": return "Regex match"
        default: return sym
        }
    }

    private static func splitCondition(_ expr: String) -> (String, String, String) {
        let stripped = stripOuterParens(expr)
        let upper = stripped.uppercased()
        if upper.hasSuffix(" IS NOT EMPTY") {
            let lhs = unquote(String(stripped.dropLast(" IS NOT EMPTY".count)).trimmingCharacters(in: .whitespaces))
            return (lhs, "Is not empty", "")
        }
        if upper.hasSuffix(" IS EMPTY") {
            let lhs = unquote(String(stripped.dropLast(" IS EMPTY".count)).trimmingCharacters(in: .whitespaces))
            return (lhs, "Is empty", "")
        }

        let ops = [
            " Does not contain ",
            " Does not start with ",
            " Does not end with ",
            " Starts with ",
            " Ends with ",
            " Regex match ",
            " Contains ",
            "<>", "!=", ">=", "<=", "==", "=", ">", "<"
        ]
        for op in ops {
            if let r = findTopLevelKeyword(op, in: stripped) {
                let lhs = unquote(String(stripped[..<r.lowerBound]).trimmingCharacters(in: .whitespaces))
                let rhs = unquote(String(stripped[r.upperBound...]).trimmingCharacters(in: .whitespaces))
                return (lhs, canonicalOp(op.trimmingCharacters(in: .whitespaces)), rhs)
            }
        }
        return (unquote(stripped), "Is not empty", "")
    }

    private static func splitCaseCondition(_ expr: String) -> (String, String) {
        let trimmed = expr.trimmingCharacters(in: .whitespaces)
        let upper = trimmed.uppercased()
        if upper == "IS EMPTY" { return ("Is empty", "") }
        if upper == "IS NOT EMPTY" { return ("Is not empty", "") }

        let wordOps = [
            "DOES NOT CONTAIN ",
            "DOES NOT START WITH ",
            "DOES NOT END WITH ",
            "STARTS WITH ",
            "ENDS WITH ",
            "REGEX MATCH ",
            "CONTAINS "
        ]
        for op in wordOps where upper.hasPrefix(op) {
            let rhs = unquote(String(trimmed.dropFirst(op.count)).trimmingCharacters(in: .whitespaces))
            return (canonicalOp(op.trimmingCharacters(in: .whitespaces)), rhs)
        }

        let symOps = ["<>", "!=", ">=", "<=", "==", "=", ">", "<"]
        for op in symOps where trimmed.hasPrefix(op) {
            let rhs = unquote(String(trimmed.dropFirst(op.count)).trimmingCharacters(in: .whitespaces))
            return (canonicalOp(op), rhs)
        }
        return ("Equal to (=)", unquote(trimmed))
    }
}

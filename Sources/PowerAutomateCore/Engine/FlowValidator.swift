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

public enum BlockKind: String, Sendable, Equatable {
    case ifBlock = "If"
    case switchBlock = "Switch"
    case loopBlock = "Loop"
    case onBlockError = "On block error"
    case region = "Region"

    public static func startKind(for actionId: String) -> BlockKind? {
        if actionId == "conditionals.switch" { return .switchBlock }
        if actionId.hasPrefix("conditionals.if") { return .ifBlock }
        if actionId == "loops.loop" || actionId == "loops.loop_condition" || actionId == "loops.for_each" {
            return .loopBlock
        }
        if actionId == "flow.on_block_error" { return .onBlockError }
        if actionId == "flow.region" { return .region }
        return nil
    }

    public static func midParentKind(for actionId: String) -> BlockKind? {
        switch actionId {
        case "conditionals.else_if", "conditionals.else":
            return .ifBlock
        case "conditionals.case", "conditionals.default_case":
            return .switchBlock
        default:
            return nil
        }
    }

    public static func endKind(for actionId: String) -> BlockKind? {
        switch actionId {
        case "conditionals.end":
            return .ifBlock
        case "conditionals.end_switch":
            return .switchBlock
        case "loops.end":
            return .loopBlock
        case "flow.end_block_error":
            return .onBlockError
        case "flow.end_region":
            return .region
        default:
            return nil
        }
    }
}

public struct BlockStructureError: Equatable, Sendable {
    public var stepIndex: Int
    public var message: String

    public init(stepIndex: Int, message: String) {
        self.stepIndex = stepIndex
        self.message = message
    }
}

public struct BlockStructureInfo: Sendable {
    public var indentLevels: [Int]
    public var blockEndForStart: [Int: Int]
    public var blockStartForEnd: [Int: Int]
    public var nextBranchForConditional: [Int: Int]
    public var labels: [String: Int]
    public var duplicateLabels: [(name: String, stepIndex: Int)]
    public var unclosedStarts: Set<Int>
    public var structuralErrors: [BlockStructureError]
    public var blockKinds: [Int: BlockKind]
    public var loopDepthAtStep: [Int]

    private struct StackEntry {
        var startIdx: Int
        var kind: BlockKind
        var actionId: String
        var branchIndices: [Int]
        var hasTerminalBranch: Bool
    }

    public static func analyze(steps: [FlowStep]) -> BlockStructureInfo {
        let catalog = ActionCatalog.shared
        var indentLevels = Array(repeating: 0, count: steps.count)
        var loopDepthAtStep = Array(repeating: 0, count: steps.count)
        var blockEndForStart: [Int: Int] = [:]
        var blockStartForEnd: [Int: Int] = [:]
        var nextBranchForConditional: [Int: Int] = [:]
        var labels: [String: Int] = [:]
        var duplicateLabels: [(name: String, stepIndex: Int)] = []
        var unclosedStarts: Set<Int> = []
        var structuralErrors: [BlockStructureError] = []
        var blockKinds: [Int: BlockKind] = [:]
        var stack: [StackEntry] = []

        for (idx, step) in steps.enumerated() {
            let def = catalog.action(id: step.actionId)
            let role = def?.blockRole ?? .none
            loopDepthAtStep[idx] = stack.reduce(0) { $0 + ($1.kind == .loopBlock ? 1 : 0) }

            if step.actionId == "flow.label", step.isEnabled,
               let name = step.parameters["Name"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !name.isEmpty {
                let lower = name.lowercased()
                if labels[lower] != nil {
                    duplicateLabels.append((name: name, stepIndex: idx))
                } else {
                    labels[lower] = idx
                }
            }

            switch role {
            case .blockStart:
                let kind = BlockKind.startKind(for: step.actionId) ?? .ifBlock
                indentLevels[idx] = stack.count
                blockKinds[idx] = kind
                stack.append(StackEntry(
                    startIdx: idx,
                    kind: kind,
                    actionId: step.actionId,
                    branchIndices: [idx],
                    hasTerminalBranch: false
                ))

            case .blockMid:
                let expectedParent = BlockKind.midParentKind(for: step.actionId)
                if let expectedParent, !stack.isEmpty, stack[stack.count - 1].kind == expectedParent {
                    indentLevels[idx] = max(0, stack.count - 1)
                    if stack[stack.count - 1].hasTerminalBranch {
                        let name = def?.name ?? step.actionId
                        let terminal = expectedParent == .ifBlock ? "Else" : "Default case"
                        structuralErrors.append(BlockStructureError(
                            stepIndex: idx,
                            message: "'\(name)' cannot appear after '\(terminal)'."
                        ))
                    }
                    if step.actionId == "conditionals.else" || step.actionId == "conditionals.default_case" {
                        stack[stack.count - 1].hasTerminalBranch = true
                    }
                    if let prevBranch = stack[stack.count - 1].branchIndices.last {
                        nextBranchForConditional[prevBranch] = idx
                    }
                    stack[stack.count - 1].branchIndices.append(idx)
                } else {
                    indentLevels[idx] = stack.count
                    let name = def?.name ?? step.actionId
                    let parentName = expectedParent?.rawValue ?? "conditional"
                    structuralErrors.append(BlockStructureError(
                        stepIndex: idx,
                        message: "'\(name)' is outside a matching '\(parentName)' block."
                    ))
                }

            case .blockEnd:
                let expectedKind = BlockKind.endKind(for: step.actionId)
                if let expectedKind, let matchIdx = stack.lastIndex(where: { $0.kind == expectedKind }) {
                    while stack.count - 1 > matchIdx {
                        let unclosed = stack.removeLast()
                        unclosedStarts.insert(unclosed.startIdx)
                        structuralErrors.append(BlockStructureError(
                            stepIndex: unclosed.startIdx,
                            message: "Unclosed '\(unclosed.kind.rawValue)' block starting at line \(unclosed.startIdx + 1) before line \(idx + 1)."
                        ))
                    }
                    let top = stack.removeLast()
                    indentLevels[idx] = stack.count
                    blockEndForStart[top.startIdx] = idx
                    blockStartForEnd[idx] = top.startIdx
                    if let prevBranch = top.branchIndices.last {
                        nextBranchForConditional[prevBranch] = idx
                    }
                    for b in top.branchIndices {
                        blockEndForStart[b] = idx
                    }
                } else {
                    indentLevels[idx] = stack.count
                    let name = def?.name ?? step.actionId
                    let expectedName = expectedKind?.rawValue ?? "block"
                    structuralErrors.append(BlockStructureError(
                        stepIndex: idx,
                        message: "'\(name)' at line \(idx + 1) has no matching '\(expectedName)' start."
                    ))
                }

            case .none:
                indentLevels[idx] = stack.count
            }
        }

        for remaining in stack {
            unclosedStarts.insert(remaining.startIdx)
            structuralErrors.append(BlockStructureError(
                stepIndex: remaining.startIdx,
                message: "Unclosed '\(remaining.kind.rawValue)' block starting at line \(remaining.startIdx + 1)."
            ))
        }

        return BlockStructureInfo(
            indentLevels: indentLevels,
            blockEndForStart: blockEndForStart,
            blockStartForEnd: blockStartForEnd,
            nextBranchForConditional: nextBranchForConditional,
            labels: labels,
            duplicateLabels: duplicateLabels,
            unclosedStarts: unclosedStarts,
            structuralErrors: structuralErrors,
            blockKinds: blockKinds,
            loopDepthAtStep: loopDepthAtStep
        )
    }
}

public struct FlowValidationIssue: Identifiable, Equatable, Sendable {
    public enum Severity: String, Sendable, Equatable {
        case error
        case warning
    }

    public let id: String
    public let severity: Severity
    public let subflowName: String
    public let stepIndex: Int?
    public let stepId: UUID?
    public let message: String

    public var lineNumber: Int? {
        stepIndex.map { $0 + 1 }
    }

    public init(
        severity: Severity,
        subflowName: String,
        stepIndex: Int? = nil,
        stepId: UUID? = nil,
        message: String
    ) {
        self.severity = severity
        self.subflowName = subflowName
        self.stepIndex = stepIndex
        self.stepId = stepId
        self.message = message
        self.id = "\(severity.rawValue)|\(subflowName)|\(stepIndex ?? -1)|\(message)"
    }
}

public enum FlowValidator {
    public static func validate(flow: FlowDocument) -> [FlowValidationIssue] {
        var issues: [FlowValidationIssue] = []
        let catalog = ActionCatalog.shared
        let subflowNamesLower = Set(flow.subflows.map { $0.name.lowercased() })

        for subflow in flow.subflows {
            let steps = subflow.steps
            let structure = BlockStructureInfo.analyze(steps: steps)

            for err in structure.structuralErrors {
                let stepId = err.stepIndex < steps.count ? steps[err.stepIndex].id : nil
                issues.append(FlowValidationIssue(
                    severity: .error,
                    subflowName: subflow.name,
                    stepIndex: err.stepIndex,
                    stepId: stepId,
                    message: err.message
                ))
            }

            for dup in structure.duplicateLabels {
                let stepId = dup.stepIndex < steps.count ? steps[dup.stepIndex].id : nil
                issues.append(FlowValidationIssue(
                    severity: .error,
                    subflowName: subflow.name,
                    stepIndex: dup.stepIndex,
                    stepId: stepId,
                    message: "Duplicate label '\(dup.name)' in subflow '\(subflow.name)'."
                ))
            }

            for (idx, step) in steps.enumerated() {
                if !step.isEnabled {
                    if let startIdx = structure.blockStartForEnd[idx],
                       startIdx < steps.count,
                       steps[startIdx].isEnabled,
                       structure.blockKinds[startIdx] != .region {
                        issues.append(FlowValidationIssue(
                            severity: .warning,
                            subflowName: subflow.name,
                            stepIndex: idx,
                            stepId: step.id,
                            message: "Block end at line \(idx + 1) is disabled while its matching start at line \(startIdx + 1) is enabled."
                        ))
                    }
                    continue
                }

                guard let def = catalog.action(id: step.actionId) else {
                    issues.append(FlowValidationIssue(
                        severity: .error,
                        subflowName: subflow.name,
                        stepIndex: idx,
                        stepId: step.id,
                        message: "Unknown action '\(step.actionId)'."
                    ))
                    continue
                }

                func effectiveParam(_ key: String) -> String {
                    if let v = step.parameters[key] { return v }
                    return def.parameters.first(where: { $0.key == key })?.defaultValue ?? ""
                }

                func isVisible(_ spec: ActionParameterSpec) -> Bool {
                    guard let cond = spec.visibleWhen else { return true }
                    return cond.allowedValues.contains(effectiveParam(cond.parameterKey))
                }

                func isStaticReference(_ value: String) -> Bool {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !trimmed.isEmpty && !trimmed.contains("%")
                }

                if (step.actionId == "loops.next" || step.actionId == "loops.exit"),
                   structure.loopDepthAtStep[idx] == 0 {
                    issues.append(FlowValidationIssue(
                        severity: .error,
                        subflowName: subflow.name,
                        stepIndex: idx,
                        stepId: step.id,
                        message: "'\(def.name)' must be inside a Loop block."
                    ))
                }

                if step.actionId == "flow.goto" {
                    let lbl = effectiveParam("LabelName").trimmingCharacters(in: .whitespacesAndNewlines)
                    if isStaticReference(lbl), structure.labels[lbl.lowercased()] == nil {
                        issues.append(FlowValidationIssue(
                            severity: .error,
                            subflowName: subflow.name,
                            stepIndex: idx,
                            stepId: step.id,
                            message: "Target label '\(lbl)' does not exist in subflow '\(subflow.name)'."
                        ))
                    }
                }

                if step.actionId == "flow.run_subflow" {
                    let target = effectiveParam("SubflowName").trimmingCharacters(in: .whitespacesAndNewlines)
                    if isStaticReference(target), !subflowNamesLower.contains(target.lowercased()) {
                        issues.append(FlowValidationIssue(
                            severity: .error,
                            subflowName: subflow.name,
                            stepIndex: idx,
                            stepId: step.id,
                            message: "Subflow '\(target)' does not exist."
                        ))
                    }
                }

                if step.actionId == "flow.on_block_error" {
                    let runSub = effectiveParam("RunSubflow").trimmingCharacters(in: .whitespacesAndNewlines)
                    if isStaticReference(runSub), !subflowNamesLower.contains(runSub.lowercased()) {
                        issues.append(FlowValidationIssue(
                            severity: .error,
                            subflowName: subflow.name,
                            stepIndex: idx,
                            stepId: step.id,
                            message: "On block error subflow '\(runSub)' does not exist."
                        ))
                    }
                    if effectiveParam("Behavior") == "Go to label" {
                        let lbl = effectiveParam("GoToLabel").trimmingCharacters(in: .whitespacesAndNewlines)
                        if lbl.isEmpty {
                            issues.append(FlowValidationIssue(
                                severity: .error,
                                subflowName: subflow.name,
                                stepIndex: idx,
                                stepId: step.id,
                                message: "On block error 'Go to label' requires a label name."
                            ))
                        } else if isStaticReference(lbl), structure.labels[lbl.lowercased()] == nil {
                            issues.append(FlowValidationIssue(
                                severity: .error,
                                subflowName: subflow.name,
                                stepIndex: idx,
                                stepId: step.id,
                                message: "On block error target label '\(lbl)' does not exist in subflow '\(subflow.name)'."
                            ))
                        }
                    }
                }

                if def.supportsOnError {
                    validateOnError(
                        step.onError,
                        subflowName: subflow.name,
                        stepIndex: idx,
                        stepId: step.id,
                        labels: structure.labels,
                        subflowNamesLower: subflowNamesLower,
                        issues: &issues
                    )
                }

                for spec in def.parameters where isVisible(spec) {
                    let raw = effectiveParam(spec.key).trimmingCharacters(in: .whitespacesAndNewlines)
                    if spec.isRequired && raw.isEmpty {
                        if step.actionId == "variables.set" && spec.key == "Value" {
                            continue
                        }
                        issues.append(FlowValidationIssue(
                            severity: .error,
                            subflowName: subflow.name,
                            stepIndex: idx,
                            stepId: step.id,
                            message: "'\(def.name)' is missing required parameter '\(spec.label)'."
                        ))
                        continue
                    }

                    if !raw.isEmpty && !raw.contains("%") {
                        switch spec.kind {
                        case .uiElement:
                            if !hasUIElement(raw, in: flow) {
                                issues.append(FlowValidationIssue(
                                    severity: .error,
                                    subflowName: subflow.name,
                                    stepIndex: idx,
                                    stepId: step.id,
                                    message: "UI element '\(raw)' is not in this flow's UI elements repository."
                                ))
                            }
                        case .imageAsset:
                            if !hasImageAsset(raw, in: flow) {
                                issues.append(FlowValidationIssue(
                                    severity: .error,
                                    subflowName: subflow.name,
                                    stepIndex: idx,
                                    stepId: step.id,
                                    message: "Image '\(raw)' is not in this flow's Images repository."
                                ))
                            }
                        default:
                            break
                        }
                    }
                }
            }
        }

        return issues
    }

    private static func validateOnError(
        _ config: OnErrorConfig,
        subflowName: String,
        stepIndex: Int,
        stepId: UUID,
        labels: [String: Int],
        subflowNamesLower: Set<String>,
        issues: inout [FlowValidationIssue]
    ) {
        let runSub = config.runSubflowName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !runSub.isEmpty && !runSub.contains("%") && !subflowNamesLower.contains(runSub.lowercased()) {
            issues.append(FlowValidationIssue(
                severity: .error,
                subflowName: subflowName,
                stepIndex: stepIndex,
                stepId: stepId,
                message: "On-error subflow '\(runSub)' does not exist."
            ))
        }
        if config.policy == .continueFlow && config.continueMode == .goToLabel {
            let lbl = config.goToLabelName.trimmingCharacters(in: .whitespacesAndNewlines)
            if lbl.isEmpty {
                issues.append(FlowValidationIssue(
                    severity: .error,
                    subflowName: subflowName,
                    stepIndex: stepIndex,
                    stepId: stepId,
                    message: "On-error 'Go to label' is missing a label name."
                ))
            } else if !lbl.contains("%") && labels[lbl.lowercased()] == nil {
                issues.append(FlowValidationIssue(
                    severity: .error,
                    subflowName: subflowName,
                    stepIndex: stepIndex,
                    stepId: stepId,
                    message: "On-error target label '\(lbl)' does not exist in subflow '\(subflowName)'."
                ))
            }
        }
        for rule in config.errorRules {
            let rSub = rule.runSubflowName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rSub.isEmpty && !rSub.contains("%") && !subflowNamesLower.contains(rSub.lowercased()) {
                issues.append(FlowValidationIssue(
                    severity: .error,
                    subflowName: subflowName,
                    stepIndex: stepIndex,
                    stepId: stepId,
                    message: "On-error rule '\(rule.matchPattern)' references missing subflow '\(rSub)'."
                ))
            }
            if rule.policy == .continueFlow && rule.continueMode == .goToLabel {
                let lbl = rule.goToLabelName.trimmingCharacters(in: .whitespacesAndNewlines)
                if lbl.isEmpty || (!lbl.contains("%") && labels[lbl.lowercased()] == nil) {
                    issues.append(FlowValidationIssue(
                        severity: .error,
                        subflowName: subflowName,
                        stepIndex: stepIndex,
                        stepId: stepId,
                        message: "On-error rule '\(rule.matchPattern)' references missing label '\(lbl)'."
                    ))
                }
            }
        }
    }

    private static func hasUIElement(_ ref: String, in flow: FlowDocument) -> Bool {
        if let uuid = UUID(uuidString: ref), flow.uiElements.contains(where: { $0.id == uuid }) {
            return true
        }
        if flow.uiElements.contains(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) {
            return true
        }
        let norm = ref.lowercased().filter { $0.isLetter || $0.isNumber }
        return !norm.isEmpty && flow.uiElements.contains(where: { $0.name.lowercased().filter { $0.isLetter || $0.isNumber } == norm })
    }

    private static func hasImageAsset(_ ref: String, in flow: FlowDocument) -> Bool {
        if let uuid = UUID(uuidString: ref), flow.images.contains(where: { $0.id == uuid }) {
            return true
        }
        if flow.images.contains(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) {
            return true
        }
        let norm = ref.lowercased().filter { $0.isLetter || $0.isNumber }
        return !norm.isEmpty && flow.images.contains(where: { $0.name.lowercased().filter { $0.isLetter || $0.isNumber } == norm })
    }
}

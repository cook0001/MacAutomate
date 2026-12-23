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

public enum DebugResumeCommand: Sendable {
    case continueRunning
    case stepOver
    case stepInto
    case stepOut
    case stop
}

public struct ActiveRunEntry: Identifiable, Sendable {
    public let id: UUID
    public let flowId: UUID
    public let flowName: String
    public let startedAt: Date
}

@MainActor
public final class ActiveRunRegistry: ObservableObject {
    public static let shared = ActiveRunRegistry()
    @Published public private(set) var activeRuns: [ActiveRunEntry] = []
    private var engines: [UUID: FlowExecutionEngine] = [:]

    private init() {}

    public func register(runId: UUID, flow: FlowDocument, engine: FlowExecutionEngine) {
        engines[runId] = engine
        if !activeRuns.contains(where: { $0.id == runId }) {
            activeRuns.append(ActiveRunEntry(id: runId, flowId: flow.id, flowName: flow.name, startedAt: Date()))
        }
    }

    public func unregister(runId: UUID) {
        engines.removeValue(forKey: runId)
        activeRuns.removeAll { $0.id == runId }
    }

    public func isRunning(flowId: UUID) -> Bool {
        activeRuns.contains { $0.flowId == flowId }
    }

    public func stop(runId: UUID) {
        let engine = engines[runId]
        unregister(runId: runId)
        engine?.stop()
    }

    public func stop(flowId: UUID) {
        let matchingIds = activeRuns.filter { $0.flowId == flowId }.map(\.id)
        for id in matchingIds {
            stop(runId: id)
        }
    }

    public func stopAll() {
        var seen = Set<UUID>()
        let allIds = (Array(engines.keys) + activeRuns.map(\.id)).filter { seen.insert($0).inserted }
        for id in allIds {
            stop(runId: id)
        }
    }
}

@MainActor
public final class FlowExecutionEngine: ObservableObject {
    @Published public private(set) var status: RunStatus = .idle
    @Published public private(set) var currentSubflowName: String = "Main"
    @Published public private(set) var currentStepIndex: Int? = nil
    @Published public private(set) var callStack: [String] = []
    @Published public private(set) var liveVariables: [(key: String, value: PADValue)] = []
    @Published public private(set) var logs: [ExecutionLogEntry] = []
    @Published public private(set) var lastRunError: PADErrorInfo? = nil

    private static let maxCallDepth = 64

    private struct ActiveFlowMeta {
        let flow: FlowDocument
        let startedAt: Date
        let triggerSource: String
    }

    private enum DebugStepMode: Equatable {
        case none
        case stepInto
        case stepOver(targetDepth: Int)
        case stepOut(targetDepth: Int)
    }

    private var runTask: Task<FlowRunRecord, Never>?
    private var activeRunId: UUID?
    private var activeFlowMeta: ActiveFlowMeta?
    private var pendingCompletion: ((FlowRunRecord) -> Void)?
    private var pauseContinuation: CheckedContinuation<DebugResumeCommand, Never>?
    private var debugStepMode: DebugStepMode = .none
    private var pauseRequested = false
    private var pendingNextStepIndex: Int? = nil
    private var currentStepsExecuted = 0
    private var lastLiveVariableRefreshTime: CFAbsoluteTime = 0
    private weak var activeContext: ExecutionContext?

    public init() {}

    public func start(
        flow: FlowDocument,
        startSubflow: String = "Main",
        startStepIndex: Int = 0,
        stepInitially: Bool = false,
        initialVariables: [String: PADValue] = [:],
        dialogPresenter: FlowDialogPresenter? = nil,
        childFlowLoader: ((String) -> FlowDocument?)? = nil,
        triggerSource: String = "Manual",
        onComplete: ((FlowRunRecord) -> Void)? = nil
    ) {
        stop(flushPendingCompletion: true)
        status = .running
        logs = []
        lastRunError = nil
        callStack = []
        currentStepsExecuted = 0
        lastLiveVariableRefreshTime = 0
        pendingNextStepIndex = nil
        debugStepMode = stepInitially ? .stepInto : .none
        pauseRequested = false
        currentSubflowName = startSubflow
        currentStepIndex = startStepIndex

        let runId = UUID()
        activeRunId = runId
        activeFlowMeta = ActiveFlowMeta(flow: flow, startedAt: Date(), triggerSource: triggerSource)
        pendingCompletion = onComplete
        ActiveRunRegistry.shared.register(runId: runId, flow: flow, engine: self)

        let ctx = makeExecutionContext(
            flow: flow,
            initialVariables: initialVariables,
            dialogPresenter: dialogPresenter,
            childFlowLoader: childFlowLoader
        )
        self.activeContext = ctx

        runTask = Task { [weak self] in
            guard let self else {
                ActiveRunRegistry.shared.unregister(runId: runId)
                return FlowRunRecord(flowId: flow.id, flowName: flow.name, status: .stopped)
            }
            let record = await self.executeRun(
                runId: runId,
                flow: flow,
                ctx: ctx,
                startSubflow: startSubflow,
                startStepIndex: startStepIndex,
                triggerSource: triggerSource
            )
            await ctx.cleanupResources()
            self.finishRunIfActive(runId: runId, record: record)
            return record
        }
    }

    private func makeExecutionContext(
        flow: FlowDocument,
        initialVariables: [String: PADValue],
        dialogPresenter: FlowDialogPresenter?,
        childFlowLoader: ((String) -> FlowDocument?)?
    ) -> ExecutionContext {
        ExecutionContext(
            flow: flow,
            initialVariables: initialVariables,
            dialogPresenter: dialogPresenter,
            childFlowLoader: childFlowLoader
        ) { [weak self] sev, msg in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.appendLog(sev, msg)
                }
            } else {
                Task { @MainActor in
                    self?.appendLog(sev, msg)
                }
            }
        }
    }

    private func finishRunIfActive(runId: UUID, record: FlowRunRecord) {
        ActiveRunRegistry.shared.unregister(runId: runId)
        guard activeRunId == runId else { return }
        activeRunId = nil
        activeFlowMeta = nil
        runTask = nil
        currentStepIndex = nil
        pendingNextStepIndex = nil
        refreshLiveVariables(force: true)
        let cb = pendingCompletion
        pendingCompletion = nil
        cb?(record)
    }

    public func runAndWait(
        flow: FlowDocument,
        startSubflow: String = "Main",
        startStepIndex: Int = 0,
        initialVariables: [String: PADValue] = [:],
        dialogPresenter: FlowDialogPresenter? = nil,
        childFlowLoader: ((String) -> FlowDocument?)? = nil,
        triggerSource: String = "CLI"
    ) async -> FlowRunRecord {
        stop(flushPendingCompletion: true)
        status = .running
        logs = []
        lastRunError = nil
        callStack = []
        currentStepsExecuted = 0
        lastLiveVariableRefreshTime = 0
        pendingNextStepIndex = nil
        debugStepMode = .none
        pauseRequested = false
        currentSubflowName = startSubflow
        currentStepIndex = startStepIndex

        let runId = UUID()
        activeRunId = runId
        activeFlowMeta = ActiveFlowMeta(flow: flow, startedAt: Date(), triggerSource: triggerSource)
        ActiveRunRegistry.shared.register(runId: runId, flow: flow, engine: self)

        let ctx = makeExecutionContext(
            flow: flow,
            initialVariables: initialVariables,
            dialogPresenter: dialogPresenter,
            childFlowLoader: childFlowLoader
        )
        self.activeContext = ctx

        let task = Task { [weak self] () -> FlowRunRecord in
            guard let self else {
                ActiveRunRegistry.shared.unregister(runId: runId)
                return FlowRunRecord(flowId: flow.id, flowName: flow.name, status: .stopped)
            }
            let record = await self.executeRun(
                runId: runId,
                flow: flow,
                ctx: ctx,
                startSubflow: startSubflow,
                startStepIndex: startStepIndex,
                triggerSource: triggerSource
            )
            await ctx.cleanupResources()
            self.finishRunIfActive(runId: runId, record: record)
            return record
        }
        self.runTask = task
        return await task.value
    }

    public func pause() {
        guard status == .running else { return }
        pauseRequested = true
    }

    public func resume() {
        pauseRequested = false
        debugStepMode = .none
        if status == .paused {
            status = .running
            pauseContinuation?.resume(returning: .continueRunning)
            pauseContinuation = nil
        }
    }

    public func stepOver() {
        pauseRequested = false
        let depth = max(1, callStack.count)
        debugStepMode = .stepOver(targetDepth: depth)
        if status == .paused {
            status = .running
            pauseContinuation?.resume(returning: .stepOver)
            pauseContinuation = nil
        }
    }

    public func stepInto() {
        pauseRequested = false
        debugStepMode = .stepInto
        if status == .paused {
            status = .running
            pauseContinuation?.resume(returning: .stepInto)
            pauseContinuation = nil
        }
    }

    public func stepOut() {
        pauseRequested = false
        let depth = max(0, callStack.count - 1)
        debugStepMode = depth == 0 ? .none : .stepOut(targetDepth: depth)
        if status == .paused {
            status = .running
            pauseContinuation?.resume(returning: .stepOut)
            pauseContinuation = nil
        }
    }

    public func setNextStep(index: Int) {
        guard status == .paused else { return }
        pendingNextStepIndex = max(0, index)
        currentStepIndex = max(0, index)
    }

    public func stop() {
        stop(flushPendingCompletion: false)
    }

    private func stop(flushPendingCompletion: Bool) {
        let stoppedRunId = activeRunId
        let meta = activeFlowMeta
        let ctx = activeContext
        let hadRunningTask = runTask != nil

        runTask?.cancel()
        pauseRequested = false
        debugStepMode = .none
        pendingNextStepIndex = nil
        currentStepIndex = nil
        pauseContinuation?.resume(returning: .stop)
        pauseContinuation = nil

        if let id = stoppedRunId {
            ActiveRunRegistry.shared.unregister(runId: id)
        }
        ctx?.dialogPresenter?.cancelActiveDialog()

        let wasActive = status == .running || status == .paused
        if wasActive {
            status = .stopped
            appendLog(.warning, "Flow execution stopped")
        }

        if flushPendingCompletion || !hadRunningTask {
            activeRunId = nil
            activeFlowMeta = nil
            runTask = nil
            let completion = pendingCompletion
            pendingCompletion = nil
            if wasActive, let meta, let completion {
                let record = finishRecord(
                    flow: meta.flow,
                    ctx: ctx ?? ExecutionContext(flow: meta.flow),
                    startedAt: meta.startedAt,
                    status: .stopped,
                    triggerSource: meta.triggerSource,
                    stepsExecuted: currentStepsExecuted,
                    error: "Flow stopped"
                )
                completion(record)
            }
        }
    }

    public func updateLiveVariable(name: String, value: PADValue) {
        activeContext?.scope.set(name, value: value)
        refreshLiveVariables(force: true)
    }

    private struct LoopRuntime {
        enum Kind {
            case count(varName: String, current: Double, end: Double, step: Double)
            case whileCondition
            case forEach(varName: String, items: [PADValue], nextIndex: Int)
        }
        var headerIndex: Int
        var endIndex: Int
        var kind: Kind
    }

    private struct ErrorBlockRuntime {
        var name: String
        var startIndex: Int
        var endIndex: Int
        var retriesRemaining: Int
        var retryIntervalSec: Double
        var behavior: String
        var runSubflow: String
        var setVariableName: String
        var setVariableValue: String
        var goToLabel: String
    }

    private func executeRun(
        runId: UUID,
        flow: FlowDocument,
        ctx: ExecutionContext,
        startSubflow: String,
        startStepIndex: Int,
        triggerSource: String
    ) async -> FlowRunRecord {
        let startTime = Date()
        var stepsExecuted = 0
        appendLog(.info, "Started flow '\(flow.name)' (\(triggerSource))")
        refreshLiveVariables(force: true)

        do {
            try await executeSubflow(
                name: startSubflow,
                startIndex: startStepIndex,
                flow: flow,
                ctx: ctx,
                stepsExecuted: &stepsExecuted
            )
            if activeRunId == runId && status != .stopped {
                status = .succeeded
                currentStepIndex = nil
                appendLog(.success, "Flow completed successfully (\(stepsExecuted) actions)")
            }
            return finishRecord(
                flow: flow,
                ctx: ctx,
                startedAt: startTime,
                status: status == .stopped ? .stopped : .succeeded,
                triggerSource: triggerSource,
                stepsExecuted: stepsExecuted,
                error: status == .stopped ? "Flow stopped" : nil
            )
        } catch is CancellationError {
            if activeRunId == runId && status != .stopped {
                status = .stopped
                currentStepIndex = nil
                appendLog(.warning, "Flow stopped")
            }
            return finishRecord(flow: flow, ctx: ctx, startedAt: startTime, status: .stopped, triggerSource: triggerSource, stepsExecuted: stepsExecuted, error: "Flow stopped")
        } catch let stopSignal as FlowStopSignal {
            if let errMsg = stopSignal.errorMessage {
                let errInfo = PADErrorInfo(message: errMsg, actionName: "Stop flow", subflowName: currentSubflowName, stepIndex: (currentStepIndex ?? 0) + 1)
                if activeRunId == runId {
                    lastRunError = errInfo
                    status = .failed
                    currentStepIndex = nil
                    appendLog(.error, errMsg, actionName: "Stop flow")
                }
                return finishRecord(flow: flow, ctx: ctx, startedAt: startTime, status: .failed, triggerSource: triggerSource, stepsExecuted: stepsExecuted, error: errMsg)
            }
            if activeRunId == runId {
                status = .succeeded
                currentStepIndex = nil
                appendLog(.success, "Flow stopped cleanly by Stop flow action", actionName: "Stop flow")
            }
            return finishRecord(flow: flow, ctx: ctx, startedAt: startTime, status: .succeeded, triggerSource: triggerSource, stepsExecuted: stepsExecuted, error: nil)
        } catch let flowErr as FlowRuntimeError {
            ctx.lastError = flowErr.info
            if activeRunId == runId {
                lastRunError = flowErr.info
                status = .failed
                currentStepIndex = nil
                appendLog(
                    .error,
                    "Error at \(flowErr.info.subflowName) line \(flowErr.info.stepIndex) [\(flowErr.info.actionName)]: \(flowErr.info.message)",
                    subflow: flowErr.info.subflowName,
                    stepIndex: flowErr.info.stepIndex,
                    actionName: flowErr.info.actionName
                )
            }
            return finishRecord(flow: flow, ctx: ctx, startedAt: startTime, status: .failed, triggerSource: triggerSource, stepsExecuted: stepsExecuted, error: flowErr.info.message)
        } catch {
            let msg = error.localizedDescription
            if activeRunId == runId {
                lastRunError = PADErrorInfo(message: msg, actionName: "", subflowName: currentSubflowName, stepIndex: (currentStepIndex ?? 0) + 1)
                status = .failed
                currentStepIndex = nil
                appendLog(.error, msg)
            }
            return finishRecord(flow: flow, ctx: ctx, startedAt: startTime, status: .failed, triggerSource: triggerSource, stepsExecuted: stepsExecuted, error: msg)
        }
    }

    private struct FlowStopSignal: Error {
        var errorMessage: String?
    }

    private static func isNonExecutableAction(_ actionId: String) -> Bool {
        actionId == "flow.comment" || actionId == "flow.label" || actionId == "flow.region" || actionId == "flow.end_region"
    }

    private func shouldPauseBeforeStep(_ step: FlowStep) -> Bool {
        if Self.isNonExecutableAction(step.actionId) {
            return false
        }
        if step.hasBreakpoint || pauseRequested {
            return true
        }
        switch debugStepMode {
        case .none:
            return false
        case .stepInto:
            return true
        case .stepOver(let targetDepth):
            return callStack.count <= targetDepth
        case .stepOut(let targetDepth):
            return callStack.count <= targetDepth
        }
    }

    private func executeSubflow(
        name: String,
        startIndex: Int,
        flow: FlowDocument,
        ctx: ExecutionContext,
        stepsExecuted: inout Int
    ) async throws {
        guard callStack.count < Self.maxCallDepth else {
            throw FlowRuntimeError(
                "Maximum call depth (\(Self.maxCallDepth)) exceeded when invoking '\(name)'",
                actionName: "Run subflow",
                subflow: currentSubflowName,
                stepIndex: (currentStepIndex ?? 0) + 1
            )
        }
        guard let subflow = flow.subflow(named: name) else {
            throw FlowRuntimeError(
                "Subflow '\(name)' does not exist",
                actionName: "Run subflow",
                subflow: currentSubflowName,
                stepIndex: (currentStepIndex ?? 0) + 1
            )
        }

        let steps = subflow.steps
        let structure = BlockStructureInfo.analyze(steps: steps)
        if let firstErr = structure.structuralErrors.first {
            throw FlowRuntimeError(
                firstErr.message,
                actionName: "Flow structure",
                subflow: subflow.name,
                stepIndex: firstErr.stepIndex + 1
            )
        }

        callStack.append(subflow.name)
        defer { _ = callStack.popLast() }

        var pc = max(0, startIndex)
        var loopStack: [LoopRuntime] = []
        var activeSwitchTargets: [Int: PADValue] = [:]
        var errorBlocks: [ErrorBlockRuntime] = []
        var arrivedViaBranchJump = false

        while pc < steps.count {
            try Task.checkCancellation()
            currentSubflowName = subflow.name
            currentStepIndex = pc

            let step = steps[pc]
            let actionDef = ActionCatalog.shared.action(id: step.actionId)
            let actionName = actionDef?.name ?? step.actionId
            let role = actionDef?.blockRole ?? .none

            if role == .blockMid {
                if !arrivedViaBranchJump {
                    pc = structure.blockEndForStart[pc] ?? (pc + 1)
                    arrivedViaBranchJump = false
                    continue
                }
                if !step.isEnabled {
                    pc = structure.nextBranchForConditional[pc] ?? structure.blockEndForStart[pc] ?? (pc + 1)
                    arrivedViaBranchJump = true
                    continue
                }
            }
            arrivedViaBranchJump = false

            if !step.isEnabled {
                if role == .blockStart, structure.blockKinds[pc] != .region {
                    pc = (structure.blockEndForStart[pc] ?? pc) + 1
                    continue
                }
                if role == .blockEnd {
                    if step.actionId == "loops.end", let top = loopStack.last, top.endIndex == pc {
                        pc = try await advanceLoop(loopStack: &loopStack, ctx: ctx, steps: steps)
                        continue
                    }
                    if step.actionId == "conditionals.end_switch" {
                        activeSwitchTargets.removeValue(forKey: pc)
                    }
                    if step.actionId == "flow.end_block_error", let last = errorBlocks.last, last.endIndex == pc {
                        errorBlocks.removeLast()
                    }
                }
                pc += 1
                continue
            }

            if shouldPauseBeforeStep(step) {
                let cmd = await waitAtDebuggerPause(subflowName: subflow.name, stepIndex: pc)
                if cmd == .stop {
                    throw CancellationError()
                }
                if let overridePC = pendingNextStepIndex {
                    pendingNextStepIndex = nil
                    let clamped = min(overridePC, steps.count)
                    unwindScopes(movingTo: clamped, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                    pc = clamped
                    continue
                }
            }

            do {
                switch step.actionId {
                case "flow.comment", "flow.label", "flow.region", "flow.end_region":
                    pc += 1

                case "flow.end_block_error":
                    if let last = errorBlocks.last, last.endIndex == pc {
                        errorBlocks.removeLast()
                    }
                    pc += 1

                case "flow.on_block_error":
                    let endIdx = structure.blockEndForStart[pc] ?? pc
                    let blockName = try ctx.evalString(step, "Name")
                    let behavior = try ctx.evalString(step, "Behavior")
                    let retries = behavior == "Retry block" ? max(0, try ctx.evalInt(step, "RetryCount")) : 0
                    let retryInterval = behavior == "Retry block"
                        ? max(0, (try? ctx.evalDouble(step, "RetryIntervalSec")) ?? 1.0)
                        : 0
                    let runSub = try ctx.evalString(step, "RunSubflow")
                    let setVarName = (step.parameters["SetVariableName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let setVarVal = step.parameters["SetVariableValue"] ?? ""
                    let goToLabel = (step.parameters["GoToLabel"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    errorBlocks.append(ErrorBlockRuntime(
                        name: blockName.isEmpty ? "ErrorHandler" : blockName,
                        startIndex: pc,
                        endIndex: endIdx,
                        retriesRemaining: retries,
                        retryIntervalSec: retryInterval,
                        behavior: behavior,
                        runSubflow: runSub,
                        setVariableName: setVarName,
                        setVariableValue: setVarVal,
                        goToLabel: goToLabel
                    ))
                    pc += 1

                case "flow.get_last_error":
                    if let err = ctx.lastError {
                        ctx.setOutput(step, key: "LastError", value: .error(err))
                    } else {
                        ctx.setOutput(step, key: "LastError", value: .empty)
                    }
                    pc += 1

                case "flow.goto":
                    let label = try ctx.evalString(step, "LabelName").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard let target = structure.labels[label] else {
                        throw FlowRuntimeError("Label '\(label)' not found in subflow '\(subflow.name)'", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                    }
                    unwindScopes(movingTo: target, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                    pc = target

                case "flow.run_subflow":
                    let targetSub = try ctx.evalString(step, "SubflowName")
                    try await executeSubflow(name: targetSub, startIndex: 0, flow: flow, ctx: ctx, stepsExecuted: &stepsExecuted)
                    pc += 1

                case "flow.exit_subflow":
                    return

                case "flow.wait":
                    let sec = try ctx.evalDouble(step, "Duration")
                    if let ns = Self.safeSleepNanoseconds(seconds: sec), ns > 0 {
                        try await Task.sleep(nanoseconds: ns)
                    }
                    pc += 1

                case "flow.stop":
                    let res = try ctx.evalString(step, "Result")
                    if res == "With error message" {
                        let msg = try ctx.evalString(step, "ErrorMessage")
                        throw FlowStopSignal(errorMessage: msg)
                    }
                    throw FlowStopSignal(errorMessage: nil)

                case "runflow.desktop_flow":
                    let childName = try ctx.evalString(step, "FlowName")
                    let inputJSON = try ctx.evalString(step, "InputJSON")
                    guard let childFlow = ctx.childFlowLoader?(childName) else {
                        throw FlowRuntimeError("Desktop flow '\(childName)' not found", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                    }
                    var initVars: [String: PADValue] = [:]
                    let trimmedJSON = inputJSON.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedJSON.isEmpty {
                        let parsed = try PADValue.fromJSONString(trimmedJSON)
                        guard case .object(let dict) = parsed else {
                            throw FlowRuntimeError("InputJSON must be a JSON object", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                        }
                        initVars = dict
                    }
                    for decl in childFlow.inputVariables {
                        if initVars[decl.name] == nil, !decl.externalName.isEmpty, let extVal = initVars[decl.externalName] {
                            initVars[decl.name] = extVal
                        }
                    }
                    let childCtx = ExecutionContext(
                        flow: childFlow,
                        initialVariables: initVars,
                        dialogPresenter: ctx.dialogPresenter,
                        childFlowLoader: ctx.childFlowLoader,
                        logHandler: ctx.logHandler
                    )
                    let prevContext = self.activeContext
                    self.activeContext = childCtx
                    do {
                        try await executeSubflow(name: "Main", startIndex: 0, flow: childFlow, ctx: childCtx, stepsExecuted: &stepsExecuted)
                    } catch {
                        self.activeContext = prevContext
                        await childCtx.cleanupResources()
                        throw error
                    }
                    self.activeContext = prevContext
                    await childCtx.cleanupResources()
                    var outs: [String: PADValue] = [:]
                    for decl in childFlow.outputVariables {
                        let value = childCtx.scope.get(decl.name) ?? .empty
                        outs[decl.name] = value
                        if !decl.externalName.isEmpty && decl.externalName != decl.name {
                            outs[decl.externalName] = value
                        }
                    }
                    ctx.setOutput(step, key: "FlowOutputs", value: .object(outs))
                    pc += 1

                case "conditionals.if", "conditionals.if_file_exists", "conditionals.if_folder_exists",
                     "conditionals.if_process", "conditionals.if_window", "conditionals.if_image",
                     "conditionals.if_text_on_screen", "conditionals.if_web_page_contains",
                     "conditionals.if_ui_element":
                    let cond = try await evaluateConditionalStep(step, ctx: ctx)
                    if cond {
                        pc += 1
                    } else {
                        pc = structure.nextBranchForConditional[pc] ?? (pc + 1)
                        arrivedViaBranchJump = true
                    }

                case "conditionals.else_if":
                    let endIdx = structure.blockEndForStart[pc] ?? (pc + 1)
                    let cond = try await evaluateConditionalStep(step, ctx: ctx)
                    if cond {
                        pc += 1
                    } else {
                        pc = structure.nextBranchForConditional[pc] ?? endIdx
                        arrivedViaBranchJump = true
                    }

                case "conditionals.else":
                    pc += 1

                case "conditionals.switch":
                    let val = try ctx.evalValue(step, "ValueToCheck")
                    if let endIdx = structure.blockEndForStart[pc] {
                        activeSwitchTargets[endIdx] = val
                        pc = structure.nextBranchForConditional[pc] ?? (pc + 1)
                        arrivedViaBranchJump = true
                    } else {
                        pc += 1
                    }

                case "conditionals.case":
                    let endIdx = structure.blockEndForStart[pc] ?? pc
                    let switchVal = activeSwitchTargets[endIdx] ?? .empty
                    let op = try ctx.evalString(step, "Operator")
                    let rhsVal = try ctx.evalValue(step, "Value")
                    let matched = try ExpressionEvaluator.evaluateConditionValues(lhs: switchVal, op: op, rhs: rhsVal)
                    if matched {
                        pc += 1
                    } else {
                        pc = structure.nextBranchForConditional[pc] ?? endIdx
                        arrivedViaBranchJump = true
                    }

                case "conditionals.default_case":
                    pc += 1

                case "conditionals.end_switch":
                    activeSwitchTargets.removeValue(forKey: pc)
                    pc += 1

                case "conditionals.end":
                    pc += 1

                case "loops.loop":
                    let endIdx = structure.blockEndForStart[pc] ?? pc
                    let startV = try ctx.evalDouble(step, "StartIndex")
                    let endV = try ctx.evalDouble(step, "EndIndex")
                    let incV = try ctx.evalDouble(step, "Increment")
                    let varName = step.outputVariables["LoopIndex"] ?? "LoopIndex"
                    if !incV.isFinite || incV == 0 {
                        throw FlowRuntimeError("Loop increment cannot be 0", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                    }
                    let shouldEnter = incV > 0 ? (startV <= endV) : (startV >= endV)
                    if shouldEnter {
                        if !step.disabledOutputs.contains("LoopIndex") {
                            ctx.scope.set(varName, value: .number(startV))
                        }
                        loopStack.append(LoopRuntime(
                            headerIndex: pc,
                            endIndex: endIdx,
                            kind: .count(varName: varName, current: startV, end: endV, step: incV)
                        ))
                        pc += 1
                    } else {
                        pc = endIdx + 1
                    }

                case "loops.loop_condition":
                    let endIdx = structure.blockEndForStart[pc] ?? pc
                    let lhs = ctx.param(step, "FirstOperand")
                    let op = try ctx.evalString(step, "Operator")
                    let rhs = ctx.param(step, "SecondOperand")
                    if try ExpressionEvaluator.evaluateCondition(lhsRaw: lhs, op: op, rhsRaw: rhs, scope: ctx.scope) {
                        loopStack.append(LoopRuntime(headerIndex: pc, endIndex: endIdx, kind: .whileCondition))
                        pc += 1
                    } else {
                        pc = endIdx + 1
                    }

                case "loops.for_each":
                    let endIdx = structure.blockEndForStart[pc] ?? pc
                    let iterable = try ctx.evalValue(step, "ValueToIterate")
                    let items: [PADValue]
                    if case .text(let s) = iterable {
                        items = s.components(separatedBy: .newlines).map { .text($0) }
                    } else {
                        items = iterable.asList
                    }
                    let varName = step.outputVariables["CurrentItem"] ?? "CurrentItem"
                    if let first = items.first {
                        if !step.disabledOutputs.contains("CurrentItem") {
                            ctx.scope.set(varName, value: first)
                        }
                        loopStack.append(LoopRuntime(
                            headerIndex: pc,
                            endIndex: endIdx,
                            kind: .forEach(varName: varName, items: items, nextIndex: 1)
                        ))
                        pc += 1
                    } else {
                        pc = endIdx + 1
                    }

                case "loops.next":
                    if let active = loopStack.last {
                        unwindScopes(movingTo: active.endIndex, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                        pc = active.endIndex
                    } else {
                        throw FlowRuntimeError("'Next loop' cannot execute outside a loop", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                    }

                case "loops.exit":
                    if let active = loopStack.popLast() {
                        let target = active.endIndex + 1
                        unwindScopes(movingTo: target, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                        pc = target
                    } else {
                        throw FlowRuntimeError("'Exit loop' cannot execute outside a loop", actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                    }

                case "loops.end":
                    if let top = loopStack.last, top.endIndex == pc {
                        pc = try await advanceLoop(loopStack: &loopStack, ctx: ctx, steps: steps)
                    } else {
                        pc += 1
                    }

                default:
                    let nextPC = try await executeActionStepWithErrorPolicy(
                        step: step,
                        pc: pc,
                        actionName: actionName,
                        subflowName: subflow.name,
                        structure: structure,
                        flow: flow,
                        ctx: ctx,
                        stepsExecuted: &stepsExecuted
                    )
                    if nextPC != pc && nextPC != pc + 1 {
                        unwindScopes(movingTo: nextPC, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                    }
                    pc = nextPC
                }

                stepsExecuted += 1
                currentStepsExecuted = stepsExecuted
                refreshLiveVariables(force: flow.executionDelayMs > 0 || debugStepMode != .none)

                if flow.executionDelayMs > 0 && debugStepMode == .none {
                    try await Task.sleep(nanoseconds: UInt64(flow.executionDelayMs) * 1_000_000)
                }
            } catch let error as FlowRuntimeError {
                let enriched = enrichError(error, actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                if let handledPC = try await handleEnclosingBlockError(
                    error: enriched,
                    structure: structure,
                    loopStack: &loopStack,
                    errorBlocks: &errorBlocks,
                    activeSwitchTargets: &activeSwitchTargets,
                    flow: flow,
                    ctx: ctx,
                    stepsExecuted: &stepsExecuted
                ) {
                    pc = handledPC
                    arrivedViaBranchJump = false
                    continue
                }
                throw enriched
            } catch is CancellationError {
                throw CancellationError()
            } catch let stopSignal as FlowStopSignal {
                throw stopSignal
            } catch {
                let wrapped = FlowRuntimeError(error.localizedDescription, actionName: actionName, subflow: subflow.name, stepIndex: pc + 1)
                if let handledPC = try await handleEnclosingBlockError(
                    error: wrapped,
                    structure: structure,
                    loopStack: &loopStack,
                    errorBlocks: &errorBlocks,
                    activeSwitchTargets: &activeSwitchTargets,
                    flow: flow,
                    ctx: ctx,
                    stepsExecuted: &stepsExecuted
                ) {
                    pc = handledPC
                    arrivedViaBranchJump = false
                    continue
                }
                throw wrapped
            }
        }
    }

    private func enrichError(_ error: FlowRuntimeError, actionName: String, subflow: String, stepIndex: Int) -> FlowRuntimeError {
        if !error.info.actionName.isEmpty && error.info.stepIndex > 0 {
            return error
        }
        return FlowRuntimeError(
            error.info.message,
            actionName: error.info.actionName.isEmpty ? actionName : error.info.actionName,
            subflow: error.info.subflowName.isEmpty ? subflow : error.info.subflowName,
            stepIndex: error.info.stepIndex > 0 ? error.info.stepIndex : stepIndex
        )
    }

    private func advanceLoop(loopStack: inout [LoopRuntime], ctx: ExecutionContext, steps: [FlowStep]) async throws -> Int {
        var top = loopStack[loopStack.count - 1]
        switch top.kind {
        case .count(let varName, let cur, let end, let stepVal):
            let next = cur + stepVal
            let keepGoing = stepVal > 0 ? (next <= end) : (next >= end)
            if keepGoing {
                if !steps[top.headerIndex].disabledOutputs.contains("LoopIndex") {
                    ctx.scope.set(varName, value: .number(next))
                }
                top.kind = .count(varName: varName, current: next, end: end, step: stepVal)
                loopStack[loopStack.count - 1] = top
                return top.headerIndex + 1
            } else {
                loopStack.removeLast()
                return top.endIndex + 1
            }

        case .whileCondition:
            let headerStep = steps[top.headerIndex]
            let lhs = ctx.param(headerStep, "FirstOperand")
            let op = try ctx.evalString(headerStep, "Operator")
            let rhs = ctx.param(headerStep, "SecondOperand")
            if try ExpressionEvaluator.evaluateCondition(lhsRaw: lhs, op: op, rhsRaw: rhs, scope: ctx.scope) {
                return top.headerIndex + 1
            } else {
                loopStack.removeLast()
                return top.endIndex + 1
            }

        case .forEach(let varName, let items, let nextIdx):
            if nextIdx < items.count {
                if !steps[top.headerIndex].disabledOutputs.contains("CurrentItem") {
                    ctx.scope.set(varName, value: items[nextIdx])
                }
                top.kind = .forEach(varName: varName, items: items, nextIndex: nextIdx + 1)
                loopStack[loopStack.count - 1] = top
                return top.headerIndex + 1
            } else {
                loopStack.removeLast()
                return top.endIndex + 1
            }
        }
    }

    private func unwindScopes(
        movingTo targetPC: Int,
        structure: BlockStructureInfo,
        loopStack: inout [LoopRuntime],
        errorBlocks: inout [ErrorBlockRuntime],
        activeSwitchTargets: inout [Int: PADValue]
    ) {
        loopStack.removeAll { targetPC <= $0.headerIndex || targetPC > $0.endIndex }
        errorBlocks.removeAll { targetPC <= $0.startIndex || targetPC > $0.endIndex }
        activeSwitchTargets = activeSwitchTargets.filter { endIdx, _ in
            guard let startIdx = structure.blockStartForEnd[endIdx] else { return false }
            return targetPC > startIdx && targetPC <= endIdx
        }
    }

    private func executeActionStepWithErrorPolicy(
        step: FlowStep,
        pc: Int,
        actionName: String,
        subflowName: String,
        structure: BlockStructureInfo,
        flow: FlowDocument,
        ctx: ExecutionContext,
        stepsExecuted: inout Int
    ) async throws -> Int {
        guard let handler = ActionExecutorRegistry.shared.handler(for: step.actionId) else {
            throw FlowRuntimeError("No executor registered for action '\(step.actionId)'", actionName: actionName, subflow: subflowName, stepIndex: pc + 1)
        }

        let maxAttempts = step.onError.retryEnabled ? max(1, step.onError.retryCount + 1) : 1
        var lastErr: Error?

        for attempt in 1...maxAttempts {
            try Task.checkCancellation()
            do {
                appendLog(.action, "\(subflowName):\(pc + 1) \(actionName)", subflow: subflowName, stepIndex: pc + 1, actionName: actionName)
                try await handler(step, ctx)
                return pc + 1
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastErr = error
                if attempt < maxAttempts {
                    appendLog(.warning, "Retry \(attempt)/\(maxAttempts - 1) for '\(actionName)': \(error.localizedDescription)", subflow: subflowName, stepIndex: pc + 1, actionName: actionName)
                    if let ns = Self.safeSleepNanoseconds(seconds: max(0.1, step.onError.retryIntervalSec)), ns > 0 {
                        try await Task.sleep(nanoseconds: ns)
                    }
                }
            }
        }

        let message = lastErr?.localizedDescription ?? "Unknown error"
        let info = PADErrorInfo(message: message, actionName: actionName, subflowName: subflowName, stepIndex: pc + 1)
        ctx.lastError = info

        if let matchedRule = step.onError.errorRules.first(where: { rule in
            let pat = rule.matchPattern.trimmingCharacters(in: .whitespacesAndNewlines)
            return pat.isEmpty || message.localizedCaseInsensitiveContains(pat) || actionName.localizedCaseInsensitiveContains(pat)
        }) {
            try await applyErrorSideEffects(
                primaryVar: matchedRule.setVariableName,
                primaryValue: matchedRule.setVariableValue,
                additionalRules: [],
                runSubflow: matchedRule.runSubflowName,
                flow: flow,
                ctx: ctx,
                stepsExecuted: &stepsExecuted
            )
            if matchedRule.policy == .continueFlow {
                return try resolveContinueTarget(
                    mode: matchedRule.continueMode,
                    labelName: matchedRule.goToLabelName,
                    pc: pc,
                    actionName: actionName,
                    subflowName: subflowName,
                    structure: structure,
                    ctx: ctx
                )
            }
            throw FlowRuntimeError(message, actionName: actionName, subflow: subflowName, stepIndex: pc + 1)
        }

        try await applyErrorSideEffects(
            primaryVar: step.onError.setVariableName,
            primaryValue: step.onError.setVariableValue,
            additionalRules: step.onError.additionalVariableRules,
            runSubflow: step.onError.runSubflowName,
            flow: flow,
            ctx: ctx,
            stepsExecuted: &stepsExecuted
        )

        if step.onError.policy == .continueFlow {
            return try resolveContinueTarget(
                mode: step.onError.continueMode,
                labelName: step.onError.goToLabelName,
                pc: pc,
                actionName: actionName,
                subflowName: subflowName,
                structure: structure,
                ctx: ctx
            )
        }

        throw FlowRuntimeError(message, actionName: actionName, subflow: subflowName, stepIndex: pc + 1)
    }

    private func applyErrorSideEffects(
        primaryVar: String,
        primaryValue: String,
        additionalRules: [OnErrorVariableRule],
        runSubflow: String,
        flow: FlowDocument,
        ctx: ExecutionContext,
        stepsExecuted: inout Int
    ) async throws {
        let trimmedVar = primaryVar.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVar.isEmpty {
            let val = (try? ExpressionEvaluator.evaluateParameter(primaryValue, scope: ctx.scope)) ?? .text(primaryValue)
            ctx.scope.set(trimmedVar, value: val)
        }
        for rule in additionalRules {
            let name = rule.variableName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let val = (try? ExpressionEvaluator.evaluateParameter(rule.valueExpression, scope: ctx.scope)) ?? .text(rule.valueExpression)
            ctx.scope.set(name, value: val)
        }
        let trimmedSub = runSubflow.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSub.isEmpty {
            try await executeSubflow(name: trimmedSub, startIndex: 0, flow: flow, ctx: ctx, stepsExecuted: &stepsExecuted)
        }
    }

    private func resolveContinueTarget(
        mode: OnErrorContinueMode,
        labelName: String,
        pc: Int,
        actionName: String,
        subflowName: String,
        structure: BlockStructureInfo,
        ctx: ExecutionContext
    ) throws -> Int {
        switch mode {
        case .repeatAction:
            return pc
        case .goToLabel:
            let evaluated = (try? ExpressionEvaluator.evaluateString(labelName, scope: ctx.scope)) ?? labelName
            let lbl = evaluated.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let target = structure.labels[lbl] {
                return target
            }
            throw FlowRuntimeError("On-error target label '\(evaluated)' not found", actionName: actionName, subflow: subflowName, stepIndex: pc + 1)
        case .goToNextAction:
            return pc + 1
        }
    }

    private func handleEnclosingBlockError(
        error: FlowRuntimeError,
        structure: BlockStructureInfo,
        loopStack: inout [LoopRuntime],
        errorBlocks: inout [ErrorBlockRuntime],
        activeSwitchTargets: inout [Int: PADValue],
        flow: FlowDocument,
        ctx: ExecutionContext,
        stepsExecuted: inout Int
    ) async throws -> Int? {
        while !errorBlocks.isEmpty {
            ctx.lastError = error.info
            var active = errorBlocks.removeLast()

            if !active.setVariableName.isEmpty {
                let val = (try? ExpressionEvaluator.evaluateParameter(active.setVariableValue, scope: ctx.scope)) ?? .text(active.setVariableValue)
                ctx.scope.set(active.setVariableName, value: val)
            }
            if !active.runSubflow.isEmpty {
                try await executeSubflow(name: active.runSubflow, startIndex: 0, flow: flow, ctx: ctx, stepsExecuted: &stepsExecuted)
            }

            switch active.behavior {
            case "Throw error":
                appendLog(.warning, "On block error '\(active.name)' rethrowing: \(error.info.message)")
                continue

            case "Retry block":
                if active.retriesRemaining > 0 {
                    active.retriesRemaining -= 1
                    let retryPC = active.startIndex + 1
                    unwindScopes(movingTo: retryPC, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                    errorBlocks.append(active)
                    appendLog(.warning, "Retrying error block '\(active.name)' (\(active.retriesRemaining) left): \(error.info.message)")
                    if let ns = Self.safeSleepNanoseconds(seconds: active.retryIntervalSec), ns > 0 {
                        try await Task.sleep(nanoseconds: ns)
                    }
                    return retryPC
                }
                appendLog(.warning, "Error block '\(active.name)' exhausted retries: \(error.info.message)")
                continue

            case "Go to label":
                let evaluated = (try? ExpressionEvaluator.evaluateString(active.goToLabel, scope: ctx.scope)) ?? active.goToLabel
                let lbl = evaluated.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard let target = structure.labels[lbl] else {
                    throw FlowRuntimeError(
                        "On block error '\(active.name)' target label '\(evaluated)' not found",
                        actionName: "On block error",
                        subflow: error.info.subflowName,
                        stepIndex: active.startIndex + 1
                    )
                }
                appendLog(.warning, "On block error '\(active.name)' jumping to label '\(evaluated)': \(error.info.message)")
                unwindScopes(movingTo: target, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                return target

            default:
                let continuePC = active.endIndex + 1
                unwindScopes(movingTo: continuePC, structure: structure, loopStack: &loopStack, errorBlocks: &errorBlocks, activeSwitchTargets: &activeSwitchTargets)
                appendLog(.warning, "Caught error in On block error '\(active.name)': \(error.info.message)")
                return continuePC
            }
        }
        return nil
    }

    private func evaluateConditionalStep(_ step: FlowStep, ctx: ExecutionContext) async throws -> Bool {
        switch step.actionId {
        case "conditionals.if", "conditionals.else_if":
            return try ExpressionEvaluator.evaluateCondition(
                lhsRaw: ctx.param(step, "FirstOperand"),
                op: try ctx.evalString(step, "Operator"),
                rhsRaw: ctx.param(step, "SecondOperand"),
                scope: ctx.scope
            )
        case "conditionals.if_file_exists":
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue
            let wantExists = (try ctx.evalString(step, "Condition")) == "Exists"
            return exists == wantExists
        case "conditionals.if_folder_exists":
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FolderPath"))
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            let wantExists = (try ctx.evalString(step, "Condition")) == "Exists"
            return exists == wantExists
        case "conditionals.if_process":
            let name = try ctx.evalString(step, "ProcessName")
            let running = NSWorkspace.shared.runningApplications.contains {
                ($0.localizedName ?? "").localizedCaseInsensitiveContains(name)
                    || ($0.executableURL?.lastPathComponent ?? "").localizedCaseInsensitiveContains(name)
            }
            return (try ctx.evalString(step, "Condition")) == "Running" ? running : !running
        case "conditionals.if_window":
            let title = try ctx.evalString(step, "WindowTitle")
            let cond = try ctx.evalString(step, "Condition")
            if cond == "Focused" {
                let fg = AccessibilityService.foregroundWindowInfo()
                let appName = fg["AppName"]?.asString ?? ""
                let winTitle = fg["Title"]?.asString ?? ""
                return appName.localizedCaseInsensitiveContains(title) || winTitle.localizedCaseInsensitiveContains(title)
            }
            let isOpen = AccessibilityService.findWindow(matching: title) != nil
            return cond == "Not open" ? !isOpen : isOpen
        case "conditionals.if_image":
            let asset = try ctx.resolveImageAsset(step)
            let tol = try ctx.evalDouble(step, "Tolerance")
            let res = try await OCRAndVisionService.findTemplateImageOnScreenAsync(templatePNG: asset.pngData, tolerance: tol)
            return (try ctx.evalString(step, "Condition")) == "Exists on screen" ? res.matched : !res.matched
        case "conditionals.if_text_on_screen":
            let query = try ctx.evalString(step, "TextToFind")
            let cs = try ctx.evalBool(step, "CaseSensitive")
            let found = (try await OCRAndVisionService.findTextOnScreenAsync(query, caseSensitive: cs)) != nil
            return (try ctx.evalString(step, "Condition")) == "Text exists" ? found : !found
        case "conditionals.if_web_page_contains":
            let val = try ctx.evalValue(step, "Browser")
            let sid = if case .browserInstance(let id) = val { id } else { val.asString }
            let mode = try ctx.evalString(step, "CheckMode")
            let targetLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Target"))
            let negate = try ctx.evalBool(step, "Negate")
            let js = mode.contains("CSS")
                ? "return document.querySelector(\(targetLit)) !== null ? '1' : '0';"
                : "return (document.body && document.body.innerText.indexOf(\(targetLit)) >= 0) ? '1' : '0';"
            let res = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: js)
            let hit = (res == "1")
            return negate ? !hit : hit
        case "conditionals.if_ui_element":
            let elRef = try ctx.resolveUIElement(step)
            let cond = try ctx.evalString(step, "Condition")
            let exists = AccessibilityService.resolveElement(elRef, scope: ctx.scope) != nil
            return cond == "Exists" ? exists : !exists
        default:
            return true
        }
    }

    private func waitAtDebuggerPause(subflowName: String, stepIndex: Int) async -> DebugResumeCommand {
        status = .paused
        currentSubflowName = subflowName
        currentStepIndex = stepIndex
        refreshLiveVariables(force: true)
        appendLog(.info, "Paused at \(subflowName) line \(stepIndex + 1)")
        return await withCheckedContinuation { cont in
            self.pauseContinuation = cont
        }
    }

    private func refreshLiveVariables(force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastLiveVariableRefreshTime) < 0.05 {
            return
        }
        lastLiveVariableRefreshTime = now
        liveVariables = activeContext?.scope.sortedPairs ?? []
    }

    private func appendLog(
        _ severity: LogSeverity,
        _ message: String,
        subflow: String? = nil,
        stepIndex: Int? = nil,
        actionName: String = ""
    ) {
        logs.append(ExecutionLogEntry(
            severity: severity,
            subflowName: subflow ?? currentSubflowName,
            stepIndex: stepIndex ?? currentStepIndex.map { $0 + 1 },
            actionName: actionName,
            message: message
        ))
    }

    private static func safeSleepNanoseconds(seconds: Double) -> UInt64? {
        guard seconds.isFinite && seconds > 0 else { return nil }
        let clamped = min(seconds, 86_400.0)
        return UInt64(clamped * 1_000_000_000)
    }

    private func finishRecord(
        flow: FlowDocument,
        ctx: ExecutionContext,
        startedAt: Date,
        status: RunStatus,
        triggerSource: String,
        stepsExecuted: Int,
        error: String?
    ) -> FlowRunRecord {
        let end = Date()
        let durMs = Int(end.timeIntervalSince(startedAt) * 1000)
        var snapshot: [String: String] = [:]
        for decl in flow.outputVariables {
            if let v = ctx.scope.get(decl.name) {
                if decl.isSensitive || ctx.isSensitiveVariable(decl.name) {
                    snapshot[decl.name] = "••••••••"
                } else {
                    snapshot[decl.name] = v.asString
                }
            }
        }
        return FlowRunRecord(
            flowId: flow.id,
            flowName: flow.name,
            startedAt: startedAt,
            endedAt: end,
            status: status,
            triggerSource: triggerSource,
            durationMs: durMs,
            stepsExecuted: stepsExecuted,
            errorMessage: error,
            logs: logs,
            outputSnapshot: snapshot
        )
    }
}

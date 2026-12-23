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
import PowerAutomateCore
import SwiftUI

private final class DesignerEngineBox {
    let engine: FlowExecutionEngine
    @MainActor init() { self.engine = FlowExecutionEngine() }
}

struct FlowDesignerWindowView: View {
    let flowId: UUID
    @ObservedObject var store: FlowStore
    @State private var engineBox = DesignerEngineBox()
    private var engine: FlowExecutionEngine { engineBox.engine }

    @State private var flow: FlowDocument = FlowDocument(name: "Flow")
    @State private var isLoaded = false
    @State private var isDirty = false
    @State private var activeSubflowName = "Main"
    @State private var selectedStepIds: Set<UUID> = []
    @State private var showBottomDrawer = false
    @State private var bottomDrawerTab: BottomDrawerTab = .errors
    @State private var showFindBar = false
    @State private var showRobinSheet = false

    @State private var editingTarget: EditingStepTarget? = nil
    @State private var pendingRunPrompt: PendingRunPrompt? = nil
    @State private var showTriggerModal = false

    @State private var undoStack: [FlowDocument] = []
    @State private var redoStack: [FlowDocument] = []

    var body: some View {
        let validationIssues = FlowValidator.validate(flow: flow)
        let discoveredVars = DiscoveredVariable.discover(in: flow)

        VStack(spacing: 0) {
            DesignerToolbarView(
                flow: $flow,
                isDirty: isDirty,
                canUndo: !undoStack.isEmpty,
                canRedo: !redoStack.isEmpty,
                validationIssues: validationIssues,
                showFindBar: $showFindBar,
                showBottomDrawer: $showBottomDrawer,
                bottomDrawerTab: $bottomDrawerTab,
                engine: engine,
                onSave: saveFlow,
                onUndo: performUndo,
                onRedo: performRedo,
                onRun: { runFlow(fromIndex: 0, stepInitially: false) },
                onStartStepping: { runFlow(fromIndex: 0, stepInitially: true) },
                onRecord: openDesktopRecorder,
                onOpenTriggers: { showTriggerModal = true },
                onOpenRobin: { showRobinSheet = true },
                onExport: exportCurrentFlow
            )
            Divider()

            VSplitView {
                HSplitView {
                    ActionsLibraryPane { def in
                        insertNewAction(def, at: nil, openConfigModal: !def.parameters.isEmpty)
                    }
                    .frame(minWidth: 205, idealWidth: 245, maxWidth: 330)

                    DesignerCanvasBridge(
                        flow: $flow,
                        activeSubflowName: $activeSubflowName,
                        selectedStepIds: $selectedStepIds,
                        showFindBar: $showFindBar,
                        engine: engine,
                        validationIssues: validationIssues,
                        onEditStep: { step in
                            editingTarget = EditingStepTarget(step: step, pendingInsertIndex: nil, isNew: false)
                        },
                        onDropActionId: { actionId, targetIdx in
                            if let def = ActionCatalog.shared.action(id: actionId) {
                                insertNewAction(def, at: targetIdx, openConfigModal: !def.parameters.isEmpty)
                            }
                        },
                        onRunFromStep: { idx in
                            runFlow(fromIndex: idx, stepInitially: false, targetSubflow: activeSubflowName)
                        },
                        onSetNextStep: { idx in
                            engine.setNextStep(index: idx)
                        },
                        onCommitUndoableChange: pushUndo,
                        onUndo: performUndo,
                        onRedo: performRedo
                    )
                    .frame(minWidth: 420)

                    RightInspectorPane(
                        flow: $flow,
                        engine: engine,
                        discoveredVariables: discoveredVars,
                        onAddUIElement: {
                            ElementPickerOverlayController.shared.beginPicking(onCaptured: { captured in
                                pushUndo()
                                flow.uiElements.append(captured)
                            }, onCancel: {})
                        },
                        onRecaptureUIElement: { _, completion in
                            ElementPickerOverlayController.shared.beginPicking(onCaptured: { captured in
                                completion(captured)
                            }, onCancel: {})
                        },
                        onJumpToStep: { subName, stepId in
                            activeSubflowName = subName
                            selectedStepIds = [stepId]
                        },
                        onCommitUndoableChange: pushUndo
                    )
                }

                if showBottomDrawer {
                    DesignerBottomDrawerView(
                        activeTab: $bottomDrawerTab,
                        engine: engine,
                        validationIssues: validationIssues,
                        onSelectIssue: { issue in
                            activeSubflowName = issue.subflowName
                            if let sid = issue.stepId {
                                selectedStepIds = [sid]
                            } else if let idx = issue.stepIndex,
                                      let sub = flow.subflow(named: issue.subflowName),
                                      sub.steps.indices.contains(idx) {
                                selectedStepIds = [sub.steps[idx].id]
                            }
                        },
                        onSelectLogEntry: { entry in
                            guard let line = entry.stepIndex,
                                  let sub = flow.subflow(named: entry.subflowName),
                                  sub.steps.indices.contains(line - 1) else { return }
                            activeSubflowName = sub.name
                            selectedStepIds = [sub.steps[line - 1].id]
                        },
                        onHide: { showBottomDrawer = false }
                    )
                    .frame(minHeight: 120, idealHeight: 175, maxHeight: 300)
                }
            }

            Divider()
            DesignerStatusBarView(
                flow: flow,
                activeSubflowName: activeSubflowName,
                validationIssues: validationIssues,
                engine: engine,
                onClickErrors: {
                    bottomDrawerTab = .errors
                    showBottomDrawer = true
                }
            )
        }
        .background(
            DirtyWindowCloseGuard(
                isDirty: isDirty,
                flowName: flow.name,
                onSave: saveFlow
            )
        )
        .navigationTitle("\(flow.name)\(isDirty ? " •" : "") - Mac Automate")
        .onAppear {
            if !isLoaded, let loaded = store.flow(id: flowId) {
                flow = loaded
                isLoaded = true
                isDirty = false
            }
        }
        .onChange(of: store.flows) { _, latestFlows in
            // Sync rename or pin metadata changes made from Console without clobbering unsaved steps
            guard isLoaded, let remote = latestFlows.first(where: { $0.id == flowId }) else { return }
            if remote.name != flow.name { flow.name = remote.name }
            if remote.isPinned != flow.isPinned { flow.isPinned = remote.isPinned }
        }
        .sheet(item: $editingTarget) { target in
            if let def = ActionCatalog.shared.action(id: target.step.actionId) {
                ActionConfigModal(
                    definition: def,
                    step: target.step,
                    availableVariables: discoveredVars,
                    uiElements: flow.uiElements,
                    imageAssets: flow.images,
                    subflows: flow.subflows.map(\.name),
                    labelsInSubflow: labelsInActiveSubflow,
                    onCaptureUIElement: { onPicked in
                        ElementPickerOverlayController.shared.beginPicking(onCaptured: { captured in
                            pushUndo()
                            flow.uiElements.append(captured)
                            onPicked(captured)
                        }, onCancel: {})
                    },
                    onCaptureImageAsset: { onPicked in
                        Task {
                            if let cap = await OCRAndVisionService.captureInteractiveRegionPNG() {
                                pushUndo()
                                let asset = FlowImageAsset(
                                    name: RightInspectorPane.nextImageName(in: flow.images),
                                    pngData: cap.data,
                                    width: cap.width,
                                    height: cap.height
                                )
                                flow.images.append(asset)
                                onPicked(asset)
                            }
                        }
                    },
                    onSave: { updatedStep in
                        commitEditedStep(updatedStep, insertAt: target.pendingInsertIndex, isNew: target.isNew)
                        editingTarget = nil
                    },
                    onCancel: {
                        editingTarget = nil
                    }
                )
            } else {
                VStack(spacing: 12) {
                    Text("Unknown action '\(target.step.actionId)'")
                        .font(.headline)
                    Text("This action is not registered in the current action catalog.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Close") { editingTarget = nil }
                        .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .frame(width: 320)
            }
        }
        .sheet(isPresented: $showTriggerModal) {
            TriggerConfigModal(flow: $flow) {
                saveFlow()
                TriggerSchedulerService.shared.reloadTriggers(flows: store.flows)
            }
        }
        .sheet(isPresented: $showRobinSheet) {
            RobinCodeEditorView(flow: $flow, onCommitUndoableChange: pushUndo) {
                showRobinSheet = false
            }
            .frame(width: 720, height: 520)
        }
        .sheet(item: $pendingRunPrompt) { prompt in
            RunInputsSheet(
                flow: prompt.flow,
                onRun: { inputs in
                    pendingRunPrompt = nil
                    executeFlow(fromIndex: prompt.startIndex, stepInitially: prompt.stepInitially, initialVariables: inputs)
                },
                onCancel: { pendingRunPrompt = nil }
            )
        }
    }

    private var labelsInActiveSubflow: [String] {
        guard let sub = flow.subflow(named: activeSubflowName) else { return [] }
        return sub.steps
            .filter { $0.actionId == "flow.label" && $0.isEnabled }
            .compactMap { $0.parameters["Name"]?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func openDesktopRecorder() {
        DesktopRecorderHUDController.shared.open(
            onDone: { recordedSteps, capturedEls in
                guard !recordedSteps.isEmpty else { return }
                pushUndo()
                for el in capturedEls where !flow.uiElements.contains(where: { $0.id == el.id }) {
                    flow.uiElements.append(el)
                }
                if let subIdx = flow.subflows.firstIndex(where: { $0.name == activeSubflowName }) {
                    flow.subflows[subIdx].steps.append(contentsOf: recordedSteps)
                    isDirty = true
                }
            },
            onCancel: {}
        )
    }

    private func insertNewAction(_ def: ActionDefinition, at index: Int?, openConfigModal: Bool) {
        let step = def.makeDefaultStep()
        if openConfigModal {
            editingTarget = EditingStepTarget(step: step, pendingInsertIndex: index, isNew: true)
        } else {
            commitEditedStep(step, insertAt: index, isNew: true)
        }
    }

    private func commitEditedStep(_ step: FlowStep, insertAt: Int?, isNew: Bool) {
        guard let subIdx = flow.subflows.firstIndex(where: { $0.name == activeSubflowName }) else { return }
        pushUndo()
        if isNew {
            var newSteps: [FlowStep] = [step]
            if let def = ActionCatalog.shared.action(id: step.actionId) {
                for midId in def.autoInsertMidActionIds {
                    if let midDef = ActionCatalog.shared.action(id: midId) {
                        newSteps.append(midDef.makeDefaultStep())
                    }
                }
                if let endId = def.autoInsertEndActionId, let endDef = ActionCatalog.shared.action(id: endId) {
                    newSteps.append(endDef.makeDefaultStep())
                }
            }
            let target = min(insertAt ?? flow.subflows[subIdx].steps.count, flow.subflows[subIdx].steps.count)
            flow.subflows[subIdx].steps.insert(contentsOf: newSteps, at: target)
            selectedStepIds = [step.id]
        } else if let idx = flow.subflows[subIdx].steps.firstIndex(where: { $0.id == step.id }) {
            flow.subflows[subIdx].steps[idx] = step
        }
        isDirty = true
    }

    private func runFlow(fromIndex: Int, stepInitially: Bool, targetSubflow: String? = nil) {
        saveFlow()
        let startSub = targetSubflow ?? "Main"
        if fromIndex == 0 && startSub == "Main" && !flow.inputVariables.isEmpty {
            pendingRunPrompt = PendingRunPrompt(flow: flow, startIndex: fromIndex, stepInitially: stepInitially, triggerSource: "Designer")
            return
        }
        executeFlow(fromIndex: fromIndex, stepInitially: stepInitially, initialVariables: [:], startSubflow: startSub)
    }

    private func executeFlow(fromIndex: Int, stepInitially: Bool, initialVariables: [String: PADValue], startSubflow: String = "Main") {
        bottomDrawerTab = .logs
        showBottomDrawer = true
        engine.start(
            flow: flow,
            startSubflow: startSubflow,
            startStepIndex: fromIndex,
            stepInitially: stepInitially,
            initialVariables: initialVariables,
            dialogPresenter: RuntimeDialogPresenter.shared,
            childFlowLoader: { store.flow(named: $0) },
            triggerSource: "Designer"
        ) { record in
            Task { @MainActor in
                store.recordRun(record)
            }
        }
    }

    private func exportCurrentFlow(ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(flow.name).\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            try? store.exportFlow(flow, to: url)
        }
    }

    private func saveFlow() {
        flow = store.saveFlow(flow)
        isDirty = false
    }

    private func pushUndo() {
        undoStack.append(flow)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
        isDirty = true
    }

    private func performUndo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(flow)
        flow = prev
        isDirty = true
    }

    private func performRedo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(flow)
        flow = next
        isDirty = true
    }
}

// MARK: - Isolated Engine-Observing Subviews

private struct DesignerToolbarView: View {
    @Binding var flow: FlowDocument
    let isDirty: Bool
    let canUndo: Bool
    let canRedo: Bool
    let validationIssues: [FlowValidationIssue]
    @Binding var showFindBar: Bool
    @Binding var showBottomDrawer: Bool
    @Binding var bottomDrawerTab: BottomDrawerTab
    @ObservedObject var engine: FlowExecutionEngine

    let onSave: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onRun: () -> Void
    let onStartStepping: () -> Void
    let onRecord: () -> Void
    let onOpenTriggers: () -> Void
    let onOpenRobin: () -> Void
    let onExport: (String) -> Void

    var body: some View {
        let errorCount = validationIssues.filter { $0.severity == .error }.count
        let isActive = engine.status == .running || engine.status == .paused

        HStack(spacing: 7) {
            Button(action: onSave) {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!isDirty)

            Button(action: onUndo) { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
                .disabled(!canUndo)
                .help("Undo")

            Button(action: onRedo) { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(.bordered)
                .disabled(!canRedo)
                .help("Redo")

            Divider().frame(height: 18)

            if engine.status == .running {
                Button { engine.pause() } label: {
                    Label("Pause", systemImage: "pause.fill")
                }
                .buttonStyle(.bordered)
            } else if engine.status == .paused {
                Button { engine.resume() } label: {
                    Label("Resume", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
            } else {
                Button(action: onRun) {
                    Label("Run", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut("r", modifiers: .command)
            }

            Button {
                if engine.status == .paused {
                    engine.stepOver()
                } else if !isActive {
                    onStartStepping()
                }
            } label: {
                Label("Run next", systemImage: "arrow.turn.down.right")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("'", modifiers: .command)
            .help("Step over / Run next action (⌘')")

            if engine.status == .paused {
                Button { engine.stepInto() } label: {
                    Image(systemName: "arrow.down.right")
                }
                .buttonStyle(.bordered)
                .help("Step into subflow")

                Button { engine.stepOut() } label: {
                    Image(systemName: "arrow.up.left")
                }
                .buttonStyle(.bordered)
                .help("Step out of subflow")
            }

            Button { engine.stop() } label: {
                Label("Stop", systemImage: "stop.fill")
                    .foregroundStyle(isActive ? PADTheme.errorRed : .secondary)
            }
            .buttonStyle(.bordered)
            .disabled(!isActive)
            .keyboardShortcut(".", modifiers: .command)

            Divider().frame(height: 18)

            HStack(spacing: 4) {
                Text("Delay")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("ms", value: $flow.executionDelayMs, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 52)
                Text("ms")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .help("Delay between action steps in milliseconds")

            Divider().frame(height: 18)

            Button(action: onRecord) {
                Label("Recorder", systemImage: "record.circle")
                    .foregroundStyle(PADTheme.errorRed)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Spacer()

            Button {
                showFindBar.toggle()
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("f", modifiers: .command)
            .help("Find and replace (⌘F)")

            Button(action: onOpenTriggers) {
                Image(systemName: "clock.badge.checkmark")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("t", modifiers: .command)
            .help("Flow properties, schedule and hotkeys (⌘T)")

            Button {
                if !showBottomDrawer && errorCount > 0 {
                    bottomDrawerTab = .errors
                }
                showBottomDrawer.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: errorCount > 0 ? "exclamationmark.triangle.fill" : "terminal")
                        .foregroundStyle(errorCount > 0 ? PADTheme.errorRed : .primary)
                    Text(errorCount > 0 ? "Errors (\(errorCount))" : "Console")
                }
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("l", modifiers: .command)

            Menu {
                Button("View / Edit Robin Script...", action: onOpenRobin)
                Divider()
                Button("Export .padflow (JSON)...") { onExport("padflow") }
                Button("Export .robin (Script)...") { onExport("robin") }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderedButton)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(PADTheme.surfaceSecondary)
    }
}

private struct DesignerCanvasBridge: View {
    @Binding var flow: FlowDocument
    @Binding var activeSubflowName: String
    @Binding var selectedStepIds: Set<UUID>
    @Binding var showFindBar: Bool
    @ObservedObject var engine: FlowExecutionEngine
    let validationIssues: [FlowValidationIssue]
    let onEditStep: (FlowStep) -> Void
    let onDropActionId: (String, Int?) -> Void
    let onRunFromStep: (Int) -> Void
    let onSetNextStep: (Int) -> Void
    let onCommitUndoableChange: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void

    var body: some View {
        WorkspaceCanvasPane(
            flow: $flow,
            activeSubflowName: $activeSubflowName,
            selectedStepIds: $selectedStepIds,
            showFindBar: $showFindBar,
            activeExecutingSubflow: engine.currentSubflowName,
            activeExecutingStepIndex: engine.currentStepIndex,
            runStatus: engine.status,
            validationIssues: validationIssues,
            onEditStep: onEditStep,
            onDropActionId: onDropActionId,
            onRunFromStep: onRunFromStep,
            onSetNextStep: onSetNextStep,
            onCommitUndoableChange: onCommitUndoableChange,
            onUndo: onUndo,
            onRedo: onRedo
        )
        .onChange(of: engine.currentSubflowName) { _, executingSub in
            if (engine.status == .running || engine.status == .paused),
               flow.subflows.contains(where: { $0.name == executingSub }) {
                activeSubflowName = executingSub
            }
        }
    }
}

private struct DesignerStatusBarView: View {
    let flow: FlowDocument
    let activeSubflowName: String
    let validationIssues: [FlowValidationIssue]
    @ObservedObject var engine: FlowExecutionEngine
    let onClickErrors: () -> Void

    var body: some View {
        let errorCount = validationIssues.filter { $0.severity == .error }.count
        let warnCount = validationIssues.filter { $0.severity == .warning }.count

        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7.5, height: 7.5)
                Text(engine.status.rawValue.capitalized)
                    .font(.system(size: 11.5, weight: .medium))
            }

            Button(action: onClickErrors) {
                HStack(spacing: 4) {
                    Image(systemName: errorCount > 0 ? "xmark.circle.fill" : "checkmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(errorCount > 0 ? PADTheme.errorRed : PADTheme.successGreen)
                    Text("\(errorCount) errors, \(warnCount) warnings")
                        .font(.system(size: 11))
                        .foregroundStyle(errorCount > 0 ? PADTheme.errorRed : .secondary)
                }
            }
            .buttonStyle(.plain)

            Text("Subflow: \(activeSubflowName)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Text("Actions: \(flow.totalStepCount)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            if !engine.callStack.isEmpty {
                Text("Stack: \(engine.callStack.joined(separator: " > "))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(PADTheme.surfaceSecondary)
    }

    private var statusColor: Color {
        switch engine.status {
        case .running: return PADTheme.brandBlue
        case .paused: return PADTheme.warningAmber
        case .succeeded: return PADTheme.successGreen
        case .failed: return PADTheme.errorRed
        case .stopped, .idle: return .secondary
        }
    }
}

private struct EditingStepTarget: Identifiable {
    var id: UUID { step.id }
    let step: FlowStep
    let pendingInsertIndex: Int?
    let isNew: Bool
}

// MARK: - Window Close Dirty Guard

private struct DirtyWindowCloseGuard: NSViewRepresentable {
    let isDirty: Bool
    let flowName: String
    let onSave: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isDirty: isDirty, flowName: flowName, onSave: onSave)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.attach(to: window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isDirty = isDirty
        context.coordinator.flowName = flowName
        context.coordinator.onSave = onSave
        if let window = nsView.window {
            window.isDocumentEdited = isDirty
            context.coordinator.attach(to: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        var isDirty: Bool
        var flowName: String
        var onSave: () -> Void
        private weak var attachedWindow: NSWindow?
        private weak var forwardedDelegate: NSWindowDelegate?

        init(isDirty: Bool, flowName: String, onSave: @escaping () -> Void) {
            self.isDirty = isDirty
            self.flowName = flowName
            self.onSave = onSave
        }

        func attach(to window: NSWindow) {
            guard attachedWindow !== window else { return }
            attachedWindow = window
            if window.delegate !== self {
                forwardedDelegate = window.delegate
                window.delegate = self
            }
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard isDirty else {
                return forwardedDelegate?.windowShouldClose?(sender) ?? true
            }
            let alert = NSAlert()
            alert.messageText = "Save changes to '\(flowName)'?"
            alert.informativeText = "Your unsaved edits will be lost if you close without saving."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                onSave()
                return true
            case .alertSecondButtonReturn:
                return true
            default:
                return false
            }
        }

        func windowWillClose(_ notification: Notification) {
            forwardedDelegate?.windowWillClose?(notification)
        }
    }
}

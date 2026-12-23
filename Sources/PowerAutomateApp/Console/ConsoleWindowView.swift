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
import UniformTypeIdentifiers

enum ConsoleNavItem: String, CaseIterable, Identifiable {
    case myFlows = "My flows"
    case examples = "Examples"
    case monitor = "Monitor"
    case settings = "Settings"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .myFlows: return "bolt.horizontal.circle"
        case .examples: return "square.grid.2x2"
        case .monitor: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}

struct ConsoleWindowView: View {
    @ObservedObject var store: FlowStore
    @ObservedObject var activeRuns: ActiveRunRegistry
    @Environment(\.openWindow) private var openWindow

    @State private var selectedNav: ConsoleNavItem = .myFlows
    @State private var searchQuery = ""
    @State private var monitorFlowFilterId: UUID? = nil

    @State private var showNewFlowModal = false
    @State private var newFlowName = ""
    @State private var newFlowDescription = ""

    @State private var selectedRunRecord: FlowRunRecord? = nil
    @State private var pendingRunPrompt: PendingRunPrompt? = nil
    @State private var renameTargetFlow: FlowDocument? = nil
    @State private var renameFlowName = ""
    @State private var propertiesTargetFlow: FlowDocument? = nil
    @State private var pendingDeleteFlow: FlowDocument? = nil
    @State private var errorAlertMessage: String? = nil
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    PowerAutomateLogoView(size: 24)
                    Text("Mac Automate")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider()

                List(ConsoleNavItem.allCases, selection: $selectedNav) { item in
                    Label(item.rawValue, systemImage: item.icon)
                        .font(.system(size: 13))
                        .padding(.vertical, 2)
                        .tag(item)
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 175, ideal: 195, max: 230)
        } detail: {
            VStack(spacing: 0) {
                topConsoleBar
                if let storeErr = store.lastStoreError, !storeErr.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(PADTheme.errorRed)
                        Text(storeErr)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button("Dismiss") { store.lastStoreError = nil }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(PADTheme.errorRed.opacity(0.08))
                }
                Divider()
                detailContent
            }
            .background(PADTheme.surfacePrimary)
        }
        .sheet(isPresented: $showNewFlowModal) {
            newFlowSheet
        }
        .sheet(item: $selectedRunRecord) { rec in
            RunRecordDetailSheet(record: rec) { selectedRunRecord = nil }
        }
        .sheet(item: $pendingRunPrompt) { prompt in
            RunInputsSheet(
                flow: prompt.flow,
                onRun: { inputs in
                    pendingRunPrompt = nil
                    executeFlowFromConsole(prompt.flow, triggerSource: prompt.triggerSource, initialVariables: inputs)
                },
                onCancel: { pendingRunPrompt = nil }
            )
        }
        .sheet(item: $renameTargetFlow) { target in
            renameFlowSheet(target)
        }
        .sheet(item: $propertiesTargetFlow) { target in
            FlowPropertiesSheet(flow: target) { updated in
                store.saveFlow(updated)
                TriggerSchedulerService.shared.reloadTriggers(flows: store.flows)
                propertiesTargetFlow = nil
            } onCancel: {
                propertiesTargetFlow = nil
            }
        }
        .alert("Operation Failed", isPresented: Binding(
            get: { errorAlertMessage != nil },
            set: { if !$0 { errorAlertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorAlertMessage = nil }
        } message: {
            Text(errorAlertMessage ?? "")
        }
        .alert("Delete Flow?", isPresented: Binding(
            get: { pendingDeleteFlow != nil },
            set: { if !$0 { pendingDeleteFlow = nil } }
        )) {
            Button("Cancel", role: .cancel) { pendingDeleteFlow = nil }
            Button("Delete", role: .destructive) {
                if let target = pendingDeleteFlow {
                    store.deleteFlow(id: target.id)
                    TriggerSchedulerService.shared.reloadTriggers(flows: store.flows)
                }
                pendingDeleteFlow = nil
            }
        } message: {
            Text("Delete '\(pendingDeleteFlow?.name ?? "")'? This permanently removes the flow file from disk.")
        }
        .task {
            ThemeManager.shared.applyAppearance(mode: store.settings.appearanceMode)
        }
    }

    private var topConsoleBar: some View {
        HStack(spacing: 10) {
            Text(selectedNav.rawValue)
                .font(.system(size: 16, weight: .semibold))

            if selectedNav == .myFlows || selectedNav == .examples {
                Button {
                    newFlowName = ""
                    newFlowDescription = ""
                    showNewFlowModal = true
                } label: {
                    Label("New flow", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut("n", modifiers: .command)

                Button {
                    importFlowPanel()
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("o", modifiers: .command)
            }

            Spacer()

            if selectedNav == .myFlows || selectedNav == .examples {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search flows", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 190)
                        .focused($isSearchFocused)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button("") { isSearchFocused = true }
                        .keyboardShortcut("f", modifiers: .command)
                        .frame(width: 0, height: 0)
                        .opacity(0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle.opacity(0.6)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PADTheme.surfaceSecondary)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedNav {
        case .myFlows:
            ConsoleFlowsTableView(
                store: store,
                activeRuns: activeRuns,
                searchQuery: searchQuery,
                onNewFlow: {
                    newFlowName = ""
                    newFlowDescription = ""
                    showNewFlowModal = true
                },
                onRun: { flow in runFlowFromConsole(flow, triggerSource: "Console") },
                onRunWithInputs: { flow in
                    pendingRunPrompt = PendingRunPrompt(flow: flow, startIndex: 0, stepInitially: false, triggerSource: "Console")
                },
                onEdit: { flow in openWindow(id: "designer", value: flow.id) },
                onProperties: { flow in propertiesTargetFlow = flow },
                onShowHistory: { flow in
                    monitorFlowFilterId = flow.id
                    selectedNav = .monitor
                },
                onRename: { flow in
                    renameFlowName = flow.name
                    renameTargetFlow = flow
                },
                onExport: { flow, ext in exportFlowPanel(flow, ext: ext) },
                onDelete: { flow in pendingDeleteFlow = flow }
            )
        case .examples:
            ConsoleExamplesView(
                examples: store.exampleFlows,
                searchQuery: searchQuery,
                onCopyToMyFlows: { ex in
                    let copy = store.duplicateFlow(ex, newName: ex.name)
                    selectedNav = .myFlows
                    openWindow(id: "designer", value: copy.id)
                },
                onRun: { ex in runFlowFromConsole(ex, triggerSource: "Example") }
            )
        case .monitor:
            ConsoleMonitorView(
                store: store,
                flowFilterId: $monitorFlowFilterId,
                onInspect: { selectedRunRecord = $0 }
            )
        case .settings:
            ConsoleSettingsView(store: store)
        }
    }

    private var newFlowSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Build a desktop flow").font(.headline)
            TextField("Flow name", text: $newFlowName)
                .textFieldStyle(.roundedBorder)
            TextField("Description (optional)", text: $newFlowDescription)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { showNewFlowModal = false }
                Button("Create") {
                    let doc = store.createFlow(name: newFlowName.isEmpty ? "Untitled flow" : newFlowName, description: newFlowDescription)
                    showNewFlowModal = false
                    openWindow(id: "designer", value: doc.id)
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func renameFlowSheet(_ target: FlowDocument) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename flow").font(.headline)
            TextField("Flow name", text: $renameFlowName)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { renameTargetFlow = nil }
                Button("Rename") {
                    store.renameFlow(id: target.id, newName: renameFlowName)
                    renameTargetFlow = nil
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(renameFlowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private func runFlowFromConsole(_ flow: FlowDocument, triggerSource: String) {
        if (triggerSource == "Console" || triggerSource == "Example") && !flow.inputVariables.isEmpty {
            pendingRunPrompt = PendingRunPrompt(flow: flow, startIndex: 0, stepInitially: false, triggerSource: triggerSource)
            return
        }
        executeFlowFromConsole(flow, triggerSource: triggerSource, initialVariables: [:])
    }

    private func executeFlowFromConsole(_ flow: FlowDocument, triggerSource: String, initialVariables: [String: PADValue]) {
        if activeRuns.isRunning(flowId: flow.id) {
            activeRuns.stop(flowId: flow.id)
        }
        let engine = FlowExecutionEngine()
        engine.start(
            flow: flow,
            initialVariables: initialVariables,
            dialogPresenter: RuntimeDialogPresenter.shared,
            childFlowLoader: { store.flow(named: $0) },
            triggerSource: triggerSource
        ) { record in
            store.recordRun(record)
        }
    }

    private func importFlowPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "padflow") ?? .json, UTType(filenameExtension: "robin") ?? .plainText, .json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let imported = try store.importFlow(from: url)
                selectedNav = .myFlows
                openWindow(id: "designer", value: imported.id)
            } catch {
                errorAlertMessage = "Failed to import '\(url.lastPathComponent)': \(error.localizedDescription)"
            }
        }
    }

    private func exportFlowPanel(_ flow: FlowDocument, ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(flow.name).\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportFlow(flow, to: url)
            } catch {
                errorAlertMessage = "Failed to export '\(flow.name)': \(error.localizedDescription)"
            }
        }
    }
}

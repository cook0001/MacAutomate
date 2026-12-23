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

import PowerAutomateCore
import SwiftUI

struct ConsoleFlowsTableView: View {
    @ObservedObject var store: FlowStore
    @ObservedObject var activeRuns: ActiveRunRegistry
    let searchQuery: String
    let onNewFlow: () -> Void
    let onRun: (FlowDocument) -> Void
    let onRunWithInputs: (FlowDocument) -> Void
    let onEdit: (FlowDocument) -> Void
    let onProperties: (FlowDocument) -> Void
    let onShowHistory: (FlowDocument) -> Void
    let onRename: (FlowDocument) -> Void
    let onExport: (FlowDocument, String) -> Void
    let onDelete: (FlowDocument) -> Void

    @State private var selection: FlowDocument.ID? = nil
    @State private var sortOrder: [KeyPathComparator<FlowRowItem>] = [
        .init(\.modifiedSortKey, order: .reverse)
    ]

    struct FlowRowItem: Identifiable {
        let flow: FlowDocument
        var id: UUID { flow.id }
        var nameSortKey: String { flow.name.lowercased() }
        var statusSortKey: String { flow.lastRunStatus?.rawValue ?? "" }
        var createdSortKey: Date { flow.createdAt }
        var modifiedSortKey: Date { flow.modifiedAt }
        var lastRunSortKey: Date { flow.lastRunAt ?? .distantPast }
    }

    private var rows: [FlowRowItem] {
        let filtered = store.flows.filter {
            searchQuery.isEmpty
                || $0.name.localizedCaseInsensitiveContains(searchQuery)
                || $0.description.localizedCaseInsensitiveContains(searchQuery)
        }
        let items = filtered.map(FlowRowItem.init)
        let sorted = items.sorted(using: sortOrder)
        let pinned = sorted.filter(\.flow.isPinned)
        let unpinned = sorted.filter { !$0.flow.isPinned }
        return pinned + unpinned
    }

    var body: some View {
        let currentRows = rows
        if currentRows.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text(store.flows.isEmpty ? "No desktop flows yet" : "No matching flows")
                    .font(.headline)
                Text(store.flows.isEmpty ? "Create a desktop flow to start automating tasks on macOS." : "Try a different search term.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if store.flows.isEmpty {
                    Button("New flow", action: onNewFlow)
                        .buttonStyle(.borderedProminent)
                        .tint(PADTheme.brandBlue)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Table(currentRows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.nameSortKey) { item in
                    let flow = item.flow
                    HStack(spacing: 8) {
                        if flow.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(PADTheme.brandBlue)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(flow.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            let subtitle = flow.description.isEmpty
                                ? "\(flow.totalStepCount) action(s)"
                                : "\(flow.description) (\(flow.totalStepCount) actions)"
                            Text(subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .width(min: 220, ideal: 300)

                TableColumn("Status", value: \.statusSortKey) { item in
                    let isRunning = activeRuns.isRunning(flowId: item.flow.id)
                    if isRunning {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("Running")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(PADTheme.brandBlue)
                        }
                    } else if let st = item.flow.lastRunStatus {
                        Text(st.rawValue.capitalized)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(statusColor(st))
                    } else {
                        Text("Ready")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .width(min: 76, ideal: 90, max: 110)

                TableColumn("Last run", value: \.lastRunSortKey) { item in
                    if let last = item.flow.lastRunAt {
                        Text(last.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Never")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .width(min: 110, ideal: 135, max: 165)

                TableColumn("Modified", value: \.modifiedSortKey) { item in
                    Text(item.flow.modifiedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .width(min: 110, ideal: 135, max: 165)

                TableColumn("Triggers") { item in
                    Text(triggerSummary(item.flow.trigger))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 95, ideal: 130, max: 180)

                TableColumn("Actions") { item in
                    let flow = item.flow
                    let isRunning = activeRuns.isRunning(flowId: flow.id)
                    HStack(spacing: 4) {
                        if isRunning {
                            Button {
                                activeRuns.stop(flowId: flow.id)
                            } label: {
                                Image(systemName: "stop.fill")
                                    .foregroundStyle(PADTheme.errorRed)
                            }
                            .buttonStyle(.borderless)
                            .help("Stop flow")
                        } else {
                            Button {
                                onRun(flow)
                            } label: {
                                Image(systemName: "play.fill")
                                    .foregroundStyle(PADTheme.brandBlue)
                            }
                            .buttonStyle(.borderless)
                            .help("Run flow")
                        }

                        Button {
                            onEdit(flow)
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help("Edit in Flow Designer")

                        Menu {
                            flowContextMenuItems(flow, isRunning: isRunning)
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderlessButton)
                        .frame(width: 22)
                    }
                }
                .width(min: 82, ideal: 86, max: 96)
            }
            .contextMenu(forSelectionType: FlowDocument.ID.self) { selectedIds in
                if let id = selectedIds.first, let flow = store.flow(id: id) {
                    flowContextMenuItems(flow, isRunning: activeRuns.isRunning(flowId: flow.id))
                }
            } primaryAction: { selectedIds in
                if let id = selectedIds.first, let flow = store.flow(id: id) {
                    onEdit(flow)
                }
            }
        }
    }

    @ViewBuilder
    private func flowContextMenuItems(_ flow: FlowDocument, isRunning: Bool) -> some View {
        if isRunning {
            Button("Stop") { activeRuns.stop(flowId: flow.id) }
        } else {
            Button("Run") { onRun(flow) }
            if !flow.inputVariables.isEmpty {
                Button("Run with inputs...") { onRunWithInputs(flow) }
            }
        }
        Button("Edit") { onEdit(flow) }
        Button("Properties...") { onProperties(flow) }
        Button("Run history") { onShowHistory(flow) }
        Divider()
        Button(flow.isPinned ? "Unpin" : "Pin to top") {
            var updated = flow
            updated.isPinned.toggle()
            store.saveFlow(updated)
        }
        Button("Rename...") { onRename(flow) }
        Button("Duplicate") { _ = store.duplicateFlow(flow) }
        Divider()
        Button("Export .padflow (JSON)...") { onExport(flow, "padflow") }
        Button("Export .robin (Script)...") { onExport(flow, "robin") }
        Divider()
        Button("Delete", role: .destructive) { onDelete(flow) }
    }

    private func statusColor(_ status: RunStatus) -> Color {
        switch status {
        case .succeeded: return PADTheme.successGreen
        case .failed: return PADTheme.errorRed
        case .running: return PADTheme.brandBlue
        case .paused: return PADTheme.warningAmber
        case .stopped, .idle: return .secondary
        }
    }

    private func triggerSummary(_ t: TriggerConfig) -> String {
        var parts: [String] = []
        if t.hotkeyEnabled && !t.hotkeyDisplay.isEmpty { parts.append(t.hotkeyDisplay) }
        if t.scheduleEnabled { parts.append("Every \(t.scheduleIntervalMinutes)m") }
        if t.watchFolderEnabled && !t.watchFolderPath.isEmpty { parts.append("Folder watch") }
        return parts.isEmpty ? "Manual" : parts.joined(separator: ", ")
    }
}

struct ConsoleExamplesView: View {
    let examples: [FlowDocument]
    let searchQuery: String
    let onCopyToMyFlows: (FlowDocument) -> Void
    let onRun: (FlowDocument) -> Void

    var body: some View {
        let filtered = examples.filter {
            searchQuery.isEmpty
                || $0.name.localizedCaseInsensitiveContains(searchQuery)
                || $0.description.localizedCaseInsensitiveContains(searchQuery)
                || $0.categoryTag.localizedCaseInsensitiveContains(searchQuery)
        }
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(filtered) { ex in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(ex.categoryTag)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(PADTheme.brandBlue)
                            Spacer()
                            Text("\(ex.totalStepCount) actions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(ex.name)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(ex.description)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                        Spacer()
                        HStack(spacing: 8) {
                            Button("Copy to My flows") { onCopyToMyFlows(ex) }
                                .buttonStyle(.borderedProminent)
                                .tint(PADTheme.brandBlue)
                                .controlSize(.small)
                            Button("Run") { onRun(ex) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    .padding(14)
                    .frame(minHeight: 148)
                    .background(PADTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(PADTheme.borderSubtle.opacity(0.6)))
                }
            }
            .padding(16)
        }
    }
}

struct FlowPropertiesSheet: View {
    let flow: FlowDocument
    let onSave: (FlowDocument) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var descriptionText: String = ""
    @State private var executionDelayMs: Int = 100
    @State private var trigger: TriggerConfig = TriggerConfig()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Flow Properties").font(.headline)

            Form {
                TextField("Name", text: $name)
                TextField("Description", text: $descriptionText)
                Stepper("Run delay: \(executionDelayMs) ms", value: $executionDelayMs, in: 0...5000, step: 50)
                LabeledContent("Created", value: flow.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Modified", value: flow.modifiedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Subflows", value: "\(flow.subflows.count) (\(flow.totalStepCount) actions)")
                LabeledContent("Variables", value: "\(flow.inputVariables.count) input, \(flow.outputVariables.count) output")
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") {
                    var updated = flow
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { updated.name = trimmed }
                    updated.description = descriptionText
                    updated.executionDelayMs = executionDelayMs
                    updated.trigger = trigger
                    onSave(updated)
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 460, height: 370)
        .onAppear {
            name = flow.name
            descriptionText = flow.description
            executionDelayMs = flow.executionDelayMs
            trigger = flow.trigger
        }
    }
}

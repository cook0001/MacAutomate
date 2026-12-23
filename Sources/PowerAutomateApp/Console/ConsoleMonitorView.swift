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

struct ConsoleMonitorView: View {
    @ObservedObject var store: FlowStore
    @Binding var flowFilterId: UUID?
    let onInspect: (FlowRunRecord) -> Void

    @State private var searchText = ""
    @State private var statusFilter: String = "All"

    private var filteredHistory: [FlowRunRecord] {
        store.runHistory.filter { rec in
            if let fid = flowFilterId, rec.flowId != fid { return false }
            if statusFilter != "All" && rec.status.rawValue.caseInsensitiveCompare(statusFilter) != .orderedSame {
                return false
            }
            if !searchText.isEmpty {
                let matchesName = rec.flowName.localizedCaseInsensitiveContains(searchText)
                let matchesSource = rec.triggerSource.localizedCaseInsensitiveContains(searchText)
                let matchesErr = (rec.errorMessage ?? "").localizedCaseInsensitiveContains(searchText)
                if !matchesName && !matchesSource && !matchesErr { return false }
            }
            return true
        }
    }

    var body: some View {
        let records = filteredHistory
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Filter runs...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)

                Picker("Status", selection: $statusFilter) {
                    Text("All statuses").tag("All")
                    Text("Succeeded").tag("succeeded")
                    Text("Failed").tag("failed")
                    Text("Stopped").tag("stopped")
                }
                .labelsHidden()
                .frame(width: 130)

                Picker("Flow", selection: $flowFilterId) {
                    Text("All flows").tag(Optional<UUID>.none)
                    ForEach(store.flows) { flow in
                        Text(flow.name).tag(Optional(flow.id))
                    }
                }
                .labelsHidden()
                .frame(width: 180)

                Spacer()

                Text("\(records.count) run(s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !store.runHistory.isEmpty {
                    Button("Clear History") { store.clearRunHistory() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            if records.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(store.runHistory.isEmpty ? "No flow runs recorded yet" : "No matching runs")
                        .font(.headline)
                    if flowFilterId != nil || statusFilter != "All" || !searchText.isEmpty {
                        Button("Reset Filters") {
                            flowFilterId = nil
                            statusFilter = "All"
                            searchText = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(records) {
                    TableColumn("Status") { rec in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusColor(rec.status))
                                .frame(width: 8, height: 8)
                            Text(rec.status.rawValue.capitalized)
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                    .width(min: 85, ideal: 95, max: 110)

                    TableColumn("Flow") { rec in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rec.flowName)
                                .font(.system(size: 12.5, weight: .medium))
                            if let err = rec.errorMessage, !err.isEmpty {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(PADTheme.errorRed)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .width(min: 180, ideal: 260)

                    TableColumn("Started") { rec in
                        Text(rec.startedAt.formatted(date: .abbreviated, time: .standard))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 140, ideal: 165)

                    TableColumn("Trigger") { rec in
                        Text(rec.triggerSource)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 85, ideal: 115)

                    TableColumn("Duration") { rec in
                        Text("\(rec.stepsExecuted) steps, \(rec.durationMs) ms")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 120, ideal: 145)

                    TableColumn("") { rec in
                        Button("Details") { onInspect(rec) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .width(70)
                }
            }
        }
    }

    private func statusColor(_ status: RunStatus) -> Color {
        switch status {
        case .succeeded: return PADTheme.successGreen
        case .failed: return PADTheme.errorRed
        case .running: return PADTheme.brandBlue
        case .paused, .stopped: return PADTheme.warningAmber
        case .idle: return .secondary
        }
    }
}

struct RunRecordDetailSheet: View {
    let record: FlowRunRecord
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.flowName)
                        .font(.headline)
                    Text("\(record.startedAt.formatted(date: .abbreviated, time: .standard)) | \(record.triggerSource) | \(record.stepsExecuted) steps | \(record.durationMs) ms")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(record.status.rawValue.uppercased())
                    .font(.caption.bold())
                    .foregroundStyle(record.status == .succeeded ? PADTheme.successGreen : (record.status == .failed ? PADTheme.errorRed : PADTheme.warningAmber))
            }

            if let err = record.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(PADTheme.errorRed)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PADTheme.errorRed.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }

            if !record.outputSnapshot.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Output Variables")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    VStack(spacing: 4) {
                        ForEach(record.outputSnapshot.keys.sorted(), id: \.self) { key in
                            HStack(alignment: .top, spacing: 8) {
                                Text("%\(key)%")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(PADTheme.variableChipText)
                                    .frame(width: 150, alignment: .leading)
                                Text(record.outputSnapshot[key] ?? "")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer()
                            }
                        }
                    }
                    .padding(8)
                    .background(PADTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle.opacity(0.6)))
                }
            }

            Text("Execution Log (\(record.logs.count))")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            List(record.logs) { entry in
                HStack(alignment: .top, spacing: 8) {
                    Text(entry.timestamp, style: .time)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let line = entry.stepIndex {
                        Text("\(entry.subflowName):\(line)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 80, alignment: .leading)
                    }
                    Text(entry.message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(entry.severity == .error ? PADTheme.errorRed : (entry.severity == .warning ? PADTheme.warningAmber : .primary))
                        .textSelection(.enabled)
                }
            }
            .listStyle(.bordered)

            HStack {
                Spacer()
                Button("Close", action: onClose)
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 620, height: 480)
    }
}

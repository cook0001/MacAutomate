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

struct PendingRunPrompt: Identifiable {
    let id = UUID()
    let flow: FlowDocument
    let startIndex: Int
    let stepInitially: Bool
    let triggerSource: String
}

struct RunInputsSheet: View {
    let flow: FlowDocument
    let onRun: ([String: PADValue]) -> Void
    let onCancel: () -> Void

    @State private var inputs: [String: String] = [:]
    @State private var dateInputs: [String: Date] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Run '\(flow.name)'")
                    .font(.headline)
                Text("Provide flow input variables")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(flow.inputVariables) { decl in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(decl.externalName.isEmpty ? decl.name : decl.externalName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(decl.dataType.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if decl.isSensitive {
                                    Text("Sensitive")
                                        .font(.caption2)
                                        .foregroundStyle(PADTheme.warningAmber)
                                }
                            }
                            if !decl.description.isEmpty {
                                Text(decl.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            inputControl(for: decl)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Run") {
                    var resolved: [String: PADValue] = [:]
                    for decl in flow.inputVariables {
                        if decl.dataType == .dateTime, let dt = dateInputs[decl.name] {
                            resolved[decl.name] = .date(dt)
                        } else {
                            let raw = inputs[decl.name] ?? decl.defaultValue
                            resolved[decl.name] = ExecutionContext.coerceInitialValue(raw, type: decl.dataType)
                        }
                    }
                    onRun(resolved)
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 460, height: 400)
        .onAppear {
            for decl in flow.inputVariables {
                inputs[decl.name] = decl.defaultValue
                if decl.dataType == .dateTime {
                    dateInputs[decl.name] = PADValue.parseDate(decl.defaultValue) ?? Date()
                }
            }
        }
    }

    @ViewBuilder
    private func inputControl(for decl: FlowVariableDeclaration) -> some View {
        let textBinding = Binding<String>(
            get: { inputs[decl.name] ?? decl.defaultValue },
            set: { inputs[decl.name] = $0 }
        )

        if decl.isSensitive {
            SecureField("Enter value", text: textBinding)
                .textFieldStyle(.roundedBorder)
        } else {
            switch decl.dataType {
            case .boolean:
                Toggle("", isOn: Binding(
                    get: { (inputs[decl.name] ?? decl.defaultValue).lowercased() == "true" },
                    set: { inputs[decl.name] = $0 ? "True" : "False" }
                ))
                .toggleStyle(.switch)
                .labelsHidden()

            case .number:
                TextField("0", text: textBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))

            case .dateTime:
                DatePicker(
                    "",
                    selection: Binding(
                        get: { dateInputs[decl.name] ?? Date() },
                        set: { dateInputs[decl.name] = $0 }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()

            case .file, .folder:
                HStack(spacing: 6) {
                    TextField(decl.dataType == .folder ? "/path/to/folder" : "/path/to/file", text: textBinding)
                        .textFieldStyle(.roundedBorder)
                    Button("Browse...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = (decl.dataType == .file)
                        panel.canChooseDirectories = (decl.dataType == .folder)
                        if panel.runModal() == .OK, let url = panel.url {
                            inputs[decl.name] = url.path
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

            case .list, .customObject, .dataTable:
                TextEditor(text: textBinding)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 64)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle))

            default:
                TextField("Enter value", text: textBinding)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }
}

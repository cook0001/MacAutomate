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

struct DiscoveredVariable: Identifiable, Hashable {
    let name: String
    let type: PADVariableType
    var id: String { name.lowercased() }

    static func discover(in flow: FlowDocument) -> [DiscoveredVariable] {
        var map: [String: DiscoveredVariable] = [:]
        for decl in flow.inputVariables + flow.outputVariables {
            let key = decl.name.lowercased()
            map[key] = DiscoveredVariable(name: decl.name, type: decl.dataType)
        }
        let catalog = ActionCatalog.shared
        for sub in flow.subflows {
            for step in sub.steps {
                let def = catalog.action(id: step.actionId)
                for (outKey, varName) in step.outputVariables where !step.disabledOutputs.contains(outKey) && !varName.isEmpty {
                    let lower = varName.lowercased()
                    let outType = def?.outputs.first(where: { $0.key == outKey })?.type ?? .any
                    if let existing = map[lower] {
                        if existing.type == .any && outType != .any {
                            map[lower] = DiscoveredVariable(name: existing.name, type: outType)
                        }
                    } else {
                        map[lower] = DiscoveredVariable(name: varName, type: outType)
                    }
                }
            }
        }
        return map.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var suggestedProperties: [(suffix: String, label: String)] {
        switch type {
        case .text:
            return [(".Length", "Length"), (".IsEmpty", "IsEmpty"), (".Trimmed", "Trimmed"), (".ToUpper", "ToUpper"), (".ToLower", "ToLower")]
        case .list:
            return [(".Count", "Count"), ("[0]", "First item [0]"), (".IsEmpty", "IsEmpty")]
        case .dataTable:
            return [(".RowsCount", "RowsCount"), (".ColumnsCount", "ColumnsCount"), (".Columns", "Columns"), (".ColumnHeadersRow", "ColumnHeadersRow"), ("[0]", "First row [0]"), ("[0][0]", "First cell [0][0]")]
        case .dataRow:
            return [("[0]", "First column [0]"), ("['Column1']", "By column name")]
        case .file:
            return [(".FullName", "FullName"), (".Name", "Name"), (".NameWithoutExtension", "NameWithoutExtension"), (".Extension", "Extension"), (".Directory", "Directory"), (".RootPath", "RootPath"), (".Size", "Size"), (".Exists", "Exists"), (".LastModified", "LastModified")]
        case .folder:
            return [(".FullName", "FullName"), (".Name", "Name"), (".Parent", "Parent"), (".RootPath", "RootPath"), (".Exists", "Exists"), (".IsEmpty", "IsEmpty"), (".LastModified", "LastModified")]
        case .dateTime:
            return [(".Year", "Year"), (".Month", "Month"), (".Day", "Day"), (".Hour", "Hour"), (".Minute", "Minute"), (".Second", "Second"), (".DayOfWeek", "DayOfWeek"), (".DayOfYear", "DayOfYear"), (".Date", "Date"), (".TimeOfDay", "TimeOfDay"), (".ISO", "ISO")]
        case .error:
            return [(".Message", "Message"), (".ActionName", "ActionName"), (".SubflowName", "SubflowName"), (".ActionIndex", "ActionIndex"), (".Location", "Location")]
        case .customObject:
            return [(".Keys", "Keys"), (".Count", "Count")]
        default:
            return []
        }
    }
}

struct VariablePickerPopover: View {
    let variables: [DiscoveredVariable]
    let onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var expandedVarIds: Set<String> = []

    init(variables: [DiscoveredVariable], onInsert: @escaping (String) -> Void) {
        self.variables = variables
        self.onInsert = onInsert
    }

    init(availableVariables: [String], onInsert: @escaping (String) -> Void) {
        self.variables = availableVariables.map { DiscoveredVariable(name: $0, type: .any) }
        self.onInsert = onInsert
    }

    private let builtIns: [(name: String, type: String)] = [
        ("CurrentDateTime", "DateTime"),
        ("NewLine", "Text"),
        ("Tab", "Text"),
        ("UserHome", "Text")
    ]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter variables...", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle.opacity(0.6)))

            List {
                if !filteredVars.isEmpty {
                    Section("Flow Variables") {
                        ForEach(filteredVars) { v in
                            variableRow(v)
                        }
                    }
                }

                Section("Built-in Variables") {
                    ForEach(builtIns.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.name) { b in
                        Button {
                            onInsert("%\(b.name)%")
                            dismiss()
                        } label: {
                            HStack {
                                Text("%\(b.name)%")
                                    .font(.system(size: 12, design: .monospaced))
                                Spacer()
                                Text(b.type)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.inset)
        }
        .padding(10)
        .frame(width: 295, height: 320)
    }

    @ViewBuilder
    private func variableRow(_ v: DiscoveredVariable) -> some View {
        let props = v.suggestedProperties
        let isExpanded = expandedVarIds.contains(v.id)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if !props.isEmpty {
                    Button {
                        if isExpanded { expandedVarIds.remove(v.id) }
                        else { expandedVarIds.insert(v.id) }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 14, height: 1)
                }

                Button {
                    onInsert("%\(v.name)%")
                    dismiss()
                } label: {
                    HStack {
                        Text("%\(v.name)%")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(PADTheme.variableChipText)
                        Spacer()
                        if v.type != .any {
                            Text(v.type.rawValue)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(props, id: \.suffix) { prop in
                        Button {
                            onInsert("%\(v.name)\(prop.suffix)%")
                            dismiss()
                        } label: {
                            HStack {
                                Text(prop.label)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("%\(v.name)\(prop.suffix)%")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            .padding(.leading, 22)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var filteredVars: [DiscoveredVariable] {
        variables.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.type.rawValue.localizedCaseInsensitiveContains(query) }
    }
}

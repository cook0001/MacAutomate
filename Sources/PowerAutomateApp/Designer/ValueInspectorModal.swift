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

struct ValueInspectorModal: View {
    let name: String
    let value: PADValue
    let canEditLive: Bool
    var isSensitive: Bool = false
    let onSaveLive: ((PADValue) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var editedText: String = ""
    @State private var revealSecret: Bool = false

    private var supportsScalarLiveEdit: Bool {
        switch value {
        case .text, .number, .boolean, .empty:
            return true
        default:
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("%\(name)%")
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(PADTheme.variableChipText)
                    Text("Type: \(value.typeName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSensitive {
                    Button(revealSecret ? "Hide" : "Reveal") {
                        revealSecret.toggle()
                    }
                    .buttonStyle(.bordered)
                }
                if !isSensitive || revealSecret {
                    Button("Copy Value") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(value.toJSONString() ?? value.asString, forType: .string)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Divider()

            if isSensitive && !revealSecret {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text("Sensitive variable value is hidden.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                contentView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            HStack {
                Spacer()
                if canEditLive && supportsScalarLiveEdit && (!isSensitive || revealSecret), let onSaveLive {
                    Button("Update Live Value") {
                        onSaveLive(parsedEditedValue())
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
                Button("Close") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
            }
        }
        .padding(16)
        .frame(width: 560, height: 420)
        .onAppear {
            editedText = value.asString
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch value {
        case .list(let items):
            List {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .top) {
                        Text("[\(idx)]")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .leading)
                        Text(item.asString)
                            .font(.system(size: 12.5))
                            .textSelection(.enabled)
                    }
                }
            }
            .listStyle(.bordered)

        case .object(let dict):
            let keys = dict.keys.sorted()
            List {
                ForEach(keys, id: \.self) { k in
                    HStack(alignment: .top) {
                        Text(k)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .frame(width: 150, alignment: .leading)
                        Text(dict[k]?.asString ?? "")
                            .font(.system(size: 12.5))
                            .textSelection(.enabled)
                    }
                }
            }
            .listStyle(.bordered)

        case .dataRow(let row):
            let count = max(row.columns.count, row.values.count)
            List {
                ForEach(0..<count, id: \.self) { idx in
                    let colName = idx < row.columns.count ? row.columns[idx] : "Column\(idx + 1)"
                    let cellText = idx < row.values.count ? row.values[idx].asString : ""
                    HStack(alignment: .top) {
                        Text("[\(idx)] \(colName)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .frame(width: 170, alignment: .leading)
                        Text(cellText)
                            .font(.system(size: 12.5))
                            .textSelection(.enabled)
                    }
                }
            }
            .listStyle(.bordered)

        case .dataTable(let table):
            let colCount = max(table.columns.count, table.rows.map(\.count).max() ?? 0)
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(Array(table.rows.enumerated()), id: \.offset) { rIdx, row in
                            HStack(spacing: 0) {
                                Text("\(rIdx)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .leading)
                                    .padding(6)
                                ForEach(0..<colCount, id: \.self) { cIdx in
                                    let cell = cIdx < row.count ? row[cIdx].asString : ""
                                    Text(cell)
                                        .font(.system(size: 12))
                                        .textSelection(.enabled)
                                        .frame(width: 140, alignment: .leading)
                                        .padding(6)
                                        .border(Color.secondary.opacity(0.15))
                                }
                            }
                        }
                    } header: {
                        HStack(spacing: 0) {
                            Text("#")
                                .font(.system(size: 11, weight: .bold))
                                .frame(width: 36, alignment: .leading)
                                .padding(6)
                            ForEach(0..<colCount, id: \.self) { cIdx in
                                let colName = cIdx < table.columns.count ? table.columns[cIdx] : "Column\(cIdx + 1)"
                                Text(colName)
                                    .font(.system(size: 11.5, weight: .bold))
                                    .frame(width: 140, alignment: .leading)
                                    .padding(6)
                                    .border(Color.secondary.opacity(0.2))
                            }
                        }
                        .background(PADTheme.surfaceSecondary)
                    }
                }
            }
            .border(Color.secondary.opacity(0.25))

        case .image(let data):
            if let img = NSImage(data: data) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Invalid image data")
            }

        default:
            if canEditLive && supportsScalarLiveEdit {
                TextEditor(text: $editedText)
                    .font(.system(size: 12.5, design: .monospaced))
                    .border(Color.secondary.opacity(0.25))
            } else {
                ScrollView {
                    Text(editedText)
                        .font(.system(size: 12.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .border(Color.secondary.opacity(0.25))
            }
        }
    }

    private func parsedEditedValue() -> PADValue {
        switch value {
        case .number: return .number(Double(editedText) ?? 0)
        case .boolean: return .boolean(editedText.lowercased() == "true" || editedText == "1")
        default: return .text(editedText)
        }
    }
}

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

struct RobinCodeEditorView: View {
    @Binding var flow: FlowDocument
    let onCommitUndoableChange: () -> Void
    var onClose: (() -> Void)? = nil

    @State private var codeText: String = ""
    @State private var statusMessage: String = ""
    @State private var statusIsWarning: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Robin Script")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsWarning ? PADTheme.errorRed : PADTheme.successGreen)
                }
                Button("Copy Script") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(codeText, forType: .string)
                    statusIsWarning = false
                    statusMessage = "Copied to clipboard"
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Apply to Flow") {
                    let result = RobinScriptCodec.parseWithDiagnostics(codeText)
                    onCommitUndoableChange()
                    flow.subflows = result.subflows
                    if result.unrecognizedLines.isEmpty {
                        statusIsWarning = false
                        statusMessage = "Applied cleanly"
                    } else {
                        let lineNums = result.unrecognizedLines.map { String($0.lineNumber) }.joined(separator: ", ")
                        statusIsWarning = true
                        statusMessage = "Applied with \(result.unrecognizedLines.count) unrecognized line(s): \(lineNums)"
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .controlSize(.small)

                if let onClose {
                    Button("Close", action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(10)
            .background(PADTheme.surfaceSecondary)

            Divider()

            TextEditor(text: $codeText)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(8)
        }
        .onAppear {
            codeText = RobinScriptCodec.serialize(flow: flow)
        }
    }
}

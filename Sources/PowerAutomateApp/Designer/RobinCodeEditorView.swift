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

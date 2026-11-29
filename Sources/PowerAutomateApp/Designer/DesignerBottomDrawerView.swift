import PowerAutomateCore
import SwiftUI

enum BottomDrawerTab: String, CaseIterable, Identifiable {
    case errors = "Errors"
    case logs = "Execution logs"

    var id: String { rawValue }
}

struct DesignerBottomDrawerView: View {
    @Binding var activeTab: BottomDrawerTab
    @ObservedObject var engine: FlowExecutionEngine
    let validationIssues: [FlowValidationIssue]
    let onSelectIssue: (FlowValidationIssue) -> Void
    let onSelectLogEntry: (ExecutionLogEntry) -> Void
    let onHide: () -> Void

    var body: some View {
        let errorCount = validationIssues.filter { $0.severity == .error }.count
        let warnCount = validationIssues.filter { $0.severity == .warning }.count

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ForEach(BottomDrawerTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        activeTab = tab
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            if tab == .errors && (errorCount > 0 || warnCount > 0) {
                                Text("\(errorCount + warnCount)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background((errorCount > 0 ? PADTheme.errorRed : PADTheme.warningAmber).opacity(0.16), in: Capsule())
                                    .foregroundStyle(errorCount > 0 ? PADTheme.errorRed : PADTheme.warningAmber)
                            }
                            if tab == .logs && !engine.logs.isEmpty {
                                Text("\(engine.logs.count)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Rectangle().fill(PADTheme.brandBlue).frame(height: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if let err = engine.lastRunError {
                    Text("Last runtime error at \(err.subflowName):\(err.stepIndex) - \(err.message)")
                        .font(.system(size: 11))
                        .foregroundStyle(PADTheme.errorRed)
                        .lineLimit(1)
                }

                Button("Hide", action: onHide)
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .background(PADTheme.surfaceSecondary)

            Divider()

            switch activeTab {
            case .errors:
                if validationIssues.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(PADTheme.successGreen)
                        Text("No flow validation errors or warnings.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(validationIssues) { issue in
                        Button {
                            onSelectIssue(issue)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: issue.severity == .error ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(issue.severity == .error ? PADTheme.errorRed : PADTheme.warningAmber)
                                Text(issue.lineNumber.map { "\(issue.subflowName):\($0)" } ?? issue.subflowName)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(PADTheme.brandBlue)
                                    .frame(width: 96, alignment: .leading)
                                Text(issue.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }

            case .logs:
                if engine.logs.isEmpty {
                    Text("Run the flow to view execution logs.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(engine.logs) { entry in
                        Button {
                            onSelectLogEntry(entry)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(logColor(for: entry.severity))
                                    .frame(width: 7, height: 7)
                                Text(entry.timestamp, style: .time)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if let line = entry.stepIndex {
                                    Text("\(entry.subflowName):\(line)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(PADTheme.brandBlue)
                                        .frame(width: 85, alignment: .leading)
                                }
                                Text(entry.message)
                                    .font(.system(size: 11.5))
                                    .textSelection(.enabled)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
        }
    }

    private func logColor(for sev: LogSeverity) -> Color {
        switch sev {
        case .error: return PADTheme.errorRed
        case .warning: return PADTheme.warningAmber
        case .success: return PADTheme.successGreen
        case .action: return PADTheme.brandBlue
        case .info: return .secondary
        }
    }
}

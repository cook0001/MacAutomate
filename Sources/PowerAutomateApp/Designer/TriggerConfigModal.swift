import Carbon.HIToolbox
import PowerAutomateCore
import SwiftUI

struct TriggerConfigModal: View {
    @Binding var flow: FlowDocument
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var draftDescription: String = ""
    @State private var draftDelayMs: Int = 50
    @State private var shortcutText: String = ""
    @State private var keyCode: UInt32 = 0
    @State private var carbonModifiers: UInt32 = 0
    @State private var scheduleEnabled: Bool = false
    @State private var intervalMinutes: Int = 60
    @State private var watchEnabled: Bool = false
    @State private var watchPath: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Flow Properties & Triggers: \(flow.name)")
                .font(.headline)

            TextField("Description", text: $draftDescription)
                .textFieldStyle(.roundedBorder)

            Stepper("Execution delay between steps: \(draftDelayMs) ms", value: $draftDelayMs, in: 0...3000, step: 50)

            Divider()

            Text("Triggers").font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Global Keyboard Shortcut")
                    .font(.system(size: 12.5, weight: .medium))
                ShortcutRecorderControl(shortcutText: $shortcutText) { info in
                    keyCode = info.keyCode
                    carbonModifiers = info.carbonModifiers
                }
            }

            Toggle("Run on recurring schedule", isOn: $scheduleEnabled)
            if scheduleEnabled {
                Stepper("Every \(intervalMinutes) minute(s)", value: $intervalMinutes, in: 1...1440, step: 1)
                    .padding(.leading, 18)
            }

            Toggle("Trigger when new file added to folder", isOn: $watchEnabled)
            if watchEnabled {
                HStack(spacing: 6) {
                    TextField("Folder path (e.g. ~/Downloads)", text: $watchPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Browse...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            watchPath = url.path
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.leading, 18)
            }

            Spacer()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    flow.description = draftDescription
                    flow.executionDelayMs = draftDelayMs
                    let trimmed = shortcutText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolved = CapturedShortcutInfo.parse(display: trimmed)
                    let effectiveKeyCode = keyCode != 0 ? keyCode : (resolved?.keyCode ?? 0)
                    let effectiveMods = keyCode != 0 ? carbonModifiers : (resolved?.carbonModifiers ?? 0)
                    if !trimmed.isEmpty, effectiveKeyCode != 0 {
                        flow.trigger.hotkeyEnabled = true
                        flow.trigger.hotkeyKeyCode = effectiveKeyCode
                        flow.trigger.hotkeyModifiers = effectiveMods
                        flow.trigger.hotkeyDisplay = trimmed
                    } else {
                        flow.trigger.hotkeyEnabled = false
                        flow.trigger.hotkeyKeyCode = 0
                        flow.trigger.hotkeyModifiers = 0
                        flow.trigger.hotkeyDisplay = ""
                    }
                    flow.trigger.scheduleEnabled = scheduleEnabled
                    flow.trigger.scheduleIntervalMinutes = intervalMinutes
                    flow.trigger.watchFolderEnabled = watchEnabled
                    flow.trigger.watchFolderPath = watchPath
                    onSave()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 480, height: 420)
        .onAppear {
            draftDescription = flow.description
            draftDelayMs = flow.executionDelayMs
            shortcutText = flow.trigger.hotkeyEnabled ? flow.trigger.hotkeyDisplay : ""
            keyCode = flow.trigger.hotkeyKeyCode
            carbonModifiers = flow.trigger.hotkeyModifiers
            scheduleEnabled = flow.trigger.scheduleEnabled
            intervalMinutes = max(1, flow.trigger.scheduleIntervalMinutes)
            watchEnabled = flow.trigger.watchFolderEnabled
            watchPath = flow.trigger.watchFolderPath
        }
    }
}

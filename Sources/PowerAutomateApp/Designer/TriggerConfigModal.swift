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

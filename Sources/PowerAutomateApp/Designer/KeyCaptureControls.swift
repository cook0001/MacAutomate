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
import Carbon.HIToolbox
import PowerAutomateCore
import SwiftUI

struct CapturedShortcutInfo {
    var display: String
    var padToken: String
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static func from(event: NSEvent) -> CapturedShortcutInfo? {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let specialName = specialKeyName(for: event.keyCode)
        let rawChar = (event.charactersIgnoringModifiers ?? "").lowercased()

        // Ignore bare modifier presses
        let modifierOnlyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if modifierOnlyCodes.contains(event.keyCode) { return nil }

        let keyLabel: String
        let padKey: String
        if let s = specialName {
            keyLabel = s
            padKey = "{\(s)}"
        } else if !rawChar.isEmpty {
            keyLabel = rawChar.uppercased()
            padKey = rawChar
        } else {
            return nil
        }

        var parts: [String] = []
        var padPrefix = ""
        var carbonMods: UInt32 = 0

        if mods.contains(.command) {
            parts.append("Command")
            padPrefix += "{Command}"
            carbonMods |= UInt32(cmdKey)
        }
        if mods.contains(.control) {
            parts.append("Control")
            padPrefix += "{Control}"
            carbonMods |= UInt32(controlKey)
        }
        if mods.contains(.option) {
            parts.append("Option")
            padPrefix += "{Option}"
            carbonMods |= UInt32(optionKey)
        }
        if mods.contains(.shift) {
            parts.append("Shift")
            padPrefix += "{Shift}"
            carbonMods |= UInt32(shiftKey)
        }
        parts.append(keyLabel)

        return CapturedShortcutInfo(
            display: parts.joined(separator: "+"),
            padToken: padPrefix + padKey,
            keyCode: UInt32(event.keyCode),
            carbonModifiers: carbonMods
        )
    }

    static func parse(display raw: String) -> CapturedShortcutInfo? {
        let parts = raw.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        var carbonMods: UInt32 = 0
        var padPrefix = ""
        var keyName: String? = nil
        for part in parts {
            switch part.lowercased() {
            case "command", "cmd":
                carbonMods |= UInt32(cmdKey)
                padPrefix += "{Command}"
            case "control", "ctrl":
                carbonMods |= UInt32(controlKey)
                padPrefix += "{Control}"
            case "option", "alt":
                carbonMods |= UInt32(optionKey)
                padPrefix += "{Option}"
            case "shift":
                carbonMods |= UInt32(shiftKey)
                padPrefix += "{Shift}"
            default:
                keyName = part
            }
        }
        guard let keyName, let code = InputSynthesisService.keyCode(forName: keyName) else { return nil }
        return CapturedShortcutInfo(
            display: raw,
            padToken: padPrefix + (keyName.count == 1 ? keyName.lowercased() : "{\(keyName)}"),
            keyCode: UInt32(code),
            carbonModifiers: carbonMods
        )
    }

    private static func specialKeyName(for code: UInt16) -> String? {
        switch Int(code) {
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Space: return "Space"
        case kVK_Escape: return "Escape"
        case kVK_Delete: return "Backspace"
        case kVK_ForwardDelete: return "Delete"
        case kVK_UpArrow: return "Up"
        case kVK_DownArrow: return "Down"
        case kVK_LeftArrow: return "Left"
        case kVK_RightArrow: return "Right"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "PageUp"
        case kVK_PageDown: return "PageDown"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return nil
        }
    }
}

struct ShortcutRecorderControl: View {
    @Binding var shortcutText: String
    var onCaptured: ((CapturedShortcutInfo) -> Void)? = nil

    @State private var isRecording = false
    @State private var monitor: Any? = nil

    var body: some View {
        HStack(spacing: 6) {
            TextField("e.g. Command+Shift+4", text: $shortcutText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5, design: .monospaced))
                .onChange(of: shortcutText) { _, newValue in
                    if let parsed = CapturedShortcutInfo.parse(display: newValue) {
                        onCaptured?(parsed)
                    } else if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        onCaptured?(CapturedShortcutInfo(display: "", padToken: "", keyCode: 0, carbonModifiers: 0))
                    }
                }

            Button {
                if isRecording { stopRecording() } else { startRecording() }
            } label: {
                Label(isRecording ? "Press keys..." : "Record Shortcut", systemImage: isRecording ? "record.circle.fill" : "keyboard")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(isRecording ? PADTheme.errorRed : PADTheme.brandBlue)
            .controlSize(.small)

            if !shortcutText.isEmpty {
                Button {
                    shortcutText = ""
                    onCaptured?(CapturedShortcutInfo(display: "", padToken: "", keyCode: 0, carbonModifiers: 0))
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            if ev.keyCode == 53 && ev.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                stopRecording()
                return nil
            }
            if let info = CapturedShortcutInfo.from(event: ev) {
                shortcutText = info.display
                onCaptured?(info)
                stopRecording()
                return nil
            }
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        isRecording = false
    }
}

struct SendKeysBuilderBar: View {
    @Binding var textToSend: String
    @State private var isRecording = false
    @State private var monitor: Any? = nil

    private let quickTokens: [(label: String, token: String)] = [
        ("⌘ Cmd", "{Command}"),
        ("⌃ Ctrl", "{Control}"),
        ("⌥ Opt", "{Option}"),
        ("⇧ Shift", "{Shift}"),
        ("⏎ Return", "{Return}"),
        ("⇥ Tab", "{Tab}"),
        ("⎋ Esc", "{Escape}"),
        ("␣ Space", "{Space}"),
        ("⌫ Back", "{Backspace}"),
        ("⌦ Del", "{Delete}"),
        ("↑", "{Up}"),
        ("↓", "{Down}"),
        ("←", "{Left}"),
        ("→", "{Right}")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    if isRecording { stopRecording() } else { startRecording() }
                } label: {
                    Label(isRecording ? "Press key or shortcut..." : "Record Key / Shortcut", systemImage: isRecording ? "record.circle.fill" : "keyboard")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(isRecording ? PADTheme.errorRed : PADTheme.brandBlue)
                .controlSize(.small)

                Text("Click any token below to insert at end:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(quickTokens, id: \.token) { item in
                        Button(item.label) {
                            textToSend += item.token
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            if ev.keyCode == 53 && ev.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                stopRecording()
                return nil
            }
            if let info = CapturedShortcutInfo.from(event: ev) {
                textToSend += info.padToken
                stopRecording()
                return nil
            }
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        isRecording = false
    }
}

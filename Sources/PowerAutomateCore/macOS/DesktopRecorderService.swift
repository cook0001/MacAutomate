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
import CoreGraphics
import Foundation

public struct RecordedStepItem: Identifiable, Sendable {
    public var id = UUID()
    public var step: FlowStep
    public var capturedElement: PADUIElementRef?
    public var summary: String
    public var timestamp = Date()
}

@MainActor
public final class DesktopRecorderService: ObservableObject {
    @Published public private(set) var isRecording = false
    @Published public private(set) var isPaused = false
    @Published public private(set) var recordedItems: [RecordedStepItem] = []

    private var globalMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var pendingTextBuffer: String = ""
    private var lastTextTargetElement: PADUIElementRef?
    private var lastClickPoint: CGPoint?
    private var lastClickTime: Date?
    private var hudWindowNumber: Int?

    public init() {}

    deinit {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let k = globalKeyMonitor { NSEvent.removeMonitor(k) }
    }

    public func setHUDWindowNumber(_ num: Int?) {
        self.hudWindowNumber = num
    }

    public func startRecording() {
        stopRecording()
        recordedItems = []
        pendingTextBuffer = ""
        lastTextTargetElement = nil
        lastClickPoint = nil
        lastClickTime = nil
        isRecording = true
        isPaused = false

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            // Snapshot coordinates synchronously at click time so later pointer movement does not drift.
            let appKitPt = NSEvent.mouseLocation
            let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
            let cgPoint = CGPoint(x: appKitPt.x, y: primaryHeight - appKitPt.y)
            let isRight = event.type == .rightMouseDown
            let clickCount = event.clickCount
            Task { @MainActor in
                self?.handleMouseEvent(cgPoint: cgPoint, isRightClick: isRight, clickCount: clickCount)
            }
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let keyCode = event.keyCode
            let chars = event.characters
            let charsIgnoring = event.charactersIgnoringModifiers
            Task { @MainActor in
                self?.handleKeyEvent(mods: mods, keyCode: keyCode, chars: chars, charsIgnoringModifiers: charsIgnoring)
            }
        }
    }

    public func togglePause() {
        flushPendingText()
        isPaused.toggle()
    }

    public func stopRecording() {
        flushPendingText()
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let k = globalKeyMonitor { NSEvent.removeMonitor(k) }
        globalMouseMonitor = nil
        globalKeyMonitor = nil
        isRecording = false
        isPaused = false
    }

    public func removeItem(id: UUID) {
        recordedItems.removeAll { $0.id == id }
    }

    public func addManualComment(_ text: String) {
        flushPendingText()
        let step = FlowStep(actionId: "flow.comment", parameters: ["Text": text])
        recordedItems.append(RecordedStepItem(step: step, capturedElement: nil, summary: "// \(text)"))
    }

    public func addManualWait(seconds: String = "1") {
        flushPendingText()
        let step = FlowStep(actionId: "flow.wait", parameters: ["Duration": seconds])
        recordedItems.append(RecordedStepItem(step: step, capturedElement: nil, summary: "Wait \(seconds) seconds"))
    }

    private func handleMouseEvent(cgPoint: CGPoint, isRightClick: Bool, clickCount: Int) {
        guard isRecording, !isPaused else { return }
        flushPendingText()

        let clickType = isRightClick ? "Right click" : (clickCount >= 2 ? "Double click" : "Left click")
        let now = Date()

        // Collapse the second event of a double click into the preceding left-click step.
        if !isRightClick && clickCount == 2,
           let prevPt = lastClickPoint,
           let prevTime = lastClickTime,
           now.timeIntervalSince(prevTime) < 0.65,
           hypot(cgPoint.x - prevPt.x, cgPoint.y - prevPt.y) <= 8.0,
           var last = recordedItems.last,
           (last.step.actionId == "ui.click_element" || last.step.actionId == "mouse.click"),
           last.step.parameters["ClickType"] == "Left click" {
            last.step.parameters["ClickType"] = "Double click"
            last.summary = last.summary.replacingOccurrences(of: "Left click", with: "Double click")
            recordedItems[recordedItems.count - 1] = last
            lastClickTime = now
            return
        }

        lastClickPoint = cgPoint
        lastClickTime = now

        if let ax = AccessibilityService.inspectElement(at: cgPoint) {
            if ax.appBundleId == Bundle.main.bundleIdentifier && ax.windowTitle.contains("Recorder") {
                return
            }
            let el = ax.elementRef
            let roleLower = ax.role.lowercased()
            if roleLower.contains("textfield") || roleLower.contains("textarea") || roleLower.contains("searchfield") {
                lastTextTargetElement = el
            } else {
                lastTextTargetElement = nil
            }
            let step = FlowStep(
                actionId: "ui.click_element",
                parameters: [
                    "UIElementId": el.id.uuidString,
                    "ClickType": clickType
                ]
            )
            recordedItems.append(RecordedStepItem(
                step: step,
                capturedElement: el,
                summary: "\(clickType) '\(el.name)'"
            ))
        } else {
            lastTextTargetElement = nil
            let step = FlowStep(
                actionId: "mouse.click",
                parameters: [
                    "ClickType": clickType,
                    "ClickLocation": "At specific coordinates (X, Y)",
                    "X": "\(Int(cgPoint.x))",
                    "Y": "\(Int(cgPoint.y))"
                ]
            )
            recordedItems.append(RecordedStepItem(
                step: step,
                capturedElement: nil,
                summary: "\(clickType) at (\(Int(cgPoint.x)), \(Int(cgPoint.y)))"
            ))
        }
    }

    private func handleKeyEvent(
        mods: NSEvent.ModifierFlags,
        keyCode: UInt16,
        chars: String?,
        charsIgnoringModifiers: String?
    ) {
        guard isRecording, !isPaused else { return }

        if mods.contains(.command) || mods.contains(.control) || mods.contains(.option) {
            flushPendingText()
            var prefix = ""
            if mods.contains(.command) { prefix += "{Command}" }
            if mods.contains(.control) { prefix += "{Control}" }
            if mods.contains(.option) { prefix += "{Option}" }
            if mods.contains(.shift) { prefix += "{Shift}" }

            let keyToken: String
            if let special = Self.specialKeyToken(for: Int(keyCode)) {
                keyToken = special.token
            } else if let raw = charsIgnoringModifiers,
                      let scalar = raw.unicodeScalars.first,
                      Self.isPrintableScalar(scalar) {
                keyToken = String(scalar)
            } else {
                return
            }
            let seq = prefix + keyToken
            let step = FlowStep(actionId: "keyboard.send_keys", parameters: ["TextToSend": seq, "DelayBetweenKeysMs": "15"])
            recordedItems.append(RecordedStepItem(step: step, capturedElement: nil, summary: "Send keys \(seq)"))
            return
        }

        if Int(keyCode) == kVK_Delete {
            if !pendingTextBuffer.isEmpty {
                pendingTextBuffer.removeLast()
            } else {
                recordSpecialKey("{Backspace}", label: "Backspace")
            }
            return
        }

        if let special = Self.specialKeyToken(for: Int(keyCode)) {
            flushPendingText()
            if Int(keyCode) == kVK_Tab || Int(keyCode) == kVK_Return || Int(keyCode) == kVK_Escape {
                // Focus typically moves on Tab/Return/Escape; clear stale text target.
                lastTextTargetElement = nil
            }
            recordSpecialKey(special.token, label: special.label)
            return
        }

        if let chars, !chars.isEmpty, chars.unicodeScalars.allSatisfy(Self.isPrintableScalar) {
            pendingTextBuffer += chars
        }
    }

    private static func isPrintableScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v < 0x20 || v == 0x7F { return false }
        // Exclude macOS AppKit Private Use Area function/arrow key scalars (U+F700..U+F8FF).
        if (0xE000...0xF8FF).contains(v) { return false }
        return true
    }

    private static func specialKeyToken(for keyCode: Int) -> (token: String, label: String)? {
        switch keyCode {
        case kVK_Return, kVK_ANSI_KeypadEnter: return ("{Return}", "Return")
        case kVK_Tab: return ("{Tab}", "Tab")
        case kVK_Escape: return ("{Escape}", "Escape")
        case kVK_Delete: return ("{Backspace}", "Backspace")
        case kVK_ForwardDelete: return ("{Delete}", "Delete")
        case kVK_UpArrow: return ("{Up}", "Up")
        case kVK_DownArrow: return ("{Down}", "Down")
        case kVK_LeftArrow: return ("{Left}", "Left")
        case kVK_RightArrow: return ("{Right}", "Right")
        case kVK_Home: return ("{Home}", "Home")
        case kVK_End: return ("{End}", "End")
        case kVK_PageUp: return ("{PageUp}", "Page Up")
        case kVK_PageDown: return ("{PageDown}", "Page Down")
        case kVK_F1: return ("{F1}", "F1")
        case kVK_F2: return ("{F2}", "F2")
        case kVK_F3: return ("{F3}", "F3")
        case kVK_F4: return ("{F4}", "F4")
        case kVK_F5: return ("{F5}", "F5")
        case kVK_F6: return ("{F6}", "F6")
        case kVK_F7: return ("{F7}", "F7")
        case kVK_F8: return ("{F8}", "F8")
        case kVK_F9: return ("{F9}", "F9")
        case kVK_F10: return ("{F10}", "F10")
        case kVK_F11: return ("{F11}", "F11")
        case kVK_F12: return ("{F12}", "F12")
        default: return nil
        }
    }

    private func recordSpecialKey(_ token: String, label: String) {
        let step = FlowStep(actionId: "keyboard.send_keys", parameters: ["TextToSend": token, "DelayBetweenKeysMs": "15"])
        recordedItems.append(RecordedStepItem(step: step, capturedElement: nil, summary: "Press \(label)"))
    }

    private func flushPendingText() {
        guard !pendingTextBuffer.isEmpty else { return }
        let text = pendingTextBuffer
        pendingTextBuffer = ""
        if let el = lastTextTargetElement {
            let step = FlowStep(
                actionId: "ui.populate_text",
                parameters: [
                    "UIElementId": el.id.uuidString,
                    "Text": text,
                    "Mode": "Replace text"
                ]
            )
            recordedItems.append(RecordedStepItem(
                step: step,
                capturedElement: el,
                summary: "Type '\(text)' into '\(el.name)'"
            ))
        } else {
            let step = FlowStep(
                actionId: "keyboard.send_keys",
                parameters: ["TextToSend": text, "DelayBetweenKeysMs": "15"]
            )
            recordedItems.append(RecordedStepItem(
                step: step,
                capturedElement: nil,
                summary: "Type '\(text)'"
            ))
        }
    }
}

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
import CoreGraphics
import Foundation

public enum InputSynthesisService {
    public static func requireAccessibilityPermission() throws {
        guard PermissionsService.isAccessibilityGranted() else {
            throw FlowRuntimeError(
                "Accessibility permission is off. macOS blocks simulated mouse clicks and keystrokes until granted. Enable Mac Automate in System Settings -> Privacy & Security -> Accessibility (then quit and relaunch Mac Automate)."
            )
        }
    }

    public static func currentMouseLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    public static func moveMouse(to point: CGPoint, smooth: Bool) async {
        let source = CGEventSource(stateID: .hidSystemState)
        if !smooth {
            let ev = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
            ev?.post(tap: .cghidEventTap)
            return
        }
        let start = currentMouseLocation()
        let steps = 16
        for i in 1...steps {
            if Task.isCancelled { return }
            let t = CGFloat(i) / CGFloat(steps)
            let eased = t * t * (3 - 2 * t)
            let p = CGPoint(
                x: start.x + (point.x - start.x) * eased,
                y: start.y + (point.y - start.y) * eased
            )
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            do {
                try await Task.sleep(nanoseconds: 10_000_000)
            } catch {
                return
            }
        }
    }

    public static func sendMouseClick(type: String, at point: CGPoint? = nil) async {
        let target = point ?? currentMouseLocation()
        if point != nil {
            await moveMouse(to: target, smooth: false)
            do {
                try await Task.sleep(nanoseconds: 20_000_000)
            } catch {
                return
            }
        }
        let source = CGEventSource(stateID: .hidSystemState)
        switch type.lowercased() {
        case "right click":
            postClick(source: source, point: target, button: .right, down: .rightMouseDown, up: .rightMouseUp, clickCount: 1)
        case "middle click":
            postClick(source: source, point: target, button: .center, down: .otherMouseDown, up: .otherMouseUp, clickCount: 1)
        case "double click":
            postClick(source: source, point: target, button: .left, down: .leftMouseDown, up: .leftMouseUp, clickCount: 1)
            do {
                try await Task.sleep(nanoseconds: 40_000_000)
            } catch {
                return
            }
            postClick(source: source, point: target, button: .left, down: .leftMouseDown, up: .leftMouseUp, clickCount: 2)
        case "left button down":
            CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: target, mouseButton: .left)?.post(tap: .cghidEventTap)
        case "left button up":
            CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: target, mouseButton: .left)?.post(tap: .cghidEventTap)
        default:
            postClick(source: source, point: target, button: .left, down: .leftMouseDown, up: .leftMouseUp, clickCount: 1)
        }
    }

    private static func postClick(
        source: CGEventSource?,
        point: CGPoint,
        button: CGMouseButton,
        down: CGEventType,
        up: CGEventType,
        clickCount: Int64
    ) {
        let d = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: point, mouseButton: button)
        d?.setIntegerValueField(.mouseEventClickState, value: clickCount)
        d?.post(tap: .cghidEventTap)

        let u = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: point, mouseButton: button)
        u?.setIntegerValueField(.mouseEventClickState, value: clickCount)
        u?.post(tap: .cghidEventTap)
    }

    public static func scroll(direction: String, amount: Int32) {
        let source = CGEventSource(stateID: .hidSystemState)
        var dy: Int32 = 0
        var dx: Int32 = 0
        switch direction.lowercased() {
        case "up": dy = amount
        case "down": dy = -amount
        case "left": dx = amount
        case "right": dx = -amount
        default: dy = -amount
        }
        let ev = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)
        ev?.post(tap: .cghidEventTap)
    }

    internal enum PlannedKeyAction: Equatable {
        case key(CGKeyCode, CGEventFlags)
        case unicode(UInt16)
        case unicodePair(UInt16, UInt16)
    }

    internal static func buildKeyPlan(for sequence: String) -> [PlannedKeyAction] {
        let tokens = parseKeyTokens(sequence)
        var pendingFlags: CGEventFlags = []
        var actions: [PlannedKeyAction] = []

        for token in tokens {
            switch token {
            case .modifier(let flag):
                pendingFlags.insert(flag)
            case .specialKey(let keyCode):
                actions.append(.key(keyCode, pendingFlags))
                pendingFlags = []
            case .text(let str):
                let scalars = Array(str.unicodeScalars)
                var idx = 0
                if !pendingFlags.isEmpty, idx < scalars.count {
                    let first = scalars[idx]
                    if first.value == 0x0D && idx + 1 < scalars.count && scalars[idx + 1].value == 0x0A {
                        actions.append(.key(CGKeyCode(kVK_Return), pendingFlags))
                        idx += 2
                    } else if first.value == 0x0A || first.value == 0x0D {
                        actions.append(.key(CGKeyCode(kVK_Return), pendingFlags))
                        idx += 1
                    } else if first.value == 0x09 {
                        actions.append(.key(CGKeyCode(kVK_Tab), pendingFlags))
                        idx += 1
                    } else if let firstChar = Character(first).lowercased().first,
                              let code = asciiKeyCode(firstChar) {
                        actions.append(.key(code, pendingFlags))
                        idx += 1
                    }
                    pendingFlags = []
                } else {
                    pendingFlags = []
                }

                while idx < scalars.count {
                    let scalar = scalars[idx]
                    if scalar.value == 0x0D && idx + 1 < scalars.count && scalars[idx + 1].value == 0x0A {
                        actions.append(.key(CGKeyCode(kVK_Return), []))
                        idx += 2
                        continue
                    }
                    if scalar.value == 0x0A || scalar.value == 0x0D {
                        actions.append(.key(CGKeyCode(kVK_Return), []))
                    } else if scalar.value == 0x09 {
                        actions.append(.key(CGKeyCode(kVK_Tab), []))
                    } else {
                        let units = Array(scalar.utf16)
                        if units.count == 2 {
                            actions.append(.unicodePair(units[0], units[1]))
                        } else if let unit = units.first {
                            actions.append(.unicode(unit))
                        }
                    }
                    idx += 1
                }
            }
        }
        return actions
    }

    public static func sendKeys(_ sequence: String, delayMs: Int = 15) async {
        await executeKeyPlan(buildKeyPlan(for: sequence), delayMs: delayMs)
    }

    /// Types literal text without interpreting `{...}` special-key tokens.
    public static func typeLiteralText(_ text: String, delayMs: Int = 10) async {
        let scalars = Array(text.unicodeScalars)
        var actions: [PlannedKeyAction] = []
        var idx = 0
        while idx < scalars.count {
            let scalar = scalars[idx]
            if scalar.value == 0x0D && idx + 1 < scalars.count && scalars[idx + 1].value == 0x0A {
                actions.append(.key(CGKeyCode(kVK_Return), []))
                idx += 2
                continue
            }
            if scalar.value == 0x0A || scalar.value == 0x0D {
                actions.append(.key(CGKeyCode(kVK_Return), []))
            } else if scalar.value == 0x09 {
                actions.append(.key(CGKeyCode(kVK_Tab), []))
            } else {
                let units = Array(scalar.utf16)
                if units.count == 2 {
                    actions.append(.unicodePair(units[0], units[1]))
                } else if let unit = units.first {
                    actions.append(.unicode(unit))
                }
            }
            idx += 1
        }
        await executeKeyPlan(actions, delayMs: delayMs)
    }

    private static func executeKeyPlan(_ actions: [PlannedKeyAction], delayMs: Int) async {
        let keySource = CGEventSource(stateID: .hidSystemState)
        let unicodeSource = CGEventSource(stateID: .privateState)
        for action in actions {
            if Task.isCancelled { return }
            switch action {
            case .key(let code, let flags):
                postKeyCode(code, flags: flags, source: keySource)
            case .unicode(let codeUnit):
                postUnicodeUnits([codeUnit], source: unicodeSource)
            case .unicodePair(let high, let low):
                postUnicodeUnits([high, low], source: unicodeSource)
            }
            if delayMs > 0 {
                do {
                    try await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                } catch {
                    return
                }
            }
        }
    }

    public static func dragMouse(from start: CGPoint, to end: CGPoint, rightButton: Bool = false, durationMs: Int = 300) async {
        let source = CGEventSource(stateID: .hidSystemState)
        await moveMouse(to: start, smooth: false)
        do {
            try await Task.sleep(nanoseconds: 25_000_000)
        } catch {
            return
        }

        let btn: CGMouseButton = rightButton ? .right : .left
        let downType: CGEventType = rightButton ? .rightMouseDown : .leftMouseDown
        let dragType: CGEventType = rightButton ? .rightMouseDragged : .leftMouseDragged
        let upType: CGEventType = rightButton ? .rightMouseUp : .leftMouseUp

        CGEvent(mouseEventSource: source, mouseType: downType, mouseCursorPosition: start, mouseButton: btn)?.post(tap: .cghidEventTap)
        let steps = max(8, min(60, durationMs / 12))
        let stepNs = UInt64(max(5, durationMs / steps)) * 1_000_000
        var lastPoint = start
        for i in 1...steps {
            if Task.isCancelled { break }
            let t = CGFloat(i) / CGFloat(steps)
            let eased = t * t * (3 - 2 * t)
            let p = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
            lastPoint = p
            CGEvent(mouseEventSource: source, mouseType: dragType, mouseCursorPosition: p, mouseButton: btn)?.post(tap: .cghidEventTap)
            do {
                try await Task.sleep(nanoseconds: stepNs)
            } catch {
                break
            }
        }
        CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: lastPoint, mouseButton: btn)?.post(tap: .cghidEventTap)
    }

    public static func sendShortcut(_ shortcut: String, repeatCount: Int = 1) async {
        let source = CGEventSource(stateID: .hidSystemState)
        let parts = shortcut.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces).lowercased() }
        var flags: CGEventFlags = []
        var targetCode: CGKeyCode?
        for p in parts {
            if let mod = modifierMap[p] {
                flags.insert(mod)
            } else if let code = keyCode(forName: p) {
                targetCode = code
            }
        }
        guard let code = targetCode else { return }
        for _ in 0..<max(1, repeatCount) {
            if Task.isCancelled { return }
            postKeyCode(code, flags: flags, source: source)
            do {
                try await Task.sleep(nanoseconds: 35_000_000)
            } catch {
                return
            }
        }
    }

    public static func pressOrReleaseKey(name: String, press: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        let lower = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard let code = keyCode(forName: lower) else { return }
        if let modFlag = modifierMap[lower] {
            if let ev = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: press) {
                ev.type = .flagsChanged
                ev.flags = press ? modFlag : []
                ev.post(tap: .cghidEventTap)
            }
            return
        }
        CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: press)?.post(tap: .cghidEventTap)
    }

    public static func keyCode(forName raw: String) -> CGKeyCode? {
        let name = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if let special = specialKeyMap[name] { return special }
        if name.count == 1, let ch = name.first, let code = asciiKeyCode(ch) { return code }
        return nil
    }

    private static func postKeyCode(_ keyCode: CGKeyCode, flags: CGEventFlags, source: CGEventSource?) {
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)

        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }

    private static func postUnicodeUnits(_ units: [UInt16], source: CGEventSource?) {
        var buffer = units
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
        down?.flags = []
        down?.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: &buffer)
        down?.post(tap: .cghidEventTap)

        let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        up?.flags = []
        up?.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: &buffer)
        up?.post(tap: .cghidEventTap)
    }

    private enum KeyToken {
        case modifier(CGEventFlags)
        case specialKey(CGKeyCode)
        case text(String)
    }

    private static func parseKeyTokens(_ input: String) -> [KeyToken] {
        var result: [KeyToken] = []
        var buffer = ""
        var i = input.startIndex
        while i < input.endIndex {
            if input[i] == "{" {
                if !buffer.isEmpty {
                    result.append(.text(buffer))
                    buffer = ""
                }
                if let close = input[input.index(after: i)...].firstIndex(of: "}") {
                    let rawName = String(input[input.index(after: i)..<close])
                    let lower = rawName.lowercased()
                    if let mod = modifierMap[lower] {
                        result.append(.modifier(mod))
                    } else if let key = specialKeyMap[lower] {
                        result.append(.specialKey(key))
                    } else {
                        result.append(.text("{\(rawName)}"))
                    }
                    i = input.index(after: close)
                    continue
                }
            }
            buffer.append(input[i])
            i = input.index(after: i)
        }
        if !buffer.isEmpty {
            result.append(.text(buffer))
        }
        return result
    }

    private static let modifierMap: [String: CGEventFlags] = [
        "command": .maskCommand, "cmd": .maskCommand, "lwin": .maskCommand, "rwin": .maskCommand,
        "control": .maskControl, "ctrl": .maskControl,
        "option": .maskAlternate, "alt": .maskAlternate,
        "shift": .maskShift
    ]

    private static let specialKeyMap: [String: CGKeyCode] = [
        "return": CGKeyCode(kVK_Return), "enter": CGKeyCode(kVK_Return),
        "tab": CGKeyCode(kVK_Tab),
        "space": CGKeyCode(kVK_Space),
        "escape": CGKeyCode(kVK_Escape), "esc": CGKeyCode(kVK_Escape),
        "backspace": CGKeyCode(kVK_Delete), "back": CGKeyCode(kVK_Delete),
        "delete": CGKeyCode(kVK_ForwardDelete),
        "up": CGKeyCode(kVK_UpArrow), "down": CGKeyCode(kVK_DownArrow),
        "left": CGKeyCode(kVK_LeftArrow), "right": CGKeyCode(kVK_RightArrow),
        "home": CGKeyCode(kVK_Home), "end": CGKeyCode(kVK_End),
        "pageup": CGKeyCode(kVK_PageUp), "pagedown": CGKeyCode(kVK_PageDown),
        "command": CGKeyCode(kVK_Command), "shift": CGKeyCode(kVK_Shift),
        "option": CGKeyCode(kVK_Option), "control": CGKeyCode(kVK_Control),
        "f1": CGKeyCode(kVK_F1), "f2": CGKeyCode(kVK_F2), "f3": CGKeyCode(kVK_F3),
        "f4": CGKeyCode(kVK_F4), "f5": CGKeyCode(kVK_F5), "f6": CGKeyCode(kVK_F6),
        "f7": CGKeyCode(kVK_F7), "f8": CGKeyCode(kVK_F8), "f9": CGKeyCode(kVK_F9),
        "f10": CGKeyCode(kVK_F10), "f11": CGKeyCode(kVK_F11), "f12": CGKeyCode(kVK_F12)
    ]

    private static func asciiKeyCode(_ ch: Character) -> CGKeyCode? {
        let map: [Character: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
            "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
            "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
            "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
            "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
            "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket,
            "]": kVK_ANSI_RightBracket, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote,
            ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash,
            "`": kVK_ANSI_Grave, "\\": kVK_ANSI_Backslash, " ": kVK_Space
        ]
        return map[ch].map { CGKeyCode($0) }
    }
}

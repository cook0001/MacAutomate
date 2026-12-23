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
import Foundation

extension ActionExecutorRegistry {
    func registerMouseKeyboardUI() {
        // MARK: UI Automation
        register("ui.get_window") { step, ctx in
            let mode = try ctx.evalString(step, "FindMode")
            if mode == "Foreground window" {
                let info = await MainActor.run { AccessibilityService.foregroundWindowInfo() }
                ctx.setOutput(step, key: "WindowInfo", value: .object(info))
            } else {
                let title = try ctx.evalString(step, "WindowTitle")
                guard let found = AccessibilityService.findWindow(matching: title) else {
                    throw FlowRuntimeError("Window '\(title)' not found")
                }
                let frame = AccessibilityService.elementFrame(found.window) ?? .zero
                ctx.setOutput(step, key: "WindowInfo", value: .object([
                    "AppName": .text(found.app.localizedName ?? ""),
                    "Title": .text(found.title),
                    "X": .number(Double(frame.origin.x)),
                    "Y": .number(Double(frame.origin.y)),
                    "Width": .number(Double(frame.width)),
                    "Height": .number(Double(frame.height))
                ]))
            }
        }

        register("ui.focus_window") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            try AccessibilityService.setWindowState(query: title, state: "Normal")
        }

        register("ui.set_window_state") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            let state = try ctx.evalString(step, "State")
            try AccessibilityService.setWindowState(query: title, state: state)
        }

        register("ui.move_window") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            let x = try ctx.evalDouble(step, "X")
            let y = try ctx.evalDouble(step, "Y")
            try AccessibilityService.moveWindow(query: title, x: CGFloat(x), y: CGFloat(y))
        }

        register("ui.resize_window") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            let w = try ctx.evalDouble(step, "Width")
            let h = try ctx.evalDouble(step, "Height")
            try AccessibilityService.resizeWindow(query: title, width: CGFloat(w), height: CGFloat(h))
        }

        register("ui.wait_for_window") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            let waitOpen = (try ctx.evalString(step, "Event")) != "Close"
            let timeout = max(0.1, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                try Task.checkCancellation()
                let isOpen = AccessibilityService.findWindow(matching: title) != nil
                if isOpen == waitOpen { return }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for window '\(title)'")
        }

        register("ui.click_element") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let clickType = try ctx.evalString(step, "ClickType")
            let fallbackData = ref.fallbackImageAssetId.flatMap { id in ctx.flow.images.first(where: { $0.id == id })?.pngData }
            try await AccessibilityService.clickElement(ref, clickType: clickType, fallbackImageData: fallbackData, scope: ctx.scope)
        }

        register("ui.hover_element") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            try await AccessibilityService.hoverElement(ref, scope: ctx.scope)
        }

        register("ui.select_dropdown") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let option = try ctx.evalString(step, "Option")
            try await AccessibilityService.selectDropdown(ref, optionTitle: option, scope: ctx.scope)
        }

        register("ui.select_tab") { step, ctx in
            let window = try ctx.evalString(step, "WindowTitle")
            let tab = try ctx.evalString(step, "TabTitle")
            try AccessibilityService.selectTab(windowQuery: window, tabTitle: tab)
        }

        register("ui.populate_text") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let text = try ctx.evalString(step, "Text")
            let append = (try ctx.evalString(step, "Mode")) == "Append text"
            let fallbackData = ref.fallbackImageAssetId.flatMap { id in ctx.flow.images.first(where: { $0.id == id })?.pngData }
            try await AccessibilityService.populateElement(ref, text: text, append: append, fallbackImageData: fallbackData, scope: ctx.scope)
        }

        register("ui.wait_for_element") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let waitAppear = (try ctx.evalString(step, "Event")) != "Disappear"
            let timeout = max(0.2, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                try Task.checkCancellation()
                let present = AccessibilityService.resolveElement(ref, scope: ctx.scope) != nil
                if present == waitAppear { return }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for UI element '\(ref.name)'")
        }

        register("ui.select_menu") { step, ctx in
            let appName = try ctx.evalString(step, "AppName")
            let path = try ctx.evalString(step, "MenuPath")
            let parts = path.split(separator: ">").map { String($0).trimmingCharacters(in: .whitespaces) }
            try AccessibilityService.selectMenuOption(appName: appName, menuPath: parts)
        }

        register("ui.set_checkbox") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let checked = (try ctx.evalString(step, "State")) == "Checked"
            try AccessibilityService.setCheckbox(ref, checked: checked, scope: ctx.scope)
        }

        register("ui.get_element_details") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            let attr = try ctx.evalString(step, "AttributeName")
            let val = try AccessibilityService.getAttribute(ref, attribute: attr, scope: ctx.scope)
            ctx.setOutput(step, key: "AttributeValue", value: .text(val))
        }

        register("ui.extract_data") { step, ctx in
            let title = try ctx.evalString(step, "WindowTitle")
            let maxRows = max(1, try ctx.evalInt(step, "MaxRows"))
            let table = try AccessibilityService.extractWindowData(query: title, maxRows: maxRows)
            ctx.setOutput(step, key: "DataFromWindow", value: .dataTable(table))
        }

        register("ui.screenshot_element") { step, ctx in
            let ref = try ctx.resolveUIElement(step)
            guard let ax = AccessibilityService.resolveElement(ref, scope: ctx.scope),
                  let frame = AccessibilityService.elementFrame(ax) else {
                throw FlowRuntimeError("Could not resolve bounding box of '\(ref.name)'")
            }
            let snap = try await OCRAndVisionService.captureScreenPNGAsync(region: frame)
            let saveTo = try ctx.evalString(step, "SaveToFile")
            if !saveTo.isEmpty {
                let path = ProcessRunner.expandPath(saveTo)
                let url = URL(fileURLWithPath: path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try snap.data.write(to: url, options: .atomic)
                ctx.setOutput(step, key: "ElementImage", value: .file(PADFileInfo(fullName: path)))
            } else {
                ctx.setOutput(step, key: "ElementImage", value: .image(snap.data))
            }
        }

        // MARK: Mouse and Keyboard
        register("mouse.get_position") { step, ctx in
            let pt = await MainActor.run { InputSynthesisService.currentMouseLocation() }
            ctx.setOutput(step, key: "MousePositionX", value: .number(Double(pt.x)))
            ctx.setOutput(step, key: "MousePositionY", value: .number(Double(pt.y)))
        }

        register("mouse.move") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let x = try ctx.evalDouble(step, "X")
            let y = try ctx.evalDouble(step, "Y")
            let smooth = (try ctx.evalString(step, "MovementStyle")) == "Smooth"
            await InputSynthesisService.moveMouse(to: CGPoint(x: x, y: y), smooth: smooth)
        }

        register("mouse.move_to_image") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let asset = try ctx.resolveImageAsset(step)
            let tol = try ctx.evalDouble(step, "Tolerance")
            let res = try await OCRAndVisionService.findTemplateImageOnScreenAsync(templatePNG: asset.pngData, tolerance: tol)
            guard let pt = res.point else {
                let bestPct = Int((res.bestScore * 100).rounded())
                let reqPct = Int((res.threshold * 100).rounded())
                throw FlowRuntimeError("Image '\(asset.name)' not found on screen (best match \(bestPct)%, required \(reqPct)%)")
            }
            ctx.log(.info, "Matched image '\(asset.name)' at (\(Int(pt.x)), \(Int(pt.y))) [\(Int((res.bestScore * 100).rounded()))%]")
            await InputSynthesisService.moveMouse(to: pt, smooth: true)
            let clickAction = Self.normalizedClickAction(try ctx.evalString(step, "SendClick"))
            if clickAction != "Move only" {
                await InputSynthesisService.sendMouseClick(type: clickAction, at: pt)
            }
            ctx.setOutput(step, key: "FoundX", value: .number(Double(pt.x)))
            ctx.setOutput(step, key: "FoundY", value: .number(Double(pt.y)))
        }

        register("mouse.wait_for_image") { step, ctx in
            let asset = try ctx.resolveImageAsset(step)
            let waitAppear = (try ctx.evalString(step, "Event")) != "Disappear"
            let tol = try ctx.evalDouble(step, "Tolerance")
            let timeout = max(0.2, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            var lastBest = 0.0
            var reqThresh = OCRAndVisionService.normalizeMatchThreshold(tol)
            while Date() < deadline {
                try Task.checkCancellation()
                let res = try await OCRAndVisionService.findTemplateImageOnScreenAsync(templatePNG: asset.pngData, tolerance: tol)
                lastBest = max(lastBest, res.bestScore)
                reqThresh = res.threshold
                if waitAppear, let pt = res.point {
                    ctx.log(.info, "Image '\(asset.name)' appeared at (\(Int(pt.x)), \(Int(pt.y))) [\(Int((res.bestScore * 100).rounded()))%]")
                    ctx.setOutput(step, key: "FoundX", value: .number(Double(pt.x)))
                    ctx.setOutput(step, key: "FoundY", value: .number(Double(pt.y)))
                    return
                }
                if !waitAppear && res.point == nil {
                    ctx.setOutput(step, key: "FoundX", value: .number(0))
                    ctx.setOutput(step, key: "FoundY", value: .number(0))
                    return
                }
                try await Task.sleep(nanoseconds: 350_000_000)
            }
            let bestPct = Int((lastBest * 100).rounded())
            let reqPct = Int((reqThresh * 100).rounded())
            throw FlowRuntimeError("Timed out waiting for image '\(asset.name)' (best match \(bestPct)%, required \(reqPct)%)")
        }

        register("mouse.move_to_text") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let query = try ctx.evalString(step, "TextToFind")
            guard let hit = try await OCRAndVisionService.findTextOnScreenAsync(query) else {
                throw FlowRuntimeError("Text '\(query)' not found on screen via OCR")
            }
            await InputSynthesisService.moveMouse(to: hit.screenPoint, smooth: true)
            let clickAction = Self.normalizedClickAction(try ctx.evalString(step, "SendClick"))
            if clickAction != "Move only" {
                await InputSynthesisService.sendMouseClick(type: clickAction, at: hit.screenPoint)
            }
            ctx.setOutput(step, key: "FoundX", value: .number(Double(hit.screenPoint.x)))
            ctx.setOutput(step, key: "FoundY", value: .number(Double(hit.screenPoint.y)))
        }

        register("mouse.click") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let clickType = try ctx.evalString(step, "ClickType")
            let location = try ctx.evalString(step, "ClickLocation")
            let legacyMove = ctx.param(step, "MoveBeforeClick").lowercased() == "true"
            let useCoords = (!location.isEmpty && location != "At current mouse position") || legacyMove
            if useCoords {
                let x = try ctx.evalDouble(step, "X")
                let y = try ctx.evalDouble(step, "Y")
                await InputSynthesisService.sendMouseClick(type: clickType, at: CGPoint(x: x, y: y))
            } else {
                await InputSynthesisService.sendMouseClick(type: clickType, at: nil)
            }
        }

        register("mouse.drag") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let fx = try ctx.evalDouble(step, "FromX")
            let fy = try ctx.evalDouble(step, "FromY")
            let tx = try ctx.evalDouble(step, "ToX")
            let ty = try ctx.evalDouble(step, "ToY")
            let right = (try ctx.evalString(step, "Button")) == "Right button"
            let dur = max(50, try ctx.evalInt(step, "DurationMs"))
            await InputSynthesisService.dragMouse(from: CGPoint(x: fx, y: fy), to: CGPoint(x: tx, y: ty), rightButton: right, durationMs: dur)
        }

        register("mouse.scroll") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let dir = try ctx.evalString(step, "Direction")
            let amt = Int32(try ctx.evalInt(step, "Amount"))
            InputSynthesisService.scroll(direction: dir, amount: amt)
        }

        register("keyboard.send_keys") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let seq = try ctx.evalString(step, "TextToSend")
            let delayMs = max(0, try ctx.evalInt(step, "DelayBetweenKeysMs"))
            await InputSynthesisService.sendKeys(seq, delayMs: delayMs)
        }

        register("keyboard.send_shortcut") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let shortcut = try ctx.evalString(step, "Shortcut")
            let count = max(1, try ctx.evalInt(step, "RepeatCount"))
            await InputSynthesisService.sendShortcut(shortcut, repeatCount: count)
        }

        register("keyboard.press_release") { step, ctx in
            try InputSynthesisService.requireAccessibilityPermission()
            let key = try ctx.evalString(step, "Key")
            let press = (try ctx.evalString(step, "State")) == "Press"
            InputSynthesisService.pressOrReleaseKey(name: key, press: press)
        }

        register("keyboard.wait_for_shortcut") { step, ctx in
            let shortcut = try ctx.evalString(step, "Shortcut").lowercased()
            let timeout = try ctx.evalDouble(step, "TimeoutSeconds")
            let parts = shortcut.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
            let expectedMods = Set(parts.filter { ["command", "cmd", "shift", "option", "alt", "control", "ctrl"].contains($0) }.map {
                switch $0 {
                case "cmd": return "command"
                case "alt": return "option"
                case "ctrl": return "control"
                default: return $0
                }
            })
            let expectedKeyCodes = Set(parts.compactMap { p -> UInt16? in
                if ["command", "cmd", "shift", "option", "alt", "control", "ctrl"].contains(p) { return nil }
                return InputSynthesisService.keyCode(forName: p)
            })
            let deadline = timeout > 0 ? Date().addingTimeInterval(timeout) : Date.distantFuture

            final class HitFlag: @unchecked Sendable {
                private let lock = NSLock()
                private var _hit = false
                var hit: Bool {
                    get { lock.lock(); defer { lock.unlock() }; return _hit }
                    set { lock.lock(); _hit = newValue; lock.unlock() }
                }
            }
            let flag = HitFlag()
            let monitor = await MainActor.run {
                NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { ev in
                    var mods = Set<String>()
                    if ev.modifierFlags.contains(.command) { mods.insert("command") }
                    if ev.modifierFlags.contains(.shift) { mods.insert("shift") }
                    if ev.modifierFlags.contains(.option) { mods.insert("option") }
                    if ev.modifierFlags.contains(.control) { mods.insert("control") }
                    if expectedMods == mods && (expectedKeyCodes.isEmpty || expectedKeyCodes.contains(ev.keyCode)) {
                        flag.hit = true
                    }
                }
            }
            defer {
                if let m = monitor {
                    Task { @MainActor in NSEvent.removeMonitor(m) }
                }
            }
            while !flag.hit && Date() < deadline {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 80_000_000)
            }
            if !flag.hit {
                throw FlowRuntimeError("Timed out waiting for shortcut '\(shortcut)'")
            }
        }
    }

    private static func normalizedClickAction(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "yes", "left", "click": return "Left click"
        case "false", "no", "none": return "Move only"
        case "double": return "Double click"
        case "right": return "Right click"
        default: return raw
        }
    }
}

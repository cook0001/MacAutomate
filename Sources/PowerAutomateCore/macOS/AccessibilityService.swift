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
import ApplicationServices
import CoreGraphics
import Foundation

public struct AXInspectionResult: Sendable {
    public var frame: CGRect
    public var role: String
    public var title: String
    public var value: String
    public var identifier: String
    public var appName: String
    public var appBundleId: String?
    public var windowTitle: String
    public var elementRef: PADUIElementRef
}

public enum AccessibilityService {
    private static let messagingTimeoutSeconds: Float = 2.0

    public static func inspectElement(at screenPoint: CGPoint) -> AXInspectionResult? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, messagingTimeoutSeconds)

        var hit: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(screenPoint.x), Float(screenPoint.y), &hit)
        guard err == .success, let element = hit else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeoutSeconds)

        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let app = NSRunningApplication(processIdentifier: pid)
        let appName = app?.localizedName ?? "Unknown App"
        let bundleId = app?.bundleIdentifier

        let frame = elementFrame(element) ?? CGRect(x: screenPoint.x - 12, y: screenPoint.y - 12, width: 24, height: 24)
        let role = stringAttr(element, kAXRoleAttribute) ?? "AXUnknown"
        let title = stringAttr(element, kAXTitleAttribute) ?? stringAttr(element, kAXDescriptionAttribute) ?? ""
        let value = stringAttr(element, kAXValueAttribute) ?? ""
        let identifier = stringAttr(element, kAXIdentifierAttribute) ?? ""

        let chain = buildParentChain(element)
        var windowTitle = ""
        var selectorNodes: [SelectorNode] = []

        for nodeEl in chain {
            let nRole = stringAttr(nodeEl, kAXRoleAttribute) ?? "AXElement"
            let nTitle = stringAttr(nodeEl, kAXTitleAttribute) ?? ""
            let nId = stringAttr(nodeEl, kAXIdentifierAttribute) ?? ""
            let nDesc = stringAttr(nodeEl, kAXDescriptionAttribute) ?? ""
            let nSubrole = stringAttr(nodeEl, kAXSubroleAttribute) ?? ""

            if nRole == kAXWindowRole as String && windowTitle.isEmpty {
                windowTitle = nTitle
            }

            var attrs: [SelectorAttribute] = []
            if !nId.isEmpty { attrs.append(SelectorAttribute(name: "AXIdentifier", value: nId)) }
            if !nTitle.isEmpty { attrs.append(SelectorAttribute(name: "AXTitle", value: nTitle)) }
            if !nDesc.isEmpty && nDesc != nTitle {
                attrs.append(SelectorAttribute(name: "AXDescription", value: nDesc, isEnabled: attrs.isEmpty))
            }
            if !nSubrole.isEmpty {
                attrs.append(SelectorAttribute(name: "AXSubrole", value: nSubrole, isEnabled: false))
            }

            let isRelevant = nRole == kAXWindowRole as String
                || nodeEl == element
                || !nId.isEmpty
                || !nTitle.isEmpty
            if isRelevant {
                selectorNodes.append(SelectorNode(role: nRole, attributes: attrs))
            }
        }

        let displayLabel = !title.isEmpty ? title : (!identifier.isEmpty ? identifier : role.replacingOccurrences(of: "AX", with: ""))
        let elementName = "\(appName): \(displayLabel)"

        let ref = PADUIElementRef(
            name: elementName,
            appName: appName,
            appBundleId: bundleId,
            windowTitle: windowTitle,
            selector: selectorNodes,
            fallbackPoint: CGPoint(x: frame.midX, y: frame.midY)
        )

        return AXInspectionResult(
            frame: frame,
            role: role,
            title: title,
            value: value,
            identifier: identifier,
            appName: appName,
            appBundleId: bundleId,
            windowTitle: windowTitle,
            elementRef: ref
        )
    }

    public static func resolveElement(_ ref: PADUIElementRef, scope: VariableScope? = nil) -> AXUIElement? {
        let resolvedAppName: String
        if let scope, ref.appName.contains("%"),
           let eval = try? ExpressionEvaluator.evaluateString(ref.appName, scope: scope) {
            resolvedAppName = eval
        } else {
            resolvedAppName = ref.appName
        }

        guard AXIsProcessTrusted(), let app = findRunningApp(name: resolvedAppName, bundleId: ref.appBundleId) else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeoutSeconds)
        // Enable enhanced AX tree exposure for Chromium/Electron apps.
        _ = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

        let chains = ([ref.selector] + ref.alternateSelectors).filter { !$0.isEmpty }
        for chain in chains {
            let evaluatedChain = evaluateSelectorVariables(chain, scope: scope)
            var candidates: [AXUIElement] = [appElement]
            if let firstNode = evaluatedChain.first, firstNode.role == kAXWindowRole as String {
                let windows = childrenAttr(appElement, kAXWindowsAttribute)
                candidates = windows.filter { matches($0, node: firstNode) }
                if candidates.isEmpty { candidates = windows }
                if let hit = searchChain(roots: candidates, nodes: Array(evaluatedChain.dropFirst())) {
                    return hit
                }
            } else if let hit = searchChain(roots: candidates, nodes: evaluatedChain) {
                return hit
            }
        }
        return nil
    }

    public static func evaluateSelectorVariables(_ nodes: [SelectorNode], scope: VariableScope?) -> [SelectorNode] {
        guard let scope else { return nodes }
        return nodes.map { node in
            var copy = node
            copy.attributes = node.attributes.map { attr in
                guard attr.isEnabled, attr.value.contains("%"),
                      let evaluated = try? ExpressionEvaluator.evaluateString(attr.value, scope: scope) else {
                    return attr
                }
                var a = attr
                a.value = evaluated
                return a
            }
            return copy
        }
    }

    public static func elementFrame(_ element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let pVal = castAXValue(posVal),
              let sVal = castAXValue(sizeVal) else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(pVal, .cgPoint, &pt),
              AXValueGetValue(sVal, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    public static func clickElement(_ ref: PADUIElementRef, clickType: String, fallbackImageData: Data? = nil, scope: VariableScope? = nil) async throws {
        try InputSynthesisService.requireAccessibilityPermission()
        if let el = resolveElement(ref, scope: scope) {
            if clickType.lowercased() == "left click", AXUIElementPerformAction(el, kAXPressAction as CFString) == .success {
                return
            }
            if let frame = elementFrame(el) {
                await InputSynthesisService.sendMouseClick(type: clickType, at: CGPoint(x: frame.midX, y: frame.midY))
                return
            }
        }
        if let ocrText = ref.fallbackOCRText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ocrText.isEmpty,
           let hit = try await OCRAndVisionService.findTextOnScreenAsync(ocrText) {
            await InputSynthesisService.sendMouseClick(type: clickType, at: hit.screenPoint)
            return
        }
        if let imgData = fallbackImageData {
            let match = try await OCRAndVisionService.findTemplateImageOnScreenAsync(templatePNG: imgData, tolerance: 0.85)
            if let pt = match.point {
                await InputSynthesisService.sendMouseClick(type: clickType, at: pt)
                return
            }
        }
        if let pt = ref.fallbackPoint {
            await InputSynthesisService.sendMouseClick(type: clickType, at: pt)
            return
        }
        throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "UI element '\(ref.name)' not found on screen"])
    }

    public static func hoverElement(_ ref: PADUIElementRef, scope: VariableScope? = nil) async throws {
        try InputSynthesisService.requireAccessibilityPermission()
        if let el = resolveElement(ref, scope: scope), let frame = elementFrame(el) {
            await InputSynthesisService.moveMouse(to: CGPoint(x: frame.midX, y: frame.midY), smooth: true)
            return
        }
        if let pt = ref.fallbackPoint {
            await InputSynthesisService.moveMouse(to: pt, smooth: true)
            return
        }
        throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "UI element '\(ref.name)' not found on screen"])
    }

    public static func selectDropdown(_ ref: PADUIElementRef, optionTitle: String, scope: VariableScope? = nil) async throws {
        try InputSynthesisService.requireAccessibilityPermission()
        guard let el = resolveElement(ref, scope: scope) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Dropdown '\(ref.name)' not found"])
        }
        _ = AXUIElementPerformAction(el, kAXShowMenuAction as CFString)
        if AXUIElementPerformAction(el, kAXPressAction as CFString) != .success, let frame = elementFrame(el) {
            await InputSynthesisService.sendMouseClick(type: "Left click", at: CGPoint(x: frame.midX, y: frame.midY))
        }
        try await Task.sleep(nanoseconds: 180_000_000)
        for child in childrenAttr(el, kAXChildrenAttribute) {
            if let item = findChildByTitle(in: child, title: optionTitle) {
                if AXUIElementPerformAction(item, kAXPressAction as CFString) == .success {
                    return
                }
            }
            if let t = stringAttr(child, kAXTitleAttribute), t.caseInsensitiveCompare(optionTitle) == .orderedSame {
                if AXUIElementPerformAction(child, kAXPressAction as CFString) == .success {
                    return
                }
            }
        }
        throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Option '\(optionTitle)' not found in '\(ref.name)'"])
    }

    public static func selectTab(windowQuery: String, tabTitle: String) throws {
        guard let found = findWindow(matching: windowQuery) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Window '\(windowQuery)' not found"])
        }
        found.app.activate()
        var queue: [AXUIElement] = [found.window]
        var head = 0
        while head < queue.count && head < 1500 {
            let current = queue[head]
            head += 1
            let role = stringAttr(current, kAXRoleAttribute) ?? ""
            if role == kAXRadioButtonRole as String || role == "AXTab" {
                let title = stringAttr(current, kAXTitleAttribute) ?? stringAttr(current, kAXDescriptionAttribute) ?? ""
                if title.localizedCaseInsensitiveContains(tabTitle) {
                    if AXUIElementPerformAction(current, kAXPressAction as CFString) == .success {
                        return
                    }
                }
            }
            queue.append(contentsOf: childrenAttr(current, kAXChildrenAttribute))
        }
        throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Tab '\(tabTitle)' not found in '\(windowQuery)'"])
    }

    public static func populateElement(_ ref: PADUIElementRef, text: String, append: Bool, fallbackImageData: Data? = nil, scope: VariableScope? = nil) async throws {
        try InputSynthesisService.requireAccessibilityPermission()
        if let el = resolveElement(ref, scope: scope) {
            _ = AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            let current = append ? (stringAttr(el, kAXValueAttribute) ?? "") : ""
            let newValue = current + text
            let err = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, newValue as CFTypeRef)
            if err != .success {
                if let frame = elementFrame(el) {
                    if let app = findRunningApp(name: ref.appName, bundleId: ref.appBundleId) {
                        app.activate()
                    }
                    await InputSynthesisService.sendMouseClick(type: "Left click", at: CGPoint(x: frame.midX, y: frame.midY))
                    if !append {
                        await InputSynthesisService.sendKeys("{Command}a")
                    }
                    await InputSynthesisService.typeLiteralText(text)
                } else {
                    throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to populate '\(ref.name)'"])
                }
            }
            return
        }

        var targetPoint: CGPoint?
        if let ocrText = ref.fallbackOCRText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ocrText.isEmpty,
           let hit = try await OCRAndVisionService.findTextOnScreenAsync(ocrText) {
            targetPoint = hit.screenPoint
        } else if let imgData = fallbackImageData {
            let match = try await OCRAndVisionService.findTemplateImageOnScreenAsync(templatePNG: imgData, tolerance: 0.85)
            targetPoint = match.point
        }

        guard let pt = targetPoint else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "UI element '\(ref.name)' not found"])
        }
        if let app = findRunningApp(name: ref.appName, bundleId: ref.appBundleId) {
            app.activate()
        }
        await InputSynthesisService.sendMouseClick(type: "Left click", at: pt)
        if !append {
            await InputSynthesisService.sendKeys("{Command}a")
        }
        await InputSynthesisService.typeLiteralText(text)
    }

    public static func setCheckbox(_ ref: PADUIElementRef, checked: Bool, scope: VariableScope? = nil) throws {
        guard let el = resolveElement(ref, scope: scope) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Checkbox '\(ref.name)' not found"])
        }
        let current = intAttr(el, kAXValueAttribute) ?? 0
        let target = checked ? 1 : 0
        if current != target {
            let pressErr = AXUIElementPerformAction(el, kAXPressAction as CFString)
            if pressErr != .success {
                let setErr = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, NSNumber(value: target))
                if setErr != .success {
                    throw NSError(
                        domain: "AccessibilityService",
                        code: Int(setErr.rawValue),
                        userInfo: [NSLocalizedDescriptionKey: "Failed to set checkbox '\(ref.name)' (AXError \(setErr.rawValue))"]
                    )
                }
            }
        }
    }

    public static func getAttribute(_ ref: PADUIElementRef, attribute: String, scope: VariableScope? = nil) throws -> String {
        guard let el = resolveElement(ref, scope: scope) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "UI element '\(ref.name)' not found"])
        }
        if attribute.lowercased() == "frame", let r = elementFrame(el) {
            return "\(Int(r.origin.x)),\(Int(r.origin.y)),\(Int(r.size.width)),\(Int(r.size.height))"
        }
        return stringAttr(el, attribute) ?? ""
    }

    public static func selectMenuOption(appName: String, menuPath: [String]) throws {
        guard !menuPath.isEmpty else {
            throw NSError(domain: "AccessibilityService", code: 400, userInfo: [NSLocalizedDescriptionKey: "Menu path cannot be empty"])
        }
        guard let app = findRunningApp(name: appName, bundleId: nil) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Application '\(appName)' is not running"])
        }
        app.activate()
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, messagingTimeoutSeconds)

        var menuBar: AXUIElement?
        for _ in 0..<6 {
            var menuBarRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
               let bar = castAXUIElement(menuBarRef) {
                menuBar = bar
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard let bar = menuBar else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Menu bar unavailable for '\(appName)'"])
        }

        var current: AXUIElement = bar
        for (idx, segment) in menuPath.enumerated() {
            let targetName = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let next = findChildByTitle(in: current, title: targetName) else {
                throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Menu item '\(targetName)' not found"])
            }
            let isLast = idx == menuPath.count - 1
            if isLast {
                current = next
            } else {
                let children = childrenAttr(next, kAXChildrenAttribute)
                if let submenu = children.first(where: { stringAttr($0, kAXRoleAttribute) == kAXMenuRole as String }) {
                    current = submenu
                } else {
                    current = next
                }
            }
        }
        let err = AXUIElementPerformAction(current, kAXPressAction as CFString)
        if err != .success {
            throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Could not trigger menu item (AXError \(err.rawValue))"])
        }
    }

    // MARK: - Window Operations

    public static func findWindow(matching query: String) -> (app: NSRunningApplication, window: AXUIElement, title: String)? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appEl, messagingTimeoutSeconds)
            let windows = childrenAttr(appEl, kAXWindowsAttribute)
            let appTitle = app.localizedName ?? ""
            for win in windows {
                let winTitle = stringAttr(win, kAXTitleAttribute) ?? ""
                if q.isEmpty || appTitle.localizedCaseInsensitiveContains(q) || winTitle.localizedCaseInsensitiveContains(q) {
                    return (app, win, winTitle.isEmpty ? appTitle : winTitle)
                }
            }
        }
        return nil
    }

    public static func foregroundWindowInfo() -> [String: PADValue] {
        guard let front = NSWorkspace.shared.frontmostApplication else { return [:] }
        let appEl = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, messagingTimeoutSeconds)
        var winRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef)
        let axWin = status == .success ? castAXUIElement(winRef) : nil
        let title = axWin.flatMap { stringAttr($0, kAXTitleAttribute) } ?? ""
        let frame = axWin.flatMap { elementFrame($0) } ?? .zero
        return [
            "AppName": .text(front.localizedName ?? ""),
            "BundleId": .text(front.bundleIdentifier ?? ""),
            "Title": .text(title),
            "X": .number(Double(frame.origin.x)),
            "Y": .number(Double(frame.origin.y)),
            "Width": .number(Double(frame.size.width)),
            "Height": .number(Double(frame.size.height))
        ]
    }

    public static func setWindowState(query: String, state: String) throws {
        guard let found = findWindow(matching: query) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Window matching '\(query)' not found"])
        }
        switch state.lowercased() {
        case "minimized":
            let err = AXUIElementSetAttributeValue(found.window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            if err != .success {
                throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to minimize window (AXError \(err.rawValue))"])
            }
        case "normal":
            _ = AXUIElementSetAttributeValue(found.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            found.app.activate()
            _ = AXUIElementPerformAction(found.window, kAXRaiseAction as CFString)
        case "maximized":
            found.app.activate()
            if let zoomBtn = attrElement(found.window, kAXZoomButtonAttribute),
               AXUIElementPerformAction(zoomBtn, kAXPressAction as CFString) == .success {
                return
            }
            let targetVisibleCG = visibleRectInCGCoordinates(forWindow: found.window)
            var origin = targetVisibleCG.origin
            var size = targetVisibleCG.size
            if let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) {
                let pErr = AXUIElementSetAttributeValue(found.window, kAXPositionAttribute as CFString, p)
                let sErr = AXUIElementSetAttributeValue(found.window, kAXSizeAttribute as CFString, s)
                if pErr != .success && sErr != .success {
                    throw NSError(domain: "AccessibilityService", code: Int(pErr.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to maximize window"])
                }
            }
        case "close":
            guard let closeBtn = attrElement(found.window, kAXCloseButtonAttribute) else {
                throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Close button not available for window '\(found.title)'"])
            }
            let err = AXUIElementPerformAction(closeBtn, kAXPressAction as CFString)
            if err != .success {
                throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to close window (AXError \(err.rawValue))"])
            }
        default:
            found.app.activate()
        }
    }

    public static func moveWindow(query: String, x: CGFloat, y: CGFloat) throws {
        guard let found = findWindow(matching: query) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Window matching '\(query)' not found"])
        }
        var pt = CGPoint(x: x, y: y)
        guard let val = AXValueCreate(.cgPoint, &pt) else { return }
        let err = AXUIElementSetAttributeValue(found.window, kAXPositionAttribute as CFString, val)
        if err != .success {
            throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to move window '\(found.title)' (AXError \(err.rawValue))"])
        }
    }

    public static func resizeWindow(query: String, width: CGFloat, height: CGFloat) throws {
        guard let found = findWindow(matching: query) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Window matching '\(query)' not found"])
        }
        var sz = CGSize(width: width, height: height)
        guard let val = AXValueCreate(.cgSize, &sz) else { return }
        let err = AXUIElementSetAttributeValue(found.window, kAXSizeAttribute as CFString, val)
        if err != .success {
            throw NSError(domain: "AccessibilityService", code: Int(err.rawValue), userInfo: [NSLocalizedDescriptionKey: "Failed to resize window '\(found.title)' (AXError \(err.rawValue))"])
        }
    }

    public static func extractWindowData(query: String, maxRows: Int) throws -> PADDataTable {
        guard let found = findWindow(matching: query) else {
            throw NSError(domain: "AccessibilityService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Window matching '\(query)' not found"])
        }
        var rows: [[PADValue]] = []
        var queue: [AXUIElement] = [found.window]
        var head = 0
        while head < queue.count && rows.count < maxRows && head < 800 {
            let current = queue[head]
            head += 1
            let role = stringAttr(current, kAXRoleAttribute) ?? ""
            let title = stringAttr(current, kAXTitleAttribute) ?? ""
            let value = stringAttr(current, kAXValueAttribute) ?? ""
            let desc = stringAttr(current, kAXDescriptionAttribute) ?? ""
            if !title.isEmpty || !value.isEmpty || !desc.isEmpty {
                rows.append([.text(role), .text(title), .text(value), .text(desc)])
            }
            queue.append(contentsOf: childrenAttr(current, kAXChildrenAttribute))
        }
        return PADDataTable(columns: ["Role", "Title", "Value", "Description"], rows: rows)
    }

    // MARK: - Private AX Helpers

    private static func visibleRectInCGCoordinates(forWindow window: AXUIElement) -> CGRect {
        let primaryBounds = CGDisplayBounds(CGMainDisplayID())
        let primaryHeight = primaryBounds.height
        let winFrame = elementFrame(window)
        let centerCG = winFrame.map { CGPoint(x: $0.midX, y: $0.midY) }

        let resolveOnMain: () -> CGRect = {
            let screens = NSScreen.screens
            let matchedScreen: NSScreen?
            if let centerCG {
                let centerAppKit = CGPoint(x: centerCG.x, y: primaryHeight - centerCG.y)
                matchedScreen = screens.first { $0.frame.contains(centerAppKit) } ?? NSScreen.main ?? screens.first
            } else {
                matchedScreen = NSScreen.main ?? screens.first
            }
            guard let vis = matchedScreen?.visibleFrame else {
                return primaryBounds
            }
            let cgY = primaryHeight - (vis.origin.y + vis.size.height)
            return CGRect(x: vis.origin.x, y: cgY, width: vis.size.width, height: vis.size.height)
        }

        if Thread.isMainThread {
            return resolveOnMain()
        }
        return DispatchQueue.main.sync(execute: resolveOnMain)
    }

    private static func findRunningApp(name: String, bundleId: String?) -> NSRunningApplication? {
        if let bid = bundleId, !bid.isEmpty,
           let match = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bid }) {
            return match
        }
        return NSWorkspace.shared.runningApplications.first {
            ($0.localizedName ?? "").localizedCaseInsensitiveContains(name)
        }
    }

    private static func searchChain(roots: [AXUIElement], nodes: [SelectorNode]) -> AXUIElement? {
        guard let first = nodes.first else { return roots.first }
        let rest = Array(nodes.dropFirst())
        for root in roots {
            let candidates = findDescendants(in: root, matching: first, maxDepth: 20, maxVisited: 2000)
            if rest.isEmpty {
                if let match = candidates.first { return match }
                continue
            }
            for candidate in candidates {
                let childRoots = childrenAttr(candidate, kAXChildrenAttribute)
                if let deeper = searchChain(roots: childRoots, nodes: rest) {
                    return deeper
                }
            }
        }
        return nil
    }

    private static func findDescendants(
        in root: AXUIElement,
        matching node: SelectorNode,
        maxDepth: Int,
        maxVisited: Int
    ) -> [AXUIElement] {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var head = 0
        var matched: [AXUIElement] = []
        let targetOrdinal = node.ordinal.map { max(1, $0) }

        while head < queue.count && head < maxVisited {
            let (el, depth) = queue[head]
            head += 1
            if matches(el, node: node) {
                matched.append(el)
                if let targetOrdinal, matched.count == targetOrdinal {
                    return [el]
                }
            }
            if depth < maxDepth {
                for child in childrenAttr(el, kAXChildrenAttribute) {
                    queue.append((child, depth + 1))
                }
            }
        }
        if let targetOrdinal {
            return matched.count >= targetOrdinal ? [matched[targetOrdinal - 1]] : []
        }
        return matched
    }

    private static func matches(_ element: AXUIElement, node: SelectorNode) -> Bool {
        let role = stringAttr(element, kAXRoleAttribute) ?? ""
        guard role == node.role else { return false }
        for attr in node.attributes where attr.isEnabled {
            let actual = stringAttr(element, attr.name)
            if !attr.op.matches(actual, against: attr.value) {
                return false
            }
        }
        return true
    }

    private static func findChildByTitle(in parent: AXUIElement, title: String) -> AXUIElement? {
        for child in childrenAttr(parent, kAXChildrenAttribute) {
            if let t = stringAttr(child, kAXTitleAttribute), t.caseInsensitiveCompare(title) == .orderedSame {
                return child
            }
        }
        return nil
    }

    private static func buildParentChain(_ element: AXUIElement) -> [AXUIElement] {
        var chain: [AXUIElement] = [element]
        var current = element
        for _ in 0..<32 {
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                  let axParent = castAXUIElement(parentRef) else { break }
            let role = stringAttr(axParent, kAXRoleAttribute) ?? ""
            if role == kAXApplicationRole as String { break }
            chain.append(axParent)
            current = axParent
        }
        return chain.reversed()
    }

    private static func castAXUIElement(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(ref, to: AXUIElement.self)
    }

    private static func castAXValue(_ ref: CFTypeRef?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(ref, to: AXValue.self)
    }

    private static func stringAttr(_ element: AXUIElement, _ attr: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success, let val = ref else {
            return nil
        }
        if let s = val as? String { return s }
        if let n = val as? NSNumber { return n.stringValue }
        return nil
    }

    private static func intAttr(_ element: AXUIElement, _ attr: String) -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success, let n = ref as? NSNumber else {
            return nil
        }
        return n.intValue
    }

    private static func attrElement(_ element: AXUIElement, _ attr: String) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success else {
            return nil
        }
        return castAXUIElement(ref)
    }

    private static func childrenAttr(_ element: AXUIElement, _ attr: String) -> [AXUIElement] {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success,
              let arr = ref as? [AXUIElement] else {
            return []
        }
        return arr
    }
}

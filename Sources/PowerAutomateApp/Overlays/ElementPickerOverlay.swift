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
import CoreGraphics
import PowerAutomateCore
import SwiftUI

@MainActor
final class ElementPickerOverlayController {
    static let shared = ElementPickerOverlayController()

    private var overlayWindow: NSWindow?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var moveMonitor: Any?
    private var localMoveMonitor: Any?
    private var localKeyMonitor: Any?
    private var hoverTask: Task<Void, Never>?
    private var lastHoverTime: CFAbsoluteTime = 0
    private var swallowNextMouseUp = false
    private var model = ElementPickerOverlayModel()
    private var onCaptured: ((PADUIElementRef) -> Void)?
    private var onCancel: (() -> Void)?

    private init() {}

    func beginPicking(onCaptured: @escaping (PADUIElementRef) -> Void, onCancel: @escaping () -> Void) {
        stop()
        let mousePt = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mousePt) }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        self.onCaptured = onCaptured
        self.onCancel = onCancel
        model.currentResult = nil
        model.axTrusted = PermissionsService.isAccessibilityGranted(promptIfNeeded: true)
        model.screenFrame = screen.frame
        model.primaryScreenHeight = CGDisplayBounds(CGMainDisplayID()).height

        let tapInstalled = model.axTrusted && installEventTap()

        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        win.backgroundColor = .clear
        win.isOpaque = false
        win.hasShadow = false
        win.level = .screenSaver
        // When the event tap is active, clicks are suppressed at CGEventTap before reaching other apps.
        // Without a tap (e.g. Accessibility off), keep the window interactive so Cancel is clickable and clicks do not pass through.
        win.ignoresMouseEvents = tapInstalled
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.contentView = NSHostingView(rootView: ElementPickerOverlayView(
            model: model,
            showCancelButton: !tapInstalled,
            onCancel: { [weak self] in self?.cancelPicking() }
        ))
        win.orderFrontRegardless()
        if !tapInstalled {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        self.overlayWindow = win

        moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor in self?.scheduleHoverUpdate() }
        }
        localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] ev in
            Task { @MainActor in self?.scheduleHoverUpdate() }
            return ev
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            if ev.keyCode == 53 {
                Task { @MainActor in self?.cancelPicking() }
                return nil
            }
            return ev
        }
        scheduleHoverUpdate(force: true)
    }

    func stop() {
        hoverTask?.cancel()
        hoverTask = nil
        swallowNextMouseUp = false
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        for monitor in [moveMonitor, localMoveMonitor, localKeyMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        moveMonitor = nil
        localMoveMonitor = nil
        localKeyMonitor = nil
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        model.currentResult = nil
        onCaptured = nil
        onCancel = nil
    }

    private func installEventTap() -> Bool {
        let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<ElementPickerOverlayController>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated {
                controller.handleTappedEvent(type: type, event: event)
            }
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    private func handleTappedEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 53 { // Escape
                Task { @MainActor [weak self] in self?.cancelPicking() }
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseDown {
            swallowNextMouseUp = true
            let clickPoint = event.location
            Task { @MainActor [weak self] in self?.capture(at: clickPoint) }
            // Suppress click so buttons in target apps are not accidentally activated.
            return nil
        }
        if type == .leftMouseUp && swallowNextMouseUp {
            swallowNextMouseUp = false
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func cancelPicking() {
        let cb = onCancel
        stop()
        cb?()
    }

    private func scheduleHoverUpdate(force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastHoverTime) < 0.035 { return }
        lastHoverTime = now

        let appKitPt = NSEvent.mouseLocation
        if let hoveredScreen = NSScreen.screens.first(where: { $0.frame.contains(appKitPt) }),
           hoveredScreen.frame != model.screenFrame {
            model.screenFrame = hoveredScreen.frame
            overlayWindow?.setFrame(hoveredScreen.frame, display: true)
        }
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        model.primaryScreenHeight = primaryHeight
        let cgPt = CGPoint(x: appKitPt.x, y: primaryHeight - appKitPt.y)
        model.cursorCGPoint = cgPt

        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            let inspected = await Task.detached(priority: .userInitiated) {
                AccessibilityService.inspectElement(at: cgPt)
            }.value
            guard !Task.isCancelled, let self, self.overlayWindow != nil else { return }
            self.model.currentResult = inspected
        }
    }

    private func capture(at clickPoint: CGPoint) {
        let callback = onCaptured
        let cancelCb = onCancel
        let fallbackResult = model.currentResult
        stop()
        Task.detached(priority: .userInitiated) {
            let fresh = AccessibilityService.inspectElement(at: clickPoint) ?? fallbackResult
            var captured = fresh?.elementRef
            if let r = fresh?.frame, r.width >= 6, r.height >= 6, r.width <= 1200, r.height <= 800 {
                let padded = r.insetBy(dx: -4, dy: -4)
                if let snap = try? await OCRAndVisionService.captureScreenPNGAsync(region: padded) {
                    captured?.previewPNG = snap.data
                }
            }
            let finalElement = captured
            await MainActor.run {
                if let el = finalElement {
                    callback?(el)
                } else {
                    cancelCb?()
                }
            }
        }
    }
}

@MainActor
final class ElementPickerOverlayModel: ObservableObject {
    @Published var currentResult: AXInspectionResult?
    @Published var cursorCGPoint: CGPoint = .zero
    @Published var axTrusted: Bool = true
    var screenFrame: CGRect = .zero
    var primaryScreenHeight: CGFloat = 900
}

private struct ElementPickerOverlayView: View {
    @ObservedObject var model: ElementPickerOverlayModel
    let showCancelButton: Bool
    let onCancel: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.03)

            if let res = model.currentResult {
                let r = res.frame
                let offsetY = model.primaryScreenHeight - model.screenFrame.maxY
                Rectangle()
                    .stroke(PADTheme.brandBlue, lineWidth: 2.5)
                    .background(PADTheme.brandBlue.opacity(0.12))
                    .frame(width: max(8, r.width), height: max(8, r.height))
                    .position(x: r.midX - model.screenFrame.minX, y: r.midY - offsetY)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "scope")
                        .foregroundStyle(PADTheme.brandBlue)
                    Text("Click any UI element to capture selector  •  Press Esc to cancel")
                        .font(.system(size: 12, weight: .semibold))
                    if showCancelButton {
                        Button("Cancel", action: onCancel)
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                if !model.axTrusted {
                    Text("Accessibility permission required to inspect elements across other apps.")
                        .font(.system(size: 11))
                        .foregroundStyle(PADTheme.errorRed)
                } else if let res = model.currentResult {
                    HStack(spacing: 10) {
                        Text(res.appName).fontWeight(.bold)
                        Text(res.role).foregroundStyle(.secondary)
                        if !res.title.isEmpty { Text("\"\(res.title)\"").foregroundStyle(PADTheme.brandBlue) }
                        if !res.identifier.isEmpty { Text("#\(res.identifier)").font(.system(size: 11, design: .monospaced)) }
                    }
                    .font(.system(size: 11.5))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(PADTheme.brandBlue.opacity(0.6), lineWidth: 1))
            .shadow(radius: 12)
            .padding(.top, 42)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
    }
}

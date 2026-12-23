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
import SwiftUI

@MainActor
final class CoordinatePickerOverlayController {
    static let shared = CoordinatePickerOverlayController()

    private var overlayWindows: [NSWindow] = []
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var model = CoordinatePickerModel()

    private init() {}

    func pickPoint(onPicked: @escaping (CGPoint) -> Void, onCancel: @escaping () -> Void = {}) {
        presentOverlay(mode: .point, onPoint: onPicked, onRect: nil, onCancel: onCancel)
    }

    func pickRegion(onPicked: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void = {}) {
        presentOverlay(mode: .region, onPoint: nil, onRect: onPicked, onCancel: onCancel)
    }

    private func presentOverlay(
        mode: CoordinatePickerModel.Mode,
        onPoint: ((CGPoint) -> Void)?,
        onRect: ((CGRect) -> Void)?,
        onCancel: @escaping () -> Void
    ) {
        stop()
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        model = CoordinatePickerModel()
        model.mode = mode
        model.primaryScreenHeight = primaryHeight
        model.updateCursor(appKitPoint: NSEvent.mouseLocation)

        let activeScreen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? screens.first
        for screen in screens {
            let win = PickerOverlayWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            win.backgroundColor = .clear
            win.isOpaque = false
            win.hasShadow = false
            win.level = .screenSaver
            win.ignoresMouseEvents = false
            win.acceptsMouseMovedEvents = true
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let rootView = CoordinatePickerOverlayView(
                model: model,
                screenFrame: screen.frame,
                showBanner: screen == activeScreen,
                onCommitPoint: { [weak self] pt in
                    self?.stop()
                    onPoint?(pt)
                },
                onCommitRect: { [weak self] rect in
                    self?.stop()
                    onRect?(rect)
                },
                onCancel: { [weak self] in
                    self?.stop()
                    onCancel()
                }
            )
            win.contentView = NSHostingView(rootView: rootView)
            if screen == activeScreen {
                win.makeKeyAndOrderFront(nil)
            } else {
                win.orderFrontRegardless()
            }
            overlayWindows.append(win)
        }
        NSApp.activate()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            if ev.keyCode == 53 {
                self.stop()
                onCancel()
                return nil
            }
            if mode == .point && (ev.keyCode == 36 || ev.keyCode == 49) {
                let pt = self.model.cgPoint
                self.stop()
                onPoint?(pt)
                return nil
            }
            return ev
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            if ev.keyCode == 53 {
                Task { @MainActor in
                    self?.stop()
                    onCancel()
                }
            }
        }
    }

    func stop() {
        if let km = localKeyMonitor {
            NSEvent.removeMonitor(km)
            localKeyMonitor = nil
        }
        if let gm = globalKeyMonitor {
            NSEvent.removeMonitor(gm)
            globalKeyMonitor = nil
        }
        for win in overlayWindows {
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
    }
}

private final class PickerOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
private final class CoordinatePickerModel: ObservableObject {
    enum Mode { case point, region }

    @Published var mode: Mode = .point
    @Published var appKitPoint: CGPoint = .zero
    @Published var cgPoint: CGPoint = .zero
    @Published var dragStartCG: CGPoint? = nil

    var primaryScreenHeight: CGFloat = 900

    func updateCursor(appKitPoint: CGPoint) {
        self.appKitPoint = appKitPoint
        cgPoint = CGPoint(
            x: appKitPoint.x,
            y: primaryScreenHeight - appKitPoint.y
        )
    }

    func localPoint(in screenFrame: CGRect) -> CGPoint {
        CGPoint(
            x: appKitPoint.x - screenFrame.minX,
            y: screenFrame.maxY - appKitPoint.y
        )
    }

    func localPoint(fromCG pt: CGPoint, in screenFrame: CGRect) -> CGPoint {
        let appKitY = primaryScreenHeight - pt.y
        return CGPoint(
            x: pt.x - screenFrame.minX,
            y: screenFrame.maxY - appKitY
        )
    }
}

private struct CoordinatePickerOverlayView: View {
    @ObservedObject var model: CoordinatePickerModel
    let screenFrame: CGRect
    let showBanner: Bool
    let onCommitPoint: (CGPoint) -> Void
    let onCommitRect: (CGRect) -> Void
    let onCancel: () -> Void

    var body: some View {
        let localPt = model.localPoint(in: screenFrame)
        let cursorOnThisScreen = screenFrame.contains(model.appKitPoint)

        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.08)

            if cursorOnThisScreen {
                Path { path in
                    path.move(to: CGPoint(x: localPt.x, y: 0))
                    path.addLine(to: CGPoint(x: localPt.x, y: screenFrame.height))
                    path.move(to: CGPoint(x: 0, y: localPt.y))
                    path.addLine(to: CGPoint(x: screenFrame.width, y: localPt.y))
                }
                .stroke(PADTheme.brandBlue.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }

            if model.mode == .region, let startCG = model.dragStartCG {
                let start = model.localPoint(fromCG: startCG, in: screenFrame)
                let rect = CGRect(
                    x: min(start.x, localPt.x),
                    y: min(start.y, localPt.y),
                    width: abs(localPt.x - start.x),
                    height: abs(localPt.y - start.y)
                )
                Rectangle()
                    .stroke(PADTheme.brandBlue, lineWidth: 2)
                    .background(PADTheme.brandBlue.opacity(0.14))
                    .frame(width: max(1, rect.width), height: max(1, rect.height))
                    .position(x: rect.midX, y: rect.midY)
            }

            if showBanner {
                VStack(spacing: 4) {
                    Text(model.mode == .point
                         ? "Click anywhere (or press Space / Return) to capture coordinates  •  Esc to cancel"
                         : "Click and drag to select screen region  •  Esc to cancel")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(readoutText)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(PADTheme.brandBlue)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(PADTheme.brandBlue.opacity(0.5), lineWidth: 1))
                .shadow(radius: 10)
                .padding(.top, 46)
                .frame(maxWidth: .infinity, alignment: .top)
            }

            MouseTrackingOverlayBridge(
                onMove: { appKitPt in
                    model.updateCursor(appKitPoint: appKitPt)
                },
                onDown: { appKitPt in
                    model.updateCursor(appKitPoint: appKitPt)
                    if model.mode == .point {
                        onCommitPoint(model.cgPoint)
                    } else {
                        model.dragStartCG = model.cgPoint
                    }
                },
                onUp: { appKitPt in
                    model.updateCursor(appKitPoint: appKitPt)
                    if model.mode == .region, let startCG = model.dragStartCG {
                        let w = abs(model.cgPoint.x - startCG.x)
                        let h = abs(model.cgPoint.y - startCG.y)
                        guard w >= 3 || h >= 3 else {
                            // Ignore accidental single clicks in region-selection mode.
                            model.dragStartCG = nil
                            return
                        }
                        let r = CGRect(
                            x: min(startCG.x, model.cgPoint.x),
                            y: min(startCG.y, model.cgPoint.y),
                            width: max(1, w),
                            height: max(1, h)
                        )
                        onCommitRect(r)
                    }
                }
            )
        }
        .ignoresSafeArea()
    }

    private var readoutText: String {
        if model.mode == .region, let startCG = model.dragStartCG {
            let x = Int(min(startCG.x, model.cgPoint.x))
            let y = Int(min(startCG.y, model.cgPoint.y))
            let w = Int(abs(model.cgPoint.x - startCG.x))
            let h = Int(abs(model.cgPoint.y - startCG.y))
            return "X: \(x), Y: \(y), W: \(w), H: \(h)"
        }
        return "X: \(Int(model.cgPoint.x)), Y: \(Int(model.cgPoint.y))"
    }
}

private struct MouseTrackingOverlayBridge: NSViewRepresentable {
    let onMove: (CGPoint) -> Void
    let onDown: (CGPoint) -> Void
    let onUp: (CGPoint) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onMove = onMove
        view.onDown = onDown
        view.onUp = onUp
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.onMove = onMove
        nsView.onDown = onDown
        nsView.onUp = onUp
    }

    final class TrackingNSView: NSView {
        var onMove: ((CGPoint) -> Void)?
        var onDown: ((CGPoint) -> Void)?
        var onUp: ((CGPoint) -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas { removeTrackingArea(area) }
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            ))
        }

        override func mouseMoved(with event: NSEvent) {
            onMove?(NSEvent.mouseLocation)
        }

        override func mouseDragged(with event: NSEvent) {
            onMove?(NSEvent.mouseLocation)
        }

        override func mouseDown(with event: NSEvent) {
            onDown?(NSEvent.mouseLocation)
        }

        override func mouseUp(with event: NSEvent) {
            onUp?(NSEvent.mouseLocation)
        }
    }
}

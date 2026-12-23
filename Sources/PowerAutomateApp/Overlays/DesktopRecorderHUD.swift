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
import PowerAutomateCore
import SwiftUI

@MainActor
final class DesktopRecorderHUDController: NSObject, NSWindowDelegate {
    static let shared = DesktopRecorderHUDController()

    private var panel: NSPanel?
    private let recorder = DesktopRecorderService()
    private var onDone: (([FlowStep], [PADUIElementRef]) -> Void)?
    private var onCancel: (() -> Void)?

    private override init() {
        super.init()
    }

    func open(
        onDone: @escaping ([FlowStep], [PADUIElementRef]) -> Void,
        onCancel: @escaping () -> Void
    ) {
        close()
        self.onDone = onDone
        self.onCancel = onCancel
        _ = PermissionsService.isAccessibilityGranted(promptIfNeeded: true)

        let p = NSPanel(
            contentRect: NSRect(x: 40, y: 140, width: 340, height: 470),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "Recorder - Mac Automate"
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: DesktopRecorderHUDView(
            recorder: recorder,
            onFinish: { [weak self] in
                guard let self else { return }
                self.recorder.stopRecording()
                let items = self.recorder.recordedItems
                let steps = items.map(\.step)
                var uniqueEls: [PADUIElementRef] = []
                for item in items {
                    if let el = item.capturedElement, !uniqueEls.contains(where: { $0.id == el.id }) {
                        uniqueEls.append(el)
                    }
                }
                let cb = self.onDone
                self.close()
                cb?(steps, uniqueEls)
            },
            onCancel: { [weak self] in
                guard let self else { return }
                let cb = self.onCancel
                self.close()
                cb?()
            }
        ))
        p.makeKeyAndOrderFront(nil)
        self.panel = p
        recorder.setHUDWindowNumber(p.windowNumber)
        recorder.startRecording()
    }

    func windowWillClose(_ notification: Notification) {
        let cb = onCancel
        close()
        cb?()
    }

    func close() {
        recorder.stopRecording()
        if let p = panel {
            p.delegate = nil
            p.orderOut(nil)
        }
        panel = nil
        onDone = nil
        onCancel = nil
    }
}

private struct DesktopRecorderHUDView: View {
    @ObservedObject var recorder: DesktopRecorderService
    let onFinish: () -> Void
    let onCancel: () -> Void

    @State private var axGranted = PermissionsService.isAccessibilityGranted(promptIfNeeded: false)
    @State private var showCommentSheet = false
    @State private var commentText = ""
    private let permissionTimer = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(recorder.isPaused ? Color.orange : PADTheme.errorRed)
                        .frame(width: 9, height: 9)
                    Text(recorder.isPaused ? "Paused" : "Recording")
                        .font(.system(size: 12, weight: .semibold))
                }
                Spacer()
                Button {
                    recorder.togglePause()
                } label: {
                    Label(recorder.isPaused ? "Resume" : "Pause", systemImage: recorder.isPaused ? "record.circle" : "pause.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    recorder.addManualWait(seconds: "1")
                } label: {
                    Label("Wait", systemImage: "clock")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    showCommentSheet = true
                } label: {
                    Image(systemName: "text.bubble")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Add comment")
            }
            .padding(10)
            .background(PADTheme.surfaceSecondary)

            if !axGranted {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Grant Accessibility access to record UI elements across apps.")
                        .font(.system(size: 11))
                    Spacer()
                    Button("Settings") {
                        PermissionsService.openPrivacySettings(pane: "Privacy_Accessibility")
                    }
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
            }

            Divider()

            if recorder.recordedItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "cursorarrow.click.2")
                        .font(.system(size: 28))
                        .foregroundStyle(PADTheme.brandBlue)
                    Text("Interact with any macOS app")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Clicks, UI elements, text inputs, and shortcuts will be recorded automatically.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(recorder.recordedItems.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 8) {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, alignment: .trailing)
                            Text(item.summary)
                                .font(.system(size: 12))
                                .lineLimit(2)
                            Spacer()
                            Button {
                                recorder.removeItem(id: item.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                Text("\(recorder.recordedItems.count) action(s)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                Button("Done", action: onFinish)
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
            }
            .padding(10)
        }
        .sheet(isPresented: $showCommentSheet) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Insert Comment").font(.headline)
                TextField("Comment text", text: $commentText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { showCommentSheet = false }
                    Button("Add") {
                        if !commentText.isEmpty { recorder.addManualComment(commentText) }
                        commentText = ""
                        showCommentSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .frame(width: 280)
        }
        .onReceive(permissionTimer) { _ in
            axGranted = PermissionsService.isAccessibilityGranted(promptIfNeeded: false)
        }
    }
}

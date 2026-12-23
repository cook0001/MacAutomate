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
final class PowerAutomateAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let store = FlowStore.shared
        ThemeManager.shared.applyAppearance(mode: store.settings.appearanceMode)
        Task { @MainActor in
            let daemonLoaded = await Task.detached(priority: .utility) {
                LaunchAgentService.isDaemonLoaded()
            }.value
            TriggerSchedulerService.shared.start(
                store: store,
                pauseScheduledAndFolder: daemonLoaded
            ) { triggeredFlow, source in
                let eng = FlowExecutionEngine()
                eng.start(
                    flow: triggeredFlow,
                    dialogPresenter: RuntimeDialogPresenter.shared,
                    childFlowLoader: { store.flow(named: $0) },
                    triggerSource: source
                ) { record in
                    Task { @MainActor in
                        store.recordRun(record)
                    }
                }
            }
        }
        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TriggerSchedulerService.shared.stop()
        ActiveRunRegistry.shared.stopAll()
        RuntimeDialogPresenter.shared.cancelActiveDialog()
        DesktopRecorderHUDController.shared.close()
        ElementPickerOverlayController.shared.stop()
        CoordinatePickerOverlayController.shared.stop()
        BrowserBridgeService.shared.closeAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct PowerAutomateApp: App {
    @NSApplicationDelegateAdaptor(PowerAutomateAppDelegate.self) var appDelegate
    @StateObject private var store = FlowStore.shared
    @StateObject private var activeRuns = ActiveRunRegistry.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Mac Automate", id: "console") {
            ConsoleWindowView(store: store, activeRuns: activeRuns)
                .tint(PADTheme.brandBlue)
                .frame(minWidth: 880, minHeight: 560)
        }
        .defaultSize(width: 1060, height: 680)

        WindowGroup("Flow Designer", id: "designer", for: UUID.self) { $flowId in
            if let id = flowId {
                FlowDesignerWindowView(flowId: id, store: store)
                    .tint(PADTheme.brandBlue)
                    .frame(minWidth: 1040, minHeight: 640)
            } else {
                Text("Select a flow to edit")
            }
        }
        .defaultSize(width: 1280, height: 800)

        MenuBarExtra {
            MacAutomateMenuBarMenu(store: store, activeRuns: activeRuns) {
                NSApp.activate()
                openWindow(id: "console")
            }
        } label: {
            Image(nsImage: MenuBarIconFactory.makeStatusImage(isRunning: !activeRuns.activeRuns.isEmpty))
        }
    }
}

private struct MacAutomateMenuBarMenu: View {
    @ObservedObject var store: FlowStore
    @ObservedObject var activeRuns: ActiveRunRegistry
    let onOpenConsole: () -> Void

    var body: some View {
        Button("Open Mac Automate Console") {
            onOpenConsole()
        }

        Divider()

        if !activeRuns.activeRuns.isEmpty {
            Text("Running (\(activeRuns.activeRuns.count))")
            ForEach(activeRuns.activeRuns) { run in
                Button("Stop '\(run.flowName)'") {
                    activeRuns.stop(runId: run.id)
                }
            }
            Button("Emergency Stop All (⌃⌥⎋)") {
                activeRuns.stopAll()
            }
            Divider()
        } else {
            Text("Emergency Stop Hotkey: ⌃⌥⎋")
                .font(.caption)
            Divider()
        }

        if !store.flows.isEmpty {
            Menu("Run Flow") {
                ForEach(store.flows.prefix(12)) { flow in
                    Button(flow.name) {
                        let eng = FlowExecutionEngine()
                        eng.start(
                            flow: flow,
                            dialogPresenter: RuntimeDialogPresenter.shared,
                            childFlowLoader: { store.flow(named: $0) },
                            triggerSource: "Menu Bar"
                        ) { record in
                            Task { @MainActor in store.recordRun(record) }
                        }
                    }
                }
            }
            Divider()
        }

        Button("Quit Mac Automate") {
            activeRuns.stopAll()
            NSApp.terminate(nil)
        }
    }
}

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
import Foundation

@MainActor
public final class TriggerSchedulerService: ObservableObject {
    public static let shared = TriggerSchedulerService()

    private struct HotKeyBinding: Equatable {
        let flowId: UUID
        let keyCode: UInt32
        let modifiers: UInt32
    }

    private var timer: Timer?
    private weak var boundStore: FlowStore?
    private var lastScheduledRun: [UUID: Date] = [:]
    private var knownFolderContents: [UUID: Set<String>] = [:]
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var hotKeyFlowMap: [UInt32: UUID] = [:]
    private var registeredBindings: [HotKeyBinding] = []
    private var emergencyStopHotKeyRef: EventHotKeyRef?
    private let emergencyStopHotKeyId: UInt32 = 0xFFFF
    private var eventHandlerRef: EventHandlerRef?
    private var triggerHandler: ((FlowDocument, String) -> Void)?
    private var reloadFromDiskOnTick = false
    private var scheduledAndFolderPaused = false

    private init() {}

    public func start(
        store: FlowStore,
        reloadFromDiskOnTick: Bool = false,
        pauseScheduledAndFolder: Bool = false,
        onTrigger: @escaping (FlowDocument, String) -> Void
    ) {
        self.boundStore = store
        self.triggerHandler = onTrigger
        self.reloadFromDiskOnTick = reloadFromDiskOnTick
        self.scheduledAndFolderPaused = pauseScheduledAndFolder
        installCarbonHandlerIfNeeded()
        registerEmergencyStopHotKey()
        reloadTriggers(flows: store.flows)

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self, weak store] _ in
            Task { @MainActor in
                guard let self, let store else { return }
                if self.reloadFromDiskOnTick {
                    if store.reloadFlowsIfChangedOnDisk() {
                        self.reloadTriggers(flows: store.flows)
                    }
                }
                guard !self.scheduledAndFolderPaused else { return }
                self.pollScheduledAndFolderTriggers(flows: store.flows)
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        hotKeyFlowMap.removeAll()
        registeredBindings.removeAll()
        if let ref = emergencyStopHotKeyRef {
            UnregisterEventHotKey(ref)
            emergencyStopHotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        triggerHandler = nil
        boundStore = nil
    }

    public func setScheduledAndFolderPaused(_ paused: Bool) {
        scheduledAndFolderPaused = paused
    }

    public func reloadTriggers(flows: [FlowDocument]) {
        let desired = flows
            .filter { $0.trigger.hotkeyEnabled && $0.trigger.hotkeyKeyCode != 0 }
            .map { HotKeyBinding(flowId: $0.id, keyCode: $0.trigger.hotkeyKeyCode, modifiers: $0.trigger.hotkeyModifiers) }
            .sorted { $0.flowId.uuidString < $1.flowId.uuidString }

        if desired == registeredBindings {
            return
        }

        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        hotKeyFlowMap.removeAll()

        var nextId: UInt32 = 1
        for binding in desired {
            let id = nextId
            nextId += 1
            var hkRef: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x5041_4D43), id: id)
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.modifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &hkRef
            )
            if status == noErr, let ref = hkRef {
                hotKeyRefs[id] = ref
                hotKeyFlowMap[id] = binding.flowId
            }
        }
        registeredBindings = desired
    }

    private func pollScheduledAndFolderTriggers(flows: [FlowDocument]) {
        let activeIds = Set(flows.map(\.id))
        lastScheduledRun = lastScheduledRun.filter { activeIds.contains($0.key) }
        knownFolderContents = knownFolderContents.filter { activeIds.contains($0.key) }

        let now = Date()
        let fm = FileManager.default
        for flow in flows {
            if flow.trigger.scheduleEnabled {
                let interval = TimeInterval(max(1, flow.trigger.scheduleIntervalMinutes) * 60)
                let last = lastScheduledRun[flow.id] ?? flow.lastRunAt ?? Date.distantPast
                if now.timeIntervalSince(last) >= interval {
                    lastScheduledRun[flow.id] = now
                    triggerHandler?(flow, "Schedule")
                }
            }
            if flow.trigger.watchFolderEnabled, !flow.trigger.watchFolderPath.isEmpty {
                let path = ProcessRunner.expandPath(flow.trigger.watchFolderPath)
                let entries: [String]
                do {
                    entries = try fm.contentsOfDirectory(atPath: path)
                } catch {
                    continue
                }
                let current = Set(entries.filter { $0 != ".DS_Store" && $0 != "Icon\r" })
                if let prev = knownFolderContents[flow.id] {
                    if !current.subtracting(prev).isEmpty {
                        knownFolderContents[flow.id] = current
                        triggerHandler?(flow, "Folder Watch")
                    } else if current != prev {
                        knownFolderContents[flow.id] = current
                    }
                } else {
                    knownFolderContents[flow.id] = current
                }
            } else {
                knownFolderContents.removeValue(forKey: flow.id)
            }
        }
    }

    private func installCarbonHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let ptr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        InstallEventHandler(GetApplicationEventTarget(), { _, eventRef, userData -> OSStatus in
            guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
            let service = Unmanaged<TriggerSchedulerService>.fromOpaque(userData).takeUnretainedValue()
            var hkID = EventHotKeyID()
            GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            let targetId = hkID.id
            Task { @MainActor in
                service.handleHotKeyFired(id: targetId)
            }
            return noErr
        }, 1, &eventSpec, ptr, &eventHandlerRef)
    }

    private func registerEmergencyStopHotKey() {
        if let existing = emergencyStopHotKeyRef {
            UnregisterEventHotKey(existing)
            emergencyStopHotKeyRef = nil
        }
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x5041_4D43), id: emergencyStopHotKeyId)
        let status = RegisterEventHotKey(
            UInt32(kVK_Escape),
            UInt32(controlKey | optionKey),
            hkID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            emergencyStopHotKeyRef = ref
        }
    }

    private func handleHotKeyFired(id: UInt32) {
        if id == emergencyStopHotKeyId {
            ActiveRunRegistry.shared.stopAll()
            return
        }
        guard let flowId = hotKeyFlowMap[id],
              let flow = boundStore?.flow(id: flowId) ?? FlowStore.shared.flow(id: flowId) else {
            return
        }
        triggerHandler?(flow, "Hotkey (\(flow.trigger.hotkeyDisplay))")
    }
}

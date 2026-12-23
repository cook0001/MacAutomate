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
import CoreWLAN
import Darwin
import Foundation

extension ActionExecutorRegistry {
    func registerMacOSAdminHardware() {
        // MARK: Defaults / Plist Preferences
        register("macos.defaults_read") { step, ctx in
            let domain = try ctx.evalString(step, "Domain").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = try ctx.evalString(step, "Key").trimmingCharacters(in: .whitespacesAndNewlines)
            let failIfMissing = try ctx.evalBool(step, "FailIfMissing")
            guard !domain.isEmpty, !key.isEmpty else {
                throw FlowRuntimeError("Domain and Key are required", actionName: "Read macOS default")
            }
            let res = try await Self.runSubprocess(executable: "/usr/bin/defaults", arguments: ["read", domain, key])
            let exists = res.exitCode == 0
            if !exists && failIfMissing {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Default '\(domain) \(key)' does not exist" : res.stderr, actionName: "Read macOS default")
            }
            ctx.setOutput(step, key: "Value", value: .text(exists ? res.stdout : ""))
            ctx.setOutput(step, key: "Exists", value: .boolean(exists))
        }

        register("macos.defaults_write") { step, ctx in
            let domain = try ctx.evalString(step, "Domain").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = try ctx.evalString(step, "Key").trimmingCharacters(in: .whitespacesAndNewlines)
            let valueType = try ctx.evalString(step, "ValueType")
            let rawValue = try ctx.evalString(step, "Value")
            guard !domain.isEmpty, !key.isEmpty else {
                throw FlowRuntimeError("Domain and Key are required", actionName: "Write macOS default")
            }

            let flag: String
            let normalizedValue: String
            switch valueType {
            case "Integer":
                flag = "-int"
                guard let intVal = Int(rawValue.trimmingCharacters(in: .whitespaces)) else {
                    throw FlowRuntimeError("Value '\(rawValue)' is not a valid integer", actionName: "Write macOS default")
                }
                normalizedValue = "\(intVal)"
            case "Float":
                flag = "-float"
                guard let dblVal = Double(rawValue.trimmingCharacters(in: .whitespaces)) else {
                    throw FlowRuntimeError("Value '\(rawValue)' is not a valid float", actionName: "Write macOS default")
                }
                normalizedValue = "\(dblVal)"
            case "Boolean":
                flag = "-bool"
                let truthy = ["true", "1", "yes"].contains(rawValue.trimmingCharacters(in: .whitespaces).lowercased())
                normalizedValue = truthy ? "TRUE" : "FALSE"
            default:
                flag = "-string"
                normalizedValue = rawValue
            }

            let res = try await Self.runSubprocess(executable: "/usr/bin/defaults", arguments: ["write", domain, key, flag, normalizedValue])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "defaults write failed" : res.stderr, actionName: "Write macOS default")
            }
        }

        register("macos.defaults_delete") { step, ctx in
            let domain = try ctx.evalString(step, "Domain").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = try ctx.evalString(step, "Key").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !domain.isEmpty else {
                throw FlowRuntimeError("Domain is required", actionName: "Delete macOS default")
            }
            let args = key.isEmpty ? ["delete", domain] : ["delete", domain, key]
            let res = try await Self.runSubprocess(executable: "/usr/bin/defaults", arguments: args)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "defaults delete failed" : res.stderr, actionName: "Delete macOS default")
            }
        }

        // MARK: launchd Services
        register("macos.launchctl_list") { step, ctx in
            let filter = try ctx.evalString(step, "Filter").trimmingCharacters(in: .whitespacesAndNewlines)
            let res = try await Self.runSubprocess(executable: "/bin/launchctl", arguments: ["list"])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "launchctl list failed" : res.stderr, actionName: "List launchd services")
            }
            var rows: [[PADValue]] = []
            var labels: [PADValue] = []
            for line in res.stdout.components(separatedBy: .newlines).dropFirst() {
                let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 3 else { continue }
                let label = cols[2]
                if !filter.isEmpty && !label.localizedCaseInsensitiveContains(filter) { continue }
                rows.append([.text(cols[0]), .text(cols[1]), .text(label)])
                labels.append(.text(label))
            }
            ctx.setOutput(step, key: "Services", value: .dataTable(PADDataTable(columns: ["PID", "Status", "Label"], rows: rows)))
            ctx.setOutput(step, key: "Labels", value: .list(labels))
        }

        register("macos.launchctl_control") { step, ctx in
            let op = try ctx.evalString(step, "Operation")
            let target = (try ctx.evalString(step, "Target") as NSString).expandingTildeInPath
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                throw FlowRuntimeError("Service label or plist path is required", actionName: "Control launchd service")
            }
            let domain = "gui/\(getuid())"
            let args: [String]
            switch op {
            case "Bootstrap (Load & Start)":
                args = ["bootstrap", domain, target]
            case "Bootout (Stop & Unload)":
                args = target.contains("/") ? ["bootout", domain, target] : ["bootout", "\(domain)/\(target)"]
            default:
                let label = target.hasPrefix(domain) ? target : "\(domain)/\(target)"
                args = ["kickstart", "-k", label]
            }
            let res = try await Self.runSubprocess(executable: "/bin/launchctl", arguments: args)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "launchctl \(op) failed" : res.stderr, actionName: "Control launchd service")
            }
        }

        // MARK: Finder & File Metadata
        register("macos.trash_item") { step, ctx in
            let path = (try ctx.evalString(step, "Path") as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw FlowRuntimeError("Item does not exist: \(url.path)", actionName: "Move item to Trash")
            }
            var trashedURL: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashedURL)
            let outPath = (trashedURL as URL?)?.path ?? url.path
            ctx.setOutput(step, key: "TrashedFile", value: .file(PADFileInfo(fullName: outPath)))
        }

        register("macos.get_finder_tags") { step, ctx in
            let path = (try ctx.evalString(step, "Path") as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw FlowRuntimeError("Path does not exist: \(url.path)", actionName: "Get Finder tags")
            }
            let values = try url.resourceValues(forKeys: [.tagNamesKey])
            let tags = (values.tagNames ?? []).map { PADValue.text($0) }
            ctx.setOutput(step, key: "Tags", value: .list(tags))
        }

        register("macos.set_finder_tags") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "Path"))
            let mode = try ctx.evalString(step, "Mode")
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw FlowRuntimeError("Path does not exist: \(url.path)", actionName: "Set Finder tags")
            }

            var finalTags: [String]
            if mode == "Clear" {
                finalTags = []
            } else {
                let tagsVal = try ctx.evalValue(step, "Tags")
                let inputTags: [String]
                if case .list(let items) = tagsVal {
                    inputTags = items.map { $0.asString.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                } else {
                    inputTags = tagsVal.asString.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                }
                if mode == "Add" {
                    let existing = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
                    finalTags = Array(NSOrderedSet(array: existing + inputTags)) as? [String] ?? (existing + inputTags)
                } else {
                    finalTags = inputTags
                }
            }
            try (url as NSURL).setResourceValue(finalTags, forKey: .tagNamesKey)
        }

        // MARK: Hardware, Network, & Running Apps
        register("macos.wifi_info") { step, ctx in
            let iface = CWWiFiClient.shared().interface()
            let name = iface?.interfaceName ?? ""
            let power = iface?.powerOn() ?? false
            let ssid = iface?.ssid() ?? ""
            let bssid = iface?.bssid() ?? ""
            let rssi = iface?.rssiValue() ?? 0
            let rate = iface?.transmitRate() ?? 0
            let connected = power && (!ssid.isEmpty || rssi != 0 || rate > 0)
            let info: [String: PADValue] = [
                "InterfaceName": .text(name),
                "PowerOn": .boolean(power),
                "SSID": .text(ssid),
                "BSSID": .text(bssid),
                "RSSI": .number(Double(rssi)),
                "TransmitRateMbps": .number(rate)
            ]
            ctx.setOutput(step, key: "WiFiInfo", value: .object(info))
            ctx.setOutput(step, key: "IsConnected", value: .boolean(connected))
        }

        register("macos.set_wifi") { step, ctx in
            let state = try ctx.evalString(step, "State")
            guard let iface = CWWiFiClient.shared().interface(), let name = iface.interfaceName else {
                throw FlowRuntimeError("No Wi-Fi hardware interface detected", actionName: "Set Wi-Fi power")
            }
            let turnOn: Bool
            switch state {
            case "On": turnOn = true
            case "Off": turnOn = false
            default: turnOn = !iface.powerOn()
            }
            let res = try await Self.runSubprocess(
                executable: "/usr/sbin/networksetup",
                arguments: ["-setairportpower", name, turnOn ? "on" : "off"]
            )
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "networksetup failed" : res.stderr, actionName: "Set Wi-Fi power")
            }
        }

        register("macos.get_running_apps") { step, ctx in
            let includeBackground = try ctx.evalBool(step, "IncludeBackground")
            let snapshot = await MainActor.run { () -> (rows: [[PADValue]], front: [String: PADValue]) in
                let apps = NSWorkspace.shared.runningApplications.filter {
                    includeBackground || $0.activationPolicy == .regular
                }
                let rows = apps.map { app in
                    [
                        PADValue.text(app.localizedName ?? ""),
                        .text(app.bundleIdentifier ?? ""),
                        .number(Double(app.processIdentifier)),
                        .boolean(app.isActive),
                        .boolean(app.isHidden)
                    ]
                }
                let frontApp = NSWorkspace.shared.frontmostApplication
                let frontObj: [String: PADValue] = [
                    "Name": .text(frontApp?.localizedName ?? ""),
                    "BundleId": .text(frontApp?.bundleIdentifier ?? ""),
                    "PID": .number(Double(frontApp?.processIdentifier ?? 0))
                ]
                return (rows, frontObj)
            }
            let table = PADDataTable(columns: ["Name", "BundleId", "PID", "IsActive", "IsHidden"], rows: snapshot.rows)
            ctx.setOutput(step, key: "RunningApps", value: .dataTable(table))
            ctx.setOutput(step, key: "FrontmostApp", value: .object(snapshot.front))
        }

        register("macos.activate_app") { step, ctx in
            let query = try ctx.evalString(step, "Application").trimmingCharacters(in: .whitespacesAndNewlines)
            let launchIfClosed = try ctx.evalBool(step, "LaunchIfNotRunning")
            guard !query.isEmpty else {
                throw FlowRuntimeError("Application name or bundle ID is required", actionName: "Activate application")
            }
            let activated = await MainActor.run { () -> Bool in
                if let match = NSWorkspace.shared.runningApplications.first(where: {
                    ($0.bundleIdentifier?.caseInsensitiveCompare(query) == .orderedSame)
                    || ($0.localizedName?.caseInsensitiveCompare(query) == .orderedSame)
                    || ($0.localizedName?.localizedCaseInsensitiveContains(query) ?? false)
                }) {
                    if match.isHidden { match.unhide() }
                    return match.activate(options: [.activateAllWindows])
                }
                return false
            }
            if activated { return }
            guard launchIfClosed else {
                throw FlowRuntimeError("Application '\(query)' is not currently running", actionName: "Activate application")
            }
            let args = query.contains(".") && !query.contains(" ") ? ["-b", query] : ["-a", query]
            let res = try await Self.runSubprocess(executable: "/usr/bin/open", arguments: args)
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Could not launch '\(query)'" : res.stderr, actionName: "Activate application")
            }
        }

        register("macos.brightness") { step, ctx in
            let mode = try ctx.evalString(step, "Mode")
            let targetLevel: Float? = (mode == "Set")
                ? Float(max(0.0, min(1.0, try ctx.evalDouble(step, "Level"))))
                : nil
            let level = try DisplayBrightnessBridge.perform(setLevel: targetLevel)
            ctx.setOutput(step, key: "Brightness", value: .number(Double(level)))
        }

        register("macos.focus_status") { step, ctx in
            let state = Self.readFocusStatus()
            ctx.setOutput(step, key: "IsActive", value: .boolean(state.isActive))
            ctx.setOutput(step, key: "FocusModes", value: .list(state.modes.map { .text($0) }))
        }
    }

    private static func readFocusStatus() -> (isActive: Bool, modes: [String]) {
        let assertionsURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let data = try? Data(contentsOf: assertionsURL),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return (false, [])
        }
        var modes: [String] = []
        collectModeIdentifiers(in: json, into: &modes)
        let unique = Array(NSOrderedSet(array: modes)) as? [String] ?? modes
        return (!unique.isEmpty, unique)
    }

    private static func collectModeIdentifiers(in obj: Any, into modes: inout [String]) {
        if let dict = obj as? [String: Any] {
            if let modeId = dict["assertionDetailsModeIdentifier"] as? String, !modeId.isEmpty {
                modes.append(modeId)
            }
            for val in dict.values {
                collectModeIdentifiers(in: val, into: &modes)
            }
        } else if let arr = obj as? [Any] {
            for item in arr {
                collectModeIdentifiers(in: item, into: &modes)
            }
        }
    }
}

private enum DisplayBrightnessBridge {
    typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    static func perform(setLevel: Float?) throws -> Float {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY) else {
            throw FlowRuntimeError("DisplayServices framework unavailable on this macOS version", actionName: "Screen brightness")
        }
        defer { dlclose(handle) }

        let displayId = CGMainDisplayID()
        if let target = setLevel {
            guard let sym = dlsym(handle, "DisplayServicesSetBrightness") else {
                throw FlowRuntimeError("DisplayServicesSetBrightness symbol not found", actionName: "Screen brightness")
            }
            let setFn = unsafeBitCast(sym, to: SetFn.self)
            let kr = setFn(displayId, target)
            if kr != 0 {
                throw FlowRuntimeError("Main display does not support software brightness adjustment (code \(kr))", actionName: "Screen brightness")
            }
            return target
        }

        guard let sym = dlsym(handle, "DisplayServicesGetBrightness") else {
            throw FlowRuntimeError("DisplayServicesGetBrightness symbol not found", actionName: "Screen brightness")
        }
        let getFn = unsafeBitCast(sym, to: GetFn.self)
        var current: Float = 0
        let kr = getFn(displayId, &current)
        if kr != 0 {
            throw FlowRuntimeError("Main display does not report software brightness (code \(kr))", actionName: "Screen brightness")
        }
        return current
    }
}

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
import UserNotifications

public struct PermissionStatusSnapshot: Equatable, Sendable {
    public var accessibilityGranted: Bool
    public var screenRecordingGranted: Bool
    public var notificationsAuthorized: Bool
    public var inputMonitoringGranted: Bool

    public init(
        accessibilityGranted: Bool,
        screenRecordingGranted: Bool,
        notificationsAuthorized: Bool,
        inputMonitoringGranted: Bool = false
    ) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.notificationsAuthorized = notificationsAuthorized
        self.inputMonitoringGranted = inputMonitoringGranted
    }
}

public enum PermissionsService {
    public static func isAccessibilityGranted(promptIfNeeded: Bool = false) -> Bool {
        if promptIfNeeded {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func isScreenRecordingGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    public static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }

    public static func isInputMonitoringGranted() -> Bool {
        CGPreflightListenEventAccess()
    }

    public static func requestInputMonitoring() {
        _ = CGRequestListenEventAccess()
    }

    private static var hasAppBundleContext: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public static func snapshot() async -> PermissionStatusSnapshot {
        let ax = AXIsProcessTrusted()
        let screen = CGPreflightScreenCaptureAccess()
        let input = CGPreflightListenEventAccess()
        let notif: Bool
        if hasAppBundleContext {
            notif = await withCheckedContinuation { cont in
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
                    cont.resume(returning: ok)
                }
            }
        } else {
            notif = false
        }
        return PermissionStatusSnapshot(
            accessibilityGranted: ax,
            screenRecordingGranted: screen,
            notificationsAuthorized: notif,
            inputMonitoringGranted: input
        )
    }

    public static func openPrivacySettings(pane: String) {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let sanitized = pane.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        guard !sanitized.isEmpty,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(sanitized)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

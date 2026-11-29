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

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
import WebKit

private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
public final class AutomatedWebViewController: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler, NSWindowDelegate {
    public let id: String
    public let webView: WKWebView
    public var window: NSWindow?
    private var navContinuation: CheckedContinuation<Void, Error>?
    private var navTimeoutTask: Task<Void, Never>?
    private var urlField: NSTextField?
    private var pickerButton: NSButton?
    private var statusLabel: NSTextField?
    private var pickerActive = false
    private var isClosed = false
    public var lastDownloadedFilePath: String?
    public var onSelectorPicked: ((String) -> Void)?
    public var onWindowClosed: (() -> Void)?

    public init(id: String, showWindow: Bool) {
        self.id = id
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1120, height: 700), configuration: config)
        super.init()
        config.userContentController.add(WeakScriptMessageProxy(self), name: "macAutomatePicker")
        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self

        if showWindow {
            let win = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: 1120, height: 740),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Mac Automate Browser [\(id)]"
            win.isReleasedWhenClosed = false
            win.delegate = self

            let container = NSView(frame: NSRect(x: 0, y: 0, width: 1120, height: 740))
            let toolbar = NSView(frame: NSRect(x: 0, y: 702, width: 1120, height: 38))
            toolbar.autoresizingMask = [.width, .minYMargin]

            let field = NSTextField(frame: NSRect(x: 10, y: 7, width: 650, height: 24))
            field.isEditable = false
            field.isBezeled = true
            field.bezelStyle = .roundedBezel
            field.font = .systemFont(ofSize: 12)
            field.autoresizingMask = [.width]
            toolbar.addSubview(field)
            self.urlField = field

            let pickBtn = NSButton(title: "Pick CSS Selector", target: self, action: #selector(toggleSelectorPicker))
            pickBtn.frame = NSRect(x: 670, y: 6, width: 150, height: 26)
            pickBtn.bezelStyle = .rounded
            pickBtn.autoresizingMask = [.minXMargin]
            toolbar.addSubview(pickBtn)
            self.pickerButton = pickBtn

            let status = NSTextField(labelWithString: "")
            status.frame = NSRect(x: 828, y: 9, width: 280, height: 20)
            status.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            status.textColor = .secondaryLabelColor
            status.autoresizingMask = [.minXMargin]
            toolbar.addSubview(status)
            self.statusLabel = status

            webView.frame = NSRect(x: 0, y: 0, width: 1120, height: 702)
            webView.autoresizingMask = [.width, .height]
            container.addSubview(webView)
            container.addSubview(toolbar)
            win.contentView = container

            win.makeKeyAndOrderFront(nil)
            self.window = win
        }
    }

    public func windowWillClose(_ notification: Notification) {
        cleanupInternal(closeWindow: false)
        let cb = onWindowClosed
        onWindowClosed = nil
        cb?()
    }

    // MARK: - WKUIDelegate (popups & JS dialogs)

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        statusLabel?.stringValue = "Alert: \(message.prefix(60))"
        completionHandler()
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        statusLabel?.stringValue = "Confirm: \(message.prefix(60))"
        completionHandler(true)
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        statusLabel?.stringValue = "Prompt: \(prompt.prefix(60))"
        completionHandler(defaultText ?? "")
    }

    // MARK: - WKDownloadDelegate

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let safeName = (suggestedFilename as NSString).lastPathComponent
        let baseName = safeName.isEmpty ? "download_\(Int(Date().timeIntervalSince1970))" : safeName
        var dest = downloadsDir.appendingPathComponent(baseName)
        var suffix = 2
        let stem = dest.deletingPathExtension().lastPathComponent
        let ext = dest.pathExtension
        while FileManager.default.fileExists(atPath: dest.path) {
            let candidate = ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)"
            dest = downloadsDir.appendingPathComponent(candidate)
            suffix += 1
        }
        lastDownloadedFilePath = dest.path
        statusLabel?.stringValue = "Downloading: \(dest.lastPathComponent)"
        completionHandler(dest)
    }

    public func downloadDidFinish(_ download: WKDownload) {
        if let p = lastDownloadedFilePath {
            statusLabel?.stringValue = "Saved: \((p as NSString).lastPathComponent)"
        }
    }

    @objc private func toggleSelectorPicker() {
        setSelectorPickerActive(!pickerActive)
    }

    public func setSelectorPickerActive(_ active: Bool) {
        pickerActive = active
        pickerButton?.title = pickerActive ? "Cancel Picking" : "Pick CSS Selector"
        statusLabel?.stringValue = pickerActive ? "Click any page element..." : ""
        let enable = pickerActive ? "true" : "false"
        let js = """
        (function(active) {
          if (window.__maPickerCleanup) { window.__maPickerCleanup(); window.__maPickerCleanup = null; }
          if (!active) return;
          var overlay = document.createElement('div');
          overlay.style.cssText = 'position:fixed;pointer-events:none;border:2px solid #0066CC;background:rgba(0,102,204,0.14);z-index:2147483647;display:none;';
          document.body.appendChild(overlay);
          function cssPath(el) {
            if (el.id) return '#' + CSS.escape(el.id);
            if (el.name) return el.tagName.toLowerCase() + '[name="' + CSS.escape(el.name) + '"]';
            var path = [];
            while (el && el.nodeType === 1 && path.length < 4) {
              var sel = el.tagName.toLowerCase();
              if (el.classList && el.classList.length > 0) {
                sel += '.' + Array.from(el.classList).slice(0,2).map(function(c){return CSS.escape(c);}).join('.');
              }
              path.unshift(sel);
              if (document.querySelectorAll(path.join(' > ')).length === 1) break;
              el = el.parentElement;
            }
            return path.join(' > ');
          }
          function onMove(e) {
            var r = e.target.getBoundingClientRect();
            overlay.style.display = 'block';
            overlay.style.left = r.left + 'px';
            overlay.style.top = r.top + 'px';
            overlay.style.width = r.width + 'px';
            overlay.style.height = r.height + 'px';
          }
          function onClick(e) {
            e.preventDefault();
            e.stopPropagation();
            var sel = cssPath(e.target);
            window.webkit.messageHandlers.macAutomatePicker.postMessage(sel);
          }
          document.addEventListener('mousemove', onMove, true);
          document.addEventListener('click', onClick, true);
          window.__maPickerCleanup = function() {
            document.removeEventListener('mousemove', onMove, true);
            document.removeEventListener('click', onClick, true);
            overlay.remove();
          };
        })(\(enable));
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "macAutomatePicker", let selector = message.body as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selector, forType: .string)
        pickerActive = false
        pickerButton?.title = "Pick CSS Selector"
        statusLabel?.stringValue = "Copied: \(selector)"
        webView.evaluateJavaScript("if (window.__maPickerCleanup) { window.__maPickerCleanup(); window.__maPickerCleanup = null; }", completionHandler: nil)
        let cb = onSelectorPicked
        onSelectorPicked = nil
        cb?(selector)
    }

    public func navigateHistory(action: String) {
        switch action {
        case "Back": webView.goBack()
        case "Forward": webView.goForward()
        default: webView.reload()
        }
    }

    public func getCookies() async -> [[String: String]] {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            store.getAllCookies { list in cont.resume(returning: list) }
        }
        return cookies.map {
            ["name": $0.name, "value": $0.value, "domain": $0.domain, "path": $0.path]
        }
    }

    public func setCookie(name: String, value: String, domain: String, path: String) async throws {
        var cleanDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanDomain.isEmpty {
            cleanDomain = webView.url?.host ?? ""
        }
        guard !cleanDomain.isEmpty,
              let cookie = HTTPCookie(properties: [
                .name: name,
                .value: value,
                .domain: cleanDomain,
                .path: path.isEmpty ? "/" : path
              ]) else {
            throw NSError(
                domain: "BrowserBridge",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: "Cannot set cookie '\(name)': a valid domain or loaded URL is required"]
            )
        }
        let store = webView.configuration.websiteDataStore.httpCookieStore
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            store.setCookie(cookie) { cont.resume() }
        }
    }

    public func clearCookies() async {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            store.getAllCookies { list in cont.resume(returning: list) }
        }
        for c in cookies {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                store.delete(c) { cont.resume() }
            }
        }
    }

    public func navigate(to urlString: String, timeoutSeconds: Double = 30) async throws {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "BrowserBridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL cannot be empty"])
        }
        let resolvedURL: URL?
        if let direct = URL(string: trimmed), let scheme = direct.scheme, !scheme.isEmpty {
            resolvedURL = direct
        } else {
            resolvedURL = URL(string: "https://\(trimmed)")
        }
        guard let url = resolvedURL else {
            throw NSError(domain: "BrowserBridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL '\(urlString)'"])
        }

        failNavigation(with: CancellationError())

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                if Task.isCancelled || self.isClosed {
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.navContinuation = cont
                self.navTimeoutTask?.cancel()
                self.navTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(1.0, timeoutSeconds) * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    self?.failNavigation(with: NSError(
                        domain: "BrowserBridge",
                        code: 408,
                        userInfo: [NSLocalizedDescriptionKey: "Navigation to '\(url.absoluteString)' timed out after \(Int(timeoutSeconds))s"]
                    ))
                }
                self.webView.load(URLRequest(url: url))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.webView.stopLoading()
                self?.failNavigation(with: CancellationError())
            }
        }
    }

    private func completeNavigation() {
        navTimeoutTask?.cancel()
        navTimeoutTask = nil
        let cont = navContinuation
        navContinuation = nil
        cont?.resume()
    }

    private func failNavigation(with error: Error) {
        navTimeoutTask?.cancel()
        navTimeoutTask = nil
        let cont = navContinuation
        navContinuation = nil
        cont?.resume(throwing: error)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        urlField?.stringValue = webView.url?.absoluteString ?? ""
        completeNavigation()
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failNavigation(with: error)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failNavigation(with: error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failNavigation(with: NSError(
            domain: "BrowserBridge",
            code: 500,
            userInfo: [NSLocalizedDescriptionKey: "WebView content process terminated unexpectedly"]
        ))
    }

    public func evaluateJS(_ script: String) async throws -> String {
        let wrapped = "(function() {\n\(script)\n})()"
        let result = try await webView.evaluateJavaScript(wrapped)
        guard let res = result else { return "" }
        if let str = res as? String {
            return str
        }
        if let num = res as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        if JSONSerialization.isValidJSONObject(res),
           let data = try? JSONSerialization.data(withJSONObject: res, options: []),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return String(describing: res)
    }

    public func snapshotPNG() async throws -> Data {
        let config = WKSnapshotConfiguration()
        let img: NSImage = try await withCheckedThrowingContinuation { cont in
            webView.takeSnapshot(with: config) { image, err in
                if let err = err { cont.resume(throwing: err); return }
                if let image = image { cont.resume(returning: image); return }
                cont.resume(throwing: NSError(domain: "BrowserBridge", code: 2, userInfo: [NSLocalizedDescriptionKey: "Snapshot returned nil"]))
            }
        }
        guard let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "BrowserBridge", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode browser snapshot PNG"])
        }
        return png
    }

    public func close() {
        cleanupInternal(closeWindow: true)
    }

    private func cleanupInternal(closeWindow: Bool) {
        guard !isClosed else { return }
        isClosed = true
        webView.stopLoading()
        failNavigation(with: CancellationError())
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "macAutomatePicker")
        onSelectorPicked = nil
        if closeWindow {
            window?.delegate = nil
            window?.close()
        }
        window = nil
    }
}

@MainActor
public final class BrowserBridgeService {
    public static let shared = BrowserBridgeService()

    private struct ExternalBrowserHandle {
        var browserType: String
        var windowId: Int?
        var tabIndex: Int?
        var openedByFlow: Bool
    }

    private var webViewSessions: [String: AutomatedWebViewController] = [:]
    private var externalSessions: [String: ExternalBrowserHandle] = [:]

    private init() {}

    public func launch(browserType: String, url: String, showWindow: Bool) async throws -> String {
        let id = "browser_\(UUID().uuidString.prefix(6))"
        if browserType == "Safari" || browserType == "Google Chrome" {
            let handle = try await launchExternal(browserType: browserType, url: url)
            externalSessions[id] = handle
            return id
        }
        let ctrl = AutomatedWebViewController(id: id, showWindow: showWindow)
        ctrl.onWindowClosed = { [weak self] in
            self?.webViewSessions.removeValue(forKey: id)
        }
        webViewSessions[id] = ctrl
        do {
            try await ctrl.navigate(to: url)
        } catch {
            webViewSessions.removeValue(forKey: id)
            ctrl.close()
            throw error
        }
        return id
    }

    public func attach(browserType: String, matchMode: String, target: String) async throws -> String {
        let id = "browser_\(UUID().uuidString.prefix(6))"
        let appName = browserType == "Google Chrome" ? "Google Chrome" : "Safari"

        let script: String
        if matchMode == "Foreground tab" || target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if appName == "Safari" {
                script = """
                tell application "Safari"
                    if (count of windows) = 0 then error "No open Safari window"
                    set wid to id of front window
                    set tidx to index of current tab of front window
                    return (wid as text) & "|" & (tidx as text)
                end tell
                """
            } else {
                script = """
                tell application "Google Chrome"
                    if (count of windows) = 0 then error "No open Google Chrome window"
                    set wid to id of front window
                    set tidx to active tab index of front window
                    return (wid as text) & "|" & (tidx as text)
                end tell
                """
            }
        } else {
            if appName == "Safari" {
                script = """
                on run argv
                    set q to item 1 of argv
                    tell application "Safari"
                        repeat with w in windows
                            set i to 1
                            repeat with t in tabs of w
                                if (name of t contains q) or (URL of t contains q) then
                                    set current tab of w to t
                                    set index of w to 1
                                    return ((id of w) as text) & "|" & (i as text)
                                end if
                                set i to i + 1
                            end repeat
                        end repeat
                        error "No Safari tab matching " & q
                    end tell
                end run
                """
            } else {
                script = """
                on run argv
                    set q to item 1 of argv
                    tell application "Google Chrome"
                        repeat with w in windows
                            set i to 1
                            repeat with t in tabs of w
                                if (title of t contains q) or (URL of t contains q) then
                                    set active tab index of w to i
                                    set index of w to 1
                                    return ((id of w) as text) & "|" & (i as text)
                                end if
                                set i to i + 1
                            end repeat
                        end repeat
                        error "No Chrome tab matching " & q
                    end tell
                end run
                """
            }
        }

        let raw = try await runAppleScript(script, arguments: target.isEmpty ? [] : [target])
        let parts = raw.split(separator: "|")
        let wid = parts.first.flatMap { Int($0) }
        let tidx = parts.count > 1 ? Int(parts[1]) : nil
        externalSessions[id] = ExternalBrowserHandle(
            browserType: appName,
            windowId: wid,
            tabIndex: tidx,
            openedByFlow: false
        )
        return id
    }

    public func goTo(sessionId: String, url: String) async throws {
        if let handle = externalSessions[sessionId] {
            try await navigateExternal(handle: handle, url: url)
            return
        }
        guard let ctrl = webViewSessions[sessionId] else {
            throw NSError(domain: "BrowserBridge", code: 404, userInfo: [NSLocalizedDescriptionKey: "Browser session '\(sessionId)' not found"])
        }
        try await ctrl.navigate(to: url)
    }

    public func executeJS(sessionId: String, script: String) async throws -> String {
        if let handle = externalSessions[sessionId] {
            return try await runExternalJS(handle: handle, script: script)
        }
        guard let ctrl = webViewSessions[sessionId] else {
            throw NSError(domain: "BrowserBridge", code: 404, userInfo: [NSLocalizedDescriptionKey: "Browser session '\(sessionId)' not found"])
        }
        return try await ctrl.evaluateJS(script)
    }

    public func screenshot(sessionId: String) async throws -> Data {
        guard let ctrl = webViewSessions[sessionId] else {
            return try await OCRAndVisionService.captureScreenPNGAsync().data
        }
        return try await ctrl.snapshotPNG()
    }

    public func close(sessionId: String) {
        if let ctrl = webViewSessions.removeValue(forKey: sessionId) {
            ctrl.onWindowClosed = nil
            ctrl.close()
        }
        if let handle = externalSessions.removeValue(forKey: sessionId), handle.openedByFlow {
            Task {
                await closeExternalTab(handle: handle)
            }
        }
    }

    public func closeAll() {
        let sessions = webViewSessions.values
        webViewSessions.removeAll()
        for ctrl in sessions {
            ctrl.onWindowClosed = nil
            ctrl.close()
        }
        let extHandles = externalSessions.values.filter(\.openedByFlow)
        externalSessions.removeAll()
        for h in extHandles {
            Task { await closeExternalTab(handle: h) }
        }
    }

    public func openInteractiveSelectorPicker(initialURL: String, onPicked: @escaping (String) -> Void) {
        let id = "picker_preview"
        if let existing = webViewSessions.removeValue(forKey: id) {
            existing.onWindowClosed = nil
            existing.close()
        }
        let ctrl = AutomatedWebViewController(id: id, showWindow: true)
        ctrl.onWindowClosed = { [weak self] in
            self?.webViewSessions.removeValue(forKey: id)
        }
        webViewSessions[id] = ctrl
        ctrl.window?.title = "Pick CSS Selector - Click any page element"
        ctrl.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        ctrl.onSelectorPicked = { [weak self] sel in
            self?.close(sessionId: id)
            onPicked(sel)
        }
        Task {
            if !initialURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try? await ctrl.navigate(to: initialURL)
            }
            ctrl.setSelectorPickerActive(true)
        }
    }

    public func navigateHistory(sessionId: String, direction: String) async throws {
        if let handle = externalSessions[sessionId] {
            let js: String
            switch direction {
            case "Back": js = "window.history.back(); return 'ok';"
            case "Forward": js = "window.history.forward(); return 'ok';"
            default: js = "window.location.reload(); return 'ok';"
            }
            _ = try await runExternalJS(handle: handle, script: js)
            return
        }
        guard let ctrl = webViewSessions[sessionId] else {
            throw NSError(domain: "BrowserBridge", code: 404, userInfo: [NSLocalizedDescriptionKey: "Browser session '\(sessionId)' not found"])
        }
        ctrl.navigateHistory(action: direction)
    }

    public func switchTab(sessionId: String, matchMode: String, target: String) async throws {
        guard var handle = externalSessions[sessionId] else {
            throw NSError(domain: "BrowserBridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Tab switching applies to Safari or Google Chrome sessions"])
        }
        let ext = handle.browserType
        if matchMode == "Tab index (1-based)" {
            let idx = max(1, Int(target.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1)
            let script = ext == "Safari"
                ? """
                  on run argv
                      set idx to (item 1 of argv) as integer
                      tell application "Safari"
                          set current tab of front window to tab idx of front window
                          return ((id of front window) as text) & "|" & (idx as text)
                      end tell
                  end run
                  """
                : """
                  on run argv
                      set idx to (item 1 of argv) as integer
                      tell application "Google Chrome"
                          set active tab index of front window to idx
                          return ((id of front window) as text) & "|" & (idx as text)
                      end tell
                  end run
                  """
            let raw = try await runAppleScript(script, arguments: [String(idx)])
            let parts = raw.split(separator: "|")
            handle.windowId = parts.first.flatMap { Int($0) }
            handle.tabIndex = parts.count > 1 ? Int(parts[1]) : idx
            externalSessions[sessionId] = handle
            return
        }

        let script: String
        if ext == "Safari" {
            script = """
            on run argv
                set queryText to item 1 of argv
                tell application "Safari"
                    set i to 1
                    repeat with t in tabs of front window
                        if (name of t contains queryText) or (URL of t contains queryText) then
                            set current tab of front window to t
                            return ((id of front window) as text) & "|" & (i as text)
                        end if
                        set i to i + 1
                    end repeat
                    error "No Safari tab matching " & queryText
                end tell
            end run
            """
        } else {
            script = """
            on run argv
                set queryText to item 1 of argv
                tell application "Google Chrome"
                    set i to 1
                    repeat with t in tabs of front window
                        if (title of t contains queryText) or (URL of t contains queryText) then
                            set active tab index of front window to i
                            return ((id of front window) as text) & "|" & (i as text)
                        end if
                        set i to i + 1
                    end repeat
                    error "No Chrome tab matching " & queryText
                end tell
            end run
            """
        }
        let raw = try await runAppleScript(script, arguments: [target])
        let parts = raw.split(separator: "|")
        handle.windowId = parts.first.flatMap { Int($0) }
        handle.tabIndex = parts.count > 1 ? Int(parts[1]) : nil
        externalSessions[sessionId] = handle
    }

    public func manageCookies(sessionId: String, operation: String, name: String, value: String, domain: String, path: String) async throws -> String {
        if let ctrl = webViewSessions[sessionId] {
            switch operation {
            case "Set cookie":
                try await ctrl.setCookie(name: name, value: value, domain: domain, path: path)
                return "ok"
            case "Clear cookies":
                await ctrl.clearCookies()
                return "cleared"
            default:
                let list = await ctrl.getCookies()
                let data = try JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted])
                return String(data: data, encoding: .utf8) ?? "[]"
            }
        }
        guard let handle = externalSessions[sessionId] else {
            throw NSError(domain: "BrowserBridge", code: 404, userInfo: [NSLocalizedDescriptionKey: "Browser session '\(sessionId)' not found"])
        }
        switch operation {
        case "Set cookie":
            let cookiePath = path.isEmpty ? "/" : path
            let cookieStr = "\(name)=\(value); path=\(cookiePath)" + (domain.isEmpty ? "" : "; domain=\(domain)")
            let js = "document.cookie = \(ProcessRunner.jsStringLiteral(cookieStr)); return 'ok';"
            return try await runExternalJS(handle: handle, script: js)
        case "Clear cookies":
            let js = "document.cookie.split(';').forEach(function(c){ document.cookie = c.replace(/^ +/, '').replace(/=.*/, '=;expires=' + new Date(0).toUTCString() + ';path=/'); }); return 'cleared';"
            return try await runExternalJS(handle: handle, script: js)
        default:
            return try await runExternalJS(handle: handle, script: "return document.cookie;")
        }
    }

    private func normalizeURL(_ url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = URL(string: trimmed), let scheme = parsed.scheme, !scheme.isEmpty {
            return trimmed
        }
        return "https://\(trimmed)"
    }

    private func launchExternal(browserType: String, url: String) async throws -> ExternalBrowserHandle {
        let normalizedURL = normalizeURL(url)
        let script: String
        if browserType == "Safari" {
            script = """
            on run argv
                set targetURL to item 1 of argv
                tell application "Safari"
                    activate
                    make new document with properties {URL:targetURL}
                    set wid to id of front window
                    set tidx to index of current tab of front window
                    return (wid as text) & "|" & (tidx as text)
                end tell
            end run
            """
        } else {
            script = """
            on run argv
                set targetURL to item 1 of argv
                tell application "Google Chrome"
                    activate
                    set w to make new window
                    set URL of active tab of w to targetURL
                    return ((id of w) as text) & "|1"
                end tell
            end run
            """
        }
        let raw = try await runAppleScript(script, arguments: [normalizedURL])
        let parts = raw.split(separator: "|")
        let handle = ExternalBrowserHandle(
            browserType: browserType,
            windowId: parts.first.flatMap { Int($0) },
            tabIndex: parts.count > 1 ? Int(parts[1]) : 1,
            openedByFlow: true
        )
        try await waitForExternalReady(handle: handle)
        return handle
    }

    private func navigateExternal(handle: ExternalBrowserHandle, url: String) async throws {
        let normalizedURL = normalizeURL(url)
        let widArg = handle.windowId.map(String.init) ?? ""
        let tidxArg = handle.tabIndex.map(String.init) ?? ""
        let script: String
        if handle.browserType == "Safari" {
            script = """
            on run argv
                set targetURL to item 1 of argv
                set widStr to item 2 of argv
                set tidxStr to item 3 of argv
                tell application "Safari"
                    activate
                    try
                        if widStr is not "" and tidxStr is not "" then
                            set w to window id (widStr as integer)
                            set t to tab (tidxStr as integer) of w
                            set URL of t to targetURL
                            return
                        end if
                    end try
                    if (count of documents) = 0 then make new document
                    set URL of front document to targetURL
                end tell
            end run
            """
        } else {
            script = """
            on run argv
                set targetURL to item 1 of argv
                set widStr to item 2 of argv
                set tidxStr to item 3 of argv
                tell application "Google Chrome"
                    activate
                    try
                        if widStr is not "" and tidxStr is not "" then
                            set w to window id (widStr as integer)
                            set t to tab (tidxStr as integer) of w
                            set URL of t to targetURL
                            return
                        end if
                    end try
                    if (count of windows) = 0 then make new window
                    set URL of active tab of front window to targetURL
                end tell
            end run
            """
        }
        _ = try await runAppleScript(script, arguments: [normalizedURL, widArg, tidxArg])
        try await waitForExternalReady(handle: handle)
    }

    private func waitForExternalReady(handle: ExternalBrowserHandle) async throws {
        let deadline = Date().addingTimeInterval(8.0)
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 250_000_000)
            if let state = try? await runExternalJS(handle: handle, script: "return document.readyState;"),
               state == "complete" || state == "interactive" {
                return
            }
        }
    }

    private func closeExternalTab(handle: ExternalBrowserHandle) async {
        guard let wid = handle.windowId else { return }
        let tidx = handle.tabIndex ?? 1
        let script: String
        if handle.browserType == "Safari" {
            script = """
            on run argv
                set wid to (item 1 of argv) as integer
                set tidx to (item 2 of argv) as integer
                tell application "Safari"
                    try
                        set w to window id wid
                        if (count of tabs of w) <= 1 then
                            close w
                        else
                            close tab tidx of w
                        end if
                    end try
                end tell
            end run
            """
        } else {
            script = """
            on run argv
                set wid to (item 1 of argv) as integer
                set tidx to (item 2 of argv) as integer
                tell application "Google Chrome"
                    try
                        set w to window id wid
                        if (count of tabs of w) <= 1 then
                            close w
                        else
                            close tab tidx of w
                        end if
                    end try
                end tell
            end run
            """
        }
        _ = try? await runAppleScript(script, arguments: [String(wid), String(tidx)])
    }

    private func runExternalJS(handle: ExternalBrowserHandle, script: String) async throws -> String {
        let wrappedJS = "(function(){\n\(script)\n})()"
        let widArg = handle.windowId.map(String.init) ?? ""
        let tidxArg = handle.tabIndex.map(String.init) ?? ""
        let appleScript: String
        if handle.browserType == "Safari" {
            appleScript = """
            on run argv
                set jsCode to item 1 of argv
                set widStr to item 2 of argv
                set tidxStr to item 3 of argv
                tell application "Safari"
                    if widStr is not "" and tidxStr is not "" then
                        try
                            set w to window id (widStr as integer)
                            set t to tab (tidxStr as integer) of w
                            return do JavaScript jsCode in t
                        end try
                    end if
                    return do JavaScript jsCode in front document
                end tell
            end run
            """
        } else {
            appleScript = """
            on run argv
                set jsCode to item 1 of argv
                set widStr to item 2 of argv
                set tidxStr to item 3 of argv
                tell application "Google Chrome"
                    if widStr is not "" and tidxStr is not "" then
                        try
                            set w to window id (widStr as integer)
                            set t to tab (tidxStr as integer) of w
                            return execute t javascript jsCode
                        end try
                    end if
                    return execute active tab of front window javascript jsCode
                end tell
            end run
            """
        }
        return try await runAppleScript(appleScript, arguments: [wrappedJS, widArg, tidxArg])
    }

    public func runAppleScript(_ source: String, arguments: [String] = []) async throws -> String {
        let res = try await ProcessRunner.runAppleScript(source, arguments: arguments)
        if res.exitCode != 0 {
            throw NSError(domain: "AppleScript", code: Int(res.exitCode), userInfo: [NSLocalizedDescriptionKey: res.stderr])
        }
        return res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

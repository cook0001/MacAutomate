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

import Foundation

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension ActionExecutorRegistry {
    /// Searches document, open shadow roots, and accessible same-origin iframes for CSS selectors.
    private static let deepQueryHelperJS = """
    function __maQuery(sel, root) {
      root = root || document;
      var direct = root.querySelector(sel);
      if (direct) return direct;
      var nodes = root.querySelectorAll('*');
      for (var i = 0; i < nodes.length; i++) {
        var n = nodes[i];
        if (n.shadowRoot) {
          var hit = __maQuery(sel, n.shadowRoot);
          if (hit) return hit;
        }
        if (n.tagName === 'IFRAME') {
          try {
            if (n.contentDocument) {
              var fhit = __maQuery(sel, n.contentDocument);
              if (fhit) return fhit;
            }
          } catch (e) {}
        }
      }
      return null;
    }
    function __maQueryAll(sel, root) {
      root = root || document;
      var out = Array.from(root.querySelectorAll(sel));
      var nodes = root.querySelectorAll('*');
      for (var i = 0; i < nodes.length; i++) {
        var n = nodes[i];
        if (n.shadowRoot) out = out.concat(__maQueryAll(sel, n.shadowRoot));
        if (n.tagName === 'IFRAME') {
          try {
            if (n.contentDocument) out = out.concat(__maQueryAll(sel, n.contentDocument));
          } catch (e) {}
        }
      }
      return out;
    }
    """

    func registerBrowserHTTP() {
        // MARK: HTTP
        register("http.invoke") { step, ctx in
            let urlStr = try ctx.evalString(step, "URL").trimmingCharacters(in: .whitespacesAndNewlines)
            let method = try ctx.evalString(step, "Method")
            let contentType = try ctx.evalString(step, "ContentType")
            let headersRaw = try ctx.evalString(step, "Headers")
            let bodyRaw = try ctx.evalString(step, "Body")
            let timeout = max(1.0, try ctx.evalDouble(step, "TimeoutSeconds"))
            let followRedirects = try ctx.evalBool(step, "FollowRedirects")

            guard let url = URL(string: urlStr),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                throw FlowRuntimeError("Invalid HTTP/HTTPS URL '\(urlStr)'")
            }
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.httpMethod = method.isEmpty ? "GET" : method
            if !contentType.isEmpty && req.httpMethod != "GET" && req.httpMethod != "HEAD" {
                req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
            if !headersRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let parsed = try? JSONSerialization.jsonObject(with: Data(headersRaw.utf8)) as? [String: Any] {
                    for (k, v) in parsed { req.setValue(String(describing: v), forHTTPHeaderField: k) }
                } else {
                    for line in headersRaw.components(separatedBy: .newlines) {
                        if let colon = line.firstIndex(of: ":") {
                            let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                            let v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                            if !k.isEmpty { req.setValue(v, forHTTPHeaderField: k) }
                        }
                    }
                }
            }
            if !bodyRaw.isEmpty && req.httpMethod != "GET" && req.httpMethod != "HEAD" {
                req.httpBody = Data(bodyRaw.utf8)
            }

            let data: Data
            let resp: URLResponse
            if followRedirects {
                (data, resp) = try await URLSession.shared.data(for: req)
            } else {
                let delegate = NoRedirectSessionDelegate()
                let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                (data, resp) = try await session.data(for: req)
            }

            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            let respText = String(data: data, encoding: .utf8) ?? data.base64EncodedString()
            var respHeaders: [String: PADValue] = [:]
            if let allHeaders = http?.allHeaderFields {
                for (k, v) in allHeaders {
                    respHeaders[String(describing: k)] = .text(String(describing: v))
                }
            }
            ctx.setOutput(step, key: "WebServiceResponse", value: .text(respText))
            ctx.setOutput(step, key: "ResponseHeaders", value: .object(respHeaders))
            ctx.setOutput(step, key: "StatusCode", value: .number(Double(status)))
        }

        register("http.download") { step, ctx in
            let urlStr = try ctx.evalString(step, "URL").trimmingCharacters(in: .whitespacesAndNewlines)
            let dest = ProcessRunner.expandPath(try ctx.evalString(step, "DestinationPath"))
            let timeout = max(1.0, try ctx.evalDouble(step, "TimeoutSeconds"))
            guard let url = URL(string: urlStr),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                throw FlowRuntimeError("Invalid HTTP/HTTPS download URL '\(urlStr)'")
            }
            let req = URLRequest(url: url, timeoutInterval: timeout)
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw FlowRuntimeError("Download failed with HTTP \(http.statusCode)")
            }
            let destURL = URL(fileURLWithPath: dest)
            try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destURL, options: .atomic)
            ctx.setOutput(step, key: "DownloadedFile", value: .file(PADFileInfo(fullName: destURL.path)))
        }

        // MARK: Browser Automation
        register("browser.launch") { step, ctx in
            let type = try ctx.evalString(step, "BrowserType")
            let url = try ctx.evalString(step, "InitialURL")
            let show = try ctx.evalBool(step, "ShowWindow")
            let sid = try await BrowserBridgeService.shared.launch(browserType: type, url: url, showWindow: show)
            ctx.browserSessionIds.insert(sid)
            ctx.setOutput(step, key: "Browser", value: .browserInstance(sid))
        }

        register("browser.attach") { step, ctx in
            let type = try ctx.evalString(step, "BrowserType")
            let matchMode = try ctx.evalString(step, "AttachMode")
            let target = matchMode == "Foreground tab" ? "" : (try ctx.evalString(step, "Target"))
            let sid = try await BrowserBridgeService.shared.attach(browserType: type, matchMode: matchMode, target: target)
            ctx.browserSessionIds.insert(sid)
            ctx.setOutput(step, key: "Browser", value: .browserInstance(sid))
        }

        register("browser.go_to") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let url = try ctx.evalString(step, "URL")
            try await BrowserBridgeService.shared.goTo(sessionId: sid, url: url)
        }

        register("browser.click_link") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Element not found: " + sel);
            el.scrollIntoView({ block: 'center', inline: 'center' });
            el.click();
            return "clicked";
            """
            _ = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
        }

        register("browser.populate_field") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let textLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Text"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Field not found: " + sel);
            el.focus();
            var nativeSetter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')
                || Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype, 'value');
            if (nativeSetter && nativeSetter.set && (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA')) {
              nativeSetter.set.call(el, \(textLit));
            } else {
              el.value = \(textLit);
            }
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
            return "populated";
            """
            _ = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
        }

        register("browser.press_button") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Button not found: " + sel);
            el.scrollIntoView({ block: 'center', inline: 'center' });
            el.click();
            return "pressed";
            """
            _ = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
        }

        register("browser.select_dropdown") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let optLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "OptionValue"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var opt = \(optLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Dropdown not found: " + sel);
            for (var i = 0; i < el.options.length; i++) {
              if (el.options[i].value === opt || el.options[i].text === opt) {
                el.selectedIndex = i;
                el.dispatchEvent(new Event('change', { bubbles: true }));
                return el.value;
              }
            }
            throw new Error("Option not found: " + opt);
            """
            _ = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
        }

        register("browser.get_details") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let detail = try ctx.evalString(step, "Detail")
            let expr: String
            switch detail {
            case "Current URL": expr = "return window.location.href;"
            case "Web page text": expr = "return document.body ? document.body.innerText : '';"
            case "Web page HTML source": expr = "return document.documentElement.outerHTML;"
            default: expr = "return document.title;"
            }
            let out = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: expr)
            ctx.setOutput(step, key: "WebPageProperty", value: .text(out))
        }

        register("browser.get_element_details") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let attrLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Attribute"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var attr = \(attrLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Element not found: " + sel);
            if (attr === "textContent") return el.textContent || "";
            if (attr === "innerText") return el.innerText || "";
            if (attr === "innerHTML") return el.innerHTML || "";
            if (attr === "value") return el.value || "";
            return el.getAttribute(attr) || "";
            """
            let out = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
            ctx.setOutput(step, key: "AttributeValue", value: .text(out))
        }

        register("browser.extract_data") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let rowSelLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "RowSelector"))
            let colSelsRaw = (try? ctx.evalString(step, "ColumnSelectors"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let nextSel = (try? ctx.evalString(step, "NextPageSelector"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let maxPages = max(1, (try? ctx.evalInt(step, "MaxPages")) ?? 1)
            let colSels = colSelsRaw.isEmpty
                ? []
                : colSelsRaw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let colSelsJSON = (try? String(data: JSONSerialization.data(withJSONObject: colSels), encoding: .utf8)) ?? "[]"

            var allRows: [[PADValue]] = []
            var headers: [String] = []

            for page in 1...maxPages {
                let script = """
                \(Self.deepQueryHelperJS)
                var rows = __maQueryAll(\(rowSelLit));
                var colSels = \(colSelsJSON);
                var headerCells = [];
                var out = [];
                rows.forEach(function(r, idx) {
                  if (colSels.length > 0) {
                    out.push(colSels.map(function(cs) {
                      var node = r.querySelector(cs);
                      return node ? (node.innerText || node.textContent || '').trim() : '';
                    }));
                    return;
                  }
                  var ths = Array.from(r.querySelectorAll('th'));
                  var tds = Array.from(r.querySelectorAll('td'));
                  if (idx === 0 && ths.length > 0 && tds.length === 0) {
                    headerCells = ths.map(function(c) { return (c.innerText || '').trim(); });
                  } else if (tds.length > 0 || ths.length > 0) {
                    var cells = tds.length > 0 ? tds : ths;
                    out.push(cells.map(function(c) { return (c.innerText || '').trim(); }));
                  } else {
                    out.push([(r.innerText || '').trim()]);
                  }
                });
                return JSON.stringify({ headers: headerCells, rows: out });
                """
                let json = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
                if let parsed = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
                    if headers.isEmpty, let hdrs = parsed["headers"] as? [String], !hdrs.isEmpty {
                        headers = hdrs
                    }
                    if let arr = parsed["rows"] as? [[String]] {
                        allRows.append(contentsOf: arr.map { $0.map { PADValue.text($0) } })
                    }
                }

                if page < maxPages, !nextSel.isEmpty {
                    let nextLit = ProcessRunner.jsStringLiteral(nextSel)
                    let clickNextJS = """
                    \(Self.deepQueryHelperJS)
                    var btn = __maQuery(\(nextLit));
                    if (!btn || btn.disabled || btn.getAttribute('aria-disabled') === 'true') return '0';
                    btn.click();
                    return '1';
                    """
                    let clicked = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: clickNextJS)
                    if clicked != "1" { break }
                    try await Task.sleep(nanoseconds: 700_000_000)
                }
            }

            let maxCols = max(headers.count, allRows.map(\.count).max() ?? 1)
            let cols = headers.count >= maxCols
                ? headers
                : (1...max(1, maxCols)).map { i in i <= headers.count ? headers[i - 1] : "Column\(i)" }
            ctx.setOutput(step, key: "DataFromWebPage", value: .dataTable(PADDataTable(columns: cols, rows: allRows)))
        }

        register("browser.run_js") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let script = try ctx.evalString(step, "Script")
            let out = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
            ctx.setOutput(step, key: "Result", value: .text(out))
        }

        register("browser.wait_content") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let mode = try ctx.evalString(step, "Mode")
            let rawTarget = try ctx.evalString(step, "Target")
            let targetLit = ProcessRunner.jsStringLiteral(rawTarget)
            let timeout = max(0.2, try ctx.evalDouble(step, "TimeoutSeconds"))
            let deadline = Date().addingTimeInterval(timeout)
            let checkJS = mode == "CSS selector"
                ? "\(Self.deepQueryHelperJS)\nreturn __maQuery(\(targetLit)) !== null ? '1' : '0';"
                : "return (document.body && document.body.innerText.indexOf(\(targetLit)) >= 0) ? '1' : '0';"

            while Date() < deadline {
                try Task.checkCancellation()
                do {
                    let found = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: checkJS)
                    if found == "1" { return }
                } catch let err as NSError where err.domain == "BrowserBridge" && err.code == 404 {
                    throw err
                } catch {
                    // Retry transient page transition errors until timeout.
                }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            throw FlowRuntimeError("Timed out waiting for web content '\(rawTarget)'")
        }

        register("browser.screenshot") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let png = try await BrowserBridgeService.shared.screenshot(sessionId: sid)
            let saveTo = try ctx.evalString(step, "SaveToFile")
            if !saveTo.isEmpty {
                let path = ProcessRunner.expandPath(saveTo)
                let url = URL(fileURLWithPath: path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try png.write(to: url, options: .atomic)
                ctx.setOutput(step, key: "WebScreenshot", value: .file(PADFileInfo(fullName: path)))
            } else {
                ctx.setOutput(step, key: "WebScreenshot", value: .image(png))
            }
        }

        register("browser.close") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            ctx.browserSessionIds.remove(sid)
            await BrowserBridgeService.shared.close(sessionId: sid)
        }

        register("browser.navigate_action") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let dir = try ctx.evalString(step, "Direction")
            try await BrowserBridgeService.shared.navigateHistory(sessionId: sid, direction: dir)
        }

        register("browser.hover") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let selLit = ProcessRunner.jsStringLiteral(try ctx.evalString(step, "Selector"))
            let script = """
            \(Self.deepQueryHelperJS)
            var sel = \(selLit);
            var el = __maQuery(sel);
            if (!el) throw new Error("Element not found: " + sel);
            el.scrollIntoView({ block: 'center', inline: 'center' });
            ['mouseover', 'mouseenter', 'mousemove'].forEach(function(t) {
              el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window }));
            });
            return "hovered";
            """
            _ = try await BrowserBridgeService.shared.executeJS(sessionId: sid, script: script)
        }

        register("browser.switch_tab") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let mode = try ctx.evalString(step, "MatchMode")
            let target = try ctx.evalString(step, "Target")
            try await BrowserBridgeService.shared.switchTab(sessionId: sid, matchMode: mode, target: target)
        }

        register("browser.cookies") { step, ctx in
            let sid = try Self.browserSessionId(step, ctx)
            let op = try ctx.evalString(step, "Operation")
            let isSet = op == "Set cookie"
            let name = isSet ? (try ctx.evalString(step, "CookieName")) : ""
            let val = isSet ? (try ctx.evalString(step, "CookieValue")) : ""
            let domain = isSet ? (try ctx.evalString(step, "Domain")) : ""
            let path = isSet ? (try ctx.evalString(step, "Path")) : "/"
            let result = try await BrowserBridgeService.shared.manageCookies(
                sessionId: sid,
                operation: op,
                name: name,
                value: val,
                domain: domain,
                path: path
            )
            ctx.setOutput(step, key: "Cookies", value: .text(result))
        }
    }

    private static func browserSessionId(_ step: FlowStep, _ ctx: ExecutionContext) throws -> String {
        let val = try ctx.evalValue(step, "Browser")
        if case .browserInstance(let id) = val { return id }
        return val.asString
    }
}

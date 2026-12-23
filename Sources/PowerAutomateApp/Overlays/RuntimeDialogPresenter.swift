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
import UniformTypeIdentifiers

private final class FlippedStackContainer: NSView {
    override var isFlipped: Bool { true }
}

private final class DialogPanelDelegate: NSObject, NSWindowDelegate {
    var onClose: (() -> Void)?
    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

@MainActor
private final class RadioGroupCoordinator: NSObject {
    var buttons: [NSButton] = []

    @objc func radioClicked(_ sender: NSButton) {
        for btn in buttons {
            btn.state = (btn === sender) ? .on : .off
        }
    }
}

@MainActor
private final class ButtonActionTarget: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }
    @objc func invoke() {
        handler()
    }
}

@MainActor
public final class RuntimeDialogPresenter: FlowDialogPresenter {
    public static let shared = RuntimeDialogPresenter()
    private var cancelHandlers: [UUID: () -> Void] = [:]

    public init() {}

    public func cancelActiveDialog() {
        let handlers = Array(cancelHandlers.values)
        cancelHandlers.removeAll()
        for cancel in handlers {
            cancel()
        }
    }

    public func presentDialog(_ request: DialogRequest) async -> DialogResponse {
        if Task.isCancelled {
            return DialogResponse(buttonPressed: "Cancel", value: .empty)
        }
        NSApp.activate()
        switch request.kind {
        case .message(let title, let message, let icon, let buttons):
            return await presentMessagePanel(title: title, message: message, icon: icon, buttons: buttons)
        case .input(let title, let message, let defaultValue, let inputType):
            return await presentInputPanel(title: title, message: message, defaultValue: defaultValue, inputType: inputType)
        case .selectDate(let title, let message, let includeTime):
            return await presentDatePanel(title: title, message: message, includeTime: includeTime)
        case .selectFromList(let title, let message, let items, let allowMultiple):
            return await presentListPanel(title: title, message: message, items: items, allowMultiple: allowMultiple)
        case .selectFile(let title, let initialFolder, let allowedExtensions, let allowMultiple):
            return await presentFilePanel(title: title, initialFolder: initialFolder, allowedExtensions: allowedExtensions, allowMultiple: allowMultiple)
        case .selectFolder(let description, let initialFolder):
            return await presentFolderPanel(description: description, initialFolder: initialFolder)
        case .customForm(let title, let message, let fields, let submitLabel):
            return await presentCustomFormPanel(title: title, message: message, fields: fields, submitLabel: submitLabel)
        }
    }

    // MARK: - Non-Blocking File / Folder Panels

    private func presentFilePanel(
        title: String,
        initialFolder: String,
        allowedExtensions: [String],
        allowMultiple: Bool
    ) async -> DialogResponse {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowMultiple
        if !initialFolder.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: ProcessRunner.expandPath(initialFolder))
        }
        let cleanedExts = allowedExtensions
            .map { $0.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ". \t\r\n")) }
            .filter { !$0.isEmpty }
        if !cleanedExts.isEmpty {
            let types = cleanedExts.compactMap { UTType(filenameExtension: $0) }
            if !types.isEmpty {
                panel.allowedContentTypes = types
            }
        }

        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<DialogResponse, Never>) in
                var resolved = false
                let finish: (DialogResponse) -> Void = { [weak self] resp in
                    guard !resolved else { return }
                    resolved = true
                    self?.cancelHandlers.removeValue(forKey: token)
                    cont.resume(returning: resp)
                }
                self.cancelHandlers[token] = {
                    panel.cancel(nil)
                    finish(DialogResponse(buttonPressed: "Cancel", value: .text("")))
                }
                panel.begin { res in
                    if res == .OK {
                        if allowMultiple {
                            finish(DialogResponse(buttonPressed: "OK", value: .list(panel.urls.map { .file(PADFileInfo(fullName: $0.path)) })))
                        } else {
                            let path = panel.url?.path ?? ""
                            finish(DialogResponse(buttonPressed: "OK", value: path.isEmpty ? .text("") : .file(PADFileInfo(fullName: path))))
                        }
                    } else {
                        finish(DialogResponse(buttonPressed: "Cancel", value: .text("")))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelHandlers.removeValue(forKey: token)?()
            }
        }
    }

    private func presentFolderPanel(description: String, initialFolder: String) async -> DialogResponse {
        let panel = NSOpenPanel()
        panel.message = description
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if !initialFolder.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: ProcessRunner.expandPath(initialFolder))
        }

        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<DialogResponse, Never>) in
                var resolved = false
                let finish: (DialogResponse) -> Void = { [weak self] resp in
                    guard !resolved else { return }
                    resolved = true
                    self?.cancelHandlers.removeValue(forKey: token)
                    cont.resume(returning: resp)
                }
                self.cancelHandlers[token] = {
                    panel.cancel(nil)
                    finish(DialogResponse(buttonPressed: "Cancel", value: .text("")))
                }
                panel.begin { res in
                    if res == .OK, let path = panel.url?.path {
                        finish(DialogResponse(buttonPressed: "OK", value: .folder(PADFolderInfo(fullName: path))))
                    } else {
                        finish(DialogResponse(buttonPressed: "Cancel", value: .text("")))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelHandlers.removeValue(forKey: token)?()
            }
        }
    }

    // MARK: - Non-Blocking Custom Panels (Keep Designer/Console Stop Responsive)

    private func presentCustomPanel(
        title: String,
        message: String,
        iconSymbol: String? = nil,
        accessoryView: NSView?,
        buttonTitles: [String],
        initialFocus: NSView? = nil,
        extraRetained: [AnyObject] = [],
        valueProvider: @escaping (String) -> PADValue
    ) async -> DialogResponse {
        let token = UUID()
        let contentWidth: CGFloat = 380

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: contentWidth + 40, height: 180),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = title.isEmpty ? "Mac Automate" : title
        panel.level = .floating
        panel.isReleasedWhenClosed = false

        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 12
        rootStack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        if !message.isEmpty || iconSymbol != nil {
            let header = NSStackView()
            header.orientation = .horizontal
            header.alignment = .top
            header.spacing = 10
            if let sym = iconSymbol, let img = NSImage(systemSymbolName: sym, accessibilityDescription: nil) {
                let iv = NSImageView(image: img)
                iv.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 22, weight: .regular)
                iv.contentTintColor = sym.contains("exclamation") ? .systemOrange : (sym.contains("xmark") ? .systemRed : .controlAccentColor)
                header.addArrangedSubview(iv)
            }
            if !message.isEmpty {
                let msgLabel = NSTextField(wrappingLabelWithString: message)
                msgLabel.font = .systemFont(ofSize: 13)
                msgLabel.preferredMaxLayoutWidth = contentWidth - (iconSymbol == nil ? 0 : 34)
                header.addArrangedSubview(msgLabel)
            }
            rootStack.addArrangedSubview(header)
        }

        if let accessoryView {
            accessoryView.translatesAutoresizingMaskIntoConstraints = false
            rootStack.addArrangedSubview(accessoryView)
        }

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.alignment = .centerY

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        buttonRow.addArrangedSubview(spacer)

        var targets: [AnyObject] = extraRetained
        let delegate = DialogPanelDelegate()
        targets.append(delegate)
        panel.delegate = delegate

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<DialogResponse, Never>) in
                var resolved = false
                let finish: (DialogResponse) -> Void = { [weak self] resp in
                    guard !resolved else { return }
                    resolved = true
                    self?.cancelHandlers.removeValue(forKey: token)
                    panel.delegate = nil
                    panel.orderOut(nil)
                    _ = targets.count
                    cont.resume(returning: resp)
                }

                delegate.onClose = {
                    finish(DialogResponse(buttonPressed: "Cancel", value: .empty))
                }
                self.cancelHandlers[token] = {
                    finish(DialogResponse(buttonPressed: "Cancel", value: .empty))
                }

                // Render secondary buttons left-to-right, primary button on the right (standard macOS order).
                let ordered = Array(buttonTitles.reversed())
                for label in ordered {
                    let target = ButtonActionTarget {
                        finish(DialogResponse(buttonPressed: label, value: valueProvider(label)))
                    }
                    targets.append(target)
                    let btn = NSButton(title: label, target: target, action: #selector(ButtonActionTarget.invoke))
                    btn.bezelStyle = .rounded
                    if label == buttonTitles.first {
                        btn.keyEquivalent = "\r"
                    } else if label == "Cancel" {
                        btn.keyEquivalent = "\u{1B}"
                    }
                    buttonRow.addArrangedSubview(btn)
                }

                rootStack.addArrangedSubview(buttonRow)
                buttonRow.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

                let contentView = NSView()
                contentView.addSubview(rootStack)
                NSLayoutConstraint.activate([
                    rootStack.topAnchor.constraint(equalTo: contentView.topAnchor),
                    rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                    rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                    rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
                ])
                panel.contentView = contentView
                contentView.layoutSubtreeIfNeeded()
                let fitting = rootStack.fittingSize
                panel.setContentSize(NSSize(width: max(contentWidth + 40, fitting.width), height: max(110, fitting.height)))
                panel.center()
                panel.makeKeyAndOrderFront(nil)
                if let initialFocus {
                    panel.makeFirstResponder(initialFocus)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelHandlers.removeValue(forKey: token)?()
            }
        }
    }

    private func presentMessagePanel(title: String, message: String, icon: String, buttons: String) async -> DialogResponse {
        let symbol: String?
        switch icon {
        case "Warning": symbol = "exclamationmark.triangle.fill"
        case "Error": symbol = "xmark.octagon.fill"
        case "Question": symbol = "questionmark.circle.fill"
        case "None": symbol = nil
        default: symbol = "info.circle.fill"
        }
        let labels: [String]
        switch buttons {
        case "OK / Cancel": labels = ["OK", "Cancel"]
        case "Yes / No": labels = ["Yes", "No"]
        case "Yes / No / Cancel": labels = ["Yes", "No", "Cancel"]
        default: labels = ["OK"]
        }
        return await presentCustomPanel(
            title: title,
            message: message,
            iconSymbol: symbol,
            accessoryView: nil,
            buttonTitles: labels,
            valueProvider: { _ in .empty }
        )
    }

    private func presentInputPanel(title: String, message: String, defaultValue: String, inputType: String) async -> DialogResponse {
        let accessory: NSView
        let focusView: NSView
        let reader: () -> String

        if inputType == "Multiline" {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: 110))
            scroll.hasVerticalScroller = true
            scroll.borderType = .bezelBorder
            let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 380, height: 110))
            tv.isVerticallyResizable = true
            tv.isHorizontallyResizable = false
            tv.autoresizingMask = [.width]
            tv.textContainer?.widthTracksTextView = true
            tv.string = defaultValue
            tv.font = .systemFont(ofSize: 13)
            scroll.documentView = tv
            scroll.widthAnchor.constraint(equalToConstant: 380).isActive = true
            scroll.heightAnchor.constraint(equalToConstant: 110).isActive = true
            accessory = scroll
            focusView = tv
            reader = { tv.string }
        } else if inputType == "Password" {
            let pf = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
            pf.stringValue = defaultValue
            pf.widthAnchor.constraint(equalToConstant: 380).isActive = true
            accessory = pf
            focusView = pf
            reader = { pf.stringValue }
        } else {
            let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
            tf.stringValue = defaultValue
            tf.widthAnchor.constraint(equalToConstant: 380).isActive = true
            accessory = tf
            focusView = tf
            reader = { tf.stringValue }
        }

        return await presentCustomPanel(
            title: title,
            message: message,
            accessoryView: accessory,
            buttonTitles: ["OK", "Cancel"],
            initialFocus: focusView,
            valueProvider: { btn in btn == "OK" ? .text(reader()) : .text("") }
        )
    }

    private func presentDatePanel(title: String, message: String, includeTime: Bool) async -> DialogResponse {
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 260, height: 30))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = includeTime ? [.yearMonthDay, .hourMinuteSecond] : [.yearMonthDay]
        picker.dateValue = Date()
        picker.widthAnchor.constraint(equalToConstant: 260).isActive = true

        return await presentCustomPanel(
            title: title,
            message: message,
            accessoryView: picker,
            buttonTitles: ["OK", "Cancel"],
            initialFocus: picker,
            valueProvider: { _ in .date(picker.dateValue) }
        )
    }

    private func presentListPanel(title: String, message: String, items: [String], allowMultiple: Bool) async -> DialogResponse {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: 170))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 380).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 170).isActive = true

        let container = FlippedStackContainer()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let radioCoordinator = RadioGroupCoordinator()
        var buttons: [NSButton] = []
        for (idx, item) in items.enumerated() {
            let btn: NSButton
            if allowMultiple {
                btn = NSButton(checkboxWithTitle: item, target: nil, action: nil)
            } else {
                btn = NSButton(radioButtonWithTitle: item, target: radioCoordinator, action: #selector(RadioGroupCoordinator.radioClicked(_:)))
            }
            btn.state = idx == 0 ? .on : .off
            stack.addArrangedSubview(btn)
            buttons.append(btn)
        }
        radioCoordinator.buttons = buttons

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        container.frame = NSRect(x: 0, y: 0, width: 360, height: max(168, CGFloat(items.count) * 26 + 16))
        scroll.documentView = container

        return await presentCustomPanel(
            title: title,
            message: message,
            accessoryView: scroll,
            buttonTitles: ["OK", "Cancel"],
            extraRetained: [radioCoordinator],
            valueProvider: { btn in
                guard btn == "OK" else { return .empty }
                let chosen = buttons.filter { $0.state == .on }.map(\.title)
                return allowMultiple ? .list(chosen.map { .text($0) }) : .text(chosen.first ?? "")
            }
        )
    }

    private func presentCustomFormPanel(
        title: String,
        message: String,
        fields: [CustomFormFieldSpec],
        submitLabel: String
    ) async -> DialogResponse {
        let container = FlippedStackContainer()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false

        var readers: [(String, () -> PADValue)] = []
        var firstFocusable: NSView?
        var estimatedHeight: CGFloat = 16

        for field in fields {
            let fType = field.type.lowercased()
            if fType == "checkbox" {
                let btn = NSButton(checkboxWithTitle: field.label, target: nil, action: nil)
                btn.state = (field.defaultValue.lowercased() == "true" || field.defaultValue == "1") ? .on : .off
                stack.addArrangedSubview(btn)
                readers.append((field.key, { .boolean(btn.state == .on) }))
                estimatedHeight += 28
                continue
            }

            let label = NSTextField(labelWithString: field.label)
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            stack.addArrangedSubview(label)
            estimatedHeight += 20

            switch fType {
            case "select":
                let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 350, height: 26), pullsDown: false)
                popup.addItems(withTitles: field.options)
                if !field.defaultValue.isEmpty, field.options.contains(field.defaultValue) {
                    popup.selectItem(withTitle: field.defaultValue)
                }
                popup.widthAnchor.constraint(equalToConstant: 350).isActive = true
                stack.addArrangedSubview(popup)
                readers.append((field.key, { .text(popup.titleOfSelectedItem ?? "") }))
                if firstFocusable == nil { firstFocusable = popup }
                estimatedHeight += 36
            case "password":
                let pf = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 24))
                pf.stringValue = field.defaultValue
                pf.widthAnchor.constraint(equalToConstant: 350).isActive = true
                stack.addArrangedSubview(pf)
                readers.append((field.key, { .text(pf.stringValue) }))
                if firstFocusable == nil { firstFocusable = pf }
                estimatedHeight += 34
            case "multiline":
                let sc = NSScrollView(frame: NSRect(x: 0, y: 0, width: 350, height: 74))
                sc.hasVerticalScroller = true
                sc.borderType = .bezelBorder
                let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 350, height: 74))
                tv.isVerticallyResizable = true
                tv.isHorizontallyResizable = false
                tv.autoresizingMask = [.width]
                tv.textContainer?.widthTracksTextView = true
                tv.string = field.defaultValue
                tv.font = .systemFont(ofSize: 12.5)
                sc.documentView = tv
                sc.widthAnchor.constraint(equalToConstant: 350).isActive = true
                sc.heightAnchor.constraint(equalToConstant: 74).isActive = true
                stack.addArrangedSubview(sc)
                readers.append((field.key, { .text(tv.string) }))
                if firstFocusable == nil { firstFocusable = tv }
                estimatedHeight += 84
            default:
                let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 24))
                tf.stringValue = field.defaultValue
                tf.widthAnchor.constraint(equalToConstant: 350).isActive = true
                stack.addArrangedSubview(tf)
                readers.append((field.key, { .text(tf.stringValue) }))
                if firstFocusable == nil { firstFocusable = tf }
                estimatedHeight += 34
            }
        }

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        let scrollHeight = min(360, max(64, estimatedHeight))
        container.frame = NSRect(x: 0, y: 0, width: 364, height: max(scrollHeight, estimatedHeight))

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: scrollHeight))
        scroll.hasVerticalScroller = estimatedHeight > 360
        scroll.drawsBackground = false
        scroll.documentView = container
        scroll.widthAnchor.constraint(equalToConstant: 380).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: scrollHeight).isActive = true

        return await presentCustomPanel(
            title: title,
            message: message,
            accessoryView: scroll,
            buttonTitles: [submitLabel, "Cancel"],
            initialFocus: firstFocusable,
            valueProvider: { btn in
                guard btn == submitLabel else { return .object([:]) }
                var output: [String: PADValue] = [:]
                for (key, read) in readers {
                    output[key] = read()
                }
                return .object(output)
            }
        )
    }
}

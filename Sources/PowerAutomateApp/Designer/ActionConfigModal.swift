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

struct ActionConfigModal: View {
    let definition: ActionDefinition
    @State var step: FlowStep
    let availableVariables: [DiscoveredVariable]
    let uiElements: [PADUIElementRef]
    let imageAssets: [FlowImageAsset]
    let subflows: [String]
    let labelsInSubflow: [String]
    let onCaptureUIElement: (@escaping (PADUIElementRef) -> Void) -> Void
    let onCaptureImageAsset: (@escaping (FlowImageAsset) -> Void) -> Void
    let onSave: (FlowStep) -> Void
    let onCancel: () -> Void

    @State private var showOutputs = true
    @State private var showAdvanced = false
    @State private var showNote = false
    @State private var showOnError = false
    @State private var activeVarPickerKey: String? = nil
    @State private var activeWebPickerKey: String? = nil
    @State private var webPickerURL = "https://example.com"
    @State private var cachedCredentials: [VaultCredentialSummary] = []
    @State private var validationError: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CategoryBadgeView(category: definition.category, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(definition.name)
                        .font(.system(size: 15.5, weight: .semibold))
                    Text(definition.description)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(PADTheme.surfaceSecondary)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    coordinateQuickTools

                    if definition.id == "variables.set", let targetOut = definition.outputs.first {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Text("Variable")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("*").foregroundStyle(PADTheme.errorRed)
                            }
                            TextField(targetOut.defaultVarName, text: Binding(
                                get: { step.outputVariables[targetOut.key] ?? targetOut.defaultVarName },
                                set: { step.outputVariables[targetOut.key] = $0.trimmingCharacters(in: CharacterSet(charactersIn: "% ")) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))
                        }
                    }

                    ForEach(primaryVisibleParameters) { param in
                        parameterRow(param)
                    }

                    if !advancedVisibleParameters.isEmpty {
                        DisclosureGroup(isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(advancedVisibleParameters) { param in
                                    parameterRow(param)
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            Text("Advanced")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .padding(10)
                        .background(PADTheme.surfaceSecondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !definition.outputs.isEmpty && definition.id != "variables.set" {
                        DisclosureGroup(isExpanded: $showOutputs) {
                            VStack(spacing: 8) {
                                ForEach(definition.outputs) { outSpec in
                                    outputRow(outSpec)
                                }
                            }
                            .padding(.top, 6)
                        } label: {
                            Text("Variables produced")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .padding(10)
                        .background(PADTheme.surfaceSecondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if definition.id != "flow.comment" {
                        DisclosureGroup(isExpanded: $showNote) {
                            TextField("Optional note displayed below this step", text: Binding(
                                get: { step.comment ?? "" },
                                set: { step.comment = $0.isEmpty ? nil : $0 }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .padding(.top, 6)
                        } label: {
                            Text("Step note")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .background(PADTheme.surfaceSecondary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(16)
            }

            if let validationError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(PADTheme.errorRed)
                        .font(.caption)
                    Text(validationError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(PADTheme.errorRed)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(PADTheme.errorRed.opacity(0.08))
            }

            Divider()

            HStack {
                if definition.supportsOnError {
                    Button {
                        showOnError = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: step.onError.isCustomized ? "shield.fill" : "shield")
                                .foregroundStyle(step.onError.isCustomized ? PADTheme.brandBlue : .secondary)
                            Text("On error")
                        }
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button("Save") {
                    if definition.id == "variables.set" {
                        let varName = (step.outputVariables["Variable"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if varName.isEmpty {
                            validationError = "Target variable name is required."
                            return
                        }
                    }
                    let missing = missingRequiredParameters
                    if !missing.isEmpty {
                        validationError = "Required field(s) missing: \(missing.map(\.label).joined(separator: ", "))"
                        return
                    }
                    validationError = nil
                    onSave(step)
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(minWidth: 550, idealWidth: 600, minHeight: 460, idealHeight: 560)
        .onAppear {
            if definition.parameters.contains(where: { if case .credentialName = $0.kind { return true }; return false }) {
                cachedCredentials = KeychainVaultService.listCredentials()
            }
            if let note = step.comment, !note.isEmpty {
                showNote = true
            }
        }
        .sheet(isPresented: $showOnError) {
            OnErrorConfigSheet(
                config: $step.onError,
                subflows: subflows,
                labelsInSubflow: labelsInSubflow,
                availableVariables: availableVariables
            )
        }
    }

    private var missingRequiredParameters: [ActionParameterSpec] {
        visibleParameters.filter { param in
            guard param.isRequired else { return false }
            if definition.id == "variables.set" && param.key == "Value" {
                return false
            }
            let val = (step.parameters[param.key] ?? param.defaultValue).trimmingCharacters(in: .whitespacesAndNewlines)
            return val.isEmpty
        }
    }

    private var visibleParameters: [ActionParameterSpec] {
        definition.parameters.filter { param in
            guard let cond = param.visibleWhen else { return true }
            let val = step.parameters[cond.parameterKey]
                ?? definition.parameters.first(where: { $0.key == cond.parameterKey })?.defaultValue
                ?? ""
            return cond.allowedValues.contains(val)
        }
    }

    private var primaryVisibleParameters: [ActionParameterSpec] {
        visibleParameters.filter { ($0.group ?? "").isEmpty }
    }

    private var advancedVisibleParameters: [ActionParameterSpec] {
        visibleParameters.filter { !($0.group ?? "").isEmpty }
    }

    private func binding(for param: ActionParameterSpec) -> Binding<String> {
        Binding(
            get: { step.parameters[param.key] ?? param.defaultValue },
            set: { step.parameters[param.key] = $0 }
        )
    }

    @ViewBuilder
    private func parameterRow(_ param: ActionParameterSpec) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(param.label)
                    .font(.system(size: 12.5, weight: .medium))
                if param.isRequired {
                    Text("*").foregroundStyle(PADTheme.errorRed)
                }
                Spacer()
                if !param.helpText.isEmpty {
                    Text(param.helpText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            switch param.kind {
            case .dropdown(let options):
                Picker("", selection: binding(for: param)) {
                    ForEach(options, id: \.value) { opt in
                        Text(opt.label).tag(opt.value)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

            case .boolean:
                Toggle("", isOn: Binding(
                    get: { (step.parameters[param.key] ?? param.defaultValue).lowercased() == "true" },
                    set: { step.parameters[param.key] = $0 ? "True" : "False" }
                ))
                .toggleStyle(.switch)
                .labelsHidden()

            case .number:
                HStack(spacing: 6) {
                    TextField(param.placeholder.isEmpty ? "0" : param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                    variablePickerButton(for: param)
                }

            case .multilineExpression:
                HStack(alignment: .top, spacing: 6) {
                    TextEditor(text: binding(for: param))
                        .font(.system(size: 12.5, design: .monospaced))
                        .frame(minHeight: 74, maxHeight: 130)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle))
                    variablePickerButton(for: param)
                }

            case .code:
                HStack(alignment: .top, spacing: 6) {
                    TextEditor(text: binding(for: param))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 120, maxHeight: 200)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle))
                    variablePickerButton(for: param)
                }

            case .password:
                HStack(spacing: 6) {
                    SecureField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                    variablePickerButton(for: param)
                }

            case .filePath, .saveFilePath, .folderPath:
                HStack(spacing: 6) {
                    TextField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                    variablePickerButton(for: param)
                    Button {
                        browsePath(for: param)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.bordered)
                    .help("Browse...")
                }

            case .uiElement:
                HStack(spacing: 8) {
                    Picker("", selection: binding(for: param)) {
                        Text("Select UI element...").tag("")
                        ForEach(uiElements) { el in
                            Text(el.name).tag(el.id.uuidString)
                        }
                    }
                    .labelsHidden()

                    Button("Add UI element") {
                        onCaptureUIElement { captured in
                            step.parameters[param.key] = captured.id.uuidString
                        }
                    }
                    .buttonStyle(.bordered)
                }

            case .imageAsset:
                HStack(spacing: 8) {
                    Picker("", selection: binding(for: param)) {
                        Text("Select captured image...").tag("")
                        ForEach(imageAssets) { asset in
                            Text(asset.name).tag(asset.id.uuidString)
                        }
                    }
                    .labelsHidden()

                    Button("Capture image") {
                        onCaptureImageAsset { captured in
                            step.parameters[param.key] = captured.id.uuidString
                        }
                    }
                    .buttonStyle(.bordered)
                }

            case .subflow:
                Picker("", selection: binding(for: param)) {
                    Text("None").tag("")
                    ForEach(subflows, id: \.self) { sub in
                        Text(sub).tag(sub)
                    }
                }
                .labelsHidden()

            case .keyShortcut:
                HStack(spacing: 6) {
                    ShortcutRecorderControl(shortcutText: binding(for: param))
                    variablePickerButton(for: param)
                }

            case .sendKeys:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        TextEditor(text: binding(for: param))
                            .font(.system(size: 12.5, design: .monospaced))
                            .frame(minHeight: 74, maxHeight: 130)
                            .padding(4)
                            .background(Color(nsColor: .textBackgroundColor))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle))
                        variablePickerButton(for: param)
                    }
                    SendKeysBuilderBar(textToSend: binding(for: param))
                }

            case .credentialName:
                HStack(spacing: 6) {
                    TextField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                    Menu {
                        if cachedCredentials.isEmpty {
                            Text("No credentials in Vault (add in Settings)")
                        } else {
                            ForEach(cachedCredentials) { cred in
                                Button(cred.label.isEmpty ? cred.name : "\(cred.name) (\(cred.label))") {
                                    step.parameters[param.key] = cred.name
                                }
                            }
                        }
                    } label: {
                        Label("Vault", systemImage: "key.fill")
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                    variablePickerButton(for: param)
                }

            case .cssSelector:
                HStack(spacing: 6) {
                    TextField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                    Button {
                        activeWebPickerKey = param.key
                    } label: {
                        Label("Pick...", systemImage: "cursorarrow.click.2")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Open webpage and click an element to capture its CSS selector")
                    .popover(isPresented: Binding(
                        get: { activeWebPickerKey == param.key },
                        set: { if !$0 { activeWebPickerKey = nil } }
                    )) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Pick CSS Selector on Web Page")
                                .font(.headline)
                            TextField("URL to open", text: $webPickerURL)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 280)
                            HStack {
                                Spacer()
                                Button("Launch Picker") {
                                    let targetKey = param.key
                                    let url = webPickerURL
                                    activeWebPickerKey = nil
                                    BrowserBridgeService.shared.openInteractiveSelectorPicker(initialURL: url) { picked in
                                        Task { @MainActor in
                                            step.parameters[targetKey] = picked
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(PADTheme.brandBlue)
                            }
                        }
                        .padding(12)
                    }
                    variablePickerButton(for: param)
                }

            case .aiModel:
                let providerVal = (step.parameters["Provider"] ?? "auto").lowercased()
                let resolvedProvider = AIProvider(rawValue: providerVal) ?? FlowStore.shared.settings.activeAIProvider
                let suggestions = resolvedProvider.curatedModels
                HStack(spacing: 6) {
                    TextField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                    Menu {
                        let defaultModelLabel = FlowStore.shared.settings.model(for: resolvedProvider)
                        Button("Settings Default (\(defaultModelLabel.isEmpty ? resolvedProvider.shortName : defaultModelLabel))") {
                            step.parameters[param.key] = ""
                        }
                        if !suggestions.isEmpty {
                            Divider()
                            ForEach(suggestions) { opt in
                                Button("\(opt.displayName) (\(opt.id))") {
                                    step.parameters[param.key] = opt.id
                                }
                            }
                        }
                        if providerVal == "auto" {
                            Divider()
                            ForEach(AIProvider.allCases.filter { !$0.curatedModels.isEmpty }) { p in
                                Menu(p.displayName) {
                                    ForEach(p.curatedModels) { opt in
                                        Button("\(opt.displayName) (\(opt.id))") {
                                            step.parameters["Provider"] = p.rawValue
                                            step.parameters[param.key] = opt.id
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        Text("Models")
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                    variablePickerButton(for: param)
                }

            case .variableName:
                HStack(spacing: 6) {
                    TextField(param.placeholder, text: binding(for: param))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                    variablePickerButton(for: param)
                }

            default:
                if (definition.id == "flow.goto" && param.key == "LabelName")
                    || (definition.id == "flow.on_block_error" && param.key == "GoToLabel"),
                   !labelsInSubflow.isEmpty {
                    HStack(spacing: 6) {
                        TextField(param.placeholder, text: binding(for: param))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                        Menu("Labels") {
                            ForEach(labelsInSubflow, id: \.self) { lbl in
                                Button(lbl) { step.parameters[param.key] = lbl }
                            }
                        }
                        .menuStyle(.borderedButton)
                        .fixedSize()
                        variablePickerButton(for: param)
                    }
                } else {
                    HStack(spacing: 6) {
                        TextField(param.placeholder, text: binding(for: param))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                        variablePickerButton(for: param)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var coordinateQuickTools: some View {
        let visibleKeys = Set(visibleParameters.map(\.key))
        let hasXY = visibleKeys.contains("X") && visibleKeys.contains("Y")
        let hasDrag = visibleKeys.contains("FromX") && visibleKeys.contains("ToX")
        let hasRegion = visibleKeys.contains("RegionX") && visibleKeys.contains("RegionWidth")

        if hasXY || hasDrag || hasRegion {
            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .foregroundStyle(PADTheme.brandBlue)
                if hasXY {
                    Button("Pick coordinates on screen") {
                        CoordinatePickerOverlayController.shared.pickPoint { pt in
                            step.parameters["X"] = "\(Int(pt.x.rounded()))"
                            step.parameters["Y"] = "\(Int(pt.y.rounded()))"
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .controlSize(.small)
                }
                if hasDrag {
                    Button("Pick start point") {
                        CoordinatePickerOverlayController.shared.pickPoint { pt in
                            step.parameters["FromX"] = "\(Int(pt.x.rounded()))"
                            step.parameters["FromY"] = "\(Int(pt.y.rounded()))"
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Pick end point") {
                        CoordinatePickerOverlayController.shared.pickPoint { pt in
                            step.parameters["ToX"] = "\(Int(pt.x.rounded()))"
                            step.parameters["ToY"] = "\(Int(pt.y.rounded()))"
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if hasRegion {
                    Button("Select region on screen") {
                        CoordinatePickerOverlayController.shared.pickRegion { r in
                            step.parameters["RegionX"] = "\(Int(r.origin.x.rounded()))"
                            step.parameters["RegionY"] = "\(Int(r.origin.y.rounded()))"
                            step.parameters["RegionWidth"] = "\(Int(r.width.rounded()))"
                            step.parameters["RegionHeight"] = "\(Int(r.height.rounded()))"
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .controlSize(.small)
                }
                Spacer()
            }
            .padding(8)
            .background(PADTheme.brandLightBlue, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func variablePickerButton(for param: ActionParameterSpec) -> some View {
        let key = param.key
        let isBareName: Bool = {
            if case .variableName = param.kind { return true }
            return false
        }()
        return variablePickerButton(for: key, defaultValue: param.defaultValue, bareNameOnly: isBareName)
    }

    private func variablePickerButton(for key: String, defaultValue: String = "", bareNameOnly: Bool = false) -> some View {
        Button {
            activeVarPickerKey = key
        } label: {
            Text("{x}")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help("Select variable")
        .popover(isPresented: Binding(
            get: { activeVarPickerKey == key },
            set: { if !$0 { activeVarPickerKey = nil } }
        )) {
            VariablePickerPopover(variables: availableVariables) { token in
                if bareNameOnly {
                    step.parameters[key] = token.trimmingCharacters(in: CharacterSet(charactersIn: "% "))
                } else {
                    let cur = step.parameters[key] ?? defaultValue
                    step.parameters[key] = cur + token
                }
            }
        }
    }

    private func outputRow(_ outSpec: ActionOutputSpec) -> some View {
        let isEnabled = !step.disabledOutputs.contains(outSpec.key)
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { isEnabled },
                set: { on in
                    if on { step.disabledOutputs.remove(outSpec.key) }
                    else { step.disabledOutputs.insert(outSpec.key) }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 1) {
                Text(outSpec.key)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                Text(outSpec.type.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 130, alignment: .leading)

            TextField(outSpec.defaultVarName, text: Binding(
                get: { step.outputVariables[outSpec.key] ?? outSpec.defaultVarName },
                set: { step.outputVariables[outSpec.key] = $0.trimmingCharacters(in: CharacterSet(charactersIn: "% ")) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12, design: .monospaced))
            .disabled(!isEnabled)
        }
    }

    private func browsePath(for param: ActionParameterSpec) {
        if case .saveFilePath = param.kind {
            let panel = NSSavePanel()
            if panel.runModal() == .OK, let url = panel.url {
                step.parameters[param.key] = url.path
            }
            return
        }
        let panel = NSOpenPanel()
        if case .folderPath = param.kind {
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
        } else {
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
        }
        if panel.runModal() == .OK, let url = panel.url {
            step.parameters[param.key] = url.path
        }
    }
}

private struct OnErrorConfigSheet: View {
    @Binding var config: OnErrorConfig
    let subflows: [String]
    let labelsInSubflow: [String]
    let availableVariables: [DiscoveredVariable]
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OnErrorConfig
    @State private var showSetVarPicker = false
    @State private var showAdvancedRules = false

    init(
        config: Binding<OnErrorConfig>,
        subflows: [String],
        labelsInSubflow: [String],
        availableVariables: [DiscoveredVariable]
    ) {
        self._config = config
        self.subflows = subflows
        self.labelsInSubflow = labelsInSubflow
        self.availableVariables = availableVariables
        self._draft = State(initialValue: config.wrappedValue)
        self._showAdvancedRules = State(initialValue: !config.wrappedValue.errorRules.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("On error")
                .font(.system(size: 16, weight: .semibold))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Retry action if an error occurs", isOn: $draft.retryEnabled)
                    if draft.retryEnabled {
                        HStack {
                            Stepper("Retry \(draft.retryCount) time(s)", value: $draft.retryCount, in: 1...20)
                            Spacer()
                            Stepper("Interval: \(Int(draft.retryIntervalSec))s", value: $draft.retryIntervalSec, in: 1...60)
                        }
                        .padding(.leading, 18)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Actions to take on error (runs before throwing or continuing)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Picker("Run subflow:", selection: $draft.runSubflowName) {
                            Text("None").tag("")
                            ForEach(subflows, id: \.self) { s in Text(s).tag(s) }
                        }

                        HStack {
                            TextField("Set variable name", text: $draft.setVariableName)
                                .textFieldStyle(.roundedBorder)
                            TextField("Value", text: $draft.setVariableValue)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                showSetVarPicker = true
                            } label: {
                                Text("{x}")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .popover(isPresented: $showSetVarPicker) {
                                VariablePickerPopover(variables: availableVariables) { token in
                                    draft.setVariableValue += token
                                }
                            }
                        }

                        ForEach($draft.additionalVariableRules) { $rule in
                            HStack {
                                TextField("Variable name", text: $rule.variableName)
                                    .textFieldStyle(.roundedBorder)
                                TextField("Value", text: $rule.valueExpression)
                                    .textFieldStyle(.roundedBorder)
                                Button {
                                    draft.additionalVariableRules.removeAll { $0.id == rule.id }
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Button {
                            draft.additionalVariableRules.append(OnErrorVariableRule(variableName: "", valueExpression: ""))
                        } label: {
                            Label("Add another variable", systemImage: "plus")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(PADTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))

                    Divider()

                    Picker("If error persists:", selection: $draft.policy) {
                        ForEach(OnErrorPolicy.allCases, id: \.self) { pol in
                            Text(pol.rawValue).tag(pol)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    if draft.policy == .continueFlow {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("Then:", selection: $draft.continueMode) {
                                ForEach(OnErrorContinueMode.allCases, id: \.self) { m in
                                    Text(m.rawValue).tag(m)
                                }
                            }
                            if draft.continueMode == .goToLabel {
                                HStack {
                                    TextField("Label name", text: $draft.goToLabelName)
                                        .textFieldStyle(.roundedBorder)
                                    if !labelsInSubflow.isEmpty {
                                        Menu("Labels") {
                                            ForEach(labelsInSubflow, id: \.self) { lbl in
                                                Button(lbl) { draft.goToLabelName = lbl }
                                            }
                                        }
                                        .menuStyle(.borderedButton)
                                        .fixedSize()
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(PADTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
                    }

                    DisclosureGroup("Advanced per-error rules (\(draft.errorRules.count))", isExpanded: $showAdvancedRules) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach($draft.errorRules) { $rule in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        TextField("Error message contains (e.g. timeout, not found)", text: $rule.matchPattern)
                                            .textFieldStyle(.roundedBorder)
                                        Button {
                                            draft.errorRules.removeAll { $0.id == rule.id }
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(PADTheme.errorRed)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    HStack {
                                        Picker("Policy", selection: $rule.policy) {
                                            ForEach(OnErrorPolicy.allCases, id: \.self) { p in Text(p.rawValue).tag(p) }
                                        }
                                        .labelsHidden()
                                        if rule.policy == .continueFlow {
                                            Picker("Mode", selection: $rule.continueMode) {
                                                ForEach(OnErrorContinueMode.allCases, id: \.self) { m in Text(m.rawValue).tag(m) }
                                            }
                                            .labelsHidden()
                                        }
                                    }
                                    if rule.policy == .continueFlow && rule.continueMode == .goToLabel {
                                        TextField("Target label", text: $rule.goToLabelName)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    HStack {
                                        TextField("Set var (optional)", text: $rule.setVariableName)
                                            .textFieldStyle(.roundedBorder)
                                        TextField("Value", text: $rule.setVariableValue)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                }
                                .padding(8)
                                .background(PADTheme.surfacePrimary, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle.opacity(0.6)))
                            }

                            Button {
                                draft.errorRules.append(OnErrorTypeRule(matchPattern: ""))
                            } label: {
                                Label("Add error rule", systemImage: "plus")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 6)
                    }
                    .padding(10)
                    .background(PADTheme.surfaceSecondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
                .padding(.vertical, 4)
            }

            Divider()

            HStack {
                Button("Reset") {
                    draft = OnErrorConfig()
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    config = draft
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 520, height: 520)
    }
}

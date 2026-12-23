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

public enum ActionCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case variables = "Variables"
    case conditionals = "Conditionals"
    case loops = "Loops"
    case flowControl = "Flow control"
    case runFlow = "Run flow"
    case system = "System"
    case workstation = "Workstation"
    case scripting = "Scripting"
    case file = "File"
    case folder = "Folder"
    case compression = "Compression"
    case uiAutomation = "UI automation"
    case mouseAndKeyboard = "Mouse and keyboard"
    case messageBoxes = "Message boxes"
    case text = "Text"
    case dateTime = "Date time"
    case clipboard = "Clipboard"
    case http = "HTTP"
    case browserAutomation = "Browser automation"
    case excel = "Excel"
    case email = "Email"
    case pdf = "PDF"
    case ocr = "OCR"
    case cryptography = "Cryptography"
    case xml = "XML"
    case terminal = "Terminal emulation"
    case database = "Database"
    case ftp = "FTP / SFTP"
    case credentialVault = "Credential Vault"
    case aiBuilder = "AI Builder"
    case macOSNative = "macOS Integrations"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .variables: return "x.squareroot"
        case .conditionals: return "arrow.triangle.branch"
        case .loops: return "arrow.2.squarepath"
        case .flowControl: return "flowchart"
        case .runFlow: return "play.rectangle"
        case .system: return "desktopcomputer"
        case .workstation: return "speaker.wave.2"
        case .scripting: return "chevron.left.forwardslash.chevron.right"
        case .file: return "doc.text"
        case .folder: return "folder"
        case .compression: return "archivebox"
        case .uiAutomation: return "macwindow"
        case .mouseAndKeyboard: return "cursorarrow.click"
        case .messageBoxes: return "text.bubble"
        case .text: return "textformat"
        case .dateTime: return "calendar.badge.clock"
        case .clipboard: return "clipboard"
        case .http: return "network"
        case .browserAutomation: return "safari"
        case .excel: return "tablecells"
        case .email: return "envelope"
        case .pdf: return "doc.richtext"
        case .ocr: return "text.viewfinder"
        case .cryptography: return "lock.shield"
        case .xml: return "chevron.left.slash.chevron.right"
        case .terminal: return "terminal"
        case .database: return "cylinder.split.1x2"
        case .ftp: return "externaldrive.connected.to.line.below"
        case .credentialVault: return "key.fill"
        case .aiBuilder: return "sparkles"
        case .macOSNative: return "apple.logo"
        }
    }
}

public enum BlockRole: String, Codable, Sendable {
    case none
    case blockStart
    case blockMid
    case blockEnd
}

public struct DropdownOption: Codable, Equatable, Hashable, Sendable {
    public var value: String
    public var label: String

    public init(_ value: String, _ label: String? = nil) {
        self.value = value
        self.label = label ?? value
    }
}

public struct ParameterCondition: Codable, Equatable, Hashable, Sendable {
    public var parameterKey: String
    public var allowedValues: [String]

    public init(_ parameterKey: String, in allowedValues: [String]) {
        self.parameterKey = parameterKey
        self.allowedValues = allowedValues
    }
}

public enum ParameterKind: Codable, Equatable, Hashable, Sendable {
    case expression
    case multilineExpression
    case code(language: String)
    case dropdown([DropdownOption])
    case number
    case boolean
    case filePath
    case saveFilePath
    case folderPath
    case uiElement
    case imageAsset
    case subflow
    case variableName
    case password
    case keyShortcut
    case sendKeys
    case credentialName
    case cssSelector
    case aiModel
}

public struct ActionParameterSpec: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var label: String
    public var kind: ParameterKind
    public var defaultValue: String
    public var isRequired: Bool
    public var placeholder: String
    public var helpText: String
    public var visibleWhen: ParameterCondition?
    public var group: String?

    public init(
        key: String,
        label: String,
        kind: ParameterKind = .expression,
        defaultValue: String = "",
        isRequired: Bool = false,
        placeholder: String = "",
        helpText: String = "",
        visibleWhen: ParameterCondition? = nil,
        group: String? = nil
    ) {
        self.key = key
        self.label = label
        self.kind = kind
        self.defaultValue = defaultValue
        self.isRequired = isRequired
        self.placeholder = placeholder
        self.helpText = helpText
        self.visibleWhen = visibleWhen
        self.group = group
    }
}

public struct ActionOutputSpec: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var defaultVarName: String
    public var type: PADVariableType
    public var description: String
    public var enabledByDefault: Bool

    public init(
        key: String,
        defaultVarName: String,
        type: PADVariableType = .text,
        description: String = "",
        enabledByDefault: Bool = true
    ) {
        self.key = key
        self.defaultVarName = defaultVarName
        self.type = type
        self.description = description
        self.enabledByDefault = enabledByDefault
    }
}

public struct ActionDefinition: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var robinSymbol: String
    public var category: ActionCategory
    public var summary: String
    public var description: String
    public var parameters: [ActionParameterSpec]
    public var outputs: [ActionOutputSpec]
    public var blockRole: BlockRole
    public var autoInsertEndActionId: String?
    public var autoInsertMidActionIds: [String]
    public var supportsOnError: Bool
    public var keywords: [String]

    public init(
        id: String,
        name: String,
        robinSymbol: String,
        category: ActionCategory,
        summary: String,
        description: String = "",
        parameters: [ActionParameterSpec] = [],
        outputs: [ActionOutputSpec] = [],
        blockRole: BlockRole = .none,
        autoInsertEndActionId: String? = nil,
        autoInsertMidActionIds: [String] = [],
        supportsOnError: Bool = true,
        keywords: [String] = []
    ) {
        self.id = id
        self.name = name
        self.robinSymbol = robinSymbol
        self.category = category
        self.summary = summary
        self.description = description.isEmpty ? summary : description
        self.parameters = parameters
        self.outputs = outputs
        self.blockRole = blockRole
        self.autoInsertEndActionId = autoInsertEndActionId
        self.autoInsertMidActionIds = autoInsertMidActionIds
        self.supportsOnError = supportsOnError
        self.keywords = keywords
    }

    public func makeDefaultStep() -> FlowStep {
        var params: [String: String] = [:]
        for p in parameters {
            params[p.key] = p.defaultValue
        }
        var outVars: [String: String] = [:]
        var disabledOuts: Set<String> = []
        for out in outputs {
            outVars[out.key] = out.defaultVarName
            if !out.enabledByDefault {
                disabledOuts.insert(out.key)
            }
        }
        return FlowStep(
            actionId: id,
            parameters: params,
            outputVariables: outVars,
            disabledOutputs: disabledOuts
        )
    }

    public func displaySentence(for step: FlowStep, uiElements: [PADUIElementRef] = [], images: [FlowImageAsset] = []) -> String {
        func val(_ key: String) -> String {
            step.parameters[key] ?? parameters.first(where: { $0.key == key })?.defaultValue ?? ""
        }
        func uiName(_ idStr: String) -> String {
            if let uuid = UUID(uuidString: idStr), let el = uiElements.first(where: { $0.id == uuid }) {
                return "'\(el.name)'"
            }
            return idStr.isEmpty ? "(No UI element)" : "'\(idStr)'"
        }
        func imgName(_ idStr: String) -> String {
            if let uuid = UUID(uuidString: idStr), let img = images.first(where: { $0.id == uuid }) {
                return "'\(img.name)'"
            }
            return idStr.isEmpty ? "(No image)" : "'\(idStr)'"
        }
        let primaryOut = outputs.first.flatMap { out -> String? in
            if step.disabledOutputs.contains(out.key) { return nil }
            let varName = step.outputVariables[out.key] ?? out.defaultVarName
            return varName.isEmpty ? nil : "%\(varName)%"
        }

        switch id {
        case "variables.set":
            let v = step.outputVariables["Variable"] ?? val("Variable")
            return "Set variable %\(v)% to \(val("Value"))"
        case "variables.increase":
            return "Increase variable %\(val("VariableName"))% by \(val("Value"))"
        case "variables.decrease":
            return "Decrease variable %\(val("VariableName"))% by \(val("Value"))"
        case "variables.create_list":
            return "Create new list \(primaryOut ?? "%List%")"
        case "variables.add_to_list":
            return "Add item \(val("Item")) into \(val("List"))"
        case "variables.create_datatable":
            return "Create new data table \(primaryOut ?? "%DataTable%")"
        case "variables.json_to_object":
            return "Convert JSON \(val("JSON")) to custom object \(primaryOut ?? "%JsonAsCustomObject%")"
        case "variables.object_to_json":
            return "Convert custom object \(val("CustomObject")) to JSON \(primaryOut ?? "%CustomObjectAsJson%")"
        case "conditionals.if":
            return "If \(val("FirstOperand")) \(val("Operator")) \(val("SecondOperand"))"
        case "conditionals.else_if":
            return "Else if \(val("FirstOperand")) \(val("Operator")) \(val("SecondOperand"))"
        case "conditionals.else":
            return "Else"
        case "conditionals.end", "loops.end":
            return "End"
        case "conditionals.switch":
            return "Switch \(val("ValueToCheck"))"
        case "conditionals.case":
            return "Case \(val("Operator")) \(val("Value"))"
        case "conditionals.default_case":
            return "Default case"
        case "conditionals.end_switch":
            return "End switch"
        case "conditionals.if_file_exists":
            return "If file \(val("FilePath")) \(val("Condition"))"
        case "conditionals.if_folder_exists":
            return "If folder \(val("FolderPath")) \(val("Condition"))"
        case "conditionals.if_process":
            return "If process \(val("ProcessName")) \(val("Condition"))"
        case "conditionals.if_window":
            return "If window \(val("WindowTitle")) \(val("Condition"))"
        case "conditionals.if_ui_element":
            return "If UI element \(uiName(val("UIElementId"))) \(val("Condition"))"
        case "conditionals.if_image":
            return "If image \(imgName(val("ImageId"))) \(val("Condition"))"
        case "loops.loop":
            return "Loop from \(val("StartIndex")) to \(val("EndIndex")) step \(val("Increment"))"
        case "loops.loop_condition":
            return "Loop while \(val("FirstOperand")) \(val("Operator")) \(val("SecondOperand"))"
        case "loops.for_each":
            return "For each \(primaryOut ?? "%CurrentItem%") in \(val("ValueToIterate"))"
        case "loops.next":
            return "Next loop"
        case "loops.exit":
            return "Exit loop"
        case "flow.comment":
            return "// \(val("Text"))"
        case "flow.log_message":
            return "Log [\(val("Severity"))]: \(val("Message"))"
        case "flow.label":
            return "Label: \(val("Name"))"
        case "flow.goto":
            return "Go to label '\(val("LabelName"))'"
        case "flow.run_subflow":
            return "Run subflow '\(val("SubflowName"))'"
        case "flow.exit_subflow":
            return "Exit subflow"
        case "flow.wait":
            return "Wait \(val("Duration")) seconds"
        case "flow.stop":
            return "Stop flow (\(val("Result")))"
        case "flow.on_block_error":
            return "On block error '\(val("Name"))'"
        case "flow.end_block_error":
            return "End block error"
        case "flow.region":
            return "Region: \(val("Name"))"
        case "flow.end_region":
            return "End region"
        case "message.display":
            return "Display message '\(val("Title"))': \(val("Message"))"
        case "message.input":
            return "Display input dialog '\(val("Title"))' -> \(primaryOut ?? "%UserInput%")"
        case "message.notification":
            return "Display macOS notification '\(val("Title"))'"
        case "ui.click_element":
            return "Click UI element \(uiName(val("UIElementId"))) (\(val("ClickType")))"
        case "ui.hover_element":
            return "Hover over UI element \(uiName(val("UIElementId")))"
        case "ui.select_dropdown":
            return "Select '\(val("Option"))' in \(uiName(val("UIElementId")))"
        case "ui.select_tab":
            return "Select tab '\(val("TabTitle"))' in '\(val("WindowTitle"))'"
        case "ui.populate_text":
            return "Populate text field \(uiName(val("UIElementId"))) with '\(val("Text"))'"
        case "ui.get_element_details":
            return "Get \(val("AttributeName")) of UI element \(uiName(val("UIElementId"))) -> \(primaryOut ?? "%AttributeValue%")"
        case "mouse.move":
            return "Move mouse to (\(val("X")), \(val("Y")))"
        case "mouse.click":
            if val("ClickLocation") == "At specific coordinates (X, Y)" || val("MoveBeforeClick") == "True" {
                return "Send \(val("ClickType")) at (\(val("X")), \(val("Y")))"
            }
            return "Send \(val("ClickType")) at current position"
        case "mouse.drag":
            return "Drag mouse from (\(val("FromX")), \(val("FromY"))) to (\(val("ToX")), \(val("ToY")))"
        case "keyboard.send_keys":
            return "Send keys: \(val("TextToSend"))"
        case "keyboard.send_shortcut":
            return "Send shortcut \(val("Shortcut"))"
        case "scripting.shell":
            let preview = val("Script").split(separator: "\n").first.map(String.init) ?? ""
            return "Run shell script: \(preview) -> \(primaryOut ?? "%ScriptOutput%")"
        case "scripting.applescript":
            let preview = val("Script").split(separator: "\n").first.map(String.init) ?? ""
            return "Run AppleScript: \(preview) -> \(primaryOut ?? "%AppleScriptOutput%")"
        case "scripting.python":
            let preview = val("Script").split(separator: "\n").first.map(String.init) ?? ""
            return "Run Python script: \(preview) -> \(primaryOut ?? "%PythonOutput%")"
        case "scripting.javascript":
            let preview = val("Script").split(separator: "\n").first.map(String.init) ?? ""
            return "Run JavaScript: \(preview) -> \(primaryOut ?? "%JSOutput%")"
        case "http.invoke":
            return "\(val("Method")) \(val("URL")) -> \(primaryOut ?? "%WebServiceResponse%")"
        case "browser.launch":
            return "Launch \(val("BrowserType")) to \(val("InitialURL")) -> \(primaryOut ?? "%Browser%")"
        case "excel.launch":
            return "Launch Excel (\(val("LaunchMode"))) -> \(primaryOut ?? "%ExcelInstance%")"
        default:
            let nonEmpty = parameters.compactMap { p -> String? in
                let v = val(p.key)
                guard !v.isEmpty else { return nil }
                let clipped = v.count > 40 ? String(v.prefix(40)) + "…" : v
                return "\(p.label): \(clipped)"
            }.prefix(2).joined(separator: ", ")
            let outSuffix = primaryOut.map { " -> \($0)" } ?? ""
            return nonEmpty.isEmpty ? "\(name)\(outSuffix)" : "\(name) (\(nonEmpty))\(outSuffix)"
        }
    }
}

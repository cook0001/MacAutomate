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

public enum RunStatus: String, Codable, Sendable {
    case idle
    case running
    case paused
    case succeeded
    case failed
    case stopped
}

public enum VariableDirection: String, Codable, Sendable {
    case input
    case output
}

public enum PADVariableType: String, Codable, CaseIterable, Sendable {
    case text = "Text"
    case number = "Number"
    case boolean = "Boolean"
    case list = "List"
    case customObject = "Custom Object"
    case dataTable = "DataTable"
    case dataRow = "DataRow"
    case dateTime = "DateTime"
    case file = "File"
    case folder = "Folder"
    case image = "Image"
    case xmlNode = "XML Node"
    case excelInstance = "Excel Instance"
    case browserInstance = "Browser Instance"
    case terminalSession = "Terminal Session"
    case sqlConnection = "SQL Connection"
    case error = "Error"
    case any = "Any"

    public static let declarableCases: [PADVariableType] = [
        .text, .number, .boolean, .list, .customObject, .dataTable, .dateTime, .file, .folder
    ]
}

public struct FlowVariableDeclaration: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var externalName: String
    public var direction: VariableDirection
    public var dataType: PADVariableType
    public var defaultValue: String
    public var description: String
    public var isSensitive: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        externalName: String = "",
        direction: VariableDirection = .input,
        dataType: PADVariableType = .text,
        defaultValue: String = "",
        description: String = "",
        isSensitive: Bool = false
    ) {
        self.id = id
        self.name = name
        self.externalName = externalName.isEmpty ? name : externalName
        self.direction = direction
        self.dataType = dataType
        self.defaultValue = defaultValue
        self.description = description
        self.isSensitive = isSensitive
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .name)
        self.id = (try c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = name
        let ext = (try c.decodeIfPresent(String.self, forKey: .externalName)) ?? ""
        self.externalName = ext.isEmpty ? name : ext
        self.direction = (try c.decodeIfPresent(VariableDirection.self, forKey: .direction)) ?? .input
        self.dataType = (try c.decodeIfPresent(PADVariableType.self, forKey: .dataType)) ?? .text
        self.defaultValue = (try c.decodeIfPresent(String.self, forKey: .defaultValue)) ?? ""
        self.description = (try c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        self.isSensitive = (try c.decodeIfPresent(Bool.self, forKey: .isSensitive)) ?? false
    }
}

public enum SelectorOperator: String, Codable, CaseIterable, Sendable {
    case equals = "Equal to"
    case notEquals = "Not equal to"
    case contains = "Contains"
    case notContains = "Does not contain"
    case startsWith = "Starts with"
    case notStartsWith = "Does not start with"
    case endsWith = "Ends with"
    case notEndsWith = "Does not end with"
    case regex = "Regex"

    public func matches(_ actual: String?, against expected: String) -> Bool {
        let lhs = actual ?? ""
        switch self {
        case .equals: return lhs == expected
        case .notEquals: return lhs != expected
        case .contains: return lhs.localizedCaseInsensitiveContains(expected)
        case .notContains: return !lhs.localizedCaseInsensitiveContains(expected)
        case .startsWith: return lhs.hasPrefix(expected)
        case .notStartsWith: return !lhs.hasPrefix(expected)
        case .endsWith: return lhs.hasSuffix(expected)
        case .notEndsWith: return !lhs.hasSuffix(expected)
        case .regex:
            return (try? NSRegularExpression(pattern: expected))?.firstMatch(
                in: lhs,
                range: NSRange(lhs.startIndex..., in: lhs)
            ) != nil
        }
    }
}

public struct SelectorAttribute: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var op: SelectorOperator
    public var value: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        op: SelectorOperator = .equals,
        value: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.op = op
        self.value = value
        self.isEnabled = isEnabled
    }
}

public struct SelectorNode: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var role: String
    public var attributes: [SelectorAttribute]
    public var ordinal: Int?

    public init(
        id: UUID = UUID(),
        role: String,
        attributes: [SelectorAttribute],
        ordinal: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.attributes = attributes
        self.ordinal = ordinal
    }

    public var summary: String {
        let enabledAttrs = attributes.filter { $0.isEnabled }
            .map { "\($0.name)=\"\($0.value)\"" }
            .joined(separator: ", ")
        return enabledAttrs.isEmpty ? role : "\(role)[\(enabledAttrs)]"
    }
}

public struct PADUIElementRef: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var appName: String
    public var appBundleId: String?
    public var windowTitle: String
    public var selector: [SelectorNode]
    public var alternateSelectors: [[SelectorNode]]
    public var fallbackPoint: CGPoint?
    public var fallbackOCRText: String?
    public var fallbackImageAssetId: UUID?
    public var previewPNG: Data?
    public var capturedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        appName: String,
        appBundleId: String? = nil,
        windowTitle: String = "",
        selector: [SelectorNode] = [],
        alternateSelectors: [[SelectorNode]] = [],
        fallbackPoint: CGPoint? = nil,
        fallbackOCRText: String? = nil,
        fallbackImageAssetId: UUID? = nil,
        previewPNG: Data? = nil,
        capturedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.appName = appName
        self.appBundleId = appBundleId
        self.windowTitle = windowTitle
        self.selector = selector
        self.alternateSelectors = alternateSelectors
        self.fallbackPoint = fallbackPoint
        self.fallbackOCRText = fallbackOCRText
        self.fallbackImageAssetId = fallbackImageAssetId
        self.previewPNG = previewPNG
        self.capturedAt = capturedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.appName = try c.decode(String.self, forKey: .appName)
        self.appBundleId = try c.decodeIfPresent(String.self, forKey: .appBundleId)
        self.windowTitle = (try c.decodeIfPresent(String.self, forKey: .windowTitle)) ?? ""
        self.selector = (try c.decodeIfPresent([SelectorNode].self, forKey: .selector)) ?? []
        self.alternateSelectors = (try c.decodeIfPresent([[SelectorNode]].self, forKey: .alternateSelectors)) ?? []
        self.fallbackPoint = try c.decodeIfPresent(CGPoint.self, forKey: .fallbackPoint)
        self.fallbackOCRText = try c.decodeIfPresent(String.self, forKey: .fallbackOCRText)
        self.fallbackImageAssetId = try c.decodeIfPresent(UUID.self, forKey: .fallbackImageAssetId)
        self.previewPNG = try c.decodeIfPresent(Data.self, forKey: .previewPNG)
        self.capturedAt = (try c.decodeIfPresent(Date.self, forKey: .capturedAt)) ?? Date()
    }

    public var selectorPathString: String {
        selector.map { $0.summary }.joined(separator: " > ")
    }
}

public struct FlowImageAsset: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var pngData: Data
    public var width: Int
    public var height: Int
    public var capturedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        pngData: Data,
        width: Int = 0,
        height: Int = 0,
        capturedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.pngData = pngData
        self.width = width
        self.height = height
        self.capturedAt = capturedAt
    }
}

public enum OnErrorPolicy: String, Codable, CaseIterable, Sendable {
    case throwError = "Throw error"
    case continueFlow = "Continue flow run"
}

public enum OnErrorContinueMode: String, Codable, CaseIterable, Sendable {
    case goToNextAction = "Go to next action"
    case repeatAction = "Repeat action"
    case goToLabel = "Go to label"
}

public struct OnErrorVariableRule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var variableName: String
    public var valueExpression: String

    public init(id: UUID = UUID(), variableName: String, valueExpression: String) {
        self.id = id
        self.variableName = variableName
        self.valueExpression = valueExpression
    }
}

public struct OnErrorTypeRule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var matchPattern: String
    public var policy: OnErrorPolicy
    public var continueMode: OnErrorContinueMode
    public var goToLabelName: String
    public var runSubflowName: String
    public var setVariableName: String
    public var setVariableValue: String

    public init(
        id: UUID = UUID(),
        matchPattern: String,
        policy: OnErrorPolicy = .continueFlow,
        continueMode: OnErrorContinueMode = .goToNextAction,
        goToLabelName: String = "",
        runSubflowName: String = "",
        setVariableName: String = "",
        setVariableValue: String = ""
    ) {
        self.id = id
        self.matchPattern = matchPattern
        self.policy = policy
        self.continueMode = continueMode
        self.goToLabelName = goToLabelName
        self.runSubflowName = runSubflowName
        self.setVariableName = setVariableName
        self.setVariableValue = setVariableValue
    }
}

public struct OnErrorConfig: Codable, Equatable, Hashable, Sendable {
    public var policy: OnErrorPolicy
    public var retryEnabled: Bool
    public var retryCount: Int
    public var retryIntervalSec: Double
    public var continueMode: OnErrorContinueMode
    public var goToLabelName: String
    public var runSubflowName: String
    public var setVariableName: String
    public var setVariableValue: String
    public var additionalVariableRules: [OnErrorVariableRule]
    public var errorRules: [OnErrorTypeRule]

    public init(
        policy: OnErrorPolicy = .throwError,
        retryEnabled: Bool = false,
        retryCount: Int = 1,
        retryIntervalSec: Double = 2.0,
        continueMode: OnErrorContinueMode = .goToNextAction,
        goToLabelName: String = "",
        runSubflowName: String = "",
        setVariableName: String = "",
        setVariableValue: String = "",
        additionalVariableRules: [OnErrorVariableRule] = [],
        errorRules: [OnErrorTypeRule] = []
    ) {
        self.policy = policy
        self.retryEnabled = retryEnabled
        self.retryCount = retryCount
        self.retryIntervalSec = retryIntervalSec
        self.continueMode = continueMode
        self.goToLabelName = goToLabelName
        self.runSubflowName = runSubflowName
        self.setVariableName = setVariableName
        self.setVariableValue = setVariableValue
        self.additionalVariableRules = additionalVariableRules
        self.errorRules = errorRules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.policy = (try c.decodeIfPresent(OnErrorPolicy.self, forKey: .policy)) ?? .throwError
        self.retryEnabled = (try c.decodeIfPresent(Bool.self, forKey: .retryEnabled)) ?? false
        self.retryCount = (try c.decodeIfPresent(Int.self, forKey: .retryCount)) ?? 1
        self.retryIntervalSec = (try c.decodeIfPresent(Double.self, forKey: .retryIntervalSec)) ?? 2.0
        self.continueMode = (try c.decodeIfPresent(OnErrorContinueMode.self, forKey: .continueMode)) ?? .goToNextAction
        self.goToLabelName = (try c.decodeIfPresent(String.self, forKey: .goToLabelName)) ?? ""
        self.runSubflowName = (try c.decodeIfPresent(String.self, forKey: .runSubflowName)) ?? ""
        self.setVariableName = (try c.decodeIfPresent(String.self, forKey: .setVariableName)) ?? ""
        self.setVariableValue = (try c.decodeIfPresent(String.self, forKey: .setVariableValue)) ?? ""
        self.additionalVariableRules = (try c.decodeIfPresent([OnErrorVariableRule].self, forKey: .additionalVariableRules)) ?? []
        self.errorRules = (try c.decodeIfPresent([OnErrorTypeRule].self, forKey: .errorRules)) ?? []
    }

    public var isCustomized: Bool {
        policy != .throwError
            || retryEnabled
            || !runSubflowName.isEmpty
            || !setVariableName.isEmpty
            || !additionalVariableRules.isEmpty
            || !errorRules.isEmpty
    }
}

public struct FlowStep: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var actionId: String
    public var parameters: [String: String]
    public var outputVariables: [String: String]
    public var disabledOutputs: Set<String>
    public var isEnabled: Bool
    public var hasBreakpoint: Bool
    public var comment: String?
    public var onError: OnErrorConfig

    public init(
        id: UUID = UUID(),
        actionId: String,
        parameters: [String: String] = [:],
        outputVariables: [String: String] = [:],
        disabledOutputs: Set<String> = [],
        isEnabled: Bool = true,
        hasBreakpoint: Bool = false,
        comment: String? = nil,
        onError: OnErrorConfig = OnErrorConfig()
    ) {
        self.id = id
        self.actionId = actionId
        self.parameters = parameters
        self.outputVariables = outputVariables
        self.disabledOutputs = disabledOutputs
        self.isEnabled = isEnabled
        self.hasBreakpoint = hasBreakpoint
        self.comment = comment
        self.onError = onError
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.actionId = try c.decode(String.self, forKey: .actionId)
        self.parameters = (try c.decodeIfPresent([String: String].self, forKey: .parameters)) ?? [:]
        self.outputVariables = (try c.decodeIfPresent([String: String].self, forKey: .outputVariables)) ?? [:]
        self.disabledOutputs = (try c.decodeIfPresent(Set<String>.self, forKey: .disabledOutputs)) ?? []
        self.isEnabled = (try c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
        self.hasBreakpoint = (try c.decodeIfPresent(Bool.self, forKey: .hasBreakpoint)) ?? false
        self.comment = try c.decodeIfPresent(String.self, forKey: .comment)
        self.onError = (try c.decodeIfPresent(OnErrorConfig.self, forKey: .onError)) ?? OnErrorConfig()
    }
}

public struct Subflow: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var steps: [FlowStep]

    public init(id: UUID = UUID(), name: String, steps: [FlowStep] = []) {
        self.id = id
        self.name = name
        self.steps = steps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? "Main"
        self.steps = (try c.decodeIfPresent([FlowStep].self, forKey: .steps)) ?? []
    }
}

public struct TriggerConfig: Codable, Equatable, Hashable, Sendable {
    public var hotkeyEnabled: Bool
    public var hotkeyKeyCode: UInt32
    public var hotkeyModifiers: UInt32
    public var hotkeyDisplay: String
    public var scheduleEnabled: Bool
    public var scheduleIntervalMinutes: Int
    public var watchFolderEnabled: Bool
    public var watchFolderPath: String

    public init(
        hotkeyEnabled: Bool = false,
        hotkeyKeyCode: UInt32 = 0,
        hotkeyModifiers: UInt32 = 0,
        hotkeyDisplay: String = "",
        scheduleEnabled: Bool = false,
        scheduleIntervalMinutes: Int = 60,
        watchFolderEnabled: Bool = false,
        watchFolderPath: String = ""
    ) {
        self.hotkeyEnabled = hotkeyEnabled
        self.hotkeyKeyCode = hotkeyKeyCode
        self.hotkeyModifiers = hotkeyModifiers
        self.hotkeyDisplay = hotkeyDisplay
        self.scheduleEnabled = scheduleEnabled
        self.scheduleIntervalMinutes = scheduleIntervalMinutes
        self.watchFolderEnabled = watchFolderEnabled
        self.watchFolderPath = watchFolderPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hotkeyEnabled = (try c.decodeIfPresent(Bool.self, forKey: .hotkeyEnabled)) ?? false
        self.hotkeyKeyCode = (try c.decodeIfPresent(UInt32.self, forKey: .hotkeyKeyCode)) ?? 0
        self.hotkeyModifiers = (try c.decodeIfPresent(UInt32.self, forKey: .hotkeyModifiers)) ?? 0
        self.hotkeyDisplay = (try c.decodeIfPresent(String.self, forKey: .hotkeyDisplay)) ?? ""
        self.scheduleEnabled = (try c.decodeIfPresent(Bool.self, forKey: .scheduleEnabled)) ?? false
        self.scheduleIntervalMinutes = max(1, (try c.decodeIfPresent(Int.self, forKey: .scheduleIntervalMinutes)) ?? 60)
        self.watchFolderEnabled = (try c.decodeIfPresent(Bool.self, forKey: .watchFolderEnabled)) ?? false
        self.watchFolderPath = (try c.decodeIfPresent(String.self, forKey: .watchFolderPath)) ?? ""
    }
}

public struct FlowDocument: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var description: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var lastRunAt: Date?
    public var lastRunStatus: RunStatus?
    public var subflows: [Subflow]
    public var inputVariables: [FlowVariableDeclaration]
    public var outputVariables: [FlowVariableDeclaration]
    public var sensitiveVariables: Set<String>
    public var uiElements: [PADUIElementRef]
    public var images: [FlowImageAsset]
    public var trigger: TriggerConfig
    public var executionDelayMs: Int
    public var isPinned: Bool
    public var isExample: Bool
    public var categoryTag: String

    public init(
        id: UUID = UUID(),
        name: String,
        description: String = "",
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        lastRunAt: Date? = nil,
        lastRunStatus: RunStatus? = nil,
        subflows: [Subflow] = [Subflow(name: "Main")],
        inputVariables: [FlowVariableDeclaration] = [],
        outputVariables: [FlowVariableDeclaration] = [],
        sensitiveVariables: Set<String> = [],
        uiElements: [PADUIElementRef] = [],
        images: [FlowImageAsset] = [],
        trigger: TriggerConfig = TriggerConfig(),
        executionDelayMs: Int = 100,
        isPinned: Bool = false,
        isExample: Bool = false,
        categoryTag: String = "Desktop"
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.lastRunAt = lastRunAt
        self.lastRunStatus = lastRunStatus
        self.subflows = subflows.isEmpty ? [Subflow(name: "Main")] : subflows
        self.inputVariables = inputVariables
        self.outputVariables = outputVariables
        self.sensitiveVariables = sensitiveVariables
        self.uiElements = uiElements
        self.images = images
        self.trigger = trigger
        self.executionDelayMs = executionDelayMs
        self.isPinned = isPinned
        self.isExample = isExample
        self.categoryTag = categoryTag
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? "Untitled Flow"
        self.description = (try c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        self.createdAt = (try c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        self.modifiedAt = (try c.decodeIfPresent(Date.self, forKey: .modifiedAt)) ?? self.createdAt
        self.lastRunAt = try c.decodeIfPresent(Date.self, forKey: .lastRunAt)
        self.lastRunStatus = try c.decodeIfPresent(RunStatus.self, forKey: .lastRunStatus)
        let decodedSubflows = (try c.decodeIfPresent([Subflow].self, forKey: .subflows)) ?? []
        self.subflows = decodedSubflows.isEmpty ? [Subflow(name: "Main")] : decodedSubflows
        self.inputVariables = (try c.decodeIfPresent([FlowVariableDeclaration].self, forKey: .inputVariables)) ?? []
        self.outputVariables = (try c.decodeIfPresent([FlowVariableDeclaration].self, forKey: .outputVariables)) ?? []
        self.sensitiveVariables = (try c.decodeIfPresent(Set<String>.self, forKey: .sensitiveVariables)) ?? []
        self.uiElements = (try c.decodeIfPresent([PADUIElementRef].self, forKey: .uiElements)) ?? []
        self.images = (try c.decodeIfPresent([FlowImageAsset].self, forKey: .images)) ?? []
        self.trigger = (try c.decodeIfPresent(TriggerConfig.self, forKey: .trigger)) ?? TriggerConfig()
        self.executionDelayMs = max(0, (try c.decodeIfPresent(Int.self, forKey: .executionDelayMs)) ?? 100)
        self.isPinned = (try c.decodeIfPresent(Bool.self, forKey: .isPinned)) ?? false
        self.isExample = (try c.decodeIfPresent(Bool.self, forKey: .isExample)) ?? false
        self.categoryTag = (try c.decodeIfPresent(String.self, forKey: .categoryTag)) ?? "Desktop"
    }

    public func subflow(named name: String) -> Subflow? {
        subflows.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public var totalStepCount: Int {
        subflows.reduce(0) { $0 + $1.steps.count }
    }
}

public enum LogSeverity: String, Codable, Sendable {
    case info
    case action
    case warning
    case error
    case success
}

public struct ExecutionLogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var severity: LogSeverity
    public var subflowName: String
    public var stepIndex: Int?
    public var actionName: String?
    public var message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        severity: LogSeverity,
        subflowName: String = "Main",
        stepIndex: Int? = nil,
        actionName: String? = nil,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.severity = severity
        self.subflowName = subflowName
        self.stepIndex = stepIndex
        self.actionName = actionName
        self.message = message
    }
}

public struct FlowRunRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var flowId: UUID
    public var flowName: String
    public var startedAt: Date
    public var endedAt: Date?
    public var status: RunStatus
    public var triggerSource: String
    public var durationMs: Int
    public var stepsExecuted: Int
    public var errorMessage: String?
    public var logs: [ExecutionLogEntry]
    public var outputSnapshot: [String: String]

    public init(
        id: UUID = UUID(),
        flowId: UUID,
        flowName: String,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        status: RunStatus = .running,
        triggerSource: String = "Manual",
        durationMs: Int = 0,
        stepsExecuted: Int = 0,
        errorMessage: String? = nil,
        logs: [ExecutionLogEntry] = [],
        outputSnapshot: [String: String] = [:]
    ) {
        self.id = id
        self.flowId = flowId
        self.flowName = flowName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.status = status
        self.triggerSource = triggerSource
        self.durationMs = durationMs
        self.stepsExecuted = stepsExecuted
        self.errorMessage = errorMessage
        self.logs = logs
        self.outputSnapshot = outputSnapshot
    }
}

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

public struct AppSettingsModel: Codable, Equatable, Sendable {
    public var defaultExecutionDelayMs: Int = 100
    public var appearanceMode: String = "System"
    public var themePreset: String = "Default"
    public var defaultAIProvider: String = AIProvider.gemini.rawValue
    public var defaultGeminiModel: String = AIProvider.gemini.defaultModel
    public var providerModels: [String: String] = [:]
    public var providerBaseURLs: [String: String] = [:]
    public var stopHotkeyDisplay: String = "Control+Option+Escape"
    public var showWelcomeTips: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultExecutionDelayMs = (try c.decodeIfPresent(Int.self, forKey: .defaultExecutionDelayMs)) ?? 100
        self.appearanceMode = (try c.decodeIfPresent(String.self, forKey: .appearanceMode)) ?? "System"
        self.themePreset = (try c.decodeIfPresent(String.self, forKey: .themePreset)) ?? "Default"
        let rawProvider = (try c.decodeIfPresent(String.self, forKey: .defaultAIProvider)) ?? AIProvider.gemini.rawValue
        self.defaultAIProvider = (AIProvider(rawValue: rawProvider) ?? .gemini).rawValue
        let rawGemini = (try c.decodeIfPresent(String.self, forKey: .defaultGeminiModel)) ?? AIProvider.gemini.defaultModel
        self.defaultGeminiModel = AIProviderClient.normalizeModel(rawGemini, for: .gemini)
        var models = (try c.decodeIfPresent([String: String].self, forKey: .providerModels)) ?? [:]
        for (key, value) in models {
            if let provider = AIProvider(rawValue: key) {
                models[key] = AIProviderClient.normalizeModel(value, for: provider)
            }
        }
        if models[AIProvider.gemini.rawValue]?.isEmpty ?? true {
            models[AIProvider.gemini.rawValue] = self.defaultGeminiModel
        } else if let m = models[AIProvider.gemini.rawValue] {
            self.defaultGeminiModel = m
        }
        self.providerModels = models
        self.providerBaseURLs = (try c.decodeIfPresent([String: String].self, forKey: .providerBaseURLs)) ?? [:]
        self.stopHotkeyDisplay = (try c.decodeIfPresent(String.self, forKey: .stopHotkeyDisplay)) ?? "Control+Option+Escape"
        self.showWelcomeTips = (try c.decodeIfPresent(Bool.self, forKey: .showWelcomeTips)) ?? true
    }

    public var activeAIProvider: AIProvider {
        get { AIProvider(rawValue: defaultAIProvider) ?? .gemini }
        set { defaultAIProvider = newValue.rawValue }
    }

    public func model(for provider: AIProvider) -> String {
        if let configured = providerModels[provider.rawValue], !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return AIProviderClient.normalizeModel(configured, for: provider)
        }
        if provider == .gemini && !defaultGeminiModel.isEmpty {
            return AIProviderClient.normalizeModel(defaultGeminiModel, for: .gemini)
        }
        return provider.defaultModel
    }

    public mutating func setModel(_ model: String, for provider: AIProvider) {
        let normalized = AIProviderClient.normalizeModel(model, for: provider)
        providerModels[provider.rawValue] = normalized
        if provider == .gemini {
            defaultGeminiModel = normalized
        }
    }

    public func baseURL(for provider: AIProvider) -> String {
        if let custom = providerBaseURLs[provider.rawValue], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom
        }
        return provider.defaultBaseURL
    }

    public mutating func setBaseURL(_ url: String, for provider: AIProvider) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == provider.defaultBaseURL {
            providerBaseURLs.removeValue(forKey: provider.rawValue)
        } else {
            providerBaseURLs[provider.rawValue] = trimmed
        }
    }
}

@MainActor
public final class FlowStore: ObservableObject {
    public static let shared = FlowStore()

    @Published public private(set) var flows: [FlowDocument] = []
    @Published public private(set) var runHistory: [FlowRunRecord] = []
    @Published public var settings: AppSettingsModel = AppSettingsModel()
    @Published public var lastStoreError: String? = nil

    public let rootDirectory: URL
    private let flowsDirectory: URL
    private let historyURL: URL
    private let settingsURL: URL
    private var fileModDates: [URL: Date] = [:]

    public init(rootDirectory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let newBase = appSupport.appendingPathComponent("MacAutomate", isDirectory: true)
        let legacyBase = appSupport.appendingPathComponent("PowerAutomateMac", isDirectory: true)
        if rootDirectory == nil && !FileManager.default.fileExists(atPath: newBase.path) && FileManager.default.fileExists(atPath: legacyBase.path) {
            do {
                try FileManager.default.copyItem(at: legacyBase, to: newBase)
            } catch {
                self.lastStoreError = "Failed to migrate legacy store: \(error.localizedDescription)"
            }
        }
        let base = rootDirectory ?? newBase
        self.rootDirectory = base
        self.flowsDirectory = base.appendingPathComponent("Flows", isDirectory: true)
        self.historyURL = base.appendingPathComponent("run_history.json")
        self.settingsURL = base.appendingPathComponent("settings.json")

        do {
            try FileManager.default.createDirectory(at: flowsDirectory, withIntermediateDirectories: true)
        } catch {
            self.lastStoreError = "Failed to create flows directory: \(error.localizedDescription)"
        }
        loadAll()
        if flows.isEmpty {
            seedStarterFlowIfEmpty()
        }
    }

    public var exampleFlows: [FlowDocument] { Self.builtInExamples }

    private func coordinatedRead(at url: URL) throws -> Data {
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { actualURL in
            result = Result { try Data(contentsOf: actualURL) }
        }
        if let coordError { throw coordError }
        return try result.get()
    }

    private func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { actualURL in
            do {
                try data.write(to: actualURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordError { throw coordError }
        if let writeError { throw writeError }
    }

    private func coordinatedRemove(at url: URL) throws {
        var coordError: NSError?
        var removeError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordError) { actualURL in
            do {
                if FileManager.default.fileExists(atPath: actualURL.path) {
                    try FileManager.default.removeItem(at: actualURL)
                }
            } catch {
                removeError = error
            }
        }
        if let coordError { throw coordError }
        if let removeError { throw removeError }
    }

    public func loadAll() {
        var errors: [String] = []
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if fm.fileExists(atPath: historyURL.path) {
            do {
                let data = try coordinatedRead(at: historyURL)
                self.runHistory = try decoder.decode([FlowRunRecord].self, from: data)
            } catch {
                errors.append("Failed to load run history: \(error.localizedDescription)")
            }
        }

        if fm.fileExists(atPath: settingsURL.path) {
            do {
                let data = try coordinatedRead(at: settingsURL)
                self.settings = try JSONDecoder().decode(AppSettingsModel.self, from: data)
            } catch {
                errors.append("Failed to load settings: \(error.localizedDescription)")
            }
        }
        AIProviderRuntimeConfig.shared.update(from: settings)

        do {
            let files = try fm.contentsOfDirectory(
                at: flowsDirectory,
                includingPropertiesForKeys: [.contentModificationDateKey]
            )
            var loaded: [FlowDocument] = []
            var modDates: [URL: Date] = [:]
            for file in files where file.pathExtension == "padflow" {
                do {
                    let data = try coordinatedRead(at: file)
                    var doc = try decoder.decode(FlowDocument.self, from: data)
                    applyLatestRunMetadata(to: &doc)
                    loaded.append(doc)
                    if let vals = try? file.resourceValues(forKeys: [.contentModificationDateKey]),
                       let mdate = vals.contentModificationDate {
                        modDates[file] = mdate
                    }
                } catch {
                    errors.append("Failed to load '\(file.lastPathComponent)': \(error.localizedDescription)")
                }
            }
            self.fileModDates = modDates
            self.flows = loaded.sorted { $0.modifiedAt > $1.modifiedAt }
        } catch {
            errors.append("Failed to list flows directory: \(error.localizedDescription)")
        }

        self.lastStoreError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    @discardableResult
    public func reloadFlowsIfChangedOnDisk() -> Bool {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: flowsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else {
            return false
        }
        var currentDates: [URL: Date] = [:]
        for file in files where file.pathExtension == "padflow" {
            let mdate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            currentDates[file] = mdate
        }
        guard currentDates != fileModDates else { return false }
        loadAll()
        return true
    }

    private func applyLatestRunMetadata(to doc: inout FlowDocument) {
        if let latest = runHistory.first(where: { $0.flowId == doc.id }) {
            let runDate = latest.endedAt ?? latest.startedAt
            if doc.lastRunAt == nil || runDate >= doc.lastRunAt! {
                doc.lastRunAt = runDate
                doc.lastRunStatus = latest.status
            }
        }
    }

    public func saveSettings() {
        AIProviderRuntimeConfig.shared.update(from: settings)
        do {
            let data = try JSONEncoder().encode(settings)
            try coordinatedWrite(data, to: settingsURL)
            lastStoreError = nil
        } catch {
            lastStoreError = "Failed to save settings: \(error.localizedDescription)"
        }
    }

    public func flow(id: UUID) -> FlowDocument? {
        flows.first(where: { $0.id == id }) ?? exampleFlows.first(where: { $0.id == id })
    }

    public func flow(named name: String) -> FlowDocument? {
        flows.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
    }

    @discardableResult
    public func createFlow(name: String, description: String = "") -> FlowDocument {
        let unique = uniqueFlowName(name.isEmpty ? "Untitled flow" : name)
        let doc = FlowDocument(name: unique, description: description, executionDelayMs: settings.defaultExecutionDelayMs)
        return saveFlow(doc)
    }

    public func renameFlow(id: UUID, newName: String) {
        guard var doc = flows.first(where: { $0.id == id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        doc.name = uniqueFlowName(trimmed, excludingId: id)
        saveFlow(doc)
    }

    private func uniqueFlowName(_ desired: String, excludingId: UUID? = nil) -> String {
        var unique = desired.trimmingCharacters(in: .whitespacesAndNewlines)
        if unique.isEmpty { unique = "Untitled flow" }
        var suffix = 2
        let base = unique
        while flows.contains(where: { $0.id != excludingId && $0.name.caseInsensitiveCompare(unique) == .orderedSame }) {
            unique = "\(base) \(suffix)"
            suffix += 1
        }
        return unique
    }

    @discardableResult
    public func saveFlow(_ doc: FlowDocument) -> FlowDocument {
        var updated = doc
        updated.modifiedAt = Date()
        updated.isExample = false

        let url = flowURL(for: updated.id)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(updated)
            try coordinatedWrite(data, to: url)
            if let mdate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                fileModDates[url] = mdate
            }
            lastStoreError = nil
        } catch {
            lastStoreError = "Failed to save flow '\(updated.name)': \(error.localizedDescription)"
        }
        if let idx = flows.firstIndex(where: { $0.id == updated.id }) {
            flows[idx] = updated
        } else {
            flows.insert(updated, at: 0)
        }
        flows.sort { $0.modifiedAt > $1.modifiedAt }
        return updated
    }

    public func deleteFlow(id: UUID) {
        let url = flowURL(for: id)
        do {
            try coordinatedRemove(at: url)
            fileModDates.removeValue(forKey: url)
            lastStoreError = nil
        } catch {
            lastStoreError = "Failed to delete flow: \(error.localizedDescription)"
        }
        flows.removeAll { $0.id == id }
    }

    @discardableResult
    public func duplicateFlow(_ source: FlowDocument, newName: String? = nil) -> FlowDocument {
        var copy = source
        copy.id = UUID()
        copy.name = uniqueFlowName(newName ?? "\(source.name) - Copy")
        copy.createdAt = Date()
        copy.modifiedAt = Date()
        copy.lastRunAt = nil
        copy.lastRunStatus = nil
        copy.isExample = false
        return saveFlow(copy)
    }

    public func recordRun(_ record: FlowRunRecord) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var coordError: NSError?
        var ioError: Error?
        var mergedHistory = runHistory

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: historyURL, options: .forReplacing, error: &coordError) { actualURL in
            var diskHistory: [FlowRunRecord] = []
            if let existing = try? Data(contentsOf: actualURL),
               let decoded = try? decoder.decode([FlowRunRecord].self, from: existing) {
                diskHistory = decoded
            }
            var combined: [FlowRunRecord] = [record]
            var seen = Set<UUID>([record.id])
            for item in diskHistory + mergedHistory where seen.insert(item.id).inserted {
                combined.append(item)
            }
            combined.sort { ($0.endedAt ?? $0.startedAt) > ($1.endedAt ?? $1.startedAt) }
            if combined.count > 250 {
                combined = Array(combined.prefix(250))
            }
            mergedHistory = combined
            do {
                let data = try encoder.encode(combined)
                try data.write(to: actualURL, options: .atomic)
            } catch {
                ioError = error
            }
        }

        if let err = coordError ?? ioError {
            lastStoreError = "Failed to save run history: \(err.localizedDescription)"
        }
        self.runHistory = mergedHistory

        if let idx = flows.firstIndex(where: { $0.id == record.flowId }) {
            flows[idx].lastRunAt = record.endedAt ?? Date()
            flows[idx].lastRunStatus = record.status
        }
    }

    public func clearRunHistory() {
        runHistory.removeAll()
        do {
            try coordinatedRemove(at: historyURL)
            lastStoreError = nil
        } catch {
            lastStoreError = "Failed to clear run history: \(error.localizedDescription)"
        }
    }

    public func exportFlow(_ doc: FlowDocument, to url: URL) throws {
        if url.pathExtension.lowercased() == "robin" {
            let script = RobinScriptCodec.serialize(flow: doc)
            try script.write(to: url, atomically: true, encoding: .utf8)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(doc)
            try data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    public func importFlow(from url: URL) throws -> FlowDocument {
        let ext = url.pathExtension.lowercased()
        if ext == "robin" || ext == "txt" {
            let text = try String(contentsOf: url, encoding: .utf8)
            let subs = RobinScriptCodec.parse(text)
            let name = uniqueFlowName(url.deletingPathExtension().lastPathComponent)
            let doc = FlowDocument(name: name, subflows: subs)
            saveFlow(doc)
            return doc
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var doc = try decoder.decode(FlowDocument.self, from: data)
        doc.id = UUID()
        doc.name = uniqueFlowName(doc.name)
        doc.modifiedAt = Date()
        saveFlow(doc)
        return doc
    }

    private func flowURL(for id: UUID) -> URL {
        flowsDirectory.appendingPathComponent("\(id.uuidString).padflow")
    }

    private func seedStarterFlowIfEmpty() {
        let starter = FlowDocument(
            name: "Welcome - System Health Report",
            description: "Inspects Mac system info and battery status and displays a summary dialog.",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "flow.comment", parameters: ["Text": "Collect macOS hardware and battery info"]),
                    FlowStep(actionId: "system.get_system_info", outputVariables: ["SystemInfo": "SystemInfo"]),
                    FlowStep(actionId: "macos.battery_info", outputVariables: ["BatteryInfo": "BatteryInfo"]),
                    FlowStep(actionId: "datetime.current", parameters: ["TimeZone": "Current date and time"], outputVariables: ["CurrentDateTime": "Now"]),
                    FlowStep(actionId: "message.display", parameters: [
                        "Title": "System Health Report",
                        "Message": "Host: %SystemInfo.HostName%\nOS: %SystemInfo.OSVersion%\nCPU Cores: %SystemInfo.ProcessorCount%\nBattery: %BatteryInfo.Percentage%%% (AC: %BatteryInfo.OnACPower%)\nChecked: %Now%",
                        "Icon": "Information",
                        "Buttons": "OK"
                    ])
                ])
            ],
            categoryTag: "System"
        )
        saveFlow(starter)
    }

    private static let builtInExamples: [FlowDocument] = [
        FlowDocument(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            name: "Organize Downloads by Extension",
            description: "Lists files in ~/Downloads and sorts PDFs into subfolders using Loops and Conditionals.",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "folder.get_special", parameters: ["SpecialFolder": "Downloads"], outputVariables: ["SpecialFolderPath": "DownloadsDir"]),
                    FlowStep(actionId: "folder.get_files", parameters: ["FolderPath": "%DownloadsDir.FullName%", "FileFilter": "*", "IncludeSubfolders": "False"], outputVariables: ["Files": "DownloadFiles"]),
                    FlowStep(actionId: "variables.set", parameters: ["Value": "0"], outputVariables: ["Variable": "MovedCount"]),
                    FlowStep(actionId: "loops.for_each", parameters: ["ValueToIterate": "%DownloadFiles%"], outputVariables: ["CurrentItem": "CurrentFile"]),
                    FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%CurrentFile.Extension%", "Operator": "Equal to (=)", "SecondOperand": ".pdf"]),
                    FlowStep(actionId: "folder.create", parameters: ["ParentFolder": "%DownloadsDir.FullName%", "FolderName": "PDFs"], outputVariables: ["NewFolder": "TargetFolder"]),
                    FlowStep(actionId: "file.move", parameters: ["SourcePath": "%CurrentFile.FullName%", "DestinationPath": "%TargetFolder.FullName%", "IfExists": "Overwrite"]),
                    FlowStep(actionId: "variables.increase", parameters: ["VariableName": "MovedCount", "Value": "1"]),
                    FlowStep(actionId: "conditionals.end"),
                    FlowStep(actionId: "loops.end"),
                    FlowStep(actionId: "message.display", parameters: ["Title": "Downloads Organized", "Message": "Moved %MovedCount% PDF file(s) in %DownloadsDir.FullName%.", "Icon": "Information", "Buttons": "OK"])
                ])
            ],
            isExample: true,
            categoryTag: "Files & Folders"
        ),
        FlowDocument(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            name: "REST API Fetch & CSV Export",
            description: "Calls a JSON REST API, converts JSON into Custom Objects, builds a DataTable, and exports to Desktop CSV.",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "http.invoke", parameters: ["URL": "https://jsonplaceholder.typicode.com/users", "Method": "GET"], outputVariables: ["WebServiceResponse": "RawJson", "StatusCode": "Status"]),
                    FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%Status%", "Operator": "Equal to (=)", "SecondOperand": "200"]),
                    FlowStep(actionId: "variables.json_to_object", parameters: ["JSON": "%RawJson%"], outputVariables: ["CustomObject": "UsersList"]),
                    FlowStep(actionId: "variables.create_datatable", parameters: ["Columns": "Name,Email,Company"], outputVariables: ["DataTable": "UsersTable"]),
                    FlowStep(actionId: "loops.for_each", parameters: ["ValueToIterate": "%UsersList%"], outputVariables: ["CurrentItem": "User"]),
                    FlowStep(actionId: "variables.insert_row", parameters: ["DataTable": "%UsersTable%", "Location": "End of data table", "RowValues": "%User.name%,%User.email%,%User.company.name%"]),
                    FlowStep(actionId: "loops.end"),
                    FlowStep(actionId: "folder.get_special", parameters: ["SpecialFolder": "Desktop"], outputVariables: ["SpecialFolderPath": "DesktopDir"]),
                    FlowStep(actionId: "file.write_csv", parameters: ["VariableToWrite": "%UsersTable%", "FilePath": "%DesktopDir.FullName%/users_export.csv", "IncludeHeaders": "True"]),
                    FlowStep(actionId: "message.notification", parameters: ["Title": "CSV Export Ready", "Body": "Exported %UsersTable.RowsCount% rows to Desktop/users_export.csv"]),
                    FlowStep(actionId: "conditionals.end")
                ])
            ],
            isExample: true,
            categoryTag: "Web & Data"
        ),
        FlowDocument(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
            name: "AI OCR Invoice Extractor",
            description: "Prompts for an image or PDF invoice, extracts structured JSON fields using your configured AI provider, and displays the summary.",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "message.select_file", parameters: ["Title": "Select Invoice Image or PDF", "AllowedExtensions": "pdf,png,jpg,jpeg"], outputVariables: ["SelectedFile": "InvoiceFile", "ButtonPressed": "Btn"]),
                    FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%Btn%", "Operator": "Equal to (=)", "SecondOperand": "OK"]),
                    FlowStep(actionId: "ai.ocr_extract", parameters: [
                        "Source": "Image or PDF file on disk",
                        "FilePath": "%InvoiceFile%",
                        "Prompt": "Extract vendor, invoice_number, invoice_date, and total_amount as JSON.",
                        "OutputFormat": "Structured JSON object",
                        "Provider": "auto",
                        "Model": ""
                    ], outputVariables: ["ExtractedText": "RawJSON", "StructuredData": "InvoiceData"]),
                    FlowStep(actionId: "message.display", parameters: ["Title": "Invoice Extracted", "Message": "Vendor: %InvoiceData.vendor%\nInvoice #: %InvoiceData.invoice_number%\nTotal: %InvoiceData.total_amount%", "Icon": "Information", "Buttons": "OK"]),
                    FlowStep(actionId: "conditionals.end")
                ])
            ],
            isExample: true,
            categoryTag: "AI Builder"
        ),
        FlowDocument(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!,
            name: "Clipboard Clean & Word Counter",
            description: "Reads clipboard text, trims whitespace, runs regex parsing, updates clipboard, and displays the count.",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "clipboard.get_text", outputVariables: ["ClipboardText": "RawClip"]),
                    FlowStep(actionId: "text.trim", parameters: ["Text": "%RawClip%", "TrimMode": "Both ends"], outputVariables: ["TrimmedText": "CleanText"]),
                    FlowStep(actionId: "text.parse", parameters: ["Text": "%CleanText%", "TextToFind": "\\S+", "IsRegEx": "True"], outputVariables: ["Matches": "Words"]),
                    FlowStep(actionId: "clipboard.set_text", parameters: ["Text": "%CleanText%"]),
                    FlowStep(actionId: "message.display", parameters: ["Title": "Clipboard Cleaned", "Message": "Trimmed clipboard (%CleanText.Length% chars, %Words.Count% words).", "Icon": "Information", "Buttons": "OK"])
                ])
            ],
            isExample: true,
            categoryTag: "Desktop & Text"
        )
    ]
}

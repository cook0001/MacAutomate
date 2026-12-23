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
import PDFKit
import Security

public enum AIProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case gemini = "gemini"
    case openai = "openai"
    case anthropic = "anthropic"
    case xai = "xai"
    case openrouter = "openrouter"
    case ollama = "ollama"
    case lmstudio = "lmstudio"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .openai: return "OpenAI (ChatGPT)"
        case .anthropic: return "Anthropic (Claude)"
        case .xai: return "xAI (Grok)"
        case .openrouter: return "OpenRouter"
        case .ollama: return "Ollama (Local)"
        case .lmstudio: return "LM Studio (Local)"
        case .custom: return "Custom OpenAI-Compatible"
        }
    }

    public var shortName: String {
        switch self {
        case .gemini: return "Gemini"
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .xai: return "Grok"
        case .openrouter: return "OpenRouter"
        case .ollama: return "Ollama"
        case .lmstudio: return "LM Studio"
        case .custom: return "Custom"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .lmstudio, .custom: return false
        default: return true
        }
    }

    public var supportsCustomBaseURL: Bool {
        switch self {
        case .ollama, .lmstudio, .custom, .openai, .openrouter, .xai: return true
        case .gemini, .anthropic: return false
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .xai: return "https://api.x.ai/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .ollama: return "http://localhost:11434/v1"
        case .lmstudio: return "http://localhost:1234/v1"
        case .custom: return ""
        }
    }

    public var apiKeyPlaceholder: String {
        switch self {
        case .gemini: return "Paste Gemini API key (AIza...)"
        case .openai: return "Paste OpenAI API key (sk-...)"
        case .anthropic: return "Paste Anthropic API key (sk-ant-...)"
        case .xai: return "Paste xAI API key (xai-...)"
        case .openrouter: return "Paste OpenRouter API key (sk-or-...)"
        case .ollama, .lmstudio: return "Optional bearer token (usually blank)"
        case .custom: return "Optional API key / bearer token"
        }
    }

    public var environmentVariable: String? {
        switch self {
        case .gemini: return "GEMINI_API_KEY"
        case .openai: return "OPENAI_API_KEY"
        case .anthropic: return "ANTHROPIC_API_KEY"
        case .xai: return "XAI_API_KEY"
        case .openrouter: return "OPENROUTER_API_KEY"
        case .ollama, .lmstudio, .custom: return nil
        }
    }

    var keychainService: String {
        switch self {
        case .gemini: return "com.macautomate.gemini"
        default: return "com.macautomate.ai.\(rawValue)"
        }
    }

    var legacyKeychainServices: [String] {
        switch self {
        case .gemini: return ["com.powerautomatemac.gemini"]
        default: return []
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.8-flash"
        case .openai: return "gpt-6.2-sol"
        case .anthropic: return "claude-sonnet-5-5"
        case .xai: return "grok-4.7"
        case .openrouter: return "openai/gpt-6.2-sol"
        case .ollama: return "qwen2.5vl:latest"
        case .lmstudio: return "local-model"
        case .custom: return ""
        }
    }

    public var curatedModels: [AIModelOption] {
        switch self {
        case .gemini:
            return [
                AIModelOption(id: "gemini-3.8-flash", displayName: "Gemini 3.8 Flash", summary: "Recommended · Fast multimodal, OCR & flow building (Free & Paid tiers)", provider: .gemini),
                AIModelOption(id: "gemini-3.5-flash-lite", displayName: "Gemini 3.5 Flash-Lite", summary: "Lowest latency & cost for high-throughput runs (Free & Paid tiers)", provider: .gemini),
                AIModelOption(id: "gemini-4-carbon", displayName: "Gemini 4 Carbon", summary: "Frontier reasoning & complex flow generation (Requires Paid billing)", provider: .gemini),
                AIModelOption(id: "gemini-4-hydrogen", displayName: "Gemini 4 Hydrogen", summary: "High-depth frontier reasoning & coding (Requires Paid billing)", provider: .gemini)
            ]
        case .openai:
            return [
                AIModelOption(id: "gpt-6.2-sol", displayName: "GPT-6.2 Sol", summary: "Balanced everyday workflows, coding & flow building", provider: .openai),
                AIModelOption(id: "gpt-6.1-terra", displayName: "GPT-6.1 Terra", summary: "Visual reasoning, screen locating & structured extraction", provider: .openai),
                AIModelOption(id: "gpt-6.2-astra", displayName: "GPT-6.2 Astra", summary: "Flagship heavy reasoning & multi-step agents", provider: .openai),
                AIModelOption(id: "gpt-6-luna", displayName: "GPT-6 Luna", summary: "Ultra-fast, low-cost classification & parsing", provider: .openai)
            ]
        case .anthropic:
            return [
                AIModelOption(id: "claude-sonnet-5-5", displayName: "Claude Sonnet 5.5", summary: "Fast intelligence for flows, vision OCR & JSON", provider: .anthropic),
                AIModelOption(id: "claude-opus-5-5", displayName: "Claude Opus 5.5", summary: "Flagship coding, agentic planning & complex docs", provider: .anthropic),
                AIModelOption(id: "claude-haiku-5-5", displayName: "Claude Haiku 5.5", summary: "High-speed classification, routing & extraction", provider: .anthropic),
                AIModelOption(id: "claude-fable-5-2", displayName: "Claude Fable 5.2", summary: "Deepest reasoning tier for demanding workflows", provider: .anthropic)
            ]
        case .xai:
            return [
                AIModelOption(id: "grok-4.7", displayName: "Grok 4.7", summary: "Flagship multimodal coding & agentic reasoning", provider: .xai),
                AIModelOption(id: "grok-4.20", displayName: "Grok 4.20", summary: "Fast agentic tool-calling with 2M context", provider: .xai)
            ]
        case .openrouter:
            return [
                AIModelOption(id: "openai/gpt-6.2-sol", displayName: "GPT-6.2 Sol (OpenRouter)", summary: "OpenAI balanced flagship via OpenRouter", provider: .openrouter),
                AIModelOption(id: "anthropic/claude-sonnet-5-5", displayName: "Claude Sonnet 5.5 (OpenRouter)", summary: "Anthropic balanced flagship via OpenRouter", provider: .openrouter),
                AIModelOption(id: "google/gemini-3.8-flash", displayName: "Gemini 3.8 Flash (OpenRouter)", summary: "Google fast multimodal via OpenRouter", provider: .openrouter),
                AIModelOption(id: "x-ai/grok-4.7", displayName: "Grok 4.7 (OpenRouter)", summary: "xAI flagship via OpenRouter", provider: .openrouter)
            ]
        case .ollama:
            return [
                AIModelOption(id: "qwen2.5vl:latest", displayName: "Qwen 2.5 VL (Local Vision)", summary: "Local multimodal OCR & screen understanding", provider: .ollama),
                AIModelOption(id: "llama3.3:latest", displayName: "Llama 3.3 (Local)", summary: "Local general text & workflow generation", provider: .ollama),
                AIModelOption(id: "deepseek-r1:latest", displayName: "DeepSeek R1 (Local)", summary: "Local step-by-step reasoning", provider: .ollama)
            ]
        case .lmstudio:
            return [
                AIModelOption(id: "local-model", displayName: "Active LM Studio Model", summary: "Uses whichever model is loaded in LM Studio", provider: .lmstudio)
            ]
        case .custom:
            return []
        }
    }
}

public struct AIModelOption: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var displayName: String
    public var summary: String
    public var provider: AIProvider

    public init(id: String, displayName: String, summary: String = "", provider: AIProvider = .gemini) {
        self.id = id
        self.displayName = displayName
        self.summary = summary
        self.provider = provider
    }
}

public enum AIProviderError: Error, LocalizedError {
    case missingAPIKey(AIProvider)
    case missingBaseURL(AIProvider)
    case missingModel(AIProvider)
    case invalidResponse(AIProvider, String)
    case httpError(AIProvider, Int, String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p):
            let envHint = p.environmentVariable.map { " or \($0)" } ?? ""
            return "\(p.displayName) API key is not configured. Add it in Settings → AI Providers\(envHint)."
        case .missingBaseURL(let p):
            return "\(p.displayName) base URL is empty. Configure the endpoint URL in Settings → AI Providers."
        case .missingModel(let p):
            return "No model specified for \(p.displayName). Select or enter a model ID in Settings or the action."
        case .invalidResponse(let p, let msg):
            return "\(p.displayName) invalid response: \(msg)"
        case .httpError(let p, let code, let body):
            return "\(p.displayName) error HTTP \(code): \(body)"
        }
    }
}

public enum AIKeyStore {
    private static let account = "api-key"

    public static func loadAPIKey(for provider: AIProvider) -> String? {
        if let envVar = provider.environmentVariable,
           let env = ProcessInfo.processInfo.environment[envVar]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        if let key = queryKeychain(service: provider.keychainService) {
            return key
        }
        for legacy in provider.legacyKeychainServices {
            if let key = queryKeychain(service: legacy) {
                return key
            }
        }
        return nil
    }

    public static func hasAPIKey(for provider: AIProvider) -> Bool {
        loadAPIKey(for: provider) != nil
    }

    public static func saveAPIKey(_ key: String, for provider: AIProvider) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteAPIKey(for: provider)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: provider.keychainService,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]
        let updates: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(updateStatus),
                userInfo: [NSLocalizedDescriptionKey: "Keychain update failed (status \(updateStatus))"]
            )
        }

        var attrs = query
        for (k, v) in updates { attrs[k] = v }
        let status = SecItemAdd(attrs as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (status \(status))"]
            )
        }
    }

    public static func deleteAPIKey(for provider: AIProvider) {
        let services = [provider.keychainService] + provider.legacyKeychainServices
        for svc in services {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account
            ]
            SecItemDelete(query as CFDictionary)
        }
    }

    private static func queryKeychain(service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Thread-safe runtime snapshot of AI provider settings so headless CLI and background flow runs
/// use the user's configured default provider, per-provider models, and custom base URLs.
public final class AIProviderRuntimeConfig: @unchecked Sendable {
    public static let shared = AIProviderRuntimeConfig()

    private let lock = NSLock()
    private var defaultProvider: AIProvider = .gemini
    private var providerModels: [AIProvider: String] = [:]
    private var providerBaseURLs: [AIProvider: String] = [:]

    private init() {}

    public func update(from settings: AppSettingsModel) {
        lock.lock()
        defer { lock.unlock() }
        defaultProvider = AIProvider(rawValue: settings.defaultAIProvider) ?? .gemini
        var models: [AIProvider: String] = [:]
        for (k, v) in settings.providerModels {
            if let p = AIProvider(rawValue: k) {
                models[p] = v
            }
        }
        if models[.gemini]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
           !settings.defaultGeminiModel.isEmpty {
            models[.gemini] = settings.defaultGeminiModel
        }
        providerModels = models

        var urls: [AIProvider: String] = [:]
        for (k, v) in settings.providerBaseURLs {
            if let p = AIProvider(rawValue: k) {
                urls[p] = v
            }
        }
        providerBaseURLs = urls
    }

    public func currentDefaultProvider() -> AIProvider {
        lock.lock()
        defer { lock.unlock() }
        return defaultProvider
    }

    public func defaultModel(for provider: AIProvider) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let configured = providerModels[provider], !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return AIProviderClient.normalizeModel(configured, for: provider)
        }
        return provider.defaultModel
    }

    public func baseURL(for provider: AIProvider) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let custom = providerBaseURLs[provider]?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return provider.defaultBaseURL
    }
}

public enum AIProviderClient {
    public static func inferProvider(fromModel rawModel: String) -> AIProvider? {
        let cleaned = rawModel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty, cleaned != "default", cleaned != "auto" else { return nil }
        if cleaned.hasPrefix("models/gemini-") || cleaned.hasPrefix("gemini-") { return .gemini }
        if cleaned.hasPrefix("claude-") { return .anthropic }
        if cleaned.hasPrefix("gpt-") || cleaned.hasPrefix("chatgpt-") || cleaned.hasPrefix("o1") || cleaned.hasPrefix("o3") || cleaned.hasPrefix("o4") {
            return .openai
        }
        if cleaned.hasPrefix("grok-") { return .xai }
        let openRouterPrefixes = ["openai/", "anthropic/", "google/", "meta-llama/", "x-ai/", "mistralai/", "deepseek/", "qwen/", "cohere/", "perplexity/"]
        if openRouterPrefixes.contains(where: { cleaned.hasPrefix($0) }) { return .openrouter }
        return nil
    }

    public static func resolveTarget(
        explicitProvider: String? = nil,
        explicitModel: String? = nil
    ) -> (provider: AIProvider, model: String) {
        let cleanedProvider = (explicitProvider ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanedModel = (explicitModel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isDefaultModelToken = cleanedModel.isEmpty || cleanedModel.caseInsensitiveCompare("default") == .orderedSame

        let provider: AIProvider
        if let parsed = AIProvider(rawValue: cleanedProvider) {
            provider = parsed
        } else if !isDefaultModelToken, let inferred = inferProvider(fromModel: cleanedModel) {
            provider = inferred
        } else {
            provider = AIProviderRuntimeConfig.shared.currentDefaultProvider()
        }

        let resolvedModel: String
        if isDefaultModelToken {
            resolvedModel = AIProviderRuntimeConfig.shared.defaultModel(for: provider)
        } else {
            resolvedModel = normalizeModel(cleanedModel, for: provider)
        }
        return (provider, resolvedModel)
    }

    public static func normalizeModel(_ raw: String, for provider: AIProvider) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("models/") {
            cleaned = String(cleaned.dropFirst("models/".count))
        }
        guard !cleaned.isEmpty else { return provider.defaultModel }

        switch provider {
        case .gemini:
            switch cleaned.lowercased() {
            case "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-2.0-flash", "gemini-2.0-flash-exp", "gemini-1.5-flash":
                return "gemini-3.8-flash"
            case "gemini-2.5-pro", "gemini-1.5-pro":
                return "gemini-4-carbon"
            default:
                return cleaned
            }
        case .openai:
            switch cleaned.lowercased() {
            case "gpt-4o", "gpt-4.1", "gpt-5", "o3", "o4":
                return "gpt-6.2-sol"
            case "gpt-4o-mini", "gpt-4.1-mini", "gpt-5-mini", "gpt-5-nano", "o4-mini":
                return "gpt-6-luna"
            default:
                return cleaned
            }
        case .anthropic:
            let lower = cleaned.lowercased()
            if lower.hasPrefix("claude-3-5-sonnet") || lower.hasPrefix("claude-3-7-sonnet") || lower == "claude-sonnet-4" {
                return "claude-sonnet-5-5"
            }
            if lower.hasPrefix("claude-3-5-haiku") || lower.hasPrefix("claude-3-haiku") {
                return "claude-haiku-5-5"
            }
            if lower.hasPrefix("claude-3-opus") {
                return "claude-opus-5-5"
            }
            return cleaned
        default:
            return cleaned
        }
    }

    public static func generateContent(
        prompt: String,
        systemInstruction: String? = nil,
        attachments: [(mimeType: String, data: Data)] = [],
        provider explicitProvider: String? = nil,
        model explicitModel: String? = nil,
        baseURLOverride: String? = nil,
        expectJSON: Bool = false
    ) async throws -> String {
        let target = resolveTarget(explicitProvider: explicitProvider, explicitModel: explicitModel)
        let provider = target.provider
        let model = target.model
        guard !model.isEmpty else {
            throw AIProviderError.missingModel(provider)
        }

        switch provider {
        case .gemini:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: .gemini))
            return try await callGemini(
                baseURL: baseURL.isEmpty ? AIProvider.gemini.defaultBaseURL : baseURL,
                prompt: prompt,
                systemInstruction: systemInstruction,
                attachments: attachments,
                model: model,
                expectJSON: expectJSON
            )
        case .anthropic:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: .anthropic))
            return try await callAnthropic(
                baseURL: baseURL.isEmpty ? AIProvider.anthropic.defaultBaseURL : baseURL,
                prompt: prompt,
                systemInstruction: systemInstruction,
                attachments: attachments,
                model: model,
                expectJSON: expectJSON
            )
        case .openai, .xai, .openrouter, .ollama, .lmstudio, .custom:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: provider))
            guard !baseURL.isEmpty else {
                throw AIProviderError.missingBaseURL(provider)
            }
            return try await callOpenAICompatible(
                provider: provider,
                baseURL: baseURL,
                prompt: prompt,
                systemInstruction: systemInstruction,
                attachments: attachments,
                model: model,
                expectJSON: expectJSON
            )
        }
    }

    public static func listAvailableModels(
        for provider: AIProvider,
        baseURLOverride: String? = nil
    ) async throws -> [AIModelOption] {
        switch provider {
        case .gemini:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: .gemini))
            return try await listGeminiModels(baseURL: baseURL.isEmpty ? AIProvider.gemini.defaultBaseURL : baseURL)
        case .anthropic:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: .anthropic))
            return try await listAnthropicModels(baseURL: baseURL.isEmpty ? AIProvider.anthropic.defaultBaseURL : baseURL)
        case .openai, .xai, .openrouter, .ollama, .lmstudio, .custom:
            let baseURL = normalizedBaseURL(baseURLOverride ?? AIProviderRuntimeConfig.shared.baseURL(for: provider))
            guard !baseURL.isEmpty else {
                throw AIProviderError.missingBaseURL(provider)
            }
            return try await listOpenAICompatibleModels(provider: provider, baseURL: baseURL)
        }
    }

    public static func stripCodeFences(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        var lines = trimmed.components(separatedBy: .newlines)
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
            lines.removeFirst()
        }
        if let last = lines.last, last.trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func mimeType(forPath path: String) -> String {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "pdf": return "application/pdf"
        case "txt", "csv", "md", "json", "xml": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    // MARK: - Gemini Adapter

    private static func callGemini(
        baseURL: String,
        prompt: String,
        systemInstruction: String?,
        attachments: [(mimeType: String, data: Data)],
        model: String,
        expectJSON: Bool
    ) async throws -> String {
        guard let apiKey = AIKeyStore.loadAPIKey(for: .gemini), !apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(.gemini)
        }
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let endpoint = "\(normalizedBaseURL(baseURL))/models/\(encodedModel):generateContent"
        guard let url = URL(string: endpoint) else {
            throw AIProviderError.invalidResponse(.gemini, "Malformed API URL")
        }

        var parts: [[String: Any]] = []
        for att in attachments {
            parts.append([
                "inline_data": [
                    "mime_type": att.mimeType,
                    "data": att.data.base64EncodedString()
                ]
            ])
        }
        parts.append(["text": prompt])

        var body: [String: Any] = ["contents": [["parts": parts]]]
        if let sys = systemInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !sys.isEmpty {
            body["system_instruction"] = ["parts": [["text": sys]]]
        }
        if expectJSON {
            body["generationConfig"] = ["response_mime_type": "application/json"]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.timeoutInterval = 90
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var msg = extractAPIErrorMessage(from: data)
            if status == 429 && msg.localizedCaseInsensitiveContains("limit: 0") && msg.localizedCaseInsensitiveContains("free_tier") {
                msg = "Model '\(model)' has 0 free-tier quota on this API key. Switch to 'gemini-3.8-flash' or 'gemini-3.5-flash-lite' in Settings -> AI Providers (or enable billing in Google AI Studio).\n\n\(msg)"
            }
            throw AIProviderError.httpError(.gemini, status, msg)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let respParts = content["parts"] as? [[String: Any]] else {
            throw AIProviderError.invalidResponse(.gemini, "Missing candidate text in response")
        }
        let text = respParts
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
        return expectJSON ? stripCodeFences(text) : text
    }

    private static func listGeminiModels(baseURL: String) async throws -> [AIModelOption] {
        guard let apiKey = AIKeyStore.loadAPIKey(for: .gemini), !apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(.gemini)
        }
        guard let url = URL(string: "\(normalizedBaseURL(baseURL))/models?pageSize=100") else {
            throw AIProviderError.invalidResponse(.gemini, "Malformed models URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.timeoutInterval = 25

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIProviderError.httpError(.gemini, status, extractAPIErrorMessage(from: data))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            throw AIProviderError.invalidResponse(.gemini, "Unexpected models list payload")
        }

        var options: [AIModelOption] = []
        for entry in models {
            guard let fullName = entry["name"] as? String else { continue }
            let methods = (entry["supportedGenerationMethods"] as? [String]) ?? []
            guard methods.contains("generateContent") else { continue }
            let id = fullName.hasPrefix("models/") ? String(fullName.dropFirst("models/".count)) : fullName
            let lower = id.lowercased()
            guard lower.hasPrefix("gemini-") else { continue }
            if lower.contains("embedding") || lower.contains("tts") || lower.contains("live") { continue }
            let display = (entry["displayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = (entry["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            options.append(AIModelOption(id: id, displayName: (display?.isEmpty == false ? display! : id), summary: desc, provider: .gemini))
        }

        return options.sorted { a, b in
            let rankA = geminiSortRank(a.id)
            let rankB = geminiSortRank(b.id)
            if rankA != rankB { return rankA < rankB }
            return a.id.localizedCaseInsensitiveCompare(b.id) == .orderedDescending
        }
    }

    private static func geminiSortRank(_ id: String) -> Int {
        switch id.lowercased() {
        case "gemini-3.8-flash": return 0
        case "gemini-4-carbon": return 1
        case "gemini-4-hydrogen": return 2
        case "gemini-3.5-flash-lite": return 3
        default:
            if id.lowercased().hasPrefix("gemini-4") { return 4 }
            if id.lowercased().hasPrefix("gemini-3") { return 5 }
            return 10
        }
    }

    // MARK: - Anthropic (Claude) Adapter

    private static func callAnthropic(
        baseURL: String,
        prompt: String,
        systemInstruction: String?,
        attachments: [(mimeType: String, data: Data)],
        model: String,
        expectJSON: Bool
    ) async throws -> String {
        guard let apiKey = AIKeyStore.loadAPIKey(for: .anthropic), !apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(.anthropic)
        }
        guard let url = URL(string: "\(normalizedBaseURL(baseURL))/messages") else {
            throw AIProviderError.invalidResponse(.anthropic, "Malformed API URL")
        }

        var blocks: [[String: Any]] = []
        for att in attachments {
            if att.mimeType.hasPrefix("image/") {
                blocks.append([
                    "type": "image",
                    "source": [
                        "type": "base64",
                        "media_type": att.mimeType,
                        "data": att.data.base64EncodedString()
                    ]
                ])
            } else if att.mimeType == "application/pdf" {
                blocks.append([
                    "type": "document",
                    "source": [
                        "type": "base64",
                        "media_type": "application/pdf",
                        "data": att.data.base64EncodedString()
                    ]
                ])
            } else if let text = String(data: att.data, encoding: .utf8) {
                blocks.append(["type": "text", "text": text])
            }
        }
        blocks.append(["type": "text", "text": prompt])

        var sysParts: [String] = []
        if let sys = systemInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !sys.isEmpty {
            sysParts.append(sys)
        }
        if expectJSON {
            sysParts.append("Respond with strictly valid raw JSON only. Do not wrap output in markdown code fences.")
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 8192,
            "messages": [
                ["role": "user", "content": blocks]
            ]
        ]
        if !sysParts.isEmpty {
            body["system"] = sysParts.joined(separator: "\n\n")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.timeoutInterval = 90
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIProviderError.httpError(.anthropic, status, extractAPIErrorMessage(from: data))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw AIProviderError.invalidResponse(.anthropic, "Missing content blocks in response")
        }
        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        return expectJSON ? stripCodeFences(text) : text
    }

    private static func listAnthropicModels(baseURL: String) async throws -> [AIModelOption] {
        guard let apiKey = AIKeyStore.loadAPIKey(for: .anthropic), !apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(.anthropic)
        }
        guard let url = URL(string: "\(normalizedBaseURL(baseURL))/models?limit=100") else {
            throw AIProviderError.invalidResponse(.anthropic, "Malformed models URL")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.timeoutInterval = 25

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIProviderError.httpError(.anthropic, status, extractAPIErrorMessage(from: data))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["data"] as? [[String: Any]] else {
            throw AIProviderError.invalidResponse(.anthropic, "Unexpected models list payload")
        }

        return entries.compactMap { entry in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            let display = (entry["display_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return AIModelOption(id: id, displayName: (display?.isEmpty == false ? display! : id), provider: .anthropic)
        }
    }

    // MARK: - OpenAI-Compatible Adapter (OpenAI, xAI Grok, OpenRouter, Ollama, LM Studio, Custom)

    private static func callOpenAICompatible(
        provider: AIProvider,
        baseURL: String,
        prompt: String,
        systemInstruction: String?,
        attachments: [(mimeType: String, data: Data)],
        model: String,
        expectJSON: Bool
    ) async throws -> String {
        let apiKey = AIKeyStore.loadAPIKey(for: provider)
        if provider.requiresAPIKey && (apiKey?.isEmpty ?? true) {
            throw AIProviderError.missingAPIKey(provider)
        }
        guard let url = URL(string: "\(baseURL)/chat/completions") else {
            throw AIProviderError.invalidResponse(provider, "Malformed endpoint URL: \(baseURL)/chat/completions")
        }

        var messages: [[String: Any]] = []
        var sysParts: [String] = []
        if let sys = systemInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !sys.isEmpty {
            sysParts.append(sys)
        }
        if expectJSON {
            sysParts.append("Respond with strictly valid raw JSON only.")
        }
        if !sysParts.isEmpty {
            messages.append(["role": "system", "content": sysParts.joined(separator: "\n\n")])
        }

        if attachments.isEmpty {
            messages.append(["role": "user", "content": prompt])
        } else {
            var contentParts: [[String: Any]] = [["type": "text", "text": prompt]]
            for att in attachments {
                if att.mimeType.hasPrefix("image/") {
                    contentParts.append([
                        "type": "image_url",
                        "image_url": ["url": "data:\(att.mimeType);base64,\(att.data.base64EncodedString())"]
                    ])
                } else if att.mimeType == "application/pdf" {
                    if provider == .openai {
                        contentParts.append([
                            "type": "file",
                            "file": [
                                "filename": "document.pdf",
                                "file_data": "data:application/pdf;base64,\(att.data.base64EncodedString())"
                            ]
                        ])
                    } else {
                        // Rasterize first pages via PDFKit so Grok / OpenRouter / Ollama / LM Studio vision models can read PDFs cleanly.
                        let pageImages = rasterizePDFPages(att.data, maxPages: 6)
                        if !pageImages.isEmpty {
                            for png in pageImages {
                                contentParts.append([
                                    "type": "image_url",
                                    "image_url": ["url": "data:image/png;base64,\(png.base64EncodedString())"]
                                ])
                            }
                        } else if let text = extractPDFTextFallback(att.data), !text.isEmpty {
                            contentParts.append(["type": "text", "text": "Attached PDF text:\n\(text)"])
                        }
                    }
                } else if let text = String(data: att.data, encoding: .utf8) {
                    contentParts.append(["type": "text", "text": text])
                }
            }
            messages.append(["role": "user", "content": contentParts])
        }

        var body: [String: Any] = [
            "model": model,
            "messages": messages
        ]
        if expectJSON && (provider == .openai || provider == .xai || provider == .openrouter) {
            body["response_format"] = ["type": "json_object"]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            req.setValue("https://macautomate.local", forHTTPHeaderField: "HTTP-Referer")
            req.setValue("Mac Automate", forHTTPHeaderField: "X-Title")
        }
        req.timeoutInterval = 120
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIProviderError.httpError(provider, status, extractAPIErrorMessage(from: data))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw AIProviderError.invalidResponse(provider, "Missing choices[0].message in response")
        }

        let text: String
        if let str = message["content"] as? String {
            text = str
        } else if let arr = message["content"] as? [[String: Any]] {
            text = arr.compactMap { $0["text"] as? String }.joined()
        } else {
            throw AIProviderError.invalidResponse(provider, "Empty message content")
        }
        return expectJSON ? stripCodeFences(text) : text
    }

    private static func listOpenAICompatibleModels(
        provider: AIProvider,
        baseURL: String
    ) async throws -> [AIModelOption] {
        let apiKey = AIKeyStore.loadAPIKey(for: provider)
        if provider.requiresAPIKey && (apiKey?.isEmpty ?? true) {
            throw AIProviderError.missingAPIKey(provider)
        }
        guard let url = URL(string: "\(baseURL)/models") else {
            throw AIProviderError.invalidResponse(provider, "Malformed models URL: \(baseURL)/models")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if let apiKey, !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            req.setValue("https://macautomate.local", forHTTPHeaderField: "HTTP-Referer")
            req.setValue("Mac Automate", forHTTPHeaderField: "X-Title")
        }
        req.timeoutInterval = 25

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIProviderError.httpError(provider, status, extractAPIErrorMessage(from: data))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["data"] as? [[String: Any]] else {
            throw AIProviderError.invalidResponse(provider, "Unexpected models list payload")
        }

        let excludedFragments = ["embedding", "whisper", "tts", "dall-e", "moderation", "audio", "realtime", "transcribe", "sora", "babbage", "davinci", "image-"]
        var options: [AIModelOption] = []
        for entry in entries {
            guard let id = entry["id"] as? String, !id.isEmpty else { continue }
            let lower = id.lowercased()
            if provider == .openai || provider == .xai {
                if excludedFragments.contains(where: { lower.contains($0) }) { continue }
            }
            let display = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = (entry["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            options.append(AIModelOption(id: id, displayName: (display?.isEmpty == false ? display! : id), summary: desc, provider: provider))
        }

        return options.sorted { a, b in
            a.id.localizedCaseInsensitiveCompare(b.id) == .orderedAscending
        }
    }

    // MARK: - Helpers

    static func normalizedBaseURL(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        return cleaned
    }

    private static func extractAPIErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errObj = json["error"] as? [String: Any],
               let message = errObj["message"] as? String,
               !message.isEmpty {
                return message
            }
            if let errStr = json["error"] as? String, !errStr.isEmpty {
                return errStr
            }
            if let message = json["message"] as? String, !message.isEmpty {
                return message
            }
        }
        return String(data: data, encoding: .utf8) ?? "Unknown error"
    }

    private static func rasterizePDFPages(_ pdfData: Data, maxPages: Int) -> [Data] {
        guard let doc = PDFDocument(data: pdfData) else { return [] }
        let count = min(doc.pageCount, maxPages)
        var images: [Data] = []
        for idx in 0..<count {
            guard let page = doc.page(at: idx) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = min(2.0, 1400.0 / max(bounds.width, bounds.height, 1.0))
            let size = NSSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
            let img = page.thumbnail(of: size, for: .mediaBox)
            if let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                images.append(png)
            }
        }
        return images
    }

    private static func extractPDFTextFallback(_ pdfData: Data) -> String? {
        PDFDocument(data: pdfData)?.string
    }
}

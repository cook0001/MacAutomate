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

import PowerAutomateCore
import SwiftUI

struct ConsoleSettingsView: View {
    @ObservedObject var store: FlowStore

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case permissions = "Permissions"
        case vault = "Credential Vault"
        case aiProviders = "AI Providers"

        var id: String { rawValue }
    }

    @State private var activeTab: SettingsTab = .general
    @State private var permissions = PermissionStatusSnapshot(
        accessibilityGranted: false,
        screenRecordingGranted: false,
        notificationsAuthorized: false,
        inputMonitoringGranted: false
    )

    @State private var daemonStatus = LaunchAgentStatus(
        label: LaunchAgentService.label,
        plistPath: LaunchAgentService.defaultPlistURL().path,
        cliPath: nil,
        isInstalled: false,
        isLoaded: false
    )
    @State private var daemonBusy = false
    @State private var daemonMessage = ""
    @State private var daemonMessageIsError = false

    @State private var vaultCredentials: [VaultCredentialSummary] = []
    @State private var newCredName = ""
    @State private var newCredUsername = ""
    @State private var newCredPassword = ""
    @State private var vaultStatus = ""
    @State private var vaultStatusIsError = false

    @State private var selectedAIProvider: AIProvider = .gemini
    @State private var aiKeyInput = ""
    @State private var aiBaseURLInput = ""
    @State private var aiCustomModelInput = ""
    @State private var aiProviderStatus: [AIProvider: String] = [:]
    @State private var aiProviderStatusIsError: [AIProvider: Bool] = [:]
    @State private var configuredAIProviders: Set<AIProvider> = []
    @State private var fetchedModelsByProvider: [AIProvider: [AIModelOption]] = [:]
    @State private var isFetchingModels = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings Section", selection: $activeTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch activeTab {
                    case .general: generalTab
                    case .permissions: permissionsTab
                    case .vault: vaultTab
                    case .aiProviders: aiProvidersTab
                    }
                }
                .padding(20)
                .frame(maxWidth: 680, alignment: .leading)
            }
        }
        .task {
            selectedAIProvider = store.settings.activeAIProvider
            syncSelectedAIProviderInputs()
            refreshConfiguredAIProviders()
            permissions = await PermissionsService.snapshot()
            vaultCredentials = KeychainVaultService.listCredentials()
            daemonStatus = await Task.detached(priority: .utility) { LaunchAgentService.status() }.value
        }
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Appearance & Runtime") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Appearance", selection: $store.settings.appearanceMode) {
                        Text("System").tag("System")
                        Text("Light").tag("Light")
                        Text("Dark").tag("Dark")
                    }
                    .onChange(of: store.settings.appearanceMode) { _, mode in
                        store.saveSettings()
                        ThemeManager.shared.applyAppearance(mode: mode)
                    }

                    Stepper(
                        "Default run delay: \(store.settings.defaultExecutionDelayMs) ms",
                        value: $store.settings.defaultExecutionDelayMs,
                        in: 0...2000,
                        step: 50
                    )
                    .onChange(of: store.settings.defaultExecutionDelayMs) { _, _ in
                        store.saveSettings()
                    }

                    HStack {
                        Text("Global emergency stop hotkey")
                        Spacer()
                        Text("Control+Option+Escape")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
            }

            GroupBox("Background Trigger Daemon (LaunchAgent)") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: daemonStatus.isLoaded ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(daemonStatus.isLoaded ? PADTheme.successGreen : .secondary)
                        Text(daemonStatus.isLoaded ? "Running in background" : "Stopped (triggers run only while Mac Automate is open)")
                            .font(.system(size: 12.5))
                        Spacer()
                        if daemonBusy {
                            ProgressView().controlSize(.small)
                        }
                        if daemonStatus.isLoaded || daemonStatus.isInstalled {
                            Button("Stop & Unload") {
                                runDaemonAction {
                                    try LaunchAgentService.stopAndRemove()
                                    return "Background daemon stopped."
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(daemonBusy)
                        }
                        Button(daemonStatus.isLoaded ? "Restart" : "Install & Start") {
                            runDaemonAction {
                                try LaunchAgentService.installAndStart()
                                return "Installed LaunchAgent at \(LaunchAgentService.defaultPlistURL().path)"
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PADTheme.brandBlue)
                        .disabled(daemonBusy)
                    }

                    if let cli = daemonStatus.cliPath {
                        Text("CLI runner: \(cli)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("LaunchAgent requires running from the MacAutomate.app bundle containing macautomate-cli.")
                            .font(.caption)
                            .foregroundStyle(PADTheme.warningAmber)
                    }

                    if !daemonMessage.isEmpty {
                        Text(daemonMessage)
                            .font(.caption)
                            .foregroundStyle(daemonMessageIsError ? PADTheme.errorRed : PADTheme.brandBlue)
                    }
                }
                .padding(10)
            }
        }
    }

    private var permissionsTab: some View {
        GroupBox("macOS Privacy & Security Permissions") {
            VStack(spacing: 10) {
                permissionRow(
                    title: "Accessibility (UI automation, keyboard, mouse, recorder)",
                    granted: permissions.accessibilityGranted,
                    pane: "Privacy_Accessibility"
                )
                Divider()
                permissionRow(
                    title: "Screen Recording (screenshots, image matching, OCR)",
                    granted: permissions.screenRecordingGranted,
                    pane: "Privacy_ScreenCapture"
                )
                Divider()
                permissionRow(
                    title: "Input Monitoring (global hotkey and recorder events)",
                    granted: permissions.inputMonitoringGranted,
                    pane: "Privacy_ListenEvent"
                )
                Divider()
                HStack {
                    Text("Changes in System Settings may require restarting Mac Automate.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") {
                        Task { permissions = await PermissionsService.snapshot() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(10)
        }
    }

    private var vaultTab: some View {
        GroupBox("Keychain Credential Vault") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Credentials are stored locally in macOS Keychain for Credential Vault, FTP/SFTP, and IMAP actions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("Name (e.g. ProdSFTP)", text: $newCredName)
                        .textFieldStyle(.roundedBorder)
                    TextField("Username", text: $newCredUsername)
                        .textFieldStyle(.roundedBorder)
                    SecureField("Password / secret", text: $newCredPassword)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        let name = newCredName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else {
                            vaultStatusIsError = true
                            vaultStatus = "Credential name is required."
                            return
                        }
                        guard !newCredPassword.isEmpty else {
                            vaultStatusIsError = true
                            vaultStatus = "Password or secret value is required."
                            return
                        }
                        do {
                            try KeychainVaultService.save(VaultCredential(
                                name: name,
                                username: newCredUsername,
                                password: newCredPassword
                            ))
                            vaultCredentials = KeychainVaultService.listCredentials()
                            vaultStatusIsError = false
                            vaultStatus = "Saved '\(name)' to Keychain Vault."
                            newCredName = ""
                            newCredUsername = ""
                            newCredPassword = ""
                        } catch {
                            vaultStatusIsError = true
                            vaultStatus = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .disabled(newCredName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newCredPassword.isEmpty)
                }

                if !vaultStatus.isEmpty {
                    Text(vaultStatus)
                        .font(.caption)
                        .foregroundStyle(vaultStatusIsError ? PADTheme.errorRed : PADTheme.brandBlue)
                }

                Divider()

                if vaultCredentials.isEmpty {
                    Text("No credentials stored yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(vaultCredentials) { cred in
                            HStack {
                                Image(systemName: "key.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(cred.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                if !cred.label.isEmpty {
                                    Text("(\(cred.label))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Delete", role: .destructive) {
                                    KeychainVaultService.delete(named: cred.name)
                                    vaultCredentials = KeychainVaultService.listCredentials()
                                    vaultStatusIsError = false
                                    vaultStatus = "Deleted '\(cred.name)'."
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private var aiProvidersTab: some View {
        GroupBox("AI Builder Provider Configuration") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Default provider for AI actions", selection: Binding(
                    get: { store.settings.activeAIProvider },
                    set: { newProvider in
                        store.settings.activeAIProvider = newProvider
                        store.saveSettings()
                        selectedAIProvider = newProvider
                        syncSelectedAIProviderInputs()
                    }
                )) {
                    ForEach(AIProvider.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }

                Divider()

                Picker("Configure provider", selection: $selectedAIProvider) {
                    ForEach(AIProvider.allCases) { p in
                        let suffix = isProviderReady(p) ? " (Configured)" : ""
                        Text("\(p.displayName)\(suffix)").tag(p)
                    }
                }
                .onChange(of: selectedAIProvider) { _, _ in
                    syncSelectedAIProviderInputs()
                }

                if selectedAIProvider.supportsCustomBaseURL {
                    HStack(spacing: 8) {
                        Text("Endpoint URL")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField(
                            selectedAIProvider.defaultBaseURL.isEmpty ? "https://your-endpoint/v1" : selectedAIProvider.defaultBaseURL,
                            text: $aiBaseURLInput
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onChange(of: aiBaseURLInput) { _, newVal in
                            store.settings.setBaseURL(newVal, for: selectedAIProvider)
                            store.saveSettings()
                            refreshConfiguredAIProviders()
                        }
                    }
                }

                HStack(spacing: 8) {
                    SecureField(selectedAIProvider.apiKeyPlaceholder, text: $aiKeyInput)
                        .textFieldStyle(.roundedBorder)
                    Button("Save Key") {
                        let target = selectedAIProvider
                        do {
                            try AIKeyStore.saveAPIKey(aiKeyInput, for: target)
                            aiKeyInput = ""
                            refreshConfiguredAIProviders()
                            aiProviderStatusIsError[target] = false
                            aiProviderStatus[target] = "Saved key to macOS Keychain."
                            Task { await testProviderAndFetchModels(target) }
                        } catch {
                            aiProviderStatusIsError[target] = true
                            aiProviderStatus[target] = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .disabled(aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        let target = selectedAIProvider
                        Task { await testProviderAndFetchModels(target) }
                    } label: {
                        if isFetchingModels {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Test")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isFetchingModels || (selectedAIProvider.requiresAPIKey && !configuredAIProviders.contains(selectedAIProvider)))

                    Button("Clear") {
                        let target = selectedAIProvider
                        AIKeyStore.deleteAPIKey(for: target)
                        fetchedModelsByProvider[target] = nil
                        refreshConfiguredAIProviders()
                        aiProviderStatusIsError[target] = false
                        aiProviderStatus[target] = "Removed key from Keychain."
                    }
                    .buttonStyle(.bordered)
                }

                if let statusText = aiProviderStatus[selectedAIProvider], !statusText.isEmpty {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle((aiProviderStatusIsError[selectedAIProvider] ?? false) ? PADTheme.errorRed : PADTheme.brandBlue)
                        .textSelection(.enabled)
                }

                let models = availableModels(for: selectedAIProvider)
                if !models.isEmpty {
                    Picker("Model", selection: Binding(
                        get: { store.settings.model(for: selectedAIProvider) },
                        set: { newModel in
                            store.settings.setModel(newModel, for: selectedAIProvider)
                            store.saveSettings()
                            aiCustomModelInput = newModel
                        }
                    )) {
                        ForEach(models) { model in
                            Text("\(model.displayName) (\(model.id))").tag(model.id)
                        }
                    }
                }

                if selectedAIProvider == .ollama || selectedAIProvider == .lmstudio || selectedAIProvider == .openrouter || selectedAIProvider == .custom {
                    HStack(spacing: 8) {
                        Text("Custom model")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("Model ID", text: $aiCustomModelInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        Button("Apply") {
                            let cleaned = aiCustomModelInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleaned.isEmpty else { return }
                            store.settings.setModel(cleaned, for: selectedAIProvider)
                            store.saveSettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(10)
        }
    }

    private func permissionRow(title: String, granted: Bool, pane: String) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? PADTheme.successGreen : PADTheme.warningAmber)
            Text(title)
                .font(.system(size: 12.5))
            Spacer()
            Text(granted ? "Granted" : "Not Granted")
                .font(.caption.weight(.medium))
                .foregroundStyle(granted ? PADTheme.successGreen : PADTheme.warningAmber)
            Button("Open Settings") {
                PermissionsService.openPrivacySettings(pane: pane)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func runDaemonAction(_ operation: @escaping @Sendable () throws -> String) {
        daemonBusy = true
        Task {
            let outcome: Result<(String, LaunchAgentStatus), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let msg = try operation()
                    let st = LaunchAgentService.status()
                    return .success((msg, st))
                } catch {
                    return .failure(error)
                }
            }.value

            daemonBusy = false
            switch outcome {
            case .success(let (msg, st)):
                daemonStatus = st
                daemonMessageIsError = false
                daemonMessage = msg
                TriggerSchedulerService.shared.setScheduledAndFolderPaused(st.isLoaded)
            case .failure(let err):
                daemonMessageIsError = true
                daemonMessage = err.localizedDescription
            }
        }
    }

    private func isProviderReady(_ provider: AIProvider) -> Bool {
        if provider.requiresAPIKey {
            return configuredAIProviders.contains(provider)
        }
        return !store.settings.baseURL(for: provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func refreshConfiguredAIProviders() {
        configuredAIProviders = Set(AIProvider.allCases.filter { AIKeyStore.hasAPIKey(for: $0) })
    }

    private func syncSelectedAIProviderInputs() {
        aiKeyInput = ""
        aiBaseURLInput = store.settings.baseURL(for: selectedAIProvider)
        aiCustomModelInput = store.settings.model(for: selectedAIProvider)
    }

    private func availableModels(for provider: AIProvider) -> [AIModelOption] {
        var result: [AIModelOption] = provider.curatedModels
        var seen = Set(result.map(\.id))
        for model in (fetchedModelsByProvider[provider] ?? []) where !seen.contains(model.id) {
            result.append(model)
            seen.insert(model.id)
        }
        let current = store.settings.model(for: provider)
        if !current.isEmpty, !seen.contains(current) {
            result.insert(AIModelOption(id: current, displayName: current, provider: provider), at: 0)
        }
        return result
    }

    private func testProviderAndFetchModels(_ provider: AIProvider) async {
        isFetchingModels = true
        aiProviderStatusIsError[provider] = false
        defer { isFetchingModels = false }
        do {
            let baseURL = store.settings.baseURL(for: provider)
            let models = try await AIProviderClient.listAvailableModels(for: provider, baseURLOverride: baseURL)
            fetchedModelsByProvider[provider] = models
            if store.settings.model(for: provider).isEmpty, let first = models.first {
                store.settings.setModel(first.id, for: provider)
                store.saveSettings()
                if selectedAIProvider == provider {
                    aiCustomModelInput = first.id
                }
            }
            aiProviderStatus[provider] = "Connected (\(models.count) models available on \(provider.shortName))."
        } catch {
            aiProviderStatusIsError[provider] = true
            aiProviderStatus[provider] = error.localizedDescription
        }
    }
}

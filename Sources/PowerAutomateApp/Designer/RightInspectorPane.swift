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
import UniformTypeIdentifiers

enum RightInspectorTab: String, CaseIterable, Identifiable {
    case variables = "Variables"
    case uiElements = "UI elements"
    case images = "Images"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .variables: return "x.squareroot"
        case .uiElements: return "macwindow.on.rectangle"
        case .images: return "photo"
        }
    }
}

struct UsageHit: Identifiable {
    let id = UUID()
    let subflowName: String
    let stepIndex: Int
    let stepId: UUID
    let summary: String
}

struct RightInspectorPane: View {
    @Binding var flow: FlowDocument
    @ObservedObject var engine: FlowExecutionEngine
    let discoveredVariables: [DiscoveredVariable]
    let onAddUIElement: () -> Void
    let onRecaptureUIElement: (PADUIElementRef, @escaping (PADUIElementRef) -> Void) -> Void
    let onJumpToStep: (String, UUID) -> Void
    let onCommitUndoableChange: () -> Void

    @State private var activeTab: RightInspectorTab? = .variables
    @State private var searchText = ""
    @State private var varFilter: String = "All"

    @State private var editingIODecl: FlowVariableDeclaration? = nil
    @State private var creatingIODirection: VariableDirection? = nil
    @State private var inspectingVar: InspectedVariableItem? = nil
    @State private var renamingFlowVar: String? = nil
    @State private var renameVarNewName = ""

    @State private var editingElement: PADUIElementRef? = nil
    @State private var renamingImage: FlowImageAsset? = nil
    @State private var renameImageText = ""
    @State private var previewingImage: FlowImageAsset? = nil

    @State private var usageTitle = ""
    @State private var usageHits: [UsageHit] = []
    @State private var showUsageSheet = false

    @State private var thumbnailCache: [UUID: NSImage] = [:]

    var body: some View {
        HStack(spacing: 0) {
            if let tab = activeTab {
                VStack(spacing: 0) {
                    HStack {
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button {
                            activeTab = nil
                        } label: {
                            Image(systemName: "sidebar.right")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Collapse pane")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(PADTheme.surfaceSecondary)

                    Divider()

                    switch tab {
                    case .variables: variablesTab
                    case .uiElements: uiElementsTab
                    case .images: imagesTab
                    }
                }
                .frame(minWidth: 230, idealWidth: 270, maxWidth: 360)
                .background(PADTheme.surfacePrimary)

                Divider()
            }

            // PAD-style vertical collapsible icon rail
            VStack(spacing: 4) {
                ForEach(RightInspectorTab.allCases) { tab in
                    let isOpen = activeTab == tab
                    Button {
                        activeTab = isOpen ? nil : tab
                    } label: {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13.5, weight: isOpen ? .semibold : .regular))
                            .foregroundStyle(isOpen ? PADTheme.brandBlue : .secondary)
                            .frame(width: 28, height: 28)
                            .background(isOpen ? PADTheme.brandLightBlue : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(tab.rawValue)
                }
                Spacer()
            }
            .padding(.vertical, 8)
            .frame(width: 36)
            .background(PADTheme.surfaceSecondary)
        }
        .sheet(item: Binding(
            get: { creatingIODirection.map { VarDirectionItem(direction: $0) } },
            set: { creatingIODirection = $0?.direction }
        )) { item in
            VariableDeclarationEditorSheet(
                existing: nil,
                defaultDirection: item.direction
            ) { decl in
                onCommitUndoableChange()
                if decl.direction == .input {
                    flow.inputVariables.append(decl)
                } else {
                    flow.outputVariables.append(decl)
                }
            }
        }
        .sheet(item: $editingIODecl) { decl in
            VariableDeclarationEditorSheet(
                existing: decl,
                defaultDirection: decl.direction
            ) { updated in
                onCommitUndoableChange()
                if updated.name != decl.name {
                    refactorVariableName(from: decl.name, to: updated.name)
                }
                if let idx = flow.inputVariables.firstIndex(where: { $0.id == decl.id }) {
                    flow.inputVariables[idx] = updated
                } else if let idx = flow.outputVariables.firstIndex(where: { $0.id == decl.id }) {
                    flow.outputVariables[idx] = updated
                }
            }
        }
        .sheet(item: $inspectingVar) { item in
            ValueInspectorModal(
                name: item.name,
                value: item.value,
                canEditLive: engine.status == .paused,
                isSensitive: isVariableSensitive(item.name),
                onSaveLive: { updated in
                    engine.updateLiveVariable(name: item.name, value: updated)
                }
            )
        }
        .sheet(item: Binding(
            get: { renamingFlowVar.map { RenameStringItem(name: $0) } },
            set: { renamingFlowVar = $0?.name }
        )) { item in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Variable").font(.headline)
                TextField("New variable name", text: $renameVarNewName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                Text("Updates references across all subflows, parameters, outputs, and On error rules.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { renamingFlowVar = nil }
                    Button("Rename") {
                        let clean = renameVarNewName.trimmingCharacters(in: CharacterSet(charactersIn: "% \n"))
                        if !clean.isEmpty && clean != item.name {
                            onCommitUndoableChange()
                            refactorVariableName(from: item.name, to: clean)
                        }
                        renamingFlowVar = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 330)
        }
        .sheet(item: $editingElement) { el in
            SelectorEditorSheet(
                element: el,
                imageAssets: flow.images,
                availableVariables: discoveredVariables
            ) { updated in
                onCommitUndoableChange()
                if let idx = flow.uiElements.firstIndex(where: { $0.id == updated.id }) {
                    flow.uiElements[idx] = updated
                }
            }
        }
        .sheet(item: $renamingImage) { asset in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Image").font(.headline)
                TextField("Image name", text: $renameImageText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { renamingImage = nil }
                    Button("Rename") {
                        let clean = renameImageText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty, let idx = flow.images.firstIndex(where: { $0.id == asset.id }) {
                            onCommitUndoableChange()
                            let oldName = flow.images[idx].name
                            flow.images[idx].name = clean
                            updateImageNameReferences(from: oldName, to: clean)
                        }
                        renamingImage = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 300)
        }
        .sheet(item: $previewingImage) { asset in
            VStack(spacing: 12) {
                HStack {
                    Text(asset.name).font(.headline)
                    Spacer()
                    Text("\(asset.width) x \(asset.height) px")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let img = cachedImage(for: asset) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 520, maxHeight: 380)
                        .border(PADTheme.borderSubtle)
                }
                HStack {
                    Spacer()
                    Button("Close") { previewingImage = nil }
                        .buttonStyle(.borderedProminent)
                        .tint(PADTheme.brandBlue)
                }
            }
            .padding(16)
            .frame(minWidth: 360, minHeight: 280)
        }
        .sheet(isPresented: $showUsageSheet) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Usages of \(usageTitle)")
                    .font(.headline)
                if usageHits.isEmpty {
                    Text("Not referenced in any action step.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(usageHits) { hit in
                        Button {
                            showUsageSheet = false
                            onJumpToStep(hit.subflowName, hit.stepId)
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(hit.subflowName):\(hit.stepIndex + 1)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(PADTheme.brandBlue)
                                    .frame(width: 90, alignment: .leading)
                                Text(hit.summary)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.bordered)
                }
                HStack {
                    Spacer()
                    Button("Close") { showUsageSheet = false }
                        .buttonStyle(.borderedProminent)
                        .tint(PADTheme.brandBlue)
                }
            }
            .padding(16)
            .frame(width: 480, height: 340)
        }
    }

    // MARK: - Variables Tab

    private var variablesTab: some View {
        let liveMap = Dictionary(uniqueKeysWithValues: engine.liveVariables.map { ($0.key.lowercased(), $0.value) })
        let ioDecls = (flow.inputVariables + flow.outputVariables).filter { decl in
            (searchText.isEmpty || decl.name.localizedCaseInsensitiveContains(searchText))
                && (varFilter != "Sensitive" || decl.isSensitive || isVariableSensitive(decl.name))
        }
        let ioNamesLower = Set((flow.inputVariables + flow.outputVariables).map { $0.name.lowercased() })
        let flowVarNames = combinedFlowVariableNames(excludingLower: ioNamesLower)

        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("Search variables", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                Menu {
                    Button("All") { varFilter = "All" }
                    Button("Inputs / Outputs") { varFilter = "IO" }
                    Button("Sensitive only") { varFilter = "Sensitive" }
                } label: {
                    Image(systemName: varFilter == "All" ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(varFilter == "All" ? .secondary : PADTheme.brandBlue)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Filter variables")

                Menu {
                    Button("New Input variable") { creatingIODirection = .input }
                    Button("New Output variable") { creatingIODirection = .output }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Add Input / Output variable")
            }
            .padding(8)

            Divider()

            List {
                Section("Input / Output variables") {
                    if ioDecls.isEmpty {
                        Text("No Input/Output variables")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(ioDecls) { decl in
                            ioVariableRow(decl, liveValue: liveMap[decl.name.lowercased()])
                        }
                    }
                }

                if varFilter != "IO" {
                    Section("Flow variables") {
                        if flowVarNames.isEmpty {
                            Text("Flow variables produced by actions appear here")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(flowVarNames, id: \.self) { name in
                                flowVariableRow(name: name, liveValue: liveMap[name.lowercased()])
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func ioVariableRow(_ decl: FlowVariableDeclaration, liveValue: PADValue?) -> some View {
        let sensitive = decl.isSensitive || isVariableSensitive(decl.name)
        return HStack(spacing: 6) {
            Image(systemName: decl.direction == .input ? "arrow.right.circle" : "arrow.left.circle")
                .font(.system(size: 11))
                .foregroundStyle(PADTheme.brandBlue)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(decl.name)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                    if sensitive {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
                if let val = liveValue {
                    Text(sensitive ? "••••••••" : val.prettySummary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("\(decl.direction == .input ? "In" : "Out") • \(decl.dataType.rawValue)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if let liveValue {
                inspectingVar = InspectedVariableItem(name: decl.name, value: liveValue)
            } else {
                editingIODecl = decl
            }
        }
        .contextMenu {
            Button("Edit declaration...") { editingIODecl = decl }
            Button("Inspect value") { inspectingVar = InspectedVariableItem(name: decl.name, value: liveValue ?? .empty) }
            Button("Find usages") { showVariableUsages(decl.name) }
            Divider()
            Button("Delete", role: .destructive) {
                onCommitUndoableChange()
                flow.inputVariables.removeAll { $0.id == decl.id }
                flow.outputVariables.removeAll { $0.id == decl.id }
            }
        }
    }

    private func isVariableSensitive(_ name: String) -> Bool {
        flow.sensitiveVariables.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
            || (flow.inputVariables + flow.outputVariables).contains(where: { $0.isSensitive && $0.name.caseInsensitiveCompare(name) == .orderedSame })
    }

    private func flowVariableRow(name: String, liveValue: PADValue?) -> some View {
        let isSensitive = isVariableSensitive(name)
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text("%\(name)%")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(PADTheme.variableChipText)
                if let val = liveValue {
                    Text(isSensitive ? "••••••••" : val.prettySummary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                onCommitUndoableChange()
                if isSensitive {
                    flow.sensitiveVariables = Set(flow.sensitiveVariables.filter { $0.caseInsensitiveCompare(name) != .orderedSame })
                } else {
                    flow.sensitiveVariables.insert(name)
                }
            } label: {
                Image(systemName: isSensitive ? "eye.slash" : "eye")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(isSensitive ? "Unmark sensitive" : "Mark as sensitive")
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            inspectingVar = InspectedVariableItem(name: name, value: liveValue ?? .empty)
        }
        .contextMenu {
            Button("Inspect value") {
                inspectingVar = InspectedVariableItem(name: name, value: liveValue ?? .empty)
            }
            Button("Rename variable...") {
                renameVarNewName = name
                renamingFlowVar = name
            }
            Button("Find usages") {
                showVariableUsages(name)
            }
            Divider()
            Button(isSensitive ? "Unmark sensitive" : "Mark as sensitive") {
                onCommitUndoableChange()
                if isSensitive {
                    flow.sensitiveVariables = Set(flow.sensitiveVariables.filter { $0.caseInsensitiveCompare(name) != .orderedSame })
                } else {
                    flow.sensitiveVariables.insert(name)
                }
            }
        }
    }

    private func combinedFlowVariableNames(excludingLower: Set<String>) -> [String] {
        var seen = excludingLower
        var result: [String] = []
        for n in discoveredVariables.map(\.name) + engine.liveVariables.map(\.key) {
            let lower = n.lowercased()
            guard !seen.contains(lower) else { continue }
            guard searchText.isEmpty || n.localizedCaseInsensitiveContains(searchText) else { continue }
            if varFilter == "Sensitive" && !isVariableSensitive(n) { continue }
            seen.insert(lower)
            result.append(n)
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: - UI Elements Tab (Hierarchical App -> Window -> Element Tree)

    private var uiElementsTab: some View {
        let groupedByApp = Dictionary(grouping: flow.uiElements) { el -> String in
            el.appName.isEmpty ? "Other Applications" : el.appName
        }
        let sortedApps = groupedByApp.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        return VStack(spacing: 0) {
            HStack {
                Button {
                    onAddUIElement()
                } label: {
                    Label("Add UI element", systemImage: "scope")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .controlSize(.small)
                Spacer()
            }
            .padding(8)

            Divider()

            if flow.uiElements.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No UI elements captured")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Click Add UI element to pick buttons, fields, or windows across macOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(sortedApps, id: \.self) { appName in
                        let appEls = groupedByApp[appName] ?? []
                        let groupedByWin = Dictionary(grouping: appEls) { el -> String in
                            el.windowTitle.isEmpty ? "Main Window" : el.windowTitle
                        }
                        let sortedWins = groupedByWin.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

                        Section(appName) {
                            ForEach(sortedWins, id: \.self) { winTitle in
                                DisclosureGroup(winTitle) {
                                    ForEach(groupedByWin[winTitle] ?? []) { el in
                                        uiElementRow(el)
                                    }
                                }
                                .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }

    private func uiElementRow(_ el: PADUIElementRef) -> some View {
        HStack(spacing: 8) {
            if let png = el.previewPNG, let img = cachedPreview(id: el.id, data: png) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 24)
                    .border(PADTheme.borderSubtle)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(el.name)
                    .font(.system(size: 12, weight: .medium))
                Text(el.selectorPathString)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editingElement = el
        }
        .contextMenu {
            Button("Edit selector...") { editingElement = el }
            Button("Highlight on screen") {
                if let ax = AccessibilityService.resolveElement(el),
                   let frame = AccessibilityService.elementFrame(ax) {
                    ScreenHighlightFlash.flash(cgRect: frame)
                }
            }
            Button("Recapture...") {
                onRecaptureUIElement(el) { captured in
                    onCommitUndoableChange()
                    if let idx = flow.uiElements.firstIndex(where: { $0.id == el.id }) {
                        var updated = captured
                        updated.id = el.id
                        updated.name = el.name
                        flow.uiElements[idx] = updated
                    }
                }
            }
            Button("Find usages") {
                showAssetUsages(title: "UI element '\(el.name)'", idString: el.id.uuidString, name: el.name)
            }
            Divider()
            Button("Delete", role: .destructive) {
                onCommitUndoableChange()
                flow.uiElements.removeAll { $0.id == el.id }
            }
        }
    }

    // MARK: - Images Tab

    private var imagesTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    Task {
                        if let cap = await OCRAndVisionService.captureInteractiveRegionPNG() {
                            onCommitUndoableChange()
                            let asset = FlowImageAsset(
                                name: Self.nextImageName(in: flow.images),
                                pngData: cap.data,
                                width: cap.width,
                                height: cap.height
                            )
                            flow.images.append(asset)
                        }
                    }
                } label: {
                    Label("Capture", systemImage: "camera.viewfinder")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .controlSize(.small)

                Button {
                    importImageFromDisk()
                } label: {
                    Label("Import", systemImage: "photo.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
            }
            .padding(8)

            Divider()

            if flow.images.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No captured images")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Capture screen regions or import PNG files for image matching and OCR.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(flow.images) { asset in
                        HStack(spacing: 8) {
                            if let img = cachedImage(for: asset) {
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 44, height: 32)
                                    .border(PADTheme.borderSubtle)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(asset.name)
                                    .font(.system(size: 12, weight: .medium))
                                Text("\(asset.width) x \(asset.height) px")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            previewingImage = asset
                        }
                        .contextMenu {
                            Button("Preview") { previewingImage = asset }
                            Button("Rename...") {
                                renameImageText = asset.name
                                renamingImage = asset
                            }
                            Button("Find usages") {
                                showAssetUsages(title: "Image '\(asset.name)'", idString: asset.id.uuidString, name: asset.name)
                            }
                            Divider()
                            Button("Delete", role: .destructive) {
                                onCommitUndoableChange()
                                thumbnailCache.removeValue(forKey: asset.id)
                                flow.images.removeAll { $0.id == asset.id }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    static func nextImageName(in existing: [FlowImageAsset]) -> String {
        let maxIndex = existing.compactMap { asset -> Int? in
            guard asset.name.hasPrefix("Image_") else { return nil }
            return Int(asset.name.dropFirst("Image_".count))
        }.max() ?? 0
        var n = max(maxIndex + 1, 1)
        while existing.contains(where: { $0.name.caseInsensitiveCompare("Image_\(n)") == .orderedSame }) {
            n += 1
        }
        return "Image_\(n)"
    }

    private func importImageFromDisk() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        if panel.runModal() == .OK, let url = panel.url,
           let img = NSImage(contentsOf: url),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            onCommitUndoableChange()
            let base = url.deletingPathExtension().lastPathComponent
            let name = flow.images.contains(where: { $0.name.caseInsensitiveCompare(base) == .orderedSame })
                ? Self.nextImageName(in: flow.images)
                : base
            flow.images.append(FlowImageAsset(name: name, pngData: png, width: rep.pixelsWide, height: rep.pixelsHigh))
        }
    }

    private func cachedImage(for asset: FlowImageAsset) -> NSImage? {
        cachedPreview(id: asset.id, data: asset.pngData)
    }

    private func cachedPreview(id: UUID, data: Data) -> NSImage? {
        if let hit = thumbnailCache[id] { return hit }
        guard let img = NSImage(data: data) else { return nil }
        DispatchQueue.main.async {
            thumbnailCache[id] = img
        }
        return img
    }

    // MARK: - Refactor & Usage Helpers

    private func refactorVariableName(from oldName: String, to newName: String) {
        let pattern = "(?i)(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for: oldName) + "(?![A-Za-z0-9_])"
        let regex = try? NSRegularExpression(pattern: pattern)

        func replaceInsideExpressions(_ raw: String) -> String {
            guard raw.contains("%"), let regex else { return raw }
            let range = NSRange(location: 0, length: (raw as NSString).length)
            return regex.stringByReplacingMatches(in: raw, range: range, withTemplate: newName)
        }

        for sIdx in flow.subflows.indices {
            for stIdx in flow.subflows[sIdx].steps.indices {
                var step = flow.subflows[sIdx].steps[stIdx]
                let def = ActionCatalog.shared.action(id: step.actionId)
                for (k, v) in step.parameters {
                    if let spec = def?.parameters.first(where: { $0.key == k }), case .variableName = spec.kind {
                        if v.caseInsensitiveCompare(oldName) == .orderedSame {
                            step.parameters[k] = newName
                        }
                    } else {
                        let replaced = replaceInsideExpressions(v)
                        if replaced != v { step.parameters[k] = replaced }
                    }
                }
                for (k, v) in step.outputVariables {
                    if v.caseInsensitiveCompare(oldName) == .orderedSame {
                        step.outputVariables[k] = newName
                    }
                }
                if step.onError.setVariableName.caseInsensitiveCompare(oldName) == .orderedSame {
                    step.onError.setVariableName = newName
                }
                step.onError.setVariableValue = replaceInsideExpressions(step.onError.setVariableValue)
                for rIdx in step.onError.additionalVariableRules.indices {
                    if step.onError.additionalVariableRules[rIdx].variableName.caseInsensitiveCompare(oldName) == .orderedSame {
                        step.onError.additionalVariableRules[rIdx].variableName = newName
                    }
                    step.onError.additionalVariableRules[rIdx].valueExpression = replaceInsideExpressions(step.onError.additionalVariableRules[rIdx].valueExpression)
                }
                flow.subflows[sIdx].steps[stIdx] = step
            }
        }
        if flow.sensitiveVariables.contains(where: { $0.caseInsensitiveCompare(oldName) == .orderedSame }) {
            flow.sensitiveVariables = Set(flow.sensitiveVariables.filter { $0.caseInsensitiveCompare(oldName) != .orderedSame })
            flow.sensitiveVariables.insert(newName)
        }
    }

    private func updateImageNameReferences(from oldName: String, to newName: String) {
        for sIdx in flow.subflows.indices {
            for stIdx in flow.subflows[sIdx].steps.indices {
                if (flow.subflows[sIdx].steps[stIdx].parameters["ImageId"] ?? "").caseInsensitiveCompare(oldName) == .orderedSame {
                    flow.subflows[sIdx].steps[stIdx].parameters["ImageId"] = newName
                }
            }
        }
    }

    private func showVariableUsages(_ varName: String) {
        var hits: [UsageHit] = []
        let catalog = ActionCatalog.shared
        for sub in flow.subflows {
            for (idx, step) in sub.steps.enumerated() {
                let inOut = step.outputVariables.values.contains { $0.caseInsensitiveCompare(varName) == .orderedSame }
                let inParam = step.parameters.values.contains { $0.localizedCaseInsensitiveContains(varName) }
                let inOnErr = step.onError.setVariableName.caseInsensitiveCompare(varName) == .orderedSame
                    || step.onError.setVariableValue.localizedCaseInsensitiveContains(varName)
                if inOut || inParam || inOnErr {
                    let def = catalog.action(id: step.actionId)
                    let summary = def?.displaySentence(for: step, uiElements: flow.uiElements, images: flow.images) ?? step.actionId
                    hits.append(UsageHit(subflowName: sub.name, stepIndex: idx, stepId: step.id, summary: summary))
                }
            }
        }
        usageTitle = "%\(varName)%"
        usageHits = hits
        showUsageSheet = true
    }

    private func showAssetUsages(title: String, idString: String, name: String) {
        var hits: [UsageHit] = []
        let catalog = ActionCatalog.shared
        for sub in flow.subflows {
            for (idx, step) in sub.steps.enumerated() {
                let matched = step.parameters.values.contains {
                    $0.caseInsensitiveCompare(idString) == .orderedSame || $0.caseInsensitiveCompare(name) == .orderedSame
                }
                if matched {
                    let def = catalog.action(id: step.actionId)
                    let summary = def?.displaySentence(for: step, uiElements: flow.uiElements, images: flow.images) ?? step.actionId
                    hits.append(UsageHit(subflowName: sub.name, stepIndex: idx, stepId: step.id, summary: summary))
                }
            }
        }
        usageTitle = title
        usageHits = hits
        showUsageSheet = true
    }
}

private struct InspectedVariableItem: Identifiable {
    var id: String { name }
    let name: String
    let value: PADValue
}

private struct VarDirectionItem: Identifiable {
    var id: String { direction.rawValue }
    let direction: VariableDirection
}

private struct RenameStringItem: Identifiable {
    var id: String { name }
    let name: String
}

private struct VariableDeclarationEditorSheet: View {
    let existing: FlowVariableDeclaration?
    let defaultDirection: VariableDirection
    let onSave: (FlowVariableDeclaration) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var externalName = ""
    @State private var dataType: PADVariableType = .text
    @State private var defaultValue = ""
    @State private var description = ""
    @State private var isSensitive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(existing == nil
                 ? (defaultDirection == .input ? "New Input Variable" : "New Output Variable")
                 : "Edit Variable Declaration")
                .font(.headline)

            TextField("Variable name", text: $name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5, design: .monospaced))
            TextField("External name (optional)", text: $externalName)
                .textFieldStyle(.roundedBorder)
            Picker("Data type", selection: $dataType) {
                ForEach(PADVariableType.declarableCases, id: \.self) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            TextField("Default value", text: $defaultValue)
                .textFieldStyle(.roundedBorder)
            TextField("Description", text: $description)
                .textFieldStyle(.roundedBorder)
            Toggle("Mark as sensitive (mask values in UI & logs)", isOn: $isSensitive)
                .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(existing == nil ? "Create" : "Save") {
                    let clean = name.trimmingCharacters(in: CharacterSet(charactersIn: "% \n"))
                    guard !clean.isEmpty else { return }
                    let decl = FlowVariableDeclaration(
                        id: existing?.id ?? UUID(),
                        name: clean,
                        externalName: externalName.isEmpty ? clean : externalName,
                        direction: existing?.direction ?? defaultDirection,
                        dataType: dataType,
                        defaultValue: defaultValue,
                        description: description,
                        isSensitive: isSensitive
                    )
                    onSave(decl)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: CharacterSet(charactersIn: "% \n")).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 360)
        .onAppear {
            if let existing {
                name = existing.name
                externalName = existing.externalName
                dataType = existing.dataType
                defaultValue = existing.defaultValue
                description = existing.description
                isSensitive = existing.isSensitive
            }
        }
    }
}

private struct SelectorEditorSheet: View {
    @State var element: PADUIElementRef
    let imageAssets: [FlowImageAsset]
    let availableVariables: [DiscoveredVariable]
    let onSave: (PADUIElementRef) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selectedChainIndex = 0 // 0 = Primary, 1... = alternateSelectors
    @State private var testStatus = ""
    @State private var activeVarPickerAttrId: UUID? = nil

    private let commonAXAttrs = ["AXTitle", "AXIdentifier", "AXDescription", "AXValue", "AXSubrole", "AXRoleDescription"]

    private var activeChainBinding: Binding<[SelectorNode]> {
        Binding(
            get: {
                if selectedChainIndex == 0 { return element.selector }
                let altIdx = selectedChainIndex - 1
                guard element.alternateSelectors.indices.contains(altIdx) else { return element.selector }
                return element.alternateSelectors[altIdx]
            },
            set: { updated in
                if selectedChainIndex == 0 {
                    element.selector = updated
                } else {
                    let altIdx = selectedChainIndex - 1
                    if element.alternateSelectors.indices.contains(altIdx) {
                        element.alternateSelectors[altIdx] = updated
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Selector Builder: \(element.name)")
                    .font(.headline)
                Spacer()
                Button("Test & Highlight") {
                    if let ax = AccessibilityService.resolveElement(element),
                       let r = AccessibilityService.elementFrame(ax) {
                        testStatus = "Found at (\(Int(r.origin.x)), \(Int(r.origin.y)), \(Int(r.width))x\(Int(r.height)))"
                        ScreenHighlightFlash.flash(cgRect: r)
                    } else {
                        testStatus = "Not currently matched via Accessibility (fallback chain will be used if configured)"
                    }
                }
                .buttonStyle(.bordered)
            }

            if !testStatus.isEmpty {
                Text(testStatus)
                    .font(.caption)
                    .foregroundStyle(testStatus.hasPrefix("Found") ? PADTheme.successGreen : PADTheme.errorRed)
            }

            HStack(spacing: 8) {
                TextField("Element display name", text: $element.name)
                    .textFieldStyle(.roundedBorder)
                TextField("App name", text: $element.appName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }

            // Multiple fallback selectors bar (Primary + Alternates)
            HStack(spacing: 6) {
                Text("Selectors:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $selectedChainIndex) {
                    Text("Primary").tag(0)
                    ForEach(element.alternateSelectors.indices, id: \.self) { idx in
                        Text("Fallback #\(idx + 1)").tag(idx + 1)
                    }
                }
                .labelsHidden()
                .frame(width: 140)

                Button {
                    element.alternateSelectors.append(element.selector)
                    selectedChainIndex = element.alternateSelectors.count
                } label: {
                    Label("Add fallback", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if selectedChainIndex > 0 {
                    Button("Remove", role: .destructive) {
                        let altIdx = selectedChainIndex - 1
                        if element.alternateSelectors.indices.contains(altIdx) {
                            element.alternateSelectors.remove(at: altIdx)
                        }
                        selectedChainIndex = 0
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
            }

            List {
                ForEach(activeChainBinding) { $node in
                    Section {
                        HStack(spacing: 8) {
                            Text("Match ordinal (1 = first):")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Stepper(
                                "\(node.ordinal ?? 1)",
                                value: Binding(
                                    get: { node.ordinal ?? 1 },
                                    set: { node.ordinal = $0 <= 1 ? nil : $0 }
                                ),
                                in: 1...50
                            )
                            .font(.system(size: 11.5, design: .monospaced))
                            Spacer()
                            Menu {
                                ForEach(commonAXAttrs, id: \.self) { attrName in
                                    Button(attrName) {
                                        node.attributes.append(SelectorAttribute(name: attrName, value: ""))
                                    }
                                }
                            } label: {
                                Label("Add attribute", systemImage: "plus")
                                    .font(.caption)
                            }
                            .menuStyle(.borderlessButton)
                        }

                        ForEach($node.attributes) { $attr in
                            HStack(spacing: 6) {
                                Toggle("", isOn: $attr.isEnabled).labelsHidden()
                                TextField("Attribute", text: $attr.name)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 112)
                                Picker("", selection: $attr.op) {
                                    ForEach(SelectorOperator.allCases, id: \.self) { op in
                                        Text(op.rawValue).tag(op)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 118)
                                TextField("Value (supports %Var%)", text: $attr.value)
                                    .textFieldStyle(.roundedBorder)
                                Button {
                                    activeVarPickerAttrId = attr.id
                                } label: {
                                    Text("{x}")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .popover(isPresented: Binding(
                                    get: { activeVarPickerAttrId == attr.id },
                                    set: { if !$0 { activeVarPickerAttrId = nil } }
                                )) {
                                    VariablePickerPopover(variables: availableVariables) { token in
                                        attr.value += token
                                    }
                                }
                                Button {
                                    node.attributes.removeAll { $0.id == attr.id }
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove attribute")
                            }
                        }
                    } header: {
                        Text(node.role)
                    }
                }
            }
            .listStyle(.bordered)

            GroupBox("Fallback Chain (when Accessibility selector misses)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("OCR Text fallback:")
                            .font(.caption)
                            .frame(width: 120, alignment: .leading)
                        TextField("Exact button/label text on screen (optional)", text: Binding(
                            get: { element.fallbackOCRText ?? "" },
                            set: { element.fallbackOCRText = $0.isEmpty ? nil : $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                    }

                    HStack(spacing: 8) {
                        Text("Image fallback:")
                            .font(.caption)
                            .frame(width: 120, alignment: .leading)
                        Picker("", selection: Binding<UUID?>(
                            get: { element.fallbackImageAssetId },
                            set: { element.fallbackImageAssetId = $0 }
                        )) {
                            Text("None").tag(Optional<UUID>.none)
                            ForEach(imageAssets) { asset in
                                Text(asset.name).tag(Optional(asset.id))
                            }
                        }
                        .labelsHidden()
                    }
                }
                .padding(6)
            }

            HStack {
                if let pt = element.fallbackPoint {
                    Text("Point fallback: (\(Int(pt.x)), \(Int(pt.y)))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Clear point") { element.fallbackPoint = nil }
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .foregroundStyle(PADTheme.brandBlue)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    onSave(element)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(PADTheme.brandBlue)
            }
        }
        .padding(16)
        .frame(width: 680, height: 590)
    }
}

@MainActor
enum ScreenHighlightFlash {
    private static var activeWindow: NSWindow?

    static func flash(cgRect: CGRect) {
        activeWindow?.orderOut(nil)
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoaRect = NSRect(
            x: cgRect.origin.x,
            y: primaryHeight - cgRect.origin.y - cgRect.height,
            width: max(8, cgRect.width),
            height: max(8, cgRect.height)
        )
        let win = NSWindow(
            contentRect: cocoaRect.insetBy(dx: -3, dy: -3),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        win.level = .screenSaver
        win.isOpaque = false
        win.backgroundColor = .clear
        win.ignoresMouseEvents = true
        win.hasShadow = false
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = NSView(frame: NSRect(origin: .zero, size: win.frame.size))
        view.wantsLayer = true
        view.layer?.borderColor = NSColor(hex: "#0066CC").cgColor
        view.layer?.borderWidth = 3
        view.layer?.cornerRadius = 5
        view.layer?.backgroundColor = NSColor(hex: "#0066CC").withAlphaComponent(0.14).cgColor
        win.contentView = view
        win.orderFrontRegardless()
        activeWindow = win

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if activeWindow === win {
                win.orderOut(nil)
                activeWindow = nil
            }
        }
    }
}
